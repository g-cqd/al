/// OS hardware CPU topology queries (`sysconf`) and Chase-Lev work-stealing deque arithmetic.
///
/// ```al
/// expect(Thread.onlineCPUs() >= 1)
/// expect(WorkStealingDeque<u64>.slot(17, cap: 16) == 1)
/// ```
proven mod al.std.concurrency.thread

use al.std.core.protocols
use al.std.text.string
use al.std.text.text_stream

/// POSIX `sysconf(3)` (`_SC_NPROCESSORS_ONLN = 58` on macOS / Apple Silicon).
@target(posix)
extern "C" {
    fun sysconf(_ name: i32) -> i64
}

/// Pure cross-platform hardware CPU topology snapshot (`no_alloc`, `TextOutputStreamable`, `Sendable`).
pub struct ThreadTopology: Equatable, TextOutputStreamable, Sendable {
    /// Active online logical CPU cores (`>= 1`).
    pub let onlineCPUs: usize
    /// Recommended bounded worker pool size (`1..256`).
    pub let recommendedWorkers: usize
    /// Target cache-line padding stride in bytes (`128` on Apple Silicon / ARM64, `64` otherwise).
    pub let cachelineBytes: usize

    /// Constructs a sanitized topology snapshot from a core count (`workers` clamped to `[1, 256]`).
    pub static fun fromCoreCount(_ cores: usize, cachelineBytes: usize = 128) -> ThreadTopology
    spec { effects no_alloc, no_recursion } {
        let c: usize = cores > 0 ? cores : 1
        let w: usize = c > 256 ? 256 : c
        let cl: usize = cachelineBytes >= 64 ? cachelineBytes : 64
        ThreadTopology(onlineCPUs: c, recommendedWorkers: w, cachelineBytes: cl)
    }

    /// `TextOutputStreamable`: streams `"ThreadTopology(cpus=<c>, workers=<w>, cacheline=<cl>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &out, b"ThreadTopology(cpus=")
            && TextStreamFmt.writeU64(to: &out, self.onlineCPUs as u64)
            && TextStreamFmt.writeText(to: &out, b", workers=")
            && TextStreamFmt.writeU64(to: &out, self.recommendedWorkers as u64)
            && TextStreamFmt.writeText(to: &out, b", cacheline=")
            && TextStreamFmt.writeU64(to: &out, self.cachelineBytes as u64)
            && TextStreamFmt.writeByte(to: &out, ')')
    }

    /// Formats this CPU topology snapshot into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 64)
        _ = self.write(to: &s)
        s }
}

/// OS hardware thread topology helpers written directly in `al` via `native` syscalls.
pub struct Thread: Sendable {
    /// POSIX `sysconf(3)` selector constant `_SC_NPROCESSORS_ONLN` (`58` on Darwin, `84` on Linux).
    ///
    /// @returns POSIX sysconf constant for online processor count.
    pub static fun sysconfProcessorsOnline() -> i32
    spec { ensures result == 58 || result == 84 } {
        Target.os == .linux ? 84 : 58
    }

    /// Queries the live online CPU core count directly from the macOS kernel via `sysconf(3)`.
    ///
    /// @returns Number of active logical CPU cores (minimum `1`).
    /// @see WorkStealingDeque
    pub static fun onlineCPUs() -> usize {
        if Target.arch == .wasm32 {
            return 1
        }
        let raw: i64 = switch Target.os {
            case .macOS, .iOS, .linux { sysconf(Thread.sysconfProcessorsOnline()) }
        }
        raw > 0 ? (raw as usize) : 1
    }

    /// Returns a structured `ThreadTopology` snapshot for the current host (`cachelineBytes = 128` on ARM64, `64` otherwise).
    pub static fun topology() -> ThreadTopology {
        let cl: usize = Target.arch == .arm64 ? 128 : 64
        ThreadTopology.fromCoreCount(Thread.onlineCPUs(), cachelineBytes: cl)
    }
}

/// Chase-Lev work-stealing deque circular slot & victim selection arithmetic.
pub struct WorkStealingDeque<T> {
    var top: usize
    var bottom: usize

    /// Maps an unbounded deque cursor into `[0, cap)` for a power-of-two capacity `cap`.
    pub static fun slot(_ index: usize, cap: usize) -> usize
    spec {
        requires cap > 0 && (cap & (cap - 1)) == 0
        ensures result < cap
    } {
        index & (cap - 1)
    }

    /// Selects a victim worker index guaranteed never to equal `self_id`.
    pub static fun stealVictim(_ selfIdentifier: u32, attempt: u32, workers: u32) -> u32
    spec {
        requires workers >= 2 && workers <= 1024
        requires selfIdentifier < workers
        requires attempt >= 1 && attempt < workers
        ensures result < workers
        ensures result != selfIdentifier
    } {
        let sum: u32 = selfIdentifier + attempt
        sum >= workers ? (sum - workers) : sum
    }
}

suite "Thread & WorkStealingDeque" {
    test "kernel reports >= 1 online Apple Silicon CPU cores via native sysconf" {
        expect(Thread.onlineCPUs() >= 1)
    }

    test "WorkStealingDeque victim selection never targets self" for attempt in [1, 2, 3, 7] {
        let victim: u32 = WorkStealingDeque<u64>.stealVictim(2, attempt: attempt as u32, workers: 8)
        expect(victim < 8)
        expect(victim != 2)
    }
}
