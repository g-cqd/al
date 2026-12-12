# al.std.testing.property · API · al

> Deterministic property-testing randomness (RandomSource, SplitMix64, and FixedRandom) with FormalSAT-proven range bounds. (13 symbols in testing/property.al).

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

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-testing-property#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-testing-property#structures)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.testing.property

TESTING · safe · 3 TYPES · 13 SYMBOLS

## al.std.testing.property

Deterministic property-testing randomness ([`RandomSource`](/api/al-std-testing-property/randomsource), [`SplitMix64`](/api/al-std-testing-property/splitmix64), and [`FixedRandom`](/api/al-std-testing-property/fixedrandom)) with `FormalSAT`-proven range bounds.

Source [testing/property.al](https://g-cqd.github.io/al/api/source/testing-property-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al)

## Protocols & Sessions

[RandomSourceprotocol](https://g-cqd.github.io/al/api/al-std-testing-property/randomsource)

Protocol seam for randomness (`SplitMix64` for seeded property testing, `FixedRandom` for deterministic boundary-case test doubles).

## Structures

[SplitMix64struct 6](https://g-cqd.github.io/al/api/al-std-testing-property/splitmix64)

Deterministic SplitMix64 generator & unbiased range projection for property tests.

[FixedRandomstruct 4](https://g-cqd.github.io/al/api/al-std-testing-property/fixedrandom)

Deterministic constant-value test double implementing `RandomSource` for exact boundary tests.

[Previous Module al.std.testing.probe](https://g-cqd.github.io/al/api/al-std-testing-probe) [Next Module al.std.testing.registry](https://g-cqd.github.io/al/api/al-std-testing-registry)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-testing-property#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-testing-property#structures)
