/// VeriGate Chapter 10: Suites, DiffGraph zero-trap routing lookup, and deterministic PBT with zero-alloc budgets.
// al:region routing_pbt
proven mod verigate.ops

use al.std.core.error
use al.std.testing.expect
use al.std.testing.pbt
use al.std.testing.property

/// Lower-bound routing table lookup verified by DiffGraph for zero bounds traps.
pub fun routeLowerBound(_ table: Span<u64>, key: u64) -> usize
spec {
    effects no_alloc, no_recursion
    requires table.count > 0
    ensures  result < table.count
} {
    let n: usize = table.count
    var lo: usize = 0
    var hi: usize = n
    while lo < hi limit 64 {
        let mid: usize = lo +% ((hi -% lo) >> 1)
        if table[mid] < key {
            lo = mid +% 1
        } else {
            hi = mid
        }
    }
    lo < n ? lo : (n -% 1)
}

suite "VeriGate routing invariants" {
    test "verifies range and floating-point tolerance" {
        expect(Expect.inRangeI64(42, from: 0, to: 100))
        require(Expect.nearF32(0.1 + 0.2, 0.3, tolerance: 0.0001))
    }

    throws test "propagates checked math errors cleanly" {
        let q: u64 = try CheckedMath.divide(100, by: 4)
        expect(q == 25)
    }

    test "deterministic seeded PBT with zero-alloc budget and shrinking" {
        var rng = SplitMix64(seed: 0xC0DE_2026)
        var budget = PbtBudget(maxHeapAllocs: 0, maxSteps: 64)
        let table: Span<u64> = [10, 20, 30, 40, 50, 60, 70, 80]

        for trial in 0..32 {
            let key: u64 = PbtGen.u64InRange(&rng, trial: trial as u32, lo: 0, hi: 100)
            let idx: usize = routeLowerBound(table, key: key)
            expect(idx < table.count)
            budget.recordSteps(1)
        }

        let token: u64 = PbtReplay.encode(seed32: 42, trial: 7, shrinks: 3)
        expect(PbtReplay.seedOf(token) == 42 && PbtReplay.trialOf(token) == 7)
        expect(PbtShrink.stepTowardU64(cur: 100, target: 0) == 50)
        expect(budget.withinBudget())
    }
}
// al:endregion routing_pbt
