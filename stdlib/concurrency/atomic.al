/// Hardware atomic primitives (`Atomic<T>`) lowering to ARM64 LSE (`LDAR`/`STLR`/`LDADDAL`/`CASAL`) and ABA-safe CAS packing.
mod al.std.concurrency.atomic

/// C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic<T>`.
pub enum MemoryOrder: u8 {
    case relaxed = 0
    case acquire = 1
    case release = 2
    case acq_rel = 3
    case seq_cst = 4

    /// Returns `true` when `order` guarantees acquire visibility for subsequent reads.
    pub fun has_acquire(_ order: u8) -> bool
    spec {
        requires order <= 4
        ensures  result == (order == 1 || order == 3 || order == 4)
    } {
        order == 1 || order == 3 || order == 4
    }

    /// Returns `true` when `order` guarantees release visibility for prior writes.
    pub fun has_release(_ order: u8) -> bool
    spec {
        requires order <= 4
        ensures  result == (order == 2 || order == 3 || order == 4)
    } {
        order == 2 || order == 3 || order == 4
    }
}

/// Hardware lock-free atomic value (`Atomic<T>`) lowering directly to ARM64 LSE instructions:
///   - `load()`             -> `load atomic acquire` (`LDAR`)
///   - `store(v)`           -> `store atomic release` (`STLR`)
///   - `fetch_add(d)`       -> `atomicrmw add acq_rel` (`LDADDAL`)
///   - `fetch_sub(d)`       -> `atomicrmw sub acq_rel` (`LDADDAL`)
///   - `compare_exchange()` -> `cmpxchg acq_rel acquire` (`CASAL`)
pub struct Atomic<T> {
    var value: T

    /// Creates a new hardware atomic initialized to `initial`.
    pub fun create(_ initial: T) -> Atomic<T>
    spec { ensures result.value == initial } {
        Atomic<T>(value: initial)
    }

    /// Packs a 16-bit ABA generation counter and 16-bit slot index into one 32-bit atomic word.
    pub fun pack_aba(_ gen: u16, index idx: u16) -> u32
    spec {
        ensures ((result & 0xFFFF) as u16) == idx
        ensures (((result >> 16) & 0xFFFF) as u16) == gen
    } {
        ((gen as u32) << 16) | (idx as u32)
    }

    /// Extracts the 16-bit slot index from a packed ABA atomic word.
    pub fun unpack_aba_index(_ word: u32) -> u16
    spec { ensures result == ((word & 0xFFFF) as u16) } {
        (word & 0xFFFF) as u16
    }

    /// Extracts the 16-bit monotonic generation counter from a packed ABA atomic word.
    pub fun unpack_aba_gen(_ word: u32) -> u16
    spec { ensures result == (((word >> 16) & 0xFFFF) as u16) } {
        ((word >> 16) & 0xFFFF) as u16
    }

    /// Models an atomic compare-and-swap transition on a lock-free state word.
    pub fun cas_step(_ current: u32, expected: u32, desired: u32) -> u32
    spec {
        ensures (current == expected) ==> (result == desired)
        ensures (current != expected) ==> (result == current)
    } {
        current == expected ? desired : current
    }
}

suite "MemoryOrder & Hardware Atomic<T>" {
    test "MemoryOrder predicates, ABA packing, and CAS model" {
        let w: u32 = Atomic<u32>.pack_aba(7, index: 42)
        MemoryOrder.has_acquire(1)
            && MemoryOrder.has_acquire(3)
            && !MemoryOrder.has_acquire(2)
            && MemoryOrder.has_release(2)
            && MemoryOrder.has_release(4)
            && Atomic<u32>.unpack_aba_gen(w) == 7
            && Atomic<u32>.unpack_aba_index(w) == 42
            && Atomic<u32>.cas_step(10, expected: 10, desired: 20) == 20
            && Atomic<u32>.cas_step(10, expected: 99, desired: 20) == 10
    }

    test "Hardware Atomic<u64> executes real LLVM load/store/fetch_add/fetch_sub/cmpxchg" {
        var counter: Atomic<u64> = Atomic<u64>.create(10)
        let prev1: u64 = counter.fetch_add(5)
        let prev2: u64 = counter.fetch_sub(3)
        let swapped: bool = counter.compare_exchange(expected: 12, desired: 99)
        let failed: bool = counter.compare_exchange(expected: 12, desired: 0)
        counter.store(123)
        prev1 == 10 && prev2 == 15 && swapped && !failed && counter.load() == 123
    }
}
