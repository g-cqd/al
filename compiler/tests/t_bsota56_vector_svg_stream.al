/// Wave 91 (`t1102` / `BSOTA-56 W91-B`): `TextOutputStream` Streaming & `TextOutputStreamable` Parity on
/// `std/graphics/vector/{vector_types,svg_shapes,svg}.al` (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_vector_svg_stream

use al.std.graphics.vector.svg
use al.std.graphics.vector.svg_shapes
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W91-B — Vector Types, SVGShapes & SVGWriter TextOutputStream Parity" {
    test "VectorMetrics, VectorContour & VectorLayer TextOutputStreamable match identically on TextSpanSink & String" {
        let m = VectorMetrics(minX: 0.0, minY: 0.0, maxX: 100.0, maxY: 50.5, unitsPerEm: 100.0, advanceWidth: 80.0, baselineY: 0.0, yUp: false)
        var mb = Span<u8>(stack: 96)
        var ms = TextSpanSink(buffer: mb)
        expect(m.write(to: &ms) && ms.written == b"VectorMetrics([0.00, 0.00, 100.00, 50.50], upem=100.00)")
        var mStr: String = m.toString()
        defer { mStr.release() }
        expect(mStr.utf8 == ms.written)

        let c = VectorContour(firstPoint: 4, pointCount: 12, isClosed: true, arcLength: 31.25)
        var cb = Span<u8>(stack: 96)
        var cs = TextSpanSink(buffer: cb)
        expect(c.write(to: &cs) && cs.written == b"VectorContour(first=4, pts=12, closed=true, len=31.25)")
        var cStr: String = c.toString()
        defer { cStr.release() }
        expect(cStr.utf8 == cs.written)

        let l = VectorLayer(
            idHash: 1, firstContour: 0, contourCount: 2, centerlineFirst: 0, centerlineCount: 0,
            motionGroup: 0, tintRole: VectorTintRole.customRGBA, fillRule: VectorFillRule.nonZero,
            renderRole: VectorRenderRole.fill, colorRGBA: 0x0A84_FFFF, strokeWidth: 0.0, opacity: 0.75
        )
        var lb = Span<u8>(stack: 96)
        var ls = TextSpanSink(buffer: lb)
        expect(l.write(to: &ls) && ls.written == b"VectorLayer(contours=0+2, rgba=0xa84ffff, op=0.75)")
        var lStr: String = l.toString()
        defer { lStr.release() }
        expect(lStr.utf8 == ls.written)
    }

    test "SVGShapes & SVGWriter stream identical SVG markup to TextSpanSink (0-alloc) & String and round-trip via SVGImporter" {
        var sb = Span<u8>(stack: 512)
        var sink = TextSpanSink(buffer: sb)
        expect(SVGWriter.writeSvgHeader(to: &sink, width: 100.0, height: 80.0))
        expect(SVGShapes.writeRect(to: &sink, x: 5.0, y: 10.0, width: 40.0, height: 20.0, fill: b"#0070F3"))
        expect(SVGShapes.writeCircle(to: &sink, cx: 50.0, cy: 40.0, r: 12.0, fill: b"#FF6B1A"))
        expect(SVGShapes.writeEllipse(to: &sink, cx: 70.0, cy: 40.0, rx: 8.0, ry: 4.0, fill: b"#30D158"))
        expect(SVGShapes.writeLine(to: &sink, x1: 0.0, y1: 0.0, x2: 100.0, y2: 80.0, stroke: b"#FFFFFF", strokeWidth: 2.0))
        expect(SVGWriter.writePath(to: &sink, d: b"M0,0L10,10Z", fill: b"#0A84FF"))
        expect(SVGWriter.writeSvgFooter(to: &sink))

        var strOut = String(capacity: 512)
        defer { strOut.release() }
        expect(SVGWriter.writeSvgHeader(to: &strOut, width: 100.0, height: 80.0))
        expect(SVGShapes.writeRect(to: &strOut, x: 5.0, y: 10.0, width: 40.0, height: 20.0, fill: b"#0070F3"))
        expect(SVGShapes.writeCircle(to: &strOut, cx: 50.0, cy: 40.0, r: 12.0, fill: b"#FF6B1A"))
        expect(SVGShapes.writeEllipse(to: &strOut, cx: 70.0, cy: 40.0, rx: 8.0, ry: 4.0, fill: b"#30D158"))
        expect(SVGShapes.writeLine(to: &strOut, x1: 0.0, y1: 0.0, x2: 100.0, y2: 80.0, stroke: b"#FFFFFF", strokeWidth: 2.0))
        expect(SVGWriter.writePath(to: &strOut, d: b"M0,0L10,10Z", fill: b"#0A84FF"))
        expect(SVGWriter.writeSvgFooter(to: &strOut))
        expect(sink.written == strOut.utf8)

        // Round-trip streamed SVG straight back through SVGImporter.parseSpan + SVGWriter.writeSummary!
        let outline = VectorOutline(maxPoints: 256, maxContours: 16, maxLayers: 8, sourceKind: VectorSourceKind.svg)
        defer { outline.release() }
        expect(SVGImporter.parseSpan(sink.written, into: outline) && outline.layerCount() == 5 && outline.contourCount() == 5)
        var sumBuf = Span<u8>(stack: 64)
        var sumSink = TextSpanSink(buffer: sumBuf)
        expect(SVGWriter.writeSummary(to: &sumSink, outline))
        var sumStr: String = SVGWriter.summaryString(outline)
        defer { sumStr.release() }
        expect(sumSink.written == sumStr.utf8 && sumStr.utf8 == b"SVGOutline(layers=5, contours=5, points=34)")
    }

    test "SVGShapes & SVGWriter escape XML attribute metacharacters (&, <, >, quotes) cleanly" {
        var eb = Span<u8>(stack: 128)
        var es = TextSpanSink(buffer: eb)
        expect(SVGShapes.writeRect(to: &es, x: 1.0, y: 2.0, width: 3.0, height: 4.0, fill: b"red\"<>&'"))
        expect(es.written == b"<rect x=\"1.00\" y=\"2.00\" width=\"3.00\" height=\"4.00\" fill=\"red&quot;&lt;&gt;&amp;&#39;\"/>\n")

        var pb = Span<u8>(stack: 128)
        var ps = TextSpanSink(buffer: pb)
        expect(SVGWriter.writePath(to: &ps, d: b"M0,0\"<script>", fill: b"a&b"))
        expect(ps.written == b"<path d=\"M0,0&quot;&lt;script&gt;\" fill=\"a&amp;b\"/>\n")
    }
}
