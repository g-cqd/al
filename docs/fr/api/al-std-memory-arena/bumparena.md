# BumpArena · al.std.memory.arena · al

> Branded region bump allocator (BumpArena) and zero-copy handle (Rooted<T>). — struct in al.std.memory.arena.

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

1. [align_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#align-words)
2. [remaining_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#remaining-words)
3. [can_alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#can-alloc)
4. [create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#create)
5. [alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#alloc)
6. [reset](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#reset)
7. [run_scoped_bump](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#run-scoped-bump)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.memory.arena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena) / BumpArena

STRUCT · al.std.memory.arena

## BumpArena

[memory/arena.al:9](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L9) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L9)

```al
pub struct BumpArena
```

Branded region bump allocator (`BumpArena`) and zero-copy handle (`Rooted<T>`).

Allocates objects monotonically inside a fixed-capacity page-aligned backing region (`mmap`)
and releases the entire region in `O(1)` via `defer { HeapBuf.munmap_u64(backing) }` — zero
per-object `free`, zero GC pauses, and `FormalSAT`-proven bump cursor alignment & bounds.

Fields

`let capacity_words: usize`

`var cursor: usize`

Methods (7)

[align_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#align-words)

Rounds `words` up to an 8-word (64-byte cache-line) multiple without overflow.

[remaining_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#remaining-words)

Remaining unallocated words in `\[0, capacity_words\]`.

[can_alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#can-alloc)

Returns `true` when `words` fit inside `capacity` starting at `used`.

[create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#create)

Creates a bump cursor over `capacity_words`.

[alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#alloc)

Allocates `words` (cache-line aligned) and returns the starting word offset, or `self.capacity_words` if full.

[reset](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#reset)

O(1) bulk arena reset without releasing backing pages.

[run_scoped_bump](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#run-scoped-bump)

Exercises LIFO `defer` execution on both normal exit and early `return` with `mmap` backing.

## [align_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#align-words)

1 requires · 2 ensures FormalSAT PROVEN (3)

[L14](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L14) [GitHub L14](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L14)

```al
pub fun align_words(_ words: usize) -> usize
```

Rounds `words` up to an 8-word (64-byte cache-line) multiple without overflow.

## [remaining_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#remaining-words)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L24](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L24)

```al
pub fun remaining_words(_ capacity: usize, used: usize) -> usize
```

Remaining unallocated words in `[0, capacity_words]`.

## [can_alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#can-alloc)

1 requires · 1 ensures FormalSAT PROVEN (2)

[L33](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L33) [GitHub L33](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L33)

```al
pub fun can_alloc(_ capacity: usize, used: usize, words: usize) -> bool
```

Returns `true` when `words` fit inside `capacity` starting at `used`.

## [create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#create)

 FormalSAT VERIFIED

[L42](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L42) [GitHub L42](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L42)

```al
pub fun create(capacity_words: usize) -> BumpArena
```

Creates a bump cursor over `capacity_words`.

## [alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#alloc)

 FormalSAT VERIFIED

[L47](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L47) [GitHub L47](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L47)

```al
pub fun alloc(mut self, words: usize) -> usize
```

Allocates `words` (cache-line aligned) and returns the starting word offset, or `self.capacity_words` if full.

## [reset](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#reset)

 FormalSAT VERIFIED

[L57](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L57) [GitHub L57](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L57)

```al
pub fun reset(mut self)
```

O(1) bulk arena reset without releasing backing pages.

## [run_scoped_bump](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#run-scoped-bump)

 FormalSAT VERIFIED

[L62](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L62) [GitHub L62](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L62)

```al
pub fun run_scoped_bump(early_exit: bool, mut trace: Span<u64>) -> u64
```

Exercises LIFO `defer` execution on both normal exit and early `return` with `mmap` backing.

[Back to Module al.std.memory.arena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena) [Next in al.std.memory.arena Rooted](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/rooted)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [align_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#align-words)
2. [remaining_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#remaining-words)
3. [can_alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#can-alloc)
4. [create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#create)
5. [alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#alloc)
6. [reset](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#reset)
7. [run_scoped_bump](https://g-cqd.github.io/al/fr/api/al-std-memory-arena/bumparena#run-scoped-bump)
