internal import Contracts

/// Formally verified 1-based line-scope clamping invariants for `AlDoc`.
public enum AlDocContracts {
    /// Clamps a 1-based scope lower bound into a valid 0-based array index (`0 ..< lineCount`).
    @Pure
    @Proof(.realizes, .smt2("scopeStartIndex"))
    @Spec(
        requires: ["lineCount >= 1", "lineCount <= 10000000"],
        ensures: [
            "result >= 0",
            "result < lineCount",
            "implies(lowerLine >= 1 && lowerLine <= lineCount, result == lowerLine - 1)"
        ]
    )
    public static func scopeStartIndex(lowerLine: Int, lineCount: Int) -> Int {
        if lowerLine <= 1 { return 0 }
        let idx = lowerLine - 1
        return idx < lineCount ? idx : (lineCount - 1)
    }

    /// Clamps a 1-based scope upper bound into a valid 0-based array index (`0 ..< lineCount`).
    @Pure
    @Proof(.realizes, .smt2("scopeEndIndex"))
    @Spec(
        requires: ["lineCount >= 1", "lineCount <= 10000000"],
        ensures: [
            "result >= 0",
            "result < lineCount",
            "implies(upperLine >= 1 && upperLine <= lineCount, result == upperLine - 1)"
        ]
    )
    public static func scopeEndIndex(upperLine: Int, lineCount: Int) -> Int {
        if upperLine <= 1 { return 0 }
        let idx = upperLine - 1
        return idx < lineCount ? idx : (lineCount - 1)
    }
}
