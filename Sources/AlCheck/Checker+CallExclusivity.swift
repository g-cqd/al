internal import AlParse

/// Overlapping accesses within one call: an argument passed as `mut` cannot be used by another argument.
extension Checker {
    static func checkCallArgumentExclusivity(_ args: [CallArg], ctx: inout FunctionContext) {
        var seenArgIdents: Set<String> = []
        var seenMutIdents: Set<String> = []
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
            if isMutArg {
                if rejectWriteToConstant(arg.value, what: "pass", as: " as a 'mut' argument", ctx: &ctx) { continue }
                let targetExpr = if case .mutExpr(let inner) = arg.value { inner } else { arg.value }
                checkInvariantMutBorrowEscape(targetExpr, ctx: &ctx)
                guard let rootName else {
                    ctx.error("cannot pass non-lvalue expression as 'mut' argument")
                    continue
                }
                checkWritableBacking(rootName, what: "mutably borrow", ctx: &ctx)
                if seenArgIdents.contains(rootName) || seenMutIdents.contains(rootName) {
                    ctx.error(
                        "exclusivity violation: 'mut \(rootName)' cannot alias another argument '\(rootName)' in the same call"
                    )
                }
                seenMutIdents.insert(rootName)
            } else if let rootName {
                if seenMutIdents.contains(rootName) {
                    ctx.error(
                        "exclusivity violation: '\(rootName)' cannot be read while borrowed as 'mut \(rootName)' in the same call"
                    )
                }
                seenArgIdents.insert(rootName)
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
}
