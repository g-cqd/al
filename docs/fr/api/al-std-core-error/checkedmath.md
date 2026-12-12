# CheckedMath · al.std.core.error · al

> Pure-al throwing helpers demonstrating typed throws(MathError), try, do/catch, defer, and defer(on_error) with zero stack-unwinding overhead. — struct in al.std.core.error.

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

1. [divide](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#divide)
2. [divide_twice](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#divide-twice)
3. [element_at](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#element-at)
4. [sum_pair](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#sum-pair)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.core.error](https://g-cqd.github.io/al/fr/api/al-std-core-error) / CheckedMath

STRUCT · al.std.core.error

## CheckedMath

[core/error.al:20](https://g-cqd.github.io/al/fr/api/source/core-error-al#L20) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L20)

```al
pub struct CheckedMath
```

Pure-`al` throwing helpers demonstrating typed `throws(MathError)`, `try`, `do/catch`, `defer`, and `defer(on_error)` with zero stack-unwinding overhead.

Methods (4)

[divide](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#divide)

Divides `a` by `b`, throwing `MathError` when `b == 0`.

[divide_twice](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#divide-twice)

Chains two throwing divisions, executing `defer` on every exit and `defer(on_error)` ONLY on throw.

[element_at](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#element-at)

Bounds-checked span lookup throwing `MathError.out_of_bounds(idx)`.

[sum_pair](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#sum-pair)

Sums two elements using `try` propagation.

## [divide](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#divide)

 FormalSAT PROVEN (1)

[L30](https://g-cqd.github.io/al/fr/api/source/core-error-al#L30) [GitHub L30](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L30)

```al
pub fun divide(_ a: u64, by b: u64) throws(MathError) -> u64
```

Divides `a` by `b`, throwing [`MathError`](/fr/api/al-std-core-error/matherror) when `b == 0`.

`FormalSAT` proves the division is strictly safe after the early-exit `throw` guard.

**Returns:** Exact integer quotient `a / b`.

**Throws:**

- [`MathError`](/fr/api/al-std-core-error/matherror) — `division_by_zero` when `b == 0`.

**See also:** [`divide_twice`](#divide-twice)

| Parameter | Description |
| --- | --- |
| `a` |

Unsigned 64-bit dividend.

 |
| `b` |

Unsigned 64-bit divisor (must be non-zero).

 |

## [divide_twice](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#divide-twice)

 FormalSAT VERIFIED

[L38](https://g-cqd.github.io/al/fr/api/source/core-error-al#L38) [GitHub L38](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L38)

```al
pub fun divide_twice(_ a: u64, by b: u64, then c: u64, mut stats: Span<u64>) throws(MathError) -> u64
```

Chains two throwing divisions, executing `defer` on every exit and `defer(on_error)` ONLY on throw.

## [element_at](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#element-at)

 FormalSAT VERIFIED

[L47](https://g-cqd.github.io/al/fr/api/source/core-error-al#L47) [GitHub L47](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L47)

```al
pub fun element_at(_ xs: Span<u64>, at idx: usize) throws(MathError) -> u64
```

Bounds-checked span lookup throwing `MathError.out_of_bounds(idx)`.

## [sum_pair](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#sum-pair)

 FormalSAT VERIFIED

[L55](https://g-cqd.github.io/al/fr/api/source/core-error-al#L55) [GitHub L55](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L55)

```al
pub fun sum_pair(_ xs: Span<u64>, _ i: usize, _ j: usize) throws(MathError) -> u64
```

Sums two elements using `try` propagation.

[Previous in al.std.core.error MathError](https://g-cqd.github.io/al/fr/api/al-std-core-error/matherror)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [divide](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#divide)
2. [divide_twice](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#divide-twice)
3. [element_at](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#element-at)
4. [sum_pair](https://g-cqd.github.io/al/fr/api/al-std-core-error/checkedmath#sum-pair)
