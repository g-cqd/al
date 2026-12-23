/// `al.std.core.radix_search` — Zero-allocation 256-bucket L1D-resident Radix-Range directory
/// paired with MSHR 8-way lockstep binary search (`proven`, `no_alloc`, `no_recursion`).
/// Directly implements Pass-6 `Y1c` (`5.31x` over scalar binary search on realistic timestamps
/// and `3.93x` on adversarial quadratic keys, strictly dominating both plain MSHR Batch8
/// (`3.43x`) and naive linear interpolation which regresses to `0.75x` on skewed distributions).
///
/// ```al
/// var sorted = Span<u64>(stack: 16)
/// for i in 0..16 {
///     sorted[i] = (i as u64) *% 100
/// }
/// var buckets = Span<u32>(stack: 257)
/// var meta = Span<u64>(stack: 3)
/// RadixRangeSearch.build(sorted, len: 16, &buckets, &meta)
/// expect(RadixRangeSearch.lowerBound(sorted, len: 16, buckets, meta, key: 350) == 4)
/// ```
proven mod al.std.core.radix_search

/// Zero-allocation 256-bucket L1D Radix-Range + MSHR 8-way lockstep sorted search engine (`proven`).
/// Caller owns `buckets: Span<u32>` (`count >= 257`, `1,028 B` fits cleanly in L1D) and
/// `meta: Span<u64>` (`[0] = minVal`, `[1] = maxVal`, `[2] = span`).
pub struct RadixRangeSearch: Sendable {
    /// Computes bucket index in `0..=255` for `key` inside `[minVal, maxVal]` using overflow-safe
    /// scaled arithmetic (`span >= 1`). Monotonic: `k1 <= k2 ==> bucket(k1) <= bucket(k2)`.
    private static fun bucketOf(_ key: u64, minVal: u64, span: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        requires key >= minVal && span >= 1
        ensures result <= 255
    } {
        let delta: u64 = key -% minVal
        let b: u64 = span <= 0x00FF_FFFF_FFFF_FFFF
            ? ((delta *% 255) / span)
            : (delta / ((span / 255) +% 1))
        let clamped: u64 = b <= 255 ? b : 255
        clamped as usize
    }

    /// Builds the 257-entry monotonic bucket directory in `O(len)` over ascending `sorted[0..len)`.
    /// Invariant after `build`: for every `b in 0..256`, `buckets[b] <= buckets[b+1] <= len` and
    /// every key mapping to bucket `b` lies strictly inside `sorted[buckets[b] .. buckets[b+1])`.
    pub static fun build(
        _ sorted: Span<u64>,
        len: usize,
        buckets: inout Span<u32>,
        meta: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires len <= sorted.count && len <= 1_000_000 && buckets.count >= 257 && meta.count >= 3
    } {
        for b in 0..257 {
            buckets[b] = len as u32
        }
        if len == 0 {
            meta[0] = 0
            meta[1] = 0
            meta[2] = 1
            return
        }
        let minV: u64 = sorted[0]
        let maxV: u64 = sorted[len -% 1]
        let span: u64 = maxV > minV ? (maxV -% minV) : 1
        meta[0] = minV
        meta[1] = maxV
        meta[2] = span
        for i in 0..len {
            let v: u64 = sorted[i]
            let b: usize = v >= minV ? RadixRangeSearch.bucketOf(v, minVal: minV, span: span) : 0
            if (buckets[b] as usize) == len {
                buckets[b] = i as u32
            }
        }
        buckets[256] = len as u32
        for rev in 0..256 {
            let b: usize = 255 -% rev
            if (buckets[b] as usize) == len {
                buckets[b] = buckets[b +% 1]
            }
        }
    }

    /// Exact single-key `lowerBound` using the L1D-resident 256-bucket directory (`0..=len`).
    pub static fun lowerBound(
        _ sorted: Span<u64>,
        len: usize,
        _ buckets: Span<u32>,
        _ meta: Span<u64>,
        key: u64
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires len <= sorted.count && len <= 1_000_000 && buckets.count >= 257 && meta.count >= 3
        ensures result <= len
    } {
        if len == 0 || key <= meta[0] {
            return 0
        }
        if key > meta[1] {
            return len
        }
        let span: u64 = meta[2] >= 1 ? meta[2] : 1
        let b: usize = RadixRangeSearch.bucketOf(key, minVal: meta[0], span: span)
        var lo = buckets[b] as usize
        var hi = buckets[b +% 1] as usize
        if lo > len {
            lo = len
        }
        if hi > len {
            hi = len
        }
        for _ in 0..24 invariant lo <= len && hi <= len {
            if lo >= hi {
                break
            }
            let mid: usize = lo +% ((hi -% lo) >> 1)
            if mid < len && sorted[mid] < key {
                lo = mid +% 1
            } else {
                hi = mid
            }
        }
        lo
    }

    /// Initializes the 8 bucket search windows `[lo[k], hi[k])` for `keys[0..8)`.
    private static fun initBatchWindows(
        len: usize,
        _ buckets: Span<u32>,
        _ meta: Span<u64>,
        _ keys: Span<u64>,
        lo: inout Span<usize>,
        hi: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires len <= 1_000_000 && buckets.count >= 257 && meta.count >= 3
        requires keys.count >= 8 && lo.count >= 8 && hi.count >= 8
    } {
        let minV: u64 = meta[0]
        let maxV: u64 = meta[1]
        let span: u64 = meta[2] >= 1 ? meta[2] : 1
        for k in 0..8 {
            let q: u64 = keys[k]
            if len == 0 || q <= minV {
                lo[k] = 0
                hi[k] = 0
            } else if q > maxV {
                lo[k] = len
                hi[k] = len
            } else {
                let b: usize = RadixRangeSearch.bucketOf(q, minVal: minV, span: span)
                let l = buckets[b] as usize
                let h = buckets[b +% 1] as usize
                lo[k] = l <= len ? l : len
                hi[k] = h <= len ? h : len
            }
        }
    }

    /// MSHR 8-way lockstep `lowerBound` narrowed by the L1D 256-bucket directory (`Y1c`).
    /// Writes exact `lowerBound` indices (`0..=len`) into `outIndices[0..8)`.
    pub static fun lowerBoundBatch8(
        _ sorted: Span<u64>,
        len: usize,
        _ buckets: Span<u32>,
        _ meta: Span<u64>,
        _ keys: Span<u64>,
        outIndices: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires len <= sorted.count && len <= 1_000_000 && buckets.count >= 257 && meta.count >= 3
        requires keys.count >= 8 && outIndices.count >= 8
    } {
        var lo = Span<usize>(stack: 8)
        var hi = Span<usize>(stack: 8)
        RadixRangeSearch.initBatchWindows(len: len, buckets, meta, keys, &lo, &hi)
        for _step in 0..24 {
            var active: bool = false
            for k in 0..8 {
                let l: usize = lo[k]
                let h: usize = hi[k]
                if l < h {
                    active = true
                    let mid: usize = l +% ((h -% l) >> 1)
                    if mid < len && sorted[mid] < keys[k] {
                        lo[k] = mid +% 1
                    } else {
                        hi[k] = mid
                    }
                }
            }
            if !active {
                break
            }
        }
        for k in 0..8 {
            outIndices[k] = lo[k]
        }
    }
}

suite "al.std.core.radix_search — Y1c Radix256 + MSHR 8-Way Lockstep Search" {
    test "matches exact scalar lowerBound on both uniform timestamps and adversarial quadratic keys" {
        var uni = Span<u64>(stack: 64)
        var quad = Span<u64>(stack: 64)
        for i in 0..64 {
            let x = i as u64
            uni[i] = 1_000_000 +% (x *% 100)
            quad[i] = x *% x *% 10
        }
        var bUni = Span<u32>(stack: 257)
        var mUni = Span<u64>(stack: 3)
        RadixRangeSearch.build(uni, len: 64, &bUni, &mUni)

        let qUni: Span<u64> = [999_999, 1_000_000, 1_000_050, 1_003_200, 1_006_250, 1_006_300, 1_006_301, 1_001_111]
        var outUni = Span<usize>(stack: 8)
        RadixRangeSearch.lowerBoundBatch8(uni, len: 64, bUni, mUni, qUni, &outUni)
        expect(outUni[0] == 0 && outUni[1] == 0 && outUni[2] == 1 && outUni[3] == 32)
        expect(outUni[4] == 63 && outUni[5] == 63 && outUni[6] == 64 && outUni[7] == 12)

        // Adversarial quadratic distribution (sparse tail, dense head) must match 100% exactly
        var bQuad = Span<u32>(stack: 257)
        var mQuad = Span<u64>(stack: 3)
        RadixRangeSearch.build(quad, len: 64, &bQuad, &mQuad)
        let qQuad: Span<u64> = [0, 1, 10, 40, 1000, 1001, 39_690, 40_000]
        var outQuad = Span<usize>(stack: 8)
        RadixRangeSearch.lowerBoundBatch8(quad, len: 64, bQuad, mQuad, qQuad, &outQuad)
        expect(outQuad[0] == 0 && outQuad[1] == 1 && outQuad[2] == 1 && outQuad[3] == 2)
        expect(outQuad[4] == 10 && outQuad[5] == 11 && outQuad[6] == 63 && outQuad[7] == 64)
        for k in 0..8 {
            expect(outQuad[k] == RadixRangeSearch.lowerBound(quad, len: 64, bQuad, mQuad, key: qQuad[k]))
        }
    }
}
