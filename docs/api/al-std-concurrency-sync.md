# al.std.concurrency.sync · API · al

> Hardware mutual exclusion (Mutex), counting OS semaphores (Semaphore), cyclic barriers (Barrier), linear lock tokens (Lock, ReadLock, WriteLock, Permit), and deterministic lock testing (LockSpy). (20 symbols in concurrency/sync.al).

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

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-concurrency-sync#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-concurrency-sync#structures)

1. [Home](https://g-cqd.github.io/al/)
2. [API](https://g-cqd.github.io/al/api)
3. al.std.concurrency.sync

CONCURRENCY · safe · 9 TYPES · 20 SYMBOLS

## al.std.concurrency.sync

Hardware mutual exclusion ([`Mutex`](/api/al-std-concurrency-sync/mutex)), counting OS semaphores ([`Semaphore`](/api/al-std-concurrency-sync/semaphore)), cyclic barriers ([`Barrier`](/api/al-std-concurrency-sync/barrier)), linear lock tokens ([`Lock`](/api/al-std-concurrency-sync/lock), [`ReadLock`](/api/al-std-concurrency-sync/readlock), [`WriteLock`](/api/al-std-concurrency-sync/writelock), [`Permit`](/api/al-std-concurrency-sync/permit)), and deterministic lock testing ([`LockSpy`](/api/al-std-concurrency-sync/lockspy)).

Source [concurrency/sync.al](https://g-cqd.github.io/al/api/source/concurrency-sync-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al)

## Protocols & Sessions

[Lockableprotocol](https://g-cqd.github.io/al/api/al-std-concurrency-sync/lockable)

Protocol seam for lock-rank deadlock prevention enforced by `FormalSAT` on every lock type.

## Structures

[Locklinear struct](https://g-cqd.github.io/al/api/al-std-concurrency-sync/lock)

Linear exclusive lock handle (`Lock\<T>`) returned by `Mutex\<T>` (alongside `with_lock`). Statically guarantees unlock on every exit path and cannot be held across `await`.

[ReadLocklinear struct](https://g-cqd.github.io/al/api/al-std-concurrency-sync/readlock)

Linear shared read lock handle (`ReadLock\<T>`) returned by `RwLock\<T>`.

[WriteLocklinear struct](https://g-cqd.github.io/al/api/al-std-concurrency-sync/writelock)

Linear exclusive write lock handle (`WriteLock\<T>`) returned by `RwLock\<T>`.

[Permitlinear struct](https://g-cqd.github.io/al/api/al-std-concurrency-sync/permit)

Linear semaphore permit handle (`Permit`) — statically guarantees permit release.

[Mutexstruct 2](https://g-cqd.github.io/al/api/al-std-concurrency-sync/mutex)

Data-owning mutual exclusion lock (`Mutex\<T>: Lockable`) backed directly by Darwin `os_unfair_lock` (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).

[LockSpystruct 5](https://g-cqd.github.io/al/api/al-std-concurrency-sync/lockspy)

Deterministic lock spy implementing `Lockable` to assert balanced lock/unlock counts in tests.

[Semaphorestruct 2](https://g-cqd.github.io/al/api/al-std-concurrency-sync/semaphore)

Bounded counting semaphore (`Semaphore`) backed directly by Darwin `dispatch_semaphore` (`libSystem.B.dylib`, zero Swift runtime!) with FormalSAT-proven permit invariants.

[Barrierstruct 2](https://g-cqd.github.io/al/api/al-std-concurrency-sync/barrier)

Cyclic synchronization barrier (`Barrier`) for multi-thread phase rendezvous.

[Previous Module al.std.concurrency.session](https://g-cqd.github.io/al/api/al-std-concurrency-session) [Next Module al.std.concurrency.task](https://g-cqd.github.io/al/api/al-std-concurrency-task)

[al](https://g-cqd.github.io/al/) [Guides](https://g-cqd.github.io/al/guides) [API](https://g-cqd.github.io/al/api) [Architecture](https://g-cqd.github.io/al/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

On this page

1. [Protocols & Sessions](https://g-cqd.github.io/al/api/al-std-concurrency-sync#protocols)
2. [Structures](https://g-cqd.github.io/al/api/al-std-concurrency-sync#structures)
