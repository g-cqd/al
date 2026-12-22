/// End-to-End Integration Suite for Stage 4 Collections + Stage 7 Async + `ObservationRegistrar` (`proven`).
proven mod compiler.tests.t_stdlib_integration_suite

use al.std.collections.bitset
use al.std.collections.btree
use al.std.collections.deque
use al.std.collections.heap
use al.std.collections.ordered_dictionary
use al.std.collections.set
use al.std.concurrency.async.combinators
use al.std.concurrency.async.core
use al.std.concurrency.async.time_channel

test "Stage 4 collections interoperate cleanly with Stage 7 for-await async streams and VirtualTestClock" {
    var dq = Deque<u64>()
    var seen = Set<u64>()
    var bt = BTreeMap()
    var mh = MinHeap()
    var bits = BitSet256()

    // Drive elements through `for await` -> Deque, Set, BTreeMap, 4-ary MinHeap & BitSet256
    var stream = AsyncRange(start: 10, end: 25)
    for await v in stream {
        dq.pushBack(v)
        let _ins: bool = seen.insert(v)
        bt.set(v, v *% 2)
        mh.insert(v)
        bits.insert(v as usize)
    }
    expect(dq.count() == 15 && seen.count() == 15 && bt.count() == 15 && mh.count() == 15 && bits.count() == 15)
    expect(mh.peekOr(0) == 10 && bt.minKeyOr(0) == 10 && bt.maxKeyOr(0) == 24 && bt.getOr(17, fallback: 0) == 34)
    expect(bits.nextSetBit(from: 0) == 10 && dq.popFrontOr(0) == 10 && dq.popBackOr(0) == 24)

    var od = OrderedDictionary<u64, u64>()
    od.set(3, 300)
    od.set(1, 100)
    od.set(2, 200)
    expect(od.keyAt(0) == 3 && od.keyAt(1) == 1 && od.getOr(2, fallback: 0) == 200)

    dq.release()
    seen.release()
    bt.release()
    mh.release()
    od.release()
}

test "VirtualTestClock drives AsyncDebounce + AsyncThrottle + bounded AsyncChannelState cancel-drain deterministically" {
    var clk = VirtualTestClock(startNs: 100)
    var db = AsyncDebounce(quietWindowNs: 50)
    var th = AsyncThrottle(intervalNs: 40)
    var ring = Span<u64>(stack: 8)
    var ch = AsyncChannelState(capacity: 8)

    db.push(77, atNs: clk.nowNs())
    clk.advance(byNs: 50)
    let r: PollValue = db.poll(clk)
    expect(r.isReady() && r.value == 77)
    let t0: PollValue = th.offer(r.value, clk)
    expect(t0.isReady() && ch.trySend(&ring, t0.value))
    expect(ch.trySend(&ring, 88))

    var drained = Span<u64>(stack: 8)
    let dn: usize = ch.cancelAndDrain(ring, &drained)
    expect(dn == 2 && drained[0] == 77 && drained[1] == 88 && ch.count() == 0)
}
