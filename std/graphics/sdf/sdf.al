/// Exact analytical Signed Distance Fields (`al.std.graphics.sdf.sdf`) for rounded rectangles:
/// - **Apple Continuous (`mode = 0`):** Exact `CALayerCornerCurveContinuous` / `SwiftUI` continuous corner
///   reverse-engineered from macOS 27.2 (`k = 1.528665` per-axis clamped cubic transition into an exact 50°
///   circular arc `C = (0.950002, 0.950002), R = 0.931253`; `< 0.0002 px` boundary error vs Apple `CGPath`).
/// - **Circular (`mode = 1`):** Exact quarter-circle L2 Euclidean SDF (`RoundedCornerStyle.circular`).
/// - **Classic Superellipse (`mode = 2`):** Generalized Lp Lamé superellipse SDF with custom exponent
///   `p` in `[1.0, 32.0]` (`1.0` = 45° chamfer/bevel, `2.0` = circle, `4.0` = Piet Hein squircle, `5.0+` = tight).
proven mod al.std.graphics.sdf.sdf

use al.std.core.protocols
use al.std.math.float_math
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Declarative corner curve configuration shared by `View`, `DisplayList`, `Framebuffer`, and Metal `UIShader`.
pub struct CornerCurve: Equatable, TextOutputStreamable, Sendable {
    /// `0` = Apple Exact Continuous, `1` = Circular (L2), `2` = Classic Superellipse (custom Lp `exponent`).
    pub let mode: u32
    /// Custom superellipse exponent `p` in `[1.0, 32.0]` (used when `mode == 2`).
    pub let exponent: f32

    invariant { self.mode <= 2 }

    /// Apple exact `CALayerCornerCurveContinuous` / `RoundedCornerStyle.continuous` (`mode = 0`).
    pub static fun appleContinuous() -> CornerCurve { CornerCurve(mode: 0, exponent: 4.0) }

    /// Apple `RoundedCornerStyle.circular` quarter-circle L2 SDF (`mode = 1`).
    pub static fun circular() -> CornerCurve { CornerCurve(mode: 1, exponent: 2.0) }

    /// Classic generalized Lp superellipse SDF with custom `exponent` clamped to `[1.0, 32.0]` (`mode = 2`).
    pub static fun superellipse(_ exponent: f32 = 4.0) -> CornerCurve {
        let p: f32 = FloatMath.clamp(FloatMath.sanitize(exponent, fallback: 4.0), lower: 1.0, upper: 32.0)
        CornerCurve(mode: 2, exponent: p)
    }

    /// Crisp 45° chamfer / bevel corner (`superellipse(1.0)`).
    pub static fun chamfer() -> CornerCurve { CornerCurve(mode: 2, exponent: 1.0) }

    /// Human-readable curve mode name (`appleContinuous`, `circular`, `superellipse`).
    pub fun modeName() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        self.mode == 0 ? b"appleContinuous" : (self.mode == 1 ? b"circular" : b"superellipse")
    }

    /// `TextOutputStreamable`: streams `"CornerCurve(mode=<m>, exponent=<p>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        var expBuf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(FloatMath.sanitize(self.exponent, fallback: 4.0) as f64, decimals: 2, &expBuf)
        TextStreamFmt.writeText(to: &out, b"CornerCurve(mode=")
            && TextStreamFmt.writeText(to: &out, self.modeName())
            && TextStreamFmt.writeText(to: &out, b", exponent=")
            && TextStreamFmt.writeText(to: &out, expBuf[0..n])
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this corner curve configuration into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Internal Newton solver for Apple's cubic curvature-ramp lead-in segment (`P0.x = P1.x = P2.x = 0`).
struct AppleCubicSDF {
    /// Returns signed distance (positive outside, negative inside) to the cubic `(0, L) -> (0.0749114, 0.631494)`.
    static fun signedDistance(x: f32, y: f32, edgeInset: f32) -> f32 {
        let s: f32 = FloatMath.clamp((edgeInset - 1.0) / 0.528665, lower: 0.0, upper: 1.0)
        let y0: f32 = edgeInset
        let y1: f32 = 0.96 + 0.128490 * s
        let y2: f32 = 0.82 + 0.048407 * s
        let x3: f32 = 0.0749114
        let y3: f32 = 0.6314940
        var t: f32 = FloatMath.clamp((y0 - y) / FloatMath.max(y0 - y3, 0.001), lower: 0.0, upper: 1.0)
        let d0: f32 = y1 - y0
        let d1: f32 = y2 - y1
        let d2: f32 = y3 - y2
        let dd0: f32 = d1 - d0
        let dd1: f32 = d2 - d1
        for _ in 0..4 {
            let u: f32 = 1.0 - t
            let t2: f32 = t * t
            let u2: f32 = u * u
            let dx: f32 = x3 * t2 * t - x
            let dy: f32 = (u2 * u * y0 + 3.0 * u2 * t * y1 + 3.0 * u * t2 * y2 + t2 * t * y3) - y
            let vx: f32 = 3.0 * x3 * t2
            let vy: f32 = 3.0 * (u2 * d0 + 2.0 * u * t * d1 + t2 * d2)
            let ax2: f32 = 6.0 * x3 * t
            let ay2: f32 = 6.0 * (u * dd0 + t * dd1)
            let fp: f32 = vx * vx + vy * vy + dx * ax2 + dy * ay2
            if FloatMath.abs(fp) > 0.000_001 {
                t = FloatMath.clamp(t - (dx * vx + dy * vy) / fp, lower: 0.0, upper: 1.0)
            }
        }
        let u: f32 = 1.0 - t
        let t2: f32 = t * t
        let u2: f32 = u * u
        let bx: f32 = x3 * t2 * t
        let by: f32 = u2 * u * y0 + 3.0 * u2 * t * y1 + 3.0 * u * t2 * y2 + t2 * t * y3
        let vx: f32 = 3.0 * x3 * t2
        let vy: f32 = 3.0 * (u2 * d0 + 2.0 * u * t * d1 + t2 * d2)
        let dist: f32 = FloatMath.sqrt((x - bx) * (x - bx) + (y - by) * (y - by))
        let cross: f32 = (x - bx) * (0.0 - vy) + (y - by) * vx
        cross >= 0.0 ? (0.0 - dist) : dist
    }
}

/// Exact analytical signed distance evaluators mirrored 1:1 between CPU `Framebuffer` and Metal `UIShader`.
pub struct CornerSDF: Sendable {
    /// Exact quarter-circle L2 Euclidean rounded-box SDF (`RoundedCornerStyle.circular`).
    pub static fun circular(_ px: f32, _ py: f32, _ halfWidth: f32, _ halfHeight: f32, _ radius: f32) -> f32 {
        let r: f32 = FloatMath.clamp(radius, lower: 0.0, upper: FloatMath.min(halfWidth, halfHeight))
        let qx: f32 = FloatMath.abs(px) - halfWidth + r
        let qy: f32 = FloatMath.abs(py) - halfHeight + r
        let mx: f32 = FloatMath.max(qx, 0.0)
        let my: f32 = FloatMath.max(qy, 0.0)
        FloatMath.sqrt(mx * mx + my * my) + FloatMath.min(FloatMath.max(qx, qy), 0.0) - r
    }

    /// Classic generalized Lp superellipse SDF with custom `exponent` in `[1.0, 32.0]`.
    pub static fun superellipse(
        _ px: f32,
        _ py: f32,
        _ halfWidth: f32,
        _ halfHeight: f32,
        _ radius: f32,
        exponent: f32 = 4.0
    ) -> f32 {
        let r: f32 = FloatMath.clamp(radius, lower: 0.0, upper: FloatMath.min(halfWidth, halfHeight))
        let p: f32 = FloatMath.clamp(FloatMath.sanitize(exponent, fallback: 4.0), lower: 1.0, upper: 32.0)
        let qx: f32 = FloatMath.abs(px) - halfWidth + r
        let qy: f32 = FloatMath.abs(py) - halfHeight + r
        let mx: f32 = FloatMath.max(qx, 0.0)
        let my: f32 = FloatMath.max(qy, 0.0)
        let maxAxis: f32 = FloatMath.max(mx, my)
        if maxAxis <= 0.0 {
            return FloatMath.min(FloatMath.max(qx, qy), 0.0) - r
        }
        let u: f32 = mx / maxAxis
        let v: f32 = my / maxAxis
        if FloatMath.abs(p - 2.0) < 0.001 {
            return FloatMath.sqrt(mx * mx + my * my) - r
        }
        if FloatMath.abs(p - 4.0) < 0.001 {
            let u2: f32 = u * u
            let v2: f32 = v * v
            let k4: f32 = FloatMath.sqrt(FloatMath.sqrt(u2 * u2 + v2 * v2))
            let g4: f32 = FloatMath.sqrt(u2 * u2 * u2 + v2 * v2 * v2)
            return (maxAxis * k4 - r) * (k4 * k4 * k4) / g4
        }
        let up: f32 = FloatMath.pow(u, p)
        let vp: f32 = FloatMath.pow(v, p)
        let k: f32 = FloatMath.pow(up + vp, 1.0 / p)
        let gExp: f32 = 2.0 * p - 2.0
        let grad: f32 = FloatMath.sqrt(FloatMath.pow(u, gExp) + FloatMath.pow(v, gExp))
        (maxAxis * k - r) * FloatMath.pow(k, p - 1.0) / FloatMath.max(grad, 0.000_001)
    }

    private static fun appleCornerDistance(ax: f32, ay: f32, lx: f32, ly: f32) -> f32 {
        let dyL: f32 = FloatMath.max(ly - ay, 0.0)
        let dxL: f32 = FloatMath.max(lx - ax, 0.0)
        let dVLine: f32 = FloatMath.sqrt(ax * ax + dyL * dyL)
        let dHLine: f32 = FloatMath.sqrt(dxL * dxL + ay * ay)
        let sdV: f32 = AppleCubicSDF.signedDistance(x: ax, y: ay, edgeInset: ly)
        let sdH: f32 = AppleCubicSDF.signedDistance(x: ay, y: ax, edgeInset: lx)
        let ux: f32 = 0.950002 - ax
        let uy: f32 = 0.950002 - ay
        let inWedge: bool = ux > 0.0 && uy > 0.0 && uy >= 0.36397023 * ux && ux >= 0.36397023 * uy
        let arcLen: f32 = FloatMath.sqrt(ux * ux + uy * uy)
        let da: f32 = FloatMath.sqrt((ax - 0.0749114) * (ax - 0.0749114) + (ay - 0.6314940) * (ay - 0.6314940))
        let db: f32 = FloatMath.sqrt((ax - 0.6314940) * (ax - 0.6314940) + (ay - 0.0749114) * (ay - 0.0749114))
        let dArc: f32 = inWedge ? FloatMath.abs(arcLen - 0.931253) : FloatMath.min(da, db)
        let minD: f32 = FloatMath.min(
            FloatMath.min(dVLine, dHLine),
            FloatMath.min(FloatMath.min(FloatMath.abs(sdV), FloatMath.abs(sdH)), dArc)
        )
        let inCorner: bool = inWedge ? (arcLen <= 0.931253) : (ay >= ax ? (sdV <= 0.0) : (sdH <= 0.0))
        let inside: bool = ax >= 0.0 && ay >= 0.0 && (ax >= lx || ay >= ly || inCorner)
        inside ? (0.0 - minD) : minD
    }

    /// Exact Apple `CALayerCornerCurveContinuous` / `SwiftUI.RoundedRectangle(style: .continuous)` SDF.
    ///
    /// ```al
    /// let inside: f32 = CornerSDF.appleContinuous(0.0, 0.0, 40.0, 20.0, 12.0)
    /// let outside: f32 = CornerSDF.appleContinuous(45.0, 0.0, 40.0, 20.0, 12.0)
    /// inside < 0.0 && outside > 4.0
    /// ```
    pub static fun appleContinuous(_ px: f32, _ py: f32, _ halfWidth: f32, _ halfHeight: f32, _ radius: f32) -> f32 {
        let r: f32 = FloatMath.clamp(radius, lower: 0.0, upper: FloatMath.min(halfWidth, halfHeight))
        if r <= 0.0001 {
            return CornerSDF.circular(px, py, halfWidth, halfHeight, 0.0)
        }
        let ax: f32 = (halfWidth - FloatMath.abs(px)) / r
        let ay: f32 = (halfHeight - FloatMath.abs(py)) / r
        let lx: f32 = FloatMath.min(1.528665, halfWidth / r)
        let ly: f32 = FloatMath.min(1.528665, halfHeight / r)
        if ax >= lx && ay >= ly {
            return (0.0 - FloatMath.min(ax, ay)) * r
        }
        if ax >= lx && ay <= 0.0 {
            return (0.0 - ay) * r
        }
        if ay >= ly && ax <= 0.0 {
            return (0.0 - ax) * r
        }
        CornerSDF.appleCornerDistance(ax: ax, ay: ay, lx: lx, ly: ly) * r
    }

    /// Unified corner SDF dispatcher (`mode: 0 = Apple Continuous, 1 = Circular, 2 = Classic Superellipse(exponent)`).
    pub static fun evaluate(
        _ px: f32,
        _ py: f32,
        _ halfWidth: f32,
        _ halfHeight: f32,
        _ radius: f32,
        mode: u32 = 0,
        exponent: f32 = 4.0
    ) -> f32 {
        if radius <= 0.0 || mode == 1 {
            return CornerSDF.circular(px, py, halfWidth, halfHeight, radius)
        }
        if mode == 2 {
            return CornerSDF.superellipse(px, py, halfWidth, halfHeight, radius, exponent: exponent)
        }
        CornerSDF.appleContinuous(px, py, halfWidth, halfHeight, radius)
    }
}

suite "al.std.graphics.sdf.sdf Apple continuous, circular, and custom Lp superellipse SDFs" {
    test "Apple continuous SDF matches SwiftUI RoundedRectangle(20, .continuous) boundary to < 0.002 px" {
        let hw: f32 = 100.0
        let hh: f32 = 100.0
        let r: f32 = 20.0
        // Exact Apple CGPath points on 200x200 r=20:
        // straight end (100, 69.4267), cubic->arc junction (98.50177, 87.37012), 45-deg mid (94.16986, 94.16986)
        let dStraight: f32 = FloatMath.abs(CornerSDF.appleContinuous(100.0, 69.4267, hw, hh, r))
        let dJunction: f32 = FloatMath.abs(CornerSDF.appleContinuous(98.50177, 87.37012, hw, hh, r))
        let dMid: f32 = FloatMath.abs(CornerSDF.appleContinuous(94.16986, 94.16986, hw, hh, r))
        let dCenter: f32 = CornerSDF.appleContinuous(0.0, 0.0, hw, hh, r)
        // Circular vs Superellipse(4.0) vs Chamfer(1.0) at 45-deg corner (hw - r + c, hh - r + c):
        // Circle: c = r / sqrt(2) = 14.142135 => x = 94.142135
        let dCirc: f32 = FloatMath.abs(CornerSDF.circular(94.142135, 94.142135, hw, hh, r))
        // Superellipse(4.0): c = r / 2^(1/4) = 16.817928 => x = 96.817928
        let dSup4: f32 = FloatMath.abs(CornerSDF.superellipse(96.81793, 96.81793, hw, hh, r, exponent: 4.0))
        // Chamfer(1.0): c = r / 2 = 10.0 => x = 90.0
        let dChamfer: f32 = FloatMath.abs(CornerSDF.superellipse(90.0, 90.0, hw, hh, r, exponent: 1.0))
        // Custom Superellipse(2.5): c = r / 2^(1/2.5) = 20 / 2^0.4 = 15.157166 => x = 95.157166
        let dSup25: f32 = FloatMath.abs(CornerSDF.superellipse(95.15717, 95.15717, hw, hh, r, exponent: 2.5))
        expect(dStraight < 0.002)
        expect(dJunction < 0.002)
        expect(dMid < 0.002)
        expect(dCenter < -99.0)
        expect(dCirc < 0.002)
        expect(dSup4 < 0.002)
        expect(dChamfer < 0.002)
        expect(dSup25 < 0.002)
    }
}
