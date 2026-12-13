public import AlParse

/// Pre-order visit of every expression in a block, including nested blocks, `defer` bodies, loop
/// headers, closures, and statement targets (reported as `.ident`).
public enum ExprWalker {
    public static func visit(_ block: BlockExpr, _ visitor: (Expr) -> Void) {
        for stmt in block.statements { visit(stmt, visitor) }
        if let trailing = block.trailingExpr { visit(trailing, visitor) }
    }

    public static func visit(_ stmt: Stmt, _ visitor: (Expr) -> Void) {
        switch stmt {
            case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v), .ghostBind(_, _, let v),
                .throwStmt(let v), .expr(let v):
                visit(v, visitor)
            case .assign(let target, _, let v):
                visitor(.ident(target))
                visit(v, visitor)
            case .memberAssign(let base, _, _, let v):
                visitor(.ident(base))
                visit(v, visitor)
            case .indexAssign(let target, let idx, let v):
                visitor(.ident(target))
                visit(idx, visitor)
                visit(v, visitor)
            case .returnStmt(let v):
                if let v { visit(v, visitor) }
            case .deferStmt(_, let body):
                visit(body, visitor)
            case .forRange(let loop):
                visit(loop.start, visitor)
                visit(loop.end, visitor)
                visit(loop.body, visitor)
            case .forIn(let loop):
                visit(loop.collection, visitor)
                visit(loop.body, visitor)
            case .forCond(let loop):
                visit(loop.cond, visitor)
                visit(loop.body, visitor)
            case .breakStmt, .continueStmt:
                break
        }
    }

    public static func visit(_ expr: Expr, _ visitor: (Expr) -> Void) {
        visitor(expr)
        switch expr {
            case .call(let callee, _, let args):
                visit(callee, visitor)
                for a in args { visit(a.value, visitor) }
            case .binary(_, let l, let r), .index(let l, let r):
                visit(l, visitor)
                visit(r, visitor)
            case .slice(let base, let start, let end, _):
                visit(base, visitor)
                if let start { visit(start, visitor) }
                if let end { visit(end, visitor) }
            case .arrayLit(let elems):
                for e in elems { visit(e, visitor) }
            case .dictLit(let entries):
                for entry in entries {
                    visit(entry.key, visitor)
                    visit(entry.value, visitor)
                }
            case .range(let lo, let hi, _):
                visit(lo, visitor)
                visit(hi, visitor)
            case .spread(let inner):
                visit(inner, visitor)
            case .unary(_, let inner), .cast(let inner, _), .mutExpr(let inner), .moveExpr(let inner),
                .awaitExpr(let inner), .tryExpr(let inner), .tryPropagate(let inner), .member(let inner, _):
                visit(inner, visitor)
            case .ifExpr(let c, let t, let e):
                visit(c, visitor)
                visit(t, visitor)
                if let e { visit(e, visitor) }
            case .switchExpr(let s, let arms):
                visit(s, visitor)
                for arm in arms {
                    if let g = arm.guardExpr { visit(g, visitor) }
                    visit(arm.body, visitor)
                }
            case .doCatch(let body, _, let handler):
                visit(body, visitor)
                visit(handler, visitor)
            case .closure(_, let body), .block(let body):
                visit(body, visitor)
            case .contextualInit(let args):
                for a in args { visit(a.value, visitor) }
            case .contextualMember(_, let args?):
                for a in args { visit(a.value, visitor) }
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
