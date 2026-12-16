internal import AlParse

extension Checker {
    static func emitArrayLiteralBuilder(
        _ spec: BindingRewriteSpec,
        target: (typeName: String, baseExpr: Expr),
        elems: [Expr],
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let hasSpread = elems.contains {
            if case .spread = $0 { return true }
            return false
        }
        // Pre-size through `init(capacity:)` (or legacy `create(capacity:)`) unless it can throw.
        let presized = ctx.constructorName(target.typeName, labels: ["capacity"], legacy: "create")
        let canPresize =
            !elems.isEmpty && !hasSpread
            && presized.map { !(ctx.fnSigs["\(target.typeName).\($0)"]?.isThrows ?? false) } == true
        let emptyName = ctx.constructorName(target.typeName, labels: [], legacy: "empty") ?? "empty"
        let arrInit: Expr =
            if canPresize, let presized {
                .call(
                    callee: .member(base: target.baseExpr, name: presized),
                    genericArgs: [],
                    args: [CallArg(label: "capacity", mode: .borrow, value: .intLit(Int64(elems.count)))]
                )
            } else {
                .call(callee: .member(base: target.baseExpr, name: emptyName), genericArgs: [], args: [])
            }
        ctx.flushPreStmts(into: &out)
        bindInferred(name: spec.name, type: spec.ty, value: arrInit, env: &env, ctx: ctx)
        out.append(
            spec.isVar
                ? .varBind(name: spec.name, type: spec.ty, value: arrInit)
                : .letBind(name: spec.name, type: spec.ty, value: arrInit)
        )
        for elem in elems {
            if case .spread(let src) = elem {
                let itemVar = ctx.freshTemp("el")
                let appendStmt = Stmt.expr(
                    .call(
                        callee: .member(base: .ident(spec.name), name: "append"),
                        genericArgs: [],
                        args: [CallArg(label: nil, mode: .borrow, value: .ident(itemVar))]
                    )
                )
                let loop = ForInStmt(
                    binding: itemVar,
                    collection: src,
                    invariant: nil,
                    limit: nil,
                    body: BlockExpr(statements: [appendStmt], trailingExpr: nil)
                )
                desugarForIn(loop, env: &env, ctx: &ctx, into: &out)
            } else {
                let rElem = rewriteExprSugar(elem, env: env, ctx: &ctx)
                ctx.flushPreStmts(into: &out)
                let arg = CallArg(label: nil, mode: .borrow, value: rElem)
                out.append(
                    .expr(.call(callee: .member(base: .ident(spec.name), name: "append"), genericArgs: [], args: [arg]))
                )
            }
        }
    }

    static func emitDictLiteralBuilder(
        _ spec: BindingRewriteSpec,
        target: (resolvedTy: TypeExpr, baseExpr: Expr),
        entries: [DictEntry],
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let typeName: String =
            if case .named(let n, let gArgs) = target.resolvedTy {
                gArgs.isEmpty ? n : (specializedStructName(n, args: gArgs) ?? n)
            } else {
                ""
            }
        let emptyName = ctx.constructorName(typeName, labels: [], legacy: "empty") ?? "empty"
        let dictInit = Expr.call(callee: .member(base: target.baseExpr, name: emptyName), genericArgs: [], args: [])
        let rewrittenEntries = entries.map {
            (rewriteExprSugar($0.key, env: env, ctx: &ctx), rewriteExprSugar($0.value, env: env, ctx: &ctx))
        }
        ctx.flushPreStmts(into: &out)
        bindInferred(name: spec.name, type: target.resolvedTy, value: dictInit, env: &env, ctx: ctx)
        out.append(
            spec.isVar
                ? .varBind(name: spec.name, type: target.resolvedTy, value: dictInit)
                : .letBind(name: spec.name, type: target.resolvedTy, value: dictInit)
        )
        for (k, v) in rewrittenEntries {
            let kArg = CallArg(label: nil, mode: .borrow, value: k)
            let vArg = CallArg(label: nil, mode: .borrow, value: v)
            out.append(
                .expr(.call(callee: .member(base: .ident(spec.name), name: "set"), genericArgs: [], args: [kArg, vArg]))
            )
        }
    }

    /// Lowers `[a, b, c]` to a stack span; the element type comes from the expected `Span<T>` when there is one.
    static func lowerArrayLitToStackSpan(
        _ elems: [Expr],
        elemType expected: AlType? = nil,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let rewritten = elems.map { rewriteExprSugar($0, env: env, ctx: &ctx) }
        let elemTy: AlType =
            expected ?? rewritten.first.flatMap { inferSugarType($0, env: env, ctx: ctx) } ?? .u64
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
        let dictSpec = specializedStructName("Dictionary", args: [u64Ty, u64Ty]) ?? "Dictionary"
        let dictInit = Expr.call(
            callee: .member(
                base: .genericType(name: "Dictionary", args: [u64Ty, u64Ty]),
                name: ctx.constructorName(dictSpec, labels: [], legacy: "empty") ?? "empty"
            ),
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
