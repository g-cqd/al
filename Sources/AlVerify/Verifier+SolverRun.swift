internal import AlCheck
internal import AlParse
internal import CAlBootstrap
internal import Foundation

/// SMT script rendering, deterministic step-budget execution, and counterexample model extraction
/// backed 100% by pure-`al` `std/formal/smt_solver.al` (`CAlBootstrap.al_smt_check_certified`).
/// Zero external `AemiFormal` / `FormalSAT` / `FormalSupport` dependency!
extension Verifier {
    struct SMTRunOutcome: Sendable {
        let status: VerificationStatus
        let certified: Bool
        let stepsUsed: Int
        let counterexampleModel: [String: String]
    }

    struct PureSmtOutcome: Sendable {
        /// `0` = UNSAT, `1` = SAT, `2` = UNKNOWN/ERROR, `3` = RUP_FAILED
        let code: UInt32
        let numVars: Int
        let rupSteps: Int
        let model: [String: String]
    }

    /// Invokes our compiled pure-`al` `QF_ABV` + `EUF` + RUP-certified SMT solver in `CAlBootstrap`.
    static func invokePureAlSMT(
        script: String,
        certifyRUP: Bool,
        stepBudget: Int
    ) -> PureSmtOutcome {
        let maxConflicts = UInt32(clamping: max(1_000, min(stepBudget, 500_000)))
        var srcBytes = Array(script.utf8)
        if srcBytes.isEmpty { srcBytes = [0] }
        let srcLen = script.utf8.count
        var modelVals = [UInt64](repeating: 0, count: 1024)
        var symMeta = [UInt32](repeating: 0, count: 1024 * 3)
        var stats = [UInt32](repeating: 0, count: 4)
        let code: UInt32 = srcBytes.withUnsafeMutableBufferPointer { sPtr in
            modelVals.withUnsafeMutableBufferPointer { mPtr in
                symMeta.withUnsafeMutableBufferPointer { metaPtr in
                    stats.withUnsafeMutableBufferPointer { stPtr in
                        al_smt_check_certified(
                            al_span_u8(ptr: sPtr.baseAddress, count: srcLen),
                            srcLen,
                            maxConflicts,
                            certifyRUP ? 1 : 0,
                            al_span_u64(ptr: mPtr.baseAddress, count: mPtr.count),
                            al_span_u32(ptr: metaPtr.baseAddress, count: metaPtr.count),
                            al_span_u32(ptr: stPtr.baseAddress, count: stPtr.count)
                        )
                    }
                }
            }
        }
        var model: [String: String] = [:]
        if code == 1 {
            let symCount = min(Int(stats[2]), 1024)
            model.reserveCapacity(min(symCount, 32))
            for i in 0 ..< symCount {
                let off = Int(symMeta[i * 3])
                let len = Int(symMeta[i * 3 + 1])
                let sort = symMeta[i * 3 + 2]
                guard sort < 0x10000, off + len <= srcLen else { continue }
                let rawName = String(decoding: srcBytes[off ..< (off + len)], as: UTF8.self)
                if rawName.hasPrefix("__al_t") || rawName.hasPrefix("_tmp") { continue }
                let displayName = rawName.hasPrefix("p_") ? String(rawName.dropFirst(2)) : rawName
                if sort == 0 {
                    model[displayName] = modelVals[i] != 0 ? "true" : "false"
                } else {
                    model[displayName] = "\(modelVals[i])"
                }
                if model.count >= 32 { break }
            }
        }
        return PureSmtOutcome(
            code: code,
            numVars: Int(stats[0]),
            rupSteps: Int(stats[1]),
            model: model
        )
    }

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
        certifyRUP: Bool = false,
        stepBudget: Int = 1_000_000
    ) -> SMTRunOutcome {
        let digest = ProofCache.sha256Hex(script)
        let cacheKey =
            "\(ProofCache.schemaVersion)::pure::\(targetCacheKey)::\(script.utf8.count)::\(digest)::\(obligationName)"
        // Never serve cached proofs when `--certify-rup` is requested: every certified verification must
        // re-run `al_smt_check_certified` and independently check a live RUP proof trace (F1).
        if !certifyRUP, let cached = ProofCache.shared.lookup(cacheKey), cached == .proven {
            return SMTRunOutcome(status: cached, certified: false, stepsUsed: 0, counterexampleModel: [:])
        }
        let res = invokePureAlSMT(script: script, certifyRUP: certifyRUP, stepBudget: stepBudget)
        let status: VerificationStatus
        var certified = false
        var model: [String: String] = [:]
        switch res.code {
            case 0:
                status = .proven
                certified = certifyRUP
            case 1:
                status = .counterexampleFound(obligation: obligationName)
                model = res.model
            case 3:
                status = .solverError("RUP proof certificate rejected by pure-al RupChecker for '\(obligationName)'")
            default:
                status = .solverError("pure-al SmtSolver returned unknown/budget-exceeded for '\(obligationName)'")
        }
        if !certifyRUP && status == .proven { ProofCache.shared.store(status, for: cacheKey) }
        return SMTRunOutcome(
            status: status,
            certified: certified,
            stepsUsed: res.numVars + res.rupSteps,
            counterexampleModel: model
        )
    }

    static func fnv1aHex(_ text: String) -> String { ProofCache.sha256Hex(text) }

    static func dischargeObligations(
        _ obligations: [SMTObligation],
        ctx: SMTContext,
        req: VerifyRequest
    ) -> FunctionProofReceipt {
        var smtPending: [(index: Int, ob: SMTObligation)] = []
        var abstractDischarged = 0
        if req.certifyRUP {
            smtPending = obligations.enumerated().map { ($0.offset, $0.element) }
        } else if !obligations.isEmpty {
            let baseState = AbstractBV.buildBaseState(decls: ctx.decls, assumptions: ctx.assumptions)
            for (idx, ob) in obligations.enumerated() {
                if AbstractBV.tryProveFromBase(baseState, formula: ob.formula) {
                    abstractDischarged += 1
                } else {
                    smtPending.append((idx, ob))
                }
            }
        }

        let solved =
            smtPending.isEmpty
            ? ParallelSolveOutcome(
                firstFailure: nil,
                rupCertCount: 0,
                stepsUsed: 0,
                slicedAssumptions: 0,
                counterexampleModel: [:]
            )
            : solveSMTObligationsParallel(
                smtPending: smtPending,
                sliceIndex: SliceIndex(decls: ctx.decls, assumptions: ctx.assumptions),
                targetCacheKey: req.targetCacheKey,
                certifyRUP: req.certifyRUP,
                stepBudget: req.stepBudget
            )
        let profile = VerificationProfile(
            solverStepsUsed: solved.stepsUsed,
            solverStepBudget: req.stepBudget,
            smtObligationsSolved: smtPending.count,
            abstractBVDischarged: abstractDischarged,
            assumptionsBeforeSlice: ctx.assumptions.count,
            assumptionsAfterSlice: solved.slicedAssumptions
        )
        let digest = computeReceiptDigest(ctx: ctx, obligations: obligations)
        if let failure = solved.firstFailure {
            return FunctionProofReceipt(
                functionName: req.qualifiedName,
                obligationsChecked: obligations.count,
                status: failure,
                smtHash: digest,
                rupCertified: false,
                rupCertificatesVerified: solved.rupCertCount,
                counterexampleModel: solved.counterexampleModel,
                profile: profile
            )
        }
        return FunctionProofReceipt(
            functionName: req.qualifiedName,
            obligationsChecked: obligations.count,
            status: .proven,
            smtHash: digest,
            rupCertified: req.certifyRUP && (obligations.isEmpty || solved.rupCertCount == obligations.count),
            rupCertificatesVerified: solved.rupCertCount,
            profile: profile
        )
    }
}
