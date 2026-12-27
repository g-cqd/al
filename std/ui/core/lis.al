/// Zero-allocation, formally verified `O(n log n)` patience-sorting Longest Increasing Subsequence
/// (`al.std.ui.core.lis`) for minimal-move keyed list reordering.
///
/// Marks a maximum-cardinality strictly increasing anchor subsequence (`keep[i] == 1`) inside a
/// caller-owned mask in zero heap allocations so UI reconcilers move only the mathematically minimal
/// `surviving - |LIS|` displaced items (e.g., `1` move when rotating `[0, 1, 2, 3, 4]` -> `[1, 2, 3, 4, 0]`).
///
/// ```al
/// let oldPos: Span<u32> = [3, LongestIncreasingSubsequence.noneIndex, 0, 1, 2]
/// var keep = Span<u8>(stack: 8)
/// LongestIncreasingSubsequence.mark(oldPos, count: 5, &keep) == 3 && keep[2] == 1
/// ```
proven mod al.std.ui.core.lis

/// Zero-allocation `O(n log n)` patience-sorting LIS kernel (`proven`, `no_alloc`, `no_recursion`).
pub struct LongestIncreasingSubsequence: Sendable {
    /// Sentinel value in `oldPos` indicating a newly inserted item that cannot be part of the LIS (`0xFFFF_FFFF`).
    pub static let noneIndex: u32 = 0xFFFF_FFFF
    /// Maximum sequence length supported in stack storage (`512`).
    pub static let maxLength: usize = 512

    /// Binary search in `tails[0..len)` for the smallest slot whose `oldPos[tails[mid]] >= target`.
    private static fun lowerBound(_ tails: Span<u32>, _ oldPos: Span<u32>, len: usize, target: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= 512 && len <= tails.count && oldPos.count <= 512
        ensures result <= len
    } {
        var lo: usize = 0
        var hi: usize = len
        while lo < hi invariant lo <= hi && hi <= len limit (hi -% lo) +% 1 {
            let mid: usize = lo +% ((hi -% lo) >> 1)
            let ti = tails[mid] as usize
            if ti < oldPos.count && oldPos[ti] < target {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        lo
    }

    /// Walks `prev` pointers backward from `tails[lisLen - 1]` to mark `keep[i] = 1` for every LIS member.
    private static fun backtrack(
        _ tails: Span<u32>,
        _ prev: Span<u32>,
        count n: usize,
        lisLen: usize,
        keep: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 512 && n <= keep.count && lisLen <= n && lisLen <= tails.count && n <= prev.count
        ensures result <= n
    } {
        if lisLen == 0 {
            return 0
        }
        var cur: u32 = tails[lisLen -% 1]
        var steps: usize = 0
        while cur != LongestIncreasingSubsequence.noneIndex && steps < lisLen invariant steps <= lisLen limit lisLen -% steps {
            let ci = cur as usize
            if ci < n {
                keep[ci] = 1
                cur = prev[ci]
            } else {
                cur = LongestIncreasingSubsequence.noneIndex
            }
            steps +%= 1
        }
        lisLen
    }

    /// Computes a boolean `keep[i] == 1` mask for a longest strictly increasing subsequence of `oldPos[0..n)`.
    /// Entries equal to `LongestIncreasingSubsequence.noneIndex` (`0xFFFF_FFFF`) are skipped and never marked `keep`.
    /// Returns the LIS length (`<= n`).
    pub static fun mark(_ oldPos: Span<u32>, count n: usize, keep: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires n <= 512 && n <= oldPos.count && n <= keep.count
        ensures result <= n
    } {
        for i in 0..n {
            keep[i] = 0
        }
        var tails = Span<u32>(stack: 512)
        var prev = Span<u32>(stack: 512)
        var lisLen: usize = 0
        for i in 0..n invariant lisLen <= i && lisLen <= n {
            let p: u32 = oldPos[i]
            if p != LongestIncreasingSubsequence.noneIndex && lisLen < n {
                let pos: usize = LongestIncreasingSubsequence.lowerBound(tails, oldPos, len: lisLen, target: p)
                prev[i] = pos > 0 ? tails[pos -% 1] : LongestIncreasingSubsequence.noneIndex
                tails[pos] = i as u32
                if pos == lisLen {
                    lisLen +%= 1
                }
            }
        }
        if lisLen > n {
            return n
        }
        LongestIncreasingSubsequence.backtrack(tails, prev, count: n, lisLen: lisLen, &keep)
    }
}

suite "al.std.ui.core.lis — Zero-Alloc O(n log n) Patience-Sorting LIS" {
    test "marks strictly increasing anchor subsequence and skips noneIndex entries" {
        let oldPos: Span<u32> = [3, LongestIncreasingSubsequence.noneIndex, 0, 1, 2, LongestIncreasingSubsequence.noneIndex]
        var keep = Span<u8>(stack: 8)
        let len: usize = LongestIncreasingSubsequence.mark(oldPos, count: 6, &keep)
        expect(len == 3 && keep[0] == 0 && keep[1] == 0 && keep[2] == 1 && keep[3] == 1 && keep[4] == 1 && keep[5] == 0)
    }

    test "handles empty, sorted, reversed & all-new sequences cleanly" {
        var keep = Span<u8>(stack: 8)
        let rev: Span<u32> = [4, 3, 2, 1, 0]
        let allNew: Span<u32> = [0xFFFF_FFFF, 0xFFFF_FFFF, 0xFFFF_FFFF]
        let sorted: Span<u32> = [0, 1, 2, 3, 4]
        expect(LongestIncreasingSubsequence.mark(rev, count: 0, &keep) == 0)
        expect(LongestIncreasingSubsequence.mark(allNew, count: 3, &keep) == 0)
        expect(LongestIncreasingSubsequence.mark(sorted, count: 5, &keep) == 5)
        let revLen: usize = LongestIncreasingSubsequence.mark(rev, count: 5, &keep)
        var keptCount: u32 = 0
        for i in 0..5 {
            keptCount +%= keep[i] as u32
        }
        expect(revLen == 1 && keptCount == 1)
    }
}
