internal import Contracts

/// Formally verified C11/Swift 6 FFI safety invariants for `AlBindgenSwift`.
public enum AlBindgenSwiftContracts {
    /// Determines whether a C11 ABI parameter requires explicit zeroization on exit (`secret` qualifier).
    @Pure
    @Proof(.realizes, .smt2("requiresZeroizeOnExit"))
    @Spec(
        ensures: [
            "result == (isSecret && byteSize > 0)",
            "implies(!isSecret, !result)",
            "implies(byteSize <= 0, !result)"
        ]
    )
    public static func requiresZeroizeOnExit(isSecret: Bool, byteSize: Int) -> Bool {
        isSecret && byteSize > 0
    }

    /// Validates that a C11 `al_span_*` thunk parameter carries a non-negative element count before bridging to Swift.
    @Pure
    @Proof(.realizes, .smt2("isValidBridgedSpan"))
    @Spec(
        ensures: [
            "result == (count >= 0 && (count == 0 || hasNonNullPointer))",
            "implies(count < 0, !result)",
            "implies(count > 0 && !hasNonNullPointer, !result)"
        ]
    )
    public static func isValidBridgedSpan(count: Int, hasNonNullPointer: Bool) -> Bool {
        count >= 0 && (count == 0 || hasNonNullPointer)
    }
}
