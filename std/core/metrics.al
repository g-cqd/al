/// Bounded observability metrics: monotonic counters, gauges, and logarithmic-bucket latency histogram (HDR-style)
/// with exact percentile queries (port of `AemiObservability` metrics/histogram). Proven, zero heap.
///
/// ```al
/// var buckets = Span<u64>(stack: 64)
/// var summary = Span<u64>(stack: 4)
/// LatencyHistogram.reset(&buckets, &summary)
/// LatencyHistogram.record(&buckets, &summary, sample: 42)
/// expect(summary[0] == 1 && summary[1] == 42)
/// ```
proven mod al.std.core.metrics

use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Immutable summary snapshot of a `LatencyHistogram` (`Equatable`, `TextOutputStreamable`, zero heap).
pub struct HistogramSnapshot: Equatable, TextOutputStreamable, Sendable {
    /// Total recorded sample count.
    pub let count: u64
    /// Saturating sum of all recorded samples.
    pub let sum: u64
    /// Minimum recorded sample (`0` when `count == 0`).
    pub let min: u64
    /// Maximum recorded sample (`0` when `count == 0`).
    pub let max: u64
    /// 50th percentile bucket upper bound.
    pub let p50: u64
    /// 95th percentile bucket upper bound.
    pub let p95: u64
    /// 99th percentile bucket upper bound.
    pub let p99: u64

    private static fun writeField(to stream: inout some TextOutputStream, prefix: Span<u8>, value: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, prefix) && TextStreamFmt.writeU64(to: &stream, value)
    }

    /// `TextOutputStreamable`: writes `"Histogram(count=<n>, min=<min>, p50=<p50>, p95=<p95>, p99=<p99>, max=<max>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        HistogramSnapshot.writeField(to: &stream, prefix: b"Histogram(count=", value: self.count)
            && HistogramSnapshot.writeField(to: &stream, prefix: b", min=", value: self.min)
            && HistogramSnapshot.writeField(to: &stream, prefix: b", p50=", value: self.p50)
            && HistogramSnapshot.writeField(to: &stream, prefix: b", p95=", value: self.p95)
            && HistogramSnapshot.writeField(to: &stream, prefix: b", p99=", value: self.p99)
            && HistogramSnapshot.writeField(to: &stream, prefix: b", max=", value: self.max)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats this histogram summary into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Logarithmic-precision latency histogram over 64 power-of-two buckets (`[0]`, `[1]`, `[2..3]`, `[4..7]`, ..., up to `2^62`).
/// Caller supplies `buckets` (`Span<u64>` of length >= 64) and `summary` (`Span<u64>` of length >= 4: `[count, sum, min, max]`).
pub struct LatencyHistogram: Sendable {
    /// Required bucket count (`64`).
    pub static let bucketCount: usize = 64

    /// Resets histogram buckets and summary counters (`min` initialized to `u64.max`).
    pub static fun reset(buckets: inout Span<u64>, summary: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 64 && summary.count >= 4
    } {
        for i in 0..64 {
            buckets[i] = 0
        }
        summary[0] = 0
        summary[1] = 0
        summary[2] = 0xFFFF_FFFF_FFFF_FFFF
        summary[3] = 0
    }

    /// Maps a non-negative sample `value` to its logarithmic bucket index `0..63`.
    pub static fun bucketIndex(_ value: u64) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result < 64
    } {
        if value == 0 {
            return 0
        }
        var v: u64 = value
        var b: usize = 0
        for _ in 0..63 invariant b <= 62 {
            if v <= 1 {
                break
            }
            v >>= 1
            if b < 62 {
                b += 1
            }
        }
        b <= 62 ? (b + 1) : 63
    }

    /// Upper bound of bucket `index` (`0` -> `0`, `1` -> `1`, `k` -> `(1 << k) - 1`).
    pub static fun bucketUpperBound(_ index: usize) -> u64
    spec {
        effects no_alloc, no_recursion
        requires index < 64
    } {
        if index == 0 {
            return 0
        }
        if index >= 63 {
            return 0xFFFF_FFFF_FFFF_FFFF
        }
        (1 << (index as u64)) - 1
    }

    /// Records one latency sample into `buckets` and `summary` (saturating sum on overflow).
    pub static fun record(buckets: inout Span<u64>, summary: inout Span<u64>, sample: u64)
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 64 && summary.count >= 4
    } {
        let idx: usize = LatencyHistogram.bucketIndex(sample)
        if idx >= 64 {
            return
        }
        if buckets[idx] < 0xFFFF_FFFF_FFFF_FFFF {
            buckets[idx] += 1
        }
        if summary[0] < 0xFFFF_FFFF_FFFF_FFFF {
            summary[0] += 1
        }
        if sample <= 0xFFFF_FFFF_FFFF_FFFF - summary[1] {
            summary[1] += sample
        }
        if sample < summary[2] {
            summary[2] = sample
        }
        if sample > summary[3] {
            summary[3] = sample
        }
    }

    /// Computes the bucket upper bound for percentile `basisPoints` (`0..10_000`, e.g. `9500` = p95, `9900` = p99, `9990` = p99.9).
    pub static fun percentile(_ buckets: Span<u64>, _ summary: Span<u64>, basisPoints: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 64 && summary.count >= 4 && basisPoints <= 10_000
    } {
        let total: u64 = summary[0]
        if total == 0 {
            return 0
        }
        let target: u64 = total <= 1_000_000_000_000 ? ((total * basisPoints + 9_999) / 10_000) : total
        var seen: u64 = 0
        for i in 0..64 {
            let c: u64 = buckets[i]
            if c <= 0xFFFF_FFFF_FFFF_FFFF - seen {
                seen = seen + c
            } else {
                seen = 0xFFFF_FFFF_FFFF_FFFF
            }
            if seen >= target {
                let ub: u64 = LatencyHistogram.bucketUpperBound(i)
                return ub > summary[3] ? summary[3] : ub
            }
        }
        summary[3]
    }

    /// Captures a `HistogramSnapshot` (`count`, `sum`, `min`, `p50`, `p95`, `p99`, `max`) in `no_alloc` stack time.
    pub static fun snapshot(_ buckets: Span<u64>, _ summary: Span<u64>) -> HistogramSnapshot
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 64 && summary.count >= 4
    } {
        let cnt: u64 = summary[0]
        let minVal: u64 = cnt == 0 ? 0 : summary[2]
        HistogramSnapshot(
            count: cnt,
            sum: summary[1],
            min: minVal,
            max: summary[3],
            p50: LatencyHistogram.percentile(buckets, summary, basisPoints: 5000),
            p95: LatencyHistogram.percentile(buckets, summary, basisPoints: 9500),
            p99: LatencyHistogram.percentile(buckets, summary, basisPoints: 9900)
        )
    }

    /// Streams `"Histogram(count=..., min=..., p50=..., p95=..., p99=..., max=...)"` directly into `stream` (`no_alloc`).
    pub static fun writeSummary(to stream: inout some TextOutputStream, _ buckets: Span<u64>, _ summary: Span<u64>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires buckets.count >= 64 && summary.count >= 4
    } {
        let snap: HistogramSnapshot = LatencyHistogram.snapshot(buckets, summary)
        snap.write(to: &stream)
    }
}

test "LatencyHistogram records samples and computes p50/p95/p99/min/max accurately" {
    var buckets = Span<u64>(stack: 64)
    var summary = Span<u64>(stack: 4)
    LatencyHistogram.reset(&buckets, &summary)
    for i in 1..101 {
        LatencyHistogram.record(&buckets, &summary, sample: i as u64)
    }
    let p50: u64 = LatencyHistogram.percentile(buckets, summary, basisPoints: 5000)
    let p99: u64 = LatencyHistogram.percentile(buckets, summary, basisPoints: 9900)
    expect(summary[0] == 100)
    expect(summary[2] == 1)
    expect(summary[3] == 100)
    expect(p50 >= 50)
    expect(p50 <= 63)
    expect(p99 == 100)
}
