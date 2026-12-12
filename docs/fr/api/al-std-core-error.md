# al.std.core.error · API · al

> Zero-cost typed error handling (`MathError`, `CheckedMath`) demonstrating `throws(E)`, `throw`, `try`, `do/catch`, and `defer(on_error)`. (7 symbols in core/error.al).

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

1. [MathError](https://g-cqd.github.io/al/fr/api/al-std-core-error#matherror)
2. [MathError.code](https://g-cqd.github.io/al/fr/api/al-std-core-error#matherror-code)
3. [CheckedMath](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath)
4. [CheckedMath.divide](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-divide)
5. [CheckedMath.divide_twice](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-divide-twice)
6. [CheckedMath.element_at](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-element-at)
7. [CheckedMath.sum_pair](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-sum-pair)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.core.error

CORE · safe · 7 SYMBOLS · ☑ 5 VERIFIED

## al.std.core.error

Zero-cost typed error handling (\`MathError\`, \`CheckedMath\`) demonstrating \`throws(E)\`, \`throw\`, \`try\`, \`do/catch\`, and \`defer(on_error)\`.

Source: [`core/error.al`](https://g-cqd.github.io/al/fr/api/source/core-error-al)· [View core/error.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al)

Symbols in al.std.core.error

[MathError (enum)](https://g-cqd.github.io/al/fr/api/al-std-core-error#matherror) [CheckedMath (struct)](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath)

## [MathError](https://g-cqd.github.io/al/fr/api/al-std-core-error#matherror)

enum

```al
pub enum MathError
```

Definition: [core/error.al:5](https://g-cqd.github.io/al/fr/api/source/core-error-al#L5)· [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L5)

Domain error enum demonstrating zero-cost typed `throws(MathError)` propagation in pure `al`.

Cases

`case division_by_zero`

`case out_of_bounds(usize)`

Referenced by (6)

- [core/error.al:30](https://g-cqd.github.io/al/fr/api/source/core-error-al#L30) — `pub fun divide(_ a: u64, by b: u64) throws(MathError) -> u64 {`
- [core/error.al:32](https://g-cqd.github.io/al/fr/api/source/core-error-al#L32) — `throw MathError.division_by_zero`
- [core/error.al:38](https://g-cqd.github.io/al/fr/api/source/core-error-al#L38) — `pub fun divide_twice(_ a: u64, by b: u64, then c: u64, mut stats: Span\<u64>) throws(MathError) -> u64 {`
- [core/error.al:47](https://g-cqd.github.io/al/fr/api/source/core-error-al#L47) — `pub fun element_at(_ xs: Span\<u64>, at idx: usize) throws(MathError) -> u64 {`
- [core/error.al:49](https://g-cqd.github.io/al/fr/api/source/core-error-al#L49) — `throw MathError.out_of_bounds(idx)`
- [core/error.al:55](https://g-cqd.github.io/al/fr/api/source/core-error-al#L55) — `pub fun sum_pair(_ xs: Span\<u64>, _ i: usize, _ j: usize) throws(MathError) -> u64 {`

### [MathError.code](https://g-cqd.github.io/al/fr/api/al-std-core-error#matherror-code)

method ☑ FormalSAT VERIFIED

```al
pub fun code(self) -> i32
```

Definition: [core/error.al:10](https://g-cqd.github.io/al/fr/api/source/core-error-al#L10)· [GitHub L10](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L10)

Returns a compact numeric error tag (`1` = divide by zero, `2` = out of bounds).

## [CheckedMath](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath)

struct

```al
pub struct CheckedMath
```

Definition: [core/error.al:20](https://g-cqd.github.io/al/fr/api/source/core-error-al#L20)· [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L20)

Pure-`al` throwing helpers demonstrating typed `throws(MathError)`, `try`, `do/catch`, `defer`, and `defer(on_error)` with zero stack-unwinding overhead.

Referenced by (7)

- [core/error.al:41](https://g-cqd.github.io/al/fr/api/source/core-error-al#L41) — `let q1: u64 = try CheckedMath.divide(a, by: b)`
- [core/error.al:42](https://g-cqd.github.io/al/fr/api/source/core-error-al#L42) — `let q2: u64 = try CheckedMath.divide(q1, by: c)`
- [core/error.al:56](https://g-cqd.github.io/al/fr/api/source/core-error-al#L56) — `let a: u64 = try CheckedMath.element_at(xs, at: i)`
- [core/error.al:57](https://g-cqd.github.io/al/fr/api/source/core-error-al#L57) — `let b: u64 = try CheckedMath.element_at(xs, at: j)`
- [core/error.al:66](https://g-cqd.github.io/al/fr/api/source/core-error-al#L66) — `let q: u64 = try CheckedMath.divide_twice(100, by: 5, then: 2, mut stats)`
- [core/error.al:74](https://g-cqd.github.io/al/fr/api/source/core-error-al#L74) — `let _v: u64 = try CheckedMath.divide_twice(100, by: 0, then: 2, mut stats)`
- [core/error.al:83](https://g-cqd.github.io/al/fr/api/source/core-error-al#L83) — `let _s: u64 = try CheckedMath.sum_pair(xs, 0, 99)`

### [CheckedMath.divide](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-divide)

method ☑ FormalSAT PROVEN (1)

```al
pub fun divide(_ a: u64, by b: u64) throws(MathError) -> u64
```

Definition: [core/error.al:30](https://g-cqd.github.io/al/fr/api/source/core-error-al#L30)· [GitHub L30](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L30)

Divides `a` by `b`, throwing [`MathError`](#matherror) when `b == 0`.

`FormalSAT` proves the division is strictly safe after the early-exit `throw` guard.

**Returns:** Exact integer quotient `a / b`.

**Throws:**

- [`MathError`](#matherror) — `division_by_zero` when `b == 0`.

**See also:** [`CheckedMath.divide_twice`](#checkedmath-divide-twice)

| Parameter | Description |
| --- | --- |
| `a` |

Unsigned 64-bit dividend.

 |
| `b` |

Unsigned 64-bit divisor (must be non-zero).

 |

Referenced by (2)

- [core/error.al:41](https://g-cqd.github.io/al/fr/api/source/core-error-al#L41) — `let q1: u64 = try CheckedMath.divide(a, by: b)`
- [core/error.al:42](https://g-cqd.github.io/al/fr/api/source/core-error-al#L42) — `let q2: u64 = try CheckedMath.divide(q1, by: c)`

### [CheckedMath.divide_twice](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-divide-twice)

method ☑ FormalSAT VERIFIED

```al
pub fun divide_twice(_ a: u64, by b: u64, then c: u64, mut stats: Span<u64>) throws(MathError) -> u64
```

Definition: [core/error.al:38](https://g-cqd.github.io/al/fr/api/source/core-error-al#L38)· [GitHub L38](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L38)

Chains two throwing divisions, executing `defer` on every exit and `defer(on_error)` ONLY on throw.

Referenced by (2)

- [core/error.al:66](https://g-cqd.github.io/al/fr/api/source/core-error-al#L66) — `let q: u64 = try CheckedMath.divide_twice(100, by: 5, then: 2, mut stats)`
- [core/error.al:74](https://g-cqd.github.io/al/fr/api/source/core-error-al#L74) — `let _v: u64 = try CheckedMath.divide_twice(100, by: 0, then: 2, mut stats)`

### [CheckedMath.element_at](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-element-at)

method ☑ FormalSAT VERIFIED

```al
pub fun element_at(_ xs: Span<u64>, at idx: usize) throws(MathError) -> u64
```

Definition: [core/error.al:47](https://g-cqd.github.io/al/fr/api/source/core-error-al#L47)· [GitHub L47](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L47)

Bounds-checked span lookup throwing `MathError.out_of_bounds(idx)`.

Referenced by (2)

- [core/error.al:56](https://g-cqd.github.io/al/fr/api/source/core-error-al#L56) — `let a: u64 = try CheckedMath.element_at(xs, at: i)`
- [core/error.al:57](https://g-cqd.github.io/al/fr/api/source/core-error-al#L57) — `let b: u64 = try CheckedMath.element_at(xs, at: j)`

### [CheckedMath.sum_pair](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-sum-pair)

method ☑ FormalSAT VERIFIED

```al
pub fun sum_pair(_ xs: Span<u64>, _ i: usize, _ j: usize) throws(MathError) -> u64
```

Definition: [core/error.al:55](https://g-cqd.github.io/al/fr/api/source/core-error-al#L55)· [GitHub L55](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L55)

Sums two elements using `try` propagation.

Referenced by (1)

- [core/error.al:83](https://g-cqd.github.io/al/fr/api/source/core-error-al#L83) — `let _s: u64 = try CheckedMath.sum_pair(xs, 0, 99)`

[Next Module al.std.collections.map](https://g-cqd.github.io/al/fr/api/al-std-collections-map)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MathError](https://g-cqd.github.io/al/fr/api/al-std-core-error#matherror)
2. [MathError.code](https://g-cqd.github.io/al/fr/api/al-std-core-error#matherror-code)
3. [CheckedMath](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath)
4. [CheckedMath.divide](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-divide)
5. [CheckedMath.divide_twice](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-divide-twice)
6. [CheckedMath.element_at](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-element-at)
7. [CheckedMath.sum_pair](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-sum-pair)
