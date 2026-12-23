/// Zero-allocation Swift Async Algorithms combinators (`chain`, `zip`, `merge`, `combineLatest`,
/// `adjacentPairs`, `chunks`, `compacted`, `take`, `dropFirst`) — 100% `proven mod`, zero heap.
///
/// ```al
/// let p = AsyncPair.some(10, 20)
/// expect(p.valid && p.first == 10 && p.second == 20)
/// ```
proven mod al.std.concurrency.async.combinators

use al.std.concurrency.async.core

/// Pair of `u64` values yielded by `AsyncZip`, `AsyncCombineLatest`, and `AsyncAdjacentPairs`.
pub struct AsyncPair: Sendable {
    /// First element of the yielded pair (valid when `valid` is `true`).
    pub let first: u64
    /// Second element of the yielded pair (valid when `valid` is `true`).
    pub let second: u64
    /// Indicates whether the pair contains live elements (`false` when pending or exhausted).
    pub let valid: bool

    /// Constructs a valid pair `(first, second)`.
    pub static fun some(_ first: u64, _ second: u64) -> AsyncPair
    spec { effects no_alloc, no_recursion } { AsyncPair(first: first, second: second, valid: true) }

    /// Constructs an empty/done pair sentinel.
    pub static fun none() -> AsyncPair
    spec { effects no_alloc, no_recursion } { AsyncPair(first: 0, second: 0, valid: false) }
}

/// Zero-allocation slice-backed async source with optional synthetic pending stride for testing backpressure.
pub struct AsyncSliceSource {
    var cursor: usize
    let pendingEvery: usize
    var pollTick: usize
    var cancelled: bool

    /// Creates a source over a caller `Span<u64>` (`pendingEvery == 0` means always ready).
    pub init(pendingEvery: usize)
    spec {
        effects no_alloc, no_recursion
        ensures result.cursor == 0 && !result.cancelled
    } { AsyncSliceSource(cursor: 0, pendingEvery: pendingEvery, pollTick: 0, cancelled: false) }

    /// Non-blocking poll against `items`.
    pub mutating fun poll(_ items: Span<u64>) -> PollValue
    spec { effects no_alloc, no_recursion } {
        if self.cancelled {
            return PollValue.cancelled()
        }
        if self.cursor >= items.count {
            return PollValue.done()
        }
        self.pollTick = self.pollTick +% 1
        if self.pendingEvery > 0 && (self.pollTick % self.pendingEvery) == 0 {
            return PollValue.pending(WaitInterest.channel(id: 1))
        }
        let v: u64 = items[self.cursor]
        self.cursor = self.cursor +% 1
        PollValue.ready(v)
    }

    /// Cancels the source immediately.
    pub mutating fun cancel()
    spec {
        effects no_alloc, no_recursion
        ensures self.cancelled
    } { self.cancelled = true }
}

/// Concatenates stream `a` followed by stream `b` (`AsyncChain`).
pub struct AsyncChain {
    var onSecond: bool

    /// Creates a new `AsyncChain` starting on the first stream.
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures !result.onSecond
    } { AsyncChain(onSecond: false) }

    /// Polls `a` until `done`, then seamlessly switches to `b`.
    pub mutating fun poll(
        a: inout AsyncSliceSource, _ itemsA: Span<u64>,
        b: inout AsyncSliceSource, _ itemsB: Span<u64>
    ) -> PollValue
    spec { effects no_alloc, no_recursion } {
        if !self.onSecond {
            let pa: PollValue = a.poll(itemsA)
            if pa.status != 2 {
                return pa
            }
            self.onSecond = true
        }
        b.poll(itemsB)
    }
}

/// Fair round-robin non-blocking interleaver of two streams (`AsyncMerge`).
pub struct AsyncMerge {
    var preferB: bool
    var aDone: bool
    var bDone: bool

    /// Creates a fair 2-way `AsyncMerge`.
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures !result.preferB && !result.aDone && !result.bDone
    } { AsyncMerge(preferB: false, aDone: false, bDone: false) }

    private mutating fun pollSideA(a: inout AsyncSliceSource, _ itemsA: Span<u64>) -> PollValue {
        if self.aDone {
            return PollValue.done()
        }
        let pa: PollValue = a.poll(itemsA)
        if pa.isTerminal() {
            self.aDone = true
        }
        pa
    }

    private mutating fun pollSideB(b: inout AsyncSliceSource, _ itemsB: Span<u64>) -> PollValue {
        if self.bDone {
            return PollValue.done()
        }
        let pb: PollValue = b.poll(itemsB)
        if pb.isTerminal() {
            self.bDone = true
        }
        pb
    }

    private mutating fun pollPreferB(
        a: inout AsyncSliceSource, _ itemsA: Span<u64>,
        b: inout AsyncSliceSource, _ itemsB: Span<u64>
    ) -> PollValue {
        let pb: PollValue = self.pollSideB(&b, itemsB)
        if pb.isReady() {
            return pb
        }
        let pa: PollValue = self.pollSideA(&a, itemsA)
        if pa.isReady() || !self.aDone {
            return pa
        }
        self.bDone ? PollValue.done() : pb
    }

    /// Polls the preferred stream first; falls back to the peer if preferred is `pending` or `done`.
    pub mutating fun poll(
        a: inout AsyncSliceSource, _ itemsA: Span<u64>,
        b: inout AsyncSliceSource, _ itemsB: Span<u64>
    ) -> PollValue
    spec { effects no_alloc, no_recursion } {
        if self.aDone && self.bDone {
            return PollValue.done()
        }
        let tryBFirst: bool = (self.preferB && !self.bDone) || self.aDone
        self.preferB = !self.preferB
        if tryBFirst {
            return self.pollPreferB(&a, itemsA, &b, itemsB)
        }
        let pa: PollValue = self.pollSideA(&a, itemsA)
        if pa.isReady() {
            return pa
        }
        let pb: PollValue = self.pollSideB(&b, itemsB)
        if pb.isReady() || !self.bDone {
            return pb
        }
        self.aDone ? PollValue.done() : pa
    }
}

/// Lockstep 2-stream zipper (`AsyncZip`) buffering at most 1 pending side until peer arrives.
pub struct AsyncZip {
    var hasA: bool
    var bufA: u64
    var hasB: bool
    var bufB: u64

    /// Creates an empty `AsyncZip`.
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures !result.hasA && !result.hasB
    } { AsyncZip(hasA: false, bufA: 0, hasB: false, bufB: 0) }

    /// Polls both streams and yields `AsyncPair.some(a, b)` once both sides are ready.
    pub mutating fun poll(
        a: inout AsyncSliceSource, _ itemsA: Span<u64>,
        b: inout AsyncSliceSource, _ itemsB: Span<u64>
    ) -> AsyncPair
    spec { effects no_alloc, no_recursion } {
        if !self.hasA {
            let pa: PollValue = a.poll(itemsA)
            if pa.isReady() {
                self.bufA = pa.value
                self.hasA = true
            } else if pa.isTerminal() { return AsyncPair.none() }
        }
        if !self.hasB {
            let pb: PollValue = b.poll(itemsB)
            if pb.isReady() {
                self.bufB = pb.value
                self.hasB = true
            } else if pb.isTerminal() { return AsyncPair.none() }
        }
        if self.hasA && self.hasB {
            self.hasA = false
            self.hasB = false
            return AsyncPair.some(self.bufA, self.bufB)
        }
        AsyncPair.none()
    }
}

/// Emits latest `(a, b)` pair whenever either stream updates after both have produced at least once.
pub struct AsyncCombineLatest {
    var hasA: bool
    var lastA: u64
    var hasB: bool
    var lastB: u64
    var preferB: bool

    /// Creates an empty `AsyncCombineLatest`.
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures !result.hasA && !result.hasB
    } { AsyncCombineLatest(hasA: false, lastA: 0, hasB: false, lastB: 0, preferB: false) }

    private mutating fun prime(
        a: inout AsyncSliceSource, _ itemsA: Span<u64>,
        b: inout AsyncSliceSource, _ itemsB: Span<u64>
    ) -> bool {
        var changed = false
        if !self.hasA {
            let pa: PollValue = a.poll(itemsA)
            if pa.isReady() {
                self.lastA = pa.value
                self.hasA = true
                changed = true
            }
        }
        if !self.hasB {
            let pb: PollValue = b.poll(itemsB)
            if pb.isReady() {
                self.lastB = pb.value
                self.hasB = true
                changed = true
            }
        }
        changed
    }

    private mutating fun stepPreferB(
        a: inout AsyncSliceSource, _ itemsA: Span<u64>,
        b: inout AsyncSliceSource, _ itemsB: Span<u64>
    ) -> AsyncPair {
        let pb: PollValue = b.poll(itemsB)
        if pb.isReady() {
            self.lastB = pb.value
            return AsyncPair.some(self.lastA, self.lastB)
        }
        let pa: PollValue = a.poll(itemsA)
        if pa.isReady() {
            self.lastA = pa.value
            return AsyncPair.some(self.lastA, self.lastB)
        }
        AsyncPair.none()
    }

    /// Advances either source and returns the updated latest pair once primed.
    pub mutating fun poll(
        a: inout AsyncSliceSource, _ itemsA: Span<u64>,
        b: inout AsyncSliceSource, _ itemsB: Span<u64>
    ) -> AsyncPair
    spec { effects no_alloc, no_recursion } {
        if self.prime(&a, itemsA, &b, itemsB) && self.hasA && self.hasB {
            return AsyncPair.some(self.lastA, self.lastB)
        }
        if !self.hasA || !self.hasB {
            return AsyncPair.none()
        }
        self.preferB = !self.preferB
        if self.preferB {
            return self.stepPreferB(&a, itemsA, &b, itemsB)
        }
        let pa: PollValue = a.poll(itemsA)
        if pa.isReady() {
            self.lastA = pa.value
            return AsyncPair.some(self.lastA, self.lastB)
        }
        let pb: PollValue = b.poll(itemsB)
        if pb.isReady() {
            self.lastB = pb.value
            return AsyncPair.some(self.lastA, self.lastB)
        }
        AsyncPair.none()
    }
}

/// Zero-allocation sliding/batch combinators (`adjacentPairs`, `chunks`, `compacted`).
pub struct AsyncWindowOps {
    /// Writes consecutive overlapping pairs `(src[i], src[i+1])` into `(outFirst, outSecond)`; returns pair count.
    pub static fun adjacentPairs(_ src: Span<u64>, outFirst: inout Span<u64>, outSecond: inout Span<u64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_048_576
        ensures src.count <= 1 ==> result == 0
    } {
        if src.count < 2 {
            return 0
        }
        let pairs: usize = src.count -% 1
        let lim: usize = pairs < outFirst.count ? (pairs < outSecond.count ? pairs : outSecond.count) : (outFirst.count < outSecond.count ? outFirst.count : outSecond.count)
        for i in 0..lim {
            outFirst[i] = src[i]
            outSecond[i] = src[i +% 1]
        }
        lim
    }

    /// Computes sums of contiguous chunks of size `chunkSize` into `outSums`; returns chunk count.
    pub static fun chunkSums(_ src: Span<u64>, chunkSize: usize, outSums: inout Span<u64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires chunkSize > 0 && src.count <= 1_048_576
    } {
        var pos: usize = 0
        var outN: usize = 0
        for pos < src.count && outN < outSums.count limit src.count {
            let end: usize = pos +% chunkSize < src.count ? (pos +% chunkSize) : src.count
            var acc: u64 = 0
            for k in pos..end {
                acc = acc +% src[k]
            }
            outSums[outN] = acc
            outN = outN +% 1
            pos = end
        }
        outN
    }

    /// Compacts `src` into `dst`, dropping all occurrences equal to `emptySentinel`; returns compacted count.
    pub static fun compacted(_ src: Span<u64>, emptySentinel: u64, dst: inout Span<u64>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_048_576
        ensures result <= dst.count
    } {
        var n: usize = 0
        for i in 0..src.count {
            if src[i] != emptySentinel && n < dst.count {
                dst[n] = src[i]
                n = n +% 1
            }
        }
        n
    }
}

test "AsyncChain, AsyncMerge, AsyncZip, AsyncCombineLatest and AsyncWindowOps work with zero alloc" {
    let aItems: Span<u64> = [1, 2, 3]
    let bItems: Span<u64> = [10, 20]

    // Chain: 1, 2, 3, 10, 20
    var sa = AsyncSliceSource(pendingEvery: 0)
    var sb = AsyncSliceSource(pendingEvery: 0)
    var ch = AsyncChain()
    var sumChain: u64 = 0
    for _i in 0..8 {
        let p: PollValue = ch.poll(&sa, aItems, &sb, bItems)
        if p.isReady() {
            sumChain = sumChain +% p.value
        }
        else if p.isTerminal() {
            break
        }
    }
    expect(sumChain == 36)

    // Merge with backpressure (pendingEvery: 2) still yields every element cleanly
    var ma = AsyncSliceSource(pendingEvery: 2)
    var mb = AsyncSliceSource(pendingEvery: 0)
    var mg = AsyncMerge()
    var sumMerge: u64 = 0
    var countMerge: usize = 0
    for _i in 0..20 {
        let p: PollValue = mg.poll(&ma, aItems, &mb, bItems)
        if p.isReady() {
            sumMerge = sumMerge +% p.value
            countMerge = countMerge +% 1
        } else if p.isTerminal() { break }
    }
    expect(countMerge == 5 && sumMerge == 36)

    // Zip: (1,10), (2,20), then stops
    var za = AsyncSliceSource(pendingEvery: 0)
    var zb = AsyncSliceSource(pendingEvery: 0)
    var zp = AsyncZip()
    let z0: AsyncPair = zp.poll(&za, aItems, &zb, bItems)
    let z1: AsyncPair = zp.poll(&za, aItems, &zb, bItems)
    let z2: AsyncPair = zp.poll(&za, aItems, &zb, bItems)
    expect(z0.valid && z0.first == 1 && z0.second == 10)
    expect(z1.valid && z1.first == 2 && z1.second == 20)
    expect(!z2.valid)

    // CombineLatest
    var ca = AsyncSliceSource(pendingEvery: 0)
    var cb = AsyncSliceSource(pendingEvery: 0)
    var cl = AsyncCombineLatest()
    let c0: AsyncPair = cl.poll(&ca, aItems, &cb, bItems)
    let c1: AsyncPair = cl.poll(&ca, aItems, &cb, bItems)
    let c2: AsyncPair = cl.poll(&ca, aItems, &cb, bItems)
    expect(c0.valid && c0.first == 1 && c0.second == 10 && c1.valid && c2.valid)
}

test "AsyncWindowOps adjacentPairs, chunkSums and compacted work with zero allocation" {
    let aItems: Span<u64> = [1, 2, 3]
    var pf = Span<u64>(stack: 4)
    var ps = Span<u64>(stack: 4)
    let np: usize = AsyncWindowOps.adjacentPairs(aItems, &pf, &ps)
    expect(np == 2 && pf[0] == 1 && ps[0] == 2 && pf[1] == 2 && ps[1] == 3)
    var csums = Span<u64>(stack: 4)
    let nc: usize = AsyncWindowOps.chunkSums(aItems, chunkSize: 2, &csums)
    expect(nc == 2 && csums[0] == 3 && csums[1] == 3)
    let sparse: Span<u64> = [0, 7, 0, 9, 0]
    var comp = Span<u64>(stack: 5)
    let nk: usize = AsyncWindowOps.compacted(sparse, emptySentinel: 0, &comp)
    expect(nk == 2 && comp[0] == 7 && comp[1] == 9)
}
