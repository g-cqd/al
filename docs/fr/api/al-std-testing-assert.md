# al.std.testing.assert · API · al

> Formally verified equality and inclusive range-check assertion helpers for native `al test` suites. (5 symbols in testing/assert.al).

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

1. [Assert](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert)
2. [Assert.eq_i32](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-eq-i32)
3. [Assert.eq_u64](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-eq-u64)
4. [Assert.eq_usize](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-eq-usize)
5. [Assert.in_range](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-in-range)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.testing.assert

TESTING · safe · 5 SYMBOLS · ☑ 4 VERIFIED

## al.std.testing.assert

Formally verified equality and inclusive range-check assertion helpers for native \`al test\` suites.

Source: [`testing/assert.al`](https://g-cqd.github.io/al/fr/api/source/testing-assert-al)· [View testing/assert.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al)

Symbols in al.std.testing.assert

[Assert (struct)](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert)

## [Assert](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert)

struct

```al
pub struct Assert
```

Definition: [testing/assert.al:5](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L5)· [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L5)

Formally verified assertion helpers organized on the [`Assert`](#assert) value namespace.

Referenced by (4)

- [testing/assert.al:59](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L59) — `Assert.eq_i32(v, v)`
- [testing/assert.al:60](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L60) — `&& Assert.eq_u64(42, 42)`
- [testing/assert.al:61](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L61) — `&& Assert.eq_usize(128, 128)`
- [testing/assert.al:62](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L62) — `&& Assert.in_range(v, from: 0, to: 10)`

### [Assert.eq_i32](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-eq-i32)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun eq_i32(_ actual: i32, _ expected: i32) -> bool
```

Definition: [testing/assert.al:11](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L11)· [GitHub L11](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L11)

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

Referenced by (1)

- [testing/assert.al:59](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L59) — `Assert.eq_i32(v, v)`

### [Assert.eq_u64](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-eq-u64)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun eq_u64(_ actual: u64, _ expected: u64) -> bool
```

Definition: [testing/assert.al:23](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L23)· [GitHub L23](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L23)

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

Referenced by (1)

- [testing/assert.al:60](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L60) — `&& Assert.eq_u64(42, 42)`

### [Assert.eq_usize](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-eq-usize)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun eq_usize(_ actual: usize, _ expected: usize) -> bool
```

Definition: [testing/assert.al:35](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L35)· [GitHub L35](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L35)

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

Referenced by (1)

- [testing/assert.al:61](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L61) — `&& Assert.eq_usize(128, 128)`

### [Assert.in_range](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-in-range)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun in_range(_ value: i32, from lo: i32, to hi: i32) -> bool
```

Definition: [testing/assert.al:48](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L48)· [GitHub L48](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L48)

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

Referenced by (1)

- [testing/assert.al:62](https://g-cqd.github.io/al/fr/api/source/testing-assert-al#L62) — `&& Assert.in_range(v, from: 0, to: 10)`

[Previous Module al.std.text.utf8](https://g-cqd.github.io/al/fr/api/al-std-text-utf8) [Next Module al.std.testing.clock](https://g-cqd.github.io/al/fr/api/al-std-testing-clock)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Assert](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert)
2. [Assert.eq_i32](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-eq-i32)
3. [Assert.eq_u64](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-eq-u64)
4. [Assert.eq_usize](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-eq-usize)
5. [Assert.in_range](https://g-cqd.github.io/al/fr/api/al-std-testing-assert#assert-in-range)
