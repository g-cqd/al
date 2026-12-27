/// SVG basic shape contour emitters (`rect`, `circle`, `ellipse`, `line`, `polyline`, `polygon`)
/// (`al.std.graphics.vector.svg_shapes`) feeding `VectorOutline`.
///
/// ```al
/// let out = VectorOutline(maxPoints: 32, maxContours: 4, maxLayers: 2)
/// SVGShapes.emitRect(out, SVGMatrix.identity(), x: 0.0, y: 0.0, w: 20.0, h: 10.0)
/// out.contourCount() == 1 && out.pointCount() == 4
/// ```
proven mod al.std.graphics.vector.svg_shapes

use al.std.graphics.vector.svg_math
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types

/// SVG basic shape contour emitters (`rect`, `circle`, `ellipse`, `line`, `polyline`, `polygon`).
pub struct SVGShapes: Sendable {
    /// Appends a transformed point into `out`.
    pub static fun pushPt(_ out: VectorOutline, _ xf: SVGMatrix, x: f32, y: f32, tag: u8) {
        let _p: u32 = out.pushPoint(x: xf.mapX(x: x, y: y), y: xf.mapY(x: x, y: y), tag: tag)
    }

    /// Emits a 4-cubic closed ellipse contour (`rx`, `ry`) centered at `(cx, cy)`.
    pub static fun emitEllipse(_ out: VectorOutline, _ xf: SVGMatrix, cx: f32, cy: f32, rx: f32, ry: f32) {
        if rx <= 0.0 || ry <= 0.0 {
            return
        }
        let kx: f32 = rx * 0.5522848
        let ky: f32 = ry * 0.5522848
        let c0: u32 = out.pointCount()
        SVGShapes.pushPt(out, xf, x: cx + rx, y: cy, tag: VectorPointTag.onCurve)
        SVGShapes.pushPt(out, xf, x: cx + rx, y: cy + ky, tag: VectorPointTag.cubicControl)
        SVGShapes.pushPt(out, xf, x: cx + kx, y: cy + ry, tag: VectorPointTag.cubicControl)
        SVGShapes.pushPt(out, xf, x: cx, y: cy + ry, tag: VectorPointTag.onCurve)
        SVGShapes.pushPt(out, xf, x: cx - kx, y: cy + ry, tag: VectorPointTag.cubicControl)
        SVGShapes.pushPt(out, xf, x: cx - rx, y: cy + ky, tag: VectorPointTag.cubicControl)
        SVGShapes.pushPt(out, xf, x: cx - rx, y: cy, tag: VectorPointTag.onCurve)
        SVGShapes.pushPt(out, xf, x: cx - rx, y: cy - ky, tag: VectorPointTag.cubicControl)
        SVGShapes.pushPt(out, xf, x: cx - kx, y: cy - ry, tag: VectorPointTag.cubicControl)
        SVGShapes.pushPt(out, xf, x: cx, y: cy - ry, tag: VectorPointTag.onCurve)
        SVGShapes.pushPt(out, xf, x: cx + kx, y: cy - ry, tag: VectorPointTag.cubicControl)
        SVGShapes.pushPt(out, xf, x: cx + rx, y: cy - ky, tag: VectorPointTag.cubicControl)
        SVGShapes.pushPt(out, xf, x: cx + rx, y: cy, tag: VectorPointTag.onCurve)
        let _c: u32 = out.pushContour(firstPoint: c0, pointCount: out.pointCount() -% c0, isClosed: true)
    }

    /// Emits a closed rectangle contour `(x, y, w, h)`.
    pub static fun emitRect(_ out: VectorOutline, _ xf: SVGMatrix, x: f32, y: f32, w: f32, h: f32) {
        if w <= 0.0 || h <= 0.0 {
            return
        }
        let c0: u32 = out.pointCount()
        SVGShapes.pushPt(out, xf, x: x, y: y, tag: VectorPointTag.onCurve)
        SVGShapes.pushPt(out, xf, x: x + w, y: y, tag: VectorPointTag.onCurve)
        SVGShapes.pushPt(out, xf, x: x + w, y: y + h, tag: VectorPointTag.onCurve)
        SVGShapes.pushPt(out, xf, x: x, y: y + h, tag: VectorPointTag.onCurve)
        let _c: u32 = out.pushContour(firstPoint: c0, pointCount: 4, isClosed: true)
    }

    /// Emits an open (`polyline`) or closed (`polygon`) vertex list contour.
    pub static fun emitPoly(_ ptr: u64, start: u64, end: u64, _ out: VectorOutline, _ xf: SVGMatrix, closed: bool)
    spec { effects unsafe } {
        let c0: u32 = out.pointCount()
        var pos: u64 = start
        while pos < end limit 2048 {
            var okX = false
            var okY = false
            let x: f32 = SVGScanner.parseFloat(ptr, &pos, end: end, &okX)
            let y: f32 = SVGScanner.parseFloat(ptr, &pos, end: end, &okY)
            if !okX || !okY {
                break
            }
            SVGShapes.pushPt(out, xf, x: x, y: y, tag: VectorPointTag.onCurve)
        }
        let n: u32 = out.pointCount() -% c0
        if n >= 2 {
            let _c: u32 = out.pushContour(firstPoint: c0, pointCount: n, isClosed: closed)
        }
    }
}

suite "SVGShapes Rect, Ellipse & Polygon Contour Emitters" {
    test "emitRect and emitEllipse append expected closed contours and point counts" {
        let out = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4)
        let id = SVGMatrix.identity()
        SVGShapes.emitRect(out, id, x: 10.0, y: 20.0, w: 30.0, h: 40.0)
        SVGShapes.emitEllipse(out, id, cx: 50.0, cy: 50.0, rx: 10.0, ry: 20.0)
        expect(out.contourCount() == 2 && out.pointCount() == 17)
    }
}
