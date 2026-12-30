/// Canonical unbounded statistical engine (`al.std.math.stats`, `proven mod`, zero leaks):
/// iterative NaN-safe heapsort, `Simd2<f64>`/`Simd4<f32>` + Welford-Chan moments, R-7 quantiles,
/// OLS regression, Welch's `t`-test, and percentile-bootstrap confidence intervals.
/// ```al
/// let xs: Span<f64> = [1_000_000_004.0, 1_000_000_007.0, 1_000_000_013.0, 1_000_000_016.0]
/// let w: WelfordState = Stats.welford(xs, count: 4)
/// expect(w.count == 4 && Math.abs64(w.variance - 30.0) < 1e-9)
/// ```
proven mod al.std.math.stats

use al.std.core.protocols
use al.std.intrinsics.accel
use al.std.math.random
use al.std.math.simd
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Controls how statistical kernels handle `NaN` and `+-Inf` values.
pub enum NanPolicy: u32 {
    case skipNonFinite = 0
    case failOnNonFinite = 1
}
/// 1-pass Welford / Chan-Golub-LeVeque online & mergeable moment accumulator (`no_alloc`, `proven`).
pub struct WelfordState: Equatable, TextOutputStreamable, Sendable {
    pub let count: usize
    pub let mean: f64
    pub let m2: f64
    pub let scale: f64
    pub let valid: bool
    pub init() spec { effects no_alloc, no_recursion } { WelfordState(count: 0, mean: 0.0, m2: 0.0, scale: 1.0, valid: true) }
    pub var variance: f64 { self.count > 1 ? ((self.m2 / ((self.count -% 1) as f64)) * self.scale * self.scale) : 0.0 }
    pub var populationVariance: f64 { self.count > 0 ? ((self.m2 / (self.count as f64)) * self.scale * self.scale) : 0.0 }
    pub var stddev: f64 { self.count > 1 && self.m2 > 0.0 ? (Math.sqrt64(self.m2 / ((self.count -% 1) as f64)) * self.scale) : 0.0 }
    pub var populationStddev: f64 { self.count > 0 && self.m2 > 0.0 ? (Math.sqrt64(self.m2 / (self.count as f64)) * self.scale) : 0.0 }
    pub fun updated(_ x: f64) -> WelfordState spec { effects no_alloc, no_recursion } {
        if !self.valid || !Stats.isFinite(x) { return self }
        let ax: f64 = Math.abs64(x)
        let s: f64 = (ax > 1.0e150 && ax > self.scale) ? ax : self.scale
        let ratio: f64 = self.scale / s
        let n: usize = self.count +% 1
        let d1S: f64 = (x / s) - (self.mean / s)
        let nextMean: f64 = self.mean + (d1S / (n as f64)) * s
        WelfordState(count: n, mean: nextMean, m2: self.m2 * ratio * ratio + d1S * ((x / s) - (nextMean / s)), scale: s, valid: true)
    }
    pub fun merged(_ other: WelfordState) -> WelfordState spec { effects no_alloc, no_recursion } {
        if !self.valid || !other.valid { return WelfordState(count: 0, mean: 0.0, m2: 0.0, scale: 1.0, valid: false) }
        if self.count == 0 { return other }
        if other.count == 0 { return self }
        let s: f64 = self.scale >= other.scale ? self.scale : other.scale
        let rA: f64 = self.scale / s
        let rB: f64 = other.scale / s
        let nA = self.count as f64
        let nB = other.count as f64
        let dS: f64 = (other.mean - self.mean) / s
        WelfordState(count: self.count +% other.count, mean: (nA * self.mean + nB * other.mean) / (nA + nB), m2: self.m2 * rA * rA + other.m2 * rB * rB + (dS * dS) * (nA * nB / (nA + nB)), scale: s, valid: true)
    }
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !self.valid { return TextStreamFmt.writeText(to: &out, b"WelfordState(invalid)") }
        TextStreamFmt.writeText(to: &out, b"WelfordState(n=") && TextStreamFmt.writeU64(to: &out, self.count as u64) && Stats.writeField(to: &out, b", mean=", self.mean) && Stats.writeField(to: &out, b", stddev=", self.stddev) && TextStreamFmt.writeByte(to: &out, ')')
    }
    pub fun toString() -> String { var s = String(capacity: 64)
        _ = self.write(to: &s)
        s }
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
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !self.valid { return TextStreamFmt.writeText(to: &out, b"StatsSummary(invalid)") }
        TextStreamFmt.writeText(to: &out, b"StatsSummary(n=") && TextStreamFmt.writeU64(to: &out, self.count as u64) && Stats.writeField(to: &out, b", min=", self.min) && Stats.writeField(to: &out, b", median=", self.median) && Stats.writeField(to: &out, b", max=", self.max) && Stats.writeField(to: &out, b", mean=", self.mean) && Stats.writeField(to: &out, b", stddev=", self.stddev) && TextStreamFmt.writeByte(to: &out, ')')
    }
    pub fun toString() -> String { var s = String(capacity: 96)
        _ = self.write(to: &s)
        s }
}
/// Canonical unbounded statistical engine (`al.std.math.stats`, `proven mod`, zero leaks).
pub struct Stats: Sendable {
    pub static fun isFinite(_ x: f64) -> bool spec { effects no_alloc, no_recursion } { (x - x) == 0.0 }
    private static fun maxAbsPair(_ lo: f64, _ hi: f64) -> f64 spec { effects no_alloc, no_recursion } { Math.abs64(lo) >= Math.abs64(hi) ? Math.abs64(lo) : Math.abs64(hi) }
    pub static fun writeFixed(to out: inout some TextOutputStream, _ val: f64, decimals: u32 = 2) -> bool {
        if !Stats.isFinite(val) { return TextStreamFmt.writeText(to: &out, val != val ? b"NaN" : (val < 0.0 ? b"-Inf" : b"Inf")) }
        var buf = Span<u8>(stack: 32)
        TextStreamFmt.writeText(to: &out, buf[0..StringFmt.formatFixed(val, decimals: decimals, &buf)])
    }
    private static fun writeField(to out: inout some TextOutputStream, _ label: Span<u8>, _ val: f64) -> bool { TextStreamFmt.writeText(to: &out, label) && Stats.writeFixed(to: &out, val, decimals: 2) }
    pub static fun nextRandom(state: inout u64) -> u64 spec { effects no_alloc, no_recursion } { state = SplitMix64.step(state)
        SplitMix64.mix(state) }
    private static fun lessTotal(_ a: f64, _ b: f64) -> bool spec { effects no_alloc, no_recursion } { a != a ? false : (b != b ? true : (a < b)) }
    private static fun siftDown(values: inout Span<f64>, start: usize, end: usize) spec { effects no_alloc, no_recursion; requires end <= values.count } {
        var root: usize = start
        while root *% 2 +% 1 < end limit 64 {
            let left: usize = root *% 2 +% 1
            var largest: usize = Stats.lessTotal(values[root], values[left]) ? left : root
            if left +% 1 < end && Stats.lessTotal(values[largest], values[left +% 1]) { largest = left +% 1 }
            if largest == root { return }
            let tmp: f64 = values[root]
            values[root] = values[largest]
            values[largest] = tmp
            root = largest
        }
    }
    /// Sorts `values[0..count)` ascending in place via unbounded, zero-recursion `O(n log n)` NaN-safe heapsort.
    pub static fun sortF64(values: inout Span<f64>, count: usize) spec { effects no_alloc, no_recursion; requires count <= values.count } {
        if count <= 1 { return }
        var start: usize = count / 2
        while start > 0 limit 67_108_864 { start -%= 1
            Stats.siftDown(&values, start: start, end: count) }
        var end: usize = count
        while end > 1 limit 67_108_864 { end -%= 1
            let tmp: f64 = values[0]
            values[0] = values[end]
            values[end] = tmp
            Stats.siftDown(&values, start: 0, end: end) }
    }
    /// Computes Hyndman-Fan R-7 linear-interpolated quantile `q` (`0.0..=1.0`) from sorted finite `sorted[0..count)`.
    pub static fun quantileSorted(_ sorted: Span<f64>, count: usize, q: f64) -> f64 spec { effects no_alloc, no_recursion; requires count <= sorted.count } {
        if count == 0 || !Stats.isFinite(q) { return 0.0 }
        if count == 1 || q <= 0.0 { return sorted[0] }
        if q >= 1.0 { return sorted[count -% 1] }
        let pos: f64 = q * ((count -% 1) as f64)
        let lo: usize = (pos >= 0.0 && pos < ((count -% 1) as f64)) ? (pos as usize) : (count -% 1)
        let frac: f64 = pos - (lo as f64)
        (1.0 - frac) * sorted[lo] + frac * sorted[(lo +% 1) < count ? (lo +% 1) : (count -% 1)]
    }
    /// Copies finite values from `samples[0..count)` into `out`, returning finite count or `-1` on `.failOnNonFinite`.
    pub static fun filterFinite(_ samples: Span<f64>, count: usize, policy: NanPolicy, out: inout Span<f64>) -> i64 spec { effects no_alloc, no_recursion; requires count <= samples.count && count <= out.count } {
        var n: usize = 0
        for i in 0..count { if !Stats.isFinite(samples[i]) { if policy == .failOnNonFinite { return -1 }
            continue }
            out[n] = samples[i]
            n +%= 1 }
        n as i64
    }
    private static fun welfordScaled(_ samples: Span<f64>, count: usize, scale: f64, policy: NanPolicy) -> WelfordState spec { effects no_alloc, no_recursion; requires count <= samples.count } {
        var acc = WelfordState()
        for i in 0..count { if !Stats.isFinite(samples[i]) { if policy == .failOnNonFinite { return WelfordState(count: 0, mean: 0.0, m2: 0.0, scale: 1.0, valid: false) }
            continue }
            acc = acc.updated(samples[i] / scale) }
        WelfordState(count: acc.count, mean: acc.mean * scale, m2: acc.m2, scale: scale, valid: acc.valid)
    }
    /// Vectorized `Simd4<f32>` sum-of-squares via `AlAccel.dotF32` (`FMLA.4S` dual accumulators).
    pub static fun sumSquaresF32(_ values: Span<f32>, count: usize) -> f32 spec { effects no_alloc, no_recursion; requires count <= values.count } { AlAccel.dotF32(values, values, count: count) }
    /// Vectorized `Simd4<f32>` horizontal sum (`FADD.4S` dual accumulators).
    pub static fun sumF32Simd(_ values: Span<f32>, count: usize) -> f32 spec { effects no_alloc, no_recursion; requires count <= values.count } {
        var v0 = Simd4<f32>.splat(0.0)
        var v1 = v0
        let octs: usize = count >> 3
        for g in 0..octs { v0 = v0.add(Simd4<f32>.load(values, at: g << 3))
            v1 = v1.add(Simd4<f32>.load(values, at: (g << 3) +% 4)) }
        var i: usize = octs << 3
        if i +% 4 <= count { v0 = v0.add(Simd4<f32>.load(values, at: i))
            i +%= 4 }
        var sum: f32 = v0.add(v1).reduceAdd()
        while i < count limit 4 { sum += values[i]
            i +%= 1 }
        sum
    }
    /// Vectorized `Simd4<f32>` mean & sample variance (`out[0]=mean, out[1]=sampleVar`) via dual-accumulator `FMLA.4S`.
    pub static fun meanVarianceF32(_ values: Span<f32>, count: usize, out: inout Span<f32>) -> bool spec { effects no_alloc, no_recursion; requires count <= values.count && out.count >= 2 } {
        if count == 0 { return false }
        let mean: f32 = Stats.sumF32Simd(values, count: count) / (count as f32)
        let vM = Simd4<f32>.splat(mean)
        var vQ0 = Simd4<f32>.splat(0.0)
        var vQ1 = vQ0
        let octs: usize = count >> 3
        for g in 0..octs { let d0 = Simd4<f32>.load(values, at: g << 3).sub(vM)
            let d1 = Simd4<f32>.load(values, at: (g << 3) +% 4).sub(vM)
            vQ0 = d0.fma(d0, vQ0)
            vQ1 = d1.fma(d1, vQ1) }
        var i: usize = octs << 3
        if i +% 4 <= count { let d0 = Simd4<f32>.load(values, at: i).sub(vM)
            vQ0 = d0.fma(d0, vQ0)
            i +%= 4 }
        var m2: f32 = vQ0.add(vQ1).reduceAdd()
        while i < count limit 4 { m2 = Math.fma32(values[i] - mean, values[i] - mean, m2)
            i +%= 1 }
        out[0] = mean
        out[1] = count > 1 ? (m2 / ((count -% 1) as f32)) : 0.0
        true
    }
    /// Vectorized `Simd2<f64>` horizontal sum over `values[0..count)` (`FADD.2D` dual accumulators).
    pub static fun sumSimd(_ values: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= values.count } {
        var acc0: Simd2<f64> = Simd2<f64>.splat(0.0)
        var acc1: Simd2<f64> = acc0
        let quads: usize = count >> 2
        for g in 0..quads { acc0 = acc0.add(Simd2<f64>.load(values, at: g << 2))
            acc1 = acc1.add(Simd2<f64>.load(values, at: (g << 2) +% 2)) }
        var i: usize = quads << 2
        if i +% 2 <= count { acc0 = acc0.add(Simd2<f64>.load(values, at: i))
            i +%= 2 }
        acc0.add(acc1).reduceAdd() + (i < count ? values[i] : 0.0)
    }
    /// Vectorized `Simd2<f64>` FMA dot product over `xs[0..count)` and `ys[0..count)` (`FMLA.2D`).
    pub static fun dotSimd(_ xs: Span<f64>, _ ys: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count } {
        var acc0: Simd2<f64> = Simd2<f64>.splat(0.0)
        var acc1: Simd2<f64> = acc0
        let quads: usize = count >> 2
        for g in 0..quads { acc0 = Simd2<f64>.load(xs, at: g << 2).fma(Simd2<f64>.load(ys, at: g << 2), acc0)
            acc1 = Simd2<f64>.load(xs, at: (g << 2) +% 2).fma(Simd2<f64>.load(ys, at: (g << 2) +% 2), acc1) }
        var i: usize = quads << 2
        if i +% 2 <= count { acc0 = Simd2<f64>.load(xs, at: i).fma(Simd2<f64>.load(ys, at: i), acc0)
            i +%= 2 }
        let total: f64 = acc0.add(acc1).reduceAdd()
        i < count ? Math.fma64(xs[i], ys[i], total) : total
    }
    /// Vectorized `Simd2<f64>` min/max over finite `values[0..count)` (`FMINNM.2D` / `FMAXNM.2D`) into `outMinMax[0..2)`.
    pub static fun minMaxSimd(_ values: Span<f64>, count: usize, outMinMax: inout Span<f64>) -> bool spec { effects no_alloc, no_recursion; requires count <= values.count && outMinMax.count >= 2 } {
        if count == 0 || !Stats.isFinite(values[0]) { return false }
        var vMin: Simd2<f64> = Simd2<f64>.splat(values[0])
        var vMax: Simd2<f64> = vMin
        var vCheck: Simd2<f64> = Simd2<f64>.splat(0.0)
        let pairs: usize = count >> 1
        for g in 0..pairs { let v: Simd2<f64> = Simd2<f64>.load(values, at: g << 1)
            vCheck = vCheck.add(v.sub(v))
            vMin = vMin.min(v)
            vMax = vMax.max(v) }
        if vCheck.reduceAdd() != 0.0 { return false }
        var lo: f64 = vMin.lane(0) < vMin.lane(1) ? vMin.lane(0) : vMin.lane(1)
        var hi: f64 = vMax.lane(0) > vMax.lane(1) ? vMax.lane(0) : vMax.lane(1)
        if (pairs << 1) < count { let vt: f64 = values[pairs << 1]
            if !Stats.isFinite(vt) { return false }
            if vt < lo { lo = vt }
            if vt > hi { hi = vt } }
        outMinMax[0] = lo
        outMinMax[1] = hi
        true
    }
    private static fun welfordFastSimd(_ samples: Span<f64>, count: usize) -> WelfordState spec { effects no_alloc, no_recursion; requires count <= samples.count && count >= 1 } {
        let nF = count as f64
        let mean0: f64 = Stats.sumSimd(samples, count: count) / nF
        let vMean = Simd2<f64>.splat(mean0)
        var sumD0 = Simd2<f64>.splat(0.0)
        var sumD1 = sumD0
        var sumSq0 = sumD0
        var sumSq1 = sumD0
        let quads: usize = count >> 2
        for g in 0..quads { let d0 = Simd2<f64>.load(samples, at: g << 2).sub(vMean)
            let d1 = Simd2<f64>.load(samples, at: (g << 2) +% 2).sub(vMean)
            sumD0 = sumD0.add(d0)
            sumD1 = sumD1.add(d1)
            sumSq0 = d0.fma(d0, sumSq0)
            sumSq1 = d1.fma(d1, sumSq1) }
        var i: usize = quads << 2
        if i +% 2 <= count { let d0 = Simd2<f64>.load(samples, at: i).sub(vMean)
            sumD0 = sumD0.add(d0)
            sumSq0 = d0.fma(d0, sumSq0)
            i +%= 2 }
        let dt: f64 = i < count ? (samples[i] - mean0) : 0.0
        let sumD: f64 = sumD0.add(sumD1).reduceAdd() + dt
        let m2Raw: f64 = Math.fma64(dt, dt, sumSq0.add(sumSq1).reduceAdd()) - (sumD * sumD) / nF
        WelfordState(count: count, mean: mean0 + sumD / nF, m2: m2Raw > 0.0 ? m2Raw : 0.0, scale: 1.0, valid: true)
    }
    private static fun welfordFallback(_ samples: Span<f64>, count: usize, policy: NanPolicy) -> WelfordState spec { effects no_alloc, no_recursion; requires count <= samples.count } {
        var maxAbs: f64 = 0.0
        for i in 0..count { if !Stats.isFinite(samples[i]) { if policy == .failOnNonFinite { return WelfordState(count: 0, mean: 0.0, m2: 0.0, scale: 1.0, valid: false) }
            continue }
            if Math.abs64(samples[i]) > maxAbs { maxAbs = Math.abs64(samples[i]) } }
        if maxAbs > 1.0e150 { return Stats.welfordScaled(samples, count: count, scale: maxAbs, policy: policy) }
        var total = WelfordState()
        var chunk = WelfordState()
        for i in 0..count { if !Stats.isFinite(samples[i]) { continue }
            chunk = chunk.updated(samples[i])
            if chunk.count == 2048 { total = total.merged(chunk)
                chunk = WelfordState() } }
        total.merged(chunk)
    }
    /// Computes moments over `samples[0..count)` (NEON `Simd2<f64>` fast path for all-finite inputs, chunked Welford-Chan fallback for dirty/extreme inputs).
    pub static fun welford(_ samples: Span<f64>, count: usize, policy: NanPolicy = .skipNonFinite) -> WelfordState spec { effects no_alloc, no_recursion; requires count <= samples.count } {
        if count == 0 { return WelfordState() }
        var mm = Span<f64>(stack: 2)
        if Stats.minMaxSimd(samples, count: count, &mm) { let maxAbs: f64 = Stats.maxAbsPair(mm[0], mm[1])
            return maxAbs <= 1.0e150 ? Stats.welfordFastSimd(samples, count: count) : Stats.welfordScaled(samples, count: count, scale: maxAbs, policy: policy) }
        Stats.welfordFallback(samples, count: count, policy: policy)
    }
    private static fun storeBivariate(out: inout Span<f64>, n: f64, mx: f64, my: f64, m2x: f64, m2y: f64, cxy: f64, sx: f64, sy: f64) spec { effects no_alloc, no_recursion; requires out.count >= 8 } { out[0] = n
        out[1] = mx
        out[2] = my
        out[3] = m2x
        out[4] = m2y
        out[5] = cxy
        out[6] = sx
        out[7] = sy }
    private static fun bivariateFastSimd(_ xs: Span<f64>, _ ys: Span<f64>, count: usize, out: inout Span<f64>) spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count && count >= 1 && out.count >= 8 } {
        let nF = count as f64
        let mx0: f64 = Stats.sumSimd(xs, count: count) / nF
        let my0: f64 = Stats.sumSimd(ys, count: count) / nF
        let vMx = Simd2<f64>.splat(mx0)
        let vMy = Simd2<f64>.splat(my0)
        var sDx = Simd2<f64>.splat(0.0)
        var sDy = sDx
        var m2x0 = sDx
        var m2y0 = sDx
        var cxy0 = sDx
        let pairs: usize = count >> 1
        for g in 0..pairs { let dx = Simd2<f64>.load(xs, at: g << 1).sub(vMx)
            let dy = Simd2<f64>.load(ys, at: g << 1).sub(vMy)
            sDx = sDx.add(dx)
            sDy = sDy.add(dy)
            m2x0 = dx.fma(dx, m2x0)
            m2y0 = dy.fma(dy, m2y0)
            cxy0 = dx.fma(dy, cxy0) }
        let tail: usize = pairs << 1
        let dxt: f64 = tail < count ? (xs[tail] - mx0) : 0.0
        let dyt: f64 = tail < count ? (ys[tail] - my0) : 0.0
        let sumDx: f64 = sDx.reduceAdd() + dxt
        let sumDy: f64 = sDy.reduceAdd() + dyt
        let m2xC: f64 = Math.fma64(dxt, dxt, m2x0.reduceAdd()) - (sumDx * sumDx) / nF
        let m2yC: f64 = Math.fma64(dyt, dyt, m2y0.reduceAdd()) - (sumDy * sumDy) / nF
        Stats.storeBivariate(&out, n: nF, mx: mx0 + sumDx / nF, my: my0 + sumDy / nF, m2x: m2xC > 0.0 ? m2xC : 0.0, m2y: m2yC > 0.0 ? m2yC : 0.0, cxy: Math.fma64(dxt, dyt, cxy0.reduceAdd()) - (sumDx * sumDy) / nF, sx: 1.0, sy: 1.0)
    }
    private static fun bivariateFallback(_ xs: Span<f64>, _ ys: Span<f64>, count: usize, out: inout Span<f64>) spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count && out.count >= 8 } {
        var maxX: f64 = 0.0
        var maxY: f64 = 0.0
        for i in 0..count { if !Stats.isFinite(xs[i]) || !Stats.isFinite(ys[i]) { continue }
            if Math.abs64(xs[i]) > maxX { maxX = Math.abs64(xs[i]) }
            if Math.abs64(ys[i]) > maxY { maxY = Math.abs64(ys[i]) } }
        let sx: f64 = maxX > 1.0e150 ? maxX : 1.0
        let sy: f64 = maxY > 1.0e150 ? maxY : 1.0
        var n: usize = 0
        var mx: f64 = 0.0
        var my: f64 = 0.0
        var m2x: f64 = 0.0
        var m2y: f64 = 0.0
        var cxy: f64 = 0.0
        for i in 0..count { if !Stats.isFinite(xs[i]) || !Stats.isFinite(ys[i]) { continue }
            n +%= 1
            let dx: f64 = xs[i] / sx - mx
            let dy: f64 = ys[i] / sy - my
            mx += dx / (n as f64)
            my += dy / (n as f64)
            m2x += dx * (xs[i] / sx - mx)
            m2y += dy * (ys[i] / sy - my)
            cxy += dx * (ys[i] / sy - my) }
        Stats.storeBivariate(&out, n: n as f64, mx: mx * sx, my: my * sy, m2x: m2x, m2y: m2y, cxy: cxy, sx: sx, sy: sy)
    }
    private static fun bivariateMoments(_ xs: Span<f64>, _ ys: Span<f64>, count: usize, out: inout Span<f64>) spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count && out.count >= 8 } {
        var mmX = Span<f64>(stack: 2)
        var mmY = Span<f64>(stack: 2)
        if count > 0 && Stats.minMaxSimd(xs, count: count, &mmX) && Stats.minMaxSimd(ys, count: count, &mmY) && Stats.maxAbsPair(mmX[0], mmX[1]) <= 1.0e150 && Stats.maxAbsPair(mmY[0], mmY[1]) <= 1.0e150 { Stats.bivariateFastSimd(xs, ys, count: count, &out)
            return }
        Stats.bivariateFallback(xs, ys, count: count, &out)
    }
    pub static fun covariance(_ xs: Span<f64>, _ ys: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count } {
        var m = Span<f64>(stack: 8)
        Stats.bivariateMoments(xs, ys, count: count, &m)
        m[0] > 1.0 ? ((m[5] / (m[0] - 1.0)) * m[6] * m[7]) : 0.0
    }
    pub static fun pearson(_ xs: Span<f64>, _ ys: Span<f64>, count: usize) -> f64 spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count } {
        var m = Span<f64>(stack: 8)
        Stats.bivariateMoments(xs, ys, count: count, &m)
        if m[0] < 2.0 || m[3] <= 0.0 || m[4] <= 0.0 { return 0.0 }
        let r: f64 = m[5] / (Math.sqrt64(m[3]) * Math.sqrt64(m[4]))
        !Stats.isFinite(r) ? 0.0 : (r < -1.0 ? -1.0 : (r > 1.0 ? 1.0 : r))
    }
    pub static fun linearRegression(_ xs: Span<f64>, _ ys: Span<f64>, count: usize) -> LinearRegression spec { effects no_alloc, no_recursion; requires count <= xs.count && count <= ys.count } {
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
    pub static fun welchTTest(_ xs: Span<f64>, countX: usize, _ ys: Span<f64>, countY: usize) -> WelchTTest spec { effects no_alloc, no_recursion; requires countX <= xs.count && countY <= ys.count } {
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
        let denom: f64 = (rx * rx * rx * rx) / ((wx.count -% 1) as f64) + (ry * ry * ry * ry) / ((wy.count -% 1) as f64)
        WelchTTest(tStatistic: (wx.mean - wy.mean) / se, degreesOfFreedom: denom > 0.0 ? ((r2Sum * r2Sum) / denom) : 0.0, meanDiff: wx.mean - wy.mean, standardError: se, valid: true)
    }
    pub static fun countTukeyOutliers(_ sorted: Span<f64>, count: usize, q1: f64, q3: f64, outCounts: inout Span<usize>) spec { effects no_alloc, no_recursion; requires count <= sorted.count && outCounts.count >= 2 } {
        let iqr: f64 = q3 - q1
        var mild: usize = 0
        var severe: usize = 0
        for i in 0..count { if sorted[i] < q1 - 3.0 * iqr || sorted[i] > q3 + 3.0 * iqr { severe +%= 1 }
            else if sorted[i] < q1 - 1.5 * iqr || sorted[i] > q3 + 1.5 * iqr { mild +%= 1 } }
        outCounts[0] = mild
        outCounts[1] = severe
    }
    pub static fun computeMadSorted(_ sorted: Span<f64>, count: usize, med: f64) -> f64 {
        if count == 0 { return 0.0 }
        var devs = Span<f64>(heap: count)
        defer { devs.deallocate() }
        for i in 0..count { devs[i] = Math.abs64(sorted[i] - med) }
        Stats.sortF64(&devs, count: count)
        Stats.quantileSorted(devs, count: count, q: 0.5)
    }
    pub static fun bootstrapMedianCI(_ samples: Span<f64>, count: usize, resamples: usize, seed: u64, outCi: inout Span<f64>) {
        if count == 0 || outCi.count < 4 { return }
        let rawN: usize = count <= samples.count ? count : samples.count
        var clean = Span<f64>(heap: rawN)
        defer { clean.deallocate() }
        let nSigned: i64 = Stats.filterFinite(samples, count: rawN, policy: .skipNonFinite, &clean)
        if nSigned <= 0 { for k in 0..4 { outCi[k] = 0.0 }
            return }
        let n = nSigned as usize
        let b: usize = resamples < 16 ? 16 : resamples
        var draw = Span<f64>(heap: n)
        var bootMedians = Span<f64>(heap: b)
        defer { draw.deallocate()
            bootMedians.deallocate() }
        var rng = FastRandom(seed: seed == 0 ? 0xB00757A75EED0001 : seed)
        for r in 0..b { for i in 0..n { draw[i] = clean[rng.nextBelow(bound: n as u64) as usize] }
            Stats.sortF64(&draw, count: n)
            bootMedians[r] = Stats.quantileSorted(draw, count: n, q: 0.5) }
        Stats.sortF64(&bootMedians, count: b)
        outCi[0] = Stats.quantileSorted(bootMedians, count: b, q: 0.025)
        outCi[1] = Stats.quantileSorted(bootMedians, count: b, q: 0.975)
        outCi[2] = Stats.quantileSorted(bootMedians, count: b, q: 0.005)
        outCi[3] = Stats.quantileSorted(bootMedians, count: b, q: 0.995)
    }
    private static fun emptySummary(skipped: usize, valid: bool) -> StatsSummary spec { effects no_alloc, no_recursion } { StatsSummary(count: 0, skippedNonFinite: skipped, min: 0.0, p25: 0.0, median: 0.0, p75: 0.0, p90: 0.0, p95: 0.0, p99: 0.0, max: 0.0, mean: 0.0, stddev: 0.0, mad: 0.0, iqr: 0.0, mildOutliers: 0, severeOutliers: 0, valid: valid) }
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
        StatsSummary(count: n, skippedNonFinite: rawN -% n, min: sorted[0], p25: q1, median: med, p75: q3, p90: Stats.quantileSorted(sorted, count: n, q: 0.90), p95: Stats.quantileSorted(sorted, count: n, q: 0.95), p99: Stats.quantileSorted(sorted, count: n, q: 0.99), max: sorted[n -% 1], mean: wf.mean, stddev: wf.stddev, mad: Stats.computeMadSorted(sorted, count: n, med: med), iqr: q3 - q1, mildOutliers: outCnt[0], severeOutliers: outCnt[1], valid: true)
    }
}
suite "al.std.math.stats — Welford-Chan, NaN-Safe Heapsort, OLS, Welch t-Test & Bootstrap" {
    test "Welford-Chan, NaN/Inf, Heapsort, OLS, Welch t-test & SIMD kernels" {
        let shifted: Span<f64> = [1_000_000_004.0, 1_000_000_007.0, 1_000_000_013.0, 1_000_000_016.0]
        let w: WelfordState = Stats.welford(shifted, count: 4)
        let wM: WelfordState = Stats.welford(shifted[0..2], count: 2).merged(Stats.welford(shifted[2..4], count: 2))
        expect(w.valid && w.count == 4 && Math.abs64(w.variance - 30.0) < 1e-9 && wM.count == 4 && Math.abs64(wM.variance - 30.0) < 1e-9)
        var dirty: Span<f64> = [30.0, 0.0 / 0.0, 10.0, 20.0]
        let sSkip: StatsSummary = Stats.summarize(dirty, count: 4, policy: .skipNonFinite)
        expect(sSkip.valid && sSkip.count == 3 && sSkip.skippedNonFinite == 1 && sSkip.median == 20.0 && !Stats.summarize(dirty, count: 4, policy: .failOnNonFinite).valid)
        Stats.sortF64(&dirty, count: 4)
        let xs: Span<f64> = [1.0, 2.0, 3.0, 4.0, 5.0]
        let ys: Span<f64> = [3.0, 5.0, 7.0, 9.0, 11.0]
        let ols: LinearRegression = Stats.linearRegression(xs, ys, count: 5)
        let wt: WelchTTest = Stats.welchTTest([10.0, 11.0, 12.0, 13.0, 14.0], countX: 5, [20.0, 21.0, 22.0, 23.0, 24.0], countY: 5)
        expect(dirty[0] == 10.0 && dirty[2] == 30.0 && dirty[3] != dirty[3] && Math.abs64(Stats.covariance(xs, ys, count: 5) - 5.0) < 1e-12 && Math.abs64(Stats.pearson(xs, ys, count: 5) - 1.0) < 1e-12 && ols.valid && Math.abs64(ols.slope - 2.0) < 1e-12 && Math.abs64(ols.intercept - 1.0) < 1e-12 && wt.valid && Math.abs64(wt.meanDiff - (-10.0)) < 1e-12)
        var v = Span<f64>(stack: 11)
        var w2 = Span<f64>(stack: 11)
        for i in 0..11 { v[i] = (i +% 1) as f64
            w2[i] = 2.0 }
        var mm = Span<f64>(stack: 2)
        expect(Stats.sumSimd(v, count: 11) == 66.0 && Stats.dotSimd(v, w2, count: 11) == 132.0 && Stats.minMaxSimd(v, count: 11, &mm) && mm[0] == 1.0 && mm[1] == 11.0)
        v[5] = 0.0 / 0.0
        expect(!Stats.minMaxSimd(v, count: 11, &mm))
    }
}
