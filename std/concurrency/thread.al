/// OS hardware CPU topology queries (`sysconf`) and Chase-Lev work-stealing deque arithmetic.
///
/// ```al
/// expect(Thread.onlineCPUs() >= 1)
/// expect(WorkStealingDeque<u64>.slot(17, cap: 16) == 1)
/// ```
proven mod al.std.concurrency.thread

/// POSIX `sysconf(3)` (`_SC_NPROCESSORS_ONLN = 58` on macOS / Apple Silicon).
@target(posix)
extern "C" {
    fun sysconf(_ name: i32) -> i64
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
        requires workers >= 2 && workers <= 256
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
