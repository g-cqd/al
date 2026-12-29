/// Wave 97 (`t1131` — `BSOTA-56 W97-B`) Verification Suite:
/// `TextOutputStreamable` across `std/http/client.al` & `std/http/server/{conn_slab,deadline_wheel}.al`.
///
/// Proves byte-for-byte parity between 0-alloc `TextSpanSink` and owned `String` across `ClientResponse`,
/// `ConnectionSlab`/`SlabStats`, `AdmissionGate`/`AdmissionStats`, and `DeadlineWheel.writeBucket` — all with `0` leaks!
proven mod compiler.tests.t_bsota56_http_client_slab_stream

use al.std.core.bytes
use al.std.http.client
use al.std.http.server.conn_slab
use al.std.http.server.deadline_wheel
use al.std.http.types
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 97 t1131 (BSOTA-56 W97-B): HTTP Client, ConnectionSlab & DeadlineWheel TextOutputStream" {
    test "ClientResponse conforms to TextOutputStreamable with TextSpanSink & String parity" {
        let resp = ClientResponse(status: HTTPError.ok, httpStatus: 200, bodyOffset: 38, bodyLength: 13)
        var buf = Span<u8>(stack: 64)
        var sink = TextSpanSink(buffer: buf)
        var sOut = String()
        expect(TextStreamFmt.writeValue(resp, to: &sink) && TextStreamFmt.writeValue(resp, to: &sOut))
        var str: String = resp.toString()
        expect(Substring(sink.written) == "ClientResponse(status=0, http=200, bodyBytes=13)")
        expect(sink.count == sOut.count && sink.count == str.count && Bytes.equals(sink.written, at: 0, len: sink.count, str.asSpan()))
    }

    test "ConnectionSlab snapshot & writeSummary match SlabStats TextOutputStreamable on TextSpanSink & String" {
        var meta = Span<u64>(stack: 32)
        var ctrl = Span<u64>(stack: 12)
        var wheel = Span<u32>(capacity: 49_408)
        var changes = Span<u8>(capacity: 4_096)
        ConnectionSlab.initialize(&meta, &ctrl, &wheel, slots: 4, ingressFileDescriptor: 50, nowNanoseconds: 1_000_000_000, headerTimeoutNanoseconds: 200_000_000)
        let s0: usize = ConnectionSlab.allocateSlot(&meta, &ctrl, &wheel, &changes, slots: 4, fileDescriptor: 100, nowNanoseconds: 1_000_000_000)
        expect(s0 == 0)
        let st: SlabStats = ConnectionSlab.snapshot(ctrl)
        expect(st.active == 1 && st.capacity == 4 && st.watermark == 3 && !st.saturated && !st.draining)

        var b1 = Span<u8>(stack: 96)
        var b2 = Span<u8>(stack: 96)
        var k1 = TextSpanSink(buffer: b1)
        var k2 = TextSpanSink(buffer: b2)
        var sStr = String()
        expect(ConnectionSlab.writeSummary(to: &k1, ctrl) && TextStreamFmt.writeValue(st, to: &k2) && TextStreamFmt.writeValue(st, to: &sStr))
        var str: String = st.toString()
        expect(Substring(k1.written) == "ConnectionSlab(active=1/4, saturated=false, draining=false)")
        expect(k1.count == k2.count && k1.count == sStr.count && k1.count == str.count)
        expect(Bytes.equals(k1.written, at: 0, len: k1.count, k2.written) && Bytes.equals(k1.written, at: 0, len: k1.count, str.asSpan()))
        meta[0] = ConnectionSlab.freeFileDescriptor
    }

    test "AdmissionGate snapshot & writeSummary and DeadlineWheel.writeBucket match on TextSpanSink & String" {
        var gate = Span<u64>(stack: 4)
        AdmissionGate.initialize(&gate, capacity: 8)
        for _ in 0..8 { _ = AdmissionGate.onAdmit(&gate) }
        let st: AdmissionStats = AdmissionGate.snapshot(gate)
        expect(st.active == 8 && st.capacity == 8 && st.lowWatermark == 7 && st.saturated)

        var b1 = Span<u8>(stack: 96)
        var b2 = Span<u8>(stack: 96)
        var k1 = TextSpanSink(buffer: b1)
        var k2 = TextSpanSink(buffer: b2)
        var sOut = String()
        expect(AdmissionGate.writeSummary(to: &k1, gate) && TextStreamFmt.writeValue(st, to: &k2) && TextStreamFmt.writeValue(st, to: &sOut))
        var str: String = st.toString()
        expect(Substring(k1.written) == "AdmissionGate(active=8/8, watermark=7, saturated=true)")
        expect(k1.count == k2.count && k1.count == sOut.count && k1.count == str.count)
        expect(Bytes.equals(k1.written, at: 0, len: k1.count, k2.written) && Bytes.equals(k1.written, at: 0, len: k1.count, str.asSpan()))

        var bW = Span<u8>(stack: 64)
        var kW = TextSpanSink(buffer: bW)
        var sW = String()
        expect(DeadlineWheel.writeBucket(to: &kW, 150_000_000) && DeadlineWheel.writeBucket(to: &sW, 150_000_000))
        expect(Substring(kW.written) == "DeadlineWheel(bucket=3, tickMs=50)" && Bytes.equals(kW.written, at: 0, len: kW.count, sW.asSpan()))
    }
}
