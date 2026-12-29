/// End-to-End Regression Suite — `BSOTA-56 W90-C` (`t1097`):
/// `TextOutputStreamable` (`TextSpanSink` 0-alloc & owned `String` byte-for-byte parity) on
/// `std/concurrency/{raft,session}.al` and `std/math/stats.al` (`0` leaks).
proven mod compiler.tests.t_bsota56_concurrency_stats_stream

use al.std.concurrency.raft
use al.std.concurrency.session
use al.std.math.stats
use al.std.text.string
use al.std.text.text_stream

test "t1097 #1: RaftReplica & DurableReceipt TextOutputStreamable parity across TextSpanSink & String (0 leaks)" {
    var node: RaftReplica = RaftReplica.fresh(nodeId: 2, clusterSize: 5)
    var log = Span<u64>(stack: 8)
    node.startElection()
    expect(node.tryBecomeLeader(votes: 3))
    _ = node.appendVolatile(&log)
    let rcpt: DurableReceipt = node.flushWal()
    expect(node.tryCommit(targetIdx: 1, replicatedCount: 3, log))

    var rBuf = Span<u8>(stack: 64)
    var rSink = TextSpanSink(buffer: rBuf)
    expect(rcpt.write(to: &rSink))
    let rStr: String = rcpt.toString()
    expect(rSink.written == b"DurableReceipt(term=1, flushed=1)" && rStr.utf8 == rSink.written)

    var nBuf = Span<u8>(stack: 128)
    var nSink = TextSpanSink(buffer: nBuf)
    expect(node.write(to: &nSink))
    let nStr: String = node.toString()
    expect(nSink.written == b"RaftReplica(id=2, role=Leader, term=1, commit=1, durable=1, log=1)")
    expect(nStr.utf8 == nSink.written)
}

test "t1097 #2: Session Outcome TextOutputStreamable across empty, ok, and failed cases (0 leaks)" {
    let e: Outcome = .empty
    let o: Outcome = .ok(42)
    let f: Outcome = .failed(7)

    var b1 = Span<u8>(stack: 32)
    var s1 = TextSpanSink(buffer: b1)
    expect(e.write(to: &s1) && s1.written == b"empty" && e.toString().utf8 == s1.written)

    var b2 = Span<u8>(stack: 32)
    var s2 = TextSpanSink(buffer: b2)
    expect(o.write(to: &s2) && s2.written == b"ok(42)" && o.toString().utf8 == s2.written)

    var b3 = Span<u8>(stack: 32)
    var s3 = TextSpanSink(buffer: b3)
    expect(f.write(to: &s3) && s3.written == b"failed(7)" && f.toString().utf8 == s3.written)
}

test "t1097 #3: WelfordState & StatsSummary TextOutputStreamable parity across TextSpanSink & String (0 leaks)" {
    let xs: Span<f64> = [10.0, 20.0, 30.0, 40.0]
    let wf: WelfordState = Stats.welford(xs, count: 4)
    var wBuf = Span<u8>(stack: 96)
    var wSink = TextSpanSink(buffer: wBuf)
    expect(wf.write(to: &wSink))
    let wStr: String = wf.toString()
    expect(wSink.written == b"WelfordState(n=4, mean=25.00, stddev=12.91)" && wStr.utf8 == wSink.written)

    let sum: StatsSummary = Stats.summarize(xs, count: 4)
    var sBuf = Span<u8>(stack: 128)
    var sSink = TextSpanSink(buffer: sBuf)
    expect(sum.write(to: &sSink))
    let sStr: String = sum.toString()
    expect(sSink.written == b"StatsSummary(n=4, min=10.00, median=25.00, max=40.00, mean=25.00, stddev=12.91)")
    expect(sStr.utf8 == sSink.written)

    // Invalid summary renders deterministically without NaN corruption
    let nanVal: f64 = 0.0 / 0.0
    let badXs: Span<f64> = [nanVal]
    let badSum: StatsSummary = Stats.summarize(badXs, count: 1, policy: .failOnNonFinite)
    expect(badSum.toString().utf8 == b"StatsSummary(invalid)")
}
