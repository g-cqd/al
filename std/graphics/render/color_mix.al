/// `al.std.graphics.render.color_mix` — W3C CSS Color 4/5 compliant `color-mix()` interpolation
/// across `srgb`, `srgbLinear`, `oklab`, and cylindrical `oklch` (`shorter`, `longer`, `increasing`,
/// `decreasing` hue interpolation with achromatic hue carry-forward + CSS Color 4 OKLCH gamut mapping,
/// CSS Color 5 §2.2 percentage normalization, and CSS Color 4 §12.3 premultiplied alpha),
/// providing full `AemiColor.CSSColorMix` parity (`proven`, `no_alloc`, `no_recursion`).
///
/// ```al
/// let red = ColorRGB.rgb(1.0, 0.0, 0.0)
/// let blue = ColorRGB.rgb(0.0, 0.0, 1.0)
/// let m: CSSColorMixResult = CSSColorMix.mix(space: .srgb, first: red, p1: 50.0, second: blue, p2: 50.0)
/// m.ok && FloatMath.abs(m.color.r - 0.5) < 0.01
/// ```
proven mod al.std.graphics.render.color_mix

use al.std.graphics.render.oklab
use al.std.math.float_math

/// Interpolation color space for `CSSColorMix.mix`.
pub enum CSSColorMixSpace: Equatable, Hashable, Sendable {
    /// Gamma-encoded sRGB interpolation.
    case srgb
    /// Physically linear sRGB interpolation.
    case srgbLinear
    /// Perceptually uniform Cartesian OKLab interpolation.
    case oklab
    /// Perceptually uniform cylindrical OKLCH interpolation with gamut mapping.
    case oklch
}

/// Cylindrical hue interpolation strategy per W3C CSS Color 4 §12.4.
pub enum CSSHueMethod: Equatable, Hashable, Sendable {
    /// Shortest arc (`|h2 - h1| <= 180°`, CSS default).
    case shorter
    /// Longest arc (`|h2 - h1| >= 180°`).
    case longer
    /// Monotonically increasing angle (`h2 >= h1`).
    case increasing
    /// Monotonically decreasing angle (`h2 <= h1`).
    case decreasing
}

/// Result of `CSSColorMix.mix`: `ok == false` when both normalized weights are `0%`.
pub struct CSSColorMixResult: Sendable {
    /// `true` iff weights normalized validly (`p1 + p2 > 0`).
    pub let ok: bool
    /// Resulting sRGB color with alpha channel in `[0.0, 1.0]`.
    pub let color: ColorRGB
}

/// W3C CSS Color 4/5 `color-mix()` engine (`proven`, `no_alloc`, `no_recursion`).
pub struct CSSColorMix: Sendable {
    /// Adjusts raw hue difference `d = h2 - h1` according to CSS Color 4 §12.4 `method`.
    private static fun adjustHueDelta(_ d: f32, method: CSSHueMethod) -> f32
    spec { effects no_alloc, no_recursion } {
        switch method {
            case .shorter {
                if d > 180.0 {
                    return d - 360.0
                }
                return d < -180.0 ? (d + 360.0) : d
            }
            case .longer {
                if d > 0.0 && d < 180.0 {
                    return d - 360.0
                }
                return (d <= 0.0 && d > -180.0) ? (d + 360.0) : d
            }
            case .increasing {
                return d < 0.0 ? (d + 360.0) : d
            }
            case .decreasing {
                return d > 0.0 ? (d - 360.0) : d
            }
        }
    }

    /// Interpolates two hue angles `h1, h2` in `[0, 360)` by `t` in `[0, 1]` per CSS Color 4 §12.4,
    /// carrying forward the chromatic hue when either endpoint is achromatic (`chroma < 1e-5`).
    pub static fun interpolateHue(
        _ h1: f32,
        c1: f32,
        _ h2: f32,
        c2: f32,
        t: f32,
        method: CSSHueMethod = .shorter
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        let a1: bool = c1 < 0.000_01
        let a2: bool = c2 < 0.000_01
        if a1 && a2 {
            return 0.0
        }
        if a1 {
            return h2
        }
        if a2 {
            return h1
        }
        let d: f32 = CSSColorMix.adjustHueDelta(h2 - h1, method: method)
        let raw: f32 = h1 + d * t
        let wrapped: f32 = raw - FloatMath.floor(raw / 360.0) * 360.0
        (wrapped >= 360.0 || wrapped < 0.0) ? (0.0 as f32) : wrapped
    }

    /// Mixes `first` and `second` in `OKLab` or `OKLCH` space with premultiplied alpha weights `u1, u2`.
    private static fun mixPerceptual(
        space: CSSColorMixSpace,
        hue: CSSHueMethod,
        first: ColorRGB,
        second: ColorRGB,
        u1: f32,
        u2: f32,
        finalA: f32
    ) -> CSSColorMixResult
    spec { effects no_alloc, no_recursion } {
        let lab1: OKLab = OKLab.fromRGB(first)
        let lab2: OKLab = OKLab.fromRGB(second)
        if space == .oklab {
            let mixed = OKLab(
                l: lab1.l * u1 + lab2.l * u2,
                a: lab1.a * u1 + lab2.a * u2,
                b: lab1.b * u1 + lab2.b * u2
            )
            return CSSColorMixResult(ok: true, color: mixed.toRGB(alpha: finalA))
        }
        let lch1: OKLCH = lab1.toOKLCH()
        let lch2: OKLCH = lab2.toOKLCH()
        let h: f32 = CSSColorMix.interpolateHue(lch1.h, c1: lch1.c, lch2.h, c2: lch2.c, t: u2, method: hue)
        let mixed = OKLCH(l: lch1.l * u1 + lch2.l * u2, c: lch1.c * u1 + lch2.c * u2, h: h)
        CSSColorMixResult(ok: true, color: mixed.gamutMappedRGB(alpha: finalA))
    }

    /// Mixes `first` (percentage `p1` in `[0, 100]`) and `second` (percentage `p2` in `[0, 100]`)
    /// per CSS Color 5 §2.2 percentage normalization and CSS Color 4 §12.3 premultiplied alpha.
    /// Returns `ok: false` when `p1 + p2 <= 0.0`.
    pub static fun mix(
        space: CSSColorMixSpace,
        hue: CSSHueMethod = .shorter,
        first: ColorRGB,
        p1: f32,
        second: ColorRGB,
        p2: f32
    ) -> CSSColorMixResult
    spec { effects no_alloc, no_recursion } {
        let c1: f32 = FloatMath.clamp(FloatMath.sanitize(p1, fallback: 0.0), lower: 0.0, upper: 100.0)
        let c2: f32 = FloatMath.clamp(FloatMath.sanitize(p2, fallback: 0.0), lower: 0.0, upper: 100.0)
        let sum: f32 = c1 + c2
        if sum <= 0.0 {
            return CSSColorMixResult(ok: false, color: ColorRGB.rgb(0.0, 0.0, 0.0, a: 0.0))
        }
        let w1: f32 = c1 / sum
        let w2: f32 = c2 / sum
        let alphaMult: f32 = sum < 100.0 ? (sum / 100.0) : 1.0
        let interpA: f32 = first.a * w1 + second.a * w2
        let finalA: f32 = FloatMath.clamp(interpA * alphaMult, lower: 0.0, upper: 1.0)
        if interpA <= 0.000_01 {
            return CSSColorMixResult(ok: true, color: ColorRGB.rgb(0.0, 0.0, 0.0, a: 0.0))
        }
        let u1: f32 = (first.a * w1) / interpA
        let u2: f32 = (second.a * w2) / interpA
        if space == .oklab || space == .oklch {
            return CSSColorMix.mixPerceptual(space: space, hue: hue, first: first, second: second, u1: u1, u2: u2, finalA: finalA)
        }
        if space == .srgbLinear {
            let r: f32 = ColorRGB.sRGBToLinear(first.r) * u1 + ColorRGB.sRGBToLinear(second.r) * u2
            let g: f32 = ColorRGB.sRGBToLinear(first.g) * u1 + ColorRGB.sRGBToLinear(second.g) * u2
            let b: f32 = ColorRGB.sRGBToLinear(first.b) * u1 + ColorRGB.sRGBToLinear(second.b) * u2
            return CSSColorMixResult(ok: true, color: ColorRGB.rgb(ColorRGB.linearToSRGB(r), ColorRGB.linearToSRGB(g), ColorRGB.linearToSRGB(b), a: finalA))
        }
        CSSColorMixResult(ok: true, color: ColorRGB.rgb(first.r * u1 + second.r * u2, first.g * u1 + second.g * u2, first.b * u1 + second.b * u2, a: finalA))
    }
}

suite "al.std.graphics.render.color_mix — W3C CSS Color 4/5 color-mix()" {
    test "normalizes CSS Color 5 percentages across sRGB, linear sRGB, OKLab, and OKLCH hue arcs" {
        let red = ColorRGB.rgb(1.0, 0.0, 0.0)
        let blue = ColorRGB.rgb(0.0, 0.0, 1.0)
        let halfSrgb: CSSColorMixResult = CSSColorMix.mix(space: .srgb, first: red, p1: 50.0, second: blue, p2: 50.0)
        expect(halfSrgb.ok && FloatMath.abs(halfSrgb.color.r - 0.5) < 0.01 && FloatMath.abs(halfSrgb.color.b - 0.5) < 0.01 && halfSrgb.color.a == 1.0)

        // p1 + p2 = 50% < 100% scales resulting alpha by 0.5 per CSS Color 5 §2.2
        let halfAlpha: CSSColorMixResult = CSSColorMix.mix(space: .srgb, first: red, p1: 25.0, second: blue, p2: 25.0)
        expect(halfAlpha.ok && FloatMath.abs(halfAlpha.color.a - 0.5) < 0.01)

        // Linear sRGB midpoint is brighter (~0.735) than gamma sRGB (0.5)
        let linMid: CSSColorMixResult = CSSColorMix.mix(space: .srgbLinear, first: red, p1: 50.0, second: blue, p2: 50.0)
        expect(linMid.ok && linMid.color.r > 0.72 && linMid.color.r < 0.75)

        // OKLab and OKLCH shorter vs longer hue arcs diverge predictably
        let okShort: CSSColorMixResult = CSSColorMix.mix(space: .oklch, hue: .shorter, first: red, p1: 50.0, second: blue, p2: 50.0)
        let okLong: CSSColorMixResult = CSSColorMix.mix(space: .oklch, hue: .longer, first: red, p1: 50.0, second: blue, p2: 50.0)
        expect(okShort.ok && okLong.ok && okLong.color.g > okShort.color.g + 0.3)

        // Achromatic carry-forward: gray + hue 200 yields hue 200
        let hCarry: f32 = CSSColorMix.interpolateHue(0.0, c1: 0.0, 200.0, c2: 0.15, t: 0.5)
        expect(FloatMath.abs(hCarry - 200.0) < 0.01)

        // Undefined 0% + 0% mix fails closed
        let zeroMix: CSSColorMixResult = CSSColorMix.mix(space: .srgb, first: red, p1: 0.0, second: blue, p2: 0.0)
        expect(!zeroMix.ok)
    }
}
