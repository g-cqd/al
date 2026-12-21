/// Hardware-SIMD (`Simd16<u8>` via `ByteScan`) markup lexer primitives (`al.std.text.markup.lexer`)
/// backing `al.std.text.markup.parser` — ported from `AemiXML.XMLReader+Lexing` + `AemiHTML.HTMLTokenizer`.
mod al.std.text.markup.lexer

use al.std.text.markup.document
use al.std.text.markup.tape
use al.std.text.scan

/// Mutable open-element stack (`256` x `u64` name slots) and cursor state for `MarkupParser`.
pub struct MarkupParseState {
    /// Raw UTF-8 source pointer.
    pub let ptr: u64
    /// Source byte length.
    pub let len: u64
    /// Security and mode options.
    pub let opts: MarkupOptions
    /// Flat `256 * 8`-byte open-element name slot stack.
    pub let openStack: u64
    /// Small `[depth, sawRoot]` scratch words.
    pub let stateVars: u64

    /// Current element nesting depth.
    pub fun depth() -> u32 spec { effects unsafe } {
        UnsafeRawBuffer.load<u32>(self.stateVars, at: 0)
    }
    /// Updates current element nesting depth.
    pub fun setDepth(_ d: u32) spec { effects unsafe } {
        UnsafeRawBuffer.store<u32>(self.stateVars, at: 0, d)
    }
    /// Returns `true` after the first root element has been opened.
    pub fun sawRoot() -> bool spec { effects unsafe } {
        UnsafeRawBuffer.load<u32>(self.stateVars, at: 1) != 0
    }
    /// Marks that the root element has been seen.
    pub fun markRoot() spec { effects unsafe } {
        UnsafeRawBuffer.store<u32>(self.stateVars, at: 1, 1)
    }

    /// Returns `true` when `ptr[pos..]` starts with static literal `lit`.
    pub fun matches(at pos: u64, _ lit: Str) -> bool
    spec { effects unsafe } {
        for i in 0..32 {
            let b: u8 = UnsafeRawBuffer.stringByte(lit, at: i as u64)
            if b == 0 {
                return true
            }
            if pos +% (i as u64) >= self.len || UnsafeRawBuffer.load<u8>(self.ptr, at: pos +% (i as u64)) != b {
                return false
            }
        }
        false
    }

    /// SIMD-accelerated search for literal `lit` starting at `start` (`0xFFFF_FFFF_FFFF_FFFF` if absent).
    pub fun findBytes(from start: u64, _ lit: Str) -> u64
    spec { effects unsafe } {
        let b0: u8 = UnsafeRawBuffer.stringByte(lit, at: 0)
        var p: u64 = start
        for p < self.len limit 1_048_576 {
            p = ByteScan.findByte(self.ptr, from: p, to: self.len, needle: b0)
            if p >= self.len {
                return 0xFFFF_FFFF_FFFF_FFFF
            }
            if self.matches(at: p, lit) {
                return p
            }
            p = p +% 1
        }
        0xFFFF_FFFF_FFFF_FFFF
    }

    /// SIMD-accelerated whitespace skipper; returns `true` iff at least one space byte was skipped.
    pub fun skipSpaces(pos: inout u64) -> bool
    spec { effects unsafe } {
        let next: u64 = ByteScan.skipSpaces(self.ptr, from: pos, to: self.len)
        let moved: bool = next > pos
        pos = next
        moved
    }

    /// Unwinds `openStack` in HTML mode when a closing tag matches an open ancestor.
    pub fun unwindHTMLOpenStack(startB: u64, endB: u64)
    spec { effects unsafe } {
        var d: u32 = self.depth()
        for d > 0 limit 256 {
            let slot: u64 = UnsafeRawBuffer.load<u64>(self.openStack, at: (d - 1) as u64)
            if self.sameSlice(slot, startB: startB, endB: endB) {
                self.setDepth(d - 1)
                return
            }
            d = d - 1
        }
    }

    /// Compares source name slot `slotA` against `ptr[startB..endB]` (exact in XML, case-folded in HTML).
    pub fun sameSlice(slotA: u64, startB: u64, endB: u64) -> bool
    spec { effects unsafe } {
        let lenA: u64 = TapeSlot.rangeLength(slotA) as u64
        if lenA != endB -% startB {
            return false
        }
        let offA: u64 = TapeSlot.low(slotA) as u64
        for i in 0..(lenA as usize) {
            let a: u8 = UnsafeRawBuffer.load<u8>(self.ptr, at: offA +% (i as u64))
            let b: u8 = UnsafeRawBuffer.load<u8>(self.ptr, at: startB +% (i as u64))
            let eq: bool = self.opts.strictXML
            ? (a == b)
            : (((a >= 'A' && a <= 'Z') ? (a + 32) : a) == ((b >= 'A' && b <= 'Z') ? (b + 32) : b))
            if !eq {
                return false
            }
        }
        true
    }
}

/// Hardware-SIMD fast-path entity decoder, name reader, and XML/HTML attribute/tag lexers.
pub struct MarkupLexer: Sendable {
    private static fun isIllegalCDataEnd(_ st: MarkupParseState, at pos: u64, end: u64) -> bool
    spec { effects unsafe } {
        st.opts.strictXML && pos +% 2 < end
            && UnsafeRawBuffer.load<u8>(st.ptr, at: pos) == ']'
            && UnsafeRawBuffer.load<u8>(st.ptr, at: pos +% 1) == ']'
            && UnsafeRawBuffer.load<u8>(st.ptr, at: pos +% 2) == '>'
    }

    private static fun checkFastPath(_ st: MarkupParseState, start: u64, end: u64, isAttr: bool) throws(MarkupError) -> bool
    spec { effects unsafe } {
        if isAttr {
            let stop: u64 = ByteScan.findAny4(st.ptr, from: start, to: end, '&', '\r', '\n', '\t')
            return stop >= end
        }
        var p: u64 = start
        for p < end limit 65_536 {
            let stop: u64 = ByteScan.findAny4(st.ptr, from: p, to: end, '&', '\r', ']', ']')
            if stop >= end {
                return true
            }
            let b: u8 = UnsafeRawBuffer.load<u8>(st.ptr, at: stop)
            if b == '&' || b == '\r' {
                return false
            }
            if MarkupLexer.isIllegalCDataEnd(st, at: stop, end: end) {
                throw .expected(stop as u32)
            }
            p = stop +% 1
        }
        p >= end
    }

    private static fun decodeAmpersand(
        _ st: MarkupParseState, cur: inout u64, end: u64, dst: u64, outPos: inout u64, scCap: u64
    ) throws(MarkupError)
    spec { effects unsafe } {
        let semiLim: u64 = cur +% 32 < end ? (cur +% 32) : end
        let semi: u64 = ByteScan.findByte(st.ptr, from: cur +% 1, to: semiLim, needle: ';')
        if semi >= semiLim {
            if st.opts.strictXML {
                throw .unterminated(cur as u32)
            }
            if outPos >= scCap {
                throw .capacityExceeded(cur as u32)
            }
            UnsafeRawBuffer.store<u8>(dst, at: outPos, '&')
            outPos = outPos +% 1
            cur = cur +% 1
            return
        }
        try MarkupCodec.expandEntity(
            st.ptr, start: cur +% 1, end: semi, dst: dst, &outPos, cap: scCap, strict: st.opts.strictXML
        )
        cur = semi +% 1
    }

    private static fun stepDecodeByte(
        _ st: MarkupParseState, cur: inout u64, end: u64, dst: u64, outPos: inout u64, scCap: u64, isAttr: bool
    ) throws(MarkupError)
    spec { effects unsafe } {
        let b: u8 = UnsafeRawBuffer.load<u8>(st.ptr, at: cur)
        if b == '&' {
            try MarkupLexer.decodeAmpersand(st, &cur, end: end, dst: dst, &outPos, scCap: scCap)
            return
        }
        if !isAttr && MarkupLexer.isIllegalCDataEnd(st, at: cur, end: end) {
            throw .expected(cur as u32)
        }
        if outPos >= scCap {
            throw .capacityExceeded(cur as u32)
        }
        if b == '\r' {
            UnsafeRawBuffer.store<u8>(dst, at: outPos, isAttr ? ' ' : '\n')
            outPos = outPos +% 1
            if cur +% 1 < end && UnsafeRawBuffer.load<u8>(st.ptr, at: cur +% 1) == '\n' {
                cur = cur +% 1
            }
        } else {
            let outB: u8 = (isAttr && (b == '\n' || b == '\t')) ? ' ' : b
            UnsafeRawBuffer.store<u8>(dst, at: outPos, outB)
            outPos = outPos +% 1
        }
        cur = cur +% 1
    }

    /// Zero-copy `Simd16<u8>` fast path: returns raw source slice when unchanged, else decodes once into `scratch`.
    pub static fun decodeRange(
        _ st: MarkupParseState, _ doc: MarkupDocument, tag: u8, start: u64, end: u64, isAttr: bool
    ) throws(MarkupError) -> u64
    spec { effects unsafe } {
        if end -% start > 16_777_216 {
            throw .capacityExceeded(start as u32)
        }
        if try MarkupLexer.checkFastPath(st, start: start, end: end, isAttr: isAttr) {
            return TapeSlot.packRange(tag: tag, offset: start as u32, length: (end -% start) as u32, inScratch: false)
        }
        let scStart: u64 = doc.scratchCount() as u64
        let scCap: u64 = doc.scratchCapacity()
        let dst: u64 = doc.rawScratch()
        var outPos: u64 = scStart
        var cur: u64 = start
        for cur < end limit 16_777_216 {
            try MarkupLexer.stepDecodeByte(
                st, &cur, end: end, dst: dst, &outPos, scCap: scCap, isAttr: isAttr
            )
        }
        if cur < end {
            throw .capacityExceeded(cur as u32)
        }
        doc.setScratchCount(outPos)
        TapeSlot.packRange(tag: tag, offset: scStart as u32, length: (outPos -% scStart) as u32, inScratch: true)
    }

    /// Reads an XML/HTML name slice starting at `pos` (rejects names > 256 bytes cleanly).
    pub static fun readName(_ st: MarkupParseState, pos: inout u64) throws(MarkupError) -> u64
    spec { effects unsafe } {
        let start: u64 = pos
        if pos >= st.len || !MarkupCodec.isNameStart(UnsafeRawBuffer.load<u8>(st.ptr, at: pos)) {
            throw .expected(pos as u32)
        }
        pos = pos +% 1
        for pos < st.len limit 256 {
            if !MarkupCodec.isNameByte(UnsafeRawBuffer.load<u8>(st.ptr, at: pos)) {
                break
            }
            pos = pos +% 1
        }
        if pos < st.len && MarkupCodec.isNameByte(UnsafeRawBuffer.load<u8>(st.ptr, at: pos)) {
            throw .capacityExceeded(pos as u32)
        }
        TapeSlot.packRange(tag: MarkupTag.name(), offset: start as u32, length: (pos -% start) as u32, inScratch: false)
    }

    private static fun stepDoctypeByte(b: u8, quote: inout u8, depth: inout i32) throws(MarkupError) -> bool {
        if quote != 0 {
            if b == quote {
                quote = 0
            }
            return false
        }
        if b == '"' || b == '\'' {
            quote = b
            return false
        }
        if b == '[' {
            depth = depth +% 1
        }
        if b == ']' {
            depth = depth -% 1
            if depth < 0 {
                throw .expected(0)
            }
        }
        b == '>' && depth == 0
    }

    /// Skips `<!DOCTYPE ...>` (including bracketed internal subsets and `<!-- ... -->` comments inside
    /// subsets) without expanding any entity declarations; rejects unbalanced `]`.
    pub static fun skipDoctype(_ st: MarkupParseState, pos: inout u64) throws(MarkupError)
    spec { effects unsafe } {
        let start: u64 = pos
        if !st.opts.skipDoctype || (st.opts.strictXML && st.sawRoot()) {
            throw .doctypeNotAllowed(start as u32)
        }
        var depth: i32 = 0
        var quote: u8 = 0
        for pos < st.len limit 65_536 {
            if quote == 0 && depth > 0 && st.matches(at: pos, "<!--") {
                let cEnd: u64 = st.findBytes(from: pos +% 4, "-->")
                if cEnd == 0xFFFF_FFFF_FFFF_FFFF {
                    throw .unterminated(pos as u32)
                }
                pos = cEnd +% 3
                continue
            }
            let b: u8 = UnsafeRawBuffer.load<u8>(st.ptr, at: pos)
            pos = pos +% 1
            if try MarkupLexer.stepDoctypeByte(b: b, &quote, &depth) {
                return
            }
        }
        throw .unterminated(start as u32)
    }

    private static fun readQuotedValue(
        _ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64, q: u8
    ) throws(MarkupError) -> u64
    spec { effects unsafe } {
        pos = pos +% 1
        let vStart: u64 = pos
        let stop: u64 = st.opts.strictXML
        ? ByteScan.findAny2(st.ptr, from: vStart, to: st.len, q, '<')
        : ByteScan.findByte(st.ptr, from: vStart, to: st.len, needle: q)
        if stop >= st.len {
            throw .unterminated(vStart as u32)
        }
        if st.opts.strictXML && UnsafeRawBuffer.load<u8>(st.ptr, at: stop) == '<' {
            throw .expected(stop as u32)
        }
        pos = stop +% 1
        try MarkupLexer.decodeRange(st, doc, tag: MarkupTag.value(), start: vStart, end: stop, isAttr: true)
    }

    private static fun readDeclQuoted(_ ptr: u64, pos: inout u64, end: u64) throws(MarkupError) -> u64
    spec { effects unsafe } {
        pos = ByteScan.skipSpaces(ptr, from: pos, to: end)
        if pos >= end || UnsafeRawBuffer.load<u8>(ptr, at: pos) != '=' {
            throw .expected(pos as u32)
        }
        pos = ByteScan.skipSpaces(ptr, from: pos +% 1, to: end)
        if pos >= end {
            throw .expected(pos as u32)
        }
        let q: u8 = UnsafeRawBuffer.load<u8>(ptr, at: pos)
        if q != '"' && q != '\'' {
            throw .expected(pos as u32)
        }
        let vStart: u64 = pos +% 1
        let vEnd: u64 = ByteScan.findByte(ptr, from: vStart, to: end, needle: q)
        if vEnd >= end {
            throw .unterminated(pos as u32)
        }
        pos = vEnd +% 1
        ((vStart & 0xFFFF_FFFF) << 32) | (vEnd & 0xFFFF_FFFF)
    }

    private static fun readDeclField(
        _ st: MarkupParseState, p: inout u64, endIdx: u64, key: Str, keyLen: u64, mustSpace: bool, prev: u64
    ) throws(MarkupError) -> u64
    spec { effects unsafe } {
        if (mustSpace && p == prev) || !st.matches(at: p, key) {
            throw .expected(p as u32)
        }
        p = p +% keyLen
        try MarkupLexer.readDeclQuoted(st.ptr, &p, end: endIdx)
    }

    /// Validates an XML 1.0 declaration (`version="1.0"`, optional `encoding="UTF-8"`, optional `standalone`).
    pub static fun validateXMLDecl(_ st: MarkupParseState, start: u64, dataStart: u64, endIdx: u64) throws(MarkupError)
    spec { effects unsafe } {
        var p: u64 = ByteScan.skipSpaces(st.ptr, from: dataStart, to: endIdx)
        let p0: u64 = p
        let ver: u64 = try MarkupLexer.readDeclField(
            st, &p, endIdx: endIdx, key: "version", keyLen: 7, mustSpace: false, prev: p0
        )
        if !MarkupCodec.eqBytes(st.ptr, start: ver >> 32, end: ver & 0xFFFF_FFFF, "1.0") {
            throw .expected((ver >> 32) as u32)
        }
        var prev: u64 = p
        p = ByteScan.skipSpaces(st.ptr, from: p, to: endIdx)
        if p < endIdx && st.matches(at: p, "encoding") {
            let enc: u64 = try MarkupLexer.readDeclField(
                st, &p, endIdx: endIdx, key: "encoding", keyLen: 8, mustSpace: true, prev: prev
            )
            if !MarkupCodec.eqLowerASCII(st.ptr, start: enc >> 32, end: enc & 0xFFFF_FFFF, "utf-8") {
                throw .unsupportedEncoding((enc >> 32) as u32)
            }
            prev = p
            p = ByteScan.skipSpaces(st.ptr, from: p, to: endIdx)
        }
        if p < endIdx && st.matches(at: p, "standalone") {
            let sa: u64 = try MarkupLexer.readDeclField(
                st, &p, endIdx: endIdx, key: "standalone", keyLen: 10, mustSpace: true, prev: prev
            )
            let okSA: bool = MarkupCodec.eqBytes(st.ptr, start: sa >> 32, end: sa & 0xFFFF_FFFF, "yes")
                || MarkupCodec.eqBytes(st.ptr, start: sa >> 32, end: sa & 0xFFFF_FFFF, "no")
            if !okSA {
                throw .expected((sa >> 32) as u32)
            }
            p = ByteScan.skipSpaces(st.ptr, from: p, to: endIdx)
        }
        if p < endIdx {
            throw .expected(start as u32)
        }
    }

    /// Reads one quoted (or HTML unquoted) attribute value using `Simd16<u8>` scanning.
    pub static fun readAttrValue(_ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64) throws(MarkupError) -> u64
    spec { effects unsafe } {
        let _sp: bool = st.skipSpaces(&pos)
        if pos >= st.len {
            throw .expected(pos as u32)
        }
        let q: u8 = UnsafeRawBuffer.load<u8>(st.ptr, at: pos)
        if q == '"' || q == '\'' {
            return try MarkupLexer.readQuotedValue(st, doc, &pos, q: q)
        }
        if st.opts.strictXML {
            throw .expected(pos as u32)
        }
        let uStart: u64 = pos
        for pos < st.len limit 1024 {
            let b: u8 = UnsafeRawBuffer.load<u8>(st.ptr, at: pos)
            if MarkupCodec.isSpace(b) || b == '>' || b == '/' {
                break
            }
            pos = pos +% 1
        }
        try MarkupLexer.decodeRange(st, doc, tag: MarkupTag.value(), start: uStart, end: pos, isAttr: true)
    }
}

suite "MarkupLexer XML Declaration Validation" {
    test "validateXMLDecl accepts version 1.0 UTF-8 and rejects unsupported encodings" {
        let good: Str = #"version="1.0" encoding="UTF-8""#
        let bad: Str = #"version="1.0" encoding="ISO-8859-1""#
        let opts: MarkupOptions = .strict
        var okGood = true
        var rejectedBad = false
        do {
            let st1 = MarkupParseState(ptr: unsafe { UnsafeRawBuffer.pointerToU64(good) }, len: 30, opts: opts)
            unsafe { try MarkupLexer.validateXMLDecl(st1, start: 0, dataStart: 0, endIdx: 30) }
        } catch _ {
            okGood = false
        }
        do {
            let st2 = MarkupParseState(ptr: unsafe { UnsafeRawBuffer.pointerToU64(bad) }, len: 35, opts: opts)
            unsafe { try MarkupLexer.validateXMLDecl(st2, start: 0, dataStart: 0, endIdx: 35) }
        } catch _ {
            rejectedBad = true
        }
        expect(okGood && rejectedBad)
    }
}
