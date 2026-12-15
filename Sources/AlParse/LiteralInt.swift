/// Exact integer arithmetic for compile-time literal evaluation (the Go/Zig model: integer literals and expressions
/// made only of literals are evaluated exactly, then must fit the type they are used at). Values are sign-magnitude
/// with up to 256 magnitude bits; anything larger is reported as out of range rather than wrapped.
public struct LiteralInt: Sendable, Equatable, Hashable, Comparable, CustomStringConvertible {
    /// Little-endian 64-bit limbs of the magnitude, without trailing zero limbs (zero is `[]`).
    public let limbs: [UInt64]
    public let isNegative: Bool

    public static let maxLimbs = 4
    public static let zero = LiteralInt(limbs: [], isNegative: false)

    public init(limbs: [UInt64], isNegative: Bool) {
        var trimmed = limbs
        while trimmed.last == 0 { trimmed.removeLast() }
        self.limbs = trimmed
        self.isNegative = isNegative && !trimmed.isEmpty
    }

    public init(_ value: Int64) {
        self.init(limbs: [value.magnitude], isNegative: value < 0)
    }

    public init(_ value: UInt64) {
        self.init(limbs: [value], isNegative: false)
    }

    /// The value as an `Int64`, if it fits.
    public var int64Value: Int64? {
        guard limbs.count <= 1 else { return nil }
        let m = limbs.first ?? 0
        if isNegative { return m <= UInt64(Int64.max) + 1 ? Int64(truncatingIfNeeded: 0 &- m) : nil }
        return m <= UInt64(Int64.max) ? Int64(m) : nil
    }

    public var isZero: Bool { limbs.isEmpty }

    /// Whether the value fits an integer of `width` bits, signed or not.
    public func fits(width: Int, signed: Bool) -> Bool {
        let bits = magnitudeBitLength
        if !signed { return !isNegative && bits <= width }
        if !isNegative { return bits <= width - 1 }
        // -2^(w-1) is the only value needing w bits of magnitude.
        if bits < width { return true }
        return bits == width && limbsArePowerOfTwo
    }

    /// The low `width` bits in two's complement, as little-endian 64-bit limbs (for code generation and SMT).
    public func twosComplement(width: Int) -> [UInt64] {
        let count = (width + 63) / 64
        var out = Array(limbs.prefix(count)) + Array(repeating: 0, count: max(0, count - limbs.count))
        if isNegative {
            var carry: UInt64 = 1
            for i in 0 ..< count {
                let (sum, overflow) = (~out[i]).addingReportingOverflow(carry)
                out[i] = sum
                carry = overflow ? 1 : 0
            }
        }
        let extra = count * 64 - width
        if extra > 0, count > 0 { out[count - 1] &= UInt64.max >> UInt64(extra) }
        return out
    }

    /// Decimal text, used for LLVM integer constants of any width.
    public var description: String {
        if limbs.isEmpty { return "0" }
        var digits: [Character] = []
        var current = limbs
        while !current.isEmpty {
            var remainder: UInt64 = 0
            for i in stride(from: current.count - 1, through: 0, by: -1) {
                let (q, r) = UInt64(10).dividingFullWidth((remainder, current[i]))
                current[i] = q
                remainder = r
            }
            while current.last == 0 { current.removeLast() }
            digits.append(Character(String(remainder)))
        }
        return (isNegative ? "-" : "") + String(digits.reversed())
    }

    public static func < (lhs: LiteralInt, rhs: LiteralInt) -> Bool {
        if lhs.isNegative != rhs.isNegative { return lhs.isNegative }
        let magnitudeLess = compareMagnitude(lhs.limbs, rhs.limbs) < 0
        let magnitudeGreater = compareMagnitude(lhs.limbs, rhs.limbs) > 0
        return lhs.isNegative ? magnitudeGreater : magnitudeLess
    }

    // MARK: - Internals

    var magnitudeBitLength: Int {
        guard let top = limbs.last else { return 0 }
        return (limbs.count - 1) * 64 + (64 - top.leadingZeroBitCount)
    }

    private var limbsArePowerOfTwo: Bool {
        guard let top = limbs.last, top.nonzeroBitCount == 1 else { return false }
        return limbs.dropLast().allSatisfy { $0 == 0 }
    }

    static func compareMagnitude(_ a: [UInt64], _ b: [UInt64]) -> Int {
        if a.count != b.count { return a.count < b.count ? -1 : 1 }
        for i in stride(from: a.count - 1, through: 0, by: -1) where a[i] != b[i] {
            return a[i] < b[i] ? -1 : 1
        }
        return 0
    }
}
