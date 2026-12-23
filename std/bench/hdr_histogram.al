/// High-Dynamic-Range (HDR) log-linear latency histogram with `8` sub-buckets per power-of-two octave (`512` buckets)
/// and `oha`-style coordinated-omission correction for tail-latency and HTTP/RPC load benchmarking.
///
/// ```al
/// var buckets = Span<u64>(capacity: 512)
/// var meta = Span<u64>(stack: 4)
/// HdrHistogram.reset(&buckets, &meta)
/// for i in 1..101 { HdrHistogram.record(&buckets, &meta, value: i as u64) }
/// HdrHistogram.percentile(buckets, meta, basisPoints: 5000) >= 50
/// ```
proven mod al.std.bench.hdr_histogram

/// Zero-allocation log-linear HDR histogram covering `[0, 2^60)` with `<= 12.5%` relative bucket width.
/// Caller supplies `buckets` (`Span<u64>`, `>= 512`) and `meta` (`Span<u64>`, `>= 4`: `[count, sum, min, max]`).
pub struct HdrHistogram: Sendable {
    /// Total bucket count (`64` power-of-two octaves * `8` linear sub-buckets = `512`).
    pub static let bucketCount: usize = 512
    /// Number of sub-bucket precision bits (`3` -> `8` linear sub-buckets per octave).
    pub static let subBucketBits: u64 = 3
    /// Required metadata word count (`[count, sum, min, max]`).
    pub static let metaCount: usize = 4

    /// Resets all `512` buckets and `4` summary metadata counters (`min` initialized to `u64.max`).
    pub static fun reset(buckets: inout Span<u64>, meta: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 512 && meta.count >= 4
    } {
        for i in 0..512 {
            buckets[i] = 0
        }
        meta[0] = 0
        meta[1] = 0
        meta[2] = 0xFFFF_FFFF_FFFF_FFFF
        meta[3] = 0
    }

    /// Maps a non-negative `value` to its log-linear HDR bucket index `0..511`.
    pub static fun bucketIndex(_ value: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result < 512
    } {
        if value < 16 {
            return value as usize
        }
        var v: u64 = value
        var msb: u64 = 0
        for _ in 0..63 invariant msb <= 63 {
            if v <= 1 {
                break
            }
            v >>= 1
            if msb < 63 {
                msb +%= 1
            }
        }
        let shift: u64 = msb >= 3 ? (msb -% 3) : 0
        let octave: u64 = shift +% 1
        if octave >= 62 {
            return 511
        }
        let sub: u64 = (value >> shift) & 7
        let idx: u64 = ((octave +% 1) *% 8) +% sub
        idx < 512 ? (idx as usize) : 511
    }

    /// Upper bound of HDR bucket `index` (`0..511`).
    pub static fun bucketUpperBound(_ index: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires index < 512
    } {
        if index < 16 {
            return index as u64
        }
        if index >= 511 {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        let idx64 = index as u64
        let shift: u64 = (idx64 / 8) -% 2
        let sub: u64 = idx64 & 7
        let base: u64 = (8 +% sub) << shift
        let width: u64 = 1 << shift
        base +% (width -% 1)
    }

    /// Records a single sample into `buckets` and `meta` (saturating arithmetic on overflow).
    pub static fun record(buckets: inout Span<u64>, meta: inout Span<u64>, value: u64)
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 512 && meta.count >= 4
    } {
        let idx: usize = HdrHistogram.bucketIndex(value)
        if idx >= 512 {
            return
        }
        buckets[idx] = buckets[idx] +| 1
        meta[0] = meta[0] +| 1
        meta[1] = meta[1] +| value
        if value < meta[2] {
            meta[2] = value
        }
        if value > meta[3] {
            meta[3] = value
        }
    }

    /// Records `value` with coordinated-omission correction (like `oha --latency-correction`):
    /// when `value > expectedInterval`, backfills omitted request latencies `value - k * expectedInterval`.
    pub static fun recordCorrected(
        buckets: inout Span<u64>,
        meta: inout Span<u64>,
        value: u64,
        expectedInterval: u64
    )
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 512 && meta.count >= 4
    } {
        HdrHistogram.record(&buckets, &meta, value: value)
        if expectedInterval == 0 || value <= expectedInterval {
            return
        }
        var missing: u64 = value -% expectedInterval
        for _ in 0..1024 {
            if missing < expectedInterval {
                break
            }
            HdrHistogram.record(&buckets, &meta, value: missing)
            missing -%= expectedInterval
        }
    }

    /// Queries the percentile upper bound for `basisPoints` (`0..10_000`, e.g. `5000` = p50, `9900` = p99).
    pub static fun percentile(_ buckets: Span<u64>, _ meta: Span<u64>, basisPoints: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 512 && meta.count >= 4 && basisPoints <= 10_000
    } {
        let total: u64 = meta[0]
        if total == 0 {
            return 0
        }
        let target: u64 = total <= 1_000_000_000_000 ? ((total *% basisPoints +% 9_999) / 10_000) : total
        var seen: u64 = 0
        for i in 0..512 {
            seen = seen +| buckets[i]
            if seen >= target {
                let ub: u64 = HdrHistogram.bucketUpperBound(i)
                return ub > meta[3] ? meta[3] : ub
            }
        }
        meta[3]
    }
}

suite "HdrHistogram Log-Linear Precision & Coordinated Omission" {
    test "tracks exact low values and tight log-linear tail percentiles" {
        var buckets = Span<u64>(capacity: 512)
        var meta = Span<u64>(stack: 4)
        HdrHistogram.reset(&buckets, &meta)
        for i in 1..1001 {
            HdrHistogram.record(&buckets, &meta, value: i as u64)
        }
        let p50: u64 = HdrHistogram.percentile(buckets, meta, basisPoints: 5000)
        let p95: u64 = HdrHistogram.percentile(buckets, meta, basisPoints: 9500)
        let p99: u64 = HdrHistogram.percentile(buckets, meta, basisPoints: 9900)
        expect(meta[0] == 1000)
        expect(meta[2] == 1 && meta[3] == 1000)
        expect(p50 >= 500 && p50 <= 560)
        expect(p95 >= 950 && p95 <= 1000)
        expect(p99 >= 990 && p99 <= 1000)
    }

    test "recordCorrected backfills omitted requests under coordinated omission" {
        var buckets = Span<u64>(capacity: 512)
        var meta = Span<u64>(stack: 4)
        HdrHistogram.reset(&buckets, &meta)
        // Expected interval = 10 ms; one 50 ms stall omits 4 requests (40, 30, 20, 10 ms).
        HdrHistogram.recordCorrected(&buckets, &meta, value: 50, expectedInterval: 10)
        expect(meta[0] == 5)
        expect(meta[2] == 10 && meta[3] == 50)
    }

    test "empty histogram returns 0, extreme values saturate safely & bucketIndex is monotonic" {
        var buckets = Span<u64>(capacity: 512)
        var meta = Span<u64>(stack: 4)
        HdrHistogram.reset(&buckets, &meta)
        expect(HdrHistogram.percentile(buckets, meta, basisPoints: 9900) == 0)
        expect(HdrHistogram.bucketIndex(0) == 0 && HdrHistogram.bucketIndex(15) == 15)
        expect(HdrHistogram.bucketIndex(16) <= HdrHistogram.bucketIndex(1000))
        expect(HdrHistogram.bucketIndex(1000) <= HdrHistogram.bucketIndex(0xFFFF_FFFF_FFFF_FFFF))
        expect(HdrHistogram.bucketIndex(0xFFFF_FFFF_FFFF_FFFF) < 512)
        HdrHistogram.recordCorrected(&buckets, &meta, value: 25, expectedInterval: 0)
        HdrHistogram.recordCorrected(&buckets, &meta, value: 25, expectedInterval: 50)
        expect(meta[0] == 2 && meta[2] == 25 && meta[3] == 25)
    }
}
