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

    static func rewriteExprSugar(
        _ expr: Expr,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        switch expr {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .stringLit, .ident, .keyPath, .genericType:
                return expr
            case .arrayLit(let elems):
                return lowerArrayLitToStackSpan(elems, env: env, ctx: &ctx)
            case .dictLit(let entries):
                return lowerDictLitExpr(entries, env: env, ctx: &ctx)
            case .tupleLit(let elems):
                return .tupleLit(
                    elems.map {
                        TupleExprElement(label: $0.label, value: rewriteExprSugar($0.value, env: env, ctx: &ctx))
                    }
                )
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
                return rewriteCallSugar(callee: callee, genArgs: genArgs, args: args, env: env, ctx: &ctx)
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

    static func rewriteCallArgs(
        _ args: [CallArg],
        paramTypes: [AlType]? = nil,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> [CallArg] {
        let savedRet = ctx.currentReturnType
        ctx.currentReturnType = nil
        defer { ctx.currentReturnType = savedRet }
        return args.enumerated()
            .map { idx, arg in
                // An array literal passed to a `Span<T>` parameter:
                // - Immutable (borrow) constant scalar literal -> stays `.arrayLit` for zero-cost `.rodata` global!
                // - Otherwise -> lowered to a stack span with that parameter's element type.
                let value: Expr =
                    if case .arrayLit(let elems) = arg.value, let paramTypes, idx < paramTypes.count,
                        case .span(let elem) = paramTypes[idx].unwrappedSecret
                    {
                        if arg.mode == .borrow, isConstScalarArrayLit(elems, elemType: elem) {
                            .arrayLit(elems)
                        } else {
                            lowerArrayLitToStackSpan(elems, elemType: elem, env: env, ctx: &ctx)
                        }
                    } else {
                        rewriteExprSugar(arg.value, env: env, ctx: &ctx)
                    }
                return CallArg(label: arg.label, mode: arg.mode, value: value, isSpread: arg.isSpread)
            }
    }

    private static func rewriteCallSugar(
        callee: Expr,
        genArgs: [TypeExpr],
        args: [CallArg],
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        if let (runtimeCallee, runtimeArgs) = runtimeMethodSpelling(callee: callee, args: args, env: env, ctx: ctx) {
            // Already an internal name: only its arguments still need rewriting.
            return .call(
                callee: runtimeCallee,
                genericArgs: genArgs,
                args: rewriteCallArgs(runtimeArgs, env: env, ctx: &ctx)
            )
        }
        if case .member(.ident("ConstantTime"), "select") = callee {
            let rArgs = rewriteCallArgs(args, env: env, ctx: &ctx)
            if let typed = rewriteConstantTimeSelect(genArgs: genArgs, args: rArgs, env: env, ctx: ctx) { return typed }
        }
        // Empty initializer sugar: `Array<u8>()`, `Dictionary<u64, u64>()`, `String()` -> `.empty()`
        if args.isEmpty {
            if case .ident(let tn) = callee, !genArgs.isEmpty,
                let spec = specializedStructName(tn, args: genArgs),
                ctx.hasMethod(spec, "empty")
            {
                let base = Expr.genericType(name: tn, args: genArgs)
                return .call(callee: .member(base: base, name: "empty"), genericArgs: [], args: [])
            }
            if case .ident(let tn) = callee, genArgs.isEmpty, ctx.hasMethod(tn, "empty") {
                return .call(callee: .member(base: .ident(tn), name: "empty"), genericArgs: [], args: [])
            }
            if case .genericType(let tn, let gArgs) = callee,
                let spec = specializedStructName(tn, args: gArgs),
                ctx.hasMethod(spec, "empty")
            {
                return .call(callee: .member(base: callee, name: "empty"), genericArgs: [], args: [])
            }
        }
        // Constructor sugar: `Array<u8>(capacity: 16)`, `[u8](capacity: 16)`, `String(capacity: 64)` -> `.create(...)`
        if args.contains(where: { $0.label != nil }),
            let ctorCall = tryRewriteCreateConstructorSugar(
                callee: callee,
                genArgs: genArgs,
                args: args,
                env: env,
                ctx: &ctx
            )
        {
            return ctorCall
        }
        // Keep static method callees (`Array<u8>.empty()`) from double-expanding in `rewriteMemberSugar`
        let rCallee: Expr =
            if case .member(let base, let name) = callee {
                .member(base: rewriteExprSugar(base, env: env, ctx: &ctx), name: name)
            } else {
                rewriteExprSugar(callee, env: env, ctx: &ctx)
            }
        let paramTypes = calleeParamTypes(rCallee, env: env, ctx: ctx)
        let rArgs = rewriteCallArgs(args, paramTypes: paramTypes, env: env, ctx: &ctx)
        if let loweredHash = tryRewriteHasherSugar(
            callee: rCallee,
            args: rArgs,
            env: env,
            ctx: &ctx
        ) {
            return loweredHash
        }
        let finalArgs = packVariadicCallArgs(callee: rCallee, args: rArgs, env: env, ctx: &ctx)
        return .call(callee: rCallee, genericArgs: genArgs, args: finalArgs)
    }

    /// Parameter types of a direct or static call's callee, when the signature is known. An instance call
    /// `recv.m(args)` lists `self` first in the signature; a static `Type.m(args)` does not.
    private static func calleeParamTypes(_ callee: Expr, env: [String: AlType], ctx: SugarRewriteContext) -> [AlType]? {
        switch callee {
            case .ident(let fnName):
                return ctx.fnSigs[fnName]?.params
            case .member(.ident(let base), let method):
                if let bt = env[base], let tn = nominalTypeName(bt) {
                    return ctx.fnSigs["\(tn).\(method)"].map { Array($0.params.dropFirst()) }
                }
                return ctx.fnSigs["\(base).\(method)"]?.params
            default:
                return nil
        }
    }

    private static func rewriteMemberSugar(
        base: Expr,
        name: String,
        env: [String: AlType],
        ctx: inout SugarRewriteContext
    ) -> Expr {
        let rb = rewriteExprSugar(base, env: env, ctx: &ctx)
        // Static computed property / zero-arg static property access: `Array<u8>.empty`, `String.empty`
        if case .genericType(let baseName, let gArgs) = rb,
            let spec = specializedStructName(baseName, args: gArgs)
        {
            if ctx.hasMethod(spec, "__get_\(name)") {
                return .call(callee: .member(base: rb, name: "__get_\(name)"), genericArgs: [], args: [])
            }
            if ctx.isStaticMethod(spec, name), ctx.fnSigs["\(spec).\(name)"]?.params.isEmpty == true {
                return .call(callee: .member(base: rb, name: name), genericArgs: [], args: [])
            }
        }
        if case .ident(let tn) = rb, ctx.structLayouts[tn] != nil || ctx.enumLayouts[tn] != nil {
            if ctx.hasMethod(tn, "__get_\(name)") {
                return .call(callee: .member(base: rb, name: "__get_\(name)"), genericArgs: [], args: [])
            }
            if ctx.isStaticMethod(tn, name), ctx.fnSigs["\(tn).\(name)"]?.params.isEmpty == true {
                return .call(callee: .member(base: rb, name: name), genericArgs: [], args: [])
            }
        }
        if case .ident(let rName) = rb, let rng = ctx.rangeBindings[rName] {
            if name == "start" { return rng.start }
            if name == "end" { return rng.end }
            if name == "count" {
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
        // Zero-arg computed instance property sugar: `arr.count`, `arr.isEmpty`, `arr.capacity`, `s.byteCount`
        if let bt = inferSugarType(rb, env: env, ctx: ctx),
            let tn = nominalTypeName(bt),
            !(ctx.structLayouts[tn]?.fields.contains(where: { $0.name == name }) ?? false),
            let sig = ctx.fnSigs["\(tn).\(name)"], !ctx.isStaticMethod(tn, name), sig.params.count == 1
        {
            return ctx.makeMethodCall(typeName: tn, method: name, receiver: rb, args: [])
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
                    : .member(base: rb, name: "count"))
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
