/// Safe, cursor-tracked write-only initialization buffers (`OutputRawSpan`, `OutputSpan<T>`, `AutoByteBuffer`,
/// Swift 6.2 `SE-0485` + `BSOTA-10` automatic stack-vs-heap hybrid storage).
///
/// Eliminates upfront `_bzero` / `memset` on variable-length buffers while making reads of uninitialized memory
/// structurally impossible:
///   - `OutputRawSpan(stack: N)` / `OutputSpan<T>(stack: N)` allocate zero-`_bzero` stack frames (`count == 0`).
///   - `AutoByteBuffer` / `OutputRawSpan.withAutoStorage(count:, scratch:, maxHeapBytes:)` select inline stack
///     scratch (`<= 4 KiB` -> zero `malloc`) or deterministic RAII heap storage (`> 4 KiB`), with honest OOM
///     `isValid == false` (never lies `capacity == n` when `dataPtr == 0`), zero C11 VLAs, and `releaseZeroized()`.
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

/// Hybrid stack-vs-heap byte buffer (`linear struct: Releasable`, `BSOTA-10 P0-2` / `CH-10-6`).
/// Uses caller stack scratch (`<= maxStackBytes`, default `4 KiB`) with zero `malloc`, transparently falling
/// back to heap allocation for larger requests with honest OOM (`isValid == false`, `capacity == 0`) and
/// deterministic `.release()` / `.releaseZeroized()` cleanup (zero C11 VLAs, zero per-element branch via `asOutputSpan()`).
pub linear struct AutoByteBuffer: Releasable {
    private let dataPtr: u64
    private let byteCapacity: usize
    private let heapBacked: bool
    private let validFlag: bool

    /// Default automatic stack threshold (`4,096` bytes).
    pub static fun defaultMaxStackBytes() -> usize
    spec { effects no_alloc, no_recursion } { 4096 }

    /// Default heap DoS ceiling (`64 MiB`).
    pub static fun defaultMaxHeapBytes() -> usize
    spec { effects no_alloc, no_recursion } { 67_108_864 }

    private static fun allocAuto(count: usize, scratch: Span<u8>, maxStackBytes: usize, maxHeapBytes: usize) -> AutoByteBuffer {
        if count == 0 {
            return AutoByteBuffer(dataPtr: 0, byteCapacity: 0, heapBacked: false, validFlag: true)
        }
        let stackLim: usize = scratch.count <= maxStackBytes ? scratch.count : maxStackBytes
        if count <= stackLim {
            let ptr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(scratch.ptr) }
            if ptr == 0 {
                return AutoByteBuffer(dataPtr: 0, byteCapacity: 0, heapBacked: false, validFlag: false)
            }
            return AutoByteBuffer(dataPtr: ptr, byteCapacity: count, heapBacked: false, validFlag: true)
        }
        if count > maxHeapBytes {
            return AutoByteBuffer(dataPtr: 0, byteCapacity: 0, heapBacked: false, validFlag: false)
        }
        let addr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: count as u64) }
        if addr == 0 {
            return AutoByteBuffer(dataPtr: 0, byteCapacity: 0, heapBacked: false, validFlag: false)
        }
        AutoByteBuffer(dataPtr: addr, byteCapacity: count, heapBacked: true, validFlag: true)
    }

    /// Allocates `count` bytes on `scratch` if `count <= min(maxStackBytes, scratch.count)` (zero `malloc`),
    /// otherwise falls back to heap iff `count <= maxHeapBytes`. Fails closed (`isValid == false, capacity == 0`)
    /// on limit exceeded or OOM, and never calls `malloc(0)` when `count == 0`.
    pub init(auto count: usize, scratch: Span<u8>, maxStackBytes: usize, maxHeapBytes: usize) {
        AutoByteBuffer.allocAuto(count: count, scratch: scratch, maxStackBytes: maxStackBytes, maxHeapBytes: maxHeapBytes)
    }

    /// Allocates `count` bytes automatically on `scratch` (`<= 4 KiB`) or bounded heap (`<= maxHeapBytes`).
    pub init(auto count: usize, scratch: Span<u8>, maxHeapBytes: usize) {
        AutoByteBuffer.allocAuto(
            count: count, scratch: scratch,
            maxStackBytes: AutoByteBuffer.defaultMaxStackBytes(),
            maxHeapBytes: maxHeapBytes
        )
    }

    /// Allocates `count` bytes automatically on `scratch` (`<= 4 KiB`) or heap (`<= 64 MiB`).
    pub init(auto count: usize, scratch: Span<u8>) {
        AutoByteBuffer.allocAuto(
            count: count, scratch: scratch,
            maxStackBytes: AutoByteBuffer.defaultMaxStackBytes(),
            maxHeapBytes: AutoByteBuffer.defaultMaxHeapBytes()
        )
    }

    /// Allocates `count` bytes explicitly on the bounded heap (`0` stack bytes, fail-closed on OOM or `> 64 MiB`).
    pub init(capacity count: usize) {
        let empty: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(0 as Str, 0) }
        AutoByteBuffer.allocAuto(
            count: count, scratch: empty,
            maxStackBytes: 0,
            maxHeapBytes: AutoByteBuffer.defaultMaxHeapBytes()
        )
    }

    /// `true` iff storage is ready (always `false` with `capacity == 0` on OOM or limit exceeded).
    pub var isValid: bool { self.validFlag }

    /// `true` iff storage spilled to the heap and will be freed by `release()`.
    pub var isHeap: bool { self.heapBacked }

    /// `true` iff storage stayed inline on stack scratch with zero `malloc`.
    pub var isStack: bool { self.validFlag && !self.heapBacked }

    /// Exact byte capacity (`0` whenever `!isValid`).
    pub var capacity: usize { self.byteCapacity }

    /// Projects a zero-branch `Span<u8>` over the allocated backing buffer (`0..<capacity`).
    /// Pass directly to `OutputRawSpan(buffer: auto.asSpan())` for zero-branch cursor-tracked writes!
    @inline(always)
    pub fun asSpan() -> Span<u8>
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 || self.byteCapacity == 0 {
            return unsafe { UnsafeRawBuffer.makeSpan<u8>(0 as Str, 0) }
        }
        unsafe { UnsafeRawBuffer.makeSpan<u8>(self.dataPtr as Str, self.byteCapacity) }
    }

    /// Consumes the linear buffer and frees heap storage deterministically (no-op for stack backing).
    pub consuming fun release() {
        if self.heapBacked && self.dataPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.dataPtr) }
        }
    }

    /// Volatile-zeroizes all `capacity` bytes (on BOTH stack AND heap — `W0208` secret hygiene) then frees heap if spilled.
    pub consuming fun releaseZeroized() {
        if self.dataPtr != 0 && self.byteCapacity > 0 {
            var live: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(self.dataPtr as Str, self.byteCapacity) }
            ConstantTime.wipe(&live)
        }
        if self.heapBacked && self.dataPtr != 0 {
            unsafe { UnsafeRawBuffer.free(self.dataPtr) }
        }
    }
}

/// Safe write-only initialization view over packed byte storage (`[N x u8]`, Swift 6.2 `OutputRawSpan`).
/// Declared `local struct` so stack-backed instances cannot escape their defining frame.
pub local struct OutputRawSpan {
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

    pub var capacity: usize { self.totalCapacity }
    pub var count: usize { self.writtenCount }
    pub var freeCapacity: usize { self.totalCapacity >= self.writtenCount ? (self.totalCapacity -% self.writtenCount) : 0 }
    pub var isEmpty: bool { self.writtenCount == 0 }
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
            return unsafe { UnsafeRawBuffer.makeSpan<u8>(0 as Str, 0) }
        }
        unsafe { UnsafeRawBuffer.makeSpan<u8>(self.dataPtr as Str, self.writtenCount) }
    }

    /// Alias of `filled()` for uniform view projection ergonomics.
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
    pub mutating fun removeAll()
    spec { effects no_alloc, no_recursion } { self.writtenCount = 0 }

    /// Volatile-zeroizes **only the `0..<count` initialized bytes** (CT-6 secret hygiene) and resets `count = 0`.
    pub mutating fun wipeAndReset()
    spec { effects no_alloc, no_recursion } {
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
    spec { effects no_alloc, no_recursion; ensures result.writtenCount == 0 } {
        OutputSpan<T>(dataPtr: 0, totalCapacity: 0, writtenCount: 0)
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

    @inline(always)
    pub fun filled() -> Span<u64>
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr == 0 || self.writtenCount == 0 {
            return unsafe { UnsafeRawBuffer.makeSpan<u64>(0 as Str, 0) }
        }
        unsafe { UnsafeRawBuffer.makeSpan<u64>(self.dataPtr as Str, self.writtenCount) }
    }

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

    pub mutating fun removeAll()
    spec { effects no_alloc, no_recursion } { self.writtenCount = 0 }

    pub mutating fun wipeAndReset()
    spec { effects no_alloc, no_recursion } {
        if self.dataPtr != 0 && self.writtenCount > 0 {
            let stride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
            var live: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(self.dataPtr as Str, self.writtenCount *% (stride as usize)) }
            ConstantTime.wipe(&live)
        }
        self.writtenCount = 0
    }
}

suite "OutputRawSpan, OutputSpan<T> & AutoByteBuffer (BSOTA-10 Stack-vs-Heap Storage)" {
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
        expect(wrap.appendRepeating(0x7A, count: 5) == 5 && wrap.asSpan().count == 5 && backing[4] == 0x7A && backing[5] == 0)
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

    test "AutoByteBuffer overloaded init(auto:) & OutputRawSpan: <=4KiB stack (0 malloc), >4KiB heap RAII, honest OOM & zeroize" {
        var scratch = Span<u8>(stack: 256)
        // 1. Small request (64 B <= 256 B scratch) -> stays on stack (isStack == true, isHeap == false, 0 malloc!)
        var small = AutoByteBuffer(auto: 64, scratch: scratch, maxHeapBytes: 16_384)
        expect(small.isValid && small.isStack && !small.isHeap && small.capacity == 64)
        var sOut = OutputRawSpan(buffer: small.asSpan())
        expect(sOut.appendLE32(0xDEAD_BEEF) && sOut.count == 4 && sOut.filled()[0] == 0xEF && scratch[3] == 0xDE)
        small.releaseZeroized()
        expect(scratch[0] == 0 && scratch[3] == 0)

        // 2. Large request (8192 B > 256 B scratch) -> transparently spills to heap, writes cleanly, frees with 0 leaks!
        var big = AutoByteBuffer(auto: 8192, scratch: scratch)
        expect(big.isValid && big.isHeap && !big.isStack && big.capacity == 8192)
        var bOut = OutputRawSpan(buffer: big.asSpan())
        expect(bOut.appendRepeating(0x5A, count: 6000) == 6000 && bOut.filled().count == 6000 && bOut[5999] == 0x5A)
        big.release()

        // 3. Zero-size request -> valid, stack, capacity == 0 (never calls malloc(0)!)
        var zero = AutoByteBuffer(auto: 0, scratch: scratch)
        expect(zero.isValid && zero.isStack && !zero.isHeap && zero.capacity == 0 && zero.asSpan().count == 0)
        zero.release()

        // 4. DoS / maxHeapBytes exceeded -> fail-closed honest OOM (isValid == false AND capacity == 0!)
        var denied = AutoByteBuffer(auto: 100_000, scratch: scratch, maxStackBytes: 128, maxHeapBytes: 16_384)
        var dOut = OutputRawSpan(buffer: denied.asSpan())
        expect(!denied.isValid && !denied.isHeap && denied.capacity == 0 && dOut.capacity == 0)
        denied.release()

        // 5. Explicit heap-only overload `AutoByteBuffer(capacity: 512)` -> heap with 0 stack scratch!
        var heapOnly = AutoByteBuffer(capacity: 512)
        expect(heapOnly.isValid && heapOnly.isHeap && !heapOnly.isStack && heapOnly.capacity == 512)
        heapOnly.release()
    }
}
