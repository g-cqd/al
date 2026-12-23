/// Scientific benchmark statistics: R-7 quantiles, mean, stddev, MAD, IQR, Tukey outlier classification,
/// and deterministic `SplitMix64` bootstrap 95% / 99% confidence intervals with margins of error (`MoE`).
///
/// ```al
/// let data: Span<f64> = [10.0, 10.2, 9.8, 10.1, 9.9, 10.0, 10.3]
/// let s: SummaryStats = BenchStats.summarize(data, count: 7, bootstrapResamples: 100, seed: 42, zeroEnergyCount: 0)
/// s.count == 7 && s.median == 10.0
/// ```
proven mod al.std.bench.stats

/// Distribution-free summary statistics and bootstrap confidence intervals for a benchmark metric.
pub struct SummaryStats: Sendable {
    /// Number of valid measurement rounds included.
    pub let count: usize
    /// Minimum observed value (`p0`).
    pub let min: f64
    /// 25th percentile (`Q1`).
    pub let p25: f64
    /// 50th percentile (median).
    pub let median: f64
    /// 75th percentile (`Q3`).
    pub let p75: f64
    /// 90th percentile.
    pub let p90: f64
    /// 95th percentile.
    pub let p95: f64
    /// 99th percentile.
    pub let p99: f64
    /// Maximum observed value (`p100`).
    pub let max: f64
    /// Arithmetic mean.
    pub let mean: f64
    /// Bessel-corrected sample standard deviation (`n - 1`).
    pub let stddev: f64
    /// Median absolute deviation (`median(|x_i - median|)`).
    pub let mad: f64
    /// Interquartile range (`p75 - p25`).
    pub let iqr: f64
    /// Lower bound of the 95% bootstrap confidence interval for the median.
    pub let ci95Low: f64
    /// Upper bound of the 95% bootstrap confidence interval for the median.
    pub let ci95High: f64
    /// Lower bound of the 99% bootstrap confidence interval for the median.
    pub let ci99Low: f64
    /// Upper bound of the 99% bootstrap confidence interval for the median.
    pub let ci99High: f64
    /// Count of mild Tukey outliers (`1.5 * IQR` to `3.0 * IQR` outside `[Q1, Q3]`).
    pub let mildOutliers: usize
    /// Count of severe Tukey outliers (`> 3.0 * IQR` outside `[Q1, Q3]`).
    pub let severeOutliers: usize
    /// Number of rounds where OS energy telemetry quantized to `0` (`zE`).
    pub let zeroEnergyCount: usize

    /// Symmetric 95% half-width margin of error (`(ci95High - ci95Low) / 2`).
    pub var marginOfError95: f64 { (self.ci95High - self.ci95Low) * 0.5 }

    /// Symmetric 99% half-width margin of error (`(ci99High - ci99Low) / 2`).
    pub var marginOfError99: f64 { (self.ci99High - self.ci99Low) * 0.5 }

    /// Relative 95% margin of error as a percentage of `|median|`.
    pub var relativeMarginOfError95Pct: f64 {
        let denom: f64 = self.median < 0.0 ? (0.0 - self.median) : self.median
        denom > 0.0 ? ((self.marginOfError95 / denom) * 100.0) : 0.0
    }

    /// Coefficient of variation (`100 * stddev / |mean|`).
    pub var coefficientOfVariationPct: f64 {
        let denom: f64 = self.mean < 0.0 ? (0.0 - self.mean) : self.mean
        denom > 0.0 ? ((self.stddev / denom) * 100.0) : 0.0
    }

    /// Total Tukey outliers (mild + severe).
    pub var totalOutliers: usize { self.mildOutliers +% self.severeOutliers }

    /// `true` iff any round suffered zero-energy counter quantization (`zE > 0`).
    pub var hasZeroEnergyQuantization: bool { self.zeroEnergyCount > 0 }
}

/// Pure-`al` distribution-free statistical engine for microbenchmarks and A/B experiments.
pub struct BenchStats: Sendable {
    /// Maximum supported sample count per in-place stack/heap sort buffer (`4096`).
    pub static let maxSamples: usize = 4096
    /// Maximum supported bootstrap resamples (`4096`).
    pub static let maxResamples: usize = 4096
    /// Recommended minimum signal-to-noise ratio over the empty harness floor (`5.0x`).
    pub static let defaultMinSnr: f64 = 5.0

    /// Deterministic SplitMix64 step advancing `state` and returning an avalanched `u64`.
    pub static fun nextRandom(state: inout u64) -> u64
    spec { effects no_alloc, no_recursion } {
        state +%= 0x9E3779B97F4A7C15
        let z1: u64 = (state ^ (state >> 30)) *% 0xBF58476D1CE4E5B9
        let z2: u64 = (z1 ^ (z1 >> 27)) *% 0x94D049BB133111EB
        z2 ^ (z2 >> 31)
    }

    /// Sorts `values[0..count)` ascending in place using Shell sort (zero recursion, zero allocation).
    pub static fun sortF64(values: inout Span<f64>, count: usize)
    spec {
        effects no_alloc, no_recursion
        requires count <= values.count
    } {
        if count <= 1 {
            return
        }
        var gap: usize = count / 2
        while gap > 0 limit 64 {
            var i: usize = gap
            while i < count limit 16384 {
                let temp: f64 = values[i]
                var j: usize = i
                while j >= gap limit 16384 {
                    if values[j -% gap] <= temp {
                        break
                    }
                    values[j] = values[j -% gap]
                    j -%= gap
                }
                values[j] = temp
                i +%= 1
            }
            gap = gap / 2
        }
    }

    /// Computes linear-interpolated R-7 quantile `q` (`0.0..=1.0`) from an already-sorted span `sorted[0..count)`.
    pub static fun quantileSorted(_ sorted: Span<f64>, count: usize, q: f64) -> f64
    spec {
        effects no_alloc, no_recursion
        requires count <= sorted.count
    } {
        if count == 0 {
            return 0.0
        }
        if count == 1 || q <= 0.0 {
            return sorted[0]
        }
        if q >= 1.0 {
            return sorted[count -% 1]
        }
        let pos: f64 = q * ((count -% 1) as f64)
        let lo = pos as usize
        let hi: usize = (lo +% 1) < count ? (lo +% 1) : (count -% 1)
        let frac: f64 = pos - (lo as f64)
        sorted[lo] + frac * (sorted[hi] - sorted[lo])
    }

    /// Returns `true` iff `signalMedian` exceeds `noiseFloorMedian * minSnr`.
    pub static fun exceedsNoiseFloor(signalMedian: f64, noiseFloorMedian: f64, minSnr: f64) -> bool
    spec { effects no_alloc, no_recursion } {
        if noiseFloorMedian <= 0.0 {
            return signalMedian > 0.0
        }
        signalMedian >= noiseFloorMedian * minSnr
    }

    /// Exact Newton-Raphson `sqrt(x)` for non-negative `f64` (`no_alloc`, `no_recursion`, IEEE 754 precision).
    pub static fun sqrt64(_ value: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        if value <= 0.0 {
            return 0.0
        }
        var x: f64 = value >= 1.0 ? value : 1.0
        for _ in 0..32 {
            let next: f64 = 0.5 * (x + value / x)
            let diff: f64 = next >= x ? (next - x) : (x - next)
            x = next
            if diff <= 0.000_000_000_000_001 * (x >= 1.0 ? x : 1.0) {
                break
            }
        }
        x
    }

    private static fun computeMeanAndStddev(_ values: Span<f64>, count: usize, outPair: inout Span<f64>)
    spec {
        effects no_alloc, no_recursion
        requires count <= values.count && outPair.count >= 2
    } {
        if count == 0 {
            outPair[0] = 0.0
            outPair[1] = 0.0
            return
        }
        var sum: f64 = 0.0
        for i in 0..count {
            sum += values[i]
        }
        let mean: f64 = sum / (count as f64)
        var m2: f64 = 0.0
        for i in 0..count {
            let d: f64 = values[i] - mean
            m2 = m2 + d * d
        }
        outPair[0] = mean
        outPair[1] = count > 1 ? BenchStats.sqrt64(m2 / ((count -% 1) as f64)) : 0.0
    }

    private static fun countOutliers(
        _ sorted: Span<f64>,
        count: usize,
        q1: f64,
        q3: f64,
        outCounts: inout Span<usize>
    )
    spec {
        effects no_alloc, no_recursion
        requires count <= sorted.count && outCounts.count >= 2
    } {
        let iqr: f64 = q3 - q1
        let mildLo: f64 = q1 - 1.5 * iqr
        let mildHi: f64 = q3 + 1.5 * iqr
        let sevLo: f64 = q1 - 3.0 * iqr
        let sevHi: f64 = q3 + 3.0 * iqr
        var mild: usize = 0
        var severe: usize = 0
        for i in 0..count {
            let x: f64 = sorted[i]
            if x < sevLo || x > sevHi {
                severe +%= 1
            } else if x < mildLo || x > mildHi {
                mild +%= 1
            }
        }
        outCounts[0] = mild
        outCounts[1] = severe
    }

    private static fun computeMad(_ sorted: Span<f64>, count: usize, med: f64) -> f64 {
        if count == 0 {
            return 0.0
        }
        var devs = Span<f64>(capacity: count)
        for i in 0..count {
            let d: f64 = sorted[i] - med
            devs[i] = d < 0.0 ? (0.0 - d) : d
        }
        BenchStats.sortF64(&devs, count: count)
        BenchStats.quantileSorted(devs, count: count, q: 0.5)
    }

    /// Computes percentile-bootstrap 95% and 99% confidence intervals for the sample median into `outCi[0..4)`.
    pub static fun bootstrapMedianCI(
        _ samples: Span<f64>,
        count: usize,
        resamples: usize,
        seed: u64,
        outCi: inout Span<f64>
    ) {
        if count == 0 || outCi.count < 4 {
            return
        }
        let n: usize = count <= BenchStats.maxSamples ? count : BenchStats.maxSamples
        let clamped: usize = resamples <= BenchStats.maxResamples ? resamples : BenchStats.maxResamples
        let b: usize = resamples < 16 ? 16 : clamped
        var draw = Span<f64>(capacity: n)
        var bootMedians = Span<f64>(capacity: b)
        var rng: u64 = seed == 0 ? 0xB00757A75EED0001 : seed
        for r in 0..b {
            for i in 0..n {
                let idx = (BenchStats.nextRandom(&rng) % (n as u64)) as usize
                draw[i] = samples[idx]
            }
            BenchStats.sortF64(&draw, count: n)
            bootMedians[r] = BenchStats.quantileSorted(draw, count: n, q: 0.5)
        }
        BenchStats.sortF64(&bootMedians, count: b)
        outCi[0] = BenchStats.quantileSorted(bootMedians, count: b, q: 0.025)
        outCi[1] = BenchStats.quantileSorted(bootMedians, count: b, q: 0.975)
        outCi[2] = BenchStats.quantileSorted(bootMedians, count: b, q: 0.005)
        outCi[3] = BenchStats.quantileSorted(bootMedians, count: b, q: 0.995)
    }

    /// Produces a full [[SummaryStats]] record with exact quantiles, MAD/IQR, Tukey outliers, and bootstrap CIs.
    pub static fun summarize(
        _ samples: Span<f64>,
        count: usize,
        bootstrapResamples: usize,
        seed: u64,
        zeroEnergyCount: usize
    ) -> SummaryStats {
        let n: usize = count <= samples.count ? count : samples.count
        if n == 0 {
            return SummaryStats(
                count: 0, min: 0.0, p25: 0.0, median: 0.0, p75: 0.0, p90: 0.0, p95: 0.0, p99: 0.0, max: 0.0,
                mean: 0.0, stddev: 0.0, mad: 0.0, iqr: 0.0, ci95Low: 0.0, ci95High: 0.0, ci99Low: 0.0,
                ci99High: 0.0, mildOutliers: 0, severeOutliers: 0, zeroEnergyCount: zeroEnergyCount
            )
        }
        var sorted = Span<f64>(capacity: n)
        for i in 0..n {
            sorted[i] = samples[i]
        }
        BenchStats.sortF64(&sorted, count: n)
        let q1: f64 = BenchStats.quantileSorted(sorted, count: n, q: 0.25)
        let med: f64 = BenchStats.quantileSorted(sorted, count: n, q: 0.5)
        let q3: f64 = BenchStats.quantileSorted(sorted, count: n, q: 0.75)
        var ms = Span<f64>(stack: 2)
        BenchStats.computeMeanAndStddev(sorted, count: n, &ms)
        var outCnt = Span<usize>(stack: 2)
        BenchStats.countOutliers(sorted, count: n, q1: q1, q3: q3, &outCnt)
        var ci = Span<f64>(stack: 4)
        BenchStats.bootstrapMedianCI(samples, count: n, resamples: bootstrapResamples, seed: seed, &ci)
        SummaryStats(
            count: n, min: sorted[0], p25: q1, median: med, p75: q3,
            p90: BenchStats.quantileSorted(sorted, count: n, q: 0.90),
            p95: BenchStats.quantileSorted(sorted, count: n, q: 0.95),
            p99: BenchStats.quantileSorted(sorted, count: n, q: 0.99),
            max: sorted[n -% 1], mean: ms[0], stddev: ms[1], mad: BenchStats.computeMad(sorted, count: n, med: med),
            iqr: q3 - q1, ci95Low: ci[0], ci95High: ci[1], ci99Low: ci[2], ci99High: ci[3],
            mildOutliers: outCnt[0], severeOutliers: outCnt[1], zeroEnergyCount: zeroEnergyCount
        )
    }
}

suite "BenchStats Distribution & Bootstrap CIs" {
    test "summarize computes exact R-7 quantiles, MAD, IQR, outliers, and tight 95%/99% CIs" {
        let data: Span<f64> = [
            10.0, 10.2, 9.8, 10.1, 9.9, 10.0, 10.3, 9.7, 10.1, 10.0,
            10.2, 9.9, 10.0, 10.1, 9.8, 10.0, 10.2, 9.9, 10.1, 10.0, 25.0
        ]
        let s: SummaryStats = BenchStats.summarize(
            data, count: 21, bootstrapResamples: 500, seed: 42, zeroEnergyCount: 0
        )
        expect(s.count == 21)
        expect(s.min == 9.7 && s.max == 25.0)
        expect(s.median == 10.0)
        expect(s.p25 >= 9.8 && s.p25 <= 10.0)
        expect(s.p75 >= 10.1 && s.p75 <= 10.2)
        expect(s.severeOutliers == 1, "25.0 must be flagged as a severe Tukey outlier")
        expect(s.ci95Low <= s.median && s.median <= s.ci95High)
        expect(s.ci99Low <= s.ci95Low && s.ci95High <= s.ci99High)
        expect(s.marginOfError95 > 0.0 && s.marginOfError95 < 0.5)
        expect(s.relativeMarginOfError95Pct < 5.0)
        expect(!s.hasZeroEnergyQuantization)
        expect(BenchStats.exceedsNoiseFloor(signalMedian: 10.0, noiseFloorMedian: 1.0, minSnr: 5.0))
        expect(!BenchStats.exceedsNoiseFloor(signalMedian: 3.0, noiseFloorMedian: 1.0, minSnr: 5.0))
    }

    test "summarize handles empty, single-element & constant datasets with zero variance cleanly" {
        let empty: Span<f64> = [0.0]
        let z: SummaryStats = BenchStats.summarize(empty, count: 0, bootstrapResamples: 50, seed: 1, zeroEnergyCount: 2)
        expect(z.count == 0 && z.median == 0.0 && z.hasZeroEnergyQuantization)

        let one: Span<f64> = [42.0]
        let s1: SummaryStats = BenchStats.summarize(one, count: 1, bootstrapResamples: 50, seed: 1, zeroEnergyCount: 0)
        expect(s1.count == 1 && s1.min == 42.0 && s1.max == 42.0 && s1.median == 42.0 && s1.stddev == 0.0)

        let flat: Span<f64> = [7.5, 7.5, 7.5, 7.5, 7.5]
        let sf: SummaryStats = BenchStats.summarize(flat, count: 5, bootstrapResamples: 50, seed: 1, zeroEnergyCount: 0)
        expect(sf.mean == 7.5 && sf.stddev == 0.0 && sf.mad == 0.0 && sf.iqr == 0.0 && sf.severeOutliers == 0)
    }
}
