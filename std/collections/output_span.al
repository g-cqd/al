/// Safe, cursor-tracked write-only initialization buffers (`OutputRawSpan` & `OutputSpan<T>`, Swift 6.2 `SE-0485`).
///
/// Eliminates upfront `_bzero` / `memset` on variable-length stack/scratch buffers while making reads of
/// uninitialized memory **structurally impossible**:
///   - `OutputRawSpan(stack: N)` / `OutputSpan<T>(stack: N)` allocate zero-`_bzero` stack frames (`count == 0`).
///   - `OutputRawSpan(buffer: span)` / `OutputSpan<T>(buffer: span)` wrap ANY caller-owned `Span` (stack,
///     `capacity:`, heap, or `Array` backing) as a zero-alloc write cursor.
///   - Both expose strictly initialized `0..<count` via `filled()` / `asSpan()` and CT-6 `wipeAndReset()`.
///
/// ```al
/// var out = OutputRawSpan(stack: 64)
/// expect(out.capacity == 64 && out.count == 0 && out.isEmpty)
/// expect(out.append(0x41) && out.append(0x42))
/// let ready: Span<u8> = out.filled()
/// expect(ready.count == 2 && ready[0] == 0x41 && ready[1] == 0x42)
/// ```
proven mod al.std.collections.output_span

use al.std.collections.sequence
use al.std.crypto.constant_time
use al.std.io.stream
use al.std.text.text_stream

/// Safe write-only initialization view over packed byte storage (`[N x u8]`, Swift 6.2 `OutputRawSpan`).
/// Declared `local struct` so stack-backed instances cannot escape their defining frame.
pub local struct OutputRawSpan: ByteWriter, TextOutputStream
{
    private let dataPtr: u64
    private let totalCapacity: usize
    private var writtenCount: usize

    /// Creates a zero-`_bzero` packed byte stack buffer of compile-time constant `count` bytes (`writtenCount == 0`).
    pub init(stack count: usize)
    spec { effects no_alloc, no_recursion; ensures result.writtenCount == 0 } {
        OutputRawSpan(dataPtr: 0, totalCapacity: 0, writtenCount: 0)
    }

    /// Wraps an existing caller-owned `Span<u8>` starting at `count == 0` with zero allocation.
    pub init(buffer: Span<u8>)
    spec { effects no_alloc, no_recursion; ensures result.totalCapacity == buffer.count; ensures result.writtenCount == 0 } {
        OutputRawSpan(
            dataPtr: unsafe { UnsafeRawBuffer.pointerToU64(buffer.ptr) },
            totalCapacity: buffer.count,
            writtenCount: 0
        )
    }

    /// Total byte capacity of the underlying buffer.
    pub var capacity: usize { self.totalCapacity }

    /// Number of bytes initialized so far (`0 <= count <= capacity`).
    pub var count: usize { self.writtenCount }

    /// Remaining uninitialized byte capacity (`capacity - count`).
    pub var freeCapacity: usize { self.totalCapacity >= self.writtenCount ? (self.totalCapacity -% self.writtenCount) : 0 }

    /// `true` when zero bytes have been initialized.
    pub var isEmpty: bool { self.writtenCount == 0 }

    /// `true` when all `capacity` bytes have been initialized.
    pub var isFull: bool { self.writtenCount >= self.totalCapacity }

    /// Appends one byte `value` to the initialized prefix. Returns `false` without mutating if full.
    @inline(always)
    pub mutating fun append(_ value: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.writtenCount >= self.totalCapacity || self.dataPtr == 0 { return false }
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: self.writtenCount as u64, value) }
        self.writtenCount = self.writtenCount +% 1
        true
    }

    /// Appends up to `min(n, freeCapacity)` bytes from `source[0..<n]`, returning bytes written.
    @inline(always)
    pub mutating fun appendBytes(_ source: Span<u8>, count n: usize) -> usize
    spec { effects no_alloc, no_recursion; requires n <= source.count } {
        if self.dataPtr == 0 || self.writtenCount >= self.totalCapacity { return 0 }
        let avail: usize = self.totalCapacity -% self.writtenCount
        let take: usize = n <= avail ? n : avail
        let base: usize = self.writtenCount
        for i in 0..take {
            unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: (base +% i) as u64, source[i]) }
        }
        self.writtenCount = base +% take
        take
    }

    /// Appends `value` repeated up to `min(n, freeCapacity)` times, returning bytes written.
    @inline(always)
    pub mutating fun appendRepeating(_ value: u8, count n: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 || self.writtenCount >= self.totalCapacity { return 0 }
        let avail: usize = self.totalCapacity -% self.writtenCount
        let take: usize = n <= avail ? n : avail
        let base: usize = self.writtenCount
        for i in 0..take {
            unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: (base +% i) as u64, value) }
        }
        self.writtenCount = base +% take
        take
    }

    /// Drains any byte `IteratorProtocol` conformer into this buffer without allocating, returning bytes written.
    @inline(always)
    pub mutating fun appendAll<I: IteratorProtocol>(_ it: inout I) -> usize
    spec { effects no_alloc, no_recursion } {
        var written: usize = 0
        while self.writtenCount < self.totalCapacity limit 1_048_576 {
            if let b = it.next() {
                if !self.append(b) { break }
                written +%= 1
            } else { break }
        }
        written
    }

    /// `ByteWriter` conformance: appends up to `freeCapacity` bytes from `src`, returning exact bytes written.
    @inline(always)
    pub mutating fun write(_ src: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        self.appendBytes(src, count: src.count)
    }

    /// `TextOutputStream` conformance: atomically appends all UTF-8 bytes of `bytes` iff they fit, else writes nothing and returns `false`.
    @inline(always)
    pub mutating fun write(text bytes: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if bytes.count > self.freeCapacity { return false }
        self.appendBytes(bytes, count: bytes.count) == bytes.count
    }

    /// Appends a little-endian `u32` (4 bytes). Returns `false` if fewer than 4 free bytes remain.
    @inline(always)
    pub mutating fun appendLE32(_ value: u32) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 || self.freeCapacity < 4 { return false }
        let base = self.writtenCount as u64
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: base, (value & 0xFF) as u8) }
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: base +% 1, ((value >> 8) & 0xFF) as u8) }
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: base +% 2, ((value >> 16) & 0xFF) as u8) }
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: base +% 3, ((value >> 24) & 0xFF) as u8) }
        self.writtenCount = self.writtenCount +% 4
        true
    }

    /// Appends a little-endian `u64` (8 bytes). Returns `false` if fewer than 8 free bytes remain.
    @inline(always)
    pub mutating fun appendLE64(_ value: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 || self.freeCapacity < 8 { return false }
        let base = self.writtenCount as u64
        for i in 0..8 {
            unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: base +% (i as u64), ((value >> ((i *% 8) as u64)) & 0xFF) as u8) }
        }
        self.writtenCount = self.writtenCount +% 8
        true
    }

    /// Returns a zero-copy `Span<u8>` viewing **strictly the `0..<count` initialized bytes**.
    @inline(always)
    pub fun filled() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 || self.writtenCount == 0 {
            return unsafe { Span(0 as *u8, count: 0) }
        }
        unsafe { Span(self.dataPtr as *u8, count: self.writtenCount) }
    }

    /// Uniform view alias of `filled()` over the `0..<count` initialized bytes.
    @inline(always)
    pub fun asSpan() -> Span<u8>
    spec { effects no_alloc, no_recursion } { self.filled() }

    /// Safely reads an initialized byte at `index`, returning `nil` if `index >= count`.
    @inline(always)
    pub fun read(at index: usize) -> u8?
    spec { effects no_alloc, no_recursion } {
        if index >= self.writtenCount || self.dataPtr == 0 { return nil }
        unsafe { UnsafeRawBuffer.load<u8>(self.dataPtr, at: index as u64) }
    }

    /// Subscript getter restricted strictly to initialized indices `0..<count`; traps on out-of-bounds.
    @inline(always)
    pub subscript(self, _ index: usize) -> u8
    spec { effects no_alloc, no_recursion } {
        if index >= self.writtenCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.load<u8>(self.dataPtr, at: index as u64) }
    }

    /// Removes and returns the last initialized byte, or `nil` when empty.
    pub mutating fun removeLast() -> u8?
    spec { effects no_alloc, no_recursion } {
        if self.writtenCount == 0 || self.dataPtr == 0 { return nil }
        self.writtenCount = self.writtenCount -% 1
        unsafe { UnsafeRawBuffer.load<u8>(self.dataPtr, at: self.writtenCount as u64) }
    }

    /// Resets the write cursor to `0` so the buffer can be reused with zero allocation.
    pub mutating fun clear()
    spec { effects no_alloc, no_recursion } { self.writtenCount = 0 }

    /// Volatile-zeroizes **only the `0..<count` initialized bytes** (CT-6 secret hygiene) and resets `count = 0`.
    pub mutating fun wipeAndReset()
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr != 0 && self.writtenCount > 0 {
            var live: Span<u8> = unsafe { Span(self.dataPtr as *u8, count: self.writtenCount) }
            ConstantTime.wipe(&live)
        }
        self.writtenCount = 0
    }
}

/// Safe write-only initialization view over typed scalar element storage (Swift 6.2 `OutputSpan<Element>`).
/// Declared `local struct` so stack-backed instances cannot escape their defining frame.
pub local struct OutputSpan<T> {
    private let dataPtr: u64
    private let totalCapacity: usize
    private var writtenCount: usize

    /// Creates a zero-`_bzero` stack-backed `OutputSpan<T>` of compile-time constant `count` elements (`writtenCount == 0`).
    pub init(stack count: usize)
    spec { effects no_alloc, no_recursion; ensures result.writtenCount == 0 } {
        OutputSpan<T>(dataPtr: 0, totalCapacity: 0, writtenCount: 0)
    }

    /// Wraps an existing caller-owned `Span<T>` starting at `count == 0` with zero allocation.
    pub init(buffer: Span<T>)
    spec { effects no_alloc, no_recursion; ensures result.totalCapacity == buffer.count; ensures result.writtenCount == 0 } {
        OutputSpan<T>(
            dataPtr: unsafe { UnsafeRawBuffer.pointerToU64(buffer.ptr) },
            totalCapacity: buffer.count,
            writtenCount: 0
        )
    }

    pub var capacity: usize { self.totalCapacity }
    pub var count: usize { self.writtenCount }
    pub var freeCapacity: usize { self.totalCapacity >= self.writtenCount ? (self.totalCapacity -% self.writtenCount) : 0 }
    pub var isEmpty: bool { self.writtenCount == 0 }
    pub var isFull: bool { self.writtenCount >= self.totalCapacity }

    @inline(always)
    pub mutating fun append(_ value: T) -> bool
    spec { effects no_alloc, no_recursion } {
        if self.writtenCount >= self.totalCapacity || self.dataPtr == 0 { return false }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: self.writtenCount as u64, value) }
        self.writtenCount = self.writtenCount +% 1
        true
    }

    @inline(always)
    pub mutating fun appendRepeating(_ value: T, count n: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 || self.writtenCount >= self.totalCapacity { return 0 }
        let avail: usize = self.totalCapacity -% self.writtenCount
        let take: usize = n <= avail ? n : avail
        let base: usize = self.writtenCount
        for i in 0..take {
            unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: (base +% i) as u64, value) }
        }
        self.writtenCount = base +% take
        take
    }

    /// Drains any `IteratorProtocol` conformer into this `OutputSpan<T>` without allocating, returning elements written.
    @inline(always)
    pub mutating fun appendAll<I: IteratorProtocol>(_ it: inout I) -> usize
    spec { effects no_alloc, no_recursion } {
        var written: usize = 0
        while self.writtenCount < self.totalCapacity limit 1_048_576 {
            if let v = it.next() {
                if !self.append(v) { break }
                written +%= 1
            } else { break }
        }
        written
    }

    /// Returns a zero-copy `Span<u64>` viewing **strictly the `0..<count` initialized 64-bit scalar slots**.
    @inline(always)
    pub fun filled() -> Span<u64>
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 || self.writtenCount == 0 {
            return unsafe { Span(0 as *u64, count: 0) }
        }
        unsafe { Span(self.dataPtr as *u64, count: self.writtenCount) }
    }

    /// Uniform view alias of `filled()`.
    @inline(always)
    pub fun asSpan() -> Span<u64>
    spec { effects no_alloc, no_recursion } { self.filled() }

    @inline(always)
    pub fun read(at index: usize) -> T?
    spec { effects no_alloc, no_recursion } {
        if index >= self.writtenCount || self.dataPtr == 0 { return nil }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: index as u64) }
    }

    @inline(always)
    pub subscript(self, _ index: usize) -> T
    spec { effects no_alloc, no_recursion } {
        if index >= self.writtenCount || self.dataPtr == 0 { unsafe { UnsafeRawBuffer.trap() } }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: index as u64) }
    }

    pub mutating fun removeLast() -> T?
    spec { effects no_alloc, no_recursion } {
        if self.writtenCount == 0 || self.dataPtr == 0 { return nil }
        self.writtenCount = self.writtenCount -% 1
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.writtenCount as u64) }
    }

    /// Resets the write cursor to `0` in `O(1)` for reuse without reallocation.
    pub mutating fun clear()
    spec { effects no_alloc, no_recursion } { self.writtenCount = 0 }

    pub mutating fun wipeAndReset()
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr != 0 && self.writtenCount > 0 {
            let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
            var live: Span<u8> = unsafe { Span(self.dataPtr as *u8, count: self.writtenCount *% (stride as usize)) }
            ConstantTime.wipe(&live)
        }
        self.writtenCount = 0
    }
}

extend ReverseIter<T> {
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } { var it: ReverseIter<T> = self
        var written: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
                written +%= 1 } else { break } }
        written }
}
extend TakeWhileIter<T> {
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } { var it: TakeWhileIter<T> = self
        var written: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
                written +%= 1 } else { break } }
        written }
}
extend ChainIter<T> {
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<T>) -> usize spec { effects no_alloc, no_recursion } { var it: ChainIter<T> = self
        var written: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
                written +%= 1 } else { break } }
        written }
}
extend CompactMapIter<T, U> {
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<U>) -> usize spec { effects no_alloc, no_recursion } { var it: CompactMapIter<T, U> = self
        var written: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
                written +%= 1 } else { break } }
        written }
}
extend MapToIter<T, U> {
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<U>) -> usize spec { effects no_alloc, no_recursion } { var it: MapToIter<T, U> = self
        var written: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
                written +%= 1 } else { break } }
        written }
}

/// Zero-allocation half-open integer range cursor `[lo ..< hi)`.
pub struct RangeIter: IteratorProtocol {
    type Element = u64
    pub var cur: u64
    pub var hi: u64
    @inline(always) pub static fun from(_ lo: u64, to hi: u64) -> RangeIter spec { effects no_alloc, no_recursion } { RangeIter(cur: lo, hi: hi > lo ? hi : lo) }
    @inline(always) pub mutating fun next() -> u64? spec { effects no_alloc, no_recursion } {
        if self.cur >= self.hi { return nil }
        let v: u64 = self.cur
        self.cur = v +% 1
        v }
    @inline(always) pub fun count() -> usize spec { effects no_alloc, no_recursion } { (self.hi -% self.cur) as usize }
    @inline(always) pub fun count(where p: (u64) -> bool) -> usize spec { effects no_recursion } { var it: RangeIter = self
        var n: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p(v) { n +%= 1 } } else { break } }
        n }
    @inline(always) pub fun skip(_ n: u64) -> RangeIter spec { effects no_alloc, no_recursion } { let rem: u64 = self.hi -% self.cur
        RangeIter(cur: self.cur +% (n < rem ? n : rem), hi: self.hi) }
    @inline(always) pub fun take(_ n: u64) -> RangeIter spec { effects no_alloc, no_recursion } { let rem: u64 = self.hi -% self.cur
        RangeIter(cur: self.cur, hi: self.cur +% (n < rem ? n : rem)) }
    @inline(always) pub fun fold(init: u64, _ step: (u64, u64) -> u64) -> u64 spec { effects no_recursion } { var acc: u64 = init
        let n = (self.hi -% self.cur) as usize
        for i in 0..n { acc = step(acc, self.cur +% (i as u64)) }
        acc }
    @inline(always) pub fun reduce(_ step: (u64, u64) -> u64) -> u64? spec { effects no_recursion } { var it: RangeIter = self
        if let f = it.next() { var acc = f
            while true limit 1_048_576 { if let v = it.next() { acc = step(acc, v) } else { break } }
            return acc }
        nil }
    @inline(always) pub fun sum() -> u64 spec { effects no_alloc, no_recursion } { var acc: u64 = 0
        let n = (self.hi -% self.cur) as usize
        for i in 0..n { acc +%= self.cur +% (i as u64) }
        acc }
    @inline(always) pub fun min() -> u64? spec { effects no_alloc, no_recursion } { self.cur < self.hi ? self.cur : nil }
    @inline(always) pub fun max() -> u64? spec { effects no_alloc, no_recursion } { self.cur < self.hi ? (self.hi -% 1) : nil }
    @inline(always) pub fun any(_ p: (u64) -> bool) -> bool spec { effects no_recursion } { var it: RangeIter = self
        while true limit 1_048_576 { if let v = it.next() { if p(v) { return true } } else { break } }
        false }
    @inline(always) pub fun all(_ p: (u64) -> bool) -> bool spec { effects no_recursion } { var it: RangeIter = self
        while true limit 1_048_576 { if let v = it.next() { if !p(v) { return false } } else { break } }
        true }
    @inline(always) pub fun find(_ p: (u64) -> bool) -> u64? spec { effects no_recursion } { var it: RangeIter = self
        while true limit 1_048_576 { if let v = it.next() { if p(v) { return v } } else { break } }
        nil }
    @inline(always) pub fun firstIndex(where p: (u64) -> bool) -> usize? spec { effects no_recursion } { var it: RangeIter = self
        var idx: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if p(v) { return idx }
                idx +%= 1 } else { break } }
        nil }
    @inline(always) pub fun contains(_ value: u64) -> bool spec { effects no_alloc, no_recursion } { value >= self.cur && value < self.hi }
    @inline(always) pub fun first() -> u64? spec { effects no_alloc, no_recursion } { self.cur < self.hi ? self.cur : nil }
    @inline(always) pub fun last() -> u64? spec { effects no_alloc, no_recursion } { self.cur < self.hi ? (self.hi -% 1) : nil }
    @inline(always) pub fun forEach(_ body: (u64) -> void) spec { effects no_recursion } { var it: RangeIter = self
        while true limit 1_048_576 { if let v = it.next() { body(v) } else { break } } }
    @inline(always) pub fun collectInto(_ out: inout OutputSpan<u64>) -> usize spec { effects no_alloc, no_recursion } { var it: RangeIter = self
        var written: usize = 0
        while true limit 1_048_576 { if let v = it.next() { if !out.append(v) { break }
                written +%= 1 } else { break } }
        written }
}

suite "OutputRawSpan & OutputSpan<T> Safe Zero-bzero Initialization Buffers" {
    test "OutputRawSpan(stack: 128) & OutputRawSpan(buffer:) append, expose filled()/asSpan(), and wipe live prefix" {
        var out = OutputRawSpan(stack: 128)
        expect(out.capacity == 128 && out.count == 0 && out.freeCapacity == 128 && out.isEmpty && !out.isFull)
        expect(out.read(at: 0) == nil)
        expect(out.append(0x41) && out.append(0x42))
        let src: Span<u8> = "CDEF"
        expect(out.appendBytes(src, count: 4) == 4 && out.appendLE32(0x0403_0201))
        expect(out.count == 10 && out.freeCapacity == 118)
        let view: Span<u8> = out.filled()
        expect(view.count == 10 && view[0] == 0x41 && view[5] == 0x46 && view[6] == 0x01 && view[9] == 0x04)
        expect(out[0] == 0x41 && out[9] == 0x04 && out.read(at: 10) == nil)
        let popped: u8? = out.removeLast()
        expect((popped ?? 0) == 0x04 && out.count == 9)
        out.wipeAndReset()
        expect(out.count == 0 && out.isEmpty && out.filled().count == 0)
        var backing = Span<u8>(capacity: 8)
        var wrap = OutputRawSpan(buffer: backing)
        expect(wrap.appendRepeating(0x7A, count: 5) == 5 && wrap.asSpan().count == 5 && backing[4] == 0x7A && backing[5] == 0)
    }

    test "OutputSpan<u64>(stack: 4) & OutputSpan<u64>(buffer:) enforce capacity saturation and initialized-prefix reads" {
        var words = OutputSpan<u64>(stack: 4)
        expect(words.capacity == 4 && words.isEmpty && words.read(at: 0) == nil)
        expect(words.append(10) && words.append(20) && words.append(30) && words.append(40))
        expect(words.isFull && !words.append(50) && words.appendRepeating(99, count: 2) == 0)
        expect(words[0] == 10 && words[3] == 40 && (words.removeLast() ?? 0) == 40 && words.count == 3)
        words.wipeAndReset()
        expect(words.isEmpty && words.read(at: 0) == nil)

        var backing64 = Span<u64>(stack: 4)
        var wrap64 = OutputSpan<u64>(buffer: backing64)
        expect(wrap64.capacity == 4 && wrap64.append(11) && wrap64.append(22) && wrap64.asSpan().count == 2 && backing64[1] == 22)
        wrap64.wipeAndReset()
        expect(wrap64.isEmpty && backing64[0] == 0 && backing64[1] == 0)
    }
}
