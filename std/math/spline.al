/// Fritsch–Carlson / PCHIP Monotone Cubic Hermite Spline (`al.std.math.spline`).
///
/// Shape-preserving, zero-allocation (`no_alloc`, `no_recursion`) piecewise cubic Hermite
/// interpolation with Fritsch–Butland weighted harmonic interior tangents, monotonic
/// 3-point endpoint slopes, and explicit Fritsch–Carlson radius-3 clamping
/// (`alpha^2 + beta^2 <= 9`, preventing Runge overshoot on steep tone curves).
///
/// ```al
/// let xs: Span<f32> = [0.0, 0.25, 0.5, 0.75, 1.0]
/// let ys: Span<f32> = [0.0, 0.0, 0.5, 1.0, 1.0]
/// var m = Span<f32>(stack: 5)
/// PchipSpline.computeTangents(xs, ys, count: 5, &m)
/// let mid: f32 = PchipSpline.eval(xs, ys, m, count: 5, x: 0.5)
/// expect(FloatMath.abs(mid - 0.5) < 1e-5)
/// ```
proven mod al.std.math.spline

use al.std.math.float_math

/// Zero-allocation Fritsch–Carlson / PCHIP monotone cubic Hermite spline evaluator & LUT baker.
pub struct PchipSpline: Sendable {
    private static fun safeSecant(_ x0: f32, _ x1: f32, _ y0: f32, _ y1: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let dx: f32 = x1 - x0
        FloatMath.abs(dx) <= 1e-12 ? 0.0 : (y1 - y0) / dx
    }

    private static fun sameSignNonZero(_ a: f32, _ b: f32) -> bool
    spec { effects no_alloc, no_recursion } {
        (a > 0.0 && b > 0.0) || (a < 0.0 && b < 0.0)
    }

    private static fun endpointSlope(h0: f32, h1: f32, d0: f32, d1: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let denom: f32 = h0 + h1
        if FloatMath.abs(denom) <= 1e-12 || FloatMath.abs(d0) <= 1e-12 { return 0.0 }
        var d: f32 = ((2.0 * h0 + h1) * d0 - h0 * d1) / denom
        if !PchipSpline.sameSignNonZero(d, d0) { return 0.0 }
        if !PchipSpline.sameSignNonZero(d0, d1) && FloatMath.abs(d) > 3.0 * FloatMath.abs(d0) {
            d = 3.0 * d0
        }
        d
    }

    private static fun harmonicTangent(h0: f32, h1: f32, d0: f32, d1: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !PchipSpline.sameSignNonZero(d0, d1) { return 0.0 }
        let w1: f32 = 2.0 * h1 + h0
        let w2: f32 = h1 + 2.0 * h0
        let inv: f32 = (w1 / d0) + (w2 / d1)
        FloatMath.abs(inv) <= 1e-12 ? 0.0 : (w1 + w2) / inv
    }

    /// Fritsch–Carlson radius-3 clamping pass (`alpha^2 + beta^2 <= 9`) guaranteeing zero overshoot on every segment.
    private static fun clampRadius3(_ xs: Span<f32>, _ ys: Span<f32>, count: usize, outM: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires count >= 2 && count <= xs.count && count <= ys.count && count <= outM.count
    } {
        let segs: usize = count -% 1
        for i in 0..segs {
            let d: f32 = PchipSpline.safeSecant(xs[i], xs[i +% 1], ys[i], ys[i +% 1])
            if FloatMath.abs(d) <= 1e-12 {
                outM[i] = 0.0
                outM[i +% 1] = 0.0
                continue
            }
            var a: f32 = outM[i] / d
            var b: f32 = outM[i +% 1] / d
            if a < 0.0 {
                a = 0.0
                outM[i] = 0.0
            }
            if b < 0.0 {
                b = 0.0
                outM[i +% 1] = 0.0
            }
            let r2: f32 = a * a + b * b
            if r2 > 9.0 {
                let tau: f32 = 3.0 / FloatMath.sqrt(r2)
                outM[i] = tau * a * d
                outM[i +% 1] = tau * b * d
            }
        }
    }

    /// Computes Fritsch–Carlson / PCHIP monotone tangents into `outM[0..count]` for strictly increasing `xs`.
    pub static fun computeTangents(_ xs: Span<f32>, _ ys: Span<f32>, count: usize, outM: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires count <= xs.count && count <= ys.count && count <= outM.count
    } {
        if count == 0 { return }
        if count == 1 {
            outM[0] = 0.0
            return
        }
        if count == 2 {
            let d: f32 = PchipSpline.safeSecant(xs[0], xs[1], ys[0], ys[1])
            outM[0] = d
            outM[1] = d
            return
        }
        let last: usize = count -% 1
        outM[0] = PchipSpline.endpointSlope(
            h0: xs[1] - xs[0],
            h1: xs[2] - xs[1],
            d0: PchipSpline.safeSecant(xs[0], xs[1], ys[0], ys[1]),
            d1: PchipSpline.safeSecant(xs[1], xs[2], ys[1], ys[2])
        )
        for i in 1..last {
            outM[i] = PchipSpline.harmonicTangent(
                h0: xs[i] - xs[i -% 1],
                h1: xs[i +% 1] - xs[i],
                d0: PchipSpline.safeSecant(xs[i -% 1], xs[i], ys[i -% 1], ys[i]),
                d1: PchipSpline.safeSecant(xs[i], xs[i +% 1], ys[i], ys[i +% 1])
            )
        }
        outM[last] = PchipSpline.endpointSlope(
            h0: xs[last] - xs[last -% 1],
            h1: xs[last -% 1] - xs[last -% 2],
            d0: PchipSpline.safeSecant(xs[last -% 1], xs[last], ys[last -% 1], ys[last]),
            d1: PchipSpline.safeSecant(xs[last -% 2], xs[last -% 1], ys[last -% 2], ys[last -% 1])
        )
        PchipSpline.clampRadius3(xs, ys, count: count, &outM)
    }

    /// Evaluates the cubic Hermite spline at `x` (binary search interval + `h00/h10/h01/h11`, clamped at endpoints).
    pub static fun eval(_ xs: Span<f32>, _ ys: Span<f32>, _ tangents: Span<f32>, count: usize, x: f32) -> f32
    spec {
        effects no_alloc, no_recursion
        requires count <= xs.count && count <= ys.count && count <= tangents.count
    } {
        if count == 0 { return 0.0 }
        let xf: f32 = FloatMath.sanitize(x, fallback: xs[0])
        if count == 1 || xf <= xs[0] { return ys[0] }
        let last: usize = count -% 1
        if xf >= xs[last] { return ys[last] }
        var lo: usize = 0
        var hi: usize = last
        while lo +% 1 < hi limit 64 {
            let mid: usize = lo +% ((hi -% lo) >> 1)
            if xs[mid] <= xf { lo = mid } else { hi = mid }
        }
        let h: f32 = xs[lo +% 1] - xs[lo]
        if FloatMath.abs(h) <= 1e-12 { return ys[lo] }
        let t: f32 = FloatMath.clamp((xf - xs[lo]) / h, lower: 0.0, upper: 1.0)
        let t2: f32 = t * t
        let t3: f32 = t2 * t
        let h00: f32 = 2.0 * t3 - 3.0 * t2 + 1.0
        let h10: f32 = t3 - 2.0 * t2 + t
        let h01: f32 = -2.0 * t3 + 3.0 * t2
        let h11: f32 = t3 - t2
        h00 * ys[lo] + h10 * h * tangents[lo] + h01 * ys[lo +% 1] + h11 * h * tangents[lo +% 1]
    }

    /// Zero-allocation tone-curve LUT baker (`outLut.count` entries sampled uniformly across `[xMin, xMax]`, up to 64 knots).
    pub static fun bakeLut(
        _ xs: Span<f32>,
        _ ys: Span<f32>,
        count: usize,
        outLut: inout Span<f32>,
        xMin: f32 = 0.0,
        xMax: f32 = 1.0
    )
    spec {
        effects no_alloc, no_recursion
        requires count <= 64 && count <= xs.count && count <= ys.count
    } {
        if outLut.count == 0 { return }
        var tangents = Span<f32>(stack: 64)
        PchipSpline.computeTangents(xs, ys, count: count, &tangents)
        if outLut.count == 1 {
            outLut[0] = PchipSpline.eval(xs, ys, tangents, count: count, x: xMin)
            return
        }
        let invDenom: f32 = 1.0 / ((outLut.count -% 1) as f32)
        let span: f32 = xMax - xMin
        for i in 0..outLut.count {
            let x: f32 = xMin + span * ((i as f32) * invDenom)
            outLut[i] = PchipSpline.eval(xs, ys, tangents, count: count, x: x)
        }
    }
}

suite "al.std.math.spline — Fritsch-Carlson / PCHIP Monotone Cubic Hermite" {
    test "strict monotonicity on steep step curve and 256-entry LUT bake" {
        let xs: Span<f32> = [0.0, 0.2, 0.4, 0.6, 0.8, 1.0]
        let ys: Span<f32> = [0.0, 0.0, 0.05, 0.95, 1.0, 1.0]
        var lut = Span<f32>(stack: 256)
        PchipSpline.bakeLut(xs, ys, count: 6, &lut)
        expect(FloatMath.abs(lut[0] - 0.0) < 1e-5 && FloatMath.abs(lut[255] - 1.0) < 1e-5)
        var prev: f32 = lut[0]
        for i in 1..256 {
            expect(lut[i] >= prev - 1e-6 && lut[i] >= -1e-6 && lut[i] <= 1.0 + 1e-6)
            prev = lut[i]
        }
    }
}
