internal import AlParse

extension Checker {
    static func desugarForIn(
        _ fi: ForInStmt,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        if case .ident(let rName) = fi.collection, let rng = ctx.rangeBindings[rName] {
            var loopEnv = env
            loopEnv[fi.binding] = .usize
            out.append(
                .forRange(
                    ForRangeStmt(
                        binding: fi.binding,
                        start: rng.start,
                        end: rng.end,
                        inclusive: rng.inclusive,
                        invariant: fi.invariant.map { rewriteExprSugar($0, env: loopEnv, ctx: &ctx) },
                        limit: fi.limit.map { rewriteExprSugar($0, env: env, ctx: &ctx) },
                        body: rewriteBlockSugar(fi.body, env: &loopEnv, ctx: &ctx)
                    )
                )
            )
            return
        }
        let rColl = rewriteExprSugar(fi.collection, env: env, ctx: &ctx)
        ctx.flushPreStmts(into: &out)
        let collTy = inferSugarType(rColl, env: env, ctx: ctx)
        let collExpr: Expr
        if case .ident = rColl {
            collExpr = rColl
        } else {
            let tmpColl = ctx.freshTemp("seq")
            if let collTy { env[tmpColl] = collTy }
            // A string literal iterates as its bytes: bind it as `Span<u8>` so the loop keeps its length.
            let tmpTy: TypeExpr? =
                if case .stringLit = rColl {
                    .named(name: "Span", args: [.named(name: "u8", args: [])])
                } else {
                    nil
                }
            out.append(.letBind(name: tmpColl, type: tmpTy, value: rColl))
            collExpr = .ident(tmpColl)
        }
        if let collTy, let tn = nominalTypeName(collTy),
            !ctx.hasMethod(tn, "count"),
            ctx.hasMethod(tn, "makeIterator")
        {
            desugarSequenceForIn(fi, typeName: tn, collExpr: collExpr, env: &env, ctx: &ctx, into: &out)
            return
        }
        desugarIndexedForIn(fi, collTy: collTy, collExpr: collExpr, env: env, ctx: &ctx, into: &out)
    }

    private static func desugarSequenceForIn(
        _ fi: ForInStmt,
        typeName: String,
        collExpr: Expr,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let itName = ctx.freshTemp("it")
        let mkCall = ctx.makeMethodCall(typeName: typeName, method: "makeIterator", receiver: collExpr, args: [])
        let itTy = ctx.fnSigs["\(typeName).makeIterator"]?.returnType
        if let itTy { env[itName] = itTy }
        out.append(.varBind(name: itName, type: nil, value: mkCall))
        let itTypeName = itTy.flatMap(nominalTypeName) ?? ""
        let condExpr = ctx.makeMethodCall(typeName: itTypeName, method: "hasNext", receiver: .ident(itName), args: [])
        let nextExpr = ctx.makeMethodCall(typeName: itTypeName, method: "next", receiver: .ident(itName), args: [])
        var loopEnv = env
        if let nextTy = ctx.fnSigs["\(itTypeName).next"]?.returnType { loopEnv[fi.binding] = nextTy }
        let rewrittenBody = rewriteBlockSugar(fi.body, env: &loopEnv, ctx: &ctx)
        let mergedBody = BlockExpr(
            statements: [.letBind(name: fi.binding, type: nil, value: nextExpr)] + rewrittenBody.statements,
            trailingExpr: rewrittenBody.trailingExpr
        )
        out.append(
            .forCond(
                ForCondStmt(
                    cond: condExpr,
                    invariant: fi.invariant.map { rewriteExprSugar($0, env: loopEnv, ctx: &ctx) },
                    limit: fi.limit.map { rewriteExprSugar($0, env: env, ctx: &ctx) },
                    body: mergedBody
                )
            )
        )
    }

    private static func desugarIndexedForIn(
        _ fi: ForInStmt,
        collTy: AlType?,
        collExpr: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let idxName = ctx.freshTemp("idx")
        let endExpr: Expr
        let elemExpr: Expr
        let elemTy: AlType?
        if let collTy, let tn = nominalTypeName(collTy), ctx.hasMethod(tn, "count") {
            endExpr = ctx.makeMethodCall(typeName: tn, method: "count", receiver: collExpr, args: [])
            let getter = ctx.hasMethod(tn, "elem_at") ? "elem_at" : "op_subscript"
            elemExpr = ctx.makeMethodCall(
                typeName: tn,
                method: getter,
                receiver: collExpr,
                args: [CallArg(label: nil, mode: .borrow, value: .ident(idxName))]
            )
            elemTy = ctx.fnSigs["\(tn).\(getter)"]?.returnType
        } else {
            endExpr = .member(base: collExpr, name: "count")
            elemExpr = .index(base: collExpr, index: .ident(idxName))
            if case .span(let e)? = collTy?.unwrappedSecret { elemTy = e } else { elemTy = nil }
        }
        var loopEnv = env
        loopEnv[idxName] = .usize
        if let elemTy { loopEnv[fi.binding] = elemTy }
        let rewrittenBody = rewriteBlockSugar(fi.body, env: &loopEnv, ctx: &ctx)
        let mergedBody = BlockExpr(
            statements: [.letBind(name: fi.binding, type: nil, value: elemExpr)] + rewrittenBody.statements,
            trailingExpr: rewrittenBody.trailingExpr
        )
        out.append(
            .forRange(
                ForRangeStmt(
                    binding: idxName,
                    start: .intLit(0),
                    end: endExpr,
                    inclusive: false,
                    invariant: fi.invariant.map { rewriteExprSugar($0, env: loopEnv, ctx: &ctx) },
                    limit: fi.limit.map { rewriteExprSugar($0, env: env, ctx: &ctx) },
                    body: mergedBody
                )
            )
        )
    }
}
