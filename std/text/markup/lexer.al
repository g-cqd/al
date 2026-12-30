/// Hardware-SIMD (`Simd16<u8>` 64B `anyNonzero + movemask64` & `ByteScan`) markup lexer primitives (`al.std.text.markup.lexer`)
/// backing `al.std.text.markup.parser` — ported from `AemiXML.XMLReader+Lexing` + `AemiHTML.HTMLTokenizer`.
///
/// ```al
/// let xml: Str = #"version="1.0" encoding="UTF-8""#
/// let st = MarkupParseState(ptr: xml as u64, len: 30, opts: .strict, openStack: 0, stateVars: 0)
/// expect(st.matches(at: 0, "version="))
/// ```
proven mod al.std.text.markup.lexer

use al.std.text.markup.document
use al.std.text.markup.tape
use al.std.text.scan

/// Mutable open-element stack (`256` x `u64` name slots) and cursor state for `MarkupParser`.
pub struct MarkupParseState {
    pub let ptr: u64
    pub let len: u64
    pub let opts: MarkupOptions
    pub let openStack: u64
    pub let stateVars: u64

    /// Canonical source byte-count alias matching `std/io` and `std/text` sizing conventions.
    pub var byteCount: usize { self.len as usize }
    /// Canonical `length` alias for `self.len`.
    pub var length: u64 { self.len }
    /// Current element nesting depth.
    pub fun depth() -> u32 spec { effects unsafe } { (self.stateVars as *u32)[0] }
    /// Updates current element nesting depth.
    pub fun setDepth(_ d: u32) spec { effects unsafe } { var sv: *u32 = self.stateVars
        sv[0] = d }
    /// Returns `true` after the first root element has been opened.
    pub fun sawRoot() -> bool spec { effects unsafe } { (self.stateVars as *u32)[1] != 0 }
    /// Marks that the root element has been seen.
    pub fun markRoot() spec { effects unsafe } { var sv: *u32 = self.stateVars
        sv[1] = 1 }

    /// Returns `true` when `ptr[pos..]` starts with static literal `lit`.
    pub fun matches(at pos: u64, _ lit: Str) -> bool spec { effects unsafe } {
        let lp = lit as *u8
        let sp: *u8 = self.ptr
        for i in 0..32 {
            let b: u8 = lp[i]
            if b == 0 { return true }
            if pos +% (i as u64) >= self.len || sp[pos +% (i as u64)] != b { return false }
        }
        false
    }

    /// SIMD-accelerated search for literal `lit` starting at `start` (`0xFFFF_FFFF_FFFF_FFFF` if absent).
    pub fun findBytes(from start: u64, _ lit: Str) -> u64 spec { effects unsafe } {
        let b0: u8 = *(lit as *u8)
        var p: u64 = start
        while p < self.len limit 1_048_576 {
            p = ByteScan.findByte(self.ptr, from: p, to: self.len, needle: b0)
            if p >= self.len { return 0xFFFF_FFFF_FFFF_FFFF }
            if self.matches(at: p, lit) { return p }
            p +%= 1
        }
        0xFFFF_FFFF_FFFF_FFFF
    }

    /// SIMD-accelerated whitespace skipper; returns `true` iff at least one space byte was skipped.
    pub fun skipSpaces(pos: inout u64) -> bool spec { effects unsafe } {
        let next: u64 = ByteScan.skipSpaces(self.ptr, from: pos, to: self.len)
        let moved: bool = next > pos
        pos = next
        moved
    }

    /// Unwinds `openStack` in HTML mode when a closing tag matches an open ancestor.
    pub fun unwindHTMLOpenStack(startB: u64, endB: u64) spec { effects unsafe } {
        let stk: *u64 = self.openStack
        var d: u32 = self.depth()
        while d > 0 limit 256 {
            let slot: u64 = stk[(d - 1) as u64]
            if self.sameSlice(slot, startB: startB, endB: endB) { self.setDepth(d - 1)
                return }
            d -= 1
        }
    }

    /// Compares source name slot `slotA` against `ptr[startB..endB]` (exact in XML, case-folded in HTML).
    pub fun sameSlice(slotA: u64, startB: u64, endB: u64) -> bool spec { effects unsafe } {
        let lenA = MarkupTapeSlot.rangeLength(slotA) as u64
        if lenA != endB -% startB { return false }
        let p: *u8 = self.ptr
        let offA = MarkupTapeSlot.low(slotA) as u64
        for i in 0..(lenA as usize) {
            let a: u8 = p[offA +% (i as u64)]
            let b: u8 = p[startB +% (i as u64)]
            let eq: bool = self.opts.strictXML
                ? (a == b)
                : (((a >= 'A' && a <= 'Z') ? (a + 32) : a) == ((b >= 'A' && b <= 'Z') ? (b + 32) : b))
            if !eq { return false }
        }
        true
    }
}

/// Hardware-SIMD fast-path entity decoder, name reader, and XML/HTML attribute/tag lexers.
pub struct MarkupLexer: Sendable {
    @inline(always) private static fun clampEnd(_ pos: usize, end: usize) -> usize spec { effects no_alloc, no_recursion } { pos <= end ? pos : end }

    @inline(always)
    private static fun isPlainStopScalar(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        b == '<' || b == '>' || b == '&' || b == '"' || b == '\'' || b == 0
    }

    @inline(always)
    private static fun plainStopMask16(_ c: Simd16<u8>, _ vLt: Simd16<u8>, _ vGt: Simd16<u8>, _ vAmp: Simd16<u8>, _ vDq: Simd16<u8>, _ vSq: Simd16<u8>, _ vNul: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { c.eqMask(vLt) | c.eqMask(vGt) | c.eqMask(vAmp) | c.eqMask(vDq) | c.eqMask(vSq) | c.eqMask(vNul) }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` plain-text run scanner stopping at `<`, `>`, `&`, `"`, `'`, or `\0`.
    pub @target(simd) static fun scanPlainTextRun(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count; ensures result >= start && result <= src.count } {
        let end: usize = src.count
        let vLt = Simd16<u8>.splat('<')
        let vGt = Simd16<u8>.splat('>')
        let vAmp = Simd16<u8>.splat('&')
        let vDq = Simd16<u8>.splat('"')
        let vSq = Simd16<u8>.splat('\'')
        let vNul = Simd16<u8>.splat(0)
        var i: usize = start
        while end -% i >= 64 invariant i >= start && i <= end limit end -% i {
            let m0 = MarkupLexer.plainStopMask16(Simd16<u8>.load(src, at: i), vLt, vGt, vAmp, vDq, vSq, vNul)
            let m1 = MarkupLexer.plainStopMask16(Simd16<u8>.load(src, at: i +% 16), vLt, vGt, vAmp, vDq, vSq, vNul)
            let m2 = MarkupLexer.plainStopMask16(Simd16<u8>.load(src, at: i +% 32), vLt, vGt, vAmp, vDq, vSq, vNul)
            let m3 = MarkupLexer.plainStopMask16(Simd16<u8>.load(src, at: i +% 48), vLt, vGt, vAmp, vDq, vSq, vNul)
            if (m0 | m1 | m2 | m3).anyNonzero() { return MarkupLexer.clampEnd(i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end) }
            i +%= 64
        }
        while end -% i >= 16 invariant i >= start && i <= end limit end -% i {
            let mask: u32 = MarkupLexer.plainStopMask16(Simd16<u8>.load(src, at: i), vLt, vGt, vAmp, vDq, vSq, vNul).movemask() & 0xFFFF
            if mask != 0 { return MarkupLexer.clampEnd(i +% (Bits.trailingZeros32(mask) as usize), end: end) }
            i +%= 16
        }
        while i < end invariant i >= start && i <= end limit 16 {
            if MarkupLexer.isPlainStopScalar(src[i]) { return i }
            i +%= 1
        }
        end
    }

    /// Scalar fallback for `scanPlainTextRun`.
    pub @target(scalar) static fun scanPlainTextRun(_ src: Span<u8>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= src.count; ensures result >= start && result <= src.count } {
        for i in start..src.count { if MarkupLexer.isPlainStopScalar(src[i]) { return i } }
        src.count
    }

    @inline(always)
    private static fun any4Mask16(_ c: Simd16<u8>, _ v0: Simd16<u8>, _ v1: Simd16<u8>, _ v2: Simd16<u8>, _ v3: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { c.eqMask(v0) | c.eqMask(v1) | c.eqMask(v2) | c.eqMask(v3) }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` 4-byte delimiter scanner.
    private @target(simd) static fun findAny4Span(_ src: Span<u8>, from start: usize, to end: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count; ensures result >= start && result <= end } {
        let v0 = Simd16<u8>.splat(b0)
        let v1 = Simd16<u8>.splat(b1)
        let v2 = Simd16<u8>.splat(b2)
        let v3 = Simd16<u8>.splat(b3)
        var i: usize = start
        while end -% i >= 64 invariant i >= start && i <= end limit end -% i {
            let m0 = MarkupLexer.any4Mask16(Simd16<u8>.load(src, at: i), v0, v1, v2, v3)
            let m1 = MarkupLexer.any4Mask16(Simd16<u8>.load(src, at: i +% 16), v0, v1, v2, v3)
            let m2 = MarkupLexer.any4Mask16(Simd16<u8>.load(src, at: i +% 32), v0, v1, v2, v3)
            let m3 = MarkupLexer.any4Mask16(Simd16<u8>.load(src, at: i +% 48), v0, v1, v2, v3)
            if (m0 | m1 | m2 | m3).anyNonzero() { return MarkupLexer.clampEnd(i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end) }
            i +%= 64
        }
        while end -% i >= 16 invariant i >= start && i <= end limit end -% i {
            let mask: u32 = MarkupLexer.any4Mask16(Simd16<u8>.load(src, at: i), v0, v1, v2, v3).movemask() & 0xFFFF
            if mask != 0 { return MarkupLexer.clampEnd(i +% (Bits.trailingZeros32(mask) as usize), end: end) }
            i +%= 16
        }
        while i < end invariant i >= start && i <= end limit 16 {
            let b: u8 = src[i]
            if b == b0 || b == b1 || b == b2 || b == b3 { return i }
            i +%= 1
        }
        end
    }

    private @target(scalar) static fun findAny4Span(_ src: Span<u8>, from start: usize, to end: usize, _ b0: u8, _ b1: u8, _ b2: u8, _ b3: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count; ensures result >= start && result <= end } {
        for i in start..end { let b: u8 = src[i]
            if b == b0 || b == b1 || b == b2 || b == b3 { return i } }
        end
    }

    private static fun isIllegalCDataEnd(_ st: MarkupParseState, at pos: u64, end: u64) -> bool spec { effects unsafe } {
        let p: *u8 = st.ptr
        st.opts.strictXML && pos +% 2 < end && p[pos] == ']' && p[pos +% 1] == ']' && p[pos +% 2] == '>'
    }

    private static fun checkFastPath(_ st: MarkupParseState, start: u64, end: u64, isAttr: bool) throws(MarkupError) -> bool spec { effects unsafe } {
        let view: Span<u8> = Span(st.ptr as *u8, count: st.len as usize)
        let endU: usize = (end as usize) <= view.count ? (end as usize) : view.count
        let startU: usize = (start as usize) <= endU ? (start as usize) : endU
        if isAttr { return MarkupLexer.findAny4Span(view, from: startU, to: endU, '&', '\r', '\n', '\t') >= endU }
        let src: *u8 = st.ptr
        var p: usize = startU
        while p < endU limit 65_536 {
            let stop: usize = MarkupLexer.findAny4Span(view, from: p, to: endU, '&', '\r', ']', ']')
            if stop >= endU { return true }
            let b: u8 = src[stop as u64]
            if b == '&' || b == '\r' { return false }
            if MarkupLexer.isIllegalCDataEnd(st, at: stop as u64, end: end) { throw .expected(stop as u32) }
            p = stop +% 1
        }
        p >= endU
    }

    private static fun decodeAmpersand(_ st: MarkupParseState, cur: inout u64, end: u64, dst: u64, outPos: inout u64, scCap: u64) throws(MarkupError) spec { effects unsafe } {
        let semiLim: u64 = cur +% 32 < end ? (cur +% 32) : end
        let semi: u64 = ByteScan.findByte(st.ptr, from: cur +% 1, to: semiLim, needle: ';')
        if semi >= semiLim {
            if st.opts.strictXML { throw .unterminated(cur as u32) }
            if outPos >= scCap { throw .capacityExceeded(cur as u32) }
            var out: *u8 = dst
            out[outPos] = '&'
            outPos +%= 1
            cur +%= 1
            return
        }
        try MarkupCodec.expandEntity(st.ptr, start: cur +% 1, end: semi, dst: dst, &outPos, cap: scCap, strict: st.opts.strictXML)
        cur = semi +% 1
    }

    private static fun stepDecodeByte(_ st: MarkupParseState, cur: inout u64, end: u64, dst: u64, outPos: inout u64, scCap: u64, isAttr: bool) throws(MarkupError) spec { effects unsafe } {
        let src: *u8 = st.ptr
        var out: *u8 = dst
        let b: u8 = src[cur]
        if b == '&' { try MarkupLexer.decodeAmpersand(st, &cur, end: end, dst: dst, &outPos, scCap: scCap)
            return }
        if !isAttr && MarkupLexer.isIllegalCDataEnd(st, at: cur, end: end) { throw .expected(cur as u32) }
        if outPos >= scCap { throw .capacityExceeded(cur as u32) }
        if b == '\r' {
            out[outPos] = isAttr ? ' ' : '\n'
            outPos +%= 1
            if cur +% 1 < end && src[cur +% 1] == '\n' { cur +%= 1 }
        } else {
            out[outPos] = (isAttr && (b == '\n' || b == '\t')) ? ' ' : b
            outPos +%= 1
        }
        cur +%= 1
    }

    /// Zero-copy `Simd16<u8>` 64B fast path: returns raw source slice when unchanged, else decodes once into `scratch`.
    pub static fun decodeRange(_ st: MarkupParseState, _ doc: MarkupDocument, tag: u8, start: u64, end: u64, isAttr: bool) throws(MarkupError) -> u64 spec { effects unsafe } {
        if end -% start > 16_777_216 { throw .capacityExceeded(start as u32) }
        if try MarkupLexer.checkFastPath(st, start: start, end: end, isAttr: isAttr) {
            return MarkupTapeSlot.packRange(tag: tag, offset: start as u32, length: (end -% start) as u32, inScratch: false)
        }
        let scStart = doc.scratchCount() as u64
        let scCap: u64 = doc.scratchCapacity()
        let dst: u64 = doc.rawScratch
        var outPos: u64 = scStart
        var cur: u64 = start
        while cur < end limit 16_777_216 { try MarkupLexer.stepDecodeByte(st, &cur, end: end, dst: dst, &outPos, scCap: scCap, isAttr: isAttr) }
        if cur < end { throw .capacityExceeded(cur as u32) }
        doc.setScratchCount(outPos)
        MarkupTapeSlot.packRange(tag: tag, offset: scStart as u32, length: (outPos -% scStart) as u32, inScratch: true)
    }

    /// Reads an XML/HTML name slice starting at `pos` (rejects names > 256 bytes cleanly).
    pub static fun readName(_ st: MarkupParseState, pos: inout u64) throws(MarkupError) -> u64 spec { effects unsafe } {
        let src: *u8 = st.ptr
        let start: u64 = pos
        if pos >= st.len || !MarkupCodec.isNameStart(src[pos]) { throw .expected(pos as u32) }
        pos +%= 1
        while pos < st.len limit 256 {
            if !MarkupCodec.isNameByte(src[pos]) { break }
            pos +%= 1
        }
        if pos < st.len && MarkupCodec.isNameByte(src[pos]) { throw .capacityExceeded(pos as u32) }
        MarkupTapeSlot.packRange(tag: MarkupTag.name(), offset: start as u32, length: (pos -% start) as u32, inScratch: false)
    }

    private static fun stepDoctypeByte(b: u8, quote: inout u8, depth: inout i32) throws(MarkupError) -> bool {
        if quote != 0 { if b == quote { quote = 0 }
            return false }
        if b == '"' || b == '\'' { quote = b
            return false }
        if b == '[' { depth +%= 1 }
        if b == ']' { depth -%= 1
            if depth < 0 { throw .expected(0) } }
        b == '>' && depth == 0
    }

    /// Skips `<!DOCTYPE ...>` (including bracketed internal subsets and `<!-- ... -->` comments) without expanding entities.
    pub static fun skipDoctype(_ st: MarkupParseState, pos: inout u64) throws(MarkupError) spec { effects unsafe } {
        let start: u64 = pos
        if !st.opts.skipDoctype || (st.opts.strictXML && st.sawRoot()) { throw .doctypeNotAllowed(start as u32) }
        let src: *u8 = st.ptr
        var depth: i32 = 0
        var quote: u8 = 0
        while pos < st.len limit 65_536 {
            if quote == 0 && depth > 0 && st.matches(at: pos, "<!--") {
                let cEnd: u64 = st.findBytes(from: pos +% 4, "-->")
                if cEnd == 0xFFFF_FFFF_FFFF_FFFF { throw .unterminated(pos as u32) }
                pos = cEnd +% 3
                continue
            }
            let b: u8 = src[pos]
            pos +%= 1
            if try MarkupLexer.stepDoctypeByte(b: b, &quote, &depth) { return }
        }
        throw .unterminated(start as u32)
    }

    private static fun readQuotedValue(_ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64, q: u8) throws(MarkupError) -> u64 spec { effects unsafe } {
        pos +%= 1
        let vStart: u64 = pos
        let view: Span<u8> = Span(st.ptr as *u8, count: st.len as usize)
        let stop = (st.opts.strictXML
            ? MarkupLexer.findAny4Span(view, from: vStart as usize, to: view.count, q, '<', q, '<')
            : MarkupLexer.findAny4Span(view, from: vStart as usize, to: view.count, q, q, q, q)) as u64
        if stop >= st.len { throw .unterminated(vStart as u32) }
        if st.opts.strictXML && (st.ptr as *u8)[stop] == '<' { throw .expected(stop as u32) }
        pos = stop +% 1
        try MarkupLexer.decodeRange(st, doc, tag: MarkupTag.value(), start: vStart, end: stop, isAttr: true)
    }

    private static fun readDeclQuoted(_ ptr: u64, pos: inout u64, end: u64) throws(MarkupError) -> u64 spec { effects unsafe } {
        let p: *u8 = ptr
        pos = ByteScan.skipSpaces(ptr, from: pos, to: end)
        if pos >= end || p[pos] != '=' { throw .expected(pos as u32) }
        pos = ByteScan.skipSpaces(ptr, from: pos +% 1, to: end)
        if pos >= end { throw .expected(pos as u32) }
        let q: u8 = p[pos]
        if q != '"' && q != '\'' { throw .expected(pos as u32) }
        let vStart: u64 = pos +% 1
        let vEnd: u64 = ByteScan.findByte(ptr, from: vStart, to: end, needle: q)
        if vEnd >= end { throw .unterminated(pos as u32) }
        pos = vEnd +% 1
        ((vStart & 0xFFFF_FFFF) << 32) | (vEnd & 0xFFFF_FFFF)
    }

    private static fun readDeclField(_ st: MarkupParseState, p: inout u64, endIdx: u64, key: Str, keyLen: u64, mustSpace: bool, prev: u64) throws(MarkupError) -> u64 spec { effects unsafe } {
        if (mustSpace && p == prev) || !st.matches(at: p, key) { throw .expected(p as u32) }
        p +%= keyLen
        try MarkupLexer.readDeclQuoted(st.ptr, &p, end: endIdx)
    }

    /// Validates an XML 1.0 declaration (`version="1.0"`, optional `encoding="UTF-8"`, optional `standalone`).
    pub static fun validateXMLDecl(_ st: MarkupParseState, start: u64, dataStart: u64, endIdx: u64) throws(MarkupError) spec { effects unsafe } {
        var p: u64 = ByteScan.skipSpaces(st.ptr, from: dataStart, to: endIdx)
        let p0: u64 = p
        let ver: u64 = try MarkupLexer.readDeclField(st, &p, endIdx: endIdx, key: "version", keyLen: 7, mustSpace: false, prev: p0)
        if !MarkupCodec.eqBytes(st.ptr, start: ver >> 32, end: ver & 0xFFFF_FFFF, "1.0") { throw .expected((ver >> 32) as u32) }
        var prev: u64 = p
        p = ByteScan.skipSpaces(st.ptr, from: p, to: endIdx)
        if p < endIdx && st.matches(at: p, "encoding") {
            let enc: u64 = try MarkupLexer.readDeclField(st, &p, endIdx: endIdx, key: "encoding", keyLen: 8, mustSpace: true, prev: prev)
            if !MarkupCodec.eqLowerASCII(st.ptr, start: enc >> 32, end: enc & 0xFFFF_FFFF, "utf-8") { throw .unsupportedEncoding((enc >> 32) as u32) }
            prev = p
            p = ByteScan.skipSpaces(st.ptr, from: p, to: endIdx)
        }
        if p < endIdx && st.matches(at: p, "standalone") {
            let sa: u64 = try MarkupLexer.readDeclField(st, &p, endIdx: endIdx, key: "standalone", keyLen: 10, mustSpace: true, prev: prev)
            if !MarkupCodec.eqBytes(st.ptr, start: sa >> 32, end: sa & 0xFFFF_FFFF, "yes") && !MarkupCodec.eqBytes(st.ptr, start: sa >> 32, end: sa & 0xFFFF_FFFF, "no") {
                throw .expected((sa >> 32) as u32)
            }
            p = ByteScan.skipSpaces(st.ptr, from: p, to: endIdx)
        }
        if p < endIdx { throw .expected(start as u32) }
    }

    /// Reads one quoted (or HTML unquoted) attribute value using `Simd16<u8>` 64B scanning.
    pub static fun readAttrValue(_ st: MarkupParseState, _ doc: MarkupDocument, pos: inout u64) throws(MarkupError) -> u64 spec { effects unsafe } {
        let _sp: bool = st.skipSpaces(&pos)
        if pos >= st.len { throw .expected(pos as u32) }
        let src: *u8 = st.ptr
        let q: u8 = src[pos]
        if q == '"' || q == '\'' { return try MarkupLexer.readQuotedValue(st, doc, &pos, q: q) }
        if st.opts.strictXML { throw .expected(pos as u32) }
        let uStart: u64 = pos
        while pos < st.len limit 1024 {
            let b: u8 = src[pos]
            if MarkupCodec.isSpace(b) || b == '>' || b == '/' { break }
            pos +%= 1
        }
        try MarkupLexer.decodeRange(st, doc, tag: MarkupTag.value(), start: uStart, end: pos, isAttr: true)
    }
}

suite "MarkupLexer XML Declaration Validation" {
    test "validateXMLDecl accepts version 1.0 UTF-8 and rejects unsupported encodings" {
        let good: Str = #"version="1.0" encoding="UTF-8""#
        let bad: Str = #"version="1.0" encoding="ISO-8859-1""#
        var okGood = true
        var rejectedBad = false
        do {
            let st1 = MarkupParseState(ptr: good as u64, len: 30, opts: .strict, openStack: 0, stateVars: 0)
            unsafe { try MarkupLexer.validateXMLDecl(st1, start: 0, dataStart: 0, endIdx: 30) }
        } catch _ { okGood = false }
        do {
            let st2 = MarkupParseState(ptr: bad as u64, len: 35, opts: .strict, openStack: 0, stateVars: 0)
            unsafe { try MarkupLexer.validateXMLDecl(st2, start: 0, dataStart: 0, endIdx: 35) }
        } catch _ { rejectedBad = true }
        expect(okGood && rejectedBad)
    }
}
