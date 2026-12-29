/// Hardened SVG 1.1 importer (`al.std.graphics.vector.svg`) built directly on the shared `Simd16<u8>` flat-tape
/// `al.std.markup.{parser,document,tape}` XML/HTML/SVG engine (ported from `AemiXML` + `AemiHTML`).
///
/// Automatically inherits:
/// - **XXE-proof XML 1.0 §2.2 parsing** (refuses entity expansion, rejects illegal UTF-8/C0/surrogates,
///   supports entity-decoded attribute values, comments, CDATA, and skipped `<!DOCTYPE svg>`).
/// - **Zero-object flat tape traversal** with `<svg viewBox>`, hierarchical `<g id transform fill stroke
///   fill-rule opacity data-motion-group>`, `<path d="...">` (`M/L/H/V/C/S/Q/T/A/Z`), `<rect>`,
///   `<circle>`, `<ellipse>`, `<line>`, `<polyline>`, `<polygon>` -> unified `VectorOutline`.
///
/// ```al
/// let src: Span<u8> = #"<svg viewBox="0 0 100 100"><circle cx="50" cy="50" r="10"/></svg>"#
/// let out = VectorOutline(maxPoints: 64, maxContours: 8, maxLayers: 4, sourceKind: VectorSourceKind.svg)
/// let parsed: bool = unsafe { SVGImporter.parseBytes(src.rawPtr as u64, length: src.count as u64, into: out) }
/// parsed && out.contourCount() >= 1
/// ```
proven mod al.std.graphics.vector.svg

use al.std.graphics.vector.svg_math
use al.std.graphics.vector.svg_path
use al.std.graphics.vector.svg_shapes
use al.std.graphics.vector.vector_outline
use al.std.graphics.vector.vector_types
use al.std.math.float_math
use al.std.text.markup.document
use al.std.text.markup.parser
use al.std.text.markup.tape
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Inherited SVG group graphics state pushed/popped on `<g>` / `</g>` tape tokens.
struct SVGGroupState {
    let transform: SVGMatrix
    let idHash: u64
    let fillColor: u32
    let strokeColor: u32
    let strokeWidth: f32
    let opacity: f32
    let fillRule: u8
    let motionGroup: u16
}

/// Flat 128-level stack of `SVGGroupState` stored in `128 * 16` `u32` slots (`8 KiB`), matching
/// `MarkupOptions.svg().maxDepth`.
struct SVGStateStack {
    let buf: u64

    fun storeAt(depth: usize, _ st: SVGGroupState)
    spec { effects unsafe } {
        if self.buf == 0 || depth >= 128 {
            return
        }
        let b: u64 = (depth as u64) *% 16
        var bf: *f32 = self.buf
        var bu: *u32 = self.buf
        bf[b] = st.transform.a
        bf[b +% 1] = st.transform.b
        bf[b +% 2] = st.transform.c
        bf[b +% 3] = st.transform.d
        bf[b +% 4] = st.transform.e
        bf[b +% 5] = st.transform.f
        bu[b +% 6] = (st.idHash & 0xFFFF_FFFF) as u32
        bu[b +% 7] = (st.idHash >> 32) as u32
        bu[b +% 8] = st.fillColor
        bu[b +% 9] = st.strokeColor
        bf[b +% 10] = st.strokeWidth
        bf[b +% 11] = st.opacity
        bu[b +% 12] = ((st.motionGroup as u32) << 8) | (st.fillRule as u32)
    }

    fun loadAt(depth: usize) -> SVGGroupState
    spec { effects unsafe } {
        let d: usize = depth < 128 ? depth : 127
        let b: u64 = (d as u64) *% 16
        let bf: *f32 = self.buf
        let bu: *u32 = self.buf
        let meta: u32 = bu[b +% 12]
        SVGGroupState(
            transform: SVGMatrix(
                a: bf[b], b: bf[b +% 1], c: bf[b +% 2], d: bf[b +% 3], e: bf[b +% 4], f: bf[b +% 5]
            ),
            idHash: (bu[b +% 6] as u64) | ((bu[b +% 7] as u64) << 32),
            fillColor: bu[b +% 8],
            strokeColor: bu[b +% 9],
            strokeWidth: bf[b +% 10],
            opacity: bf[b +% 11],
            fillRule: (meta & 0xFF) as u8,
            motionGroup: ((meta >> 8) & 0xFFFF) as u16
        )
    }
}

/// `al` SVG 1.1 importer compiling `MarkupDocument` flat tapes into layered `VectorOutline` trees.
pub struct SVGImporter: Sendable {
    private static fun attrFloat(_ doc: MarkupDocument, tok: u32, _ name: Str, fallback: f32) -> f32
    spec { effects unsafe } {
        let val: u64 = doc.findAttributeValue(tokenIdx: tok, name)
        if val == 0 {
            return fallback
        }
        let ptr: u64 = doc.rangeBuffer(val)
        var p = MarkupTapeSlot.low(val) as u64
        let end: u64 = p +% (MarkupTapeSlot.rangeLength(val) as u64)
        var ok = false
        let v: f32 = SVGScanner.parseFloat(ptr, &p, end: end, &ok)
        ok ? v : fallback
    }

    private static fun attrColor(_ doc: MarkupDocument, tok: u32, _ name: Str, fallback: u32) -> u32
    spec { effects unsafe } {
        let val: u64 = doc.findAttributeValue(tokenIdx: tok, name)
        if val == 0 {
            return fallback
        }
        let ptr: u64 = doc.rangeBuffer(val)
        let s = MarkupTapeSlot.low(val) as u64
        SVGAttrParser.parseColor(ptr, start: s, end: s +% (MarkupTapeSlot.rangeLength(val) as u64), fallback: fallback)
    }

    private static fun inheritState(_ doc: MarkupDocument, tok: u32, parent: SVGGroupState) -> SVGGroupState
    spec { effects unsafe } {
        let xfVal: u64 = doc.findAttributeValue(tokenIdx: tok, "transform")
        let xf: SVGMatrix = xfVal != 0
        ? parent.transform.concat(SVGAttrParser.parseTransform(
                doc.rangeBuffer(xfVal), start: MarkupTapeSlot.low(xfVal) as u64,
                end: (MarkupTapeSlot.low(xfVal) as u64) +% (MarkupTapeSlot.rangeLength(xfVal) as u64)
        ))
        : parent.transform
        let idVal: u64 = doc.findAttributeValue(tokenIdx: tok, "id")
        let idH: u64 = idVal != 0
        ? VectorHash.raw64(
            doc.rangeBuffer(idVal), offset: MarkupTapeSlot.low(idVal) as u64, length: MarkupTapeSlot.rangeLength(idVal) as u64
        )
        : parent.idHash
        let frVal: u64 = doc.findAttributeValue(tokenIdx: tok, "fill-rule")
        let fr: u8 = frVal != 0
        ? (doc.rangeEquals(frVal, "evenodd") ? VectorFillRule.evenOdd : VectorFillRule.nonZero)
        : parent.fillRule
        let rawOp: f32 = SVGImporter.attrFloat(doc, tok: tok, "opacity", fallback: 1.0)
        let op: f32 = FloatMath.clamp(rawOp, lower: 0.0, upper: 1.0)
        let sw: f32 = SVGImporter.attrFloat(doc, tok: tok, "stroke-width", fallback: parent.strokeWidth)
        let mg: f32 = SVGImporter.attrFloat(doc, tok: tok, "data-motion-group", fallback: parent.motionGroup as f32)
        SVGGroupState(
            transform: xf, idHash: idH,
            fillColor: SVGImporter.attrColor(doc, tok: tok, "fill", fallback: parent.fillColor),
            strokeColor: SVGImporter.attrColor(doc, tok: tok, "stroke", fallback: parent.strokeColor),
            strokeWidth: FloatMath.max(sw, 0.0), opacity: parent.opacity * op, fillRule: fr,
            motionGroup: FloatMath.clamp(mg, lower: 0.0, upper: 65_535.0) as u16
        )
    }

    private static fun parseViewBox(_ doc: MarkupDocument, tok: u32, into out: VectorOutline)
    spec { effects unsafe } {
        let vb: u64 = doc.findAttributeValue(tokenIdx: tok, "viewBox")
        if vb != 0 {
            let ptr: u64 = doc.rangeBuffer(vb)
            var p = MarkupTapeSlot.low(vb) as u64
            let e: u64 = p +% (MarkupTapeSlot.rangeLength(vb) as u64)
            var o0 = false
            var o1 = false
            var o2 = false
            var o3 = false
            let x: f32 = SVGScanner.parseFloat(ptr, &p, end: e, &o0)
            let y: f32 = SVGScanner.parseFloat(ptr, &p, end: e, &o1)
            let w: f32 = SVGScanner.parseFloat(ptr, &p, end: e, &o2)
            let h: f32 = SVGScanner.parseFloat(ptr, &p, end: e, &o3)
            if o0 && o1 && o2 && o3 && w > 0.0 && h > 0.0 {
                out.setMetrics(VectorMetrics(
                        minX: x, minY: y, maxX: x + w, maxY: y + h,
                        unitsPerEm: FloatMath.max(w, h), advanceWidth: w, baselineY: y + h, yUp: false
                ))
                return
            }
        }
        let w: f32 = SVGImporter.attrFloat(doc, tok: tok, "width", fallback: 100.0)
        let h: f32 = SVGImporter.attrFloat(doc, tok: tok, "height", fallback: 100.0)
        out.setMetrics(VectorMetrics(
                minX: 0.0, minY: 0.0, maxX: w, maxY: h,
                unitsPerEm: FloatMath.max(w, h), advanceWidth: w, baselineY: h, yUp: false
        ))
    }

    private static fun emitPrimitive(_ doc: MarkupDocument, tok: u32, nameSlot: u64, xf: SVGMatrix, into out: VectorOutline)
    spec { effects unsafe } {
        if doc.rangeEquals(nameSlot, "path") {
            let dVal: u64 = doc.findAttributeValue(tokenIdx: tok, "d")
            if dVal != 0 {
                let s = MarkupTapeSlot.low(dVal) as u64
                let _n: u32 = SVGPathParser.parseData(
                    doc.rangeBuffer(dVal), start: s, end: s +% (MarkupTapeSlot.rangeLength(dVal) as u64),
                    transform: xf, into: out
                )
            }
            return
        }
        if doc.rangeEquals(nameSlot, "rect") {
            SVGShapes.emitRect(
                out, xf,
                x: SVGImporter.attrFloat(doc, tok: tok, "x", fallback: 0.0),
                y: SVGImporter.attrFloat(doc, tok: tok, "y", fallback: 0.0),
                w: SVGImporter.attrFloat(doc, tok: tok, "width", fallback: 0.0),
                h: SVGImporter.attrFloat(doc, tok: tok, "height", fallback: 0.0)
            )
            return
        }
        if doc.rangeEquals(nameSlot, "circle") || doc.rangeEquals(nameSlot, "ellipse") {
            let r: f32 = SVGImporter.attrFloat(doc, tok: tok, "r", fallback: 0.0)
            SVGShapes.emitEllipse(
                out, xf,
                cx: SVGImporter.attrFloat(doc, tok: tok, "cx", fallback: 0.0),
                cy: SVGImporter.attrFloat(doc, tok: tok, "cy", fallback: 0.0),
                rx: SVGImporter.attrFloat(doc, tok: tok, "rx", fallback: r),
                ry: SVGImporter.attrFloat(doc, tok: tok, "ry", fallback: r)
            )
            return
        }
        if doc.rangeEquals(nameSlot, "line") {
            let c0: u32 = out.pointCount()
            SVGShapes.pushPt(
                out, xf, x: SVGImporter.attrFloat(doc, tok: tok, "x1", fallback: 0.0),
                y: SVGImporter.attrFloat(doc, tok: tok, "y1", fallback: 0.0), tag: VectorPointTag.onCurve
            )
            SVGShapes.pushPt(
                out, xf, x: SVGImporter.attrFloat(doc, tok: tok, "x2", fallback: 0.0),
                y: SVGImporter.attrFloat(doc, tok: tok, "y2", fallback: 0.0), tag: VectorPointTag.onCurve
            )
            let _c: u32 = out.pushContour(firstPoint: c0, pointCount: 2, isClosed: false)
            return
        }
        let isPoly: bool = doc.rangeEquals(nameSlot, "polygon")
        if isPoly || doc.rangeEquals(nameSlot, "polyline") {
            let pts: u64 = doc.findAttributeValue(tokenIdx: tok, "points")
            if pts != 0 {
                let s = MarkupTapeSlot.low(pts) as u64
                SVGShapes.emitPoly(
                    doc.rangeBuffer(pts), start: s, end: s +% (MarkupTapeSlot.rangeLength(pts) as u64),
                    out, xf, closed: isPoly
                )
            }
        }
    }

    private static fun pushLayerForShape(firstC: u32, st: SVGGroupState, into out: VectorOutline) {
        let added: u32 = out.contourCount() -% firstC
        if added == 0 {
            return
        }
        let strokeOnly: bool = st.fillColor == 0 && st.strokeColor != 0
        let role: u8 = strokeOnly
        ? VectorRenderRole.drawOnCenterline
        : (st.strokeColor != 0 ? VectorRenderRole.fillAndStroke : VectorRenderRole.fill)
        let _li: u32 = out.pushLayer(VectorLayer(
                idHash: st.idHash != 0 ? st.idHash : ((out.layerCount() as u64) +% 1),
                firstContour: firstC, contourCount: added,
                centerlineFirst: strokeOnly ? firstC : 0, centerlineCount: strokeOnly ? added : 0,
                motionGroup: st.motionGroup, tintRole: VectorTintRole.customRGBA, fillRule: st.fillRule,
                renderRole: role, colorRGBA: strokeOnly ? st.strokeColor : st.fillColor,
                strokeWidth: st.strokeWidth, opacity: st.opacity
        ))
    }

    /// Compiles an already-parsed `MarkupDocument` (XML/SVG/HTML flat tape) into `dest` (`VectorOutline`).
    pub static fun importDocument(_ doc: MarkupDocument, into dest: VectorOutline) -> bool {
        dest.clear()
        var stackBuf = Span<u32>(stack: 2048)
        let stack = SVGStateStack(buf: unsafe { stackBuf.rawPtr as u64 })
        unsafe { stack.storeAt(0, SVGGroupState(
                    transform: SVGMatrix.identity(), idHash: 0, fillColor: 0x0000_00FF, strokeColor: 0,
                    strokeWidth: 1.0, opacity: 1.0, fillRule: VectorFillRule.nonZero, motionGroup: 0
            )) }
        var trueDepth: usize = 0
        let totalSlots: u32 = doc.slotCount()
        var tok: u32 = 0
        while tok < totalSlots limit 65_536 {
            let tag: u8 = MarkupTapeSlot.tag(doc.slot(tok))
            let curIdx: usize = trueDepth < 128 ? trueDepth : 127
            if tag == MarkupTag.startElement() {
                let nameSlot: u64 = doc.elementNameSlot(tok)
                if doc.rangeEquals(nameSlot, "svg") {
                    unsafe { SVGImporter.parseViewBox(doc, tok: tok, into: dest) }
                } else if doc.rangeEquals(nameSlot, "g") {
                    let nextSt: SVGGroupState = unsafe { SVGImporter.inheritState(doc, tok: tok, parent: stack.loadAt(curIdx)) }
                    trueDepth +%= 1
                    if trueDepth < 128 {
                        unsafe { stack.storeAt(trueDepth, nextSt) }
                    }
                } else {
                    let local: SVGGroupState = unsafe { SVGImporter.inheritState(doc, tok: tok, parent: stack.loadAt(curIdx)) }
                    let firstC: u32 = dest.contourCount()
                    unsafe { SVGImporter.emitPrimitive(doc, tok: tok, nameSlot: nameSlot, xf: local.transform, into: dest) }
                    SVGImporter.pushLayerForShape(firstC: firstC, st: local, into: dest)
                }
            } else if tag == MarkupTag.endElement() {
                if doc.rangeEquals(doc.elementNameSlot(tok), "g") && trueDepth > 0 {
                    trueDepth -= 1
                }
            }
            let nextTok: u32 = doc.nextToken(tok)
            if nextTok <= tok {
                break
            }
            tok = nextTok
        }
        dest.layerCount() > 0
    }

    /// Parses untrusted SVG UTF-8 bytes via `MarkupParser` (`MarkupOptions.svg()`) into `dest`.
    pub static fun parseBytes(_ ptr: u64, length: u64, into dest: VectorOutline) -> bool
    spec { effects unsafe } {
        let doc: MarkupDocument = do {
            try MarkupParser.parseBytes(ptr, length: length, options: MarkupOptions.svg())
        } catch _ { return false }
        SVGImporter.importDocument(doc, into: dest)
    }

    /// Parses a static UTF-8 `Str` SVG document via `MarkupParser` into `dest`.
    pub static fun parseString(_ svg: Str, into dest: VectorOutline) -> bool {
        let doc: MarkupDocument = do {
            try MarkupParser.parseString(svg, options: MarkupOptions.svg())
        } catch _ { return false }
        SVGImporter.importDocument(doc, into: dest)
    }

    /// Safe zero-ceremony `Span<u8>` SVG parser into `dest` (no raw pointer cast needed by caller).
    pub static fun parseSpan(_ svg: Span<u8>, into dest: VectorOutline) -> bool {
        unsafe { SVGImporter.parseBytes(svg.rawPtr as u64, length: svg.count as u64, into: dest) }
    }
}

/// Zero-allocation SVG 1.1 `TextOutputStream` emitter (`<svg>` framing, attribute-escaped `<path>`, and outline summaries).
pub struct SVGWriter: Sendable {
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

    private static fun appendEscaped(_ val: Span<u8>, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..val.count {
            let rep: Span<u8> = SVGWriter.xmlAttrEscape(val[i])
            if rep.count > 0 {
                for k in 0..rep.count {
                    guard p < dst.count else { return dst.count +% 1 }
                    dst[p] = rep[k]
                    p +%= 1
                }
            } else {
                guard p < dst.count else { return dst.count +% 1 }
                dst[p] = val[i]
                p +%= 1
            }
        }
        p
    }

    /// Streams `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 <w> <h>">\n` straight into any `TextOutputStream` (`0` allocs).
    pub static fun writeSvgHeader(to out: inout some TextOutputStream, width: f32, height: f32) -> bool
    spec { effects no_alloc, no_recursion } {
        var wb = Span<u8>(stack: 32)
        var hb = Span<u8>(stack: 32)
        let wn: usize = StringFmt.formatFixed(width as f64, decimals: 2, &wb)
        let hn: usize = StringFmt.formatFixed(height as f64, decimals: 2, &hb)
        out.write(text: b"<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 ")
            && out.write(text: wb[0..wn]) && out.write(text: b" ") && out.write(text: hb[0..hn])
            && out.write(text: b"\">\n")
    }

    /// Streams closing `</svg>\n` straight into any `TextOutputStream` (`0` allocs).
    pub static fun writeSvgFooter(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } { out.write(text: b"</svg>\n") }

    /// Streams `<path d="..." fill="..."/>\n` with XML attribute escaping straight into any `TextOutputStream` (`0` allocs).
    pub static fun writePath(to out: inout some TextOutputStream, d: Span<u8>, fill: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        var db = Span<u8>(stack: 256)
        var fb = Span<u8>(stack: 128)
        let dn: usize = SVGWriter.appendEscaped(d, &db, at: 0)
        let fnLen: usize = SVGWriter.appendEscaped(fill, &fb, at: 0)
        guard dn <= db.count, fnLen <= fb.count else { return false }
        out.write(text: b"<path d=\"") && out.write(text: db[0..dn])
            && out.write(text: b"\" fill=\"") && out.write(text: fb[0..fnLen])
            && out.write(text: b"\"/>\n")
    }

    /// Streams `"SVGOutline(layers=<L>, contours=<C>, points=<P>)"` straight into any `TextOutputStream` (`0` allocs).
    pub static fun writeSummary(to out: inout some TextOutputStream, _ outline: VectorOutline) -> bool {
        var lb = Span<u8>(stack: 16)
        var cb = Span<u8>(stack: 16)
        var pb = Span<u8>(stack: 16)
        let ln: usize = TextFormatBuf.formatU64(outline.layerCount() as u64, into: &lb)
        let cn: usize = TextFormatBuf.formatU64(outline.contourCount() as u64, into: &cb)
        let pn: usize = TextFormatBuf.formatU64(outline.pointCount() as u64, into: &pb)
        out.write(text: b"SVGOutline(layers=") && out.write(text: lb[0..ln])
            && out.write(text: b", contours=") && out.write(text: cb[0..cn])
            && out.write(text: b", points=") && out.write(text: pb[0..pn])
            && out.write(text: b")")
    }

    /// Formats an outline summary into an owned `String`.
    pub static fun summaryString(_ outline: VectorOutline) -> String {
        var s = String(capacity: 64)
        _ = SVGWriter.writeSummary(to: &s, outline)
        s
    }
}

suite "al.std.graphics.vector.svg SVG 1.1 importer on SIMD flat-tape al.std.markup" {
    test "imports viewBox, grouped layers with idHash, transforms, fill-rule, shapes, and path M/L/C/Q/A/Z" {
        let svgDoc: Span<u8> = """
            <svg viewBox="0 0 100 100">
              <g id="ring" transform="translate(10,5)" fill="#0A84FF" fill-rule="evenodd">
                <path d="M0,0L40,0A20,20 0 0,1 60,20Q60,40 40,40C20,40 0,30 0,0Z"/>
              </g>
              <g id="check" fill="none" stroke="#30D158" stroke-width="4" data-motion-group="2">
                <polyline points="20,50 80,28"/>
              </g>
              <circle id="dot" cx="50" cy="50" r="8"/>
            </svg>
            """
        let sk: u32 = VectorSourceKind.svg
        let out = VectorOutline(maxPoints: 512, maxContours: 16, maxLayers: 8, sourceKind: sk)
        let ok: bool = unsafe { SVGImporter.parseBytes(svgDoc.rawPtr as u64, length: svgDoc.count as u64, into: out) }
        let ringIdx: u32 = out.findLayerByHash(VectorHash.str64("ring"))
        let checkIdx: u32 = out.findLayerByHash(VectorHash.str64("check"))
        let dotIdx: u32 = out.findLayerByHash(VectorHash.str64("dot"))
        expect(ok)
        expect(out.layerCount() == 3)
        expect(ringIdx == 0)
        expect(checkIdx == 1)
        expect(dotIdx == 2)
        expect(out.layer(ringIdx).fillRule == VectorFillRule.evenOdd)
        expect(out.layer(ringIdx).colorRGBA == 0x0A84_FFFF)
        expect(out.layer(checkIdx).renderRole == VectorRenderRole.drawOnCenterline)
        expect(out.layer(checkIdx).motionGroup == 2)
        expect(out.layer(checkIdx).centerlineCount == 1)
        expect(FloatMath.isApproximatelyEqual(out.pointX(0), 10.0, tolerance: 0.001))
        expect(FloatMath.isApproximatelyEqual(out.pointY(0), 5.0, tolerance: 0.001))
    }
}
