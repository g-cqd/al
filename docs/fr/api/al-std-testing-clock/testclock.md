# TestClock · al.std.testing.clock · al

> Deterministic TestClock: ControllableClock with sleeper rendezvous, monotonic registration marks, untracked harness timers, and run_to_last_sleeper. — struct in al.std.testing.clock.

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

1. [is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#is-deterministic)
2. [note_registration](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#note-registration)
3. [sleeper_count](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#sleeper-count)
4. [rendezvous_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#rendezvous-met)
5. [registrations_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#registrations-met)
6. [run_to_last_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#run-to-last-sleeper)
7. [create](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#create)
8. [now](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#now)
9. [advance_by](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#advance-by)
10. [park_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#park-sleeper)
11. [active_sleepers](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#active-sleepers)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock) / TestClock

STRUCT · al.std.testing.clock

## TestClock

[testing/clock.al:96](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L96) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L96)

```al
pub struct TestClock: ControllableClock
```

Deterministic `TestClock: ControllableClock` with sleeper rendezvous, monotonic registration marks, untracked harness timers, and `run_to_last_sleeper`.

Fields

`var now_ns: u64`

`var registrations: u64`

`var live_sleepers: usize`

`var untracked_sleepers: usize`

Methods (11)

[is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#is-deterministic)

Always returns `true` because `TestClock` advances virtual time only under explicit test control.

[note_registration](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#note-registration)

Records a sleeper registration; untracked harness timeouts do not increment `registrations`.

[sleeper_count](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#sleeper-count)

Returns counted sleepers currently parked (excluding untracked harness timers).

[rendezvous_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#rendezvous-met)

Checks whether a live sleeper rendezvous (`wait_for_sleepers(at_least:)`) is satisfied.

[registrations_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#registrations-met)

Checks whether `count` new sleepers have registered since `mark`.

[run_to_last_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#run-to-last-sleeper)

Advances `now_ns` to `max_deadline_ns` for `run_to_last_sleeper()`, never rewinding.

[create](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#create)

Constructs a fresh `TestClock` starting at `initial_ns`.

[now](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#now)

Instance method: returns the current virtual timestamp (`self.now_ns`).

[advance_by](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#advance-by)

Instance method: advances this clock in place by `delta_ns`.

[park_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#park-sleeper)

Instance method: records a sleeper parking on this clock (`counted: false` for harness timers).

[active_sleepers](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#active-sleepers)

Instance method: returns the number of counted sleepers currently parked.

## [is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#is-deterministic)

 FormalSAT VERIFIED

[L103](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L103) [GitHub L103](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L103)

```al
pub fun is_deterministic() -> bool
```

Always returns `true` because `TestClock` advances virtual time only under explicit test control.

## [note_registration](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#note-registration)

1 ensures FormalSAT PROVEN (1)

[L106](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L106) [GitHub L106](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L106)

```al
pub fun note_registration(_ registrations: u64, counted: bool) -> u64
```

Records a sleeper registration; untracked harness timeouts do not increment `registrations`.

## [sleeper_count](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#sleeper-count)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L114](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L114) [GitHub L114](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L114)

```al
pub fun sleeper_count(_ live_total: usize, untracked: usize) -> usize
```

Returns counted sleepers currently parked (excluding untracked harness timers).

## [rendezvous_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#rendezvous-met)

1 ensures FormalSAT PROVEN (1)

[L123](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L123) [GitHub L123](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L123)

```al
pub fun rendezvous_met(_ live_sleepers: usize, at_least target: usize) -> bool
```

Checks whether a live sleeper rendezvous (`wait_for_sleepers(at_least:)`) is satisfied.

## [registrations_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#registrations-met)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L131](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L131) [GitHub L131](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L131)

```al
pub fun registrations_met(_ current: u64, after mark: u64, count: u64) -> bool
```

Checks whether `count` new sleepers have registered since `mark`.

## [run_to_last_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#run-to-last-sleeper)

2 ensures FormalSAT PROVEN (2)

[L140](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L140) [GitHub L140](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L140)

```al
pub fun run_to_last_sleeper(_ now_ns: u64, furthest_deadline_ns: u64) -> u64
```

Advances `now_ns` to `max_deadline_ns` for `run_to_last_sleeper()`, never rewinding.

## [create](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#create)

 FormalSAT VERIFIED

[L149](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L149) [GitHub L149](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L149)

```al
pub fun create(now_ns initial_ns: u64) -> TestClock
```

Constructs a fresh `TestClock` starting at `initial_ns`.

## [now](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#now)

 FormalSAT VERIFIED

[L154](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L154) [GitHub L154](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L154)

```al
pub fun now(self) -> u64
```

Instance method: returns the current virtual timestamp (`self.now_ns`).

## [advance_by](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#advance-by)

 FormalSAT VERIFIED

[L157](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L157) [GitHub L157](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L157)

```al
pub fun advance_by(mut self, _ delta_ns: u64) -> u64
```

Instance method: advances this clock in place by `delta_ns`.

## [park_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#park-sleeper)

 FormalSAT VERIFIED

[L163](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L163) [GitHub L163](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L163)

```al
pub fun park_sleeper(mut self, counted: bool) -> u64
```

Instance method: records a sleeper parking on this clock (`counted: false` for harness timers).

## [active_sleepers](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#active-sleepers)

 FormalSAT VERIFIED

[L173](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L173) [GitHub L173](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L173)

```al
pub fun active_sleepers(self) -> usize
```

Instance method: returns the number of counted sleepers currently parked.

[Previous in al.std.testing.clock Clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#is-deterministic)
2. [note_registration](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#note-registration)
3. [sleeper_count](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#sleeper-count)
4. [rendezvous_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#rendezvous-met)
5. [registrations_met](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#registrations-met)
6. [run_to_last_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#run-to-last-sleeper)
7. [create](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#create)
8. [now](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#now)
9. [advance_by](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#advance-by)
10. [park_sleeper](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#park-sleeper)
11. [active_sleepers](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock#active-sleepers)
