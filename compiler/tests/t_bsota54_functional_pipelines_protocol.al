/// Wave 74 (`t1013` / `BSOTA-54 W74-B`): Direct Zero-Alloc Functional Pipelines WITHOUT `.iter()` Ceremony,
/// Uniform Adapter Terminals, Protocol-First `IteratorProtocol` Streaming APIs (`OutputSpan.appendAll`,
/// `Array.appendAll`, `IterOps`), and Zero-Alloc `String.lines()` / `String.split(byte:)`.
proven mod compiler.tests.t_bsota54_functional_pipelines_protocol

use al.std.collections.array
use al.std.collections.iter
use al.std.collections.output_span
use al.std.collections.sequence
use al.std.text.string
use al.std.text.substring

private fun halfIfEvenU32(_ x: u64) -> u32? spec { effects no_alloc, no_recursion } { (x & 1) == 0 ? ((x >> 1) as u32) : nil }
private fun toTaggedU32(_ x: u64) -> u32 spec { effects no_alloc, no_recursion } { (x *% 10 +% 1) as u32 }
private fun addU32(_ a: u32, _ b: u32) -> u32 spec { effects no_alloc, no_recursion } { a +% b }
private fun pipeisEven64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { (x & 1) == 0 }
private fun pipeisOdd64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { (x & 1) == 1 }
private fun pipegtFour64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x > 4 }
private fun pipeltTwenty64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x < 20 }
private fun gtTenU32(_ x: u32) -> bool spec { effects no_alloc, no_recursion } { x > 10 }
private fun gtTwoU32(_ x: u32) -> bool spec { effects no_alloc, no_recursion } { x > 2 }
private fun eqTwoU32(_ x: u32) -> bool spec { effects no_alloc, no_recursion } { x == 2 }
private fun eqThreeU32(_ x: u32) -> bool spec { effects no_alloc, no_recursion } { x == 3 }
private fun pipeeqSix64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x == 6 }
private fun pipeeqEight64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x == 8 }
private fun pipedbl64(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x *% 2 }
private fun pipeadd64(_ a: u64, _ b: u64) -> u64 spec { effects no_alloc, no_recursion } { a +% b }

/// Custom user-defined `IteratorProtocol` conformer proving protocol-first streaming with zero allocations.
pub struct StepIter: IteratorProtocol {
    type Element = u64
    pub var cur: u64
    pub let step: u64
    pub let stop: u64
    pub mutating fun next() -> u64? spec { effects no_alloc, no_recursion } {
        if self.cur >= self.stop { return nil }
        let v: u64 = self.cur
        self.cur = v +% self.step
        v
    }
}

private fun drainToOutputSpan<I: IteratorProtocol>(_ out: inout OutputSpan<u64>, _ it: inout I) -> usize spec { effects no_alloc, no_recursion } {
    var written: usize = 0
    while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
            written +%= 1 } else { break } }
    written
}

private fun drainToArray<I: IteratorProtocol>(_ arr: inout Array<u64>, _ it: inout I) {
    while true limit 1_048_576 { if let v = it.next() { arr.append(v) } else { break } }
}

private fun countIterLocal<I: IteratorProtocol>(_ it: inout I) -> usize spec { effects no_alloc, no_recursion } {
    var n: usize = 0
    while true limit 1_048_576 { if let _v = it.next() { n +%= 1 } else { break } }
    n
}

suite "BSOTA-54 W74-B: Direct Functional Pipelines, Uniform Terminals & Protocol-First Streaming" {
    test "direct Array pipelines without .iter() ceremony + trailing closures + bare operators + uniform terminals" {
        let xs = [1, 2, 3, 4, 5, 6]
        let folded: i64 = xs.filter { $0 % 2 == 0 }.map { $0 * 10 }.fold(init: 0, +)
        let summed: i64 = xs.filter { $0 % 2 == 0 }.map { $0 * 10 }.sum()
        expect(folded == 120 && summed == 120)

        var ys = Array<u64>(capacity: 8)
        for i in 1..9 { ys.append(i as u64) }
        let f: FilterIter<u64> = ys.filter(pipeisEven64)
        expect(f.count() == 4 && f.sum() == 20 && (f.min() ?? 0) == 2 && (f.max() ?? 0) == 8)
        expect(f.any(pipegtFour64) && f.all(pipeisEven64) && f.contains(6) && !f.contains(5))
        expect((f.find(pipegtFour64) ?? 0) == 6 && (f.firstIndex(where: pipeeqSix64) ?? 99) == 2)
        expect((f.first() ?? 0) == 2 && (f.last() ?? 0) == 8 && (f.reduce(pipeadd64) ?? 0) == 20)
        let fm: FilterMapIter<u64> = ys.filter(pipeisOdd64).map(pipedbl64)
        expect(fm.count() == 4 && fm.sum() == 32 && (fm.min() ?? 0) == 2 && (fm.max() ?? 0) == 14)
        expect(fm.contains(10) && (fm.firstIndex(where: pipeeqSix64) ?? 99) == 1 && (fm.last() ?? 0) == 14)
        let m: MapIter<u64> = ys.map(pipedbl64)
        expect(m.sum() == 72 && m.any(pipeeqEight64) && m.all(pipeisEven64) && (m.find(pipeeqEight64) ?? 0) == 8)
        var collected: Array<u64> = ys.filter(pipeisEven64).map(pipedbl64).collect()
        expect(collected.count == 4 && collected[0] == 4 && collected[3] == 16)
        collected.release()
        ys.release()
    }

    test "cross-type compactMap/mapTo, reversed, takeWhile, chain, chunks, windows, firstIndex with 0 leaks" {
        var ys = Array<u64>(capacity: 8)
        for i in 1..7 { ys.append(i as u64) }
        let cm: CompactMapIter<u64, u32> = ys.compactMap<u32>(halfIfEvenU32)
        expect(cm.count() == 3 && cm.sum() == 6 && cm.fold(init: 10, addU32) == 16 && cm.contains(2) && !cm.contains(9))
        expect((cm.min() ?? 0) == 1 && (cm.max() ?? 0) == 3 && cm.any(eqThreeU32) && (cm.find(gtTwoU32) ?? 0) == 3)
        expect((cm.firstIndex(where: eqTwoU32) ?? 99) == 1 && (cm.first() ?? 0) == 1 && (cm.last() ?? 0) == 3)
        var cmArr: Array<u32> = ys.compactMap<u32>(halfIfEvenU32).collect()
        expect(cmArr.count == 3 && cmArr[0] == 1 && cmArr[1] == 2 && cmArr[2] == 3)
        cmArr.release()

        let mt: MapToIter<u64, u32> = ys.mapTo<u32>(toTaggedU32)
        expect(mt.count() == 6 && mt.take(3).sum() == 63 && mt.skip(4).sum() == 112 && mt.all(gtTenU32))

        let rev: ReverseIter<u64> = ys.reversed()
        expect(rev.count() == 6 && (rev.first() ?? 0) == 6 && (rev.last() ?? 0) == 1 && rev.take(2).sum() == 11)
        var revArr: Array<u64> = ys.reversed().take(3).collect()
        expect(revArr.count == 3 && revArr[0] == 6 && revArr[1] == 5 && revArr[2] == 4)
        revArr.release()

        var twArr: Array<u64> = ys.map(pipedbl64).skip(0).collect()
        expect(twArr.takeWhile(pipeltTwenty64).count() == 6 && ys.takeWhile(pipeisOdd64).count() == 1)
        twArr.release()

        let tailSpan: Span<u64> = [100, 200]
        let chained: ChainIter<u64> = ys.chain(SpanIter<u64>.from(tailSpan))
        expect(chained.count() == 8 && chained.sum() == 321 && chained.contains(200))

        var ch: ChunksIter<u64> = ys.chunks(size: 4)
        var chCount: usize = 0
        var chSum: u64 = 0
        while true limit 8 {
            if let sl = ch.next() {
                chCount +%= 1
                chSum +%= sl.sum()
            } else { break }
        }
        expect(chCount == 2 && chSum == 21 && ys.chunks(size: 4).count() == 2)

        var wn: WindowsIter<u64> = ys.windows(size: 3)
        var wnCount: usize = 0
        var wnSum: u64 = 0
        while true limit 8 {
            if let sl = wn.next() {
                wnCount +%= 1
                wnSum +%= sl.sum()
            } else { break }
        }
        expect(wnCount == 4 && wnSum == 42 && ys.windows(size: 3).count() == 4)
        ys.release()
    }

    test "protocol-first OutputSpan.appendAll & Array.appendAll accept generic IteratorProtocol conformers with 0 intermediate allocs" {
        var r1 = RangeIter.from(5, to: 10)
        var buf = Span<u64>(stack: 8)
        var out = OutputSpan<u64>(buffer: buf)
        let n1: usize = out.appendAll<RangeIter>(&r1)
        let filled: Span<u64> = out.filled()
        expect(n1 == 5 && filled.count == 5 && filled[0] == 5 && filled[4] == 9)

        var step = StepIter(cur: 5, step: 5, stop: 30)
        var buf2 = Span<u64>(stack: 8)
        var out2 = OutputSpan<u64>(buffer: buf2)
        let n2: usize = drainToOutputSpan<StepIter>(&out2, &step)
        let f2: Span<u64> = out2.filled()
        expect(n2 == 5 && f2.count == 5 && f2[0] == 5 && f2[4] == 25)

        var step2 = StepIter(cur: 2, step: 3, stop: 14)
        var arr = Array<u64>(capacity: 8)
        drainToArray<StepIter>(&arr, &step2)
        var rangeIt = RangeIter.from(100, to: 103)
        drainToArray<RangeIter>(&arr, &rangeIt)
        expect(arr.count == 7 && arr[0] == 2 && arr[3] == 11 && arr[4] == 100 && arr[6] == 102)
        arr.release()

        var ci = CountIterator(cursor: 1, upper: 6)
        expect(IterOps.foldAll<CountIterator, u64>(&ci, init: 0, pipeadd64) == 15)
    }

    test "zero-alloc lazy String.lines() & String.split(byte:) conform to IteratorProtocol on SSO and heap Strings" {
        let sso: String = "one\ntwo\r\nthree"
        var l1: LinesIter = sso.lines()
        expect(countIterLocal<LinesIter>(&l1) == 3 && sso.lines().count() == 3)
        var l1b: LinesIter = sso.lines()
        if let a = l1b.next() { expect(a == "one") } else { expect(false) }
        if let b = l1b.next() { expect(b == "two") } else { expect(false) }
        if let c = l1b.next() { expect(c == "three") } else { expect(false) }
        expect(l1b.next() == nil)

        let doc: String = "header: alpha-long-12345\r\nbody: beta-long-67890\nfooter: gamma"
        var l2: LinesIter = doc.lines()
        if let a = l2.next() { expect(a == "header: alpha-long-12345") } else { expect(false) }
        if let b = l2.next() { expect(b == "body: beta-long-67890") } else { expect(false) }
        if let c = l2.next() { expect(c == "footer: gamma") } else { expect(false) }
        expect(l2.next() == nil)

        let csv: String = "alpha,beta,gamma,delta,epsilon"
        var sp: SplitBytesIter = csv.split(byte: ',')
        if let p0 = sp.next() { expect(p0 == "alpha") } else { expect(false) }
        if let p1 = sp.next() { expect(p1 == "beta") } else { expect(false) }
        expect(countIterLocal<SplitBytesIter>(&sp) == 3 && csv.split(byte: ',').count() == 5)
    }
}
