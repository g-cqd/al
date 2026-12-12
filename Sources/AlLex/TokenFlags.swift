/// 4-bit layout and literal metadata flags packed into every ``Token``.
public struct TokenFlags: OptionSet, Sendable, Equatable, Hashable {
    public let rawValue: UInt8

    public init(rawValue: UInt8) {
        self.rawValue = rawValue
    }

    /// At least one `\n` preceded this token (avoids emitting separate newline tokens).
    public static let newlineBefore = TokenFlags(rawValue: 1 << 0)
    /// Zero whitespace or comments separated this token from its predecessor.
    public static let adjacentPrev = TokenFlags(rawValue: 1 << 1)
    /// Extended raw string literal (`#"..."#` or `#"""..."""#`).
    public static let rawLiteral = TokenFlags(rawValue: 1 << 2)
    /// Literal contained escape sequences or `\(...)` interpolation.
    public static let hasEscape = TokenFlags(rawValue: 1 << 3)
}
