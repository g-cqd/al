# al.std.concurrency.sync · API · al

> Hardware mutual exclusion (Mutex), counting OS semaphores (Semaphore), cyclic barriers (Barrier), linear lock tokens (Lock, ReadLock, WriteLock, Permit), and deterministic lock testing (LockSpy). (20 symbols in concurrency/sync.al).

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

1. [Lockable](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockable)
2. [Lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lock)
3. [ReadLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#readlock)
4. [WriteLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#writelock)
5. [Permit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#permit)
6. [Mutex](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex)
7. [Mutex.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-create)
8. [Mutex.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-can-acquire)
9. [LockSpy](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy)
10. [LockSpy.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-can-acquire)
11. [LockSpy.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-create)
12. [LockSpy.lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-lock)
13. [LockSpy.unlock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-unlock)
14. [LockSpy.is_balanced](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-is-balanced)
15. [Semaphore](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore)
16. [Semaphore.try_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-try-acquire)
17. [Semaphore.release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-release)
18. [Barrier](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier)
19. [Barrier.arrive](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-arrive)
20. [Barrier.yield_now](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-yield-now)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.sync

CONCURRENCY · safe · 20 SYMBOLS · 11 VERIFIED

## al.std.concurrency.sync

Hardware mutual exclusion ([`Mutex`](#mutex)), counting OS semaphores ([`Semaphore`](#semaphore)), cyclic barriers ([`Barrier`](#barrier)), linear lock tokens ([`Lock`](#lock), [`ReadLock`](#readlock), [`WriteLock`](#writelock), [`Permit`](#permit)), and deterministic lock testing ([`LockSpy`](#lockspy)).

Source [concurrency/sync.al](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al)

Topics

Protocols & Sessions

[Lockable](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockable)

Protocol seam for lock-rank deadlock prevention enforced by `FormalSAT` on every lock type.

Structures

[Lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lock)

Linear exclusive lock handle (`Lock\<T>`) returned by `Mutex\<T>` (alongside `with_lock`). Statically guarantees unlock on every exit path and cannot be held across `await`.

[ReadLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#readlock)

Linear shared read lock handle (`ReadLock\<T>`) returned by `RwLock\<T>`.

[WriteLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#writelock)

Linear exclusive write lock handle (`WriteLock\<T>`) returned by `RwLock\<T>`.

[Permit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#permit)

Linear semaphore permit handle (`Permit`) — statically guarantees permit release.

[Mutex](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex)

Data-owning mutual exclusion lock (`Mutex\<T>: Lockable`) backed directly by Darwin `os_unfair_lock` (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).

[LockSpy](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy)

Deterministic lock spy implementing `Lockable` to assert balanced lock/unlock counts in tests.

[Semaphore](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore)

Bounded counting semaphore (`Semaphore`) backed directly by Darwin `dispatch_semaphore` (`libSystem.B.dylib`, zero Swift runtime!) with FormalSAT-proven permit invariants.

[Barrier](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier)

Cyclic synchronization barrier (`Barrier`) for multi-thread phase rendezvous.

## [Lockable](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockable)

protocol

[concurrency/sync.al:9](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L9) [GitHub L9](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L9)

```al
pub protocol Lockable
```

Protocol seam for lock-rank deadlock prevention enforced by `FormalSAT` on every lock type.

Protocol Requirements

`pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool`

## [Lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lock)

linear struct

[concurrency/sync.al:18](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L18) [GitHub L18](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L18)

```al
pub linear struct Lock<T>
```

Linear exclusive lock handle (`Lock<T>`) returned by `Mutex<T>` (alongside `with_lock`). Statically guarantees unlock on every exit path and cannot be held across `await`.

Fields

`let lock_id: u32`

`let rank: u16`

## [ReadLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#readlock)

linear struct

[concurrency/sync.al:24](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L24) [GitHub L24](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L24)

```al
pub linear struct ReadLock<T>
```

Linear shared read lock handle (`ReadLock<T>`) returned by `RwLock<T>`.

Fields

`let lock_id: u32`

`let rank: u16`

## [WriteLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#writelock)

linear struct

[concurrency/sync.al:30](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L30) [GitHub L30](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L30)

```al
pub linear struct WriteLock<T>
```

Linear exclusive write lock handle (`WriteLock<T>`) returned by `RwLock<T>`.

Fields

`let lock_id: u32`

`let rank: u16`

## [Permit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#permit)

linear struct

[concurrency/sync.al:36](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L36) [GitHub L36](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L36)

```al
pub linear struct Permit
```

Linear semaphore permit handle ([`Permit`](#permit)) — statically guarantees permit release.

Fields

`let sem_id: u32`

## [Mutex](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex)

struct

[concurrency/sync.al:42](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L42) [GitHub L42](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L42)

```al
pub struct Mutex<T>: Lockable
```

Data-owning mutual exclusion lock (`Mutex<T>: Lockable`) backed directly by Darwin `os_unfair_lock` (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).

Fields

`var lock_word: u32`

`var value: T`

Methods

### [Mutex.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-create)

method FormalSAT VERIFIED

[concurrency/sync.al:47](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L47) [GitHub L47](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L47)

```al
pub fun create(_ initial: T) -> Mutex<T>
```

Creates an unlocked `Mutex<T>` owning `initial`.

### [Mutex.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-can-acquire)

method 1 ensures FormalSAT PROVEN (2)

[concurrency/sync.al:52](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L52) [GitHub L52](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L52)

```al
pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool
```

Strict lock-ordering deadlock prevention check (`held_rank < next_rank`).

## [LockSpy](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy)

struct

[concurrency/sync.al:61](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L61) [GitHub L61](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L61)

```al
pub struct LockSpy: Lockable
```

Deterministic lock spy implementing [`Lockable`](#lockable) to assert balanced lock/unlock counts in tests.

Fields

`var acquisitions: u32`

`var releases: u32`

Methods

### [LockSpy.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-can-acquire)

method 1 ensures FormalSAT PROVEN (2)

[concurrency/sync.al:70](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L70) [GitHub L70](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L70)

```al
pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool
```

Verifies strict lock-ordering rank (`held_rank < next_rank`) per [`Lockable`](#lockable).

**Returns:** `true` iff `held_rank < next_rank`.

| Parameter | Description |
| --- | --- |
| `held_rank` |

Rank of the currently held lock.

 |
| `next_rank` |

Rank of the lock being acquired next.

 |

### [LockSpy.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-create)

method FormalSAT VERIFIED

[concurrency/sync.al:80](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L80) [GitHub L80](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L80)

```al
pub fun create() -> LockSpy
```

Creates a fresh zero-count [`LockSpy`](#lockspy) for deterministic unit tests.

**Returns:** Balanced [`LockSpy`](#lockspy) with `0` acquisitions and `0` releases.

### [LockSpy.lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-lock)

method FormalSAT VERIFIED

[concurrency/sync.al:85](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L85) [GitHub L85](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L85)

```al
pub fun lock(mut self)
```

Records a lock acquisition on this spy.

### [LockSpy.unlock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-unlock)

method FormalSAT VERIFIED

[concurrency/sync.al:88](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L88) [GitHub L88](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L88)

```al
pub fun unlock(mut self)
```

Records a lock release on this spy.

### [LockSpy.is_balanced](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-is-balanced)

method FormalSAT VERIFIED

[concurrency/sync.al:93](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L93) [GitHub L93](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L93)

```al
pub fun is_balanced(self) -> bool
```

Returns `true` when every recorded `lock()` has been matched by an `unlock()`.

**Returns:** `true` iff `acquisitions == releases`.

## [Semaphore](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore)

struct

[concurrency/sync.al:98](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L98) [GitHub L98](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L98)

```al
pub struct Semaphore
```

Bounded counting semaphore ([`Semaphore`](#semaphore)) backed directly by Darwin `dispatch_semaphore` (`libSystem.B.dylib`, zero Swift runtime!) with FormalSAT-proven permit invariants.

Fields

`let handle: u64`

`let capacity: u32`

Methods

### [Semaphore.try_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-try-acquire)

method 1 requires · 3 ensures FormalSAT PROVEN (4)

[concurrency/sync.al:103](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L103) [GitHub L103](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L103)

```al
pub fun try_acquire(_ available: u32, capacity: u32) -> u32
```

Acquires one permit when `available > 0`; never underflows.

### [Semaphore.release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-release)

method 1 requires · 3 ensures FormalSAT PROVEN (4)

[concurrency/sync.al:114](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L114) [GitHub L114](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L114)

```al
pub fun release(_ available: u32, capacity: u32) -> u32
```

Releases one permit up to `capacity`; never overflows.

## [Barrier](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier)

struct

[concurrency/sync.al:126](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L126) [GitHub L126](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L126)

```al
pub struct Barrier
```

Cyclic synchronization barrier ([`Barrier`](#barrier)) for multi-thread phase rendezvous.

Fields

`let parties: u32`

Methods

### [Barrier.arrive](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-arrive)

method 2 requires · 1 ensures FormalSAT PROVEN (2)

[concurrency/sync.al:130](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L130) [GitHub L130](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L130)

```al
pub fun arrive(_ arrived: u32, parties: u32) -> u32
```

Records one arriving thread, wrapping to `0` when all `parties` have arrived.

### [Barrier.yield_now](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-yield-now)

method FormalSAT VERIFIED

[concurrency/sync.al:141](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L141) [GitHub L141](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L141)

```al
pub fun yield_now() -> i32
```

Cooperative OS thread yield directly via POSIX `sched_yield(2)`.

[Previous Module al.std.concurrency.session](https://g-cqd.github.io/al/fr/api/al-std-concurrency-session) [Next Module al.std.concurrency.task](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [Lockable](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockable)
2. [Lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lock)
3. [ReadLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#readlock)
4. [WriteLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#writelock)
5. [Permit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#permit)
6. [Mutex](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex)
7. [Mutex.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-create)
8. [Mutex.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-can-acquire)
9. [LockSpy](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy)
10. [LockSpy.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-can-acquire)
11. [LockSpy.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-create)
12. [LockSpy.lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-lock)
13. [LockSpy.unlock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-unlock)
14. [LockSpy.is_balanced](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-is-balanced)
15. [Semaphore](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore)
16. [Semaphore.try_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-try-acquire)
17. [Semaphore.release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-release)
18. [Barrier](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier)
19. [Barrier.arrive](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-arrive)
20. [Barrier.yield_now](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-yield-now)
