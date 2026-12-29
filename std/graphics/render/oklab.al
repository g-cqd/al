/// Perceptual color spaces (`al.std.graphics.render.oklab`) ported from `AemiColor`:
/// IEC 61966-2-1 sRGB <-> linear RGB, Björn Ottosson's OKLab (2020), and polar OKLCH with
/// W3C CSS Color 4 binary-search sRGB chroma gamut mapping (zero allocations, 100% pure `safe`).
proven mod al.std.graphics.render.oklab

use al.std.core.protocols
use al.std.math.float_math
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Floating-point sRGB color (`[0.0, 1.0]` per channel) with optional opacity (`alpha`).
pub struct ColorRGB: TextOutputStreamable, Sendable {
    /// Red channel in `[0.0, 1.0]`.
    pub let r: f32
    /// Green channel in `[0.0, 1.0]`.
    pub let g: f32
    /// Blue channel in `[0.0, 1.0]`.
    pub let b: f32
    /// Opacity alpha in `[0.0, 1.0]` (`1.0` = opaque).
    pub let a: f32

    /// Constructs a NaN-safe clamped `ColorRGB`.
    pub static fun rgb(_ r: f32, _ g: f32, _ b: f32, a: f32 = 1.0) -> ColorRGB {
        ColorRGB(
            r: FloatMath.clamp(FloatMath.sanitize(r, fallback: 0.0), lower: 0.0, upper: 1.0),
            g: FloatMath.clamp(FloatMath.sanitize(g, fallback: 0.0), lower: 0.0, upper: 1.0),
            b: FloatMath.clamp(FloatMath.sanitize(b, fallback: 0.0), lower: 0.0, upper: 1.0),
            a: FloatMath.clamp(FloatMath.sanitize(a, fallback: 1.0), lower: 0.0, upper: 1.0)
        )
    }

    /// Unpacks a `0xRRGGBBAA` color token (as used by `UITheme` and `DisplayList`) into `ColorRGB`.
    pub static fun fromRGBA8(_ rgba: u32) -> ColorRGB {
        let inv: f32 = 1.0 / 255.0
        ColorRGB(
            r: (((rgba >> 24) & 0xFF) as f32) * inv,
            g: (((rgba >> 16) & 0xFF) as f32) * inv,
            b: (((rgba >> 8) & 0xFF) as f32) * inv,
            a: ((rgba & 0xFF) as f32) * inv
        )
    }

    /// Packs this `ColorRGB` back into a `0xRRGGBBAA` integer with round-to-nearest quantization.
    pub fun toRGBA8() -> u32 {
        let ri = FloatMath.clamp(self.r * 255.0 + 0.5, lower: 0.0, upper: 255.0) as u32
        let gi = FloatMath.clamp(self.g * 255.0 + 0.5, lower: 0.0, upper: 255.0) as u32
        let bi = FloatMath.clamp(self.b * 255.0 + 0.5, lower: 0.0, upper: 255.0) as u32
        let ai = FloatMath.clamp(self.a * 255.0 + 0.5, lower: 0.0, upper: 255.0) as u32
        (ri << 24) | (gi << 16) | (bi << 8) | ai
    }

    /// IEC 61966-2-1 sRGB transfer decode (`sRGB -> linear`).
    pub static fun sRGBToLinear(_ value: f32) -> f32 {
        let c: f32 = FloatMath.clamp(FloatMath.sanitize(value, fallback: 0.0), lower: 0.0, upper: 1.0)
        c <= 0.04045 ? (c / 12.92) : FloatMath.pow((c + 0.055) / 1.055, 2.4)
    }

    /// IEC 61966-2-1 sRGB transfer encode (`linear -> sRGB`, clamped to `[0.0, 1.0]`).
    pub static fun linearToSRGB(_ value: f32) -> f32 {
        let c: f32 = FloatMath.clamp(FloatMath.sanitize(value, fallback: 0.0), lower: 0.0, upper: 1.0)
        c <= 0.0031308 ? (12.92 * c) : (1.055 * FloatMath.pow(c, 1.0 / 2.4) - 0.055)
    }

    /// WCAG 2.1 relative luminance in `[0.0, 1.0]` computed in linear sRGB.
    pub fun relativeLuminance() -> f32 {
        0.2126 * ColorRGB.sRGBToLinear(self.r)
        + 0.7152 * ColorRGB.sRGBToLinear(self.g)
        + 0.0722 * ColorRGB.sRGBToLinear(self.b)
    }

    /// Physically correct linear-light alpha compositing (`self` over opaque `backdrop`), avoiding
    /// gamma-space darkening on translucent edges and shadows.
    pub fun overLinear(_ backdrop: ColorRGB) -> ColorRGB {
        let t: f32 = self.a
        let u: f32 = 1.0 - t
        let lr: f32 = ColorRGB.sRGBToLinear(self.r) * t + ColorRGB.sRGBToLinear(backdrop.r) * u
        let lg: f32 = ColorRGB.sRGBToLinear(self.g) * t + ColorRGB.sRGBToLinear(backdrop.g) * u
        let lb: f32 = ColorRGB.sRGBToLinear(self.b) * t + ColorRGB.sRGBToLinear(backdrop.b) * u
        ColorRGB.rgb(ColorRGB.linearToSRGB(lr), ColorRGB.linearToSRGB(lg), ColorRGB.linearToSRGB(lb), a: 1.0)
    }

    /// Streams a sanitized `f32` with 3 decimal places into `out` (`0` allocs).
    pub static fun writeFixed3(to out: inout some TextOutputStream, _ val: f32) -> bool {
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(FloatMath.sanitize(val, fallback: 0.0) as f64, decimals: 3, &buf)
        TextStreamFmt.writeText(to: &out, buf[0..n])
    }

    /// `TextOutputStreamable`: streams `"ColorRGB(r=<r>, g=<g>, b=<b>, a=<a>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"ColorRGB(r=")
            && ColorRGB.writeFixed3(to: &out, self.r)
            && TextStreamFmt.writeText(to: &out, b", g=")
            && ColorRGB.writeFixed3(to: &out, self.g)
            && TextStreamFmt.writeText(to: &out, b", b=")
            && ColorRGB.writeFixed3(to: &out, self.b)
            && TextStreamFmt.writeText(to: &out, b", a=")
            && ColorRGB.writeFixed3(to: &out, self.a)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this sRGB color into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Björn Ottosson's OKLab perceptual color space (2020) — exact forward and inverse matrices.
pub struct OKLab: TextOutputStreamable, Sendable {
    /// Perceptual lightness `L` in `[0.0, 1.0]`.
    pub let l: f32
    /// Green-red opponent axis `a`.
    pub let a: f32
    /// Blue-yellow opponent axis `b`.
    pub let b: f32

    private static fun cbrt(_ x: f32) -> f32 {
        let s: f32 = FloatMath.sanitize(x, fallback: 0.0)
        if FloatMath.abs(s) < 0.000_000_1 {
            return 0.0
        }
        let mag: f32 = FloatMath.pow(FloatMath.abs(s), 1.0 / 3.0)
        s < 0.0 ? (0.0 - mag) : mag
    }

    /// Converts an sRGB `ColorRGB` to perceptual `OKLab` (Ottosson 2020 exact forward matrix).
    ///
    /// ```al
    /// let orig: ColorRGB = ColorRGB.rgb(0.25, 0.55, 0.85)
    /// let back: ColorRGB = OKLab.fromRGB(orig).toRGB()
    /// FloatMath.abs(back.r - orig.r) < 0.001 && FloatMath.abs(back.b - orig.b) < 0.001
    /// ```
    pub static fun fromRGB(_ c: ColorRGB) -> OKLab {
        let lr: f32 = ColorRGB.sRGBToLinear(c.r)
        let lg: f32 = ColorRGB.sRGBToLinear(c.g)
        let lb: f32 = ColorRGB.sRGBToLinear(c.b)
        let lC: f32 = OKLab.cbrt(0.41222147 * lr + 0.53633254 * lg + 0.05144599 * lb)
        let mC: f32 = OKLab.cbrt(0.21190350 * lr + 0.68069955 * lg + 0.10739696 * lb)
        let sC: f32 = OKLab.cbrt(0.08830246 * lr + 0.28171884 * lg + 0.62997870 * lb)
        OKLab(
            l: 0.21045426 * lC + 0.79361779 * mC - 0.00407205 * sC,
            a: 1.97799850 * lC - 2.42859221 * mC + 0.45059371 * sC,
            b: 0.02590404 * lC + 0.78277177 * mC - 0.80867577 * sC
        )
    }

    /// Converts back to sRGB (clamped to `[0.0, 1.0]` per channel).
    pub fun toRGB(alpha: f32 = 1.0) -> ColorRGB {
        let lC: f32 = self.l + 0.39633778 * self.a + 0.21580376 * self.b
        let mC: f32 = self.l - 0.10556135 * self.a - 0.06385417 * self.b
        let sC: f32 = self.l - 0.08948418 * self.a - 1.29148555 * self.b
        let l3: f32 = lC * lC * lC
        let m3: f32 = mC * mC * mC
        let s3: f32 = sC * sC * sC
        let lr: f32 = 4.07674166 * l3 - 3.30771159 * m3 + 0.23096993 * s3
        let lg: f32 = -1.26843800 * l3 + 2.60975740 * m3 - 0.34131940 * s3
        let lb: f32 = -0.00419609 * l3 - 0.70341861 * m3 + 1.70761470 * s3
        ColorRGB.rgb(ColorRGB.linearToSRGB(lr), ColorRGB.linearToSRGB(lg), ColorRGB.linearToSRGB(lb), a: alpha)
    }

    /// Returns `true` when this `OKLab` coordinate lies inside the linear `[0, 1]^3` sRGB gamut.
    pub fun inSRGBGamut() -> bool {
        let lC: f32 = self.l + 0.39633778 * self.a + 0.21580376 * self.b
        let mC: f32 = self.l - 0.10556135 * self.a - 0.06385417 * self.b
        let sC: f32 = self.l - 0.08948418 * self.a - 1.29148555 * self.b
        let l3: f32 = lC * lC * lC
        let m3: f32 = mC * mC * mC
        let s3: f32 = sC * sC * sC
        let r: f32 = 4.07674166 * l3 - 3.30771159 * m3 + 0.23096993 * s3
        let g: f32 = -1.26843800 * l3 + 2.60975740 * m3 - 0.34131940 * s3
        let b: f32 = -0.00419609 * l3 - 0.70341861 * m3 + 1.70761470 * s3
        r >= -0.000_01 && r <= 1.000_01 && g >= -0.000_01 && g <= 1.000_01 && b >= -0.000_01 && b <= 1.000_01
    }

    /// Converts to polar `OKLCH` (`lightness`, `chroma >= 0`, `hueDegrees` in `[0, 360)`).
    pub fun toOKLCH() -> OKLCH {
        let ch: f32 = FloatMath.sqrt(self.a * self.a + self.b * self.b)
        let deg: f32 = FloatMath.atan2(self.b, self.a) * (180.0 / FloatMath.pi())
        OKLCH(l: self.l, c: ch, h: deg)
    }

    /// `TextOutputStreamable`: streams `"OKLab(L=<l>, a=<a>, b=<b>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"OKLab(L=")
            && ColorRGB.writeFixed3(to: &out, self.l)
            && TextStreamFmt.writeText(to: &out, b", a=")
            && ColorRGB.writeFixed3(to: &out, self.a)
            && TextStreamFmt.writeText(to: &out, b", b=")
            && ColorRGB.writeFixed3(to: &out, self.b)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this OKLab coordinate into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }
}

/// Polar form of Björn Ottosson's OKLab: perceptual lightness, chroma, and hue angle in degrees `[0, 360)`.
pub struct OKLCH: TextOutputStreamable, Sendable {
    /// Perceptual lightness `L` in `[0.0, 1.0]`.
    pub let l: f32
    /// Chroma `C >= 0.0`.
    pub let c: f32
    /// Hue angle in degrees wrapped to `[0.0, 360.0)`.
    pub let h: f32

    /// Constructs a sanitized `OKLCH` with non-negative chroma and hue wrapped to `[0, 360)`.
    pub init(l: f32, c: f32, h: f32) {
        let safeL: f32 = FloatMath.sanitize(l, fallback: 0.0)
        let safeC: f32 = FloatMath.max(FloatMath.sanitize(c, fallback: 0.0), 0.0)
        let safeH: f32 = FloatMath.sanitize(h, fallback: 0.0)
        let wrapped: f32 = safeH - FloatMath.floor(safeH / 360.0) * 360.0
        let normH: f32 = (wrapped >= 360.0 || wrapped < 0.0) ? (0.0 as f32) : wrapped
        OKLCH(l: safeL, c: safeC, h: normH)
    }

    /// Converts an sRGB `ColorRGB` into polar `OKLCH`.
    pub static fun fromRGB(_ color: ColorRGB) -> OKLCH { OKLab.fromRGB(color).toOKLCH() }

    /// Converts back to Cartesian `OKLab`.
    pub fun toOKLab() -> OKLab {
        let rad: f32 = self.h * (FloatMath.pi() / 180.0)
        OKLab(l: self.l, a: self.c * FloatMath.cos(rad), b: self.c * FloatMath.sin(rad))
    }

    /// Converts to sRGB using W3C CSS Color 4 16-step binary-search chroma reduction toward the sRGB
    /// gamut boundary, preserving perceptual lightness and hue without channel-clipping hue shifts.
    ///
    /// ```al
    /// let vivid: OKLCH = OKLCH(l: 0.7, c: 0.45, h: 145.0)
    /// let mapped: ColorRGB = vivid.gamutMappedRGB()
    /// let back: OKLCH = OKLCH.fromRGB(mapped)
    /// FloatMath.abs(back.l - 0.7) < 0.03 && FloatMath.abs(back.h - 145.0) < 3.0
    /// ```
    pub fun gamutMappedRGB(alpha: f32 = 1.0) -> ColorRGB {
        let direct: OKLab = self.toOKLab()
        if direct.inSRGBGamut() {
            return direct.toRGB(alpha: alpha)
        }
        var lo: f32 = 0.0
        var hi: f32 = self.c
        for _ in 0..16 {
            let mid: f32 = 0.5 * (lo + hi)
            let cand: OKLab = OKLCH(l: self.l, c: mid, h: self.h).toOKLab()
            if cand.inSRGBGamut() {
                lo = mid
            } else {
                hi = mid
            }
        }
        OKLCH(l: self.l, c: lo, h: self.h).toOKLab().toRGB(alpha: alpha)
    }

    /// `TextOutputStreamable`: streams `"OKLCH(L=<l>, C=<c>, H=<h>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"OKLCH(L=")
            && ColorRGB.writeFixed3(to: &out, self.l)
            && TextStreamFmt.writeText(to: &out, b", C=")
            && ColorRGB.writeFixed3(to: &out, self.c)
            && TextStreamFmt.writeText(to: &out, b", H=")
            && ColorRGB.writeFixed3(to: &out, self.h)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this OKLCH coordinate into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.write(to: &s)
        s
    }
}

suite "al.std.graphics.render.oklab AemiColor OKLab/OKLCH & linear compositing parity" {
    test "sRGB primaries round-trip through OKLab/OKLCH, vivid chroma gamut-maps, and overLinear works" {
        let s0 = ColorRGB.rgb(1.0, 0.0, 0.0)
        let s1 = ColorRGB.rgb(0.25, 0.55, 0.85)
        let r0: ColorRGB = OKLab.fromRGB(s0).toRGB()
        let r1: ColorRGB = OKLCH.fromRGB(s1).toOKLab().toRGB()
        let vivid: ColorRGB = OKLCH(l: 0.7, c: 0.45, h: 145.0).gamutMappedRGB()
        let back = OKLCH.fromRGB(vivid)
        let halfW = ColorRGB.rgb(1.0, 1.0, 1.0, a: 0.5)
        let linMix: ColorRGB = halfW.overLinear(ColorRGB.rgb(0.0, 0.0, 0.0))
        expect(FloatMath.abs(r0.r - 1.0) < 0.002)
        expect(FloatMath.abs(r0.g) < 0.002)
        expect(FloatMath.abs(r1.r - 0.25) < 0.002)
        expect(FloatMath.abs(r1.b - 0.85) < 0.002)
        expect(FloatMath.abs(back.l - 0.7) < 0.03)
        expect(FloatMath.abs(back.h - 145.0) < 3.0)
        expect(linMix.r > 0.72)
        expect(linMix.r < 0.75)
    }
}
