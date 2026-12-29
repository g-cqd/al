/// Wave 93 (`t1112` / `BSOTA-56 W93-B`): `TextOutputStreamable` & SSO `toString()` Parity on
/// `std/net/tls/tls13.al` and `std/net/quic/{quic,quic_stream}.al` (`proven mod`, `0` leaks, zero secrets).
proven mod compiler.tests.t_bsota56_tls_quic_stream

use al.std.net.quic.quic
use al.std.net.quic.quic_stream
use al.std.net.tls.tls13
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W93-B — TLS 1.3 & QUIC TextOutputStreamable Parity (Zero Secrets)" {
    test "TLS13State & TLS13HandshakeSummary stream public protocol state identically on TextSpanSink & String" {
        let st: TLS13State = TLS13State.connected
        var stb = Span<u8>(stack: 32)
        var sts = TextSpanSink(buffer: stb)
        expect(st.write(to: &sts) && sts.written == b"connected")
        var stStr: String = st.toString()
        defer { stStr.release() }
        expect(stStr.utf8 == sts.written)

        let hs1 = TLS13HandshakeSummary(state: TLS13State.connected, epoch: 1, recordsSent: 100, isAESGCM: true)
        let want1: Span<u8> = b"TLS13(state=connected, epoch=1, seq=100, cipher=AES-GCM, keyUpdate=false)"
        var b1 = Span<u8>(stack: 128)
        var s1 = TextSpanSink(buffer: b1)
        expect(hs1.write(to: &s1) && s1.written == want1)
        var str1: String = hs1.toString()
        defer { str1.release() }
        expect(str1.utf8 == want1)

        // Proactive AES-GCM KeyUpdate threshold (23_726_566) flips keyUpdate=true
        let hs2 = TLS13HandshakeSummary(state: TLS13State.connected, epoch: 2, recordsSent: 23_726_566, isAESGCM: true)
        var b2 = Span<u8>(stack: 128)
        var s2 = TextSpanSink(buffer: b2)
        expect(hs2.write(to: &s2) && s2.written == b"TLS13(state=connected, epoch=2, seq=23726566, cipher=AES-GCM, keyUpdate=true)")

        let hs3 = TLS13HandshakeSummary(state: TLS13State.helloRetryRequest, epoch: 0, recordsSent: 0, isAESGCM: false)
        var str3: String = hs3.toString()
        defer { str3.release() }
        expect(str3.utf8 == b"TLS13(state=helloRetryRequest, epoch=0, seq=0, cipher=ChaCha20, keyUpdate=false)")
    }

    test "QUICVariableIntegerResult & QUICConnectionSummary stream identically on TextSpanSink (0-alloc) & String" {
        var wire = Span<u8>(stack: 8)
        let n: usize = QUICWire.encodeVariableInteger(&wire, at: 0, 15_293)
        let vi: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(wire, at: 0, limit: n)
        var vb = Span<u8>(stack: 64)
        var vs = TextSpanSink(buffer: vb)
        expect(vi.write(to: &vs) && vs.written == b"QUICVarInt(value=15293, bytes=2)")
        var vStr: String = vi.toString()
        defer { vStr.release() }
        expect(vStr.utf8 == vs.written)

        let badVi: QUICVariableIntegerResult = QUICWire.decodeVariableInteger(wire, at: 0, limit: 0)
        var bvb = Span<u8>(stack: 32)
        var bvs = TextSpanSink(buffer: bvb)
        expect(badVi.write(to: &bvs) && bvs.written == b"QUICVarInt(invalid)")

        let conn = QUICConnectionSummary(addressValidated: true, bytesReceived: 1200, bytesSent: 600, packetsEncrypted: 8_388_608, isAESGCM: true)
        let wantConn: Span<u8> = b"QUICConn(validated=true, rx=1200, tx=600, pkts=8388608, keyUpdate=true)"
        var cb = Span<u8>(stack: 128)
        var cs = TextSpanSink(buffer: cb)
        expect(conn.write(to: &cs) && cs.written == wantConn)
        var cStr: String = conn.toString()
        defer { cStr.release() }
        expect(cStr.utf8 == wantConn)
    }

    test "QUICStreamFrameResult streams identically on TextSpanSink & String and slices payloadSpan zero-copy" {
        var buf = Span<u8>(stack: 64)
        let payload: Span<u8> = b"hello-quic"
        let n: usize = QUICStreamFrame.encode(&buf, at: 0, streamId: 12, streamOffset: 4096, payload, dataLen: payload.count, fin: true)
        let fr: QUICStreamFrameResult = QUICStreamFrame.decode(buf, at: 0, limit: n)
        expect(fr.ok && fr.payloadSpan(buf) == payload)

        let wantFr: Span<u8> = b"QUICStream(id=12, off=4096, len=10, fin=true, wire=15)"
        var fb = Span<u8>(stack: 96)
        var fs = TextSpanSink(buffer: fb)
        expect(fr.write(to: &fs) && fs.written == wantFr)
        var fStr: String = fr.toString()
        defer { fStr.release() }
        expect(fStr.utf8 == wantFr)

        let inv: QUICStreamFrameResult = QUICStreamFrame.decode(buf, at: 0, limit: 0)
        var ib = Span<u8>(stack: 32)
        var isink = TextSpanSink(buffer: ib)
        expect(inv.write(to: &isink) && isink.written == b"QUICStream(invalid)" && inv.payloadSpan(buf) == b"")
    }
}
