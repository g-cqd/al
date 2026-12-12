# al.std.testing.property · API · al

> Deterministic property-testing randomness (RandomSource, SplitMix64, and FixedRandom) with FormalSAT-proven range bounds. (13 symbols in testing/property.al).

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

1. [Protocols & Sessions](https://g-cqd.github.io/al/fr/api/al-std-testing-property#protocols)
2. [Structures](https://g-cqd.github.io/al/fr/api/al-std-testing-property#structures)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.property

TESTING · safe · 3 TYPES · 13 SYMBOLS

## al.std.testing.property

Deterministic property-testing randomness ([`RandomSource`](/fr/api/al-std-testing-property/randomsource), [`SplitMix64`](/fr/api/al-std-testing-property/splitmix64), and [`FixedRandom`](/fr/api/al-std-testing-property/fixedrandom)) with `FormalSAT`-proven range bounds.

Source [testing/property.al](https://g-cqd.github.io/al/fr/api/source/testing-property-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al)

## Protocols & Sessions

[RandomSourceprotocol](https://g-cqd.github.io/al/fr/api/al-std-testing-property/randomsource)

Protocol seam for randomness (`SplitMix64` for seeded property testing, `FixedRandom` for deterministic boundary-case test doubles).

## Structures

[SplitMix64struct 6](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64)

Deterministic SplitMix64 generator & unbiased range projection for property tests.

[FixedRandomstruct 4](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom)

Deterministic constant-value test double implementing `RandomSource` for exact boundary tests.

[Previous Module al.std.testing.probe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe) [Next Module al.std.testing.registry](https://g-cqd.github.io/al/fr/api/al-std-testing-registry)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Protocols & Sessions](https://g-cqd.github.io/al/fr/api/al-std-testing-property#protocols)
2. [Structures](https://g-cqd.github.io/al/fr/api/al-std-testing-property#structures)
