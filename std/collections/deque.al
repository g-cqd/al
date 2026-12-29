/// Cache-friendly power-of-2 circular-buffer double-ended queue (`Deque<T>`).
///
/// Provides amortized `O(1)` `pushFront`, `pushBack`, `popFront`, `popBack`, and `O(1)`
/// random-access indexing (`deque[i]`) using branch-free power-of-2 bitmasking (`RingMath`)
/// with automatic geometric growth and RAII linear cleanup (`Releasable`).
///
/// ```al
/// var dq = Deque<u64>()
/// dq.pushBack(20)
/// dq.pushFront(10)
/// expect(dq.count == 2 && dq.popFrontOr(0) == 10 && dq.popBackOr(0) == 20)
/// dq.release()
/// ```
proven mod al.std.collections.deque

use al.std.collections.iter
use al.std.collections.ring
use al.std.collections.sequence
use al.std.core.ops
use al.std.core.protocols
use al.std.text.text_stream

/// Linear heap-backed power-of-2 ring-buffer double-ended queue (`Deque<T>`) conforming to
/// `RandomAccessCollection`, `BidirectionalCollection`, `MutableCollection`, and `Releasable`.
pub linear struct Deque<T>: RandomAccessCollection, MutableCollection, Releasable {
    type Element = T
    var dataPtr: u64
    var headIndex: usize
    var elementCount: usize
    var elementCapacity: usize

    /// Creates an empty `Deque<T>` with zero heap allocation.
    pub init()
    spec {
        ensures result.elementCount == 0
        ensures result.elementCapacity == 0
    } {
        Deque<T>(dataPtr: 0, headIndex: 0, elementCount: 0, elementCapacity: 0)
    }

    private static fun nextPow2(_ n: usize) -> usize {
        var cap: usize = 4
        while cap < n && cap < 0x1000_0000_0000_0000 limit 60 {
            cap = cap *% 2
        }
        cap
    }

    /// Creates an empty `Deque<T>` pre-allocated to a power-of-2 capacity `>= capacity`.
    pub init(capacity: usize)
    spec { ensures result.elementCount == 0 } {
        let cap: usize = Deque<T>.nextPow2(capacity < 4 ? 4 : capacity)
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        if stride == 0 || (cap as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) {
            return Deque<T>(dataPtr: 0, headIndex: 0, elementCount: 0, elementCapacity: 0)
        }
        let ptr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (cap as u64) * stride) }
        Deque<T>(dataPtr: ptr, headIndex: 0, elementCount: 0, elementCapacity: ptr != 0 ? cap : 0)
    }

    /// Number of elements currently stored in the deque.
    pub var count: usize { self.elementCount }

    /// `true` when the deque contains zero elements.
    pub var isEmpty: bool { self.elementCount == 0 }

    /// `true` when the deque has reached its current allocated slot capacity (`count == capacity && capacity > 0`).
    pub var isFull: bool { self.elementCapacity > 0 && self.elementCount >= self.elementCapacity }

    /// Current power-of-2 slot capacity.
    pub var capacity: usize { self.elementCapacity }

    /// Remaining free slots before the next power-of-2 geometric growth.
    pub var remainingCapacity: usize { self.elementCapacity > self.elementCount ? (self.elementCapacity -% self.elementCount) : 0 }

    private fun physicalSlot(_ logicalIndex: usize) -> usize {
        (self.headIndex +% logicalIndex) & (self.elementCapacity -% 1)
    }

    /// Random-access getter (`deque[i]`); traps cleanly on out-of-bounds.
    pub subscript(self, _ index: usize) -> T {
        if index >= self.elementCount || self.dataPtr == 0 || self.elementCapacity == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        let slot: usize = self.physicalSlot(index)
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: slot as u64) }
    }

    /// Random-access setter (`deque[i] = value`); traps cleanly on out-of-bounds.
    pub mutating subscript(_ index: usize, _ value: T) {
        if index >= self.elementCount || self.dataPtr == 0 || self.elementCapacity == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        let slot: usize = self.physicalSlot(index)
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: slot as u64, value) }
    }

    private mutating fun grow() {
        if self.elementCapacity >= 0x1000_0000_0000_0000 {
            return
        }
        let nextCap: usize = self.elementCapacity < 4 ? 4 : (self.elementCapacity *% 2)
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        if stride == 0 || (nextCap as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) {
            return
        }
        let newPtr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (nextCap as u64) * stride) }
        if newPtr == 0 {
            return
        }
        let oldMask: usize = self.elementCapacity > 0 ? (self.elementCapacity -% 1) : 0
        for i in 0..self.elementCount {
            let srcSlot: usize = (self.headIndex +% i) & oldMask
            let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: srcSlot as u64) }
            unsafe { UnsafeRawBuffer.store<T>(newPtr, at: i as u64, v) }
        }
        if self.dataPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.dataPtr) }
        }
        self.dataPtr = newPtr
        self.headIndex = 0
        self.elementCapacity = nextCap
    }

    /// Appends `value` to the back of the deque in amortized `O(1)`.
    pub mutating fun pushBack(_ value: T) {
        if self.elementCount >= self.elementCapacity {
            self.grow()
        }
        guard self.elementCount < self.elementCapacity && self.dataPtr != 0 else {
            return
        }
        let slot: usize = self.physicalSlot(self.elementCount)
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: slot as u64, value) }
        self.elementCount +%= 1
    }

    /// Prepends `value` to the front of the deque in amortized `O(1)`.
    pub mutating fun pushFront(_ value: T) {
        if self.elementCount >= self.elementCapacity {
            self.grow()
        }
        guard self.elementCount < self.elementCapacity && self.dataPtr != 0 else {
            return
        }
        self.headIndex = (self.headIndex -% 1) & (self.elementCapacity -% 1)
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: self.headIndex as u64, value) }
        self.elementCount +%= 1
    }

    /// Removes and returns the front element, or `fallback` if empty.
    pub mutating fun popFrontOr(_ fallback: T) -> T {
        guard self.elementCount > 0 && self.dataPtr != 0 else {
            return fallback
        }
        let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.headIndex as u64) }
        self.headIndex = (self.headIndex +% 1) & (self.elementCapacity -% 1)
        self.elementCount -%= 1
        v
    }

    /// Removes and returns the back element, or `fallback` if empty.
    pub mutating fun popBackOr(_ fallback: T) -> T {
        guard self.elementCount > 0 && self.dataPtr != 0 else {
            return fallback
        }
        self.elementCount -%= 1
        let slot: usize = self.physicalSlot(self.elementCount)
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: slot as u64) }
    }

    /// Peeks the front element as `T?` (`nil` when empty).
    pub fun first() -> T? {
        if self.elementCount == 0 || self.dataPtr == 0 {
            return nil
        }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.headIndex as u64) }
    }

    /// Peeks the back element as `T?` (`nil` when empty; satisfies `BidirectionalCollection`).
    pub fun last() -> T? {
        if self.elementCount == 0 || self.dataPtr == 0 {
            return nil
        }
        let slot: usize = self.physicalSlot(self.elementCount -% 1)
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: slot as u64) }
    }

    /// Peeks the front element as `T?` (`nil` when empty).
    pub fun peekFirst() -> T? { self.first() }

    /// Peeks the back element as `T?` (`nil` when empty).
    pub fun peekLast() -> T? { self.last() }

    /// Streams a compact summary `"Deque(count=<n>, capacity=<c>)"` into any `TextOutputStream` (`0` allocs on `TextSpanSink`).
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b"Deque(count=")
            && TextStreamFmt.writeU64(to: &out, self.elementCount as u64)
            && TextStreamFmt.writeText(to: &out, b", capacity=")
            && TextStreamFmt.writeU64(to: &out, self.elementCapacity as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Peeks the front element, or `fallback` if empty.
    pub fun firstOr(_ fallback: T) -> T {
        if self.elementCount == 0 || self.dataPtr == 0 {
            return fallback
        }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.headIndex as u64) }
    }

    /// Peeks the back element, or `fallback` if empty.
    pub fun lastOr(_ fallback: T) -> T {
        if self.elementCount == 0 || self.dataPtr == 0 {
            return fallback
        }
        let slot: usize = self.physicalSlot(self.elementCount -% 1)
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: slot as u64) }
    }

    /// Clears all elements in `O(1)` while retaining allocated ring capacity.
    pub mutating fun clear()
    spec { ensures self.elementCount == 0 } {
        self.headIndex = 0
        self.elementCount = 0
    }

    /// Returns a zero-allocation `SpanIter<T>` cursor over this deque's contiguous elements.
    /// When the ring buffer wraps across its physical end boundary, rotates elements to `headIndex == 0`
    /// in place via `makeContiguous()` before returning `SpanIter<T>`.
    pub mutating fun iter() -> SpanIter<T> {
        if self.elementCount == 0 || self.dataPtr == 0 {
            return SpanIter<T>(dataPtr: 0, pos: 0, end: 0)
        }
        if self.headIndex +% self.elementCount > self.elementCapacity {
            self.makeContiguous()
        }
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        let basePtr: u64 = self.dataPtr +% ((self.headIndex as u64) *% stride)
        SpanIter<T>(dataPtr: basePtr, pos: 0, end: self.elementCount)
    }

    private mutating fun makeContiguous() {
        if self.headIndex == 0 || self.elementCount == 0 || self.dataPtr == 0 { return }
        let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        if stride == 0 || (self.elementCapacity as u64) > (0x3FFF_FFFF_FFFF_FFFF / stride) { return }
        let newPtr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: (self.elementCapacity as u64) * stride) }
        if newPtr == 0 { return }
        let mask: usize = self.elementCapacity -% 1
        for i in 0..self.elementCount {
            let srcSlot: usize = (self.headIndex +% i) & mask
            let v: T = unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: srcSlot as u64) }
            unsafe { UnsafeRawBuffer.store<T>(newPtr, at: i as u64, v) }
        }
        unsafe { UnsafeRawBuffer.free(self.dataPtr) }
        self.dataPtr = newPtr
        self.headIndex = 0
    }

    /// Consumes this linear `Deque<T>` and frees its backing ring buffer (`Releasable`).
    pub consuming fun release() {
        if self.dataPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.dataPtr) }
        }
    }
}

test "Deque pushFront/pushBack, wraparound growth, subscript & popFront/popBack work accurately" {
    var dq = Deque<u64>()
    expect(dq.isEmpty && dq.count == 0)
    dq.pushBack(10)
    dq.pushBack(20)
    dq.pushFront(5)
    dq.pushFront(1)
    expect(dq.count == 4 && dq.firstOr(0) == 1 && dq.lastOr(0) == 20)
    expect((dq.first() ?? 0) == 1 && (dq.last() ?? 0) == 20)
    expect(dq[0] == 1 && dq[1] == 5 && dq[2] == 10 && dq[3] == 20)
    // Trigger wraparound growth across power-of-2 boundary (4 -> 8 -> 16)
    for k in 0..10 {
        dq.pushFront(100 +% (k as u64))
        dq.pushBack(200 +% (k as u64))
    }
    expect(dq.count == 24 && RingMath.isPowerOfTwo(dq.capacity))
    expect(dq.popFrontOr(0) == 109)
    expect(dq.popBackOr(0) == 209)
    dq[0] = 777
    expect(dq[0] == 777 && dq.firstOr(0) == 777)
    let dqSum: u64 = dq.iter().take(3).fold(init: 0, +%)
    expect(dqSum == 777 +% 107 +% 106)
    dq.clear()
    expect(dq.isEmpty && dq.popFrontOr(99) == 99 && dq.popBackOr(88) == 88)
    dq.release()
}
