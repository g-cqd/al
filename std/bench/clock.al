/// High-precision monotonic clock, Mach timebase conversion, anti-DCE barriers, and Apple Silicon cluster pinning.
///
/// ```al
/// let t0: u64 = BenchClock.nowNanoseconds()
/// let t1: u64 = BenchClock.nowNanoseconds()
/// t1 >= t0 && BenchClock.blackHoleU64(7) == 7
/// ```
proven mod al.std.bench.clock

@target(posix)
extern "C" {
    fun clock_gettime(_ clockIdentifier: i32, timespec: inout Span<u64>) -> i32
}
@target(darwin)
extern "C" {
    fun mach_timebase_info(_ info: inout Span<u32>) -> i32
    fun pthread_set_qos_class_self_np(_ qosClass: u32, _ relativePriority: i32) -> i32
}

/// CPU cluster affinity target for heterogeneous silicon (Apple M-series P-cores vs E-cores).
pub enum CpuCluster: u32 {
    /// Leave OS scheduler default QoS unchanged.
    case defaultCluster = 0
    /// Pin to performance cores (`QOS_CLASS_USER_INTERACTIVE = 0x21` on Darwin).
    case performance = 33
    /// Pin to efficiency cores (`QOS_CLASS_BACKGROUND = 0x09` on Darwin).
    case efficiency = 9

    /// Returns `true` when explicit cluster pinning is requested.
    pub var isPinned: bool { self != CpuCluster.defaultCluster }
}

/// Monotonic clock, resolution probe, and optimization barriers for scientific microbenchmarking.
pub struct BenchClock: Sendable {
    /// Darwin `CLOCK_UPTIME_RAW` (`8`) or Linux `CLOCK_MONOTONIC` (`1`).
    pub static let defaultClockId: i32 = 8

    /// Reads the raw monotonic clock in nanoseconds (`CLOCK_UPTIME_RAW` on Darwin, `CLOCK_MONOTONIC` on Linux).
    pub static fun nowNanoseconds() -> u64
    spec { effects no_alloc, no_recursion } {
        switch Target.os {
            case .macOS, .iOS, .linux {
                var ts = Span<u64>(stack: 2)
                let clockId: i32 = Target.os == .linux ? 1 : BenchClock.defaultClockId
                if clock_gettime(clockId, &ts) != 0 {
                    return 0
                }
                (ts[0] *% 1_000_000_000) +% ts[1]
            }
            default { 0 }
        }
    }

    /// Reads the Darwin `mach_timebase_info` numerator/denominator into `outPair[0..2)` (`[1, 1]` on non-Darwin targets).
    pub static fun readTimebase(outPair: inout Span<u32>) -> bool
    spec {
        effects no_alloc, no_recursion
        requires outPair.count >= 2
    } {
        switch Target.os {
            case .macOS, .iOS {
                outPair[0] = 1
                outPair[1] = 1
                if mach_timebase_info(&outPair) != 0 || outPair[1] == 0 {
                    outPair[0] = 1
                    outPair[1] = 1
                    return false
                }
                true
            }
            default {
                outPair[0] = 1
                outPair[1] = 1
                true
            }
        }
    }

    /// Converts Mach absolute time ticks (e.g. `ri_user_time`, `ri_system_time`) to exact nanoseconds.
    pub static fun machTicksToNanoseconds(_ ticks: u64, numer: u32, denom: u32) -> u64
    spec {
        effects no_alloc, no_recursion
        requires denom > 0
    } {
        let n = numer as u64
        let d = denom as u64
        if n == d {
            return ticks
        }
        // Avoid u64 overflow for large tick counts via quotient/remainder split.
        let q: u64 = ticks / d
        let r: u64 = ticks % d
        (q *% n) +% ((r *% n) / d)
    }

    /// Measures the empirical minimum non-zero clock tick delta in nanoseconds over `64` consecutive reads.
    pub static fun probeResolutionNanoseconds() -> u64
    spec { effects no_alloc, no_recursion } {
        var best: u64 = 0xFFFF_FFFF_FFFF_FFFF
        var prev: u64 = BenchClock.nowNanoseconds()
        for _ in 0..64 {
            let cur: u64 = BenchClock.nowNanoseconds()
            if cur > prev {
                let delta: u64 = cur -% prev
                if delta < best {
                    best = delta
                }
            }
            prev = cur
        }
        best == 0xFFFF_FFFF_FFFF_FFFF ? 1 : best
    }

    /// Optimization barrier preventing LLVM `-O3` from dead-code-eliminating or hoisting `u64` benchmark results.
    pub static fun blackHoleU64(_ value: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        ConstantTime.barrier(value)
    }

    /// Optimization barrier preventing LLVM `-O3` from eliminating `i64` benchmark results.
    pub static fun blackHoleI64(_ value: i64) -> i64
    spec { effects no_alloc, no_recursion } {
        ConstantTime.barrier(value as u64) as i64
    }

    /// Optimization barrier preventing LLVM `-O3` from eliminating `f64` benchmark results.
    pub static fun blackHoleF64(_ value: f64) -> f64
    spec { effects no_alloc, no_recursion } {
        let bit: u64 = value > 0.0 ? (1 as u64) : (0 as u64)
        let marker: u64 = ConstantTime.barrier(bit)
        marker == 2 ? 0.0 : value
    }

    /// Pins the calling thread to P-cores or E-cores on Darwin (`pthread_set_qos_class_self_np`); no-op on non-Darwin targets.
    pub static fun pinCluster(_ cluster: CpuCluster) -> i32
    spec { effects no_alloc, no_recursion } {
        switch Target.os {
            case .macOS, .iOS {
                if !cluster.isPinned {
                    return 0
                }
                let qos: u32 = cluster == CpuCluster.performance ? 33 : 9
                pthread_set_qos_class_self_np(qos, 0)
            }
            default { 0 }
        }
    }
}

suite "BenchClock & Cluster Pinning" {
    test "nowNanoseconds is monotonic and resolution probe returns a positive nanosecond step" {
        let t0: u64 = BenchClock.nowNanoseconds()
        var acc: u64 = 0
        for i in 0..1000 {
            acc +%= BenchClock.blackHoleU64(i as u64)
        }
        let t1: u64 = BenchClock.nowNanoseconds()
        let res: u64 = BenchClock.probeResolutionNanoseconds()
        expect(acc == 499_500)
        expect(t1 >= t0)
        expect(res >= 1 && res <= 1_000_000)
    }

    test "machTimebase conversion handles Apple Silicon 125/3 and 1/1 accurately without overflow" {
        var tb = Span<u32>(stack: 2)
        let ok: bool = BenchClock.readTimebase(&tb)
        expect(ok)
        expect(tb[0] >= 1 && tb[1] >= 1)
        expect(BenchClock.machTicksToNanoseconds(24_000_000, numer: 125, denom: 3) == 1_000_000_000)
        expect(BenchClock.machTicksToNanoseconds(999, numer: 1, denom: 1) == 999)
    }

    test "CpuCluster pinning succeeds for performance and default modes" {
        let defC: CpuCluster = .defaultCluster
        let perfC: CpuCluster = .performance
        let effC: CpuCluster = .efficiency
        expect(!defC.isPinned)
        expect(perfC.isPinned)
        expect(effC.isPinned)
        expect(BenchClock.pinCluster(defC) == 0)
        expect(BenchClock.pinCluster(perfC) == 0)
    }
}
