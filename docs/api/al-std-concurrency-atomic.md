# al.std.concurrency.atomic · API · al

> Hardware atomic primitives (Atomic<T>) lowering to ARM64 LSE (LDAR/STLR/LDADDAL/CASAL) and ABA-safe CAS packing. (9 symbols in concurrency/atomic.al).

[Back](https://g-cqd.github.io/al/api)

[Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

Navigation

Guides

- [All Guides](https://g-cqd.github.io/al/guides)
- [First Steps](https://g-cqd.github.io/al/guides/01-getting-started)
- [Data: Structs & Enums](https://g-cqd.github.io/al/guides/02-structs-and-enums)
- [Collections & Errors](https://g-cqd.github.io/al/guides/03-errors-and-collections)
- [Memory Without Headaches](https://g-cqd.github.io/al/guides/04-memory-model)
- [Protocols & Functional Style](https://g-cqd.github.io/al/guides/05-protocols-and-fp)
- [KeyPaths, Builders & Metaprogramming](https://g-cqd.github.io/al/guides/06-metaprogramming-and-dsls)
- [Contracts, Proofs & Reflection](https://g-cqd.github.io/al/guides/07-verification-and-reflection)
- [SIMD, Constant-Time & WebAssembly](https://g-cqd.github.io/al/guides/08-simd-and-wasm)
- [Actors & Native Hot Reload](https://g-cqd.github.io/al/guides/09-actors-and-hot-reload)
- [Backends, Linking & Packages](https://g-cqd.github.io/al/guides/10-backends-linking-packages)
- [Syntax Highlighting & Tooling](https://g-cqd.github.io/al/guides/11-syntax-highlighting)
- [Concurrency, Sync, Native FFI & Testing](https://g-cqd.github.io/al/guides/12-concurrency-sync-and-testing)
- [Documentation Format & API Site Generation](https://g-cqd.github.io/al/guides/13-documentation-format)

Reference

- [Standard Library API](https://g-cqd.github.io/al/api)
- [Architecture](https://g-cqd.github.io/al/architecture)

On this page

1. [Structures](https://g-cqd.github.io/al/api/al-std-concurrency-atomic#structures)
2. [Enumerations](https://g-cqd.github.io/al/api/al-std-concurrency-atomic#enumerations)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.concurrency.atomic

CONCURRENCY · safe · 2 TYPES · 9 SYMBOLS

## al.std.concurrency.atomic

Hardware atomic primitives (`Atomic<T>`) lowering to ARM64 LSE (`LDAR`/`STLR`/`LDADDAL`/`CASAL`) and ABA-safe CAS packing.

Source [concurrency/atomic.al](https://g-cqd.github.io/al/api/source/concurrency-atomic-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al)

## Structures

[Atomicstruct 5](https://g-cqd.github.io/al/api/al-std-concurrency-atomic/atomic)

Hardware lock-free atomic value (`Atomic\<T>`) lowering directly to ARM64 LSE instructions: - `load()` -> `load atomic acquire` (`LDAR`) - `store(v)` -> `store atomic release` (`STLR`) - `fetch_add(d)` -> `atomicrmw add acq_rel` (`LDADDAL`) - `fetch_sub(d)` -> `atomicrmw sub acq_rel` (`LDADDAL`) - `compare_exchange()` -> `cmpxchg acq_rel acquire` (`CASAL`)

## Enumerations

[MemoryOrderenum 2](https://g-cqd.github.io/al/api/al-std-concurrency-atomic/memoryorder)

C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic\<T>`.

[Previous Module al.std.memory.arena](https://g-cqd.github.io/al/api/al-std-memory-arena) [Next Module al.std.concurrency.parallel](https://g-cqd.github.io/al/api/al-std-concurrency-parallel)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Structures](https://g-cqd.github.io/al/api/al-std-concurrency-atomic#structures)
2. [Enumerations](https://g-cqd.github.io/al/api/al-std-concurrency-atomic#enumerations)
