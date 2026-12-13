internal import AlParse

extension Checker {
    private static func operatorMethodName(_ op: BinaryOp) -> String? {
        switch op {
            case .eq:
                "op_eq"
            case .ne:
                "op_ne"
            case .lt:
                "op_lt"
            case .le:
                "op_le"
            case .gt:
                "op_gt"
            case .ge:
                "op_ge"
            case .add:
                "op_add"
            case .sub:
                "op_sub"
            case .mul:
                "op_mul"
            case .div:
                "op_div"
            case .mod:
                "op_rem"
            case .bitAnd:
                "op_bitand"
            case .bitOr:
                "op_bitor"
            case .bitXor:
                "op_bitxor"
            default:
                nil
        }
    }

    static func stackBufAllocMethod(for elemType: AlType) -> String {
        switch elemType.unwrappedSecret {
            case .u8, .bool:
                "alloc"
            case .u32, .i32:
                "alloc_u32"
            case .i64:
                "alloc_i64"
            case .f32:
                "alloc_f32"
            case .f64:
                "alloc_f64"
            default:
                "alloc_u64"
        }
    }

    static func nominalTypeName(_ ty: AlType) -> String? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n), .enumType(let n):
                n
            default:
                nil
        }
    }

    static func inferSugarType(_ expr: Expr, env: [String: AlType], ctx: SugarRewriteContext) -> AlType? {
        switch expr {
            case .ident(let name):
                return env[name]
            case .intLit:
                return .i64
            case .floatLit:
                return .f64
            case .boolLit:
                return .bool
            case .charLit:
                return .u8
            case .stringLit:
                return .span(.u8)
            case .arrayLit(let elems):
                if let first = elems.first, let et = inferSugarType(first, env: env, ctx: ctx) { return .span(et) }
                return .span(.u64)
            case .dictLit:
                return .linear("Dictionary__u64__u64")
            case .range:
                return .usize
            case .member(let base, let field):
                return inferMemberSugarType(base: base, field: field, env: env, ctx: ctx)
            case .index(let base, _):
                guard let bt = inferSugarType(base, env: env, ctx: ctx) else { return nil }
                if case .span(let elem) = bt.unwrappedSecret { return elem }
                if let tn = nominalTypeName(bt) { return ctx.fnSigs["\(tn).op_subscript"]?.returnType }
                return nil
            case .slice(let base, _, _, _):
                guard let bt = inferSugarType(base, env: env, ctx: ctx) else { return nil }
                if case .span(let elem) = bt.unwrappedSecret { return .span(elem) }
                if let tn = nominalTypeName(bt) { return ctx.fnSigs["\(tn).slice"]?.returnType }
                return nil
            case .call(let callee, _, _):
                return inferCallSugarType(callee: callee, env: env, ctx: ctx)
            case .cast(_, let ty):
                var d: [CheckDiagnostic] = []
                return resolveType(ty, linearTypes: ctx.linearTypes, enumNames: ctx.enumNames, fn: "", into: &d)
            case .tryExpr(let inner), .tryPropagate(let inner), .moveExpr(let inner), .mutExpr(let inner),
                .awaitExpr(let inner):
                return inferSugarType(inner, env: env, ctx: ctx)
            default:
                return nil
        }
    }

    private static func inferMemberSugarType(
        base: Expr,
        field: String,
        env: [String: AlType],
        ctx: SugarRewriteContext
    ) -> AlType? {
        guard let bt = inferSugarType(base, env: env, ctx: ctx) else { return nil }
        if field == "len" { return .usize }
        if let tn = nominalTypeName(bt), let layout = ctx.structLayouts[tn],
            let f = layout.fields.first(where: { $0.name == field })
        {
            return f.type
        }
        return nil
    }

    private static func inferCallSugarType(callee: Expr, env: [String: AlType], ctx: SugarRewriteContext) -> AlType? {
        switch callee {
            case .ident(let fnName):
                if ctx.structLayouts[fnName] != nil {
                    return ctx.linearTypes.contains(fnName) ? .linear(fnName) : .structType(fnName)
                }
                return ctx.fnSigs[fnName]?.returnType
            case .member(.ident(let base), let method):
                if base == "StackBuf" {
                    return inferStackBufType(method)
                }
                if let bt = env[base], let tn = nominalTypeName(bt), let sig = ctx.fnSigs["\(tn).\(method)"] {
                    return sig.returnType
                }
                return ctx.fnSigs["\(base).\(method)"]?.returnType
            case .member(.genericType(let baseName, let gArgs), let method):
                if let spec = specializedStructName(baseName, args: gArgs),
                    let sig = ctx.fnSigs["\(spec).\(method)"]
                {
                    return sig.returnType
                }
                return ctx.fnSigs["\(baseName).\(method)"]?.returnType
            case .member(let base, let method):
                if let bt = inferSugarType(base, env: env, ctx: ctx), let tn = nominalTypeName(bt) {
                    return ctx.fnSigs["\(tn).\(method)"]?.returnType
                }
                return nil
            default:
                return nil
        }
    }

    private static func inferStackBufType(_ method: String) -> AlType {
        switch method {
            case "alloc_u32":
                .span(.u32)
            case "alloc_u64":
                .span(.u64)
            case "alloc_i64":
                .span(.i64)
            case "alloc_f32":
                .span(.f32)
            case "alloc_f64":
                .span(.f64)
            default:
                .span(.u8)
        }
    }

    static func rewriteExprSugar(
        _ expr: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        switch expr {
            case .intLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .keyPath, .genericType:
                return expr
            case .arrayLit(let elems):
                return lowerArrayLitToStackSpan(elems, env: env, ctx: &ctx)
            case .dictLit(let entries):
                return lowerDictLitExpr(entries, env: env, ctx: &ctx)
            case .range(let start, let end, let inc):
                return .range(
                    start: rewriteExprSugar(start, env: env, ctx: &ctx),
                    end: rewriteExprSugar(end, env: env, ctx: &ctx),
                    inclusive: inc
                )
            case .contextualInit(let args):
                return .contextualInit(rewriteCallArgs(args, env: env, ctx: &ctx))
            case .contextualMember(let n, let args):
                return .contextualMember(name: n, args: args.map { rewriteCallArgs($0, env: env, ctx: &ctx) })
            case .member(let base, let name):
                return rewriteMemberSugar(base: base, name: name, env: env, ctx: &ctx)
            case .index(let base, let idx):
                return rewriteIndexSugar(base: base, idx: idx, env: env, ctx: &ctx)
            case .slice(let base, let start, let end, let inclusive):
                return rewriteSliceSugar(base: base, start: start, end: end, inclusive: inclusive, env: env, ctx: &ctx)
            case .call(let callee, let genArgs, let args):
                let rCallee = rewriteExprSugar(callee, env: env, ctx: &ctx)
                let rArgs = rewriteCallArgs(args, env: env, ctx: &ctx)
                let finalArgs = packVariadicCallArgs(callee: rCallee, args: rArgs, env: env, ctx: &ctx)
                return .call(callee: rCallee, genericArgs: genArgs, args: finalArgs)
            case .closure(let params, let body):
                var cEnv = env
                return .closure(params: params, body: rewriteBlockSugar(body, env: &cEnv, ctx: &ctx))
            case .unary(let op, let inner):
                return rewriteUnarySugar(op: op, inner: inner, env: env, ctx: &ctx)
            case .binary(let op, let lhs, let rhs):
                let rl0 = rewriteExprSugar(lhs, env: env, ctx: &ctx)
                let rr0 = rewriteExprSugar(rhs, env: env, ctx: &ctx)
                var rl = rl0
                var rr = rr0
                if let lt = inferSugarType(rl0, env: env, ctx: ctx),
                    let coercedR = rewriteScalarOrSpanLiteralForTarget(rhs, targetType: lt, env: env, ctx: &ctx)
                {
                    rr = coercedR
                } else if let rt = inferSugarType(rr0, env: env, ctx: ctx),
                    let coercedL = rewriteScalarOrSpanLiteralForTarget(lhs, targetType: rt, env: env, ctx: &ctx)
                {
                    rl = coercedL
                }
                return rewriteCustomBinaryOp(op: op, lhs: rl, rhs: rr, env: env, ctx: ctx) ?? .binary(op, rl, rr)
            case .cast(let inner, let ty):
                return .cast(rewriteExprSugar(inner, env: env, ctx: &ctx), ty)
            default:
                return rewriteControlOrWrapperExpr(expr, env: env, ctx: &ctx)
        }
    }

    private static func rewriteControlOrWrapperExpr(
        _ expr: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        switch expr {
            case .ifExpr(let cond, let tb, let eb):
                var tEnv = env
                var eEnv = env
                return .ifExpr(
                    cond: rewriteExprSugar(cond, env: env, ctx: &ctx),
                    thenBranch: rewriteBlockSugar(tb, env: &tEnv, ctx: &ctx),
                    elseBranch: eb.map { rewriteBlockSugar($0, env: &eEnv, ctx: &ctx) }
                )
            case .switchExpr(let subj, let arms):
                let rs = rewriteExprSugar(subj, env: env, ctx: &ctx)
                let newArms = arms.map { arm -> SwitchArm in
                    var aEnv = env
                    return SwitchArm(
                        patterns: arm.patterns,
                        guardExpr: arm.guardExpr.map { rewriteExprSugar($0, env: aEnv, ctx: &ctx) },
                        isDefault: arm.isDefault,
                        body: rewriteBlockSugar(arm.body, env: &aEnv, ctx: &ctx)
                    )
                }
                return .switchExpr(subject: rs, arms: newArms)
            case .block(let b):
                var bEnv = env
                return .block(rewriteBlockSugar(b, env: &bEnv, ctx: &ctx))
            case .moveExpr(let i):
                return .moveExpr(rewriteExprSugar(i, env: env, ctx: &ctx))
            case .mutExpr(let i):
                return .mutExpr(rewriteExprSugar(i, env: env, ctx: &ctx))
            case .awaitExpr(let i):
                return .awaitExpr(rewriteExprSugar(i, env: env, ctx: &ctx))
            case .tryExpr(let i):
                return .tryExpr(rewriteExprSugar(i, env: env, ctx: &ctx))
            case .tryPropagate(let i):
                return .tryPropagate(rewriteExprSugar(i, env: env, ctx: &ctx))
            case .doCatch(let body, let binding, let catchBody):
                var bEnv = env
                var cEnv = env
                return .doCatch(
                    body: rewriteBlockSugar(body, env: &bEnv, ctx: &ctx),
                    errorBinding: binding,
                    catchBody: rewriteBlockSugar(catchBody, env: &cEnv, ctx: &ctx)
                )
            default:
                return expr
        }
    }

    private static func rewriteCallArgs(
        _ args: [CallArg],
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> [CallArg] {
        let savedRet = ctx.currentReturnType
        ctx.currentReturnType = nil
        defer { ctx.currentReturnType = savedRet }
        return args.map {
            CallArg(
                label: $0.label,
                mode: $0.mode,
                value: rewriteExprSugar($0.value, env: env, ctx: &ctx),
                isSpread: $0.isSpread
            )
        }
    }

    private static func rewriteMemberSugar(
        base: Expr,
        name: String,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let rb = rewriteExprSugar(base, env: env, ctx: &ctx)
        if case .ident(let rName) = rb, let rng = ctx.rangeBindings[rName] {
            if name == "start" { return rng.start }
            if name == "end" { return rng.end }
            if name == "len" {
                let effHi = rng.inclusive ? Expr.binary(.add, rng.end, .intLit(1)) : rng.end
                return .binary(.sub, effHi, rng.start)
            }
        }
        if name.hasPrefix("__al_field_"),
            let fieldIdx = Int(name.dropFirst("__al_field_".count)),
            let bt = inferSugarType(rb, env: env, ctx: ctx),
            let tn = nominalTypeName(bt),
            let layout = ctx.structLayouts[tn],
            fieldIdx >= 0, fieldIdx < layout.fields.count
        {
            return .member(base: rb, name: layout.fields[fieldIdx].name)
        }
        if name == "len",
            let bt = inferSugarType(rb, env: env, ctx: ctx),
            let tn = nominalTypeName(bt),
            !(ctx.structLayouts[tn]?.fields.contains(where: { $0.name == "len" }) ?? false),
            ctx.hasMethod(tn, "count")
        {
            return ctx.makeMethodCall(typeName: tn, method: "count", receiver: rb, args: [])
        }
        return .member(base: rb, name: name)
    }

    private static func rewriteIndexSugar(
        base: Expr,
        idx: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let rb = rewriteExprSugar(base, env: env, ctx: &ctx)
        if case .ident(let rName) = idx, let rng = ctx.rangeBindings[rName] {
            return rewriteSliceSugar(
                base: rb,
                start: rng.start,
                end: rng.end,
                inclusive: rng.inclusive,
                env: env,
                ctx: &ctx
            )
        }
        let ri = rewriteExprSugar(idx, env: env, ctx: &ctx)
        if let bt = inferSugarType(rb, env: env, ctx: ctx),
            let tn = nominalTypeName(bt), ctx.hasMethod(tn, "op_subscript")
        {
            return ctx.makeMethodCall(
                typeName: tn,
                method: "op_subscript",
                receiver: rb,
                args: [CallArg(label: nil, mode: .borrow, value: ri)]
            )
        }
        return .index(base: rb, index: ri)
    }

    private static func rewriteSliceSugar(
        base: Expr,
        start: Expr?,
        end: Expr?,
        inclusive: Bool,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let rb = rewriteExprSugar(base, env: env, ctx: &ctx)
        let rs = start.map { rewriteExprSugar($0, env: env, ctx: &ctx) }
        let re = end.map { rewriteExprSugar($0, env: env, ctx: &ctx) }
        if let bt = inferSugarType(rb, env: env, ctx: ctx),
            let tn = nominalTypeName(bt), ctx.hasMethod(tn, "slice")
        {
            let loExpr = rs ?? .intLit(0)
            let rawHi =
                re
                ?? (ctx.hasMethod(tn, "count")
                    ? ctx.makeMethodCall(typeName: tn, method: "count", receiver: rb, args: [])
                    : .member(base: rb, name: "len"))
            let hiExpr = inclusive ? .binary(.add, rawHi, .intLit(1)) : rawHi
            let startArg = CallArg(label: "start", mode: .borrow, value: loExpr)
            let endArg = CallArg(label: "end", mode: .borrow, value: hiExpr)
            return ctx.makeMethodCall(typeName: tn, method: "slice", receiver: rb, args: [startArg, endArg])
        }
        return .slice(base: rb, start: rs, end: re, inclusive: inclusive)
    }

    private static func rewriteUnarySugar(
        op: UnaryOp,
        inner: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let ri = rewriteExprSugar(inner, env: env, ctx: &ctx)
        if let it = inferSugarType(ri, env: env, ctx: ctx), let tn = nominalTypeName(it) {
            let uname: String =
                switch op {
                    case .neg:
                        "op_neg"
                    case .not:
                        "op_not"
                    case .bitNot:
                        "op_bitnot"
                }
            if ctx.hasMethod(tn, uname) {
                return ctx.makeMethodCall(typeName: tn, method: uname, receiver: ri, args: [])
            }
        }
        return .unary(op, ri)
    }

    /// Resolves variadic call sites (`f(a, ...span)` zero-copy spread or `f(a, v0, v1)` zero-alloc `StackBuf`).
    private static func packVariadicCallArgs(
        callee: Expr,
        args: [CallArg],
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> [CallArg] {
        let key: String? =
            switch callee {
                case .ident(let fnName):
                    fnName
                case .member(.ident(let base), let method):
                    if let bt = env[base], let tn = nominalTypeName(bt) {
                        "\(tn).\(method)"
                    } else {
                        "\(base).\(method)"
                    }
                case .member(let base, let method):
                    if let bt = inferSugarType(base, env: env, ctx: ctx), let tn = nominalTypeName(bt) {
                        "\(tn).\(method)"
                    } else {
                        nil
                    }
                default:
                    nil
            }
        guard let key, let vinfo = ctx.variadicParams[key] else { return args }
        let vIdx = vinfo.paramIndex
        guard vIdx <= args.count else { return args }
        let prefixArgs = Array(args[0 ..< vIdx])
        let varArgs = Array(args[vIdx ..< args.count])

        if varArgs.count == 1, varArgs[0].isSpread {
            return prefixArgs + [CallArg(label: varArgs[0].label, mode: .borrow, value: varArgs[0].value)]
        }

        let bufName = ctx.freshTemp("vargs")
        let allocFn = stackBufAllocMethod(for: vinfo.elemType)
        let allocCall = Expr.call(
            callee: .member(base: .ident("StackBuf"), name: allocFn),
            genericArgs: [],
            args: [CallArg(label: nil, mode: .borrow, value: .intLit(Int64(varArgs.count)))]
        )
        ctx.pendingPreStmts.append(.varBind(name: bufName, type: nil, value: allocCall))
        for (i, varg) in varArgs.enumerated() {
            ctx.pendingPreStmts.append(.indexAssign(target: bufName, index: .intLit(Int64(i)), value: varg.value))
        }
        return prefixArgs + [CallArg(label: nil, mode: .borrow, value: .ident(bufName))]
    }

    private static func rewriteCustomBinaryOp(
        op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        env: [String: AlType],
        ctx: SugarRewriteContext
    ) -> Expr? {
        guard let lt = inferSugarType(lhs, env: env, ctx: ctx),
            let tn = nominalTypeName(lt),
            let primary = operatorMethodName(op)
        else { return nil }

        let rhsArg = [CallArg(label: nil, mode: .borrow, value: rhs)]
        if ctx.hasMethod(tn, primary) {
            return ctx.makeMethodCall(typeName: tn, method: primary, receiver: lhs, args: rhsArg)
        }
        switch op {
            case .ne where ctx.hasMethod(tn, "op_eq"):
                return .unary(.not, ctx.makeMethodCall(typeName: tn, method: "op_eq", receiver: lhs, args: rhsArg))
            case .le where ctx.hasMethod(tn, "op_lt") && ctx.hasMethod(tn, "op_eq"):
                return .binary(
                    .or,
                    ctx.makeMethodCall(typeName: tn, method: "op_lt", receiver: lhs, args: rhsArg),
                    ctx.makeMethodCall(typeName: tn, method: "op_eq", receiver: lhs, args: rhsArg)
                )
            case .gt where ctx.hasMethod(tn, "op_lt"):
                return ctx.makeMethodCall(
                    typeName: tn,
                    method: "op_lt",
                    receiver: rhs,
                    args: [CallArg(label: nil, mode: .borrow, value: lhs)]
                )
            case .ge where ctx.hasMethod(tn, "op_lt"):
                return .unary(.not, ctx.makeMethodCall(typeName: tn, method: "op_lt", receiver: lhs, args: rhsArg))
            default:
                return nil
        }
    }
}
