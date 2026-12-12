# al.std.memory.arena · API · al

> Branded cache-line-aligned region bump allocator (`BumpArena`) and zero-copy `Rooted<T>` handles with `O(1)` `defer` teardown. (11 symbols in memory/arena.al).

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

1. [BumpArena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena)
2. [BumpArena.align_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-align-words)
3. [BumpArena.remaining_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-remaining-words)
4. [BumpArena.can_alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-can-alloc)
5. [BumpArena.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-create)
6. [BumpArena.alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-alloc)
7. [BumpArena.reset](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-reset)
8. [BumpArena.run_scoped_bump](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-run-scoped-bump)
9. [Rooted](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted)
10. [Rooted.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-create)
11. [Rooted.get](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-get)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.memory.arena

MEMORY · safe · 11 SYMBOLS · ☑ 9 VERIFIED

## al.std.memory.arena

Branded cache-line-aligned region bump allocator (\`BumpArena\`) and zero-copy \`Rooted\<T>\` handles with \`O(1)\` \`defer\` teardown.

Source: [`memory/arena.al`](https://g-cqd.github.io/al/fr/api/source/memory-arena-al)· [View memory/arena.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al)

Symbols in al.std.memory.arena

[BumpArena (struct)](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena) [Rooted (struct)](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted)

## [BumpArena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena)

struct

```al
pub struct BumpArena
```

Definition: [memory/arena.al:9](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L9)· [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L9)

Branded region bump allocator ([`BumpArena`](#bumparena)) and zero-copy handle (`Rooted<T>`).

Allocates objects monotonically inside a fixed-capacity page-aligned backing region (`mmap`)
and releases the entire region in `O(1)` via `defer { HeapBuf.munmap_u64(backing) }` — zero
per-object `free`, zero GC pauses, and `FormalSAT`-proven bump cursor alignment & bounds.

Fields

`let capacity_words: usize`

`var cursor: usize`

Referenced by (9)

- [memory/arena.al:42](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L42) — `pub fun create(capacity_words: usize) -> BumpArena {`
- [memory/arena.al:43](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L43) — `BumpArena(capacity_words: capacity_words, cursor: 0)`
- [memory/arena.al:49](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L49) — `let aligned: usize = BumpArena.align_words(words)`
- [memory/arena.al:71](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L71) — `var region: BumpArena = BumpArena.create(capacity_words: 256)`
- [memory/arena.al:107](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L107) — `let a: usize = BumpArena.align_words(n as usize)`
- [memory/arena.al:108](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L108) — `(a & 7) == 0 && a >= (n as usize) && BumpArena.can_alloc(128, used: 0, words: a)`
- [memory/arena.al:112](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L112) — `var region: BumpArena = BumpArena.create(capacity_words: 64)`
- [memory/arena.al:123](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L123) — `let sum_norm: u64 = BumpArena.run_scoped_bump(early_exit: false, mut trace_norm)`
- [memory/arena.al:124](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L124) — `let sum_early: u64 = BumpArena.run_scoped_bump(early_exit: true, mut trace_early)`

### [BumpArena.align_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-align-words)

method 1 requires · 2 ensures ☑ FormalSAT PROVEN (3)

```al
pub fun align_words(_ words: usize) -> usize
```

Definition: [memory/arena.al:14](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L14)· [GitHub L14](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L14)

Rounds `words` up to an 8-word (64-byte cache-line) multiple without overflow.

Referenced by (2)

- [memory/arena.al:49](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L49) — `let aligned: usize = BumpArena.align_words(words)`
- [memory/arena.al:107](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L107) — `let a: usize = BumpArena.align_words(n as usize)`

### [BumpArena.remaining_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-remaining-words)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun remaining_words(_ capacity: usize, used: usize) -> usize
```

Definition: [memory/arena.al:24](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L24)· [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L24)

Remaining unallocated words in `[0, capacity_words]`.

### [BumpArena.can_alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-can-alloc)

method 1 requires · 1 ensures ☑ FormalSAT PROVEN (2)

```al
pub fun can_alloc(_ capacity: usize, used: usize, words: usize) -> bool
```

Definition: [memory/arena.al:33](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L33)· [GitHub L33](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L33)

Returns `true` when `words` fit inside `capacity` starting at `used`.

Referenced by (1)

- [memory/arena.al:108](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L108) — `(a & 7) == 0 && a >= (n as usize) && BumpArena.can_alloc(128, used: 0, words: a)`

### [BumpArena.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-create)

method ☑ FormalSAT VERIFIED

```al
pub fun create(capacity_words: usize) -> BumpArena
```

Definition: [memory/arena.al:42](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L42)· [GitHub L42](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L42)

Creates a bump cursor over `capacity_words`.

Referenced by (2)

- [memory/arena.al:71](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L71) — `var region: BumpArena = BumpArena.create(capacity_words: 256)`
- [memory/arena.al:112](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L112) — `var region: BumpArena = BumpArena.create(capacity_words: 64)`

### [BumpArena.alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-alloc)

method ☑ FormalSAT VERIFIED

```al
pub fun alloc(mut self, words: usize) -> usize
```

Definition: [memory/arena.al:47](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L47)· [GitHub L47](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L47)

Allocates `words` (cache-line aligned) and returns the starting word offset, or `self.capacity_words` if full.

### [BumpArena.reset](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-reset)

method ☑ FormalSAT VERIFIED

```al
pub fun reset(mut self)
```

Definition: [memory/arena.al:57](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L57)· [GitHub L57](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L57)

O(1) bulk arena reset without releasing backing pages.

### [BumpArena.run_scoped_bump](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-run-scoped-bump)

method ☑ FormalSAT VERIFIED

```al
pub fun run_scoped_bump(early_exit: bool, mut trace: Span<u64>) -> u64
```

Definition: [memory/arena.al:62](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L62)· [GitHub L62](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L62)

Exercises LIFO `defer` execution on both normal exit and early `return` with `mmap` backing.

Referenced by (2)

- [memory/arena.al:123](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L123) — `let sum_norm: u64 = BumpArena.run_scoped_bump(early_exit: false, mut trace_norm)`
- [memory/arena.al:124](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L124) — `let sum_early: u64 = BumpArena.run_scoped_bump(early_exit: true, mut trace_early)`

## [Rooted](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted)

struct

```al
pub struct Rooted<T>
```

Definition: [memory/arena.al:84](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L84)· [GitHub L84](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L84)

Zero-copy arena-owned handle (`Rooted<T>`) preserving ownership invariants across transfers.

Fields

`let offset: usize`

`let value: T`

Referenced by (3)

- [memory/arena.al:93](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L93) — `pub fun create(offset: usize, _ value: T) -> Rooted\<T> {`
- [memory/arena.al:94](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L94) — `Rooted\<T>(offset: offset, value: value)`
- [memory/arena.al:117](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L117) — `let rooted: Rooted\<u64> = Rooted\<u64>.create(offset: o2, 777)`

### [Rooted.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-create)

method ☑ FormalSAT VERIFIED

```al
pub fun create(offset: usize, _ value: T) -> Rooted<T>
```

Definition: [memory/arena.al:93](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L93)· [GitHub L93](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L93)

Wraps `value` located at word `offset` inside a [`BumpArena`](#bumparena) as a zero-copy handle.

**Returns:** Rooted handle carrying `value` and its arena `offset`.

| Parameter | Description |
| --- | --- |
| `offset` |

Starting word offset inside the owning arena.

 |
| `value` |

Value stored at `offset`.

 |

### [Rooted.get](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-get)

method ☑ FormalSAT VERIFIED

```al
pub fun get(self) -> T
```

Definition: [memory/arena.al:100](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L100)· [GitHub L100](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L100)

Reads the value carried by this [`Rooted`](#rooted) handle.

**Returns:** Stored value `T`.

[Previous Module al.std.collections.vec](https://g-cqd.github.io/al/fr/api/al-std-collections-vec) [Next Module al.std.concurrency.atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [BumpArena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena)
2. [BumpArena.align_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-align-words)
3. [BumpArena.remaining_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-remaining-words)
4. [BumpArena.can_alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-can-alloc)
5. [BumpArena.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-create)
6. [BumpArena.alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-alloc)
7. [BumpArena.reset](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-reset)
8. [BumpArena.run_scoped_bump](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-run-scoped-bump)
9. [Rooted](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted)
10. [Rooted.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-create)
11. [Rooted.get](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-get)
