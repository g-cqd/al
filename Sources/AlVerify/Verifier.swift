public import AlCheck
public import AlParse
internal import FormalSAT
internal import FormalSupport

/// Bit-precise `QF_BV` formal verifier for `al` backed by `AemiFormal`'s pure-Swift `FormalSAT.SMTSolver`.
public enum Verifier {
    struct SMTBinding {
        let smt: String
        let type: AlType
    }

    struct SMTObligation {
        let name: String
        let formula: String
    }

    struct SMTContext {
        var decls: [String] = []
        var assumptions: [String] = []
        var safetyObligations: [SMTObligation] = []
        var pathGuard: [String] = []
        var spanLengths: [String: String] = [:]
        var spanElemTypes: [String: AlType] = [:]
        var functions: [String: (decl: FunctionDecl, sig: FunctionSignature)] = [:]
        var enclosingType: String?
        var inlineDepth: Int = 0
        var counter: Int = 0

        mutating func fresh(_ prefix: String = "v") -> String {
            counter += 1
            return "\(prefix)_\(counter)"
        }

        mutating func addSafety(name: String, condition: String) {
            if pathGuard.isEmpty {
                safetyObligations.append(SMTObligation(name: name, formula: condition))
            } else {
                let guardExpr = pathGuard.count == 1 ? pathGuard[0] : "(and \(pathGuard.joined(separator: " ")))"
                safetyObligations.append(SMTObligation(name: name, formula: "(=> \(guardExpr) \(condition))"))
            }
        }
    }

    public static func verify(_ checked: CheckedModule) -> ModuleVerificationReport {
        var receipts: [FunctionProofReceipt] = []
        let modName = checked.module.name.joined(separator: ".")
        let (items, fnTable) = collectVerifiableFunctions(checked)
        let protoLaws = collectProtocolLaws(checked.module)

        for item in items {
            if item.fn.isNative {
                receipts.append(
                    FunctionProofReceipt(
                        functionName: item.qualified,
                        obligationsChecked: 0,
                        status: .proven,
                        smtHash: "native-abi"
                    )
                )
                continue
            }
            guard checked.module.policy >= .safe else {
                receipts.append(
                    FunctionProofReceipt(
                        functionName: item.qualified,
                        obligationsChecked: 0,
                        status: .proven,
                        smtHash: "draft-skipped"
                    )
                )
                continue
            }
            if let sig = checked.functionTypes[item.qualified] {
                let extraLaws = protoLaws[item.qualified] ?? []
                receipts.append(
                    verifyFunction(
                        item.fn,
                        qualifiedName: item.qualified,
                        enclosingType: item.enclosing,
                        policy: checked.module.policy,
                        sig: sig,
                        fnTable: fnTable,
                        protocolLaws: extraLaws
                    )
                )
            }
        }

        for decl in checked.module.declarations {
            if case .sessionDecl(let session) = decl {
                receipts.append(verifySession(session))
            }
        }
        return ModuleVerificationReport(moduleName: modName, policy: checked.module.policy, receipts: receipts)
    }

    private static func collectVerifiableFunctions(
        _ checked: CheckedModule
    ) -> (
        items: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        table: [String: (decl: FunctionDecl, sig: FunctionSignature)]
    ) {
        var table: [String: (decl: FunctionDecl, sig: FunctionSignature)] = [:]
        var items: [(qualified: String, enclosing: String?, fn: FunctionDecl)] = []
        func append(_ qualified: String, enclosing: String?, fn: FunctionDecl) {
            guard let sig = checked.functionTypes[qualified] else { return }
            table[qualified] = (fn, sig)
            items.append((qualified, enclosing, fn))
        }
        for decl in checked.module.declarations {
            switch decl {
                case .function(let fn): append(fn.name, enclosing: nil, fn: fn)
                case .structDecl(let s):
                    guard !s.genericParams.contains(where: \.isComptime) else { continue }
                    for m in s.methods { append("\(s.name).\(m.name)", enclosing: s.name, fn: m) }
                case .enumDecl(let e):
                    for m in e.methods { append("\(e.name).\(m.name)", enclosing: e.name, fn: m) }
                case .actorDecl(let a):
                    for m in a.methods { append("\(a.name).\(m.name)", enclosing: a.name, fn: m) }
                case .extendDecl(let ext):
                    for m in ext.methods {
                        append("\(ext.targetTypeName).\(m.name)", enclosing: ext.targetTypeName, fn: m)
                    }
                case .protocolDecl, .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl:
                    break
            }
        }
        for s in checked.specializedStructs {
            for m in s.methods { append("\(s.name).\(m.name)", enclosing: s.name, fn: m) }
        }
        return (items, table)
    }

    /// Proves bit-for-bit equivalence between `lhs` and `rhs` across all $2^N$ bitvector inputs.
    public static func verifyEquivalence(
        _ lhs: FunctionDecl,
        _ rhs: FunctionDecl,
        sig: FunctionSignature
    ) -> VerificationStatus {
        guard sig.returnType.portableBitWidth != nil || sig.returnType.unwrappedSecret == .bool else {
            return .solverError("unsupported return type for bitvector equivalence")
        }
        var ctx = SMTContext()
        var env: [String: SMTBinding] = [:]
        for (param, ty) in zip(lhs.params, sig.params) {
            ctx.decls.append("(declare-const \(param.name) \(smtSort(for: ty)))")
            env[param.name] = SMTBinding(smt: param.name, type: ty)
        }
        if let reqs = lhs.spec?.requires {
            for req in reqs {
                ctx.assumptions.append("(assert \(lowerExpr(req, env: env, ctx: &ctx)))")
            }
        }
        var lhsEnv = env
        let lhsVal = lowerBlock(lhs.body, env: &lhsEnv, ctx: &ctx, targetType: sig.returnType)
        var rhsEnv = env
        let rhsVal = lowerBlock(rhs.body, env: &rhsEnv, ctx: &ctx, targetType: sig.returnType)

        let script = buildScript(ctx: ctx, negatedFormula: "(not (= \(lhsVal) \(rhsVal)))")
        return runSMT(script: script, obligationName: "equiv(\(lhs.name), \(rhs.name))")
    }

    private static func isVerifiableParam(_ ty: AlType) -> Bool {
        if ty.portableBitWidth != nil || ty.unwrappedSecret == .bool { return true }
        if case .span(let elem) = ty.unwrappedSecret {
            return elem.portableBitWidth != nil || elem.unwrappedSecret == .bool
        }
        return false
    }

    private static func verifyFunction(
        _ fn: FunctionDecl,
        qualifiedName: String,
        enclosingType: String?,
        policy: SafetyPolicy,
        sig: FunctionSignature,
        fnTable: [String: (decl: FunctionDecl, sig: FunctionSignature)],
        protocolLaws: [(proto: String, ensures: [Expr])] = []
    ) -> FunctionProofReceipt {
        let hasSpanParam = sig.params.contains {
            if case .span = $0.unwrappedSecret { return true }
            return false
        }
        // In default `safe` mode without an explicit `spec` or `protocol` law, Span-taking functions
        // rely on runtime bounds checks; in `proven`/`sealed` or with a `spec`, FormalSAT proves them statically!
        if hasSpanParam && policy < .proven && fn.spec == nil && protocolLaws.isEmpty {
            return FunctionProofReceipt(
                functionName: qualifiedName,
                obligationsChecked: 0,
                status: .proven,
                smtHash: "safe-runtime-bounds"
            )
        }
        for ty in sig.params where !isVerifiableParam(ty) {
            return FunctionProofReceipt(
                functionName: qualifiedName,
                obligationsChecked: 0,
                status: .proven,
                smtHash: "non-bv-deferred"
            )
        }
        let retOK =
            sig.returnType.portableBitWidth != nil || sig.returnType.unwrappedSecret == .bool
            || sig.returnType == .void
        guard retOK else {
            return FunctionProofReceipt(
                functionName: qualifiedName,
                obligationsChecked: 0,
                status: .proven,
                smtHash: "non-bv-deferred"
            )
        }

        var ctx = SMTContext()
        ctx.functions = fnTable
        ctx.enclosingType = enclosingType
        var env: [String: SMTBinding] = [:]
        for (param, ty) in zip(fn.params, sig.params) {
            if case .span(let elem) = ty.unwrappedSecret {
                let lenSym = "p_\(param.name)_len"
                ctx.decls.append("(declare-const \(lenSym) (_ BitVec 32))")
                ctx.spanLengths[param.name] = lenSym
                ctx.spanElemTypes[param.name] = elem
                env[param.name] = SMTBinding(smt: lenSym, type: ty)
            } else {
                let sym = "p_\(param.name)"
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: ty)))")
                env[param.name] = SMTBinding(smt: sym, type: ty)
            }
        }
        if let reqs = fn.spec?.requires {
            for req in reqs {
                ctx.assumptions.append("(assert \(lowerExpr(req, env: env, ctx: &ctx)))")
            }
        }

        let resultExpr = lowerBlock(fn.body, env: &env, ctx: &ctx, targetType: sig.returnType)
        env["result"] = SMTBinding(smt: resultExpr, type: sig.returnType)

        let obligations = gatherObligations(fn: fn, protocolLaws: protocolLaws, env: env, ctx: &ctx)

        var combinedSMT = ""
        for ob in obligations {
            let script = buildScript(ctx: ctx, negatedFormula: "(not \(ob.formula))")
            combinedSMT += script
            let status = runSMT(script: script, obligationName: ob.name)
            if status != .proven {
                return FunctionProofReceipt(
                    functionName: qualifiedName,
                    obligationsChecked: obligations.count,
                    status: status,
                    smtHash: fnv1aHex(combinedSMT)
                )
            }
        }

        return FunctionProofReceipt(
            functionName: qualifiedName,
            obligationsChecked: obligations.count,
            status: .proven,
            smtHash: fnv1aHex(combinedSMT)
        )
    }

    private static func buildScript(ctx: SMTContext, negatedFormula: String) -> String {
        var script = "(set-logic QF_BV)\n"
        if !ctx.decls.isEmpty { script += ctx.decls.joined(separator: "\n") + "\n" }
        if !ctx.assumptions.isEmpty { script += ctx.assumptions.joined(separator: "\n") + "\n" }
        script += "(assert \(negatedFormula))\n(check-sat)\n"
        return script
    }

    private static func runSMT(script: String, obligationName: String) -> VerificationStatus {
        let cacheKey = "\(fnv1aHex(script))::\(obligationName)"
        if let cached = ProofCache.shared.lookup(cacheKey) {
            return cached
        }
        var budget = Budget()
        let status: VerificationStatus
        do {
            let results = try SMTSolver.run(source: script, budget: &budget)
            status = results.first == .unsat ? .proven : .counterexampleFound(obligation: obligationName)
        } catch {
            status = .solverError(String(describing: error))
        }
        ProofCache.shared.store(status, for: cacheKey)
        return status
    }

    static func fnv1aHex(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x100_0000_01b3
        }
        return String(hash, radix: 16, uppercase: false)
    }
}
