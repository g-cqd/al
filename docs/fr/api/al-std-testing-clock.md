# al.std.testing.clock · API · al

> Monotonic instant & clock protocols (Instant, ClockSource, ControllableClock), SystemClock, and deterministic zero-sleep TestClock. (25 symbols in testing/clock.al).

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

Sur cette page

1. [Instant](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#instant)
2. [ClockSource](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clocksource)
3. [ControllableClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#controllableclock)
4. [Nanoseconds](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds)
5. [Nanoseconds.zero](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds-zero)
6. [Nanoseconds.from_ms](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds-from-ms)
7. [SystemClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock)
8. [SystemClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock-is-deterministic)
9. [Clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock)
10. [Clock.advance](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance)
11. [Clock.advance_to](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance-to)
12. [Clock.deadline_reached](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-deadline-reached)
13. [Clock.remaining](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-remaining)
14. [TestClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock)
15. [TestClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-is-deterministic)
16. [TestClock.note_registration](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-note-registration)
17. [TestClock.sleeper_count](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-sleeper-count)
18. [TestClock.rendezvous_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-rendezvous-met)
19. [TestClock.registrations_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-registrations-met)
20. [TestClock.run_to_last_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-run-to-last-sleeper)
21. [TestClock.create](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-create)
22. [TestClock.now](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-now)
23. [TestClock.advance_by](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-advance-by)
24. [TestClock.park_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-park-sleeper)
25. [TestClock.active_sleepers](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-active-sleepers)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.clock

TESTING · safe · 25 SYMBOLS · 18 VERIFIED

## al.std.testing.clock

Monotonic instant & clock protocols ([`Instant`](#instant), [`ClockSource`](#clocksource), [`ControllableClock`](#controllableclock)), [`SystemClock`](#systemclock), and deterministic zero-sleep [`TestClock`](#testclock).

Source [testing/clock.al](https://g-cqd.github.io/al/fr/api/source/testing-clock-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al)· Imports [al.std.concurrency.atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic) [al.std.concurrency.sync](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync)

Topics

Protocols & Sessions

[Instant](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#instant)

Protocol describing a monotonic instant unit for `Clock\<T: Instant>`. Its `spec` behavioral law (`ensures result == 0`) is enforced by `FormalSAT` on every conforming type!

[ClockSource](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clocksource)

Protocol seam separating real wall-clock time (`SystemClock`) from deterministic virtual time (`TestClock`).

[ControllableClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#controllableclock)

Inherited protocol for controllable test clocks (`TestClock: ControllableClock`).

Structures

[Nanoseconds](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds)

Monotonic nanosecond instant unit conforming to `Instant`.

[SystemClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock)

Live monotonic OS clock seam (`SystemClock: ClockSource`).

[Clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock)

Generic clock operations parameterized by an `Instant` unit (`Clock\<Nanoseconds>`).

[TestClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock)

Deterministic `TestClock: ControllableClock` with sleeper rendezvous, monotonic registration marks, untracked harness timers, and `run_to_last_sleeper`.

## [Instant](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#instant)

protocol

[testing/clock.al:9](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L9) [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L9)

```al
pub protocol Instant
```

Protocol describing a monotonic instant unit for `Clock<T: Instant>`. Its `spec` behavioral law (`ensures result == 0`) is enforced by `FormalSAT` on every conforming type!

Protocol Requirements

`pub fun zero() -> u64`

## [ClockSource](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clocksource)

protocol

[testing/clock.al:17](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L17) [GitHub L17](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L17)

```al
pub protocol ClockSource
```

Protocol seam separating real wall-clock time ([`SystemClock`](#systemclock)) from deterministic virtual time ([`TestClock`](#testclock)).

Protocol Requirements

`pub fun is_deterministic() -> bool`

## [ControllableClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#controllableclock)

protocol

[testing/clock.al:22](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L22) [GitHub L22](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L22)

```al
pub protocol ControllableClock: ClockSource
```

Inherited protocol for controllable test clocks (`TestClock: ControllableClock`).

Protocol Requirements

`pub fun sleeper_count(_ live_total: usize, untracked: usize) -> usize`

## [Nanoseconds](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds)

struct

[testing/clock.al:27](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L27) [GitHub L27](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L27)

```al
pub struct Nanoseconds: Instant
```

Monotonic nanosecond instant unit conforming to [`Instant`](#instant).

Fields

`let raw_ns: u64`

Methods

### [Nanoseconds.zero](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds-zero)

method FormalSAT PROVEN (1)

[testing/clock.al:31](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L31) [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L31)

```al
pub fun zero() -> u64
```

Returns the monotonic epoch origin (`0` ns), satisfying the [`Instant`](#instant) protocol law.

### [Nanoseconds.from_ms](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds-from-ms)

method 1 requires · 1 ensures FormalSAT PROVEN (2)

[testing/clock.al:40](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L40) [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L40)

```al
pub fun from_ms(_ ms: u64) -> u64
```

Converts milliseconds into nanoseconds without overflow (`ms <= 1_000_000_000`).

**Returns:** Equivalent duration in nanoseconds (`ms * 1_000_000`).

| Parameter | Description |
| --- | --- |
| `ms` |

Duration in milliseconds.

 |

## [SystemClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock)

struct

[testing/clock.al:50](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L50) [GitHub L50](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L50)

```al
pub struct SystemClock: ClockSource
```

Live monotonic OS clock seam (`SystemClock: ClockSource`).

Methods

### [SystemClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock-is-deterministic)

method FormalSAT VERIFIED

[testing/clock.al:52](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L52) [GitHub L52](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L52)

```al
pub fun is_deterministic() -> bool
```

Returns `false` because [`SystemClock`](#systemclock) tracks real monotonic OS wall time.

## [Clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock)

struct

[testing/clock.al:56](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L56) [GitHub L56](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L56)

```al
pub struct Clock<T: Instant>
```

Generic clock operations parameterized by an [`Instant`](#instant) unit (`Clock<Nanoseconds>`).

Fields

`var now_ns: u64`

Methods

### [Clock.advance](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance)

method 1 ensures FormalSAT PROVEN (1)

[testing/clock.al:60](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L60) [GitHub L60](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L60)

```al
pub fun advance(_ now_ns: u64, by delta_ns: u64) -> u64
```

Advances a monotonic timestamp by `delta_ns` with saturating overflow protection.

### [Clock.advance_to](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance-to)

method 2 ensures FormalSAT PROVEN (2)

[testing/clock.al:68](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L68) [GitHub L68](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L68)

```al
pub fun advance_to(_ now_ns: u64, target target_ns: u64) -> u64
```

Advances to `target_ns` if `target_ns > now_ns`; never rewinds time.

### [Clock.deadline_reached](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-deadline-reached)

method 1 ensures FormalSAT PROVEN (1)

[testing/clock.al:77](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L77) [GitHub L77](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L77)

```al
pub fun deadline_reached(_ now_ns: u64, deadline deadline_ns: u64) -> bool
```

Returns `true` when `now_ns` has reached or passed `deadline_ns`.

### [Clock.remaining](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-remaining)

method 2 ensures FormalSAT PROVEN (3)

[testing/clock.al:85](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L85) [GitHub L85](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L85)

```al
pub fun remaining(_ now_ns: u64, until deadline_ns: u64) -> u64
```

Returns remaining nanoseconds until `deadline_ns` (`0` if already expired).

## [TestClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock)

struct

[testing/clock.al:96](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L96) [GitHub L96](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L96)

```al
pub struct TestClock: ControllableClock
```

Deterministic `TestClock: ControllableClock` with sleeper rendezvous, monotonic registration marks, untracked harness timers, and `run_to_last_sleeper`.

Fields

`var now_ns: u64`

`var registrations: u64`

`var live_sleepers: usize`

`var untracked_sleepers: usize`

Methods

### [TestClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-is-deterministic)

method FormalSAT VERIFIED

[testing/clock.al:103](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L103) [GitHub L103](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L103)

```al
pub fun is_deterministic() -> bool
```

Always returns `true` because [`TestClock`](#testclock) advances virtual time only under explicit test control.

### [TestClock.note_registration](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-note-registration)

method 1 ensures FormalSAT PROVEN (1)

[testing/clock.al:106](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L106) [GitHub L106](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L106)

```al
pub fun note_registration(_ registrations: u64, counted: bool) -> u64
```

Records a sleeper registration; untracked harness timeouts do not increment `registrations`.

### [TestClock.sleeper_count](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-sleeper-count)

method 1 requires · 1 ensures FormalSAT PROVEN (2)

[testing/clock.al:114](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L114) [GitHub L114](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L114)

```al
pub fun sleeper_count(_ live_total: usize, untracked: usize) -> usize
```

Returns counted sleepers currently parked (excluding untracked harness timers).

### [TestClock.rendezvous_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-rendezvous-met)

method 1 ensures FormalSAT PROVEN (1)

[testing/clock.al:123](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L123) [GitHub L123](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L123)

```al
pub fun rendezvous_met(_ live_sleepers: usize, at_least target: usize) -> bool
```

Checks whether a live sleeper rendezvous (`wait_for_sleepers(at_least:)`) is satisfied.

### [TestClock.registrations_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-registrations-met)

method 1 requires · 1 ensures FormalSAT PROVEN (2)

[testing/clock.al:131](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L131) [GitHub L131](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L131)

```al
pub fun registrations_met(_ current: u64, after mark: u64, count: u64) -> bool
```

Checks whether `count` new sleepers have registered since `mark`.

### [TestClock.run_to_last_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-run-to-last-sleeper)

method 2 ensures FormalSAT PROVEN (2)

[testing/clock.al:140](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L140) [GitHub L140](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L140)

```al
pub fun run_to_last_sleeper(_ now_ns: u64, furthest_deadline_ns: u64) -> u64
```

Advances `now_ns` to `max_deadline_ns` for `run_to_last_sleeper()`, never rewinding.

### [TestClock.create](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-create)

method FormalSAT VERIFIED

[testing/clock.al:149](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L149) [GitHub L149](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L149)

```al
pub fun create(now_ns initial_ns: u64) -> TestClock
```

Constructs a fresh [`TestClock`](#testclock) starting at `initial_ns`.

### [TestClock.now](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-now)

method FormalSAT VERIFIED

[testing/clock.al:154](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L154) [GitHub L154](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L154)

```al
pub fun now(self) -> u64
```

Instance method: returns the current virtual timestamp (`self.now_ns`).

### [TestClock.advance_by](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-advance-by)

method FormalSAT VERIFIED

[testing/clock.al:157](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L157) [GitHub L157](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L157)

```al
pub fun advance_by(mut self, _ delta_ns: u64) -> u64
```

Instance method: advances this clock in place by `delta_ns`.

### [TestClock.park_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-park-sleeper)

method FormalSAT VERIFIED

[testing/clock.al:163](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L163) [GitHub L163](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L163)

```al
pub fun park_sleeper(mut self, counted: bool) -> u64
```

Instance method: records a sleeper parking on this clock (`counted: false` for harness timers).

### [TestClock.active_sleepers](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-active-sleepers)

method FormalSAT VERIFIED

[testing/clock.al:173](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L173) [GitHub L173](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L173)

```al
pub fun active_sleepers(self) -> usize
```

Instance method: returns the number of counted sleepers currently parked.

[Previous Module al.std.testing.assert](https://g-cqd.github.io/al/fr/api/al-std-testing-assert) [Next Module al.std.testing.probe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Instant](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#instant)
2. [ClockSource](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clocksource)
3. [ControllableClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#controllableclock)
4. [Nanoseconds](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds)
5. [Nanoseconds.zero](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds-zero)
6. [Nanoseconds.from_ms](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#nanoseconds-from-ms)
7. [SystemClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock)
8. [SystemClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#systemclock-is-deterministic)
9. [Clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock)
10. [Clock.advance](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance)
11. [Clock.advance_to](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-advance-to)
12. [Clock.deadline_reached](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-deadline-reached)
13. [Clock.remaining](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#clock-remaining)
14. [TestClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock)
15. [TestClock.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-is-deterministic)
16. [TestClock.note_registration](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-note-registration)
17. [TestClock.sleeper_count](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-sleeper-count)
18. [TestClock.rendezvous_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-rendezvous-met)
19. [TestClock.registrations_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-registrations-met)
20. [TestClock.run_to_last_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-run-to-last-sleeper)
21. [TestClock.create](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-create)
22. [TestClock.now](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-now)
23. [TestClock.advance_by](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-advance-by)
24. [TestClock.park_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-park-sleeper)
25. [TestClock.active_sleepers](https://g-cqd.github.io/al/fr/api/al-std-testing-clock#testclock-active-sleepers)
