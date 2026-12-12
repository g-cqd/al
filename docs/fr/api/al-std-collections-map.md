# al.std.collections.map · API · al

> Compile-time monomorphized generic open-addressing hash table (HashMap<K, V>) with Fibonacci hashing, tombstone reuse, and typed throws(MapError). (8 symbols in collections/map.al).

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

Compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with Fibonacci hashing, tombstone reuse, and typed `throws(MapError)`.

Source [collections/map.al](https://g-cqd.github.io/al/fr/api/source/collections-map-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al)

Topics

Structures

[HashMap](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap)

Pure-`al` compile-time monomorphized generic open-addressing hash table (`HashMap\<K, V>`) with `FormalSAT`-proven power-of-two probe masking and zero-cost typed `throws(MapError)`.

Enumerations

[MapError](https://g-cqd.github.io/al/fr/api/al-std-collections-map#maperror)

Typed error domain for generic open-addressing `HashMap` operations.

## [MapError](https://g-cqd.github.io/al/fr/api/al-std-collections-map#maperror)

enum

[collections/map.al:5](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L5) [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L5)

```al
pub enum MapError
```

Typed error domain for generic open-addressing [`HashMap`](#hashmap) operations.

Cases

`case table_full`

`case key_not_found`

## [HashMap](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap)

struct

[collections/map.al:15](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L15) [GitHub L15](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L15)

```al
pub struct HashMap<K, V>
```

Pure-`al` compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with `FormalSAT`-proven power-of-two probe masking and zero-cost typed `throws(MapError)`.

Uses a power-of-two backing triplet `(keys: Span<K>, vals: Span<V>, states: Span<u8>)`
where `states[i]` is `0` (empty), `1` (occupied), or `2` (tombstone).

Fields

`let mask: usize`

`var count: usize`

Methods

### [HashMap.create](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-create)

method

[collections/map.al:20](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L20) [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L20)

```al
pub fun create(mask: usize) -> HashMap<K, V>
```

Creates a table descriptor for a power-of-two capacity `cap = mask + 1`.

### [HashMap.slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-slot-index)

method 1 requires · 1 ensures

[collections/map.al:25](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L25) [GitHub L25](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L25)

```al
pub fun slot_index(_ hash: u64, cap_mask: usize) -> usize
```

Computes an in-bounds slot index `[0, mask]` for a power-of-two capacity.

### [HashMap.hash_key](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-hash-key)

method

[collections/map.al:34](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L34)

```al
pub fun hash_key(_ key: K) -> u64
```

SplitMix64 / Fibonacci 64-bit mixing hash over any integer key converted to `u64`.

### [HashMap.put](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-put)

method

[collections/map.al:49](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L49) [GitHub L49](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L49)

```al
pub fun put(mut self, mut keys: Span<K>, mut vals: Span<V>, mut states: Span<u8>, key: K, value: V) throws(MapError)
```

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

[collections/map.al:83](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L83) [GitHub L83](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L83)

```al
pub fun get(self, _ keys: Span<K>, _ vals: Span<V>, _ states: Span<u8>, key: K) throws(MapError) -> V
```

Looks up `key`, throwing `MapError.key_not_found` when absent.

**Throws:**

- [`MapError`](#maperror) — `key_not_found` when `key` is not in the table.

### [HashMap.remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map#hashmap-remove)

method

[collections/map.al:99](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L99) [GitHub L99](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L99)

```al
pub fun remove(mut self, _ keys: Span<K>, mut states: Span<u8>, key: K) -> bool
```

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
