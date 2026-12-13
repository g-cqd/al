internal import AlParse

extension Checker {
    struct BindingRewriteSpec {
        let name: String
        let ty: TypeExpr?
        let val: Expr
        let isVar: Bool
    }

    static func rewriteBindingWithLiteralSugar(
        _ spec: BindingRewriteSpec,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let makeBind: (TypeExpr?, Expr) -> Stmt = { ty, expr in
            spec.isVar
                ? .varBind(name: spec.name, type: ty, value: expr) : .letBind(name: spec.name, type: ty, value: expr)
        }
        if case .range(let lo, let hi, let inc) = spec.val {
            let rLo = rewriteExprSugar(lo, env: env, ctx: &ctx)
            let rHi = rewriteExprSugar(hi, env: env, ctx: &ctx)
            ctx.flushPreStmts(into: &out)
            ctx.rangeBindings[spec.name] = RangeBinding(start: rLo, end: rHi, inclusive: inc)
            env[spec.name] = .usize
            out.append(makeBind(spec.ty, .range(start: rLo, end: rHi, inclusive: inc)))
            return
        }
        if case .arrayLit(let elems) = spec.val,
            let ty = spec.ty, case .named(let tn, let tArgs) = ty, tn == "Array", !tArgs.isEmpty
        {
            let arrInit = Expr.call(
                callee: .member(base: .genericType(name: "Array", args: tArgs), name: "empty"),
                genericArgs: [],
                args: []
            )
            let rewrittenElems = elems.map { rewriteExprSugar($0, env: env, ctx: &ctx) }
            ctx.flushPreStmts(into: &out)
            bindInferred(name: spec.name, type: ty, value: arrInit, env: &env, ctx: ctx)
            out.append(makeBind(ty, arrInit))
            for elem in rewrittenElems {
                let arg = CallArg(label: nil, mode: .borrow, value: elem)
                out.append(
                    .expr(.call(callee: .member(base: .ident(spec.name), name: "append"), genericArgs: [], args: [arg]))
                )
            }
            return
        }
        if case .dictLit(let entries) = spec.val {
            let dictArgs: [TypeExpr] =
                if let ty = spec.ty, case .named(let tn, let tArgs) = ty, tn == "Dictionary", tArgs.count == 2 {
                    tArgs
                } else {
                    [.named(name: "u64", args: []), .named(name: "u64", args: [])]
                }
            let dictInit = Expr.call(
                callee: .member(base: .genericType(name: "Dictionary", args: dictArgs), name: "empty"),
                genericArgs: [],
                args: []
            )
            let rewrittenEntries = entries.map {
                (rewriteExprSugar($0.key, env: env, ctx: &ctx), rewriteExprSugar($0.value, env: env, ctx: &ctx))
            }
            ctx.flushPreStmts(into: &out)
            let resolvedTy: TypeExpr = spec.ty ?? .named(name: "Dictionary", args: dictArgs)
            bindInferred(name: spec.name, type: resolvedTy, value: dictInit, env: &env, ctx: ctx)
            out.append(makeBind(resolvedTy, dictInit))
            for (k, v) in rewrittenEntries {
                let kArg = CallArg(label: nil, mode: .borrow, value: k)
                let vArg = CallArg(label: nil, mode: .borrow, value: v)
                out.append(
                    .expr(
                        .call(
                            callee: .member(base: .ident(spec.name), name: "set"),
                            genericArgs: [],
                            args: [kArg, vArg]
                        )
                    )
                )
            }
            return
        }
        let rv = rewriteExprSugar(spec.val, env: env, ctx: &ctx)
        ctx.flushPreStmts(into: &out)
        bindInferred(name: spec.name, type: spec.ty, value: rv, env: &env, ctx: ctx)
        out.append(makeBind(spec.ty, rv))
    }

    static func lowerArrayLitToStackSpan(
        _ elems: [Expr],
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let rewritten = elems.map { rewriteExprSugar($0, env: env, ctx: &ctx) }
        let elemTy: AlType = rewritten.first.flatMap { inferSugarType($0, env: env, ctx: ctx) } ?? .u64
        let allocMethod = stackBufAllocMethod(for: elemTy == .i64 ? .u64 : elemTy)
        let tmpName = ctx.freshTemp("arr")
        let allocCall = Expr.call(
            callee: .member(base: .ident("StackBuf"), name: allocMethod),
            genericArgs: [],
            args: [CallArg(label: nil, mode: .borrow, value: .intLit(Int64(rewritten.count)))]
        )
        ctx.pendingPreStmts.append(.varBind(name: tmpName, type: nil, value: allocCall))
        for (idx, val) in rewritten.enumerated() {
            ctx.pendingPreStmts.append(.indexAssign(target: tmpName, index: .intLit(Int64(idx)), value: val))
        }
        return .ident(tmpName)
    }

    static func lowerDictLitExpr(
        _ entries: [DictEntry],
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let tmpName = ctx.freshTemp("dict")
        let u64Ty = TypeExpr.named(name: "u64", args: [])
        let dictInit = Expr.call(
            callee: .member(base: .genericType(name: "Dictionary", args: [u64Ty, u64Ty]), name: "empty"),
            genericArgs: [],
            args: []
        )
        ctx.pendingPreStmts.append(.varBind(name: tmpName, type: nil, value: dictInit))
        for entry in entries {
            let kArg = CallArg(label: nil, mode: .borrow, value: rewriteExprSugar(entry.key, env: env, ctx: &ctx))
            let vArg = CallArg(label: nil, mode: .borrow, value: rewriteExprSugar(entry.value, env: env, ctx: &ctx))
            ctx.pendingPreStmts.append(
                .expr(.call(callee: .member(base: .ident(tmpName), name: "set"), genericArgs: [], args: [kArg, vArg]))
            )
        }
        return .ident(tmpName)
    }
}
