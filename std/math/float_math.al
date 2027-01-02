/// Deterministic `al` `f32` math kernel (`sqrt`, `exp`, `sin`, `cos`, `floor`, `sanitize`)
/// for `al.std.ui`: zero `libm` drift across macOS, iOS, Linux, and headless CI, plus NaN/Inf guards.
///
/// ```al
/// expect(FloatMath.floor(-1.5) == -2.0 && FloatMath.ceil(-1.25) == -1.0)
/// expect(FloatMath.isApproximatelyEqual(FloatMath.sqrt(4.0), 2.0, tolerance: 0.0001))
/// ```
proven mod al.std.math.float_math

/// Deterministic `f32` math utilities for UI layout, analytical springs, SDF rendering, and physics.
pub struct FloatMath: Sendable {
    /// `pi` as `f32`.
    pub static fun pi() -> f32 { 3.14159265 }

    /// Returns `true` iff `value` is finite (not `NaN` and not `+-Inf`: IEEE-754 `value - value == 0.0`).
    pub static fun isFinite(_ value: f32) -> bool { (value - value) == 0.0 }

    /// Sanitizes untrusted or platform floats, replacing `NaN`/`+-Inf` with `fallback`.
    pub static fun sanitize(_ value: f32, fallback: f32) -> f32 {
        FloatMath.isFinite(value) ? value : fallback
    }

    /// Absolute value (`Math.abs32`, single-cycle `FABS`).
    pub static fun abs(_ value: f32) -> f32 { Math.abs32(value) }

    /// Smaller of two values.
    pub static fun min(_ lhs: f32, _ rhs: f32) -> f32 { lhs < rhs ? lhs : rhs }

    /// Larger of two values.
    pub static fun max(_ lhs: f32, _ rhs: f32) -> f32 { lhs > rhs ? lhs : rhs }

    /// Clamps `value` into `[lower, upper]` (returns `lower` when `value` is non-finite or `upper < lower`).
    pub static fun clamp(_ value: f32, lower: f32, upper: f32) -> f32 {
        if !FloatMath.isFinite(value) || upper < lower {
            return lower
        }
        value < lower ? lower : (value > upper ? upper : value)
    }

    /// Linear interpolation `start + (end - start) * fraction`.
    pub static fun lerp(_ start: f32, _ end: f32, fraction: f32) -> f32 {
        start + (end - start) * fraction
    }

    /// Largest integer value `<= value` via hardware `Math.floor32` (returns `0.0` for non-finite inputs).
    pub static fun floor(_ value: f32) -> f32 {
        FloatMath.isFinite(value) ? Math.floor32(value) : 0.0
    }

    /// Smallest integer value `>= value` via hardware `Math.ceil32` (returns `0.0` for non-finite inputs).
    pub static fun ceil(_ value: f32) -> f32 {
        FloatMath.isFinite(value) ? Math.ceil32(value) : 0.0
    }

    /// Round half away from zero to `i32` (saturating at `+-2^30`; returns `0` for non-finite inputs).
    pub static fun roundToInt32(_ value: f32) -> i32 {
        if !FloatMath.isFinite(value) {
            return 0
        }
        if value >= 1073741824.0 {
            return 1073741824
        }
        if value <= -1073741824.0 {
            return -1073741824
        }
        value < 0.0 ? ((value - 0.5) as i32) : ((value + 0.5) as i32)
    }

    /// IEEE-754 hardware square root (`fsqrt` on ARM64 / `sqrtss` on x86-64); returns `0.0` for `<= 0` or NaN/Inf.
    pub static fun sqrt(_ value: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(value) || value <= 0.0 {
            return 0.0
        }
        Math.sqrt32(value)
    }

    /// Multiplies `value` by `2^exponent` (`|exponent| <= 127`) in O(1) via IEEE-754 exponent construction.
    pub static fun scaleByPowerOfTwo(_ value: f32, exponent: i32) -> f32
    spec { effects no_alloc, no_recursion } {
        if value == 0.0 || !FloatMath.isFinite(value) { return value }
        let k: i32 = exponent > 127 ? 127 : (exponent < -127 ? -127 : exponent)
        if k == -127 { return value * 0.5 * Math.bitsToF32(0x0080_0000) }
        value * Math.bitsToF32(((k +% 127) as u32) << 23)
    }

    /// Deterministic base-2 exponential `2^value` (exact on integers, `< 2 ULP` across normal `f32` range).
    pub static fun exp2(_ value: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(value) { return 0.0 }
        if value >= 128.0 { return Math.bitsToF32(0x7F7F_FFFF) }
        if value <= -127.0 { return 0.0 }
        let k: i32 = FloatMath.roundToInt32(value)
        let rem: f32 = (value - (k as f32)) * 0.6931471805599453
        var poly: f32 = Math.fma32(rem, 0.00019841270, 0.0013888889)
        poly = Math.fma32(rem, poly, 0.0083333338)
        poly = Math.fma32(rem, poly, 0.041666668)
        poly = Math.fma32(rem, poly, 0.16666667)
        poly = Math.fma32(rem, poly, 0.5)
        poly = Math.fma32(rem, poly, 1.0)
        poly = Math.fma32(rem, poly, 1.0)
        if k < -126 {
            let halfK: i32 = k / 2
            let s1: f32 = Math.bitsToF32(((halfK +% 127) as u32) << 23)
            let s2: f32 = Math.bitsToF32((((k - halfK) +% 127) as u32) << 23)
            return (poly * s1) * s2
        }
        poly * Math.bitsToF32(((k +% 127) as u32) << 23)
    }

    /// Deterministic real cube root `cbrt(value)` supporting negative, zero, subnormal, and full normal `f32` range.
    pub static fun cbrt(_ value: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(value) || value == 0.0 { return 0.0 }
        let neg: bool = value < 0.0
        var ax: f32 = neg ? (0.0 - value) : value
        var expBias: i32 = 0
        if ax < Math.bitsToF32(0x0080_0000) {
            ax = ax * Math.bitsToF32(0x4B80_0000) // * 2^24
            expBias = -8
        }
        let bits: u32 = Math.f32ToBits(ax)
        let k: i32 = (((bits >> 23) & 0xFF) as i32) -% 127
        let kAdj: i32 = k +% 150
        let qAdj: i32 = kAdj / 3
        let r: i32 = kAdj -% qAdj *% 3
        let q: i32 = (qAdj -% 50) +% expBias
        var m: f32 = Math.bitsToF32((bits & 0x007F_FFFF) | 0x3F80_0000)
        if r == 1 { m *= 2.0 }
        if r == 2 { m *= 4.0 }
        var y: f32 = Math.bitsToF32((Math.f32ToBits(m) / 3) +% 0x2A51_7D3C)
        let y3a: f32 = y * y * y
        y = y * (y3a + 2.0 * m) / (2.0 * y3a + m)
        let y3b: f32 = y * y * y
        y = y * (y3b + 2.0 * m) / (2.0 * y3b + m)
        let out: f32 = FloatMath.scaleByPowerOfTwo(y, exponent: q)
        neg ? (0.0 - out) : out
    }

    /// `e^value` via Cody-Waite range reduction `value = k * ln2 + remainder` + hardware FMA Horner polynomial
    /// + 1-cycle IEEE-754 `2^k` scaling (1-ULP IEEE-754 binary32 accuracy).
    pub static fun exp(_ value: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(value) {
            return 0.0
        }
        if value > 88.0 {
            return 1000000000000000000000000000000000000.0
        }
        if value < -88.722839 {
            return 0.0
        }
        let k: i32 = FloatMath.roundToInt32(value * 1.4426950408889634)
        let kf = k as f32
        let rem: f32 = Math.fma32(0.0 - kf, 0.000001428606765330187, Math.fma32(0.0 - kf, 0.693145751953125, value))
        var poly: f32 = Math.fma32(rem, 0.00019841270, 0.0013888889)
        poly = Math.fma32(rem, poly, 0.0083333338)
        poly = Math.fma32(rem, poly, 0.041666668)
        poly = Math.fma32(rem, poly, 0.16666667)
        poly = Math.fma32(rem, poly, 0.5)
        poly = Math.fma32(rem, poly, 1.0)
        poly = Math.fma32(rem, poly, 1.0)
        if k < -126 {
            let halfK: i32 = k / 2
            let s1: f32 = Math.bitsToF32(((halfK +% 127) as u32) << 23)
            let s2: f32 = Math.bitsToF32((((k - halfK) +% 127) as u32) << 23)
            return (poly * s1) * s2
        }
        poly * Math.bitsToF32(((k +% 127) as u32) << 23)
    }

    /// 4-lane hardware NEON `Simd4<f32>` `exp(v)` (`FMLA.4S` degree-6 Horner + 1-cycle `FMOV` `2^k` scaling).
    /// Assumes inputs are finite and clamped into `[-87.0, 88.0]` (ideal for shifted softmax `x - max <= 0`).
    pub static fun exp4(_ v: Simd4<f32>) -> Simd4<f32>
    spec { effects no_alloc, no_recursion } {
        let lo = Simd4<f32>.splat(-87.0)
        let hi = Simd4<f32>.splat(88.0)
        let x = v.max(lo).min(hi)
        let invLn2 = Simd4<f32>.splat(1.4426950408889634)
        let scaled = x.mul(invLn2)
        let k0: i32 = FloatMath.roundToInt32(scaled.lane(0))
        let k1: i32 = FloatMath.roundToInt32(scaled.lane(1))
        let k2: i32 = FloatMath.roundToInt32(scaled.lane(2))
        let k3: i32 = FloatMath.roundToInt32(scaled.lane(3))
        let kf = Simd4<f32>.make(k0 as f32, k1 as f32, k2 as f32, k3 as f32)
        let negLn2Hi = Simd4<f32>.splat(-0.693145751953125)
        let negLn2Lo = Simd4<f32>.splat(-0.000001428606765330187)
        let r = kf.fma(negLn2Lo, kf.fma(negLn2Hi, x))
        var p = r.fma(Simd4<f32>.splat(0.00019841270), Simd4<f32>.splat(0.0013888889))
        p = r.fma(p, Simd4<f32>.splat(0.0083333338))
        p = r.fma(p, Simd4<f32>.splat(0.041666668))
        p = r.fma(p, Simd4<f32>.splat(0.16666667))
        p = r.fma(p, Simd4<f32>.splat(0.5))
        p = r.fma(p, Simd4<f32>.splat(1.0))
        p = r.fma(p, Simd4<f32>.splat(1.0))
        let s = Simd4<f32>.make(
            Math.bitsToF32(((k0 +% 127) as u32) << 23),
            Math.bitsToF32(((k1 +% 127) as u32) << 23),
            Math.bitsToF32(((k2 +% 127) as u32) << 23),
            Math.bitsToF32(((k3 +% 127) as u32) << 23)
        )
        p.mul(s)
    }

    /// `sin(radians)` via range reduction into `[-pi/2, pi/2]` and odd Taylor polynomial to `x^13`.
    pub static fun sin(_ radians: f32) -> f32 {
        if !FloatMath.isFinite(radians) {
            return 0.0
        }
        let k: f32 = FloatMath.floor(radians * 0.15915494 + 0.5)
        var angle: f32 = (radians - k * 6.28125) - k * 0.0019353072
        if angle > 1.5707964 {
            angle = 3.14159265 - angle
        }
        if angle < -1.5707964 {
            angle = -3.14159265 - angle
        }
        let sq: f32 = angle * angle
        let high: f32 = 0.0000027557319 + sq * (-0.000000025052108 + sq * 0.00000000016059044)
        angle * (1.0 + sq * (-0.16666667 + sq * (0.008333334 + sq * (-0.0001984127 + sq * high))))
    }

    /// `cos(radians) = sin(radians + pi/2)`.
    pub static fun cos(_ radians: f32) -> f32 { FloatMath.sin(radians + 1.5707964) }

    private static fun atanUnit(_ z: f32) -> f32 {
        let z2: f32 = z * z
        z * (0.999866 + z2 * (-0.3302995 + z2 * (0.180141 + z2 * (-0.085133 + z2 * 0.0208351))))
    }

    /// Deterministic four-quadrant `atan2(y, x)` in `[-pi, pi]` (zero `libm` drift, NaN-safe).
    pub static fun atan2(_ y: f32, _ x: f32) -> f32 {
        if !FloatMath.isFinite(x) || !FloatMath.isFinite(y) {
            return 0.0
        }
        let ax: f32 = FloatMath.abs(x)
        let ay: f32 = FloatMath.abs(y)
        if ax < 0.0000001 && ay < 0.0000001 {
            return 0.0
        }
        let base: f32 = ax >= ay
        ? FloatMath.atanUnit(ay / ax)
        : (1.5707964 - FloatMath.atanUnit(ax / ay))
        let q: f32 = x < 0.0 ? (3.14159265 - base) : base
        y < 0.0 ? (0.0 - q) : q
    }

    /// Deterministic natural logarithm `ln(x)` for `x > 0` via O(1) IEEE-754 bit extraction (`zero libm`).
    pub static fun ln(_ x0: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(x0) || x0 <= 0.0 { return 0.0 }
        var x: f32 = x0
        var bits: u32 = Math.f32ToBits(x)
        var k: i32 = (((bits >> 23) & 0xFF) as i32) -% 127
        if k == -127 {
            x = x * Math.bitsToF32(0x4B80_0000)
            bits = Math.f32ToBits(x)
            k = (((bits >> 23) & 0xFF) as i32) -% 151
        }
        var m: f32 = Math.bitsToF32((bits & 0x007F_FFFF) | 0x3F80_0000)
        if m >= 1.41421356 {
            m *= 0.5
            k +%= 1
        }
        let t: f32 = (m - 1.0) / (m + 1.0)
        let t2: f32 = t * t
        let poly: f32 = 1.0 + t2 * (0.33333334 + t2 * (0.2 + t2 * (0.14285715 + t2 * 0.11111111)))
        (k as f32) * 0.69314718 + 2.0 * t * poly
    }

    /// Deterministic base-2 logarithm `log2(x)` for `x > 0` (exact on powers of 2, `zero libm`).
    pub static fun log2(_ x0: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(x0) || x0 <= 0.0 { return 0.0 }
        var x: f32 = x0
        var bits: u32 = Math.f32ToBits(x)
        var k: i32 = (((bits >> 23) & 0xFF) as i32) -% 127
        if k == -127 {
            x = x * Math.bitsToF32(0x4B80_0000)
            bits = Math.f32ToBits(x)
            k = (((bits >> 23) & 0xFF) as i32) -% 151
        }
        var m: f32 = Math.bitsToF32((bits & 0x007F_FFFF) | 0x3F80_0000)
        if m >= 1.41421356 {
            m *= 0.5
            k +%= 1
        }
        let t: f32 = (m - 1.0) / (m + 1.0)
        let t2: f32 = t * t
        let poly: f32 = 1.0 + t2 * (0.33333334 + t2 * (0.2 + t2 * (0.14285715 + t2 * 0.11111111)))
        (k as f32) + (2.0 * t * poly) * 1.4426950408889634
    }

    /// Deterministic `pow(base, exponent)` for `base >= 0` (exact for `0`, `1`, and `exponent == 1, 2, 4`).
    pub static fun pow(_ base: f32, _ exponent: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(base) || !FloatMath.isFinite(exponent) {
            return 0.0
        }
        if exponent == 0.0 {
            return 1.0
        }
        if base <= 0.0 {
            return 0.0
        }
        if base == 1.0 || exponent == 1.0 {
            return base
        }
        if exponent == 2.0 {
            return base * base
        }
        if exponent == 4.0 {
            let b2: f32 = base * base
            return b2 * b2
        }
        FloatMath.exp(exponent * FloatMath.ln(base))
    }

    /// Returns `true` when `|lhs - rhs| <= tolerance`.
    pub static fun isApproximatelyEqual(_ lhs: f32, _ rhs: f32, tolerance: f32) -> bool {
        FloatMath.abs(lhs - rhs) <= tolerance
    }
}

suite "al.std.math.float_math deterministic f32 math and NaN safety" {
    test "floor, ceil, roundToInt32, sqrt, exp, sin, cos, and sanitize" {
        let nan: f32 = 0.0 / 0.0
        expect(FloatMath.floor(-1.5) == -2.0)
        expect(FloatMath.ceil(-1.25) == -1.0)
        expect(FloatMath.roundToInt32(-2.5) == -3)
        expect(FloatMath.isApproximatelyEqual(FloatMath.sqrt(2.0), 1.4142135, tolerance: 0.000002))
        expect(FloatMath.isApproximatelyEqual(FloatMath.exp(1.0), 2.7182817, tolerance: 0.00002))
        expect(FloatMath.isApproximatelyEqual(FloatMath.sin(0.5235988), 0.5, tolerance: 0.00001))
        expect(FloatMath.isApproximatelyEqual(FloatMath.exp2(3.5), 11.313708, tolerance: 0.00005))
        expect(FloatMath.isApproximatelyEqual(FloatMath.log2(16.0), 4.0, tolerance: 0.00001))
        expect(FloatMath.isApproximatelyEqual(FloatMath.cbrt(-27.0), -3.0, tolerance: 0.00001))
        expect(FloatMath.isApproximatelyEqual(FloatMath.pow(2.0, 2.4), 5.2780316, tolerance: 0.0001))
        expect(!FloatMath.isFinite(nan))
        expect(FloatMath.sanitize(nan, fallback: 7.0) == 7.0)
        expect(FloatMath.roundToInt32(nan) == 0)
    }
}
