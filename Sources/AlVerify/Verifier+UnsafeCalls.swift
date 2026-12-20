internal import AlParse

extension Verifier {
    /// Names of the functions and methods `body` calls OUTSIDE any `unsafe { }` block (a bare name for
    /// `f(...)` and `x.f(...)`, so a type-qualified callee still matches by its last component).
    ///
    /// `effects unsafe` makes the whole function unverifiable, but only its `unsafe { }` blocks are a trust
    /// boundary: every other call it makes still owes its callee's `requires`.
    static func callNamesOutsideUnsafeBlocks(in body: BlockExpr) -> Set<String> {
        var names: Set<String> = []
        func visit(_ e: Expr) {
            switch e {
                case .call(let callee, _, let args):
                    switch callee {
                        case .ident(let n): names.insert(n)
                        case .member(let base, let m):
                            names.insert(m)
                            visit(base)
                        default: visit(callee)
                    }
                    for a in args { visit(a.value) }
                case .binary(_, let l, let r):
                    visit(l)
                    visit(r)
                case .unary(_, let i), .cast(let i, _), .tryExpr(let i), .tryPropagate(let i), .awaitExpr(let i),
                    .moveExpr(let i), .mutExpr(let i), .member(let i, _), .spread(let i):
                    visit(i)
                case .index(let b, let i):
                    visit(b)
                    visit(i)
                case .slice(let b, let s, let en, _):
                    visit(b)
                    for x in [s, en] { if let x { visit(x) } }
                case .range(let s, let en, _):
                    visit(s)
                    visit(en)
                case .ifExpr(let c, let t, let el):
                    visit(c)
                    block(t)
                    if let el { block(el) }
                case .switchExpr(let s, let arms):
                    visit(s)
                    for arm in arms {
                        if let g = arm.guardExpr { visit(g) }
                        block(arm.body)
                    }
                case .block(let b): block(b)
                case .doCatch(let b, _, let cb):
                    block(b)
                    block(cb)
                case .closure(_, let b): block(b)
                case .arrayLit(let elems): for el in elems { visit(el) }
                case .tupleLit(let elems): for el in elems { visit(el.value) }
                case .contextualInit(let args), .contextualMember(_, let args?): for a in args { visit(a.value) }
                case .contextualMember, .dictLit, .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit,
                    .ident, .keyPath, .genericType:
                    break
            }
        }
        func block(_ b: BlockExpr) {
            if b.isUnsafe { return }
            for st in b.statements {
                switch st {
                    case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                        .ghostBind(_, _, let v), .assign(_, _, let v), .memberAssign(_, _, _, let v), .expr(let v),
                        .throwStmt(let v):
                        visit(v)
                    case .indexAssign(_, let idx, let v):
                        visit(idx)
                        visit(v)
                    case .returnStmt(let v?): visit(v)
                    case .deferStmt(_, _, let db): block(db)
                    case .forRange(let fr):
                        visit(fr.start)
                        visit(fr.end)
                        block(fr.body)
                    case .forCond(let fc):
                        visit(fc.cond)
                        block(fc.body)
                    case .forIn(let fi):
                        visit(fi.collection)
                        block(fi.body)
                    default: break
                }
            }
            if let t = b.trailingExpr { visit(t) }
        }
        block(body)
        return names
    }
}
