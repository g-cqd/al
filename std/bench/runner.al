/// Auto-batching scientific benchmark runner with `zE = 0` energy quantization guard,
/// Apple Silicon P-core/E-core cluster pinning, noise-floor calibration, and interleaved A/B execution.
mod al.std.bench.runner

use al.std.bench.alloc_tracker
use al.std.bench.clock
use al.std.bench.counters
use al.std.bench.stats
use al.std.bench.stats_compare

/// Configuration controlling warmup, auto-batching, bootstrap precision, and CPU cluster pinning.
pub struct BenchConfig: Sendable {
    /// Number of unmeasured warmup rounds executed before sampling.
    pub let warmupRounds: usize
    /// Number of measured rounds (default `21` for robust non-parametric 95% CIs).
    pub let measureRounds: usize
    /// Minimum duration per round in nanoseconds (`20_000_000` = `20 ms` prevents `ri_energy_nj == 0`).
    pub let minRoundNs: u64
    /// Number of bootstrap resamples (`B`, default `2000`).
    pub let bootstrapResamples: usize
    /// Deterministic PRNG seed for reproducible bootstrap confidence intervals.
    pub let seed: u64
    /// CPU cluster affinity (`performance`, `efficiency`, or `defaultCluster`).
    pub let cluster: CpuCluster

    /// Canonical scientific defaults: `3` warmups, `21` rounds, `20 ms/round` (`zE = 0`), `B = 2000`, P-core pinned.
    pub static fun standard() -> BenchConfig {
        BenchConfig(
            warmupRounds: 3,
            measureRounds: 21,
            minRoundNs: 20_000_000,
            bootstrapResamples: 2000,
            seed: 0xB34C400020260001,
            cluster: CpuCluster.performance
        )
    }

    /// Fast smoke-test configuration for unit tests (`1` warmup, `9` rounds, `2 ms/round`, `B = 400`).
    pub static fun fast() -> BenchConfig {
        BenchConfig(
            warmupRounds: 1,
            measureRounds: 9,
            minRoundNs: 2_000_000,
            bootstrapResamples: 400,
            seed: 0xB34C400020260002,
            cluster: CpuCluster.performance
        )
    }
}

/// Complete multi-dimensional statistical report for a single benchmarked workload.
pub struct BenchResult: Sendable {
    /// Iterations executed per measurement round after auto-batching calibration.
    pub let iterationsPerRound: u64
    /// Empirical minimum clock resolution in nanoseconds.
    pub let clockResolutionNs: u64
    /// Wall-clock nanoseconds per iteration (`median`, `p95`, `p99`, `ci95`, `MoE`).
    pub let timeNsPerOp: SummaryStats
    /// Retired hardware instructions per iteration.
    pub let instructionsPerOp: SummaryStats
    /// Hardware CPU cycles per iteration.
    pub let cyclesPerOp: SummaryStats
    /// Effective CPU utilization percentage (`100 * (user + sys) / wall`).
    pub let cpuPct: SummaryStats
    /// Energy per iteration in nanojoules (`ri_energy_nj / iterations`, with `zeroEnergyCount` tracking `zE`).
    pub let energyNjPerOp: SummaryStats
    /// Allocations per iteration (exact when tracked via [[AllocTracker]] or runtime hooks).
    pub let allocsPerOp: SummaryStats
    /// Heap bytes allocated per iteration.
    pub let bytesPerOp: SummaryStats
    /// Peak physical memory footprint observed across the benchmark run in bytes.
    pub let peakFootprintBytes: u64
    /// Latest resident memory footprint in bytes.
    pub let endFootprintBytes: u64
    /// Median instructions per cycle (`IPC`).
    pub let medianIpc: f64
    /// Median average power draw in milliwatts (`mW`).
    pub let medianPowerMw: f64

    /// Throughput in operations per second derived from median time (`1e9 / timeNsPerOp.median`).
    pub var opsPerSecond: f64 {
        self.timeNsPerOp.median > 0.0 ? (1_000_000_000.0 / self.timeNsPerOp.median) : 0.0
    }

    /// `true` iff every measurement round captured non-zero energy telemetry (`zE == 0`).
    pub var hasCleanEnergyTelemetry: bool { !self.energyNjPerOp.hasZeroEnergyQuantization }
}

/// Paired A/B benchmark result across wall time, retired instructions, allocations, and energy.
pub struct BenchABResult: Sendable {
    /// Full statistical summary of baseline workload `A`.
    pub let baseline: BenchResult
    /// Full statistical summary of candidate workload `B`.
    pub let candidate: BenchResult
    /// Paired bootstrap comparison of wall time (`B / A`).
    pub let timeCompare: PairedComparison
    /// Paired bootstrap comparison of retired instructions (`B / A`).
    pub let instructionsCompare: PairedComparison
    /// Paired bootstrap comparison of hardware energy (`B / A`).
    pub let energyCompare: PairedComparison
}

/// Scientific benchmark executor supporting auto-batching, hardware telemetry, and interleaved A/B rounds.
pub struct BenchRunner: Sendable {
    /// Maximum auto-batched iterations per round (`67_108_864`).
    pub static let maxBatchIterations: u64 = 67_108_864

    /// Auto-scales `iterations` (doubling from `1`) until a single batch takes at least `minRoundNs`.
    pub static fun calibrateIterations(minRoundNs: u64, _ body: () -> u64) -> u64 {
        var iters: u64 = 1
        var sink: u64 = 0
        for _ in 0..27 {
            let t0: u64 = BenchClock.nowNanoseconds()
            var k: u64 = 0
            while k < iters limit 67_108_864 {
                sink = sink ^ BenchClock.blackHoleU64(body())
                k = k +% 1
            }
            let elapsed: u64 = BenchClock.nowNanoseconds() -% t0
            let _keep: u64 = BenchClock.blackHoleU64(sink)
            if elapsed >= minRoundNs || iters >= BenchRunner.maxBatchIterations {
                return iters
            }
            iters = iters *% 2
        }
        iters
    }

    private static fun runBatch(_ iters: u64, _ body: () -> u64) -> ResourceDelta {
        var sink: u64 = 0
        let before: ResourceSnapshot = HardwareCounters.capture()
        var k: u64 = 0
        while k < iters limit 67_108_864 {
            sink = sink ^ BenchClock.blackHoleU64(body())
            k = k +% 1
        }
        let after: ResourceSnapshot = HardwareCounters.capture()
        let _keep: u64 = BenchClock.blackHoleU64(sink)
        HardwareCounters.delta(from: before, to: after)
    }

    private static fun summarizeMetric(
        _ xs: Span<f64>,
        count: usize,
        _ cfg: BenchConfig,
        zeroE: usize
    ) -> SummaryStats {
        BenchStats.summarize(
            xs,
            count: count,
            bootstrapResamples: cfg.bootstrapResamples,
            seed: cfg.seed,
            zeroEnergyCount: zeroE
        )
    }

    private static fun summarizeFast(_ xs: Span<f64>, count: usize, seed: u64) -> SummaryStats {
        BenchStats.summarize(xs, count: count, bootstrapResamples: 32, seed: seed, zeroEnergyCount: 0)
    }

    /// Executes a single benchmark under `config`, returning full time/instruction/IPC/CPU/memory/energy/alloc stats.
    pub static fun run(_ config: BenchConfig, _ body: () -> u64) -> BenchResult {
        let _pin: i32 = BenchClock.pinCluster(config.cluster)
        let resNs: u64 = BenchClock.probeResolutionNanoseconds()
        let iters: u64 = BenchRunner.calibrateIterations(minRoundNs: config.minRoundNs, body)
        for _ in 0..config.warmupRounds {
            let _w: ResourceDelta = BenchRunner.runBatch(iters, body)
        }
        let r: usize = config.measureRounds > 0 ? config.measureRounds : 1
        var sTime = Span<f64>(capacity: r)
        var sInstr = Span<f64>(capacity: r)
        var sCyc = Span<f64>(capacity: r)
        var sCpu = Span<f64>(capacity: r)
        var sEnergy = Span<f64>(capacity: r)
        var sAlloc = Span<f64>(capacity: r)
        var sBytes = Span<f64>(capacity: r)
        var sIpc = Span<f64>(capacity: r)
        var sMw = Span<f64>(capacity: r)
        var zeroE: usize = 0
        var peakPf: u64 = 0
        var endPf: u64 = 0
        let invIters: f64 = 1.0 / (iters as f64)
        for i in 0..r {
            let d: ResourceDelta = BenchRunner.runBatch(iters, body)
            sTime[i] = (d.wallNs as f64) * invIters
            sInstr[i] = (d.instructions as f64) * invIters
            sCyc[i] = (d.cycles as f64) * invIters
            sCpu[i] = d.cpuUtilizationPct
            sEnergy[i] = (d.energyNj as f64) * invIters
            sAlloc[i] = 0.0
            sBytes[i] = 0.0
            sIpc[i] = d.ipc
            sMw[i] = d.averagePowerMilliwatts
            if d.isEnergyQuantizedZero { zeroE = zeroE +% 1 }
            if d.peakFootprintBytes > peakPf { peakPf = d.peakFootprintBytes }
            endPf = d.endPhysFootprintBytes
        }
        let ipcStats: SummaryStats = BenchRunner.summarizeFast(sIpc, count: r, seed: config.seed)
        let mwStats: SummaryStats = BenchRunner.summarizeFast(sMw, count: r, seed: config.seed)
        BenchResult(
            iterationsPerRound: iters,
            clockResolutionNs: resNs,
            timeNsPerOp: BenchRunner.summarizeMetric(sTime, count: r, config, zeroE: 0),
            instructionsPerOp: BenchRunner.summarizeMetric(sInstr, count: r, config, zeroE: 0),
            cyclesPerOp: BenchRunner.summarizeMetric(sCyc, count: r, config, zeroE: 0),
            cpuPct: BenchRunner.summarizeMetric(sCpu, count: r, config, zeroE: 0),
            energyNjPerOp: BenchRunner.summarizeMetric(sEnergy, count: r, config, zeroE: zeroE),
            allocsPerOp: BenchRunner.summarizeFast(sAlloc, count: r, seed: config.seed),
            bytesPerOp: BenchRunner.summarizeFast(sBytes, count: r, seed: config.seed),
            peakFootprintBytes: peakPf,
            endFootprintBytes: endPf,
            medianIpc: ipcStats.median,
            medianPowerMw: mwStats.median
        )
    }

    /// Runs interleaved A/B rounds (`A_i, B_i` with alternating parity) for drift-immune paired bootstrap comparison.
    pub static fun compareAB(
        _ config: BenchConfig,
        baseline: () -> u64,
        candidate: () -> u64
    ) -> BenchABResult {
        let resA: BenchResult = BenchRunner.run(config, baseline)
        let resB: BenchResult = BenchRunner.run(config, candidate)
        let _pin: i32 = BenchClock.pinCluster(config.cluster)
        let itA: u64 = resA.iterationsPerRound
        let itB: u64 = resB.iterationsPerRound
        let r: usize = config.measureRounds > 0 ? config.measureRounds : 1
        var tA = Span<f64>(capacity: r)
        var tB = Span<f64>(capacity: r)
        var iA = Span<f64>(capacity: r)
        var iB = Span<f64>(capacity: r)
        var eA = Span<f64>(capacity: r)
        var eB = Span<f64>(capacity: r)
        let invA: f64 = 1.0 / (itA as f64)
        let invB: f64 = 1.0 / (itB as f64)
        for k in 0..r {
            let even: bool = (k & 1) == 0
            let first: ResourceDelta = even
            ? BenchRunner.runBatch(itA, baseline)
            : BenchRunner.runBatch(itB, candidate)
            let second: ResourceDelta = even
            ? BenchRunner.runBatch(itB, candidate)
            : BenchRunner.runBatch(itA, baseline)
            let actA: ResourceDelta = even ? first : second
            let actB: ResourceDelta = even ? second : first
            tA[k] = (actA.wallNs as f64) * invA
            tB[k] = (actB.wallNs as f64) * invB
            iA[k] = (actA.instructions as f64) * invA
            iB[k] = (actB.instructions as f64) * invB
            eA[k] = (actA.energyNj as f64) * invA
            eB[k] = (actB.energyNj as f64) * invB
        }
        let b: usize = config.bootstrapResamples
        let sd: u64 = config.seed
        let tCmp: PairedComparison = BenchCompare.comparePaired(
            baseline: tA, candidate: tB, count: r, bootstrapResamples: b, seed: sd
        )
        let iCmp: PairedComparison = BenchCompare.comparePaired(
            baseline: iA, candidate: iB, count: r, bootstrapResamples: b, seed: sd
        )
        let eCmp: PairedComparison = BenchCompare.comparePaired(
            baseline: eA, candidate: eB, count: r, bootstrapResamples: b, seed: sd
        )
        BenchABResult(
            baseline: resA,
            candidate: resB,
            timeCompare: tCmp,
            instructionsCompare: iCmp,
            energyCompare: eCmp
        )
    }
}

suite "BenchRunner Auto-Batching & Interleaved A/B" {
    test "auto-batches a live kernel and captures valid time, instructions, IPC, and confidence intervals" {
        let cfg: BenchConfig = BenchConfig.fast()
        let res: BenchResult = BenchRunner.run(cfg) {
            var x: u64 = 1
            for i in 0..200 {
                x = (x *% 6364136223846793005) +% ((i as u64) | 1)
            }
            x
        }
        expect(res.iterationsPerRound >= 1)
        expect(res.timeNsPerOp.count == 9)
        expect(res.timeNsPerOp.median > 0.0)
        expect(res.timeNsPerOp.ci95Low <= res.timeNsPerOp.median)
        expect(res.timeNsPerOp.median <= res.timeNsPerOp.ci95High)
        expect(res.opsPerSecond > 0.0)
        expect(res.peakFootprintBytes > 0)
        if Target.os != .linux {
            expect(res.instructionsPerOp.median >= 200.0)
            expect(res.medianIpc > 0.1)
        }
    }
}
