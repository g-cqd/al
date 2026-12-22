/// `al.std.core.niche_pack` — Zero-allocation invariant niche-tag compressed `Optional<u32>`
/// arrays (`proven`, `no_alloc`, `no_recursion`), materializing Study 30 F2 (`11.29x` speedup on
/// `Optional<ModQ>` by compressing `16 B -> 4 B` using `ProofOpt.nicheSentinel` and unlocking
/// branchless SIMD/auto-vectorized reductions).
proven mod al.std.core.niche_pack

use al.std.compiler.proof_opt

/// Zero-overhead niche-compressed `Optional<u32>` array helpers (`4 bytes/element`).
/// Uses `sentinel` certified by `ProofOpt.nicheSentinel(minVal, maxVal, bitWidth: 32)` so any
/// element equal to `sentinel` encodes `.none` and every other value is a valid bounded `u32`.
pub struct NichePackedU32: Sendable {
    /// Initializes `slots[0..len)` to `.none` (`sentinel`).
    pub static fun fillNone(slots: inout Span<u32>, len: usize, sentinel: u32)
    spec {
        effects no_alloc, no_recursion
        requires len <= slots.count && len <= 1_000_000
    } {
        for i in 0..len {
            slots[i] = sentinel
        }
    }

    /// Stores `.some(value)` at `slots[index]`, failing closed (`false`) if `value` violates `[minVal, maxVal]`
    /// or collides with `sentinel`.
    pub static fun setSome(
        slots: inout Span<u32>,
        index: usize,
        value: u32,
        minVal: u32,
        maxVal: u32,
        sentinel: u32
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if index >= slots.count || value < minVal || value > maxVal || value == sentinel {
            return false
        }
        slots[index] = value
        true
    }

    /// Stores `.none` (`sentinel`) at `slots[index]`.
    pub static fun setNone(slots: inout Span<u32>, index: usize, sentinel: u32)
    spec {
        effects no_alloc, no_recursion
        requires index < slots.count
    } {
        slots[index] = sentinel
    }

    /// Returns `true` iff `slots[index]` holds `.some(...)`.
    pub static fun isSome(_ slots: Span<u32>, index: usize, sentinel: u32) -> bool
    spec {
        effects no_alloc, no_recursion
        requires index < slots.count
    } {
        slots[index] != sentinel
    }

    /// Branchless unwrap: returns `slots[index]` if present, else `fallback`.
    pub static fun getOr(_ slots: Span<u32>, index: usize, sentinel: u32, fallback: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires index < slots.count
    } {
        let v: u32 = slots[index]
        v != sentinel ? v : fallback
    }

    /// Branchless auto-vectorizable sum of all `.some` values in `slots[0..len)` (Study 30 F2 kernel).
    pub static fun sumPresent(_ slots: Span<u32>, len: usize, sentinel: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires len <= slots.count && len <= 1_000_000
    } {
        var total: u64 = 0
        for i in 0..len {
            let v: u32 = slots[i]
            total +%= v != sentinel ? (v as u64) : 0
        }
        total
    }

    /// Counts `.some` elements in `slots[0..len)` without branch mispredictions.
    pub static fun countPresent(_ slots: Span<u32>, len: usize, sentinel: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= slots.count && len <= 1_000_000
        ensures result <= len
    } {
        var count: usize = 0
        for i in 0..len invariant count <= i {
            count +%= slots[i] != sentinel ? 1 : 0
        }
        count
    }
}

suite "al.std.core.niche_pack — Study 30 F2 Invariant Niche-Tag Compression (4B Optional<ModQ>)" {
    test "packs Optional<ModQ> (Q=3329) at 4B/element using ProofOpt.nicheSentinel & sums branchlessly" {
        let layout: NicheLayout = ProofOpt.nicheSentinel(minVal: 0, maxVal: 3328, bitWidth: 32)
        expect(layout.hasNiche && layout.compactBytes == 4)
        let sentinel = layout.sentinel as u32

        var arr = Span<u32>(stack: 16)
        NichePackedU32.fillNone(&arr, len: 16, sentinel: sentinel)
        expect(NichePackedU32.setSome(&arr, index: 0, value: 100, minVal: 0, maxVal: 3328, sentinel: sentinel))
        expect(NichePackedU32.setSome(&arr, index: 3, value: 3328, minVal: 0, maxVal: 3328, sentinel: sentinel))
        expect(NichePackedU32.setSome(&arr, index: 7, value: 0, minVal: 0, maxVal: 3328, sentinel: sentinel))
        // Out-of-invariant value 3329 rejected fail-closed
        expect(!NichePackedU32.setSome(&arr, index: 2, value: 3329, minVal: 0, maxVal: 3328, sentinel: sentinel))

        expect(NichePackedU32.countPresent(arr, len: 16, sentinel: sentinel) == 3)
        expect(NichePackedU32.sumPresent(arr, len: 16, sentinel: sentinel) == 3428)
        expect(NichePackedU32.getOr(arr, index: 1, sentinel: sentinel, fallback: 77) == 77)
        expect(NichePackedU32.getOr(arr, index: 3, sentinel: sentinel, fallback: 77) == 3328)
    }
}
