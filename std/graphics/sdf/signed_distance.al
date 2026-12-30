/// Analytic signed distance coverage & integer source-over color blending (`al.std.graphics.sdf.signed_distance`) —
/// primary type `SignedDistance`.
///
/// ```al
/// SignedDistance.roundedBox(0.0, 0.0, 20.0, 10.0, 4.0) < 0.0 && SignedDistance.roundedBox(30.0, 0.0, 20.0, 10.0, 4.0) > 0.0
/// ```
proven mod al.std.graphics.sdf.signed_distance

use al.std.core.protocols
use al.std.graphics.sdf.sdf
use al.std.intrinsics.simd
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

    // MARK: - Single-Proxy Multi-ISA 4-Wide Batch SDF & Coverage (`NEON | AVX2 | WASM SIMD | Scalar`)

    private static fun roundedBoxBatchScalar(
        _ xs: Span<f32>, _ ys: Span<f32>, halfWidth: f32, halfHeight: f32, radius: f32, out: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires xs.count <= ys.count && xs.count <= out.count && xs.count <= 1_048_576
    } {
        var i: usize = 0
        while i < xs.count limit 1_048_576 {
            out[i] = SignedDistance.roundedBox(xs[i], ys[i], halfWidth, halfHeight, radius)
            i +%= 1
        }
    }

    private static fun roundedBoxBatchSimd4(
        _ xs: Span<f32>, _ ys: Span<f32>, halfWidth: f32, halfHeight: f32, radius: f32, out: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires xs.count <= ys.count && xs.count <= out.count && xs.count <= 1_048_576
    } {
        let r: f32 = FloatMath.clamp(radius, lower: 0.0, upper: FloatMath.min(halfWidth, halfHeight))
        let vZero = Simd4<f32>.splat(0.0)
        let vBx = Simd4<f32>.splat(halfWidth - r)
        let vBy = Simd4<f32>.splat(halfHeight - r)
        let vR = Simd4<f32>.splat(r)
        var i: usize = 0
        while i +% 4 <= xs.count limit 262_144 {
            let vx: Simd4<f32> = Simd4<f32>.load(xs, at: i)
            let vy: Simd4<f32> = Simd4<f32>.load(ys, at: i)
            let ax: Simd4<f32> = vx.max(vZero.sub(vx))
            let ay: Simd4<f32> = vy.max(vZero.sub(vy))
            let qx: Simd4<f32> = ax.sub(vBx)
            let qy: Simd4<f32> = ay.sub(vBy)
            let mx: Simd4<f32> = qx.max(vZero)
            let my: Simd4<f32> = qy.max(vZero)
            let outside: Simd4<f32> = mx.fma(mx, my.mul(my)).sqrt()
            let inside: Simd4<f32> = qx.max(qy).min(vZero)
            outside.add(inside).sub(vR).store(&out, at: i)
            i +%= 4
        }
        while i < xs.count limit 4 {
            out[i] = SignedDistance.roundedBox(xs[i], ys[i], halfWidth, halfHeight, radius)
            i +%= 1
        }
    }

    /// Evaluates circular rounded-box signed distance for a batch of `(xs[i], ys[i])` points (`NEON` 4-wide `Simd4<f32>`).
    pub @target(neon) static fun roundedBoxBatch(
        _ xs: Span<f32>, _ ys: Span<f32>, halfWidth: f32, halfHeight: f32, radius: f32, out: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion; requires xs.count <= ys.count && xs.count <= out.count && xs.count <= 1_048_576 } {
        SignedDistance.roundedBoxBatchSimd4(xs, ys, halfWidth: halfWidth, halfHeight: halfHeight, radius: radius, &out)
    }

    /// Evaluates circular rounded-box signed distance for a batch of points (`AVX2`).
    pub @target(avx2) static fun roundedBoxBatch(
        _ xs: Span<f32>, _ ys: Span<f32>, halfWidth: f32, halfHeight: f32, radius: f32, out: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion; requires xs.count <= ys.count && xs.count <= out.count && xs.count <= 1_048_576 } {
        SignedDistance.roundedBoxBatchSimd4(xs, ys, halfWidth: halfWidth, halfHeight: halfHeight, radius: radius, &out)
    }

    /// Evaluates circular rounded-box signed distance for a batch of points (`WASM SIMD`).
    pub @target(wasm_simd) static fun roundedBoxBatch(
        _ xs: Span<f32>, _ ys: Span<f32>, halfWidth: f32, halfHeight: f32, radius: f32, out: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion; requires xs.count <= ys.count && xs.count <= out.count && xs.count <= 1_048_576 } {
        SignedDistance.roundedBoxBatchSimd4(xs, ys, halfWidth: halfWidth, halfHeight: halfHeight, radius: radius, &out)
    }

    /// Portable scalar fallback for `roundedBoxBatch`.
    pub @target(scalar) static fun roundedBoxBatch(
        _ xs: Span<f32>, _ ys: Span<f32>, halfWidth: f32, halfHeight: f32, radius: f32, out: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion; requires xs.count <= ys.count && xs.count <= out.count && xs.count <= 1_048_576 } {
        SignedDistance.roundedBoxBatchScalar(xs, ys, halfWidth: halfWidth, halfHeight: halfHeight, radius: radius, &out)
    }

    private static fun fillCoverageBatchScalar(_ distances: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires distances.count <= out.count && distances.count <= 1_048_576 } {
        var i: usize = 0
        while i < distances.count limit 1_048_576 {
            out[i] = FloatMath.clamp(0.5 - distances[i], lower: 0.0, upper: 1.0)
            i +%= 1
        }
    }

    private static fun fillCoverageBatchSimd4(_ distances: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires distances.count <= out.count && distances.count <= 1_048_576 } {
        let vHalf = Simd4<f32>.splat(0.5)
        let vZero = Simd4<f32>.splat(0.0)
        let vOne = Simd4<f32>.splat(1.0)
        var i: usize = 0
        while i +% 4 <= distances.count limit 262_144 {
            vHalf.sub(Simd4<f32>.load(distances, at: i)).max(vZero).min(vOne).store(&out, at: i)
            i +%= 4
        }
        while i < distances.count limit 4 {
            out[i] = FloatMath.clamp(0.5 - distances[i], lower: 0.0, upper: 1.0)
            i +%= 1
        }
    }

    /// Converts signed distances into clamped `[0.0, 1.0]` anti-aliased fill coverage (`NEON` 4-wide).
    pub @target(neon) static fun fillCoverageBatch(_ distances: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires distances.count <= out.count && distances.count <= 1_048_576 } {
        SignedDistance.fillCoverageBatchSimd4(distances, &out)
    }

    /// Converts signed distances into clamped `[0.0, 1.0]` anti-aliased fill coverage (`AVX2`).
    pub @target(avx2) static fun fillCoverageBatch(_ distances: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires distances.count <= out.count && distances.count <= 1_048_576 } {
        SignedDistance.fillCoverageBatchSimd4(distances, &out)
    }

    /// Converts signed distances into clamped `[0.0, 1.0]` anti-aliased fill coverage (`WASM SIMD`).
    pub @target(wasm_simd) static fun fillCoverageBatch(_ distances: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires distances.count <= out.count && distances.count <= 1_048_576 } {
        SignedDistance.fillCoverageBatchSimd4(distances, &out)
    }

    /// Portable scalar fallback for `fillCoverageBatch`.
    pub @target(scalar) static fun fillCoverageBatch(_ distances: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires distances.count <= out.count && distances.count <= 1_048_576 } {
        SignedDistance.fillCoverageBatchScalar(distances, &out)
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

    test "roundedBoxBatch & fillCoverageBatch match scalar oracle across empty, 1, odd tails (3, 5, 17) & corners" {
        let sizes: Span<usize> = [0, 1, 3, 4, 5, 17]
        for si in 0..sizes.count {
            let n: usize = sizes[si]
            var xs = Span<f32>(stack: 17)
            var ys = Span<f32>(stack: 17)
            var dSimd = Span<f32>(stack: 17)
            var dRef = Span<f32>(stack: 17)
            var cSimd = Span<f32>(stack: 17)
            var cRef = Span<f32>(stack: 17)
            for i in 0..n {
                xs[i] = ((i as i32) - 8) as f32 * 3.75
                ys[i] = ((i as i32) - 5) as f32 * 2.5
            }
            let sX: Span<f32> = xs[0..n]
            let sY: Span<f32> = ys[0..n]
            var oDS: Span<f32> = dSimd[0..n]
            var oDR: Span<f32> = dRef[0..n]
            var oCS: Span<f32> = cSimd[0..n]
            var oCR: Span<f32> = cRef[0..n]
            SignedDistance.roundedBoxBatch(sX, sY, halfWidth: 20.0, halfHeight: 12.0, radius: 4.5, &oDS)
            SignedDistance.roundedBoxBatchScalar(sX, sY, halfWidth: 20.0, halfHeight: 12.0, radius: 4.5, &oDR)
            SignedDistance.fillCoverageBatch(oDS, &oCS)
            SignedDistance.fillCoverageBatchScalar(oDR, &oCR)
            for i in 0..n {
                expect(FloatMath.abs(oDS[i] - oDR[i]) < 0.000_01)
                expect(FloatMath.abs(oCS[i] - oCR[i]) < 0.000_01)
            }
        }
    }
}
