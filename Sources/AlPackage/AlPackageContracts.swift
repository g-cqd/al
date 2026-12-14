internal import Contracts

/// Formally verified `BuildCache` envelope, key-safety, and capability-sandboxing invariants for `AlPackage`.
public enum AlPackageContracts {
    /// Strict ASCII character predicate for `BuildCache` filenames (`[0-9A-Za-z_-]` — blocks path traversal `../`).
    @Pure
    @Proof(.realizes, .smt2("isSafeCacheKeyByte"))
    @Spec(
        ensures: [
            "implies(byte == 47 || byte == 92 || byte == 46 || byte == 0, !result)",
            "implies(byte >= 48 && byte <= 57, result)",
            "implies(byte >= 65 && byte <= 90, result)",
            "implies(byte >= 97 && byte <= 122, result)"
        ]
    )
    public static func isSafeCacheKeyByte(_ byte: UInt8) -> Bool {
        (byte >= 48 && byte <= 57) || (byte >= 65 && byte <= 90) || (byte >= 97 && byte <= 122)
            || byte == 95 || byte == 45
    }

    /// Validates a `BuildCache` binary envelope header (`8`-byte magic + `64`-byte hex SHA-256 = `72` bytes).
    @Pure
    @Proof(.realizes, .smt2("isValidCacheEnvelopeLength"))
    @Spec(
        ensures: [
            "result == (totalBytes >= 72)",
            "implies(result, totalBytes - 72 >= 0)"
        ]
    )
    public static func isValidCacheEnvelopeLength(_ totalBytes: Int) -> Bool {
        totalBytes >= 72
    }

    /// Fail-closed dependency policy monotonicity (`modulePolicyRank >= minPolicyRank`).
    /// Ranks: `0 = draft`, `1 = safe`, `2 = proven`, `3 = sealed`.
    @Pure
    @Proof(.realizes, .smt2("dependencyPolicyAllowed"))
    @Spec(
        requires: ["modulePolicyRank >= 0", "modulePolicyRank <= 3", "minPolicyRank >= 0", "minPolicyRank <= 3"],
        ensures: [
            "result == (modulePolicyRank >= minPolicyRank)",
            "implies(modulePolicyRank < minPolicyRank, !result)"
        ]
    )
    public static func dependencyPolicyAllowed(modulePolicyRank: Int, minPolicyRank: Int) -> Bool {
        modulePolicyRank >= minPolicyRank
    }

    /// Fail-closed `native fun` FFI authorization rule (`CapabilityAudit`):
    /// a dependency declaring `native fun` is allowed iff `allow_effects` includes `unsafe` or `ffi`.
    @Pure
    @Proof(.realizes, .smt2("dependencyNativeAllowed"))
    @Spec(
        ensures: [
            "implies(!declaresNative, result)",
            "implies(declaresNative && !allowsUnsafe && !allowsFFI, !result)",
            "implies(declaresNative && (allowsUnsafe || allowsFFI), result)"
        ]
    )
    public static func dependencyNativeAllowed(declaresNative: Bool, allowsUnsafe: Bool, allowsFFI: Bool) -> Bool {
        !declaresNative || allowsUnsafe || allowsFFI
    }
}
