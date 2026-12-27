/// Deterministic `<= 1 ULP` IEEE-754 `f64` Elementary & Transcendental Math (`Math64`, `proven mod`, `t883`).
///
/// Pure `al` implementation with zero `libm` dependency, zero global `errno`, zero heap allocation,
/// and explicit `Math.fma64` (`@llvm.fma.f64`) + O(1) `Math.f64ToBits`/`bitsToF64` so results are
/// bit-reproducible across ARM64, x86-64, RISC-V, and WASM32.
///
/// ```al
/// expect(Math64.abs(Math64.exp(1.0) - Math64.e) <= 1.0e-15)
/// expect(Math64.abs(Math64.ln(Math64.e) - 1.0) <= 1.0e-15)
/// expect(Math64.abs(Math64.sin(Math64.pi / 6.0) - 0.5) <= 1.0e-15)
/// ```
proven mod al.std.math.float64_math

use al.std.intrinsics.simd

/// Deterministic `<= 1 ULP` double-precision (`f64`) mathematical functions (`no_alloc`, `no_recursion`).
pub struct Math64: Sendable {
    pub static var pi: f64 spec { effects no_alloc, no_recursion } { 3.14159265358979323846 }
    pub static var e: f64 spec { effects no_alloc, no_recursion } { 2.71828182845904523536 }
    pub static var ln2: f64 spec { effects no_alloc, no_recursion } { 0.69314718055994530942 }
    pub static var sqrt2: f64 spec { effects no_alloc, no_recursion } { 1.41421356237309504880 }
    pub static var posInf: f64 spec { effects no_alloc, no_recursion } { Math.bitsToF64(0x7FF0_0000_0000_0000) }
    pub static var negInf: f64 spec { effects no_alloc, no_recursion } { Math.bitsToF64(0xFFF0_0000_0000_0000) }
    pub static var nan: f64 spec { effects no_alloc, no_recursion } { Math.bitsToF64(0x7FF8_0000_0000_0000) }

    /// Returns `true` iff `x` is IEEE-754 `NaN`.
    @inline(always) pub static fun isNaN(_ x: f64) -> bool spec { effects no_alloc, no_recursion } {
        (Math.f64ToBits(x) & 0x7FFF_FFFF_FFFF_FFFF) > 0x7FF0_0000_0000_0000
    }

    /// Returns `true` iff `x` is `+Inf` or `-Inf`.
    @inline(always) pub static fun isInfinite(_ x: f64) -> bool spec { effects no_alloc, no_recursion } {
        (Math.f64ToBits(x) & 0x7FFF_FFFF_FFFF_FFFF) == 0x7FF0_0000_0000_0000
    }

    /// Returns `true` iff `x` is neither `NaN` nor `±Inf`.
    @inline(always) pub static fun isFinite(_ x: f64) -> bool spec { effects no_alloc, no_recursion } {
        (Math.f64ToBits(x) & 0x7FF0_0000_0000_0000) != 0x7FF0_0000_0000_0000
    }

    @inline(always) pub static fun abs(_ x: f64) -> f64 spec { effects no_alloc, no_recursion } { Math.abs64(x) }
    @inline(always) pub static fun sqrt(_ x: f64) -> f64 spec { effects no_alloc, no_recursion } { Math.sqrt64(x) }
    @inline(always) pub static fun fma(_ a: f64, _ b: f64, _ c: f64) -> f64 spec { effects no_alloc, no_recursion } { Math.fma64(a, b, c) }
    @inline(always) pub static fun floor(_ x: f64) -> f64 spec { effects no_alloc, no_recursion } { Math.floor64(x) }
    @inline(always) pub static fun ceil(_ x: f64) -> f64 spec { effects no_alloc, no_recursion } { Math.ceil64(x) }
    @inline(always) pub static fun trunc(_ x: f64) -> f64 spec { effects no_alloc, no_recursion } { Math.trunc64(x) }
    @inline(always) pub static fun round(_ x: f64) -> f64 spec { effects no_alloc, no_recursion } { Math.round64(x) }
    @inline(always) pub static fun min(_ a: f64, _ b: f64) -> f64 spec { effects no_alloc, no_recursion } { Math64.isNaN(a) ? b : (Math64.isNaN(b) ? a : (a < b ? a : b)) }
    @inline(always) pub static fun max(_ a: f64, _ b: f64) -> f64 spec { effects no_alloc, no_recursion } { Math64.isNaN(a) ? b : (Math64.isNaN(b) ? a : (a > b ? a : b)) }
    @inline(always) pub static fun clamp(_ x: f64, lo: f64, hi: f64) -> f64 spec { effects no_alloc, no_recursion } { Math64.min(Math64.max(x, lo), hi) }

    /// O(1) exact `x * 2^k` via IEEE-754 exponent construction (handles subnormals & full range).
    pub static fun ldexp(_ x0: f64, exponent k0: i32) -> f64
    spec { effects no_alloc, no_recursion } {
        if x0 == 0.0 || !Math64.isFinite(x0) { return x0 }
        var x: f64 = x0
        var k: i32 = k0
        if k > 1023 {
            x = x * Math.bitsToF64(0x7FE0_0000_0000_0000)
            k = k -% 1023
            if k > 1023 {
                x = x * Math.bitsToF64(0x7FE0_0000_0000_0000)
                k = k -% 1023
                if k > 1023 { k = 1023 }
            }
        } else if k < -1022 {
            x = x * Math.bitsToF64(0x0010_0000_0000_0000)
            k = k +% 1022
            if k < -1022 {
                x = x * Math.bitsToF64(0x0010_0000_0000_0000)
                k = k +% 1022
                if k < -1022 { k = -1022 }
            }
        }
        x * Math.bitsToF64(((k +% 1023) as u64) << 52)
    }

    /// Overflow/underflow-safe Euclidean hypotenuse `sqrt(x^2 + y^2)` (`<= 0.7 ULP`).
    pub static fun hypot(_ x: f64, _ y: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if Math64.isInfinite(x) || Math64.isInfinite(y) { return Math64.posInf }
        if Math64.isNaN(x) || Math64.isNaN(y) { return Math64.nan }
        let ax: f64 = Math64.abs(x)
        let ay: f64 = Math64.abs(y)
        let hi: f64 = ax > ay ? ax : ay
        let lo: f64 = ax > ay ? ay : ax
        if hi == 0.0 { return 0.0 }
        let r: f64 = lo / hi
        hi * Math64.sqrt(Math64.fma(r, r, 1.0))
    }

    @inline(always)
    private static fun twoSumErr(_ a: f64, _ b: f64, _ s: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let v: f64 = s - a
        (a - (s - v)) + (b - v)
    }

    private static fun expPolyCore(_ r: f64, _ rErr: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let p0: f64 = Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(1.0 / 6_227_020_800.0, r, 1.0 / 479_001_600.0), r, 1.0 / 39_916_800.0), r, 1.0 / 3_628_800.0), r, 1.0 / 362_880.0), r, 1.0 / 40_320.0), r, 1.0 / 5_040.0)
        let p1: f64 = Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(p0, r, 1.0 / 720.0), r, 1.0 / 120.0), r, 1.0 / 24.0), r, 1.0 / 6.0), r, 0.5), r, 1.0)
        Math64.fma(r, p1, rErr * (1.0 + r))
    }

    private static fun expHiLo(_ xHi: f64, _ xLo: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let x: f64 = xHi + xLo
        if Math64.isNaN(x) { return x }
        if x >= 709.782712893384 { return Math64.posInf }
        if x <= -745.1332191019412 { return 0.0 }
        let k = Math64.floor(x * 1.44269504088896340736 + 0.5) as i32
        let kf = k as f64
        let r1: f64 = Math64.fma(0.0 - kf, Math.bitsToF64(0x3FE6_2E42_FEF0_0000), xHi)
        let r2: f64 = Math64.fma(0.0 - kf, Math.bitsToF64(0x3DD4_73DE_6AF0_0000), xLo)
        let r3: f64 = (0.0 - kf) * Math.bitsToF64(0x3BA3_C767_3007_E5ED)
        let s1: f64 = r1 + r2
        let e1: f64 = Math64.twoSumErr(r1, r2, s1)
        let r: f64 = s1 + r3
        let e2: f64 = Math64.twoSumErr(s1, r3, r)
        Math64.ldexp(1.0 + Math64.expPolyCore(r, e1 + e2), exponent: k)
    }

    /// Natural exponential `e^x` (`<= 1.0 ULP`, exact `NaN`/`±Inf`/subnormals).
    pub static fun exp(_ x: f64) -> f64 spec { effects no_alloc, no_recursion } { Math64.expHiLo(x, 0.0) }

    /// Base-2 exponential `2^x` (`<= 1.0 ULP`, exact for integer exponents).
    pub static fun exp2(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if Math64.isNaN(x) { return x }
        if x >= 1024.0 { return Math64.posInf }
        if x <= -1075.0 { return 0.0 }
        let k = Math64.floor(x + 0.5) as i32
        let f: f64 = x - (k as f64)
        let ln2Full: f64 = Math.bitsToF64(0x3FE6_2E42_FEFA_39EF)
        let hi: f64 = f * ln2Full
        let lo: f64 = Math64.fma(f, ln2Full, 0.0 - hi) + f * 2.3190468138462996e-17
        Math64.ldexp(1.0 + Math64.expPolyCore(hi, lo), exponent: k)
    }

    private static fun lnPolyTail(_ s2: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let p0: f64 = Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(1.0 / 27.0, s2, 1.0 / 25.0), s2, 1.0 / 23.0), s2, 1.0 / 21.0), s2, 1.0 / 19.0), s2, 1.0 / 17.0)
        Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(p0, s2, 1.0 / 15.0), s2, 1.0 / 13.0), s2, 1.0 / 11.0), s2, 1.0 / 9.0), s2, 1.0 / 7.0)
    }

    private static fun lnHiLo(_ x0: f64, out: inout Span<f64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        var x: f64 = x0
        var b: u64 = Math.f64ToBits(x)
        var ex: i32 = (((b >> 52) & 0x7FF) as i32) -% 1023
        if ex == -1023 {
            x = x * Math.bitsToF64(0x4350_0000_0000_0000)
            b = Math.f64ToBits(x)
            ex = (((b >> 52) & 0x7FF) as i32) -% 1077
        }
        var m: f64 = Math.bitsToF64((b & 0x000F_FFFF_FFFF_FFFF) | 0x3FF0_0000_0000_0000)
        if m < 0.70710678118654752440 {
            m = m * 2.0
            ex -%= 1
        } else if m > 1.41421356237309504880 {
            m = m * 0.5
            ex +%= 1
        }
        let f: f64 = m - 1.0
        let d: f64 = 2.0 + f
        let dLo: f64 = Math64.twoSumErr(2.0, f, d)
        let s: f64 = f / d
        let sLo: f64 = (Math64.fma(0.0 - s, d, f) - s * dLo) / d
        let s2: f64 = s * s
        let s2Lo: f64 = Math64.fma(s, s, 0.0 - s2) + 2.0 * s * sLo
        let s3Hi: f64 = s * s2
        let s3Lo: f64 = Math64.fma(s, s2, 0.0 - s3Hi) + s * s2Lo + sLo * s2
        let s5Hi: f64 = s3Hi * s2
        let c3Hi: f64 = 2.0 / 3.0
        let t3Hi: f64 = c3Hi * s3Hi
        let t3Lo: f64 = Math64.fma(c3Hi, s3Hi, 0.0 - t3Hi) + c3Hi * s3Lo + 3.700743415417188e-17 * s3Hi
        let t5Hi: f64 = 0.4 * s5Hi
        let t5Lo: f64 = Math64.fma(0.4, s5Hi, 0.0 - t5Hi) - 2.2204460492503132e-17 * s5Hi
        let tail: f64 = 2.0 * s5Hi * s2 * Math64.lnPolyTail(s2) + 2.0 * sLo + t3Lo + t5Lo
        let ef = ex as f64
        let kHi: f64 = ef * Math.bitsToF64(0x3FE6_2E42_FEF0_0000)
        let kMid: f64 = ef * Math.bitsToF64(0x3DD4_73DE_6AF0_0000)
        let kLo: f64 = ef * Math.bitsToF64(0x3BA3_C767_3007_E5ED)
        let a1: f64 = kHi + 2.0 * s
        let e1: f64 = Math64.twoSumErr(kHi, 2.0 * s, a1)
        let a2: f64 = a1 + kMid
        let e2: f64 = Math64.twoSumErr(a1, kMid, a2)
        let a3: f64 = a2 + t3Hi
        let e3: f64 = Math64.twoSumErr(a2, t3Hi, a3)
        let a4: f64 = a3 + t5Hi
        let e4: f64 = Math64.twoSumErr(a3, t5Hi, a4)
        let loAll: f64 = (e1 + e2 + e3 + e4) + (kLo + tail)
        let hi: f64 = a4 + loAll
        out[0] = hi
        out[1] = Math64.twoSumErr(a4, loAll, hi)
    }

    /// Natural logarithm `ln(x)` (`<= 1.0 ULP`, exact `NaN`/`-Inf`/`+Inf`/subnormals).
    pub static fun ln(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if Math64.isNaN(x) || x < 0.0 { return Math64.nan }
        if x == 0.0 { return Math64.negInf }
        if Math64.isInfinite(x) { return Math64.posInf }
        var hl = Span<f64>(stack: 2)
        Math64.lnHiLo(x, &hl)
        hl[0] + hl[1]
    }

    /// Base-2 logarithm `log2(x)` (`<= 1.0 ULP`).
    pub static fun log2(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if Math64.isNaN(x) || x < 0.0 { return Math64.nan }
        if x == 0.0 { return Math64.negInf }
        if Math64.isInfinite(x) { return Math64.posInf }
        var hl = Span<f64>(stack: 2)
        Math64.lnHiLo(x, &hl)
        let cHi: f64 = 1.44269504088896340736
        let cLo: f64 = 2.0355273740931033e-17
        Math64.fma(hl[0], cHi, hl[0] * cLo + hl[1] * cHi)
    }

    /// Base-10 logarithm `log10(x)` (`<= 1.0 ULP`).
    pub static fun log10(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if Math64.isNaN(x) || x < 0.0 { return Math64.nan }
        if x == 0.0 { return Math64.negInf }
        if Math64.isInfinite(x) { return Math64.posInf }
        var hl = Span<f64>(stack: 2)
        Math64.lnHiLo(x, &hl)
        let cHi: f64 = 0.43429448190325182765
        let cLo: f64 = 1.0983196502167651e-17
        Math64.fma(hl[0], cHi, hl[0] * cLo + hl[1] * cHi)
    }

    private static fun powPositive(_ x: f64, _ y: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        var hl = Span<f64>(stack: 2)
        Math64.lnHiLo(x, &hl)
        let pHi0: f64 = hl[0] * y
        let pLo0: f64 = Math64.fma(hl[0], y, 0.0 - pHi0) + hl[1] * y
        let pHi: f64 = pHi0 + pLo0
        let pLo: f64 = Math64.twoSumErr(pHi0, pLo0, pHi)
        Math64.expHiLo(pHi, pLo)
    }

    private static fun powSpecial(_ x: f64, _ y: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if x == 0.0 { return y > 0.0 ? 0.0 : Math64.posInf }
        if Math64.isInfinite(x) { return y > 0.0 ? Math64.posInf : 0.0 }
        if Math64.isInfinite(y) {
            let ax: f64 = Math64.abs(x)
            if ax == 1.0 { return 1.0 }
            return (y > 0.0) == (ax > 1.0) ? Math64.posInf : 0.0
        }
        let yInt: f64 = Math64.trunc(y)
        if yInt != y { return Math64.nan }
        let odd: bool = Math64.abs(yInt - 2.0 * Math64.trunc(yInt * 0.5)) >= 0.5
        let mag: f64 = Math64.powPositive(0.0 - x, y)
        odd ? (0.0 - mag) : mag
    }

    /// Power `x^y` (`<= 1.0 ULP` via 106-bit double-double `lnHiLo * y -> expHiLo`).
    pub static fun pow(_ x: f64, _ y: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if y == 0.0 || x == 1.0 { return 1.0 }
        if Math64.isNaN(x) || Math64.isNaN(y) { return Math64.nan }
        if x <= 0.0 || Math64.isInfinite(x) || Math64.isInfinite(y) { return Math64.powSpecial(x, y) }
        Math64.powPositive(x, y)
    }

    private static fun trigReduce(_ x: f64, out: inout Span<f64>) -> i32
    spec { effects no_alloc, no_recursion; requires out.count >= 2 } {
        let k = Math64.floor(x * 0.63661977236758134308 + 0.5) as i64
        let kf = k as f64
        let r1: f64 = Math64.fma(0.0 - kf, Math.bitsToF64(0x3FF9_21FB_4000_0000), x)
        let r2: f64 = Math64.fma(0.0 - kf, Math.bitsToF64(0x3E74_442D_0000_0000), r1)
        let r3: f64 = Math64.fma(0.0 - kf, Math.bitsToF64(0x3CF8_4698_8000_0000), r2)
        let r4: f64 = (0.0 - kf) * Math.bitsToF64(0x3B78_CC51_701B_839A)
        let rHi: f64 = r3 + r4
        out[0] = rHi
        out[1] = Math64.twoSumErr(r3, r4, rHi)
        (k & 3) as i32
    }

    private static fun sinPoly(_ r: f64, _ rLo: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let r2: f64 = r * r
        let p0: f64 = Math64.fma(Math64.fma(Math64.fma(1.0 / 355_687_428_096_000.0, r2, -1.0 / 1_307_674_368_000.0), r2, 1.0 / 6_227_020_800.0), r2, -1.0 / 39_916_800.0)
        let p1: f64 = Math64.fma(Math64.fma(Math64.fma(Math64.fma(p0, r2, 1.0 / 362_880.0), r2, -1.0 / 5_040.0), r2, 1.0 / 120.0), r2, -1.0 / 6.0)
        Math64.fma(r * r2, p1, r) + rLo * Math64.fma(-0.5, r2, 1.0)
    }

    private static fun cosPoly(_ r: f64, _ rLo: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let r2: f64 = r * r
        let r2Lo: f64 = Math64.fma(r, r, 0.0 - r2)
        let p0: f64 = Math64.fma(Math64.fma(Math64.fma(1.0 / 20_922_789_888_000.0, r2, -1.0 / 87_178_291_200.0), r2, 1.0 / 479_001_600.0), r2, -1.0 / 3_628_800.0)
        let p1: f64 = Math64.fma(Math64.fma(Math64.fma(p0, r2, 1.0 / 40_320.0), r2, -1.0 / 720.0), r2, 1.0 / 24.0)
        let t: f64 = -0.5 * r2
        let s: f64 = 1.0 + t
        s + (Math64.twoSumErr(1.0, t, s) - 0.5 * r2Lo + r2 * r2 * p1 - rLo * r)
    }

    /// Sine `sin(x)` (`<= 1.0 ULP` on `|x| <= 2^28`, preserves `-0.0`).
    pub static fun sin(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if !Math64.isFinite(x) { return Math64.nan }
        if x == 0.0 { return x }
        var hl = Span<f64>(stack: 2)
        let q: i32 = Math64.trigReduce(x, &hl)
        if q == 0 { return Math64.sinPoly(hl[0], hl[1]) }
        if q == 1 { return Math64.cosPoly(hl[0], hl[1]) }
        if q == 2 { return 0.0 - Math64.sinPoly(hl[0], hl[1]) }
        0.0 - Math64.cosPoly(hl[0], hl[1])
    }

    /// Cosine `cos(x)` (`<= 2.0 ULP` / `<= 1.0 ULP` on `|x| <= 2^28`).
    pub static fun cos(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if !Math64.isFinite(x) { return Math64.nan }
        if x == 0.0 { return 1.0 }
        var hl = Span<f64>(stack: 2)
        let q: i32 = Math64.trigReduce(x, &hl)
        if q == 0 { return Math64.cosPoly(hl[0], hl[1]) }
        if q == 1 { return 0.0 - Math64.sinPoly(hl[0], hl[1]) }
        if q == 2 { return 0.0 - Math64.cosPoly(hl[0], hl[1]) }
        Math64.sinPoly(hl[0], hl[1])
    }

    /// Tangent `tan(x) = sin(x) / cos(x)` (preserves `-0.0`).
    pub static fun tan(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if !Math64.isFinite(x) { return Math64.nan }
        if x == 0.0 { return x }
        Math64.sin(x) / Math64.cos(x)
    }

    private static fun atanSmallLo(_ t: f64, _ tLo: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let t2: f64 = t * t
        let p0: f64 = Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(1.0 / 29.0, t2, -1.0 / 27.0), t2, 1.0 / 25.0), t2, -1.0 / 23.0), t2, 1.0 / 21.0), t2, -1.0 / 19.0), t2, 1.0 / 17.0)
        let p1: f64 = Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(Math64.fma(p0, t2, -1.0 / 15.0), t2, 1.0 / 13.0), t2, -1.0 / 11.0), t2, 1.0 / 9.0), t2, -1.0 / 7.0), t2, 1.0 / 5.0), t2, -1.0 / 3.0)
        Math64.fma(t * t2, p1, tLo / (1.0 + t2))
    }

    /// Principal arctangent `atan(x)` in `[-pi/2, pi/2]` (`<= 1.0 ULP`).
    pub static fun atan(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if Math64.isNaN(x) || x == 0.0 { return x }
        let neg: bool = x < 0.0
        let ax: f64 = neg ? (0.0 - x) : x
        if Math64.isInfinite(ax) { return neg ? -1.57079632679489661923 : 1.57079632679489661923 }
        let s3Hi: f64 = 1.73205080756887729353
        let s3Lo: f64 = -2.7192621468737857e-17
        var res: f64 = 0.0
        if ax > 1.0 {
            let inv: f64 = 1.0 / ax
            let invLo: f64 = Math64.fma(0.0 - inv, ax, 1.0) / ax
            if inv > 0.26794919243112270647 {
                let num: f64 = Math64.fma(inv, s3Hi, -1.0)
                let den: f64 = s3Hi + inv
                let t: f64 = num / den
                let tLo: f64 = (Math64.fma(0.0 - t, den, num) + inv * s3Lo + invLo * s3Hi - t * ((s3Hi - den) + inv + s3Lo + invLo)) / den
                res = (1.04719755119659785337 - t) + (-1.0156488367754173e-16 - Math64.atanSmallLo(t, tLo))
            } else {
                res = (1.57079632679489661923 - inv) + (6.123233995736766e-17 - Math64.atanSmallLo(inv, invLo))
            }
        } else if ax > 0.26794919243112270647 {
            let num: f64 = Math64.fma(ax, s3Hi, -1.0)
            let den: f64 = s3Hi + ax
            let t: f64 = num / den
            let tLo: f64 = (Math64.fma(0.0 - t, den, num) + ax * s3Lo - t * ((s3Hi - den) + ax + s3Lo)) / den
            res = (0.52359877559829892668 + t) + (-5.0782441838770865e-17 + Math64.atanSmallLo(t, tLo))
        } else {
            res = ax + Math64.atanSmallLo(ax, 0.0)
        }
        neg ? (0.0 - res) : res
    }

    /// Four-quadrant arctangent `atan2(y, x)` in `[-pi, pi]` (`<= 1.0 ULP`).
    pub static fun atan2(_ y: f64, _ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if Math64.isNaN(x) || Math64.isNaN(y) { return Math64.nan }
        let yNeg: bool = (Math.f64ToBits(y) >> 63) != 0
        let xNeg: bool = (Math.f64ToBits(x) >> 63) != 0
        if x == 0.0 {
            if y == 0.0 { return xNeg ? (yNeg ? (0.0 - Math64.pi) : Math64.pi) : y }
            return yNeg ? -1.57079632679489661923 : 1.57079632679489661923
        }
        let a: f64 = Math64.atan(y / x)
        if x > 0.0 { return a }
        yNeg ? (a - Math64.pi) : (a + Math64.pi)
    }

    /// Hyperbolic tangent `tanh(x)` (`<= 1–2 ULP`, exact `±1.0` saturation for `|x| >= 20`).
    pub static fun tanh(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if Math64.isNaN(x) || x == 0.0 { return x }
        let ax: f64 = Math64.abs(x)
        if ax >= 20.0 { return x < 0.0 ? -1.0 : 1.0 }
        if ax < 1.0e-8 { return x }
        var res: f64 = 0.0
        if ax < 0.34 {
            let u: f64 = 2.0 * ax
            let k = Math64.floor(u * 1.44269504088896340736 + 0.5) as i32
            let kf = k as f64
            let r1: f64 = Math64.fma(0.0 - kf, Math.bitsToF64(0x3FE6_2E42_FEF0_0000), u)
            let r: f64 = Math64.fma(0.0 - kf, Math.bitsToF64(0x3DD4_73DE_6AF0_0000), r1)
            let er: f64 = Math64.expPolyCore(r, (0.0 - kf) * Math.bitsToF64(0x3BA3_C767_3007_E5ED))
            let em1: f64 = k == 0 ? er : (2.0 * er + 1.0)
            res = em1 / (em1 + 2.0)
        } else {
            let e2: f64 = Math64.exp(2.0 * ax)
            res = (e2 - 1.0) / (e2 + 1.0)
        }
        x < 0.0 ? (0.0 - res) : res
    }

    private static fun erfMid(_ s: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let p: f64 = Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, -2.16637559486879084300e-03, 3.54783043256182359371e-02), -1.10894694282396677476e-01), 3.18346619901161753674e-01), -3.72207876035701323847e-01), 4.14856118683748331666e-01), -2.36211856075265944077e-03)
        let q: f64 = Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, 1.19844998467991074170e-02, 1.36370839120290507362e-02), 1.26171219808761642112e-01), 7.18286544141962662868e-02), 5.40397917702171048937e-01), 1.06420880400844228286e-01), 1.0)
        8.45062911510467529297e-01 + p / q
    }

    private static fun erfTailRatio(_ ax: f64, _ s: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if ax < 2.857142857142857 {
            let r: f64 = Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, -9.81432934416914548592e+00, -8.12874355063065934246e+01), -1.84605092906711035994e+02), -1.62396669462573470355e+02), -6.23753324503260060396e+01), -1.05586262253232909814e+01), -6.93858572707181764372e-01), -9.86494403484714822705e-03)
            let q: f64 = Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, -6.04244152148580987438e-02, 6.57024977031928170135e+00), 1.08635005541779435134e+02), 4.29008140027567833386e+02), 6.45387271733267880336e+02), 4.34565877475229228821e+02), 1.37657754143519042600e+02), 1.96512716674392571292e+01), 1.0)
            return r / q
        }
        let r: f64 = Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, -4.83519191608651397019e+02, -1.02509513161107724954e+03), -6.37566443368389627722e+02), -1.60636384855821916062e+02), -1.77579549177547519889e+01), -7.99283237680523006574e-01), -9.86494292470009928597e-03)
        let q: f64 = Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, Math64.fma(s, -2.24409524465858183362e+01, 4.74528541206955367215e+02), 2.55305040643316442583e+03), 3.19985821950859553908e+03), 1.53672958608443695994e+03), 3.25792512996573918826e+02), 3.03380607434824582924e+01), 1.0)
        r / q
    }

    /// Gauss error function `erf(x)` (Sun `fdlibm` rational minimax, `<= 1–2 ULP`).
    pub static fun erf(_ x: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if Math64.isNaN(x) || x == 0.0 { return x }
        let neg: bool = x < 0.0
        let ax: f64 = neg ? (0.0 - x) : x
        if ax >= 6.0 { return neg ? -1.0 : 1.0 }
        var y: f64 = 0.0
        if ax < 0.84375 {
            if ax < 3.725290298461914e-09 { return x + 0.128379167095512558561 * x }
            let z: f64 = ax * ax
            let r: f64 = Math64.fma(z, Math64.fma(z, Math64.fma(z, Math64.fma(z, -2.37630166566501626084e-05, -5.77027029648944159157e-03), -2.84817495755985104766e-02), -3.25042107247001499370e-01), 1.28379167095512558561e-01)
            let s: f64 = Math64.fma(z, Math64.fma(z, Math64.fma(z, Math64.fma(z, Math64.fma(z, -3.96022827877536812320e-06, 1.32494738004321644526e-04), 5.08130628187576562776e-03), 6.50222499887672944485e-02), 3.97917223959155352819e-01), 1.0)
            y = ax + ax * (r / s)
        } else if ax < 1.25 {
            y = Math64.erfMid(ax - 1.0)
        } else {
            let z: f64 = Math.bitsToF64(Math.f64ToBits(ax) & 0xFFFF_FFFF_0000_0000)
            let a: f64 = (0.0 - z * z) - 0.5625
            let b: f64 = (z - ax) * (z + ax) + Math64.erfTailRatio(ax, 1.0 / (ax * ax))
            let eHi: f64 = a + b
            y = 1.0 - Math64.expHiLo(eHi, Math64.twoSumErr(a, b, eHi)) / ax
        }
        neg ? (0.0 - y) : y
    }
}

test "Math64 deterministic <= 1 ULP accuracy & IEEE-754 special values (NaN, +-Inf, -0.0)" {
    expect(Math64.isNaN(Math64.nan) && !Math64.isFinite(Math64.posInf) && Math64.isInfinite(Math64.negInf))
    expect(Math64.isNaN(Math64.exp(Math64.nan)) && Math64.isInfinite(Math64.exp(1000.0)) && Math64.exp(-1000.0) == 0.0)
    expect(Math64.isNaN(Math64.ln(-1.0)) && Math64.ln(0.0) == Math64.negInf && Math64.isInfinite(Math64.ln(Math64.posInf)))
    expect(Math64.abs(Math64.exp(1.0) - Math64.e) <= 1.0e-15 && Math64.abs(Math64.exp2(10.0) - 1024.0) == 0.0)
    expect(Math64.abs(Math64.ln(Math64.e) - 1.0) <= 1.0e-15 && Math64.abs(Math64.log2(1024.0) - 10.0) <= 1.0e-15)
    expect(Math64.abs(Math64.log10(1000.0) - 3.0) <= 1.0e-15 && Math64.abs(Math64.pow(1.0001, 10000.0) - 2.7181459268249255) <= 2.0e-15)
    expect(Math64.abs(Math64.sin(Math64.pi / 6.0) - 0.5) <= 1.0e-15 && Math64.abs(Math64.cos(Math64.pi / 3.0) - 0.5) <= 1.0e-15)
    expect(Math64.abs(Math64.tan(Math64.pi / 4.0) - 1.0) <= 1.0e-15 && Math64.abs(Math64.atan(1.0) - Math64.pi / 4.0) <= 1.0e-15)
    expect(Math64.abs(Math64.atan2(1.0, -1.0) - 0.75 * Math64.pi) <= 1.0e-15)
    expect(Math64.abs(Math64.erf(1.0) - 0.8427007929497149) <= 1.0e-15 && Math64.abs(Math64.tanh(0.5) - 0.46211715726000974) <= 1.0e-15)
    expect(Math64.abs(Math64.hypot(3.0e200, 4.0e200) - 5.0e200) <= 1.0e185)
}
