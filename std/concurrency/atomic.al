/// Hardware atomic primitives (`Atomic<T>`) lowering to ARM64 LSE (`LDAR`/`STLR`/`LDADDAL`/`CASAL`) and ABA-safe CAS packing.
///
/// ```al
/// let packed: u32 = Atomic<u32>.packABA(7, index: 42)
/// expect(Atomic<u32>.unpackABAGeneration(packed) == 7 && Atomic<u32>.unpackABAIndex(packed) == 42)
/// ```
proven mod al.std.concurrency.atomic

use al.std.core.protocols
use al.std.text.text_stream

/// C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic<T>`.
pub enum MemoryOrder: u8, Equatable, TextOutputStreamable, Sendable {
    case relaxed = 0
    case acquire = 1
    case release = 2
    case acquireRelease = 3
    case sequentialConsistent = 4

    /// Returns `true` when `order` guarantees acquire visibility for subsequent reads.
    pub static fun hasAcquire(_ order: u8) -> bool
    spec {
        requires order <= 4
        ensures result == (order == 1 || order == 3 || order == 4)
    } {
        order == 1 || order == 3 || order == 4
    }

    /// Returns `true` when `order` guarantees release visibility for prior writes.
    pub static fun hasRelease(_ order: u8) -> bool
    spec {
        requires order <= 4
        ensures result == (order == 2 || order == 3 || order == 4)
    } {
        order == 2 || order == 3 || order == 4
    }

    /// `TextOutputStreamable`: streams canonical ordering name (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        switch self {
            case .relaxed { TextStreamFmt.writeText(to: &out, b"relaxed") }
            case .acquire { TextStreamFmt.writeText(to: &out, b"acquire") }
            case .release { TextStreamFmt.writeText(to: &out, b"release") }
            case .acquireRelease { TextStreamFmt.writeText(to: &out, b"acquireRelease") }
            case .sequentialConsistent { TextStreamFmt.writeText(to: &out, b"sequentialConsistent") }
        }
    }
}

/// Hardware lock-free atomic value (`Atomic<T>`) lowering directly to LLVM/ARM64/x86-64 atomic instructions:
///   - `load()`             -> `load atomic seq_cst` (`LDAR`)
///   - `store(v)`           -> `store atomic seq_cst` (`STLR`)
///   - `fetchAdd(d)`        -> `atomicrmw add seq_cst` (`LDADDAL`)
///   - `fetchSubtract(d)`   -> `atomicrmw sub seq_cst` (`LDADDAL`)
///   - `compareExchange()`  -> `cmpxchg seq_cst seq_cst` (`CASAL`)
/// Use `MemoryOrder` with weak-memory verification (`std/formal/weak_memory.al`) when relaxing orderings.
pub struct Atomic<T> {
    var value: T

    /// Creates a new hardware atomic initialized to `initial`.
    pub init(_ initial: T)
    spec { ensures result.value == initial } {
        Atomic<T>(value: initial)
    }

    /// Packs a 16-bit ABA generation counter and 16-bit slot index into one 32-bit atomic word.
    pub static fun packABA(_ gen: u16, index idx: u16) -> u32
    spec {
        ensures ((result & 0xFFFF) as u16) == idx
        ensures (((result >> 16) & 0xFFFF) as u16) == gen
    } {
        ((gen as u32) << 16) | (idx as u32)
    }

    /// Extracts the 16-bit slot index from a packed ABA atomic word.
    pub static fun unpackABAIndex(_ word: u32) -> u16
    spec { ensures result == ((word & 0xFFFF) as u16) } {
        (word & 0xFFFF) as u16
    }

    /// Extracts the 16-bit monotonic generation counter from a packed ABA atomic word.
    pub static fun unpackABAGeneration(_ word: u32) -> u16
    spec { ensures result == (((word >> 16) & 0xFFFF) as u16) } {
        ((word >> 16) & 0xFFFF) as u16
    }

    /// Models an atomic compare-and-swap transition on a lock-free state word.
    pub static fun compareAndSwapStep(_ current: u32, expected: u32, desired: u32) -> u32
    spec {
        ensures (current == expected) ==> (result == desired)
        ensures (current != expected) ==> (result == current)
    } {
        current == expected ? desired : current
    }
}

suite "MemoryOrder & Hardware Atomic<T>" {
    test "MemoryOrder predicates, ABA packing, and CAS model" {
        let w: u32 = Atomic<u32>.packABA(7, index: 42)
        expect(MemoryOrder.hasAcquire(1))
        expect(MemoryOrder.hasAcquire(3))
        expect(!MemoryOrder.hasAcquire(2))
        expect(MemoryOrder.hasRelease(2))
        expect(MemoryOrder.hasRelease(4))
        expect(Atomic<u32>.unpackABAGeneration(w) == 7)
        expect(Atomic<u32>.unpackABAIndex(w) == 42)
        expect(Atomic<u32>.compareAndSwapStep(10, expected: 10, desired: 20) == 20)
        expect(Atomic<u32>.compareAndSwapStep(10, expected: 99, desired: 20) == 10)
    }

    test "Hardware Atomic<u64> executes real LLVM load/store/fetch_add/fetch_sub/cmpxchg" {
        var counter = Atomic<u64>(10)
        let prev1: u64 = counter.fetchAdd(5)
        let prev2: u64 = counter.fetchSubtract(3)
        let swapped: bool = counter.compareExchange(expected: 12, desired: 99)
        let failed: bool = counter.compareExchange(expected: 12, desired: 0)
        counter.store(123)
        expect(prev1 == 10)
        expect(prev2 == 15)
        expect(swapped)
        expect(!failed)
        expect(counter.load() == 123)
    }
}
