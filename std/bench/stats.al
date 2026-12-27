/// Scientific benchmark statistics delegating to canonical unbounded `al.std.math.stats` (`proven mod`, zero leaks):
/// R-7 quantiles, Welford-Chan mean/stddev, MAD, IQR, Tukey outlier classification, and deterministic bootstrap CIs.
///
/// ```al
/// let data: Span<f64> = [10.0, 10.2, 9.8, 10.1, 9.9, 10.0, 10.3]
/// let s: SummaryStats = BenchStats.summarize(data, count: 7, bootstrapResamples: 100, seed: 42, zeroEnergyCount: 0)
/// s.count == 7 && s.median == 10.0
/// ```
proven mod al.std.bench.stats

use al.std.math.stats

/// Distribution-free summary statistics and bootstrap confidence intervals for a benchmark metric.
pub struct SummaryStats: Sendable {
    /// Number of valid finite measurement rounds included.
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
    /// Welford-Chan arithmetic mean.
    pub let mean: f64
    /// Welford-Chan Bessel-corrected sample standard deviation (`n - 1`).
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
        let denom: f64 = Math.abs64(self.median)
        denom > 0.0 ? ((self.marginOfError95 / denom) * 100.0) : 0.0
    }

    /// Coefficient of variation (`100 * stddev / |mean|`).
    pub var coefficientOfVariationPct: f64 {
        let denom: f64 = Math.abs64(self.mean)
        denom > 0.0 ? ((self.stddev / denom) * 100.0) : 0.0
    }

    /// Total Tukey outliers (mild + severe).
    pub var totalOutliers: usize { self.mildOutliers +% self.severeOutliers }

    /// `true` iff any round suffered zero-energy counter quantization (`zE > 0`).
    pub var hasZeroEnergyQuantization: bool { self.zeroEnergyCount > 0 }
}

/// `al` distribution-free statistical engine for microbenchmarks (backed by `al.std.math.stats.Stats`).
pub struct BenchStats: Sendable {
    /// Recommended minimum signal-to-noise ratio over the empty harness floor (`5.0x`).
    pub static let defaultMinSnr: f64 = 5.0

    /// Deterministic SplitMix64 step delegating to `Stats.nextRandom`.
    pub static fun nextRandom(state: inout u64) -> u64
    spec { effects no_alloc, no_recursion } { Stats.nextRandom(&state) }

    /// Sorts `values[0..count)` ascending via unbounded NaN-safe `Stats.sortF64`.
    pub static fun sortF64(values: inout Span<f64>, count: usize)
    spec { effects no_alloc, no_recursion; requires count <= values.count } {
        Stats.sortF64(&values, count: count)
    }

    /// Computes linear-interpolated Hyndman-Fan R-7 quantile `q` from sorted `sorted[0..count)`.
    pub static fun quantileSorted(_ sorted: Span<f64>, count: usize, q: f64) -> f64
    spec { effects no_alloc, no_recursion; requires count <= sorted.count } {
        Stats.quantileSorted(sorted, count: count, q: q)
    }

    /// Returns `true` iff `signalMedian` exceeds `noiseFloorMedian * minSnr`.
    pub static fun exceedsNoiseFloor(signalMedian: f64, noiseFloorMedian: f64, minSnr: f64) -> bool
    spec { effects no_alloc, no_recursion } {
        if !Stats.isFinite(signalMedian) || !Stats.isFinite(noiseFloorMedian) { return false }
        if noiseFloorMedian <= 0.0 { return signalMedian > 0.0 }
        signalMedian >= noiseFloorMedian * minSnr
    }

    /// Exact hardware square root (`Math.sqrt64`) returning `0.0` for `<= 0` or non-finite values.
    pub static fun sqrt64(_ value: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        (!Stats.isFinite(value) || value <= 0.0) ? 0.0 : Math.sqrt64(value)
    }

    /// Computes unbounded, leak-free percentile-bootstrap 95% and 99% median CIs into `outCi[0..4)`.
    pub static fun bootstrapMedianCI(
        _ samples: Span<f64>, count: usize, resamples: usize, seed: u64, outCi: inout Span<f64>
    ) {
        Stats.bootstrapMedianCI(samples, count: count, resamples: resamples, seed: seed, &outCi)
    }

    /// Produces a full [[SummaryStats]] record with unbounded R-7 quantiles, Welford moments, MAD/IQR,
    /// Tukey outliers, and zero-leak bootstrap CIs.
    pub static fun summarize(
        _ samples: Span<f64>, count: usize, bootstrapResamples: usize, seed: u64, zeroEnergyCount: usize
    ) -> SummaryStats {
        let s: StatsSummary = Stats.summarize(samples, count: count, policy: .skipNonFinite)
        if !s.valid || s.count == 0 {
            return SummaryStats(
                count: 0, min: 0.0, p25: 0.0, median: 0.0, p75: 0.0, p90: 0.0, p95: 0.0, p99: 0.0, max: 0.0,
                mean: 0.0, stddev: 0.0, mad: 0.0, iqr: 0.0, ci95Low: 0.0, ci95High: 0.0, ci99Low: 0.0,
                ci99High: 0.0, mildOutliers: 0, severeOutliers: 0, zeroEnergyCount: zeroEnergyCount
            )
        }
        var ci = Span<f64>(stack: 4)
        Stats.bootstrapMedianCI(samples, count: count, resamples: bootstrapResamples, seed: seed, &ci)
        SummaryStats(
            count: s.count, min: s.min, p25: s.p25, median: s.median, p75: s.p75,
            p90: s.p90, p95: s.p95, p99: s.p99, max: s.max, mean: s.mean, stddev: s.stddev,
            mad: s.mad, iqr: s.iqr, ci95Low: ci[0], ci95High: ci[1], ci99Low: ci[2], ci99High: ci[3],
            mildOutliers: s.mildOutliers, severeOutliers: s.severeOutliers, zeroEnergyCount: zeroEnergyCount
        )
    }
}

suite "BenchStats Distribution & Bootstrap CIs" {
    test "summarize computes exact R-7 quantiles, MAD, IQR, outliers, and tight 95%/99% CIs with zero leaks" {
        let data: Span<f64> = [
            10.0, 10.2, 9.8, 10.1, 9.9, 10.0, 10.3, 9.7, 10.1, 10.0,
            10.2, 9.9, 10.0, 10.1, 9.8, 10.0, 10.2, 9.9, 10.1, 10.0, 25.0
        ]
        let s: SummaryStats = BenchStats.summarize(
            data, count: 21, bootstrapResamples: 500, seed: 42, zeroEnergyCount: 0
        )
        expect(s.count == 21 && s.min == 9.7 && s.max == 25.0 && s.median == 10.0)
        expect(s.p25 >= 9.8 && s.p25 <= 10.0 && s.p75 >= 10.1 && s.p75 <= 10.2)
        expect(s.severeOutliers == 1, "25.0 must be flagged as a severe Tukey outlier")
        expect(s.ci95Low <= s.median && s.median <= s.ci95High)
        expect(s.ci99Low <= s.ci95Low && s.ci95High <= s.ci99High)
        expect(s.marginOfError95 > 0.0 && s.marginOfError95 < 0.5 && s.relativeMarginOfError95Pct < 5.0)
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
