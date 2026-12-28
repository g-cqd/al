/// Swift-inspired zero-cost collection protocol hierarchy, protocol-first `IterOps` streaming algorithms,
/// and lazy zero-alloc stream adapters (`proven mod`).
///
/// Protocols: `IteratorProtocol`, `Sequence<Element>`, `IteratorSequence`, `SpanIterable`,
/// `Collection<Element>`, `MutableCollection`, `BidirectionalCollection`, `RandomAccessCollection`.
/// Protocol-first streaming: `IterOps` accepts ANY `<I: IteratorProtocol>` without heap allocations.
/// Lazy adapters: `SliceView<T>`, `EnumItem<T>`, `ZipPair<T>`, `ReverseIter<T>`, `TakeWhileIter<T>`,
/// `ChainIter<T>`, `ChunksIter<T>`, `WindowsIter<T>`, `CompactMapIter<T, U>`, `MapToIter<T, U>`.
///
/// ```al
/// let seq = CountSequence(limitValue: 4)
/// var it: CountIterator = seq.makeIterator()
/// expect((it.next() ?? 99) == 0 && (it.next() ?? 99) == 1)
/// ```
proven mod al.std.collections.sequence

/// Stateful single-pass cursor yielding elements of a `Sequence` until `next()` returns `nil`.
pub protocol IteratorProtocol<Element> { associatedtype Element
    mutating fun next() -> Element? }
/// A type providing sequential element-by-element iteration (`for elem in seq`).
pub protocol Sequence<Element> { associatedtype Element }
/// A single-pass stateful sequence driven by an explicit `IteratorProtocol` cursor (`makeIterator()`).
pub protocol IteratorSequence<Element>: Sequence { associatedtype Element
    associatedtype Iterator
    fun makeIterator() -> Iterator }
/// A borrowing, non-copying container exposing a zero-copy `Span<Element>` view (`for elem in linearColl`).
pub protocol SpanIterable<Element> { associatedtype Element
    fun asSpan() -> Span<Element> }
/// A multi-pass indexed sequence supporting `count`, `subscript`, subrange `slice`, and `for elem in coll`.
pub protocol Collection<Element>: Sequence { associatedtype Element
    var count: usize { get }
    subscript(self, _ index: usize) -> Element }

extend Collection {
    /// `true` when the collection contains zero elements.
    pub var isEmpty: bool { self.count == 0 }
}

/// A `Collection` supporting in-place element mutation via `coll[index] = value`.
pub protocol MutableCollection: Collection { mutating subscript(_ index: usize, _ value: Element) }

/// A `Collection` supporting both forward and reverse traversal (`last`).
pub protocol BidirectionalCollection: Collection { fun last() -> Element? }

/// A `Collection` guaranteeing O(1) random-access indexing (`Span<T>`, `Array<T>`, `Ring<T>`).
pub protocol RandomAccessCollection: BidirectionalCollection {}

/// Protocol-first zero-allocation terminal algorithms over ANY `IteratorProtocol` conformer.
pub struct IterOps {
    @inline(always) pub static fun countAll<I: IteratorProtocol>(_ it: inout I) -> usize spec { effects no_alloc, no_recursion } { var n: usize = 0
        while true limit 1_048_576 { if let _v = it.next() { n +%= 1 } else { break } }
        n }
    @inline(always) pub static fun countMatching<I: IteratorProtocol, T>(_ it: inout I, _ pred: (T) -> bool) -> usize spec { effects no_recursion } { var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if pred(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub static fun foldAll<I: IteratorProtocol, T>(_ it: inout I, init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } { var acc: T = init
        while true limit 1_048_576 { if let v = it.next() { acc = step(acc, v) } else { break } }
        acc }
    @inline(always) pub static fun reduceAll<I: IteratorProtocol, T>(_ it: inout I, _ step: (T, T) -> T) -> T? spec { effects no_recursion } {
        if let f = it.next() { var acc: T = f
            while true limit 1_048_576 { if let v = it.next() { acc = step(acc, v) } else { break } }
            return acc }
        nil
    }
    @inline(always) pub static fun anyMatch<I: IteratorProtocol, T>(_ it: inout I, _ pred: (T) -> bool) -> bool spec { effects no_recursion } { while true limit 1_048_576 { if let v = it.next() { if pred(v) { return true } } else { break } }
        false }
    @inline(always) pub static fun allMatch<I: IteratorProtocol, T>(_ it: inout I, _ pred: (T) -> bool) -> bool spec { effects no_recursion } { while true limit 1_048_576 { if let v = it.next() { if !pred(v) { return false } } else { break } }
        true }
    @inline(always) pub static fun findFirst<I: IteratorProtocol, T>(_ it: inout I, _ pred: (T) -> bool) -> T? spec { effects no_recursion } { while true limit 1_048_576 { if let v = it.next() { if pred(v) { return v } } else { break } }
        nil }
    @inline(always) pub static fun indexWhere<I: IteratorProtocol, T>(_ it: inout I, _ pred: (T) -> bool) -> usize? spec { effects no_recursion } {
        var idx: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if pred(v) { return idx }
                idx +%= 1 } else { break } }
        nil
    }
    @inline(always) pub static fun lastVal<I: IteratorProtocol, T>(_ it: inout I) -> T? spec { effects no_alloc, no_recursion } { var res: T? = nil
        while true limit 1_048_576 { if let v = it.next() { res = v } else { break } }
        res }
    @inline(always) pub static fun forEachItem<I: IteratorProtocol, T>(_ it: inout I, _ body: (T) -> void) spec { effects no_recursion } { while true limit 1_048_576 { if let v = it.next() { body(v) } else { break } } }
}

/// Indexed element yielded by `EnumerateIter<T>`.
pub struct EnumItem<T> { pub let index: usize
    pub let value: T }

/// Element pair yielded by `ZipIter<T>`.
pub struct ZipPair<T> { pub let first: T
    pub let second: T }

/// Zero-copy borrowed typed slice yielded by `.chunks(size:)` and `.windows(size:)`.
pub struct SliceView<T>: Collection {
    type Element = T
    pub let dataPtr: u64
    pub let len: usize

    pub var count: usize spec { effects no_alloc, no_recursion } { self.len }
    pub var isEmpty: bool spec { effects no_alloc, no_recursion } { self.len == 0 }
    @inline(always) pub subscript(self, _ index: usize) -> T spec { effects no_alloc, no_recursion } {
        if index >= self.len || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: index as u64) }
    }
    @inline(always) pub fun first() -> T? spec { effects no_alloc, no_recursion } { self.len > 0 && self.dataPtr != 0 ? unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: 0) } : nil }
    @inline(always) pub fun last() -> T? spec { effects no_alloc, no_recursion } { self.len > 0 && self.dataPtr != 0 ? unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: (self.len -% 1) as u64) } : nil }
    @inline(always) pub fun asSpan() -> Span<T> spec { effects no_alloc, no_recursion } { self.len > 0 && self.dataPtr != 0 ? unsafe { Span(self.dataPtr as *T, count: self.len) } : unsafe { Span(0 as *T, count: 0) } }
    @inline(always) pub fun sum() -> T spec { effects no_alloc, no_recursion } {
        var acc: T = 0
        if self.dataPtr == 0 { return acc }
        for i in 0..self.len { acc = acc +% unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) } }
        acc
    }
}

/// Zero-allocation reverse cursor over contiguous storage (`xs.reversed()`).
pub struct ReverseIter<T>: IteratorProtocol {
    type Element = T
    pub var dataPtr: u64
    pub var pos: usize
    pub var end: usize

    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } {
        if self.end <= self.pos || self.dataPtr == 0 { return nil }
        self.end = self.end -% 1
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.end as u64) }
    }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.end >= self.pos ? (self.end -% self.pos) : 0 }
    @inline(always) pub fun count(where pred: (T) -> bool) -> usize spec { effects no_recursion } { var it: ReverseIter<T> = self
        var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if pred(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub fun skip(_ n: usize) -> ReverseIter<T> spec { effects no_alloc, no_recursion } { let rem: usize = self.count()
        ReverseIter<T>(dataPtr: self.dataPtr, pos: self.pos, end: self.end -% (n < rem ? n : rem)) }
    @inline(always) pub fun take(_ n: usize) -> ReverseIter<T> spec { effects no_alloc, no_recursion } { let rem: usize = self.count()
        ReverseIter<T>(dataPtr: self.dataPtr, pos: self.end -% (n < rem ? n : rem), end: self.end) }
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } { var it: ReverseIter<T> = self
        IterOps.foldAll(&it, init: init, step) }
    @inline(always) pub fun reduce(_ step: (T, T) -> T) -> T? spec { effects no_recursion } { var it: ReverseIter<T> = self
        IterOps.reduceAll(&it, step) }
    @inline(always) pub fun sum() -> T spec { effects no_alloc, no_recursion } { var it: ReverseIter<T> = self
        var acc: T = 0
        while true limit 1_048_576 { if let v = it.next() { acc = acc +% v } else { break } }
        acc }
    @inline(always) pub fun min() -> T? spec { effects no_alloc, no_recursion } { var it: ReverseIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v < best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun max() -> T? spec { effects no_alloc, no_recursion } { var it: ReverseIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v > best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun any(_ pred: (T) -> bool) -> bool spec { effects no_recursion } { var it: ReverseIter<T> = self
        IterOps.anyMatch(&it, pred) }
    @inline(always) pub fun all(_ pred: (T) -> bool) -> bool spec { effects no_recursion } { var it: ReverseIter<T> = self
        IterOps.allMatch(&it, pred) }
    @inline(always) pub fun find(_ pred: (T) -> bool) -> T? spec { effects no_recursion } { var it: ReverseIter<T> = self
        IterOps.findFirst(&it, pred) }
    @inline(always) pub fun firstIndex(where pred: (T) -> bool) -> usize? spec { effects no_recursion } { var it: ReverseIter<T> = self
        IterOps.indexWhere(&it, pred) }
    @inline(always) pub fun contains(_ value: T) -> bool spec { effects no_alloc, no_recursion } { var it: ReverseIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if v == value { return true } } else { break } }
        false }
    @inline(always) pub fun first() -> T? spec { effects no_alloc, no_recursion } { var it: ReverseIter<T> = self
        it.next() }
    @inline(always) pub fun last() -> T? spec { effects no_alloc, no_recursion } { self.end > self.pos && self.dataPtr != 0 ? unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) } : nil }
    @inline(always) pub fun forEach(_ body: (T) -> void) spec { effects no_recursion } { var it: ReverseIter<T> = self
        IterOps.forEachItem(&it, body) }
}

/// Zero-allocation prefix cursor yielding elements while `pred` holds (`xs.takeWhile { ... }`).
pub struct TakeWhileIter<T>: IteratorProtocol {
    type Element = T
    pub var dataPtr: u64
    pub var pos: usize
    pub var end: usize
    pub let pred: (T) -> bool
    pub var done: bool

    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } {
        if self.done || self.pos >= self.end || self.dataPtr == 0 { return nil }
        let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) }
        let p: (T) -> bool = self.pred
        if !p(v) { self.done = true
            return nil }
        self.pos = self.pos +% 1
        v
    }
    @inline(always) pub fun count() -> usize spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.countAll(&it) }
    @inline(always) pub fun count(where p: (T) -> bool) -> usize spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.countMatching(&it, p) }
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.foldAll(&it, init: init, step) }
    @inline(always) pub fun reduce(_ step: (T, T) -> T) -> T? spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.reduceAll(&it, step) }
    @inline(always) pub fun sum() -> T spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        var acc: T = 0
        while true limit 1_048_576 { if let v = it.next() { acc = acc +% v } else { break } }
        acc }
    @inline(always) pub fun min() -> T? spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v < best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun max() -> T? spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v > best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun any(_ p: (T) -> bool) -> bool spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.anyMatch(&it, p) }
    @inline(always) pub fun all(_ p: (T) -> bool) -> bool spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.allMatch(&it, p) }
    @inline(always) pub fun find(_ p: (T) -> bool) -> T? spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.findFirst(&it, p) }
    @inline(always) pub fun firstIndex(where p: (T) -> bool) -> usize? spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.indexWhere(&it, p) }
    @inline(always) pub fun contains(_ value: T) -> bool spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if v == value { return true } } else { break } }
        false }
    @inline(always) pub fun first() -> T? spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        it.next() }
    @inline(always) pub fun last() -> T? spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.lastVal(&it) }
    @inline(always) pub fun forEach(_ body: (T) -> void) spec { effects no_recursion } { var it: TakeWhileIter<T> = self
        IterOps.forEachItem(&it, body) }
}

/// Zero-allocation concatenation cursor yielding all elements of `a` then `b` (`xs.chain(ys)`).
pub struct ChainIter<T>: IteratorProtocol {
    type Element = T
    pub var aPtr: u64
    pub var aPos: usize
    pub var aEnd: usize
    pub var bPtr: u64
    pub var bPos: usize
    pub var bEnd: usize

    @inline(always) pub mutating fun next() -> T? spec { effects no_alloc, no_recursion } {
        if self.aPos < self.aEnd && self.aPtr != 0 { let v: T = unsafe { UnsafeRawBuffer.load<T>(self.aPtr, at: self.aPos as u64) }
            self.aPos = self.aPos +% 1
            return v }
        if self.bPos < self.bEnd && self.bPtr != 0 { let v: T = unsafe { UnsafeRawBuffer.load<T>(self.bPtr, at: self.bPos as u64) }
            self.bPos = self.bPos +% 1
            return v }
        nil
    }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { (self.aEnd >= self.aPos ? (self.aEnd -% self.aPos) : 0) +% (self.bEnd >= self.bPos ? (self.bEnd -% self.bPos) : 0) }
    @inline(always) pub fun count(where p: (T) -> bool) -> usize spec { effects no_recursion } { var it: ChainIter<T> = self
        var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } { var it: ChainIter<T> = self
        IterOps.foldAll(&it, init: init, step) }
    @inline(always) pub fun reduce(_ step: (T, T) -> T) -> T? spec { effects no_recursion } { var it: ChainIter<T> = self
        IterOps.reduceAll(&it, step) }
    @inline(always) pub fun sum() -> T spec { effects no_alloc, no_recursion } { var it: ChainIter<T> = self
        var acc: T = 0
        while true limit 1_048_576 { if let v = it.next() { acc = acc +% v } else { break } }
        acc }
    @inline(always) pub fun min() -> T? spec { effects no_alloc, no_recursion } { var it: ChainIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v < best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun max() -> T? spec { effects no_alloc, no_recursion } { var it: ChainIter<T> = self
        if let f = it.next() { var best: T = f
            while true limit 1_048_576 { if let v = it.next() { if v > best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun any(_ p: (T) -> bool) -> bool spec { effects no_recursion } { var it: ChainIter<T> = self
        IterOps.anyMatch(&it, p) }
    @inline(always) pub fun all(_ p: (T) -> bool) -> bool spec { effects no_recursion } { var it: ChainIter<T> = self
        IterOps.allMatch(&it, p) }
    @inline(always) pub fun find(_ p: (T) -> bool) -> T? spec { effects no_recursion } { var it: ChainIter<T> = self
        IterOps.findFirst(&it, p) }
    @inline(always) pub fun firstIndex(where p: (T) -> bool) -> usize? spec { effects no_recursion } { var it: ChainIter<T> = self
        IterOps.indexWhere(&it, p) }
    @inline(always) pub fun contains(_ value: T) -> bool spec { effects no_alloc, no_recursion } { var it: ChainIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { if v == value { return true } } else { break } }
        false }
    @inline(always) pub fun first() -> T? spec { effects no_alloc, no_recursion } { var it: ChainIter<T> = self
        it.next() }
    @inline(always) pub fun last() -> T? spec { effects no_alloc, no_recursion } { var it: ChainIter<T> = self
        IterOps.lastVal(&it) }
    @inline(always) pub fun forEach(_ body: (T) -> void) spec { effects no_recursion } { var it: ChainIter<T> = self
        IterOps.forEachItem(&it, body) }
}

/// Zero-allocation non-overlapping chunk view iterator (`xs.chunks(size: k)`).
pub struct ChunksIter<T>: IteratorProtocol {
    type Element = SliceView<T>
    pub var dataPtr: u64
    pub var pos: usize
    pub var end: usize
    pub let chunkSize: usize

    @inline(always) pub mutating fun next() -> SliceView<T>? spec { effects no_alloc, no_recursion } {
        if self.pos >= self.end || self.dataPtr == 0 || self.chunkSize == 0 { return nil }
        let rem: usize = self.end -% self.pos
        let take: usize = self.chunkSize < rem ? self.chunkSize : rem
        let slicePtr: u64 = self.dataPtr +% ((self.pos as u64) *% (unsafe { UnsafeRawBuffer.stride<T>() }))
        self.pos = self.pos +% take
        SliceView<T>(dataPtr: slicePtr, len: take)
    }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.pos < self.end && self.chunkSize > 0 ? (((self.end -% self.pos) +% self.chunkSize -% 1) / self.chunkSize) : 0 }
    @inline(always) pub fun forEach(_ body: (SliceView<T>) -> void) spec { effects no_recursion } { var it: ChunksIter<T> = self
        IterOps.forEachItem(&it, body) }
}

/// Zero-allocation sliding window view iterator (`xs.windows(size: k)`).
pub struct WindowsIter<T>: IteratorProtocol {
    type Element = SliceView<T>
    pub var dataPtr: u64
    pub var pos: usize
    pub var end: usize
    pub let windowSize: usize

    @inline(always) pub mutating fun next() -> SliceView<T>? spec { effects no_alloc, no_recursion } {
        if self.windowSize == 0 || self.dataPtr == 0 || self.end < self.pos || (self.end -% self.pos) < self.windowSize { return nil }
        let slicePtr: u64 = self.dataPtr +% ((self.pos as u64) *% (unsafe { UnsafeRawBuffer.stride<T>() }))
        self.pos = self.pos +% 1
        SliceView<T>(dataPtr: slicePtr, len: self.windowSize)
    }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.windowSize > 0 && self.end >= self.pos && (self.end -% self.pos) >= self.windowSize ? ((self.end -% self.pos) -% self.windowSize +% 1) : 0 }
    @inline(always) pub fun forEach(_ body: (SliceView<T>) -> void) spec { effects no_recursion } { var it: WindowsIter<T> = self
        IterOps.forEachItem(&it, body) }
}

/// Zero-allocation cross-type `compactMap` cursor (`(T) -> U?`) yielding unwrapped `U` values.
pub struct CompactMapIter<T, U>: IteratorProtocol {
    type Element = U
    pub var dataPtr: u64
    pub var pos: usize
    pub var end: usize
    pub let transform: (T) -> U?

    @inline(always) pub mutating fun next() -> U? spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 { return nil }
        let f: (T) -> U? = self.transform
        while self.pos < self.end limit 1_048_576 {
            let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) }
            self.pos = self.pos +% 1
            if let mapped = f(v) { return mapped }
        }
        nil
    }
    @inline(always) pub fun count() -> usize spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        IterOps.countAll(&it) }
    @inline(always) pub fun count(where p: (U) -> bool) -> usize spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub fun fold(init: U, _ step: (U, U) -> U) -> U spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        IterOps.foldAll(&it, init: init, step) }
    @inline(always) pub fun reduce(_ step: (U, U) -> U) -> U? spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        IterOps.reduceAll(&it, step) }
    @inline(always) pub fun sum() -> U spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        var acc: U = 0
        while true limit 1_048_576 { if let v = it.next() { acc = acc +% v } else { break } }
        acc }
    @inline(always) pub fun min() -> U? spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        if let f = it.next() { var best: U = f
            while true limit 1_048_576 { if let v = it.next() { if v < best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun max() -> U? spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        if let f = it.next() { var best: U = f
            while true limit 1_048_576 { if let v = it.next() { if v > best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun any(_ p: (U) -> bool) -> bool spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        IterOps.anyMatch(&it, p) }
    @inline(always) pub fun all(_ p: (U) -> bool) -> bool spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        IterOps.allMatch(&it, p) }
    @inline(always) pub fun find(_ p: (U) -> bool) -> U? spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        IterOps.findFirst(&it, p) }
    @inline(always) pub fun firstIndex(where p: (U) -> bool) -> usize? spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        IterOps.indexWhere(&it, p) }
    @inline(always) pub fun contains(_ value: U) -> bool spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        while true limit 1_048_576 { if let v = it.next() { if v == value { return true } } else { break } }
        false }
    @inline(always) pub fun first() -> U? spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        it.next() }
    @inline(always) pub fun last() -> U? spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        IterOps.lastVal(&it) }
    @inline(always) pub fun forEach(_ body: (U) -> void) spec { effects no_recursion } { var it: CompactMapIter<T, U> = self
        IterOps.forEachItem(&it, body) }
}

/// Zero-allocation cross-type map cursor (`(T) -> U`) yielding `U` values without allocating.
pub struct MapToIter<T, U>: IteratorProtocol {
    type Element = U
    pub var dataPtr: u64
    pub var pos: usize
    pub var end: usize
    pub let transform: (T) -> U

    @inline(always) pub mutating fun next() -> U? spec { effects no_alloc, no_recursion } {
        if self.pos >= self.end || self.dataPtr == 0 { return nil }
        let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.pos as u64) }
        self.pos = self.pos +% 1
        let f: (T) -> U = self.transform
        f(v)
    }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { self.end >= self.pos ? (self.end -% self.pos) : 0 }
    @inline(always) pub fun count(where p: (U) -> bool) -> usize spec { effects no_recursion } { var it: MapToIter<T, U> = self
        var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub fun skip(_ n: usize) -> MapToIter<T, U> spec { effects no_alloc, no_recursion } { let rem: usize = self.count()
        MapToIter<T, U>(dataPtr: self.dataPtr, pos: self.pos +% (n < rem ? n : rem), end: self.end, transform: self.transform) }
    @inline(always) pub fun take(_ n: usize) -> MapToIter<T, U> spec { effects no_alloc, no_recursion } { let rem: usize = self.count()
        MapToIter<T, U>(dataPtr: self.dataPtr, pos: self.pos, end: self.pos +% (n < rem ? n : rem), transform: self.transform) }
    @inline(always) pub fun fold(init: U, _ step: (U, U) -> U) -> U spec { effects no_recursion } { var it: MapToIter<T, U> = self
        IterOps.foldAll(&it, init: init, step) }
    @inline(always) pub fun reduce(_ step: (U, U) -> U) -> U? spec { effects no_recursion } { var it: MapToIter<T, U> = self
        IterOps.reduceAll(&it, step) }
    @inline(always) pub fun sum() -> U spec { effects no_recursion } { var it: MapToIter<T, U> = self
        var acc: U = 0
        while true limit 1_048_576 { if let v = it.next() { acc = acc +% v } else { break } }
        acc }
    @inline(always) pub fun min() -> U? spec { effects no_recursion } { var it: MapToIter<T, U> = self
        if let f = it.next() { var best: U = f
            while true limit 1_048_576 { if let v = it.next() { if v < best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun max() -> U? spec { effects no_recursion } { var it: MapToIter<T, U> = self
        if let f = it.next() { var best: U = f
            while true limit 1_048_576 { if let v = it.next() { if v > best { best = v } } else { break } }
            return best }
        nil }
    @inline(always) pub fun any(_ p: (U) -> bool) -> bool spec { effects no_recursion } { var it: MapToIter<T, U> = self
        IterOps.anyMatch(&it, p) }
    @inline(always) pub fun all(_ p: (U) -> bool) -> bool spec { effects no_recursion } { var it: MapToIter<T, U> = self
        IterOps.allMatch(&it, p) }
    @inline(always) pub fun find(_ p: (U) -> bool) -> U? spec { effects no_recursion } { var it: MapToIter<T, U> = self
        IterOps.findFirst(&it, p) }
    @inline(always) pub fun firstIndex(where p: (U) -> bool) -> usize? spec { effects no_recursion } { var it: MapToIter<T, U> = self
        IterOps.indexWhere(&it, p) }
    @inline(always) pub fun contains(_ value: U) -> bool spec { effects no_recursion } { var it: MapToIter<T, U> = self
        while true limit 1_048_576 { if let v = it.next() { if v == value { return true } } else { break } }
        false }
    @inline(always) pub fun first() -> U? spec { effects no_recursion } { var it: MapToIter<T, U> = self
        it.next() }
    @inline(always) pub fun last() -> U? spec { effects no_recursion } { var it: MapToIter<T, U> = self
        IterOps.lastVal(&it) }
    @inline(always) pub fun forEach(_ body: (U) -> void) spec { effects no_recursion } { var it: MapToIter<T, U> = self
        IterOps.forEachItem(&it, body) }
}

/// Zero-allocation counting iterator (`0..<upper`) demonstrating `IteratorProtocol` + `Sequence`.
pub struct CountIterator: IteratorProtocol {
    type Element = u64
    var cursor: u64
    let upper: u64
    pub mutating fun next() -> u64? spec { effects no_alloc, no_recursion } { if self.cursor >= self.upper { return nil }
        let current: u64 = self.cursor
        self.cursor = self.cursor +% 1
        current }
}
/// Lazy integer range sequence conforming to `Sequence`.
pub struct CountSequence: Sequence, Sendable {
    type Element = u64
    type Iterator = CountIterator
    pub let limitValue: u64
    pub fun makeIterator() -> CountIterator spec { effects no_alloc, no_recursion; ensures result.cursor == 0; ensures result.upper == self.limitValue } { CountIterator(cursor: 0, upper: self.limitValue) }
}
suite "IteratorProtocol next() -> Element? & Sequence" {
    test "for-in iterates CountSequence via optional next() and handles empty sequences" {
        let seq = CountSequence(limitValue: 6)
        var sum: u64 = 0
        for v in seq limit 16 { sum = sum +% v }
        let empty = CountSequence(limitValue: 0)
        var emptyCount: u64 = 0
        for _v in empty limit 4 { emptyCount = emptyCount +% 1 }
        expect(sum == 15 && emptyCount == 0)
    }
}
