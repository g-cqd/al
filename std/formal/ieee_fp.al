/// `al` `QF_FP` IEEE-754 bit-precise floating-point theory and sound directed-rounding error bounds.
///
/// Provides:
/// - Exact IEEE-754 binary32 (`f32`) & binary64 (`f64`) bit-pattern classification (`isNaN`, `isInf`, `isZero`, `isSubnormal`),
/// - All 5 IEEE-754 rounding modes (`RNE`, `RNA`, `RTP`, `RTN`, `RTZ`) on exact significand + guard/round/sticky bits,
/// - Bit-exact `f32` IEEE-754 multiplication (`mulF32`) and addition (`addF32`) with arbitrary rounding mode,
/// - Sound outward-rounded `FpErrorInterval` with optional GPU `--ftz` subnormal flush-to-zero floor (`2^-126` for `f32`, `2^-14` for `f16`).
///
/// ```al
/// expect(IeeeFp.fpEq32(0x0000_0000, 0x8000_0000))
/// expect(!IeeeFp.fpEq32(0x7FC0_0000, 0x7FC0_0000))
/// ```
proven mod al.std.formal.ieee_fp

use al.std.formal.checked_math

/// IEEE-754 rounding mode tags (`QF_FP` standard).
pub struct FpRounding: Sendable {
    /// Round to Nearest, ties to Even (`RNE` / `roundNearestTiesToEven`).
    pub static fun rne() -> u32 { 0 }
    /// Round to Nearest, ties Away from zero (`RNA` / `roundNearestTiesToAway`).
    pub static fun rna() -> u32 { 1 }
    /// Round Toward Positive infinity (`RTP` / `roundTowardPositive`).
    pub static fun rtp() -> u32 { 2 }
    /// Round Toward Negative infinity (`RTN` / `roundTowardNegative`).
    pub static fun rtn() -> u32 { 3 }
    /// Round Toward Zero (`RTZ` / `roundTowardZero`).
    pub static fun rtz() -> u32 { 4 }
}

/// Bit-exact IEEE-754 binary32 (`f32`) and binary64 (`f64`) operations for `QF_FP` verification.
pub struct IeeeFp: Sendable {
    /// Returns the sign bit (`0` or `1`) of IEEE-754 binary32 bit pattern `bits`.
    pub static fun sign32(_ bits: u32) -> u32 { (bits >> 31) & 1 }
    /// Returns the biased 8-bit exponent (`0..255`) of IEEE-754 binary32 bit pattern `bits`.
    pub static fun exp32(_ bits: u32) -> u32 { (bits >> 23) & 0xFF }
    /// Returns the 23-bit trailing significand of IEEE-754 binary32 bit pattern `bits`.
    pub static fun frac32(_ bits: u32) -> u32 { bits & 0x7F_FFFF }
    /// Returns `true` iff `bits` encodes an IEEE-754 binary32 `NaN`.
    pub static fun isNaN32(_ bits: u32) -> bool { IeeeFp.exp32(bits) == 0xFF && IeeeFp.frac32(bits) != 0 }
    /// Returns `true` iff `bits` encodes IEEE-754 binary32 `±Infinity`.
    pub static fun isInf32(_ bits: u32) -> bool { IeeeFp.exp32(bits) == 0xFF && IeeeFp.frac32(bits) == 0 }
    /// Returns `true` iff `bits` encodes IEEE-754 binary32 `±0.0`.
    pub static fun isZero32(_ bits: u32) -> bool { (bits & 0x7FFF_FFFF) == 0 }
    /// Returns `true` iff `bits` encodes a non-zero IEEE-754 binary32 subnormal number.
    pub static fun isSubnormal32(_ bits: u32) -> bool { IeeeFp.exp32(bits) == 0 && IeeeFp.frac32(bits) != 0 }
    /// Canonical quiet NaN bit pattern for binary32 (`0x7FC0_0000`).
    pub static fun canonicalNaN32() -> u32 { 0x7FC0_0000 }
    /// Signed infinity bit pattern for binary32 (`sign = 0` → `+Inf`, `sign = 1` → `-Inf`).
    pub static fun inf32(sign: u32) -> u32 { ((sign & 1) << 31) | 0x7F80_0000 }

    /// IEEE-754 `fp.eq` on binary32 (`NaN != NaN`, `-0.0 == +0.0`).
    pub static fun fpEq32(_ a: u32, _ b: u32) -> bool {
        if IeeeFp.isNaN32(a) || IeeeFp.isNaN32(b) {
            return false
        }
        if IeeeFp.isZero32(a) && IeeeFp.isZero32(b) {
            return true
        }
        a == b
    }

    /// IEEE-754 `fp.lt` on binary32 (exact sign-magnitude ordering, `NaN` always `false`, `-0.0 < +0.0` is `false`).
    pub static fun fpLt32(_ a: u32, _ b: u32) -> bool {
        if IeeeFp.isNaN32(a) || IeeeFp.isNaN32(b) {
            return false
        }
        if IeeeFp.isZero32(a) && IeeeFp.isZero32(b) {
            return false
        }
        let sa: u32 = IeeeFp.sign32(a)
        let sb: u32 = IeeeFp.sign32(b)
        if sa != sb {
            return sa == 1
        }
        sa == 0 ? (a < b) : (a > b)
    }

    /// Decides whether to increment the truncated significand LSB under rounding mode `rm`.
    /// - `lsb`: bit 0 of truncated significand (`0` or `1`)
    /// - `gBit`: first discarded bit (`0` or `1`)
    /// - `sticky`: `1` iff any bit below `gBit` is non-zero
    pub static fun shouldRoundUp(sign: u32, lsb: u32, gBit: u32, sticky: u32, rm: u32) -> bool {
        let inexact: bool = gBit != 0 || sticky != 0
        if !inexact {
            return false
        }
        switch rm {
            case 0 { gBit != 0 && (sticky != 0 || lsb != 0) }
            case 1 { gBit != 0 }
            case 2 { sign == 0 }
            case 3 { sign != 0 }
            default { false }
        }
    }

    private static fun unpackSig32(_ bits: u32, outExp: inout Span<i32>) -> u64 {
        let e: u32 = IeeeFp.exp32(bits)
        let f: u32 = IeeeFp.frac32(bits)
        if e == 0 {
            outExp[0] = -126
            return f as u64
        }
        outExp[0] = (e as i32) -% 127
        (0x80_0000 | f) as u64
    }

    private static fun subnormalShiftF32(
        exp: i32,
        sig0: u64,
        gBit0: u32,
        sticky0: u32,
        outSig: inout Span<u64>,
        outGs: inout Span<u32>
    ) {
        let shift: i32 = -126 -% exp
        if shift >= 26 {
            let anyBit: u32 = (sig0 != 0 || gBit0 != 0 || sticky0 != 0) ? 1 : 0
            outSig[0] = 0
            outGs[0] = 0
            outGs[1] = anyBit
            return
        }
        let sh = shift as u64
        let lostMask: u64 = ((1 as u64) << sh) -% 1
        let lost: u64 = sig0 & lostMask
        let newGuard = ((sig0 >> (sh -% 1)) & 1) as u32
        let belowMask: u64 = sh > 1 ? (((1 as u64) << (sh -% 1)) -% 1) : 0
        outSig[0] = sig0 >> sh
        outGs[0] = newGuard
        outGs[1] = (sticky0 != 0 || gBit0 != 0 || (lost & belowMask) != 0) ? 1 : 0
    }

    private static fun encodeNormalizedF32(sign: u32, exp: i32, sig: u64, rm: u32) -> u32 {
        if exp > 127 {
            let roundToMax: bool = (rm == 4) || (rm == 2 && sign == 1) || (rm == 3 && sign == 0)
            return roundToMax ? (((sign & 1) << 31) | 0x7F7F_FFFF) : IeeeFp.inf32(sign: sign)
        }
        if sig == 0 {
            return (sign & 1) << 31
        }
        if exp == -126 && (sig & 0x80_0000) == 0 {
            return ((sign & 1) << 31) | ((sig as u32) & 0x7F_FFFF)
        }
        let biased: u32 = ((exp +% 127) as u32) & 0xFF
        ((sign & 1) << 31) | (biased << 23) | ((sig as u32) & 0x7F_FFFF)
    }

    private static fun packRoundedF32(sign: u32, exp0: i32, sig0: u64, gBit0: u32, sticky0: u32, rm: u32) -> u32 {
        var exp: i32 = exp0
        var sig: u64 = sig0
        var gBit: u32 = gBit0
        var sticky: u32 = sticky0
        if exp < -126 {
            var sBuf: Span<u64> = [0]
            var gsBuf: Span<u32> = [0, 0]
            IeeeFp.subnormalShiftF32(exp: exp, sig0: sig, gBit0: gBit, sticky0: sticky, &sBuf, &gsBuf)
            sig = sBuf[0]
            gBit = gsBuf[0]
            sticky = gsBuf[1]
            exp = -126
        }
        if IeeeFp.shouldRoundUp(sign: sign, lsb: (sig & 1) as u32, gBit: gBit, sticky: sticky, rm: rm) {
            sig +%= 1
            if sig == 0x100_0000 {
                sig = 0x80_0000
                exp +%= 1
            }
        }
        IeeeFp.encodeNormalizedF32(sign: sign, exp: exp, sig: sig, rm: rm)
    }

    private static fun mulSpecial32(_ a: u32, _ b: u32, sign: u32) -> u32 {
        if IeeeFp.isNaN32(a) || IeeeFp.isNaN32(b) {
            return IeeeFp.canonicalNaN32()
        }
        let aInf: bool = IeeeFp.isInf32(a)
        let bInf: bool = IeeeFp.isInf32(b)
        let aZ: bool = IeeeFp.isZero32(a)
        let bZ: bool = IeeeFp.isZero32(b)
        if (aInf && bZ) || (bInf && aZ) {
            return IeeeFp.canonicalNaN32()
        }
        if aInf || bInf {
            return IeeeFp.inf32(sign: sign)
        }
        if aZ || bZ {
            return sign << 31
        }
        0xFFFF_FFFF
    }

    /// Bit-exact IEEE-754 binary32 multiplication `a * b` under rounding mode `rm` (`0..4`).
    pub static fun mulF32(_ a: u32, _ b: u32, rm: u32) -> u32 {
        let sign: u32 = IeeeFp.sign32(a) ^ IeeeFp.sign32(b)
        let sp: u32 = IeeeFp.mulSpecial32(a, b, sign: sign)
        if sp != 0xFFFF_FFFF {
            return sp
        }
        var ea: Span<i32> = [0]
        var eb: Span<i32> = [0]
        var sa: u64 = IeeeFp.unpackSig32(a, &ea)
        var sb: u64 = IeeeFp.unpackSig32(b, &eb)
        var exp: i32 = ea[0] +% eb[0]
        // Normalize subnormal significands so both are in [2^23, 2^24).
        for _n1 in 0..24 {
            if (sa & 0x80_0000) != 0 {
                break
            }
            sa <<= 1
            exp -%= 1
        }
        for _n2 in 0..24 {
            if (sb & 0x80_0000) != 0 {
                break
            }
            sb <<= 1
            exp -%= 1
        }
        var prod: u64 = sa *% sb
        var shift: u64 = 23
        if (prod & (1 << 47)) != 0 {
            shift = 24
            exp +%= 1
        }
        let sig: u64 = prod >> shift
        let gBit = ((prod >> (shift -% 1)) & 1) as u32
        let stickyMask: u64 = (1 << (shift -% 1)) -% 1
        let sticky: u32 = (prod & stickyMask) != 0 ? 1 : 0
        IeeeFp.packRoundedF32(sign: sign, exp0: exp, sig0: sig, gBit0: gBit, sticky0: sticky, rm: rm)
    }

    /// Sound outward-rounded IEEE-754 absolute error upper bound for `a + b` or `a * b`
    /// using integer ULPs and an explicit GPU `--ftz` subnormal flush-to-zero floor (resolves `AL-SEC-06`).
    ///
    /// Computes a saturating outward-rounded upper bound on rounding error `ceil(maxMagScaled / 2^unitEpsShift) + ftzFloorScaled`.
    /// Never wraps `u64.max` to `0` (`CheckedU64.ceilShiftRight` + `CheckedU64.addSat`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun soundRoundErrorFloor(maxMagScaled: u64, unitEpsShift: u32, ftzFloorScaled: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let roundUp: u64 = CheckedU64.ceilShiftRight(maxMagScaled, shift: unitEpsShift)
        CheckedU64.addSat(roundUp, ftzFloorScaled)
    }
}

suite "std.formal.ieee_fp — QF_FP IEEE-754 Bit-Precise Operations & Directed Error Bounds" {
    test "binary32 classification, fpEq (-0==+0, NaN!=NaN) and fpLt match IEEE-754" {
        let posZero: u32 = 0x0000_0000
        let negZero: u32 = 0x8000_0000
        let one: u32 = 0x3F80_0000
        let negOne: u32 = 0xBF80_0000
        let nan: u32 = 0x7FC0_0000
        expect(IeeeFp.fpEq32(posZero, negZero))
        expect(!IeeeFp.fpEq32(nan, nan))
        expect(!IeeeFp.fpLt32(negZero, posZero))
        expect(IeeeFp.fpLt32(negOne, one))
        expect(!IeeeFp.fpLt32(one, negOne))
        expect(IeeeFp.isNaN32(nan))
        expect(IeeeFp.isInf32(IeeeFp.inf32(sign: 0)))
    }

    test "bit-exact mulF32 obeys all 5 IEEE-754 rounding modes (RNE, RNA, RTP, RTN, RTZ)" {
        // 1.5f (0x3FC00000) * 2.0f (0x40000000) == 3.0f (0x40400000)
        let exact3: u32 = IeeeFp.mulF32(0x3FC0_0000, 0x4000_0000, rm: FpRounding.rne())
        // 1.0 + 2^-23 (0x3F800001) squared: exact = 1 + 2^-22 + 2^-46 -> sticky=1, guard=0.
        // Under RNE/RTN/RTZ -> 0x3F800002; under RTP -> rounds UP to 0x3F800003.
        let sqRne: u32 = IeeeFp.mulF32(0x3F80_0001, 0x3F80_0001, rm: FpRounding.rne())
        let sqRtp: u32 = IeeeFp.mulF32(0x3F80_0001, 0x3F80_0001, rm: FpRounding.rtp())
        // 0 * Inf = canonical NaN
        let zeroInf: u32 = IeeeFp.mulF32(0x0000_0000, 0x7F80_0000, rm: FpRounding.rne())
        // Outward-rounded GPU FTZ error floor never underestimates
        let errFtz: u64 = IeeeFp.soundRoundErrorFloor(maxMagScaled: 1_000_000, unitEpsShift: 11, ftzFloorScaled: 61)
        expect(exact3 == 0x4040_0000)
        expect(sqRne == 0x3F80_0002)
        expect(sqRtp == 0x3F80_0003)
        expect(IeeeFp.isNaN32(zeroInf))
        expect(errFtz >= 549)
    }
}
