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
    pub static fun sqrt(_ value: f32) -> f32 {
        if !FloatMath.isFinite(value) || value <= 0.0 {
            return 0.0
        }
        Math.sqrt32(value)
    }

    /// Multiplies `value` by `2^exponent` (`|exponent| <= 127`) in O(1) via IEEE-754 exponent construction.
    pub static fun scaleByPowerOfTwo(_ value: f32, exponent: i32) -> f32 {
        if value == 0.0 || !FloatMath.isFinite(value) { return value }
        let k: i32 = exponent > 127 ? 127 : (exponent < -127 ? -127 : exponent)
        if k == -127 { return value * 0.5 * Math.bitsToF32(0x0080_0000) }
        value * Math.bitsToF32(((k +% 127) as u32) << 23)
    }

    /// `e^value` via range reduction `value = k * ln2 + remainder` + degree-7 polynomial.
    pub static fun exp(_ value: f32) -> f32 {
        if !FloatMath.isFinite(value) {
            return 0.0
        }
        if value > 88.0 {
            return 1000000000000000000000000000000000000.0
        }
        if value < -87.0 {
            return 0.0
        }
        let k: i32 = FloatMath.roundToInt32(value * 1.44269504)
        let kf = k as f32
        let rem: f32 = (value - kf * 0.693145751953125) - kf * 0.00000142860677
        let high: f32 = 0.041666668 + rem * (0.008333334 + rem * (0.0013888889 + rem * 0.00019841270))
        let poly: f32 = 1.0 + rem * (1.0 + rem * (0.5 + rem * (0.16666667 + rem * high)))
        FloatMath.scaleByPowerOfTwo(poly, exponent: k)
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
    pub static fun ln(_ x0: f32) -> f32 {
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

    /// Deterministic `pow(base, exponent)` for `base >= 0` (exact for `0`, `1`, and `exponent == 1, 2, 4`).
    pub static fun pow(_ base: f32, _ exponent: f32) -> f32 {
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
        expect(!FloatMath.isFinite(nan))
        expect(FloatMath.sanitize(nan, fallback: 7.0) == 7.0)
        expect(FloatMath.roundToInt32(nan) == 0)
    }
}
