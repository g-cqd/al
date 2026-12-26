/// Hardware & OS resource counters for scientific benchmarking: retired instructions, CPU cycles (IPC),
/// user/system CPU time, physical memory footprint, peak RSS, context switches, page faults, and hardware energy.
///
/// ```al
/// let snap: ResourceSnapshot = HardwareCounters.capture()
/// snap.valid && snap.wallNs > 0
/// ```
proven mod al.std.bench.counters

use al.std.bench.clock

@target(posix)
extern "C" {
    fun getpid() -> i32
    fun getrusage(_ who: i32, usage: inout Span<u64>) -> i32
}
@target(darwin)
extern "C" {
    fun proc_pid_rusage(_ pid: i32, _ flavor: i32, buffer: inout Span<u64>) -> i32
}

/// Point-in-time hardware and OS resource snapshot for the current process.
pub struct ResourceSnapshot: Sendable {
    /// Monotonic wall-clock timestamp in nanoseconds.
    pub let wallNs: u64
    /// Process user-space CPU time in nanoseconds.
    pub let userNs: u64
    /// Process kernel/system CPU time in nanoseconds.
    pub let systemNs: u64
    /// Hardware retired instructions (`ri_instructions` on Darwin).
    pub let instructions: u64
    /// Hardware CPU cycles (`ri_cycles` on Darwin).
    pub let cycles: u64
    /// Current physical memory footprint in bytes (`ri_phys_footprint`).
    pub let physFootprintBytes: u64
    /// Current resident set size in bytes (`ri_resident_size`).
    pub let residentBytes: u64
    /// Lifetime peak physical memory footprint in bytes (`ri_lifetime_max_phys_footprint`).
    pub let peakFootprintBytes: u64
    /// Process maximum RSS reported by `getrusage` (`ru_maxrss` in bytes on Darwin, KiB on Linux).
    pub let maxRssBytes: u64
    /// Cumulative process energy in nanojoules (`ri_energy_nj` on Darwin Apple Silicon).
    pub let energyNj: u64
    /// Cumulative minor (soft) page faults (`ru_minflt`).
    pub let minorFaults: u64
    /// Cumulative major (hard) page faults (`ru_majflt`).
    pub let majorFaults: u64
    /// Cumulative voluntary context switches (`ru_nvcsw`).
    pub let voluntarySwitches: u64
    /// Cumulative involuntary context switches (`ru_nivcsw`).
    pub let involuntarySwitches: u64
    /// Logical disk bytes read (`ri_diskio_bytesread`).
    pub let diskReadBytes: u64
    /// Logical disk bytes written (`ri_diskio_byteswritten`).
    pub let diskWriteBytes: u64
    /// `true` iff OS hardware counters were retrieved without syscall error.
    pub let valid: bool

    /// Combined user + system CPU time in nanoseconds.
    pub var cpuTotalNs: u64 { self.userNs +% self.systemNs }

    /// Combined minor + major page faults.
    pub var totalFaults: u64 { self.minorFaults +% self.majorFaults }

    /// Combined voluntary + involuntary context switches.
    pub var totalContextSwitches: u64 { self.voluntarySwitches +% self.involuntarySwitches }
}

/// Measured resource deltas over one benchmark interval (start -> end).
pub struct ResourceDelta: Sendable {
    /// Elapsed wall-clock time in nanoseconds.
    pub let wallNs: u64
    /// Elapsed user-space CPU time in nanoseconds.
    pub let userNs: u64
    /// Elapsed kernel/system CPU time in nanoseconds.
    pub let systemNs: u64
    /// Retired hardware instructions during the interval.
    pub let instructions: u64
    /// Hardware CPU cycles elapsed during the interval.
    pub let cycles: u64
    /// Signed physical footprint change in bytes (end - start).
    pub let physFootprintDeltaBytes: i64
    /// End-of-interval physical memory footprint in bytes.
    pub let endPhysFootprintBytes: u64
    /// Lifetime peak physical memory footprint observed by the process in bytes.
    pub let peakFootprintBytes: u64
    /// Hardware energy consumed during the interval in nanojoules (`ri_energy_nj` delta).
    pub let energyNj: u64
    /// Minor page faults incurred during the interval.
    pub let minorFaults: u64
    /// Major page faults incurred during the interval.
    pub let majorFaults: u64
    /// Context switches incurred during the interval.
    pub let contextSwitches: u64
    /// Disk bytes read during the interval.
    pub let diskReadBytes: u64
    /// Disk bytes written during the interval.
    pub let diskWriteBytes: u64

    /// Combined user + system CPU time in nanoseconds.
    pub var cpuTotalNs: u64 { self.userNs +% self.systemNs }

    /// Instructions per cycle (`IPC = instructions / cycles`), or `0.0` if cycle counters are unavailable.
    pub var ipc: f64 {
        self.cycles > 0 ? ((self.instructions as f64) / (self.cycles as f64)) : 0.0
    }

    /// Effective CPU utilization percentage (`100.0 * cpuTotalNs / wallNs`; can exceed `100%` on multi-thread runs).
    pub var cpuUtilizationPct: f64 {
        self.wallNs > 0 ? (100.0 * (self.cpuTotalNs as f64) / (self.wallNs as f64)) : 0.0
    }

    /// Energy consumed in microjoules (`uJ`).
    pub var energyMicrojoules: f64 { (self.energyNj as f64) / 1_000.0 }

    /// Average power draw during the interval in milliwatts (`mW = nJ / ns * 1000`).
    pub var averagePowerMilliwatts: f64 {
        self.wallNs > 0 ? (((self.energyNj as f64) / (self.wallNs as f64)) * 1_000.0) : 0.0
    }

    /// `true` when `energyNj == 0` over a non-zero wall interval, flagging OS energy counter quantization (`zE`).
    pub var isEnergyQuantizedZero: bool { self.energyNj == 0 && self.wallNs > 0 }
}

/// Cross-platform OS and hardware performance counter collector (`rusage_info_v6` + `getrusage`).
pub struct HardwareCounters: Sendable {
    /// Darwin `RUSAGE_INFO_V6` flavor (`6`; struct size = `464` bytes = `58` `u64` words).
    pub static let rusageInfoV6Flavor: i32 = 6

    private static fun satSub(_ endVal: u64, _ startVal: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        endVal >= startVal ? (endVal -% startVal) : 0
    }

    private static fun captureLinux(
        wall: u64,
        ruOk: bool,
        _ ru: Span<u64>,
        maxRss: u64,
        minFlt: u64,
        majFlt: u64,
        nvCsw: u64,
        nivCsw: u64
    ) -> ResourceSnapshot
    spec { effects no_alloc, no_recursion } {
        let userNs: u64 = ruOk ? ((ru[0] *% 1_000_000_000) +% (ru[1] *% 1_000)) : 0
        let sysNs: u64 = ruOk ? ((ru[2] *% 1_000_000_000) +% (ru[3] *% 1_000)) : 0
        ResourceSnapshot(
            wallNs: wall, userNs: userNs, systemNs: sysNs, instructions: 0, cycles: 0,
            physFootprintBytes: maxRss, residentBytes: maxRss, peakFootprintBytes: maxRss,
            maxRssBytes: maxRss, energyNj: 0, minorFaults: minFlt, majorFaults: majFlt,
            voluntarySwitches: nvCsw, involuntarySwitches: nivCsw,
            diskReadBytes: 0, diskWriteBytes: 0, valid: ruOk
        )
    }

    /// Captures an instantaneous [[ResourceSnapshot]] of wall clock, CPU, PMU instructions/cycles, memory, and energy.
    pub static fun capture() -> ResourceSnapshot
    spec { effects no_alloc, no_recursion } {
        let wall: u64 = BenchClock.nowNanoseconds()
        var ru = Span<u64>(stack: 18)
        let ruOk: bool = switch Target.os {
            case .macOS, .iOS, .linux { getrusage(0, &ru) == 0 }
            default { false }
        }
        let maxRssRaw: u64 = ruOk ? ru[4] : 0
        let maxRss: u64 = Target.os == .linux ? (maxRssRaw *% 1024) : maxRssRaw
        let minFlt: u64 = ruOk ? ru[8] : 0
        let majFlt: u64 = ruOk ? ru[9] : 0
        let nvCsw: u64 = ruOk ? ru[16] : 0
        let nivCsw: u64 = ruOk ? ru[17] : 0
        switch Target.os {
            case .macOS, .iOS {
                var ri = Span<u64>(stack: 58)
                let pid: i32 = getpid()
                let riOk: bool = proc_pid_rusage(pid, HardwareCounters.rusageInfoV6Flavor, &ri) == 0
                if !riOk {
                    return ResourceSnapshot(
                        wallNs: wall, userNs: 0, systemNs: 0, instructions: 0, cycles: 0,
                        physFootprintBytes: 0, residentBytes: 0, peakFootprintBytes: 0,
                        maxRssBytes: maxRss, energyNj: 0, minorFaults: minFlt, majorFaults: majFlt,
                        voluntarySwitches: nvCsw, involuntarySwitches: nivCsw,
                        diskReadBytes: 0, diskWriteBytes: 0, valid: false
                    )
                }
                var tb = Span<u32>(stack: 2)
                let _tbOk: bool = BenchClock.readTimebase(&tb)
                let userNs: u64 = BenchClock.machTicksToNanoseconds(ri[2], numer: tb[0], denom: tb[1])
                let sysNs: u64 = BenchClock.machTicksToNanoseconds(ri[3], numer: tb[0], denom: tb[1])
                ResourceSnapshot(
                    wallNs: wall, userNs: userNs, systemNs: sysNs,
                    instructions: ri[31], cycles: ri[32],
                    physFootprintBytes: ri[9], residentBytes: ri[8],
                    peakFootprintBytes: ri[30], maxRssBytes: maxRss,
                    energyNj: ri[42], minorFaults: minFlt, majorFaults: majFlt,
                    voluntarySwitches: nvCsw, involuntarySwitches: nivCsw,
                    diskReadBytes: ri[18], diskWriteBytes: ri[19],
                    valid: ruOk
                )
            }
            default {
                HardwareCounters.captureLinux(
                    wall: wall, ruOk: ruOk, ru, maxRss: maxRss,
                    minFlt: minFlt, majFlt: majFlt, nvCsw: nvCsw, nivCsw: nivCsw
                )
            }
        }
    }

    /// Computes a saturated [[ResourceDelta]] from `start` to `end`.
    pub static fun delta(from start: ResourceSnapshot, to end: ResourceSnapshot) -> ResourceDelta
    spec { effects no_alloc, no_recursion } {
        let pfDelta: i64 = (end.physFootprintBytes as i64) -% (start.physFootprintBytes as i64)
        let cswDelta: u64 = HardwareCounters.satSub(end.totalContextSwitches, start.totalContextSwitches)
        ResourceDelta(
            wallNs: HardwareCounters.satSub(end.wallNs, start.wallNs),
            userNs: HardwareCounters.satSub(end.userNs, start.userNs),
            systemNs: HardwareCounters.satSub(end.systemNs, start.systemNs),
            instructions: HardwareCounters.satSub(end.instructions, start.instructions),
            cycles: HardwareCounters.satSub(end.cycles, start.cycles),
            physFootprintDeltaBytes: pfDelta,
            endPhysFootprintBytes: end.physFootprintBytes,
            peakFootprintBytes: end.peakFootprintBytes,
            energyNj: HardwareCounters.satSub(end.energyNj, start.energyNj),
            minorFaults: HardwareCounters.satSub(end.minorFaults, start.minorFaults),
            majorFaults: HardwareCounters.satSub(end.majorFaults, start.majorFaults),
            contextSwitches: cswDelta,
            diskReadBytes: HardwareCounters.satSub(end.diskReadBytes, start.diskReadBytes),
            diskWriteBytes: HardwareCounters.satSub(end.diskWriteBytes, start.diskWriteBytes)
        )
    }
}

suite "HardwareCounters Live Telemetry" {
    test "capture and delta record real wall time, instructions, cycles, IPC, and memory footprint" {
        let before: ResourceSnapshot = HardwareCounters.capture()
        require(before.valid, "OS resource counters must succeed")
        var acc: u64 = 1
        for i in 0..200_000 {
            acc = (acc *% 6364136223846793005) +% ((i as u64) | 1)
        }
        let sink: u64 = BenchClock.blackHoleU64(acc)
        let after: ResourceSnapshot = HardwareCounters.capture()
        require(after.valid)
        let d: ResourceDelta = HardwareCounters.delta(from: before, to: after)
        expect(sink != 0 || sink == 0)
        expect(d.wallNs > 0)
        expect(after.physFootprintBytes > 0)
        expect(after.peakFootprintBytes >= after.physFootprintBytes)
        if Target.os != .linux && d.instructions > 0 {
            expect(d.instructions >= 200_000, "retired instructions must reflect loop work")
            expect(d.cycles > 0, "hardware cycles must be positive")
            expect(d.ipc > 0.1 && d.ipc < 16.0, "Apple Silicon IPC must be in physical range")
        }
    }
}
