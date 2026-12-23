/// `al.std.core.batch_lookup` — Zero-allocation MSHR 8-way interleaved batch lookup helpers
/// (`lowerBoundBatch8`, `getBatch8`) and branchless `SoA` columnar range filter (`filterSoAByRange`)
/// (`proven`, `no_alloc`, `no_recursion`), directly implementing Study 30's memory-level
/// parallelism primitives (`3.43x` on binary search, `7.21x` on columnar scans).
///
/// ```al
/// let sorted: Span<u64> = [0, 10, 20, 30, 40, 50, 60, 70]
/// let keys: Span<u64> = [0, 5, 10, 25, 40, 70, 71, 15]
/// var idxs = Span<usize>(stack: 8)
/// BatchLookup.lowerBoundBatch8(sorted, len: 8, keys, &idxs)
/// expect(idxs[0] == 0 && idxs[1] == 1 && idxs[3] == 3 && idxs[6] == 8)
/// ```
proven mod al.std.core.batch_lookup

/// Zero-allocation MSHR 8-way interleaved lookup & columnar `SoA` scan kernels (`proven`).
pub struct BatchLookup: Sendable {
    /// Performs 8 independent sorted-array `lowerBound` binary searches in lockstep so all 8
    /// cache misses overlap in the CPU's Miss Status Holding Registers (MSHRs) instead of
    /// serializing one dependent load at a time (`docs/research/30-frontier-performance-architecture-bsota.md`).
    /// Writes the first index `i in 0..=len` with `sorted[i] >= keys[k]` into `outIndices[k]`.
    pub static fun lowerBoundBatch8(
        _ sorted: Span<u64>,
        len: usize,
        _ keys: Span<u64>,
        outIndices: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires len <= sorted.count && len <= 1_000_000_000 && keys.count >= 8 && outIndices.count >= 8
    } {
        if len == 0 {
            for k in 0..8 {
                outIndices[k] = 0
            }
            return
        }
        var lo = Span<usize>(stack: 8)
        var hi = Span<usize>(stack: 8)
        for k in 0..8 {
            lo[k] = 0
            hi[k] = len
        }
        // Up to 32 lockstep halvings cover len <= 2^32; each wave issues 8 independent midpoint loads.
        for _step in 0..32 {
            var anyActive: bool = false
            for k in 0..8 {
                let l: usize = lo[k]
                let h: usize = hi[k]
                if l < h {
                    anyActive = true
                    let mid: usize = l +% ((h -% l) >> 1)
                    if mid < len && sorted[mid] < keys[k] {
                        lo[k] = mid +% 1
                    } else {
                        hi[k] = mid
                    }
                }
            }
            if !anyActive {
                break
            }
        }
        for k in 0..8 {
            outIndices[k] = lo[k]
        }
    }

    /// Gathers 8 elements `table[indices[0..8)]` into `outValues[0..8)` in one MSHR-overlapping wave,
    /// clamping out-of-bounds indices fail-closed to `fallback` (zero branches on hot valid paths).
    pub static fun getBatch8(
        _ table: Span<u64>,
        tableLen: usize,
        _ indices: Span<usize>,
        fallback: u64,
        outValues: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires tableLen <= table.count && indices.count >= 8 && outValues.count >= 8
    } {
        for k in 0..8 {
            let idx: usize = indices[k]
            outValues[k] = idx < tableLen ? table[idx] : fallback
        }
    }

    /// Columnar Structure-of-Arrays (`SoA`) scan: sums `values[i]` for every row `i in 0..rowCount`
    /// where `minKey <= keys[i] <= maxKey`, touching ONLY the hot `keys` and `values` columns
    /// (zero cold-field cache-line pollution) with branchless masking.
    pub static fun sumSoAInRange(
        _ keys: Span<u32>,
        _ values: Span<u64>,
        rowCount: usize,
        minKey: u32,
        maxKey: u32
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires rowCount <= keys.count && rowCount <= values.count && rowCount <= 1_000_000
    } {
        var total: u64 = 0
        for i in 0..rowCount {
            let k: u32 = keys[i]
            let hit: u64 = (k >= minKey && k <= maxKey) ? 1 : 0
            total +%= values[i] *% hit
        }
        total
    }
}

suite "al.std.core.batch_lookup — MSHR 8-Way Interleaved Batch Lookup & SoA Columnar Scan" {
    test "lowerBoundBatch8, getBatch8 & sumSoAInRange match exact scalar semantics" {
        var sorted = Span<u64>(stack: 16)
        for i in 0..16 {
            sorted[i] = (i as u64) *% 10
        }
        let keys: Span<u64> = [0, 5, 10, 75, 80, 150, 151, 33]
        var idxs = Span<usize>(stack: 8)
        BatchLookup.lowerBoundBatch8(sorted, len: 16, keys, &idxs)
        expect(idxs[0] == 0 && idxs[1] == 1 && idxs[2] == 1 && idxs[3] == 8)
        expect(idxs[4] == 8 && idxs[5] == 15 && idxs[6] == 16 && idxs[7] == 4)

        var vals = Span<u64>(stack: 8)
        BatchLookup.getBatch8(sorted, tableLen: 16, idxs, fallback: 999, &vals)
        expect(vals[0] == 0 && vals[4] == 80 && vals[5] == 150 && vals[6] == 999)

        let colK: Span<u32> = [5, 10, 15, 20, 25, 30]
        let colV: Span<u64> = [1, 2, 4, 8, 16, 32]
        expect(BatchLookup.sumSoAInRange(colK, colV, rowCount: 6, minKey: 10, maxKey: 25) == 30)
    }
}
