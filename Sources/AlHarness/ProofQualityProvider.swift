internal import AlAuditKernel
internal import AlCheck
internal import AlParse
internal import AlVerify
internal import Foundation

/// Axis B — Correctness & Formal Proof Quality:
/// - Clean no-cache verification (`ProofCache.shared.isEnabled = false`) with deterministic `VerificationProfile`
///   step budgets (Rattle `slow-checks.md`) and structured counterexample reporting (ExVerus, ICML 2026).
/// - Independent elaborator-free RUP certification via `AlAuditKernel.KernelAuditor.verifySMTObligation`.
/// - Anti-vacuity (`Verifier.specContradictions`) + body mutation (`MutationAuditor.audit`) +
///   MutDafny specification-clause mutation (`MutationAuditor.auditSpecifications`, ICSE 2026).
public struct ProofQualityProvider: CheckProvider {
    public let axis: HarnessAxis = .proof
    public let name: String = "proof_quality"

    public init() {}

    public func run(target: HarnessTargetSpec, context: HarnessContext) -> [CheckVerdict] {
        let start = ContinuousClock.now
        let files = HarnessAtomicIO.collectAlFiles(paths: target.paths, relativeTo: context.rootDir)
        let prevCacheEnabled = ProofCache.shared.isEnabled
        ProofCache.shared.isEnabled = false
        defer { ProofCache.shared.isEnabled = prevCacheEnabled }

        var acc = ProofAccum()
        for path in files { auditFile(path: path, target: target, context: context, acc: &acc) }

        let bodyKill = acc.bodyMutants > 0 ? (Double(acc.bodyKilled) * 100.0 / Double(acc.bodyMutants)) : 100.0
        let specKill = acc.specMutants > 0 ? (Double(acc.specKilled) * 100.0 / Double(acc.specMutants)) : 100.0
        let slicePct =
            acc.assumptionsBefore > 0
            ? max(0.0, Double(acc.assumptionsBefore - acc.assumptionsAfter) * 100.0 / Double(acc.assumptionsBefore))
            : 0.0
        evaluateFloors(target: target, bodyKillPct: bodyKill, specKillPct: specKill, acc: &acc)

        let hasErrors = acc.findings.contains { $0.severity == .error }
        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: hasErrors ? .fail : .pass,
                durationMs: elapsedMs(since: start),
                summary: String(
                    format: "%d obs, %d RUP, steps=%d (max=%d), bodyKill=%.1f%% (%d/%d), specKill=%.1f%% (%d/%d)",
                    acc.totalObligations,
                    acc.totalRUPVerified,
                    acc.totalSolverSteps,
                    acc.maxFnSolverSteps,
                    bodyKill,
                    acc.bodyKilled,
                    acc.bodyMutants,
                    specKill,
                    acc.specKilled,
                    acc.specMutants
                ),
                metrics: [
                    CheckMetric(name: "obligations_checked", value: Double(acc.totalObligations), unit: "count"),
                    CheckMetric(name: "rup_certified", value: Double(acc.totalRUPVerified), unit: "count"),
                    CheckMetric(name: "total_solver_steps", value: Double(acc.totalSolverSteps), unit: "steps"),
                    CheckMetric(
                        name: "max_fn_solver_steps",
                        value: Double(acc.maxFnSolverSteps),
                        unit: "steps",
                        limit: Double(target.thresholds.maxSolverStepsPerFn)
                    ),
                    CheckMetric(name: "slice_reduction_percent", value: slicePct, unit: "%"),
                    CheckMetric(
                        name: "mutation_kill_percent",
                        value: bodyKill,
                        unit: "%",
                        limit: target.thresholds.minMutationKillPercent
                    ),
                    CheckMetric(
                        name: "spec_mutation_kill_percent",
                        value: specKill,
                        unit: "%",
                        limit: target.thresholds.minSpecMutationKillPercent
                    )
                ],
                findings: acc.findings,
                specHashes: acc.specHashes
            )
        ]
    }

    private struct ProofAccum {
        var findings: [CheckFinding] = []
        var specHashes: [String: String] = [:]
        var totalObligations = 0, totalRUPVerified = 0, totalSolverSteps = 0, maxFnSolverSteps = 0
        var assumptionsBefore = 0, assumptionsAfter = 0
        var bodyMutants = 0, bodyKilled = 0, specMutants = 0, specKilled = 0
    }

    private func auditFile(path: String, target: HarnessTargetSpec, context: HarnessContext, acc: inout ProofAccum) {
        let rel = path.hasPrefix(context.rootDir + "/") ? String(path.dropFirst(context.rootDir.count + 1)) : path
        guard let source = try? String(contentsOfFile: path, encoding: .utf8),
            let parsed = try? Parser.parse(source)
        else { return }
        let resolved = ModuleLoader.resolve(parsed, filePath: path)
        let checked = Checker.check(resolved)
        guard checked.isValid else { return }

        let report = Verifier.verify(
            checked,
            certifyRUP: parsed.policy >= .proven,
            stepBudget: max(100_000, target.thresholds.maxSolverStepsPerFn * 2)
        )
        acc.totalObligations += report.totalObligations
        verifyReceipts(report: report, rel: rel, maxSteps: target.thresholds.maxSolverStepsPerFn, acc: &acc)
        for (fnName, kind) in Verifier.specContradictions(in: checked) {
            acc.findings.append(
                CheckFinding(
                    ruleID: "harness.axisB.vacuousSpec",
                    severity: .error,
                    file: rel,
                    message: "vacuous/contradictory contract on '\(fnName)': \(kind)"
                )
            )
        }
        guard parsed.policy >= .proven else { return }
        let rupCap = context.profile == .fast ? 12 : Int.max
        acc.totalRUPVerified += auditExportedRUP(
            checked: checked,
            rel: rel,
            maxObligations: rupCap,
            findings: &acc.findings
        )
        runMutations(resolved: resolved, rel: rel, profile: context.profile, acc: &acc)
    }

    private func runMutations(resolved: ModuleFile, rel: String, profile: HarnessProfile, acc: inout ProofAccum) {
        let bodyRep = MutationAuditor.audit(
            module: resolved,
            tier: .standard,
            subsumption: .minimal,
            maxMutantsPerFunction: profile == .fast ? 3 : 8
        )
        acc.bodyMutants += bodyRep.totalMutants
        acc.bodyKilled += bodyRep.killedMutants
        for s in bodyRep.survivors {
            let msg = "surviving body mutant in '\(s.functionName)' [\(s.operatorID.rawValue)]: \(s.mutation)"
            acc.findings.append(
                CheckFinding(ruleID: "harness.axisB.survivingBodyMutant", severity: .warning, file: rel, message: msg)
            )
        }
        let specRep = MutationAuditor.auditSpecifications(module: resolved, tier: .standard)
        acc.specMutants += specRep.totalMutants
        acc.specKilled += specRep.killedMutants
        for s in specRep.survivors {
            let msg = "surviving spec mutant in '\(s.functionName)' [\(s.operatorID.rawValue)]: \(s.mutation)"
            acc.findings.append(
                CheckFinding(ruleID: "harness.axisB.survivingSpecMutant", severity: .warning, file: rel, message: msg)
            )
        }
    }

    private func verifyReceipts(
        report: ModuleVerificationReport,
        rel: String,
        maxSteps: Int,
        acc: inout ProofAccum
    ) {
        for rec in report.receipts {
            if !rec.smtHash.isEmpty { acc.specHashes["\(rel)::\(rec.functionName)"] = rec.smtHash }
            acc.totalSolverSteps += rec.profile.solverStepsUsed
            acc.maxFnSolverSteps = max(acc.maxFnSolverSteps, rec.profile.solverStepsUsed)
            acc.assumptionsBefore += rec.profile.assumptionsBeforeSlice
            acc.assumptionsAfter += rec.profile.assumptionsAfterSlice
            if rec.profile.solverStepsUsed > maxSteps {
                acc.findings.append(
                    CheckFinding(
                        ruleID: "harness.axisB.solverStepBudget",
                        severity: .error,
                        file: rel,
                        message:
                            "'\(rec.functionName)' used \(rec.profile.solverStepsUsed) solver steps (> \(maxSteps))"
                    )
                )
            }
            recordReceiptStatus(rec: rec, policy: report.policy, rel: rel, findings: &acc.findings)
        }
    }

    private func recordReceiptStatus(
        rec: FunctionProofReceipt,
        policy: SafetyPolicy,
        rel: String,
        findings: inout [CheckFinding]
    ) {
        switch rec.status {
            case .proven:
                if policy >= .proven && rec.obligationsChecked > 0 && !rec.rupCertified {
                    findings.append(
                        CheckFinding(
                            ruleID: "harness.axisB.missingRUP",
                            severity: .error,
                            file: rel,
                            message: "'\(rec.functionName)' proven without RUP certificate"
                        )
                    )
                }
            case .deferred(let reason):
                if policy >= .proven {
                    findings.append(
                        CheckFinding(
                            ruleID: "harness.axisB.deferredInProven",
                            severity: .error,
                            file: rel,
                            message: "'\(rec.functionName)' deferred in \(policy) module: \(reason)"
                        )
                    )
                }
            case .counterexampleFound(let detail):
                let pairs = rec.counterexampleModel.keys.sorted().map { "\($0)=\(rec.counterexampleModel[$0] ?? "")" }
                let modelText = pairs.isEmpty ? "" : " [model: \(pairs.joined(separator: ", "))]"
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisB.counterexample",
                        severity: .error,
                        file: rel,
                        message: "counterexample in '\(rec.functionName)': \(detail)\(modelText)"
                    )
                )
            case .solverError(let err):
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisB.solverError",
                        severity: .error,
                        file: rel,
                        message: "solver error in '\(rec.functionName)': \(err)"
                    )
                )
        }
    }

    private func evaluateFloors(
        target: HarnessTargetSpec,
        bodyKillPct: Double,
        specKillPct: Double,
        acc: inout ProofAccum
    ) {
        let file = target.paths.first ?? "harness.toml"
        if acc.bodyMutants > 0 && bodyKillPct < target.thresholds.minMutationKillPercent {
            acc.findings.append(
                CheckFinding(
                    ruleID: "harness.axisB.mutationKillFloor",
                    severity: .error,
                    file: file,
                    message: String(
                        format: "body mutation kill %.1f%% < %.1f%%",
                        bodyKillPct,
                        target.thresholds.minMutationKillPercent
                    )
                )
            )
        }
        if acc.specMutants > 0 && specKillPct < target.thresholds.minSpecMutationKillPercent {
            acc.findings.append(
                CheckFinding(
                    ruleID: "harness.axisB.specMutationKillFloor",
                    severity: .error,
                    file: file,
                    message: String(
                        format: "MutDafny spec kill %.1f%% < %.1f%%",
                        specKillPct,
                        target.thresholds.minSpecMutationKillPercent
                    )
                )
            )
        }
    }

    private func auditExportedRUP(
        checked: CheckedModule,
        rel: String,
        maxObligations: Int,
        findings: inout [CheckFinding]
    ) -> Int {
        var verified = 0
        for ob in Verifier.exportSMTObligations(checked).prefix(maxObligations) {
            let outcome = KernelAuditor.verifySMTObligation(
                source: ob.smtLib2,
                path: "\(rel)::\(ob.functionName).\(ob.obligationName)",
                stepBudget: 2_000_000
            )
            if outcome.unsat && outcome.rupVerified {
                verified += 1
            } else {
                let msg =
                    "AlAuditKernel RUP check failed on '\(ob.functionName).\(ob.obligationName)': \(outcome.detail)"
                findings.append(
                    CheckFinding(ruleID: "harness.axisB.kernelRUPFailed", severity: .error, file: rel, message: msg)
                )
            }
        }
        return verified
    }

    private func elapsedMs(since start: ContinuousClock.Instant) -> Double {
        let d = start.duration(to: ContinuousClock.now)
        return Double(d.components.seconds) * 1000.0 + Double(d.components.attoseconds) / 1e15
    }
}
