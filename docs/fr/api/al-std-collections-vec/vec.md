# Vec · al.std.collections.vec · al

> Pure-al compile-time monomorphized generic vector (Vec<T>) with FormalSAT-proven capacity growth, bounds checks, and zero-cost typed throws(VecError) accessors. — struct in al.std.collections.vec.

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

1. [create](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#create)
2. [next_capacity](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#next-capacity)
3. [index_in_bounds](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#index-in-bounds)
4. [push](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#push)
5. [get](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#get)
6. [pop](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#pop)
7. [reverse](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#reverse)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.collections.vec](https://g-cqd.github.io/al/fr/api/al-std-collections-vec) / Vec

STRUCT · al.std.collections.vec

## Vec

[collections/vec.al:13](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L13) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L13)

```al
pub struct Vec<T>
```

Pure-`al` compile-time monomorphized generic vector (`Vec<T>`) with `FormalSAT`-proven capacity growth, bounds checks, and zero-cost typed `throws(VecError)` accessors.

Fields

`var len: usize`

`let cap: usize`

Methods (7)

[create](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#create)

Creates an empty vector metadata cursor over a backing `Span\<T>` of `capacity` elements.

[next_capacity](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#next-capacity)

Computes next geometric growth capacity (`max(min_needed, cap \* 2)`) without overflow.

[index_in_bounds](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#index-in-bounds)

Returns `true` when `index` is strictly within `\[0, length)`.

[push](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#push)

Appends `value` into `storage` at `self.len`, throwing `VecError` if full.

[get](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#get)

Reads element at `index`, throwing `VecError.out_of_bounds(index)` if out of range.

[pop](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#pop)

Pops and returns the last element, throwing `VecError.empty` when empty.

[reverse](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#reverse)

Reverses `storage\[0..\<self.len\]` in place.

## [create](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#create)

 FormalSAT VERIFIED

[L18](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L18) [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L18)

```al
pub fun create(capacity: usize) -> Vec<T>
```

Creates an empty vector metadata cursor over a backing `Span<T>` of `capacity` elements.

## [next_capacity](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#next-capacity)

2 requires · 2 ensures FormalSAT PROVEN (3)

[L27](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L27) [GitHub L27](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L27)

```al
pub fun next_capacity(_ current: usize, min_needed: usize) -> usize
```

Computes next geometric growth capacity (`max(min_needed, cap * 2)`) without overflow.

**Returns:** New capacity `>= max(current, min_needed)`.

| Parameter | Description |
| --- | --- |
| `current` |

Current capacity in elements.

 |
| `min_needed` |

Minimum required capacity.

 |

## [index_in_bounds](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#index-in-bounds)

1 ensures FormalSAT PROVEN (1)

[L39](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L39) [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L39)

```al
pub fun index_in_bounds(_ index: usize, length: usize) -> bool
```

Returns `true` when `index` is strictly within `[0, length)`.

## [push](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#push)

 FormalSAT VERIFIED

[L51](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L51) [GitHub L51](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L51)

```al
pub fun push(mut self, mut storage: Span<T>, _ value: T) throws(VecError)
```

Appends `value` into `storage` at `self.len`, throwing [`VecError`](/fr/api/al-std-collections-vec/vecerror) if full.

**Throws:**

- [`VecError`](/fr/api/al-std-collections-vec/vecerror) — `capacity_exceeded` when `self.len >= storage.len`.

| Parameter | Description |
| --- | --- |
| `storage` |

Backing mutable `Span<T>`.

 |
| `value` |

Element to append.

 |

## [get](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#get)

 FormalSAT VERIFIED

[L65](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L65) [GitHub L65](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L65)

```al
pub fun get(self, _ storage: Span<T>, at index: usize) throws(VecError) -> T
```

Reads element at `index`, throwing `VecError.out_of_bounds(index)` if out of range.

**Returns:** Element value at `storage[index]`.

**Throws:**

- [`VecError`](/fr/api/al-std-collections-vec/vecerror) — `out_of_bounds` when `index >= self.len`.

| Parameter | Description |
| --- | --- |
| `storage` |

Backing `Span<T>`.

 |
| `index` |

Zero-based element index.

 |

## [pop](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#pop)

 FormalSAT VERIFIED

[L73](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L73) [GitHub L73](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L73)

```al
pub fun pop(mut self, _ storage: Span<T>) throws(VecError) -> T
```

Pops and returns the last element, throwing `VecError.empty` when empty.

## [reverse](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#reverse)

 FormalSAT VERIFIED

[L82](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L82) [GitHub L82](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L82)

```al
pub fun reverse(self, mut storage: Span<T>)
```

Reverses `storage[0..<self.len]` in place.

[Previous in al.std.collections.vec VecError](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vecerror)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [create](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#create)
2. [next_capacity](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#next-capacity)
3. [index_in_bounds](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#index-in-bounds)
4. [push](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#push)
5. [get](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#get)
6. [pop](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#pop)
7. [reverse](https://g-cqd.github.io/al/fr/api/al-std-collections-vec/vec#reverse)
