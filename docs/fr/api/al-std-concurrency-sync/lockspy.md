# LockSpy · al.std.concurrency.sync · al

> Deterministic lock spy implementing Lockable to assert balanced lock/unlock counts in tests. — struct in al.std.concurrency.sync.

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

1. [can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#can-acquire)
2. [create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#create)
3. [lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#lock)
4. [unlock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#unlock)
5. [is_balanced](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#is-balanced)

[API](https://g-cqd.github.io/al/fr/api) / [al.std.concurrency.sync](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync) / LockSpy

STRUCT · al.std.concurrency.sync

## LockSpy

[concurrency/sync.al:61](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L61) [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L61)

```al
pub struct LockSpy: Lockable
```

Deterministic lock spy implementing [`Lockable`](/fr/api/al-std-concurrency-sync/lockable) to assert balanced lock/unlock counts in tests.

Fields

`var acquisitions: u32`

`var releases: u32`

Methods (5)

[can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#can-acquire)

Verifies strict lock-ordering rank (`held_rank \< next_rank`) per `Lockable`.

[create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#create)

Creates a fresh zero-count `LockSpy` for deterministic unit tests.

[lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#lock)

Records a lock acquisition on this spy.

[unlock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#unlock)

Records a lock release on this spy.

[is_balanced](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#is-balanced)

Returns `true` when every recorded `lock()` has been matched by an `unlock()`.

## [can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#can-acquire)

1 ensures FormalSAT PROVEN (2)

[L70](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L70) [GitHub L70](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L70)

```al
pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool
```

Verifies strict lock-ordering rank (`held_rank < next_rank`) per [`Lockable`](/fr/api/al-std-concurrency-sync/lockable).

**Returns:** `true` iff `held_rank < next_rank`.

| Parameter | Description |
| --- | --- |
| `held_rank` |

Rank of the currently held lock.

 |
| `next_rank` |

Rank of the lock being acquired next.

 |

## [create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#create)

 FormalSAT VERIFIED

[L80](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L80) [GitHub L80](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L80)

```al
pub fun create() -> LockSpy
```

Creates a fresh zero-count `LockSpy` for deterministic unit tests.

**Returns:** Balanced `LockSpy` with `0` acquisitions and `0` releases.

## [lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#lock)

 FormalSAT VERIFIED

[L85](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L85) [GitHub L85](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L85)

```al
pub fun lock(mut self)
```

Records a lock acquisition on this spy.

## [unlock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#unlock)

 FormalSAT VERIFIED

[L88](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L88) [GitHub L88](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L88)

```al
pub fun unlock(mut self)
```

Records a lock release on this spy.

## [is_balanced](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#is-balanced)

 FormalSAT VERIFIED

[L93](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L93) [GitHub L93](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L93)

```al
pub fun is_balanced(self) -> bool
```

Returns `true` when every recorded `lock()` has been matched by an `unlock()`.

**Returns:** `true` iff `acquisitions == releases`.

[Previous in al.std.concurrency.sync Mutex](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/mutex) [Next in al.std.concurrency.sync Semaphore](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/semaphore)

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#can-acquire)
2. [create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#create)
3. [lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#lock)
4. [unlock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#unlock)
5. [is_balanced](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync/lockspy#is-balanced)
