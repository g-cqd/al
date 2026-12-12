mod al.std.testing.clock

/// Protocol describing a monotonic instant unit for `Clock<T: Instant>`.
pub protocol Instant {
    fun zero() -> u64
}

/// Monotonic nanosecond instant unit conforming to `Instant`.
pub struct Nanoseconds: Instant {
    let raw_ns: u64

    pub fun zero() -> u64 { 0 }
}

/// Extension adding millisecond conversion onto `Nanoseconds` — verified by FormalSAT.
extend Nanoseconds {
    pub fun from_ms(_ ms: u64) -> u64
    spec {
        requires ms <= 1_000_000_000
        ensures  result == ms * 1_000_000
    } {
        ms * 1_000_000
    }
}

/// Deterministic generic virtual clock (`Clock<T: Instant>`) for testing timeouts, retries,
/// and actor deadlines without flaky wall-clock sleeps.
pub struct Clock<T: Instant> {
    var now_ns: u64

    /// Advances a monotonic nanosecond timestamp by `delta_ns` with saturating overflow protection.
    pub fun advance(_ now_ns: u64, by delta_ns: u64) -> u64
    spec {
        ensures result >= now_ns
    } {
        now_ns +| delta_ns
    }

    /// Advances to `target_ns` if `target_ns > now_ns`; never rewinds time.
    pub fun advance_to(_ now_ns: u64, target target_ns: u64) -> u64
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
    pub fun remaining(_ now_ns: u64, until deadline_ns: u64) -> u64
    spec {
        ensures (now_ns >= deadline_ns) ==> (result == 0)
        ensures (now_ns < deadline_ns) ==> (result == deadline_ns - now_ns)
    } {
        now_ns >= deadline_ns ? 0 : (deadline_ns - now_ns)
    }
}

suite "Clock<Nanoseconds> & Instant Protocol" {
    test "Clock advances monotonically across arbitrary deltas" for delta in [0, 1, 500_000, 1_000_000] {
        let t1: u64 = Clock<Nanoseconds>.advance(1_000_000, by: delta as u64)
        let t2: u64 = Clock<Nanoseconds>.advance_to(t1, target: 1_200_000)
        t1 >= 1_000_000 && t2 >= t1 && t2 >= 1_200_000
    }

    test "Nanoseconds protocol conformance and extend helper compute exact deadlines" {
        let two_ms: u64 = Nanoseconds.from_ms(2)
        Nanoseconds.zero() == 0
            && two_ms == 2_000_000
            && !Clock<Nanoseconds>.deadline_reached(1_500_000, deadline: two_ms)
            && Clock<Nanoseconds>.remaining(1_500_000, until: two_ms) == 500_000
            && Clock<Nanoseconds>.deadline_reached(two_ms, deadline: two_ms)
            && Clock<Nanoseconds>.remaining(2_500_000, until: two_ms) == 0
    }
}
