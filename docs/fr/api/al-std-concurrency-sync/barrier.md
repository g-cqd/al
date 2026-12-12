# Barrier · al.std.concurrency.sync · al

> Cyclic synchronization barrier (Barrier) for multi-thread phase rendezvous. — struct in al.std.concurrency.sync.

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

1. [arrive](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/barrier#arrive)
2. [yield_now](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/barrier#yield-now)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.sync](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync) / Barrier

STRUCT · al.std.concurrency.sync

## Barrier

[concurrency/sync.al:126](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L126) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L126)

```al
pub struct Barrier
```

Cyclic synchronization barrier (`Barrier`) for multi-thread phase rendezvous.

Fields

`let parties: u32`

Methods (2)

[arrive](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/barrier#arrive)

Records one arriving thread, wrapping to `0` when all `parties` have arrived.

[yield_now](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/barrier#yield-now)

Cooperative OS thread yield directly via POSIX `sched_yield(2)`.

## [arrive](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/barrier#arrive)

2 requires · 1 ensures FormalSAT PROVEN (2)

[L130](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L130) [GitHub L130](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L130)

```al
pub fun arrive(_ arrived: u32, parties: u32) -> u32
```

Records one arriving thread, wrapping to `0` when all `parties` have arrived.

## [yield_now](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/barrier#yield-now)

 FormalSAT VERIFIED

[L141](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L141) [GitHub L141](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L141)

```al
pub fun yield_now() -> i32
```

Cooperative OS thread yield directly via POSIX `sched_yield(2)`.

[Previous in al.std.concurrency.sync Semaphore](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [arrive](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/barrier#arrive)
2. [yield_now](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/barrier#yield-now)
