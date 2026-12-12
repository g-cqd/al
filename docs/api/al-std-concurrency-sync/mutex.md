# Mutex · al.std.concurrency.sync · al

> Data-owning mutual exclusion lock (Mutex<T>: Lockable) backed directly by Darwin os_unfair_lock (lock_word: u32 is ABI-identical to os_unfair_lock_s, zero-initialized = OS_UNFAIR_LOCK_INIT). — struct in al.std.concurrency.sync.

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

1. [create](https://g-cqd.github.io/al/api/al-std-concurrency-sync/mutex#create)
2. [can_acquire](https://g-cqd.github.io/al/api/al-std-concurrency-sync/mutex#can-acquire)

[API](https://g-cqd.github.io/al/api) / [al.std.concurrency.sync](https://g-cqd.github.io/al/api/al-std-concurrency-sync) / Mutex

STRUCT · al.std.concurrency.sync

## Mutex

[concurrency/sync.al:42](https://g-cqd.github.io/al/api/source/concurrency-sync-al#L42) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L42)

```al
pub struct Mutex<T>: Lockable
```

Data-owning mutual exclusion lock (`Mutex<T>: Lockable`) backed directly by Darwin `os_unfair_lock` (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).

Fields

`var lock_word: u32`

`var value: T`

Methods (2)

[create](https://g-cqd.github.io/al/api/al-std-concurrency-sync/mutex#create)

Creates an unlocked `Mutex\<T>` owning `initial`.

[can_acquire](https://g-cqd.github.io/al/api/al-std-concurrency-sync/mutex#can-acquire)

Strict lock-ordering deadlock prevention check (`held_rank \< next_rank`).

## [create](https://g-cqd.github.io/al/api/al-std-concurrency-sync/mutex#create)

 FormalSAT VERIFIED

[L47](https://g-cqd.github.io/al/api/source/concurrency-sync-al#L47) [GitHub L47](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L47)

```al
pub fun create(_ initial: T) -> Mutex<T>
```

Creates an unlocked `Mutex<T>` owning `initial`.

## [can_acquire](https://g-cqd.github.io/al/api/al-std-concurrency-sync/mutex#can-acquire)

1 ensures FormalSAT PROVEN (2)

[L52](https://g-cqd.github.io/al/api/source/concurrency-sync-al#L52) [GitHub L52](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L52)

```al
pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool
```

Strict lock-ordering deadlock prevention check (`held_rank < next_rank`).

[Previous in al.std.concurrency.sync Permit](https://g-cqd.github.io/al/api/al-std-concurrency-sync/permit) [Next in al.std.concurrency.sync LockSpy](https://g-cqd.github.io/al/api/al-std-concurrency-sync/lockspy)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [create](https://g-cqd.github.io/al/api/al-std-concurrency-sync/mutex#create)
2. [can_acquire](https://g-cqd.github.io/al/api/al-std-concurrency-sync/mutex#can-acquire)
