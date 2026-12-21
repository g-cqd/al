/// Adaptive quadratic Bézier contour flattener (`al.std.graphics.font.font_contour`) —
/// primary type `ContourFlattener`.
mod al.std.graphics.font.font_contour

use al.std.graphics.font.font_scratch
use al.std.math.float_math

/// Adaptive quadratic Bézier contour flattener writing pixel-space edges into `GlyphRasterScratch`.
pub struct ContourFlattener: Sendable {
    /// Appends a single non-horizontal pixel-space line segment into `scratch`.
    pub static fun pushEdge(_ scratch: GlyphRasterScratch, count: u32, x0: f32, y0: f32, x1: f32, y1: f32) -> u32
    spec { effects unsafe } {
        if count >= scratch.maxEdges || y0 == y1 {
            return count
        }
        let base: u64 = (count as u64) * 4
        let eb: u64 = scratch.rawEdges()
        UnsafeRawBuffer.store<f32>(eb, at: base, x0)
        UnsafeRawBuffer.store<f32>(eb, at: base + 1, y0)
        UnsafeRawBuffer.store<f32>(eb, at: base + 2, x1)
        UnsafeRawBuffer.store<f32>(eb, at: base + 3, y1)
        count + 1
    }

    /// Flattens quadratic Bézier `(p0 -> ctrl -> p1)` adaptively into line segments.
    pub static fun flattenQuad(
        _ scratch: GlyphRasterScratch, edgeCount: u32,
        p0x: f32, p0y: f32, cx: f32, cy: f32, p1x: f32, p1y: f32
    ) -> u32
    spec { effects unsafe } {
        let flat: f32 = FloatMath.abs(p0x + p1x - 2.0 * cx) + FloatMath.abs(p0y + p1y - 2.0 * cy)
        let steps: usize = flat <= 0.15 ? 1 : (flat <= 0.6 ? 2 : (flat <= 2.4 ? 4 : (flat <= 9.0 ? 8 : 16)))
        let inv: f32 = 1.0 / (steps as f32)
        var px: f32 = p0x
        var py: f32 = p0y
        var count: u32 = edgeCount
        for k in 1..(steps + 1) {
            let t: f32 = (k as f32) * inv
            let u: f32 = 1.0 - t
            let nx: f32 = u * u * p0x + 2.0 * u * t * cx + t * t * p1x
            let ny: f32 = u * u * p0y + 2.0 * u * t * cy + t * t * p1y
            count = ContourFlattener.pushEdge(scratch, count: count, x0: px, y0: py, x1: nx, y1: ny)
            px = nx
            py = ny
        }
        count
    }

    private static fun validContourRange(_ first: u32, _ last: u32, _ maxPoints: u32) -> bool {
        last > first && last < maxPoints
    }

    /// Emits flattened pixel-space edges for one simple TrueType contour `[first..=last]`.
    pub static fun emitContour(
        _ scratch: GlyphRasterScratch, edgeCount: u32, first: u32, last: u32,
        scale: f32, ox: f32, oy: f32
    ) -> u32
    spec { effects unsafe } {
        if !ContourFlattener.validContourRange(first, last, scratch.maxPoints) {
            return edgeCount
        }
        let pxBuf: u64 = scratch.rawPtX()
        let pyBuf: u64 = scratch.rawPtY()
        let flBuf: u64 = scratch.rawFlags()
        let n: u32 = last - first + 1
        let f0: u32 = UnsafeRawBuffer.load<u8>(flBuf, at: first as u64) as u32
        let x0: f32 = UnsafeRawBuffer.load<f32>(pxBuf, at: first as u64) * scale + ox
        let y0: f32 = oy - UnsafeRawBuffer.load<f32>(pyBuf, at: first as u64) * scale
        let fL: u32 = UnsafeRawBuffer.load<u8>(flBuf, at: last as u64) as u32
        let xL: f32 = UnsafeRawBuffer.load<f32>(pxBuf, at: last as u64) * scale + ox
        let yL: f32 = oy - UnsafeRawBuffer.load<f32>(pyBuf, at: last as u64) * scale
        var curX: f32 = (f0 & 1) != 0 ? x0 : ((fL & 1) != 0 ? xL : (x0 + xL) * 0.5)
        var curY: f32 = (f0 & 1) != 0 ? y0 : ((fL & 1) != 0 ? yL : (y0 + yL) * 0.5)
        let sX: f32 = curX
        let sY: f32 = curY
        var hasCtrl = false
        var ctrlX: f32 = 0.0
        var ctrlY: f32 = 0.0
        var count: u32 = edgeCount
        var step: u32 = (f0 & 1) != 0 ? 1 : 0
        for step < n limit 4096 {
            let i: u32 = first + step
            let onCurve: bool = ((UnsafeRawBuffer.load<u8>(flBuf, at: i as u64) as u32) & 1) != 0
            let x: f32 = UnsafeRawBuffer.load<f32>(pxBuf, at: i as u64) * scale + ox
            let y: f32 = oy - UnsafeRawBuffer.load<f32>(pyBuf, at: i as u64) * scale
            if onCurve {
                count = hasCtrl
                ? ContourFlattener.flattenQuad(scratch, edgeCount: count, p0x: curX, p0y: curY, cx: ctrlX, cy: ctrlY, p1x: x, p1y: y)
                : ContourFlattener.pushEdge(scratch, count: count, x0: curX, y0: curY, x1: x, y1: y)
                hasCtrl = false
                curX = x
                curY = y
            } else {
                if hasCtrl {
                    let mx: f32 = (ctrlX + x) * 0.5
                    let my: f32 = (ctrlY + y) * 0.5
                    count = ContourFlattener.flattenQuad(scratch, edgeCount: count, p0x: curX, p0y: curY, cx: ctrlX, cy: ctrlY, p1x: mx, p1y: my)
                    curX = mx
                    curY = my
                }
                ctrlX = x
                ctrlY = y
                hasCtrl = true
            }
            step += 1
        }
        hasCtrl
        ? ContourFlattener.flattenQuad(scratch, edgeCount: count, p0x: curX, p0y: curY, cx: ctrlX, cy: ctrlY, p1x: sX, p1y: sY)
        : ContourFlattener.pushEdge(scratch, count: count, x0: curX, y0: curY, x1: sX, y1: sY)
    }
}

suite "ContourFlattener Edge & Quadratic Bézier Flattening" {
    test "pushEdge skips horizontal segments and flattenQuad subdivides curved segments adaptively" {
        let sc = GlyphRasterScratch(maxPoints: 256, maxEdges: 512, maxWidth: 64)
        let c0: u32 = unsafe { ContourFlattener.pushEdge(sc, count: 0, x0: 0.0, y0: 5.0, x1: 10.0, y1: 5.0) }
        let c1: u32 = unsafe { ContourFlattener.pushEdge(sc, count: c0, x0: 0.0, y0: 0.0, x1: 10.0, y1: 10.0) }
        let c2: u32 = unsafe { ContourFlattener.flattenQuad(sc, edgeCount: c1, p0x: 0.0, p0y: 0.0, cx: 5.0, cy: 10.0, p1x: 10.0, p1y: 0.0) }
        expect(c0 == 0 && c1 == 1 && c2 > c1)
    }
}
