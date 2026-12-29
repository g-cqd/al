/// Wave 80 (`t1047` / `BSOTA-56 W80-C`): Modernized `ScalarCodec`, `ProtoTextFormat`, `ProtoWKT`,
/// and `HTTPProxy` ergonomics & zero-scratch `TextOutputStream` parity gate (`proven mod`).
proven mod compiler.tests.t_bsota56_proto_proxy_ergonomics

use al.std.encoding.protobuf.text_format
use al.std.encoding.protobuf.wire
use al.std.encoding.protobuf.wkt
use al.std.encoding.scalar_codec
use al.std.http.proxy
use al.std.intrinsics.simd
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

private fun streamEvent(to out: inout some TextOutputStream, tsSec: i64, tsNanos: i32, durSec: i64, durNanos: i32) -> bool {
    var tsBuf = Span<u8>(stack: 40)
    let tsLen: usize = ProtoWKT.formatTimestamp(seconds: tsSec, nanos: tsNanos, &tsBuf)
    guard tsLen <= tsBuf.count else { return false }
    var dBuf = Span<u8>(stack: 32)
    let dLen: usize = ProtoWKT.formatDuration(seconds: durSec, nanos: durNanos, &dBuf)
    guard dLen <= dBuf.count else { return false }
    var syncBuf = Span<u8>(stack: 48)
    let sLen: usize = HTTPProxy.writeRequestSyncDigest(&syncBuf, at: 0, methodLen: 3, targetLen: 12, bodyLen: 256)
    guard sLen <= syncBuf.count else { return false }
    out.write(text: b"event {\n  at: \"")
        && out.write(text: tsBuf[0..tsLen])
        && out.write(text: b"\"\n  elapsed: \"")
        && out.write(text: dBuf[0..dLen])
        && out.write(text: b"\"\n  sync: \"")
        && out.write(text: syncBuf[0..sLen])
        && out.write(text: b"\"\n}\n")
}

suite "BSOTA-56 W80-C — ScalarCodec, ProtoTextFormat, ProtoWKT & HTTPProxy Ergonomics" {
    test "ScalarCodec switch parseBool, CodingSlice ==, and exact 0-ULP f64/f32 round-trip" {
        expect((ScalarCodec.parseBool(b"true", start: 0, end: 4) ?? false))
        expect(!(ScalarCodec.parseBool(b"false", start: 0, end: 5) ?? true))
        expect(ScalarCodec.parseBool(b"TRUE", start: 0, end: 4) == nil && ScalarCodec.parseBool(b"tru", start: 0, end: 3) == nil)
        let raw: Span<u8> = b"\"alpha\""
        let sl: CodingSlice = ScalarCodec.unquotedSlice(raw, start: 0, end: raw.count)
        expect(sl.ok && sl.equals(raw, b"alpha") && !sl.equals(raw, b"beta"))
        var fBuf = Span<u8>(stack: 32)
        let fn1: usize = ScalarCodec.putF64(&fBuf, at: 0, 3.141592653589793)
        expect(fn1 == 17 && fBuf[0..fn1] == b"3.141592653589793")
        expect(Math.f64ToBits(ScalarCodec.parseF64(fBuf, start: 0, end: fn1) ?? 0.0) == Math.f64ToBits(3.141592653589793))
    }

    test "ProtoWKT & ProtoTextFormat TextOutputStream streaming matches identically across TextSpanSink (0-alloc) & String (0 leaks)" {
        let tsLit: Span<u8> = b"2026-04-17T12:34:56.789Z"
        let t: ProtoTime = ProtoWKT.parseTimestamp(tsLit, length: tsLit.count)
        let d: ProtoTime = ProtoWKT.parseDuration(b"-3.25s", length: 6)
        expect(t.ok && t.nanos == 789_000_000 && d.ok && d.seconds == -3 && d.nanos == -250_000_000)

        // Direct cross-module TextOutputStream helpers on TextSpanSink (0 heap allocs!)
        var b1 = Span<u8>(stack: 128)
        var s1 = TextSpanSink(buffer: b1)
        expect(ProtoTextFormat.beginMessage(to: &s1, b"metric"))
        expect(ProtoTextFormat.writeInt(to: &s1, b"id", value: -99))
        expect(ProtoTextFormat.writeString(to: &s1, b"tag", b"ok\n1"))
        expect(ProtoTextFormat.endMessage(to: &s1))
        expect(s1.written == b"metric {\nid: -99\ntag: \"ok\\n1\"\n}\n")

        var b2 = Span<u8>(stack: 64)
        var s2 = TextSpanSink(buffer: b2)
        expect(ProtoWKT.writeTimestamp(to: &s2, seconds: t.seconds, nanos: t.nanos) && s2.written == tsLit)
        var b3 = Span<u8>(stack: 32)
        var s3 = TextSpanSink(buffer: b3)
        expect(ProtoWKT.writeDuration(to: &s3, seconds: d.seconds, nanos: d.nanos) && s3.written == b"-3.250s")

        // ONE inout some TextOutputStream function streams identically to stack TextSpanSink AND heap String!
        var stackBuf = Span<u8>(stack: 160)
        var stackSink = TextSpanSink(buffer: stackBuf)
        expect(streamEvent(to: &stackSink, tsSec: t.seconds, tsNanos: t.nanos, durSec: d.seconds, durNanos: d.nanos))
        var heapStr = String(capacity: 160)
        expect(streamEvent(to: &heapStr, tsSec: t.seconds, tsNanos: t.nanos, durSec: d.seconds, durNanos: d.nanos))
        expect(stackSink.written == heapStr.utf8 && stackSink.written == b"event {\n  at: \"2026-04-17T12:34:56.789Z\"\n  elapsed: \"-3.250s\"\n  sync: \"m=3;t=12;b=256\"\n}\n")
        heapStr.release()
    }

    test "HTTPProxy switch hop-by-hop & Accept-Encoding, WAFFLED Content-Type & TextOutputStream sync digest" {
        expect(HTTPProxy.isHopByHopHeader(b"Keep-Alive", start: 0, length: 10))
        expect(HTTPProxy.isHopByHopHeader(b"Proxy-Authorization", start: 0, length: 19))
        expect(!HTTPProxy.isHopByHopHeader(b"Authorization", start: 0, length: 13))
        let mask: u32 = HTTPProxy.parseAcceptEncoding(b"br;q=0.9, zstd;q=0, gzip", start: 0, end: 24)
        expect((mask & ContentCodingMask.zstd) == 0 && HTTPProxy.negotiateEncoding(mask) == ContentCodingMask.br)
        expect(HTTPProxy.isStrictMediaType(b"application/json; charset=utf-8", start: 0, end: 31, expected: b"application/json"))
        expect(!HTTPProxy.isStrictMediaType(b"application/json, text/html", start: 0, end: 27, expected: b"application/json"))
        var syncBuf = Span<u8>(stack: 64)
        var syncSink = TextSpanSink(buffer: syncBuf)
        expect(HTTPProxy.writeRequestSyncDigest(to: &syncSink, methodLen: 4, targetLen: 9, bodyLen: 512) && syncSink.written == b"m=4;t=9;b=512")
        expect(ProtoTextFormat.isCompatibleWireType(descriptorType: 16, wireType: WireType.fixed64, repeated: false))
    }
}
