/// Paired A/B bootstrap comparison and regression verdict engine (`candidate / baseline`) with 95%/99% CIs.
///
/// ```al
/// let base: Span<f64> = [100.0, 102.0, 99.0, 101.0, 100.5, 98.5, 101.5]
/// let fast: Span<f64> = [50.0, 51.0, 49.5, 50.5, 50.2, 49.3, 50.7]
/// let cmp: PairedComparison = BenchCompare.comparePaired(baseline: base, candidate: fast, count: 7, bootstrapResamples: 200, seed: 7)
/// cmp.verdict == .faster && cmp.speedup > 1.9
/// ```
proven mod al.std.bench.stats_compare

use al.std.bench.stats
use al.std.math.stats

/// Statistical verdict for an A/B paired benchmark comparison (`lower is better` polarity).
pub enum CompareVerdict: u32 {
    /// Candidate is statistically faster (95% ratio CI strictly `< 1.0`).
    case faster = 0
    /// No statistically significant difference (95% ratio CI spans `1.0`).
    case noChange = 1
    /// Candidate is statistically slower (95% ratio CI strictly `> 1.0`).
    case slower = 2

    /// Returns `true` when a statistically significant change was detected.
    pub var isSignificant: bool { self != .noChange }
}

/// Paired bootstrap comparison (`candidate / baseline`) across interleaved A/B rounds.
pub struct PairedComparison: Sendable {
    /// Number of paired rounds evaluated.
    pub let rounds: usize
    /// Median per-round ratio (`candidate[i] / baseline[i]`).
    pub let ratioMedian: f64
    /// Lower bound of the 95% paired bootstrap ratio confidence interval.
    pub let ci95Low: f64
    /// Upper bound of the 95% paired bootstrap ratio confidence interval.
    pub let ci95High: f64
    /// Lower bound of the 99% paired bootstrap ratio confidence interval.
    pub let ci99Low: f64
    /// Upper bound of the 99% paired bootstrap ratio confidence interval.
    pub let ci99High: f64
    /// Statistical verdict at 95% confidence (`faster`, `noChange`, `slower`).
    pub let verdict: CompareVerdict

    /// Reciprocal speedup factor (`baseline / candidate`, i.e., `1.0 / ratioMedian`).
    pub var speedup: f64 { self.ratioMedian > 0.0 ? (1.0 / self.ratioMedian) : 0.0 }

    /// Percentage change relative to baseline (`(ratioMedian - 1.0) * 100.0`).
    pub var percentChange: f64 { (self.ratioMedian - 1.0) * 100.0 }

    /// Symmetric 95% half-width margin of error on the ratio.
    pub var marginOfError95: f64 { (self.ci95High - self.ci95Low) * 0.5 }

    /// `true` iff the 95% ratio CI excludes `1.0`.
    pub var isSignificant95: bool { self.ci95High < 1.0 || self.ci95Low > 1.0 }

    /// `true` iff the 99% ratio CI excludes `1.0`.
    pub var isSignificant99: bool { self.ci99High < 1.0 || self.ci99Low > 1.0 }
}

/// Paired A/B bootstrap analyzer eliminating drift and thermal bias across interleaved rounds.
pub struct BenchCompare: Sendable {
    /// Compares paired `baseline[0..count)` and `candidate[0..count)` rounds via deterministic paired bootstrap.
    pub static fun comparePaired(
        baseline: Span<f64>,
        candidate: Span<f64>,
        count: usize,
        bootstrapResamples: usize,
        seed: u64
    ) -> PairedComparison {
        let minLen: usize = baseline.count < candidate.count ? baseline.count : candidate.count
        let n: usize = count < minLen ? count : minLen
        if n == 0 {
            return PairedComparison(
                rounds: 0, ratioMedian: 1.0, ci95Low: 1.0, ci95High: 1.0,
                ci99Low: 1.0, ci99High: 1.0, verdict: .noChange
            )
        }
        var ratios = Span<f64>(heap: n)
        var sorted = Span<f64>(heap: n)
        defer { ratios.deallocate() }
        defer { sorted.deallocate() }
        var validN: usize = 0
        for i in 0..n {
            let b: f64 = baseline[i]
            let c: f64 = candidate[i]
            if Stats.isFinite(b) && Stats.isFinite(c) && b > 0.0 && c >= 0.0 {
                let r: f64 = c / b
                ratios[validN] = r
                sorted[validN] = r
                validN +%= 1
            }
        }
        if validN == 0 {
            return PairedComparison(
                rounds: 0, ratioMedian: 1.0, ci95Low: 1.0, ci95High: 1.0,
                ci99Low: 1.0, ci99High: 1.0, verdict: .noChange
            )
        }
        Stats.sortF64(&sorted, count: validN)
        let med: f64 = Stats.quantileSorted(sorted, count: validN, q: 0.5)
        var ci = Span<f64>(stack: 4)
        Stats.bootstrapMedianCI(ratios, count: validN, resamples: bootstrapResamples, seed: seed, &ci)
        let verdict: CompareVerdict = ci[1] < 1.0 ? .faster : (ci[0] > 1.0 ? .slower : .noChange)
        PairedComparison(
            rounds: validN,
            ratioMedian: med,
            ci95Low: ci[0],
            ci95High: ci[1],
            ci99Low: ci[2],
            ci99High: ci[3],
            verdict: verdict
        )
    }

    /// Evaluates a CI regression gate: returns `true` iff `comparison.ci95Low` exceeds `1.0 + maxRegressionPct / 100`.
    pub static fun failsRegressionGate(_ comparison: PairedComparison, maxRegressionPct: f64) -> bool
    spec { effects no_alloc, no_recursion } {
        let limit: f64 = 1.0 + (maxRegressionPct / 100.0)
        comparison.ci95Low > limit
    }
}

suite "BenchCompare Paired A/B Bootstrap" {
    test "detects statistically significant 2x speedup and rejects noise-only differences" {
        let base: Span<f64> = [
            100.0, 102.0, 99.0, 101.0, 100.5, 98.5, 101.5, 100.0, 99.5, 100.5, 101.0
        ]
        let fast: Span<f64> = [
            50.0, 51.0, 49.5, 50.5, 50.2, 49.3, 50.7, 50.0, 49.8, 50.2, 50.5
        ]
        let same: Span<f64> = [
            101.0, 99.0, 100.5, 99.5, 100.0, 101.0, 99.0, 100.5, 99.5, 100.0, 100.2
        ]
        let cmpFast: PairedComparison = BenchCompare.comparePaired(
            baseline: base, candidate: fast, count: 11, bootstrapResamples: 400, seed: 7
        )
        expect(cmpFast.verdict == .faster)
        expect(cmpFast.verdict.isSignificant)
        expect(cmpFast.isSignificant95 && cmpFast.isSignificant99)
        expect(cmpFast.ratioMedian > 0.49 && cmpFast.ratioMedian < 0.51)
        expect(cmpFast.speedup > 1.95 && cmpFast.speedup < 2.05)
        expect(!BenchCompare.failsRegressionGate(cmpFast, maxRegressionPct: 5.0))

        let cmpSame: PairedComparison = BenchCompare.comparePaired(
            baseline: base, candidate: same, count: 11, bootstrapResamples: 400, seed: 7
        )
        expect(cmpSame.verdict == .noChange)
        expect(!cmpSame.isSignificant95)

        let cmpSlow: PairedComparison = BenchCompare.comparePaired(
            baseline: fast, candidate: base, count: 11, bootstrapResamples: 400, seed: 7
        )
        expect(cmpSlow.verdict == .slower)
        expect(BenchCompare.failsRegressionGate(cmpSlow, maxRegressionPct: 5.0))
    }
}
