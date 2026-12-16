public import AlCheck
public import AlParse
internal import FormalSAT
internal import FormalSupport
internal import Foundation
internal import Synchronization

/// Bit-precise `QF_BV` formal verifier for `al` backed by `AemiFormal`'s pure-Swift `FormalSAT.SMTSolver`.
public enum Verifier {
    struct SMTBinding {
        let smt: String
        let type: AlType
    }

    struct SMTObligation: Sendable {
        let name: String
        let formula: String
        /// Number of `ctx.assumptions` prefixes active when this obligation was emitted (temporal prefix slicing:
        /// later loop post-exit havocs and unrelated statements can NEVER pollute earlier obligations!).
        let assumptionPrefix: Int
    }

    struct SMTContext {
        var decls: [String] = []
        var assumptions: [String] = []
        var safetyObligations: [SMTObligation] = []
        var pathGuard: [String] = []
        var spanLengths: [String: String] = [:]
        /// Field bindings of struct values returned by inlined calls, keyed by the call's unique value symbol, so
        /// `let p: Port = Port(n)` and `return Port(n)` see the fields the callee constructed.
        var structResults: [String: [String: SMTBinding]] = [:]
        var spanElemTypes: [String: AlType] = [:]
        var spanArrays: [String: String] = [:]
        /// Maps derived slice variables (`let win = buf[lo..hi]`) to their root span and symbolic `lo` offset
        /// so `QF_ABV` relates `win[k] == base[lo + k]` with zero quantifiers!
        var spanSliceOrigins: [String: (base: String, offsetSMT: String)] = [:]
        var usesArrays: Bool = false
        var structLayouts: [String: StructLayout] = [:]
        var enumLayouts: [String: EnumLayout] = [:]
        var functions: [String: (decl: FunctionDecl, sig: FunctionSignature)] = [:]
        /// Functions already proven by FormalSAT in this verification run (never deferred/unverified).
        var verifiedFunctions: Set<String> = []
        /// Functions whose `requires`/`ensures` cannot be satisfied; their `ensures` is never assumed.
        var contradictoryContracts: Set<String> = []
        /// Active function's return type so `return` statements inside value-producing `if`/`switch`
        /// expressions lower with the function's return sort (not the enclosing expression's `targetType`).
        var currentReturnType: AlType = .void
        /// Trusted contracts assumed at calls, each to be shown satisfiable there (see `vacuityFailure`).
        var satisfiabilityProbes: [SatisfiabilityProbe] = []
        var enclosingType: String?
        /// Set while lowering an expression of an actor's method that contains an `await`: the actor's state may
        /// change during the wait, so each read of a field of `self` in that expression is its own unknown.
        var selfChangesWithinExpression: Bool = false
        /// `async let` children started in the blocks being lowered and not yet joined. Leaving a block joins its
        /// children, and an actor is released during a join.
        var openChildTasks: Int = 0
        var inlineDepth: Int = 0
        var counter: Int = 0
        /// Function and loop frames collecting `return` / `throw` / `break` / `continue` exits.
        var exitFrames: [ExitFrame] = []
        /// Active `defer` bodies, innermost last.
        var deferStack: [(onError: Bool, errorBinding: String?, body: BlockExpr)] = []

        mutating func fresh(_ prefix: String = "v") -> String {
            counter += 1
            return "\(prefix)_\(counter)"
        }

        mutating func spanArray(for base: String, elemType: AlType) -> String {
            if let existing = spanArrays[base] { return existing }
            let sym = fresh("arr_\(base)")
            decls.append("(declare-const \(sym) (Array (_ BitVec 64) \(smtSort(for: elemType))))")
            spanArrays[base] = sym
            usesArrays = true
            return sym
        }

        mutating func addSafety(name: String, condition: String) {
            let prefix = assumptions.count
            if pathGuard.isEmpty {
                safetyObligations.append(SMTObligation(name: name, formula: condition, assumptionPrefix: prefix))
            } else {
                let guardExpr = pathGuard.count == 1 ? pathGuard[0] : "(and \(pathGuard.joined(separator: " ")))"
                safetyObligations.append(
                    SMTObligation(name: name, formula: "(=> \(guardExpr) \(condition))", assumptionPrefix: prefix)
                )
            }
        }
    }

    public static func verify(_ checked: CheckedModule, certifyRUP: Bool = false) -> ModuleVerificationReport {
        let shouldCertify = certifyRUP || ProcessInfo.processInfo.environment["AL_CERTIFY_PROOFS"] == "1"
        var receipts: [FunctionProofReceipt] = []
        let modName = checked.module.name.joined(separator: ".")
        let (rawItems, fnTable, localNames) = collectVerifiableFunctions(checked)
        let orderedAll = orderByCallDependencies(rawItems)
        let items = filterReachableFromLocal(orderedAll, localNames: localNames)
        let protoLaws = collectProtocolLaws(checked.module)
        var verifiedFunctions: Set<String> = []
        let contradictions = specContradictions(of: items, in: checked)
        let contradictionSet = Set(contradictions.keys)
        let waves = groupIntoDependencyWaves(items)

        @Sendable
        func verifyOne(
            _ item: (qualified: String, enclosing: String?, fn: FunctionDecl),
            snapshotVerified: Set<String>
        ) -> FunctionProofReceipt? {
            if let kind = contradictions[item.qualified] { return contradictionReceipt(item.qualified, kind) }
            if item.fn.isNative {
                return FunctionProofReceipt(
                    functionName: item.qualified,
                    obligationsChecked: 0,
                    status: .proven,
                    smtHash: "native-abi"
                )
            }
            guard checked.module.policy >= .safe else {
                return FunctionProofReceipt(
                    functionName: item.qualified,
                    obligationsChecked: 0,
                    status: .deferred(reason: "draft-skipped"),
                    smtHash: "draft-skipped"
                )
            }
            guard let sig = checked.functionTypes[item.qualified] else { return nil }
            return verifyFunction(
                VerifyRequest(
                    fn: item.fn,
                    qualifiedName: item.qualified,
                    enclosingType: item.enclosing,
                    policy: checked.module.policy,
                    sig: sig,
                    structLayouts: checked.structLayouts,
                    enumLayouts: checked.enumLayouts,
                    fnTable: fnTable,
                    verifiedFunctions: snapshotVerified,
                    contradictoryContracts: contradictionSet,
                    protocolLaws: protoLaws[item.qualified] ?? [],
                    targetCacheKey: checked.target.cacheKey,
                    certifyRUP: shouldCertify
                )
            )
        }

        for wave in waves {
            let snapshotVerified = verifiedFunctions
            let waveReceipts: [FunctionProofReceipt?]
            if wave.count == 1 {
                waveReceipts = [verifyOne(wave[0], snapshotVerified: snapshotVerified)]
            } else {
                let slots = Mutex<[FunctionProofReceipt?]>(Array(repeating: nil, count: wave.count))
                DispatchQueue.concurrentPerform(iterations: wave.count) { idx in
                    let r = verifyOne(wave[idx], snapshotVerified: snapshotVerified)
                    slots.withLock { $0[idx] = r }
                }
                waveReceipts = slots.withLock { $0 }
            }
            for receipt in waveReceipts.compactMap({ $0 }) {
                if receipt.status == .proven, receipt.smtHash != "native-abi" {
                    verifiedFunctions.insert(receipt.functionName)
                }
                receipts.append(receipt)
            }
        }

        for decl in checked.module.declarations {
            if case .sessionDecl(let session) = decl {
                receipts.append(verifySession(session, targetCacheKey: checked.target.cacheKey))
            }
        }
        return ModuleVerificationReport(moduleName: modName, policy: checked.module.policy, receipts: receipts)
    }

    /// Runs full formal verification with independent `RUPChecker` UNSAT proof certificate checking on every obligation.
    /// Removes the CDCL SAT solver from the Trusted Computing Base (Track 3 C1).
    public static func verifyCertified(_ checked: CheckedModule) -> ModuleVerificationReport {
        verify(checked, certifyRUP: true)
    }

    /// Targeted single-function verification entry point (used by `MutationAuditor` to avoid re-verifying untouched functions).
    public static func verifySingle(functionNamed qualifiedName: String, in checked: CheckedModule)
        -> FunctionProofReceipt?
    {
        let (items, fnTable, _) = collectVerifiableFunctions(checked)
        guard let item = items.first(where: { $0.qualified == qualifiedName }),
            let sig = checked.functionTypes[item.qualified]
        else { return nil }
        let protoLaws = collectProtocolLaws(checked.module)
        return verifyFunction(
            VerifyRequest(
                fn: item.fn,
                qualifiedName: item.qualified,
                enclosingType: item.enclosing,
                policy: checked.module.policy,
                sig: sig,
                structLayouts: checked.structLayouts,
                enumLayouts: checked.enumLayouts,
                fnTable: fnTable,
                verifiedFunctions: [],
                protocolLaws: protoLaws[item.qualified] ?? [],
                targetCacheKey: checked.target.cacheKey,
                certifyRUP: false
            )
        )
    }

    private static func collectVerifiableFunctions(
        _ checked: CheckedModule
    ) -> (
        items: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        table: [String: (decl: FunctionDecl, sig: FunctionSignature)],
        localNames: Set<String>
    ) {
        var table: [String: (decl: FunctionDecl, sig: FunctionSignature)] = [:]
        var items: [(qualified: String, enclosing: String?, fn: FunctionDecl)] = []
        var localNames: Set<String> = []
        let localStart = min(checked.module.localDeclStartIndex, checked.module.declarations.count)
        func append(_ qualified: String, enclosing: String?, fn: FunctionDecl, isLocal: Bool) {
            guard let sig = checked.functionTypes[qualified] else { return }
            table[qualified] = (fn, sig)
            items.append((qualified, enclosing, fn))
            if isLocal { localNames.insert(qualified) }
        }
        for (declIdx, decl) in checked.module.declarations.enumerated() {
            let isLocal = declIdx >= localStart
            switch decl {
                case .function(let fn): append(fn.name, enclosing: nil, fn: fn, isLocal: isLocal)
                case .structDecl(let s):
                    guard !Checker.requiresSpecialization(s) else { continue }
                    for m in s.methods { append("\(s.name).\(m.name)", enclosing: s.name, fn: m, isLocal: isLocal) }
                case .enumDecl(let e):
                    for m in e.methods { append("\(e.name).\(m.name)", enclosing: e.name, fn: m, isLocal: isLocal) }
                case .actorDecl(let a):
                    for m in a.methods { append("\(a.name).\(m.name)", enclosing: a.name, fn: m, isLocal: isLocal) }
                case .extendDecl(let ext):
                    for m in ext.methods {
                        append(
                            "\(ext.targetTypeName).\(m.name)",
                            enclosing: ext.targetTypeName,
                            fn: m,
                            isLocal: isLocal
                        )
                    }
                case .protocolDecl, .sessionDecl, .comptimeBlock, .testDecl, .suiteDecl, .typeAlias:
                    break
            }
        }
        for fn in checked.specializedFunctions {
            append(fn.name, enclosing: nil, fn: fn, isLocal: true)
        }
        for s in checked.specializedStructs {
            for m in s.methods { append("\(s.name).\(m.name)", enclosing: s.name, fn: m, isLocal: true) }
        }
        return (items, table, localNames)
    }

    private struct VerifyRequest {
        let fn: FunctionDecl
        let qualifiedName: String
        let enclosingType: String?
        let policy: SafetyPolicy
        let sig: FunctionSignature
        let structLayouts: [String: StructLayout]
        let enumLayouts: [String: EnumLayout]
        let fnTable: [String: (decl: FunctionDecl, sig: FunctionSignature)]
        let verifiedFunctions: Set<String>
        var contradictoryContracts: Set<String> = []
        let protocolLaws: [(proto: String, ensures: [Expr])]
        let targetCacheKey: String
        let certifyRUP: Bool
    }

    private static func verifyFunction(_ req: VerifyRequest) -> FunctionProofReceipt {
        if let skipped = checkDeferral(req) { return skipped }

        var ctx = SMTContext()
        ctx.structLayouts = req.structLayouts
        ctx.enumLayouts = req.enumLayouts
        ctx.functions = req.fnTable
        ctx.verifiedFunctions = req.verifiedFunctions
        ctx.contradictoryContracts = req.contradictoryContracts
        ctx.enclosingType = req.enclosingType
        var env = bindParameters(req: req, ctx: &ctx)

        let requiresEnd = lowerRequiresClauses(req.fn.spec?.requires, env: env, ctx: &ctx)

        let exits = lowerFunctionExits(req.fn.body, env: &env, ctx: &ctx, returnType: req.sig.returnType)
        let obligations = gatherObligations(
            fn: req.fn,
            protocolLaws: req.protocolLaws,
            exits: exits,
            returnType: req.sig.returnType,
            ctx: &ctx
        )

        let hasRequires = !(req.fn.spec?.requires.isEmpty ?? true)
        if let vacuous = vacuityFailure(ctx: ctx, requiresEnd: requiresEnd, hasRequires: hasRequires) {
            return FunctionProofReceipt(
                functionName: req.qualifiedName,
                obligationsChecked: obligations.count,
                status: .counterexampleFound(obligation: vacuous),
                smtHash: "vacuous-assumption"
            )
        }

        var smtPending: [(index: Int, ob: SMTObligation)] = []
        if req.certifyRUP {
            smtPending = obligations.enumerated().map { ($0.offset, $0.element) }
        } else if !obligations.isEmpty {
            let baseState = AbstractBV.buildBaseState(decls: ctx.decls, assumptions: ctx.assumptions)
            for (idx, ob) in obligations.enumerated() where !AbstractBV.tryProveFromBase(baseState, formula: ob.formula)
            {
                smtPending.append((idx, ob))
            }
        }

        var rupCertCount = 0
        if !smtPending.isEmpty {
            let sliceIndex = SliceIndex(decls: ctx.decls, assumptions: ctx.assumptions)
            let (failure, certs) = solveSMTObligationsParallel(
                smtPending: smtPending,
                sliceIndex: sliceIndex,
                targetCacheKey: req.targetCacheKey,
                certifyRUP: req.certifyRUP
            )
            rupCertCount = certs
            if let failure {
                return FunctionProofReceipt(
                    functionName: req.qualifiedName,
                    obligationsChecked: obligations.count,
                    status: failure,
                    smtHash: computeReceiptDigest(ctx: ctx, obligations: obligations),
                    rupCertified: false,
                    rupCertificatesVerified: rupCertCount
                )
            }
        }

        return FunctionProofReceipt(
            functionName: req.qualifiedName,
            obligationsChecked: obligations.count,
            status: .proven,
            smtHash: computeReceiptDigest(ctx: ctx, obligations: obligations),
            rupCertified: req.certifyRUP && (obligations.isEmpty || rupCertCount == obligations.count),
            rupCertificatesVerified: rupCertCount
        )
    }
}

extension Verifier {
    static func buildScript(ctx: SMTContext, negatedFormula: String) -> String {
        let sliced = sliceContext(decls: ctx.decls, assumptions: ctx.assumptions, negatedFormula: negatedFormula)
        return renderScript(sliced: sliced, negatedFormula: negatedFormula)
    }

    static func renderScript(sliced: SlicedContext, negatedFormula: String) -> String {
        var script = sliced.usesArrays ? "(set-logic QF_ABV)\n" : "(set-logic QF_BV)\n"
        if !sliced.decls.isEmpty { script += sliced.decls.joined(separator: "\n") + "\n" }
        if !sliced.assumptions.isEmpty { script += sliced.assumptions.joined(separator: "\n") + "\n" }
        script += "(assert \(negatedFormula))\n(check-sat)\n"
        return script
    }

    static func runSMT(
        script: String,
        obligationName: String,
        targetCacheKey: String = TargetFacts.host.cacheKey,
        certifyRUP: Bool = false
    ) -> (VerificationStatus, Bool) {
        let digest = ProofCache.sha256Hex(script)
        let cacheKey =
            "\(ProofCache.schemaVersion)::fast::\(targetCacheKey)::\(script.utf8.count)::\(digest)::\(obligationName)"
        // Never serve cached proofs when `--certify-rup` is requested: every certified verification must
        // re-run `SMTSolver.checkCertified` and independently check a live RUP proof trace (F1).
        if !certifyRUP, let cached = ProofCache.shared.lookup(cacheKey) { return (cached, false) }
        var budget = Budget()
        let status: VerificationStatus
        var certified = false
        do {
            if certifyRUP {
                let res = try SMTSolver.checkCertified(source: script, budget: &budget)
                if res.result == .unsat {
                    // Certified mode fails closed: an unsat answer counts only with a certificate the RUP checker
                    // accepted (a missing certificate is not a proof).
                    if let cert = res.certificate, cert.verifiedByRUP {
                        status = .proven
                        certified = true
                    } else if res.certificate == nil {
                        status = .solverError("no RUP proof certificate was produced for '\(obligationName)'")
                    } else {
                        status = .solverError("RUP proof certificate rejected by RUPChecker for '\(obligationName)'")
                    }
                } else {
                    status = .counterexampleFound(obligation: obligationName)
                }
            } else {
                let results = try SMTSolver.run(source: script, budget: &budget)
                status = results.first == .unsat ? .proven : .counterexampleFound(obligation: obligationName)
            }
        } catch {
            status = .solverError(String(describing: error))
        }
        if !certifyRUP { ProofCache.shared.store(status, for: cacheKey) }
        return (status, certified)
    }

    static func fnv1aHex(_ text: String) -> String { ProofCache.sha256Hex(text) }
}

extension Verifier {
    public struct ExportedSMTObligation: Sendable, Equatable, Codable {
        public let functionName: String
        public let obligationName: String
        public let smtLib2: String
        public let smtHash: String
    }

    /// Exports standalone SMT-LIB2 verification conditions for independent external auditing (Z3 / cvc5 / Bitwuzla).
    public static func exportSMTObligations(_ checked: CheckedModule) -> [ExportedSMTObligation] {
        guard checked.module.policy != .draft else { return [] }
        let (items, fnTable, _) = collectVerifiableFunctions(checked)
        let protoLaws = collectProtocolLaws(checked.module)
        var out: [ExportedSMTObligation] = []
        for item in items where !item.fn.isNative {
            guard let sig = checked.functionTypes[item.qualified] else { continue }
            let extraLaws = protoLaws[item.qualified] ?? []
            let req = VerifyRequest(
                fn: item.fn,
                qualifiedName: item.qualified,
                enclosingType: item.enclosing,
                policy: checked.module.policy,
                sig: sig,
                structLayouts: checked.structLayouts,
                enumLayouts: checked.enumLayouts,
                fnTable: fnTable,
                verifiedFunctions: [],
                protocolLaws: extraLaws,
                targetCacheKey: checked.target.cacheKey,
                certifyRUP: false
            )
            guard checkDeferral(req) == nil else { continue }
            var ctx = SMTContext()
            ctx.structLayouts = req.structLayouts
            ctx.functions = req.fnTable
            ctx.enclosingType = req.enclosingType
            var env = bindParameters(req: req, ctx: &ctx)
            _ = lowerRequiresClauses(req.fn.spec?.requires, env: env, ctx: &ctx)
            let exits = lowerFunctionExits(req.fn.body, env: &env, ctx: &ctx, returnType: req.sig.returnType)
            let obligations = gatherObligations(
                fn: req.fn,
                protocolLaws: req.protocolLaws,
                exits: exits,
                returnType: req.sig.returnType,
                ctx: &ctx
            )
            let sliceIndex = SliceIndex(decls: ctx.decls, assumptions: ctx.assumptions)
            for ob in obligations {
                let neg = "(not \(ob.formula))"
                let sliced = sliceIndex.slice(negatedFormula: neg, assumptionPrefix: ob.assumptionPrefix)
                let script =
                    "; al independent verification condition: \(req.qualifiedName) :: \(ob.name)\n"
                    + "; Expected result: unsat (no counterexample exists)\n"
                    + renderScript(sliced: sliced, negatedFormula: neg)
                out.append(
                    ExportedSMTObligation(
                        functionName: req.qualifiedName,
                        obligationName: ob.name,
                        smtLib2: script,
                        smtHash: fnv1aHex(script)
                    )
                )
            }
        }
        return out
    }

    private static func deferredReceipt(_ name: String, _ reason: String) -> FunctionProofReceipt {
        FunctionProofReceipt(
            functionName: name,
            obligationsChecked: 0,
            status: .deferred(reason: reason),
            smtHash: reason
        )
    }

    private static func checkDeferral(_ req: VerifyRequest) -> FunctionProofReceipt? {
        // An `effects unsafe` function is NEVER stamped `proven` (even in a `proven` module, because unchecked
        // `UnsafeRawBuffer` pointer arithmetic is outside the FormalSAT soundness boundary); an I/O entry point below
        // `proven` is likewise deferred/runtime-checked.
        if req.fn.spec?.effects.contains(.unsafe) == true {
            return deferredReceipt(req.qualifiedName, "unsafe-runtime-checked")
        }
        if req.fn.spec != nil, Checker.keepsRuntimeChecks(req.fn, policy: req.policy) {
            return deferredReceipt(req.qualifiedName, "io-entrypoint")
        }
        let hasSpanParam = req.sig.params.contains {
            if case .span = $0.unwrappedSecret { return true }
            return false
        }
        if hasSpanParam && req.policy < .proven && req.fn.spec == nil && req.protocolLaws.isEmpty {
            return deferredReceipt(req.qualifiedName, "safe-runtime-bounds")
        }
        for ty in req.sig.params
        where !isVerifiableParam(ty, layouts: req.structLayouts, enumLayouts: req.enumLayouts) {
            return deferredReceipt(req.qualifiedName, "non-bv-deferred")
        }
        let retOK =
            req.sig.returnType.portableBitWidth != nil || req.sig.returnType.unwrappedSecret == .bool
            || req.sig.returnType == .void
            || isUnitEnum(req.sig.returnType, enumLayouts: req.enumLayouts)
            || scalarStructLayout(for: req.sig.returnType, layouts: req.structLayouts) != nil
        if retOK { return nil }
        // A constant made only of values (a float, a string, a nested struct) has nothing to prove or to check.
        if isValueOnlyConstant(
            req.fn,
            owner: req.enclosingType,
            structLayouts: req.structLayouts,
            enumLayouts: req.enumLayouts,
            functions: req.fnTable
        ) {
            return FunctionProofReceipt(
                functionName: req.qualifiedName,
                obligationsChecked: 0,
                status: .proven,
                smtHash: "constant-value"
            )
        }
        return deferredReceipt(req.qualifiedName, "non-bv-deferred")
    }

    private static func bindParameters(req: VerifyRequest, ctx: inout SMTContext) -> [String: SMTBinding] {
        var env: [String: SMTBinding] = [:]
        for (param, ty) in zip(req.fn.params, req.sig.params) {
            if case .span(let elem) = ty.unwrappedSecret {
                let lenSym = "p_\(param.name)_len"
                ctx.decls.append("(declare-const \(lenSym) (_ BitVec 64))")
                ctx.spanLengths[param.name] = lenSym
                ctx.spanElemTypes[param.name] = elem
                env[param.name] = SMTBinding(smt: lenSym, type: ty)
            } else if case .structType(let name) = ty.unwrappedSecret, capabilityTypes.contains(name) {
                continue
            } else if let layout = scalarStructLayout(for: ty, layouts: req.structLayouts) {
                env[param.name] = SMTBinding(smt: "p_\(param.name)", type: ty)
                for field in layout.fields {
                    let fSym = "p_\(param.name)__\(field.name)"
                    ctx.decls.append("(declare-const \(fSym) \(smtSort(for: field.type)))")
                    env["\(param.name).\(field.name)"] = SMTBinding(smt: fSym, type: field.type)
                }
            } else {
                let sym = "p_\(param.name)"
                ctx.decls.append("(declare-const \(sym) \(smtSort(for: ty)))")
                env[param.name] = SMTBinding(smt: sym, type: ty)
            }
        }
        return env
    }
}
