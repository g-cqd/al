/// Wave 95 (`t1122` / `BSOTA-56 W95-B`): `TextOutputStreamable` & SSO `toString()` Parity on
/// `std/http/h2/hpack.al` and `std/http/h3/{qpack,h3_exchange}.al` (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_hpack_qpack_stream

use al.std.http.h2.hpack
use al.std.http.h3.h3_exchange
use al.std.http.h3.qpack
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W95-B — HPACK, QPACK & HTTP/3 Exchange TextOutputStreamable Parity" {
    test "HPACKIntegerResult & HPACKDynamicTable stream identically on TextSpanSink (0-alloc) & String" {
        var b = Span<u8>(stack: 8)
        let n: usize = HPACK.encodeInteger(&b, at: 0, prefixByte: 0, prefixBits: 5, value: 1337)
        let ir: HPACKIntegerResult = HPACK.decodeInteger(b, at: 0, limit: n, prefixBits: 5)
        var ib = Span<u8>(stack: 64)
        var isink = TextSpanSink(buffer: ib)
        expect(ir.write(to: &isink) && isink.written == b"HPACKInt(value=1337, bytes=3)")
        var iStr: String = ir.toString()
        defer { iStr.release() }
        expect(iStr.utf8 == isink.written)

        let badIr: HPACKIntegerResult = HPACK.decodeInteger(b, at: 0, limit: 0, prefixBits: 5)
        var bib = Span<u8>(stack: 32)
        var bis = TextSpanSink(buffer: bib)
        expect(badIr.write(to: &bis) && bis.written == b"HPACKInt(invalid)")

        var sizes = Span<u32>(stack: 8)
        var tbl = HPACKDynamicTable(capacity: 8, maximumBytes: 128)
        expect(tbl.insert(&sizes, entrySize: 48) && tbl.insert(&sizes, entrySize: 64))
        var tb = Span<u8>(stack: 64)
        var ts = TextSpanSink(buffer: tb)
        expect(tbl.write(to: &ts) && ts.written == b"HPACKTable(entries=2/8, bytes=112/128)")
        var tStr: String = tbl.toString()
        defer { tStr.release() }
        expect(tStr.utf8 == ts.written)
    }

    test "QPACKBlockedTracker & QPACKDecodeResult stream identically on TextSpanSink (0-alloc) & String" {
        var trk: QPACKBlockedTracker = QPACKBlockedTracker.init(maxBlockedStreams: 4)
        expect(trk.admitStream(requiredInsertCount: 5, knownReceivedCount: 1))
        var tb = Span<u8>(stack: 32)
        var ts = TextSpanSink(buffer: tb)
        expect(trk.write(to: &ts) && ts.written == b"QPACKBlocked(1/4)")
        var tStr: String = trk.toString()
        defer { tStr.release() }
        expect(tStr.utf8 == ts.written)

        var wire = Span<u8>(stack: 32)
        var p: usize = QPACKCodec.encodePrefixZero(&wire, at: 0)
        p +%= QPACKCodec.encodeStaticIndexed(&wire, at: p, staticIndex: 17)
        p +%= QPACKCodec.encodeStaticIndexed(&wire, at: p, staticIndex: 23)
        var meta = Span<u32>(stack: 20)
        var arena = Span<u8>(stack: 128)
        let dec: QPACKDecodeResult = QPACKCodec.decodeFieldSection(wire, length: p, maxHeaderListSize: 512, &meta, &arena)
        expect(dec.ok && dec.headerCount == 2)
        var db = Span<u8>(stack: 96)
        var ds = TextSpanSink(buffer: db)
        expect(dec.write(to: &ds))
        var dStr: String = dec.toString()
        defer { dStr.release() }
        expect(dStr.utf8 == ds.written && ds.written == b"QPACKDecode(headers=2, arena=22, listBytes=86)")

        let badDec: QPACKDecodeResult = QPACKCodec.decodeFieldSection(wire, length: 1, maxHeaderListSize: 512, &meta, &arena)
        var bdb = Span<u8>(stack: 32)
        var bds = TextSpanSink(buffer: bdb)
        expect(badDec.write(to: &bds) && bds.written == b"QPACKDecode(invalid)")
    }

    test "HTTP3Exchange.inspect200Response streams identically on TextSpanSink (0-alloc) & String" {
        var resp = Span<u8>(stack: 256)
        let body: Span<u8> = b"hello-h3!"
        let n: usize = HTTP3Exchange.encode200Response(&resp, body: body)
        let res: HTTP3ExchangeResult = HTTP3Exchange.inspect200Response(resp, length: n)
        expect(res.ok && res.status == 200 && res.headerCount == 2 && res.bodyBytes == 9 && res.wireBytes == n)

        var rb = Span<u8>(stack: 96)
        var rs = TextSpanSink(buffer: rb)
        expect(res.write(to: &rs))
        var rStr: String = res.toString()
        defer { rStr.release() }
        expect(rStr.utf8 == rs.written && rStr.utf8 == b"HTTP3Exchange(status=200, headers=2, body=9, wire=17)")

        let bad: HTTP3ExchangeResult = HTTP3Exchange.inspect200Response(resp, length: 1)
        var bb = Span<u8>(stack: 32)
        var bs = TextSpanSink(buffer: bb)
        expect(!bad.ok && bad.write(to: &bs) && bs.written == b"HTTP3Exchange(invalid)")
    }
}
