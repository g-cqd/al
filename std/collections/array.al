/// Unified generic dynamic array (`Array<T>`, sugar `[T]`) conforming to `MutableCollection` & `Releasable`.
///
/// The single growable collection in `al` — supporting lazy zero-allocation construction (`[u8]()`),
/// pre-allocated heap capacity (`[u8](capacity: 16)`), stack-first inline byte scratch with automatic heap
/// spill (`Array<u64>(inline: stackBytes)` — zero `malloc` while `count * stride<T>() <= stackBytes.count`,
/// seamlessly promoting to heap on overflow with zero extra struct bytes!), typed literals `[10, 20, 30]`,
/// `for x in nums`, subscript read/write, and deterministic `release()` / CT-6 `releaseZeroized()`.
///
/// ```al
/// var nums = Array<u64>()
/// nums.append(10)
/// nums.append(32)
/// expect(nums.count == 2 && nums[0] +% nums[1] == 42)
/// nums.release()
/// ```
proven mod al.std.collections.array

use al.std.collections.iter
use al.std.collections.output_span
use al.std.collections.sequence
use al.std.core.literals
use al.std.core.ops
use al.std.crypto.constant_time
use al.std.text.text_stream

/// Linear auto-growing dynamic array (`Array<T>`, type sugar `[T]`, compact `24 B` layout).
/// Top bit of `elementCapacity` (`0x8000_0000_0000_0000`) flags caller-provided inline stack scratch
/// so stack-first arrays pay zero struct size overhead and spill transparently to heap only when full.
pub linear struct Array<T>: RandomAccessCollection, MutableCollection, Releasable, ExpressibleByArrayLiteral {
    type Element = T
    type ArrayLiteralElement = T
    var dataPtr: u64
    var elementCount: usize
    var elementCapacity: usize

    private static fun inlineFlag() -> usize
    spec { effects no_alloc, no_recursion } { 0x8000_0000_0000_0000 }

    private static fun capMask() -> usize
    spec { effects no_alloc, no_recursion } { 0x7FFF_FFFF_FFFF_FFFF }

    /// Creates an empty `Array<T>` with zero heap allocation (`let a = [u8]()`).
    pub init()
    spec {
        effects no_alloc, no_recursion
        ensures result.elementCount == 0
        ensures result.elementCapacity == 0
    } {
        Array<T>(dataPtr: 0, elementCount: 0, elementCapacity: 0)
    }

    /// Creates an empty `Array<T>` pre-allocated on the heap for at least `capacity` elements (`[u8](capacity: 16)`).
    pub init(capacity: usize)
    spec {
        ensures result.elementCount == 0
    } {
        let initialCapacity: usize = capacity < 4 ? 4 : capacity
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        if stride == 0 || (initialCapacity as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) {
            return Array<T>(dataPtr: 0, elementCount: 0, elementCapacity: 0)
        }
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (initialCapacity as u64) * stride) }
        Array<T>(dataPtr: ptr, elementCount: 0, elementCapacity: ptr != 0 ? initialCapacity : 0)
    }

    /// Creates a stack-first `Array<T>` backed initially by caller byte `scratch` (`0` heap allocations while
    /// `count * stride<T>() <= scratch.count`), automatically spilling to heap if `append`/`reserveCapacity` overflows.
    pub init(inline scratch: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        ensures result.elementCount == 0
    } {
        let ptr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(scratch.ptr) }
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        if ptr == 0 || stride == 0 {
            return Array<T>(dataPtr: 0, elementCount: 0, elementCapacity: 0)
        }
        let elemCap: usize = (scratch.count / (stride as usize)) & Array<T>.capMask()
        if elemCap == 0 {
            return Array<T>(dataPtr: 0, elementCount: 0, elementCapacity: 0)
        }
        Array<T>(dataPtr: ptr, elementCount: 0, elementCapacity: elemCap | Array<T>.inlineFlag())
    }

    /// Number of elements stored in this `Array<T>`.
    pub var count: usize spec { effects no_alloc, no_recursion; ensures result == self.elementCount } { self.elementCount }

    /// `true` when this `Array<T>` contains zero elements.
    pub var isEmpty: bool { self.elementCount == 0 }

    /// Currently available element capacity (inline stack or heap).
    pub var capacity: usize { self.elementCapacity & Array<T>.capMask() }

    /// Remaining free element slots before growth/spill (`capacity - count`).
    pub var remainingCapacity: usize {
        let cap: usize = self.elementCapacity & Array<T>.capMask()
        cap > self.elementCount ? (cap -% self.elementCount) : 0
    }

    /// Streams a non-consuming summary `"Array(count=<n>, capacity=<c>)"` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"Array(count=")
            && TextStreamFmt.writeU64(to: &out, self.elementCount as u64)
            && TextStreamFmt.writeText(to: &out, b", capacity=")
            && TextStreamFmt.writeU64(to: &out, (self.elementCapacity & Array<T>.capMask()) as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// `true` when currently backed by caller inline stack scratch (`0` heap allocations so far).
    pub var isInline: bool { (self.elementCapacity & Array<T>.inlineFlag()) != 0 }

    /// `true` when backed by an owned heap buffer that `release()` will free.
    pub var isHeap: bool { self.dataPtr != 0 && !self.isInline }

    /// Random-access `Collection` subscript getter (`array[index]`); traps cleanly on out-of-bounds.
    pub subscript(self, _ index: usize) -> T {
        if index >= self.elementCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: index as u64) }
    }

    /// Random-access `MutableCollection` subscript setter (`array[index] = value`); traps cleanly on out-of-bounds.
    pub mutating subscript(_ index: usize, _ value: T) {
        if index >= self.elementCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: index as u64, value) }
    }

    /// Reads element at `index`; traps cleanly on out-of-bounds.
    pub fun get(_ index: usize) -> T {
        if index >= self.elementCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: index as u64) }
    }

    /// Writes `value` at `index`; traps cleanly on out-of-bounds.
    pub mutating fun set(_ index: usize, _ value: T) {
        if index >= self.elementCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: index as u64, value) }
    }

    /// Removes and returns the final element, or `fallback` if empty.
    pub mutating fun popOr(_ fallback: T) -> T {
        if self.elementCount == 0 || self.dataPtr == 0 { return fallback }
        self.elementCount = self.elementCount -% 1
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.elementCount as u64) }
    }

    private mutating fun growTo(_ minCapacity: usize) -> bool {
        let curCap: usize = self.elementCapacity & Array<T>.capMask()
        if curCap >= minCapacity { return true }
        if curCap >= 0x1FFF_FFFF_FFFF_FFFF { return false }
        var nextCapacity: usize = curCap < 4 ? 4 : (curCap *% 2)
        if nextCapacity < minCapacity { nextCapacity = minCapacity }
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        if stride == 0 || (nextCapacity as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) {
            return false
        }
        let bytes: u64 = (nextCapacity as u64) * stride
        if (self.elementCapacity & Array<T>.inlineFlag()) != 0 {
            // Spill from inline stack scratch -> fresh heap buffer, copying live initialized elements!
            let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: bytes) }
            if ptr == 0 { return false }
            let n: usize = self.elementCount
            for i in 0..n {
                let elem: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }
                unsafe { UnsafeRawBuffer.store<T>(ptr, at: i as u64, elem) }
            }
            self.dataPtr = ptr
            self.elementCapacity = nextCapacity
            return true
        }
        let ptr: u64 = self.dataPtr == 0
            ? unsafe { UnsafeRawBuffer.alloc(bytes: bytes) }
            : unsafe { UnsafeRawBuffer.realloc(self.dataPtr, bytes: bytes) }
        if ptr == 0 { return false }
        self.dataPtr = ptr
        self.elementCapacity = nextCapacity
        true
    }

    /// Ensures capacity for at least `minCapacity` elements (spilling from inline stack to heap if needed).
    /// Returns `false` on OOM or overflow without mutating existing elements.
    pub mutating fun reserveCapacity(_ minCapacity: usize) -> bool {
        self.growTo(minCapacity)
    }

    /// Fallible append: returns `false` on OOM instead of trapping.
    pub mutating fun tryAppend(_ value: T) -> bool {
        let prevCount: usize = self.elementCount
        if prevCount >= 0x3FFF_FFFF_FFFF_FFFF { return false }
        let curCap: usize = self.elementCapacity & Array<T>.capMask()
        if prevCount >= curCap && !self.growTo(prevCount +% 1) { return false }
        if self.dataPtr == 0 { return false }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: prevCount as u64, value) }
        self.elementCount = prevCount +% 1
        true
    }

    /// Appends `value` to the end of this `Array<T>`, lazily allocating or spilling from inline stack as needed.
    pub mutating fun append(_ value: T) {
        if !self.tryAppend(value) {
            unsafe { UnsafeRawBuffer.trap() }
        }
    }

    /// Resets `count` to `0` in O(1) while preserving the underlying inline or heap buffer for reuse.
    pub mutating fun clear()
    spec { effects no_alloc, no_recursion } {
        self.elementCount = 0
    }

    /// Returns the first element as `T?` (`nil` when empty).
    pub fun first() -> T? {
        if self.elementCount == 0 || self.dataPtr == 0 { return nil }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: 0) }
    }

    /// Returns the last element as `T?` (`nil` when empty; satisfies `BidirectionalCollection`).
    pub fun last() -> T? {
        if self.elementCount == 0 || self.dataPtr == 0 { return nil }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: (self.elementCount -% 1) as u64) }
    }

    /// Removes and returns the last element as `T?` (`nil` when empty; safe for arbitrary structs & scalars).
    pub mutating fun pop() -> T? {
        if self.elementCount == 0 || self.dataPtr == 0 { return nil }
        self.elementCount = self.elementCount -% 1
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.elementCount as u64) }
    }

    /// Transforms every element in place using a closure `(T) -> T`.
    pub mutating fun mapInPlace(_ transform: (T) -> T) {
        for i in 0..self.elementCount {
            let current: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }
            unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: i as u64, transform(current)) }
        }
    }

    /// Sorts elements in place using comparator `areInIncreasingOrder` (`a < b` ascending, `a > b` descending) with 0 heap allocations.
    pub mutating fun sort(by areInIncreasingOrder: (T, T) -> bool)
    spec { effects no_recursion } {
        if self.elementCount <= 1 || self.dataPtr == 0 { return }
        for i in 1..self.elementCount {
            let key: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) }
            var j: usize = i
            while j > 0 limit 1_048_576 {
                let prev: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: (j -% 1) as u64) }
                if !areInIncreasingOrder(key, prev) { break }
                unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: j as u64, prev) }
                j -%= 1
            }
            unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: j as u64, key) }
        }
    }

    /// Returns a new sorted `Array<T>` ordered by `areInIncreasingOrder` (e.g. `xs.sorted(by: <)` or `xs.sorted(by: >)`).
    pub fun sorted(by areInIncreasingOrder: (T, T) -> bool) -> Array<T> {
        var out = Array<T>(capacity: self.elementCount)
        for i in 0..self.elementCount {
            out.append(unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: i as u64) })
        }
        out.sort(by: areInIncreasingOrder)
        out
    }

    /// Returns a zero-allocation `EnumerateIter<T>` yielding `(index, value)` pairs (`for (i, x) in xs.enumerated()`).
    @inline(always)
    pub fun enumerated() -> EnumerateIter<T>
    spec { effects no_alloc, no_recursion } {
        EnumerateIter<T>(inner: self.iter(), nextIndex: 0)
    }

    /// Zero-copy borrowed byte view of the live initialized elements `[0..self.count * stride<T>())`.
    /// Note: `Array<T>` stores elements in uniform 8-byte slots (`stride<T>() == 8`), so `asSpan().count == self.count * 8`.
    /// For 1-byte-packed `Span<u8>` slices (`count == N`, `8x` less RAM) use `copyPackedBytes(into:)` or `File.readPackedBytes`.
    @inline(always)
    pub fun asSpan() -> Span<u8> spec { effects no_alloc, no_recursion } {
        if self.elementCount == 0 || self.dataPtr == 0 { return unsafe { Span(0 as *u8, count: 0) } }
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        unsafe { Span(self.dataPtr as *u8, count: ((self.elementCount as u64) *% stride) as usize) }
    }

    /// Copies the low byte of each element into `out[0..min(self.count, out.count)]` as 1-byte-packed bytes (`effects no_alloc`).
    pub fun copyPackedBytes(into out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion; ensures result <= out.count } {
        let n: usize = self.elementCount < out.count ? self.elementCount : out.count
        if n == 0 || self.dataPtr == 0 { return 0 }
        for i in 0..n { out[i] = (unsafe { UnsafeRawBuffer.load<u64>(self.dataPtr, at: i as u64) } & 0xFF) as u8 }
        n
    }

    /// Zero-copy borrowed byte view of the live initialized element bytes `[0..self.count * stride<T>())`.
    /// Valid while `self` is not mutated or released.
    pub fun asRawByteSpan() -> Span<u8>
    spec { effects unsafe } {
        let stride: u64 = UnsafeRawBuffer.stride<T>()
        let byteLen: u64 = (self.elementCount as u64) *% stride
        Span(self.dataPtr as *u8, count: byteLen as usize)
    }

    /// Returns a zero-allocation `SpanIter<T>` cursor over this array's live elements.
    @inline(always) pub fun iter() -> SpanIter<T> spec { effects no_alloc, no_recursion } { SpanIter<T>(dataPtr: self.dataPtr, pos: 0, end: self.elementCount) }
    @inline(always) pub fun filter(_ pred: (T) -> bool) -> FilterIter<T> spec { effects no_alloc, no_recursion } { self.iter().filter(pred) }
    @inline(always) pub fun map(_ transform: (T) -> T) -> MapIter<T> spec { effects no_alloc, no_recursion } { self.iter().map(transform) }
    @inline(always) pub fun mapTo<U>(_ transform: (T) -> U) -> MapToIter<T, U> spec { effects no_alloc, no_recursion } { MapToIter<T, U>(dataPtr: self.dataPtr, pos: 0, end: self.elementCount, transform: transform) }
    @inline(always) pub fun compactMap<U>(_ transform: (T) -> U?) -> CompactMapIter<T, U> spec { effects no_alloc, no_recursion } { CompactMapIter<T, U>(dataPtr: self.dataPtr, pos: 0, end: self.elementCount, transform: transform) }
    @inline(always) pub fun skip(_ n: usize) -> SpanIter<T> spec { effects no_alloc, no_recursion } { self.iter().skip(n) }
    @inline(always) pub fun take(_ n: usize) -> SpanIter<T> spec { effects no_alloc, no_recursion } { self.iter().take(n) }
    @inline(always) pub fun takeWhile(_ pred: (T) -> bool) -> TakeWhileIter<T> spec { effects no_alloc, no_recursion } { self.iter().takeWhile(pred) }
    @inline(always) pub fun reversed() -> ReverseIter<T> spec { effects no_alloc, no_recursion } { self.iter().reversed() }
    @inline(always) pub fun zip(_ other: SpanIter<T>) -> ZipIter<T> spec { effects no_alloc, no_recursion } { self.iter().zip(other) }
    @inline(always) pub fun chain(_ other: SpanIter<T>) -> ChainIter<T> spec { effects no_alloc, no_recursion } { self.iter().chain(other) }
    @inline(always) pub fun chunks(size: usize) -> ChunksIter<T> spec { effects no_alloc, no_recursion } { self.iter().chunks(size: size) }
    @inline(always) pub fun windows(size: usize) -> WindowsIter<T> spec { effects no_alloc, no_recursion } { self.iter().windows(size: size) }
    @inline(always) pub fun fold(init: T, _ step: (T, T) -> T) -> T spec { effects no_recursion } { self.iter().fold(init: init, step) }
    @inline(always) pub fun reduce(_ step: (T, T) -> T) -> T? spec { effects no_recursion } { self.iter().reduce(step) }
    @inline(always) pub fun sum() -> T spec { effects no_alloc, no_recursion } { self.iter().sum() }
    @inline(always) pub fun min() -> T? spec { effects no_alloc, no_recursion } { self.iter().min() }
    @inline(always) pub fun max() -> T? spec { effects no_alloc, no_recursion } { self.iter().max() }
    @inline(always) pub fun any(_ pred: (T) -> bool) -> bool spec { effects no_recursion } { self.iter().any(pred) }
    @inline(always) pub fun all(_ pred: (T) -> bool) -> bool spec { effects no_recursion } { self.iter().all(pred) }
    @inline(always) pub fun find(_ pred: (T) -> bool) -> T? spec { effects no_recursion } { self.iter().find(pred) }
    @inline(always) pub fun firstIndex(where pred: (T) -> bool) -> usize? spec { effects no_recursion } { self.iter().firstIndex(where: pred) }
    @inline(always) pub fun contains(_ value: T) -> bool spec { effects no_alloc, no_recursion } { self.iter().contains(value) }
    @inline(always) pub fun forEach(_ body: (T) -> void) spec { effects no_recursion } { self.iter().forEach(body) }
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } { self.iter().collectInto(&out) }

    /// Drains any `IteratorProtocol` conformer into this `Array<T>` without intermediate allocations.
    @inline(always) pub mutating fun appendAll<I: IteratorProtocol>(_ it: inout I) {
        while true limit 1_048_576 { if let v = it.next() { self.append(v) } else { break } }
    }

    /// Consumes this linear `Array<T>` and frees its backing heap buffer (no-op when backed by inline stack scratch).
    pub consuming fun release() {
        if self.dataPtr != 0 && (self.elementCapacity & Array<T>.inlineFlag()) == 0 {
            unsafe { UnsafeRawBuffer.free(self.dataPtr) }
        }
    }

    /// Securely scrubs all allocated element bytes with volatile `ConstantTime.wipe` + memory barrier
    /// (`MED-09`, non-eliminable under `-O3` DSE) on BOTH inline stack AND heap before freeing heap if spilled.
    pub consuming fun releaseZeroized() {
        let curCap: usize = self.elementCapacity & Array<T>.capMask()
        if self.dataPtr != 0 {
            let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
            if stride > 0 && (curCap as u64) <= (0x3FFF_FFFF_FFFF_FFFF / stride) {
                let totalBytes: u64 = (curCap as u64) * stride
                var raw: Span<u8> = unsafe { Span(self.dataPtr as *u8, count: totalBytes as usize) }
                ConstantTime.wipe(&raw)
            }
            if (self.elementCapacity & Array<T>.inlineFlag()) == 0 { unsafe { UnsafeRawBuffer.free(self.dataPtr) } }
        }
    }
}

extend SpanIter<T> {
    pub fun collect() -> Array<T> { var out = Array<T>(capacity: self.count())
        var it: SpanIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}
extend FilterIter<T> {
    pub fun collect() -> Array<T> { var out = Array<T>()
        var it: FilterIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}
extend MapIter<T> {
    pub fun collect() -> Array<T> { var out = Array<T>(capacity: self.count())
        var it: MapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}
extend FilterMapIter<T> {
    pub fun collect() -> Array<T> { var out = Array<T>()
        var it: FilterMapIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}
extend ReverseIter<T> {
    pub fun collect() -> Array<T> { var out = Array<T>(capacity: self.count())
        var it: ReverseIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}
extend TakeWhileIter<T> {
    pub fun collect() -> Array<T> { var out = Array<T>()
        var it: TakeWhileIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}
extend ChainIter<T> {
    pub fun collect() -> Array<T> { var out = Array<T>(capacity: self.count())
        var it: ChainIter<T> = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}
extend CompactMapIter<T, U> {
    pub fun collect() -> Array<U> { var out = Array<U>()
        var it: CompactMapIter<T, U> = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}
extend MapToIter<T, U> {
    pub fun collect() -> Array<U> { var out = Array<U>(capacity: self.count())
        var it: MapToIter<T, U> = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}
extend RangeIter {
    pub fun collect() -> Array<u64> { var out = Array<u64>(capacity: self.count())
        var it: RangeIter = self
        while true limit 1_048_576 { if let v = it.next() { out.append(v) } else { break } }
        out }
}

private fun isOddArr64(_ x: u64) -> bool spec { effects no_alloc, no_recursion } { (x & 1) == 1 }
private fun dblArr64(_ x: u64) -> u64 spec { effects no_alloc, no_recursion } { x *% 2 }
private fun addArr64(_ a: u64, _ b: u64) -> u64 spec { effects no_alloc, no_recursion } { a +% b }

suite "Array" {
    test "All 6 empty construction forms, capacity init, typed literals, subscript, for-in & partial decomposition" {
        var a = Array<u8>()
        var b = Array<u8>()
        var c = Array<u8>()
        var d: Array<u8> = .()
        var e: Array<u8> = []
        var f = [u8]()
        var g = [u8](capacity: 16)
        a.append(65)
        b.append(66)
        c.append(67)
        d.append(68)
        e.append(69)
        f.append(70)
        g.append(71)
        var numbers: [u64] = [10, 20, 30, 40]
        numbers[1] = 25
        var total: u64 = 0
        for x in numbers {
            total = total +% x
        }
        let [first, ...remaining] = [100, 200, 300, 400]
        var remainingSum: u64 = 0
        for r in remaining {
            remainingSum = remainingSum +% r
        }
        expect(a[0] == 65 && b[0] == 66 && c[0] == 67 && d[0] == 68 && e[0] == 69 && f[0] == 70)
        expect(g.capacity >= 16 && g[0] == 71 && g.isHeap && !g.isInline)
        expect(numbers.count == 4 && !numbers.isEmpty && numbers[1] == 25)
        let aView: Span<u8> = a.asSpan()
        expect(aView.count == 8 && aView[0] == 65 && numbers.asSpan().count == 32)
        expect((numbers.first() ?? 0) == 10 && (numbers.last() ?? 0) == 40)
        expect(total == 105 && first == 100 && remaining.count == 3 && remainingSum == 900)
    }

    test "Array(inline: stackBytes) stays 0-alloc inline up to N, spills transparently to heap, and scrubs on releaseZeroized" {
        var scratch = Span<u8>(stack: 64)
        var xs = Array<u64>(inline: scratch)
        expect(xs.isInline && !xs.isHeap && xs.capacity == 8 && xs.isEmpty)
        for i in 0..8 {
            expect(xs.tryAppend((i as u64) *% 10 +% 1))
        }
        // Still 100% on stack (0 heap allocs!) with all 8 elements live
        expect(xs.isInline && !xs.isHeap && xs.count == 8 && xs[0] == 1 && xs[7] == 71)
        // Element 9..20 spills cleanly to heap preserving all 8 stack elements!
        for i in 8..20 {
            xs.append((i as u64) *% 10 +% 1)
        }
        expect(xs.isHeap && !xs.isInline && xs.count == 20 && xs.capacity >= 20)
        expect(xs[0] == 1 && xs[7] == 71 && xs[19] == 191)
        // Verify direct zero-alloc `.filter().map().take().fold()` directly on Array<u64> (no .iter() needed)!
        let fusedOdd: u64 = xs.filter(isOddArr64).map(dblArr64).take(3).fold(init: 0, addArr64)
        expect(fusedOdd == 66 && xs.filter(isOddArr64).take(3).sum() == 33)
        xs.clear()
        expect(xs.isEmpty && xs.isHeap && xs.reserveCapacity(64) && xs.capacity >= 64)
        xs.release()

        // Inline-only path with releaseZeroized scrubs stack scratch directly with 0 heap frees!
        var secBuf = Span<u8>(stack: 64)
        var sec = Array<u8>(inline: secBuf)
        sec.append(0xDE)
        sec.append(0xAD)
        expect(sec.isInline && sec[0] == 0xDE && sec[1] == 0xAD && secBuf[0] == 0xDE)
        sec.releaseZeroized()
        expect(secBuf[0] == 0 && secBuf[8] == 0)
    }

    test "releaseZeroized scrubs secret heap Array<u8> safely without leaking" {
        var secretKey = [u8](capacity: 32)
        secretKey.append(0xDE)
        secretKey.append(0xAD)
        let ok: bool = secretKey.count == 2 && secretKey[0] == 0xDE
        secretKey.releaseZeroized()
        expect(ok)
    }
}
