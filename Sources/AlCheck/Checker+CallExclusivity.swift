internal import AlParse

/// Overlapping accesses within one call: an argument passed as `mut` cannot be used by another argument,
/// including distinct slice bindings derived from the same backing `Span` buffer (`CRIT-02`).
extension Checker {
    private static func slicesAreProvablyDisjoint(_ aName: String?, _ bName: String?, ctx: FunctionContext) -> Bool {
        guard let a = aName, let b = bName,
            let ra = ctx.spanSliceRanges[a], let rb = ctx.spanSliceRanges[b],
            ra.root == rb.root
        else { return false }
        if ra.hi == rb.lo || rb.hi == ra.lo { return true }
        if let aHi = Int64(ra.hi), let bLo = Int64(rb.lo), aHi <= bLo { return true }
        if let bHi = Int64(rb.hi), let aLo = Int64(ra.lo), bHi <= aLo { return true }
        return false
    }

    static func checkCallArgumentExclusivity(_ args: [CallArg], ctx: inout FunctionContext) {
        var seenArgEntries: [(root: String, argName: String?)] = []
        var seenMutEntries: [(root: String, argName: String?)] = []
        for arg in args {
            let rootName = rootBindingName(of: arg.value)
            let isMutArg: Bool
            if arg.mode == .mut {
                isMutArg = true
            } else if case .mutExpr = arg.value {
                isMutArg = true
            } else {
                isMutArg = false
            }
            var backingSet = resolveSpanBackingRoots(arg.value, ctx: ctx)
            if let rootName { backingSet.insert(rootName) }
            if isMutArg {
                if rejectWriteToConstant(arg.value, what: "pass", as: " as a 'mut' argument", ctx: &ctx) { continue }
                let targetExpr = if case .mutExpr(let inner) = arg.value { inner } else { arg.value }
                checkInvariantMutBorrowEscape(targetExpr, ctx: &ctx)
                guard let rootName else {
                    ctx.error("cannot pass non-lvalue expression as 'mut' argument")
                    continue
                }
                checkWritableBacking(rootName, what: "mutably borrow", ctx: &ctx)
                let conflict = (seenArgEntries + seenMutEntries)
                    .first { entry in
                        backingSet.contains(entry.root) && !slicesAreProvablyDisjoint(rootName, entry.argName, ctx: ctx)
                    }
                if let conflict {
                    ctx.error(
                        "exclusivity violation: 'mut \(rootName)' aliases backing buffer '\(conflict.root)' used by another argument in the same call"
                    )
                }
                for b in backingSet { seenMutEntries.append((root: b, argName: rootName)) }
            } else if !backingSet.isEmpty {
                let conflict = seenMutEntries.first { entry in
                    backingSet.contains(entry.root) && !slicesAreProvablyDisjoint(rootName, entry.argName, ctx: ctx)
                }
                if let conflict {
                    let display = rootName ?? conflict.root
                    ctx.error(
                        "exclusivity violation: '\(display)' aliases backing buffer '\(conflict.root)' while borrowed as 'mut' in the same call"
                    )
                }
                for b in backingSet { seenArgEntries.append((root: b, argName: rootName)) }
            }
        }
    }

    static func rootBindingName(of expr: Expr) -> String? {
        switch expr {
            case .ident(let n): return n
            case .mutExpr(let inner), .moveExpr(let inner), .tryExpr(let inner), .awaitExpr(let inner):
                return rootBindingName(of: inner)
            case .slice(let base, _, _, _):
                return rootBindingName(of: base)
            case .member(let base, let name) where name != "count" && name != "len":
                return rootBindingName(of: base)
            default:
                return nil
        }
    }

    static func resolveSpanBackingRoots(_ expr: Expr, ctx: FunctionContext) -> Set<String> {
        switch expr {
            case .ident(let name):
                if let derived = ctx.spanBackingRoots[name], !derived.isEmpty {
                    return derived
                }
                if let ty = ctx.env[name], case .span = ty.unwrappedSecret {
                    return [name]
                }
                return []
            case .mutExpr(let inner), .moveExpr(let inner), .tryExpr(let inner), .awaitExpr(let inner):
                return resolveSpanBackingRoots(inner, ctx: ctx)
            case .slice(let base, _, _, _):
                return resolveSpanBackingRoots(base, ctx: ctx)
            case .member(let base, let name) where name != "count" && name != "len":
                return resolveSpanBackingRoots(base, ctx: ctx)
            case .ifExpr(_, let thenB, let elseB):
                var out = thenB.trailingExpr.map { resolveSpanBackingRoots($0, ctx: ctx) } ?? []
                if let e = elseB?.trailingExpr { out.formUnion(resolveSpanBackingRoots(e, ctx: ctx)) }
                return out
            case .switchExpr(_, let arms):
                var out: Set<String> = []
                for arm in arms {
                    if let t = arm.body.trailingExpr { out.formUnion(resolveSpanBackingRoots(t, ctx: ctx)) }
                }
                return out
            case .block(let b):
                return b.trailingExpr.map { resolveSpanBackingRoots($0, ctx: ctx) } ?? []
            default:
                return []
        }
    }

    static func exprIsStackBackedSpan(_ expr: Expr, ctx: FunctionContext) -> Bool {
        switch expr {
            case .ident(let name):
                return ctx.stackBackedSpans.contains(name)
            case .arrayLit:
                return true
            case .slice(let base, _, _, _):
                return exprIsStackBackedSpan(base, ctx: ctx)
            case .call(.ident("Span"), _, let args):
                return args.contains { $0.label == "stack" }
            case .call(.member(.ident("StackBuf"), _), _, _):
                return true
            case .ifExpr(_, let thenB, let elseB):
                return (thenB.trailingExpr.map { exprIsStackBackedSpan($0, ctx: ctx) } ?? false)
                    || (elseB?.trailingExpr.map { exprIsStackBackedSpan($0, ctx: ctx) } ?? false)
            case .switchExpr(_, let arms):
                return arms.contains { arm in
                    arm.body.trailingExpr.map { exprIsStackBackedSpan($0, ctx: ctx) } ?? false
                }
            case .block(let b):
                return b.trailingExpr.map { exprIsStackBackedSpan($0, ctx: ctx) } ?? false
            default:
                return false
        }
    }
}
