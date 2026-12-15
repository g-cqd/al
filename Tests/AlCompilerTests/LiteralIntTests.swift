import AlParse
import Testing

@Suite("Exact literal arithmetic (LiteralInt)")
struct LiteralIntTests {
    private func lit(_ v: Int128) -> LiteralInt {
        let mag = v.magnitude
        return LiteralInt(
            limbs: [UInt64(truncatingIfNeeded: mag), UInt64(truncatingIfNeeded: mag >> 64)],
            isNegative: v < 0
        )
    }

    private func value(_ l: LiteralInt) -> Int128? {
        guard l.limbs.count <= 2 else { return nil }
        let mag = UInt128(l.limbs.first ?? 0) | (UInt128(l.limbs.count > 1 ? l.limbs[1] : 0) << 64)
        guard mag <= UInt128(Int128.max) + (l.isNegative ? 1 : 0) else { return nil }
        return l.isNegative ? (mag == UInt128(Int128.max) + 1 ? Int128.min : -Int128(mag)) : Int128(mag)
    }

    @Test("Arithmetic, shifts and bitwise ops agree with Int128 on random operands")
    func agreesWithInt128() {
        var state: UInt64 = 0x1234_5678_9ABC_DEF0
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        func operand() -> Int128 {
            switch next() % 4 {
                case 0: return Int128(Int64(bitPattern: next()))
                case 1: return Int128(next() % 1000) - 500
                case 2: return Int128(bitPattern: UInt128(next()) | UInt128(next() >> 2) << 64) >> 2
                default: return Int128(Int64(bitPattern: next()) >> Int(next() % 60))
            }
        }
        for _ in 0 ..< 4000 {
            let a = operand()
            let b = operand()
            let la = lit(a)
            let lb = lit(b)
            if let s = a.addingReportingOverflow(b) as (partialValue: Int128, overflow: Bool)?, !s.overflow {
                #expect(value(la.adding(lb)!) == s.partialValue, "\(a) + \(b)")
            }
            let d = a.subtractingReportingOverflow(b)
            if !d.overflow { #expect(value(la.subtracting(lb)!) == d.partialValue, "\(a) - \(b)") }
            let m = a.multipliedReportingOverflow(by: b)
            if !m.overflow { #expect(value(la.multiplied(by: lb)!) == m.partialValue, "\(a) * \(b)") }
            if b != 0, !(a == .min && b == -1) {
                let qr = la.quotientAndRemainder(dividingBy: lb)!
                #expect(value(qr.quotient) == a / b, "\(a) / \(b)")
                #expect(value(qr.remainder) == a % b, "\(a) % \(b)")
            }
            #expect(value(la.bitwise(lb, &)!) == a & b, "\(a) & \(b)")
            #expect(value(la.bitwise(lb, |)!) == a | b, "\(a) | \(b)")
            #expect(value(la.bitwise(lb, ^)!) == a ^ b, "\(a) ^ \(b)")
            #expect(value(la.bitNot()!) == ~a, "~\(a)")
            let k = Int(next() % 70)
            #expect(value(la.shiftedRight(k)!) == a >> k, "\(a) >> \(k)")
            if a.magnitude.leadingZeroBitCount > k + 1 { #expect(value(la.shiftedLeft(k)!) == a << k, "\(a) << \(k)") }
            #expect(la.description == String(a), "description of \(a)")
        }
    }

    @Test("Parsing, range checks, two's complement and the 256-bit bound")
    func parsingAndRanges() {
        #expect(LiteralInt.parse("18446744073709551615")?.fits(width: 64, signed: false) == true)
        #expect(LiteralInt.parse("18446744073709551615")?.fits(width: 64, signed: true) == false)
        #expect(LiteralInt.parse("0xFFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF_FFFF")?.fits(width: 128, signed: false) == true)
        #expect(
            LiteralInt.parse("0x1_0000_0000_0000_0000_0000_0000_0000_0000")?.fits(width: 128, signed: false) == false
        )
        #expect(LiteralInt(Int64.min).fits(width: 64, signed: true))
        #expect(!LiteralInt(Int64.min).subtracting(LiteralInt(Int64(1)))!.fits(width: 64, signed: true))
        #expect(LiteralInt(Int64(-1)).twosComplement(width: 128) == [UInt64.max, UInt64.max])
        #expect(LiteralInt(Int64(-1)).twosComplement(width: 8) == [0xFF])
        #expect(
            LiteralInt.parse("0b1010") == LiteralInt(Int64(10)) && LiteralInt.parse("0o17") == LiteralInt(Int64(15))
        )
        #expect(LiteralInt(Int64(256)).shiftedRight(1) == LiteralInt(Int64(128)))
        #expect(LiteralInt(Int64(1)).shiftedLeft(255) != nil && LiteralInt(Int64(1)).shiftedLeft(256) == nil)
        #expect(LiteralInt(Int64(-7)).int64Value == -7 && LiteralInt.parse("9223372036854775808")?.int64Value == nil)
    }
}
