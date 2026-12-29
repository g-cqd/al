/// Wave 90 (`t1096` — `BSOTA-56 W90-B`) Verification Suite:
/// 1. `Result<T, E>.writeSummary` & inline SSO `summaryString()` across `TextSpanSink` (0-alloc) & `String`;
/// 2. `LatencyHistogram.{snapshot, writeSummary}` + `HistogramSnapshot` `TextOutputStreamable`/`toString()`;
/// 3. `MinHeap` & `MinMaxHeap` `peek`/`min`/`max`/`capacity`/`writeSummary`/`toString()` across `TextSpanSink` & `String`;
/// 4. `BTreeMap` & `BTreeSet` `get`/`minKey`/`maxKey`/`min`/`max`/`writeSummary`/`toString()` — all with `0` leaks!
proven mod compiler.tests.t_bsota56_core_heap_btree_stream

use al.std.collections.btree
use al.std.collections.heap
use al.std.core.bytes
use al.std.core.metrics
use al.std.core.result
use al.std.text.string
use al.std.text.substring
use al.std.text.text_stream

private enum W90Err {
    case boom
}

suite "Wave 90 t1096 (BSOTA-56 W90-B): Result, CoreMetrics, Heap & BTree TextOutputStream" {
    test "Result<T, E> writeSummary & SSO summaryString match across TextSpanSink & String" {
        let okR: Result<i64, W90Err> = Result.ok(42)
        let errR: Result<i64, W90Err> = Result.err(W90Err.boom)
        var b1 = Span<u8>(stack: 16)
        var b2 = Span<u8>(stack: 16)
        var k1 = TextSpanSink(buffer: b1)
        var k2 = TextSpanSink(buffer: b2)
        var s1 = String()
        var s2 = String()
        expect(okR.writeSummary(to: &k1) && okR.writeSummary(to: &s1))
        expect(errR.writeSummary(to: &k2) && errR.writeSummary(to: &s2))
        let ss1: String = okR.summaryString()
        let ss2: String = errR.summaryString()
        expect(Substring(k1.written) == "Ok" && Substring(k2.written) == "Err")
        expect(s1.equalsString("Ok", count: 2) && s2.equalsString("Err", count: 3))
        expect(ss1.equalsString("Ok", count: 2) && ss1.capacity == 16 && ss2.equalsString("Err", count: 3) && ss2.capacity == 16)
    }

    test "LatencyHistogram snapshot & writeSummary match identically on TextSpanSink & String" {
        var buckets = Span<u64>(stack: 64)
        var summary = Span<u64>(stack: 4)
        LatencyHistogram.reset(&buckets, &summary)
        let emptySnap: HistogramSnapshot = LatencyHistogram.snapshot(buckets, summary)
        expect(emptySnap.count == 0 && emptySnap.min == 0 && emptySnap.max == 0)

        for i in 1..101 { LatencyHistogram.record(&buckets, &summary, sample: i as u64) }
        let snap: HistogramSnapshot = LatencyHistogram.snapshot(buckets, summary)
        expect(snap.count == 100 && snap.min == 1 && snap.max == 100 && snap.p99 == 100)

        var b1 = Span<u8>(stack: 128)
        var b2 = Span<u8>(stack: 128)
        var k1 = TextSpanSink(buffer: b1)
        var k2 = TextSpanSink(buffer: b2)
        var sOut = String()
        expect(LatencyHistogram.writeSummary(to: &k1, buckets, summary))
        expect(TextStreamFmt.writeValue(snap, to: &k2) && TextStreamFmt.writeValue(snap, to: &sOut))
        let snapStr: String = snap.toString()
        expect(k1.count == k2.count && k1.count == sOut.count && k1.count == snapStr.count)
        expect(Bytes.equals(k1.written, at: 0, len: k1.count, k2.written))
        expect(Bytes.equals(k1.written, at: 0, len: k1.count, sOut.asSpan()))
        expect(Substring(k1.written).hasPrefix("Histogram(count=100, min=1, p50="))
    }

    test "MinHeap & MinMaxHeap peek/min/max & writeSummary/toString match across TextSpanSink & String (0 leaks)" {
        var mh = MinHeap()
        defer { mh.release() }
        expect(mh.isEmpty && mh.peek() == nil)
        mh.insert(30)
        mh.insert(10)
        mh.insert(20)
        expect((mh.peek() ?? 0) == 10 && mh.capacity >= 3)
        var bH = Span<u8>(stack: 64)
        var kH = TextSpanSink(buffer: bH)
        var sH = String()
        expect(mh.writeSummary(to: &kH) && mh.writeSummary(to: &sH))
        var strH: String = mh.toString()
        expect(Substring(kH.written).hasPrefix("MinHeap(count=3, capacity=") && kH.count == sH.count && kH.count == strH.count)
        expect(Bytes.equals(kH.written, at: 0, len: kH.count, strH.asSpan()))

        var mm = MinMaxHeap()
        defer { mm.release() }
        expect(mm.min() == nil && mm.max() == nil)
        mm.insert(50)
        mm.insert(10)
        mm.insert(90)
        expect((mm.min() ?? 0) == 10 && (mm.max() ?? 0) == 90)
        var bM = Span<u8>(stack: 64)
        var kM = TextSpanSink(buffer: bM)
        var sM = String()
        expect(mm.writeSummary(to: &kM) && mm.writeSummary(to: &sM))
        var strM: String = mm.toString()
        expect(Substring(kM.written).hasPrefix("MinMaxHeap(count=3, capacity=") && kM.count == sM.count && kM.count == strM.count)
        expect(Bytes.equals(kM.written, at: 0, len: kM.count, strM.asSpan()))
    }

    test "BTreeMap & BTreeSet get/min/max & writeSummary/toString match across TextSpanSink & String (0 leaks)" {
        var bt = BTreeMap()
        defer { bt.release() }
        expect(bt.isEmpty && bt.get(1) == nil && bt.minKey() == nil && bt.maxKey() == nil)
        bt.set(20, 200)
        bt.set(5, 50)
        bt.set(40, 400)
        expect((bt.get(20) ?? 0) == 200 && bt.get(99) == nil && (bt.minKey() ?? 0) == 5 && (bt.maxKey() ?? 0) == 40)
        var bMap = Span<u8>(stack: 64)
        var kMap = TextSpanSink(buffer: bMap)
        var sMap = String()
        expect(bt.writeSummary(to: &kMap) && bt.writeSummary(to: &sMap))
        var strMap: String = bt.toString()
        expect(Substring(kMap.written) == "BTreeMap(count=3, nodes=1)" && kMap.count == sMap.count && kMap.count == strMap.count)
        expect(Bytes.equals(kMap.written, at: 0, len: kMap.count, strMap.asSpan()))

        var bs = BTreeSet()
        defer { bs.release() }
        expect(bs.min() == nil && bs.max() == nil)
        bs.insert(9)
        bs.insert(3)
        bs.insert(27)
        expect((bs.min() ?? 0) == 3 && (bs.max() ?? 0) == 27)
        var bSet = Span<u8>(stack: 64)
        var kSet = TextSpanSink(buffer: bSet)
        var sSet = String()
        expect(bs.writeSummary(to: &kSet) && bs.writeSummary(to: &sSet))
        var strSet: String = bs.toString()
        expect(Substring(kSet.written) == "BTreeSet(count=3)" && kSet.count == sSet.count && kSet.count == strSet.count)
        expect(Bytes.equals(kSet.written, at: 0, len: kSet.count, strSet.asSpan()))
    }
}
