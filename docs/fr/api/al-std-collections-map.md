# al.std.collections.map · API · al

> Compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with Fibonacci hashing, tombstone reuse, and typed `throws(MapError)`. (8 symbols in collections/map.al).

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

1. [MapError](https://g-cqd.github.io/al/fr/api/al-std-collections-map#maperror)
2. [HashMap](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap)
3. [HashMap.create](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-create)
4. [HashMap.slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-slot-index)
5. [HashMap.hash_key](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-hash-key)
6. [HashMap.put](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-put)
7. [HashMap.get](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-get)
8. [HashMap.remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-remove)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.collections.map

COLLECTIONS · safe · 8 SYMBOLS

## al.std.collections.map

Compile-time monomorphized generic open-addressing hash table (\`HashMap\<K, V>\`) with Fibonacci hashing, tombstone reuse, and typed \`throws(MapError)\`.

Source: [`collections/map.al`](https://g-cqd.github.io/al/fr/api/source/collections-map-al)· [View collections/map.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al)

Symbols in al.std.collections.map

[MapError (enum)](https://g-cqd.github.io/al/fr/api/al-std-collections-map#maperror) [HashMap (struct)](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap)

## [MapError](https://g-cqd.github.io/al/fr/api/al-std-collections-map#maperror)

enum

```al
pub enum MapError
```

Definition: [collections/map.al:5](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L5)· [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L5)

Typed error domain for generic open-addressing [`HashMap`](#hashmap) operations.

Cases

`case table_full`

`case key_not_found`

Referenced by (7)

- [collections/map.al:52](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L52) — `) throws(MapError) {`
- [collections/map.al:54](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L54) — `if cap > keys.len || cap > vals.len || cap > states.len { throw MapError.table_full }`
- [collections/map.al:77](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L77) — `throw MapError.table_full`
- [collections/map.al:85](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L85) — `) throws(MapError) -> V {`
- [collections/map.al:87](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L87) — `if cap > keys.len || cap > vals.len || cap > states.len { throw MapError.key_not_found }`
- [collections/map.al:92](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L92) — `if st == 0 { throw MapError.key_not_found }`
- [collections/map.al:95](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L95) — `throw MapError.key_not_found`

## [HashMap](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap)

struct

```al
pub struct HashMap<K, V>
```

Definition: [collections/map.al:15](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L15)· [GitHub L15](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L15)

Pure-`al` compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with `FormalSAT`-proven power-of-two probe masking and zero-cost typed `throws(MapError)`.

Uses a power-of-two backing triplet `(keys: Span<K>, vals: Span<V>, states: Span<u8>)`
where `states[i]` is `0` (empty), `1` (occupied), or `2` (tombstone).

Fields

`let mask: usize`

`var count: usize`

Referenced by (8)

- [collections/map.al:20](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L20) — `pub fun create(mask: usize) -> HashMap\<K, V> {`
- [collections/map.al:21](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L21) — `HashMap\<K, V>(mask: mask, count: 0)`
- [collections/map.al:55](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L55) — `let start: usize = HashMap\<K, V>.slot_index(HashMap\<K, V>.hash_key(key), cap_mask: self.mask)`
- [collections/map.al:88](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L88) — `let start: usize = HashMap\<K, V>.slot_index(HashMap\<K, V>.hash_key(key), cap_mask: self.mask)`
- [collections/map.al:102](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L102) — `let start: usize = HashMap\<K, V>.slot_index(HashMap\<K, V>.hash_key(key), cap_mask: self.mask)`
- [collections/map.al:119](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L119) — `let idx: usize = HashMap\<u64, u64>.slot_index(HashMap\<u64, u64>.hash_key(0xCAFEBABE), cap_mask: m as usize)`
- [collections/map.al:129](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L129) — `var m64: HashMap\<u64, u64> = HashMap\<u64, u64>.create(mask: 31)`
- [collections/map.al:151](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L151) — `var m32f: HashMap\<u32, f32> = HashMap\<u32, f32>.create(mask: 15)`

### [HashMap.create](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-create)

method

```al
pub fun create(mask: usize) -> HashMap<K, V>
```

Definition: [collections/map.al:20](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L20)· [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L20)

Creates a table descriptor for a power-of-two capacity `cap = mask + 1`.

### [HashMap.slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-slot-index)

method 1 requires · 1 ensures

```al
pub fun slot_index(_ hash: u64, cap_mask: usize) -> usize
```

Definition: [collections/map.al:25](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L25)· [GitHub L25](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L25)

Computes an in-bounds slot index `[0, mask]` for a power-of-two capacity.

### [HashMap.hash_key](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-hash-key)

method

```al
pub fun hash_key(_ key: K) -> u64
```

Definition: [collections/map.al:34](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L34)· [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L34)

SplitMix64 / Fibonacci 64-bit mixing hash over any integer key converted to `u64`.

### [HashMap.put](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-put)

method

```al
pub fun put(mut self, mut keys: Span<K>, mut vals: Span<V>, mut states: Span<u8>, key: K, value: V) throws(MapError)
```

Definition: [collections/map.al:49](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L49)· [GitHub L49](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L49)

Inserts or overwrites `(key, value)` in the table, throwing `MapError.table_full` if saturated.

**Throws:**

- [`MapError`](#maperror) — `table_full` when no empty or tombstone slot remains.

| Parameter | Description |
| --- | --- |
| `keys` |

Backing key array (`len >= mask + 1`).

 |
| `vals` |

Backing value array (`len >= mask + 1`).

 |
| `states` |

Slot state array (`0` empty, `1` occupied, `2` tombstone).

 |
| `key` |

Key to insert or update.

 |
| `value` |

Value to store.

 |

### [HashMap.get](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-get)

method

```al
pub fun get(self, _ keys: Span<K>, _ vals: Span<V>, _ states: Span<u8>, key: K) throws(MapError) -> V
```

Definition: [collections/map.al:83](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L83)· [GitHub L83](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L83)

Looks up `key`, throwing `MapError.key_not_found` when absent.

**Throws:**

- [`MapError`](#maperror) — `key_not_found` when `key` is not in the table.

### [HashMap.remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-remove)

method

```al
pub fun remove(mut self, _ keys: Span<K>, mut states: Span<u8>, key: K) -> bool
```

Definition: [collections/map.al:99](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L99)· [GitHub L99](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L99)

Removes `key` via tombstone (`2`), returning `true` if the key existed.

[Previous Module al.std.core.error](https://g-cqd.github.io/al/fr/api/al-std-core-error) [Next Module al.std.collections.vec](https://g-cqd.github.io/al/fr/api/al-std-collections-vec)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MapError](https://g-cqd.github.io/al/fr/api/al-std-collections-map#maperror)
2. [HashMap](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap)
3. [HashMap.create](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-create)
4. [HashMap.slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-slot-index)
5. [HashMap.hash_key](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-hash-key)
6. [HashMap.put](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-put)
7. [HashMap.get](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-get)
8. [HashMap.remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-remove)
