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

1. [RandomSource](https://g-cqd.github.io/al/fr/api/al-std-testing-property#randomsource)
2. [SplitMix64](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64)
3. [SplitMix64.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-is-deterministic)
4. [SplitMix64.step](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-step)
5. [SplitMix64.mix](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-mix)
6. [SplitMix64.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-sample-masked)
7. [SplitMix64.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-create)
8. [SplitMix64.next](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-next)
9. [FixedRandom](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom)
10. [FixedRandom.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-is-deterministic)
11. [FixedRandom.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-create)
12. [FixedRandom.draw](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-draw)
13. [FixedRandom.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-sample-masked)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.property

TESTING · safe · 13 SYMBOLS · 10 VERIFIED

## al.std.testing.property

Deterministic property-testing randomness ([`RandomSource`](#randomsource), [`SplitMix64`](#splitmix64), and [`FixedRandom`](#fixedrandom)) with `FormalSAT`-proven range bounds.

Source [testing/property.al](https://g-cqd.github.io/al/fr/api/source/testing-property-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al)

Topics

Protocols & Sessions

[RandomSource](https://g-cqd.github.io/al/fr/api/al-std-testing-property#randomsource)

Protocol seam for randomness (`SplitMix64` for seeded property testing, `FixedRandom` for deterministic boundary-case test doubles).

Structures

[SplitMix64](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64)

Deterministic SplitMix64 generator & unbiased range projection for property tests.

[FixedRandom](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom)

Deterministic constant-value test double implementing `RandomSource` for exact boundary tests.

## [RandomSource](https://g-cqd.github.io/al/fr/api/al-std-testing-property#randomsource)

protocol

[testing/property.al:6](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L6) [GitHub L6](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L6)

```al
pub protocol RandomSource
```

Protocol seam for randomness ([`SplitMix64`](#splitmix64) for seeded property testing, [`FixedRandom`](#fixedrandom) for deterministic boundary-case test doubles).

Protocol Requirements

`pub fun is_deterministic() -> bool`

`pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32`

## [SplitMix64](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64)

struct

[testing/property.al:16](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L16) [GitHub L16](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L16)

```al
pub struct SplitMix64: RandomSource
```

Deterministic SplitMix64 generator & unbiased range projection for property tests.

Fields

`var state: u64`

Methods

### [SplitMix64.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-is-deterministic)

method FormalSAT VERIFIED

[testing/property.al:20](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L20) [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L20)

```al
pub fun is_deterministic() -> bool
```

Always returns `true` because [`SplitMix64`](#splitmix64) is strictly seed-reproducible.

### [SplitMix64.step](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-step)

method FormalSAT VERIFIED

[testing/property.al:26](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L26) [GitHub L26](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L26)

```al
pub fun step(_ state: u64) -> u64
```

Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E3779B97F4A7C15`).

**Returns:** Next internal generator state.

| Parameter | Description |
| --- | --- |
| `state` |

Current 64-bit generator state.

 |

### [SplitMix64.mix](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-mix)

method FormalSAT PROVEN (3)

[testing/property.al:34](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L34)

```al
pub fun mix(_ state: u64) -> u64
```

Finalizes a SplitMix64 state into a uniformly distributed `u64` sample.

**Returns:** Finalized 64-bit pseudorandom output.

| Parameter | Description |
| --- | --- |
| `state` |

Generator state word to avalanche.

 |

### [SplitMix64.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-sample-masked)

method 1 requires · 1 ensures FormalSAT PROVEN (4)

[testing/property.al:46](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L46) [GitHub L46](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L46)

```al
pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32
```

Projects an arbitrary `u32` sample into `[lo, lo + mask]` via branchless bit masking.

**Returns:** Value guaranteed in `[lo, lo + mask]`.

| Parameter | Description |
| --- | --- |
| `raw` |

Unbounded 32-bit random sample.

 |
| `lo` |

Inclusive lower bound (`lo <= u32.max - mask`).

 |
| `mask` |

Bitmask applied to `raw`.

 |

### [SplitMix64.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-create)

method FormalSAT VERIFIED

[testing/property.al:58](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L58) [GitHub L58](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L58)

```al
pub fun create(seed: u64) -> SplitMix64
```

Creates a stateful seeded [`SplitMix64`](#splitmix64) PRNG instance.

**Returns:** Seeded [`SplitMix64`](#splitmix64) generator.

| Parameter | Description |
| --- | --- |
| `seed` |

Initial 64-bit seed value.

 |

### [SplitMix64.next](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-next)

method FormalSAT VERIFIED

[testing/property.al:65](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L65) [GitHub L65](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L65)

```al
pub fun next(mut self) -> u64
```

Advances the generator state in place and returns the next 64-bit sample.

**Returns:** Next pseudorandom `u64` value.

## [FixedRandom](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom)

struct

[testing/property.al:72](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L72) [GitHub L72](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L72)

```al
pub struct FixedRandom: RandomSource
```

Deterministic constant-value test double implementing [`RandomSource`](#randomsource) for exact boundary tests.

Fields

`let fixed_value: u64`

`var draws: u32`

Methods

### [FixedRandom.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-is-deterministic)

method FormalSAT VERIFIED

[testing/property.al:77](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L77) [GitHub L77](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L77)

```al
pub fun is_deterministic() -> bool
```

Always returns `true` because [`FixedRandom`](#fixedrandom) yields a constant fixed sequence.

### [FixedRandom.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-create)

method FormalSAT VERIFIED

[testing/property.al:83](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L83) [GitHub L83](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L83)

```al
pub fun create(_ value: u64) -> FixedRandom
```

Creates a [`FixedRandom`](#fixedrandom) double that returns `value` on every `draw()`.

**Returns:** Initialized [`FixedRandom`](#fixedrandom) with `draws == 0`.

| Parameter | Description |
| --- | --- |
| `value` |

Constant `u64` value returned by each draw.

 |

### [FixedRandom.draw](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-draw)

method FormalSAT VERIFIED

[testing/property.al:90](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L90) [GitHub L90](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L90)

```al
pub fun draw(mut self) -> u64
```

Increments the draw counter and returns `fixed_value`.

**Returns:** Configured `fixed_value`.

### [FixedRandom.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-sample-masked)

method 1 requires · 1 ensures FormalSAT PROVEN (4)

[testing/property.al:101](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L101) [GitHub L101](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L101)

```al
pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32
```

Projects `raw` into `[lo, lo + mask]` satisfying the [`RandomSource`](#randomsource) law.

**Returns:** Masked value in `[lo, lo + mask]`.

| Parameter | Description |
| --- | --- |
| `raw` |

Input 32-bit sample.

 |
| `lo` |

Inclusive lower bound.

 |
| `mask` |

Bitmask applied to `raw`.

 |

[Previous Module al.std.testing.probe](https://g-cqd.github.io/al/fr/api/al-std-testing-probe) [Next Module al.std.testing.registry](https://g-cqd.github.io/al/fr/api/al-std-testing-registry)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [RandomSource](https://g-cqd.github.io/al/fr/api/al-std-testing-property#randomsource)
2. [SplitMix64](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64)
3. [SplitMix64.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-is-deterministic)
4. [SplitMix64.step](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-step)
5. [SplitMix64.mix](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-mix)
6. [SplitMix64.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-sample-masked)
7. [SplitMix64.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-create)
8. [SplitMix64.next](https://g-cqd.github.io/al/fr/api/al-std-testing-property#splitmix64-next)
9. [FixedRandom](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom)
10. [FixedRandom.is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-is-deterministic)
11. [FixedRandom.create](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-create)
12. [FixedRandom.draw](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-draw)
13. [FixedRandom.sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property#fixedrandom-sample-masked)
