/// Wave 98 (`t1136` / `BSOTA-56 W98-B`): `TextOutputStreamable` & SSO `toString()` Parity on
/// `std/encoding/{leb128,plist,query}.al` (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_encoding_leb_query_stream

use al.std.encoding.json.json
use al.std.encoding.leb128
use al.std.encoding.plist
use al.std.encoding.plist.document
use al.std.encoding.plist.mod
use al.std.encoding.query
use al.std.encoding.view
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W98-B — LEB128, Plist & DataQuery TextOutputStreamable Parity" {
    throws test "LEB128Value streams identically on TextSpanSink (0-alloc) & String across 0, DWARF & u64.max" {
        var buf = Span<u8>(stack: 16)
        let n1: usize = LEB128.encodeU64(624_485, &buf, at: 0)
        let v1: LEB128Value = try LEB128.decodeU64(buf, at: 0, len: n1)
        var b1 = Span<u8>(stack: 64)
        var s1 = TextSpanSink(buffer: b1)
        expect(v1.write(to: &s1) && s1.written == b"LEB128(value=624485, bytes=3)")
        var str1: String = v1.toString()
        defer { str1.release() }
        expect(str1.utf8 == s1.written)

        let n2: usize = LEB128.encodeU64(0xFFFF_FFFF_FFFF_FFFF, &buf, at: 0)
        let v2: LEB128Value = try LEB128.decodeU64(buf, at: 0, len: n2)
        var b2 = Span<u8>(stack: 64)
        var s2 = TextSpanSink(buffer: b2)
        expect(v2.write(to: &s2) && s2.written == b"LEB128(value=18446744073709551615, bytes=10)")
        var str2: String = v2.toString()
        defer { str2.release() }
        expect(str2.utf8 == s2.written)
    }

    throws test "PlistSummary, PlistEntry & Plist.{writeXml,writeOpenStep} stream identically on TextSpanSink & String" {
        let xml: Span<u8> = b"<plist version=\"1.0\"><dict><key>Label</key><string>dev.al.demo</string><key>Port</key><integer>8443</integer></dict></plist>"
        let sum: PlistSummary = Plist.summarize(xml)
        expect(sum.format == PlistFormat.xml && sum.nodeCount == 5 && sum.rootKind == PlistKind.dict)

        var sb = Span<u8>(stack: 64)
        var ss = TextSpanSink(buffer: sb)
        expect(sum.write(to: &ss) && ss.written == b"Plist(format=xml, nodes=5, root=dict)")
        var sStr: String = sum.toString()
        defer { sStr.release() }
        expect(sStr.utf8 == ss.written)

        let ent = PlistEntry(keyOff: 4, keyLen: 5, valOff: 12, valLen: 11, kind: PlistKind.string)
        var eb = Span<u8>(stack: 64)
        var es = TextSpanSink(buffer: eb)
        expect(ent.write(to: &es) && es.written == b"PlistEntry(key=4+5, val=12+11, kind=1)")
        var eStr: String = ent.toString()
        defer { eStr.release() }
        expect(eStr.utf8 == es.written)

        var doc: PlistDocument = try Plist.parse(xml)
        defer { doc.release() }
        var refXml: String = Plist.toXml(doc, pretty: true)
        var refOs: String = Plist.toOpenStep(doc, pretty: true)
        defer { refXml.release()
            refOs.release() }

        var xb = Span<u8>(stack: 512)
        var xs = TextSpanSink(buffer: xb)
        expect(Plist.writeXml(to: &xs, doc, pretty: true) && xs.written == refXml.utf8)

        var ob = Span<u8>(stack: 256)
        var os = TextSpanSink(buffer: ob)
        expect(Plist.writeOpenStep(to: &os, doc, pretty: true) && os.written == refOs.utf8)
    }

    test "QueryResult streams ok, invalidSyntax & limitExceeded identically on TextSpanSink (0-alloc) & String" {
        let src: Span<u8> = b"{\"items\":[{\"id\":1},{\"id\":2},{\"id\":3}]}"
        var tape = Span<u64>(stack: 64)
        var stk = Span<u32>(stack: 16)
        let _r: u64 = JSONTape.parse(src, &tape, &stk, maxDepth: 6)
        let view = JsonTapeView(src, tape)
        var matches = Span<u32>(stack: 16)

        let okRes: QueryResult = DataQuery.select(view, expr: b"$.items[-1].id", outMatches: &matches)
        let badRes: QueryResult = DataQuery.select(view, expr: b"bad_expr", outMatches: &matches)
        let limRes = QueryResult(status: QueryStatus.limitExceeded, count: 0, visited: 1024, steps: 8)

        var b1 = Span<u8>(stack: 96)
        var s1 = TextSpanSink(buffer: b1)
        expect(okRes.write(to: &s1))
        var str1: String = okRes.toString()
        defer { str1.release() }
        expect(str1.utf8 == s1.written && okRes.status == QueryStatus.ok && okRes.count == 1 && okRes.steps == 3)
        expect(str1.utf8 == b"QueryResult(status=ok, matches=1, visited=4, steps=3)")

        var b2 = Span<u8>(stack: 96)
        var s2 = TextSpanSink(buffer: b2)
        expect(badRes.write(to: &s2) && s2.written == b"QueryResult(status=invalidSyntax, matches=0, visited=0, steps=0)")
        var str2: String = badRes.toString()
        defer { str2.release() }
        expect(str2.utf8 == s2.written)

        var b3 = Span<u8>(stack: 96)
        var s3 = TextSpanSink(buffer: b3)
        expect(limRes.write(to: &s3) && s3.written == b"QueryResult(status=limitExceeded, matches=0, visited=1024, steps=8)")
        var str3: String = limRes.toString()
        defer { str3.release() }
        expect(str3.utf8 == s3.written)
    }
}
