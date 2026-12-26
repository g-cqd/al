/// Stable C-ABI facade for `std/bench` (`al_bench_*`), enabling C, Swift, Rust, Zig, and Python projects
/// to embed `al`'s exact hardware telemetry, distribution-free bootstrap statistics, and paired A/B verdicts.
///
/// Uses zero-copy `@export("al_bench_*")` trampolines over strict `lowerCamelCase` `al` entrypoints.
///
/// ```al
/// var words = Span<u64>(stack: 10)
/// expect(benchCaptureCounters(&words) == 1 && benchBlackholeU64(42) == 42)
/// ```
proven mod al.std.bench.capi

use al.std.bench.clock
use al.std.bench.counters
use al.std.bench.stats
use al.std.bench.stats_compare

/// Returns the monotonic raw timestamp in nanoseconds (`CLOCK_UPTIME_RAW` / `CLOCK_MONOTONIC`).
@export("al_bench_now_ns")
pub fun benchNowNs() -> u64 {
    BenchClock.nowNanoseconds()
}

/// Anti-DCE compiler optimization barrier for 64-bit values.
@export("al_bench_blackhole_u64")
pub fun benchBlackholeU64(_ value: u64) -> u64 {
    BenchClock.blackHoleU64(value)
}

/// Pins the current thread to performance (`1`), efficiency (`2`), or default (`0`) cluster on Apple Silicon.
@export("al_bench_pin_cluster")
pub fun benchPinCluster(_ mode: u32) -> i32 {
    switch mode {
        case 1 { BenchClock.pinCluster(.performance) }
        case 2 { BenchClock.pinCluster(.efficiency) }
        default { 0 }
    }
}

/// Captures a 10-word hardware/OS resource snapshot into `outWords[0..10)`:
/// `[0]=wallNs, [1]=userNs, [2]=sysNs, [3]=instructions, [4]=cycles,
///  [5]=physFootprintBytes, [6]=peakFootprintBytes, [7]=energyNj, [8]=minorFaults, [9]=contextSwitches`.
/// Returns `1` on success, `0` on failure.
@export("al_bench_capture_counters")
pub fun benchCaptureCounters(_ outWords: inout Span<u64>) -> i32 {
    if outWords.count < 10 {
        return 0
    }
    let s: ResourceSnapshot = HardwareCounters.capture()
    outWords[0] = s.wallNs
    outWords[1] = s.userNs
    outWords[2] = s.systemNs
    outWords[3] = s.instructions
    outWords[4] = s.cycles
    outWords[5] = s.physFootprintBytes
    outWords[6] = s.peakFootprintBytes
    outWords[7] = s.energyNj
    outWords[8] = s.minorFaults
    outWords[9] = s.totalContextSwitches
    s.valid ? 1 : 0
}

/// Computes scientific summary statistics for `samples[0..count)` into `outMetrics[0..12)`:
/// `[0]=min, [1]=p25, [2]=median, [3]=p75, [4]=p95, [5]=p99, [6]=max, [7]=mean, [8]=stddev,
///  [9]=ci95Low, [10]=ci95High, [11]=marginOfError95`. Returns `1` on success.
@export("al_bench_summarize_f64")
pub fun benchSummarizeF64(
    _ samples: Span<f64>,
    count: usize,
    resamples: usize,
    seed: u64,
    _ outMetrics: inout Span<f64>
) -> i32 {
    if count == 0 || count > samples.count || outMetrics.count < 12 {
        return 0
    }
    let s: SummaryStats = BenchStats.summarize(
        samples, count: count, bootstrapResamples: resamples, seed: seed, zeroEnergyCount: 0
    )
    outMetrics[0] = s.min
    outMetrics[1] = s.p25
    outMetrics[2] = s.median
    outMetrics[3] = s.p75
    outMetrics[4] = s.p95
    outMetrics[5] = s.p99
    outMetrics[6] = s.max
    outMetrics[7] = s.mean
    outMetrics[8] = s.stddev
    outMetrics[9] = s.ci95Low
    outMetrics[10] = s.ci95High
    outMetrics[11] = s.marginOfError95
    1
}

/// Computes paired A/B bootstrap ratio statistics (`candidate / baseline`) into `outMetrics[0..6)`:
/// `[0]=ratioMedian, [1]=ci95Low, [2]=ci95High, [3]=speedup, [4]=marginOfError95, [5]=verdict (-1/0/+1)`.
@export("al_bench_compare_paired_f64")
pub fun benchComparePairedF64(
    _ baseline: Span<f64>,
    _ candidate: Span<f64>,
    count: usize,
    resamples: usize,
    seed: u64,
    _ outMetrics: inout Span<f64>
) -> i32 {
    if count == 0 || outMetrics.count < 6 {
        return 0
    }
    let cmp: PairedComparison = BenchCompare.comparePaired(
        baseline: baseline, candidate: candidate, count: count, bootstrapResamples: resamples, seed: seed
    )
    outMetrics[0] = cmp.ratioMedian
    outMetrics[1] = cmp.ci95Low
    outMetrics[2] = cmp.ci95High
    outMetrics[3] = cmp.speedup
    outMetrics[4] = cmp.marginOfError95
    let v: f64 = switch cmp.verdict {
        case .faster { -1.0 }
        case .slower { 1.0 }
        default { 0.0 }
    }
    outMetrics[5] = v
    1
}

suite "C-ABI Facade (al_bench_*)" {
    test "C-ABI counter capture, summary, and paired comparison return exact telemetry" {
        var words = Span<u64>(stack: 10)
        expect(benchCaptureCounters(&words) == 1)
        expect(words[0] > 0 && words[5] > 0)
        expect(benchBlackholeU64(42) == 42)
        expect(benchPinCluster(1) == 0)

        let xs: Span<f64> = [10.0, 10.1, 9.9, 10.0, 10.2, 9.8, 10.0]
        var m = Span<f64>(stack: 12)
        expect(benchSummarizeF64(xs, count: 7, resamples: 200, seed: 1, &m) == 1)
        expect(m[2] == 10.0 && m[9] <= 10.0 && m[10] >= 10.0)

        let ys: Span<f64> = [5.0, 5.05, 4.95, 5.0, 5.1, 4.9, 5.0]
        var cm = Span<f64>(stack: 6)
        expect(benchComparePairedF64(xs, ys, count: 7, resamples: 200, seed: 1, &cm) == 1)
        expect(cm[3] > 1.9 && cm[3] < 2.1)
        expect(cm[5] == -1.0)
    }
}
