/// Cache-friendly 4-ary `MinHeap` and double-ended `MinMaxHeap` (Atkinson–Sack–Santoro / Swift Collections).
///
/// - `HeapMath`: formally verified 4-ary & binary min-max index arithmetic (`no_alloc`, `no_recursion`).
/// - `MinHeap`: 4-ary heap (`parent = (i - 1) >> 2`, `firstChild = (i << 2) + 1`) cutting L1/L2 cache misses ~2×.
/// - `MinMaxHeap`: single flat array supporting `O(1)` `min()` AND `O(1)` `max()`, plus `O(log n)` `popMin()`/`popMax()`.
///
/// ```al
/// var h = MinHeap()
/// h.insert(30)
/// h.insert(10)
/// h.insert(20)
/// expect(h.popMinOr(0) == 10 && h.peekOr(0) == 20)
/// h.release()
/// ```
proven mod al.std.collections.heap

use al.std.collections.array
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Verified index-arithmetic kernel for 4-ary heaps and alternating-level min-max heaps.
pub struct HeapMath {
    /// Returns the parent index of `i` (`i > 0`) in a 4-ary heap.
    pub static fun parent4(_ i: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i > 0
        ensures result < i
    } { (i -% 1) >> 2 }

    /// Returns the first child index of `i` in a 4-ary heap (`4 * i + 1`).
    pub static fun firstChild4(_ i: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires i <= 0x1FFF_FFFF_FFFF_FFFF
        ensures result == (i << 2) +% 1
    } { (i << 2) +% 1 }

    /// Returns `true` iff 0-based index `i` lies on a min-level (even depth) of a binary min-max heap.
    pub static fun isMinLevel(_ i: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let lz: u64 = Bits.leadingZeros64((i +% 1) as u64)
        let depth: u64 = 63 -% lz
        (depth & 1) == 0
    }
}

/// Linear 4-ary cache-friendly minimum priority queue (`MinHeap` over `u64`).
pub linear struct MinHeap: Releasable {
    var data: Array<u64>

    /// Creates an empty 4-ary `MinHeap` with zero heap allocation.
    pub init() { MinHeap(data: Array<u64>()) }

    /// Number of elements in the heap.
    pub var count: usize { self.data.count }

    /// `true` when the heap is empty.
    pub var isEmpty: bool { self.data.isEmpty }

    /// Peeks the minimum element in `O(1)`, or returns `fallback` if empty.
    pub fun peekOr(_ fallback: u64) -> u64 {
        self.data.isEmpty ? fallback : self.data.get(0)
    }

    /// Inserts `value` into the 4-ary heap in `O(log_4 n)`.
    pub mutating fun insert(_ value: u64) {
        var idx: usize = self.data.count
        self.data.append(value)
        while idx > 0 limit 64 {
            let p: usize = HeapMath.parent4(idx)
            let pv: u64 = self.data.get(p)
            if value >= pv {
                break
            }
            self.data.set(idx, pv)
            idx = p
        }
        self.data.set(idx, value)
    }

    private mutating fun siftDown4(start: usize, value: u64) {
        let n: usize = self.data.count
        var idx: usize = start
        while idx < n limit 64 {
            let fc: usize = HeapMath.firstChild4(idx)
            if fc >= n {
                break
            }
            var best: usize = fc
            var bestVal: u64 = self.data.get(fc)
            let lim: usize = fc +% 4 < n ? (fc +% 4) : n
            for c in (fc +% 1)..lim {
                let cv: u64 = self.data.get(c)
                if cv < bestVal {
                    best = c
                    bestVal = cv
                }
            }
            if value <= bestVal {
                break
            }
            self.data.set(idx, bestVal)
            idx = best
        }
        self.data.set(idx, value)
    }

    /// Removes and returns the minimum element in `O(log_4 n)`, or `fallback` if empty.
    pub mutating fun popMinOr(_ fallback: u64) -> u64 {
        let n: usize = self.data.count
        if n == 0 {
            return fallback
        }
        let top: u64 = self.data.get(0)
        let last: u64 = self.data.popOr(top)
        if !self.data.isEmpty {
            self.siftDown4(start: 0, value: last)
        }
        top
    }

    /// Consumes this `MinHeap` and frees its backing array (`Releasable`).
    pub consuming fun release() { self.data.release() }

    /// Allocated slot capacity of the backing array.
    pub var capacity: usize { self.data.capacity }

    /// Peeks the minimum element in `O(1)`, returning `nil` if empty.
    pub fun peek() -> u64? {
        self.data.isEmpty ? nil : self.data.get(0)
    }

    /// Streams `"MinHeap(count=<n>, capacity=<c>)"` into any `inout some TextOutputStream` (`0` heap allocs on `TextSpanSink`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"MinHeap(count=")
            && TextStreamFmt.writeU64(to: &stream, self.data.count as u64)
            && TextStreamFmt.writeText(to: &stream, b", capacity=")
            && TextStreamFmt.writeU64(to: &stream, self.data.capacity as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"MinHeap(count=<n>, capacity=<c>)"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 40)
        _ = self.writeSummary(to: &s)
        s
    }
}

/// Double-ended `MinMaxHeap` (`O(1)` `min` & `max`, `O(log n)` `insert`, `popMin`, `popMax`).
pub linear struct MinMaxHeap: Releasable {
    var data: Array<u64>

    /// Creates an empty double-ended `MinMaxHeap`.
    pub init() { MinMaxHeap(data: Array<u64>()) }

    /// Number of elements in the heap.
    pub var count: usize { self.data.count }

    /// `true` when the heap is empty.
    pub var isEmpty: bool { self.data.isEmpty }

    /// Peeks the minimum element in `O(1)`.
    pub fun minOr(_ fallback: u64) -> u64 {
        self.data.isEmpty ? fallback : self.data.get(0)
    }

    private fun maxIndex() -> usize {
        let n: usize = self.data.count
        if n <= 1 {
            return 0
        }
        if n == 2 {
            return 1
        }
        self.data.get(1) >= self.data.get(2) ? 1 : 2
    }

    /// Peeks the maximum element in `O(1)`.
    pub fun maxOr(_ fallback: u64) -> u64 {
        self.data.isEmpty ? fallback : self.data.get(self.maxIndex())
    }

    private mutating fun swapAt(_ a: usize, _ b: usize) {
        let tmp: u64 = self.data.get(a)
        let vb: u64 = self.data.get(b)
        self.data.set(a, vb)
        self.data.set(b, tmp)
    }

    private mutating fun bubbleUpGrand(_ start: usize, wantMin: bool) {
        var i: usize = start
        while i >= 3 limit 64 {
            let gp: usize = (((i -% 1) >> 1) -% 1) >> 1
            let shouldSwap: bool = wantMin ? (self.data.get(i) < self.data.get(gp)) : (self.data.get(i) > self.data.get(gp))
            if !shouldSwap {
                break
            }
            self.swapAt(i, gp)
            i = gp
        }
    }

    /// Inserts `value` in `O(log n)` preserving both min-level and max-level invariants.
    pub mutating fun insert(_ value: u64) {
        let i: usize = self.data.count
        self.data.append(value)
        if i == 0 {
            return
        }
        let p: usize = (i -% 1) >> 1
        let onMin: bool = HeapMath.isMinLevel(i)
        if onMin {
            if self.data.get(i) > self.data.get(p) {
                self.swapAt(i, p)
                self.bubbleUpGrand(p, wantMin: false)
            } else {
                self.bubbleUpGrand(i, wantMin: true)
            }
        } else {
            if self.data.get(i) < self.data.get(p) {
                self.swapAt(i, p)
                self.bubbleUpGrand(p, wantMin: true)
            } else {
                self.bubbleUpGrand(i, wantMin: false)
            }
        }
    }

    private fun bestDescendant(_ i: usize, wantMin: bool) -> usize {
        let n: usize = self.data.count
        let c1: usize = i *% 2 +% 1
        if c1 >= n {
            return i
        }
        var best: usize = c1
        let c2: usize = c1 +% 1
        if c2 < n && (wantMin ? (self.data.get(c2) < self.data.get(best)) : (self.data.get(c2) > self.data.get(best))) {
            best = c2
        }
        let gStart: usize = c1 *% 2 +% 1
        let gEnd: usize = gStart +% 4 < n ? (gStart +% 4) : n
        for g in gStart..gEnd {
            if wantMin ? (self.data.get(g) < self.data.get(best)) : (self.data.get(g) > self.data.get(best)) {
                best = g
            }
        }
        best
    }

    private mutating fun trickleDown(_ start: usize, wantMin: bool) {
        let n: usize = self.data.count
        var i: usize = start
        while i < n limit 64 {
            let m: usize = self.bestDescendant(i, wantMin: wantMin)
            if m == i {
                break
            }
            let isGrand: bool = m > i *% 2 +% 2
            let better: bool = wantMin ? (self.data.get(m) < self.data.get(i)) : (self.data.get(m) > self.data.get(i))
            if !better {
                break
            }
            self.swapAt(i, m)
            if !isGrand {
                break
            }
            let pm: usize = (m -% 1) >> 1
            let fixParent: bool = wantMin ? (self.data.get(m) > self.data.get(pm)) : (self.data.get(m) < self.data.get(pm))
            if fixParent {
                self.swapAt(m, pm)
            }
            i = m
        }
    }

    /// Removes and returns the minimum element in `O(log n)`.
    pub mutating fun popMinOr(_ fallback: u64) -> u64 {
        if self.data.isEmpty {
            return fallback
        }
        let top: u64 = self.data.get(0)
        let last: u64 = self.data.popOr(top)
        if !self.data.isEmpty {
            self.data.set(0, last)
            self.trickleDown(0, wantMin: true)
        }
        top
    }

    /// Removes and returns the maximum element in `O(log n)`.
    pub mutating fun popMaxOr(_ fallback: u64) -> u64 {
        let n: usize = self.data.count
        if n == 0 {
            return fallback
        }
        let mi: usize = self.maxIndex()
        let top: u64 = self.data.get(mi)
        let last: u64 = self.data.popOr(top)
        if mi < self.data.count {
            self.data.set(mi, last)
            self.trickleDown(mi, wantMin: false)
        }
        top
    }

    /// Consumes this `MinMaxHeap` and frees its backing array (`Releasable`).
    pub consuming fun release() { self.data.release() }

    /// Allocated slot capacity of the backing array.
    pub var capacity: usize { self.data.capacity }

    /// Peeks the minimum element in `O(1)`, returning `nil` if empty.
    pub fun min() -> u64? {
        self.data.isEmpty ? nil : self.data.get(0)
    }

    /// Peeks the maximum element in `O(1)`, returning `nil` if empty.
    pub fun max() -> u64? {
        self.data.isEmpty ? nil : self.data.get(self.maxIndex())
    }

    /// Streams `"MinMaxHeap(count=<n>, capacity=<c>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"MinMaxHeap(count=")
            && TextStreamFmt.writeU64(to: &stream, self.data.count as u64)
            && TextStreamFmt.writeText(to: &stream, b", capacity=")
            && TextStreamFmt.writeU64(to: &stream, self.data.capacity as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"MinMaxHeap(count=<n>, capacity=<c>)"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 44)
        _ = self.writeSummary(to: &s)
        s
    }
}

test "4-ary MinHeap and double-ended MinMaxHeap maintain exact ordering across inserts & pops" {
    var mh = MinHeap()
    let vals: Span<u64> = [42, 7, 99, 1, 18, 3, 77, 12, 5, 64]
    for i in 0..vals.count {
        mh.insert(vals[i])
    }
    expect(mh.count == 10 && mh.peekOr(0) == 1)
    expect(mh.popMinOr(0) == 1 && mh.popMinOr(0) == 3 && mh.popMinOr(0) == 5 && mh.popMinOr(0) == 7)
    mh.release()

    var mm = MinMaxHeap()
    for i in 0..vals.count {
        mm.insert(vals[i])
    }
    expect(mm.count == 10 && mm.minOr(0) == 1 && mm.maxOr(0) == 99)
    expect(mm.popMaxOr(0) == 99 && mm.maxOr(0) == 77)
    expect(mm.popMinOr(0) == 1 && mm.minOr(0) == 3)
    expect(mm.popMaxOr(0) == 77 && mm.popMinOr(0) == 3)
    expect(mm.count == 6 && mm.minOr(0) == 5 && mm.maxOr(0) == 64)
    mm.release()
}
