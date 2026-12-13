internal import AlCheck
internal import AlParse

/// Backward liveness over one function body's structured AST, recording stores whose value no later code reads.
///
/// Conservative by construction (a dead store may be missed, a live one is never reported): names read by `defer`
/// bodies, closures and `catch` handlers are live at every point that can reach them; a binding that shadows an
/// outer name keeps the outer name's liveness from the end of the block; loops are iterated to a fixed point.
struct Liveness {
    /// Locals declared with `var` (the only names a plain assignment can overwrite).
    let tracked: Set<String>
    /// Read at every exit: `mut` parameters, names used by `defer` bodies and closures.
    var alwaysLive: Set<String>
    /// Names bound in enclosing scopes (parameters included), for shadowing.
    var outerBound: Set<String>
    var loops: [(onBreak: Set<String>, onContinue: Set<String>)] = []
    var reporting = true
    /// Dead stores in reverse program order: (variable, is the declaration's initializer).
    var deadStores: [(name: String, initializer: Bool)] = []
    var unusedLets: [String] = []

    private func isLive(_ name: String, _ live: Set<String>) -> Bool {
        live.contains(name) || alwaysLive.contains(name)
    }

    mutating func block(_ block: BlockExpr, _ out: Set<String>) -> Set<String> {
        let saved = outerBound
        defer { outerBound = saved }
        var live = block.trailingExpr.map { expr($0, out) } ?? out
        for stmt in block.statements.reversed() {
            live = self.stmt(stmt, live, blockExit: out)
        }
        return live
    }

    private mutating func bind(
        _ name: String,
        value: Expr,
        isVar: Bool,
        live: Set<String>,
        blockExit: Set<String>
    ) -> Set<String> {
        if reporting, !isLive(name, live), !Self.isExempt(name) {
            if isVar {
                if !Self.isConstant(value) { deadStores.append((name, true)) }
            } else {
                unusedLets.append(name)
            }
        }
        var next = live
        next.remove(name)
        if outerBound.contains(name), blockExit.contains(name) { next.insert(name) }
        return expr(value, next)
    }

    private mutating func stmt(_ stmt: Stmt, _ live: Set<String>, blockExit: Set<String>) -> Set<String> {
        switch stmt {
            case .letBind(let n, _, let v), .asyncLetBind(let n, _, let v):
                return bind(n, value: v, isVar: false, live: live, blockExit: blockExit)
            case .varBind(let n, _, let v):
                return bind(n, value: v, isVar: true, live: live, blockExit: blockExit)
            case .ghostBind(_, _, let v):
                return expr(v, live)
            case .assign(let target, let op, let v):
                if reporting, tracked.contains(target), !isLive(target, live), !Self.isExempt(target) {
                    deadStores.append((target, false))
                }
                var next = live
                if op == .set { next.remove(target) } else { next.insert(target) }
                return expr(v, next)
            case .memberAssign(let target, _, _, let v):
                return expr(v, live.union([target]))
            case .indexAssign(let target, let idx, let v):
                return expr(idx, expr(v, live.union([target])))
            case .returnStmt(let v):
                return v.map { expr($0, []) } ?? []
            case .throwStmt(let v):
                return expr(v, [])
            case .breakStmt:
                return loops.last?.onBreak ?? live
            case .continueStmt:
                return loops.last?.onContinue ?? live
            case .forRange(let l):
                let entry = loop(
                    l.body,
                    binding: l.binding,
                    perIteration: Self.names(in: [l.invariant, l.limit]),
                    out: live
                )
                return expr(l.start, expr(l.end, entry))
            case .forIn(let l):
                let entry = loop(
                    l.body,
                    binding: l.binding,
                    perIteration: Self.names(in: [l.invariant, l.limit]),
                    out: live
                )
                return expr(l.collection, entry)
            case .forCond(let l):
                let head = Self.names(in: [l.cond, l.invariant, l.limit])
                return loop(l.body, binding: nil, perIteration: head, out: live)
            case .deferStmt:
                return live
            case .expr(let e):
                return expr(e, live)
        }
    }

    /// Liveness at a loop's entry: iterate the body until the head's live set stops growing, then make one
    /// reporting pass with the converged sets.
    private mutating func loop(
        _ body: BlockExpr,
        binding: String?,
        perIteration: Set<String>,
        out: Set<String>
    ) -> Set<String> {
        let wasReporting = reporting
        reporting = false
        var entry = out.union(perIteration)
        for _ in 0 ..< 64 {
            let bodyIn = loopBody(body, binding: binding, entry: entry, out: out)
            let next = entry.union(bodyIn)
            if next == entry { break }
            entry = next
        }
        reporting = wasReporting
        if reporting { _ = loopBody(body, binding: binding, entry: entry, out: out) }
        return entry
    }

    private mutating func loopBody(
        _ body: BlockExpr,
        binding: String?,
        entry: Set<String>,
        out: Set<String>
    ) -> Set<String> {
        let saved = outerBound
        defer { outerBound = saved }
        if let binding { outerBound.insert(binding) }
        loops.append((out, entry))
        defer { loops.removeLast() }
        var bodyIn = block(body, entry)
        if let binding, !saved.contains(binding) { bodyIn.remove(binding) }
        return bodyIn
    }
}
