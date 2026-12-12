# concurrency/sync.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.sync (concurrency/sync.al) with line anchors and clickable API links.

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

1. [Accueil](https://g-cqd.github.io/al/fr/)
2. [API](https://g-cqd.github.io/al/fr/api)
3. concurrency/sync.al

SOURCE · al.std.concurrency.sync

## concurrency/sync.al

Hardware mutual exclusion ([`Mutex`](/fr/api/al-std-concurrency-sync/mutex)), counting OS semaphores ([`Semaphore`](/fr/api/al-std-concurrency-sync/semaphore)), cyclic barriers ([`Barrier`](/fr/api/al-std-concurrency-sync/barrier)), linear lock tokens ([`Lock`](/fr/api/al-std-concurrency-sync/lock), [`ReadLock`](/fr/api/al-std-concurrency-sync/readlock), [`WriteLock`](/fr/api/al-std-concurrency-sync/writelock), [`Permit`](/fr/api/al-std-concurrency-sync/permit)), and deterministic lock testing ([`LockSpy`](/fr/api/al-std-concurrency-sync/lockspy)).

[← Back to al.std.concurrency.sync API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync) [View concurrency/sync.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al)

Jump to definition

[Lockable :9](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L9) [Lock :18](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L18) [ReadLock :24](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L24) [WriteLock :30](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L30) [Permit :36](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L36) [Mutex :42](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L42) [LockSpy :61](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L61) [Semaphore :98](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L98) [Barrier :126](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L126)

```al
/// Hardware mutual exclusion (`Mutex`), counting OS semaphores (`Semaphore`), cyclic barriers (`Barrier`),
/// linear lock tokens (`Lock`, `ReadLock`, `WriteLock`, `Permit`), and deterministic lock testing (`LockSpy`).
mod al.std.concurrency.sync

/// Direct POSIX scheduler yield syscall (`libSystem.B.dylib`, zero Swift bridge).
native fun sched_yield() -> i32

/// Protocol seam for lock-rank deadlock prevention enforced by `FormalSAT` on every lock type.
pub protocol Lockable {
    fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool
    spec {
        ensures result == (held_rank < next_rank)
    }
}

/// Linear exclusive lock handle (`Lock<T>`) returned by `Mutex<T>` (alongside `with_lock`).
/// Statically guarantees unlock on every exit path and cannot be held across `await`.
pub linear struct Lock<T> {
    let lock_id: u32
    let rank: u16
}

/// Linear shared read lock handle (`ReadLock<T>`) returned by `RwLock<T>`.
pub linear struct ReadLock<T> {
    let lock_id: u32
    let rank: u16
}

/// Linear exclusive write lock handle (`WriteLock<T>`) returned by `RwLock<T>`.
pub linear struct WriteLock<T> {
    let lock_id: u32
    let rank: u16
}

/// Linear semaphore permit handle (`Permit`) — statically guarantees permit release.
pub linear struct Permit {
    let sem_id: u32
}

/// Data-owning mutual exclusion lock (`Mutex<T>: Lockable`) backed directly by Darwin `os_unfair_lock`
/// (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).
pub struct Mutex<T>: Lockable {
    var lock_word: u32
    var value: T

    /// Creates an unlocked `Mutex<T>` owning `initial`.
    pub fun create(_ initial: T) -> Mutex<T> {
        Mutex<T>(lock_word: 0, value: initial)
    }

    /// Strict lock-ordering deadlock prevention check (`held_rank < next_rank`).
    pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool
    spec {
        ensures result == (held_rank < next_rank)
    } {
        held_rank < next_rank
    }
}

/// Deterministic lock spy implementing [[Lockable]] to assert balanced lock/unlock counts in tests.
pub struct LockSpy: Lockable {
    var acquisitions: u32
    var releases: u32

    /// Verifies strict lock-ordering rank (`held_rank < next_rank`) per [[Lockable]].
    ///
    /// @param held_rank Rank of the currently held lock.
    /// @param next_rank Rank of the lock being acquired next.
    /// @returns `true` iff `held_rank < next_rank`.
    pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool
    spec {
        ensures result == (held_rank < next_rank)
    } {
        held_rank < next_rank
    }

    /// Creates a fresh zero-count [[LockSpy]] for deterministic unit tests.
    ///
    /// @returns Balanced [[LockSpy]] with `0` acquisitions and `0` releases.
    pub fun create() -> LockSpy {
        LockSpy(acquisitions: 0, releases: 0)
    }

    /// Records a lock acquisition on this spy.
    pub fun lock(mut self) { self.acquisitions += 1 }

    /// Records a lock release on this spy.
    pub fun unlock(mut self) { self.releases += 1 }

    /// Returns `true` when every recorded `lock()` has been matched by an `unlock()`.
    ///
    /// @returns `true` iff `acquisitions == releases`.
    pub fun is_balanced(self) -> bool { self.acquisitions == self.releases }
}

/// Bounded counting semaphore (`Semaphore`) backed directly by Darwin `dispatch_semaphore`
/// (`libSystem.B.dylib`, zero Swift runtime!) with FormalSAT-proven permit invariants.
pub struct Semaphore {
    let handle: u64
    let capacity: u32

    /// Acquires one permit when `available > 0`; never underflows.
    pub fun try_acquire(_ available: u32, capacity: u32) -> u32
    spec {
        requires available <= capacity
        ensures  result <= capacity
        ensures  available == 0 ==> result == 0
        ensures  available > 0 ==> result == available - 1
    } {
        available == 0 ? 0 : (available - 1)
    }

    /// Releases one permit up to `capacity`; never overflows.
    pub fun release(_ available: u32, capacity: u32) -> u32
    spec {
        requires available <= capacity
        ensures  result <= capacity
        ensures  available < capacity ==> result == available + 1
        ensures  available == capacity ==> result == capacity
    } {
        available < capacity ? (available + 1) : capacity
    }
}

/// Cyclic synchronization barrier (`Barrier`) for multi-thread phase rendezvous.
pub struct Barrier {
    let parties: u32

    /// Records one arriving thread, wrapping to `0` when all `parties` have arrived.
    pub fun arrive(_ arrived: u32, parties: u32) -> u32
    spec {
        requires parties >= 1
        requires arrived < parties
        ensures  result < parties
    } {
        let next: u32 = arrived + 1
        next == parties ? 0 : next
    }

    /// Cooperative OS thread yield directly via POSIX `sched_yield(2)`.
    pub fun yield_now() -> i32 {
        sched_yield()
    }
}

suite "Lockable, Mutex, LockSpy, Semaphore & Barrier" {
    test "Mutex and LockSpy satisfy Lockable protocol and balanced acquisition tracking" {
        var spy: LockSpy = LockSpy.create()
        spy.lock()
        let held_unbalanced: bool = !spy.is_balanced()
        spy.unlock()
        Mutex<u32>.can_acquire(held: 1, next: 2)
            && !LockSpy.can_acquire(held: 2, next: 1)
            && held_unbalanced
            && spy.is_balanced()
            && spy.acquisitions == 1
    }

    test "Hardware Mutex<u64> acquires Darwin os_unfair_lock and runs inline with_lock closure" {
        var m: Mutex<u64> = Mutex<u64>.create(40)
        let after: u64 = m.with_lock { val in
            val += 2
            val
        }
        let read_back: u64 = m.with_lock { val in val }
        after == 42 && read_back == 42
    }

    test "Semaphore permits remain within [0, capacity]" for avail in [0, 1, 3, 4] {
        let after_acq: u32 = Semaphore.try_acquire(avail as u32, capacity: 4)
        let after_rel: u32 = Semaphore.release(avail as u32, capacity: 4)
        after_acq <= 4 && after_rel <= 4
    }

    test "OS Semaphore executes live Darwin dispatch_semaphore wait/try_wait/signal/destroy" {
        var sem: Semaphore = Semaphore.create(initial: 2, capacity: 2)
        let p1: bool = sem.try_wait()
        let p2: bool = sem.try_wait()
        let empty: bool = !sem.try_wait()
        let _ = sem.signal()
        let w: i64 = sem.wait()
        // Restore count back to initial value (2) before dispatch_release!
        let _ = sem.signal()
        let _ = sem.signal()
        sem.destroy()
        p1 && p2 && empty && w == 0
    }

    test "Barrier cycles cleanly and native sched_yield succeeds" {
        Barrier.arrive(2, parties: 3) == 0 && Barrier.arrive(1, parties: 3) == 2 && Barrier.yield_now() == 0
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
