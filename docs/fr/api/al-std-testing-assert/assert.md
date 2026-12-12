# Assert · al.std.testing.assert · al

> Formally verified assertion helpers organized on the Assert value namespace. — struct in al.std.testing.assert.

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

1. [eq_i32](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-i32)
2. [eq_u64](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-u64)
3. [eq_usize](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-usize)
4. [in_range](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#in-range)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.testing.assert](https://g-cqd.github.io/al/fr/api/al-std-testing-assert) / Assert

STRUCT · al.std.testing.assert

## Assert

[testing/assert.al:5](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L5) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L5)

```al
pub struct Assert
```

Formally verified assertion helpers organized on the `Assert` value namespace.

Methods (4)

[eq_i32](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-i32)

Checks exact 32-bit signed integer equality (`actual == expected`).

[eq_u64](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-u64)

Checks exact 64-bit unsigned integer equality (`actual == expected`).

[eq_usize](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-usize)

Checks exact pointer-sized unsigned integer equality (`actual == expected`).

[in_range](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#in-range)

Checks whether `value` lies within the closed interval `\[lo, hi\]`.

## [eq_i32](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-i32)

1 ensures FormalSAT PROVEN (1)

[L11](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L11) [GitHub L11](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L11)

```al
pub fun eq_i32(_ actual: i32, _ expected: i32) -> bool
```

Checks exact 32-bit signed integer equality (`actual == expected`).

**Returns:** `true` iff `actual == expected`.

| Parameter | Description |
| --- | --- |
| `actual` |

Observed value under test.

 |
| `expected` |

Reference value to compare against.

 |

## [eq_u64](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-u64)

1 ensures FormalSAT PROVEN (1)

[L23](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L23) [GitHub L23](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L23)

```al
pub fun eq_u64(_ actual: u64, _ expected: u64) -> bool
```

Checks exact 64-bit unsigned integer equality (`actual == expected`).

**Returns:** `true` iff `actual == expected`.

| Parameter | Description |
| --- | --- |
| `actual` |

Observed `u64` value.

 |
| `expected` |

Expected `u64` value.

 |

## [eq_usize](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-usize)

1 ensures FormalSAT PROVEN (1)

[L35](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L35) [GitHub L35](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L35)

```al
pub fun eq_usize(_ actual: usize, _ expected: usize) -> bool
```

Checks exact pointer-sized unsigned integer equality (`actual == expected`).

**Returns:** `true` iff `actual == expected`.

| Parameter | Description |
| --- | --- |
| `actual` |

Observed `usize` value.

 |
| `expected` |

Expected `usize` value.

 |

## [in_range](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#in-range)

1 requires · 1 ensures FormalSAT PROVEN (1)

[L48](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L48) [GitHub L48](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L48)

```al
pub fun in_range(_ value: i32, from lo: i32, to hi: i32) -> bool
```

Checks whether `value` lies within the closed interval `[lo, hi]`.

**Returns:** `true` iff `lo <= value && value <= hi`.

| Parameter | Description |
| --- | --- |
| `value` |

Value to check.

 |
| `lo` |

Inclusive lower bound (`lo <= hi`).

 |
| `hi` |

Inclusive upper bound.

 |

[Back to Module al.std.testing.assert](https://g-cqd.github.io/al/fr/api/al-std-testing-assert)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [eq_i32](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-i32)
2. [eq_u64](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-u64)
3. [eq_usize](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#eq-usize)
4. [in_range](https://g-cqd.github.io/al/fr/api/al-std-testing-assert/assert#in-range)
