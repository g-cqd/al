/// Compact 8-byte packed token: 8-bit kind, 4-bit flags, 20-bit byte length, 32-bit byte offset.
public struct Token: Sendable, Equatable, Hashable {
    public let raw: UInt64

    /// Zero-cost direct initializer from a pre-packed `al_lex_tokenize` 64-bit word.
    @inlinable
    public init(raw: UInt64) {
        self.raw = raw
    }

    @inlinable
    public init(kind: TokenKind, flags: TokenFlags, offset: UInt32, length: UInt32) {
        let clampedLen = min(length, 0xFFFFF)
        let lo = UInt64(offset)
        let hi =
            (UInt64(kind.rawValue) << 56)
            | (UInt64(flags.rawValue & 0x0F) << 52)
            | (UInt64(clampedLen) << 32)
        self.raw = hi | lo
    }

    @inlinable public var kind: TokenKind {
        TokenKind(rawValue: UInt8(truncatingIfNeeded: raw >> 56)) ?? .invalid
    }

    @inlinable public var flags: TokenFlags {
        TokenFlags(rawValue: UInt8((raw >> 52) & 0x0F))
    }

    @inlinable public var offset: Int {
        Int(UInt32(truncatingIfNeeded: raw))
    }

    @inlinable public var length: Int {
        Int((raw >> 32) & 0xFFFFF)
    }

    @inlinable public var newlineBefore: Bool { flags.contains(.newlineBefore) }
    @inlinable public var adjacentPrev: Bool { flags.contains(.adjacentPrev) }
}
