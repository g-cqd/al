# Atomic · al.std.concurrency.atomic · al

> Hardware lock-free atomic value (Atomic<T>) lowering directly to ARM64 LSE instructions: - load()             -> load atomic acquire (LDAR) - store(v)           -> store atomic release (STLR) - fetch_add(d)       -> atomicrmw add acq_rel (LDADDAL) - fetch_sub(d)       -> atomicrmw sub acq_rel (LDADDAL) - compare_exchange() -> cmpxchg acq_rel acquire (CASAL) — struct in al.std.concurrency.atomic.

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

1. [create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#create)
2. [pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#pack-aba)
3. [unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#unpack-aba-index)
4. [unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#unpack-aba-gen)
5. [cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#cas-step)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.atomic](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic) / Atomic

STRUCT · al.std.concurrency.atomic

## Atomic

[concurrency/atomic.al:37](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L37) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L37)

```al
pub struct Atomic<T>
```

Hardware lock-free atomic value (`Atomic<T>`) lowering directly to ARM64 LSE instructions: - `load()` -> `load atomic acquire` (`LDAR`) - `store(v)` -> `store atomic release` (`STLR`) - `fetch_add(d)` -> `atomicrmw add acq_rel` (`LDADDAL`) - `fetch_sub(d)` -> `atomicrmw sub acq_rel` (`LDADDAL`) - `compare_exchange()` -> `cmpxchg acq_rel acquire` (`CASAL`)

Fields

`var value: T`

Methods (5)

[create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#create)

Creates a new hardware atomic initialized to `initial`.

[pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#pack-aba)

Packs a 16-bit ABA generation counter and 16-bit slot index into one 32-bit atomic word.

[unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#unpack-aba-index)

Extracts the 16-bit slot index from a packed ABA atomic word.

[unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#unpack-aba-gen)

Extracts the 16-bit monotonic generation counter from a packed ABA atomic word.

[cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#cas-step)

Models an atomic compare-and-swap transition on a lock-free state word.

## [create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#create)

 FormalSAT VERIFIED

[L41](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L41) [GitHub L41](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L41)

```al
pub fun create(_ initial: T) -> Atomic<T>
```

Creates a new hardware atomic initialized to `initial`.

## [pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#pack-aba)

2 ensures FormalSAT PROVEN (3)

[L46](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L46) [GitHub L46](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L46)

```al
pub fun pack_aba(_ gen: u16, index idx: u16) -> u32
```

Packs a 16-bit ABA generation counter and 16-bit slot index into one 32-bit atomic word.

## [unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#unpack-aba-index)

 FormalSAT VERIFIED

[L55](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L55) [GitHub L55](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L55)

```al
pub fun unpack_aba_index(_ word: u32) -> u16
```

Extracts the 16-bit slot index from a packed ABA atomic word.

## [unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#unpack-aba-gen)

 FormalSAT PROVEN (1)

[L60](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L60) [GitHub L60](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L60)

```al
pub fun unpack_aba_gen(_ word: u32) -> u16
```

Extracts the 16-bit monotonic generation counter from a packed ABA atomic word.

## [cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#cas-step)

2 ensures FormalSAT PROVEN (2)

[L65](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L65) [GitHub L65](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al#L65)

```al
pub fun cas_step(_ current: u32, expected: u32, desired: u32) -> u32
```

Models an atomic compare-and-swap transition on a lock-free state word.

[Previous in al.std.concurrency.atomic MemoryOrder](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#create)
2. [pack_aba](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#pack-aba)
3. [unpack_aba_index](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#unpack-aba-index)
4. [unpack_aba_gen](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#unpack-aba-gen)
5. [cas_step](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic#cas-step)
