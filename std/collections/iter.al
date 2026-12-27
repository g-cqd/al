/// Zero-Allocation Monomorphized Pull + Fused-`fold` Iterator Adapters (`BSOTA-21`, `t825`).
///
/// Every adapter (`SpanIter<T>`, `RangeIter`, `FilterIter<T>`, `MapIter<T>`, `FilterMapIter<T>`,
/// `EnumerateIter<T>`, `ZipIter<T>`) is a stack-only value `struct` conforming to `IteratorProtocol`,
/// verified `effects no_alloc, no_recursion`, with `@inline(always)` internal-iteration `fold` fusion
/// so `.filter().map().take().skip().fold()` lowers into one flat register loop with **0 heap allocations**.
///
/// ```al
/// let xs: Span<u64> = [1, 2, 3, 4, 5, 6, 7, 8]
/// let sum: u64 = SpanIter<u64>.from(xs).filter(IterPred.isEvenU64).map(IterFn.doubleU64).take(3).fold(init: 0, IterFn.addU64)
/// expect(sum == 24)
/// ```
proven mod al.std.collections.iter

use al.std.collections.output_span
use al.std.collections.sequence

/// Indexed element yielded by `EnumerateIter<T>`.
pub struct EnumItem<T> {
    pub let index: usize
    pub let value: T
}

/// Element pair yielded by `ZipIter<T>`.
pub struct ZipPair<T> {
    pub let first: T
    pub let second: T
}

/// Built-in zero-alloc scalar predicates (`effects no_alloc, no_recursion`).
pub struct IterPred {
    /// Returns `true` iff `x` is even (`(x & 1) == 0`).
    @inline(always) pub static fun isEvenU64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { (x & 1) == 0 }
    /// Returns `true` iff `x` is odd (`(x & 1) == 1`).
    @inline(always) pub static fun isOddU64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { (x & 1) == 1 }
    /// Returns `true` iff `x != 0`.
    @inline(always) pub static fun nonZeroU64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x != 0 }
}

/// Built-in zero-alloc scalar transforms and reducers (`effects no_alloc, no_recursion`).
pub struct IterFn {
    /// Wrapping `u64` addition (`a +% b`).
    @inline(always) pub static fun addU64(_ a: u64, _ b: u64) -> u64 spec { effects no_alloc, no_recursion } { a +% b }
    /// Wrapping `u64` doubling (`x *% 2`).
    @inline(always) pub static fun doubleU64(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x *% 2 }
    /// Wrapping `u64` squaring (`x *% x`).
    @inline(always) pub static fun squareU64(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x *% x }
}

/// Zero-allocation pull/push cursor over a borrowed `Span<T>`.
pub struct SpanIter<T>: IteratorProtocol {
    type Element = T
    pub var dataPtr: u64
    pub var pos: usize
    pub var end: usize

    /// Creates a zero-copy `SpanIter<T>` viewing `span[0..<span.count]`.
    @inline(always) pub static fun from(_ span: Span<T>) -> SpanIter<T> spec { effects no_alloc, no_recursion } {
        SpanIter<T>(dataPtr: unsafe { UnsafeRawBuffer.pointerToU64(span.ptr) }, pos: 0, end: span.count)
    }
    /// Remaining element count in `O(1)`.
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.end >= self.pos ? (self.end -% self.pos) : 0 }
    /// Yields the next element or `nil` when exhausted.
    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } {
        if self.pos >= self.end || self.dataPtr == 0 { return nil }
        let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) }
        self.pos = self.pos +% 1
        v
    }
    /// Skips the first `n` elements in `O(1)`.
    @inline(always) pub fun skip(_ n: usize) -> SpanIter<T> spec { effects no_alloc, no_recursion } {
        let rem: usize = self.count()
        SpanIter<T>(dataPtr: self.dataPtr, pos: self.pos +% (n < rem ? n : rem), end: self.end)
    }
    /// Truncates the cursor to at most `n` elements in `O(1)`.
    @inline(always) pub fun take(_ n: usize) -> SpanIter<T> spec { effects no_alloc, no_recursion } {
        let rem: usize = self.count()
        SpanIter<T>(dataPtr: self.dataPtr, pos: self.pos, end: self.pos +% (n < rem ? n : rem))
    }
    /// Attaches a zero-alloc filter predicate adapter.
    @inline(always) pub fun filter(_ pred: (T) -> bool) -> FilterIter<T> spec { effects no_alloc, no_recursion } {
        FilterIter<T>(inner: self, pred: pred, maxEmit: self.count(), skipEmit: 0)
    }
    /// Attaches a zero-alloc map transform adapter.
    @inline(always) pub fun map(_ transform: (T) -> T) -> MapIter<T> spec { effects no_alloc, no_recursion } { MapIter<T>(inner: self, transform: transform) }
    /// Zero-allocation pull/push cursor over a borrowed `Span<T>`.
    /// Also supports `.enumerated()` and `.sort(&span, by: <)`.
    /// Attaches an `(index, value)` enumeration adapter (`xs.iter().enumerated()`).
    @inline(always) pub fun enumerated() -> EnumerateIter<T> spec { effects no_alloc, no_recursion } { EnumerateIter<T>(inner: self, nextIndex: 0) }
    /// Pairs elements lock-step with `other` until either cursor ends.
    @inline(always) pub fun zip(_ other: SpanIter<T>) -> ZipIter<T> spec { effects no_alloc, no_recursion } { ZipIter<T>(left: self, right: other) }
    /// Sorts elements of a contiguous `Span<T>` in place using comparator `by:` (`SpanIter<i64>.sort(&xs, by: <)`).
    @inline(always) pub static fun sort(_ span: inout Span<T>, by areInIncreasingOrder: (T, T) -> bool) spec { effects no_recursion } {
        if span.count <= 1 { return }
        let ptr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(span.ptr) }
        if ptr == 0 { return }
        for i in 1..span.count {
            let key: T = unsafe { UnsafeRawBuffer.load<T>(ptr, at: i as u64) }
            var j: usize = i
            while j > 0 limit 1_048_576 {
                let prev: T = unsafe { UnsafeRawBuffer.load<T>(ptr, at: (j -% 1) as u64) }
                if !areInIncreasingOrder(key, prev) { break }
                unsafe { UnsafeRawBuffer.store<T>(ptr, at: j as u64, prev) }
                j -%= 1
            }
            unsafe { UnsafeRawBuffer.store<T>(ptr, at: j as u64, key) }
        }
    }
    /// Fused internal-iteration fold over remaining elements.
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } {
        var acc: T = init
        if self.dataPtr == 0 { return acc }
        for i in self.pos..self.end { acc = step(acc, unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) }
        acc
    }
    /// Reduces remaining elements using the first element as initial accumulator (`nil` if empty).
    @inline(always) pub fun reduce(_ step: (T, T) -> T) -> T? spec { effects no_recursion } {
        if self.pos >= self.end || self.dataPtr == 0 { return nil }
        var acc: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) }
        for i in (self.pos +% 1)..self.end { acc = step(acc, unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) }
        acc
    }
    /// Invokes `body` on every remaining element in order.
    @inline(always) pub fun forEach(_ body: (T) -> void) spec { effects no_recursion } {
        if self.dataPtr == 0 { return }
        for i in self.pos..self.end { body(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) }
    }
    /// Returns `true` iff any remaining element satisfies `pred` (short-circuiting).
    @inline(always) pub fun any(_ pred: (T) -> bool) -> bool spec { effects no_recursion } {
        if self.dataPtr == 0 { return false }
        for i in self.pos..self.end { if pred(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) { return true } }
        false
    }
    /// Returns `true` iff every remaining element satisfies `pred` (short-circuiting).
    @inline(always) pub fun all(_ pred: (T) -> bool) -> bool spec { effects no_recursion } {
        if self.dataPtr == 0 { return true }
        for i in self.pos..self.end { if !pred(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) { return false } }
        true
    }
    /// Returns the first remaining element satisfying `pred`, or `nil`.
    @inline(always) pub fun find(_ pred: (T) -> bool) -> T? spec { effects no_recursion } {
        if self.dataPtr == 0 { return nil }
        for i in self.pos..self.end {
            let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }
            if pred(v) { return v }
        }
        nil
    }
    /// Appends remaining elements into `out` until exhausted or full, returning elements written.
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 { return 0 }
        var written: usize = 0
        for i in self.pos..self.end { if !out.append(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) { break }
            written +%= 1 }
        written
    }
}

/// Zero-allocation filtered cursor with fused `skip`, `take`, `map`, `fold`, `count`, and `collectInto`.
pub struct FilterIter<T>: IteratorProtocol {
    type Element = T
    pub var inner: SpanIter<T>
    pub let pred: (T) -> bool
    pub var maxEmit: usize
    pub var skipEmit: usize

    /// Yields the next matching element or `nil`.
    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } {
        if self.maxEmit == 0 { return nil }
        let p: (T) -> bool = self.pred
        let bound: usize = self.inner.count()
        for _s in 0..bound {
            if let v = self.inner.next() {
                if !p(v) { continue }
                if self.skipEmit > 0 { self.skipEmit = self.skipEmit -% 1 }
                else { self.maxEmit = self.maxEmit -% 1
                    return v }
            } else { return nil }
        }
        nil
    }
    /// Skips the first `n` matching elements.
    @inline(always) pub fun skip(_ n: usize) -> FilterIter<T> spec { effects no_alloc, no_recursion } {
        FilterIter<T>(inner: self.inner, pred: self.pred, maxEmit: self.maxEmit, skipEmit: self.skipEmit +% n)
    }
    /// Limits output to at most `n` matching elements.
    @inline(always) pub fun take(_ n: usize) -> FilterIter<T> spec { effects no_alloc, no_recursion } {
        FilterIter<T>(inner: self.inner, pred: self.pred, maxEmit: n < self.maxEmit ? n : self.maxEmit, skipEmit: self.skipEmit)
    }
    /// Chains a zero-alloc map transform after this filter.
    @inline(always) pub fun map(_ transform: (T) -> T) -> FilterMapIter<T> spec { effects no_alloc, no_recursion } { FilterMapIter<T>(inner: self, transform: transform) }
    /// Fused internal-iteration fold over matching elements (1-exit SIMD-vectorizable fast-path when unbounded).
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } {
        var acc: T = init
        if self.inner.dataPtr == 0 { return acc }
        let p: (T) -> bool = self.pred
        if self.skipEmit == 0 && self.maxEmit >= self.inner.count() {
            for i in self.inner.pos..self.inner.end {
                let v: T = unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) }
                if p(v) { acc = step(acc, v) }
            }
            return acc
        }
        var skipped: usize = self.skipEmit
        var left: usize = self.maxEmit
        for i in self.inner.pos..self.inner.end {
            if left == 0 { break }
            let v: T = unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) }
            if !p(v) { continue }
            if skipped > 0 { skipped -%= 1 }
            else { acc = step(acc, v)
                left -%= 1 }
        }
        acc
    }
    /// Counts matching elements in a single fused loop (1-exit SIMD-vectorizable fast-path when unbounded).
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } {
        if self.inner.dataPtr == 0 { return 0 }
        let p: (T) -> bool = self.pred
        if self.skipEmit == 0 && self.maxEmit >= self.inner.count() {
            var n: usize = 0
            for i in self.inner.pos..self.inner.end {
                if p(unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) }) { n +%= 1 }
            }
            return n
        }
        var skipped: usize = self.skipEmit
        var left: usize = self.maxEmit
        var n: usize = 0
        for i in self.inner.pos..self.inner.end {
            if left == 0 { break }
            if !p(unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) }) { continue }
            if skipped > 0 { skipped -%= 1 }
            else { n +%= 1
                left -%= 1 }
        }
        n
    }
    /// Collects matching elements into `out` without allocating.
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } {
        if self.inner.dataPtr == 0 { return 0 }
        let p: (T) -> bool = self.pred
        var skipped: usize = self.skipEmit
        var left: usize = self.maxEmit
        var written: usize = 0
        for i in self.inner.pos..self.inner.end {
            if left == 0 { break }
            let v: T = unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) }
            if !p(v) { continue }
            if skipped > 0 { skipped -%= 1 }
            else { if !out.append(v) { break }
                written +%= 1
                left -%= 1 }
        }
        written
    }
}

/// Zero-allocation mapped cursor over `SpanIter<T>` with fused `take`, `skip`, `fold`, and `collectInto`.
pub struct MapIter<T>: IteratorProtocol {
    type Element = T
    pub var inner: SpanIter<T>
    pub let transform: (T) -> T

    /// Yields the next transformed element or `nil`.
    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } {
        let f: (T) -> T = self.transform
        if let v = self.inner.next() { return f(v) }
        nil
    }
    /// Skips `n` elements in `O(1)`.
    @inline(always) pub fun skip(_ n: usize) -> MapIter<T> spec { effects no_alloc, no_recursion } { MapIter<T>(inner: self.inner.skip(n), transform: self.transform) }
    /// Limits to at most `n` elements in `O(1)`.
    @inline(always) pub fun take(_ n: usize) -> MapIter<T> spec { effects no_alloc, no_recursion } { MapIter<T>(inner: self.inner.take(n), transform: self.transform) }
    /// Fused internal-iteration fold over transformed elements.
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } {
        var acc: T = init
        if self.inner.dataPtr == 0 { return acc }
        let f: (T) -> T = self.transform
        for i in self.inner.pos..self.inner.end { acc = step(acc, f(unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) })) }
        acc
    }
    /// Collects transformed elements into `out` with zero heap allocations.
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } {
        if self.inner.dataPtr == 0 { return 0 }
        let f: (T) -> T = self.transform
        var written: usize = 0
        for i in self.inner.pos..self.inner.end { if !out.append(f(unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) })) { break }
            written +%= 1 }
        written
    }
}

/// Fused `.filter().map()` value adapter with single-loop `fold` and `collectInto`.
pub struct FilterMapIter<T>: IteratorProtocol {
    type Element = T
    pub var inner: FilterIter<T>
    pub let transform: (T) -> T

    /// Yields the next filtered + mapped element or `nil`.
    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } {
        let f: (T) -> T = self.transform
        if let v = self.inner.next() { return f(v) }
        nil
    }
    /// Skips the first `n` emitted elements.
    @inline(always) pub fun skip(_ n: usize) -> FilterMapIter<T> spec { effects no_alloc, no_recursion } { FilterMapIter<T>(inner: self.inner.skip(n), transform: self.transform) }
    /// Limits output to at most `n` emitted elements.
    @inline(always) pub fun take(_ n: usize) -> FilterMapIter<T> spec { effects no_alloc, no_recursion } { FilterMapIter<T>(inner: self.inner.take(n), transform: self.transform) }
    /// Single flat register-loop fused `fold` over filtered + mapped elements (1-exit SIMD-vectorizable fast-path when unbounded).
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } {
        var acc: T = init
        if self.inner.inner.dataPtr == 0 { return acc }
        let p: (T) -> bool = self.inner.pred
        let f: (T) -> T = self.transform
        if self.inner.skipEmit == 0 && self.inner.maxEmit >= self.inner.inner.count() {
            for i in self.inner.inner.pos..self.inner.inner.end {
                let v: T = unsafe { UnsafeRawBuffer.load<T>(self.inner.inner.dataPtr, at: i as u64) }
                if p(v) { acc = step(acc, f(v)) }
            }
            return acc
        }
        var skipped: usize = self.inner.skipEmit
        var left: usize = self.inner.maxEmit
        for i in self.inner.inner.pos..self.inner.inner.end {
            if left == 0 { break }
            let v: T = unsafe { UnsafeRawBuffer.load<T>(self.inner.inner.dataPtr, at: i as u64) }
            if !p(v) { continue }
            if skipped > 0 { skipped -%= 1 }
            else { acc = step(acc, f(v))
                left -%= 1 }
        }
        acc
    }
    /// Collects filtered + mapped elements into `out` in a single fused loop.
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } {
        if self.inner.inner.dataPtr == 0 { return 0 }
        let p: (T) -> bool = self.inner.pred
        let f: (T) -> T = self.transform
        var skipped: usize = self.inner.skipEmit
        var left: usize = self.inner.maxEmit
        var written: usize = 0
        for i in self.inner.inner.pos..self.inner.inner.end {
            if left == 0 { break }
            let v: T = unsafe { UnsafeRawBuffer.load<T>(self.inner.inner.dataPtr, at: i as u64) }
            if !p(v) { continue }
            if skipped > 0 { skipped -%= 1 }
            else { if !out.append(f(v)) { break }
                written +%= 1
                left -%= 1 }
        }
        written
    }
}

/// Zero-allocation `(index, value)` cursor adapter.
pub struct EnumerateIter<T>: IteratorProtocol {
    type Element = EnumItem<T>
    pub var inner: SpanIter<T>
    pub var nextIndex: usize
    /// Yields the next `(index, value)` pair or `nil`.
    @inline(always) pub mutating fun next() -> EnumItem<T>? spec { effects no_alloc, no_recursion } {
        if let v = self.inner.next() {
            let idx: usize = self.nextIndex
            self.nextIndex = idx +% 1
            return EnumItem<T>(index: idx, value: v)
        }
        nil
    }
}

/// Zero-allocation lock-step pair cursor over two `SpanIter<T>` streams.
pub struct ZipIter<T>: IteratorProtocol {
    type Element = ZipPair<T>
    pub var left: SpanIter<T>
    pub var right: SpanIter<T>
    /// Yields the next `ZipPair<T>` or `nil` when either stream ends.
    @inline(always) pub mutating fun next() -> ZipPair<T>? spec { effects no_alloc, no_recursion } {
        if let a = self.left.next() { if let b = self.right.next() { return ZipPair<T>(first: a, second: b) } }
        nil
    }
    /// Fused dot-product / pairwise fold over matching pairs without allocating.
    @inline(always) pub fun fold(init: T, _ step: (T, T, T) -> T) -> T spec { effects no_recursion } {
        var acc: T = init
        if self.left.dataPtr == 0 || self.right.dataPtr == 0 { return acc }
        let nL: usize = self.left.count()
        let nR: usize = self.right.count()
        let n: usize = nL < nR ? nL : nR
        for i in 0..n {
            let a: T = unsafe { UnsafeRawBuffer.load<T>(self.left.dataPtr, at: (self.left.pos +% i) as u64) }
            let b: T = unsafe { UnsafeRawBuffer.load<T>(self.right.dataPtr, at: (self.right.pos +% i) as u64) }
            acc = step(acc, a, b)
        }
        acc
    }
}

/// Zero-allocation half-open integer range cursor `[lo ..< hi)`.
pub struct RangeIter: IteratorProtocol {
    type Element = u64
    pub var cur: u64
    pub var hi: u64
    /// Creates a range cursor yielding `lo, lo + 1, ..., hi - 1`.
    @inline(always) pub static fun from(_ lo: u64, to hi: u64) -> RangeIter spec { effects no_alloc, no_recursion } { RangeIter(cur: lo, hi: hi > lo ? hi : lo) }
    /// Yields the next `u64` or `nil` when `cur >= hi`.
    @inline(always) pub mutating fun next() -> u64? spec { effects no_alloc, no_recursion } {
        if self.cur >= self.hi { return nil }
        let v: u64 = self.cur
        self.cur = v +% 1
        v
    }
    /// Remaining count in `O(1)`.
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { (self.hi -% self.cur) as usize }
    /// Skips the first `n` integers in `O(1)`.
    @inline(always) pub fun skip(_ n: u64) -> RangeIter spec { effects no_alloc, no_recursion } {
        let rem: u64 = self.hi -% self.cur
        RangeIter(cur: self.cur +% (n < rem ? n : rem), hi: self.hi)
    }
    /// Truncates the range to at most `n` integers in `O(1)`.
    @inline(always) pub fun take(_ n: u64) -> RangeIter spec { effects no_alloc, no_recursion } {
        let rem: u64 = self.hi -% self.cur
        RangeIter(cur: self.cur, hi: self.cur +% (n < rem ? n : rem))
    }
    /// Fused internal-iteration fold over `[cur ..< hi)`.
    @inline(always) pub fun fold(init: u64, _ step: (u64, u64) -> u64) -> u64 spec { effects no_recursion } {
        var acc: u64 = init
        let n = (self.hi -% self.cur) as usize
        for i in 0..n { acc = step(acc, self.cur +% (i as u64)) }
        acc
    }
    /// Wrapping sum of `[cur ..< hi)` with zero allocation.
    @inline(always) pub fun sum() -> u64 spec { effects no_alloc, no_recursion } {
        var acc: u64 = 0
        let n = (self.hi -% self.cur) as usize
        for i in 0..n { acc +%= self.cur +% (i as u64) }
        acc
    }
    /// Collects `[cur ..< hi)` into `out` without allocating.
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<u64>) -> usize spec { effects no_alloc, no_recursion } {
        var written: usize = 0
        let n = (self.hi -% self.cur) as usize
        for i in 0..n { if !out.append(self.cur +% (i as u64)) { break }
            written +%= 1 }
        written
    }
}

private fun mulAddAcc(_ acc: u64, _ a: u64, _ b: u64) -> u64 spec { effects no_alloc, no_recursion } { acc +% (a *% b) }
private fun gtTen(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x > 10 }

suite "std.collections.iter — Zero-Alloc Monomorphized Pull & Fused-Fold Adapters (BSOTA-21 t825)" {
    test "chained .filter().map().skip().take().fold() & collectInto fuse cleanly with 0 heap allocations" {
        let xs: Span<u64> = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
        let it = SpanIter<u64>.from(xs)
        let folded: u64 = it.filter(IterPred.isEvenU64).skip(1).map(IterFn.doubleU64).take(3).fold(init: 0, IterFn.addU64)
        expect(folded == 36 && it.filter(IterPred.isOddU64).count() == 5)
        expect(!it.any(gtTen) && it.all(IterPred.nonZeroU64))
        expect((it.find(IterPred.isEvenU64) ?? 0) == 2 && (it.reduce(IterFn.addU64) ?? 0) == 55)
        var buf = Span<u64>(stack: 8)
        var out = OutputSpan<u64>(buffer: buf)
        let n: usize = it.filter(IterPred.isEvenU64).map(IterFn.squareU64).take(3).collectInto(&out)
        let filled: Span<u64> = out.filled()
        expect(n == 3 && filled.count == 3 && filled[0] == 4 && filled[1] == 16 && filled[2] == 36)
    }

    test "pull iteration, enumerate, zip dot-product, and RangeIter work identically with zero allocations" {
        let a: Span<u64> = [2, 3, 4]
        let b: Span<u64> = [10, 20, 30, 40]
        expect(SpanIter<u64>.from(a).zip(SpanIter<u64>.from(b)).fold(init: 0, mulAddAcc) == 200)
        var en = SpanIter<u64>.from(a).enumerated()
        expect(en.next() != nil && en.next() != nil && en.next() != nil && en.next() == nil)
        var r = RangeIter.from(1, to: 11)
        expect(r.count() == 10 && r.sum() == 55 && r.skip(2).take(4).sum() == 18)
        expect((r.next() ?? 0) == 1 && (r.next() ?? 0) == 2)
        var rBuf = Span<u64>(stack: 4)
        var rOut = OutputSpan<u64>(buffer: rBuf)
        expect(RangeIter.from(5, to: 9).collectInto(&rOut) == 4)
        let rf: Span<u64> = rOut.filled()
        expect(rf[0] == 5 && rf[3] == 8)
    }
}
