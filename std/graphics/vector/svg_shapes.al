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
use al.std.text.string_fmt
use al.std.text.text_stream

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

    private static fun xmlAttrEscape(_ b: u8) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        switch b {
            case '&' { b"&amp;" }
            case '<' { b"&lt;" }
            case '>' { b"&gt;" }
            case '"' { b"&quot;" }
            case '\'' { b"&#39;" }
            default { b"" }
        }
    }

    private static fun appendBytes(_ src: Span<u8>, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..src.count {
            if p >= dst.count { return dst.count +% 1 }
            dst[p] = src[i]
            p +%= 1
        }
        p
    }

    private static fun appendF32Attr(_ prefix: Span<u8>, _ val: f32, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = SVGShapes.appendBytes(prefix, &dst, at: pos)
        guard p <= dst.count else { return dst.count +% 1 }
        var fb = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(val as f64, decimals: 2, &fb)
        p = SVGShapes.appendBytes(fb[0..n], &dst, at: p)
        SVGShapes.appendBytes(b"\"", &dst, at: p)
    }

    private static fun appendEscapedAttr(_ prefix: Span<u8>, _ val: Span<u8>, _ suffix: Span<u8>, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = SVGShapes.appendBytes(prefix, &dst, at: pos)
        guard p <= dst.count else { return dst.count +% 1 }
        for i in 0..val.count {
            let rep: Span<u8> = SVGShapes.xmlAttrEscape(val[i])
            if rep.count > 0 {
                p = SVGShapes.appendBytes(rep, &dst, at: p)
            } else {
                guard p < dst.count else { return dst.count +% 1 }
                dst[p] = val[i]
                p +%= 1
            }
            guard p <= dst.count else { return dst.count +% 1 }
        }
        SVGShapes.appendBytes(suffix, &dst, at: p)
    }

    /// Streams `<rect x="..." y="..." width="..." height="..." fill="..."/>\n` straight into any `TextOutputStream` (`0` allocs).
    pub static fun writeRect(to out: inout some TextOutputStream, x: f32, y: f32, width: f32, height: f32, fill: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 256)
        var p: usize = SVGShapes.appendBytes(b"<rect", &buf, at: 0)
        p = SVGShapes.appendF32Attr(b" x=\"", x, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" y=\"", y, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" width=\"", width, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" height=\"", height, &buf, at: p)
        p = SVGShapes.appendEscapedAttr(b" fill=\"", fill, b"\"/>\n", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Streams `<circle cx="..." cy="..." r="..." fill="..."/>\n` straight into any `TextOutputStream` (`0` allocs).
    pub static fun writeCircle(to out: inout some TextOutputStream, cx: f32, cy: f32, r: f32, fill: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 256)
        var p: usize = SVGShapes.appendBytes(b"<circle", &buf, at: 0)
        p = SVGShapes.appendF32Attr(b" cx=\"", cx, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" cy=\"", cy, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" r=\"", r, &buf, at: p)
        p = SVGShapes.appendEscapedAttr(b" fill=\"", fill, b"\"/>\n", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Streams `<ellipse cx="..." cy="..." rx="..." ry="..." fill="..."/>\n` straight into any `TextOutputStream` (`0` allocs).
    pub static fun writeEllipse(to out: inout some TextOutputStream, cx: f32, cy: f32, rx: f32, ry: f32, fill: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 256)
        var p: usize = SVGShapes.appendBytes(b"<ellipse", &buf, at: 0)
        p = SVGShapes.appendF32Attr(b" cx=\"", cx, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" cy=\"", cy, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" rx=\"", rx, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" ry=\"", ry, &buf, at: p)
        p = SVGShapes.appendEscapedAttr(b" fill=\"", fill, b"\"/>\n", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Streams `<line x1="..." y1="..." x2="..." y2="..." stroke="..." stroke-width="..."/>\n` into any `TextOutputStream` (`0` allocs).
    pub static fun writeLine(
        to out: inout some TextOutputStream, x1: f32, y1: f32, x2: f32, y2: f32, stroke: Span<u8>, strokeWidth: f32 = 1.0
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 256)
        var p: usize = SVGShapes.appendBytes(b"<line", &buf, at: 0)
        p = SVGShapes.appendF32Attr(b" x1=\"", x1, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" y1=\"", y1, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" x2=\"", x2, &buf, at: p)
        p = SVGShapes.appendF32Attr(b" y2=\"", y2, &buf, at: p)
        p = SVGShapes.appendEscapedAttr(b" stroke=\"", stroke, b"\"", &buf, at: p)
        p = SVGShapes.appendF32Attr(b" stroke-width=\"", strokeWidth, &buf, at: p)
        p = SVGShapes.appendBytes(b"/>\n", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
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
