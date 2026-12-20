public import AlParse

/// Iterative (stack-safe, O(N)) pre-order visit of every statement and expression in a block,
/// including nested blocks, `defer` bodies, loop headers, closures, and statement targets.
public enum ExprWalker {
    private enum Frame {
        case block(BlockExpr)
        case stmt(Stmt)
        case expr(Expr)
    }

    public static func visit(_ block: BlockExpr, _ visitor: (Expr) -> Void) {
        visitAll(block, onStmt: { _ in }, onExpr: visitor)
    }

    public static func visit(_ stmt: Stmt, _ visitor: (Expr) -> Void) {
        var stack: [Frame] = [.stmt(stmt)]
        run(&stack, onStmt: { _ in }, onExpr: visitor)
    }

    public static func visit(_ expr: Expr, _ visitor: (Expr) -> Void) {
        var stack: [Frame] = [.expr(expr)]
        run(&stack, onStmt: { _ in }, onExpr: visitor)
    }

    /// Single-pass iterative walk invoking `onStmt` on every statement and `onExpr` on every expression
    /// exactly once in pre-order (strictly O(N), zero call-stack recursion).
    public static func visitAll(_ block: BlockExpr, onStmt: (Stmt) -> Void, onExpr: (Expr) -> Void) {
        var stack: [Frame] = [.block(block)]
        run(&stack, onStmt: onStmt, onExpr: onExpr)
    }

    private static func run(_ stack: inout [Frame], onStmt: (Stmt) -> Void, onExpr: (Expr) -> Void) {
        while let frame = stack.popLast() {
            switch frame {
                case .block(let block):
                    if let trailing = block.trailingExpr { stack.append(.expr(trailing)) }
                    for stmt in block.statements.reversed() { stack.append(.stmt(stmt)) }
                case .stmt(let stmt):
                    onStmt(stmt)
                    pushStmtChildren(stmt, onto: &stack, onExpr: onExpr)
                case .expr(let expr):
                    onExpr(expr)
                    pushExprChildren(expr, onto: &stack)
            }
        }
    }

    private static func pushStmtChildren(_ stmt: Stmt, onto stack: inout [Frame], onExpr: (Expr) -> Void) {
        switch stmt {
            case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v), .ghostBind(_, _, let v),
                .throwStmt(let v), .expr(let v):
                stack.append(.expr(v))
            case .assign(let target, _, let v):
                onExpr(.ident(target))
                stack.append(.expr(v))
            case .memberAssign(let base, _, _, let v):
                onExpr(.ident(base))
                stack.append(.expr(v))
            case .indexAssign(let target, let idx, let v):
                onExpr(.ident(target))
                stack.append(.expr(v))
                stack.append(.expr(idx))
            case .returnStmt(let v):
                if let v { stack.append(.expr(v)) }
            case .deferStmt(_, _, let body):
                stack.append(.block(body))
            case .forRange(let loop):
                stack.append(.block(loop.body))
                if let limit = loop.limit { stack.append(.expr(limit)) }
                if let inv = loop.invariant { stack.append(.expr(inv)) }
                stack.append(.expr(loop.end))
                stack.append(.expr(loop.start))
            case .forIn(let loop):
                stack.append(.block(loop.body))
                if let limit = loop.limit { stack.append(.expr(limit)) }
                if let inv = loop.invariant { stack.append(.expr(inv)) }
                stack.append(.expr(loop.collection))
            case .forCond(let loop):
                stack.append(.block(loop.body))
                if let limit = loop.limit { stack.append(.expr(limit)) }
                if let inv = loop.invariant { stack.append(.expr(inv)) }
                stack.append(.expr(loop.cond))
            case .breakStmt, .continueStmt:
                break
        }
    }

    private static func pushExprChildren(_ expr: Expr, onto stack: inout [Frame]) {
        switch expr {
            case .call(let callee, _, let args):
                for a in args.reversed() { stack.append(.expr(a.value)) }
                stack.append(.expr(callee))
            case .binary(_, let l, let r), .index(let l, let r):
                stack.append(.expr(r))
                stack.append(.expr(l))
            case .slice(let base, let start, let end, _):
                if let end { stack.append(.expr(end)) }
                if let start { stack.append(.expr(start)) }
                stack.append(.expr(base))
            case .arrayLit(let elems):
                for e in elems.reversed() { stack.append(.expr(e)) }
            case .dictLit(let entries):
                for entry in entries.reversed() {
                    stack.append(.expr(entry.value))
                    stack.append(.expr(entry.key))
                }
            case .tupleLit(let elems):
                for el in elems.reversed() { stack.append(.expr(el.value)) }
            case .range(let lo, let hi, _):
                stack.append(.expr(hi))
                stack.append(.expr(lo))
            case .spread(let inner), .unary(_, let inner), .cast(let inner, _), .mutExpr(let inner),
                .moveExpr(let inner), .awaitExpr(let inner), .tryExpr(let inner), .tryPropagate(let inner),
                .member(let inner, _):
                stack.append(.expr(inner))
            case .ifExpr(let c, let t, let e):
                if let e { stack.append(.block(e)) }
                stack.append(.block(t))
                stack.append(.expr(c))
            case .switchExpr(let s, let arms):
                for arm in arms.reversed() {
                    stack.append(.block(arm.body))
                    if let g = arm.guardExpr { stack.append(.expr(g)) }
                }
                stack.append(.expr(s))
            case .doCatch(let body, _, let handler):
                stack.append(.block(handler))
                stack.append(.block(body))
            case .closure(_, let body), .block(let body):
                stack.append(.block(body))
            case .contextualInit(let args):
                for a in args.reversed() { stack.append(.expr(a.value)) }
            case .contextualMember(_, let args?):
                for a in args.reversed() { stack.append(.expr(a.value)) }
            default:
                break
        }
    }

    public static func identifiers(in block: BlockExpr) -> Set<String> {
        var names: Set<String> = []
        visit(block) { expr in
            if case .ident(let n) = expr { names.insert(n) }
        }
        return names
    }

    public static func mentionsHeapBuf(_ block: BlockExpr) -> Bool {
        var found = false
        visit(block) { expr in
            if case .member(.ident("HeapBuf"), _) = expr { found = true }
        }
        return found
    }
}
