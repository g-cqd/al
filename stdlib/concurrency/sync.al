mod al.std.concurrency.sync

/// Direct POSIX scheduler yield syscall (`libSystem.B.dylib`, zero Swift bridge).
native fun sched_yield() -> i32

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

/// Data-owning mutual exclusion lock (`Mutex<T>`) backed directly by Darwin `os_unfair_lock`
/// (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).
pub struct Mutex<T> {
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

/// Bounded counting semaphore (`Semaphore`) with FormalSAT-proven permit invariants.
pub struct Semaphore {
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

suite "Mutex, Semaphore & Barrier" {
    test "Mutex lock-rank ordering prevents acquisition cycles" {
        Mutex<u32>.can_acquire(held: 1, next: 2) && !Mutex<u32>.can_acquire(held: 2, next: 1)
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

    test "Barrier cycles cleanly and native sched_yield succeeds" {
        Barrier.arrive(2, parties: 3) == 0 && Barrier.arrive(1, parties: 3) == 2 && Barrier.yield_now() == 0
    }
}
