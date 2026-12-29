/// Wave 94 (`t1116` — `BSOTA-56 W94-A`) Verification Suite:
/// `TextOutputStreamable` & zero-alloc protocol diagnostics on HTTP/2 (`h2.al`, `h2_frames.al`) and HTTP/3 (`h3.al`).
///
/// Proves byte-for-byte parity between 0-alloc `TextSpanSink` and owned `String` across `HTTP2FrameHeader`,
/// `HTTP2ErrorCode`, `HTTP2Flags`, `HTTP2SettingEntry`, and `HTTP3FrameHeader` (valid, GREASE, & invalid) — all with `0` leaks!
proven mod compiler.tests.t_bsota56_http2_http3_stream

use al.std.core.bytes
use al.std.http.h2.h2
use al.std.http.h2.h2_frames
use al.std.http.h3.h3
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 94 t1116 (BSOTA-56 W94-A): HTTP/2 & HTTP/3 TextOutputStreamable Diagnostics" {
    test "HTTP2FrameHeader, HTTP2ErrorCode, HTTP2Flags & HTTP2SettingEntry match on TextSpanSink & String" {
        let hdr = HTTP2FrameHeader(length: 16_384, frameType: HTTP2FrameType.headers, flags: 0x05, streamIdentifier: 13)
        var bH = Span<u8>(stack: 96)
        var kH = TextSpanSink(buffer: bH)
        var sH = String()
        expect(TextStreamFmt.writeValue(hdr, to: &kH) && TextStreamFmt.writeValue(hdr, to: &sH))
        var strH: String = hdr.toString()
        expect(Substring(kH.written) == "H2Frame(HEADERS, stream=13, len=16384, flags=0x5)")
        expect(kH.count == sH.count && kH.count == strH.count && Bytes.equals(kH.written, at: 0, len: kH.count, strH.asSpan()))

        var bE = Span<u8>(stack: 32)
        var kE = TextSpanSink(buffer: bE)
        var sE = String()
        expect(HTTP2ErrorCode.write(to: &kE, HTTP2ErrorCode.enhanceYourCalm) && HTTP2ErrorCode.write(to: &sE, HTTP2ErrorCode.enhanceYourCalm))
        var strE: String = HTTP2ErrorCode.toString(HTTP2ErrorCode.enhanceYourCalm)
        expect(Substring(kE.written) == "ENHANCE_YOUR_CALM" && kE.count == sE.count && Bytes.equals(kE.written, at: 0, len: kE.count, strE.asSpan()))
        expect(Bytes.equals(HTTP2ErrorCode.name(HTTP2ErrorCode.noError), at: 0, len: 8, b"NO_ERROR"))
        expect(Bytes.equals(HTTP2ErrorCode.name(999), at: 0, len: 7, b"UNKNOWN"))

        let fl = HTTP2Flags(rawValue: (HTTP2Flags.endStream | HTTP2Flags.endHeaders) as u64)
        var bF = Span<u8>(stack: 16)
        var kF = TextSpanSink(buffer: bF)
        expect(TextStreamFmt.writeValue(fl, to: &kF) && Substring(kF.written) == "0x5")
        let sF: String = fl.toString()
        expect(sF.equalsString("0x5", count: 3) && sF.capacity == 16)

        let entry = HTTP2SettingEntry(identifier: HTTP2SettingID.maxFrameSize, value: 16_384)
        var bS = Span<u8>(stack: 64)
        var kS = TextSpanSink(buffer: bS)
        var sS = String()
        expect(TextStreamFmt.writeValue(entry, to: &kS) && TextStreamFmt.writeValue(entry, to: &sS))
        var strS: String = entry.toString()
        expect(Substring(kS.written) == "MAX_FRAME_SIZE=16384" && kS.count == sS.count && Bytes.equals(kS.written, at: 0, len: kS.count, strS.asSpan()))
    }

    test "HTTP3FrameHeader conforms to TextOutputStreamable for standard, GREASE & invalid frames" {
        var wire = Span<u8>(stack: 32)
        let n: usize = HTTP3Codec.encodeFrameHeader(&wire, at: 0, frameType: HTTP3FrameType.headers, payloadLength: 2048)
        let hdr: HTTP3FrameHeader = HTTP3Codec.decodeFrameHeader(wire, at: 0, limit: n)
        let grease = HTTP3FrameHeader(ok: true, frameType: 33, payloadLength: 0, headerBytes: 2)
        let inv = HTTP3FrameHeader(ok: false, frameType: 0, payloadLength: 0, headerBytes: 0)

        var b1 = Span<u8>(stack: 96)
        var k1 = TextSpanSink(buffer: b1)
        var s1 = String()
        expect(TextStreamFmt.writeValue(hdr, to: &k1) && TextStreamFmt.writeValue(hdr, to: &s1))
        var str1: String = hdr.toString()
        expect(Substring(k1.written) == "H3Frame(HEADERS, len=2048, hdrBytes=3)")
        expect(k1.count == s1.count && k1.count == str1.count && Bytes.equals(k1.written, at: 0, len: k1.count, str1.asSpan()))

        var b2 = Span<u8>(stack: 64)
        var k2 = TextSpanSink(buffer: b2)
        var b3 = Span<u8>(stack: 32)
        var k3 = TextSpanSink(buffer: b3)
        expect(TextStreamFmt.writeValue(grease, to: &k2) && TextStreamFmt.writeValue(inv, to: &k3))
        expect(Substring(k2.written) == "H3Frame(GREASE, len=0, hdrBytes=2)" && Substring(k3.written) == "H3Frame(INVALID)")
        let sInv: String = inv.toString()
        expect(sInv.equalsString("H3Frame(INVALID)", count: 16) && sInv.capacity == 16)
    }
}
