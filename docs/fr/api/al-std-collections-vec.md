# al.std.collections.vec · API · al

> Compile-time monomorphized generic growable vector (`Vec<T>`) with `FormalSAT`-proven capacity bounds and typed `throws(VecError)`. (9 symbols in collections/vec.al).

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

1. [VecError](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecerror)
2. [Vec](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec)
3. [Vec.create](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-create)
4. [Vec.next_capacity](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-next-capacity)
5. [Vec.index_in_bounds](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-index-in-bounds)
6. [Vec.push](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-push)
7. [Vec.get](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-get)
8. [Vec.pop](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-pop)
9. [Vec.reverse](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-reverse)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.collections.vec

COLLECTIONS · safe · 9 SYMBOLS · ☑ 7 VERIFIED

## al.std.collections.vec

Compile-time monomorphized generic growable vector (\`Vec\<T>\`) with \`FormalSAT\`-proven capacity bounds and typed \`throws(VecError)\`.

Source: [`collections/vec.al`](https://g-cqd.github.io/al/fr/api/source/collections-vec-al)· [View collections/vec.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al)

Symbols in al.std.collections.vec

[VecError (enum)](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecerror) [Vec (struct)](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec)

## [VecError](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecerror)

enum

```al
pub enum VecError
```

Definition: [collections/vec.al:5](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L5)· [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L5)

Typed error domain for checked generic [`Vec`](#vec) operations.

Cases

`case capacity_exceeded`

`case out_of_bounds(usize)`

`case empty`

Referenced by (6)

- [collections/vec.al:51](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L51) — `pub fun push(mut self, mut storage: Span\<T>, _ value: T) throws(VecError) {`
- [collections/vec.al:53](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L53) — `throw VecError.capacity_exceeded`
- [collections/vec.al:65](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L65) — `pub fun get(self, _ storage: Span\<T>, at index: usize) throws(VecError) -> T {`
- [collections/vec.al:67](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L67) — `throw VecError.out_of_bounds(index)`
- [collections/vec.al:73](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L73) — `pub fun pop(mut self, _ storage: Span\<T>) throws(VecError) -> T {`
- [collections/vec.al:75](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L75) — `throw VecError.empty`

## [Vec](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec)

struct

```al
pub struct Vec<T>
```

Definition: [collections/vec.al:13](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L13)· [GitHub L13](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L13)

Pure-`al` compile-time monomorphized generic vector (`Vec<T>`) with `FormalSAT`-proven capacity growth, bounds checks, and zero-cost typed `throws(VecError)` accessors.

Fields

`var len: usize`

`let cap: usize`

Referenced by (7)

- [collections/vec.al:18](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L18) — `pub fun create(capacity: usize) -> Vec\<T> {`
- [collections/vec.al:19](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L19) — `Vec\<T>(len: 0, cap: capacity)`
- [collections/vec.al:98](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L98) — `let next: usize = Vec\<u64>.next_capacity(c as usize, min_needed: (c as usize) + 1)`
- [collections/vec.al:99](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L99) — `next >= (c as usize) + 1 && Vec\<u64>.index_in_bounds(c as usize, length: next)`
- [collections/vec.al:105](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L105) — `var v64: Vec\<u64> = Vec\<u64>.create(capacity: 8)`
- [collections/vec.al:112](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L112) — `var v32: Vec\<u32> = Vec\<u32>.create(capacity: 4)`
- [collections/vec.al:118](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L118) — `var vf32: Vec\<f32> = Vec\<f32>.create(capacity: 4)`

### [Vec.create](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-create)

method ☑ FormalSAT VERIFIED

```al
pub fun create(capacity: usize) -> Vec<T>
```

Definition: [collections/vec.al:18](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L18)· [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L18)

Creates an empty vector metadata cursor over a backing `Span<T>` of `capacity` elements.

### [Vec.next_capacity](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-next-capacity)

method 2 requires · 2 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun next_capacity(_ current: usize, min_needed: usize) -> usize
```

Definition: [collections/vec.al:27](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L27)· [GitHub L27](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L27)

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

### [Vec.index_in_bounds](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-index-in-bounds)

method 1 ensures ☑ FormalSAT PROVEN (1)

```al
pub fun index_in_bounds(_ index: usize, length: usize) -> bool
```

Definition: [collections/vec.al:39](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L39)· [GitHub L39](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L39)

Returns `true` when `index` is strictly within `[0, length)`.

### [Vec.push](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-push)

method ☑ FormalSAT VERIFIED

```al
pub fun push(mut self, mut storage: Span<T>, _ value: T) throws(VecError)
```

Definition: [collections/vec.al:51](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L51)· [GitHub L51](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L51)

Appends `value` into `storage` at `self.len`, throwing [`VecError`](#vecerror) if full.

**Throws:**

- [`VecError`](#vecerror) — `capacity_exceeded` when `self.len >= storage.len`.

| Parameter | Description |
| --- | --- |
| `storage` |

Backing mutable `Span<T>`.

 |
| `value` |

Element to append.

 |

### [Vec.get](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-get)

method ☑ FormalSAT VERIFIED

```al
pub fun get(self, _ storage: Span<T>, at index: usize) throws(VecError) -> T
```

Definition: [collections/vec.al:65](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L65)· [GitHub L65](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L65)

Reads element at `index`, throwing `VecError.out_of_bounds(index)` if out of range.

**Returns:** Element value at `storage[index]`.

**Throws:**

- [`VecError`](#vecerror) — `out_of_bounds` when `index >= self.len`.

| Parameter | Description |
| --- | --- |
| `storage` |

Backing `Span<T>`.

 |
| `index` |

Zero-based element index.

 |

### [Vec.pop](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-pop)

method ☑ FormalSAT VERIFIED

```al
pub fun pop(mut self, _ storage: Span<T>) throws(VecError) -> T
```

Definition: [collections/vec.al:73](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L73)· [GitHub L73](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L73)

Pops and returns the last element, throwing `VecError.empty` when empty.

### [Vec.reverse](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-reverse)

method ☑ FormalSAT VERIFIED

```al
pub fun reverse(self, mut storage: Span<T>)
```

Definition: [collections/vec.al:82](https://g-cqd.github.io/al/fr/api/source/collections-vec-al#L82)· [GitHub L82](https://github.com/g-cqd/al/blob/main/stdlib/collections/vec.al#L82)

Reverses `storage[0..<self.len]` in place.

[Previous Module al.std.collections.map](https://g-cqd.github.io/al/fr/api/al-std-collections-map) [Next Module al.std.memory.arena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [VecError](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vecerror)
2. [Vec](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec)
3. [Vec.create](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-create)
4. [Vec.next_capacity](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-next-capacity)
5. [Vec.index_in_bounds](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-index-in-bounds)
6. [Vec.push](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-push)
7. [Vec.get](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-get)
8. [Vec.pop](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-pop)
9. [Vec.reverse](https://g-cqd.github.io/al/fr/api/al-std-collections-vec#vec-reverse)
