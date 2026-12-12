# al.std.memory.arena · API · al

> API documentation for al.std.memory.arena (11 symbols) in memory/arena.al.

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
2. [BumpArena.align_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-align_words)
3. [BumpArena.remaining_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-remaining_words)
4. [BumpArena.can_alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-can_alloc)
5. [BumpArena.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-create)
6. [BumpArena.alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-alloc)
7. [BumpArena.reset](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-reset)
8. [BumpArena.run_scoped_bump](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-run_scoped_bump)
9. [Rooted](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted)
10. [Rooted.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-create)
11. [Rooted.get](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-get)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.memory.arena

MEMORY · safe · 11 SYMBOLS

## al.std.memory.arena

Source: [`memory/arena.al`](https://g-cqd.github.io/al/fr/api/source/memory-arena-al) · [View memory/arena.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al)

## BumpArena {#bumparena}

`struct`

```al
public struct BumpArena
```

**Definition:** [`memory/arena.al:8`](/fr/api/source/memory-arena-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L8)

Branded region bump allocator ([`BumpArena`](#bumparena)) and zero-copy handle (`Rooted<T>`).

Allocates objects monotonically inside a fixed-capacity page-aligned backing region (`mmap`)
and releases the entire region in `O(1)` via `defer { HeapBuf.munmap_u64(backing) }` — zero
per-object `free`, zero GC pauses, and `FormalSAT`-proven bump cursor alignment & bounds.

**Referenced by (9):**

- [`memory/arena.al:41`](/fr/api/source/memory-arena-al#L41) — `pub fun create(capacity_words: usize) -> BumpArena {`
- [`memory/arena.al:42`](/fr/api/source/memory-arena-al#L42) — `BumpArena(capacity_words: capacity_words, cursor: 0)`
- [`memory/arena.al:48`](/fr/api/source/memory-arena-al#L48) — `let aligned: usize = BumpArena.align_words(words)`
- [`memory/arena.al:70`](/fr/api/source/memory-arena-al#L70) — `var region: BumpArena = BumpArena.create(capacity_words: 256)`
- [`memory/arena.al:98`](/fr/api/source/memory-arena-al#L98) — `let a: usize = BumpArena.align_words(n as usize)`
- [`memory/arena.al:99`](/fr/api/source/memory-arena-al#L99) — `(a & 7) == 0 && a >= (n as usize) && BumpArena.can_alloc(128, used: 0, words: a)`
- [`memory/arena.al:103`](/fr/api/source/memory-arena-al#L103) — `var region: BumpArena = BumpArena.create(capacity_words: 64)`
- [`memory/arena.al:114`](/fr/api/source/memory-arena-al#L114) — `let sum_norm: u64 = BumpArena.run_scoped_bump(early_exit: false, mut trace_norm)`
- [`memory/arena.al:115`](/fr/api/source/memory-arena-al#L115) — `let sum_early: u64 = BumpArena.run_scoped_bump(early_exit: true, mut trace_early)`

---

### BumpArena.align_words {#bumparena-align_words}

`method` · `1 requires · 2 ensures` · **☑ FormalSAT PROVEN (3)**

```al
fun BumpArena.align_words(words: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`memory/arena.al:13`](/fr/api/source/memory-arena-al#L13) · [GitHub `L13`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L13)

Rounds `words` up to an 8-word (64-byte cache-line) multiple without overflow.

**Referenced by (2):**

- [`memory/arena.al:48`](/fr/api/source/memory-arena-al#L48) — `let aligned: usize = BumpArena.align_words(words)`
- [`memory/arena.al:98`](/fr/api/source/memory-arena-al#L98) — `let a: usize = BumpArena.align_words(n as usize)`

---

### BumpArena.remaining_words {#bumparena-remaining_words}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun BumpArena.remaining_words(capacity: named(name: "usize", args: []), used: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`memory/arena.al:23`](/fr/api/source/memory-arena-al#L23) · [GitHub `L23`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L23)

Remaining unallocated words in `[0, capacity_words]`.

---

### BumpArena.can_alloc {#bumparena-can_alloc}

`method` · `1 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun BumpArena.can_alloc(capacity: named(name: "usize", args: []), used: named(name: "usize", args: []), words: named(name: "usize", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`memory/arena.al:32`](/fr/api/source/memory-arena-al#L32) · [GitHub `L32`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L32)

Returns `true` when `words` fit inside `capacity` starting at `used`.

**Referenced by (1):**

- [`memory/arena.al:99`](/fr/api/source/memory-arena-al#L99) — `(a & 7) == 0 && a >= (n as usize) && BumpArena.can_alloc(128, used: 0, words: a)`

---

### BumpArena.create {#bumparena-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun BumpArena.create(capacity_words: named(name: "usize", args: [])) -> named(name: "BumpArena", args: [])
```

**Definition:** [`memory/arena.al:41`](/fr/api/source/memory-arena-al#L41) · [GitHub `L41`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L41)

Creates a bump cursor over `capacity_words`.

**Referenced by (2):**

- [`memory/arena.al:70`](/fr/api/source/memory-arena-al#L70) — `var region: BumpArena = BumpArena.create(capacity_words: 256)`
- [`memory/arena.al:103`](/fr/api/source/memory-arena-al#L103) — `var region: BumpArena = BumpArena.create(capacity_words: 64)`

---

### BumpArena.alloc {#bumparena-alloc}

`method` · **☑ FormalSAT VERIFIED**

```al
fun BumpArena.alloc(mut self, words: named(name: "usize", args: [])) -> named(name: "usize", args: [])
```

**Definition:** [`memory/arena.al:46`](/fr/api/source/memory-arena-al#L46) · [GitHub `L46`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L46)

Allocates `words` (cache-line aligned) and returns the starting word offset, or `self.capacity_words` if full.

---

### BumpArena.reset {#bumparena-reset}

`method` · **☑ FormalSAT VERIFIED**

```al
fun BumpArena.reset(mut self)
```

**Definition:** [`memory/arena.al:56`](/fr/api/source/memory-arena-al#L56) · [GitHub `L56`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L56)

O(1) bulk arena reset without releasing backing pages.

---

### BumpArena.run_scoped_bump {#bumparena-run_scoped_bump}

`method` · **☑ FormalSAT VERIFIED**

```al
fun BumpArena.run_scoped_bump(early_exit: named(name: "bool", args: []), mut trace: named(name: "Span", args: [AlParse.TypeExpr.named(name: "u64", args: [])])) -> named(name: "u64", args: [])
```

**Definition:** [`memory/arena.al:61`](/fr/api/source/memory-arena-al#L61) · [GitHub `L61`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L61)

Exercises LIFO `defer` execution on both normal exit and early `return` with `mmap` backing.

**Referenced by (2):**

- [`memory/arena.al:114`](/fr/api/source/memory-arena-al#L114) — `let sum_norm: u64 = BumpArena.run_scoped_bump(early_exit: false, mut trace_norm)`
- [`memory/arena.al:115`](/fr/api/source/memory-arena-al#L115) — `let sum_early: u64 = BumpArena.run_scoped_bump(early_exit: true, mut trace_early)`

---

## Rooted {#rooted}

`struct`

```al
public struct Rooted
```

**Definition:** [`memory/arena.al:83`](/fr/api/source/memory-arena-al#L83) · [GitHub `L83`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L83)

Zero-copy arena-owned handle (`Rooted<T>`) preserving ownership invariants across transfers.

**Referenced by (3):**

- [`memory/arena.al:87`](/fr/api/source/memory-arena-al#L87) — `pub fun create(offset: usize, _ value: T) -> Rooted<T> {`
- [`memory/arena.al:88`](/fr/api/source/memory-arena-al#L88) — `Rooted<T>(offset: offset, value: value)`
- [`memory/arena.al:108`](/fr/api/source/memory-arena-al#L108) — `let rooted: Rooted<u64> = Rooted<u64>.create(offset: o2, 777)`

---

### Rooted.create {#rooted-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Rooted.create(offset: named(name: "usize", args: []), value: named(name: "T", args: [])) -> named(name: "Rooted", args: [AlParse.TypeExpr.named(name: "T", args: [])])
```

**Definition:** [`memory/arena.al:41`](/fr/api/source/memory-arena-al#L41) · [GitHub `L41`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L41)

Creates a bump cursor over `capacity_words`.

---

### Rooted.get {#rooted-get}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Rooted.get(self) -> named(name: "T", args: [])
```

**Definition:** [`memory/arena.al:91`](/fr/api/source/memory-arena-al#L91) · [GitHub `L91`](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al#L91)

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [BumpArena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena)
2. [BumpArena.align_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-align_words)
3. [BumpArena.remaining_words](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-remaining_words)
4. [BumpArena.can_alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-can_alloc)
5. [BumpArena.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-create)
6. [BumpArena.alloc](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-alloc)
7. [BumpArena.reset](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-reset)
8. [BumpArena.run_scoped_bump](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#bumparena-run_scoped_bump)
9. [Rooted](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted)
10. [Rooted.create](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-create)
11. [Rooted.get](https://g-cqd.github.io/al/fr/api/al-std-memory-arena#rooted-get)
