# FixedRandom · al.std.testing.property · al

> Deterministic constant-value test double implementing RandomSource for exact boundary tests. — struct in al.std.testing.property.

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

1. [is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#is-deterministic)
2. [create](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#create)
3. [draw](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#draw)
4. [sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#sample-masked)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.property](https://g-cqd.github.io/al/fr/api/al-std-testing-property) / FixedRandom

STRUCT · al.std.testing.property

## FixedRandom

[testing/property.al:72](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L72) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L72)

```al
pub struct FixedRandom: RandomSource
```

Deterministic constant-value test double implementing [`RandomSource`](/fr/api/al-std-testing-property/randomsource) for exact boundary tests.

Fields

`let fixed_value: u64`

`var draws: u32`

Methods (4)

[is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#is-deterministic)

Always returns `true` because `FixedRandom` yields a constant fixed sequence.

[create](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#create)

Creates a `FixedRandom` double that returns `value` on every `draw()`.

[draw](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#draw)

Increments the draw counter and returns `fixed_value`.

[sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#sample-masked)

Projects `raw` into `\[lo, lo + mask\]` satisfying the `RandomSource` law.

## [is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#is-deterministic)

 FormalSAT VERIFIED

[L77](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L77) [GitHub L77](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L77)

```al
pub fun is_deterministic() -> bool
```

Always returns `true` because `FixedRandom` yields a constant fixed sequence.

## [create](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#create)

 FormalSAT VERIFIED

[L83](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L83) [GitHub L83](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L83)

```al
pub fun create(_ value: u64) -> FixedRandom
```

Creates a `FixedRandom` double that returns `value` on every `draw()`.

**Returns:** Initialized `FixedRandom` with `draws == 0`.

| Parameter | Description |
| --- | --- |
| `value` |

Constant `u64` value returned by each draw.

 |

## [draw](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#draw)

 FormalSAT VERIFIED

[L90](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L90) [GitHub L90](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L90)

```al
pub fun draw(mut self) -> u64
```

Increments the draw counter and returns `fixed_value`.

**Returns:** Configured `fixed_value`.

## [sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#sample-masked)

1 requires · 1 ensures FormalSAT PROVEN (4)

[L101](https://g-cqd.github.io/al/fr/api/source/testing-property-al#L101) [GitHub L101](https://github.com/g-cqd/al/blob/main/stdlib/testing/property.al#L101)

```al
pub fun sample_masked(_ raw: u32, lo: u32, mask: u32) -> u32
```

Projects `raw` into `[lo, lo + mask]` satisfying the [`RandomSource`](/fr/api/al-std-testing-property/randomsource) law.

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

[Previous in al.std.testing.property SplitMix64](https://g-cqd.github.io/al/fr/api/al-std-testing-property/splitmix64)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [is_deterministic](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#is-deterministic)
2. [create](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#create)
3. [draw](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#draw)
4. [sample_masked](https://g-cqd.github.io/al/fr/api/al-std-testing-property/fixedrandom#sample-masked)
