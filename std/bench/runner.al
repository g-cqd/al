/// Auto-batching scientific benchmark runner with `zE = 0` energy quantization guard,
/// Apple Silicon P-core/E-core cluster pinning, live `@__al_bench_alloc_stat` allocation tracking,
/// and interleaved A/B execution (`100%` pure-`al` `al_pure` self-hosted).
///
/// ```al
/// let cfg: BenchConfig = .fast()
/// let res: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)
/// res.rounds == 9 && res.timeMedianNs > 0.0
/// ```
proven mod al.std.bench.runner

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

    invariant { self.measureRounds >= 1 && self.bootstrapResamples >= 1 && self.minRoundNs >= 1 }

    /// Canonical scientific defaults: `3` warmups, `21` rounds, `20 ms/round` (`zE = 0`), `B = 2000`, P-core pinned.
    pub static fun standard() -> BenchConfig {
        BenchConfig(
            warmupRounds: 3, measureRounds: 21, minRoundNs: 20_000_000,
            bootstrapResamples: 2000, seed: 0xB34C400020260001, cluster: .performance
        )
    }

    /// Fast smoke-test configuration for unit tests (`1` warmup, `9` rounds, `2 ms/round`, `B = 400`).
    pub static fun fast() -> BenchConfig {
        BenchConfig(
            warmupRounds: 1, measureRounds: 9, minRoundNs: 2_000_000,
            bootstrapResamples: 400, seed: 0xB34C400020260002, cluster: .performance
        )
    }
}

/// Compact multi-dimensional scientific benchmark summary (`25` scalar fields, zero nested struct bloat).
pub struct BenchResult: Sendable {
    /// Iterations executed per measurement round after auto-batching calibration.
    pub let iterationsPerRound: u64
    /// Number of measured rounds.
    pub let rounds: usize
    /// Empirical minimum clock resolution in nanoseconds.
    pub let clockResolutionNs: u64
    /// Count of rounds where `ri_energy_nj` quantized to `0` (`zE`).
    pub let zeroEnergyRounds: usize
    /// Median wall-clock time per iteration in nanoseconds.
    pub let timeMedianNs: f64
    /// Lower bound of 95% bootstrap CI for wall-clock time (`ns/op`).
    pub let timeCi95LowNs: f64
    /// Upper bound of 95% bootstrap CI for wall-clock time (`ns/op`).
    pub let timeCi95HighNs: f64
    /// 95th percentile wall-clock time (`ns/op`).
    pub let timeP95Ns: f64
    /// 99th percentile wall-clock time (`ns/op`).
    pub let timeP99Ns: f64
    /// Median retired hardware instructions per iteration.
    pub let instrMedian: f64
    /// Lower bound of 95% CI for retired instructions per iteration.
    pub let instrCi95Low: f64
    /// Upper bound of 95% CI for retired instructions per iteration.
    pub let instrCi95High: f64
    /// Median hardware CPU cycles per iteration.
    pub let cyclesMedian: f64
    /// Median instructions per cycle (`IPC`).
    pub let medianIpc: f64
    /// Median CPU utilization percentage (`100 * (user + sys) / wall`).
    pub let cpuPctMedian: f64
    /// Median hardware energy per iteration in nanojoules (`ri_energy_nj / op`).
    pub let energyNjMedian: f64
    /// Lower bound of 95% CI for energy (`nJ/op`).
    pub let energyCi95Low: f64
    /// Upper bound of 95% CI for energy (`nJ/op`).
    pub let energyCi95High: f64
    /// Median average power draw in milliwatts (`mW`).
    pub let medianPowerMw: f64
    /// Median live heap allocations per iteration (`@__al_bench_alloc_stat`).
    pub let allocsPerOp: f64
    /// Median live heap frees per iteration.
    pub let freesPerOp: f64
    /// Median live heap bytes allocated per iteration.
    pub let bytesPerOp: f64
    /// Peak physical memory footprint observed across the benchmark run in bytes.
    pub let peakFootprintBytes: u64
    /// Latest resident memory footprint in bytes.
    pub let endFootprintBytes: u64
    /// Total Tukey outliers (mild + severe) in wall-clock samples.
    pub let outlierCount: usize

    /// Symmetric 95% half-width margin of error on wall-clock time (`ns/op`).
    pub var timeMoE95Ns: f64 { (self.timeCi95HighNs - self.timeCi95LowNs) * 0.5 }

    /// Symmetric 95% half-width margin of error on retired instructions (`instr/op`).
    pub var instrMoE95: f64 { (self.instrCi95High - self.instrCi95Low) * 0.5 }

    /// Symmetric 95% half-width margin of error on hardware energy (`nJ/op`).
    pub var energyMoE95Nj: f64 { (self.energyCi95High - self.energyCi95Low) * 0.5 }

    /// Throughput in operations per second derived from median time (`1e9 / timeMedianNs`).
    pub var opsPerSecond: f64 { self.timeMedianNs > 0.0 ? (1_000_000_000.0 / self.timeMedianNs) : 0.0 }

    /// `true` iff every measurement round captured non-zero energy telemetry (`zE == 0`).
    pub var hasCleanEnergyTelemetry: bool { self.zeroEnergyRounds == 0 }
}

/// Built-in reference kernels for self-test and CLI calibration (`0=lcg_512`, `1=lcg_128`, `2=alloc_256B`).
pub struct BenchKernels: Sendable {
    /// Executes one iteration of built-in kernel `kernelId` (`0=lcg_512`, `1=lcg_128`, `2=alloc_256B`).
    pub static fun step(_ kernelId: u32) -> u64 {
        if kernelId == 1 {
            var x: u64 = 1
            for k in 0..128 {
                x = (x *% 6364136223846793005) +% ((k as u64) | 1)
            }
            return x
        }
        if kernelId == 2 {
            var buf = Span<u8>.allocate(count: 256)
            buf[0] = 0x5A
            buf[255] = 0xA5
            let acc: u64 = (buf[0] as u64) +% (buf[255] as u64)
            buf.deallocate()
            return acc
        }
        var x: u64 = 1
        for k in 0..512 {
            x = (x *% 6364136223846793005) +% ((k as u64) | 1)
        }
        x
    }
}

/// Scientific benchmark executor supporting auto-batching, live alloc/PMU/energy telemetry, and interleaved A/B rounds.
pub struct BenchRunner: Sendable {
    /// Maximum auto-batched iterations per round (`67_108_864`).
    pub static let maxBatchIterations: u64 = 67_108_864

    /// Auto-scales `iterations` (doubling from `1`) until a single batch of `kernelId` takes `>= minRoundNs`.
    pub static fun calibrateKernel(minRoundNs: u64, kernelId: u32) -> u64 {
        var iters: u64 = 1
        var sink: u64 = 0
        for _ in 0..27 {
            let t0: u64 = BenchClock.nowNanoseconds()
            var k: u64 = 0
            while k < iters limit 67_108_864 {
                sink ^= BenchClock.blackHoleU64(BenchKernels.step(kernelId))
                k +%= 1
            }
            let elapsed: u64 = BenchClock.nowNanoseconds() -% t0
            let _keep: u64 = BenchClock.blackHoleU64(sink)
            if elapsed >= minRoundNs || iters >= BenchRunner.maxBatchIterations {
                return iters
            }
            iters *%= 2
        }
        iters
    }

    private static fun runKernelBatch(
        _ iters: u64,
        kernelId: u32,
        outAlloc: inout Span<u64>
    ) -> ResourceDelta {
        var sink: u64 = 0
        let a0: AllocSnapshot = AllocTracker.captureRuntime()
        let before: ResourceSnapshot = HardwareCounters.capture()
        var k: u64 = 0
        while k < iters limit 67_108_864 {
            sink ^= BenchClock.blackHoleU64(BenchKernels.step(kernelId))
            k +%= 1
        }
        let after: ResourceSnapshot = HardwareCounters.capture()
        let a1: AllocSnapshot = AllocTracker.captureRuntime()
        let _keep: u64 = BenchClock.blackHoleU64(sink)
        let ad: AllocDelta = AllocTracker.delta(from: a0, to: a1)
        outAlloc[0] = ad.allocCount
        outAlloc[1] = ad.freeCount
        outAlloc[2] = ad.bytesAllocated
        HardwareCounters.delta(from: before, to: after)
    }

    private static fun summarizeMetric(_ xs: Span<f64>, count: usize, _ cfg: BenchConfig, zeroE: usize) -> SummaryStats {
        BenchStats.summarize(
            xs, count: count, bootstrapResamples: cfg.bootstrapResamples, seed: cfg.seed, zeroEnergyCount: zeroE
        )
    }

    private static fun summarizeMed(_ xs: Span<f64>, count: usize, seed: u64) -> f64 {
        let s: SummaryStats = BenchStats.summarize(xs, count: count, bootstrapResamples: 32, seed: seed, zeroEnergyCount: 0)
        s.median
    }

    /// Benchmarks built-in `kernelId` under `config`, returning full time/instr/IPC/alloc/RSS/CPU/energy stats.
    pub static fun runKernel(_ config: BenchConfig, kernelId: u32) -> BenchResult {
        let _pin: i32 = BenchClock.pinCluster(config.cluster)
        let resNs: u64 = BenchClock.probeResolutionNanoseconds()
        let iters: u64 = BenchRunner.calibrateKernel(minRoundNs: config.minRoundNs, kernelId: kernelId)
        var tmpAlloc = Span<u64>(stack: 4)
        for _ in 0..config.warmupRounds {
            let _w: ResourceDelta = BenchRunner.runKernelBatch(iters, kernelId: kernelId, &tmpAlloc)
        }
        let r: usize = config.measureRounds > 0 ? config.measureRounds : 1
        var sTime = Span<f64>(capacity: r)
        var sInstr = Span<f64>(capacity: r)
        var sCyc = Span<f64>(capacity: r)
        var sCpu = Span<f64>(capacity: r)
        var sEnergy = Span<f64>(capacity: r)
        var sAlloc = Span<f64>(capacity: r)
        var sFree = Span<f64>(capacity: r)
        var sBytes = Span<f64>(capacity: r)
        var sIpc = Span<f64>(capacity: r)
        var sMw = Span<f64>(capacity: r)
        var zeroE: usize = 0
        var peakPf: u64 = 0
        var endPf: u64 = 0
        let invIters: f64 = 1.0 / (iters as f64)
        for i in 0..r {
            let d: ResourceDelta = BenchRunner.runKernelBatch(iters, kernelId: kernelId, &tmpAlloc)
            sTime[i] = (d.wallNs as f64) * invIters
            sInstr[i] = (d.instructions as f64) * invIters
            sCyc[i] = (d.cycles as f64) * invIters
            sCpu[i] = d.cpuUtilizationPct
            sEnergy[i] = (d.energyNj as f64) * invIters
            sAlloc[i] = (tmpAlloc[0] as f64) * invIters
            sFree[i] = (tmpAlloc[1] as f64) * invIters
            sBytes[i] = (tmpAlloc[2] as f64) * invIters
            sIpc[i] = d.ipc
            sMw[i] = d.averagePowerMilliwatts
            if d.isEnergyQuantizedZero {
                zeroE = zeroE +% 1
            }
            if d.peakFootprintBytes > peakPf {
                peakPf = d.peakFootprintBytes
            }
            endPf = d.endPhysFootprintBytes
        }
        let ts: SummaryStats = BenchRunner.summarizeMetric(sTime, count: r, config, zeroE: 0)
        let isStat: SummaryStats = BenchRunner.summarizeMetric(sInstr, count: r, config, zeroE: 0)
        let es: SummaryStats = BenchRunner.summarizeMetric(sEnergy, count: r, config, zeroE: zeroE)
        BenchResult(
            iterationsPerRound: iters, rounds: r, clockResolutionNs: resNs, zeroEnergyRounds: zeroE,
            timeMedianNs: ts.median, timeCi95LowNs: ts.ci95Low, timeCi95HighNs: ts.ci95High,
            timeP95Ns: ts.p95, timeP99Ns: ts.p99,
            instrMedian: isStat.median, instrCi95Low: isStat.ci95Low, instrCi95High: isStat.ci95High,
            cyclesMedian: BenchRunner.summarizeMed(sCyc, count: r, seed: config.seed),
            medianIpc: BenchRunner.summarizeMed(sIpc, count: r, seed: config.seed),
            cpuPctMedian: BenchRunner.summarizeMed(sCpu, count: r, seed: config.seed),
            energyNjMedian: es.median, energyCi95Low: es.ci95Low, energyCi95High: es.ci95High,
            medianPowerMw: BenchRunner.summarizeMed(sMw, count: r, seed: config.seed),
            allocsPerOp: BenchRunner.summarizeMed(sAlloc, count: r, seed: config.seed),
            freesPerOp: BenchRunner.summarizeMed(sFree, count: r, seed: config.seed),
            bytesPerOp: BenchRunner.summarizeMed(sBytes, count: r, seed: config.seed),
            peakFootprintBytes: peakPf, endFootprintBytes: endPf, outlierCount: ts.totalOutliers
        )
    }

    private static fun pickMetric(_ d: ResourceDelta, metricIndex: u32) -> f64 {
        if metricIndex == 1 {
            return d.instructions as f64
        }
        if metricIndex == 2 {
            return d.energyNj as f64
        }
        d.wallNs as f64
    }

    /// Runs interleaved parity-alternating A/B rounds comparing `baseKernel` vs `candKernel`
    /// (`metricIndex`: `0=wallNs`, `1=instructions`, `2=energyNj`).
    pub static fun compareKernelsMetric(
        _ config: BenchConfig,
        baseKernel: u32,
        candKernel: u32,
        itA: u64,
        itB: u64,
        metricIndex: u32
    ) -> PairedComparison {
        let _pin: i32 = BenchClock.pinCluster(config.cluster)
        let r: usize = config.measureRounds > 0 ? config.measureRounds : 1
        var vA = Span<f64>(capacity: r)
        var vB = Span<f64>(capacity: r)
        var tmpAlloc = Span<u64>(stack: 4)
        let invA: f64 = 1.0 / (itA as f64)
        let invB: f64 = 1.0 / (itB as f64)
        for k in 0..r {
            if (k & 1) == 0 {
                let dA: ResourceDelta = BenchRunner.runKernelBatch(itA, kernelId: baseKernel, &tmpAlloc)
                let dB: ResourceDelta = BenchRunner.runKernelBatch(itB, kernelId: candKernel, &tmpAlloc)
                vA[k] = BenchRunner.pickMetric(dA, metricIndex: metricIndex) * invA
                vB[k] = BenchRunner.pickMetric(dB, metricIndex: metricIndex) * invB
            } else {
                let dB: ResourceDelta = BenchRunner.runKernelBatch(itB, kernelId: candKernel, &tmpAlloc)
                let dA: ResourceDelta = BenchRunner.runKernelBatch(itA, kernelId: baseKernel, &tmpAlloc)
                vA[k] = BenchRunner.pickMetric(dA, metricIndex: metricIndex) * invA
                vB[k] = BenchRunner.pickMetric(dB, metricIndex: metricIndex) * invB
            }
        }
        BenchCompare.comparePaired(
            baseline: vA, candidate: vB, count: r, bootstrapResamples: config.bootstrapResamples, seed: config.seed
        )
    }
}

suite "BenchRunner Self-Hosted Auto-Batching & Live Alloc Telemetry" {
    test "measures zero-alloc compute kernel and live heap-allocating kernel with exact telemetry" {
        let cfg: BenchConfig = .fast()
        let r0: BenchResult = BenchRunner.runKernel(cfg, kernelId: 1)
        expect(r0.iterationsPerRound >= 1 && r0.rounds == 9)
        expect(r0.timeMedianNs > 0.0 && r0.timeCi95LowNs <= r0.timeMedianNs && r0.timeMedianNs <= r0.timeCi95HighNs)
        expect(r0.allocsPerOp == 0.0 && r0.bytesPerOp == 0.0)
        expect(r0.peakFootprintBytes > 0)
        if Target.os != .linux && r0.instrMedian > 0.0 {
            expect(r0.instrMedian >= 128.0 && r0.medianIpc > 0.1)
        }

        let rAlloc: BenchResult = BenchRunner.runKernel(cfg, kernelId: 2)
        expect(rAlloc.allocsPerOp >= 0.99 && rAlloc.freesPerOp >= 0.99)
        expect(rAlloc.bytesPerOp >= 256.0)
    }
}
