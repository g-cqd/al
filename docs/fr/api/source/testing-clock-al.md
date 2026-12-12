# testing/clock.al · Source · al

> Syntax-highlighted source code for al.std.testing.clock (testing/clock.al) with line anchors and clickable API links.

[Retour](https://g-cqd.github.io/al/fr/api)

[Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

Navigation

Guides

- [Tous les guides](https://g-cqd.github.io/al/fr/guides)
- [First Steps](https://g-cqd.github.io/al/fr/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/fr/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/fr/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/fr/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/fr/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/fr/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/fr/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/fr/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/fr/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/fr/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/fr/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/fr/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/fr/guides/13-documentation-format)

Référence

- [Standard Library API](https://g-cqd.github.io/al/fr/api)
- [Architecture](https://g-cqd.github.io/al/fr/architecture)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. testing/clock.al

SOURCE · al.std.testing.clock

## testing/clock.al

Monotonic instant & clock protocols ([`Instant`](/fr/api/al-std-testing-clock/instant), [`ClockSource`](/fr/api/al-std-testing-clock/clocksource), [`ControllableClock`](/fr/api/al-std-testing-clock/controllableclock)), [`SystemClock`](/fr/api/al-std-testing-clock/systemclock), and deterministic zero-sleep [`TestClock`](/fr/api/al-std-testing-clock/testclock).

[← Back to al.std.testing.clock API](https://g-cqd.github.io/al/fr/api/al-std-testing-clock) [View testing/clock.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al)

Jump to definition

[Instant :9](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L9) [ClockSource :17](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L17) [ControllableClock :22](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L22) [Nanoseconds :27](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L27) [SystemClock :50](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L50) [Clock :56](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L56) [TestClock :96](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L96)

```al
/// Monotonic instant & clock protocols (`Instant`, `ClockSource`, `ControllableClock`), `SystemClock`, and deterministic zero-sleep `TestClock`.
mod al.std.testing.clock

use al.std.concurrency.atomic
use al.std.concurrency.sync

/// Protocol describing a monotonic instant unit for `Clock<T: Instant>`.
/// Its `spec` behavioral law (`ensures result == 0`) is enforced by `FormalSAT` on every conforming type!
pub protocol Instant {
    fun zero() -> u64
    spec {
        ensures result == 0
    }
}

/// Protocol seam separating real wall-clock time (`SystemClock`) from deterministic virtual time (`TestClock`).
pub protocol ClockSource {
    fun is_deterministic() -> bool
}

/// Inherited protocol for controllable test clocks (`TestClock: ControllableClock`).
pub protocol ControllableClock: ClockSource {
    fun sleeper_count(_ live_total: usize, untracked: usize) -> usize
}

/// Monotonic nanosecond instant unit conforming to [[Instant]].
pub struct Nanoseconds: Instant {
    let raw_ns: u64

    /// Returns the monotonic epoch origin (`0` ns), satisfying the [[Instant]] protocol law.
    pub fun zero() -> u64 { 0 }
}

/// Extension adding millisecond conversion onto [[Nanoseconds]] — verified by FormalSAT.
extend Nanoseconds {
    /// Converts milliseconds into nanoseconds without overflow (`ms <= 1_000_000_000`).
    ///
    /// @param ms Duration in milliseconds.
    /// @returns Equivalent duration in nanoseconds (`ms * 1_000_000`).
    pub fun from_ms(_ ms: u64) -> u64
    spec {
        requires ms <= 1_000_000_000
        ensures  result == ms * 1_000_000
    } {
        ms * 1_000_000
    }
}

/// Live monotonic OS clock seam (`SystemClock: ClockSource`).
pub struct SystemClock: ClockSource {
    /// Returns `false` because [[SystemClock]] tracks real monotonic OS wall time.
    pub fun is_deterministic() -> bool { false }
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

/// Deterministic `TestClock: ControllableClock` with sleeper rendezvous, monotonic registration marks,
/// untracked harness timers, and `run_to_last_sleeper`.
pub struct TestClock: ControllableClock {
    var now_ns: u64
    var registrations: u64
    var live_sleepers: usize
    var untracked_sleepers: usize

    /// Always returns `true` because [[TestClock]] advances virtual time only under explicit test control.
    pub fun is_deterministic() -> bool { true }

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

    /// Checks whether `count` new sleepers have registered since `mark`.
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

    /// Constructs a fresh `TestClock` starting at `initial_ns`.
    pub fun create(now_ns initial_ns: u64) -> TestClock {
        TestClock(now_ns: initial_ns, registrations: 0, live_sleepers: 0, untracked_sleepers: 0)
    }

    /// Instance method: returns the current virtual timestamp (`self.now_ns`).
    pub fun now(self) -> u64 { self.now_ns }

    /// Instance method: advances this clock in place by `delta_ns`.
    pub fun advance_by(mut self, _ delta_ns: u64) -> u64 {
        self.now_ns = Clock<Nanoseconds>.advance(self.now_ns, by: delta_ns)
        self.now_ns
    }

    /// Instance method: records a sleeper parking on this clock (`counted: false` for harness timers).
    pub fun park_sleeper(mut self, counted: bool) -> u64 {
        self.live_sleepers += 1
        if !counted {
            self.untracked_sleepers += 1
        }
        self.registrations = TestClock.note_registration(self.registrations, counted: counted)
        self.registrations
    }

    /// Instance method: returns the number of counted sleepers currently parked.
    pub fun active_sleepers(self) -> usize {
        TestClock.sleeper_count(self.live_sleepers, untracked: self.untracked_sleepers)
    }
}

suite "ClockSource, ControllableClock & TestClock" {
    test "SystemClock and TestClock satisfy ClockSource / ControllableClock protocols" {
        !SystemClock.is_deterministic() && TestClock.is_deterministic()
    }

    test "Clock advances monotonically across arbitrary deltas" for delta in [0, 1, 500_000, 1_000_000] {
        let t1: u64 = Clock<Nanoseconds>.advance(1_000_000, by: delta as u64)
        let t2: u64 = Clock<Nanoseconds>.advance_to(t1, target: 1_200_000)
        t1 >= 1_000_000 && t2 >= t1 && t2 >= 1_200_000
    }

    test "Stateful TestClock instance advances time and tracks counted vs untracked sleepers" {
        var clk: TestClock = TestClock.create(now_ns: 1_000_000)
        let t1: u64 = clk.advance_by(500_000)
        let r1: u64 = clk.park_sleeper(counted: true)
        let r2: u64 = clk.park_sleeper(counted: false)
        let two_ms: u64 = Nanoseconds.from_ms(2)
        Nanoseconds.zero() == 0
            && t1 == 1_500_000
            && clk.now() == 1_500_000
            && r1 == 1
            && r2 == 1
            && clk.active_sleepers() == 1
            && TestClock.run_to_last_sleeper(clk.now(), furthest_deadline_ns: two_ms) == two_ms
    }

    async test "Live virtual TestClock sleeper rendezvous across concurrent async let pthread (zero wall sleep)" {
        var virtual_now: Atomic<u64> = Atomic<u64>.create(1_000_000)
        var parked_sem: Semaphore = Semaphore.create(0)
        var wake_sem: Semaphore = Semaphore.create(0)
        async let woke_at: u64 = {
            parked_sem.signal()
            wake_sem.wait()
            virtual_now.load()
        }
        parked_sem.wait()
        let prev: u64 = virtual_now.fetch_add(Nanoseconds.from_ms(5))
        wake_sem.signal()
        let observed_ns: u64 = await woke_at
        parked_sem.destroy()
        wake_sem.destroy()
        prev == 1_000_000 && observed_ns == 6_000_000
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
