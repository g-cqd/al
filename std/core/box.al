/// Single-owner heap-allocated linear box (`Box<T>`) — deterministic heap object ownership without `class` or GC.
///
/// The canonical explicit heap wrapper for recursive types (`enum Expr`), large structs, and
/// heap-owned dynamic values (`Box<any P>` / `Box<AlAnyP>`, zero hidden Swift-style `>24 B` spills!).
/// Combine `box.address` with `AlRefAnyP(boxAddress: box.address, vtablePtr: ...)` to project a
/// non-escaping 2-word borrowed `&any P` directly onto heap-owned storage without copying.
///
/// Allocates exact `UnsafeRawBuffer.stride<T>()` bytes (`t639`, retiring hardcoded `8`) via `UnsafeRawBuffer.load<T>` /
/// `store<T>`, and also offers `Box<T>(bytes:)` for multi-word raw heap allocations with deterministic linear cleanup.
///
/// ```al
/// var b = Box<u64>(42)
/// expect(b.isValid && b.get() == 42)
/// b.set(99)
/// let v: u64 = b.take()
/// expect(v == 99)
/// ```
proven mod al.std.core.box

use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Unique single-owner heap box holding one value of type `T` (`UnsafeRawBuffer.stride<T>()` bytes).
/// Must be consumed via `take()` or `release()` (automatic RAII on scope exit).
pub linear struct Box<T>: Releasable {
    private var rawAddr: u64

    /// Allocates a new heap slot sized to `UnsafeRawBuffer.stride<T>()` initialized with `value` (traps on OOM).
    pub init(_ value: T) {
        let rawStride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        let bytes: u64 = rawStride > 0 ? rawStride : 8
        let addr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: bytes) }
        if addr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.store<T>(addr, at: 0, value) }
        Box<T>(rawAddr: addr)
    }

    /// Allocates a zero-initialized heap slot of at least `max(bytes, stride<T>())` bytes (traps on OOM).
    pub init(bytes byteCount: usize) {
        let rawStride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        let minBytes: u64 = rawStride > 0 ? rawStride : 8
        let reqBytes: u64 = (byteCount as u64) > minBytes ? (byteCount as u64) : minBytes
        let addr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: reqBytes) }
        if addr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        var raw: Span<u8> = unsafe { Span(addr as *u8, count: reqBytes as usize) }
        for i in 0..raw.count {
            raw[i] = 0
        }
        Box<T>(rawAddr: addr)
    }

    /// Returns `true` when this box owns a non-null heap allocation.
    pub var isValid: bool spec { effects no_alloc, no_recursion } {
        self.rawAddr != 0
    }

    /// Returns the stable heap address of the boxed value (`0` if unallocated).
    pub var address: u64 spec { effects no_alloc, no_recursion } {
        self.rawAddr
    }

    /// Returns the compile-time element stride in bytes (`UnsafeRawBuffer.stride<T>()`).
    pub static var elementStride: u64 spec { effects no_alloc, no_recursion } {
        unsafe { UnsafeRawBuffer.stride<T>() }
    }

    /// Loads a copy of the boxed value `T`.
    pub fun get() -> T {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.load<T>(self.rawAddr, at: 0) }
    }

    /// Replaces the boxed value in place without reallocating.
    pub mutating fun set(_ value: T) {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { UnsafeRawBuffer.store<T>(self.rawAddr, at: 0, value) }
    }

    /// Consumes the linear `Box<T>`, frees its heap slot, and returns the contained value.
    pub consuming fun take() -> T {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        let v: T = unsafe { UnsafeRawBuffer.load<T>(self.rawAddr, at: 0) }
        unsafe { UnsafeRawBuffer.free(self.rawAddr) }
        v
    }

    /// Consumes the linear `Box<T>` and frees its heap storage deterministically.
    pub consuming fun release() {
        if self.rawAddr != 0 {
            unsafe { UnsafeRawBuffer.free(self.rawAddr) }
        }
    }

    /// Streams a non-consuming summary `"Box(allocated=<true|false>, stride=<s>)"` without exposing raw heap addresses.
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let rawStride: u64 = unsafe { UnsafeRawBuffer.stride<T>() }
        let stride: u64 = rawStride > 0 ? rawStride : 8
        TextStreamFmt.writeText(to: &out, self.rawAddr != 0 ? b"Box(allocated=true, stride=" : b"Box(allocated=false, stride=")
            && TextStreamFmt.writeU64(to: &out, stride)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this box's allocation summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String {
        var s = String(capacity: 48)
        _ = self.writeSummary(to: &s)
        s
    }
}

test "Box<T> allocates stride<T>() bytes and multi-word 32-byte slots cleanly under ASan/UBSan" {
    var b = Box<u64>(100)
    expect(b.isValid && b.address != 0 && b.get() == 100 && Box<u64>.elementStride >= 8)
    b.set(250)
    expect(b.get() == 250)
    let taken: u64 = b.take()
    expect(taken == 250)

    var b2 = Box<i64>(-7)
    expect(b2.get() == -7)
    b2.release()

    var b32 = Box<u32>(0x1234_5678)
    expect(b32.get() == 0x1234_5678)
    b32.release()

    // 32-byte multi-word allocation (4 x u64) — verifies exact multi-word write/read with 0 ASan overflow & 0 leaks!
    var big = Box<u64>(bytes: 32)
    expect(big.isValid && big.address != 0)
    var words: Span<u64> = unsafe { Span(big.address as *u64, count: 4) }
    words[0] = 11
    words[1] = 22
    words[2] = 33
    words[3] = 44
    expect(big.get() == 11 && words[1] == 22 && words[2] == 33 && words[3] == 44)
    big.release()
}
