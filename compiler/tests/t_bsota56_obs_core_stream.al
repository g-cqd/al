/// Wave 89 (`t1091` / `BSOTA-56 W89-B`): `TextOutputStreamable` & SSO `toString()` Parity on
/// `std/observation/{metrics,undo_history}` and `std/core/{error,range}` (`proven mod`, `0` leaks).
proven mod compiler.tests.t_bsota56_obs_core_stream

use al.std.core.error
use al.std.core.range
use al.std.observation.metrics
use al.std.observation.undo_history
use al.std.text.string
use al.std.text.text_stream

suite "BSOTA-56 W89-B — Observation & Core TextOutputStreamable Parity" {
    test "MetricCounter, MetricGauge & MetricHistogram stream identically on TextSpanSink (0-alloc) & String" {
        let c: MetricCounter = MetricCounter.zero.add(10).add(32)
        var cb = Span<u8>(stack: 32)
        var cs = TextSpanSink(buffer: cb)
        expect(c.write(to: &cs) && cs.written == b"42")
        var cStr: String = c.toString()
        defer { cStr.release() }
        expect(cStr.utf8 == cs.written)

        let g: MetricGauge = MetricGauge(5).set(-3).set(19).set(7)
        var gb = Span<u8>(stack: 64)
        var gs = TextSpanSink(buffer: gb)
        expect(g.write(to: &gs) && gs.written == b"7 (min=-3, max=19)")
        var gStr: String = g.toString()
        defer { gStr.release() }
        expect(gStr.utf8 == gs.written)

        var pb = Span<u8>(stack: 64)
        var ps = TextSpanSink(buffer: pb)
        expect(MetricHistogram.writePrometheusLine(to: &ps, b"http_requests_total", value: 42))
        expect(ps.written == b"http_requests_total 42\n")
        var pStr = String(capacity: 32)
        defer { pStr.release() }
        expect(MetricHistogram.writePrometheusLine(to: &pStr, b"http_requests_total", value: 42) && pStr.utf8 == ps.written)
    }

    test "UndoHistory & UndoHistorySummary stream identically on TextSpanSink (0-alloc) & String without consuming linear handle" {
        let h = UndoHistory(initial: 10)
        h.record(20)
        h.record(30)
        _ = h.undo(fallback: -1)

        let snap: UndoHistorySummary = h.summary()
        expect(snap.position == 1 && snap.count == 3 && snap.canUndo && snap.canRedo)

        var b1 = Span<u8>(stack: 64)
        var s1 = TextSpanSink(buffer: b1)
        expect(h.write(to: &s1) && s1.written == b"UndoHistory(pos=1, count=3, undo=true, redo=true)")

        var b2 = Span<u8>(stack: 64)
        var s2 = TextSpanSink(buffer: b2)
        expect(snap.write(to: &s2) && s2.written == s1.written)

        var hStr: String = h.toString()
        var snapStr: String = snap.toString()
        defer { hStr.release()
            snapStr.release() }
        expect(hStr.utf8 == s1.written && snapStr.utf8 == s1.written)
        h.release()
    }

    test "MathError, Range & ClosedRange stream identically on TextSpanSink (0-alloc) & SSO String" {
        let e1: MathError = .divisionByZero
        let e2: MathError = .outOfBounds(99)
        var eb1 = Span<u8>(stack: 48)
        var es1 = TextSpanSink(buffer: eb1)
        expect(e1.write(to: &es1) && es1.written == b"division by zero")
        var e1Str: String = e1.toString()
        defer { e1Str.release() }
        expect(e1Str.utf8 == es1.written)

        var eb2 = Span<u8>(stack: 48)
        var es2 = TextSpanSink(buffer: eb2)
        expect(e2.write(to: &es2) && es2.written == b"index out of bounds (99)")
        var e2Str: String = e2.toString()
        defer { e2Str.release() }
        expect(e2Str.utf8 == es2.written)

        let r = Range(lower: -5, upper: 10)
        var rb = Span<u8>(stack: 32)
        var rs = TextSpanSink(buffer: rb)
        expect(r.write(to: &rs) && rs.written == b"-5..<10")
        var rStr: String = r.toString()
        defer { rStr.release() }
        expect(rStr.utf8 == rs.written)

        let cr = ClosedRange(lower: 0, upper: 100)
        var crb = Span<u8>(stack: 32)
        var crs = TextSpanSink(buffer: crb)
        expect(cr.write(to: &crs) && crs.written == b"0...100")
        var crStr: String = cr.toString()
        defer { crStr.release() }
        expect(crStr.utf8 == crs.written)
    }
}
