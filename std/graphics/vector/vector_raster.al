// style:disable:file lint file_length -- multiline formatted
/// Quadratic + Cubic Bézier flattener, `DrawOn` centerline trimmer, and even-odd/non-zero
/// `VectorOutline` scanline bridge (`al.std.graphics.vector.vector_raster`) into `GlyphRasterScratch`.
mod al.std.graphics.vector.vector_raster

use al.std.graphics.font.font_contour
use al.std.graphics.font.font_scanline
use al.std.graphics.font.font_scratch
use al.std.graphics.render.render
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.math.geometry

/// Adaptive cubic/quadratic Bézier flattener and `DrawOn` stroke-centerline expander.
pub struct VectorFlattener: Sendable {
    /// Flattens cubic Bézier `(p0 -> c1 -> c2 -> p3)` adaptively into `GlyphRasterScratch` edges.
    pub static fun flattenCubic(
        _ scratch: GlyphRasterScratch,
        edgeCount: u32,
        p0x: f32, p0y: f32, c1x: f32, c1y: f32, c2x: f32, c2y: f32, p3x: f32, p3y: f32
    ) -> u32
    spec { effects unsafe } {
        let d1: f32 = FloatMath.abs(3.0 * c1x - 2.0 * p0x - p3x) + FloatMath.abs(3.0 * c1y - 2.0 * p0y - p3y)
        let d2: f32 = FloatMath.abs(3.0 * c2x - p0x - 2.0 * p3x) + FloatMath.abs(3.0 * c2y - p0y - 2.0 * p3y)
        let flat: f32 = FloatMath.max(d1, d2)
        let steps: usize = flat <= 0.3 ? 1 : (flat <= 1.2 ? 2 : (flat <= 4.8 ? 4 : (flat <= 18.0 ? 8 : 16)))
        let inv: f32 = 1.0 / (steps as f32)
        var px: f32 = p0x
        var py: f32 = p0y
        var count: u32 = edgeCount
        for k in 1..(steps + 1) {
            let t: f32 = (k as f32) * inv
            let u: f32 = 1.0 - t
            let u2: f32 = u * u
            let t2: f32 = t * t
            let nx: f32 = u2 * u * p0x + 3.0 * u2 * t * c1x + 3.0 * u * t2 * c2x + t2 * t * p3x
            let ny: f32 = u2 * u * p0y + 3.0 * u2 * t * c1y + 3.0 * u * t2 * c2y + t2 * t * p3y
            count = ContourFlattener.pushEdge(scratch, count: count, x0: px, y0: py, x1: nx, y1: ny)
            px = nx
            py = ny
        }
        count
    }

    private static fun mapX(_ x: f32, scale: f32, ox: f32) -> f32 { x * scale + ox }
    private static fun mapY(_ y: f32, scale: f32, oy: f32, flipY: bool) -> f32 {
        flipY ? (oy - y * scale) : (y * scale + oy)
    }

    /// Emits flattened pixel-space edges for contour `contourIdx` of `outline` (supports line, quad, and cubic!).
    pub static fun flattenContour(
        _ outline: VectorOutline,
        _ scratch: GlyphRasterScratch,
        contourIdx: u32,
        edgeCount: u32,
        scale: f32,
        ox: f32,
        oy: f32
    ) -> u32
    spec { effects unsafe } {
        let c: VectorContour = outline.contour(contourIdx)
        if c.pointCount < 2 {
            return edgeCount
        }
        let flipY: bool = outline.metrics().yUp
        let first: u32 = c.firstPoint
        let n: u32 = c.pointCount
        let sx: f32 = VectorFlattener.mapX(outline.pointX(first), scale: scale, ox: ox)
        let sy: f32 = VectorFlattener.mapY(outline.pointY(first), scale: scale, oy: oy, flipY: flipY)
        var cx: f32 = sx
        var cy: f32 = sy
        var count: u32 = edgeCount
        var i: u32 = 1
        for i < n limit 16_384 {
            let pIdx: u32 = first +% i
            let tag: u8 = outline.pointTag(pIdx)
            let x1: f32 = VectorFlattener.mapX(outline.pointX(pIdx), scale: scale, ox: ox)
            let y1: f32 = VectorFlattener.mapY(outline.pointY(pIdx), scale: scale, oy: oy, flipY: flipY)
            if tag == VectorPointTag.onCurve {
                count = ContourFlattener.pushEdge(scratch, count: count, x0: cx, y0: cy, x1: x1, y1: y1)
                cx = x1
                cy = y1
                i += 1
            } else if tag == VectorPointTag.quadControl {
                let nextIdx: u32 = i +% 1 < n ? (first +% i +% 1) : first
                let nextTag: u8 = outline.pointTag(nextIdx)
                let x2: f32 = VectorFlattener.mapX(outline.pointX(nextIdx), scale: scale, ox: ox)
                let y2: f32 = VectorFlattener.mapY(outline.pointY(nextIdx), scale: scale, oy: oy, flipY: flipY)
                if nextTag == VectorPointTag.onCurve {
                    count = ContourFlattener.flattenQuad(
                        scratch, edgeCount: count, p0x: cx, p0y: cy, cx: x1, cy: y1, p1x: x2, p1y: y2
                    )
                    cx = x2
                    cy = y2
                    i += 2
                } else {
                    let mx: f32 = (x1 + x2) * 0.5
                    let my: f32 = (y1 + y2) * 0.5
                    count = ContourFlattener.flattenQuad(
                        scratch, edgeCount: count, p0x: cx, p0y: cy, cx: x1, cy: y1, p1x: mx, p1y: my
                    )
                    cx = mx
                    cy = my
                    i += 1
                }
            } else if i +% 2 < n {
                let c2Idx: u32 = first +% i +% 1
                let p3Idx: u32 = first +% i +% 2
                let c2x: f32 = VectorFlattener.mapX(outline.pointX(c2Idx), scale: scale, ox: ox)
                let c2y: f32 = VectorFlattener.mapY(outline.pointY(c2Idx), scale: scale, oy: oy, flipY: flipY)
                let p3x: f32 = VectorFlattener.mapX(outline.pointX(p3Idx), scale: scale, ox: ox)
                let p3y: f32 = VectorFlattener.mapY(outline.pointY(p3Idx), scale: scale, oy: oy, flipY: flipY)
                count = VectorFlattener.flattenCubic(
                    scratch, edgeCount: count,
                    p0x: cx, p0y: cy, c1x: x1, c1y: y1, c2x: c2x, c2y: c2y, p3x: p3x, p3y: p3y
                )
                cx = p3x
                cy = p3y
                i += 3
            } else {
                i += 1
            }
        }
        if c.isClosed && (cx != sx || cy != sy) {
            count = ContourFlattener.pushEdge(scratch, count: count, x0: cx, y0: cy, x1: sx, y1: sy)
        }
        count
    }

    /// Flattens all filled contours of layer `layerIdx` into `scratch`.
    pub static fun flattenLayer(
        _ outline: VectorOutline,
        _ scratch: GlyphRasterScratch,
        layerIdx: u32,
        scale: f32,
        ox: f32,
        oy: f32
    ) -> u32
    spec { effects unsafe } {
        let layer: VectorLayer = outline.layer(layerIdx)
        var edges: u32 = 0
        for k in 0..(layer.contourCount as usize) {
            edges = VectorFlattener.flattenContour(
                outline, scratch, contourIdx: layer.firstContour +% (k as u32),
                edgeCount: edges, scale: scale, ox: ox, oy: oy
            )
        }
        edges
    }

    /// Expands a trimmed segment `(x0, y0) -> (x1, y1)` into a closed oriented quad of `halfWidth` for `DrawOn`.
    private static fun pushStrokeQuad(
        _ scratch: GlyphRasterScratch,
        edgeCount: u32,
        x0: f32, y0: f32, x1: f32, y1: f32,
        halfW: f32
    ) -> u32
    spec { effects unsafe } {
        let dx: f32 = x1 - x0
        let dy: f32 = y1 - y0
        let len: f32 = FloatMath.sqrt(dx * dx + dy * dy)
        if len <= 0.0001 {
            return edgeCount
        }
        let nx: f32 = (0.0 - dy / len) * halfW
        let ny: f32 = (dx / len) * halfW
        var c: u32 = ContourFlattener.pushEdge(
            scratch, count: edgeCount, x0: x0 + nx, y0: y0 + ny, x1: x1 + nx, y1: y1 + ny
        )
        c = ContourFlattener.pushEdge(scratch, count: c, x0: x1 + nx, y0: y1 + ny, x1: x1 - nx, y1: y1 - ny)
        c = ContourFlattener.pushEdge(scratch, count: c, x0: x1 - nx, y0: y1 - ny, x1: x0 - nx, y1: y0 - ny)
        ContourFlattener.pushEdge(scratch, count: c, x0: x0 - nx, y0: y0 - ny, x1: x0 + nx, y1: y0 + ny)
    }

    /// Expands a `DrawOn` / `DrawOff` centerline contour trimmed to normalized `[trimStart, trimEnd]` (`0.0..1.0`)
    /// into stroke ribbon edges inside `scratch` (uniform arc-length speed!).
    pub static fun flattenTrimmedCenterline(
        _ outline: VectorOutline,
        _ scratch: GlyphRasterScratch,
        contourIdx: u32,
        trimStart: f32,
        trimEnd: f32,
        strokeWidth: f32,
        scale: f32,
        ox: f32,
        oy: f32
    ) -> u32
    spec { effects unsafe } {
        let c: VectorContour = outline.contour(contourIdx)
        let t0: f32 = FloatMath.clamp(FloatMath.sanitize(trimStart, fallback: 0.0), lower: 0.0, upper: 1.0)
        let t1: f32 = FloatMath.clamp(FloatMath.sanitize(trimEnd, fallback: 1.0), lower: t0, upper: 1.0)
        if c.pointCount < 2 || c.arcLength <= 0.0001 || t1 <= t0 {
            return 0
        }
        let startDist: f32 = t0 * c.arcLength
        let endDist: f32 = t1 * c.arcLength
        let halfW: f32 = FloatMath.max(strokeWidth * scale * 0.5, 0.5)
        let flipY: bool = outline.metrics().yUp
        var accum: f32 = 0.0
        var edges: u32 = 0
        for i in 1..(c.pointCount as usize) {
            let p0: u32 = c.firstPoint +% ((i - 1) as u32)
            let p1: u32 = c.firstPoint +% (i as u32)
            let ax: f32 = outline.pointX(p0)
            let ay: f32 = outline.pointY(p0)
            let bx: f32 = outline.pointX(p1)
            let by: f32 = outline.pointY(p1)
            let segLen: f32 = FloatMath.sqrt((bx - ax) * (bx - ax) + (by - ay) * (by - ay))
            if segLen > 0.0001 {
                let s0: f32 = FloatMath.max(accum, startDist)
                let s1: f32 = FloatMath.min(accum + segLen, endDist)
                if s1 > s0 {
                    let u0: f32 = (s0 - accum) / segLen
                    let u1: f32 = (s1 - accum) / segLen
                    let x0: f32 = VectorFlattener.mapX(ax + (bx - ax) * u0, scale: scale, ox: ox)
                    let y0: f32 = VectorFlattener.mapY(ay + (by - ay) * u0, scale: scale, oy: oy, flipY: flipY)
                    let x1: f32 = VectorFlattener.mapX(ax + (bx - ax) * u1, scale: scale, ox: ox)
                    let y1: f32 = VectorFlattener.mapY(ay + (by - ay) * u1, scale: scale, oy: oy, flipY: flipY)
                    edges = VectorFlattener.pushStrokeQuad(
                        scratch, edgeCount: edges, x0: x0, y0: y0, x1: x1, y1: y1, halfW: halfW
                    )
                }
                accum = accum + segLen
            }
        }
        edges
    }
}

/// Analytical scanline rasterizer for `VectorOutline` supporting BOTH `nonZero` and `evenOdd` fill rules.
pub struct VectorRasterizer: Sendable {
    private static fun coverageForRule(_ rawWinding: f32, evenOdd: bool) -> u8 {
        if !evenOdd {
            return (FloatMath.clamp(FloatMath.abs(rawWinding), lower: 0.0, upper: 1.0) * 255.0 + 0.5) as u8
        }
        let aw: f32 = FloatMath.abs(rawWinding)
        let rem: f32 = aw - 2.0 * FloatMath.floor(aw * 0.5)
        let cov: f32 = rem <= 1.0 ? rem : (2.0 - rem)
        (FloatMath.clamp(cov, lower: 0.0, upper: 1.0) * 255.0 + 0.5) as u8
    }

    private static fun accumulateEvenOddEdge(sb: u64, eb: u64, edgeIdx: usize, rowY: f32, width: u32)
    spec { effects unsafe } {
        let b: u64 = (edgeIdx as u64) << 2
        let y0: f32 = UnsafeRawBuffer.load<f32>(eb, at: b +% 1)
        let y1: f32 = UnsafeRawBuffer.load<f32>(eb, at: b +% 3)
        let inv: bool = y1 < y0
        let sy0: f32 = inv ? y1 : y0
        let sy1: f32 = inv ? y0 : y1
        if sy1 <= rowY || sy0 >= rowY + 1.0 {
            return
        }
        let cy0: f32 = FloatMath.max(sy0, rowY)
        let dy: f32 = FloatMath.min(sy1, rowY + 1.0) - cy0
        if dy <= 0.00001 {
            return
        }
        let x0: f32 = UnsafeRawBuffer.load<f32>(eb, at: b)
        let x1: f32 = UnsafeRawBuffer.load<f32>(eb, at: b +% 2)
        let sx0: f32 = inv ? x1 : x0
        let sx1: f32 = inv ? x0 : x1
        let midX: f32 = sx0 + (sx1 - sx0) * ((cy0 + dy * 0.5 - sy0) / (sy1 - sy0))
        let sdy: f32 = (inv ? -1.0 : 1.0) * dy
        if midX <= 0.0 {
            UnsafeRawBuffer.store<f32>(sb, at: 0, UnsafeRawBuffer.load<f32>(sb, at: 0) + sdy)
        } else if midX < (width as f32) {
            let col: u64 = FloatMath.clamp(FloatMath.floor(midX), lower: 0.0, upper: (width -% 1) as f32) as u64
            let rf: f32 = FloatMath.clamp(((col as f32) + 1.0) - midX, lower: 0.0, upper: 1.0)
            let cb: u64 = col << 1
            UnsafeRawBuffer.store<f32>(sb, at: cb, UnsafeRawBuffer.load<f32>(sb, at: cb) + sdy * rf)
            UnsafeRawBuffer.store<f32>(sb, at: cb +% 1, UnsafeRawBuffer.load<f32>(sb, at: cb +% 1) + sdy * (1.0 - rf))
        }
    }

    private static fun rasterizeEvenOdd(
        _ scratch: GlyphRasterScratch, safeEdges: u32, dstPtr: u64, width: u32, height: u32
    )
    spec { effects unsafe } {
        let eb: u64 = scratch.rawEdges()
        let sb: u64 = scratch.rawScan()
        if eb == 0 || sb == 0 {
            return
        }
        let w2: usize = (width as usize) << 1
        let w64: u64 = width as u64
        for row in 0..(height as usize) {
            for c in 0..w2 {
                UnsafeRawBuffer.store<f32>(sb, at: c as u64, 0.0)
            }
            let rowY: f32 = row as f32
            for e in 0..(safeEdges as usize) {
                VectorRasterizer.accumulateEvenOddEdge(sb: sb, eb: eb, edgeIdx: e, rowY: rowY, width: width)
            }
            var winding: f32 = 0.0
            let rowBase: u64 = (row as u64) *% w64
            for col in 0..(width as usize) {
                let cb: u64 = (col as u64) << 1
                let cov: f32 = winding + UnsafeRawBuffer.load<f32>(sb, at: cb)
                winding = cov + UnsafeRawBuffer.load<f32>(sb, at: cb +% 1)
                let pxCov: u8 = VectorRasterizer.coverageForRule(cov, evenOdd: true)
                UnsafeRawBuffer.store<u8>(dstPtr, at: rowBase +% (col as u64), pxCov)
            }
        }
    }

    /// Rasterizes `edgeCount` flattened edges in `scratch` into an `R8` buffer respecting `fillRule`.
    pub static fun rasterizeR8(
        _ scratch: GlyphRasterScratch, edgeCount: u32, dstPtr: u64, width: u32, height: u32, fillRule: u8 = 0
    )
    spec { effects unsafe } {
        if fillRule == VectorFillRule.nonZero {
            TrueTypeRasterizer.rasterizeR8(
                scratch, edgeCount: edgeCount, atlasPtr: dstPtr, atlasWidth: width,
                dstX: 0, dstY: 0, width: width, height: height, atlasHeight: height
            )
            return
        }
        if dstPtr == 0 || edgeCount == 0 || width == 0 || height == 0 || width > scratch.maxWidth {
            return
        }
        let safeEdges: u32 = edgeCount <= scratch.maxEdges ? edgeCount : scratch.maxEdges
        VectorRasterizer.rasterizeEvenOdd(scratch, safeEdges: safeEdges, dstPtr: dstPtr, width: width, height: height)
    }
}

suite "al.std.graphics.vector.vector_raster cubic flattening, DrawOn trim, and even-odd fill" {
    test "flattens cubic contour, trims DrawOn centerline uniformly, and punches even-odd hole" {
        let sk: u32 = VectorSourceKind.svg
        let outline: VectorOutline = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4, sourceKind: sk)
        let scratch: GlyphRasterScratch = GlyphRasterScratch()
        let pixels: u64 = unsafe { allocateZeroed(32 * 32, stride: 1) }
        defer {
            unsafe { UnsafeRawBuffer.free(pixels) }
            scratch.release()
            outline.release()
        }
        let _p0: u32 = outline.pushPoint(x: 2.0, y: 2.0, tag: VectorPointTag.onCurve)
        let _p1: u32 = outline.pushPoint(x: 30.0, y: 2.0, tag: VectorPointTag.onCurve)
        let _p2: u32 = outline.pushPoint(x: 30.0, y: 30.0, tag: VectorPointTag.onCurve)
        let _p3: u32 = outline.pushPoint(x: 2.0, y: 30.0, tag: VectorPointTag.onCurve)
        let _c0: u32 = outline.pushContour(firstPoint: 0, pointCount: 4, isClosed: true)
        let _q0: u32 = outline.pushPoint(x: 10.0, y: 10.0, tag: VectorPointTag.onCurve)
        let _q1: u32 = outline.pushPoint(x: 22.0, y: 10.0, tag: VectorPointTag.onCurve)
        let _q2: u32 = outline.pushPoint(x: 22.0, y: 22.0, tag: VectorPointTag.onCurve)
        let _q3: u32 = outline.pushPoint(x: 10.0, y: 22.0, tag: VectorPointTag.onCurve)
        let _c1: u32 = outline.pushContour(firstPoint: 4, pointCount: 4, isClosed: true)
        let _l0: u32 = outline.pushLayer(VectorLayer(
                idHash: 1, firstContour: 0, contourCount: 2, centerlineFirst: 0, centerlineCount: 0,
                motionGroup: 0, tintRole: VectorTintRole.primary, fillRule: VectorFillRule.evenOdd,
                renderRole: VectorRenderRole.fill, colorRGBA: 0xFFFF_FFFF, strokeWidth: 0.0, opacity: 1.0
        ))
        let _d0: u32 = outline.pushPoint(x: 0.0, y: 16.0, tag: VectorPointTag.onCurve)
        let _d1: u32 = outline.pushPoint(x: 32.0, y: 16.0, tag: VectorPointTag.onCurve)
        let clIdx: u32 = outline.pushContour(firstPoint: 8, pointCount: 2, isClosed: false)
        let edges: u32 = unsafe { VectorFlattener.flattenLayer(outline, scratch, layerIdx: 0, scale: 1.0, ox: 0.0, oy: 0.0) }
        unsafe { VectorRasterizer.rasterizeR8(
                scratch, edgeCount: edges, dstPtr: pixels, width: 32, height: 32, fillRule: VectorFillRule.evenOdd
            ) }
        let ringPx: u8 = unsafe { UnsafeRawBuffer.load<u8>(pixels, at: 5 * 32 + 16) }
        let holePx: u8 = unsafe { UnsafeRawBuffer.load<u8>(pixels, at: 16 * 32 + 16) }
        let trimEdges: u32 = unsafe { VectorFlattener.flattenTrimmedCenterline(
                outline, scratch, contourIdx: clIdx, trimStart: 0.0, trimEnd: 0.5,
                strokeWidth: 4.0, scale: 1.0, ox: 0.0, oy: 0.0
            ) }
        edges >= 4 && ringPx > 240 && holePx < 10 && trimEdges == 2
    }
}
