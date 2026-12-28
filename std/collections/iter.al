/// Zero-Allocation Monomorphized Pull + Fused-`fold` Iterator Adapters (`BSOTA-21` / `BSOTA-54`).
///
/// Every adapter (`SpanIter<T>`, `FilterIter<T>`, `MapIter<T>`, `FilterMapIter<T>`, `EnumerateIter<T>`,
/// `ZipIter<T>`, `RangeIter`, plus `ReverseIter<T>`, `TakeWhileIter<T>`, `ChainIter<T>`, `ChunksIter<T>`,
/// `WindowsIter<T>`, `CompactMapIter<T, U>`, `MapToIter<T, U>`) is a stack-only `IteratorProtocol` struct
/// with uniform Swift-aligned terminals (`fold`, `reduce`, `sum`, `min`, `max`, `any`, `all`, `find`,
/// `firstIndex(where:)`, `contains`, `count`, `count(where:)`, `first`, `last`, `forEach`, `collectInto`).
///
/// ```al
/// let xs: Span<u64> = [1, 2, 3, 4, 5, 6, 7, 8]
/// let sum: u64 = SpanIter<u64>.from(xs).filter { $0 % 2 == 0 }.map { $0 *% 2 }.take(3).sum()
/// expect(sum == 24)
/// ```
proven mod al.std.collections.iter

use al.std.collections.output_span
use al.std.collections.sequence

/// Retained minimal helper solely for external `std/collections/deque.al` until Wave 74 merge cleanup.
/// Zero-allocation pull/push cursor over a borrowed `Span<T>`.
pub struct SpanIter<T>: IteratorProtocol {
    type Element = T
    pub var dataPtr: u64
    pub var pos: usize
    pub var end: usize

    @inline(always) pub static fun from(_ span: Span<T>) -> SpanIter<T> spec { effects no_alloc, no_recursion } { SpanIter<T>(dataPtr: unsafe { UnsafeRawBuffer.pointerToU64(span.ptr) }, pos: 0, end: span.count) }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.end >= self.pos ? (self.end -% self.pos) : 0 }
    @inline(always) pub fun count(where pred: (T) -> bool) -> usize spec { effects no_recursion } { var it: SpanIter<T> = self
        var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if pred(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } {
        if self.pos >= self.end || self.dataPtr == 0 { return nil }
        let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) }
        self.pos = self.pos +% 1
        v }
    @inline(always) pub fun skip(_ n: usize) -> SpanIter<T> spec { effects no_alloc, no_recursion } { let rem: usize = self.count()
        SpanIter<T>(dataPtr: self.dataPtr, pos: self.pos +% (n < rem ? n : rem), end: self.end) }
    @inline(always) pub fun take(_ n: usize) -> SpanIter<T> spec { effects no_alloc, no_recursion } { let rem: usize = self.count()
        SpanIter<T>(dataPtr: self.dataPtr, pos: self.pos, end: self.pos +% (n < rem ? n : rem)) }
    @inline(always) pub fun filter(_ pred: (T) -> bool) -> FilterIter<T> spec { effects no_alloc, no_recursion } { FilterIter<T>(inner: self, pred: pred, maxEmit: self.count(), skipEmit: 0) }
    @inline(always) pub fun map(_ transform: (T) -> T) -> MapIter<T> spec { effects no_alloc, no_recursion } { MapIter<T>(inner: self, transform: transform) }
    @inline(always) pub fun mapTo<U>(_ transform: (T) -> U) -> MapToIter<T, U> spec { effects no_alloc, no_recursion } { MapToIter<T, U>(dataPtr: self.dataPtr, pos: self.pos, end: self.end, transform: transform) }
    @inline(always) pub fun compactMap<U>(_ transform: (T) -> U?) -> CompactMapIter<T, U> spec { effects no_alloc, no_recursion } { CompactMapIter<T, U>(dataPtr: self.dataPtr, pos: self.pos, end: self.end, transform: transform) }
    @inline(always) pub fun takeWhile(_ pred: (T) -> bool) -> TakeWhileIter<T> spec { effects no_alloc, no_recursion } { TakeWhileIter<T>(dataPtr: self.dataPtr, pos: self.pos, end: self.end, pred: pred, done: false) }
    @inline(always) pub fun enumerated() -> EnumerateIter<T> spec { effects no_alloc, no_recursion } { EnumerateIter<T>(inner: self, nextIndex: 0) }
    @inline(always) pub fun reversed() -> ReverseIter<T> spec { effects no_alloc, no_recursion } { ReverseIter<T>(dataPtr: self.dataPtr, pos: self.pos, end: self.end) }
    @inline(always) pub fun zip(_ other: SpanIter<T>) -> ZipIter<T> spec { effects no_alloc, no_recursion } { ZipIter<T>(left: self, right: other) }
    @inline(always) pub fun chain(_ other: SpanIter<T>) -> ChainIter<T> spec { effects no_alloc, no_recursion } { ChainIter<T>(aPtr: self.dataPtr, aPos: self.pos, aEnd: self.end, bPtr: other.dataPtr, bPos: other.pos, bEnd: other.end) }
    @inline(always) pub fun chunks(size: usize) -> ChunksIter<T> spec { effects no_alloc, no_recursion } { ChunksIter<T>(dataPtr: self.dataPtr, pos: self.pos, end: self.end, chunkSize: size) }
    @inline(always) pub fun windows(size: usize) -> WindowsIter<T> spec { effects no_alloc, no_recursion } { WindowsIter<T>(dataPtr: self.dataPtr, pos: self.pos, end: self.end, windowSize: size) }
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
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } { var acc: T = init
        if self.dataPtr == 0 { return acc }
        for i in self.pos..self.end { acc = step(acc, unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) }
        acc }
    @inline(always) pub fun reduce(_ step: (T, T) -> T) -> T? spec { effects no_recursion } {
        if self.pos >= self.end || self.dataPtr == 0 { return nil }
        var acc: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) }
        for i in (self.pos +% 1)..self.end { acc = step(acc, unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) }
        acc }
    @inline(always) pub fun sum() -> T spec { effects no_alloc, no_recursion } { var acc: T = 0
        if self.dataPtr == 0 { return acc }
        for i in self.pos..self.end { acc = acc +% unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) } }
        acc }
    @inline(always) pub fun min() -> T? spec { effects no_alloc, no_recursion } { if self.pos >= self.end || self.dataPtr == 0 { return nil }
        var best: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) }
        for i in (self.pos +% 1)..self.end { let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }
            if v < best { best = v } }
        best }
    @inline(always) pub fun max() -> T? spec { effects no_alloc, no_recursion } { if self.pos >= self.end || self.dataPtr == 0 { return nil }
        var best: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) }
        for i in (self.pos +% 1)..self.end { let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }
            if v > best { best = v } }
        best }
    @inline(always) pub fun forEach(_ body: (T) -> void) spec { effects no_recursion } { if self.dataPtr == 0 { return }
        for i in self.pos..self.end { body(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) } }
    @inline(always) pub fun any(_ pred: (T) -> bool) -> bool spec { effects no_recursion } { if self.dataPtr == 0 { return false }
        for i in self.pos..self.end { if pred(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) { return true } }
        false }
    @inline(always) pub fun all(_ pred: (T) -> bool) -> bool spec { effects no_recursion } { if self.dataPtr == 0 { return true }
        for i in self.pos..self.end { if !pred(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) { return false } }
        true }
    @inline(always) pub fun find(_ pred: (T) -> bool) -> T? spec { effects no_recursion } { if self.dataPtr == 0 { return nil }
        for i in self.pos..self.end { let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }
            if pred(v) { return v } }
        nil }
    @inline(always) pub fun firstIndex(where pred: (T) -> bool) -> usize? spec { effects no_recursion } { if self.dataPtr == 0 { return nil }
        for i in self.pos..self.end { if pred(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) { return i -% self.pos } }
        nil }
    @inline(always) pub fun contains(_ value: T) -> bool spec { effects no_alloc, no_recursion } { if self.dataPtr == 0 { return false }
        for i in self.pos..self.end { if unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) } == value { return true } }
        false }
    @inline(always) pub fun first() -> T? spec { effects no_alloc, no_recursion } { self.pos < self.end && self.dataPtr != 0 ? unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) } : nil }
    @inline(always) pub fun last() -> T? spec { effects no_alloc, no_recursion } { self.pos < self.end && self.dataPtr != 0 ? unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: (self.end -% 1) as u64) } : nil }
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } { if self.dataPtr == 0 { return 0 }
        var written: usize = 0
        for i in self.pos..self.end { if !out.append(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }) { break }
            written +%= 1 }
        written }
}

/// Zero-allocation filtered cursor with fused `skip`, `take`, `map`, and full uniform terminals.
pub struct FilterIter<T>: IteratorProtocol {
    type Element = T
    pub var inner: SpanIter<T>
    pub let pred: (T) -> bool
    pub var maxEmit: usize
    pub var skipEmit: usize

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
        nil }
    @inline(always) pub fun skip(_ n: usize) -> FilterIter<T> spec { effects no_alloc, no_recursion } { FilterIter<T>(inner: self.inner, pred: self.pred, maxEmit: self.maxEmit, skipEmit: self.skipEmit +% n) }
    @inline(always) pub fun take(_ n: usize) -> FilterIter<T> spec { effects no_alloc, no_recursion } { FilterIter<T>(inner: self.inner, pred: self.pred, maxEmit: n < self.maxEmit ? n : self.maxEmit, skipEmit: self.skipEmit) }
    @inline(always) pub fun map(_ transform: (T) -> T) -> FilterMapIter<T> spec { effects no_alloc, no_recursion } { FilterMapIter<T>(inner: self, transform: transform) }
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } { var acc: T = init
        if self.inner.dataPtr == 0 { return acc }
        let p: (T) -> bool = self.pred
        if self.skipEmit == 0 && self.maxEmit >= self.inner.count() {
            for i in self.inner.pos..self.inner.end { let v: T = unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) }
                if p(v) { acc = step(acc, v) } }
            return acc
        }
        var it: FilterIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { acc = step(acc, v) } else { break } }
        acc }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } {
        if self.inner.dataPtr == 0 { return 0 }
        let p: (T) -> bool = self.pred
        if self.skipEmit == 0 && self.maxEmit >= self.inner.count() {
            var n: usize = 0
            for i in self.inner.pos..self.inner.end { if p(unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) }) { n +%= 1 } }
            return n
        }
        var it: FilterIter<T> = self
        var n: usize = 0
        while true limit 1_048_576 { if let _v = it.next() { n +%= 1 } else { break } }
        n }
    @inline(always) pub fun count(where p2: (T) -> bool) -> usize spec { effects no_recursion } { var it: FilterIter<T> = self
        var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p2(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub fun reduce(_ step: (T, T) -> T) -> T? spec { effects no_recursion } { var it: FilterIter<T> = self
        if let f = it.next() { var acc = f
            while true limit 1_048_576 { if let v = it.next() { acc = step(acc, v) } else { break } }
            return acc }
        nil }
    @inline(always) pub fun sum() -> T spec { effects no_alloc, no_recursion } { var acc: T = 0
        var it: FilterIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { acc = acc +% v } else { break } }
        acc }
    @inline(always) pub fun min() -> T? spec { effects no_alloc, no_recursion } { var it: FilterIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v < best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun max() -> T? spec { effects no_alloc, no_recursion } { var it: FilterIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v > best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun any(_ p2: (T) -> bool) -> bool spec { effects no_recursion } { var it: FilterIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if p2(v) { return true } } else { break } }
        false }
    @inline(always) pub fun all(_ p2: (T) -> bool) -> bool spec { effects no_recursion } { var it: FilterIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if !p2(v) { return false } } else { break } }
        true }
    @inline(always) pub fun find(_ p2: (T) -> bool) -> T? spec { effects no_recursion } { var it: FilterIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if p2(v) { return v } } else { break } }
        nil }
    @inline(always) pub fun firstIndex(where p2: (T) -> bool) -> usize? spec { effects no_recursion } { var it: FilterIter<T> = self
        var idx: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p2(v) { return idx }
                idx +%= 1 } else { break } }
        nil }
    @inline(always) pub fun contains(_ value: T) -> bool spec { effects no_alloc, no_recursion } { var it: FilterIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if v == value { return true } } else { break } }
        false }
    @inline(always) pub fun first() -> T? spec { effects no_alloc, no_recursion } { var it: FilterIter<T> = self
        it.next() }
    @inline(always) pub fun last() -> T? spec { effects no_alloc, no_recursion } { var it: FilterIter<T> = self
        var res: T? = nil
        while true limit 1_048_576 { if let v = it.next() { res = v } else { break } }
        res }
    @inline(always) pub fun forEach(_ body: (T) -> void) spec { effects no_recursion } { var it: FilterIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { body(v) } else { break } } }
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } { var it: FilterIter<T> = self
        var written: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
                written +%= 1 } else { break } }
        written }
}

/// Zero-allocation mapped cursor over `SpanIter<T>` with full uniform terminals.
pub struct MapIter<T>: IteratorProtocol {
    type Element = T
    pub var inner: SpanIter<T>
    pub let transform: (T) -> T

    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } { let f: (T) -> T = self.transform
        if let v = self.inner.next() { return f(v) }
        nil }
    @inline(always) pub fun skip(_ n: usize) -> MapIter<T> spec { effects no_alloc, no_recursion } { MapIter<T>(inner: self.inner.skip(n), transform: self.transform) }
    @inline(always) pub fun take(_ n: usize) -> MapIter<T> spec { effects no_alloc, no_recursion } { MapIter<T>(inner: self.inner.take(n), transform: self.transform) }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.inner.count() }
    @inline(always) pub fun count(where p: (T) -> bool) -> usize spec { effects no_recursion } { var it: MapIter<T> = self
        var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } { var acc: T = init
        if self.inner.dataPtr == 0 { return acc }
        let f: (T) -> T = self.transform
        for i in self.inner.pos..self.inner.end { acc = step(acc, f(unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) })) }
        acc }
    @inline(always) pub fun reduce(_ step: (T, T) -> T) -> T? spec { effects no_recursion } { var it: MapIter<T> = self
        if let f = it.next() { var acc = f
            while true limit 1_048_576 { if let v = it.next() { acc = step(acc, v) } else { break } }
            return acc }
        nil }
    @inline(always) pub fun sum() -> T spec { effects no_alloc, no_recursion } { var acc: T = 0
        if self.inner.dataPtr == 0 { return acc }
        let f: (T) -> T = self.transform
        for i in self.inner.pos..self.inner.end { acc = acc +% f(unsafe { UnsafeRawBuffer.load<T>(self.inner.dataPtr, at: i as u64) }) }
        acc }
    @inline(always) pub fun min() -> T? spec { effects no_alloc, no_recursion } { var it: MapIter<T> = self
        if let firstV = it.next() { var best: T = firstV
            while true limit 1_048_576 { if let v = it.next() { if v < best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun max() -> T? spec { effects no_alloc, no_recursion } { var it: MapIter<T> = self
        if let firstV = it.next() { var best: T = firstV
            while true limit 1_048_576 { if let v = it.next() { if v > best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun any(_ p: (T) -> bool) -> bool spec { effects no_recursion } { var it: MapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if p(v) { return true } } else { break } }
        false }
    @inline(always) pub fun all(_ p: (T) -> bool) -> bool spec { effects no_recursion } { var it: MapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if !p(v) { return false } } else { break } }
        true }
    @inline(always) pub fun find(_ p: (T) -> bool) -> T? spec { effects no_recursion } { var it: MapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if p(v) { return v } } else { break } }
        nil }
    @inline(always) pub fun firstIndex(where p: (T) -> bool) -> usize? spec { effects no_recursion } { var it: MapIter<T> = self
        var idx: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p(v) { return idx }
                idx +%= 1 } else { break } }
        nil }
    @inline(always) pub fun contains(_ value: T) -> bool spec { effects no_alloc, no_recursion } { var it: MapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if v == value { return true } } else { break } }
        false }
    @inline(always) pub fun first() -> T? spec { effects no_alloc, no_recursion } { var it: MapIter<T> = self
        it.next() }
    @inline(always) pub fun last() -> T? spec { effects no_alloc, no_recursion } { var it: MapIter<T> = self
        var res: T? = nil
        while true limit 1_048_576 { if let v = it.next() { res = v } else { break } }
        res }
    @inline(always) pub fun forEach(_ body: (T) -> void) spec { effects no_recursion } { var it: MapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { body(v) } else { break } } }
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } { var it: MapIter<T> = self
        var written: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
                written +%= 1 } else { break } }
        written }
}

/// Fused `.filter().map()` value adapter with single-loop `fold`, `sum`, and full uniform terminals.
pub struct FilterMapIter<T>: IteratorProtocol {
    type Element = T
    pub var inner: FilterIter<T>
    pub let transform: (T) -> T

    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } { let f: (T) -> T = self.transform
        if let v = self.inner.next() { return f(v) }
        nil }
    @inline(always) pub fun skip(_ n: usize) -> FilterMapIter<T> spec { effects no_alloc, no_recursion } { FilterMapIter<T>(inner: self.inner.skip(n), transform: self.transform) }
    @inline(always) pub fun take(_ n: usize) -> FilterMapIter<T> spec { effects no_alloc, no_recursion } { FilterMapIter<T>(inner: self.inner.take(n), transform: self.transform) }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.inner.count() }
    @inline(always) pub fun count(where p: (T) -> bool) -> usize spec { effects no_recursion } { var it: FilterMapIter<T> = self
        var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } { var acc: T = init
        if self.inner.inner.dataPtr == 0 { return acc }
        let p: (T) -> bool = self.inner.pred
        let f: (T) -> T = self.transform
        if self.inner.skipEmit == 0 && self.inner.maxEmit >= self.inner.inner.count() {
            for i in self.inner.inner.pos..self.inner.inner.end { let v: T = unsafe { UnsafeRawBuffer.load<T>(self.inner.inner.dataPtr, at: i as u64) }
                if p(v) { acc = step(acc, f(v)) } }
            return acc
        }
        var it: FilterMapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { acc = step(acc, v) } else { break } }
        acc }
    @inline(always) pub fun reduce(_ step: (T, T) -> T) -> T? spec { effects no_recursion } { var it: FilterMapIter<T> = self
        if let f = it.next() { var acc = f
            while true limit 1_048_576 { if let v = it.next() { acc = step(acc, v) } else { break } }
            return acc }
        nil }
    @inline(always) pub fun sum() -> T spec { effects no_alloc, no_recursion } { var acc: T = 0
        var it: FilterMapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { acc = acc +% v } else { break } }
        acc }
    @inline(always) pub fun min() -> T? spec { effects no_alloc, no_recursion } { var it: FilterMapIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v < best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun max() -> T? spec { effects no_alloc, no_recursion } { var it: FilterMapIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v > best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun any(_ p: (T) -> bool) -> bool spec { effects no_recursion } { var it: FilterMapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if p(v) { return true } } else { break } }
        false }
    @inline(always) pub fun all(_ p: (T) -> bool) -> bool spec { effects no_recursion } { var it: FilterMapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if !p(v) { return false } } else { break } }
        true }
    @inline(always) pub fun find(_ p: (T) -> bool) -> T? spec { effects no_recursion } { var it: FilterMapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if p(v) { return v } } else { break } }
        nil }
    @inline(always) pub fun firstIndex(where p: (T) -> bool) -> usize? spec { effects no_recursion } { var it: FilterMapIter<T> = self
        var idx: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p(v) { return idx }
                idx +%= 1 } else { break } }
        nil }
    @inline(always) pub fun contains(_ value: T) -> bool spec { effects no_alloc, no_recursion } { var it: FilterMapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if v == value { return true } } else { break } }
        false }
    @inline(always) pub fun first() -> T? spec { effects no_alloc, no_recursion } { var it: FilterMapIter<T> = self
        it.next() }
    @inline(always) pub fun last() -> T? spec { effects no_alloc, no_recursion } { var it: FilterMapIter<T> = self
        var res: T? = nil
        while true limit 1_048_576 { if let v = it.next() { res = v } else { break } }
        res }
    @inline(always) pub fun forEach(_ body: (T) -> void) spec { effects no_recursion } { var it: FilterMapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { body(v) } else { break } } }
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } { var it: FilterMapIter<T> = self
        var written: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
                written +%= 1 } else { break } }
        written }
}

/// Zero-allocation `(index, value)` cursor adapter.
pub struct EnumerateIter<T>: IteratorProtocol {
    type Element = EnumItem<T>
    pub var inner: SpanIter<T>
    pub var nextIndex: usize
    @inline(always) pub mutating fun next() -> EnumItem<T>? spec { effects no_alloc, no_recursion } { if let v = self.inner.next() { let idx: usize = self.nextIndex
            self.nextIndex = idx +% 1
            return EnumItem<T>(index: idx, value: v) }
        nil }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.inner.count() }
    @inline(always) pub fun forEach(_ body: (EnumItem<T>) -> void) spec { effects no_recursion } { var it: EnumerateIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { body(v) } else { break } } }
}
/// Zero-allocation lock-step pair cursor over two `SpanIter<T>` streams.
pub struct ZipIter<T>: IteratorProtocol {
    type Element = ZipPair<T>
    pub var left: SpanIter<T>
    pub var right: SpanIter<T>
    @inline(always) pub mutating fun next() -> ZipPair<T>? spec { effects no_alloc, no_recursion } { if let a = self.left.next() { if let b = self.right.next() { return ZipPair<T>(first: a, second: b) } }
        nil }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { let nL: usize = self.left.count()
        let nR: usize = self.right.count()
        nL < nR ? nL : nR }
    @inline(always) pub fun fold(init: T, _ step: (T, T, T) -> T) -> T spec { effects no_recursion } { var acc: T = init
        if self.left.dataPtr == 0 || self.right.dataPtr == 0 { return acc }
        let n: usize = self.count()
        for i in 0..n { acc = step(acc, unsafe { UnsafeRawBuffer.load<T>(self.left.dataPtr, at: (self.left.pos +% i) as u64) }, unsafe { UnsafeRawBuffer.load<T>(self.right.dataPtr, at: (self.right.pos +% i) as u64) }) }
        acc }
    @inline(always) pub fun forEach(_ body: (ZipPair<T>) -> void) spec { effects no_recursion } { var it: ZipIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { body(v) } else { break } } }
}

private fun mulAddAcc(_ acc: u64, _ a: u64, _ b: u64) -> u64 spec { effects no_alloc, no_recursion } { acc +% (a *% b) }
private fun isEven64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { (x & 1) == 0 }
private fun isOdd64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { (x & 1) == 1 }
private fun dbl64(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x *% 2 }
private fun sqr64(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x *% x }
private fun add64(_ a: u64, _ b: u64) -> u64 spec { effects no_alloc, no_recursion } { a +% b }
private fun gtTen64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x > 10 }
private fun nz64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x != 0 }
private fun eqSix64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x == 6 }
private fun ltThirty64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { x < 30 }

suite "std.collections.iter — Zero-Alloc Monomorphized Pull & Fused-Fold Adapters (BSOTA-21 / BSOTA-54)" {
    test "chained .filter().map().skip().take().fold()/sum()/any/all/find/firstIndex & collectInto fuse with 0 allocs" {
        let xs: Span<u64> = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10]
        let it = SpanIter<u64>.from(xs)
        let folded: u64 = it.filter(isEven64).skip(1).map(dbl64).take(3).fold(init: 0, add64)
        expect(folded == 36 && it.filter(isOdd64).count() == 5 && it.filter(isEven64).map(dbl64).sum() == 60)
        expect(!it.any(gtTen64) && it.all(nz64) && it.contains(7) && !it.contains(99))
        expect((it.find(isEven64) ?? 0) == 2 && (it.firstIndex(where: eqSix64) ?? 99) == 5)
        expect((it.reduce(add64) ?? 0) == 55 && (it.min() ?? 0) == 1 && (it.max() ?? 0) == 10)
        var buf = Span<u64>(stack: 8)
        var out = OutputSpan<u64>(buffer: buf)
        let n: usize = it.filter(isEven64).map(sqr64).take(3).collectInto(&out)
        let filled: Span<u64> = out.filled()
        expect(n == 3 && filled.count == 3 && filled[0] == 4 && filled[1] == 16 && filled[2] == 36)
    }

    test "pull iteration, enumerate, zip, reversed, takeWhile, chain, chunks, windows, and RangeIter work with 0 allocs" {
        let a: Span<u64> = [2, 3, 4]
        let b: Span<u64> = [10, 20, 30, 40]
        expect(SpanIter<u64>.from(a).zip(SpanIter<u64>.from(b)).fold(init: 0, mulAddAcc) == 200)
        expect(SpanIter<u64>.from(a).chain(SpanIter<u64>.from(b)).sum() == 109)
        expect((SpanIter<u64>.from(a).reversed().first() ?? 0) == 4 && SpanIter<u64>.from(b).takeWhile(ltThirty64).sum() == 30)
        expect(SpanIter<u64>.from(b).chunks(size: 2).count() == 2 && SpanIter<u64>.from(b).windows(size: 3).count() == 2)
        var en = SpanIter<u64>.from(a).enumerated()
        expect(en.next() != nil && en.next() != nil && en.next() != nil && en.next() == nil)
        var r = RangeIter.from(1, to: 11)
        expect(r.count() == 10 && r.sum() == 55 && r.skip(2).take(4).sum() == 18 && r.contains(5) && !r.contains(11))
        expect((r.next() ?? 0) == 1 && (r.next() ?? 0) == 2)
        var rBuf = Span<u64>(stack: 4)
        var rOut = OutputSpan<u64>(buffer: rBuf)
        expect(RangeIter.from(5, to: 9).collectInto(&rOut) == 4)
        let rf: Span<u64> = rOut.filled()
        expect(rf[0] == 5 && rf[3] == 8)
    }
}
