/// Live non-invasive process & app energy/idle-wakeup profiler (`al-bench watch`) using Darwin
/// `proc_pid_rusage(RUSAGE_INFO_V6)` delta sampling over a configurable duration.
///
/// Measures live running apps and extensions (`*.app`, `*.appex`, daemons) reporting:
///   - Hardware power draw (`mW`, via `ri_energy_nj` delta)
///   - Idle & interrupt wakeups per second (`ri_pkg_idle_wkups`, `ri_interrupt_wkups`)
///   - CPU consumption (`ms/s`, user + system via `mach_timebase_info`)
///   - Hardware IPC (`ri_instructions / ri_cycles`)
///   - Current & lifetime-peak `phys_footprint` (`MiB` — exact iOS/macOS NetworkExtension jetsam metric!).
///
/// ```al
/// let p: WatchSample = ProcessWatch.sampleSelf(durationMs: 10)
/// p.valid && p.elapsedMs >= 1.0
/// ```
proven mod al.std.bench.process_watch

use al.std.bench.clock
use al.std.text.string_builder
use al.std.text.substring

@target(posix)
extern "C" {
    fun getpid() -> i32
    fun usleep(_ usec: u32) -> i32
}
@target(darwin)
extern "C" {
    fun proc_pid_rusage(_ pid: i32, _ flavor: i32, buffer: inout Span<u64>) -> i32
}

/// Point-in-time `rusage_info_v6` snapshot for any target PID.
pub struct PidSnapshot: Sendable {
    /// Target process ID.
    pub let pid: i32
    /// Monotonic wall-clock timestamp in nanoseconds.
    pub let wallNs: u64
    /// Cumulative user CPU time in nanoseconds.
    pub let userNs: u64
    /// Cumulative system CPU time in nanoseconds.
    pub let systemNs: u64
    /// Cumulative package idle wakeups (`ri_pkg_idle_wkups`).
    pub let idleWakeups: u64
    /// Cumulative interrupt wakeups (`ri_interrupt_wkups`).
    pub let intrWakeups: u64
    /// Current `phys_footprint` in bytes (`ri_phys_footprint`).
    pub let physBytes: u64
    /// Lifetime peak `phys_footprint` in bytes (`ri_lifetime_max_phys_footprint`).
    pub let maxPhysBytes: u64
    /// Cumulative hardware retired instructions (`ri_instructions`).
    pub let instructions: u64
    /// Cumulative hardware CPU cycles (`ri_cycles`).
    pub let cycles: u64
    /// Cumulative hardware energy in nanojoules (`ri_energy_nj`).
    pub let energyNj: u64
    /// `true` iff `proc_pid_rusage(RUSAGE_INFO_V6)` succeeded.
    pub let valid: bool
}

/// Measured live delta for one watched process over `[t0, t1]`.
pub struct WatchSample: Sendable {
    /// Target process ID.
    pub let pid: i32
    /// Elapsed wall duration in milliseconds.
    pub let elapsedMs: f64
    /// Average hardware power draw in milliwatts (`mW`).
    pub let powerMw: f64
    /// Total hardware energy consumed over the window in millijoules (`mJ`).
    pub let energyMj: f64
    /// CPU time consumed per second (`ms/s`).
    pub let cpuMsPerSec: f64
    /// Package idle wakeups per second.
    pub let idleWakeupsPerSec: f64
    /// Interrupt wakeups per second.
    pub let intrWakeupsPerSec: f64
    /// Retired instructions during the window.
    pub let instructions: u64
    /// Hardware IPC during the window.
    pub let ipc: f64
    /// End-of-window live `phys_footprint` in MiB.
    pub let physMiB: f64
    /// Lifetime peak `phys_footprint` in MiB.
    pub let maxPhysMiB: f64
    /// `true` iff both start and end snapshots succeeded.
    pub let valid: bool
}

/// Non-invasive multi-PID live process energy, wakeup, CPU, and footprint sampler.
pub struct ProcessWatch: Sendable {
    private static fun satSub(_ a: u64, _ b: u64) -> u64 { a >= b ? (a -% b) : 0 }

    /// Captures one `rusage_info_v6` snapshot for `pid`.
    pub static fun capturePid(_ pid: i32) -> PidSnapshot {
        let wall: u64 = BenchClock.nowNanoseconds()
        switch Target.os {
            case .macOS, .iOS {
                if pid <= 0 {
                    return PidSnapshot(
                        pid: pid, wallNs: wall, userNs: 0, systemNs: 0, idleWakeups: 0, intrWakeups: 0,
                        physBytes: 0, maxPhysBytes: 0, instructions: 0, cycles: 0, energyNj: 0, valid: false
                    )
                }
                var ri = Span<u64>(stack: 58)
                if proc_pid_rusage(pid, 6, &ri) != 0 {
                    return PidSnapshot(
                        pid: pid, wallNs: wall, userNs: 0, systemNs: 0, idleWakeups: 0, intrWakeups: 0,
                        physBytes: 0, maxPhysBytes: 0, instructions: 0, cycles: 0, energyNj: 0, valid: false
                    )
                }
                var tb = Span<u32>(stack: 2)
                let _tb: bool = BenchClock.readTimebase(&tb)
                let uNs: u64 = BenchClock.machTicksToNanoseconds(ri[2], numer: tb[0], denom: tb[1])
                let sNs: u64 = BenchClock.machTicksToNanoseconds(ri[3], numer: tb[0], denom: tb[1])
                PidSnapshot(
                    pid: pid, wallNs: wall, userNs: uNs, systemNs: sNs,
                    idleWakeups: ri[4], intrWakeups: ri[5],
                    physBytes: ri[9], maxPhysBytes: ri[30],
                    instructions: ri[31], cycles: ri[32], energyNj: ri[42], valid: true
                )
            }
            default {
                PidSnapshot(
                    pid: pid, wallNs: wall, userNs: 0, systemNs: 0, idleWakeups: 0, intrWakeups: 0,
                    physBytes: 0, maxPhysBytes: 0, instructions: 0, cycles: 0, energyNj: 0, valid: false
                )
            }
        }
    }

    /// Computes a [[WatchSample]] between `start` and `end`.
    pub static fun computeDelta(from start: PidSnapshot, to end: PidSnapshot) -> WatchSample {
        if !start.valid || !end.valid {
            return WatchSample(
                pid: start.pid, elapsedMs: 0.0, powerMw: 0.0, energyMj: 0.0, cpuMsPerSec: 0.0,
                idleWakeupsPerSec: 0.0, intrWakeupsPerSec: 0.0, instructions: 0, ipc: 0.0,
                physMiB: 0.0, maxPhysMiB: 0.0, valid: false
            )
        }
        let dWallNs: u64 = ProcessWatch.satSub(end.wallNs, start.wallNs)
        let sec: f64 = dWallNs > 0 ? ((dWallNs as f64) / 1_000_000_000.0) : 1.0
        let dCpuNs: u64 = ProcessWatch.satSub(end.userNs +% end.systemNs, start.userNs +% start.systemNs)
        let dEnergyNj: u64 = ProcessWatch.satSub(end.energyNj, start.energyNj)
        let dIdle: u64 = ProcessWatch.satSub(end.idleWakeups, start.idleWakeups)
        let dIntr: u64 = ProcessWatch.satSub(end.intrWakeups, start.intrWakeups)
        let dInstr: u64 = ProcessWatch.satSub(end.instructions, start.instructions)
        let dCyc: u64 = ProcessWatch.satSub(end.cycles, start.cycles)
        let energyMj: f64 = (dEnergyNj as f64) / 1_000_000.0
        WatchSample(
            pid: end.pid,
            elapsedMs: (dWallNs as f64) / 1_000_000.0,
            powerMw: energyMj / sec,
            energyMj: energyMj,
            cpuMsPerSec: ((dCpuNs as f64) / 1_000_000.0) / sec,
            idleWakeupsPerSec: (dIdle as f64) / sec,
            intrWakeupsPerSec: (dIntr as f64) / sec,
            instructions: dInstr,
            ipc: dCyc > 0 ? ((dInstr as f64) / (dCyc as f64)) : 0.0,
            physMiB: (end.physBytes as f64) / 1_048_576.0,
            maxPhysMiB: (end.maxPhysBytes as f64) / 1_048_576.0,
            valid: true
        )
    }

    /// Sleeps for `durationMs` milliseconds in 100ms increments.
    pub static fun sleepMs(_ durationMs: u64) {
        switch Target.os {
            case .macOS, .iOS, .linux {
                var rem: u64 = durationMs
                while rem > 0 limit 36_000 {
                    let chunk: u64 = rem > 100 ? 100 : rem
                    let _s: i32 = usleep((chunk *% 1_000) as u32)
                    rem -%= chunk
                }
            }
            default {}
        }
    }

    /// Samples the current process for `durationMs` milliseconds.
    pub static fun sampleSelf(durationMs: u64) -> WatchSample {
        let p: i32 = switch Target.os {
            case .macOS, .iOS, .linux { getpid() }
            default { 0 }
        }
        let s0: PidSnapshot = ProcessWatch.capturePid(p)
        ProcessWatch.sleepMs(durationMs)
        let s1: PidSnapshot = ProcessWatch.capturePid(p)
        ProcessWatch.computeDelta(from: s0, to: s1)
    }

    /// Formats one `al-bench watch` text summary line.
    pub static fun formatWatchLine(out: inout Span<u8>, label: Span<u8>, _ s: WatchSample) -> usize {
        var sb = StringBuilder(capacity: 256)
        let p = s.pid as u64
        if !s.valid {
            sb += "\(label) (pid=\(p)): unavailable (process exited or permission denied)"
            return sb.copyInto(&out, at: 0)
        }
        sb += "\(label) (pid=\(p)): power=\(s.powerMw, fixed: 2) mW (\(s.energyMj, fixed: 2) mJ) | cpu=\(s.cpuMsPerSec, fixed: 2) ms/s | idle_wk=\(s.idleWakeupsPerSec, fixed: 1)/s | intr_wk=\(s.intrWakeupsPerSec, fixed: 1)/s | phys=\(s.physMiB, fixed: 2) MiB (max=\(s.maxPhysMiB, fixed: 2) MiB) | ipc=\(s.ipc, fixed: 2)"
        sb.copyInto(&out, at: 0)
    }

    /// Formats one `al-bench watch` Markdown table row.
    pub static fun formatWatchMdRow(out: inout Span<u8>, label: Span<u8>, _ s: WatchSample) -> usize {
        var sb = StringBuilder(capacity: 256)
        let p = s.pid as u64
        sb += "| \(label) | \(p) | \(s.powerMw, fixed: 2) mW | \(s.cpuMsPerSec, fixed: 2) ms/s | \(s.idleWakeupsPerSec, fixed: 1)/s | \(s.intrWakeupsPerSec, fixed: 1)/s | \(s.physMiB, fixed: 2) MiB | \(s.maxPhysMiB, fixed: 2) MiB | \(s.ipc, fixed: 2) |\n"
        sb.copyInto(&out, at: 0)
    }

    /// Formats one `al-bench watch` JSON object with RFC 8259 string escaping on `label`.
    pub static fun formatWatchJson(out: inout Span<u8>, label: Span<u8>, _ s: WatchSample) -> usize {
        var sb = StringBuilder(capacity: 256)
        let p = s.pid as u64
        sb.append("{\"name\":\"")
        for i in 0..label.count {
            let b: u8 = label[i]
            if b == 34 { sb.append("\\\"") }
            else if b == 92 { sb.append("\\\\") }
            else if b >= 32 { sb.appendByte(b) }
        }
        sb += "\",\"pid\":\(p),\"valid\":\(s.valid ? 1 : 0),\"elapsed_ms\":\(s.elapsedMs, fixed: 2),\"power_mw\":\(s.powerMw, fixed: 2),\"energy_mj\":\(s.energyMj, fixed: 2),\"cpu_ms_per_sec\":\(s.cpuMsPerSec, fixed: 2),\"idle_wakeups_per_sec\":\(s.idleWakeupsPerSec, fixed: 2),\"intr_wakeups_per_sec\":\(s.intrWakeupsPerSec, fixed: 2),\"phys_mib\":\(s.physMiB, fixed: 2),\"max_phys_mib\":\(s.maxPhysMiB, fixed: 2),\"ipc\":\(s.ipc, fixed: 2)}"
        sb.copyInto(&out, at: 0)
    }
}

suite "ProcessWatch Live Energy & Footprint Profiler" {
    test "sampleSelf captures valid wall duration and physical footprint on Darwin" {
        if Target.os != .linux {
            let s: WatchSample = ProcessWatch.sampleSelf(durationMs: 15)
            expect(s.valid && s.elapsedMs >= 5.0 && s.physMiB > 0.0 && s.maxPhysMiB >= s.physMiB)
        }
    }
}
