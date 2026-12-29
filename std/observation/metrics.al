/// `al.std.observation.metrics` — Zero-allocation telemetry primitives (`MetricCounter`,
/// `MetricGauge`, fixed-bucket `MetricHistogram` with quantile estimation, and Prometheus text
/// exposition formatting) (`proven`, `no_alloc`, `no_recursion`), providing `AemiMetrics` parity.
///
/// ```al
/// let c = MetricCounter.zero.add(10).add(32)
/// let g = MetricGauge(5).set(-3).set(19)
/// expect(c.count == 42 && g.minSeen == -3 && g.maxSeen == 19)
/// ```
proven mod al.std.observation.metrics

use al.std.text.string
use al.std.text.text_stream

/// Monotonic saturating `u64` counter (`proven`, `no_alloc`, `no_recursion`).
pub struct MetricCounter: TextOutputStreamable, Sendable {
    /// Current monotonic count.
    pub let count: u64

    /// Zero-initialized counter.
    pub static var zero: MetricCounter
    spec { effects no_alloc, no_recursion } {
        MetricCounter(count: 0)
    }

    /// Returns a new counter incremented by `delta` (saturates at `u64.max` rather than wrapping).
    pub fun add(_ delta: u64) -> MetricCounter
    spec { effects no_alloc, no_recursion } {
        let sum: u64 = self.count +% delta
        MetricCounter(count: sum < self.count ? 0xFFFF_FFFF_FFFF_FFFF : sum)
    }

    /// `TextOutputStreamable`: writes the monotonic decimal count straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatU64(self.count, into: &buf)
        out.write(text: buf[0..n])
    }

    /// Formats the counter value into an owned `String` (inline SSO for `<= 16` digits).
    pub fun toString() -> String {
        var s = String(capacity: 24)
        _ = self.write(to: &s)
        s
    }
}

/// Signed `i64` gauge with min/max watermark tracking (`proven`, `no_alloc`, `no_recursion`).
pub struct MetricGauge: TextOutputStreamable, Sendable {
    /// Current gauge value.
    pub let value: i64
    /// Minimum observed value.
    pub let minSeen: i64
    /// Maximum observed value.
    pub let maxSeen: i64

    /// Initializes a gauge at `initial`.
    pub init(_ initial: i64 = 0)
    spec { effects no_alloc, no_recursion } {
        MetricGauge(value: initial, minSeen: initial, maxSeen: initial)
    }

    /// Updates the gauge to `next` and maintains `minSeen` / `maxSeen` watermarks.
    pub fun set(_ next: i64) -> MetricGauge
    spec { effects no_alloc, no_recursion } {
        MetricGauge(
            value: next,
            minSeen: next < self.minSeen ? next : self.minSeen,
            maxSeen: next > self.maxSeen ? next : self.maxSeen
        )
    }

    /// `TextOutputStreamable`: formats `"<value> (min=<minSeen>, max=<maxSeen>)"` straight into `out` (`0` heap allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var vb = Span<u8>(stack: 24)
        var loB = Span<u8>(stack: 24)
        var hiB = Span<u8>(stack: 24)
        let vn: usize = TextFormatBuf.formatI64(self.value, into: &vb)
        let lon: usize = TextFormatBuf.formatI64(self.minSeen, into: &loB)
        let hin: usize = TextFormatBuf.formatI64(self.maxSeen, into: &hiB)
        out.write(text: vb[0..vn])
            && out.write(text: b" (min=")
            && out.write(text: loB[0..lon])
            && out.write(text: b", max=")
            && out.write(text: hiB[0..hin])
            && out.write(text: b")")
    }

    /// Formats the gauge with watermarks into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Zero-allocation fixed-bucket latency/size histogram over caller-owned upper-bound & count spans
/// (`bounds[0..n)` sorted ascending; `counts[0..n+1)` where `counts[n]` is the `+Inf` overflow bucket).
pub struct MetricHistogram: Sendable {
    /// Records one observation `sample` into the first bucket with `sample <= bounds[i]` (or overflow `counts[n]`).
    pub static fun record(_ bounds: Span<u64>, counts: inout Span<u64>, sample: u64)
    spec {
        effects no_alloc, no_recursion
        requires bounds.count <= 64 && counts.count > bounds.count
    } {
        let n: usize = bounds.count
        for i in 0..n {
            if sample <= bounds[i] {
                counts[i] +%= 1
                return
            }
        }
        counts[n] +%= 1
    }

    /// Returns total observation count across all buckets (including `+Inf`).
    pub static fun totalCount(_ bounds: Span<u64>, _ counts: Span<u64>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires bounds.count <= 64 && counts.count > bounds.count
    } {
        var total: u64 = 0
        for i in 0..(bounds.count +% 1) {
            total +%= counts[i]
        }
        total
    }

    /// Returns the upper bound of the bucket containing the `permille` quantile (`500 = p50`, `950 = p95`,
    /// `990 = p99`). Returns `0` when empty, or `bounds[n - 1]` when falling into the `+Inf` bucket.
    pub static fun quantileUpperBound(_ bounds: Span<u64>, _ counts: Span<u64>, permille: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires bounds.count > 0 && bounds.count <= 64 && counts.count > bounds.count && permille <= 1000
    } {
        let total: u64 = MetricHistogram.totalCount(bounds, counts)
        if total == 0 {
            return 0
        }
        let target: u64 = ((total *% permille) +% 999) / 1000
        let rank: u64 = target == 0 ? 1 : target
        var cum: u64 = 0
        let n: usize = bounds.count
        for i in 0..n {
            cum +%= counts[i]
            if cum >= rank {
                return bounds[i]
            }
        }
        bounds[n -% 1]
    }

    /// Formats one Prometheus exposition line `<name> <value>\n` into `out`, returning bytes written.
    pub static fun formatPrometheusLine(_ name: Span<u8>, nameLen: usize, value: u64, out: inout Span<u8>) -> usize
    spec {
        effects no_alloc, no_recursion
        requires nameLen <= name.count && nameLen <= 256
        ensures result <= out.count
    } {
        if nameLen +% 24 > out.count {
            return 0
        }
        for i in 0..nameLen {
            out[i] = name[i]
        }
        var p: usize = nameLen
        out[p] = ' '
        p +%= 1
        var digits = Span<u8>(stack: 20)
        var dCount: usize = 0
        var v: u64 = value
        if v == 0 {
            digits[0] = '0'
            dCount = 1
        } else {
            for _ in 0..20 invariant dCount <= 20 {
                if v == 0 {
                    break
                }
                digits[dCount] = ('0' as u8) +% ((v % 10) as u8)
                dCount +%= 1
                v = v / 10
            }
        }
        for i in 0..dCount {
            out[p] = digits[dCount -% 1 -% i]
            p +%= 1
        }
        out[p] = '\n'
        p +% 1
    }

    /// Streams one Prometheus exposition line `<name> <value>\n` straight into any `TextOutputStream` (`0` caller scratch!).
    pub static fun writePrometheusLine(to out: inout some TextOutputStream, _ name: Span<u8>, value: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        var vb = Span<u8>(stack: 24)
        let vn: usize = TextFormatBuf.formatU64(value, into: &vb)
        out.write(text: name) && out.write(text: b" ") && out.write(text: vb[0..vn]) && out.write(text: b"\n")
    }
}

suite "al.std.observation.metrics — Counter, Gauge, Histogram & Prometheus Format" {
    test "tracks saturating counters, gauge watermarks, p50/p95/p99 buckets & Prometheus output" {
        let c = MetricCounter.zero.add(10).add(32)
        expect(c.count == 42)
        let g = MetricGauge(5).set(-3).set(19).set(7)
        expect(g.value == 7 && g.minSeen == -3 && g.maxSeen == 19)

        var bounds = Span<u64>(stack: 4)
        bounds[0] = 10
        bounds[1] = 50
        bounds[2] = 100
        bounds[3] = 500
        var counts = Span<u64>(stack: 5)
        for i in 0..5 {
            counts[i] = 0
        }
        for _ in 0..6 {
            MetricHistogram.record(bounds, &counts, sample: 8)
        }
        for _ in 0..3 {
            MetricHistogram.record(bounds, &counts, sample: 42)
        }
        MetricHistogram.record(bounds, &counts, sample: 250)
        expect(MetricHistogram.totalCount(bounds, counts) == 10)
        expect(MetricHistogram.quantileUpperBound(bounds, counts, permille: 500) == 10)
        expect(MetricHistogram.quantileUpperBound(bounds, counts, permille: 900) == 50)
        expect(MetricHistogram.quantileUpperBound(bounds, counts, permille: 990) == 500)

        var line = Span<u8>(stack: 64)
        let mName: Span<u8> = "http_requests_total"
        let n: usize = MetricHistogram.formatPrometheusLine(mName, nameLen: mName.count, value: 42, &line)
        expect(n == 23 && line[19] == ' ' && line[20] == '4' && line[21] == '2' && line[22] == '\n')
    }
}
