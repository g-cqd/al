# al.std.testing.assert · API · al

> API documentation for al.std.testing.assert (5 symbols) in testing/assert.al.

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

1. [Assert](https://g-cqd.github.io/al/api/al-std-testing-assert#assert)
2. [Assert.eq_i32](https://g-cqd.github.io/al/api/al-std-testing-assert#assert-eq_i32)
3. [Assert.eq_u64](https://g-cqd.github.io/al/api/al-std-testing-assert#assert-eq_u64)
4. [Assert.eq_usize](https://g-cqd.github.io/al/api/al-std-testing-assert#assert-eq_usize)
5. [Assert.in_range](https://g-cqd.github.io/al/api/al-std-testing-assert#assert-in_range)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.testing.assert

TESTING · safe · 5 SYMBOLS

## al.std.testing.assert

Source: [`testing/assert.al`](https://g-cqd.github.io/al/api/source/testing-assert-al) · [View testing/assert.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al)

## Assert {#assert}

`struct`

```al
public struct Assert
```

**Definition:** [`testing/assert.al:4`](/api/source/testing-assert-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L4)

Formally verified assertion helpers organized on the [`Assert`](#assert) value namespace.

**Referenced by (4):**

- [`testing/assert.al:37`](/api/source/testing-assert-al#L37) — `Assert.eq_i32(v, v)`
- [`testing/assert.al:38`](/api/source/testing-assert-al#L38) — `&& Assert.eq_u64(42, 42)`
- [`testing/assert.al:39`](/api/source/testing-assert-al#L39) — `&& Assert.eq_usize(128, 128)`
- [`testing/assert.al:40`](/api/source/testing-assert-al#L40) — `&& Assert.in_range(v, from: 0, to: 10)`

---

### Assert.eq_i32 {#assert-eq_i32}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun Assert.eq_i32(actual: named(name: "i32", args: []), expected: named(name: "i32", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/assert.al:5`](/api/source/testing-assert-al#L5) · [GitHub `L5`](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L5)

**Referenced by (1):**

- [`testing/assert.al:37`](/api/source/testing-assert-al#L37) — `Assert.eq_i32(v, v)`

---

### Assert.eq_u64 {#assert-eq_u64}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun Assert.eq_u64(actual: named(name: "u64", args: []), expected: named(name: "u64", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/assert.al:12`](/api/source/testing-assert-al#L12) · [GitHub `L12`](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L12)

**Referenced by (1):**

- [`testing/assert.al:38`](/api/source/testing-assert-al#L38) — `&& Assert.eq_u64(42, 42)`

---

### Assert.eq_usize {#assert-eq_usize}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun Assert.eq_usize(actual: named(name: "usize", args: []), expected: named(name: "usize", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/assert.al:19`](/api/source/testing-assert-al#L19) · [GitHub `L19`](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L19)

**Referenced by (1):**

- [`testing/assert.al:39`](/api/source/testing-assert-al#L39) — `&& Assert.eq_usize(128, 128)`

---

### Assert.in_range {#assert-in_range}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun Assert.in_range(value: named(name: "i32", args: []), lo: named(name: "i32", args: []), hi: named(name: "i32", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`testing/assert.al:26`](/api/source/testing-assert-al#L26) · [GitHub `L26`](https://github.com/g-cqd/al/blob/main/stdlib/testing/assert.al#L26)

**Referenced by (1):**

- [`testing/assert.al:40`](/api/source/testing-assert-al#L40) — `&& Assert.in_range(v, from: 0, to: 10)`

---

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Assert](https://g-cqd.github.io/al/api/al-std-testing-assert#assert)
2. [Assert.eq_i32](https://g-cqd.github.io/al/api/al-std-testing-assert#assert-eq_i32)
3. [Assert.eq_u64](https://g-cqd.github.io/al/api/al-std-testing-assert#assert-eq_u64)
4. [Assert.eq_usize](https://g-cqd.github.io/al/api/al-std-testing-assert#assert-eq_usize)
5. [Assert.in_range](https://g-cqd.github.io/al/api/al-std-testing-assert#assert-in_range)
