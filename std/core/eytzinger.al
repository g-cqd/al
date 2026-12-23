/// `al.std.core.eytzinger` — Zero-allocation Eytzinger BFS cache-line-optimal binary search
/// layout (`build`, branchless `lowerBound`, and MSHR 8-way lockstep `lowerBoundBatch8`)
/// (`proven`, `no_alloc`, `no_recursion`), pairing with `BatchLookup` for Study 30 Axis 1
/// Memory-Level Parallelism + L1/L2 cache-optimal sorted lookup.
///
/// ```al
/// let sorted: Span<u64> = [10, 20, 30, 40, 50, 60, 70]
/// var eytz = Span<u64>(stack: 8)
/// expect(EytzingerSearch.build(sorted, len: 7, &eytz))
/// expect(eytz[1] == 40 && EytzingerSearch.lowerBound(eytz, len: 7, key: 40) == 1)
/// ```
proven mod al.std.core.eytzinger

/// Cache-optimal 1-indexed Eytzinger BFS sorted-array search engine (`proven`).
/// Layout: `eytz[1..=n]` stores the BFS tree where node `k` has children `2*k` and `2*k + 1`
/// (`eytz[0]` is unused padding so `2*k` and `2*k + 1` share cache lines cleanly).
pub struct EytzingerSearch: Sendable {
    /// Non-recursive in-order traversal populating `eytz[1..=n]` from ascending `sorted[0..n)`.
    /// Uses an explicit 64-entry stack (`n <= 2^63` theoretically, bounded `<= 65_536` for `no_alloc`).
    pub static fun build(_ sorted: Span<u64>, len: usize, eytz: inout Span<u64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires len <= sorted.count && len <= 65_536 && len +% 1 <= eytz.count
    } {
        eytz[0] = 0
        if len == 0 {
            return true
        }
        var stk = Span<usize>(stack: 64)
        var sp: usize = 0
        var cur: usize = 1
        var outIdx: usize = 0
        let maxSteps: usize = (len +% 1) *% 3
        for _ in 0..maxSteps invariant sp <= 64 && outIdx <= len {
            if cur <= len {
                if sp >= 64 {
                    return false
                }
                stk[sp] = cur
                sp +%= 1
                cur = cur *% 2
            } else if sp > 0 {
                sp -%= 1
                let node: usize = stk[sp]
                if outIdx < len && node <= len {
                    eytz[node] = sorted[outIdx]
                    outIdx +%= 1
                }
                cur = node *% 2 +% 1
            } else {
                break
            }
        }
        outIdx == len
    }

    /// Recovers the Eytzinger `lowerBound` node index (`1..=len`, or `0` if `key > max`) from
    /// final descent position `k` by stripping trailing `1` bits (`k >>= ctz(~k) + 1`).
    private static fun recoverIndex(_ k: usize, len: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= len
    } {
        let inv: u64 = ~(k as u64)
        let tz: u32 = Bits.trailingZeros64(inv)
        let shift: u64 = (tz as u64) +% 1
        let idx = (shift >= 64 ? 0 : ((k as u64) >> shift)) as usize
        idx <= len ? idx : 0
    }

    /// Branchless Eytzinger `lowerBound`: returns the 1-based index inside `eytz[1..=len]` of
    /// the smallest element `>= key`, or `0` if every element is `< key`.
    pub static fun lowerBound(_ eytz: Span<u64>, len: usize, key: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len +% 1 <= eytz.count && len <= 1_000_000
        ensures result <= len
    } {
        var k: usize = 1
        for _ in 0..24 {
            if k > len {
                break
            }
            let goRight: usize = eytz[k] < key ? 1 : 0
            k = (k *% 2) +% goRight
        }
        EytzingerSearch.recoverIndex(k, len: len)
    }

    /// MSHR 8-way lockstep Eytzinger `lowerBound`: issues 8 independent BFS descents in parallel
    /// so all 8 L2/L3 cache misses overlap in CPU MSHRs while keeping top levels hot in L1D.
    /// Writes 1-based Eytzinger indices (`0` if `key > max`) into `outNodes[0..8)`.
    pub static fun lowerBoundBatch8(
        _ eytz: Span<u64>,
        len: usize,
        _ keys: Span<u64>,
        outNodes: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires len +% 1 <= eytz.count && len <= 1_000_000 && keys.count >= 8 && outNodes.count >= 8
    } {
        var ks = Span<usize>(stack: 8)
        for lane in 0..8 {
            ks[lane] = 1
        }
        for _ in 0..24 {
            var anyActive: bool = false
            for lane in 0..8 {
                let k: usize = ks[lane]
                if k <= len {
                    anyActive = true
                    let goRight: usize = eytz[k] < keys[lane] ? 1 : 0
                    ks[lane] = (k *% 2) +% goRight
                }
            }
            if !anyActive {
                break
            }
        }
        for lane in 0..8 {
            outNodes[lane] = EytzingerSearch.recoverIndex(ks[lane], len: len)
        }
    }
}

suite "al.std.core.eytzinger — Eytzinger BFS Cache-Optimal & MSHR 8-Way Batch Search" {
    test "builds exact BFS layout and matches scalar lowerBound across single & 8-way batch queries" {
        var sorted = Span<u64>(stack: 15)
        for i in 0..15 {
            sorted[i] = ((i as u64) +% 1) *% 10
        }
        var eytz = Span<u64>(stack: 16)
        expect(EytzingerSearch.build(sorted, len: 15, &eytz))
        // Root of 15-element complete tree is median sorted[7] == 80
        expect(eytz[1] == 80)

        let keys: Span<u64> = [5, 10, 45, 80, 149, 150, 151, 81]
        var nodes = Span<usize>(stack: 8)
        EytzingerSearch.lowerBoundBatch8(eytz, len: 15, keys, &nodes)
        expect(eytz[nodes[0]] == 10 && eytz[nodes[1]] == 10 && eytz[nodes[2]] == 50)
        expect(eytz[nodes[3]] == 80 && eytz[nodes[4]] == 150 && eytz[nodes[5]] == 150)
        expect(nodes[6] == 0 && eytz[nodes[7]] == 90)
        for lane in 0..8 {
            expect(nodes[lane] == EytzingerSearch.lowerBound(eytz, len: 15, key: keys[lane]))
        }
    }
}
