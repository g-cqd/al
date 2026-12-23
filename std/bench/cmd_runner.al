/// Scientific subprocess benchmarker (`hyperfine`-inspired) using POSIX `posix_spawn` + `wait4(2)`.
/// Captures child wall-clock time, user/sys CPU time, peak RSS, page faults, and context switches with
/// warmup rounds, interleaved A/B execution, and paired bootstrap 95%/99% confidence intervals (`± MoE`).
///
/// ```al
/// let sample: CmdRunSample = CmdBenchRunner.runOnce("true")
/// sample.succeeded && sample.wallNs > 0
/// ```
proven mod al.std.bench.cmd_runner

use al.std.bench.baseline
use al.std.bench.clock
use al.std.bench.stats
use al.std.bench.stats_compare
use al.std.text.string_builder
use al.std.text.substring

native fun posix_spawn(
    _ pidOut: Str,
    _ path: Str,
    _ fileActs: Str,
    _ attrp: Str,
    _ argv: Str,
    _ envp: Str
) -> i32
native fun wait4(_ pid: i32, _ statusOut: Str, _ options: i32, _ rusageOut: Str) -> i32
native fun unlink(_ path: Str) -> i32

/// Resource sample captured from a single subprocess invocation via `wait4(2)`.
pub struct CmdRunSample: Sendable {
    /// Child process exit status (`0` on normal success, non-zero on failure or signal).
    pub let exitCode: i32
    /// Wall-clock duration from spawn to reap in nanoseconds.
    pub let wallNs: u64
    /// Child user-space CPU time in nanoseconds.
    pub let userNs: u64
    /// Child kernel/system CPU time in nanoseconds.
    pub let systemNs: u64
    /// Child peak resident set size (`ru_maxrss`) normalized to bytes.
    pub let maxRssBytes: u64
    /// Child minor (soft) page faults (`ru_minflt`).
    pub let minorFaults: u64
    /// Child major (hard) page faults (`ru_majflt`).
    pub let majorFaults: u64
    /// Child voluntary + involuntary context switches (`ru_nvcsw + ru_nivcsw`).
    pub let contextSwitches: u64

    /// Combined child user + system CPU time in nanoseconds.
    pub var cpuTotalNs: u64 { self.userNs +% self.systemNs }

    /// Effective child CPU utilization percentage (`100 * cpuTotalNs / wallNs`).
    pub var cpuUtilizationPct: f64 {
        self.wallNs > 0 ? (100.0 * (self.cpuTotalNs as f64) / (self.wallNs as f64)) : 0.0
    }

    /// `true` iff the child exited cleanly with status `0`.
    pub var succeeded: bool { self.exitCode == 0 }
}

/// Compact flat statistical summary across `N` subprocess invocations (`13` scalar fields).
pub struct CmdBenchResult: Sendable {
    /// Number of measured rounds completed.
    pub let rounds: usize
    /// Number of rounds that exited with a non-zero exit code.
    pub let failedRounds: usize
    /// Median wall-clock duration in milliseconds.
    pub let wallMedianMs: f64
    /// Lower bound of 95% bootstrap CI for wall-clock duration (`ms`).
    pub let wallCi95LowMs: f64
    /// Upper bound of 95% bootstrap CI for wall-clock duration (`ms`).
    pub let wallCi95HighMs: f64
    /// 95th percentile wall-clock duration (`ms`).
    pub let wallP95Ms: f64
    /// 99th percentile wall-clock duration (`ms`).
    pub let wallP99Ms: f64
    /// Median child total CPU time (user + system) in milliseconds.
    pub let cpuMedianMs: f64
    /// Median child CPU utilization percentage.
    pub let cpuPctMedian: f64
    /// Median child peak RSS in kibibytes (`KiB`).
    pub let maxRssKiBMedian: f64
    /// Median child context switches per invocation.
    pub let contextSwitchesMedian: f64
    /// Median child minor page faults per invocation.
    pub let minorFaultsMedian: f64
    /// Total Tukey wall-clock outliers.
    pub let outlierCount: usize
    /// Median external-binary heap allocations captured via `libalbench_interpose` (`-1.0` when disabled).
    pub let extAllocsMedian: f64
    /// Median external-binary heap bytes allocated via `libalbench_interpose` (`-1.0` when disabled).
    pub let extBytesMedian: f64

    /// Symmetric 95% half-width margin of error on wall-clock time (`ms`).
    pub var wallMoE95Ms: f64 { (self.wallCi95HighMs - self.wallCi95LowMs) * 0.5 }

    /// `true` iff every measured round exited cleanly with status `0`.
    pub var allSucceeded: bool { self.failedRounds == 0 && self.rounds > 0 }

    /// `true` iff external allocator interposition telemetry was captured.
    pub var hasAllocTelemetry: bool { self.extAllocsMedian >= 0.0 }
}

/// Configuration for subprocess benchmarking.
pub struct CmdBenchConfig: Sendable {
    /// Unmeasured warmup runs executed before timing (primes OS page/dentry caches).
    pub let warmupRuns: usize
    /// Measured runs (`>= 1`, default `15`).
    pub let measureRuns: usize
    /// Bootstrap resamples for 95%/99% CIs (`default 1000`).
    pub let bootstrapResamples: usize
    /// Deterministic PRNG seed for reproducible CIs.
    pub let seed: u64

    /// Standard subprocess defaults (`2` warmups, `15` rounds, `B = 1000`).
    pub static fun standard() -> CmdBenchConfig {
        CmdBenchConfig(warmupRuns: 2, measureRuns: 15, bootstrapResamples: 1000, seed: 0xC3DB34C40001)
    }

    /// Fast smoke-test configuration (`1` warmup, `5` rounds, `B = 200`).
    pub static fun fast() -> CmdBenchConfig {
        CmdBenchConfig(warmupRuns: 1, measureRuns: 5, bootstrapResamples: 200, seed: 0xC3DB34C40002)
    }
}

/// Spawns and scientifically benchmarks external shell commands via `/bin/sh -c`.
pub struct CmdBenchRunner: Sendable {
    /// Executes one shell command string via `/bin/sh -c` with custom `envp` and returns its `wait4(2)` [[CmdRunSample]].
    pub static fun runOnceWithEnv(_ command: Str, _ envp: Span<u64>) -> CmdRunSample {
        var argv = Span<u64>(stack: 4)
        var pidBuf = Span<u32>(stack: 2)
        var statusBuf = Span<u32>(stack: 2)
        var ru = Span<u64>(stack: 18)
        let shPath: Str = "/bin/sh"
        let dashC: Str = "-c"
        let nullPtr: Str = 0
        argv[0] = shPath as u64
        argv[1] = dashC as u64
        argv[2] = command as u64
        argv[3] = 0

        let t0: u64 = BenchClock.nowNanoseconds()
        let spawnRc: i32 = posix_spawn(pidBuf.ptr, "/bin/sh", nullPtr, nullPtr, argv.ptr, envp.ptr)
        if spawnRc != 0 {
            return CmdRunSample(
                exitCode: -1, wallNs: 0, userNs: 0, systemNs: 0,
                maxRssBytes: 0, minorFaults: 0, majorFaults: 0, contextSwitches: 0
            )
        }
        let reaped: i32 = wait4(pidBuf[0] as i32, statusBuf.ptr, 0, ru.ptr)
        let t1: u64 = BenchClock.nowNanoseconds()
        if reaped < 0 {
            return CmdRunSample(
                exitCode: -2, wallNs: t1 >= t0 ? (t1 -% t0) : 0, userNs: 0, systemNs: 0,
                maxRssBytes: 0, minorFaults: 0, majorFaults: 0, contextSwitches: 0
            )
        }
        let rawStatus: u32 = statusBuf[0]
        let sig: u32 = rawStatus & 0x7F
        let code: i32 = sig == 0 ? ((rawStatus >> 8) & 0xFF) as i32 : (128 +% sig) as i32
        let userNs: u64 = (ru[0] *% 1_000_000_000) +% (ru[1] *% 1_000)
        let sysNs: u64 = (ru[2] *% 1_000_000_000) +% (ru[3] *% 1_000)
        let rssRaw: u64 = ru[4]
        let rssBytes: u64 = Target.os == .linux ? (rssRaw *% 1024) : rssRaw
        CmdRunSample(
            exitCode: code, wallNs: t1 >= t0 ? (t1 -% t0) : 0, userNs: userNs, systemNs: sysNs,
            maxRssBytes: rssBytes, minorFaults: ru[8], majorFaults: ru[9], contextSwitches: ru[16] +% ru[17]
        )
    }

    /// Executes one shell command string via `/bin/sh -c` and returns its `wait4(2)` [[CmdRunSample]].
    pub static fun runOnce(_ command: Str) -> CmdRunSample {
        var emptyEnv = Span<u64>(stack: 2)
        emptyEnv[0] = 0
        CmdBenchRunner.runOnceWithEnv(command, emptyEnv)
    }

    /// Runs `command` once with `DYLD_INSERT_LIBRARIES=<dylibPath>` (`LD_PRELOAD` on Linux) and captures
    /// external-binary `[allocs, bytes]` into `outAlloc[0..2)` (`-1.0` if interposer output unavailable).
    pub static fun probeAllocInterpose(
        _ command: Str,
        interposeLib: Str,
        outAlloc: inout Span<f64>
    ) -> bool
    spec { effects io.fs, io.stdio, io.process } {
        outAlloc[0] = -1.0
        outAlloc[1] = -1.0
        let tmpPath: Str = "/tmp/al_bench_ext_alloc.json"
        let _rm0: i32 = unlink(tmpPath)
        var sb = StringBuilder(capacity: 512)
        if Target.os == .linux {
            sb.append("AL_BENCH_ALLOC_OUT=")
            sb.appendSubstring(Substring.fromCString(tmpPath))
            sb.append(" LD_PRELOAD=")
        } else {
            sb.append("AL_BENCH_ALLOC_OUT=")
            sb.appendSubstring(Substring.fromCString(tmpPath))
            sb.append(" DYLD_INSERT_LIBRARIES=")
        }
        sb.appendSubstring(Substring.fromCString(interposeLib))
        sb.append(" ")
        sb.appendSubstring(Substring.fromCString(command))
        let wrappedCmd: Str = sb.asSubstring().address
        let sample: CmdRunSample = CmdBenchRunner.runOnce(wrappedCmd)
        var jBuf = Span<u8>(stack: 256)
        let n: usize = BenchBaseline.readFile(tmpPath, &jBuf)
        let _rm1: i32 = unlink(tmpPath)
        if n == 0 || !sample.succeeded {
            return false
        }
        let a: f64 = BenchBaseline.extractJsonNumber(jBuf, len: n, key: "allocs", fallback: -1.0)
        let b: f64 = BenchBaseline.extractJsonNumber(jBuf, len: n, key: "bytes", fallback: -1.0)
        outAlloc[0] = a
        outAlloc[1] = b
        a >= 0.0
    }

    private static fun medOf(_ xs: Span<f64>, count: usize, seed: u64) -> f64 {
        let s: SummaryStats = BenchStats.summarize(xs, count: count, bootstrapResamples: 32, seed: seed, zeroEnergyCount: 0)
        s.median
    }

    /// Runs `config.warmupRuns` warmups followed by `config.measureRuns` timed invocations of `command`.
    pub static fun run(_ config: CmdBenchConfig, _ command: Str) -> CmdBenchResult {
        for _ in 0..config.warmupRuns {
            let _w: CmdRunSample = CmdBenchRunner.runOnce(command)
        }
        let r: usize = config.measureRuns > 0 ? config.measureRuns : 1
        var sWall = Span<f64>(capacity: r)
        var sCpu = Span<f64>(capacity: r)
        var sCpuPct = Span<f64>(capacity: r)
        var sRss = Span<f64>(capacity: r)
        var sCsw = Span<f64>(capacity: r)
        var sFlt = Span<f64>(capacity: r)
        var failed: usize = 0
        for i in 0..r {
            let s: CmdRunSample = CmdBenchRunner.runOnce(command)
            if !s.succeeded {
                failed = failed +% 1
            }
            sWall[i] = (s.wallNs as f64) / 1_000_000.0
            sCpu[i] = (s.cpuTotalNs as f64) / 1_000_000.0
            sCpuPct[i] = s.cpuUtilizationPct
            sRss[i] = (s.maxRssBytes as f64) / 1024.0
            sCsw[i] = s.contextSwitches as f64
            sFlt[i] = s.minorFaults as f64
        }
        let ws: SummaryStats = BenchStats.summarize(
            sWall, count: r, bootstrapResamples: config.bootstrapResamples, seed: config.seed, zeroEnergyCount: 0
        )
        CmdBenchResult(
            rounds: r, failedRounds: failed,
            wallMedianMs: ws.median, wallCi95LowMs: ws.ci95Low, wallCi95HighMs: ws.ci95High,
            wallP95Ms: ws.p95, wallP99Ms: ws.p99,
            cpuMedianMs: CmdBenchRunner.medOf(sCpu, count: r, seed: config.seed),
            cpuPctMedian: CmdBenchRunner.medOf(sCpuPct, count: r, seed: config.seed),
            maxRssKiBMedian: CmdBenchRunner.medOf(sRss, count: r, seed: config.seed),
            contextSwitchesMedian: CmdBenchRunner.medOf(sCsw, count: r, seed: config.seed),
            minorFaultsMedian: CmdBenchRunner.medOf(sFlt, count: r, seed: config.seed),
            outlierCount: ws.totalOutliers,
            extAllocsMedian: -1.0,
            extBytesMedian: -1.0
        )
    }

    /// Runs `command` with optional external allocator interposition (`interposeLib` path); timing runs uninstrumented
    /// so interposer overhead never biases latency, then captures external allocs/bytes in a dedicated probe pass.
    pub static fun runWithInterpose(_ config: CmdBenchConfig, _ command: Str, interposeLib: Str) -> CmdBenchResult
    spec { effects io.fs, io.stdio, io.process } {
        let base: CmdBenchResult = CmdBenchRunner.run(config, command)
        var ext: Span<f64> = [-1.0, -1.0]
        let _ok: bool = CmdBenchRunner.probeAllocInterpose(command, interposeLib: interposeLib, &ext)
        CmdBenchResult(
            rounds: base.rounds, failedRounds: base.failedRounds,
            wallMedianMs: base.wallMedianMs, wallCi95LowMs: base.wallCi95LowMs, wallCi95HighMs: base.wallCi95HighMs,
            wallP95Ms: base.wallP95Ms, wallP99Ms: base.wallP99Ms,
            cpuMedianMs: base.cpuMedianMs, cpuPctMedian: base.cpuPctMedian,
            maxRssKiBMedian: base.maxRssKiBMedian, contextSwitchesMedian: base.contextSwitchesMedian,
            minorFaultsMedian: base.minorFaultsMedian, outlierCount: base.outlierCount,
            extAllocsMedian: ext[0], extBytesMedian: ext[1]
        )
    }

    /// Interleaved parity-alternating A/B comparison of `baselineCmd` vs `candidateCmd` (`useCpu = false` for wall time).
    pub static fun comparePaired(
        _ config: CmdBenchConfig,
        baselineCmd: Str,
        candidateCmd: Str,
        useCpu: bool
    ) -> PairedComparison {
        let r: usize = config.measureRuns > 0 ? config.measureRuns : 1
        var vA = Span<f64>(capacity: r)
        var vB = Span<f64>(capacity: r)
        for i in 0..r {
            if (i & 1) == 0 {
                let sA: CmdRunSample = CmdBenchRunner.runOnce(baselineCmd)
                let sB: CmdRunSample = CmdBenchRunner.runOnce(candidateCmd)
                vA[i] = ((useCpu ? sA.cpuTotalNs : sA.wallNs) as f64) / 1_000_000.0
                vB[i] = ((useCpu ? sB.cpuTotalNs : sB.wallNs) as f64) / 1_000_000.0
            } else {
                let sB: CmdRunSample = CmdBenchRunner.runOnce(candidateCmd)
                let sA: CmdRunSample = CmdBenchRunner.runOnce(baselineCmd)
                vA[i] = ((useCpu ? sA.cpuTotalNs : sA.wallNs) as f64) / 1_000_000.0
                vB[i] = ((useCpu ? sB.cpuTotalNs : sB.wallNs) as f64) / 1_000_000.0
            }
        }
        BenchCompare.comparePaired(
            baseline: vA, candidate: vB, count: r, bootstrapResamples: config.bootstrapResamples, seed: config.seed
        )
    }
}

suite "CmdBenchRunner Subprocess Telemetry" {
    test "runOnce and run capture real child wall time, RSS, and exit codes" {
        let sample: CmdRunSample = CmdBenchRunner.runOnce("true")
        expect(sample.succeeded)
        expect(sample.wallNs > 0)
        expect(sample.maxRssBytes > 0)

        let failSample: CmdRunSample = CmdBenchRunner.runOnce("exit 7")
        expect(!failSample.succeeded)
        expect(failSample.exitCode == 7)

        let res: CmdBenchResult = CmdBenchRunner.run(.fast(), "true")
        expect(res.allSucceeded)
        expect(res.rounds == 5)
        expect(res.wallMedianMs > 0.0)
        expect(res.maxRssKiBMedian > 0.0)
    }
}
