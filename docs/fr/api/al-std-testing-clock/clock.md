# Clock · al.std.testing.clock · al

> Generic clock operations parameterized by an Instant unit (Clock<Nanoseconds>). — struct in al.std.testing.clock.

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

1. [advance](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#advance)
2. [advance_to](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#advance-to)
3. [deadline_reached](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#deadline-reached)
4. [remaining](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#remaining)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock) / Clock

STRUCT · al.std.testing.clock

## Clock

[testing/clock.al:56](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L56) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L56)

```al
pub struct Clock<T: Instant>
```

Generic clock operations parameterized by an [`Instant`](/fr/api/al-std-testing-clock/instant) unit (`Clock<Nanoseconds>`).

Fields

`var now_ns: u64`

Methods (4)

[advance](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#advance)

Advances a monotonic timestamp by `delta_ns` with saturating overflow protection.

[advance_to](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#advance-to)

Advances to `target_ns` if `target_ns > now_ns`; never rewinds time.

[deadline_reached](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#deadline-reached)

Returns `true` when `now_ns` has reached or passed `deadline_ns`.

[remaining](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#remaining)

Returns remaining nanoseconds until `deadline_ns` (`0` if already expired).

## [advance](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#advance)

1 ensures FormalSAT PROVEN (1)

[L60](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L60) [GitHub L60](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L60)

```al
pub fun advance(_ now_ns: u64, by delta_ns: u64) -> u64
```

Advances a monotonic timestamp by `delta_ns` with saturating overflow protection.

## [advance_to](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#advance-to)

2 ensures FormalSAT PROVEN (2)

[L68](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L68) [GitHub L68](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L68)

```al
pub fun advance_to(_ now_ns: u64, target target_ns: u64) -> u64
```

Advances to `target_ns` if `target_ns > now_ns`; never rewinds time.

## [deadline_reached](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#deadline-reached)

1 ensures FormalSAT PROVEN (1)

[L77](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L77) [GitHub L77](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L77)

```al
pub fun deadline_reached(_ now_ns: u64, deadline deadline_ns: u64) -> bool
```

Returns `true` when `now_ns` has reached or passed `deadline_ns`.

## [remaining](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#remaining)

2 ensures FormalSAT PROVEN (3)

[L85](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L85) [GitHub L85](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L85)

```al
pub fun remaining(_ now_ns: u64, until deadline_ns: u64) -> u64
```

Returns remaining nanoseconds until `deadline_ns` (`0` if already expired).

[Previous in al.std.testing.clock SystemClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/systemclock) [Next in al.std.testing.clock TestClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/testclock)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [advance](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#advance)
2. [advance_to](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#advance-to)
3. [deadline_reached](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#deadline-reached)
4. [remaining](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/clock#remaining)
