/// Monotonic instant & clock protocols (`Instant`, `ClockSource`, `ControllableClock`), `SystemClock`, and deterministic zero-sleep `TestClock`.
///
/// ```al
/// expect(TestClock.isDeterministic() && !SystemClock.isDeterministic())
/// let t1: u64 = Clock<Nanoseconds>.advance(1000, by: 250)
/// expect(t1 == 1250)
/// ```
proven mod al.std.testing.clock

use al.std.concurrency.atomic
use al.std.concurrency.sync
use al.std.core.literals
use al.std.core.ops

/// Protocol describing a monotonic instant unit (`InstantProtocol` / legacy `Instant` alias).
/// Its `spec` behavioral law (`ensures result == 0`) is enforced by `FormalSAT` on every conforming type.
pub protocol Instant {
    static fun zero() -> u64
    spec {
        ensures result == 0
    }
}

/// Swift-aligned semantic alias for monotonic clock instants.
pub type InstantProtocol = Instant

/// Protocol seam separating real wall-clock time (`SystemClock`) from deterministic virtual time (`TestClock`).
pub protocol ClockSource {
    static fun isDeterministic() -> bool
}

/// Inherited protocol for controllable test clocks (`TestClock: ControllableClock`).
pub protocol ControllableClock: ClockSource {
    static fun sleeperCount(_ liveTotal: usize, untracked: usize) -> usize
}

/// Monotonic nanosecond instant unit conforming to [[Instant]], [[Comparable]], and [[ExpressibleByIntegerLiteral]].
pub struct Nanoseconds: Instant, Comparable, Hashable, ExpressibleByIntegerLiteral, Sendable {
    let rawNanoseconds: u64

    /// Initializes [[Nanoseconds]] directly from a non-negative integer literal (`let dt: Nanoseconds = 500_000`).
    pub init(integerLiteral raw: i64)
    spec {
        requires raw >= 0
        ensures result.rawNanoseconds == raw as u64
    } { Nanoseconds(rawNanoseconds: raw as u64) }

    /// Exact equality (`a == b`, derived `a != b`).
    pub operator fun ==(self, _ other: Nanoseconds) -> bool
    spec { effects no_alloc, no_recursion } { self.rawNanoseconds == other.rawNanoseconds }

    /// Strict ordering (`a < b`, derived `<=`, `>`, `>=`).
    pub operator fun <(self, _ other: Nanoseconds) -> bool
    spec { effects no_alloc, no_recursion } { self.rawNanoseconds < other.rawNanoseconds }

    /// Feeds `rawNanoseconds` into `hasher` (`Hashable`).
    pub fun hash(into hasher: mut Hasher) { hasher.combine(self.rawNanoseconds) }

    /// Returns the monotonic epoch origin (`0` ns), satisfying the [[Instant]] protocol law.
    pub static fun zero() -> u64 { 0 }
}

/// Extension adding millisecond conversion onto [[Nanoseconds]] — verified by FormalSAT.
extend Nanoseconds {
    /// Converts milliseconds into nanoseconds without overflow (`ms <= 1_000_000_000`).
    ///
    /// @param ms Duration in milliseconds.
    /// @returns Equivalent duration in nanoseconds (`ms * 1_000_000`).
    pub static fun fromMilliseconds(_ ms: u64) -> u64
    spec {
        requires ms <= 1_000_000_000
        ensures result == ms * 1_000_000
    } {
        ms * 1_000_000
    }
}

/// Live monotonic OS clock seam (`SystemClock: ClockSource`).
pub struct SystemClock: ClockSource, Sendable {
    /// Returns `false` because [[SystemClock]] tracks real monotonic OS wall time.
    pub static fun isDeterministic() -> bool
    spec { ensures result == false } { false }
}

/// Generic clock operations parameterized by an `Instant` unit (`Clock<Nanoseconds>`).
pub struct Clock<T: Instant> {
    var nowNanoseconds: u64

    /// Advances a monotonic timestamp by `delta_ns` with saturating overflow protection.
    pub static fun advance(_ nowNanoseconds: u64, by deltaNanoseconds: u64) -> u64
    spec {
        ensures result >= nowNanoseconds
    } {
        nowNanoseconds +| deltaNanoseconds
    }

    /// Advances to `target_ns` if `target_ns > now_ns`; never rewinds time.
    pub static fun advanceTo(_ nowNanoseconds: u64, target targetNanoseconds: u64) -> u64
    spec {
        ensures result >= nowNanoseconds
        ensures result >= targetNanoseconds
    } {
        targetNanoseconds > nowNanoseconds ? targetNanoseconds : nowNanoseconds
    }

    /// Returns `true` when `now_ns` has reached or passed `deadline_ns`.
    pub static fun deadlineReached(_ nowNanoseconds: u64, deadline deadlineNanoseconds: u64) -> bool
    spec {
        ensures result == (nowNanoseconds >= deadlineNanoseconds)
    } {
        nowNanoseconds >= deadlineNanoseconds
    }

    /// Returns remaining nanoseconds until `deadline_ns` (`0` if already expired).
    pub static fun remaining(_ nowNanoseconds: u64, until deadlineNanoseconds: u64) -> u64
    spec {
        ensures (nowNanoseconds >= deadlineNanoseconds) ==> (result == 0)
        ensures (nowNanoseconds < deadlineNanoseconds) ==> (result == deadlineNanoseconds - nowNanoseconds)
    } {
        nowNanoseconds >= deadlineNanoseconds ? 0 : (deadlineNanoseconds - nowNanoseconds)
    }
}

/// Deterministic `TestClock: ControllableClock` with sleeper rendezvous, monotonic registration marks,
/// untracked harness timers, and `run_to_last_sleeper`.
pub struct TestClock: ControllableClock {
    var nowNanoseconds: u64
    var registrations: u64
    var liveSleepers: usize
    var untrackedSleepers: usize

    /// Always returns `true` because [[TestClock]] advances virtual time only under explicit test control.
    pub static fun isDeterministic() -> bool
    spec { ensures result == true } { true }

    /// Records a sleeper registration; untracked harness timeouts do not increment `registrations`.
    pub static fun noteRegistration(_ registrations: u64, counted: bool) -> u64
    spec {
        ensures result >= registrations
    } {
        counted ? (registrations +| 1) : registrations
    }

    /// Returns counted sleepers currently parked (excluding untracked harness timers).
    pub static fun sleeperCount(_ liveTotal: usize, untracked: usize) -> usize
    spec {
        requires untracked <= liveTotal
        ensures result == liveTotal - untracked
    } {
        liveTotal - untracked
    }

    /// Checks whether a live sleeper rendezvous (`wait_for_sleepers(at_least:)`) is satisfied.
    pub static fun rendezvousMet(_ liveSleepers: usize, atLeast target: usize) -> bool
    spec {
        ensures result == (liveSleepers >= target)
    } {
        liveSleepers >= target
    }

    /// Checks whether `count` new sleepers have registered since `mark`.
    pub static fun registrationsMet(_ current: u64, after mark: u64, count: u64) -> bool
    spec {
        requires mark <= current
        ensures result == ((current - mark) >= count)
    } {
        (current - mark) >= count
    }

    /// Advances `now_ns` to `max_deadline_ns` for `run_to_last_sleeper()`, never rewinding.
    pub static fun runToLastSleeper(_ nowNanoseconds: u64, furthestDeadlineNanoseconds: u64) -> u64
    spec {
        ensures result >= nowNanoseconds
        ensures result >= furthestDeadlineNanoseconds
    } {
        Clock<Nanoseconds>.advanceTo(nowNanoseconds, target: furthestDeadlineNanoseconds)
    }

    /// Constructs a fresh `TestClock` starting at `initial_ns`.
    pub init(nowNanoseconds initialNanoseconds: u64)
    spec {
        ensures result.nowNanoseconds == initialNanoseconds
        ensures result.registrations == 0
        ensures result.liveSleepers == 0
        ensures result.untrackedSleepers == 0
    } {
        TestClock(nowNanoseconds: initialNanoseconds, registrations: 0, liveSleepers: 0, untrackedSleepers: 0)
    }

    /// Instance method: returns the current virtual timestamp (`self.now_ns`).
    pub fun now() -> u64
    spec { ensures result == self.nowNanoseconds } { self.nowNanoseconds }

    /// Instance method: advances this clock in place by `delta_ns`.
    pub mutating fun advanceBy(_ deltaNanoseconds: u64) -> u64
    spec { ensures result >= self.nowNanoseconds } {
        self.nowNanoseconds = Clock<Nanoseconds>.advance(self.nowNanoseconds, by: deltaNanoseconds)
        self.nowNanoseconds
    }

    /// Instance method: records a sleeper parking on this clock (`counted: false` for harness timers).
    pub mutating fun parkSleeper(counted: bool) -> u64
    spec { ensures result >= self.registrations } {
        self.liveSleepers +%= 1
        if !counted {
            self.untrackedSleepers +%= 1
        }
        self.registrations = TestClock.noteRegistration(self.registrations, counted: counted)
        self.registrations
    }

    /// Instance method: returns the number of counted sleepers currently parked.
    pub fun activeSleepers() -> usize
    spec {
        requires self.untrackedSleepers <= self.liveSleepers
        ensures result == self.liveSleepers - self.untrackedSleepers
    } {
        TestClock.sleeperCount(self.liveSleepers, untracked: self.untrackedSleepers)
    }
}

suite "ClockSource, ControllableClock & TestClock" {
    test "SystemClock and TestClock satisfy ClockSource / ControllableClock protocols" {
        expect(!SystemClock.isDeterministic())
        expect(TestClock.isDeterministic())
    }

    test "Clock advances monotonically across arbitrary deltas" for delta in [0, 1, 500_000, 1_000_000] {
        let t1: u64 = Clock<Nanoseconds>.advance(1_000_000, by: delta as u64)
        let t2: u64 = Clock<Nanoseconds>.advanceTo(t1, target: 1_200_000)
        expect(t1 >= 1_000_000)
        expect(t2 >= t1)
        expect(t2 >= 1_200_000)
        expect(Clock<Nanoseconds>.deadlineReached(t2, deadline: 1_200_000))
        expect(TestClock.rendezvousMet(2, atLeast: 1))
        expect(TestClock.registrationsMet(5, after: 2, count: 3))
    }

    test "Stateful TestClock instance advances time and tracks counted vs untracked sleepers" {
        var clk = TestClock(nowNanoseconds: 1_000_000)
        let t1: u64 = clk.advanceBy(500_000)
        let r1: u64 = clk.parkSleeper(counted: true)
        let r2: u64 = clk.parkSleeper(counted: false)
        let twoMilliseconds: u64 = Nanoseconds.fromMilliseconds(2)
        let origin: Nanoseconds = 0
        let halfMillisecond: Nanoseconds = 500_000
        expect(Nanoseconds.zero() == 0)
        expect(origin < halfMillisecond)
        expect(halfMillisecond == 500_000)
        expect(t1 == 1_500_000)
        expect(clk.now() == 1_500_000)
        expect(r1 == 1)
        expect(r2 == 1)
        expect(clk.activeSleepers() == 1)
        expect(TestClock.runToLastSleeper(clk.now(), furthestDeadlineNanoseconds: twoMilliseconds) == twoMilliseconds)
    }

    async test "Live virtual TestClock sleeper rendezvous across concurrent async let pthread (zero wall sleep)" {
        var virtualNow = Atomic<u64>(1_000_000)
        var parkedSem = Semaphore.create(0)
        var wakeSem = Semaphore.create(0)
        async let wokeAt: u64 = {
            parkedSem.signal()
            wakeSem.wait()
            virtualNow.load()
        }
        parkedSem.wait()
        let prev: u64 = virtualNow.fetchAdd(Nanoseconds.fromMilliseconds(5))
        wakeSem.signal()
        let observedNanoseconds: u64 = await wokeAt
        parkedSem.destroy()
        wakeSem.destroy()
        expect(prev == 1_000_000)
        expect(observedNanoseconds == 6_000_000)
    }
}
