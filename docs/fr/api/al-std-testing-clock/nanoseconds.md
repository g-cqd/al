# Nanoseconds · al.std.testing.clock · al

> Monotonic nanosecond instant unit conforming to Instant. — struct in al.std.testing.clock.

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

1. [zero](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/nanoseconds#zero)
2. [from_ms](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/nanoseconds#from-ms)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock) / Nanoseconds

STRUCT · al.std.testing.clock

## Nanoseconds

[testing/clock.al:27](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L27) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L27)

```al
pub struct Nanoseconds: Instant
```

Monotonic nanosecond instant unit conforming to [`Instant`](/fr/api/al-std-testing-clock/instant).

Fields

`let raw_ns: u64`

Methods (2)

[zero](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/nanoseconds#zero)

Returns the monotonic epoch origin (`0` ns), satisfying the `Instant` protocol law.

[from_ms](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/nanoseconds#from-ms)

Converts milliseconds into nanoseconds without overflow (`ms \<= 1_000_000_000`).

## [zero](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/nanoseconds#zero)

 FormalSAT PROVEN (1)

[L31](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L31) [GitHub L31](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L31)

```al
pub fun zero() -> u64
```

Returns the monotonic epoch origin (`0` ns), satisfying the [`Instant`](/fr/api/al-std-testing-clock/instant) protocol law.

## [from_ms](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/nanoseconds#from-ms)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L40](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L40) [GitHub L40](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al#L40)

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

[Previous in al.std.testing.clock ControllableClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/controllableclock) [Next in al.std.testing.clock SystemClock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/systemclock)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [zero](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/nanoseconds#zero)
2. [from_ms](https://g-cqd.github.io/al/fr/api/al-std-testing-clock/nanoseconds#from-ms)
