# al.std.testing.clock · API · al

> Monotonic instant & clock protocols (Instant, ClockSource, ControllableClock), SystemClock, and deterministic zero-sleep TestClock. (25 symbols in testing/clock.al).

[Back](https://g-cqd.github.io/al/api)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

On this page

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-testing-clock#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-testing-clock#structures)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.testing.clock

TESTING · safe · 7 TYPES · 25 SYMBOLS

## al.std.testing.clock

Monotonic instant & clock protocols ([`Instant`](/api/al-std-testing-clock/instant), [`ClockSource`](/api/al-std-testing-clock/clocksource), [`ControllableClock`](/api/al-std-testing-clock/controllableclock)), [`SystemClock`](/api/al-std-testing-clock/systemclock), and deterministic zero-sleep [`TestClock`](/api/al-std-testing-clock/testclock).

Source [testing/clock.al](https://g-cqd.github.io/al/api/source/testing-clock-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al)· Imports [al.std.concurrency.atomic](https://g-cqd.github.io/al/api/al-std-concurrency-atomic) [al.std.concurrency.sync](https://g-cqd.github.io/al/api/al-std-concurrency-sync)

## Protocols & Sessions

[Instantprotocol](https://g-cqd.github.io/al/api/al-std-testing-clock/instant)

Protocol describing a monotonic instant unit for `Clock\<T: Instant>`. Its `spec` behavioral law (`ensures result == 0`) is enforced by `FormalSAT` on every conforming type!

[ClockSourceprotocol](https://g-cqd.github.io/al/api/al-std-testing-clock/clocksource)

Protocol seam separating real wall-clock time (`SystemClock`) from deterministic virtual time (`TestClock`).

[ControllableClockprotocol](https://g-cqd.github.io/al/api/al-std-testing-clock/controllableclock)

Inherited protocol for controllable test clocks (`TestClock: ControllableClock`).

## Structures

[Nanosecondsstruct 2](https://g-cqd.github.io/al/api/al-std-testing-clock/nanoseconds)

Monotonic nanosecond instant unit conforming to `Instant`.

[SystemClockstruct 1](https://g-cqd.github.io/al/api/al-std-testing-clock/systemclock)

Live monotonic OS clock seam (`SystemClock: ClockSource`).

[Clockstruct 4](https://g-cqd.github.io/al/api/al-std-testing-clock/clock)

Generic clock operations parameterized by an `Instant` unit (`Clock\<Nanoseconds>`).

[TestClockstruct 11](https://g-cqd.github.io/al/api/al-std-testing-clock/testclock)

Deterministic `TestClock: ControllableClock` with sleeper rendezvous, monotonic registration marks, untracked harness timers, and `run_to_last_sleeper`.

[Previous Module al.std.testing.assert](https://g-cqd.github.io/al/api/al-std-testing-assert) [Next Module al.std.testing.probe](https://g-cqd.github.io/al/api/al-std-testing-probe)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-testing-clock#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-testing-clock#structures)
