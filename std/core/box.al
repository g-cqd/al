/// Single-owner heap-allocated linear box (`Box<T>`) — deterministic heap object ownership without `class` or GC.
///
/// Use `Box<T>` when a value needs a stable heap address, off-stack storage, or owned dynamic lifetime
/// while preserving `al`'s strict single-owner linear verification and zero-GC deterministic cleanup.
///
/// ```al
/// var b = Box<u64>.create(42)
/// expect(b.isValid() && b.get() == 42)
/// b.set(99)
/// let v: u64 = b.take()
/// expect(v == 99)
/// ```
proven mod al.std.core.box

use al.std.core.ops

/// Unique single-owner heap box holding one 64-bit value word of type `T`.
/// Must be consumed via `take()` or `release()` (automatic RAII on scope exit).
pub linear struct Box<T>: Releasable {
    private var rawAddr: u64

    /// Allocates a new heap slot initialized with `value` (traps on OOM).
    pub static fun create(_ value: T) -> Box<T> {
        let addr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 8) }
        if addr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe {
            var p: *u64 = addr
            p[0] = value as u64
        }
        Box<T>(rawAddr: addr)
    }

    /// Returns `true` when this box owns a non-null heap allocation.
    pub fun isValid() -> bool
    spec { effects no_alloc, no_recursion } {
        self.rawAddr != 0
    }

    /// Returns the stable heap address of the boxed value (`0` if unallocated).
    pub fun address() -> u64
    spec { effects no_alloc, no_recursion } {
        self.rawAddr
    }

    /// Loads a copy of the boxed value `T`.
    pub fun get() -> T {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { ((self.rawAddr as *u64)[0]) as T }
    }

    /// Replaces the boxed value in place without reallocating.
    pub mutating fun set(_ value: T) {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe {
            var p: *u64 = self.rawAddr
            p[0] = value as u64
        }
    }

    /// Consumes the linear `Box<T>`, frees its heap slot, and returns the contained value.
    pub consuming fun take() -> T {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        let v: T = unsafe { ((self.rawAddr as *u64)[0]) as T }
        unsafe { UnsafeRawBuffer.free(self.rawAddr) }
        v
    }

    /// Consumes the linear `Box<T>` and frees its heap storage deterministically.
    pub consuming fun release() {
        if self.rawAddr != 0 {
            unsafe { UnsafeRawBuffer.free(self.rawAddr) }
        }
    }
}

test "Box<T> provides deterministic single-owner heap storage without class or GC" {
    var b = Box<u64>.create(100)
    expect(b.isValid() && b.address() != 0 && b.get() == 100)
    b.set(250)
    expect(b.get() == 250)
    let taken: u64 = b.take()
    expect(taken == 250)

    var b2 = Box<i64>.create(-7)
    expect(b2.get() == -7)
    b2.release()
}
