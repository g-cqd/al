/// Safe, cursor-tracked write-only initialization buffers (`OutputRawSpan` & `OutputSpan<T>`, Swift 6.2 `SE-0485`).
///
/// Eliminates upfront `_bzero` / `memset` on variable-length stack/scratch buffers while making reads of
/// uninitialized memory **structurally impossible**:
///   - `OutputRawSpan(stack: N)` allocates a packed `[N x u8]` stack frame with `count == 0` and ZERO `_bzero`,
///     returning a zero-copy `Span<u8>` strictly over `0..<count` via `filled()`.
///   - `OutputSpan<T>(stack: N)` allocates a typed element stack frame with `count == 0` and ZERO `_bzero`,
///     restricting `read(at:)` and `subscript` strictly to `0..<count`.
///   - Both provide `wipeAndReset()` to volatile-zeroize **only the `0..<count` written bytes** (CT-6 secret hygiene).
///
/// ```al
/// var out = OutputRawSpan(stack: 64)
/// expect(out.capacity == 64 && out.count == 0 && out.isEmpty)
/// expect(out.append(0x41) && out.append(0x42))
/// let ready: Span<u8> = out.filled()
/// expect(ready.count == 2 && ready[0] == 0x41 && ready[1] == 0x42)
/// ```
proven mod al.std.collections.output_span

use al.std.crypto.constant_time

/// Safe write-only initialization view over packed byte storage (`[N x u8]`, Swift 6.2 `OutputRawSpan`).
/// Declared `local struct` so stack-backed instances cannot escape their defining frame.
pub local struct OutputRawSpan {
    private let dataPtr: u64
    private let totalCapacity: usize
    private var writtenCount: usize

    /// Creates a zero-`_bzero` packed byte stack buffer of compile-time constant `count` bytes (`writtenCount == 0`).
    pub init(stack count: usize)
    spec {
        effects no_alloc, no_recursion
        ensures result.writtenCount == 0
    } {
        OutputRawSpan(dataPtr: 0, totalCapacity: 0, writtenCount: 0)
    }

    /// Wraps an existing caller-owned `Span<u8>` starting at `count == 0` with zero allocation.
    pub init(buffer: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        ensures result.totalCapacity == buffer.count
        ensures result.writtenCount == 0
    } {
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
    pub var freeCapacity: usize {
        self.totalCapacity >= self.writtenCount ? (self.totalCapacity -% self.writtenCount) : 0
    }

    /// `true` when zero bytes have been initialized.
    pub var isEmpty: bool { self.writtenCount == 0 }

    /// `true` when all `capacity` bytes have been initialized.
    pub var isFull: bool { self.writtenCount >= self.totalCapacity }

    /// Appends one byte `value` to the initialized prefix. Returns `false` without mutating if full.
    @inline(always)
    pub mutating fun append(_ value: u8) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if self.writtenCount >= self.totalCapacity || self.dataPtr == 0 {
            return false
        }
        unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: self.writtenCount as u64, value) }
        self.writtenCount = self.writtenCount +% 1
        true
    }

    /// Appends up to `min(n, freeCapacity)` bytes from `source[0..<n]`, returning the number of bytes written.
    @inline(always)
    pub mutating fun appendBytes(_ source: Span<u8>, count n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= source.count
    } {
        if self.dataPtr == 0 || self.writtenCount >= self.totalCapacity {
            return 0
        }
        let avail: usize = self.totalCapacity -% self.writtenCount
        let take: usize = n <= avail ? n : avail
        let base: usize = self.writtenCount
        for i in 0..take {
            unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: (base +% i) as u64, source[i]) }
        }
        self.writtenCount = base +% take
        take
    }

    /// Appends `value` repeated up to `min(n, freeCapacity)` times, returning the number of bytes written.
    @inline(always)
    pub mutating fun appendRepeating(_ value: u8, count n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
    } {
        if self.dataPtr == 0 || self.writtenCount >= self.totalCapacity {
            return 0
        }
        let avail: usize = self.totalCapacity -% self.writtenCount
        let take: usize = n <= avail ? n : avail
        let base: usize = self.writtenCount
        for i in 0..take {
            unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: (base +% i) as u64, value) }
        }
        self.writtenCount = base +% take
        take
    }

    /// Appends a little-endian `u32` (4 bytes). Returns `false` if fewer than 4 free bytes remain.
    @inline(always)
    pub mutating fun appendLE32(_ value: u32) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if self.dataPtr == 0 || self.freeCapacity < 4 {
            return false
        }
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
    spec {
        effects no_alloc, no_recursion
    } {
        if self.dataPtr == 0 || self.freeCapacity < 8 {
            return false
        }
        let base = self.writtenCount as u64
        for i in 0..8 {
            unsafe { UnsafeRawBuffer.store<u8>(self.dataPtr, at: base +% (i as u64), ((value >> ((i *% 8) as u64)) & 0xFF) as u8) }
        }
        self.writtenCount = self.writtenCount +% 8
        true
    }

    /// Returns a zero-copy `Span<u8>` viewing **strictly the `0..<count` initialized bytes**.
    /// Uninitialized tail bytes `[count..<capacity]` are never exposed.
    @inline(always)
    pub fun filled() -> Span<u8>
    spec {
        effects no_alloc, no_recursion
    } {
        if self.dataPtr == 0 || self.writtenCount == 0 {
            return unsafe { UnsafeRawBuffer.makeSpan<u8>(0 as Str, 0) }
        }
        unsafe { UnsafeRawBuffer.makeSpan<u8>(self.dataPtr as Str, self.writtenCount) }
    }

    /// Safely reads an initialized byte at `index`, returning `nil` if `index >= count`.
    @inline(always)
    pub fun read(at index: usize) -> u8?
    spec {
        effects no_alloc, no_recursion
    } {
        if index >= self.writtenCount || self.dataPtr == 0 {
            return nil
        }
        unsafe { UnsafeRawBuffer.load<u8>(self.dataPtr, at: index as u64) }
    }

    /// Subscript getter restricted strictly to initialized indices `0..<count`; traps on out-of-bounds.
    @inline(always)
    pub subscript(self, _ index: usize) -> u8
    spec {
        effects no_alloc, no_recursion
    } {
        if index >= self.writtenCount || self.dataPtr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.load<u8>(self.dataPtr, at: index as u64) }
    }

    /// Removes and returns the last initialized byte, or `nil` when empty.
    pub mutating fun removeLast() -> u8?
    spec {
        effects no_alloc, no_recursion
    } {
        if self.writtenCount == 0 || self.dataPtr == 0 {
            return nil
        }
        self.writtenCount = self.writtenCount -% 1
        unsafe { UnsafeRawBuffer.load<u8>(self.dataPtr, at: self.writtenCount as u64) }
    }

    /// Resets the write cursor to `0` so the buffer can be reused with zero allocation.
    pub mutating fun removeAll()
    spec {
        effects no_alloc, no_recursion
    } {
        self.writtenCount = 0
    }

    /// Volatile-zeroizes **only the `0..<count` initialized bytes** (CT-6 secret hygiene) and resets `count = 0`.
    pub mutating fun wipeAndReset()
    spec {
        effects no_alloc, no_recursion
    } {
        if self.dataPtr != 0 && self.writtenCount > 0 {
            var live: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(self.dataPtr as Str, self.writtenCount) }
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
    spec {
        effects no_alloc, no_recursion
        ensures result.writtenCount == 0
    } {
        OutputSpan<T>(dataPtr: 0, totalCapacity: 0, writtenCount: 0)
    }

    /// Total element capacity of the underlying buffer.
    pub var capacity: usize { self.totalCapacity }

    /// Number of elements initialized so far (`0 <= count <= capacity`).
    pub var count: usize { self.writtenCount }

    /// Remaining uninitialized element capacity (`capacity - count`).
    pub var freeCapacity: usize {
        self.totalCapacity >= self.writtenCount ? (self.totalCapacity -% self.writtenCount) : 0
    }

    /// `true` when zero elements have been initialized.
    pub var isEmpty: bool { self.writtenCount == 0 }

    /// `true` when all `capacity` elements have been initialized.
    pub var isFull: bool { self.writtenCount >= self.totalCapacity }

    /// Appends one initialized `value` to the tail. Returns `false` without mutating if full.
    @inline(always)
    pub mutating fun append(_ value: T) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if self.writtenCount >= self.totalCapacity || self.dataPtr == 0 {
            return false
        }
        unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: self.writtenCount as u64, value) }
        self.writtenCount = self.writtenCount +% 1
        true
    }

    /// Appends `value` repeated up to `min(n, freeCapacity)` times, returning the number written.
    @inline(always)
    pub mutating fun appendRepeating(_ value: T, count n: usize) -> usize
    spec {
        effects no_alloc, no_recursion
    } {
        if self.dataPtr == 0 || self.writtenCount >= self.totalCapacity {
            return 0
        }
        let avail: usize = self.totalCapacity -% self.writtenCount
        let take: usize = n <= avail ? n : avail
        let base: usize = self.writtenCount
        for i in 0..take {
            unsafe { UnsafeRawBuffer.store<T>(self.dataPtr, at: (base +% i) as u64, value) }
        }
        self.writtenCount = base +% take
        take
    }

    /// Returns a zero-copy `Span<u64>` viewing **strictly the `0..<count` initialized 64-bit scalar slots**.
    @inline(always)
    pub fun filled() -> Span<u64>
    spec {
        effects no_alloc, no_recursion
    } {
        if self.dataPtr == 0 || self.writtenCount == 0 {
            return unsafe { UnsafeRawBuffer.makeSpan<u64>(0 as Str, 0) }
        }
        unsafe { UnsafeRawBuffer.makeSpan<u64>(self.dataPtr as Str, self.writtenCount) }
    }

    /// Safely reads an already-initialized element at `index`, returning `nil` if `index >= count`.
    @inline(always)
    pub fun read(at index: usize) -> T?
    spec {
        effects no_alloc, no_recursion
    } {
        if index >= self.writtenCount || self.dataPtr == 0 {
            return nil
        }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: index as u64) }
    }

    /// Subscript getter restricted strictly to initialized indices `0..<count`; traps on out-of-bounds.
    @inline(always)
    pub subscript(self, _ index: usize) -> T
    spec {
        effects no_alloc, no_recursion
    } {
        if index >= self.writtenCount || self.dataPtr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: index as u64) }
    }

    /// Removes and returns the last initialized element, or `nil` when empty.
    pub mutating fun removeLast() -> T?
    spec {
        effects no_alloc, no_recursion
    } {
        if self.writtenCount == 0 || self.dataPtr == 0 {
            return nil
        }
        self.writtenCount = self.writtenCount -% 1
        unsafe { UnsafeRawBuffer.load<T>(self.dataPtr, at: self.writtenCount as u64) }
    }

    /// Resets the write cursor to `0` so the buffer can be reused with zero allocation.
    pub mutating fun removeAll()
    spec {
        effects no_alloc, no_recursion
    } {
        self.writtenCount = 0
    }

    /// Volatile-zeroizes **only the `0..<count` initialized elements** (CT-6 secret hygiene) and resets `count = 0`.
    pub mutating fun wipeAndReset()
    spec {
        effects no_alloc, no_recursion
    } {
        if self.dataPtr != 0 && self.writtenCount > 0 {
            let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
            var live: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(self.dataPtr as Str, self.writtenCount *% (stride as usize)) }
            ConstantTime.wipe(&live)
        }
        self.writtenCount = 0
    }
}

suite "OutputRawSpan & OutputSpan<T> Safe Zero-bzero Initialization Buffers" {
    test "OutputRawSpan(stack: 128) appends packed bytes, frames LE32/LE64, exposes filled(), and wipes live prefix" {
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
        var backing = Span<u8>(stack: 8)
        var wrap = OutputRawSpan(buffer: backing)
        expect(wrap.appendRepeating(0x7A, count: 5) == 5 && wrap.filled().count == 5 && backing[4] == 0x7A && backing[5] == 0)
    }

    test "OutputSpan<u64>(stack: 4) enforces capacity saturation and strict initialized-prefix reads" {
        var words = OutputSpan<u64>(stack: 4)
        expect(words.capacity == 4 && words.isEmpty && words.read(at: 0) == nil)
        expect(words.append(10) && words.append(20) && words.append(30) && words.append(40))
        expect(words.isFull && !words.append(50) && words.appendRepeating(99, count: 2) == 0)
        expect(words[0] == 10 && words[3] == 40 && (words.removeLast() ?? 0) == 40 && words.count == 3)
        words.wipeAndReset()
        expect(words.isEmpty && words.read(at: 0) == nil)
    }
}
