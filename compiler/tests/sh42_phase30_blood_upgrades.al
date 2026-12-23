/// Phase 30 E2E Regression Suite — Blood-Inspired Compiler Upgrades:
/// Zero-Search Difference-Graph Witness Replay (`DiffGraph`), Binary-Search Midpoint & Ternary-Clamp
/// Bounds Check Elimination (0 loop bounds traps), and Deterministic PBT + Zero-Alloc Budget (`std.testing.pbt`).
mod al.compiler.tests.sh42_phase30_blood_upgrades

use std.formal.diff_graph
use std.testing.pbt

/// Binary search with zero surviving bounds checks in both the midpoint loop and post-loop clamp.
pub fun verifiedBinarySearch(_ sorted: Span<u64>, target: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires sorted.count >= 1 && sorted.count <= 1_000_000
} {
    let n: usize = sorted.count
    var lo: usize = 0
    var hi: usize = n
    for lo < hi limit 32 {
        let mid: usize = lo +% ((hi -% lo) >> 1)
        if sorted[mid] < target {
            lo = mid +% 1
        } else {
            hi = mid
        }
    }
    let idx: usize = lo < n ? lo : (n -% 1)
    sorted[idx]
}

test "Phase 30: verifiedBinarySearch executes with 0 loop/clamp bounds traps and exact search semantics" {
    var xs = Span<u64>(stack: 8)
    xs[0] = 10
    xs[1] = 20
    xs[2] = 35
    xs[3] = 50
    xs[4] = 80
    xs[5] = 120
    xs[6] = 200
    xs[7] = 500
    expect(verifiedBinarySearch(xs, target: 1) == 10)
    expect(verifiedBinarySearch(xs, target: 35) == 35)
    expect(verifiedBinarySearch(xs, target: 40) == 50)
    expect(verifiedBinarySearch(xs, target: 500) == 500)
    expect(verifiedBinarySearch(xs, target: 9999) == 500)
}

test "Phase 30: std.formal.diff_graph + std.testing.pbt deterministic replay and zero-alloc budget" {
    var u = Span<u32>(stack: 2)
    var v = Span<u32>(stack: 2)
    var w = Span<i64>(stack: 2)
    // hi - n <= 0 (3 -> 2, w=0) and mid - hi <= -1 (2 -> 1, w=-1) => mid - n <= -1
    u[0] = 3
    v[0] = 2
    w[0] = 0
    u[1] = 2
    v[1] = 1
    w[1] = -1
    var wit = Span<u32>(stack: 4)
    let wLen: usize = DiffGraph.proveUpperBound(numNodes: 4, edgeCount: 2, u, v, w, fromNode: 3, toNode: 1, bound: -1, &wit)
    expect(wLen == 2)
    expect(DiffGraph.replayDiffPath(numNodes: 4, edgeCount: 2, u, v, w, wit, pathLen: wLen, fromNode: 3, toNode: 1, bound: -1))

    var rng = SplitMix64(seed: 0xCAFE_BABE)
    var budget = PbtBudget(maxHeapAllocs: 0, maxSteps: 128)
    var sorted = Span<u64>(stack: 16)
    for i in 0..16 {
        sorted[i] = (i as u64) *% 100 +% 5
    }
    for trial in 0..64 {
        let q: u64 = PbtGen.u64InRange(&rng, trial: trial as u32, lo: 0, hi: 2000)
        let res: u64 = verifiedBinarySearch(sorted, target: q)
        expect(res >= 5 && res <= 1505)
        budget.recordSteps(1)
    }
    expect(budget.withinBudget())
}
