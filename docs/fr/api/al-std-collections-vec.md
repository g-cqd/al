# al.std.collections.vec · API · al

> API documentation for al.std.collections.vec (6 symbols) in collections/vec.al.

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

1. [VecU64](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64)
2. [VecU64.next_capacity](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-next_capacity)
3. [VecU64.index_in_bounds](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-index_in_bounds)
4. [VecU64.push](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-push)
5. [VecU64.pop_len](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-pop_len)
6. [VecU64.reverse](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-reverse)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.collections.vec

COLLECTIONS · safe · 6 SYMBOLS

## al.std.collections.vec

Source: [`collections/vec.al`](https://g-cqd.github.io/al/fr/api/source/collections-vec-al) · [View collections/vec.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al)

## VecU64 {#vecu64}

`struct`

```al
public struct VecU64
```

**Definition:** [`collections/vec.al:4`](/fr/api/source/collections-vec-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L4)

Pure-`al` fixed/growable vector geometry & operations ([`VecU64`](#vecu64)) with `FormalSAT`-proven bounds.

**Referenced by (5):**

- [`collections/vec.al:62`](/fr/api/source/collections-vec-al#L62) — `let next: usize = VecU64.next_capacity(c as usize, min_needed: (c as usize) + 1)`
- [`collections/vec.al:63`](/fr/api/source/collections-vec-al#L63) — `next >= (c as usize) + 1 && VecU64.index_in_bounds(c as usize, length: next)`
- [`collections/vec.al:71`](/fr/api/source/collections-vec-al#L71) — `n = VecU64.push(mut buf, len: n, (i * 10) as u64)`
- [`collections/vec.al:73`](/fr/api/source/collections-vec-al#L73) — `VecU64.reverse(mut buf, len: n)`
- [`collections/vec.al:74`](/fr/api/source/collections-vec-al#L74) — `let popped: usize = VecU64.pop_len(n)`

---

### VecU64.next_capacity {#vecu64-next_capacity}

`method` · `2 requires · 2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun VecU64.next_capacity(current: named(name: "usize", args: []), min_needed: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`collections/vec.al:6`](/fr/api/source/collections-vec-al#L6) · [GitHub `L6`](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L6)

Computes next geometric growth capacity (`max(min_cap, cap * 2)`) without overflow.

**Referenced by (1):**

- [`collections/vec.al:62`](/fr/api/source/collections-vec-al#L62) — `let next: usize = VecU64.next_capacity(c as usize, min_needed: (c as usize) + 1)`

---

### VecU64.index_in_bounds {#vecu64-index_in_bounds}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun VecU64.index_in_bounds(index: named(name: "usize", args: []), length: named(name: "usize", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`collections/vec.al:18`](/fr/api/source/collections-vec-al#L18) · [GitHub `L18`](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L18)

Returns `true` when `index` is strictly within `[0, length)`.

**Referenced by (1):**

- [`collections/vec.al:63`](/fr/api/source/collections-vec-al#L63) — `next >= (c as usize) + 1 && VecU64.index_in_bounds(c as usize, length: next)`

---

### VecU64.push {#vecu64-push}

`method` · `1 requires · 2 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun VecU64.push(mut storage: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), len: named(name: "usize", args: []), value: named(name: "u64", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`collections/vec.al:26`](/fr/api/source/collections-vec-al#L26) · [GitHub `L26`](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L26)

Appends `value` into `storage` at `len`, returning `len + 1` (proven `<= storage.len`).

**Referenced by (1):**

- [`collections/vec.al:71`](/fr/api/source/collections-vec-al#L71) — `n = VecU64.push(mut buf, len: n, (i * 10) as u64)`

---

### VecU64.pop_len {#vecu64-pop_len}

`method` · `2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun VecU64.pop_len(len: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`collections/vec.al:37`](/fr/api/source/collections-vec-al#L37) · [GitHub `L37`](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L37)

Pops the last element length (`len - 1` when non-empty, `0` when empty).

**Referenced by (1):**

- [`collections/vec.al:74`](/fr/api/source/collections-vec-al#L74) — `let popped: usize = VecU64.pop_len(n)`

---

### VecU64.reverse {#vecu64-reverse}

`method` · **☑ FormalSAT VERIFIED**

```al
fun VecU64.reverse(mut storage: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), len: named(name: "usize", args: []))
```

**Definition:** [`collections/vec.al:46`](/fr/api/source/collections-vec-al#L46) · [GitHub `L46`](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L46)

Reverses `storage[0..<len]` in place.

**Referenced by (1):**

- [`collections/vec.al:73`](/fr/api/source/collections-vec-al#L73) — `VecU64.reverse(mut buf, len: n)`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [VecU64](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64)
2. [VecU64.next_capacity](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-next_capacity)
3. [VecU64.index_in_bounds](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-index_in_bounds)
4. [VecU64.push](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-push)
5. [VecU64.pop_len](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-pop_len)
6. [VecU64.reverse](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecu64-reverse)
