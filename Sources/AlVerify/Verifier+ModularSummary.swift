internal import AlCheck
internal import AlParse

extension Verifier {
    static func resolveCalleeKey(callee: Expr, ctx: SMTContext) -> String? {
        if case .ident(let fnName) = callee {
            if let enc = ctx.enclosingType, ctx.functions["\(enc).\(fnName)"] != nil {
                return "\(enc).\(fnName)"
            }
            return fnName
        }
        if case .member(.ident(let typeName), let methodName) = callee {
            return "\(typeName).\(methodName)"
        }
        if case .member(.genericType(let typeName, let gArgs), let methodName) = callee {
            let parts = gArgs.compactMap { arg -> String? in
                switch arg {
                    case .intConstant(let v): return "\(v)"
                    case .named(let n, let inner) where inner.isEmpty: return n
                    default: return nil
                }
            }
            let spec =
                parts.count == gArgs.count && !parts.isEmpty
                ? "\(typeName)__\(parts.joined(separator: "__"))" : typeName
            return ctx.functions["\(spec).\(methodName)"] != nil
                ? "\(spec).\(methodName)" : "\(typeName).\(methodName)"
        }
        return nil
    }

    /// Verus/Dafny/SPARK-style modular contract abstraction: asserts callee `requires` at call site
    /// and assumes callee `ensures` on a fresh result symbol instead of re-blasting deep callee bodies.
    static func bodyNeedsModularAbstraction(_ body: BlockExpr) -> Bool {
        if body.statements.count >= 8 { return true }
        for stmt in body.statements {
            switch stmt {
                case .forRange, .forCond: return true
                default: break
            }
        }
        return false
    }

    // swiftlint:disable:next function_parameter_count
    static func tryModularSummary(
        key: String,
        entry: (decl: FunctionDecl, sig: FunctionSignature),
        args: [CallArg],
        callerEnv: [String: SMTBinding],
        mutSpanOutArgs: [(param: String, callerArg: String)],
        subEnv: inout [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String? {
        guard let spec = entry.decl.spec,
            !entry.decl.body.statements.isEmpty,
            entry.decl.params.count == args.count
        else { return nil }
        let hasScalarRet = entry.sig.returnType.portableBitWidth != nil || entry.sig.returnType == .bool
        let hasNoStructParam = !entry.sig.params.contains {
            scalarStructLayout(for: $0, layouts: ctx.structLayouts) != nil
        }
        let standardSummary = !spec.ensures.isEmpty && hasScalarRet && hasNoStructParam
        let largeOrLoopSummary = bodyNeedsModularAbstraction(entry.decl.body)
        guard standardSummary || largeOrLoopSummary else { return nil }

        // Propagate struct-field bindings for struct parameters so `spec.requires` can reference `limits.max_*`.
        for ((param, pTy), arg) in zip(zip(entry.decl.params, entry.sig.params), args) {
            guard let layout = scalarStructLayout(for: pTy, layouts: ctx.structLayouts) else { continue }
            if case .ident(let argName) = arg.value {
                for f in layout.fields {
                    if let fv = callerEnv["\(argName).\(f.name)"] {
                        subEnv["\(param.name).\(f.name)"] = fv
                    } else {
                        let h = ctx.havoc(f.type, prefix: "arg_\(param.name)_\(f.name)")
                        subEnv["\(param.name).\(f.name)"] = SMTBinding(smt: h, type: f.type)
                    }
                }
            }
        }

        let safeKey = String(key.map { $0 == "." ? "_" : $0 })
        let prevEnc = ctx.enclosingType
        if key.contains(".") { ctx.enclosingType = String(key.split(separator: ".").first ?? "") }
        for req in spec.requires {
            let reqSMT = lowerExpr(req, env: subEnv, ctx: &ctx, hint: .bool)
            ctx.addSafety(name: "callee_requires_\(safeKey)", condition: reqSMT)
        }
        // Soundly havoc every `mut Span` passed into the summarized callee!
        for link in mutSpanOutArgs {
            ctx.havocSpanContents(link.param, elemType: ctx.spanElemTypes[link.param] ?? .u8)
        }
        let retTy = entry.sig.returnType
        let resultSortTy: AlType = hasScalarRet ? retTy : hint
        let resSym = ctx.havoc(resultSortTy, prefix: "call_\(safeKey)")
        // Soundness: ONLY assume a callee's `ensures` contract if the callee itself has been
        // formally verified `.proven` (never trust deferred, skipped, or failed callees!).
        if hasScalarRet && !spec.ensures.isEmpty && ctx.verifiedFunctions.contains(key)
            && !ctx.contradictoryContracts.contains(key)
        {
            subEnv["result"] = SMTBinding(smt: resSym, type: retTy)
            for ens in spec.ensures {
                let ensSMT = lowerExpr(ens, env: subEnv, ctx: &ctx, hint: .bool)
                ctx.assume(ensSMT)
            }
        }
        ctx.enclosingType = prevEnc
        return resSym
    }
}
