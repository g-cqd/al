internal import AlParse

extension Checker {
    struct BindingRewriteSpec {
        let name: String
        let ty: TypeExpr?
        let val: Expr
        let isVar: Bool
    }

    private static func targetBaseExpr(from ty: TypeExpr) -> (typeName: String, baseExpr: Expr)? {
        guard case .named(let name, let args) = ty else { return nil }
        if args.isEmpty {
            return (name, .ident(name))
        }
        guard let specName = specializedStructName(name, args: args) else { return nil }
        return (specName, .genericType(name: name, args: args))
    }

    /// Rewrites scalar or span-based `ExpressibleBy*Literal` expressions (`Integer`, `Float`, `Boolean`,
    /// `String`, or `from_array_literal` value structs) when the expected target type implements the protocol.
    static func rewriteScalarOrSpanLiteralForTarget(
        _ expr: Expr,
        targetType: AlType,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr? {
        guard let tn = nominalTypeName(targetType) else { return nil }
        return rewriteScalarOrSpanLiteralForTypeName(expr, typeName: tn, baseExpr: .ident(tn), env: env, ctx: &ctx)
    }

    private static func rewriteScalarOrSpanLiteralForTypeName(
        _ expr: Expr,
        typeName: String,
        baseExpr: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr? {
        switch expr {
            case .intLit, .unary(.neg, .intLit):
                guard ctx.hasMethod(typeName, "from_integer_literal") else { return nil }
                return .call(
                    callee: .member(base: baseExpr, name: "from_integer_literal"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: expr)]
                )
            case .floatLit, .unary(.neg, .floatLit):
                guard ctx.hasMethod(typeName, "from_float_literal") else { return nil }
                return .call(
                    callee: .member(base: baseExpr, name: "from_float_literal"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: expr)]
                )
            case .boolLit:
                guard ctx.hasMethod(typeName, "from_boolean_literal") else { return nil }
                return .call(
                    callee: .member(base: baseExpr, name: "from_boolean_literal"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: expr)]
                )
            case .stringLit:
                guard ctx.hasMethod(typeName, "from_string_literal") else { return nil }
                return .call(
                    callee: .member(base: baseExpr, name: "from_string_literal"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: expr)]
                )
            case .arrayLit(let elems):
                guard ctx.hasMethod(typeName, "from_array_literal") else { return nil }
                let spanExpr = lowerArrayLitToStackSpan(elems, env: env, ctx: &ctx)
                return .call(
                    callee: .member(base: baseExpr, name: "from_array_literal"),
                    genericArgs: [],
                    args: [CallArg(label: nil, mode: .borrow, value: spanExpr)]
                )
            default:
                return nil
        }
    }

    static func rewriteBindingWithLiteralSugar(
        _ spec: BindingRewriteSpec,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let makeBind: (TypeExpr?, Expr) -> Stmt = { ty, expr in
            spec.isVar
                ? .varBind(name: spec.name, type: ty, value: expr)
                : .letBind(name: spec.name, type: ty, value: expr)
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
        if tryEmitTypedSpanArrayLiteral(spec, env: &env, ctx: &ctx, into: &out) {
            return
        }
        if let ty = spec.ty, let target = targetBaseExpr(from: ty) {
            if let litCall = rewriteScalarOrSpanLiteralForTypeName(
                spec.val,
                typeName: target.typeName,
                baseExpr: target.baseExpr,
                env: env,
                ctx: &ctx
            ) {
                ctx.flushPreStmts(into: &out)
                bindInferred(name: spec.name, type: ty, value: litCall, env: &env, ctx: ctx)
                out.append(makeBind(ty, litCall))
                return
            }
            if case .arrayLit(let elems) = spec.val,
                ctx.hasMethod(target.typeName, "empty"),
                ctx.hasMethod(target.typeName, "append")
            {
                emitArrayLiteralBuilder(spec, baseExpr: target.baseExpr, elems: elems, env: &env, ctx: &ctx, into: &out)
                return
            }
            if case .dictLit(let entries) = spec.val,
                ctx.hasMethod(target.typeName, "empty"),
                ctx.hasMethod(target.typeName, "set")
            {
                emitDictLiteralBuilder(
                    spec,
                    target: (ty, target.baseExpr),
                    entries: entries,
                    env: &env,
                    ctx: &ctx,
                    into: &out
                )
                return
            }
        }
        if case .dictLit(let entries) = spec.val {
            let u64Ty = TypeExpr.named(name: "u64", args: [])
            let defaultTy = TypeExpr.named(name: "Dictionary", args: [u64Ty, u64Ty])
            let baseExpr = Expr.genericType(name: "Dictionary", args: [u64Ty, u64Ty])
            emitDictLiteralBuilder(
                spec,
                target: (spec.ty ?? defaultTy, baseExpr),
                entries: entries,
                env: &env,
                ctx: &ctx,
                into: &out
            )
            return
        }
        let rv = rewriteExprSugar(spec.val, env: env, ctx: &ctx)
        ctx.flushPreStmts(into: &out)
        bindInferred(name: spec.name, type: spec.ty, value: rv, env: &env, ctx: ctx)
        out.append(makeBind(spec.ty, rv))
    }

    private static func tryEmitTypedSpanArrayLiteral(
        _ spec: BindingRewriteSpec,
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) -> Bool {
        guard let ty = spec.ty, case .named(let typeName, let args) = ty,
            typeName == "Span", let elemTyExpr = args.first,
            case .arrayLit(let elems) = spec.val, !elems.isEmpty
        else { return false }
        var unusedDiags: [CheckDiagnostic] = []
        let elemAlTy = resolveType(
            elemTyExpr,
            linearTypes: ctx.linearTypes,
            enumNames: ctx.enumNames,
            fn: "",
            into: &unusedDiags
        )
        let allocCall = Expr.call(
            callee: .member(base: .ident("StackBuf"), name: stackBufAllocMethod(for: elemAlTy)),
            genericArgs: [],
            args: [CallArg(label: nil, mode: .borrow, value: .intLit(Int64(elems.count)))]
        )
        let rewrittenElems = elems.map { rewriteExprSugar($0, env: env, ctx: &ctx) }
        ctx.flushPreStmts(into: &out)
        env[spec.name] = .span(elemAlTy)
        let targetName = spec.isVar ? spec.name : ctx.freshTemp("span")
        out.append(.varBind(name: targetName, type: ty, value: allocCall))
        for (idx, val) in rewrittenElems.enumerated() {
            out.append(.indexAssign(target: targetName, index: .intLit(Int64(idx)), value: val))
        }
        if !spec.isVar {
            out.append(.letBind(name: spec.name, type: ty, value: .ident(targetName)))
        }
        return true
    }

    private static func emitArrayLiteralBuilder(
        _ spec: BindingRewriteSpec,
        baseExpr: Expr,
        elems: [Expr],
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let arrInit = Expr.call(callee: .member(base: baseExpr, name: "empty"), genericArgs: [], args: [])
        let rewrittenElems = elems.map { rewriteExprSugar($0, env: env, ctx: &ctx) }
        ctx.flushPreStmts(into: &out)
        bindInferred(name: spec.name, type: spec.ty, value: arrInit, env: &env, ctx: ctx)
        out.append(
            spec.isVar
                ? .varBind(name: spec.name, type: spec.ty, value: arrInit)
                : .letBind(name: spec.name, type: spec.ty, value: arrInit)
        )
        for elem in rewrittenElems {
            let arg = CallArg(label: nil, mode: .borrow, value: elem)
            out.append(
                .expr(.call(callee: .member(base: .ident(spec.name), name: "append"), genericArgs: [], args: [arg]))
            )
        }
    }

    private static func emitDictLiteralBuilder(
        _ spec: BindingRewriteSpec,
        target: (resolvedTy: TypeExpr, baseExpr: Expr),
        entries: [DictEntry],
        env: inout [String: AlType],
        ctx: inout SugarRewriteContext,
        into out: inout [Stmt]
    ) {
        let dictInit = Expr.call(callee: .member(base: target.baseExpr, name: "empty"), genericArgs: [], args: [])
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
