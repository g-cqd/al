internal import Contracts

/// Formally verified symbolic dimension divisibility, alignment, and tile-shape invariants for `AlIR`.
public enum AlIRContracts {
    /// Checks whether a constant positive dimension `value` is strictly divisible by `factor`.
    @Pure
    @Proof(.realizes, .smt2("isConstantDivisible"))
    @Spec(
        ensures: [
            "implies(factor <= 0, !result)",
            "implies(value <= 0, !result)",
            "implies(result, factor > 0 && value >= factor && (value % factor) == 0)"
        ]
    )
    public static func isConstantDivisible(value: Int, factor: Int) -> Bool {
        factor > 0 && value > 0 && (value % factor) == 0
    }

    /// Checks whether a symbolic dimension with proven `lowerBound` and `knownDivisor` is divisible by `factor`.
    @Pure
    @Proof(.realizes, .smt2("isSymbolicDivisible"))
    @Spec(
        ensures: [
            "implies(factor <= 0, !result)",
            "implies(lowerBound < factor, !result)",
            "implies(result, factor > 0 && lowerBound >= factor && knownDivisor > 0 && (knownDivisor % factor) == 0)"
        ]
    )
    public static func isSymbolicDivisible(lowerBound: Int, knownDivisor: Int, factor: Int) -> Bool {
        factor > 0 && lowerBound >= factor && knownDivisor > 0 && (knownDivisor % factor) == 0
    }

    /// Validates that a tensor row alignment is a supported power of two (`1`, `2`, `4`, `8`, `16`, `32`, `64`, `128`).
    @Pure
    @Proof(.realizes, .smt2("isValidRowAlignment"))
    @Spec(
        ensures: [
            "implies(result, bytes >= 1 && bytes <= 128 && (bytes & (bytes - 1)) == 0)",
            "implies(bytes <= 0 || bytes > 128, !result)"
        ]
    )
    public static func isValidRowAlignment(_ bytes: Int) -> Bool {
        bytes >= 1 && bytes <= 128 && (bytes & (bytes - 1)) == 0
    }
}
