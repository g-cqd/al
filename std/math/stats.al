/// Canonical unbounded statistical engine (`al.std.math.stats`, `proven mod`, zero leaks):
/// - Iterative `O(n log n)` zero-recursion NaN-safe heapsort (`Stats.sortF64`)
/// - 1-pass Welford-Chan numerically stable mean, variance, stddev, and pairwise merge (`WelfordState`)
/// - Hyndman-Fan R-7 quantiles, median, IQR, MAD, Tukey outlier classification (`StatsSummary`)
/// - Welford co-moment covariance, Pearson correlation, OLS linear regression, Welch's `t`-test,
///   and unbounded deterministic percentile-bootstrap confidence intervals (`Stats.bootstrapMedianCI`).
///
/// ```al
/// let xs: Span<f64> = [1_000_000_004.0, 1_000_000_007.0, 1_000_000_013.0, 1_000_000_016.0]
/// let w: WelfordState = Stats.welford(xs, count: 4)
/// expect(w.count == 4 && Math.abs64(w.variance - 30.0) < 1e-9)
/// ```
proven mod al.std.math.stats

use al.std.core.protocols
use al.std.math.random
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream
/// Controls how statistical kernels handle `NaN` and `+-Inf` values.
pub enum NanPolicy: u32 {
    /// Ignore non-finite values and compute over the finite subset (default).
    case skipNonFinite = 0
    /// Fail closed (`valid == false` / `count == 0`) if any non-finite value is present.
    case failOnNonFinite = 1
}
/// 1-pass Welford / Chan-Golub-LeVeque online & mergeable moment accumulator (`no_alloc`, `proven`).
pub struct WelfordState: Equatable, TextOutputStreamable, Sendable {
    pub let count: usize
    pub let mean: f64
    pub let m2: f64
    pub let scale: f64
    pub let valid: bool
    /// Creates an empty valid accumulator (`count == 0`).
    pub init() spec { effects no_alloc, no_recursion } { WelfordState(count: 0, mean: 0.0, m2: 0.0, scale: 1.0, valid: true) }
    /// Bessel-corrected sample variance (`(m2 / (n - 1)) * scale^2`, or `0.0` when `n < 2`).
    pub var variance: f64 { self.count > 1 ? ((self.m2 / ((self.count -% 1) as f64)) * self.scale * self.scale) : 0.0 }
    /// Population variance (`(m2 / n) * scale^2`, or `0.0` when `n == 0`).
    pub var populationVariance: f64 { self.count > 0 ? ((self.m2 / (self.count as f64)) * self.scale * self.scale) : 0.0 }
    /// Bessel-corrected sample standard deviation (`sqrt(m2 / (n - 1)) * scale`, overflow-safe up to `1e307`).
    pub var stddev: f64 { self.count > 1 && self.m2 > 0.0 ? (Math.sqrt64(self.m2 / ((self.count -% 1) as f64)) * self.scale) : 0.0 }
    /// Population standard deviation (`sqrt(m2 / n) * scale`, overflow-safe up to `1e307`).
    pub var populationStddev: f64 { self.count > 0 && self.m2 > 0.0 ? (Math.sqrt64(self.m2 / (self.count as f64)) * self.scale) : 0.0 }
    /// Returns updated accumulator incorporating finite sample `x` (Welford 1962, dynamic rescaling for `> 1e150` inputs).
    pub fun updated(_ x: f64) -> WelfordState
    spec { effects no_alloc, no_recursion } {
        if !self.valid || !Stats.isFinite(x) { return self }
        let ax: f64 = Math.abs64(x)
        var s: f64 = self.scale
        var m2Cur: f64 = self.m2
        if ax > 1.0e150 && ax > s {
            let ratio: f64 = s / ax
            m2Cur = m2Cur * ratio * ratio
            s = ax
        }
        let n: usize = self.count +% 1
        let d1S: f64 = (x / s) - (self.mean / s)
        let nextMean: f64 = self.mean + (d1S / (n as f64)) * s
        let d2S: f64 = (x / s) - (nextMean / s)
        WelfordState(count: n, mean: nextMean, m2: m2Cur + d1S * d2S, scale: s, valid: true)
    }
    /// Merges two independent accumulators via Chan-Golub-LeVeque (1979/1983) pairwise formula.
    pub fun merged(_ other: WelfordState) -> WelfordState
    spec { effects no_alloc, no_recursion } {
        if !self.valid || !other.valid { return WelfordState(count: 0, mean: 0.0, m2: 0.0, scale: 1.0, valid: false) }
        if self.count == 0 { return other }
        if other.count == 0 { return self }
        let s: f64 = self.scale >= other.scale ? self.scale : other.scale
        let rA: f64 = self.scale / s
        let rB: f64 = other.scale / s
        let nA = self.count as f64
        let nB = other.count as f64
        let nAB: f64 = nA + nB
        let deltaS: f64 = (other.mean - self.mean) / s
        let meanAB: f64 = (nA * self.mean + nB * other.mean) / nAB
        let m2AB: f64 = self.m2 * rA * rA + other.m2 * rB * rB + (deltaS * deltaS) * (nA * nB / nAB)
        WelfordState(count: self.count +% other.count, mean: meanAB, m2: m2AB, scale: s, valid: true)
    }
    /// `TextOutputStreamable`: streams `"WelfordState(n=<n>, mean=<m>, stddev=<s>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !self.valid { return TextStreamFmt.writeText(to: &out, b"WelfordState(invalid)") }
        TextStreamFmt.writeText(to: &out, b"WelfordState(n=")
            && TextStreamFmt.writeU64(to: &out, self.count as u64)
            && TextStreamFmt.writeText(to: &out, b", mean=")
            && Stats.writeFixed(to: &out, self.mean, decimals: 2)
            && TextStreamFmt.writeText(to: &out, b", stddev=")
            && Stats.writeFixed(to: &out, self.stddev, decimals: 2)
            && TextStreamFmt.writeByte(to: &out, ')')
    }
    /// Formats this moment accumulator into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}
/// Ordinary least-squares (OLS) simple linear regression (`y = intercept + slope * x`).
pub struct LinearRegression: Equatable, Sendable {
    pub let count: usize
    pub let slope: f64
    pub let intercept: f64
    pub let rSquared: f64
    pub let valid: bool
}
/// Two-sample unequal-variance Welch's `t`-test result with Welch-Satterthwaite degrees of freedom.
pub struct WelchTTest: Equatable, Sendable {
    pub let tStatistic: f64
    pub let degreesOfFreedom: f64
    pub let meanDiff: f64
    pub let standardError: f64
    pub let valid: bool
}
/// Unbounded distribution-free summary statistics (R-7 quantiles, Welford moments, MAD, IQR, Tukey fences).
pub struct StatsSummary: TextOutputStreamable, Sendable {
    pub let count: usize
    pub let skippedNonFinite: usize
    pub let min: f64
    pub let p25: f64
    pub let median: f64
    pub let p75: f64
    pub let p90: f64
    pub let p95: f64
    pub let p99: f64
    pub let max: f64
    pub let mean: f64
    pub let stddev: f64
    pub let mad: f64
    pub let iqr: f64
    pub let mildOutliers: usize
    pub let severeOutliers: usize
    pub let valid: bool
    private fun writeMoments(to out: inout some TextOutputStream) -> bool {
        TextStreamFmt.writeText(to: &out, b", max=")
            && Stats.writeFixed(to: &out, self.max, decimals: 2)
            && TextStreamFmt.writeText(to: &out, b", mean=")
            && Stats.writeFixed(to: &out, self.mean, decimals: 2)
            && TextStreamFmt.writeText(to: &out, b", stddev=")
            && Stats.writeFixed(to: &out, self.stddev, decimals: 2)
            && TextStreamFmt.writeByte(to: &out, ')')
    }
    /// `TextOutputStreamable`: streams `"StatsSummary(n=<n>, min=<min>, median=<med>, max=<max>, mean=<m>, stddev=<s>)"`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !self.valid { return TextStreamFmt.writeText(to: &out, b"StatsSummary(invalid)") }
        TextStreamFmt.writeText(to: &out, b"StatsSummary(n=")
            && TextStreamFmt.writeU64(to: &out, self.count as u64)
            && TextStreamFmt.writeText(to: &out, b", min=")
            && Stats.writeFixed(to: &out, self.min, decimals: 2)
            && TextStreamFmt.writeText(to: &out, b", median=")
            && Stats.writeFixed(to: &out, self.median, decimals: 2)
            && self.writeMoments(to: &out)
    }
    /// Formats this statistical summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}
/// Canonical unbounded statistical engine (`al.std.math.stats`, `proven mod`, zero leaks).
pub struct Stats: Sendable {
    /// Returns `true` iff `x` is finite (neither `NaN` nor `+-Inf`).
    pub static fun isFinite(_ x: f64) -> bool
    spec { effects no_alloc, no_recursion } { (x - x) == 0.0 }
    /// Streams finite `val` with `decimals` fixed places (`0..6`), or `"NaN"`/`"Inf"`/`"-Inf"` for non-finite values.
    pub static fun writeFixed(to out: inout some TextOutputStream, _ val: f64, decimals: u32 = 2) -> bool {
        if !Stats.isFinite(val) {
            return val != val ? TextStreamFmt.writeText(to: &out, b"NaN") : TextStreamFmt.writeText(to: &out, val < 0.0 ? b"-Inf" : b"Inf")
        }
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(val, decimals: decimals, &buf)
        TextStreamFmt.writeText(to: &out, buf[0..n])
    }
    /// Deterministic SplitMix64 step advancing `state` and returning an avalanched `u64` (delegates to `SplitMix64`).
    pub static fun nextRandom(state: inout u64) -> u64
    spec { effects no_alloc, no_recursion } {
        state = SplitMix64.step(state)
        SplitMix64.mix(state)
    }
    private static fun lessTotal(_ a: f64, _ b: f64) -> bool
    spec { effects no_alloc, no_recursion } {
        if a != a { return false }
        if b != b { return true }
        a < b
    }
    private static fun siftDown(values: inout Span<f64>, start: usize, end: usize)
    spec { effects no_alloc, no_recursion; requires end <= values.count } {
        var root: usize = start
        while root *% 2 +% 1 < end limit 64 {
            let left: usize = root *% 2 +% 1
            let right: usize = left +% 1
            var largest: usize = root
            if Stats.lessTotal(values[largest], values[left]) { largest = left }
            if right < end && Stats.lessTotal(values[largest], values[right]) { largest = right }
            if largest == root { return }
            let tmp: f64 = values[root]
            values[root] = values[largest]
            values[largest] = tmp
            root = largest
        }
    }
    /// Sorts `values[0..count)` ascending in place via unbounded, zero-recursion `O(n log n)` NaN-safe heapsort.
    pub static fun sortF64(values: inout Span<f64>, count: usize)
    spec { effects no_alloc, no_recursion; requires count <= values.count } {
        if count <= 1 { return }
        var start: usize = count / 2
        while start > 0 limit 67_108_864 {
            start -%= 1
            Stats.siftDown(&values, start: start, end: count)
        }
        var end: usize = count
        while end > 1 limit 67_108_864 {
            end -%= 1
            let tmp: f64 = values[0]
            values[0] = values[end]
            values[end] = tmp
            Stats.siftDown(&values, start: 0, end: end)
        }
    }
    /// Computes Hyndman-Fan R-7 linear-interpolated quantile `q` (`0.0..=1.0`) from sorted finite `sorted[0..count)`.
    pub static fun quantileSorted(_ sorted: Span<f64>, count: usize, q: f64) -> f64
    spec { effects no_alloc, no_recursion; requires count <= sorted.count } {
        if count == 0 || !Stats.isFinite(q) { return 0.0 }
        if count == 1 || q <= 0.0 { return sorted[0] }
        if q >= 1.0 { return sorted[count -% 1] }
        let pos: f64 = q * ((count -% 1) as f64)
        let lo = pos as usize
        let hi: usize = (lo +% 1) < count ? (lo +% 1) : (count -% 1)
        let frac: f64 = pos - (lo as f64)
        (1.0 - frac) * sorted[lo] + frac * sorted[hi]
    }
    /// Copies finite values from `samples[0..count)` into `out`, returning finite count or `-1` on `.failOnNonFinite`.
    pub static fun filterFinite(_ samples: Span<f64>, count: usize, policy: NanPolicy, out: inout Span<f64>) -> i64
    spec { effects no_alloc, no_recursion; requires count <= samples.count && count <= out.count } {
        var n: usize = 0
        for i in 0..count {
            let x: f64 = samples[i]
            if !Stats.isFinite(x) {
                if policy == .failOnNonFinite { return -1 }
                continue
            }
            out[n] = x
            n +%= 1
        }
        n as i64
    }
    private static fun welfordScaled(_ samples: Span<f64>, count: usize, scale: f64, policy: NanPolicy) -> WelfordState
    spec { effects no_alloc, no_recursion; requires count <= samples.count } {
        var acc = WelfordState()
        for i in 0..count {
            let x: f64 = samples[i]
            if !Stats.isFinite(x) {
                if policy == .failOnNonFinite { return WelfordState(count: 0, mean: 0.0, m2: 0.0, scale: 1.0, valid: false) }
                continue
            }
            acc = acc.updated(x / scale)
        }
        WelfordState(count: acc.count, mean: acc.mean * scale, m2: acc.m2, scale: scale, valid: acc.valid)
    }
    /// Computes 1-pass chunked Welford-Chan moments over `samples[0..count)` (cancellation- & overflow-safe).
    pub static fun welford(_ samples: Span<f64>, count: usize, policy: NanPolicy = .skipNonFinite) -> WelfordState
    spec { effects no_alloc, no_recursion; requires count <= samples.count } {
        var maxAbs: f64 = 0.0
        for i in 0..count {
            let x: f64 = samples[i]
            if !Stats.isFinite(x) {
                if policy == .failOnNonFinite { return WelfordState(count: 0, mean: 0.0, m2: 0.0, scale: 1.0, valid: false) }
                continue
            }
            let a: f64 = Math.abs64(x)
            if a > maxAbs { maxAbs = a }
        }
        if maxAbs > 1.0e150 { return Stats.welfordScaled(samples, count: count, scale: maxAbs, policy: policy) }
        var total = WelfordState()
        var chunk = WelfordState()
        for i in 0..count {
            let x: f64 = samples[i]
            if !Stats.isFinite(x) { continue }
            chunk = chunk.updated(x)
            if chunk.count == 2048 {
                total = total.merged(chunk)
                chunk = WelfordState()
            }
        }
        total.merged(chunk)
    }
    /// Accumulates scaled centered bivariate moments into `out[0..8)` = `[n, mx, my, m2xS, m2yS, cxyS, sx, sy]`.
    private static fun bivariateMoments(_ xs: Span<f64>, _ ys: Span<f64>, count: usize, out: inout Span<f64>)
    spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count && out.count >= 8 } {
        var maxX: f64 = 0.0
        var maxY: f64 = 0.0
        for i in 0..count {
            let x: f64 = xs[i]
            let y: f64 = ys[i]
            if !Stats.isFinite(x) || !Stats.isFinite(y) { continue }
            if Math.abs64(x) > maxX { maxX = Math.abs64(x) }
            if Math.abs64(y) > maxY { maxY = Math.abs64(y) }
        }
        let sx: f64 = maxX > 1.0e150 ? maxX : 1.0
        let sy: f64 = maxY > 1.0e150 ? maxY : 1.0
        var n: usize = 0
        var mx: f64 = 0.0
        var my: f64 = 0.0
        var m2x: f64 = 0.0
        var m2y: f64 = 0.0
        var cxy: f64 = 0.0
        for i in 0..count {
            let x: f64 = xs[i]
            let y: f64 = ys[i]
            if !Stats.isFinite(x) || !Stats.isFinite(y) { continue }
            n +%= 1
            let nf = n as f64
            let xS: f64 = x / sx
            let yS: f64 = y / sy
            let dx: f64 = xS - mx
            let dy: f64 = yS - my
            mx += dx / nf
            my += dy / nf
            m2x += dx * (xS - mx)
            m2y += dy * (yS - my)
            cxy += dx * (yS - my)
        }
        out[0] = n as f64
        out[1] = mx * sx
        out[2] = my * sy
        out[3] = m2x
        out[4] = m2y
        out[5] = cxy
        out[6] = sx
        out[7] = sy
    }
    /// Computes Bessel-corrected sample covariance over finite pairs `(xs[i], ys[i])` via scaled Welford co-moment.
    pub static fun covariance(_ xs: Span<f64>, _ ys: Span<f64>, count: usize) -> f64
    spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count } {
        var m = Span<f64>(stack: 8)
        Stats.bivariateMoments(xs, ys, count: count, &m)
        m[0] > 1.0 ? ((m[5] / (m[0] - 1.0)) * m[6] * m[7]) : 0.0
    }
    /// Computes Pearson product-moment correlation `r` in `[-1.0, 1.0]` (`0.0` on `< 2` pairs or zero variance).
    pub static fun pearson(_ xs: Span<f64>, _ ys: Span<f64>, count: usize) -> f64
    spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count } {
        var m = Span<f64>(stack: 8)
        Stats.bivariateMoments(xs, ys, count: count, &m)
        if m[0] < 2.0 || m[3] <= 0.0 || m[4] <= 0.0 { return 0.0 }
        let r: f64 = m[5] / (Math.sqrt64(m[3]) * Math.sqrt64(m[4]))
        !Stats.isFinite(r) ? 0.0 : (r < -1.0 ? -1.0 : (r > 1.0 ? 1.0 : r))
    }
    /// Fits simple OLS linear regression `y = intercept + slope * x` over finite pairs using scaled centered moments.
    pub static fun linearRegression(_ xs: Span<f64>, _ ys: Span<f64>, count: usize) -> LinearRegression
    spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count } {
        var m = Span<f64>(stack: 8)
        Stats.bivariateMoments(xs, ys, count: count, &m)
        let n = m[0] as usize
        if n < 2 || m[3] <= 0.0 { return LinearRegression(count: n, slope: 0.0, intercept: 0.0, rSquared: 0.0, valid: false) }
        let slope: f64 = (m[5] / m[3]) * (m[7] / m[6])
        let intercept: f64 = m[2] - slope * m[1]
        let r2Raw: f64 = m[4] > 0.0 ? ((m[5] / m[3]) * (m[5] / m[4])) : 1.0
        let r2: f64 = !Stats.isFinite(r2Raw) ? 0.0 : (r2Raw < 0.0 ? 0.0 : (r2Raw > 1.0 ? 1.0 : r2Raw))
        let ok: bool = Stats.isFinite(slope) && Stats.isFinite(intercept)
        LinearRegression(count: n, slope: ok ? slope : 0.0, intercept: ok ? intercept : 0.0, rSquared: ok ? r2 : 0.0, valid: ok)
    }
    /// Computes two-sample unequal-variance Welch's `t`-test and Welch-Satterthwaite degrees of freedom.
    pub static fun welchTTest(_ xs: Span<f64>, countX: usize, _ ys: Span<f64>, countY: usize) -> WelchTTest
    spec { effects no_alloc, no_recursion; requires countX <= xs.count && countY <= ys.count } {
        let wx: WelfordState = Stats.welford(xs, count: countX)
        let wy: WelfordState = Stats.welford(ys, count: countY)
        if wx.count < 2 || wy.count < 2 { return WelchTTest(tStatistic: 0.0, degreesOfFreedom: 0.0, meanDiff: 0.0, standardError: 0.0, valid: false) }
        let sx: f64 = wx.stddev / Math.sqrt64(wx.count as f64)
        let sy: f64 = wy.stddev / Math.sqrt64(wy.count as f64)
        let hi: f64 = sx >= sy ? sx : sy
        if hi <= 0.0 || !Stats.isFinite(hi) { return WelchTTest(tStatistic: 0.0, degreesOfFreedom: 0.0, meanDiff: wx.mean - wy.mean, standardError: 0.0, valid: false) }
        let rx: f64 = sx / hi
        let ry: f64 = sy / hi
        let r2Sum: f64 = rx * rx + ry * ry
        let se: f64 = Math.sqrt64(r2Sum) * hi
        let diff: f64 = wx.mean - wy.mean
        let denom: f64 = (rx * rx * rx * rx) / ((wx.count -% 1) as f64) + (ry * ry * ry * ry) / ((wy.count -% 1) as f64)
        WelchTTest(tStatistic: diff / se, degreesOfFreedom: denom > 0.0 ? ((r2Sum * r2Sum) / denom) : 0.0, meanDiff: diff, standardError: se, valid: true)
    }
    /// Counts mild (`1.5*IQR..3*IQR`) and severe (`>3*IQR`) Tukey outliers into `outCounts[0..2)`.
    pub static fun countTukeyOutliers(_ sorted: Span<f64>, count: usize, q1: f64, q3: f64, outCounts: inout Span<usize>)
    spec { effects no_alloc, no_recursion; requires count <= sorted.count && outCounts.count >= 2 } {
        let iqr: f64 = q3 - q1
        var mild: usize = 0
        var severe: usize = 0
        for i in 0..count {
            let x: f64 = sorted[i]
            if x < q1 - 3.0 * iqr || x > q3 + 3.0 * iqr { severe +%= 1 }
            else if x < q1 - 1.5 * iqr || x > q3 + 1.5 * iqr { mild +%= 1 }
        }
        outCounts[0] = mild
        outCounts[1] = severe
    }
    /// Computes median absolute deviation (`median(|x_i - med|)`) over sorted finite values (`0` leaks).
    pub static fun computeMadSorted(_ sorted: Span<f64>, count: usize, med: f64) -> f64 {
        if count == 0 { return 0.0 }
        var devs = Span<f64>(heap: count)
        defer { devs.deallocate() }
        for i in 0..count { devs[i] = Math.abs64(sorted[i] - med) }
        Stats.sortF64(&devs, count: count)
        Stats.quantileSorted(devs, count: count, q: 0.5)
    }
    /// Computes unbounded percentile-bootstrap 95% and 99% median CIs into `outCi[0..4)` (`0` leaks, NaN-safe).
    pub static fun bootstrapMedianCI(_ samples: Span<f64>, count: usize, resamples: usize, seed: u64, outCi: inout Span<f64>) {
        if count == 0 || outCi.count < 4 { return }
        let rawN: usize = count <= samples.count ? count : samples.count
        var clean = Span<f64>(heap: rawN)
        defer { clean.deallocate() }
        let nSigned: i64 = Stats.filterFinite(samples, count: rawN, policy: .skipNonFinite, &clean)
        if nSigned <= 0 {
            for k in 0..4 { outCi[k] = 0.0 }
            return
        }
        let n = nSigned as usize
        let b: usize = resamples < 16 ? 16 : resamples
        var draw = Span<f64>(heap: n)
        var bootMedians = Span<f64>(heap: b)
        defer { draw.deallocate()
            bootMedians.deallocate() }
        var rng = FastRandom(seed: seed == 0 ? 0xB00757A75EED0001 : seed)
        for r in 0..b {
            for i in 0..n { draw[i] = clean[rng.nextBelow(bound: n as u64) as usize] }
            Stats.sortF64(&draw, count: n)
            bootMedians[r] = Stats.quantileSorted(draw, count: n, q: 0.5)
        }
        Stats.sortF64(&bootMedians, count: b)
        outCi[0] = Stats.quantileSorted(bootMedians, count: b, q: 0.025)
        outCi[1] = Stats.quantileSorted(bootMedians, count: b, q: 0.975)
        outCi[2] = Stats.quantileSorted(bootMedians, count: b, q: 0.005)
        outCi[3] = Stats.quantileSorted(bootMedians, count: b, q: 0.995)
    }
    private static fun emptySummary(skipped: usize, valid: bool) -> StatsSummary
    spec { effects no_alloc, no_recursion } {
        StatsSummary(
            count: 0, skippedNonFinite: skipped, min: 0.0, p25: 0.0, median: 0.0, p75: 0.0, p90: 0.0,
            p95: 0.0, p99: 0.0, max: 0.0, mean: 0.0, stddev: 0.0, mad: 0.0, iqr: 0.0,
            mildOutliers: 0, severeOutliers: 0, valid: valid
        )
    }
    /// Computes unbounded descriptive statistics over `samples[0..count)` (`0` leaks, NaN-safe, Welford-Chan moments).
    pub static fun summarize(_ samples: Span<f64>, count: usize, policy: NanPolicy = .skipNonFinite) -> StatsSummary {
        let rawN: usize = count <= samples.count ? count : samples.count
        if rawN == 0 { return Stats.emptySummary(skipped: 0, valid: false) }
        var sorted = Span<f64>(heap: rawN)
        defer { sorted.deallocate() }
        let nSigned: i64 = Stats.filterFinite(samples, count: rawN, policy: policy, &sorted)
        if nSigned <= 0 { return Stats.emptySummary(skipped: rawN, valid: false) }
        let n = nSigned as usize
        let wf: WelfordState = Stats.welford(sorted, count: n)
        Stats.sortF64(&sorted, count: n)
        let q1: f64 = Stats.quantileSorted(sorted, count: n, q: 0.25)
        let med: f64 = Stats.quantileSorted(sorted, count: n, q: 0.5)
        let q3: f64 = Stats.quantileSorted(sorted, count: n, q: 0.75)
        var outCnt = Span<usize>(stack: 2)
        Stats.countTukeyOutliers(sorted, count: n, q1: q1, q3: q3, &outCnt)
        StatsSummary(
            count: n, skippedNonFinite: rawN -% n, min: sorted[0], p25: q1, median: med, p75: q3,
            p90: Stats.quantileSorted(sorted, count: n, q: 0.90), p95: Stats.quantileSorted(sorted, count: n, q: 0.95),
            p99: Stats.quantileSorted(sorted, count: n, q: 0.99), max: sorted[n -% 1], mean: wf.mean, stddev: wf.stddev,
            mad: Stats.computeMadSorted(sorted, count: n, med: med), iqr: q3 - q1,
            mildOutliers: outCnt[0], severeOutliers: outCnt[1], valid: true
        )
    }
}
suite "al.std.math.stats — Welford-Chan, NaN-Safe Heapsort, OLS, Welch t-Test & Bootstrap" {
    test "Welford-Chan resists 1e9+x catastrophic cancellation and handles NaN/Inf cleanly" {
        let shifted: Span<f64> = [1_000_000_004.0, 1_000_000_007.0, 1_000_000_013.0, 1_000_000_016.0]
        let w: WelfordState = Stats.welford(shifted, count: 4)
        expect(w.valid && w.count == 4 && Math.abs64(w.variance - 30.0) < 1e-9)
        let wM: WelfordState = Stats.welford(shifted[0..2], count: 2).merged(Stats.welford(shifted[2..4], count: 2))
        expect(wM.count == 4 && Math.abs64(wM.variance - 30.0) < 1e-9)
        let nanVal: f64 = 0.0 / 0.0
        var dirty: Span<f64> = [30.0, nanVal, 10.0, 20.0]
        let sSkip: StatsSummary = Stats.summarize(dirty, count: 4, policy: .skipNonFinite)
        expect(sSkip.valid && sSkip.count == 3 && sSkip.skippedNonFinite == 1 && sSkip.median == 20.0)
        expect(!Stats.summarize(dirty, count: 4, policy: .failOnNonFinite).valid)
        Stats.sortF64(&dirty, count: 4)
        expect(dirty[0] == 10.0 && dirty[1] == 20.0 && dirty[2] == 30.0 && dirty[3] != dirty[3])
    }
    test "covariance, Pearson r, OLS linear regression, and Welch t-test match analytical values" {
        let xs: Span<f64> = [1.0, 2.0, 3.0, 4.0, 5.0]
        let ys: Span<f64> = [3.0, 5.0, 7.0, 9.0, 11.0]
        expect(Math.abs64(Stats.covariance(xs, ys, count: 5) - 5.0) < 1e-12 && Math.abs64(Stats.pearson(xs, ys, count: 5) - 1.0) < 1e-12)
        let ols: LinearRegression = Stats.linearRegression(xs, ys, count: 5)
        expect(ols.valid && ols.count == 5 && Math.abs64(ols.slope - 2.0) < 1e-12 && Math.abs64(ols.intercept - 1.0) < 1e-12 && Math.abs64(ols.rSquared - 1.0) < 1e-12)
        let a: Span<f64> = [10.0, 11.0, 12.0, 13.0, 14.0]
        let b: Span<f64> = [20.0, 21.0, 22.0, 23.0, 24.0]
        let wt: WelchTTest = Stats.welchTTest(a, countX: 5, b, countY: 5)
        expect(wt.valid && Math.abs64(wt.meanDiff - (-10.0)) < 1e-12 && wt.tStatistic < -9.0 && Math.abs64(wt.degreesOfFreedom - 8.0) < 1e-9)
    }
}
