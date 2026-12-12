# al.std.core.error · API · al

> API documentation for al.std.core.error (7 symbols) in core/error.al.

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
5. [CheckedMath.divide_twice](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-divide_twice)
6. [CheckedMath.element_at](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-element_at)
7. [CheckedMath.sum_pair](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-sum_pair)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.core.error

CORE · safe · 7 SYMBOLS

## al.std.core.error

Source: [`core/error.al`](https://g-cqd.github.io/al/fr/api/source/core-error-al) · [View core/error.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al)

## MathError {#matherror}

`enum`

```al
enum MathError { division_by_zero, out_of_bounds }
```

**Definition:** [`core/error.al:4`](/fr/api/source/core-error-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L4)

Domain error enum demonstrating zero-cost typed `throws(MathError)` propagation in pure `al`.

**Referenced by (6):**

- [`core/error.al:29`](/fr/api/source/core-error-al#L29) — `pub fun divide(_ a: u64, by b: u64) throws(MathError) -> u64 {`
- [`core/error.al:31`](/fr/api/source/core-error-al#L31) — `throw MathError.division_by_zero`
- [`core/error.al:37`](/fr/api/source/core-error-al#L37) — `pub fun divide_twice(_ a: u64, by b: u64, then c: u64, mut stats: Span<u64>) throws(MathError) -> u64 {`
- [`core/error.al:46`](/fr/api/source/core-error-al#L46) — `pub fun element_at(_ xs: Span<u64>, at idx: usize) throws(MathError) -> u64 {`
- [`core/error.al:48`](/fr/api/source/core-error-al#L48) — `throw MathError.out_of_bounds(idx)`
- [`core/error.al:54`](/fr/api/source/core-error-al#L54) — `pub fun sum_pair(_ xs: Span<u64>, _ i: usize, _ j: usize) throws(MathError) -> u64 {`

---

### MathError.code {#matherror-code}

`method` · **☑ FormalSAT VERIFIED**

```al
fun MathError.code(self) -> named(name: "i32", args: [])
```

**Definition:** [`core/error.al:9`](/fr/api/source/core-error-al#L9) · [GitHub `L9`](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L9)

Returns a compact numeric error tag (`1` = divide by zero, `2` = out of bounds).

---

## CheckedMath {#checkedmath}

`struct`

```al
public struct CheckedMath
```

**Definition:** [`core/error.al:19`](/fr/api/source/core-error-al#L19) · [GitHub `L19`](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L19)

Pure-`al` throwing helpers demonstrating typed `throws(MathError)`, `try`, `do/catch`, `defer`, and `defer(on_error)` with zero stack-unwinding overhead.

**Referenced by (7):**

- [`core/error.al:40`](/fr/api/source/core-error-al#L40) — `let q1: u64 = try CheckedMath.divide(a, by: b)`
- [`core/error.al:41`](/fr/api/source/core-error-al#L41) — `let q2: u64 = try CheckedMath.divide(q1, by: c)`
- [`core/error.al:55`](/fr/api/source/core-error-al#L55) — `let a: u64 = try CheckedMath.element_at(xs, at: i)`
- [`core/error.al:56`](/fr/api/source/core-error-al#L56) — `let b: u64 = try CheckedMath.element_at(xs, at: j)`
- [`core/error.al:65`](/fr/api/source/core-error-al#L65) — `let q: u64 = try CheckedMath.divide_twice(100, by: 5, then: 2, mut stats)`
- [`core/error.al:73`](/fr/api/source/core-error-al#L73) — `let _v: u64 = try CheckedMath.divide_twice(100, by: 0, then: 2, mut stats)`
- [`core/error.al:82`](/fr/api/source/core-error-al#L82) — `let _s: u64 = try CheckedMath.sum_pair(xs, 0, 99)`

---

### CheckedMath.divide {#checkedmath-divide}

`method` · **☑ FormalSAT PROVEN (1)**

```al
fun CheckedMath.divide(a: named(name: "u64", args: []), b: named(name: "u64", args: [])) throws(named(name: "MathError", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`core/error.al:29`](/fr/api/source/core-error-al#L29) · [GitHub `L29`](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L29)

Divides `a` by `b`, throwing [`MathError`](#matherror) when `b == 0`.

`FormalSAT` proves the division is strictly safe after the early-exit `throw` guard.

| Parameter | Description |
| --- | --- |
| `a` | Unsigned 64-bit dividend. |
| `b` | Unsigned 64-bit divisor (must be non-zero). |

**Returns:** Exact integer quotient `a / b`.

**Throws:**

- [`MathError`](#matherror) — `division_by_zero` when `b == 0`.

**See also:** [`CheckedMath.divide_twice`](#checkedmath-divide_twice)

**Referenced by (2):**

- [`core/error.al:40`](/fr/api/source/core-error-al#L40) — `let q1: u64 = try CheckedMath.divide(a, by: b)`
- [`core/error.al:41`](/fr/api/source/core-error-al#L41) — `let q2: u64 = try CheckedMath.divide(q1, by: c)`

---

### CheckedMath.divide_twice {#checkedmath-divide_twice}

`method` · **☑ FormalSAT VERIFIED**

```al
fun CheckedMath.divide_twice(a: named(name: "u64", args: []), b: named(name: "u64", args: []), c: named(name: "u64", args: []), mut stats: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])])) throws(named(name: "MathError", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`core/error.al:37`](/fr/api/source/core-error-al#L37) · [GitHub `L37`](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L37)

Chains two throwing divisions, executing `defer` on every exit and `defer(on_error)` ONLY on throw.

**Referenced by (2):**

- [`core/error.al:65`](/fr/api/source/core-error-al#L65) — `let q: u64 = try CheckedMath.divide_twice(100, by: 5, then: 2, mut stats)`
- [`core/error.al:73`](/fr/api/source/core-error-al#L73) — `let _v: u64 = try CheckedMath.divide_twice(100, by: 0, then: 2, mut stats)`

---

### CheckedMath.element_at {#checkedmath-element_at}

`method` · **☑ FormalSAT VERIFIED**

```al
fun CheckedMath.element_at(xs: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), idx: named(name: "usize", args: [])) throws(named(name: "MathError", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`core/error.al:46`](/fr/api/source/core-error-al#L46) · [GitHub `L46`](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L46)

Bounds-checked span lookup throwing `MathError.out_of_bounds(idx)`.

**Referenced by (2):**

- [`core/error.al:55`](/fr/api/source/core-error-al#L55) — `let a: u64 = try CheckedMath.element_at(xs, at: i)`
- [`core/error.al:56`](/fr/api/source/core-error-al#L56) — `let b: u64 = try CheckedMath.element_at(xs, at: j)`

---

### CheckedMath.sum_pair {#checkedmath-sum_pair}

`method` · **☑ FormalSAT VERIFIED**

```al
fun CheckedMath.sum_pair(xs: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), i: named(name: "usize", args: []), j: named(name: "usize", args: [])) throws(named(name: "MathError", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`core/error.al:54`](/fr/api/source/core-error-al#L54) · [GitHub `L54`](https://github.com/g-cqd/al/blob/main/stdlib/core/error.al#L54)

Sums two elements using `try` propagation.

**Referenced by (1):**

- [`core/error.al:82`](/fr/api/source/core-error-al#L82) — `let _s: u64 = try CheckedMath.sum_pair(xs, 0, 99)`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MathError](https://g-cqd.github.io/al/fr/api/al-std-core-error#matherror)
2. [MathError.code](https://g-cqd.github.io/al/fr/api/al-std-core-error#matherror-code)
3. [CheckedMath](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath)
4. [CheckedMath.divide](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-divide)
5. [CheckedMath.divide_twice](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-divide_twice)
6. [CheckedMath.element_at](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-element_at)
7. [CheckedMath.sum_pair](https://g-cqd.github.io/al/fr/api/al-std-core-error#checkedmath-sum_pair)
