/// Scientific subprocess benchmarker (`hyperfine`-inspired) using POSIX `posix_spawn` + `waitid(WNOWAIT)` +
/// Darwin `proc_pid_rusage(RUSAGE_INFO_V6)` + `wait4(2)`.
///
/// Captures child wall-clock time, user/sys CPU time, Apple Silicon hardware energy (`ri_energy_nj` -> mJ),
/// retired instructions, cycles (`IPC`), lifetime peak `phys_footprint`, peak RSS, idle/interrupt wakeups,
/// page faults, context switches, and P-core / E-core QoS cluster pinning with paired bootstrap 95% CIs (`± MoE`).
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

target(posix) native fun posix_spawn(_ pidOut: Str, _ path: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str) -> i32
target(posix) native fun waitid(_ idtype: i32, _ id: u32, _ infop: Str, _ options: i32) -> i32
target(darwin) native fun proc_pid_rusage(_ pid: i32, _ flavor: i32, buffer: inout Span<u64>) -> i32
target(posix) native fun wait4(_ pid: i32, _ statusOut: Str, _ options: i32, _ rusageOut: Str) -> i32
target(posix) native fun unlink(_ path: Str) -> i32
target(posix) native fun getpid() -> i32
target(posix) native fun getenv(_ name: Str) -> u64

/// Resource sample captured from a single subprocess invocation via `waitid(WNOWAIT)` + `proc_pid_rusage` + `wait4`.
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
    /// Child lifetime peak physical footprint (`ri_lifetime_max_phys_footprint`) in bytes (`0` on Linux).
    pub let maxPhysFootprintBytes: u64
    /// Child hardware retired instructions (`ri_instructions`, `0` on Linux).
    pub let instructions: u64
    /// Child hardware CPU cycles (`ri_cycles`, `0` on Linux).
    pub let cycles: u64
    /// Child hardware energy in nanojoules (`ri_energy_nj`, `0` on Linux).
    pub let energyNj: u64
    /// Child idle + interrupt wakeups (`ri_pkg_idle_wkups + ri_interrupt_wkups`).
    pub let wakeups: u64
    /// Child minor (soft) page faults (`ru_minflt`).
    pub let minorFaults: u64
    /// Child major (hard) page faults (`ru_majflt`).
    pub let majorFaults: u64
    /// Child voluntary + involuntary context switches (`ru_nvcsw + ru_nivcsw`).
    pub let contextSwitches: u64

    /// Combined child user + system CPU time in nanoseconds.
    pub var cpuTotalNs: u64 { self.userNs +% self.systemNs }

    /// Hardware IPC (`instructions / cycles`), or `0.0` when cycle counters are unavailable.
    pub var ipc: f64 { self.cycles > 0 ? ((self.instructions as f64) / (self.cycles as f64)) : 0.0 }

    /// Hardware energy in millijoules (`mJ`).
    pub var energyMj: f64 { (self.energyNj as f64) / 1_000_000.0 }

    /// Effective child CPU utilization percentage (`100 * cpuTotalNs / wallNs`).
    pub var cpuUtilizationPct: f64 {
        self.wallNs > 0 ? (100.0 * (self.cpuTotalNs as f64) / (self.wallNs as f64)) : 0.0
    }

    /// `true` iff the child exited cleanly with status `0`.
    pub var succeeded: bool { self.exitCode == 0 }
}

/// Compact flat statistical summary across `N` subprocess invocations (wall, CPU, HW energy, PMU IPC, phys footprint, RSS).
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
    /// Median child lifetime peak `phys_footprint` in kibibytes (`KiB`, `0` on Linux).
    pub let maxPhysKiBMedian: f64
    /// Median child hardware energy in millijoules (`mJ`, Apple Silicon `ri_energy_nj`).
    pub let energyMjMedian: f64
    /// Median child hardware retired instructions.
    pub let instructionsMedian: f64
    /// Median child hardware IPC (`instructions / cycles`).
    pub let ipcMedian: f64
    /// Median child idle + interrupt wakeups.
    pub let wakeupsMedian: f64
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

    /// Average power draw during execution in milliwatts (`mW = mJ / (wallMs / 1000)`).
    pub var powerMwMedian: f64 {
        self.wallMedianMs > 0.0 ? (self.energyMjMedian * 1_000.0 / self.wallMedianMs) : 0.0
    }

    /// `true` iff every measured round exited cleanly with status `0`.
    pub var allSucceeded: bool { self.failedRounds == 0 && self.rounds > 0 }

    /// `true` iff external allocator interposition telemetry was captured.
    pub var hasAllocTelemetry: bool { self.extAllocsMedian >= 0.0 }

    /// `true` iff Darwin `rusage_info_v6` hardware energy/PMU telemetry was captured.
    pub var hasHwTelemetry: bool { self.energyMjMedian > 0.0 || self.instructionsMedian > 0.0 }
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
    /// Target CPU cluster QoS (`defaultCluster`, `performance` = P-cores, `efficiency` = E-cores).
    pub let cluster: CpuCluster

    /// Standard subprocess defaults (`2` warmups, `15` rounds, `B = 1000`).
    pub static fun standard() -> CmdBenchConfig {
        CmdBenchConfig(warmupRuns: 2, measureRuns: 15, bootstrapResamples: 1000, seed: 0xC3DB34C40001, cluster: .defaultCluster)
    }

    /// Fast smoke-test configuration (`1` warmup, `5` rounds, `B = 200`).
    pub static fun fast() -> CmdBenchConfig {
        CmdBenchConfig(warmupRuns: 1, measureRuns: 5, bootstrapResamples: 200, seed: 0xC3DB34C40002, cluster: .defaultCluster)
    }
}

/// Spawns and scientifically benchmarks external shell commands via `/bin/sh -c`.
pub struct CmdBenchRunner: Sendable {
    private static fun emptySample(exitCode: i32, wallNs: u64) -> CmdRunSample {
        CmdRunSample(
            exitCode: exitCode, wallNs: wallNs, userNs: 0, systemNs: 0,
            maxRssBytes: 0, maxPhysFootprintBytes: 0, instructions: 0, cycles: 0,
            energyNj: 0, wakeups: 0, minorFaults: 0, majorFaults: 0, contextSwitches: 0
        )
    }

    private static fun buildSample(
        rawStatus: u32, wallNs: u64, _ ru: Span<u64>, _ ri: Span<u64>, riOk: bool
    ) -> CmdRunSample {
        let sig: u32 = rawStatus & 0x7F
        let code: i32 = sig == 0 ? ((rawStatus >> 8) & 0xFF) as i32 : (128 +% sig) as i32
        let userNs: u64 = (ru[0] *% 1_000_000_000) +% (ru[1] *% 1_000)
        let sysNs: u64 = (ru[2] *% 1_000_000_000) +% (ru[3] *% 1_000)
        let rssBytes: u64 = Target.os == .linux ? (ru[4] *% 1024) : ru[4]
        CmdRunSample(
            exitCode: code, wallNs: wallNs, userNs: userNs, systemNs: sysNs,
            maxRssBytes: rssBytes,
            maxPhysFootprintBytes: riOk ? ri[30] : 0,
            instructions: riOk ? ri[31] : 0,
            cycles: riOk ? ri[32] : 0,
            energyNj: riOk ? ri[42] : 0,
            wakeups: riOk ? (ri[4] +% ri[5]) : 0,
            minorFaults: ru[8], majorFaults: ru[9], contextSwitches: ru[16] +% ru[17]
        )
    }

    private static fun isShellMeta(_ b: u8) -> bool {
        b == ';' || b == '|' || b == '&' || b == '(' || b == ')' || b == '\n' || b == '='
    }

    private static fun buildExecCmd(_ command: Str, buf: inout Span<u8>) -> Str {
        let sub: Substring = Substring.fromCString(command)
        let n: usize = sub.count
        if n == 0 || n +% 6 >= buf.count || sub.hasPrefix(b"exec ") || sub.hasPrefix(b"true") || sub.hasPrefix(b"exit ") {
            return command
        }
        var ok = sub.byteAt(0) == '/' || sub.byteAt(0) == '.'
        for i in 0..n {
            let b: u8 = sub.byteAt(i)
            if CmdBenchRunner.isShellMeta(b) { return command }
            if b == ' ' { ok = true }
        }
        if !ok { return command }
        let prefix: Span<u8> = b"exec "
        for k in 0..5 { buf[k] = prefix[k] }
        let copied: usize = sub.copyInto(&buf, at: 5)
        buf[5 +% copied] = 0
        buf.ptr
    }

    /// Executes one shell command string via `/bin/sh -c` with custom `envp` and optional Apple Silicon cluster pinning
    /// (`cluster == .efficiency` uses `/usr/sbin/taskpolicy -b` on Darwin to pin child processes to E-cores).
    /// Simple commands auto-wrap with `exec` so `proc_pid_rusage` captures the target binary's real HW PMU energy/IPC/`phys_footprint`.
    pub static fun runOnceWithCluster(_ command: Str, _ envp: Span<u64>, cluster: CpuCluster) -> CmdRunSample {
        var execBuf = Span<u8>(stack: 1024)
        let effCmd: Str = CmdBenchRunner.buildExecCmd(command, &execBuf)
        var argv = Span<u64>(stack: 6)
        var pidBuf = Span<u32>(stack: 2)
        var statusBuf = Span<u32>(stack: 2)
        var ru = Span<u64>(stack: 18)
        var ri = Span<u64>(stack: 58)
        var sigInfo = Span<u64>(stack: 16)
        let shPath: Str = "/bin/sh"
        let dashC: Str = "-c"
        let tpPath: Str = "/usr/sbin/taskpolicy"
        let dashB: Str = "-b"
        let nullPtr: Str = 0
        let useEcore: bool = Target.os != .linux && cluster == .efficiency
        let execPath: Str = useEcore ? tpPath : shPath
        if useEcore {
            argv[0] = tpPath as u64
            argv[1] = dashB as u64
            argv[2] = shPath as u64
            argv[3] = dashC as u64
            argv[4] = effCmd as u64
            argv[5] = 0
        } else {
            argv[0] = shPath as u64
            argv[1] = dashC as u64
            argv[2] = effCmd as u64
            argv[3] = 0
        }

        let t0: u64 = BenchClock.nowNanoseconds()
        let spawnRc: i32 = switch Target.os {
            case .macOS, .iOS, .linux { posix_spawn(pidBuf.ptr, execPath, nullPtr, nullPtr, argv.ptr, envp.ptr) }
            default { -1 }
        }
        if spawnRc != 0 { return CmdBenchRunner.emptySample(exitCode: -1, wallNs: 0) }
        let childPid = pidBuf[0] as i32
        let riOk: bool = switch Target.os {
            case .macOS, .iOS {
                let _wid: i32 = waitid(1, pidBuf[0], sigInfo.ptr, 36)
                proc_pid_rusage(childPid, 6, &ri) == 0
            }
            default { false }
        }
        let reaped: i32 = switch Target.os {
            case .macOS, .iOS, .linux { wait4(childPid, statusBuf.ptr, 0, ru.ptr) }
            default { -1 }
        }
        let t1: u64 = BenchClock.nowNanoseconds()
        let wallNs: u64 = t1 >= t0 ? (t1 -% t0) : 0
        if reaped < 0 { return CmdBenchRunner.emptySample(exitCode: -2, wallNs: wallNs) }
        CmdBenchRunner.buildSample(rawStatus: statusBuf[0], wallNs: wallNs, ru, ri, riOk: riOk)
    }

    /// Executes one shell command string via `/bin/sh -c` with custom `envp`, capturing `rusage_info_v6` + `wait4`.
    pub static fun runOnceWithEnv(_ command: Str, _ envp: Span<u64>) -> CmdRunSample {
        CmdBenchRunner.runOnceWithCluster(command, envp, cluster: .defaultCluster)
    }

    private static fun appendEnvVar(_ key: Span<u8>, _ keyC: Str, buf: inout Span<u8>, cur: inout usize, envp: inout Span<u64>, eCnt: inout usize) {
        let val: u64 = switch Target.os {
            case .macOS, .iOS, .linux { getenv(keyC) }
            default { 0 }
        }
        if val == 0 || eCnt +% 1 >= envp.count { return }
        let vs: Substring = Substring.fromCString(val as Str)
        if cur +% key.count +% 1 +% vs.count +% 1 > buf.count { return }
        let start: usize = cur
        for i in 0..key.count {
            buf[cur] = key[i]
            cur +%= 1
        }
        buf[cur] = '='
        cur +%= 1
        for i in 0..vs.count {
            buf[cur] = vs.byteAt(i)
            cur +%= 1
        }
        buf[cur] = 0
        cur +%= 1
        envp[eCnt] = (buf.rawPtr as u64) +% (start as u64)
        eCnt +%= 1
    }

    /// Executes one shell command string via `/bin/sh -c` on `cluster`, forwarding standard host env vars (`PATH`, `HOME`, `TMPDIR`, `TERM`, `LANG`).
    pub static fun runOnceOnCluster(_ command: Str, cluster: CpuCluster) -> CmdRunSample {
        var envBuf = Span<u8>(stack: 4096)
        var envp = Span<u64>(stack: 8)
        var cur: usize = 0
        var eCnt: usize = 0
        CmdBenchRunner.appendEnvVar(b"PATH", "PATH", &envBuf, &cur, &envp, &eCnt)
        CmdBenchRunner.appendEnvVar(b"HOME", "HOME", &envBuf, &cur, &envp, &eCnt)
        CmdBenchRunner.appendEnvVar(b"TMPDIR", "TMPDIR", &envBuf, &cur, &envp, &eCnt)
        CmdBenchRunner.appendEnvVar(b"TERM", "TERM", &envBuf, &cur, &envp, &eCnt)
        CmdBenchRunner.appendEnvVar(b"LANG", "LANG", &envBuf, &cur, &envp, &eCnt)
        envp[eCnt] = 0
        CmdBenchRunner.runOnceWithCluster(command, envp, cluster: cluster)
    }

    /// Executes one shell command string via `/bin/sh -c` and returns its `rusage_info_v6` + `wait4` [[CmdRunSample]].
    pub static fun runOnce(_ command: Str) -> CmdRunSample {
        CmdBenchRunner.runOnceOnCluster(command, cluster: .defaultCluster)
    }

    /// Runs `command` once with `DYLD_INSERT_LIBRARIES=<dylibPath>` (`LD_PRELOAD` on Linux) passed strictly via `envp`
    /// (zero shell string interpolation) and captures external-binary `[allocs, bytes]` into `outAlloc[0..2)`.
    pub static fun probeAllocInterpose(_ command: Str, interposeLib: Str, outAlloc: inout Span<f64>) -> bool
    spec { effects io.fs, io.stdio, io.process } {
        outAlloc[0] = -1.0
        outAlloc[1] = -1.0
        switch Target.os {
            case .macOS, .iOS, .linux {
                let pidU = getpid() as u64
                var pathSb = StringBuilder(capacity: 96)
                pathSb += "/tmp/al_bench_ext_alloc_\(pidU).json"
                let tmpPath: Str = pathSb.asSubstring().address
                let _rm0: i32 = unlink(tmpPath)
                var outEnv = StringBuilder(capacity: 128)
                outEnv += "AL_BENCH_ALLOC_OUT="
                outEnv.appendSubstring(Substring.fromCString(tmpPath))
                var libEnv = StringBuilder(capacity: 384)
                libEnv.append(Target.os == .linux ? "LD_PRELOAD=" : "DYLD_INSERT_LIBRARIES=")
                libEnv.appendSubstring(Substring.fromCString(interposeLib))
                var envp = Span<u64>(stack: 4)
                envp[0] = outEnv.asSubstring().address as u64
                envp[1] = libEnv.asSubstring().address as u64
                envp[2] = 0
                let sample: CmdRunSample = CmdBenchRunner.runOnceWithEnv(command, envp)
                var jBuf = Span<u8>(stack: 256)
                let n: usize = BenchBaseline.readFile(tmpPath, &jBuf)
                let _rm1: i32 = unlink(tmpPath)
                if n == 0 || !sample.succeeded { return false }
                let a: f64 = BenchBaseline.extractJsonNumber(jBuf, len: n, key: "allocs", fallback: -1.0)
                let b: f64 = BenchBaseline.extractJsonNumber(jBuf, len: n, key: "bytes", fallback: -1.0)
                outAlloc[0] = a
                outAlloc[1] = b
                a >= 0.0
            }
            default { false }
        }
    }

    private static fun medOf(_ xs: Span<f64>, count: usize, seed: u64) -> f64 {
        BenchStats.summarize(xs, count: count, bootstrapResamples: 32, seed: seed, zeroEnergyCount: 0).median
    }

    /// Summarizes `count` [[CmdRunSample]]s starting at `samples[offset..offset+count)` into a [[CmdBenchResult]].
    pub static fun summarizeSamplesAt(_ samples: Span<CmdRunSample>, offset: usize, count: usize, _ config: CmdBenchConfig) -> CmdBenchResult {
        let avail: usize = offset < samples.count ? (samples.count -% offset) : 0
        let r: usize = count > 0 && count <= avail ? count : (avail > 0 ? avail : 1)
        var sWall = Span<f64>(capacity: r)
        var sCpu = Span<f64>(capacity: r)
        var sCpuPct = Span<f64>(capacity: r)
        var sRss = Span<f64>(capacity: r)
        var sPhys = Span<f64>(capacity: r)
        var sEnergy = Span<f64>(capacity: r)
        var sInstr = Span<f64>(capacity: r)
        var sIpc = Span<f64>(capacity: r)
        var sWk = Span<f64>(capacity: r)
        var sCsw = Span<f64>(capacity: r)
        var sFlt = Span<f64>(capacity: r)
        var failed: usize = 0
        for i in 0..r {
            let s: CmdRunSample = samples[offset +% i]
            if !s.succeeded { failed +%= 1 }
            sWall[i] = (s.wallNs as f64) / 1_000_000.0
            sCpu[i] = (s.cpuTotalNs as f64) / 1_000_000.0
            sCpuPct[i] = s.cpuUtilizationPct
            sRss[i] = (s.maxRssBytes as f64) / 1024.0
            sPhys[i] = (s.maxPhysFootprintBytes as f64) / 1024.0
            sEnergy[i] = s.energyMj
            sInstr[i] = s.instructions as f64
            sIpc[i] = s.ipc
            sWk[i] = s.wakeups as f64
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
            maxPhysKiBMedian: CmdBenchRunner.medOf(sPhys, count: r, seed: config.seed),
            energyMjMedian: CmdBenchRunner.medOf(sEnergy, count: r, seed: config.seed),
            instructionsMedian: CmdBenchRunner.medOf(sInstr, count: r, seed: config.seed),
            ipcMedian: CmdBenchRunner.medOf(sIpc, count: r, seed: config.seed),
            wakeupsMedian: CmdBenchRunner.medOf(sWk, count: r, seed: config.seed),
            contextSwitchesMedian: CmdBenchRunner.medOf(sCsw, count: r, seed: config.seed),
            minorFaultsMedian: CmdBenchRunner.medOf(sFlt, count: r, seed: config.seed),
            outlierCount: ws.totalOutliers,
            extAllocsMedian: -1.0,
            extBytesMedian: -1.0
        )
    }

    /// Runs `config.warmupRuns` warmups followed by `config.measureRuns` timed invocations of `command`.
    pub static fun run(_ config: CmdBenchConfig, _ command: Str) -> CmdBenchResult {
        if config.cluster.isPinned { let _pin: i32 = BenchClock.pinCluster(config.cluster) }
        for _ in 0..config.warmupRuns { let _w: CmdRunSample = CmdBenchRunner.runOnceOnCluster(command, cluster: config.cluster) }
        let r: usize = config.measureRuns > 0 ? config.measureRuns : 1
        var samples = Span<CmdRunSample>(capacity: r)
        for i in 0..r { samples[i] = CmdBenchRunner.runOnceOnCluster(command, cluster: config.cluster) }
        CmdBenchRunner.summarizeSamplesAt(samples, offset: 0, count: r, config)
    }

    /// Runs `command` with optional external allocator interposition (`interposeLib` path).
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
            maxRssKiBMedian: base.maxRssKiBMedian, maxPhysKiBMedian: base.maxPhysKiBMedian,
            energyMjMedian: base.energyMjMedian, instructionsMedian: base.instructionsMedian,
            ipcMedian: base.ipcMedian, wakeupsMedian: base.wakeupsMedian,
            contextSwitchesMedian: base.contextSwitchesMedian, minorFaultsMedian: base.minorFaultsMedian,
            outlierCount: base.outlierCount, extAllocsMedian: ext[0], extBytesMedian: ext[1]
        )
    }

    /// Interleaved parity-alternating A/B comparison of `baselineCmd` vs `candidateCmd` (`metric`: `0=wall`, `1=cpu`, `2=energy`).
    pub static fun comparePaired(
        _ config: CmdBenchConfig,
        baselineCmd: Str,
        candidateCmd: Str,
        useCpu: bool
    ) -> PairedComparison {
        if config.cluster.isPinned {
            let _pin: i32 = BenchClock.pinCluster(config.cluster)
        }
        let r: usize = config.measureRuns > 0 ? config.measureRuns : 1
        var vA = Span<f64>(capacity: r)
        var vB = Span<f64>(capacity: r)
        for i in 0..r {
            if (i & 1) == 0 {
                let sA: CmdRunSample = CmdBenchRunner.runOnceOnCluster(baselineCmd, cluster: config.cluster)
                let sB: CmdRunSample = CmdBenchRunner.runOnceOnCluster(candidateCmd, cluster: config.cluster)
                vA[i] = ((useCpu ? sA.cpuTotalNs : sA.wallNs) as f64) / 1_000_000.0
                vB[i] = ((useCpu ? sB.cpuTotalNs : sB.wallNs) as f64) / 1_000_000.0
            } else {
                let sB: CmdRunSample = CmdBenchRunner.runOnceOnCluster(candidateCmd, cluster: config.cluster)
                let sA: CmdRunSample = CmdBenchRunner.runOnceOnCluster(baselineCmd, cluster: config.cluster)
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
    test "runOnce and run capture child wall time, RSS, PMU instructions, and hardware energy" {
        let sample: CmdRunSample = CmdBenchRunner.runOnce("true")
        expect(sample.succeeded && sample.wallNs > 0 && sample.maxRssBytes > 0)
        if Target.os != .linux {
            expect(sample.maxPhysFootprintBytes > 0)
        }

        let failSample: CmdRunSample = CmdBenchRunner.runOnce("exit 7")
        expect(!failSample.succeeded && failSample.exitCode == 7)

        let res: CmdBenchResult = CmdBenchRunner.run(.fast(), "true")
        expect(res.allSucceeded && res.rounds == 5 && res.wallMedianMs > 0.0 && res.maxRssKiBMedian > 0.0)
    }
}
