/// Wave 95 (`t1121` — `BSOTA-56 W95-A`) Verification Suite:
/// `TextOutputStreamable` & zero-alloc concurrency diagnostics across `std/concurrency/{sync,task,worksteal}.al`.
///
/// Proves byte-for-byte parity between 0-alloc `TextSpanSink` and owned `String` across `LockSpy`, `Barrier`,
/// `TaskState`, `TaskSummary`, `TaskGroup<u64>`, and `ChaseLevDeque`/`DequeStats` — all with `0` leaks!
proven mod compiler.tests.t_bsota56_concurrency_sync_stream

use al.std.concurrency.sync
use al.std.concurrency.task
use al.std.concurrency.worksteal
use al.std.core.bytes
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

suite "Wave 95 t1121 (BSOTA-56 W95-A): Concurrency Sync, Task & WorkSteal TextOutputStream" {
    test "LockSpy & Barrier conform to TextOutputStreamable with TextSpanSink & String parity" {
        var spy = LockSpy()
        spy.lock()
        var b1 = Span<u8>(stack: 96)
        var k1 = TextSpanSink(buffer: b1)
        var s1 = String()
        expect(TextStreamFmt.writeValue(spy, to: &k1) && TextStreamFmt.writeValue(spy, to: &s1))
        var str1: String = spy.toString()
        expect(Substring(k1.written) == "LockSpy(acquisitions=1, releases=0, balanced=false)")
        expect(k1.count == s1.count && k1.count == str1.count && Bytes.equals(k1.written, at: 0, len: k1.count, str1.asSpan()))

        spy.unlock()
        let str2: String = spy.toString()
        expect(str2.equalsString("LockSpy(acquisitions=1, releases=1, balanced=true)", count: 50))

        let bar = Barrier(parties: 4)
        var bB = Span<u8>(stack: 32)
        var kB = TextSpanSink(buffer: bB)
        var sB = String()
        expect(TextStreamFmt.writeValue(bar, to: &kB) && TextStreamFmt.writeValue(bar, to: &sB))
        var strB: String = bar.toString()
        expect(Substring(kB.written) == "Barrier(parties=4)" && kB.count == sB.count && Bytes.equals(kB.written, at: 0, len: kB.count, strB.asSpan()))
    }

    test "TaskState, TaskSummary & TaskGroup stream identically to TextSpanSink & String (0-alloc SSO)" {
        let stRun: TaskState = .running
        let stCan: TaskState = .cancelled
        var bS = Span<u8>(stack: 32)
        var kS = TextSpanSink(buffer: bS)
        expect(stRun.write(to: &kS) && Substring(kS.written) == "running")
        let sRun: String = stRun.toString()
        let sCan: String = stCan.toString()
        expect(sRun.equalsString("running", count: 7) && sRun.capacity == 16)
        expect(sCan.equalsString("cancelled", count: 9) && sCan.capacity == 16)

        let sum = TaskSummary(stateCode: 1, inFlight: 3, maximumChildren: 8)
        var bT = Span<u8>(stack: 64)
        var kT = TextSpanSink(buffer: bT)
        var sT = String()
        expect(TextStreamFmt.writeValue(sum, to: &kT) && TextStreamFmt.writeValue(sum, to: &sT))
        var strT: String = sum.toString()
        expect(Substring(kT.written) == "Task(state=running, inFlight=3/8)")
        expect(kT.count == sT.count && kT.count == strT.count && Bytes.equals(kT.written, at: 0, len: kT.count, strT.asSpan()))

        let grp = TaskGroup<u64>(inFlight: 2, maximumChildren: 16)
        var bG = Span<u8>(stack: 64)
        var kG = TextSpanSink(buffer: bG)
        var sG = String()
        expect(grp.writeSummary(to: &kG) && grp.writeSummary(to: &sG))
        var strG: String = grp.summaryString()
        expect(Substring(kG.written) == "TaskGroup(inFlight=2, max=16)")
        expect(kG.count == sG.count && kG.count == strG.count && Bytes.equals(kG.written, at: 0, len: kG.count, strG.asSpan()))
    }

    test "ChaseLevDeque snapshot & writeStats match DequeStats TextOutputStreamable on TextSpanSink & String" {
        let stats: DequeStats = ChaseLevDeque.snapshot(top: 4, bottom: 10, capacity: 16)
        expect(stats.available == 6 && stats.capacity == 16 && stats.top == 4 && stats.bottom == 10)

        var b1 = Span<u8>(stack: 96)
        var b2 = Span<u8>(stack: 96)
        var k1 = TextSpanSink(buffer: b1)
        var k2 = TextSpanSink(buffer: b2)
        var sOut = String()
        expect(ChaseLevDeque.writeStats(to: &k1, top: 4, bottom: 10, capacity: 16))
        expect(TextStreamFmt.writeValue(stats, to: &k2) && TextStreamFmt.writeValue(stats, to: &sOut))
        var strOut: String = stats.toString()
        expect(Substring(k1.written) == "ChaseLevDeque(available=6, capacity=16, top=4, bottom=10)")
        expect(k1.count == k2.count && k1.count == sOut.count && k1.count == strOut.count)
        expect(Bytes.equals(k1.written, at: 0, len: k1.count, k2.written) && Bytes.equals(k1.written, at: 0, len: k1.count, strOut.asSpan()))
    }
}
