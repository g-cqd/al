/// Immutable reference-counted shared value (`Shared<T>`) — deterministic cycle-free sharing without `class` or GC.
///
/// Tier-5 object pattern: `Shared<T>` stores an immutable payload word alongside a heap reference count.
/// Because `Shared<T>` exposes no mutable interior, reference cycles are impossible by construction and
/// memory is freed deterministically when the final owner calls `release()`.
///
/// ```al
/// let a: Shared<u64> = Shared<u64>.create(42)
/// let b: Shared<u64> = a.clone()
/// expect(a.strongCount() == 2 && a.get() == 42 && b.get() == 42)
/// b.release()
/// expect(a.strongCount() == 1 && a.get() == 42)
/// a.release()
/// ```
proven mod al.std.core.shared

use al.std.core.ops

/// Linear reference-counted handle to an immutable heap-allocated value `T`.
/// Cloning increments the reference count; releasing decrements it and frees storage on the final drop.
pub linear struct Shared<T>: Releasable {
    private var rawAddr: u64

    /// Allocates a new immutable `Shared<T>` cell with `strongCount() == 1` (traps on OOM).
    pub static fun create(_ value: T) -> Shared<T> {
        let addr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 16) }
        if addr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe {
            var p: *u64 = addr
            p[0] = 1
            p[1] = value as u64
        }
        Shared<T>(rawAddr: addr)
    }

    /// Returns `true` when this handle points to a live shared cell.
    pub fun isValid() -> bool
    spec { effects no_alloc, no_recursion } {
        self.rawAddr != 0
    }

    /// Returns the current strong reference count (`0` if invalid).
    pub fun strongCount() -> u64 {
        if self.rawAddr == 0 {
            return 0
        }
        unsafe {
            let cell: Span<u64> = UnsafeRawBuffer.makeSpan<u64>(self.rawAddr as Str, 2)
            UnsafeRawBuffer.atomicLoad(cell, at: 0)
        }
    }

    /// Reads the immutable shared value `T`.
    pub fun get() -> T {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { ((self.rawAddr as *u64)[1]) as T }
    }

    /// Produces a second linear handle to the same immutable cell, incrementing `strongCount()`.
    pub fun clone() -> Shared<T> {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe {
            var cell: Span<u64> = UnsafeRawBuffer.makeSpan<u64>(self.rawAddr as Str, 2)
            let prev: u64 = UnsafeRawBuffer.atomicLoad(cell, at: 0)
            if prev == 0 || prev >= 0x7FFF_FFFF_FFFF_FFFF {
                UnsafeRawBuffer.trap()
            }
            UnsafeRawBuffer.atomicStore(&cell, at: 0, prev +% 1)
        }
        Shared<T>(rawAddr: self.rawAddr)
    }

    /// Consumes this linear handle, decrementing `strongCount()` and freeing the cell when it reaches `0`.
    pub consuming fun release() {
        if self.rawAddr == 0 {
            return
        }
        unsafe {
            var cell: Span<u64> = UnsafeRawBuffer.makeSpan<u64>(self.rawAddr as Str, 2)
            let prev: u64 = UnsafeRawBuffer.atomicLoad(cell, at: 0)
            if prev <= 1 {
                UnsafeRawBuffer.atomicStore(&cell, at: 0, 0)
                UnsafeRawBuffer.free(self.rawAddr)
            } else {
                UnsafeRawBuffer.atomicStore(&cell, at: 0, prev -% 1)
            }
        }
    }
}

#assert(reflect.sizeOf(Shared) == 8)
#assert(reflect.isLinear(Shared))

test "Shared<T> provides cycle-free immutable reference-counted sharing with deterministic cleanup" {
    let s1: Shared<u64> = Shared<u64>.create(1337)
    expect(s1.isValid() && s1.strongCount() == 1 && s1.get() == 1337)
    let s2: Shared<u64> = s1.clone()
    let s3: Shared<u64> = s2.clone()
    expect(s1.strongCount() == 3 && s2.get() == 1337 && s3.get() == 1337)
    s3.release()
    expect(s1.strongCount() == 2)
    s2.release()
    expect(s1.strongCount() == 1 && s1.get() == 1337)
    s1.release()
}
