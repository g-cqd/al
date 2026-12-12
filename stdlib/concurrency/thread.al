/// OS hardware CPU topology queries (`sysconf`) and Chase-Lev work-stealing deque arithmetic.
mod al.std.concurrency.thread

/// POSIX `sysconf(3)` (`_SC_NPROCESSORS_ONLN = 58` on macOS / Apple Silicon).
native fun sysconf(_ name: i32) -> i64

/// OS hardware thread topology helpers written directly in `al` via `native` syscalls.
pub struct Thread {
    /// Darwin `sysconf(3)` selector constant `_SC_NPROCESSORS_ONLN` (`58`).
    ///
    /// @returns POSIX sysconf constant for online processor count.
    pub fun sc_nprocessors_onln() -> i32
    spec { ensures result == 58 } { 58 }

    /// Queries the live online CPU core count directly from the macOS kernel via `sysconf(3)`.
    ///
    /// @returns Number of active logical CPU cores (minimum `1`).
    /// @see WorkStealingDeque
    pub fun online_cpus() -> usize {
        let raw: i64 = sysconf(Thread.sc_nprocessors_onln())
        raw > 0 ? (raw as usize) : 1
    }
}

/// Chase-Lev work-stealing deque circular slot & victim selection arithmetic.
pub struct WorkStealingDeque<T> {
    var top: usize
    var bottom: usize

    /// Maps an unbounded deque cursor into `[0, cap)` for a power-of-two capacity `cap`.
    pub fun slot(_ index: usize, cap: usize) -> usize
    spec {
        requires cap > 0 && (cap & (cap - 1)) == 0
        ensures  result < cap
    } {
        index & (cap - 1)
    }

    /// Selects a victim worker index guaranteed never to equal `self_id`.
    pub fun steal_victim(_ self_id: u32, attempt: u32, workers: u32) -> u32
    spec {
        requires workers >= 2 && workers <= 256
        requires self_id < workers
        requires attempt >= 1 && attempt < workers
        ensures  result < workers
        ensures  result != self_id
    } {
        let sum: u32 = self_id + attempt
        sum >= workers ? (sum - workers) : sum
    }
}

suite "Thread & WorkStealingDeque" {
    test "kernel reports >= 1 online Apple Silicon CPU cores via native sysconf" {
        Thread.online_cpus() >= 1
    }

    test "WorkStealingDeque victim selection never targets self" for attempt in [1, 2, 3, 7] {
        let victim: u32 = WorkStealingDeque<u64>.steal_victim(2, attempt: attempt as u32, workers: 8)
        victim < 8 && victim != 2
    }
}
