/// `al.std.graphics.render.apca` — Accessible Perceptual Contrast Algorithm (APCA W3 / WCAG 3.0
/// draft, Andrew Somers) and physiological Color-Vision-Deficiency (CVD) dichromat simulation
/// (Machado, Oliveira & Fernandes, IEEE TVCG 2009), providing `AemiColor` (`APCA` + `CVD`) parity.
///
/// Unlike WCAG 2.x symmetric ratios (which systematically misrank light-on-dark UI pairs), APCA
/// computes signed perceptual lightness contrast `Lc` in approximately `[-108, +106]`:
/// - Positive `Lc`: dark text on light background (`Lc >= 60` fluent body text, `Lc >= 75` preferred).
/// - Negative `Lc`: light text on dark background (`Lc <= -60` fluent body text, `Lc <= -75` preferred).
///
/// ```al
/// let black = SRGBColor.fromRGBA(0x0000_00FF)
/// let white = SRGBColor.fromRGBA(0xFFFF_FFFF)
/// APCAContrast.meetsThreshold(text: black, background: white, minAbsLc: 75.0)
/// ```
proven mod al.std.graphics.render.apca

use al.std.math.float_math

/// Color-vision deficiency simulation modes (Machado et al., IEEE TVCG 2009, severity = 1.0).
pub enum ColorVisionDeficiency: Equatable, Hashable, Sendable {
    /// L-cone deficiency (red-blind dichromacy).
    case protanopia
    /// M-cone deficiency (green-blind dichromacy).
    case deuteranopia
    /// S-cone deficiency (blue-yellow dichromacy).
    case tritanopia
}

/// Normalized sRGB color triple (`0.0..=1.0` per channel).
pub struct SRGBColor: Sendable {
    /// Red channel in `[0.0, 1.0]`.
    pub let red: f32
    /// Green channel in `[0.0, 1.0]`.
    pub let green: f32
    /// Blue channel in `[0.0, 1.0]`.
    pub let blue: f32

    /// Unpacks a `0xRRGGBBAA` `u32` pixel into normalized sRGB channels.
    pub static fun fromRGBA(_ rgba: u32) -> SRGBColor
    spec { effects no_alloc, no_recursion } {
        let r = (((rgba >> 24) & 0xFF) as f32) / 255.0
        let g = (((rgba >> 16) & 0xFF) as f32) / 255.0
        let b = (((rgba >> 8) & 0xFF) as f32) / 255.0
        SRGBColor(red: r, green: g, blue: b)
    }
}

/// APCA W3 / WCAG 3.0 signed perceptual lightness contrast calculator (`proven`, `no_alloc`, `no_recursion`).
pub struct APCAContrast: Sendable {
    /// Computes `base^exp` for `base >= 0.0` via `exp(exp * ln(base))` using `FloatMath`.
    private static fun powNonNeg(_ base: f32, _ exp: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let b: f32 = FloatMath.sanitize(base, fallback: 0.0)
        if b <= 0.0 {
            return 0.0
        }
        FloatMath.exp(exp * FloatMath.ln(b))
    }

    /// Computes APCA screen luminance `Y` (`2.4` power curve + soft black clamp `0.022`).
    pub static fun screenLuminance(_ color: SRGBColor) -> f32
    spec { effects no_alloc, no_recursion } {
        let rc: f32 = FloatMath.clamp(FloatMath.sanitize(color.red, fallback: 0.0), lower: 0.0, upper: 1.0)
        let gc: f32 = FloatMath.clamp(FloatMath.sanitize(color.green, fallback: 0.0), lower: 0.0, upper: 1.0)
        let bc: f32 = FloatMath.clamp(FloatMath.sanitize(color.blue, fallback: 0.0), lower: 0.0, upper: 1.0)
        let y: f32 = 0.2126729 * APCAContrast.powNonNeg(rc, 2.4)
            + 0.7151522 * APCAContrast.powNonNeg(gc, 2.4)
            + 0.0721750 * APCAContrast.powNonNeg(bc, 2.4)
        y >= 0.022 ? y : (y + APCAContrast.powNonNeg(0.022 - y, 1.414))
    }

    /// Computes signed APCA `Lc` contrast for `text` on `background` (`+` dark-on-light, `-` light-on-dark).
    pub static fun contrast(text: SRGBColor, background: SRGBColor) -> f32
    spec { effects no_alloc, no_recursion } {
        let txtY: f32 = APCAContrast.screenLuminance(text)
        let bgY: f32 = APCAContrast.screenLuminance(background)
        let diff: f32 = bgY > txtY ? (bgY - txtY) : (txtY - bgY)
        if diff < 0.0005 {
            return 0.0
        }
        if bgY > txtY {
            let sapc: f32 = (APCAContrast.powNonNeg(bgY, 0.56) - APCAContrast.powNonNeg(txtY, 0.57)) * 1.14
            return sapc < 0.1 ? 0.0 : (sapc - 0.027) * 100.0
        }
        let sapc: f32 = (APCAContrast.powNonNeg(bgY, 0.65) - APCAContrast.powNonNeg(txtY, 0.62)) * 1.14
        sapc > -0.1 ? 0.0 : (sapc + 0.027) * 100.0
    }

    /// Returns `true` when `|Lc(text, background)| >= minAbsLc` (e.g. `60.0` for fluent body text, `75.0` preferred).
    pub static fun meetsThreshold(text: SRGBColor, background: SRGBColor, minAbsLc: f32 = 60.0) -> bool
    spec { effects no_alloc, no_recursion } {
        let lc: f32 = APCAContrast.contrast(text: text, background: background)
        let mag: f32 = lc < 0.0 ? (0.0 - lc) : lc
        mag >= minAbsLc
    }
}

/// Physiological Color-Vision-Deficiency (CVD) dichromat simulator (`Machado et al., IEEE TVCG 2009`).
pub struct ColorVisionSimulator: Sendable {
    /// Converts one sRGB channel `[0, 1]` to linear light.
    private static fun toLinear(_ c: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let x: f32 = FloatMath.clamp(FloatMath.sanitize(c, fallback: 0.0), lower: 0.0, upper: 1.0)
        x <= 0.04045 ? (x / 12.92) : APCAContrast.powNonNeg((x + 0.055) / 1.055, 2.4)
    }

    /// Converts one linear-light channel `[0, 1]` back to sRGB.
    private static fun toSRGB(_ c: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let x: f32 = FloatMath.clamp(FloatMath.sanitize(c, fallback: 0.0), lower: 0.0, upper: 1.0)
        x <= 0.0031308 ? (x * 12.92) : (1.055 * APCAContrast.powNonNeg(x, 1.0 / 2.4) - 0.055)
    }

    /// Simulates how `color` appears under full dichromatic `deficiency` (severity = 1.0).
    pub static fun simulate(_ color: SRGBColor, _ deficiency: ColorVisionDeficiency) -> SRGBColor
    spec { effects no_alloc, no_recursion } {
        let r: f32 = ColorVisionSimulator.toLinear(color.red)
        let g: f32 = ColorVisionSimulator.toLinear(color.green)
        let b: f32 = ColorVisionSimulator.toLinear(color.blue)
        var nr: f32 = r
        var ng: f32 = g
        var nb: f32 = b
        switch deficiency {
            case .protanopia {
                nr = 0.152286 * r + 1.052583 * g - 0.204868 * b
                ng = 0.114503 * r + 0.786281 * g + 0.099216 * b
                nb = -0.003882 * r - 0.048116 * g + 1.051998 * b
            }
            case .deuteranopia {
                nr = 0.367322 * r + 0.860646 * g - 0.227968 * b
                ng = 0.280085 * r + 0.672501 * g + 0.047413 * b
                nb = -0.011820 * r + 0.042940 * g + 0.968881 * b
            }
            case .tritanopia {
                nr = 1.255528 * r - 0.076749 * g - 0.178779 * b
                ng = -0.078411 * r + 0.930809 * g + 0.147602 * b
                nb = 0.004733 * r + 0.691367 * g + 0.303900 * b
            }
        }
        SRGBColor(
            red: ColorVisionSimulator.toSRGB(nr),
            green: ColorVisionSimulator.toSRGB(ng),
            blue: ColorVisionSimulator.toSRGB(nb)
        )
    }
}

suite "al.std.graphics.render.apca — WCAG 3.0 APCA Perceptual Contrast & Machado CVD Simulation" {
    test "computes signed APCA Lc polarity for dark-on-light (+106) and light-on-dark (-108)" {
        let black = SRGBColor.fromRGBA(0x0000_00FF)
        let white = SRGBColor.fromRGBA(0xFFFF_FFFF)
        let midGray = SRGBColor.fromRGBA(0x8888_88FF)
        let bow: f32 = APCAContrast.contrast(text: black, background: white)
        let wob: f32 = APCAContrast.contrast(text: white, background: black)
        let same: f32 = APCAContrast.contrast(text: midGray, background: midGray)
        expect(bow > 100.0 && bow < 110.0)
        expect(wob < -100.0 && wob > -112.0)
        expect(same == 0.0)
        expect(APCAContrast.meetsThreshold(text: black, background: white, minAbsLc: 75.0))
        expect(APCAContrast.meetsThreshold(text: white, background: black, minAbsLc: 75.0))
        expect(!APCAContrast.meetsThreshold(text: midGray, background: midGray, minAbsLc: 15.0))
    }

    test "CVD simulation preserves achromatic grays and shifts saturated red under protanopia" {
        let gray = SRGBColor(red: 0.5, green: 0.5, blue: 0.5)
        let simGray: SRGBColor = ColorVisionSimulator.simulate(gray, .deuteranopia)
        let dr: f32 = simGray.red > 0.5 ? (simGray.red - 0.5) : (0.5 - simGray.red)
        expect(dr < 0.02)

        let pureRed = SRGBColor(red: 1.0, green: 0.0, blue: 0.0)
        let protRed: SRGBColor = ColorVisionSimulator.simulate(pureRed, .protanopia)
        // Protanopia drastically attenuates pure red luminance (< 0.5)
        expect(protRed.red < 0.5 && protRed.green > 0.3 && protRed.blue < 0.05)
    }
}
