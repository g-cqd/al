internal import Foundation

/// Quality gate configuration matching Litmus's CI gate invariants (score, proof score, regression drop, new survivors, comparability).
public struct AlMutationQualityGate: Sendable {
    public let minimumScore: Double?
    public let minimumProofScore: Double?
    public let maximumScoreDrop: Double?
    public let failOnNewSurvivors: Bool
    public let strict: Bool

    public init(
        minimumScore: Double? = nil,
        minimumProofScore: Double? = nil,
        maximumScoreDrop: Double? = nil,
        failOnNewSurvivors: Bool = false,
        strict: Bool = false
    ) {
        self.minimumScore = minimumScore
        self.minimumProofScore = minimumProofScore
        self.maximumScoreDrop = maximumScoreDrop
        self.failOnNewSurvivors = failOnNewSurvivors
        self.strict = strict
    }

    public struct Evaluation: Sendable, Equatable {
        public let passed: Bool
        public let failures: [String]
    }

    public func evaluate(
        current: AlMutationRunReport,
        baseline: AlMutationRunReport? = nil
    ) -> Evaluation {
        var failures: [String] = []
        // Fail closed: a file that could not be analyzed has no mutation score to trust.
        for file in current.unanalyzed ?? [] {
            failures.append("\(file.path) was not analyzed: \(file.reason)")
        }

        if let minScore = minimumScore, current.mutationScorePercent + 1e-9 < minScore {
            failures.append(
                String(
                    format: "mutation score %.1f%% is below minimum %.1f%%",
                    current.mutationScorePercent,
                    minScore
                )
            )
        }
        if let minProof = minimumProofScore, current.proofScorePercent + 1e-9 < minProof {
            failures.append(
                String(
                    format: "formal proof score %.1f%% is below minimum %.1f%%",
                    current.proofScorePercent,
                    minProof
                )
            )
        }
        if strict,
            !AlMutateContracts.strictMutationGatePassed(
                unanalyzed: current.unanalyzed?.count ?? 0,
                survived: current.survivedMutants,
                uncovered: current.uncoveredMutants,
                stale: current.staleAcceptances.count
            )
        {
            if current.survivedMutants > 0 {
                failures.append("strict gate failed: \(current.survivedMutants) surviving mutant(s)")
            }
            if current.uncoveredMutants > 0 {
                failures.append("strict gate failed: \(current.uncoveredMutants) uncovered mutant(s)")
            }
            if !current.staleAcceptances.isEmpty {
                failures.append("strict gate failed: \(current.staleAcceptances.count) stale acceptance(s)")
            }
        }

        if let baseline {
            // Litmus comparability invariant: refuse comparing runs with mismatched tier/oracle/subsumption/files.
            if let mismatch = comparabilityError(current: current, baseline: baseline) {
                failures.append(mismatch)
            } else {
                if let maxDrop = maximumScoreDrop {
                    let drop = baseline.mutationScorePercent - current.mutationScorePercent
                    if drop > maxDrop + 1e-9 {
                        failures.append(
                            String(
                                format: "mutation score dropped %.1fpp (%.1f%% -> %.1f%%), exceeding max %.1fpp",
                                drop,
                                baseline.mutationScorePercent,
                                current.mutationScorePercent,
                                maxDrop
                            )
                        )
                    }
                }
                if failOnNewSurvivors {
                    let baseSurv = Set(baseline.outcomes.filter { $0.verdict == .survived }.map(\.id))
                    let newSurv = current.outcomes.filter { $0.verdict == .survived && !baseSurv.contains($0.id) }
                    if !newSurv.isEmpty {
                        failures.append("new-survivors gate failed: \(newSurv.count) newly surviving mutant(s)")
                    }
                }
            }
        } else if maximumScoreDrop != nil || failOnNewSurvivors {
            failures.append("baseline report is required for --maximum-score-drop / --gate new-survivors")
        }

        return Evaluation(passed: failures.isEmpty, failures: failures)
    }

    private func comparabilityError(current: AlMutationRunReport, baseline: AlMutationRunReport) -> String? {
        if current.oracle != baseline.oracle {
            return "baseline incomparable: oracle '\(baseline.oracle.rawValue)' != '\(current.oracle.rawValue)'"
        }
        if current.tier != baseline.tier {
            return "baseline incomparable: tier '\(baseline.tier.rawValue)' != '\(current.tier.rawValue)'"
        }
        if current.subsumption != baseline.subsumption {
            return
                "baseline incomparable: subsumption '\(baseline.subsumption.rawValue)' != '\(current.subsumption.rawValue)'"
        }
        if Set(current.files) != Set(baseline.files) {
            return "baseline incomparable: file sets differ (\(baseline.files.count) vs \(current.files.count))"
        }
        return nil
    }
}
