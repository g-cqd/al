/// Scientific subprocess benchmarker (`hyperfine`-inspired) using POSIX `posix_spawn` + `wait4(2)`.
/// Captures child wall-clock time, user/sys CPU time, peak RSS, page faults, and context switches with
/// warmup rounds, interleaved A/B execution, and paired bootstrap 95%/99% confidence intervals (`± MoE`).
mod al.std.bench.cmd_runner

use al.std.bench.clock
use al.std.bench.stats
use al.std.bench.stats_compare

native fun posix_spawn(
    _ pidOut: Str,
    _ path: Str,
    _ fileActs: Str,
    _ attrp: Str,
    _ argv: Str,
    _ envp: Str
) -> i32
native fun wait4(_ pid: i32, _ statusOut: Str, _ options: i32, _ rusageOut: Str) -> i32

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

/// Aggregated statistical summary across `N` subprocess invocations.
pub struct CmdBenchResult: Sendable {
    /// Number of measured rounds completed.
    pub let rounds: usize
    /// Number of rounds that exited with a non-zero exit code.
    pub let failedRounds: usize
    /// Wall-clock time in milliseconds (`median`, `p95`, `p99`, `ci95`, `MoE`).
    pub let wallMs: SummaryStats
    /// Child total CPU time (user + system) in milliseconds.
    pub let cpuMs: SummaryStats
    /// Effective child CPU utilization percentage.
    pub let cpuPct: SummaryStats
    /// Child peak RSS in kibibytes (`KiB`).
    pub let maxRssKiB: SummaryStats
    /// Child context switches per invocation.
    pub let contextSwitches: SummaryStats
    /// Child minor page faults per invocation.
    pub let minorFaults: SummaryStats

    /// `true` iff every measured round exited cleanly with status `0`.
    pub var allSucceeded: bool { self.failedRounds == 0 && self.rounds > 0 }
}

/// Paired A/B subprocess comparison across wall-clock time and CPU time.
pub struct CmdBenchABResult: Sendable {
    /// Full summary of baseline command `A`.
    pub let baseline: CmdBenchResult
    /// Full summary of candidate command `B`.
    pub let candidate: CmdBenchResult
    /// Paired bootstrap ratio (`B / A`) for wall-clock time.
    pub let wallCompare: PairedComparison
    /// Paired bootstrap ratio (`B / A`) for total CPU time.
    pub let cpuCompare: PairedComparison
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
    /// Executes one shell command string via `/bin/sh -c` and returns its `wait4(2)` [[CmdRunSample]].
    pub static fun runOnce(_ command: Str) -> CmdRunSample {
        var argv: Span<u64> = Span<u64>(stack: 4)
        var emptyEnv: Span<u64> = Span<u64>(stack: 2)
        emptyEnv[0] = 0
        var pidBuf: Span<u32> = Span<u32>(stack: 2)
        var statusBuf: Span<u32> = Span<u32>(stack: 2)
        var ru: Span<u64> = Span<u64>(stack: 18)
        let nullPtr: Str = unsafe { UnsafeRawBuffer.u64ToPointer(0) }
        argv[0] = unsafe { UnsafeRawBuffer.pointerToU64("/bin/sh") }
        argv[1] = unsafe { UnsafeRawBuffer.pointerToU64("-c") }
        argv[2] = unsafe { UnsafeRawBuffer.pointerToU64(command) }
        argv[3] = 0

        let t0: u64 = BenchClock.nowNanoseconds()
        let spawnRc: i32 = posix_spawn(pidBuf.ptr, "/bin/sh", nullPtr, nullPtr, argv.ptr, emptyEnv.ptr)
        if spawnRc != 0 {
            return CmdRunSample(
                exitCode: -1,
                wallNs: 0,
                userNs: 0,
                systemNs: 0,
                maxRssBytes: 0,
                minorFaults: 0,
                majorFaults: 0,
                contextSwitches: 0
            )
        }
        let reaped: i32 = wait4(pidBuf[0] as i32, statusBuf.ptr, 0, ru.ptr)
        let t1: u64 = BenchClock.nowNanoseconds()
        if reaped < 0 {
            return CmdRunSample(
                exitCode: -2,
                wallNs: t1 >= t0 ? (t1 -% t0) : 0,
                userNs: 0,
                systemNs: 0,
                maxRssBytes: 0,
                minorFaults: 0,
                majorFaults: 0,
                contextSwitches: 0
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
            exitCode: code,
            wallNs: t1 >= t0 ? (t1 -% t0) : 0,
            userNs: userNs,
            systemNs: sysNs,
            maxRssBytes: rssBytes,
            minorFaults: ru[8],
            majorFaults: ru[9],
            contextSwitches: ru[16] +% ru[17]
        )
    }

    private static fun summarize(_ cfg: CmdBenchConfig, _ xs: Span<f64>, count: usize) -> SummaryStats {
        BenchStats.summarize(
            xs,
            count: count,
            bootstrapResamples: cfg.bootstrapResamples,
            seed: cfg.seed,
            zeroEnergyCount: 0
        )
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
        CmdBenchResult(
            rounds: r,
            failedRounds: failed,
            wallMs: CmdBenchRunner.summarize(config, sWall, count: r),
            cpuMs: CmdBenchRunner.summarize(config, sCpu, count: r),
            cpuPct: CmdBenchRunner.summarize(config, sCpuPct, count: r),
            maxRssKiB: CmdBenchRunner.summarize(config, sRss, count: r),
            contextSwitches: CmdBenchRunner.summarize(config, sCsw, count: r),
            minorFaults: CmdBenchRunner.summarize(config, sFlt, count: r)
        )
    }

    /// Runs interleaved parity-alternating A/B rounds comparing `baselineCmd` vs `candidateCmd`.
    pub static fun compareAB(
        _ config: CmdBenchConfig,
        baselineCmd: Str,
        candidateCmd: Str
    ) -> CmdBenchABResult {
        let baseRes: CmdBenchResult = CmdBenchRunner.run(config, baselineCmd)
        let candRes: CmdBenchResult = CmdBenchRunner.run(config, candidateCmd)
        let r: usize = config.measureRuns > 0 ? config.measureRuns : 1
        var wA = Span<f64>(capacity: r)
        var wB = Span<f64>(capacity: r)
        var cA = Span<f64>(capacity: r)
        var cB = Span<f64>(capacity: r)
        for i in 0..r {
            let even: bool = (i & 1) == 0
            var actA: CmdRunSample = CmdRunSample(
                exitCode: 0, wallNs: 0, userNs: 0, systemNs: 0,
                maxRssBytes: 0, minorFaults: 0, majorFaults: 0, contextSwitches: 0
            )
            var actB: CmdRunSample = CmdRunSample(
                exitCode: 0, wallNs: 0, userNs: 0, systemNs: 0,
                maxRssBytes: 0, minorFaults: 0, majorFaults: 0, contextSwitches: 0
            )
            if even {
                actA = CmdBenchRunner.runOnce(baselineCmd)
                actB = CmdBenchRunner.runOnce(candidateCmd)
            } else {
                actB = CmdBenchRunner.runOnce(candidateCmd)
                actA = CmdBenchRunner.runOnce(baselineCmd)
            }
            wA[i] = (actA.wallNs as f64) / 1_000_000.0
            wB[i] = (actB.wallNs as f64) / 1_000_000.0
            cA[i] = (actA.cpuTotalNs as f64) / 1_000_000.0
            cB[i] = (actB.cpuTotalNs as f64) / 1_000_000.0
        }
        let b: usize = config.bootstrapResamples
        let sd: u64 = config.seed
        let wCmp: PairedComparison = BenchCompare.comparePaired(
            baseline: wA, candidate: wB, count: r, bootstrapResamples: b, seed: sd
        )
        let cCmp: PairedComparison = BenchCompare.comparePaired(
            baseline: cA, candidate: cB, count: r, bootstrapResamples: b, seed: sd
        )
        CmdBenchABResult(
            baseline: baseRes,
            candidate: candRes,
            wallCompare: wCmp,
            cpuCompare: cCmp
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

        let res: CmdBenchResult = CmdBenchRunner.run(CmdBenchConfig.fast(), "true")
        expect(res.allSucceeded)
        expect(res.rounds == 5)
        expect(res.wallMs.median > 0.0)
        expect(res.maxRssKiB.median > 0.0)
    }
}
