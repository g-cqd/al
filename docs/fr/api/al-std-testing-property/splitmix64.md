# SplitMix64 · al.std.testing.property · al

> Deterministic SplitMix64 generator & unbiased range projection for property tests. — struct in al.std.testing.property.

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

1. [is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#is-deterministic)
2. [step](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#step)
3. [mix](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#mix)
4. [sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#sample-masked)
5. [create](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#create)
6. [next](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#next)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.property](https://g-cqd.github.io/al/fr/api/al-std-testing-property) / SplitMix64

STRUCT · al.std.testing.property

## SplitMix64

[testing/property.al:16](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L16) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L16)

```al
pub struct SplitMix64: RandomSource
```

Deterministic SplitMix64 generator & unbiased range projection for property tests.

Fields

`var state: u64`

Methods (6)

[is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#is-deterministic)

Always returns `true` because `SplitMix64` is strictly seed-reproducible.

[step](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#step)

Advances a SplitMix64 state by one golden-ratio Weyl increment (`0x9E3779B97F4A7C15`).

[mix](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#mix)

Finalizes a SplitMix64 state into a uniformly distributed `u64` sample.

[sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#sample-masked)

Projects an arbitrary `u32` sample into `\[lo, lo + mask\]` via branchless bit masking.

[create](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#create)

Creates a stateful seeded `SplitMix64` PRNG instance.

[next](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#next)

Advances the generator state in place and returns the next 64-bit sample.

## [is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#is-deterministic)

 FormalSAT VERIFIED

[L20](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L20) [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L20)

```al
pub fun is_deterministic() -> bool
```

Always returns `true` because `SplitMix64` is strictly seed-reproducible.

## [step](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#step)

 FormalSAT VERIFIED

[L26](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L26) [GitHub L26](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L26)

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

## [mix](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#mix)

 FormalSAT PROVEN (3)

[L34](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L34)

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

## [sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#sample-masked)

1 requires · 1 ensures FormalSAT PROVEN (4)

[L46](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L46) [GitHub L46](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L46)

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

## [create](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#create)

 FormalSAT VERIFIED

[L58](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L58) [GitHub L58](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L58)

```al
pub fun create(seed: u64) -> SplitMix64
```

Creates a stateful seeded `SplitMix64` PRNG instance.

**Returns:** Seeded `SplitMix64` generator.

| Parameter | Description |
| --- | --- |
| `seed` |

Initial 64-bit seed value.

 |

## [next](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#next)

 FormalSAT VERIFIED

[L65](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L65) [GitHub L65](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L65)

```al
pub fun next(mut self) -> u64
```

Advances the generator state in place and returns the next 64-bit sample.

**Returns:** Next pseudorandom `u64` value.

[Previous in al.std.testing.property RandomSource](https://g-cqd.github.io/al/fr/api/al-std-testing-property/randomsource) [Next in al.std.testing.property FixedRandom](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#is-deterministic)
2. [step](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#step)
3. [mix](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#mix)
4. [sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#sample-masked)
5. [create](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#create)
6. [next](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64#next)
