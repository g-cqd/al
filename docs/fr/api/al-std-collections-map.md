# al.std.collections.map · API · al

> API documentation for al.std.collections.map (6 symbols) in collections/map.al.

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

1. [HashMapU64](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64)
2. [HashMapU64.slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-slot_index)
3. [HashMapU64.hash_u64](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-hash_u64)
4. [HashMapU64.put](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-put)
5. [HashMapU64.get_or](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-get_or)
6. [HashMapU64.remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-remove)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.collections.map

COLLECTIONS · safe · 6 SYMBOLS

## al.std.collections.map

Source: [`collections/map.al`](https://g-cqd.github.io/al/fr/api/source/collections-map-al) · [View collections/map.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al)

## HashMapU64 {#hashmapu64}

`struct`

```al
public struct HashMapU64
```

**Definition:** [`collections/map.al:7`](/fr/api/source/collections-map-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L7)

Pure-`al` open-addressing Fibonacci-hashed table ([`HashMapU64`](#hashmapu64)) with `FormalSAT`-proven probe masking.

Uses a power-of-two slot array (`keys`, `vals`, `states`: 0=empty, 1=occupied, 2=tombstone)
with 64-bit Knuth Fibonacci hashing (`(k *% 0x9E3779B97F4A7C15) >> shift`).

**Referenced by (11):**

- [`collections/map.al:32`](/fr/api/source/collections-map-al#L32) — `let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)`
- [`collections/map.al:64`](/fr/api/source/collections-map-al#L64) — `let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)`
- [`collections/map.al:78`](/fr/api/source/collections-map-al#L78) — `let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)`
- [`collections/map.al:94`](/fr/api/source/collections-map-al#L94) — `let idx: usize = HashMapU64.slot_index(HashMapU64.hash_u64(0xCAFEBABE), cap_mask: m as usize)`
- [`collections/map.al:104`](/fr/api/source/collections-map-al#L104) — `let p1: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 101, value: 1001)`
- [`collections/map.al:105`](/fr/api/source/collections-map-al#L105) — `let p2: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 202, value: 2002)`
- [`collections/map.al:106`](/fr/api/source/collections-map-al#L106) — `let p3: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 101, value: 9999)`
- [`collections/map.al:107`](/fr/api/source/collections-map-al#L107) — `let v1: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 101, fallback: 0)`
- [`collections/map.al:108`](/fr/api/source/collections-map-al#L108) — `let v2: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 202, fallback: 0)`
- [`collections/map.al:109`](/fr/api/source/collections-map-al#L109) — `let rm: bool = HashMapU64.remove(mut keys, mut states, mask: 31, key: 101)`
- [`collections/map.al:110`](/fr/api/source/collections-map-al#L110) — `let after_rm: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 101, fallback: 404)`

---

### HashMapU64.slot_index {#hashmapu64-slot_index}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (1)**

```al
fun HashMapU64.slot_index(hash: named(name: "u64", args: []), cap_mask: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`collections/map.al:9`](/fr/api/source/collections-map-al#L9) · [GitHub `L9`](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L9)

Computes an in-bounds slot index `[0, cap)` for a power-of-two `cap`.

**Referenced by (4):**

- [`collections/map.al:32`](/fr/api/source/collections-map-al#L32) — `let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)`
- [`collections/map.al:64`](/fr/api/source/collections-map-al#L64) — `let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)`
- [`collections/map.al:78`](/fr/api/source/collections-map-al#L78) — `let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)`
- [`collections/map.al:94`](/fr/api/source/collections-map-al#L94) — `let idx: usize = HashMapU64.slot_index(HashMapU64.hash_u64(0xCAFEBABE), cap_mask: m as usize)`

---

### HashMapU64.hash_u64 {#hashmapu64-hash_u64}

`method` · **☑ FormalSAT PROVEN (3)**

```al
fun HashMapU64.hash_u64(key: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`collections/map.al:18`](/fr/api/source/collections-map-al#L18) · [GitHub `L18`](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L18)

Knuth Fibonacci 64-bit mixing hash.

**Referenced by (4):**

- [`collections/map.al:32`](/fr/api/source/collections-map-al#L32) — `let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)`
- [`collections/map.al:64`](/fr/api/source/collections-map-al#L64) — `let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)`
- [`collections/map.al:78`](/fr/api/source/collections-map-al#L78) — `let start: usize = HashMapU64.slot_index(HashMapU64.hash_u64(key), cap_mask: mask)`
- [`collections/map.al:94`](/fr/api/source/collections-map-al#L94) — `let idx: usize = HashMapU64.slot_index(HashMapU64.hash_u64(0xCAFEBABE), cap_mask: m as usize)`

---

### HashMapU64.put {#hashmapu64-put}

`method` · **☑ FormalSAT VERIFIED**

```al
fun HashMapU64.put(mut keys: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), mut vals: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), mut states: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), mask: named(name: "usize", args: []), key: named(name: "u64", args: []), value: named(name: "u64", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`collections/map.al:26`](/fr/api/source/collections-map-al#L26) · [GitHub `L26`](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L26)

Inserts or updates `(key, value)` in a power-of-two open-addressing table (`cap = mask + 1`). Returns `true` if inserted/updated, `false` if the table is completely full.

**Referenced by (3):**

- [`collections/map.al:104`](/fr/api/source/collections-map-al#L104) — `let p1: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 101, value: 1001)`
- [`collections/map.al:105`](/fr/api/source/collections-map-al#L105) — `let p2: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 202, value: 2002)`
- [`collections/map.al:106`](/fr/api/source/collections-map-al#L106) — `let p3: bool = HashMapU64.put(mut keys, mut vals, mut states, mask: 31, key: 101, value: 9999)`

---

### HashMapU64.get_or {#hashmapu64-get_or}

`method` · **☑ FormalSAT VERIFIED**

```al
fun HashMapU64.get_or(keys: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), vals: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), states: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), mask: named(name: "usize", args: []), key: named(name: "u64", args: []), fallback: named(name: "u64", args: [])) -> named(name: "u64", args: [])
```

**Definition:** [`collections/map.al:58`](/fr/api/source/collections-map-al#L58) · [GitHub `L58`](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L58)

Looks up `key`, returning `fallback` when absent.

**Referenced by (3):**

- [`collections/map.al:107`](/fr/api/source/collections-map-al#L107) — `let v1: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 101, fallback: 0)`
- [`collections/map.al:108`](/fr/api/source/collections-map-al#L108) — `let v2: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 202, fallback: 0)`
- [`collections/map.al:110`](/fr/api/source/collections-map-al#L110) — `let after_rm: u64 = HashMapU64.get_or(keys, vals, states, mask: 31, key: 101, fallback: 404)`

---

### HashMapU64.remove {#hashmapu64-remove}

`method` · **☑ FormalSAT VERIFIED**

```al
fun HashMapU64.remove(mut keys: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])]), mut states: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u8", args: [])]), mask: named(name: "usize", args: []), key: named(name: "u64", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`collections/map.al:75`](/fr/api/source/collections-map-al#L75) · [GitHub `L75`](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L75)

Removes `key` by writing a tombstone (`2`), returning `true` if found.

**Referenced by (1):**

- [`collections/map.al:109`](/fr/api/source/collections-map-al#L109) — `let rm: bool = HashMapU64.remove(mut keys, mut states, mask: 31, key: 101)`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [HashMapU64](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64)
2. [HashMapU64.slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-slot_index)
3. [HashMapU64.hash_u64](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-hash_u64)
4. [HashMapU64.put](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-put)
5. [HashMapU64.get_or](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-get_or)
6. [HashMapU64.remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmapu64-remove)
