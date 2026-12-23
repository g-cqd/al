/// Phase 30 Red-TDD Fixture `B1` — Binary Search Difference-Graph Bounds Elimination (`Blood` parity).
///
/// Target: with `lo < hi <= arr.count`, `mid = lo +% ((hi -% lo) >> 1)` satisfies `mid < arr.count`,
/// and post-loop `idx = lo < n ? lo : n -% 1` satisfies `idx < arr.count`.
/// Difference-constraint propagation eliminates 100% of dynamic bounds traps (`0` trap branches in IR,
/// `0` `brk #0x1` in ARM64 ASM, `al profile --prove` reporting `100% loop-proved`).
proven mod fixtures.verify.pco.bsearch_diff_graph

/// Binary search over sorted `arr` returning the lower-bound index (`0..arr.count`).
pub fun pcoBinarySearch(_ arr: Span<u64>, target: u64) -> usize
spec {
    effects no_alloc, no_recursion
    requires arr.count >= 1 && arr.count <= 1_000_000
    ensures result <= arr.count
} {
    let n: usize = arr.count
    var lo: usize = 0
    var hi: usize = n
    for lo < hi limit 64 {
        let mid: usize = lo +% ((hi -% lo) >> 1)
        if arr[mid] < target {
            lo = mid +% 1
        } else {
            hi = mid
        }
    }
    lo
}

/// Clamped binary-search lookup returning the nearest element (`arr[lo < n ? lo : n - 1]`).
pub fun pcoBinarySearchClamped(_ arr: Span<u64>, target: u64) -> u64
spec {
    effects no_alloc, no_recursion
    requires arr.count >= 1 && arr.count <= 1_000_000
} {
    let n: usize = arr.count
    let lo: usize = pcoBinarySearch(arr, target: target)
    let idx: usize = lo < n ? lo : (n -% 1)
    arr[idx]
}

suite "Phase 30 B1 — Binary Search Difference-Graph Bounds Elimination" {
    test "pcoBinarySearch and pcoBinarySearchClamped return exact lower-bound indices and values" {
        let xs: Span<u64> = [2, 5, 9, 14, 21, 33, 42, 88]
        expect(pcoBinarySearch(xs, target: 1) == 0)
        expect(pcoBinarySearch(xs, target: 2) == 0)
        expect(pcoBinarySearch(xs, target: 14) == 3)
        expect(pcoBinarySearch(xs, target: 42) == 6)
        expect(pcoBinarySearch(xs, target: 99) == 8)
        expect(pcoBinarySearchClamped(xs, target: 20) == 21)
        expect(pcoBinarySearchClamped(xs, target: 99) == 88)
    }
}
