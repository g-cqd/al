/// Analytic signed distance coverage & integer source-over color blending (`al.std.graphics.sdf.signed_distance`) —
/// primary type `SignedDistance`.
///
/// ```al
/// SignedDistance.roundedBox(0.0, 0.0, 20.0, 10.0, 4.0) < 0.0 && SignedDistance.roundedBox(30.0, 0.0, 20.0, 10.0, 4.0) > 0.0
/// ```
proven mod al.std.graphics.sdf.signed_distance

use al.std.core.protocols
use al.std.graphics.sdf.sdf
use al.std.math.float_math
use al.std.math.geometry
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Evaluated signed-distance and anti-aliased coverage sample (`no_alloc`, `TextOutputStreamable`, `Sendable`).
pub struct SignedDistanceSample: Equatable, TextOutputStreamable, Sendable {
    /// Signed distance in logical points (`< 0` inside, `0` boundary, `> 0` outside).
    pub let distance: f32
    /// Anti-aliased coverage in `[0.0, 1.0]`.
    pub let coverage: f32
    /// `true` iff `distance <= 0.0`.
    pub let inside: bool

    private static fun writeFixed2(to out: inout some TextOutputStream, _ val: f32) -> bool {
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(FloatMath.sanitize(val, fallback: 0.0) as f64, decimals: 2, &buf)
        TextStreamFmt.writeText(to: &out, buf[0..n])
    }

    /// `TextOutputStreamable`: streams `"SignedDistanceSample(distance=<d>, coverage=<c>, inside=<true|false>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"SignedDistanceSample(distance=")
            && SignedDistanceSample.writeFixed2(to: &out, self.distance)
            && TextStreamFmt.writeText(to: &out, b", coverage=")
            && SignedDistanceSample.writeFixed2(to: &out, self.coverage)
            && TextStreamFmt.writeText(to: &out, self.inside ? b", inside=true)" : b", inside=false)")
    }

    /// Formats this signed-distance sample into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Analytic signed distance fields and integer source-over blending matching `UIShader`.
pub struct SignedDistance: Sendable {
    /// Evaluates circular L2 rounded-box signed distance.
    pub static fun roundedBox(_ px: f32, _ py: f32, _ halfWidth: f32, _ halfHeight: f32, _ radius: f32) -> f32 {
        CornerSDF.circular(px, py, halfWidth, halfHeight, radius)
    }

    /// Evaluates Apple exact continuous corner signed distance (`CALayerCornerCurveContinuous`).
    pub static fun squircle(_ px: f32, _ py: f32, _ halfWidth: f32, _ halfHeight: f32, _ radius: f32) -> f32 {
        CornerSDF.appleContinuous(px, py, halfWidth, halfHeight, radius)
    }

    /// Evaluates generalized Lp superellipse signed distance with custom `exponent`.
    pub static fun superellipse(_ px: f32, _ py: f32, _ halfWidth: f32, _ halfHeight: f32, _ radius: f32, exponent: f32 = 4.0) -> f32 {
        CornerSDF.superellipse(px, py, halfWidth, halfHeight, radius, exponent: exponent)
    }

    /// Cubic Hermite smoothstep interpolation across `[edge0, edge1]`.
    /// Guards degenerate `edge1 <= edge0` so zero division / `NaN` can never occur (`AL-BUG-34`).
    pub static fun smoothstep(_ edge0: f32, _ edge1: f32, _ x: f32) -> f32 {
        if edge1 <= edge0 {
            return x < edge0 ? 0.0 : 1.0
        }
        let t: f32 = FloatMath.clamp((x - edge0) / (edge1 - edge0), lower: 0.0, upper: 1.0)
        t * t * (3.0 - 2.0 * t)
    }

    /// Converts signed `distance` into `[0.0, 1.0]` anti-aliased coverage for draw `op` (fill, border, or shadow).
    pub static fun coverage(_ op: u32, _ distance: f32, _ parameter: f32) -> f32 {
        if op == 4 {
            let blur: f32 = FloatMath.max(parameter, 0.5)
            return 1.0 - SignedDistance.smoothstep(0.0 - blur, blur, distance)
        }
        let fill: f32 = FloatMath.clamp(0.5 - distance, lower: 0.0, upper: 1.0)
        op == 3 ? fill * FloatMath.clamp(0.5 + distance + parameter, lower: 0.0, upper: 1.0) : fill
    }

    /// Linearly interpolates two packed `RGBA8888` colors by `fraction`.
    pub static fun mixColor(_ first: u32, _ second: u32, _ fraction: f32) -> u32 {
        var out: u32 = 0
        for channelIndex in 0..4 {
            let shift: u32 = 24 - (channelIndex as u32) * 8
            let c0 = Color8.channel(first, shift: shift) as f32
            let c1 = Color8.channel(second, shift: shift) as f32
            out = out | (((FloatMath.roundToInt32(c0 + (c1 - c0) * fraction) as u32) & 255) << shift)
        }
        out
    }

    /// Source-over blends `color` modulated by `coverage` onto `destination`.
    pub static fun blend(_ color: u32, _ coverage: f32, _ destination: u32) -> u32 {
        let rawAlpha: i32 = FloatMath.roundToInt32(coverage * (Color8.channel(color, shift: 0) as f32))
        let alpha: u32 = rawAlpha < 0 ? 0 : (rawAlpha > 255 ? 255 : rawAlpha as u32)
        if alpha == 0 {
            return destination
        }
        Color8.pack(
            red: Color8.blend(source: Color8.channel(color, shift: 24), destination: Color8.channel(destination, shift: 24), alpha: alpha),
            green: Color8.blend(source: Color8.channel(color, shift: 16), destination: Color8.channel(destination, shift: 16), alpha: alpha),
            blue: Color8.blend(source: Color8.channel(color, shift: 8), destination: Color8.channel(destination, shift: 8), alpha: alpha),
            alpha: Color8.blend(source: 255, destination: Color8.channel(destination, shift: 0), alpha: alpha)
        )
    }

    /// Evaluates a `SignedDistanceSample` (distance, fill coverage, inside flag) for a circular rounded box.
    pub static fun sampleRoundedBox(_ px: f32, _ py: f32, _ halfWidth: f32, _ halfHeight: f32, _ radius: f32) -> SignedDistanceSample {
        let d: f32 = SignedDistance.roundedBox(px, py, halfWidth, halfHeight, radius)
        SignedDistanceSample(distance: d, coverage: SignedDistance.coverage(0, d, 0.0), inside: d <= 0.0)
    }

    /// Evaluates a `SignedDistanceSample` (distance, fill coverage, inside flag) for an Apple continuous squircle.
    pub static fun sampleSquircle(_ px: f32, _ py: f32, _ halfWidth: f32, _ halfHeight: f32, _ radius: f32) -> SignedDistanceSample {
        let d: f32 = SignedDistance.squircle(px, py, halfWidth, halfHeight, radius)
        SignedDistanceSample(distance: d, coverage: SignedDistance.coverage(0, d, 0.0), inside: d <= 0.0)
    }
}

suite "SignedDistance Analytic SDF, Smoothstep & Source-Over Blending" {
    test "smoothstep guards degenerate edges, roundedBox/squircle sign agrees, and blend/mixColor hold" {
        expect(SignedDistance.smoothstep(0.0, 1.0, 0.5) == 0.5)
        expect(SignedDistance.smoothstep(2.0, 2.0, 1.0) == 0.0)
        expect(SignedDistance.smoothstep(2.0, 2.0, 3.0) == 1.0)
        expect(SignedDistance.roundedBox(0.0, 0.0, 20.0, 10.0, 4.0) < 0.0)
        expect(SignedDistance.roundedBox(30.0, 0.0, 20.0, 10.0, 4.0) > 0.0)
        expect(SignedDistance.squircle(0.0, 0.0, 20.0, 10.0, 4.0) < 0.0)
        expect(SignedDistance.coverage(0, -1.0, 0.0) == 1.0)
        expect(SignedDistance.coverage(0, 1.0, 0.0) == 0.0)
        expect(SignedDistance.mixColor(0x0000_00FF, 0xFFFF_FFFF, 0.0) == 0x0000_00FF)
        expect(SignedDistance.blend(0xFF00_00FF, 1.0, 0x00FF_00FF) == 0xFF00_00FF)
        expect(SignedDistance.blend(0xFF00_00FF, 0.0, 0x00FF_00FF) == 0x00FF_00FF)
    }
}
