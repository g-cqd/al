internal import Contracts

/// Formally verified 8-byte packed token bit-layout and literal-length invariants for `AlLex`.
///
/// Layout of every packed `UInt64` token emitted by `bootstrap/lexer`:
/// `[kind: 8 (bits 63..56) | flags: 4 (bits 55..52) | length: 20 (bits 51..32) | offset: 32 (bits 31..0)]`.
public enum AlLexContracts {
    /// Extracts the 8-bit `TokenKind` tag from a packed token word.
    @Pure
    @Proof(.realizes, .smt2("unpackTokenKind"))
    @Spec(ensures: ["result == UInt8((word >> 56) & 0xFF)"])
    public static func unpackTokenKind(_ word: UInt64) -> UInt8 {
        UInt8((word >> 56) & 0xFF)
    }

    /// Extracts the 4-bit `TokenFlags` nibble (`0...15`) from a packed token word.
    @Pure
    @Proof(.realizes, .smt2("unpackTokenFlags"))
    @Spec(ensures: ["result <= 15", "result == UInt8((word >> 52) & 0x0F)"])
    public static func unpackTokenFlags(_ word: UInt64) -> UInt8 {
        UInt8((word >> 52) & 0x0F)
    }

    /// Extracts the 20-bit token byte length (`0...1_048_575`) from a packed token word.
    @Pure
    @Proof(.realizes, .smt2("unpackTokenLength"))
    @Spec(ensures: ["result <= 1048575", "result == UInt32((word >> 32) & 0xFFFFF)"])
    public static func unpackTokenLength(_ word: UInt64) -> UInt32 {
        UInt32((word >> 32) & 0xF_FFFF)
    }

    /// Extracts the 32-bit UTF-8 starting byte offset from a packed token word.
    @Pure
    @Proof(.realizes, .smt2("unpackTokenOffset"))
    @Spec(ensures: ["result == UInt32(word & 0xFFFFFFFF)"])
    public static func unpackTokenOffset(_ word: UInt64) -> UInt32 {
        UInt32(word & 0xFFFF_FFFF)
    }

    /// Packs `(kind, flags, length, offset)` into an 8-byte token word and proves exact round-trip invertibility.
    @Pure
    @Proof(.realizes, .smt2("packTokenWord"))
    @Spec(
        requires: ["flags <= 15", "length <= 1048575"],
        ensures: [
            "((result >> 56) & 0xFF) == UInt64(kind)",
            "((result >> 52) & 0x0F) == UInt64(flags)",
            "((result >> 32) & 0xFFFFF) == UInt64(length)",
            "(result & 0xFFFFFFFF) == UInt64(offset)"
        ]
    )
    public static func packTokenWord(kind: UInt8, flags: UInt8, length: UInt32, offset: UInt32) -> UInt64 {
        (UInt64(kind) << 56) | (UInt64(flags) << 52) | (UInt64(length) << 32) | UInt64(offset)
    }

    /// Allocates the adaptive initial packed token buffer capacity (`>= 64`, `byteCount / 2 + 64`)
    /// without overflow, avoiding allocating 8 bytes per input byte on typical files.
    @Pure
    @Proof(.realizes, .smt2("adaptiveInitialTokenCapacity"))
    @Spec(
        requires: ["byteCount >= 0", "byteCount <= 1073741824"],
        ensures: ["result >= 64", "result <= byteCount + 64"]
    )
    public static func adaptiveInitialTokenCapacity(byteCount: Int) -> Int {
        (byteCount >> 1) + 64
    }

    /// Determines whether the adaptive lexer output buffer saturated (`count >= initialCap - 1`)
    /// and must be retried with worst-case `tokenBufferCapacity(byteCount:)`.
    @Pure
    @Proof(.realizes, .smt2("needsFullTokenCapacityRetry"))
    @Spec(
        requires: [
            "count >= 0",
            "count <= initialCap",
            "initialCap >= 64",
            "byteCount >= 0",
            "byteCount <= 1073741824"
        ],
        ensures: [
            "result == (count >= initialCap - 1 && initialCap < byteCount + 16)",
            "implies(initialCap >= byteCount + 16, !result)",
            "implies(count < initialCap - 1, !result)"
        ]
    )
    public static func needsFullTokenCapacityRetry(count: Int, initialCap: Int, byteCount: Int) -> Bool {
        count >= initialCap - 1 && initialCap < byteCount + 16
    }

    /// Allocates the worst-case packed token buffer capacity (`>= 16`, `>= byteCount + 16`) without overflow.
    @Pure
    @Proof(.realizes, .smt2("tokenBufferCapacity"))
    @Spec(
        requires: ["byteCount >= 0", "byteCount <= 1073741824"],
        ensures: ["result >= 16", "result == byteCount + 16"]
    )
    public static func tokenBufferCapacity(byteCount: Int) -> Int {
        byteCount + 16
    }

    /// Detects 20-bit string-literal length overflow (`> 1,048,575` bytes) when a literal did not close cleanly.
    @Pure
    @Proof(.realizes, .smt2("literalExceeds20BitLength"))
    @Spec(
        requires: ["spanAvailable >= 0"],
        ensures: [
            "result == (spanAvailable > 1048575 && !closesCleanly)",
            "implies(closesCleanly, !result)",
            "implies(spanAvailable <= 1048575, !result)"
        ]
    )
    public static func literalExceeds20BitLength(spanAvailable: Int, closesCleanly: Bool) -> Bool {
        spanAvailable > 0xF_FFFF && !closesCleanly
    }
}
