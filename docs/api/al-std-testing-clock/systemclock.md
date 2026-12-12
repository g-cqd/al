# SystemClock · al.std.testing.clock · al

> Live monotonic OS clock seam (SystemClock: ClockSource). — struct in al.std.testing.clock.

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

1. [is_deterministic](https://g-cqd.github.io/al/api/al-std-testing-clock/systemclock#is-deterministic)

[API](https://g-cqd.github.io/al/api) / [al.std.testing.clock](https://g-cqd.github.io/al/api/al-std-testing-clock) / SystemClock

STRUCT · al.std.testing.clock

## SystemClock

[testing/clock.al:50](https://g-cqd.github.io/al/api/source/testing-clock-al#L50) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L50)

```al
pub struct SystemClock: ClockSource
```

Live monotonic OS clock seam (`SystemClock: ClockSource`).

Methods (1)

[is_deterministic](https://g-cqd.github.io/al/api/al-std-testing-clock/systemclock#is-deterministic)

Returns `false` because `SystemClock` tracks real monotonic OS wall time.

## [is_deterministic](https://g-cqd.github.io/al/api/al-std-testing-clock/systemclock#is-deterministic)

 FormalSAT VERIFIED

[L52](https://g-cqd.github.io/al/api/source/testing-clock-al#L52) [GitHub L52](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L52)

```al
pub fun is_deterministic() -> bool
```

Returns `false` because `SystemClock` tracks real monotonic OS wall time.

[Previous in al.std.testing.clock Nanoseconds](https://g-cqd.github.io/al/api/al-std-testing-clock/nanoseconds) [Next in al.std.testing.clock Clock](https://g-cqd.github.io/al/api/al-std-testing-clock/clock)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [is_deterministic](https://g-cqd.github.io/al/api/al-std-testing-clock/systemclock#is-deterministic)
