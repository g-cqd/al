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

use al.std.core.protocols
use al.std.math.float_math
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Color-vision deficiency simulation modes (Machado et al., IEEE TVCG 2009, severity = 1.0).
pub enum ColorVisionDeficiency: Equatable, Hashable, TextOutputStreamable, Sendable {
    /// L-cone deficiency (red-blind dichromacy).
    case protanopia
    /// M-cone deficiency (green-blind dichromacy).
    case deuteranopia
    /// S-cone deficiency (blue-yellow dichromacy).
    case tritanopia

    /// `TextOutputStreamable`: streams `"protanopia"`, `"deuteranopia"`, or `"tritanopia"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        switch self {
            case .protanopia { TextStreamFmt.writeText(to: &out, b"protanopia") }
            case .deuteranopia { TextStreamFmt.writeText(to: &out, b"deuteranopia") }
            case .tritanopia { TextStreamFmt.writeText(to: &out, b"tritanopia") }
        }
    }

    /// Formats this deficiency mode into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 16)
        _ = self.write(to: &s)
        s
    }
}

/// Normalized sRGB color triple (`0.0..=1.0` per channel).
pub struct SRGBColor: Equatable, TextOutputStreamable, Sendable {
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

    private static fun writeFixed3(to out: inout some TextOutputStream, _ val: f32) -> bool {
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(FloatMath.sanitize(val, fallback: 0.0) as f64, decimals: 3, &buf)
        TextStreamFmt.writeText(to: &out, buf[0..n])
    }

    /// `TextOutputStreamable`: streams `"SRGBColor(r=<r>, g=<g>, b=<b>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"SRGBColor(r=")
            && SRGBColor.writeFixed3(to: &out, self.red)
            && TextStreamFmt.writeText(to: &out, b", g=")
            && SRGBColor.writeFixed3(to: &out, self.green)
            && TextStreamFmt.writeText(to: &out, b", b=")
            && SRGBColor.writeFixed3(to: &out, self.blue)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this sRGB color triple into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }
}

/// Combined WCAG 2.1 contrast ratio & APCA W3 signed lightness contrast report (`no_alloc`, `TextOutputStreamable`).
pub struct ContrastReport: Equatable, TextOutputStreamable, Sendable {
    /// Symmetric WCAG 2.1 contrast ratio in `[1.0, 21.0]`.
    pub let wcagRatio: f32
    /// Signed APCA W3 perceptual lightness contrast `Lc` (`+` dark-on-light, `-` light-on-dark).
    pub let apcaLc: f32
    /// Pass tier: `3 = AAA`, `2 = AA`, `1 = AALarge`, `0 = Fail`.
    pub let tier: u32

    /// Human-readable accessibility contrast tier (`AAA`, `AA`, `AALarge`, `Fail`).
    pub fun tierName() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        self.tier >= 3 ? b"AAA" : (self.tier == 2 ? b"AA" : (self.tier == 1 ? b"AALarge" : b"Fail"))
    }

    private static fun writeFixed2(to out: inout some TextOutputStream, _ val: f32) -> bool {
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(FloatMath.sanitize(val, fallback: 0.0) as f64, decimals: 2, &buf)
        TextStreamFmt.writeText(to: &out, buf[0..n])
    }

    /// `TextOutputStreamable`: streams `"ContrastReport(wcag=<w>, apcaLc=<lc>, tier=<t>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"ContrastReport(wcag=")
            && ContrastReport.writeFixed2(to: &out, self.wcagRatio)
            && TextStreamFmt.writeText(to: &out, b", apcaLc=")
            && ContrastReport.writeFixed2(to: &out, self.apcaLc)
            && TextStreamFmt.writeText(to: &out, b", tier=")
            && TextStreamFmt.writeText(to: &out, self.tierName())
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this contrast report into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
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

    private static fun wcagChannel(_ c: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let x: f32 = FloatMath.clamp(FloatMath.sanitize(c, fallback: 0.0), lower: 0.0, upper: 1.0)
        x <= 0.04045 ? (x / 12.92) : APCAContrast.powNonNeg((x + 0.055) / 1.055, 2.4)
    }

    /// Computes combined WCAG 2.1 ratio, signed APCA W3 `Lc`, and pass tier (`AAA`/`AA`/`AALarge`/`Fail`).
    pub static fun report(text: SRGBColor, background: SRGBColor) -> ContrastReport
    spec { effects no_alloc, no_recursion } {
        let lt: f32 = 0.2126 * APCAContrast.wcagChannel(text.red) + 0.7152 * APCAContrast.wcagChannel(text.green) + 0.0722 * APCAContrast.wcagChannel(text.blue)
        let lb: f32 = 0.2126 * APCAContrast.wcagChannel(background.red) + 0.7152 * APCAContrast.wcagChannel(background.green) + 0.0722 * APCAContrast.wcagChannel(background.blue)
        let hi: f32 = lt >= lb ? lt : lb
        let lo: f32 = lt >= lb ? lb : lt
        let wcag: f32 = (hi + 0.05) / (lo + 0.05)
        let lc: f32 = APCAContrast.contrast(text: text, background: background)
        let absLc: f32 = lc < 0.0 ? (0.0 - lc) : lc
        let tier: u32 = (wcag >= 7.0 && absLc >= 75.0) ? 3 : ((wcag >= 4.5 && absLc >= 60.0) ? 2 : ((wcag >= 3.0 && absLc >= 45.0) ? 1 : 0))
        ContrastReport(wcagRatio: wcag, apcaLc: lc, tier: tier)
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
