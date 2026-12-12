mod al.std.testing.clock

/// Deterministic virtual clock for testing timeouts, retries, and actor deadlines
/// without flaky wall-clock sleeps (inspired by Swift `TestClock` & Kotlin `TestCoroutineScheduler`).

/// Advances a monotonic nanosecond clock by `delta_ns` with saturating overflow protection.
///
/// Verified by FormalSAT: time is strictly non-decreasing (`result >= now_ns`).
pub fun clock_advance(_ now_ns: u64, by delta_ns: u64) -> u64
spec {
    ensures result >= now_ns
} {
    now_ns +| delta_ns
}

/// Advances the clock to `target_ns` if `target_ns > now_ns`; never rewinds time.
///
/// Verified by FormalSAT: `result >= now_ns && result >= target_ns`.
pub fun clock_advance_to(_ now_ns: u64, target target_ns: u64) -> u64
spec {
    ensures result >= now_ns
    ensures result >= target_ns
} {
    target_ns > now_ns ? target_ns : now_ns
}

/// Returns `true` when `now_ns` has reached or passed `deadline_ns`.
pub fun deadline_reached(_ now_ns: u64, deadline deadline_ns: u64) -> bool
spec {
    ensures result == (now_ns >= deadline_ns)
} {
    now_ns >= deadline_ns
}

/// Returns remaining nanoseconds until `deadline_ns` (`0` if already expired).
///
/// Verified by FormalSAT: never underflows and equals `0` iff `now_ns >= deadline_ns`.
pub fun remaining_ns(_ now_ns: u64, until deadline_ns: u64) -> u64
spec {
    ensures (now_ns >= deadline_ns) ==> (result == 0)
    ensures (now_ns < deadline_ns) ==> (result == deadline_ns - now_ns)
} {
    now_ns >= deadline_ns ? 0 : (deadline_ns - now_ns)
}

test "VirtualClock advances monotonically and computes exact deadlines" {
    let t0: u64 = 1_000_000
    let t1: u64 = clock_advance(t0, by: 500_000)
    let t2: u64 = clock_advance_to(t1, target: 1_200_000) // never rewinds!
    t1 == 1_500_000
        && t2 == 1_500_000
        && !deadline_reached(t1, deadline: 2_000_000)
        && remaining_ns(t1, until: 2_000_000) == 500_000
        && deadline_reached(clock_advance(t1, by: 500_000), deadline: 2_000_000)
        && remaining_ns(2_500_000, until: 2_000_000) == 0
}
