# HashMap · al.std.collections.map · al

> Pure-al compile-time monomorphized generic open-addressing hash table (HashMap<K, V>) with FormalSAT-proven power-of-two probe masking and zero-cost typed throws(MapError). — struct in al.std.collections.map.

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

1. [create](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#create)
2. [slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#slot-index)
3. [hash_key](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#hash-key)
4. [put](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#put)
5. [get](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#get)
6. [remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#remove)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.collections.map](https://g-cqd.github.io/al/fr/api/al-std-collections-map) / HashMap

STRUCT · al.std.collections.map

## HashMap

[collections/map.al:15](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L15) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L15)

```al
pub struct HashMap<K, V>
```

Pure-`al` compile-time monomorphized generic open-addressing hash table (`HashMap<K, V>`) with `FormalSAT`-proven power-of-two probe masking and zero-cost typed `throws(MapError)`.

Uses a power-of-two backing triplet `(keys: Span<K>, vals: Span<V>, states: Span<u8>)`
where `states[i]` is `0` (empty), `1` (occupied), or `2` (tombstone).

Fields

`let mask: usize`

`var count: usize`

Methods (6)

[create](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#create)

Creates a table descriptor for a power-of-two capacity `cap = mask + 1`.

[slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#slot-index)

Computes an in-bounds slot index `\[0, mask\]` for a power-of-two capacity.

[hash_key](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#hash-key)

SplitMix64 / Fibonacci 64-bit mixing hash over any integer key converted to `u64`.

[put](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#put)

Inserts or overwrites `(key, value)` in the table, throwing `MapError.table_full` if saturated.

[get](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#get)

Looks up `key`, throwing `MapError.key_not_found` when absent.

[remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#remove)

Removes `key` via tombstone (`2`), returning `true` if the key existed.

## [create](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#create)

[L20](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L20) [GitHub L20](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L20)

```al
pub fun create(mask: usize) -> HashMap<K, V>
```

Creates a table descriptor for a power-of-two capacity `cap = mask + 1`.

## [slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#slot-index)

1 requires · 1 ensures

[L25](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L25) [GitHub L25](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L25)

```al
pub fun slot_index(_ hash: u64, cap_mask: usize) -> usize
```

Computes an in-bounds slot index `[0, mask]` for a power-of-two capacity.

## [hash_key](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#hash-key)

[L34](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L34) [GitHub L34](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L34)

```al
pub fun hash_key(_ key: K) -> u64
```

SplitMix64 / Fibonacci 64-bit mixing hash over any integer key converted to `u64`.

## [put](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#put)

[L49](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L49) [GitHub L49](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L49)

```al
pub fun put(mut self, mut keys: Span<K>, mut vals: Span<V>, mut states: Span<u8>, key: K, value: V) throws(MapError)
```

Inserts or overwrites `(key, value)` in the table, throwing `MapError.table_full` if saturated.

**Throws:**

- [`MapError`](/fr/api/al-std-collections-map/maperror) — `table_full` when no empty or tombstone slot remains.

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

## [get](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#get)

[L83](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L83) [GitHub L83](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L83)

```al
pub fun get(self, _ keys: Span<K>, _ vals: Span<V>, _ states: Span<u8>, key: K) throws(MapError) -> V
```

Looks up `key`, throwing `MapError.key_not_found` when absent.

**Throws:**

- [`MapError`](/fr/api/al-std-collections-map/maperror) — `key_not_found` when `key` is not in the table.

## [remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#remove)

[L99](https://g-cqd.github.io/al/fr/api/source/collections-map-al#L99) [GitHub L99](https://github.com/g-cqd/al/blob/main/stdlib/collections/map.al#L99)

```al
pub fun remove(mut self, _ keys: Span<K>, mut states: Span<u8>, key: K) -> bool
```

Removes `key` via tombstone (`2`), returning `true` if the key existed.

[Previous in al.std.collections.map MapError](https://g-cqd.github.io/al/fr/api/al-std-collections-map/maperror)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [create](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#create)
2. [slot_index](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#slot-index)
3. [hash_key](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#hash-key)
4. [put](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#put)
5. [get](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#get)
6. [remove](https://g-cqd.github.io/al/fr/api/al-std-collections-map/hashmap#remove)
