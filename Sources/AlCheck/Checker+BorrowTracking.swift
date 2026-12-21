internal import AlParse

extension Checker {
    static func isNonEscapingType(_ ty: AlType, ctx: FunctionContext) -> Bool {
        if case .span = ty.unwrappedSecret { return true }
        if let sName = structTypeName(ty), ctx.structLayouts[sName]?.isLocal == true { return true }
        return false
    }

    static func invalidateBorrows(of owner: String, ctx: inout FunctionContext) {
        ctx.borrowOwnerGen[owner, default: 0] += 1
    }

    static func recordBorrowRef(binding name: String, from expr: Expr, ctx: inout FunctionContext) {
        let refs = resolveBorrowRefs(expr, ctx: ctx)
        if !refs.isEmpty {
            ctx.borrowRefs[name] = refs
        } else {
            ctx.borrowRefs.removeValue(forKey: name)
        }
    }

    static func appendBorrowRefs(binding name: String, from expr: Expr, ctx: inout FunctionContext) {
        let refs = resolveBorrowRefs(expr, ctx: ctx)
        if !refs.isEmpty {
            ctx.borrowRefs[name, default: []].append(contentsOf: refs)
        }
    }

    static func rootIdentName(_ expr: Expr) -> String? {
        switch expr {
            case .ident(let name): return name
            case .member(let base, _), .index(let base, _), .slice(let base, _, _, _):
                return rootIdentName(base)
            default: return nil
        }
    }

    static func resolveBorrowRefs(_ expr: Expr, ctx: FunctionContext) -> [(owner: String, gen: Int)] {
        switch expr {
            case .member(let base, "utf8"):
                var refs = resolveBorrowRefs(base, ctx: ctx)
                if let owner = rootIdentName(base) {
                    refs.append((owner, ctx.borrowOwnerGen[owner, default: 0]))
                }
                return refs
            case .member(let base, _):
                return resolveBorrowRefs(base, ctx: ctx)
            case .ident(let existing):
                return ctx.borrowRefs[existing] ?? []
            case .slice(let base, _, _, _):
                return resolveBorrowRefs(base, ctx: ctx)
            case .block(let b):
                return b.trailingExpr.map { resolveBorrowRefs($0, ctx: ctx) } ?? []
            case .ifExpr(_, let thenB, let elseB):
                var all = thenB.trailingExpr.map { resolveBorrowRefs($0, ctx: ctx) } ?? []
                if let eExpr = elseB?.trailingExpr {
                    all.append(contentsOf: resolveBorrowRefs(eExpr, ctx: ctx))
                }
                return all
            case .switchExpr(_, let arms):
                var all: [(owner: String, gen: Int)] = []
                for arm in arms {
                    if let t = arm.body.trailingExpr {
                        all.append(contentsOf: resolveBorrowRefs(t, ctx: ctx))
                    }
                }
                return all
            case .call(.ident(let sName), _, let args) where ctx.structLayouts[sName]?.isLocal == true:
                var all: [(owner: String, gen: Int)] = []
                for arg in args {
                    all.append(contentsOf: resolveBorrowRefs(arg.value, ctx: ctx))
                }
                return all
            case .call(let callee, _, let args):
                if callReturnsSpan(callee, ctx: ctx) {
                    var all: [(owner: String, gen: Int)] = []
                    if case .member(let base, _) = callee, let owner = rootIdentName(base),
                        ctx.env[owner] != nil
                    {
                        all.append((owner, ctx.borrowOwnerGen[owner, default: 0]))
                        all.append(contentsOf: resolveBorrowRefs(base, ctx: ctx))
                    }
                    for arg in args {
                        all.append(contentsOf: resolveBorrowRefs(arg.value, ctx: ctx))
                    }
                    return all
                }
                return []
            default:
                return []
        }
    }

    static func seedSingleSpanReturnParam(_ fn: FunctionDecl, ctx: inout FunctionContext) {
        let spanParamNames = fn.params.compactMap { p -> String? in
            if let ty = ctx.env[p.name], case .span = ty.unwrappedSecret { return p.name }
            return nil
        }
        if spanParamNames.count == 1, let only = spanParamNames.first {
            ctx.spanDerivedFromInputParam.insert(only)
        }
    }

    static func updateInputSpanDerived(binding: String, from val: Expr, ctx: inout FunctionContext) {
        if exprDerivesFromInputSpan(val, ctx: ctx) {
            ctx.spanDerivedFromInputParam.insert(binding)
        } else {
            ctx.spanDerivedFromInputParam.remove(binding)
        }
        let roots = resolveSpanBackingRoots(val, ctx: ctx)
        if roots.isEmpty {
            ctx.spanBackingRoots.removeValue(forKey: binding)
        } else {
            ctx.spanBackingRoots[binding] = roots
        }
        if exprIsStackBackedSpan(val, ctx: ctx) {
            ctx.stackBackedSpans.insert(binding)
        } else {
            ctx.stackBackedSpans.remove(binding)
        }
        if case .slice(let base, let lo, let hi, false) = val,
            let root = rootBindingName(of: base)
        {
            let loKey = lo.map(sliceBoundKey) ?? "0"
            let hiKey = hi.map(sliceBoundKey) ?? "\(root).count"
            ctx.spanSliceRanges[binding] = (root: root, lo: loKey, hi: hiKey)
        } else {
            ctx.spanSliceRanges.removeValue(forKey: binding)
        }
    }

    static func sliceBoundKey(_ expr: Expr) -> String {
        switch expr {
            case .ident(let n): return n
            case .intLit(let v): return "\(v)"
            case .member(.ident(let b), let f): return "\(b).\(f)"
            default: return "\(expr)"
        }
    }
}
