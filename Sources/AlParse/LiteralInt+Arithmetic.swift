/// Exact arithmetic on `LiteralInt`. Every operation returns `nil` when the exact result needs more than
/// `LiteralInt.maxLimbs` limbs (256 bits), so callers report "out of range" instead of wrapping.
extension LiteralInt {
    public static func parse(_ raw: String) -> LiteralInt? {
        let clean = raw.filter { $0 != "_" }.lowercased()
        let (digits, radix): (Substring, UInt64) =
            if clean.hasPrefix("0x") {
                (clean.dropFirst(2), 16)
            } else if clean.hasPrefix("0b") {
                (clean.dropFirst(2), 2)
            } else if clean.hasPrefix("0o") {
                (clean.dropFirst(2), 8)
            } else {
                (Substring(clean), 10)
            }
        guard !digits.isEmpty else { return nil }
        var value = LiteralInt.zero
        for ch in digits {
            guard let d = ch.hexDigitValue, UInt64(d) < radix else { return nil }
            guard let scaled = value.multiplied(by: LiteralInt(radix)), let next = scaled.adding(LiteralInt(UInt64(d)))
            else { return nil }
            value = next
        }
        return value
    }

    public func negated() -> LiteralInt { LiteralInt(limbs: limbs, isNegative: !isNegative) }

    public func adding(_ other: LiteralInt) -> LiteralInt? {
        if isNegative == other.isNegative {
            return Self.bounded(Self.addMagnitudes(limbs, other.limbs), negative: isNegative)
        }
        let cmp = Self.compareMagnitude(limbs, other.limbs)
        if cmp == 0 { return .zero }
        return cmp > 0
            ? LiteralInt(limbs: Self.subtractMagnitudes(limbs, other.limbs), isNegative: isNegative)
            : LiteralInt(limbs: Self.subtractMagnitudes(other.limbs, limbs), isNegative: other.isNegative)
    }

    public func subtracting(_ other: LiteralInt) -> LiteralInt? { adding(other.negated()) }

    public func multiplied(by other: LiteralInt) -> LiteralInt? {
        if isZero || other.isZero { return .zero }
        var out = [UInt64](repeating: 0, count: limbs.count + other.limbs.count)
        for (i, a) in limbs.enumerated() {
            var carry: UInt64 = 0
            for (j, b) in other.limbs.enumerated() {
                let (hi, lo) = a.multipliedFullWidth(by: b)
                let (s1, o1) = out[i + j].addingReportingOverflow(lo)
                let (s2, o2) = s1.addingReportingOverflow(carry)
                out[i + j] = s2
                carry = hi &+ (o1 ? 1 : 0) &+ (o2 ? 1 : 0)
            }
            var k = i + other.limbs.count
            while carry != 0, k < out.count {
                let (s, o) = out[k].addingReportingOverflow(carry)
                out[k] = s
                carry = o ? 1 : 0
                k += 1
            }
        }
        return Self.bounded(out, negative: isNegative != other.isNegative)
    }

    /// Truncating division and remainder (`-7 / 2 == -3`, `-7 % 2 == -1`), as al's `/` and `%`. `nil` for zero.
    public func quotientAndRemainder(dividingBy other: LiteralInt) -> (quotient: LiteralInt, remainder: LiteralInt)? {
        guard !other.isZero else { return nil }
        var quotient = [UInt64](repeating: 0, count: limbs.count)
        var remainder: [UInt64] = []
        for bit in stride(from: magnitudeBitLength - 1, through: 0, by: -1) {
            remainder = Self.shiftLeftOne(remainder, inBit: (limbs[bit / 64] >> UInt64(bit % 64)) & 1)
            if Self.compareMagnitude(remainder, other.limbs) >= 0 {
                remainder = Self.subtractMagnitudes(remainder, other.limbs)
                quotient[bit / 64] |= 1 << UInt64(bit % 64)
            }
        }
        return (
            LiteralInt(limbs: quotient, isNegative: isNegative != other.isNegative),
            LiteralInt(limbs: remainder, isNegative: isNegative)
        )
    }

    public func shiftedLeft(_ count: Int) -> LiteralInt? {
        guard count >= 0 else { return nil }
        if isZero { return self }
        guard magnitudeBitLength + count <= Self.maxLimbs * 64 else { return nil }
        let limbShift = count / 64
        let bitShift = UInt64(count % 64)
        var out = [UInt64](repeating: 0, count: limbs.count + limbShift + 1)
        for (i, l) in limbs.enumerated() {
            out[i + limbShift] |= l << bitShift
            if bitShift > 0 { out[i + limbShift + 1] |= l >> (64 - bitShift) }
        }
        return LiteralInt(limbs: out, isNegative: isNegative)
    }

    /// Arithmetic right shift (rounds toward negative infinity for negative values, as `ashr`).
    public func shiftedRight(_ count: Int) -> LiteralInt? {
        guard count >= 0 else { return nil }
        let limbShift = count / 64
        let bitShift = UInt64(count % 64)
        guard limbShift < limbs.count else { return isNegative ? LiteralInt(Int64(-1)) : .zero }
        var out = [UInt64](repeating: 0, count: limbs.count - limbShift)
        for i in 0 ..< out.count {
            out[i] = limbs[i + limbShift] >> bitShift
            if bitShift > 0, i + limbShift + 1 < limbs.count { out[i] |= limbs[i + limbShift + 1] << (64 - bitShift) }
        }
        let shifted = LiteralInt(limbs: out, isNegative: isNegative)
        guard isNegative else { return shifted }
        // Floor: if any shifted-out bit was set, round away from zero.
        let droppedAny = (0 ..< min(count, magnitudeBitLength))
            .contains { (limbs[$0 / 64] >> UInt64($0 % 64)) & 1 == 1 }
        return droppedAny ? shifted.subtracting(LiteralInt(Int64(1))) : shifted
    }

    /// Bitwise operations on the infinite two's-complement representation (`~x == -x - 1`).
    public func bitwise(_ other: LiteralInt, _ op: (UInt64, UInt64) -> UInt64) -> LiteralInt? {
        let width = (Swift.max(limbs.count, other.limbs.count) + 1) * 64
        guard width <= (Self.maxLimbs + 1) * 64 else { return nil }
        let a = twosComplement(width: width)
        let b = other.twosComplement(width: width)
        let raw = zip(a, b).map { op($0, $1) }
        let result = Self.fromTwosComplement(raw)
        return result.limbs.count <= Self.maxLimbs ? result : nil
    }

    public func bitNot() -> LiteralInt? { negated().subtracting(LiteralInt(Int64(1))) }

    // MARK: - Internals

    static func fromTwosComplement(_ raw: [UInt64]) -> LiteralInt {
        guard let top = raw.last, top >> 63 == 1 else { return LiteralInt(limbs: raw, isNegative: false) }
        var mag = raw.map { ~$0 }
        var carry: UInt64 = 1
        for i in 0 ..< mag.count {
            let (s, o) = mag[i].addingReportingOverflow(carry)
            mag[i] = s
            carry = o ? 1 : 0
        }
        return LiteralInt(limbs: mag, isNegative: true)
    }

    private static func bounded(_ magnitude: [UInt64], negative: Bool) -> LiteralInt? {
        let value = LiteralInt(limbs: magnitude, isNegative: negative)
        return value.limbs.count <= maxLimbs ? value : nil
    }

    private static func addMagnitudes(_ a: [UInt64], _ b: [UInt64]) -> [UInt64] {
        var out: [UInt64] = []
        var carry: UInt64 = 0
        for i in 0 ..< Swift.max(a.count, b.count) {
            let (s1, o1) = (i < a.count ? a[i] : 0).addingReportingOverflow(i < b.count ? b[i] : 0)
            let (s2, o2) = s1.addingReportingOverflow(carry)
            out.append(s2)
            carry = (o1 ? 1 : 0) + (o2 ? 1 : 0)
        }
        if carry > 0 { out.append(carry) }
        return out
    }

    /// `a - b` for magnitudes with `a >= b`.
    private static func subtractMagnitudes(_ a: [UInt64], _ b: [UInt64]) -> [UInt64] {
        var out: [UInt64] = []
        var borrow: UInt64 = 0
        for i in 0 ..< a.count {
            let (d1, o1) = a[i].subtractingReportingOverflow(i < b.count ? b[i] : 0)
            let (d2, o2) = d1.subtractingReportingOverflow(borrow)
            out.append(d2)
            borrow = (o1 ? 1 : 0) + (o2 ? 1 : 0)
        }
        while out.last == 0 { out.removeLast() }
        return out
    }

    private static func shiftLeftOne(_ a: [UInt64], inBit: UInt64) -> [UInt64] {
        var out: [UInt64] = []
        var carry = inBit
        for l in a {
            out.append((l << 1) | carry)
            carry = l >> 63
        }
        if carry != 0 { out.append(carry) }
        return out
    }
}
