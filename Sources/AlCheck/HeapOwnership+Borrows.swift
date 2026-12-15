internal import AlParse

/// Borrows: locals that may refer into an owned heap buffer (a slice of it, a local struct holding a slice, a
/// ternary or block yielding either). Using a borrow after its buffer may be freed is a use after free.
extension HeapOwnership {
    /// Members that read a span's metadata, not its memory: they do not borrow.
    static let metadataMembers: Set<String> = ["count", "len", "isEmpty"]

    /// Owned buffers `expr` may refer into, directly or through other borrows. Purely structural: a block's own
    /// bindings are resolved while computing its value (`{ let t = buf[0..4]; t }` borrows `buf`), so the result
    /// does not depend on which scopes the walk has already closed.
    func derivedOwners(_ expr: Expr, locals: [String: Set<String>] = [:]) -> Set<String> {
        switch expr {
            case .ident(let n):
                if let local = locals[n] { return local }
                return isTracked(n) ? [n] : borrows[n] ?? []
            case .slice(let base, _, _, _):
                return derivedOwners(base, locals: locals)
            case .member(let base, let field):
                return Self.metadataMembers.contains(field) ? [] : derivedOwners(base, locals: locals)
            case .ifExpr(_, let thenB, let elseB):
                return blockOwners(thenB, locals: locals).union(elseB.map { blockOwners($0, locals: locals) } ?? [])
            case .switchExpr(_, let arms):
                return arms.reduce(into: []) { $0.formUnion(blockOwners($1.body, locals: locals)) }
            case .block(let b):
                return blockOwners(b, locals: locals)
            case .mutExpr(let inner), .moveExpr(let inner), .cast(let inner, _), .tryExpr(let inner),
                .awaitExpr(let inner):
                return derivedOwners(inner, locals: locals)
            case .call(.ident(let callee), _, let args)
            where callee.first?.isUppercase == true || viewReturning.contains(callee):
                // A struct constructor (`View(s: buf[0..4])`) holds whatever its arguments refer into, and a
                // function returning a view may return one into any of its arguments (`id(buf)`).
                return args.reduce(into: []) { $0.formUnion(derivedOwners($1.value, locals: locals)) }
            case .call(.member(let base, let method), _, let args) where isViewReturningMethod(base, method):
                // `recv.m(args)` / `Type.m(args)`: the receiver is an argument too.
                let fromArgs = args.reduce(into: Set<String>()) {
                    $0.formUnion(derivedOwners($1.value, locals: locals))
                }
                return fromArgs.union(derivedOwners(base, locals: locals))
            case .contextualInit(let args):
                return args.reduce(into: []) { $0.formUnion(derivedOwners($1.value, locals: locals)) }
            default:
                return []
        }
    }

    /// A method call that may return a view: listed by its qualified name, or by its bare name when the receiver's
    /// type is not known here (any listed method of that name counts, which over-approximates).
    private func isViewReturningMethod(_ base: Expr, _ method: String) -> Bool {
        if case .ident(let owner) = base, viewReturning.contains("\(owner).\(method)") { return true }
        return viewReturning.contains { $0.hasSuffix(".\(method)") }
    }

    /// Owners of a block's value, with the block's own bindings and every assignment inside it (nested branches,
    /// loops and `defer` included, field writes counting for their root) resolved. Assignments only ever add
    /// owners, so a write that may or may not run is accounted for.
    private func blockOwners(_ b: BlockExpr, locals outer: [String: Set<String>]) -> Set<String> {
        var locals = outer
        accumulate(b.statements, into: &locals)
        return b.trailingExpr.map { derivedOwners($0, locals: locals) } ?? []
    }

    private func accumulate(_ statements: [Stmt], into locals: inout [String: Set<String>]) {
        for stmt in statements {
            switch stmt {
                case .letBind(let n, _, let v), .varBind(let n, _, let v), .asyncLetBind(let n, _, let v):
                    accumulateNested(in: v, into: &locals)
                    locals[n] = derivedOwners(v, locals: locals)
                case .assign(let target, _, let v), .memberAssign(let target, _, _, let v):
                    accumulateNested(in: v, into: &locals)
                    addAssigned(target, derivedOwners(v, locals: locals), into: &locals)
                case .forRange(let l): accumulateScoped(l.body.statements, into: &locals)
                case .forIn(let l): accumulateScoped(l.body.statements, into: &locals)
                case .forCond(let l): accumulateScoped(l.body.statements, into: &locals)
                case .deferStmt(_, let d): accumulateScoped(d.statements, into: &locals)
                case .expr(let e): accumulateNested(in: e, into: &locals)
                default: break
            }
        }
    }

    /// Assignments inside blocks nested in an expression (`if c { tmp = ... }` used as a statement or value).
    private func accumulateNested(in expr: Expr, into locals: inout [String: Set<String>]) {
        switch expr {
            case .ifExpr(_, let t, let e):
                accumulateScoped(t.statements, into: &locals)
                if let e { accumulateScoped(e.statements, into: &locals) }
            case .switchExpr(_, let arms):
                for arm in arms { accumulateScoped(arm.body.statements, into: &locals) }
            case .block(let b):
                accumulateScoped(b.statements, into: &locals)
            case .doCatch(let body, _, let handler):
                accumulateScoped(body.statements, into: &locals)
                accumulateScoped(handler.statements, into: &locals)
            default:
                break
        }
    }

    /// A nested scope: its own bindings end with it, while its assignments to outer names add owners to them.
    private func accumulateScoped(_ statements: [Stmt], into locals: inout [String: Set<String>]) {
        var inner = locals
        accumulate(statements, into: &inner)
        for (name, owners) in inner where locals[name] != nil || !isLocalOf(statements, name) {
            addAssigned(name, owners.subtracting(locals[name] ?? []), into: &locals)
        }
    }

    private func isLocalOf(_ statements: [Stmt], _ name: String) -> Bool {
        statements.contains {
            switch $0 {
                case .letBind(let n, _, _), .varBind(let n, _, _), .asyncLetBind(let n, _, _): n == name
                default: false
            }
        }
    }

    private func addAssigned(_ target: String, _ owners: Set<String>, into locals: inout [String: Set<String>]) {
        guard !owners.isEmpty else { return }
        let previous = locals[target] ?? (isTracked(target) ? [target] : borrows[target] ?? [])
        locals[target] = previous.union(owners)
    }

    /// A new binding's borrows; the previous entry of that name is restored when the scope ends.
    mutating func recordBorrows(binding name: String, value: Expr) {
        let owners = derivedOwners(value)
        if !scopes.isEmpty, !scopes[scopes.count - 1].savedBorrows.contains(where: { $0.name == name }) {
            scopes[scopes.count - 1].savedBorrows.append((name, borrows[name]))
        }
        borrows[name] = owners.isEmpty ? nil : owners
    }

    /// An assignment adds borrows and never removes them: an earlier one may still hold on another path.
    mutating func addBorrows(assigning target: String, value: Expr) {
        let owners = derivedOwners(value)
        guard !owners.isEmpty else { return }
        borrows[target, default: []].formUnion(owners)
    }

    /// The first owner of `name`'s borrows that may already be freed.
    func freedOwner(borrowedBy name: String) -> String? {
        guard let owners = borrows[name] else { return nil }
        return owners.sorted()
            .first { owner in
                guard isTracked(owner), let state = status[owner] else { return false }
                return !AlCheckContracts.heapStateAllowsUse(Self.statusMask(for: state))
            }
    }

    mutating func restoreBorrows(of scope: Scope) {
        for saved in scope.savedBorrows.reversed() { borrows[saved.name] = saved.previous }
    }
}
