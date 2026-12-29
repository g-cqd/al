/// Optical Glass & Backdrop Blur Equations (`al.std.graphics.render.glass_style`) —
/// primary type `ClearGlassStyle` plus support type `BlurRecipe`.
///
/// ```al
/// let clear: ClearGlassStyle = .clear
/// clear.rimPull(depth: 0.0) == clear.rimDepth && clear.rimPull(depth: clear.rimHeight) == 0.0
/// ```
proven mod al.std.graphics.render.glass_style

use al.std.core.protocols
use al.std.math.float_math
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Backdrop blur & color-filter recipe with adaptive capture scaling.
pub struct BlurRecipe: TextOutputStreamable, Sendable {
    /// Gaussian blur radius in logical points (`0..100`).
    pub let radius: f32
    /// Backdrop color saturation multiplier (`1.0` = neutral).
    pub let saturation: f32
    /// Backdrop brightness offset (`-1.0..+1.0`).
    pub let brightness: f32
    /// Adaptive backdrop downscale factor (`0.125..1.0`).
    pub let captureScale: f32

    /// Adaptive capture scale (`radius <= 8 -> 1.0`, else `clamp(4 / radius, 0.125, 1.0)`).
    pub static fun adaptiveCaptureScale(radius: f32) -> f32 {
        let r: f32 = FloatMath.sanitize(radius, fallback: 0.0)
        if r <= 8.0 {
            return 1.0
        }
        FloatMath.clamp(4.0 / r, lower: 0.125, upper: 1.0)
    }

    /// Creates a uniform blur recipe with adaptive capture scaling.
    pub static fun uniform(radius: f32, saturation: f32 = 1.0, brightness: f32 = 0.0) -> BlurRecipe {
        let r: f32 = FloatMath.clamp(FloatMath.sanitize(radius, fallback: 0.0), lower: 0.0, upper: 100.0)
        BlurRecipe(
            radius: r,
            saturation: FloatMath.clamp(FloatMath.sanitize(saturation, fallback: 1.0), lower: 0.0, upper: 3.0),
            brightness: FloatMath.clamp(FloatMath.sanitize(brightness, fallback: 0.0), lower: -1.0, upper: 1.0),
            captureScale: BlurRecipe.adaptiveCaptureScale(radius: r)
        )
    }

    /// Streams a sanitized `f32` with 2 decimal places into `out` (`0` allocs).
    pub static fun writeFixed2(to out: inout some TextOutputStream, _ val: f32) -> bool {
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(FloatMath.sanitize(val, fallback: 0.0) as f64, decimals: 2, &buf)
        TextStreamFmt.writeText(to: &out, buf[0..n])
    }

    /// `TextOutputStreamable`: streams `"BlurRecipe(radius=<r>, sat=<s>, scale=<c>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"BlurRecipe(radius=")
            && BlurRecipe.writeFixed2(to: &out, self.radius)
            && TextStreamFmt.writeText(to: &out, b", sat=")
            && BlurRecipe.writeFixed2(to: &out, self.saturation)
            && TextStreamFmt.writeText(to: &out, b", scale=")
            && BlurRecipe.writeFixed2(to: &out, self.captureScale)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this blur recipe into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Optical Clear Glass model: circular-arc rim refraction pull, directional specular rim light,
/// neutral veil with luma falloff, and outer anti-aliased ring.
pub struct ClearGlassStyle: TextOutputStreamable, Sendable {
    /// Interior backdrop blur radius in logical points.
    pub let blurRadius: f32
    /// Maximum inward circular-arc refraction pull at the glass rim.
    pub let rimDepth: f32
    /// Rim bevel band thickness in logical points.
    pub let rimHeight: f32
    /// Neutral interior veil lift strength.
    pub let lift: f32
    /// Luma-dependent falloff exponent for the interior veil lift.
    pub let liftFalloff: f32
    /// Sharp specular edge highlight intensity.
    pub let rimEdgeStrength: f32
    /// Exponential falloff distance of the sharp edge highlight.
    pub let rimEdgeFalloff: f32
    /// Broad soft specular rim tail intensity.
    pub let rimTailStrength: f32
    /// Exponential falloff distance of the broad rim tail.
    pub let rimTailFalloff: f32
    /// Specular rim boost factor proportional to backdrop luminance.
    pub let rimBackdropGain: f32
    /// Outer anti-aliased hairline outline opacity strength.
    pub let outlineStrength: f32
    /// Outer anti-aliased outline stroke reach in logical points.
    pub let outlineReach: f32

    /// Native Clear Glass preset (`static var` enabling `let g: ClearGlassStyle = .clear`).
    pub static var clear: ClearGlassStyle { ClearGlassStyle.nativeClear() }

    /// Frosted Liquid Glass preset (`static var` enabling `let g: ClearGlassStyle = .frosted`).
    pub static var frosted: ClearGlassStyle { ClearGlassStyle.liquidRegular() }

    /// Native Clear Glass optical preset (measured on macOS 26–27 Liquid Glass clear).
    pub static fun nativeClear() -> ClearGlassStyle {
        ClearGlassStyle(
            blurRadius: 2.0, rimDepth: 42.0, rimHeight: 18.0,
            lift: 0.1255, liftFalloff: 0.83,
            rimEdgeStrength: 0.365, rimEdgeFalloff: 0.85,
            rimTailStrength: 0.142, rimTailFalloff: 2.6, rimBackdropGain: 1.43,
            outlineStrength: 0.3785, outlineReach: 1.1
        )
    }

    /// Frosted Liquid Glass preset with stronger interior diffusion and luminous specular rim.
    pub static fun liquidRegular() -> ClearGlassStyle {
        ClearGlassStyle(
            blurRadius: 10.0, rimDepth: 28.0, rimHeight: 16.0,
            lift: 0.19, liftFalloff: 0.65,
            rimEdgeStrength: 0.42, rimEdgeFalloff: 1.1,
            rimTailStrength: 0.18, rimTailFalloff: 3.4, rimBackdropGain: 1.20,
            outlineStrength: 0.32, outlineReach: 1.2
        )
    }

    /// Exact circular-arc inward backdrop refraction pull at `depth` points inside the edge:
    /// `rimDepth * (1 - sqrt(t * (2 - t)))` where `t = clamp(depth / rimHeight, 0, 1)`.
    pub fun rimPull(depth: f32) -> f32 {
        if self.rimDepth <= 0.0 || self.rimHeight <= 0.001 || depth >= self.rimHeight {
            return 0.0
        }
        let t: f32 = FloatMath.clamp(depth / self.rimHeight, lower: 0.0, upper: 1.0)
        self.rimDepth * (1.0 - FloatMath.sqrt(t * (2.0 - t)))
    }

    private static fun expDecay(_ x: f32) -> f32 {
        let a: f32 = FloatMath.clamp(FloatMath.sanitize(x, fallback: 0.0), lower: 0.0, upper: 14.0)
        let s: f32 = 1.0 + a * 0.125
        let s2: f32 = s * s
        let s4: f32 = s2 * s2
        1.0 / (s4 * s4)
    }

    /// Directional rim specular light at `depth` points inside the edge for outward `normalY` and `backdropLuma`.
    pub fun rimLight(depth: f32, normalY: f32, backdropLuma: f32) -> f32 {
        if self.rimEdgeStrength <= 0.0 && self.rimTailStrength <= 0.0 {
            return 0.0
        }
        let ny: f32 = FloatMath.clamp(FloatMath.abs(normalY), lower: 0.0, upper: 1.0)
        let ny2: f32 = ny * ny
        let edgeDir: f32 = 0.25 + 0.75 * ny * FloatMath.sqrt(ny)
        let tailDir: f32 = ny2 * ny2 * ny2
        let edgePart: f32 = self.rimEdgeStrength * ClearGlassStyle.expDecay(depth / FloatMath.max(self.rimEdgeFalloff, 0.01)) * edgeDir
        let tailPart: f32 = self.rimTailStrength * ClearGlassStyle.expDecay(depth / FloatMath.max(self.rimTailFalloff, 0.01)) * tailDir
        (edgePart + tailPart) * (1.0 + self.rimBackdropGain * FloatMath.clamp(backdropLuma, lower: 0.0, upper: 1.0))
    }

    /// `TextOutputStreamable`: streams `"ClearGlassStyle(blur=<b>, rimDepth=<d>, rimHeight=<h>, lift=<l>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"ClearGlassStyle(blur=")
            && BlurRecipe.writeFixed2(to: &out, self.blurRadius)
            && TextStreamFmt.writeText(to: &out, b", rimDepth=")
            && BlurRecipe.writeFixed2(to: &out, self.rimDepth)
            && TextStreamFmt.writeText(to: &out, b", rimHeight=")
            && BlurRecipe.writeFixed2(to: &out, self.rimHeight)
            && TextStreamFmt.writeText(to: &out, b", lift=")
            && BlurRecipe.writeFixed2(to: &out, self.lift)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this glass optical style into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 80)
        _ = self.write(to: &s)
        s
    }
}

suite "ClearGlassStyle Optical Refraction & Specular Rim" {
    test "presets expose monotonic rimPull and positive rimLight decaying with edge depth" {
        let clear: ClearGlassStyle = .clear
        let frosted: ClearGlassStyle = .frosted
        expect(clear.blurRadius < frosted.blurRadius)
        expect(clear.rimPull(depth: 0.0) == clear.rimDepth)
        expect(clear.rimPull(depth: clear.rimHeight) == 0.0)
        expect(clear.rimPull(depth: 2.0) > clear.rimPull(depth: 10.0))
        let lEdge: f32 = clear.rimLight(depth: 0.5, normalY: 1.0, backdropLuma: 0.5)
        let lDeep: f32 = clear.rimLight(depth: 8.0, normalY: 1.0, backdropLuma: 0.5)
        expect(lEdge > lDeep && lDeep > 0.0)
    }
}
