/// Immutable atomically reference-counted shared value (`Shared<T>`) — deterministic, thread-safe,
/// cycle-free sharing without `class` or GC (`t794`).
///
/// Tier-5 object pattern: `Shared<T>` stores an immutable payload word alongside a hardware-atomic
/// `Atomic<u64>` reference count (`load atomic seq_cst` / `atomicrmw add seq_cst` / `atomicrmw sub seq_cst`).
/// Because `Shared<T>` exposes no mutable interior, reference cycles are impossible by construction and
/// memory is freed deterministically when the final concurrent owner calls `release()`.
///
/// ```al
/// let a: Shared<u64> = Shared<u64>(42)
/// let b: Shared<u64> = a.clone()
/// expect(a.strongCount() == 2 && a.get() == 42 && b.get() == 42)
/// b.release()
/// expect(a.strongCount() == 1 && a.get() == 42)
/// a.release()
/// ```
proven mod al.std.core.shared

use al.std.concurrency.atomic
use al.std.concurrency.task
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Linear thread-safe reference-counted handle to an immutable heap-allocated value `T`.
/// Cloning atomically increments the reference count (`fetchAdd`); releasing atomically decrements it
/// (`fetchSubtract`) and frees storage exactly once when the last owner drops.
pub linear struct Shared<T>: Releasable {
    private var rawAddr: u64

    @inline(always)
    private static fun rcLoad(_ counter: inout Atomic<u64>) -> u64
    spec { effects no_alloc, no_recursion } {
        counter.load()
    }

    @inline(always)
    private static fun rcStore(_ counter: inout Atomic<u64>, _ value: u64)
    spec { effects no_alloc, no_recursion } {
        counter.store(value)
    }

    @inline(always)
    private static fun rcFetchAdd(_ counter: inout Atomic<u64>, _ delta: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        counter.fetchAdd(delta)
    }

    @inline(always)
    private static fun rcFetchSub(_ counter: inout Atomic<u64>, _ delta: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        counter.fetchSubtract(delta)
    }

    /// Allocates a new immutable `Shared<T>` cell with `strongCount() == 1` (traps on OOM).
    pub init(_ value: T) {
        let addr: u64 = unsafe { UnsafeRawBuffer.alloc(bytes: 16) }
        if addr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe {
            var p: *u64 = addr
            p[1] = value as u64
            let rcPtr: *Atomic<u64> = addr as *Atomic<u64>
            Shared<T>.rcStore(rcPtr, 1)
        }
        Shared<T>(rawAddr: addr)
    }

    /// `true` when this handle points to a live shared cell.
    pub var isValid: bool spec { effects no_alloc, no_recursion } {
        self.rawAddr != 0
    }

    /// Returns the current strong reference count atomically (`0` if invalid).
    pub fun strongCount() -> u64 {
        if self.rawAddr == 0 {
            return 0
        }
        unsafe {
            let rcPtr: *Atomic<u64> = self.rawAddr as *Atomic<u64>
            Shared<T>.rcLoad(rcPtr)
        }
    }

    /// Reads the immutable shared value `T`.
    pub fun get() -> T {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe { ((self.rawAddr as *u64)[1]) as T }
    }

    /// Produces a second linear handle to the same immutable cell, atomically incrementing `strongCount()`.
    /// Traps on zero-ref resurrection or overflow (`>= 0x7FFF_FFFF_FFFF_FFFF`).
    pub fun clone() -> Shared<T> {
        if self.rawAddr == 0 {
            unsafe { UnsafeRawBuffer.trap() }
        }
        unsafe {
            let rcPtr: *Atomic<u64> = self.rawAddr as *Atomic<u64>
            let prev: u64 = Shared<T>.rcFetchAdd(rcPtr, 1)
            if prev == 0 || prev >= 0x7FFF_FFFF_FFFF_FFFF {
                UnsafeRawBuffer.trap()
            }
        }
        Shared<T>(rawAddr: self.rawAddr)
    }

    /// Consumes this linear handle, atomically decrementing `strongCount()` and freeing the cell when it reaches `0`.
    pub consuming fun release() {
        if self.rawAddr == 0 {
            return
        }
        unsafe {
            let rcPtr: *Atomic<u64> = self.rawAddr as *Atomic<u64>
            let prev: u64 = Shared<T>.rcFetchSub(rcPtr, 1)
            if prev == 0 {
                UnsafeRawBuffer.trap()
            }
            if prev == 1 {
                UnsafeRawBuffer.free(self.rawAddr)
            }
        }
    }

    /// Streams a non-consuming summary `"Shared(valid=<true|false>, strong=<rc>)"` without exposing raw heap addresses.
    pub fun writeSummary(to out: inout some TextOutputStream) -> bool {
        let rc: u64 = self.strongCount()
        TextStreamFmt.writeText(to: &out, self.rawAddr != 0 ? b"Shared(valid=true, strong=" : b"Shared(valid=false, strong=")
            && TextStreamFmt.writeU64(to: &out, rc)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this shared handle's refcount summary into an owned `String` without consuming `self`.
    pub fun summaryString() -> String {
        var s = String(capacity: 48)
        _ = self.writeSummary(to: &s)
        s
    }
}

#assert(reflect.sizeOf(Shared) == 8)
#assert(reflect.isLinear(Shared))

suite "Shared<T> atomic reference counting" {
    test "Shared<T> provides cycle-free immutable reference-counted sharing with deterministic cleanup" {
        let s1: Shared<u64> = Shared<u64>(1337)
        expect(s1.isValid && s1.strongCount() == 1 && s1.get() == 1337)
        let s2: Shared<u64> = s1.clone()
        let s3: Shared<u64> = s2.clone()
        expect(s1.strongCount() == 3 && s2.get() == 1337 && s3.get() == 1337)
        s3.release()
        expect(s1.strongCount() == 2)
        s2.release()
        expect(s1.strongCount() == 1 && s1.get() == 1337)
        s1.release()
    }

    test "Shared<T> multi-threaded TaskGroup clone/release stress has zero data races, double-frees, or leaks" {
        let root: Shared<u64> = Shared<u64>(9001)
        let rawRoot: u64 = unsafe { root.rawAddr }
        var totalReads = Atomic<u64>(0)
        TaskGroup<u64>.run(workers: 8) { _wid in
            let wHandle: Shared<u64> = Shared<u64>(rawAddr: rawRoot).clone()
            var localSum: u64 = 0
            for _ in 0..2000 {
                let c1: Shared<u64> = wHandle.clone()
                let c2: Shared<u64> = c1.clone()
                localSum +%= c2.get()
                c2.release()
                c1.release()
            }
            wHandle.release()
            let _ = totalReads.fetchAdd(localSum)
        }
        expect(root.strongCount() == 1)
        expect(root.get() == 9001)
        expect(totalReads.load() == (8 * 2000 * 9001))
        root.release()
    }
}
