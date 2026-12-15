internal import AlParse

extension Checker {
    /// Lowers Swift-style `Hashable` / `Hasher` sugar after monomorphization:
    /// - `prim.hash(into: mut hasher)` on built-in `Hashable` primitives -> `hasher.combine*(prim)`
    /// - `hasher.combine(val)` on a `Hasher` receiver -> `val.hash(into: mut hasher)` for `Hashable` structs,
    ///   or the matching typed `combineU64`/`combineI64`/`combineU32`/`combineI32`/`combineU8`/`combineUsize`/
    ///   `combineBool`/`combineBytes` method for primitives & byte spans.
    static func tryRewriteHasherSugar(
        callee: Expr,
        args: [CallArg],
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr? {
        guard case .member(let base, let method) = callee, args.count == 1 else { return nil }
        let arg = args[0]
        if method == "hash", let recvTy = inferSugarType(base, env: env, ctx: ctx) {
            let hasherExpr: Expr =
                if case .mutExpr(let inner) = arg.value { inner } else { arg.value }
            return lowerPrimitiveCombine(hasher: hasherExpr, value: base, valueType: recvTy, ctx: &ctx)
        }
        if method == "combine", arg.label == nil,
            let recvTy = inferSugarType(base, env: env, ctx: ctx),
            nominalTypeName(recvTy) == "Hasher"
        {
            let valTy = inferSugarType(arg.value, env: env, ctx: ctx) ?? .u64
            if let tn = nominalTypeName(valTy), ctx.hasMethod(tn, "hash") {
                return .call(
                    callee: .member(base: arg.value, name: "hash"),
                    genericArgs: [],
                    args: [CallArg(label: "into", mode: .mut, value: .mutExpr(base))]
                )
            }
            return lowerPrimitiveCombine(hasher: base, value: arg.value, valueType: valTy, ctx: &ctx)
        }
        return nil
    }

    private static func lowerPrimitiveCombine(
        hasher: Expr,
        value: Expr,
        valueType: AlType,
        ctx: inout SugarRewriteContext
    ) -> Expr? {
        let u64Ty = TypeExpr.named(name: "u64", args: [])
        switch valueType.unwrappedSecret {
            case .u64:
                return makeCombineCall(hasher: hasher, method: "combineU64", arg: value)
            case .i64:
                return makeCombineCall(hasher: hasher, method: "combineI64", arg: value)
            case .u32:
                return makeCombineCall(hasher: hasher, method: "combineU32", arg: value)
            case .i32:
                return makeCombineCall(hasher: hasher, method: "combineI32", arg: value)
            case .u16:
                return makeCombineCall(hasher: hasher, method: "combineU64", arg: .cast(value, u64Ty))
            case .u8:
                return makeCombineCall(hasher: hasher, method: "combineU8", arg: value)
            case .usize:
                return makeCombineCall(hasher: hasher, method: "combineUsize", arg: value)
            case .bool:
                return makeCombineCall(hasher: hasher, method: "combineBool", arg: value)
            case .u128, .i128:
                let tmp = ctx.freshTemp("h128")
                ctx.pendingPreStmts.append(.letBind(name: tmp, type: nil, value: value))
                let lo = Expr.cast(.ident(tmp), u64Ty)
                let hi = Expr.cast(.binary(.shr, .ident(tmp), .intLit(64)), u64Ty)
                ctx.pendingPreStmts.append(.expr(makeCombineCall(hasher: hasher, method: "combineU64", arg: lo)))
                return makeCombineCall(hasher: hasher, method: "combineU64", arg: hi)
            case .span(.u8):
                return makeCombineCall(hasher: hasher, method: "combineBytes", arg: value)
            default:
                return nil
        }
    }

    private static func makeCombineCall(hasher: Expr, method: String, arg: Expr) -> Expr {
        .call(
            callee: .member(base: hasher, name: method),
            genericArgs: [],
            args: [CallArg(label: nil, mode: .borrow, value: arg)]
        )
    }
}
