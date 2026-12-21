internal import AlParse

extension Checker {
    static func rewriteUnarySugar(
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
    static func packVariadicCallArgs(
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

    static func rewriteCustomBinaryOp(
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
