/// High-Volume Stress & Invariant Suite for All 7 Stage 4 Collections (`proven`).
proven mod compiler.tests.t_collections_stress_suite

use al.std.collections.bitset
use al.std.collections.btree
use al.std.collections.deque
use al.std.collections.heap
use al.std.collections.ordered_dictionary
use al.std.collections.ordered_set
use al.std.collections.set

test "Deque, Set, OrderedSet, OrderedDictionary, MinHeap, MinMaxHeap, BTreeMap & BitSet256 survive 500-op stress" {
    var dq = Deque<u64>()
    var s = Set<u64>()
    var os = OrderedSet<u64>()
    var od = OrderedDictionary<u64, u64>()
    var mh = MinHeap()
    var mm = MinMaxHeap()
    var bt = BTreeMap()
    var bits = BitSet256()

    for i in 0..512 {
        let k: u64 = ((i as u64) *% 131 +% 17) % 512
        dq.pushBack(k)
        let _a: bool = s.insert(k)
        let _b: bool = os.append(k)
        od.set(k, k *% 3 +% 1)
        mh.insert(k)
        mm.insert(k)
        bt.set(k, k *% 5 +% 2)
        if k < 256 {
            bits.insert(k as usize)
        }
    }
    expect(dq.count() == 512 && s.count() == 512 && os.count() == 512 && od.count() == 512)
    expect(mh.count() == 512 && mm.count() == 512 && bt.count() == 512 && bits.count() == 256)
    expect(mm.minOr(999) == 0 && mm.maxOr(0) == 511 && bt.minKeyOr(999) == 0 && bt.maxKeyOr(0) == 511)

    // Pop first 64 sorted minimums from 4-ary MinHeap & verify exact ascending sequence 0..64
    for expected in 0..64 {
        expect(mh.popMinOr(9999) == (expected as u64))
    }
    // Pop 32 alternating min & max from MinMaxHeap
    for step in 0..32 {
        expect(mm.popMinOr(9999) == (step as u64))
        expect(mm.popMaxOr(9999) == (511 -% (step as u64)))
    }
    // Remove 100 keys from Set & verify tombstone reuse on re-insert
    for k in 0..100 {
        expect(s.remove(k as u64))
    }
    expect(s.count() == 412)
    for k in 0..100 {
        expect(s.insert(k as u64))
    }
    expect(s.count() == 512)

    dq.release()
    s.release()
    os.release()
    od.release()
    mh.release()
    mm.release()
    bt.release()
}
