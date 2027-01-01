/// Pixel-Perfect HiDPI 1x/2x/3x Retina Coordinate Snapping & Hairline Geometry (`proven mod al.std.ui.core.pixel_grid`).
///
/// Guarantees zero 1-pixel hairline gaps or overlaps between adjacent UI cards by snapping both edges
/// `(x0 = snap(x), x1 = snap(x + w))` to physical Retina pixels, exact `1.0 / scale` physical hairlines
/// (`1.0 pt` at 1x, `0.5 pt` at 2x, `0.333 pt` at 3x), safe corner-radius clamping (`<= min(w, h) * 0.5`),
/// and RUP-certified integer millipixel snapping (`snapMillis`).
///
/// ```al
/// expect(PixelGrid.hairlinePt(scale: 2.0) == 0.5)
/// expect(PixelGrid.snap(10.3, scale: 2.0) == 10.5)
/// expect(PixelGrid.clampCornerRadius(r: 40.0, w: 30.0, h: 20.0) == 10.0)
/// ```
proven mod al.std.ui.core.pixel_grid

use al.std.math.float_math
use al.std.math.geometry

/// Zero-allocation Retina physical pixel grid & hairline helper (`proven`, `no_alloc`, `no_recursion`).
pub struct PixelGrid: Sendable {
    /// Clamps `scale` into `[1.0, 4.0]`, returning `1.0` for non-positive or non-finite values.
    pub static fun sanitizeScale(_ scale: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let s: f32 = FloatMath.sanitize(scale, fallback: 1.0)
        s <= 0.0 ? 1.0 : FloatMath.clamp(s, lower: 1.0, upper: 4.0)
    }

    /// Snaps logical coordinate `v` to the nearest physical pixel `floor(v * scale + 0.5) / scale`.
    /// Safe fallback (`1.0`) for `scale <= 0.0` and `0.0` for non-finite `v`.
    pub static fun snap(_ v: f32, scale: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let safeV: f32 = FloatMath.sanitize(v, fallback: 0.0)
        let s: f32 = PixelGrid.sanitizeScale(scale)
        FloatMath.floor(safeV * s + 0.5) / s
    }

    /// Exact physical 1-pixel hairline width in logical points (`1.0 / scale`: `1.0` at 1x, `0.5` at 2x, `0.333` at 3x).
    pub static fun hairlinePt(scale: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        1.0 / PixelGrid.sanitizeScale(scale)
    }

    /// Snaps both leading and trailing edges of `(x, y, w, h)` to physical pixels into `out[0..4) = [x0, y0, w', h']`
    /// so adjacent sibling rectangles `[x, x + w]` and `[x + w, x + w + w2]` share an exact pixel seam with zero gap.
    pub static fun snapRect(x: f32, y: f32, w: f32, h: f32, scale: f32, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires out.count >= 4 } {
        let safeX: f32 = FloatMath.sanitize(x, fallback: 0.0)
        let safeY: f32 = FloatMath.sanitize(y, fallback: 0.0)
        let safeW: f32 = FloatMath.max(FloatMath.sanitize(w, fallback: 0.0), 0.0)
        let safeH: f32 = FloatMath.max(FloatMath.sanitize(h, fallback: 0.0), 0.0)
        let x0: f32 = PixelGrid.snap(safeX, scale: scale)
        let y0: f32 = PixelGrid.snap(safeY, scale: scale)
        let x1: f32 = PixelGrid.snap(safeX + safeW, scale: scale)
        let y1: f32 = PixelGrid.snap(safeY + safeH, scale: scale)
        out[0] = x0
        out[1] = y0
        out[2] = FloatMath.max(x1 - x0, 0.0)
        out[3] = FloatMath.max(y1 - y0, 0.0)
    }

    /// Value-type convenience snapping `Rect` edges onto the physical pixel grid at `scale`.
    pub static fun snapRectVal(_ rect: Rect, scale: f32) -> Rect
    spec { effects no_alloc, no_recursion } {
        var r = Span<f32>(stack: 4)
        PixelGrid.snapRect(x: rect.x, y: rect.y, w: rect.width, h: rect.height, scale: scale, &r)
        Rect(x: r[0], y: r[1], width: r[2], height: r[3])
    }

    /// Clamps corner radius `r` to `[0.0, min(max(0, w), max(0, h)) * 0.5]`, preventing inverted SDF artifacts.
    pub static fun clampCornerRadius(r: f32, w: f32, h: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let safeR: f32 = FloatMath.max(FloatMath.sanitize(r, fallback: 0.0), 0.0)
        let safeW: f32 = FloatMath.max(FloatMath.sanitize(w, fallback: 0.0), 0.0)
        let safeH: f32 = FloatMath.max(FloatMath.sanitize(h, fallback: 0.0), 0.0)
        let maxR: f32 = FloatMath.min(safeW, safeH) * 0.5
        FloatMath.min(safeR, maxR)
    }

    /// Snaps a positive border width to a physical pixel multiple `>= hairlinePt(scale)` (`0.0` when `width <= 0.0`).
    pub static fun snapBorderWidth(_ width: f32, scale: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let safeW: f32 = FloatMath.sanitize(width, fallback: 0.0)
        if safeW <= 0.0 { return 0.0 }
        let s: f32 = PixelGrid.sanitizeScale(scale)
        let px: f32 = FloatMath.max(FloatMath.floor(safeW * s + 0.5), 1.0)
        px / s
    }

    /// RUP-certified integer millipixel hairline (`1000 / scaleInt`: `1000` at 1x, `500` at 2x, `333` at 3x, `250` at 4x).
    pub static fun hairlineMillis(scaleInt: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires scaleInt >= 1 && scaleInt <= 4
        ensures result >= 250 && result <= 1000
    } {
        if scaleInt == 1 { return 1000 }
        if scaleInt == 2 { return 500 }
        scaleInt == 3 ? 333 : 250
    }

    /// RUP-certified integer millipixel grid snap (`vMilli` in `[-1e9, 1e9]`, `scaleInt` in `[1, 4]`).
    /// Rounds to the nearest multiple of `hairlineMillis(scaleInt)` with formally proved output range.
    pub static fun snapMillis(vMilli: i64, scaleInt: i64) -> i64
    spec {
        effects no_alloc, no_recursion
        requires vMilli >= -1_000_000_000 && vMilli <= 1_000_000_000 && scaleInt >= 1 && scaleInt <= 4
        ensures result >= -1_000_001_000 && result <= 1_000_001_000
    } {
        let step: i64 = PixelGrid.hairlineMillis(scaleInt: scaleInt)
        let half: i64 = step / 2
        if vMilli >= 0 {
            let q: i64 = (vMilli + half) / step
            return q * step
        }
        let neg: i64 = 0 - vMilli
        let q: i64 = (neg + half) / step
        0 - (q * step)
    }
}

suite "PixelGrid — HiDPI 1x/2x/3x Retina Coordinate Snapping & RUP Millipixels" {
    test "snaps coordinates, hairline widths, adjacent sibling rects with zero seam gap, & RUP millipixels" {
        expect(PixelGrid.hairlinePt(scale: 1.0) == 1.0)
        expect(PixelGrid.hairlinePt(scale: 2.0) == 0.5)
        expect(FloatMath.abs(PixelGrid.hairlinePt(scale: 3.0) - (1.0 / 3.0)) < 0.0001)
        expect(PixelGrid.hairlinePt(scale: 0.0) == 1.0 && PixelGrid.hairlinePt(scale: -2.0) == 1.0)

        // Adjacent sibling cards at 2x Retina: left=[10.2, +33.33], right=[43.53, +33.33] share exact seam!
        var left = Span<f32>(stack: 4)
        var right = Span<f32>(stack: 4)
        PixelGrid.snapRect(x: 10.2, y: 5.1, w: 33.33, h: 20.4, scale: 2.0, &left)
        PixelGrid.snapRect(x: 43.53, y: 5.1, w: 33.33, h: 20.4, scale: 2.0, &right)
        expect(left[0] + left[2] == right[0])

        expect(PixelGrid.clampCornerRadius(r: 99.0, w: 20.0, h: 12.0) == 6.0)
        expect(PixelGrid.clampCornerRadius(r: -5.0, w: 20.0, h: 12.0) == 0.0)
        expect(PixelGrid.snapBorderWidth(0.2, scale: 2.0) == 0.5 && PixelGrid.snapBorderWidth(0.0, scale: 2.0) == 0.0)

        expect(PixelGrid.snapMillis(vMilli: 1250, scaleInt: 2) == 1500)
        expect(PixelGrid.snapMillis(vMilli: 1249, scaleInt: 2) == 1000)
        expect(PixelGrid.snapMillis(vMilli: -1250, scaleInt: 2) == -1500)
        expect(PixelGrid.snapMillis(vMilli: 1000, scaleInt: 3) == 999)
    }
}
