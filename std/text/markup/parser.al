// style:disable:file lint file_length -- multiline formatted
/// Unified flat-tape XML 1.0 & HTML5-subset parser (`al.std.text.markup.parser`) —
/// ported and improved from `AemiXML.XMLReader` + `AemiHTML.HTMLTokenizer` on `Simd16<u8>` `ByteScan`.
mod al.std.text.markup.parser

use al.std.text.markup.document
use al.std.text.markup.html_rules
use al.std.text.markup.lexer
use al.std.text.markup.tape
use al.std.text.scan

/// Internal XML/HTML tag, PI, comment, and CDATA readers for `MarkupParser`.
struct MarkupTagReader {
    static fun readPI(_ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64) throws(MarkupError)
    spec { effects unsafe } {
        let start: u64 = pos
        pos = pos +% 2
        let targetSlot: u64 = try MarkupLexer.readName(st, inout pos)
        let endIdx: u64 = st.findBytes(from: pos, "?>")
        if endIdx == 0xFFFF_FFFF_FFFF_FFFF {
            throw .unterminated(start as u32)
        }
        let _sp: bool = st.skipSpaces(inout pos)
        let dataStart: u64 = pos <= endIdx ? pos : endIdx
        pos = endIdx +% 2
        let tOff: u64 = TapeSlot.low(targetSlot) as u64
        let tLen: u64 = TapeSlot.rangeLength(targetSlot) as u64
        if st.opts.strictXML && MarkupCodec.eqLowerASCII(st.ptr, start: tOff, end: tOff +% tLen, "xml") {
            let atStart: bool = start == 0 || (start == 3 && st.matches(at: 0, "\u{FEFF}"))
            if !atStart || !MarkupCodec.eqBytes(st.ptr, start: tOff, end: tOff +% tLen, "xml") {
                throw .misplacedDeclaration(start as u32)
            }
            try MarkupLexer.validateXMLDecl(st, start: start, dataStart: dataStart, endIdx: endIdx)
        }
        let headerIdx: u32 = try doc.pushSlot(0)
        let _t: u32 = try doc.pushSlot(targetSlot)
        let dataSlot: u64 = TapeSlot.packRange(
            tag: MarkupTag.value(), offset: dataStart as u32, length: (endIdx -% dataStart) as u32, inScratch: false
        )
        let _d: u32 = try doc.pushSlot(dataSlot)
        doc.setSlot(at: headerIdx, TapeSlot.pack(tag: MarkupTag.processingInstruction(), aux: 0, low: doc.slotCount()))
    }

    static fun readCommentOrCData(_ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64) throws(MarkupError)
    spec { effects unsafe } {
        let start: u64 = pos
        if st.matches(at: pos, "<!--") {
            let endIdx: u64 = st.findBytes(from: pos +% 4, "--")
            if endIdx == 0xFFFF_FFFF_FFFF_FFFF {
                throw .unterminated(start as u32)
            }
            if endIdx +% 2 >= st.len || UnsafeRawBuffer.load<u8>(st.ptr, at: endIdx +% 2) != 62 {
                throw .expected(endIdx as u32)
            }
            let cLen: u32 = (endIdx -% (pos +% 4)) as u32
            let cSlot: u64 = TapeSlot.packRange(
                tag: MarkupTag.comment(), offset: (pos +% 4) as u32, length: cLen, inScratch: false
            )
            let _c: u32 = try doc.pushSlot(cSlot)
            pos = endIdx +% 3
            return
        }
        if st.opts.strictXML && st.depth() == 0 {
            throw .textOutsideRoot(start as u32)
        }
        let endIdx: u64 = st.findBytes(from: pos +% 9, "]]>")
        if endIdx == 0xFFFF_FFFF_FFFF_FFFF {
            throw .unterminated(start as u32)
        }
        let cdLen: u32 = (endIdx -% (pos +% 9)) as u32
        let cd: u64 = TapeSlot.packRange(
            tag: MarkupTag.cdata(), offset: (pos +% 9) as u32, length: cdLen, inScratch: false
        )
        let _s: u32 = try doc.pushSlot(cd)
        pos = endIdx +% 3
    }

    static fun readTextRun(_ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64) throws(MarkupError)
    spec { effects unsafe } {
        let tStart: u64 = pos
        pos = ByteScan.findByte(st.ptr, from: pos, to: st.len, needle: 60)
        if st.depth() == 0 && st.opts.strictXML {
            if ByteScan.skipSpaces(st.ptr, from: tStart, to: pos) < pos {
                throw .textOutsideRoot(tStart as u32)
            }
            return
        }
        if pos <= tStart {
            return
        }
        let tSlot: u64 = try MarkupLexer.decodeRange(
            st, doc, tag: MarkupTag.text(), start: tStart, end: pos, isAttr: false
        )
        let _t: u32 = try doc.pushSlot(tSlot)
    }

    static fun bomSkip(ptr: u64, len: u64) -> u64
    spec { effects unsafe } {
        (len >= 3 && UnsafeRawBuffer.load<u8>(ptr, at: 0) == 0xEF
            && UnsafeRawBuffer.load<u8>(ptr, at: 1) == 0xBB
            && UnsafeRawBuffer.load<u8>(ptr, at: 2) == 0xBF) ? 3 : 0
    }
}

/// Public entry points for parsing XML 1.0, SVG, and HTML5-subset documents onto a flat tape.
pub struct MarkupParser: Sendable {
    private static fun checkDuplicateAttr(
        _ st: MarkupParseState, _ doc: MarkupDocument, headerIdx: u32, attrCnt: u32, aName: u64
    ) throws(MarkupError)
    spec { effects unsafe } {
        if !st.opts.strictXML {
            return
        }
        let aStart: u64 = TapeSlot.low(aName) as u64
        let aEnd: u64 = aStart +% (TapeSlot.rangeLength(aName) as u64)
        for prev in 0..(attrCnt as usize) {
            if st.sameSlice(doc.slot(headerIdx +% 2 +% ((prev as u32) *% 2)), startB: aStart, endB: aEnd) {
                throw .duplicateAttribute(aStart as u32)
            }
        }
    }

    private static fun readOneAttr(
        _ st: MarkupParseState, _ doc: MarkupDocument, headerIdx: u32, attrCnt: u32, pos: inout u64
    ) throws(MarkupError)
    spec { effects unsafe } {
        let aName: u64 = try MarkupLexer.readName(st, inout pos)
        try MarkupParser.checkDuplicateAttr(st, doc, headerIdx: headerIdx, attrCnt: attrCnt, aName: aName)
        let _sp2: bool = st.skipSpaces(inout pos)
        let hasEq: bool = pos < st.len && UnsafeRawBuffer.load<u8>(st.ptr, at: pos) == 61
        var aVal: u64 = TapeSlot.packRange(tag: MarkupTag.value(), offset: pos as u32, length: 0, inScratch: false)
        if hasEq {
            pos = pos +% 1
            aVal = try MarkupLexer.readAttrValue(st, doc, inout pos)
        } else if st.opts.strictXML {
            throw .expected(pos as u32)
        }
        let _an: u32 = try doc.pushSlot(aName)
        let _av: u32 = try doc.pushSlot(aVal)
    }

    private static fun readStartAttrs(
        _ st: MarkupParseState, _ doc: MarkupDocument, headerIdx: u32, start: u64, pos: inout u64, selfClosing: inout bool
    ) throws(MarkupError) -> u32
    spec { effects unsafe } {
        var attrCnt: u32 = 0
        for pos < st.len limit 512 {
            let spaced: bool = st.skipSpaces(inout pos)
            if pos >= st.len {
                throw .unterminated(start as u32)
            }
            let b: u8 = UnsafeRawBuffer.load<u8>(st.ptr, at: pos)
            if b == 62 {
                pos = pos +% 1
                return attrCnt
            }
            if b == 47 && pos +% 1 < st.len && UnsafeRawBuffer.load<u8>(st.ptr, at: pos +% 1) == 62 {
                pos = pos +% 2
                selfClosing = true
                return attrCnt
            }
            if st.opts.strictXML && !spaced {
                throw .expected(pos as u32)
            }
            if attrCnt >= st.opts.maxAttributes || attrCnt >= 256 {
                throw .tooManyAttributes(pos as u32)
            }
            try MarkupParser.readOneAttr(st, doc, headerIdx: headerIdx, attrCnt: attrCnt, inout pos)
            attrCnt = attrCnt +% 1
        }
        attrCnt
    }

    private static fun finishOpenElement(
        _ st: MarkupParseState, _ doc: MarkupDocument, d: u32, nameSlot: u64, selfClosing: bool, pos: inout u64
    ) throws(MarkupError)
    spec { effects unsafe } {
        if selfClosing {
            let eHdr: u32 = try doc.pushSlot(0)
            let _en: u32 = try doc.pushSlot(nameSlot)
            doc.setSlot(at: eHdr, TapeSlot.pack(tag: MarkupTag.endElement(), aux: 0, low: doc.slotCount()))
            return
        }
        UnsafeRawBuffer.store<u64>(st.openStack, at: d as u64, nameSlot)
        st.setDepth(d +% 1)
        if !st.opts.strictXML && HTMLRules.isHTMLRawTextTag(doc, nameSlot) {
            try HTMLRules.emitHTMLRawText(doc, ptr: st.ptr, len: st.len, nameSlot: nameSlot, inout pos)
        }
    }

    private static fun readStartTag(_ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64) throws(MarkupError)
    spec { effects unsafe } {
        let start: u64 = pos
        pos = pos +% 1
        let nameSlot: u64 = try MarkupLexer.readName(st, inout pos)
        let d: u32 = st.depth()
        if st.opts.strictXML && d == 0 && st.sawRoot() {
            throw .secondRoot(start as u32)
        }
        if d >= st.opts.maxDepth || d >= 256 {
            throw .tooDeep(start as u32)
        }
        let headerIdx: u32 = try doc.pushSlot(0)
        let _n: u32 = try doc.pushSlot(nameSlot)
        var selfClosing: bool = false
        let attrCnt: u32 = try MarkupParser.readStartAttrs(
            st, doc, headerIdx: headerIdx, start: start, inout pos, inout selfClosing
        )
        if !st.opts.strictXML {
            let inForeign: bool = HTMLRules.inForeignStack(ptr: st.ptr, openStack: st.openStack, depth: st.depth())
            if !inForeign {
                selfClosing = HTMLRules.isVoidTag(doc, nameSlot)
            }
        }
        let aux: u32 = (attrCnt & 0x0FFF) | (selfClosing ? 0x1000 : 0)
        doc.setSlot(at: headerIdx, TapeSlot.pack(tag: MarkupTag.startElement(), aux: aux, low: doc.slotCount()))
        st.markRoot()
        try MarkupParser.finishOpenElement(st, doc, d: d, nameSlot: nameSlot, selfClosing: selfClosing, inout pos)
    }

    private static fun readEndTag(_ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64) throws(MarkupError)
    spec { effects unsafe } {
        let start: u64 = pos
        pos = pos +% 2
        let nameSlot: u64 = try MarkupLexer.readName(st, inout pos)
        let _sp: bool = st.skipSpaces(inout pos)
        if pos >= st.len || UnsafeRawBuffer.load<u8>(st.ptr, at: pos) != 62 {
            throw .expected(pos as u32)
        }
        pos = pos +% 1
        let d: u32 = st.depth()
        let nOff: u64 = TapeSlot.low(nameSlot) as u64
        let nEnd: u64 = nOff +% (TapeSlot.rangeLength(nameSlot) as u64)
        let topOpen: u64 = d > 0 ? UnsafeRawBuffer.load<u64>(st.openStack, at: (d - 1) as u64) : 0
        if d == 0 || !st.sameSlice(topOpen, startB: nOff, endB: nEnd) {
            if st.opts.strictXML {
                throw .mismatchedEndTag(start as u32)
            }
            st.unwindHTMLOpenStack(startB: nOff, endB: nEnd)
        } else {
            st.setDepth(d - 1)
        }
        let eHdr: u32 = try doc.pushSlot(0)
        let _en: u32 = try doc.pushSlot(nameSlot)
        doc.setSlot(at: eHdr, TapeSlot.pack(tag: MarkupTag.endElement(), aux: 0, low: doc.slotCount()))
    }

    private static fun stepMarkup(_ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64) throws(MarkupError)
    spec { effects unsafe } {
        if st.matches(at: pos, "<?") {
            try MarkupTagReader.readPI(st, doc, inout pos)
        } else if st.matches(at: pos, "<!--") || st.matches(at: pos, "<![CDATA[") {
            try MarkupTagReader.readCommentOrCData(st, doc, inout pos)
        } else if st.matches(at: pos, "<!DOCTYPE") || (!st.opts.strictXML && st.matches(at: pos, "<!doctype")) {
            try MarkupLexer.skipDoctype(st, inout pos)
        } else if st.matches(at: pos, "</") {
            try MarkupParser.readEndTag(st, doc, inout pos)
        } else {
            try MarkupParser.readStartTag(st, doc, inout pos)
        }
    }

    private static fun runLoop(_ st: MarkupParseState, _ doc: MarkupDocument, startPos: u64) throws(MarkupError) -> u64
    spec { effects unsafe } {
        var pos: u64 = startPos
        for pos < st.len limit 1_048_576 {
            if UnsafeRawBuffer.load<u8>(st.ptr, at: pos) != 60 {
                try MarkupTagReader.readTextRun(st, doc, inout pos)
            }
            else {
                try MarkupParser.stepMarkup(st, doc, inout pos)
            }
        }
        if pos < st.len {
            throw .capacityExceeded(pos as u32)
        }
        pos
    }

    private static fun parseInto(_ doc: MarkupDocument, ptr: u64, len: u64, options: MarkupOptions) throws(MarkupError)
    spec { effects unsafe } {
        if !doc.isValid() {
            throw .capacityExceeded(0)
        }
        let startPos: u64 = MarkupTagReader.bomSkip(ptr: ptr, len: len)
        if options.strictXML {
            try MarkupCodec.validateXML10(ptr, start: startPos, len: len)
        }
        let openBuf: u64 = UnsafeRawBuffer.alloc(bytes: 256 * 8)
        let varsBuf: u64 = UnsafeRawBuffer.alloc(bytes: 16)
        defer {
            if varsBuf != 0 {
                UnsafeRawBuffer.free(varsBuf)
            }
            if openBuf != 0 {
                UnsafeRawBuffer.free(openBuf)
            }
        }
        if openBuf == 0 || varsBuf == 0 {
            throw .capacityExceeded(0)
        }
        UnsafeRawBuffer.store<u64>(varsBuf, at: 0, 0)
        let st: MarkupParseState = MarkupParseState(
            ptr: ptr, len: len, opts: options, openStack: openBuf, stateVars: varsBuf
        )
        let endPos: u64 = try MarkupParser.runLoop(st, doc, startPos: startPos)
        if options.strictXML && !st.sawRoot() {
            throw .noRoot(endPos as u32)
        }
        if options.strictXML && st.depth() > 0 {
            throw .unclosedElement(endPos as u32)
        }
    }

    /// Parses borrowed UTF-8 bytes `ptr[0..length]` into a linear `MarkupDocument`.
    pub static fun parseBytes(
        _ ptr: u64, length: u64, options: MarkupOptions = MarkupOptions.xmlStrict()
    ) throws(MarkupError) -> MarkupDocument
    spec { effects unsafe } {
        if ptr == 0 {
            throw .noRoot(0)
        }
        let doc: MarkupDocument = MarkupDocument.create(source: ptr, sourceLen: length, ownsSource: false)
        do {
            try MarkupParser.parseInto(doc, ptr: ptr, len: length, options: options)
        } catch err {
            doc.release()
            throw err
        }
        doc
    }

    /// Parses a static UTF-8 string `source` (XML, SVG, or HTML) into an owning linear `MarkupDocument`.
    ///
    /// ```al
    /// do {
    ///     let doc: MarkupDocument = try MarkupParser.parseString("<badge id=\"ok\">Hi</badge>")
    ///     doc.slotCount() > 0 && doc.rangeEquals(doc.elementNameSlot(0), "badge")
    /// } catch _ { false }
    /// ```
    pub static fun parseString(
        _ source: Str, options: MarkupOptions = MarkupOptions.xmlStrict()
    ) throws(MarkupError) -> MarkupDocument {
        var len: u64 = 0
        for i in 0..16_777_216 {
            if unsafe { UnsafeRawBuffer.stringByte(source, at: i as u64) } == 0 {
                break
            }
            len = len +% 1
        }
        if unsafe { UnsafeRawBuffer.stringByte(source, at: len) } != 0 {
            throw .capacityExceeded(len as u32)
        }
        let copyBuf: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: len +% 1) }
        if copyBuf == 0 {
            throw .capacityExceeded(0)
        }
        for i in 0..(len as usize) {
            unsafe { UnsafeRawBuffer.store<u8>(copyBuf, at: i as u64, unsafe { UnsafeRawBuffer.stringByte(source, at: i as u64) }) }
        }
        let doc: MarkupDocument = unsafe { MarkupDocument.create(source: copyBuf, sourceLen: len, ownsSource: true) }
        do {
            try unsafe { MarkupParser.parseInto(doc, ptr: copyBuf, len: len, options: options) }
        } catch err {
            doc.release()
            throw err
        }
        doc
    }
}

suite "al.std.text.markup.parser AemiXML + AemiHTML SIMD flat-tape conformance & security" {
    test "parses XML entities/CDATA/PI/comments, rejects XXE DTD/dups/mismatch, and parses HTML void tags" {
        let xml: Str = "<?xml version=\"1.0\"?><r a=\"x&amp;y\" b='&lt;1&#x32;&gt;'><!-- c --><c/>hi<![CDATA[<&>]]></r>"
        let opts: MarkupOptions = MarkupOptions.xmlStrict()
        let doc: MarkupDocument = do { try MarkupParser.parseString(xml, options: opts) } catch _ { return false }
        let rootIdx: u32 = doc.nextToken(0)
        let aVal: u64 = doc.findAttributeValue(tokenIdx: rootIdx, "a")
        let bVal: u64 = doc.findAttributeValue(tokenIdx: rootIdx, "b")
        let dtdRej: bool = do {
            let d: MarkupDocument = try MarkupParser.parseString("<!DOCTYPE a><a/>", options: opts)
            d.release()
            false
        } catch _ { true }
        let dupRej: bool = do {
            let d: MarkupDocument = try MarkupParser.parseString("<a x=\"1\" x=\"2\"/>", options: opts)
            d.release()
            false
        } catch _ { true }
        let misRej: bool = do {
            let d: MarkupDocument = try MarkupParser.parseString("<a></b>", options: opts)
            d.release()
            false
        } catch _ { true }
        let htmlOK: bool = do {
            let h: MarkupDocument = try MarkupParser.parseString(
                "<!doctype html><div id=main><br><p>ok</p></div>", options: MarkupOptions.html()
            )
            let ok: bool = h.slotCount() > 6
            h.release()
            ok
        } catch _ { false }
        doc.rangeEquals(aVal, "x&y") && doc.rangeEquals(bVal, "<12>") && dtdRej && dupRej && misRej && htmlOK
    }
}
