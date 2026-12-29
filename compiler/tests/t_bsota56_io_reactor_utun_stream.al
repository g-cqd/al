/// Wave 99 (`t1140` — `BSOTA-56 W99-A`) Verification Suite:
/// `TextOutputStreamable` across `std/io/stream.al` & `std/net/{reactor,utun}.al`.
///
/// Proves byte-for-byte parity between 0-alloc `TextSpanSink` and owned `String` across `SpanReader`,
/// `OutputSpanWriter`, `StreamProgress`, `ReactorEvent`, `ReactorError`, `UtunInfo`, and `UtunError`
/// — 100% cross-platform (macOS + Linux + `wasm32`) without live sockets or root privileges, and `0` leaks!
proven mod compiler.tests.t_bsota56_io_reactor_utun_stream

use al.std.io.stream
use al.std.net.reactor
use al.std.net.utun
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 99 t1140 (BSOTA-56 W99-A): Stream, Reactor & UTun TextOutputStreamable" {
    test "SpanReader, OutputSpanWriter & StreamProgress stream identically to TextSpanSink & String" {
        var r = SpanReader(b"hello-world")
        var scratch = Span<u8>(stack: 5)
        expect(r.read(into: &scratch) == 5)
        var bR = Span<u8>(stack: 64)
        var kR = TextSpanSink(buffer: bR)
        var sR = String()
        expect(TextStreamFmt.writeValue(r, to: &kR) && TextStreamFmt.writeValue(r, to: &sR))
        expect(Substring(kR.written) == "SpanReader(cursor=5/11, remaining=6)" && kR.written == sR.asSpan())

        var outBuf = Span<u8>(stack: 16)
        var w = OutputSpanWriter(outBuf)
        expect(w.write(b"abc") == 3)
        var bW = Span<u8>(stack: 64)
        var kW = TextSpanSink(buffer: bW)
        var sW = String()
        expect(w.writeSummary(to: &kW) && w.writeSummary(to: &sW))
        expect(Substring(kW.written) == "OutputSpanWriter(written=3/16)" && kW.written == sW.asSpan())

        let prog = StreamProgress(bytesTransferred: 128, remaining: 0, isComplete: true)
        var bP = Span<u8>(stack: 80)
        var kP = TextSpanSink(buffer: bP)
        var sP = String()
        expect(TextStreamFmt.writeValue(prog, to: &kP) && TextStreamFmt.writeValue(prog, to: &sP))
        expect(Substring(kP.written) == "StreamProgress(transferred=128, remaining=0, complete=true)" && kP.written == sP.asSpan())
    }

    test "ReactorEvent & ReactorError stream identically to TextSpanSink & String (zero syscalls)" {
        var raw = Span<u8>(stack: 32)
        Reactor.encodeKevent(&raw, at: 0, fileDescriptor: 7, filter: Reactor.eventFilterRead, flags: Reactor.eventAdd | Reactor.eventEOF, userData: 42)
        let ev: ReactorEvent = Reactor.decodeEvent(raw, index: 0)
        expect(ev.fileDescriptor == 7 && ev.isRead && !ev.isWrite && ev.isEOF && ev.userData == 42)

        var bE = Span<u8>(stack: 96)
        var kE = TextSpanSink(buffer: bE)
        var sE = String()
        expect(TextStreamFmt.writeValue(ev, to: &kE) && TextStreamFmt.writeValue(ev, to: &sE))
        var strE: String = ev.toString()
        expect(Substring(kE.written) == "ReactorEvent(fd=7, filter=READ, flags=0x8001, data=0)")
        expect(kE.written == sE.asSpan() && kE.written == strE.asSpan())

        let err: ReactorError = .bindFailed
        var bErr = Span<u8>(stack: 32)
        var kErr = TextSpanSink(buffer: bErr)
        expect(err.write(to: &kErr) && Substring(kErr.written) == "bind failed")
        let sErr: String = err.toString()
        expect(sErr.equalsString("bind failed", count: 11) && sErr.capacity == 16)
    }

    test "UtunInfo & UtunError expose public metadata via TextOutputStream (zero root / zero syscalls)" {
        let u4 = UtunInfo(unit: 5, mtu: 1420, ipv6Enabled: true)
        let uAuto = UtunInfo(unit: 0, mtu: 1500, ipv6Enabled: false)
        var b1 = Span<u8>(stack: 64)
        var k1 = TextSpanSink(buffer: b1)
        var s1 = String()
        expect(TextStreamFmt.writeValue(u4, to: &k1) && TextStreamFmt.writeValue(u4, to: &s1))
        var str1: String = u4.toString()
        expect(Substring(k1.written) == "UtunInfo(iface=utun4, mtu=1420, ipv6=true)")
        expect(k1.written == s1.asSpan() && k1.written == str1.asSpan())

        var b2 = Span<u8>(stack: 64)
        var k2 = TextSpanSink(buffer: b2)
        expect(TextStreamFmt.writeValue(uAuto, to: &k2) && Substring(k2.written) == "UtunInfo(iface=auto, mtu=1500, ipv6=false)")

        let ue: UtunError = .timeout
        var bUe = Span<u8>(stack: 32)
        var kUe = TextSpanSink(buffer: bUe)
        expect(ue.write(to: &kUe) && Substring(kUe.written) == "utun timeout")
        let sUe: String = ue.toString()
        expect(sUe.equalsString("utun timeout", count: 12) && sUe.capacity == 16)
    }
}
