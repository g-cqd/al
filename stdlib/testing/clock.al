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

/// Generic clock operations parameterized by an `Instant` unit (`Clock<Nanoseconds>`).
pub struct Clock<T: Instant> {
    var now_ns: u64

    /// Advances a monotonic timestamp by `delta_ns` with saturating overflow protection.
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

/// Deterministic `TestClock` with sleeper rendezvous, monotonic registration marks
/// (closing the `sleep` vs `advance` race), untracked harness timeouts, and `run_to_last_sleeper`.
pub struct TestClock {
    var now_ns: u64
    var registrations: u64
    var live_sleepers: usize
    var untracked_sleepers: usize

    /// Records a sleeper registration; untracked harness timeouts do not increment `registrations`.
    pub fun note_registration(_ registrations: u64, counted: bool) -> u64
    spec {
        ensures result >= registrations
    } {
        counted ? (registrations +| 1) : registrations
    }

    /// Returns counted sleepers currently parked (excluding untracked harness timers).
    pub fun sleeper_count(_ live_total: usize, untracked: usize) -> usize
    spec {
        requires untracked <= live_total
        ensures  result == live_total - untracked
    } {
        live_total - untracked
    }

    /// Checks whether a live sleeper rendezvous (`wait_for_sleepers(at_least:)`) is satisfied.
    pub fun rendezvous_met(_ live_sleepers: usize, at_least target: usize) -> bool
    spec {
        ensures result == (live_sleepers >= target)
    } {
        live_sleepers >= target
    }

    /// Checks whether `count` new sleepers have registered since `mark` (`wait_for_sleepers(_:after:)`).
    pub fun registrations_met(_ current: u64, after mark: u64, count: u64) -> bool
    spec {
        requires mark <= current
        ensures  result == ((current - mark) >= count)
    } {
        (current - mark) >= count
    }

    /// Advances `now_ns` to `max_deadline_ns` for `run_to_last_sleeper()`, never rewinding.
    pub fun run_to_last_sleeper(_ now_ns: u64, furthest_deadline_ns: u64) -> u64
    spec {
        ensures result >= now_ns
        ensures result >= furthest_deadline_ns
    } {
        Clock<Nanoseconds>.advance_to(now_ns, target: furthest_deadline_ns)
    }
}

suite "Clock<Nanoseconds> & TestClock Rendezvous" {
    test "Clock advances monotonically across arbitrary deltas" for delta in [0, 1, 500_000, 1_000_000] {
        let t1: u64 = Clock<Nanoseconds>.advance(1_000_000, by: delta as u64)
        let t2: u64 = Clock<Nanoseconds>.advance_to(t1, target: 1_200_000)
        t1 >= 1_000_000 && t2 >= t1 && t2 >= 1_200_000
    }

    test "TestClock tracks counted registrations separately from untracked harness timers" {
        let two_ms: u64 = Nanoseconds.from_ms(2)
        let r1: u64 = TestClock.note_registration(10, counted: true)
        let r2: u64 = TestClock.note_registration(r1, counted: false)
        Nanoseconds.zero() == 0
            && r1 == 11
            && r2 == 11
            && TestClock.sleeper_count(4, untracked: 1) == 3
            && TestClock.rendezvous_met(3, at_least: 3)
            && TestClock.registrations_met(r2, after: 10, count: 1)
            && TestClock.run_to_last_sleeper(500_000, furthest_deadline_ns: two_ms) == two_ms
    }
}
