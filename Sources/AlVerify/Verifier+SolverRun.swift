internal import AlCheck
internal import AlParse
internal import FormalSAT
internal import FormalSupport

/// SMT script rendering, deterministic step-budget execution, and counterexample model extraction.
extension Verifier {
    struct SMTRunOutcome: Sendable {
        let status: VerificationStatus
        let certified: Bool
        let stepsUsed: Int
        let counterexampleModel: [String: String]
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
            "\(ProofCache.schemaVersion)::fast::\(targetCacheKey)::\(script.utf8.count)::\(digest)::\(obligationName)"
        // Never serve cached proofs when `--certify-rup` is requested: every certified verification must
        // re-run `SMTSolver.checkCertified` and independently check a live RUP proof trace (F1).
        if !certifyRUP, let cached = ProofCache.shared.lookup(cacheKey), cached == .proven {
            return SMTRunOutcome(status: cached, certified: false, stepsUsed: 0, counterexampleModel: [:])
        }
        var budget = Budget(maxSteps: stepBudget)
        let status: VerificationStatus
        var certified = false
        var model: [String: String] = [:]
        do {
            if certifyRUP {
                let res = try SMTSolver.checkCertified(source: script, budget: &budget)
                if res.result == .unsat {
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
                    model = formatModel(res.model)
                }
            } else {
                let parsed = try SMTLibParser.parse(script, budget: &budget)
                let res = try SMTSolver.checkModel(script: parsed, budget: &budget)
                if res.result == .unsat {
                    status = .proven
                } else {
                    status = .counterexampleFound(obligation: obligationName)
                    model = formatModel(res.model)
                }
            }
        } catch {
            status = .solverError(String(describing: error))
        }
        if !certifyRUP && status == .proven { ProofCache.shared.store(status, for: cacheKey) }
        return SMTRunOutcome(
            status: status,
            certified: certified,
            stepsUsed: budget.stepsUsed,
            counterexampleModel: model
        )
    }

    private static func formatModel(_ raw: [String: SMTModelValue]) -> [String: String] {
        var out: [String: String] = [:]
        out.reserveCapacity(min(raw.count, 32))
        for key in raw.keys.sorted() {
            if key.hasPrefix("__al_t") || key.hasPrefix("_tmp") { continue }
            guard let val = raw[key] else { continue }
            let displayName = key.hasPrefix("p_") ? String(key.dropFirst(2)) : key
            if let u = val.unsignedInt64 {
                out[displayName] = "\(u)"
            } else {
                out[displayName] = val.smtLiteral
            }
            if out.count >= 32 { break }
        }
        return out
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
