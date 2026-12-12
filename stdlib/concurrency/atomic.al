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

/// Lock-free atomic state transitions & ABA-safe tagged generation word helpers.
pub struct Atomic<T> {
    var value: T

    /// Packs a 16-bit ABA generation counter and 16-bit slot index into one 32-bit atomic word.
    pub fun pack_aba(_ gen: u16, index idx: u16) -> u32
    spec {
        ensures ((result & 0xFFFF) as u16) == idx
        ensures (((result >> 16) & 0xFFFF) as u16) == gen
    } {
        ((gen as u32) << 16) | (idx as u32)
    }

    /// Extracts the 16-bit slot index from a packed ABA atomic word.
    pub fun unpack_aba_index(_ word: u32) -> u16 {
        (word & 0xFFFF) as u16
    }

    /// Extracts the 16-bit monotonic generation counter from a packed ABA atomic word.
    pub fun unpack_aba_gen(_ word: u32) -> u16 {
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

suite "MemoryOrder & Atomic<T>" {
    test "MemoryOrder predicates, ABA packing, and CAS step" {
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
}
