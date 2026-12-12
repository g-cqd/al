# al.std.concurrency.sync · API · al

> API documentation for al.std.concurrency.sync (21 symbols) in concurrency/sync.al.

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

1. [sched_yield](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#sched_yield)
2. [Lockable](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockable)
3. [Lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lock)
4. [ReadLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#readlock)
5. [WriteLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#writelock)
6. [Permit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#permit)
7. [Mutex](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex)
8. [Mutex.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-create)
9. [Mutex.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-can_acquire)
10. [LockSpy](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy)
11. [LockSpy.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-can_acquire)
12. [LockSpy.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-create)
13. [LockSpy.lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-lock)
14. [LockSpy.unlock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-unlock)
15. [LockSpy.is_balanced](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-is_balanced)
16. [Semaphore](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore)
17. [Semaphore.try_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-try_acquire)
18. [Semaphore.release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-release)
19. [Barrier](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier)
20. [Barrier.arrive](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-arrive)
21. [Barrier.yield_now](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-yield_now)

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. al.std.concurrency.sync

CONCURRENCY · safe · 21 SYMBOLS

## al.std.concurrency.sync

Source: [`concurrency/sync.al`](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al) · [View concurrency/sync.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al)

## sched_yield {#sched_yield}

`function` · **☑ FormalSAT VERIFIED**

```al
fun sched_yield() -> named(name: "i32", args: [])
```

**Definition:** [`concurrency/sync.al:4`](/fr/api/source/concurrency-sync-al#L4) · [GitHub `L4`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L4)

Direct POSIX scheduler yield syscall (`libSystem.B.dylib`, zero Swift bridge).

**Referenced by (1):**

- [`concurrency/sync.al:125`](/fr/api/source/concurrency-sync-al#L125) — `sched_yield()`

---

## Lockable {#lockable}

`protocol`

```al
protocol Lockable
```

**Definition:** [`concurrency/sync.al:7`](/fr/api/source/concurrency-sync-al#L7) · [GitHub `L7`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L7)

Protocol seam for lock-rank deadlock prevention enforced by `FormalSAT` on every lock type.

**Referenced by (2):**

- [`concurrency/sync.al:40`](/fr/api/source/concurrency-sync-al#L40) — `pub struct Mutex<T>: Lockable {`
- [`concurrency/sync.al:59`](/fr/api/source/concurrency-sync-al#L59) — `pub struct LockSpy: Lockable {`

---

## Lock {#lock}

`linear struct`

```al
public linear struct Lock
```

**Definition:** [`concurrency/sync.al:16`](/fr/api/source/concurrency-sync-al#L16) · [GitHub `L16`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L16)

Linear exclusive lock handle (`Lock<T>`) returned by `Mutex<T>` (alongside `with_lock`). Statically guarantees unlock on every exit path and cannot be held across `await`.

---

## ReadLock {#readlock}

`linear struct`

```al
public linear struct ReadLock
```

**Definition:** [`concurrency/sync.al:22`](/fr/api/source/concurrency-sync-al#L22) · [GitHub `L22`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L22)

Linear shared read lock handle (`ReadLock<T>`) returned by `RwLock<T>`.

---

## WriteLock {#writelock}

`linear struct`

```al
public linear struct WriteLock
```

**Definition:** [`concurrency/sync.al:28`](/fr/api/source/concurrency-sync-al#L28) · [GitHub `L28`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L28)

Linear exclusive write lock handle (`WriteLock<T>`) returned by `RwLock<T>`.

---

## Permit {#permit}

`linear struct`

```al
public linear struct Permit
```

**Definition:** [`concurrency/sync.al:34`](/fr/api/source/concurrency-sync-al#L34) · [GitHub `L34`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L34)

Linear semaphore permit handle ([`Permit`](#permit)) — statically guarantees permit release.

---

## Mutex {#mutex}

`struct`

```al
public struct Mutex: named(name: "Lockable", args: [])
```

**Definition:** [`concurrency/sync.al:40`](/fr/api/source/concurrency-sync-al#L40) · [GitHub `L40`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L40)

Data-owning mutual exclusion lock (`Mutex<T>: Lockable`) backed directly by Darwin `os_unfair_lock` (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).

**Referenced by (5):**

- [`concurrency/sync.al:45`](/fr/api/source/concurrency-sync-al#L45) — `pub fun create(_ initial: T) -> Mutex<T> {`
- [`concurrency/sync.al:46`](/fr/api/source/concurrency-sync-al#L46) — `Mutex<T>(lock_word: 0, value: initial)`
- [`concurrency/sync.al:135`](/fr/api/source/concurrency-sync-al#L135) — `Mutex<u32>.can_acquire(held: 1, next: 2)`
- [`concurrency/sync.al:143`](/fr/api/source/concurrency-sync-al#L143) — `var m: Mutex<u64> = Mutex<u64>.create(40)`
- [`concurrency/task.al:110`](/fr/api/source/concurrency-task-al#L110) — `var wid_sum: Mutex<u64> = Mutex<u64>.create(0)`

---

### Mutex.create {#mutex-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Mutex.create(initial: named(name: "T", args: [])) -> named(name: "Mutex", args: [AlParse.TypeExpr.named(name: "T", args: [])])
```

**Definition:** [`concurrency/sync.al:45`](/fr/api/source/concurrency-sync-al#L45) · [GitHub `L45`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L45)

Creates an unlocked `Mutex<T>` owning `initial`.

---

### Mutex.can_acquire {#mutex-can_acquire}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Mutex.can_acquire(held_rank: named(name: "u16", args: []), next_rank: named(name: "u16", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`concurrency/sync.al:8`](/fr/api/source/concurrency-sync-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L8)

---

## LockSpy {#lockspy}

`struct`

```al
public struct LockSpy: named(name: "Lockable", args: [])
```

**Definition:** [`concurrency/sync.al:59`](/fr/api/source/concurrency-sync-al#L59) · [GitHub `L59`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L59)

Deterministic lock spy implementing [`Lockable`](#lockable) to assert balanced lock/unlock counts in tests.

**Referenced by (4):**

- [`concurrency/sync.al:70`](/fr/api/source/concurrency-sync-al#L70) — `pub fun create() -> LockSpy {`
- [`concurrency/sync.al:71`](/fr/api/source/concurrency-sync-al#L71) — `LockSpy(acquisitions: 0, releases: 0)`
- [`concurrency/sync.al:131`](/fr/api/source/concurrency-sync-al#L131) — `var spy: LockSpy = LockSpy.create()`
- [`concurrency/sync.al:136`](/fr/api/source/concurrency-sync-al#L136) — `&& !LockSpy.can_acquire(held: 2, next: 1)`

---

### LockSpy.can_acquire {#lockspy-can_acquire}

`method` · `1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun LockSpy.can_acquire(held_rank: named(name: "u16", args: []), next_rank: named(name: "u16", args: [])) -> named(name: "bool", args: [])
```

**Definition:** [`concurrency/sync.al:8`](/fr/api/source/concurrency-sync-al#L8) · [GitHub `L8`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L8)

**Referenced by (1):**

- [`concurrency/sync.al:136`](/fr/api/source/concurrency-sync-al#L136) — `&& !LockSpy.can_acquire(held: 2, next: 1)`

---

### LockSpy.create {#lockspy-create}

`method` · **☑ FormalSAT VERIFIED**

```al
fun LockSpy.create() -> named(name: "LockSpy", args: [])
```

**Definition:** [`concurrency/sync.al:45`](/fr/api/source/concurrency-sync-al#L45) · [GitHub `L45`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L45)

Creates an unlocked `Mutex<T>` owning `initial`.

**Referenced by (1):**

- [`concurrency/sync.al:131`](/fr/api/source/concurrency-sync-al#L131) — `var spy: LockSpy = LockSpy.create()`

---

### LockSpy.lock {#lockspy-lock}

`method` · **☑ FormalSAT VERIFIED**

```al
fun LockSpy.lock(mut self)
```

**Definition:** [`concurrency/sync.al:74`](/fr/api/source/concurrency-sync-al#L74) · [GitHub `L74`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L74)

---

### LockSpy.unlock {#lockspy-unlock}

`method` · **☑ FormalSAT VERIFIED**

```al
fun LockSpy.unlock(mut self)
```

**Definition:** [`concurrency/sync.al:75`](/fr/api/source/concurrency-sync-al#L75) · [GitHub `L75`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L75)

---

### LockSpy.is_balanced {#lockspy-is_balanced}

`method` · **☑ FormalSAT VERIFIED**

```al
fun LockSpy.is_balanced(self) -> named(name: "bool", args: [])
```

**Definition:** [`concurrency/sync.al:76`](/fr/api/source/concurrency-sync-al#L76) · [GitHub `L76`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L76)

---

## Semaphore {#semaphore}

`struct`

```al
public struct Semaphore
```

**Definition:** [`concurrency/sync.al:81`](/fr/api/source/concurrency-sync-al#L81) · [GitHub `L81`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L81)

Bounded counting semaphore ([`Semaphore`](#semaphore)) backed directly by Darwin `dispatch_semaphore` (`libSystem.B.dylib`, zero Swift runtime!) with FormalSAT-proven permit invariants.

**Referenced by (6):**

- [`concurrency/sync.al:153`](/fr/api/source/concurrency-sync-al#L153) — `let after_acq: u32 = Semaphore.try_acquire(avail as u32, capacity: 4)`
- [`concurrency/sync.al:154`](/fr/api/source/concurrency-sync-al#L154) — `let after_rel: u32 = Semaphore.release(avail as u32, capacity: 4)`
- [`concurrency/sync.al:159`](/fr/api/source/concurrency-sync-al#L159) — `var sem: Semaphore = Semaphore.create(initial: 2, capacity: 2)`
- [`testing/clock.al:198`](/fr/api/source/testing-clock-al#L198) — `var parked_sem: Semaphore = Semaphore.create(0)`
- [`testing/clock.al:199`](/fr/api/source/testing-clock-al#L199) — `var wake_sem: Semaphore = Semaphore.create(0)`
- [`testing/probe.al:131`](/fr/api/source/testing-probe-al#L131) — `var wake: Semaphore = Semaphore.create(0)`

---

### Semaphore.try_acquire {#semaphore-try_acquire}

`method` · `1 requires · 3 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun Semaphore.try_acquire(available: named(name: "u32", args: []), capacity: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/sync.al:86`](/fr/api/source/concurrency-sync-al#L86) · [GitHub `L86`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L86)

Acquires one permit when `available > 0`; never underflows.

**Referenced by (1):**

- [`concurrency/sync.al:153`](/fr/api/source/concurrency-sync-al#L153) — `let after_acq: u32 = Semaphore.try_acquire(avail as u32, capacity: 4)`

---

### Semaphore.release {#semaphore-release}

`method` · `1 requires · 3 ensures` · **☑ FormalSAT PROVEN (4)**

```al
fun Semaphore.release(available: named(name: "u32", args: []), capacity: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/sync.al:97`](/fr/api/source/concurrency-sync-al#L97) · [GitHub `L97`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L97)

Releases one permit up to `capacity`; never overflows.

**Referenced by (1):**

- [`concurrency/sync.al:154`](/fr/api/source/concurrency-sync-al#L154) — `let after_rel: u32 = Semaphore.release(avail as u32, capacity: 4)`

---

## Barrier {#barrier}

`struct`

```al
public struct Barrier
```

**Definition:** [`concurrency/sync.al:109`](/fr/api/source/concurrency-sync-al#L109) · [GitHub `L109`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L109)

Cyclic synchronization barrier ([`Barrier`](#barrier)) for multi-thread phase rendezvous.

**Referenced by (1):**

- [`concurrency/sync.al:173`](/fr/api/source/concurrency-sync-al#L173) — `Barrier.arrive(2, parties: 3) == 0 && Barrier.arrive(1, parties: 3) == 2 && Barrier.yield_now() == 0`

---

### Barrier.arrive {#barrier-arrive}

`method` · `2 requires · 1 ensures` · **☑ FormalSAT PROVEN (2)**

```al
fun Barrier.arrive(arrived: named(name: "u32", args: []), parties: named(name: "u32", args: [])) -> named(name: "u32", args: [])
```

**Definition:** [`concurrency/sync.al:113`](/fr/api/source/concurrency-sync-al#L113) · [GitHub `L113`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L113)

Records one arriving thread, wrapping to `0` when all `parties` have arrived.

**Referenced by (1):**

- [`concurrency/sync.al:173`](/fr/api/source/concurrency-sync-al#L173) — `Barrier.arrive(2, parties: 3) == 0 && Barrier.arrive(1, parties: 3) == 2 && Barrier.yield_now() == 0`

---

### Barrier.yield_now {#barrier-yield_now}

`method` · **☑ FormalSAT VERIFIED**

```al
fun Barrier.yield_now() -> named(name: "i32", args: [])
```

**Definition:** [`concurrency/sync.al:124`](/fr/api/source/concurrency-sync-al#L124) · [GitHub `L124`](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al#L124)

Cooperative OS thread yield directly via POSIX `sched_yield(2)`.

**Referenced by (1):**

- [`concurrency/sync.al:173`](/fr/api/source/concurrency-sync-al#L173) — `Barrier.arrive(2, parties: 3) == 0 && Barrier.arrive(1, parties: 3) == 2 && Barrier.yield_now() == 0`

---

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette

Sur cette page

1. [sched_yield](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#sched_yield)
2. [Lockable](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockable)
3. [Lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lock)
4. [ReadLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#readlock)
5. [WriteLock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#writelock)
6. [Permit](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#permit)
7. [Mutex](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex)
8. [Mutex.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-create)
9. [Mutex.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#mutex-can_acquire)
10. [LockSpy](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy)
11. [LockSpy.can_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-can_acquire)
12. [LockSpy.create](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-create)
13. [LockSpy.lock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-lock)
14. [LockSpy.unlock](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-unlock)
15. [LockSpy.is_balanced](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#lockspy-is_balanced)
16. [Semaphore](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore)
17. [Semaphore.try_acquire](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-try_acquire)
18. [Semaphore.release](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#semaphore-release)
19. [Barrier](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier)
20. [Barrier.arrive](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-arrive)
21. [Barrier.yield_now](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync#barrier-yield_now)
