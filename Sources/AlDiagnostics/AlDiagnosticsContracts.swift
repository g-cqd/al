internal import Contracts

/// Formally verified clone-overlap deduplication and line-table invariants for `AlDiagnostics`.
public enum AlDiagnosticsContracts {
    /// Exact non-negative intersection length of half-open token intervals `[a0, a1)` and `[b0, b1)`.
    @Pure
    @Proof(.realizes, .smt2("intervalOverlap"))
    @Spec(
        requires: [
            "a0 >= 0", "a0 <= a1", "a1 <= 1073741824",
            "b0 >= 0", "b0 <= b1", "b1 <= 1073741824"
        ],
        ensures: [
            "result >= 0",
            "result <= a1 - a0",
            "result <= b1 - b0",
            "implies(a1 <= b0 || b1 <= a0, result == 0)"
        ]
    )
    public static func intervalOverlap(a0: Int, a1: Int, b0: Int, b1: Int) -> Int {
        let lo = a0 >= b0 ? a0 : b0
        let hi = a1 <= b1 ? a1 : b1
        return hi > lo ? (hi - lo) : 0
    }

    /// Redundant clone-match filter (`>= 50%` overlap on both sides of a shorter candidate pair).
    @Pure
    @Proof(.realizes, .smt2("isRedundantCloneOverlap"))
    @Spec(
        requires: [
            "overlapA >= 0", "overlapA <= 1073741824",
            "overlapB >= 0", "overlapB <= 1073741824",
            "length >= 1", "length <= 1073741824"
        ],
        ensures: [
            "result == (overlapA * 2 >= length && overlapB * 2 >= length)",
            "implies(overlapA == 0 || overlapB == 0, !result)"
        ]
    )
    public static func isRedundantCloneOverlap(overlapA: Int, overlapB: Int, length: Int) -> Bool {
        overlapA * 2 >= length && overlapB * 2 >= length
    }
}
