internal import Contracts

/// Formally verified lint violation bitmask decoding and effective function-line-limit invariants for `AlLint`.
public enum AlLintContracts {
    /// Resolves effective function-line budget from `maxFunctionStatements` (default `45 -> 80` physical lines).
    @Pure
    @Proof(.realizes, .smt2("effectiveFunctionLineLimit"))
    @Spec(
        requires: ["maxFunctionStatements >= 1", "maxFunctionStatements <= 10000"],
        ensures: [
            "result >= 1",
            "implies(maxFunctionStatements == 45, result == 80)",
            "implies(maxFunctionStatements != 45, result == maxFunctionStatements)"
        ]
    )
    public static func effectiveFunctionLineLimit(maxFunctionStatements: Int) -> Int {
        maxFunctionStatements == 45 ? 80 : maxFunctionStatements
    }

    /// Computes the active violation bitmask after applying `enforceLowerCamelCase` policy gating (bit 5 = `32`).
    @Pure
    @Proof(.realizes, .smt2("filterViolationMask"))
    @Spec(
        ensures: [
            "(result & 31) == (rawMask & 31)",
            "implies(enforceLowerCamelCase, (result & 32) == (rawMask & 32))",
            "implies(!enforceLowerCamelCase, (result & 32) == 0)",
            "result <= 63"
        ]
    )
    public static func filterViolationMask(_ rawMask: UInt64, enforceLowerCamelCase: Bool) -> UInt64 {
        let base = rawMask & 31
        return enforceLowerCamelCase ? (base | (rawMask & 32)) : base
    }
}
