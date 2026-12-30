/// Wave 118 (`W118-B`) differential & adversarial verification suite for all 8 Wave 2
/// 64B `anyNonzero + movemask64` & `Simd16<u8>` upgraded stdlib modules:
/// `YAML`, `KDLParser`, `PlistXmlParser`, `PlistXmlWriter`, `TerminalSanitizer`,
/// `HtmlEscape`/`HTMLScriptEscape`, `SSECodec`, and `FieldValidation`.
proven mod t_w118_generalized_simd64_wave2

use al.std.encoding.kdl
use al.std.encoding.plist.document
use al.std.encoding.plist.xml_parser
use al.std.encoding.plist.xml_writer
use al.std.encoding.yaml
use al.std.http.sse
use al.std.http.validation
use al.std.math.float_math
use al.std.text.markup.escape
use al.std.text.string
use al.std.text.substring
use al.std.text.terminal_sanitize
use al.std.text.text_stream

private fun fillAlpha(buf: inout Span<u8>, length n: usize)
spec { effects no_alloc, no_recursion; requires n <= buf.count } {
    for i in 0..n { buf[i] = ('a' as usize + (i % 26)) as u8 }
}

suite "W118-B — Codebase-Wide 64B anyNonzero + movemask64 Wave 2" {
    test "YAML: 64B lineEnd, skipSpaces, findAny3, skipCleanLine & hasLineBreakOrControl across 0..257 & offsets 0..64" {
        var buf = Span<u8>(stack: 280)
        // Indented 70-space mapping exceeding 64B skipSpaces + > 130B value + trailing comment
        for i in 0..70 { buf[i] = ' ' }
        buf[70] = 'k'
        buf[71] = ':'
        buf[72] = ' '
        for i in 73..210 { buf[i] = ('a' as usize + (i % 26)) as u8 }
        buf[210] = ' '
        buf[211] = '#'
        buf[212] = ' '
        buf[213] = 'c'
        buf[214] = '\n'
        let e: YAMLEntry = YAML.nextEntry(buf[0..215], from: 0, end: 215)
        expect(e.kind == YAMLLineKind.mapping && e.indent == 70 && e.keyEnd - e.keyStart == 1 && e.valueEnd - e.valueStart == 137 && e.nextOffset == 215)
        // Hostile control byte 0x01 at every offset 0..64 inside a > 135B value rejected by nextEntry & writeMapping
        var val = Span<u8>(stack: 140)
        fillAlpha(&val, length: 140)
        var out = Span<u8>(stack: 200)
        expect(YAML.writeMapping(&out, at: 0, depth: 0, b"key", val[0..140]) == 146)
        for pos in 0..65 {
            let saved: u8 = val[pos]
            val[pos] = (pos & 1) == 0 ? 0x01 : '\n'
            expect(YAML.writeMapping(&out, at: 0, depth: 0, b"key", val[0..140]) > out.count)
            val[pos] = saved
        }
        val[129] = '\r'
        expect(YAML.writeMapping(&out, at: 0, depth: 0, b"key", val[0..140]) > out.count)
        // Tab allowed in writeMapping value, disallowed as leading indent
        val[129] = '\t'
        expect(YAML.writeMapping(&out, at: 0, depth: 0, b"key", val[0..140]) == 146)
        buf[66] = '\t'
        expect(YAML.nextEntry(buf[0..215], from: 0, end: 215).kind == YAMLLineKind.invalid)
    }

    test "KDLParser: 64B findAny2, nibble-LUT findBareStop & skipIgnorableRun across > 140B comments/atoms & offsets 0..64" {
        let longDoc: Span<u8> = "// long line comment well beyond one hundred and forty bytes so 64B movemask64 line comment skip runs twice cleanly before LF\n                                                                      /* nested block comment exceeding seventy bytes /* inner block comment */ tail */ node_identifier_exceeding_seventy_bytes_0123456789abcdefghijklmnopqrstuvwxyz \"quoted_string_exceeding_one_hundred_and_thirty_bytes_0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789\\\"ok\"\n"
        let n1: KDLItem = KDLParser.nextItem(longDoc, from: 0, end: longDoc.count, inNodeLine: false)
        let a1: KDLItem = KDLParser.nextItem(longDoc, from: n1.nextOffset, end: longDoc.count, inNodeLine: true)
        let eof: KDLItem = KDLParser.nextItem(longDoc, from: a1.nextOffset, end: longDoc.count, inNodeLine: true)
        expect(n1.kind == KDLItemKind.node && n1.keyLength > 70 && a1.kind == KDLItemKind.argument && a1.valueLength > 130 && eof.kind == KDLItemKind.eof)
        // Test every KDL bare stop byte at every offset 1..64 inside a 140B bare token
        let stops: Span<u8> = [' ', '\t', '\r', '\n', ';', '{', '}', '=', '"', '/']
        var buf = Span<u8>(stack: 140)
        fillAlpha(&buf, length: 140)
        for pos in 1..65 {
            let st: u8 = stops[pos % stops.count]
            let saved: u8 = buf[pos]
            buf[pos] = st
            let item: KDLItem = KDLParser.nextItem(buf, from: 0, end: 140, inNodeLine: false)
            expect(item.kind == KDLItemKind.node && item.keyStart == 0 && item.keyLength == pos)
            buf[pos] = saved
        }
        buf[129] = ';'
        let item2: KDLItem = KDLParser.nextItem(buf, from: 0, end: 140, inNodeLine: false)
        expect(item2.kind == KDLItemKind.node && item2.keyLength == 129)
    }

    test "PlistXmlParser & PlistXmlWriter: 64B XML scan/escape across 0..257, offsets 0..64, UTF-8 & non-finite date guard" {
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        var raw = Span<u8>(stack: 260)
        for li in 0..lens.count {
            let n: usize = lens[li]
            fillAlpha(&raw, length: n)
            if n > 16 { raw[16] = '&' }
            if n > 64 { raw[64] = '<' }
            if n > 128 { raw[128] = '>' }
            var doc: PlistDocument = PlistDocument.emptyDict()
            defer { doc.release() }
            let r: u32 = doc.root
            expect(doc.setString(r, key: b"payload", value: raw[0..n]))
            var xml: String = PlistXmlWriter.encode(doc, pretty: true)
            defer { xml.release() }
            expect(PlistXmlParser.isXmlPlist(xml.utf8))
            do {
                var parsed: PlistDocument = try PlistXmlParser.parse(xml.utf8)
                defer { parsed.release() }
                let vn: u32 = parsed.lookup(parsed.root, key: b"payload")
                expect(vn != PlistDocument.noNode)
                let sub: Substring = parsed.nodeSubstring(vn)
                expect(sub.count == n)
                if n > 0 {
                    var checkBuf = Span<u8>(stack: 260)
                    let cn: usize = sub.copyInto(&checkBuf, at: 0)
                    expect(cn == n)
                    for k in 0..n { expect(checkBuf[k] == raw[k]) }
                }
            } catch _ { expect(false) }
        }
        // Hostile special/illegal XML bytes at offsets 0..64 + non-finite NaN date bits (FpCastGuard safe!)
        var doc2: PlistDocument = PlistDocument.emptyDict()
        defer { doc2.release() }
        let r2: u32 = doc2.root
        expect(doc2.setDate(r2, key: b"nanDate", appleSec: Math.bitsToF64(0x7FF8_0000_0000_0000)))
        var badXml = Span<u8>(stack: 72)
        fillAlpha(&badXml, length: 72)
        badXml[3] = 0x01
        badXml[63] = 0xED
        badXml[64] = 0xA0
        badXml[65] = 0x80
        expect(doc2.setString(r2, key: b"clean", value: badXml[0..72]))
        var xml2: String = PlistXmlWriter.encode(doc2, pretty: false)
        defer { xml2.release() }
        do {
            var p2: PlistDocument = try PlistXmlParser.parse(xml2.utf8)
            defer { p2.release() }
            let cn2: u32 = p2.lookup(p2.root, key: b"clean")
            expect(cn2 != PlistDocument.noNode && p2.nodeSubstring(cn2).count == 68)
        } catch _ { expect(false) }
    }

    test "TerminalSanitizer: 64B findUnsafeAscii64 & copySafeAscii64 across 0..257 & hostile ESC/C0/DEL/BiDi at 0..64" {
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        var src = Span<u8>(stack: 260)
        var out = Span<u8>(stack: 260)
        for li in 0..lens.count {
            let n: usize = lens[li]
            fillAlpha(&src, length: n)
            expect(TerminalSanitizer.isClean(src[0..n]))
            let w: usize = TerminalSanitizer.writeSafe(&out, at: 0, src[0..n])
            expect(w == n)
            for k in 0..n { expect(out[k] == src[k]) }
            var s: String = TerminalSanitizer.sanitize(src[0..n])
            defer { s.release() }
            expect(s.count == n)
        }
        // Hostile byte (ESC, NUL, DEL, raw C1) at every offset 0..64 inside a 140B buffer
        fillAlpha(&src, length: 140)
        for pos in 0..65 {
            let saved: u8 = src[pos]
            src[pos] = (pos % 3 == 0) ? 0x00 : ((pos % 3 == 1) ? 0x7F : 0x85)
            expect(!TerminalSanitizer.isClean(src[0..140]))
            let w: usize = TerminalSanitizer.writeSafe(&out, at: 0, src[0..140])
            expect(w == 139 && TerminalSanitizer.isClean(out[0..w]))
            src[pos] = saved
        }
        // CSI escape after 70B safe prefix + BiDi RLO after 128B safe prefix
        src[70] = 0x1B
        src[71] = '['
        src[72] = '3'
        src[73] = '1'
        src[74] = 'm'
        src[128] = 0xE2
        src[129] = 0x80
        src[130] = 0xAE
        expect(!TerminalSanitizer.isClean(src[0..140]))
        let w2: usize = TerminalSanitizer.writeSafe(&out, at: 0, src[0..140])
        expect(w2 == 132 && TerminalSanitizer.isClean(out[0..w2]))
    }

    test "HtmlEscape & HTMLScriptEscape: 64B findSpecial64 across 0..257 & hostile bytes at 0..64" {
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        var buf = Span<u8>(stack: 260)
        for li in 0..lens.count {
            let n: usize = lens[li]
            fillAlpha(&buf, length: n)
            expect(HtmlEscape.findSpecial64(buf[0..n], from: 0, inAttr: false) == n)
            expect(HtmlEscape.findSpecial64(buf[0..n], from: 0, inAttr: true) == n)
            var t: String = HtmlEscape.escapeText(buf[0..n])
            defer { t.release() }
            expect(t.count == n)
        }
        fillAlpha(&buf, length: 140)
        for pos in 0..65 {
            let saved: u8 = buf[pos]
            buf[pos] = (pos % 3 == 0) ? '&' : ((pos % 3 == 1) ? '<' : '>')
            expect(HtmlEscape.findSpecial64(buf[0..140], from: 0, inAttr: false) == pos)
            buf[pos] = (pos & 1) == 0 ? '"' : '\''
            expect(HtmlEscape.findSpecial64(buf[0..140], from: 0, inAttr: false) == 140)
            expect(HtmlEscape.findSpecial64(buf[0..140], from: 0, inAttr: true) == pos)
            var a: String = HtmlEscape.escapeAttr(buf[0..140])
            defer { a.release() }
            expect(a.count == 145)
            buf[pos] = saved
        }
        buf[129] = '<'
        expect(HtmlEscape.findSpecial64(buf[0..140], from: 0, inAttr: false) == 129)
        let js: MarkupBuffer = HTMLScriptEscape.escapeScript("const longPayloadPrefix = \"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789abcdefghijklmnopqrstuvwxyz\"; const x = \"</ScRiPt>\";")
        defer { js.release() }
        expect(js.isValid && !js.containsLower("</script"))
    }

    test "SSECodec: 64B nextLineEnd vs scalar & hasLineBreakOrNull across 0..257 & offsets 0..64" {
        let lens: Span<usize> = [0, 1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        var buf = Span<u8>(stack: 260)
        for li in 0..lens.count {
            let n: usize = lens[li]
            fillAlpha(&buf, length: n)
            expect(SSECodec.nextLineEnd(buf[0..n], from: 0) == SSECodec.nextLineEndScalar(buf[0..n], from: 0))
            expect(SSECodec.nextLineEnd(buf[0..n], from: 0) == n)
        }
        fillAlpha(&buf, length: 140)
        var out = Span<u8>(stack: 512)
        for pos in 0..65 {
            let saved: u8 = buf[pos]
            buf[pos] = (pos & 1) == 0 ? '\n' : '\r'
            expect(SSECodec.nextLineEnd(buf[0..140], from: 0) == pos)
            expect(SSECodec.nextLineEnd(buf[0..140], from: 0) == SSECodec.nextLineEndScalar(buf[0..140], from: 0))
            var badSink = TextSpanSink(buffer: out)
            expect(!SSECodec.writeEvent(to: &badSink, event: buf[0..140], id: b"1", data: b"ok", retryMs: 0) && badSink.count == 0)
            buf[pos] = 0
            var nulSink = TextSpanSink(buffer: out)
            expect(!SSECodec.writeEvent(to: &nulSink, event: b"ok", id: buf[0..140], data: b"ok", retryMs: 0) && nulSink.count == 0)
            buf[pos] = saved
        }
        buf[64] = '\r'
        buf[65] = '\n'
        buf[129] = '\n'
        var goodSink = TextSpanSink(buffer: out)
        expect(SSECodec.writeEvent(to: &goodSink, event: b"tick", id: b"7", data: buf[0..140], retryMs: 0))
        expect(goodSink.count > 160)
    }

    test "FieldValidation: 64B isValidRequestTarget & scanConnectionFlags across 0..257 & offsets 0..64" {
        let lens: Span<usize> = [1, 15, 16, 17, 31, 32, 33, 63, 64, 65, 127, 128, 129, 257]
        var uri = Span<u8>(stack: 260)
        uri[0] = '/'
        for i in 1..260 { uri[i] = ('a' as usize + (i % 26)) as u8 }
        expect(!FieldValidation.isValidRequestTarget(uri, offset: 0, length: 0))
        for li in 0..lens.count {
            expect(FieldValidation.isValidRequestTarget(uri, offset: 0, length: lens[li]))
        }
        for pos in 0..65 {
            let saved: u8 = uri[pos]
            let bad: u8 = (pos % 4 == 0) ? ' ' : ((pos % 4 == 1) ? '#' : ((pos % 4 == 2) ? 0x7F : 0x0A))
            uri[pos] = bad
            expect(!FieldValidation.isValidRequestTarget(uri, offset: 0, length: 140))
            uri[pos] = saved
        }
        uri[129] = 0x80
        expect(!FieldValidation.isValidRequestTarget(uri, offset: 0, length: 140))
        let longConn: Span<u8> = "x-custom-extension-token-exceeding-sixty-four-bytes-0123456789abcdef0123456789, keep-alive, another-very-long-hop-by-hop-option-token-exceeding-sixty-four-bytes-abcdef, close"
        expect(FieldValidation.scanConnectionFlags(longConn, offset: 0, length: longConn.count) == 3)
    }
}
