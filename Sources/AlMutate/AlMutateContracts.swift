internal import Contracts

/// Formally verified mutant-count accounting, truncation, regression-drop, and fail-closed
/// strict CI quality gate invariants for `AlMutate`.
public enum AlMutateContracts {
    /// Total counted mutants (`killed + survived + uncovered`) without signed overflow.
    @Pure
    @Proof(.realizes, .smt2("countedMutantTotal"))
    @Spec(
        requires: [
            "killed >= 0", "killed <= 10000000",
            "survived >= 0", "survived <= 10000000",
            "uncovered >= 0", "uncovered <= 10000000"
        ],
        ensures: [
            "result == killed + survived + uncovered",
            "result >= killed",
            "implies(survived == 0 && uncovered == 0, result == killed)"
        ]
    )
    public static func countedMutantTotal(killed: Int, survived: Int, uncovered: Int) -> Int {
        killed + survived + uncovered
    }

    /// Number of planned sites dropped when a function exceeds `--max-per-function`.
    @Pure
    @Proof(.realizes, .smt2("truncatedMutantCount"))
    @Spec(
        requires: ["planned >= 0", "limit >= 1"],
        ensures: [
            "result >= 0",
            "result <= planned",
            "implies(planned <= limit, result == 0)",
            "implies(planned > limit, result == planned - limit)"
        ]
    )
    public static func truncatedMutantCount(planned: Int, limit: Int) -> Int {
        planned > limit ? (planned - limit) : 0
    }

    /// Exact integer basis-point regression check (`0...10000`, where `10000 == 100.00%`):
    /// passes iff score did not drop by more than `maxDropBps` from `baselineBps`.
    @Pure
    @Proof(.realizes, .smt2("scoreDropWithinLimit"))
    @Spec(
        requires: [
            "baselineBps >= 0", "baselineBps <= 10000",
            "currentBps >= 0", "currentBps <= 10000",
            "maxDropBps >= 0", "maxDropBps <= 10000"
        ],
        ensures: [
            "implies(currentBps >= baselineBps, result)",
            "implies(currentBps < baselineBps && (baselineBps - currentBps) > maxDropBps, !result)",
            "implies(currentBps < baselineBps && (baselineBps - currentBps) <= maxDropBps, result)"
        ]
    )
    public static func scoreDropWithinLimit(baselineBps: Int, currentBps: Int, maxDropBps: Int) -> Bool {
        if currentBps >= baselineBps { return true }
        return (baselineBps - currentBps) <= maxDropBps
    }

    /// Fail-closed strict mutation CI quality gate: passes iff zero unanalyzed files, zero surviving mutants,
    /// zero uncovered mutants, and zero stale acceptance entries.
    @Pure
    @Proof(.realizes, .smt2("strictMutationGatePassed"))
    @Spec(
        requires: ["unanalyzed >= 0", "survived >= 0", "uncovered >= 0", "stale >= 0"],
        ensures: [
            "implies(unanalyzed > 0, !result)",
            "implies(survived > 0, !result)",
            "implies(uncovered > 0, !result)",
            "implies(stale > 0, !result)",
            "implies(unanalyzed == 0 && survived == 0 && uncovered == 0 && stale == 0, result)"
        ]
    )
    public static func strictMutationGatePassed(
        unanalyzed: Int,
        survived: Int,
        uncovered: Int,
        stale: Int
    ) -> Bool {
        unanalyzed == 0 && survived == 0 && uncovered == 0 && stale == 0
    }
}
