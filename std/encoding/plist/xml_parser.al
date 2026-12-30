/// Iterative Hardened Apple XML 1.0 Plist Parser (`al.std.encoding.plist.xml_parser`).
///
/// Parses nested `<dict>`/`<array>` trees of arbitrary size with explicit depth/node/arena budgets,
/// strict internal-DTD/XXE rejection (`PlistError.forbiddenDtd`), decimal/hex numeric entity decoding
/// (XML 1.0 §2.2 validated), Base64 `<data>`, `<real>` (`nan`/`+infinity`/`-infinity`), ISO-8601
/// `<date>` (Apple CoreFoundation epoch), signed & unsigned 64-bit `<integer>`, and `CWE-436` last-wins.
///
/// ```al
/// PlistXmlParser.isXmlPlist(b"<plist version=\"1.0\"><dict/></plist>")
/// ```
proven mod al.std.encoding.plist.xml_parser

use al.std.encoding.base64
use al.std.encoding.plist.document
use al.std.math.float_math
use al.std.text.ascii_num
use al.std.text.string
use al.std.text.substring
use al.std.text.utf8
use al.std.time.iso8601

/// Hardened iterative Apple XML 1.0 plist decoder.
pub struct PlistXmlParser: Sendable {
    private static fun isWs(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } { b == ' ' || b == '\t' || b == '\n' || b == '\r' }

    @inline(always)
    private static fun clampLim(_ target: usize, lim: usize) -> usize
    spec { effects no_alloc, no_recursion } { target <= lim ? target : lim }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B byte scanner in `data[start..lim)`.
    private @target(simd) static fun findByte64(_ data: Span<u8>, from start: usize, lim: usize, _ needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= lim && lim <= data.count; ensures result >= start && result <= lim } {
        var i: usize = start
        let vn = Simd16<u8>.splat(needle)
        while lim -% i >= 64 invariant i >= start && i <= lim limit lim -% i {
            let m0 = Simd16<u8>.load(data, at: i).eqMask(vn)
            let m1 = Simd16<u8>.load(data, at: i +% 16).eqMask(vn)
            let m2 = Simd16<u8>.load(data, at: i +% 32).eqMask(vn)
            let m3 = Simd16<u8>.load(data, at: i +% 48).eqMask(vn)
            if (m0 | m1 | m2 | m3).anyNonzero() { return PlistXmlParser.clampLim(i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), lim: lim) }
            i +%= 64
        }
        while lim -% i >= 16 invariant i >= start && i <= lim limit lim -% i {
            let mask: u32 = Simd16<u8>.load(data, at: i).eqMask(vn).movemask()
            if mask != 0 { return PlistXmlParser.clampLim(i +% (Bits.trailingZeros32(mask) as usize), lim: lim) }
            i +%= 16
        }
        while i < lim invariant i >= start && i <= lim limit 16 {
            if data[i] == needle { return i }
            i +%= 1
        }
        lim
    }
    private @target(scalar) static fun findByte64(_ data: Span<u8>, from start: usize, lim: usize, _ needle: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= lim && lim <= data.count; ensures result >= start && result <= lim } {
        var i: usize = start
        while i < lim invariant i >= start && i <= lim limit lim -% i {
            if data[i] == needle { return i }
            i +%= 1
        }
        lim
    }
    @inline(always)
    private static fun nonWsMask16(_ v: Simd16<u8>, _ vSp: Simd16<u8>, _ vTab: Simd16<u8>, _ vLf: Simd16<u8>, _ vCr: Simd16<u8>, _ vAll: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } { (v.eqMask(vSp) | v.eqMask(vTab) | v.eqMask(vLf) | v.eqMask(vCr)) ^ vAll }
    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B XML whitespace skipper.
    private @target(simd) static fun skipWs64(_ data: Span<u8>, from start: usize, lim: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= lim && lim <= data.count; ensures result >= start && result <= lim } {
        var p: usize = start
        let vSp = Simd16<u8>.splat(' ')
        let vTab = Simd16<u8>.splat('\t')
        let vLf = Simd16<u8>.splat('\n')
        let vCr = Simd16<u8>.splat('\r')
        let vAll = Simd16<u8>.splat(0xFF)
        while lim -% p >= 64 invariant p >= start && p <= lim limit lim -% p {
            let m0 = PlistXmlParser.nonWsMask16(Simd16<u8>.load(data, at: p), vSp, vTab, vLf, vCr, vAll)
            let m1 = PlistXmlParser.nonWsMask16(Simd16<u8>.load(data, at: p +% 16), vSp, vTab, vLf, vCr, vAll)
            let m2 = PlistXmlParser.nonWsMask16(Simd16<u8>.load(data, at: p +% 32), vSp, vTab, vLf, vCr, vAll)
            let m3 = PlistXmlParser.nonWsMask16(Simd16<u8>.load(data, at: p +% 48), vSp, vTab, vLf, vCr, vAll)
            if (m0 | m1 | m2 | m3).anyNonzero() { return PlistXmlParser.clampLim(p +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), lim: lim) }
            p +%= 64
        }
        while lim -% p >= 16 invariant p >= start && p <= lim limit lim -% p {
            let mask: u32 = PlistXmlParser.nonWsMask16(Simd16<u8>.load(data, at: p), vSp, vTab, vLf, vCr, vAll).movemask()
            if mask != 0 { return PlistXmlParser.clampLim(p +% (Bits.trailingZeros32(mask) as usize), lim: lim) }
            p +%= 16
        }
        while p < lim && PlistXmlParser.isWs(data[p]) invariant p >= start && p <= lim limit 16 { p +%= 1 }
        p
    }
    private @target(scalar) static fun skipWs64(_ data: Span<u8>, from start: usize, lim: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= lim && lim <= data.count; ensures result >= start && result <= lim } {
        var p: usize = start
        while p < lim && PlistXmlParser.isWs(data[p]) invariant p >= start && p <= lim limit lim -% p { p +%= 1 }
        p
    }
    private static fun sliceEq(_ data: Span<u8>, off: usize, len: usize, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if len != pat.count || off > data.count || len > data.count -% off { return false }
        for i in 0..len { if data[off +% i] != pat[i] { return false } }
        true
    }
    private static fun findSubstr(_ data: Span<u8>, from: usize, _ pat: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if pat.count == 0 || from > data.count || data.count -% from < pat.count { return data.count +% 1 }
        let lim: usize = data.count -% pat.count +% 1
        let first: u8 = pat[0]
        var i: usize = from
        while i < lim limit data.count {
            let hit: usize = PlistXmlParser.findByte64(data, from: i, lim: lim, first)
            if hit >= lim { break }
            if pat.count == 1 || PlistXmlParser.sliceEq(data, off: hit, len: pat.count, pat) { return hit }
            i = hit +% 1
        }
        data.count +% 1
    }

    /// Returns `true` iff `data` has an XML `<plist ...>...</plist>` wrapper.
    pub static fun isXmlPlist(_ data: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let open: usize = PlistXmlParser.findSubstr(data, from: 0, b"<plist")
        open <= data.count && PlistXmlParser.findSubstr(data, from: open +% 6, b"</plist>") <= data.count
    }

    private static fun skipMetaTag(_ data: Span<u8>, p: usize) throws(PlistError) -> usize {
        if PlistXmlParser.sliceEq(data, off: p, len: 4, b"<!--") {
            let end: usize = PlistXmlParser.findSubstr(data, from: p +% 4, b"-->")
            if end > data.count { throw PlistError.unexpectedEof }
            return end +% 3
        }
        if PlistXmlParser.sliceEq(data, off: p, len: 2, b"<?") {
            let end: usize = PlistXmlParser.findSubstr(data, from: p +% 2, b"?>")
            if end > data.count { throw PlistError.unexpectedEof }
            return end +% 2
        }
        if PlistXmlParser.sliceEq(data, off: p, len: 9, b"<!DOCTYPE") {
            let end: usize = PlistXmlParser.findSubstr(data, from: p +% 9, b">")
            if end > data.count { throw PlistError.unexpectedEof }
            for j in (p +% 9)..end { if data[j] == '[' { throw PlistError.forbiddenDtd } }
            return end +% 1
        }
        if PlistXmlParser.sliceEq(data, off: p, len: 8, b"<!ENTITY") { throw PlistError.forbiddenDtd }
        p
    }

    private static fun skipWsAndMeta(_ data: Span<u8>, from: usize) throws(PlistError) -> usize {
        var p: usize = from
        if p == 0 && data.count >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF { p = 3 }
        while p < data.count limit data.count {
            p = PlistXmlParser.skipWs64(data, from: p, lim: data.count)
            if p >= data.count { break }
            let nxt: usize = try PlistXmlParser.skipMetaTag(data, p: p)
            if nxt == p { break }
            p = nxt
        }
        p
    }

    private static fun isLegalXml10Char(_ cp: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        cp == 0x09 || cp == 0x0A || cp == 0x0D
            || (cp >= 0x20 && cp <= 0xD7FF)
            || (cp >= 0xE000 && cp <= 0xFFFD)
            || (cp >= 0x1_0000 && cp <= 0x10_FFFF)
    }

    private static fun decodeNumericEntity(_ data: Span<u8>, start: usize, end: usize, out: inout String) throws(PlistError) {
        if start >= end { throw PlistError.malformedSyntax }
        let isHex: bool = data[start] == 'x' || data[start] == 'X'
        let digStart: usize = isHex ? (start +% 1) : start
        if digStart >= end || end -% digStart > 8 { throw PlistError.malformedSyntax }
        var cp: u32 = 0
        for i in digStart..end {
            let b: u8 = data[i]
            if isHex {
                let d: u8 = AsciiNum.hexNibble(b)
                if d >= 16 { throw PlistError.malformedSyntax }
                cp = (cp << 4) | (d as u32)
            } else {
                if b < '0' || b > '9' { throw PlistError.malformedSyntax }
                cp = cp *% 10 +% ((b -% '0') as u32)
            }
        }
        if !PlistXmlParser.isLegalXml10Char(cp) { throw PlistError.malformedSyntax }
        _ = UTF8.writeCodePoint(to: &out, cp)
    }

    private static fun decodeXmlTextInto(_ data: Span<u8>, off: usize, len: usize, out: inout String) throws(PlistError) {
        let lim: usize = off +% len
        var p: usize = off
        while p < lim limit len {
            let amp: usize = PlistXmlParser.findByte64(data, from: p, lim: lim, '&')
            if amp > p { out.appendBytes(data[p..amp]) }
            if amp >= lim { break }
            let semi: usize = PlistXmlParser.findByte64(data, from: amp +% 1, lim: lim, ';')
            if semi >= lim || semi <= amp +% 1 { throw PlistError.malformedSyntax }
            let eOff: usize = amp +% 1
            let eLen: usize = semi -% eOff
            if data[eOff] == '#' {
                try PlistXmlParser.decodeNumericEntity(data, start: eOff +% 1, end: semi, &out)
            } else if PlistXmlParser.sliceEq(data, off: eOff, len: eLen, b"amp") { out.append('&') }
            else if PlistXmlParser.sliceEq(data, off: eOff, len: eLen, b"lt") { out.append('<') }
            else if PlistXmlParser.sliceEq(data, off: eOff, len: eLen, b"gt") { out.append('>') }
            else if PlistXmlParser.sliceEq(data, off: eOff, len: eLen, b"quot") { out.append('"') }
            else if PlistXmlParser.sliceEq(data, off: eOff, len: eLen, b"apos") { out.append('\'') }
            else { throw PlistError.malformedSyntax }
            p = semi +% 1
        }
    }

    private static fun trimSpan(_ data: Span<u8>, off: usize, len: usize, outLo: inout Span<usize>, outHi: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires outLo.count >= 1 && outHi.count >= 1 } {
        var lo: usize = off
        var hi: usize = off +% len
        while lo < hi && PlistXmlParser.isWs(data[lo]) limit len { lo +%= 1 }
        while hi > lo && PlistXmlParser.isWs(data[hi -% 1]) limit len { hi -%= 1 }
        outLo[0] = lo
        outHi[0] = hi
    }

    private static fun addU64OrI64(_ v: u64, doc: inout PlistDocument) -> u32 {
        v > 0x7FFF_FFFF_FFFF_FFFF ? doc.addUInt(v) : doc.addInt(v as i64)
    }

    private static fun decodeIntNode(_ data: Span<u8>, off: usize, len: usize, doc: inout PlistDocument) throws(PlistError) -> u32 {
        var lo = Span<usize>(stack: 1)
        var hi = Span<usize>(stack: 1)
        PlistXmlParser.trimSpan(data, off: off, len: len, &lo, &hi)
        let s: usize = lo[0]
        let e: usize = hi[0]
        if s >= e { throw PlistError.malformedSyntax }
        if e -% s > 2 && data[s] == '0' && (data[s +% 1] == 'x' || data[s +% 1] == 'X') {
            let hx: ParsedU64 = AsciiNum.parseHexU64Checked(data, start: s +% 2, end: e)
            if !hx.valid { throw PlistError.malformedSyntax }
            return PlistXmlParser.addU64OrI64(hx.value, &doc)
        }
        if data[s] == '-' {
            let pi: ParsedI64 = AsciiNum.parseI64Checked(data, start: s, end: e)
            if !pi.valid { throw PlistError.malformedSyntax }
            return doc.addInt(pi.value)
        }
        let pu: ParsedU64 = AsciiNum.parseU64Checked(data, start: data[s] == '+' ? (s +% 1) : s, end: e)
        if !pu.valid { throw PlistError.malformedSyntax }
        PlistXmlParser.addU64OrI64(pu.value, &doc)
    }

    private static fun decodeRealNode(_ data: Span<u8>, off: usize, len: usize, doc: inout PlistDocument) throws(PlistError) -> u32 {
        var lo = Span<usize>(stack: 1)
        var hi = Span<usize>(stack: 1)
        PlistXmlParser.trimSpan(data, off: off, len: len, &lo, &hi)
        let s: usize = lo[0]
        let n: usize = hi[0] -% s
        if n == 0 { throw PlistError.malformedSyntax }
        if PlistXmlParser.sliceEq(data, off: s, len: n, b"nan") || PlistXmlParser.sliceEq(data, off: s, len: n, b"NaN") {
            return doc.addReal(Math.bitsToF64(0x7FF8_0000_0000_0000), wasF32: false)
        }
        if PlistXmlParser.sliceEq(data, off: s, len: n, b"+infinity") || PlistXmlParser.sliceEq(data, off: s, len: n, b"infinity") || PlistXmlParser.sliceEq(data, off: s, len: n, b"inf") || PlistXmlParser.sliceEq(data, off: s, len: n, b"+inf") {
            return doc.addReal(Math.bitsToF64(0x7FF0_0000_0000_0000), wasF32: false)
        }
        if PlistXmlParser.sliceEq(data, off: s, len: n, b"-infinity") || PlistXmlParser.sliceEq(data, off: s, len: n, b"-inf") {
            return doc.addReal(Math.bitsToF64(0xFFF0_0000_0000_0000), wasF32: false)
        }
        let pf: ParsedF64 = AsciiNum.parseF64Checked(data, start: s, end: hi[0])
        if !pf.valid { throw PlistError.malformedSyntax }
        doc.addReal(pf.value, wasF32: false)
    }

    private static fun decodeDateNode(_ data: Span<u8>, off: usize, len: usize, doc: inout PlistDocument) throws(PlistError) -> u32 {
        var lo = Span<usize>(stack: 1)
        var hi = Span<usize>(stack: 1)
        PlistXmlParser.trimSpan(data, off: off, len: len, &lo, &hi)
        let n: usize = hi[0] -% lo[0]
        if n < 20 { throw PlistError.invalidDate }
        do {
            let unixSec: i64 = try RFC3339.parse(data[lo[0]..hi[0]], length: n)
            let appleSec = (unixSec -% 978_307_200) as f64
            return doc.addDate(appleSec)
        } catch _ {
            throw PlistError.invalidDate
        }
    }

    private static fun decodeDataNode(_ data: Span<u8>, off: usize, len: usize, maxArena: usize, doc: inout PlistDocument) throws(PlistError) -> u32 {
        var clean = String(capacity: 64)
        defer { clean.release() }
        for i in 0..len {
            let b: u8 = data[off +% i]
            if !PlistXmlParser.isWs(b) { clean.append(b) }
        }
        if clean.count == 0 { return doc.addData(data[0..0]) }
        let decCap: usize = (clean.count / 4 +% 1) *% 3
        if doc.arenaBytes +% decCap > maxArena { throw PlistError.limitExceeded }
        var out = Span<u8>.allocate(count: decCap +% 4)
        var cleanSpan = Span<u8>.allocate(count: clean.count)
        defer { out.deallocate()
            cleanSpan.deallocate() }
        let cn: usize = clean.copyInto(&cleanSpan, at: 0)
        do {
            let n: usize = try Base64.decode(cleanSpan[0..cn], &out, url: false)
            return doc.addData(out[0..n])
        } catch _ { throw PlistError.invalidBase64 }
    }

    private static fun readTagName(_ data: Span<u8>, from: usize, tOff: inout Span<usize>, tLen: inout Span<usize>, flags: inout Span<u8>) throws(PlistError) -> usize
    spec { requires tOff.count >= 1 && tLen.count >= 1 && flags.count >= 1 } {
        if from >= data.count || data[from] != '<' { throw PlistError.malformedSyntax }
        let gt: usize = PlistXmlParser.findSubstr(data, from: from +% 1, b">")
        if gt > data.count || gt <= from +% 1 { throw PlistError.unexpectedEof }
        let isClose: bool = data[from +% 1] == '/'
        let isSelf: bool = !isClose && data[gt -% 1] == '/'
        let ns: usize = from +% (isClose ? 2 : 1)
        let lim: usize = isSelf ? (gt -% 1) : gt
        var ne: usize = ns
        while ne < lim && !PlistXmlParser.isWs(data[ne]) limit data.count { ne +%= 1 }
        tOff[0] = ns
        tLen[0] = ne -% ns
        flags[0] = (isClose ? 1 : 0) | (isSelf ? 2 : 0)
        gt +% 1
    }

    private static fun attachXmlChild(
        doc: inout PlistDocument, frames: inout Span<u32>, depth: usize, childId: u32, rejectDup: bool
    ) throws(PlistError) {
        if depth == 0 {
            if doc.root != PlistDocument.noNode { throw PlistError.malformedSyntax }
            doc.root = childId
            return
        }
        let f: usize = (depth -% 1) *% 3
        let pNode: u32 = frames[f]
        if frames[f +% 1] == PlistKind.array {
            let _ok: bool = doc.arrayAppend(pNode, childId)
            return
        }
        let pk: u32 = frames[f +% 2]
        if pk == PlistDocument.noNode { throw PlistError.malformedSyntax }
        frames[f +% 2] = PlistDocument.noNode
        if !doc.dictPutNode(pNode, keyNode: pk, valNode: childId, rejectDuplicate: rejectDup) { throw PlistError.duplicateKey }
    }

    private static fun closeTagFor(_ data: Span<u8>, tOff: usize, tLen: usize) -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"string") { return b"</string>" }
        if PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"integer") { return b"</integer>" }
        if PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"real") { return b"</real>" }
        if PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"date") { return b"</date>" }
        PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"data") ? b"</data>" : b""
    }

    private static fun decodeScalarBody(
        _ data: Span<u8>, _ ct: Span<u8>, bodyStart: usize, bodyLen: usize,
        _ opts: PlistOptions, doc: inout PlistDocument
    ) throws(PlistError) -> u32 {
        if ct.count == 9 {
            var tmp = String(capacity: 64)
            defer { tmp.release() }
            try PlistXmlParser.decodeXmlTextInto(data, off: bodyStart, len: bodyLen, &tmp)
            if doc.arenaBytes +% tmp.count > opts.maxArenaBytes { throw PlistError.limitExceeded }
            let sub: Substring = tmp.asSubstring()
            return doc.addStringSub(sub)
        }
        if ct.count == 10 { return try PlistXmlParser.decodeIntNode(data, off: bodyStart, len: bodyLen, &doc) }
        if ct[2] == 'r' { return try PlistXmlParser.decodeRealNode(data, off: bodyStart, len: bodyLen, &doc) }
        if ct[5] == 'e' { return try PlistXmlParser.decodeDateNode(data, off: bodyStart, len: bodyLen, &doc) }
        try PlistXmlParser.decodeDataNode(data, off: bodyStart, len: bodyLen, maxArena: opts.maxArenaBytes, &doc)
    }

    private static fun parseScalarElement(
        _ data: Span<u8>, tOff: usize, tLen: usize, bodyStart: usize, isSelf: bool,
        _ opts: PlistOptions, doc: inout PlistDocument, nextPos: inout Span<usize>
    ) throws(PlistError) -> u32
    spec { requires nextPos.count >= 1 } {
        if PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"true") || PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"false") {
            let isT: bool = data[tOff] == 't'
            if isSelf { nextPos[0] = bodyStart
                return doc.addBool(isT) }
            let ct: Span<u8> = isT ? b"</true>" : b"</false>"
            let end: usize = PlistXmlParser.findSubstr(data, from: bodyStart, ct)
            if end > data.count { throw PlistError.unexpectedEof }
            nextPos[0] = end +% ct.count
            return doc.addBool(isT)
        }
        let ct: Span<u8> = PlistXmlParser.closeTagFor(data, tOff: tOff, tLen: tLen)
        if ct.count == 0 { throw PlistError.malformedSyntax }
        var bodyLen: usize = 0
        if isSelf { nextPos[0] = bodyStart } else {
            let end: usize = PlistXmlParser.findSubstr(data, from: bodyStart, ct)
            if end > data.count { throw PlistError.unexpectedEof }
            bodyLen = end -% bodyStart
            nextPos[0] = end +% ct.count
        }
        try PlistXmlParser.decodeScalarBody(data, ct, bodyStart: bodyStart, bodyLen: bodyLen, opts, &doc)
    }

    private static fun parseKeyTag(
        _ data: Span<u8>, bodyStart: usize, isSelf: bool, _ opts: PlistOptions,
        frames: inout Span<u32>, depth: usize, doc: inout PlistDocument
    ) throws(PlistError) -> usize {
        if depth == 0 || frames[(depth -% 1) *% 3 +% 1] != PlistKind.dict || frames[(depth -% 1) *% 3 +% 2] != PlistDocument.noNode {
            throw PlistError.malformedSyntax
        }
        var end: usize = bodyStart
        var nextP: usize = bodyStart
        if !isSelf {
            end = PlistXmlParser.findSubstr(data, from: bodyStart, b"</key>")
            if end > data.count { throw PlistError.unexpectedEof }
            nextP = end +% 6
        }
        var tmp = String(capacity: 64)
        defer { tmp.release() }
        try PlistXmlParser.decodeXmlTextInto(data, off: bodyStart, len: end -% bodyStart, &tmp)
        if doc.arenaBytes +% tmp.count > opts.maxArenaBytes { throw PlistError.limitExceeded }
        let sub: Substring = tmp.asSubstring()
        frames[(depth -% 1) *% 3 +% 2] = doc.addStringSub(sub)
        nextP
    }

    private static fun closeXmlElement(
        _ data: Span<u8>, tOff: usize, tLen: usize, frames: Span<u32>,
        depthBox: inout Span<usize>, _ doc: PlistDocument, doneOut: inout Span<bool>
    ) throws(PlistError) {
        let depth: usize = depthBox[0]
        if PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"plist") {
            if depth != 0 || doc.root == PlistDocument.noNode { throw PlistError.malformedSyntax }
            doneOut[0] = true
            return
        }
        if depth == 0 { throw PlistError.malformedSyntax }
        let f: usize = (depth -% 1) *% 3
        let wantArr: bool = frames[f +% 1] == PlistKind.array
        if wantArr && !PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"array") { throw PlistError.malformedSyntax }
        if !wantArr && (!PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"dict") || frames[f +% 2] != PlistDocument.noNode) { throw PlistError.malformedSyntax }
        depthBox[0] = depth -% 1
    }

    private static fun stepXmlElement(
        _ data: Span<u8>, tOff: usize, tLen: usize, afterTag: usize, flags: u8,
        maxD: usize, _ opts: PlistOptions, frames: inout Span<u32>, depthBox: inout Span<usize>,
        doc: inout PlistDocument, doneOut: inout Span<bool>
    ) throws(PlistError) -> usize {
        if (flags & 1) != 0 {
            try PlistXmlParser.closeXmlElement(data, tOff: tOff, tLen: tLen, frames, &depthBox, doc, &doneOut)
            return afterTag
        }
        let depth: usize = depthBox[0]
        let isSelf: bool = (flags & 2) != 0
        if PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"key") {
            return try PlistXmlParser.parseKeyTag(data, bodyStart: afterTag, isSelf: isSelf, opts, &frames, depth: depth, &doc)
        }
        if doc.nodeCount >= (opts.maxNodes as usize) { throw PlistError.limitExceeded }
        if PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"dict") || PlistXmlParser.sliceEq(data, off: tOff, len: tLen, b"array") {
            let isD: bool = data[tOff] == 'd'
            let cid: u32 = isD ? doc.addDict() : doc.addArray()
            try PlistXmlParser.attachXmlChild(&doc, &frames, depth: depth, childId: cid, rejectDup: opts.rejectDuplicateKeys)
            if !isSelf {
                if depth >= maxD { throw PlistError.limitExceeded }
                let f: usize = depth *% 3
                frames[f] = cid
                frames[f +% 1] = isD ? PlistKind.dict : PlistKind.array
                frames[f +% 2] = PlistDocument.noNode
                depthBox[0] = depth +% 1
            }
            return afterTag
        }
        var nextP = Span<usize>(stack: 1)
        let sid: u32 = try PlistXmlParser.parseScalarElement(data, tOff: tOff, tLen: tLen, bodyStart: afterTag, isSelf: isSelf, opts, &doc, &nextP)
        try PlistXmlParser.attachXmlChild(&doc, &frames, depth: depth, childId: sid, rejectDup: opts.rejectDuplicateKeys)
        nextP[0]
    }

    /// Parses an Apple XML 1.0 plist buffer into a `linear` `PlistDocument` (iterative, XXE/DTD-safe).
    pub static fun parse(_ data: Span<u8>, options: PlistOptions = PlistOptions.defaults()) throws(PlistError) -> PlistDocument {
        var p: usize = try PlistXmlParser.skipWsAndMeta(data, from: 0)
        var tOff = Span<usize>(stack: 1)
        var tLen = Span<usize>(stack: 1)
        var flags = Span<u8>(stack: 1)
        p = try PlistXmlParser.readTagName(data, from: p, &tOff, &tLen, &flags)
        if (flags[0] & 3) != 0 || !PlistXmlParser.sliceEq(data, off: tOff[0], len: tLen[0], b"plist") { throw PlistError.invalidFormat }
        var doc = PlistDocument(format: PlistFormat.xml)
        defer(on_error) { doc.release() }
        let maxD: usize = (options.maxDepth as usize) <= 512 ? (options.maxDepth as usize) : 512
        var frames = Span<u32>.allocate(count: (maxD +% 2) *% 3)
        defer { frames.deallocate() }
        var depthBox = Span<usize>(stack: 1)
        var done = Span<bool>(stack: 1)
        while p < data.count && done[0] == false limit data.count {
            p = try PlistXmlParser.skipWsAndMeta(data, from: p)
            if p >= data.count { throw PlistError.unexpectedEof }
            let afterTag: usize = try PlistXmlParser.readTagName(data, from: p, &tOff, &tLen, &flags)
            p = try PlistXmlParser.stepXmlElement(data, tOff: tOff[0], tLen: tLen[0], afterTag: afterTag, flags: flags[0], maxD: maxD, options, &frames, &depthBox, &doc, &done)
        }
        if done[0] == false || depthBox[0] != 0 || doc.root == PlistDocument.noNode { throw PlistError.unexpectedEof }
        doc
    }
}
