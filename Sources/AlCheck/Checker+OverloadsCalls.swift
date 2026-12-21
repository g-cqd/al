internal import AlParse

extension Checker {
    static func rewriteOverloadBinary(
        op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        ctx: OverloadRewriteCtx
    ) -> Expr {
        let isCmp = op == .eq || op == .ne || op == .lt || op == .le || op == .gt || op == .ge
        let rl0 = rewriteOverloadExpr(lhs, ctx: ctx, expectedType: nil)
        let rExpected: TypeExpr? =
            isCmp ? inferOverloadTypeName(rl0, ctx: ctx).map { .named(name: $0, args: []) } : nil
        let rr = rewriteOverloadExpr(rhs, ctx: ctx, expectedType: rExpected)
        if isCmp, case .contextualMember = rl0,
            let lExpected = inferOverloadTypeName(rr, ctx: ctx).map({ TypeExpr.named(name: $0, args: []) })
        {
            let rl = rewriteOverloadExpr(lhs, ctx: ctx, expectedType: lExpected)
            return .binary(op, rl, rr)
        }
        return .binary(op, rl0, rr)
    }

    static func resolveContextualMember(
        name: String,
        args: [CallArg]?,
        expectedType: TypeExpr?,
        ctx: OverloadRewriteCtx
    ) -> Expr {
        guard let expName = expectedType.flatMap(overloadTypeBaseName) else {
            return .contextualMember(name: name, args: args)
        }
        let target = Expr.member(base: .ident(expName), name: name)
        let rewritten = (args ?? [])
            .map {
                CallArg(
                    label: $0.label,
                    mode: $0.mode,
                    value: rewriteOverloadExpr($0.value, ctx: ctx, expectedType: nil)
                )
            }
        if ctx.table.enumCases[expName]?.contains(name) == true {
            return args == nil ? target : .call(callee: target, genericArgs: [], args: rewritten)
        }
        // `.red` where a `Color` is expected: a `static let` constant or `static var` computed property.
        if args == nil,
            ctx.table.staticMethods[expName]?.contains(constantPrefix + name) == true
                || ctx.table.staticMethods[expName]?.contains("__get_\(name)") == true
        {
            return target
        }
        if ctx.table.staticMethods[expName]?.contains(name) == true {
            return rewriteOverloadCall(callee: target, gArgs: [], args: rewritten, ctx: ctx)
        }
        return .contextualMember(name: name, args: args)
    }

    static func rewriteOverloadCall(
        callee: Expr,
        gArgs: [TypeExpr],
        args: [CallArg],
        ctx: OverloadRewriteCtx
    ) -> Expr {
        if case .ident(let typeName) = callee, let fields = ctx.table.structFields[typeName], gArgs.isEmpty,
            let rewritten = rewriteStructOrCreateOverload(typeName: typeName, fields: fields, args: args, ctx: ctx)
        {
            return rewritten
        }
        let (rewrittenCallee, lookupKey) = resolveCallLookupKey(callee: callee, ctx: ctx)
        if let key = lookupKey, let cands = ctx.table.candidates[key], !cands.isEmpty,
            let matched = selectOverload(candidates: cands, args: args, ctx: ctx)
        {
            let finalCallee: Expr
            switch rewrittenCallee {
                case .ident: finalCallee = .ident(matched.candidate.mangledName)
                case .member(let rBase, _): finalCallee = .member(base: rBase, name: matched.candidate.mangledName)
                default: finalCallee = rewrittenCallee
            }
            return .call(callee: finalCallee, genericArgs: gArgs, args: matched.filledArgs)
        }
        let fallbackArgs = args.map {
            CallArg(
                label: $0.label,
                mode: $0.mode,
                value: rewriteOverloadExpr($0.value, ctx: ctx, expectedType: nil),
                isSpread: $0.isSpread
            )
        }
        return .call(callee: rewrittenCallee, genericArgs: gArgs, args: fallbackArgs)
    }

    static func resolveCallLookupKey(callee: Expr, ctx: OverloadRewriteCtx) -> (Expr, String?) {
        switch callee {
            case .ident(let fnName):
                if let enc = ctx.enclosingType, ctx.table.candidates["\(enc).\(fnName)"] != nil {
                    return (callee, "\(enc).\(fnName)")
                }
                return (callee, fnName)
            case .member(let baseExpr, let methodName):
                let rBase = rewriteOverloadExpr(baseExpr, ctx: ctx, expectedType: nil)
                let rc = Expr.member(base: rBase, name: methodName)
                if case .ident(let baseName) = rBase {
                    if let varTy = ctx.env[baseName], ctx.table.candidates["\(varTy).\(methodName)"] != nil {
                        return (rc, "\(varTy).\(methodName)")
                    }
                    return (rc, "\(baseName).\(methodName)")
                }
                if let templateKey = genericTemplateKey(rBase, methodName, ctx: ctx) { return (rc, templateKey) }
                if let recvTy = inferOverloadTypeName(rBase, ctx: ctx),
                    ctx.table.candidates["\(recvTy).\(methodName)"] != nil
                {
                    return (rc, "\(recvTy).\(methodName)")
                }
                return (rc, nil)
            default:
                return (rewriteOverloadExpr(callee, ctx: ctx, expectedType: nil), nil)
        }
    }

    static func fillStructFieldDefaults(
        fields: [FieldDecl],
        args: [CallArg],
        ctx: OverloadRewriteCtx
    ) -> [CallArg] {
        var byName: [String: CallArg] = [:]
        var positional: [CallArg] = []
        for (idx, a) in args.enumerated() {
            if let lbl = a.label {
                byName[lbl] = a
            } else if idx < fields.count {
                byName[fields[idx].name] = a
            } else {
                positional.append(a)
            }
        }
        var out: [CallArg] = []
        for f in fields {
            if let p = byName[f.name] {
                let v = rewriteOverloadExpr(p.value, ctx: ctx, expectedType: f.type)
                out.append(CallArg(label: f.name, mode: p.mode, value: v, isSpread: p.isSpread))
            } else if let defVal = f.defaultValue {
                let v = rewriteOverloadExpr(defVal, ctx: ctx, expectedType: f.type)
                out.append(CallArg(label: f.name, mode: .borrow, value: v))
            }
        }
        out.append(contentsOf: positional)
        return out
    }
}
