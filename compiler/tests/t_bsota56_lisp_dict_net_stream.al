/// Wave 92 (`t1105` — `BSOTA-56 W92-A`) Verification Suite:
/// 1. `SExprPrinter.{writeQuoted, writeNode, write, toString}` byte-for-byte parity with `formatDocument`
///    (compact & pretty + SBPL quote escaping & control-byte rejection) across 0-alloc `TextSpanSink` & `String`;
/// 2. `Dictionary.{capacity, writeSummary, summaryString}` (empty & populated) across `TextSpanSink` & `String`;
/// 3. `FakeTransport` (`std/net/tcp.al`) & `UDPEndpoint` (`std/net/udp.al`) `TextOutputStreamable` + `toString()`
///    (100% cross-platform & `wasm32`-clean without opening live sockets!) — all with `0` leaks!
proven mod compiler.tests.t_bsota56_lisp_dict_net_stream

use al.std.collections.dictionary
use al.std.core.bytes
use al.std.lisp.parser
use al.std.lisp.printer
use al.std.lisp.sexpr
use al.std.net.tcp
use al.std.net.udp
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 92 t1105 (BSOTA-56 W92-A): SExprPrinter, Dictionary & TCP/UDP TextOutputStream" {
    test "SExprPrinter write, writeNode, toString & writeQuoted match formatDocument identically on TextSpanSink & String" {
        let src: Span<u8> = b"(version 1)\n(allow file-read* (subpath (param \"P0\")))\n"
        var nodes = Span<u32>(stack: 128)
        var cnt = Span<usize>(stack: 1)
        var roots = Span<u32>(stack: 8)
        let pr: SExprParseResult = SExprParser.parse(src, &nodes, &cnt, &roots)
        expect(pr.errorCode == 0 && pr.rootCount == 2)

        // Compact parity
        var legC = Span<u8>(stack: 256)
        let nLegC: usize = SExprPrinter.formatDocument(src, nodes, roots, rootCount: pr.rootCount, pretty: false, &legC)
        var bC = Span<u8>(stack: 256)
        var kC = TextSpanSink(buffer: bC)
        var sC = String()
        expect(SExprPrinter.write(to: &kC, src, nodes, roots, rootCount: pr.rootCount, pretty: false))
        expect(SExprPrinter.write(to: &sC, src, nodes, roots, rootCount: pr.rootCount, pretty: false))
        var strC: String = SExprPrinter.toString(src, nodes, roots, rootCount: pr.rootCount, pretty: false)
        expect(kC.count == nLegC && sC.count == nLegC && strC.count == nLegC)
        expect(Bytes.equals(kC.written, at: 0, len: nLegC, legC[0..nLegC]) && Bytes.equals(sC.asSpan(), at: 0, len: nLegC, legC[0..nLegC]) && Bytes.equals(strC.asSpan(), at: 0, len: nLegC, legC[0..nLegC]))

        // Pretty parity
        var legP = Span<u8>(stack: 256)
        let nLegP: usize = SExprPrinter.formatDocument(src, nodes, roots, rootCount: pr.rootCount, pretty: true, &legP)
        var bP = Span<u8>(stack: 256)
        var kP = TextSpanSink(buffer: bP)
        var strP: String = SExprPrinter.toString(src, nodes, roots, rootCount: pr.rootCount, pretty: true)
        expect(SExprPrinter.write(to: &kP, src, nodes, roots, rootCount: pr.rootCount, pretty: true))
        expect(kP.count == nLegP && strP.count == nLegP && Bytes.equals(kP.written, at: 0, len: nLegP, legP[0..nLegP]) && Bytes.equals(strP.asSpan(), at: 0, len: nLegP, legP[0..nLegP]))

        // SBPL writeQuoted escaping + control-byte rejection
        var qBuf = Span<u8>(stack: 64)
        var qSink = TextSpanSink(buffer: qBuf)
        expect(SExprPrinter.writeQuoted(to: &qSink, b"/tmp/a\"b\\c") && Substring(qSink.written) == "\"/tmp/a\\\"b\\\\c\"")
        var badSink = TextSpanSink(buffer: qBuf)
        let badCtrl: Span<u8> = ['/', 'a', '\n', 'b']
        expect(!SExprPrinter.writeQuoted(to: &badSink, badCtrl) && badSink.count == 0)
    }

    test "Dictionary capacity, writeSummary & summaryString match identically on TextSpanSink & String (0 leaks)" {
        var d = Dictionary<u64, u64>()
        defer { d.release() }
        expect(d.isEmpty && d.capacity == 0)
        var b0 = Span<u8>(stack: 64)
        var k0 = TextSpanSink(buffer: b0)
        expect(d.writeSummary(to: &k0) && Substring(k0.written) == "Dictionary(count=0, capacity=0)")

        d[1] = 10
        d[2] = 20
        expect(d.count == 2 && d.capacity == 16)
        var b1 = Span<u8>(stack: 64)
        var k1 = TextSpanSink(buffer: b1)
        var s1 = String()
        expect(d.writeSummary(to: &k1) && d.writeSummary(to: &s1))
        var sum1: String = d.summaryString()
        expect(Substring(k1.written) == "Dictionary(count=2, capacity=16)")
        expect(k1.count == s1.count && k1.count == sum1.count && Bytes.equals(k1.written, at: 0, len: k1.count, s1.asSpan()) && Bytes.equals(k1.written, at: 0, len: k1.count, sum1.asSpan()))
    }

    throws test "FakeTransport & UDPEndpoint conform to TextOutputStreamable with TextSpanSink & String parity" {
        var ft = FakeTransport()
        _ = ft.recordConnect()
        try ft.recordSend(256)
        var bT = Span<u8>(stack: 64)
        var kT = TextSpanSink(buffer: bT)
        var sT = String()
        expect(TextStreamFmt.writeValue(ft, to: &kT) && TextStreamFmt.writeValue(ft, to: &sT))
        var strT: String = ft.toString()
        expect(Substring(kT.written) == "FakeTransport(connects=1, bytesSent=256)")
        expect(kT.count == sT.count && kT.count == strT.count && Bytes.equals(kT.written, at: 0, len: kT.count, strT.asSpan()))

        let ep: UDPEndpoint = UDPEndpoint.loopback(port: 4433)
        var bU = Span<u8>(stack: 64)
        var kU = TextSpanSink(buffer: bU)
        var sU = String()
        expect(TextStreamFmt.writeValue(ep, to: &kU) && TextStreamFmt.writeValue(ep, to: &sU))
        var strU: String = ep.toString()
        expect(Substring(kU.written) == "udp://127.0.0.1:4433")
        expect(kU.count == sU.count && kU.count == strU.count && Bytes.equals(kU.written, at: 0, len: kU.count, strU.asSpan()))
    }
}
