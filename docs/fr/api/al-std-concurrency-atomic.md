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

1. [Structures](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#structures)
2. [Enumerations](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#enumerations)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.atomic

CONCURRENCY · safe · 2 TYPES · 9 SYMBOLS

## al.std.concurrency.atomic

Hardware atomic primitives (`Atomic<T>`) lowering to ARM64 LSE (`LDAR`/`STLR`/`LDADDAL`/`CASAL`) and ABA-safe CAS packing.

Source [concurrency/atomic.al](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al)

## Structures

[Atomicstruct 5](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/atomic)

Hardware lock-free atomic value (`Atomic\<T>`) lowering directly to ARM64 LSE instructions: - `load()` -> `load atomic acquire` (`LDAR`) - `store(v)` -> `store atomic release` (`STLR`) - `fetch_add(d)` -> `atomicrmw add acq_rel` (`LDADDAL`) - `fetch_sub(d)` -> `atomicrmw sub acq_rel` (`LDADDAL`) - `compare_exchange()` -> `cmpxchg acq_rel acquire` (`CASAL`)

## Enumerations

[MemoryOrderenum 2](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic/memoryorder)

C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic\<T>`.

[Previous Module al.std.memory.arena](https://g-cqd.github.io/al/fr/api/al-std-memory-arena) [Next Module al.std.concurrency.parallel](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Structures](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#structures)
2. [Enumerations](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic#enumerations)
