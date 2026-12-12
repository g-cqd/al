# al.std.concurrency.atomic · API · al

> Hardware atomic primitives (Atomic<T>) lowering to ARM64 LSE (LDAR/STLR/LDADDAL/CASAL) and ABA-safe CAS packing. (9 symbols in concurrency/atomic.al).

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

1. [MemoryOrder](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder)
2. [MemoryOrder.has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-acquire)
3. [MemoryOrder.has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-release)
4. [Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)
5. [Atomic.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-create)
6. [Atomic.pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-pack-aba)
7. [Atomic.unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-index)
8. [Atomic.unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-gen)
9. [Atomic.cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-cas-step)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.atomic

CONCURRENCY · safe · 9 SYMBOLS · 7 VERIFIED

## al.std.concurrency.atomic

Hardware atomic primitives (`Atomic<T>`) lowering to ARM64 LSE (`LDAR`/`STLR`/`LDADDAL`/`CASAL`) and ABA-safe CAS packing.

Source [concurrency/atomic.al](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al)

Topics

Structures

[Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)

Hardware lock-free atomic value (`Atomic\<T>`) lowering directly to ARM64 LSE instructions: - `load()` -> `load atomic acquire` (`LDAR`) - `store(v)` -> `store atomic release` (`STLR`) - `fetch_add(d)` -> `atomicrmw add acq_rel` (`LDADDAL`) - `fetch_sub(d)` -> `atomicrmw sub acq_rel` (`LDADDAL`) - `compare_exchange()` -> `cmpxchg acq_rel acquire` (`CASAL`)

Enumerations

[MemoryOrder](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder)

C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic\<T>`.

## [MemoryOrder](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder)

enum

[concurrency/atomic.al:5](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L5) [GitHub L5](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L5)

```al
pub enum MemoryOrder: u8
```

C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic<T>`.

Cases

`case relaxed`

`case acquire`

`case release`

`case acq_rel`

`case seq_cst`

Methods

### [MemoryOrder.has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-acquire)

method 1 requires · 1 ensures FormalSAT PROVEN (1)

[concurrency/atomic.al:13](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L13) [GitHub L13](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L13)

```al
pub fun has_acquire(_ order: u8) -> bool
```

Returns `true` when `order` guarantees acquire visibility for subsequent reads.

### [MemoryOrder.has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-release)

method 1 requires · 1 ensures FormalSAT PROVEN (1)

[concurrency/atomic.al:22](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L22) [GitHub L22](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L22)

```al
pub fun has_release(_ order: u8) -> bool
```

Returns `true` when `order` guarantees release visibility for prior writes.

## [Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)

struct

[concurrency/atomic.al:37](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L37) [GitHub L37](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L37)

```al
pub struct Atomic<T>
```

Hardware lock-free atomic value (`Atomic<T>`) lowering directly to ARM64 LSE instructions: - `load()` -> `load atomic acquire` (`LDAR`) - `store(v)` -> `store atomic release` (`STLR`) - `fetch_add(d)` -> `atomicrmw add acq_rel` (`LDADDAL`) - `fetch_sub(d)` -> `atomicrmw sub acq_rel` (`LDADDAL`) - `compare_exchange()` -> `cmpxchg acq_rel acquire` (`CASAL`)

Fields

`var value: T`

Methods

### [Atomic.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-create)

method FormalSAT VERIFIED

[concurrency/atomic.al:41](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L41) [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L41)

```al
pub fun create(_ initial: T) -> Atomic<T>
```

Creates a new hardware atomic initialized to `initial`.

### [Atomic.pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-pack-aba)

method 2 ensures FormalSAT PROVEN (3)

[concurrency/atomic.al:46](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L46) [GitHub L46](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L46)

```al
pub fun pack_aba(_ gen: u16, index idx: u16) -> u32
```

Packs a 16-bit ABA generation counter and 16-bit slot index into one 32-bit atomic word.

### [Atomic.unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-index)

method FormalSAT VERIFIED

[concurrency/atomic.al:55](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L55) [GitHub L55](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L55)

```al
pub fun unpack_aba_index(_ word: u32) -> u16
```

Extracts the 16-bit slot index from a packed ABA atomic word.

### [Atomic.unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-gen)

method FormalSAT PROVEN (1)

[concurrency/atomic.al:60](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L60) [GitHub L60](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L60)

```al
pub fun unpack_aba_gen(_ word: u32) -> u16
```

Extracts the 16-bit monotonic generation counter from a packed ABA atomic word.

### [Atomic.cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-cas-step)

method 2 ensures FormalSAT PROVEN (2)

[concurrency/atomic.al:65](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L65) [GitHub L65](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L65)

```al
pub fun cas_step(_ current: u32, expected: u32, desired: u32) -> u32
```

Models an atomic compare-and-swap transition on a lock-free state word.

[Previous Module al.std.memory.arena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena) [Next Module al.std.concurrency.parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [MemoryOrder](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder)
2. [MemoryOrder.has_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-acquire)
3. [MemoryOrder.has_release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#memoryorder-has-release)
4. [Atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic)
5. [Atomic.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-create)
6. [Atomic.pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-pack-aba)
7. [Atomic.unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-index)
8. [Atomic.unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-unpack-aba-gen)
9. [Atomic.cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#atomic-cas-step)
