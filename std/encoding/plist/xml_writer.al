/// Canonical Apple XML 1.0 Plist Serializer (`al.std.encoding.plist.xml_writer`).
///
/// Reuses `al.std.text.markup.xml_writer.XMLWriter` for XML 1.0 §2.2 safe escaping, `Base64.encode`
/// (68-column wrapped `<data>`), and `RFC3339.format` (Apple epoch -> ISO-8601 UTC `<date>`), emitting
/// sorted dictionary keys and canonical `<dict><key>CF$UID</key><integer>N</integer></dict>` UIDs.
///
/// ```al
/// var doc: PlistDocument = PlistDocument.emptyDict()
/// defer { doc.release() }
/// let r: u32 = doc.root
/// let _ok: bool = doc.setBool(r, key: b"RunAtLoad", value: true)
/// var xml: String = PlistXmlWriter.encode(doc)
/// defer { xml.release() }
/// xml.count > 120
/// ```
proven mod al.std.encoding.plist.xml_writer

use al.std.collections.array
use al.std.encoding.base64
use al.std.encoding.plist.document
use al.std.math.float_math
use al.std.text.markup.xml_writer
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream
use al.std.time.iso8601

/// Canonical Apple XML 1.0 plist serializer (`plutil -convert xml1` compatible).
pub struct PlistXmlWriter: Sendable {
    private static fun writeIndent(out: inout String, depth: usize, pretty: bool) {
        if !pretty { return }
        for _ in 0..depth { out.append('\t') }
    }

    @inline(always)
    private static fun xmlUnsafeMask16(_ v: Simd16<u8>, _ vLo: Simd16<u8>, _ vSpan: Simd16<u8>, _ vAmp: Simd16<u8>, _ vLt: Simd16<u8>, _ vGt: Simd16<u8>) -> Simd16<u8>
    spec { effects no_alloc, no_recursion } {
        v.sub(vLo).min(vSpan).eqMask(vSpan) | v.eqMask(vAmp) | v.eqMask(vLt) | v.eqMask(vGt)
    }

    @inline(always)
    private static fun isXmlSpecialByte(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        b < 0x20 || b >= 0x7F || b == '&' || b == '<' || b == '>'
    }

    @inline(always)
    private static fun clampEnd(_ target: usize, end: usize) -> usize spec { effects no_alloc, no_recursion } {
        target <= end ? target : end
    }

    /// Single-proxy `@target(simd)` 64B `anyNonzero + movemask64` + 16B scan for XML special/control/non-ASCII bytes.
    private @target(simd) static fun findXmlSpecial64(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count; ensures result >= start && result <= end } {
        var i: usize = start
        let vLo = Simd16<u8>.splat(0x20)
        let vSpan = Simd16<u8>.splat(95)
        let vAmp = Simd16<u8>.splat('&')
        let vLt = Simd16<u8>.splat('<')
        let vGt = Simd16<u8>.splat('>')
        while end -% i >= 64 invariant i >= start && i <= end limit end -% i {
            let m0 = PlistXmlWriter.xmlUnsafeMask16(Simd16<u8>.load(src, at: i), vLo, vSpan, vAmp, vLt, vGt)
            let m1 = PlistXmlWriter.xmlUnsafeMask16(Simd16<u8>.load(src, at: i +% 16), vLo, vSpan, vAmp, vLt, vGt)
            let m2 = PlistXmlWriter.xmlUnsafeMask16(Simd16<u8>.load(src, at: i +% 32), vLo, vSpan, vAmp, vLt, vGt)
            let m3 = PlistXmlWriter.xmlUnsafeMask16(Simd16<u8>.load(src, at: i +% 48), vLo, vSpan, vAmp, vLt, vGt)
            if (m0 | m1 | m2 | m3).anyNonzero() { return PlistXmlWriter.clampEnd(i +% (Bits.trailingZeros64(m0.movemask64(m1, m2, m3)) as usize), end: end) }
            i +%= 64
        }
        while end -% i >= 16 invariant i >= start && i <= end limit end -% i {
            let mask: u32 = PlistXmlWriter.xmlUnsafeMask16(Simd16<u8>.load(src, at: i), vLo, vSpan, vAmp, vLt, vGt).movemask()
            if mask != 0 { return PlistXmlWriter.clampEnd(i +% (Bits.trailingZeros32(mask) as usize), end: end) }
            i +%= 16
        }
        while i < end invariant i >= start && i <= end limit 16 {
            if PlistXmlWriter.isXmlSpecialByte(src[i]) { return i }
            i +%= 1
        }
        end
    }

    private @target(scalar) static fun findXmlSpecial64(_ src: Span<u8>, from start: usize, end: usize) -> usize
    spec { effects no_alloc, no_recursion; requires start <= end && end <= src.count; ensures result >= start && result <= end } {
        var i: usize = start
        while i < end invariant i >= start && i <= end limit end -% i {
            let b: u8 = src[i]
            if b < 0x20 || b >= 0x7F || b == '&' || b == '<' || b == '>' { return i }
            i +%= 1
        }
        end
    }

    private static fun isIllegalXml10Triplet(_ raw: Span<u8>, at i: usize, length n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires n <= raw.count } {
        if i +% 2 >= n { return false }
        let b0: u8 = raw[i]
        let b1: u8 = raw[i +% 1]
        let b2: u8 = raw[i +% 2]
        (b0 == 0xED && b1 >= 0xA0 && b1 <= 0xBF && b2 >= 0x80 && b2 <= 0xBF)
            || (b0 == 0xEF && b1 == 0xBF && (b2 == 0xBE || b2 == 0xBF))
    }

    /// Streams XML-1.0-safe text `raw[0..n)` directly into `out` using 64B SIMD plain-run bulk appends (`0` extra scratch).
    private static fun writeEscapedSpan(out: inout String, _ raw: Span<u8>, length n: usize) {
        var pos: usize = 0
        while pos < n limit n +% 1 {
            let hit: usize = PlistXmlWriter.findXmlSpecial64(raw, from: pos, end: n)
            if hit > pos { out.appendBytes(raw[pos..hit]) }
            if hit >= n { break }
            if PlistXmlWriter.isIllegalXml10Triplet(raw, at: hit, length: n) {
                pos = hit +% 3
                continue
            }
            let b: u8 = raw[hit]
            if b == '&' { out.appendBytes(b"&amp;") }
            else if b == '<' { out.appendBytes(b"&lt;") }
            else if b == '>' { out.appendBytes(b"&gt;") }
            else if XMLWriter.isValidXml10Byte(b) { out.append(b) }
            pos = hit +% 1
        }
    }

    private static fun writeEscapedSub(out: inout String, _ sub: Substring) {
        if sub.count == 0 { return }
        if sub.count <= 256 {
            var stk = Span<u8>(stack: 256)
            let n: usize = sub.copyInto(&stk, at: 0)
            PlistXmlWriter.writeEscapedSpan(&out, stk, length: n)
            return
        }
        var raw = Span<u8>.allocate(count: sub.count)
        defer { raw.deallocate() }
        let n: usize = sub.copyInto(&raw, at: 0)
        PlistXmlWriter.writeEscapedSpan(&out, raw, length: n)
    }

    private static fun writeBase64Wrapped(out: inout String, _ sub: Substring, depth: usize, pretty: bool) {
        if sub.count == 0 {
            out.appendBytes(b"<data></data>")
            return
        }
        var raw = Span<u8>.allocate(count: sub.count)
        let encCap: usize = Base64.encodedLength(sub.count)
        var b64 = Span<u8>.allocate(count: encCap +% 4)
        defer { raw.deallocate()
            b64.deallocate() }
        let n: usize = sub.copyInto(&raw, at: 0)
        let en: usize = Base64.encode(raw[0..n], &b64, url: false)
        out.appendBytes(pretty ? b"<data>\n" : b"<data>")
        var pos: usize = 0
        while pos < en limit en {
            let chunk: usize = (en -% pos) > 68 ? 68 : (en -% pos)
            if pretty { PlistXmlWriter.writeIndent(&out, depth: depth, pretty: true) }
            out.appendBytes(b64[pos..(pos +% chunk)])
            if pretty { out.append('\n') }
            pos +%= chunk
        }
        if pretty { PlistXmlWriter.writeIndent(&out, depth: depth, pretty: true) }
        out.appendBytes(b"</data>")
    }

    private static fun writeRealValue(out: inout String, bits: u64) {
        out.appendBytes(b"<real>")
        let exp: u64 = (bits >> 52) & 0x7FF
        let frac: u64 = bits & 0x000F_FFFF_FFFF_FFFF
        if exp == 0x7FF {
            if frac != 0 { out.appendBytes(b"nan") }
            else if (bits >> 63) != 0 { out.appendBytes(b"-infinity") }
            else { out.appendBytes(b"+infinity") }
        } else {
            let v: f64 = Math.bitsToF64(bits)
            if (bits >> 63) != 0 && v == 0.0 {
                out.appendBytes(b"-0.0")
            } else {
                out.appendFixed(v, decimals: 6)
            }
        }
        out.appendBytes(b"</real>")
    }

    private static fun writeScalar(out: inout String, _ doc: PlistDocument, nodeId: u32, depth: usize, pretty: bool) {
        let n: PlistNode = doc.nodeAt(nodeId)
        let k = n.kind as u32
        if k == PlistKind.boolTrue { out.appendBytes(b"<true/>")
            return }
        if k == PlistKind.boolFalse || k == PlistKind.nullVal { out.appendBytes(b"<false/>")
            return }
        if k == PlistKind.signedInt {
            out.appendBytes(b"<integer>")
            out.appendI64(n.payload as i64)
            out.appendBytes(b"</integer>")
            return
        }
        if k == PlistKind.unsignedInt {
            out.appendBytes(b"<integer>")
            out.appendU64(n.payload)
            out.appendBytes(b"</integer>")
            return
        }
        if k == PlistKind.real { PlistXmlWriter.writeRealValue(&out, bits: n.payload)
            return }
        if k == PlistKind.date {
            let appleSec: f64 = Math.bitsToF64(n.payload)
            var unixSec: i64 = 978_307_200
            if appleSec >= -4503599627370495.0 && appleSec <= 4503599627370495.0 {
                unixSec = (appleSec as i64) +% 978_307_200
            }
            var db = Span<u8>(stack: 32)
            let dn: usize = RFC3339.format(unixSec, &db, at: 0)
            out.appendBytes(b"<date>")
            out.appendBytes(db[0..dn])
            out.appendBytes(b"</date>")
            return
        }
        if k == PlistKind.uid {
            out.appendBytes(b"<dict><key>CF$UID</key><integer>")
            out.appendU64(n.payload & 0xFFFF_FFFF)
            out.appendBytes(b"</integer></dict>")
            return
        }
        if k == PlistKind.data { PlistXmlWriter.writeBase64Wrapped(&out, doc.nodeSubstring(nodeId), depth: depth, pretty: pretty)
            return }
        out.appendBytes(b"<string>")
        PlistXmlWriter.writeEscapedSub(&out, doc.nodeSubstring(nodeId))
        out.appendBytes(b"</string>")
    }

    private static fun appendContainerItems(_ doc: PlistDocument, nodeId: u32, isDict: bool, cnt: usize, items: inout Array<u32>) {
        if isDict {
            var ks = Span<u32>.allocate(count: cnt)
            var vs = Span<u32>.allocate(count: cnt)
            defer { ks.deallocate()
                vs.deallocate() }
            let n: usize = doc.collectDictEntries(nodeId, &ks, &vs)
            doc.sortDictEntries(&ks, &vs, count: n)
            for i in 0..n { items.append(ks[i])
                items.append(vs[i]) }
            return
        }
        var cs = Span<u32>.allocate(count: cnt)
        defer { cs.deallocate() }
        let n: usize = doc.collectArrayItems(nodeId, &cs)
        for i in 0..n { items.append(cs[i]) }
    }

    private static fun pushNodeFrame(
        _ doc: PlistDocument, nodeId: u32, depth: usize, pretty: bool,
        out: inout String, stack: inout Array<u64>, items: inout Array<u32>
    ) {
        let k: u32 = doc.nodeKind(nodeId)
        if k != PlistKind.array && k != PlistKind.set && k != PlistKind.dict {
            PlistXmlWriter.writeIndent(&out, depth: depth, pretty: pretty)
            PlistXmlWriter.writeScalar(&out, doc, nodeId: nodeId, depth: depth, pretty: pretty)
            if pretty { out.append('\n') }
            return
        }
        let isDict: bool = k == PlistKind.dict
        let cnt: usize = isDict ? doc.dictCount(nodeId) : doc.arrayCount(nodeId)
        PlistXmlWriter.writeIndent(&out, depth: depth, pretty: pretty)
        if cnt == 0 {
            out.appendBytes(isDict ? b"<dict/>" : b"<array/>")
            if pretty { out.append('\n') }
            return
        }
        out.appendBytes(isDict ? b"<dict>" : b"<array>")
        if pretty { out.append('\n') }
        let base = items.count as u32
        PlistXmlWriter.appendContainerItems(doc, nodeId: nodeId, isDict: isDict, cnt: cnt, &items)
        stack.append((isDict ? 1 : 0) | ((depth as u64) << 1))
        stack.append((base as u64) | ((cnt as u64) << 32))
        stack.append(0)
    }

    /// Serializes `doc` into canonical Apple XML 1.0 plist bytes (`0` leaks, iterative `no_recursion`).
    pub static fun encode(_ doc: PlistDocument, pretty: bool = true) -> String {
        var out = String(capacity: 256)
        if doc.root == PlistDocument.noNode || doc.nodeCount == 0 { return out }
        out.appendBytes(b"<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n<plist version=\"1.0\">\n")
        var stack = Array<u64>()
        var items = Array<u32>()
        defer { stack.release()
            items.release() }
        PlistXmlWriter.pushNodeFrame(doc, nodeId: doc.root, depth: 0, pretty: pretty, &out, &stack, &items)
        var steps: usize = 0
        let maxSteps: usize = doc.nodeCount *% 4 +% 64
        while stack.count >= 3 && steps < maxSteps limit maxSteps {
            steps +%= 1
            let top: usize = stack.count -% 3
            let hdr: u64 = stack.get(top)
            let isDict: bool = (hdr & 1) != 0
            let depth = (hdr >> 1) as usize
            let meta: u64 = stack.get(top +% 1)
            let base = (meta & 0xFFFF_FFFF) as usize
            let cnt = (meta >> 32) as usize
            let idx = stack.get(top +% 2) as usize
            if idx < cnt {
                stack.set(top +% 2, (idx +% 1) as u64)
                if isDict {
                    let kn: u32 = items.get(base +% (idx *% 2))
                    let vn: u32 = items.get(base +% (idx *% 2) +% 1)
                    PlistXmlWriter.writeIndent(&out, depth: depth +% 1, pretty: pretty)
                    out.appendBytes(b"<key>")
                    PlistXmlWriter.writeEscapedSub(&out, doc.nodeSubstring(kn))
                    out.appendBytes(pretty ? b"</key>\n" : b"</key>")
                    PlistXmlWriter.pushNodeFrame(doc, nodeId: vn, depth: depth +% 1, pretty: pretty, &out, &stack, &items)
                } else {
                    let cn: u32 = items.get(base +% idx)
                    PlistXmlWriter.pushNodeFrame(doc, nodeId: cn, depth: depth +% 1, pretty: pretty, &out, &stack, &items)
                }
            } else {
                let _p2: u64 = stack.popOr(0)
                let _p1: u64 = stack.popOr(0)
                let _p0: u64 = stack.popOr(0)
                PlistXmlWriter.writeIndent(&out, depth: depth, pretty: pretty)
                out.appendBytes(isDict ? b"</dict>" : b"</array>")
                if pretty { out.append('\n') }
            }
        }
        out.appendBytes(b"</plist>\n")
        out
    }

    /// Streams canonical Apple XML 1.0 plist bytes directly into any `TextOutputStream` (`TextSpanSink`, `String`, `File`; zero caller scratch!).
    pub static fun write(to out: inout some TextOutputStream, _ doc: PlistDocument, pretty: bool = true) -> bool {
        var encoded: String = PlistXmlWriter.encode(doc, pretty: pretty)
        defer { encoded.release() }
        guard !encoded.isEmpty else { return false }
        out.write(text: encoded.utf8)
    }

    /// Buffer-free helper returning canonical Apple XML 1.0 plist `String?` (`nil` on empty/unrooted document).
    pub static fun toString(_ doc: PlistDocument, pretty: bool = true) -> String? {
        guard doc.root != PlistDocument.noNode, doc.nodeCount > 0 else { return nil }
        PlistXmlWriter.encode(doc, pretty: pretty)
    }
}
