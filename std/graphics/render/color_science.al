/// W3C CSS Color 4/5 `ColorMix`, WCAG 2.1 contrast, APCA-W3 0.0.98G-4g perceptual contrast (`Lc`),
/// and Machado-Oliveira-Fernandes (IEEE TVCG 2009) CVD dichromat simulation
/// (`al.std.graphics.render.color_science`) ported from `AemiColor`.
mod al.std.graphics.render.color_science

use al.std.graphics.render.oklab
use al.std.math.float_math

/// Color interpolation spaces matching W3C CSS Color 4/5 `color-mix()`.
pub struct ColorSpace: Sendable {
    /// Gamma-encoded sRGB interpolation (`0`).
    pub static let srgb: u32 = 0
    /// Physically linear sRGB interpolation (`1`).
    pub static let srgbLinear: u32 = 1
    /// Perceptual Cartesian OKLab interpolation (`2`).
    pub static let oklab: u32 = 2
    /// Perceptual cylindrical OKLCH interpolation (`3`).
    pub static let oklch: u32 = 3
}

/// Cylindrical hue interpolation strategies matching W3C CSS Color 4 §12.4.
pub struct HueMethod: Sendable {
    /// Shortest arc on the hue circle (`0`, default).
    pub static let shorter: u32 = 0
    /// Longest arc on the hue circle (`1`).
    pub static let longer: u32 = 1
    /// Monotonically increasing hue angle (`2`).
    pub static let increasing: u32 = 2
    /// Monotonically decreasing hue angle (`3`).
    pub static let decreasing: u32 = 3
}

/// Physiological Color-Vision-Deficiency (CVD) dichromat types (Machado et al., IEEE TVCG 2009).
pub struct CVDKind: Sendable {
    /// Protanopia (L-cone deficiency, `0`).
    pub static let protanopia: u32 = 0
    /// Deuteranopia (M-cone deficiency, `1`).
    pub static let deuteranopia: u32 = 1
    /// Tritanopia (S-cone deficiency, `2`).
    pub static let tritanopia: u32 = 2
}

/// W3C CSS Color 4/5 compliant `color-mix()` engine with premultiplied alpha, percentage
/// normalization (`p1 + p2 < 100%` alpha multiplier), and cylindrical OKLCH hue interpolation.
pub struct ColorMix: Sendable {
    private static fun adjustArc(h1: inout f32, h2: inout f32, longer: bool) {
        let diff: f32 = h2 - h1
        if !longer {
            if diff > 180.0 {
                h1 = h1 + 360.0
            }
            else if diff < -180.0 {
                h2 = h2 + 360.0
            }
            return
        }
        if diff > 0.0 && diff < 180.0 {
            h1 = h1 + 360.0
        }
        else if diff > -180.0 && diff <= 0.0 {
            h2 = h2 + 360.0
        }
    }

    private static fun adjustHue(h1: inout f32, h2: inout f32, method: u32) {
        if method == HueMethod.shorter || method == HueMethod.longer {
            ColorMix.adjustArc(&h1, &h2, longer: method == HueMethod.longer)
        } else if method == HueMethod.increasing && h2 < h1 {
            h2 = h2 + 360.0
        } else if method == HueMethod.decreasing && h1 < h2 {
            h1 = h1 + 360.0
        }
    }

    private static fun interpolateHue(c1: OKLCH, c2: OKLCH, t: f32, method: u32) -> f32 {
        let a1: bool = c1.c < 0.000_01
        let a2: bool = c2.c < 0.000_01
        if a1 && a2 {
            return 0.0
        }
        if a1 {
            return c2.h
        }
        if a2 {
            return c1.h
        }
        var h1: f32 = c1.h
        var h2: f32 = c2.h
        ColorMix.adjustHue(&h1, &h2, method: method)
        let raw: f32 = h1 + (h2 - h1) * t
        raw - FloatMath.floor(raw / 360.0) * 360.0
    }

    private static fun mixLinear(
        first: ColorRGB, second: ColorRGB, wa1: f32, wa2: f32, invAlpha: f32, finalAlpha: f32
    ) -> ColorRGB {
        let r: f32 = (ColorRGB.sRGBToLinear(first.r) * wa1 + ColorRGB.sRGBToLinear(second.r) * wa2) * invAlpha
        let g: f32 = (ColorRGB.sRGBToLinear(first.g) * wa1 + ColorRGB.sRGBToLinear(second.g) * wa2) * invAlpha
        let b: f32 = (ColorRGB.sRGBToLinear(first.b) * wa1 + ColorRGB.sRGBToLinear(second.b) * wa2) * invAlpha
        ColorRGB.rgb(ColorRGB.linearToSRGB(r), ColorRGB.linearToSRGB(g), ColorRGB.linearToSRGB(b), a: finalAlpha)
    }

    private static fun mixOKLab(
        first: ColorRGB, second: ColorRGB, wa1: f32, wa2: f32, invAlpha: f32, finalAlpha: f32
    ) -> ColorRGB {
        let l1: OKLab = OKLab.fromRGB(first)
        let l2: OKLab = OKLab.fromRGB(second)
        let lv: f32 = (l1.l * wa1 + l2.l * wa2) * invAlpha
        let av: f32 = (l1.a * wa1 + l2.a * wa2) * invAlpha
        let bv: f32 = (l1.b * wa1 + l2.b * wa2) * invAlpha
        OKLab(l: lv, a: av, b: bv).toOKLCH().gamutMappedRGB(alpha: finalAlpha)
    }

    /// Mixes `first` (`firstPercent` in `0..100`) and `second` (`secondPercent` in `0..100`) in
    /// `space` (`ColorSpace`) following W3C CSS Color 5 §2.2 percentage normalization & premultiplied alpha.
    ///
    /// ```al
    /// let red: ColorRGB = ColorRGB.rgb(1.0, 0.0, 0.0)
    /// let blue: ColorRGB = ColorRGB.rgb(0.0, 0.0, 1.0)
    /// let shortM: ColorRGB = ColorMix.mix(space: ColorSpace.oklch, hue: HueMethod.shorter, first: red, second: blue)
    /// let longM: ColorRGB = ColorMix.mix(space: ColorSpace.oklch, hue: HueMethod.longer, first: red, second: blue)
    /// longM.g > shortM.g + 0.2
    /// ```
    pub static fun mix(
        space: u32 = ColorSpace.oklab,
        hue: u32 = HueMethod.shorter,
        first: ColorRGB,
        firstPercent: f32 = 50.0,
        second: ColorRGB,
        secondPercent: f32 = 50.0
    ) -> ColorRGB {
        let p1: f32 = FloatMath.clamp(FloatMath.sanitize(firstPercent, fallback: 50.0), lower: 0.0, upper: 100.0)
        let p2: f32 = FloatMath.clamp(FloatMath.sanitize(secondPercent, fallback: 50.0), lower: 0.0, upper: 100.0)
        let sum: f32 = p1 + p2
        if sum <= 0.000_01 {
            return ColorRGB.rgb(0.0, 0.0, 0.0, a: 0.0)
        }
        let w1: f32 = p1 / sum
        let w2: f32 = p2 / sum
        let alphaMult: f32 = sum < 100.0 ? (sum / 100.0) : 1.0
        let wa1: f32 = first.a * w1
        let wa2: f32 = second.a * w2
        let interpA: f32 = wa1 + wa2
        let finalA: f32 = FloatMath.clamp(interpA * alphaMult, lower: 0.0, upper: 1.0)
        if interpA <= 0.000_001 {
            return ColorRGB.rgb(0.0, 0.0, 0.0, a: 0.0)
        }
        let invA: f32 = 1.0 / interpA
        if space == ColorSpace.srgb {
            return ColorRGB.rgb(
                (first.r * wa1 + second.r * wa2) * invA,
                (first.g * wa1 + second.g * wa2) * invA,
                (first.b * wa1 + second.b * wa2) * invA,
                a: finalA
            )
        }
        if space == ColorSpace.srgbLinear {
            return ColorMix.mixLinear(
                first: first, second: second, wa1: wa1, wa2: wa2, invAlpha: invA, finalAlpha: finalA
            )
        }
        if space == ColorSpace.oklab {
            return ColorMix.mixOKLab(
                first: first, second: second, wa1: wa1, wa2: wa2, invAlpha: invA, finalAlpha: finalA
            )
        }
        let c1: OKLCH = OKLCH.fromRGB(first)
        let c2: OKLCH = OKLCH.fromRGB(second)
        let lv: f32 = (c1.l * wa1 + c2.l * wa2) * invA
        let cv: f32 = (c1.c * wa1 + c2.c * wa2) * invA
        let hv: f32 = ColorMix.interpolateHue(c1: c1, c2: c2, t: w2, method: hue)
        OKLCH.create(l: lv, c: cv, h: hv).gamutMappedRGB(alpha: finalA)
    }

    /// Convenience perceptual OKLab mix between two packed `0xRRGGBBAA` colors at `t` in `[0.0, 1.0]`.
    pub static fun mixRGBA8(_ a: u32, _ b: u32, fraction t: f32) -> u32 {
        let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(t, fallback: 0.5), lower: 0.0, upper: 1.0)
        let p2: f32 = clamped * 100.0
        ColorMix.mix(
            space: ColorSpace.oklab,
            first: ColorRGB.fromRGBA8(a), firstPercent: 100.0 - p2,
            second: ColorRGB.fromRGBA8(b), secondPercent: p2
        ).toRGBA8()
    }
}

/// WCAG 2.1 contrast ratio (`1..21`) and APCA-W3 0.0.98G-4g signed lightness contrast (`Lc` in `[-108, +106]`).
pub struct ColorContrast: Sendable {
    /// WCAG 2.1 symmetric contrast ratio in `[1.0, 21.0]` (`>= 4.5` AA body, `>= 7.0` AAA).
    pub static fun wcagRatio(_ first: ColorRGB, _ second: ColorRGB) -> f32 {
        let l1: f32 = FloatMath.clamp(first.relativeLuminance(), lower: 0.0, upper: 1.0)
        let l2: f32 = FloatMath.clamp(second.relativeLuminance(), lower: 0.0, upper: 1.0)
        let hi: f32 = FloatMath.max(l1, l2)
        let lo: f32 = FloatMath.min(l1, l2)
        (hi + 0.05) / (lo + 0.05)
    }

    /// APCA screen luminance `Y` (`2.4` power curve + soft black clamp at `0.022`).
    pub static fun apcaLuminance(_ color: ColorRGB) -> f32 {
        let r: f32 = FloatMath.pow(FloatMath.clamp(color.r, lower: 0.0, upper: 1.0), 2.4)
        let g: f32 = FloatMath.pow(FloatMath.clamp(color.g, lower: 0.0, upper: 1.0), 2.4)
        let b: f32 = FloatMath.pow(FloatMath.clamp(color.b, lower: 0.0, upper: 1.0), 2.4)
        let y: f32 = 0.2126729 * r + 0.7151522 * g + 0.0721750 * b
        y >= 0.022 ? y : (y + FloatMath.pow(0.022 - y, 1.414))
    }

    /// Signed APCA-W3 `Lc` perceptual contrast (`+` dark-on-light, `-` light-on-dark, `|Lc| >= 75` body text).
    ///
    /// ```al
    /// let bow: f32 = ColorContrast.apca(text: ColorRGB.rgb(0.0, 0.0, 0.0), background: ColorRGB.rgb(1.0, 1.0, 1.0))
    /// let wob: f32 = ColorContrast.apca(text: ColorRGB.rgb(1.0, 1.0, 1.0), background: ColorRGB.rgb(0.0, 0.0, 0.0))
    /// bow > 100.0 && wob < -100.0
    /// ```
    pub static fun apca(text: ColorRGB, background: ColorRGB) -> f32 {
        let txtY: f32 = ColorContrast.apcaLuminance(text)
        let bgY: f32 = ColorContrast.apcaLuminance(background)
        if FloatMath.abs(bgY - txtY) < 0.0005 {
            return 0.0
        }
        if bgY > txtY {
            let sapc: f32 = (FloatMath.pow(bgY, 0.56) - FloatMath.pow(txtY, 0.57)) * 1.14
            return sapc < 0.1 ? (0.0 as f32) : ((sapc - 0.027) * 100.0)
        }
        let sapc: f32 = (FloatMath.pow(bgY, 0.65) - FloatMath.pow(txtY, 0.62)) * 1.14
        sapc > -0.1 ? (0.0 as f32) : ((sapc + 0.027) * 100.0)
    }
}

/// Physiological Color-Vision-Deficiency (CVD) dichromat simulator (Machado et al., IEEE TVCG 2009).
pub struct CVD: Sendable {
    /// Simulates how `color` appears under full dichromatic vision (`CVDKind.protanopia`/`deuteranopia`/`tritanopia`).
    pub static fun simulate(_ color: ColorRGB, kind: u32) -> ColorRGB {
        let r: f32 = ColorRGB.sRGBToLinear(color.r)
        let g: f32 = ColorRGB.sRGBToLinear(color.g)
        let b: f32 = ColorRGB.sRGBToLinear(color.b)
        var nr: f32 = r
        var ng: f32 = g
        var nb: f32 = b
        if kind == CVDKind.protanopia {
            nr = 0.152286 * r + 1.052583 * g - 0.204868 * b
            ng = 0.114503 * r + 0.786281 * g + 0.099216 * b
            nb = -0.003882 * r - 0.048116 * g + 1.051998 * b
        } else if kind == CVDKind.deuteranopia {
            nr = 0.367322 * r + 0.860646 * g - 0.227968 * b
            ng = 0.280085 * r + 0.672501 * g + 0.047413 * b
            nb = -0.011820 * r + 0.042940 * g + 0.968881 * b
        } else {
            nr = 1.255528 * r - 0.076749 * g - 0.178779 * b
            ng = -0.078411 * r + 0.930809 * g + 0.147602 * b
            nb = 0.004733 * r + 0.691367 * g + 0.303900 * b
        }
        ColorRGB.rgb(ColorRGB.linearToSRGB(nr), ColorRGB.linearToSRGB(ng), ColorRGB.linearToSRGB(nb), a: color.a)
    }
}

suite "al.std.graphics.render.color_science AemiColor ColorMix, APCA, WCAG & CVD parity" {
    test "CSS Color 5 p1+p2<100% alpha multiplier, OKLCH shorter/longer hue, APCA polarity, WCAG 21:1 & CVD" {
        let red: ColorRGB = ColorRGB.rgb(1.0, 0.0, 0.0)
        let blue: ColorRGB = ColorRGB.rgb(0.0, 0.0, 1.0)
        let white: ColorRGB = ColorRGB.rgb(1.0, 1.0, 1.0)
        let black: ColorRGB = ColorRGB.rgb(0.0, 0.0, 0.0)
        let m60: ColorRGB = ColorMix.mix(
            space: ColorSpace.srgb, first: red, firstPercent: 20.0, second: blue, secondPercent: 40.0
        )
        let shortM: ColorRGB = ColorMix.mix(space: ColorSpace.oklch, hue: HueMethod.shorter, first: red, second: blue)
        let longM: ColorRGB = ColorMix.mix(space: ColorSpace.oklch, hue: HueMethod.longer, first: red, second: blue)
        let tint: ColorRGB = ColorMix.mix(
            space: ColorSpace.oklch, first: red, firstPercent: 50.0, second: white, secondPercent: 50.0
        )
        let hueDelta: f32 = FloatMath.abs(OKLCH.fromRGB(tint).h - OKLCH.fromRGB(red).h)
        let bow: f32 = ColorContrast.apca(text: black, background: white)
        let wob: f32 = ColorContrast.apca(text: white, background: black)
        let wcag: f32 = ColorContrast.wcagRatio(black, white)
        let greySim: ColorRGB = CVD.simulate(ColorRGB.rgb(0.5, 0.5, 0.5), kind: CVDKind.protanopia)
        let redSim: ColorRGB = CVD.simulate(red, kind: CVDKind.protanopia)
        expect(FloatMath.abs(m60.a - 0.6) < 0.001)
        expect(FloatMath.abs(m60.r - 0.3333) < 0.002)
        expect(longM.g > shortM.g + 0.2)
        expect(FloatMath.min(hueDelta, 360.0 - hueDelta) < 5.0)
        expect(bow > 100.0)
        expect(bow < 110.0)
        expect(wob < -100.0)
        expect(wob > -112.0)
        expect(ColorContrast.apca(text: white, background: white) == 0.0)
        expect(FloatMath.abs(wcag - 21.0) < 0.05)
        expect(FloatMath.abs(greySim.r - 0.5) < 0.02)
        expect(redSim.r < 0.6)
    }
}
