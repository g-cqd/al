# Semaphore · al.std.concurrency.sync · al

> Bounded counting semaphore (Semaphore) backed directly by Darwin dispatch_semaphore (libSystem.B.dylib, zero Swift runtime!) with FormalSAT-proven permit invariants. — struct in al.std.concurrency.sync.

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

1. [try_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore#try-acquire)
2. [release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore#release)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.sync](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync) / Semaphore

STRUCT · al.std.concurrency.sync

## Semaphore

[concurrency/sync.al:98](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L98) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L98)

```al
pub struct Semaphore
```

Bounded counting semaphore (`Semaphore`) backed directly by Darwin `dispatch_semaphore` (`libSystem.B.dylib`, zero Swift runtime!) with FormalSAT-proven permit invariants.

Fields

`let handle: u64`

`let capacity: u32`

Methods (2)

[try_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore#try-acquire)

Acquires one permit when `available > 0`; never underflows.

[release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore#release)

Releases one permit up to `capacity`; never overflows.

## [try_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore#try-acquire)

1 requires · 3 ensures FormalSAT PROVEN (4)

[L103](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L103) [GitHub L103](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L103)

```al
pub fun try_acquire(_ available: u32, capacity: u32) -> u32
```

Acquires one permit when `available > 0`; never underflows.

## [release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore#release)

1 requires · 3 ensures FormalSAT PROVEN (4)

[L114](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L114) [GitHub L114](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L114)

```al
pub fun release(_ available: u32, capacity: u32) -> u32
```

Releases one permit up to `capacity`; never overflows.

[Previous in al.std.concurrency.sync LockSpy](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy) [Next in al.std.concurrency.sync Barrier](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/barrier)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [try_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore#try-acquire)
2. [release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore#release)
