/// Executable Phase 30 showcase: DiffGraph zero-trap binary search and deterministic PBT with resource budgets.
proven mod docs.snippets.phase30_blood_features

// al:region pbt_budget
use al.std.testing.pbt
use al.std.testing.property

/// Lower-bound binary search verified by DiffGraph for zero bounds traps in both loop and clamp.
pub fun lowerBound(_ sorted: Span<u64>, target: u64) -> usize
spec {
    effects no_alloc, no_recursion
    requires sorted.count > 0
    ensures  result < sorted.count
} {
    let n: usize = sorted.count
    var lo: usize = 0
    var hi: usize = n
    while lo < hi limit 64 {
        let mid: usize = lo +% ((hi -% lo) >> 1)
        if sorted[mid] < target {
            lo = mid +% 1
        } else {
            hi = mid
        }
    }
    lo < n ? lo : (n -% 1)
}

test "deterministic seeded property test with zero-alloc budget and shrinking" {
    var rng = SplitMix64(seed: 0xC0DE_2026)
    var budget = PbtBudget(maxHeapAllocs: 0, maxSteps: 64)
    let sorted: Span<u64> = [10, 20, 30, 40, 50, 60, 70, 80]

    for trial in 0..32 {
        let q: u64 = PbtGen.u64InRange(&rng, trial: trial as u32, lo: 0, hi: 100)
        let idx: usize = lowerBound(sorted, target: q)
        expect(idx < sorted.count)
        budget.recordSteps(1)
    }

    let token: u64 = PbtReplay.encode(seed32: 42, trial: 7, shrinks: 3)
    expect(PbtReplay.seedOf(token) == 42 && PbtReplay.trialOf(token) == 7)
    expect(PbtShrink.stepTowardU64(cur: 100, target: 0) == 50)
    expect(budget.withinBudget())
}
// al:endregion pbt_budget
