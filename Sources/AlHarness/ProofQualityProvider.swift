internal import AemiDigest
internal import AlCheck
internal import AlParse
internal import AlVerify
internal import FormalSAT
internal import FormalSupport
internal import Foundation

/// Axis B — Correctness & Formal Proof Quality:
/// - Clean no-cache verification (`ProofCache.shared.isEnabled = false`) with zero `deferred` in `proven`/`sealed`.
/// - Independent `FormalSAT.SMTSolver.checkCertified` RUP validation of exported SMT-LIB2 obligations.
/// - Non-vacuity check (`Verifier.specContradictions`) + `MutationAuditor` kill-rate gate.
/// - Emits canonical `specHashes` per function so baseline diffs catch silent spec weakening.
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
        for path in files {
            auditFile(path: path, context: context, acc: &acc)
        }

        let killPercent = acc.totalMutants > 0 ? (Double(acc.killedMutants) * 100.0 / Double(acc.totalMutants)) : 100.0
        if acc.totalMutants > 0 && killPercent < target.thresholds.minMutationKillPercent {
            acc.findings.append(
                CheckFinding(
                    ruleID: "harness.axisB.mutationKillFloor",
                    severity: .error,
                    file: target.paths.first ?? "harness.toml",
                    message: String(
                        format: "mutation kill score %.1f%% (%d/%d) is below floor %.1f%%",
                        killPercent,
                        acc.killedMutants,
                        acc.totalMutants,
                        target.thresholds.minMutationKillPercent
                    )
                )
            )
        }

        let hasErrors = acc.findings.contains { $0.severity == .error }
        return [
            CheckVerdict(
                axis: axis,
                targetID: target.id,
                checkName: name,
                status: hasErrors ? .fail : .pass,
                durationMs: elapsedMs(since: start),
                summary: String(
                    format: "%d obligations, %d RUP-certified, mutation kill %.1f%% (%d/%d)",
                    acc.totalObligations,
                    acc.totalRUPVerified,
                    killPercent,
                    acc.killedMutants,
                    acc.totalMutants
                ),
                metrics: [
                    CheckMetric(name: "obligations_checked", value: Double(acc.totalObligations), unit: "count"),
                    CheckMetric(name: "rup_certified", value: Double(acc.totalRUPVerified), unit: "count"),
                    CheckMetric(
                        name: "mutation_kill_percent",
                        value: killPercent,
                        unit: "%",
                        limit: target.thresholds.minMutationKillPercent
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
        var totalObligations = 0
        var totalRUPVerified = 0
        var totalMutants = 0
        var killedMutants = 0
    }

    private func auditFile(path: String, context: HarnessContext, acc: inout ProofAccum) {
        let rel =
            path.hasPrefix(context.rootDir + "/")
            ? String(path.dropFirst(context.rootDir.count + 1))
            : path
        guard let source = try? String(contentsOfFile: path, encoding: .utf8),
            let parsed = try? Parser.parse(source)
        else { return }
        let resolved = ModuleLoader.resolve(parsed, filePath: path)
        let checked = Checker.check(resolved)
        guard checked.isValid else { return }

        let report = Verifier.verify(checked, certifyRUP: parsed.policy >= .proven)
        acc.totalObligations += report.totalObligations
        verifyReceipts(report: report, rel: rel, specHashes: &acc.specHashes, findings: &acc.findings)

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
        acc.totalRUPVerified += auditExportedRUP(checked: checked, rel: rel, findings: &acc.findings)
        let mutLimit = context.profile == .fast ? 4 : 8
        let mutReport = MutationAuditor.audit(
            module: resolved,
            tier: .standard,
            subsumption: .minimal,
            maxMutantsPerFunction: mutLimit
        )
        acc.totalMutants += mutReport.totalMutants
        acc.killedMutants += mutReport.killedMutants
        for surv in mutReport.survivors {
            acc.findings.append(
                CheckFinding(
                    ruleID: "harness.axisB.survivingMutant",
                    severity: .warning,
                    file: rel,
                    message:
                        "surviving mutant in '\(surv.functionName)' [\(surv.operatorID.rawValue)]: \(surv.mutation)"
                )
            )
        }
    }

    private func verifyReceipts(
        report: ModuleVerificationReport,
        rel: String,
        specHashes: inout [String: String],
        findings: inout [CheckFinding]
    ) {
        for rec in report.receipts {
            if !rec.smtHash.isEmpty {
                specHashes["\(rel)::\(rec.functionName)"] = rec.smtHash
            }
            switch rec.status {
                case .proven:
                    if report.policy >= .proven && rec.obligationsChecked > 0 && !rec.rupCertified {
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
                    if report.policy >= .proven {
                        findings.append(
                            CheckFinding(
                                ruleID: "harness.axisB.deferredInProven",
                                severity: .error,
                                file: rel,
                                message: "'\(rec.functionName)' deferred in \(report.policy) module: \(reason)"
                            )
                        )
                    }
                case .counterexampleFound(let detail):
                    findings.append(
                        CheckFinding(
                            ruleID: "harness.axisB.counterexample",
                            severity: .error,
                            file: rel,
                            message: "counterexample in '\(rec.functionName)': \(detail)"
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
    }

    private func auditExportedRUP(
        checked: CheckedModule,
        rel: String,
        findings: inout [CheckFinding]
    ) -> Int {
        let obligations = Verifier.exportSMTObligations(checked)
        var verified = 0
        for ob in obligations {
            var budget = Budget(maxSteps: 2_000_000)
            do {
                let res = try SMTSolver.checkCertified(source: ob.smtLib2, budget: &budget)
                if res.result == SMTCheckResult.unsat, res.certificate?.verifiedByRUP == true {
                    verified += 1
                } else {
                    findings.append(
                        CheckFinding(
                            ruleID: "harness.axisB.kernelRUPFailed",
                            severity: .error,
                            file: rel,
                            message:
                                "independent RUP check failed on '\(ob.functionName).\(ob.obligationName)' (result=\(res.result.rawValue))"
                        )
                    )
                }
            } catch {
                findings.append(
                    CheckFinding(
                        ruleID: "harness.axisB.kernelError",
                        severity: .error,
                        file: rel,
                        message: "independent RUP solver error on '\(ob.functionName).\(ob.obligationName)': \(error)"
                    )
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
