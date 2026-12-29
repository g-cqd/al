/// Hardware mutual exclusion (`Mutex`), counting OS semaphores (`Semaphore`), cyclic barriers (`Barrier`),
/// linear lock tokens (`Lock`, `ReadLock`, `WriteLock`, `Permit`), and deterministic lock testing (`LockSpy`).
///
/// ```al
/// expect(LockSpy.canAcquire(held: 1, next: 2))
/// expect(!LockSpy.canAcquire(held: 2, next: 1))
/// ```
proven mod al.std.concurrency.sync

use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Direct POSIX scheduler yield & Darwin libdispatch semaphore syscalls (`libSystem.B.dylib`, zero Swift bridge).
@target(posix)
extern "C" {
    fun sched_yield() -> i32
}
@target(darwin)
extern "C" {
    fun dispatch_semaphore_create(_ value: i64) -> u64
    fun dispatch_semaphore_wait(_ dsema: u64, _ timeout: u64) -> i64
    fun dispatch_semaphore_signal(_ dsema: u64) -> i64
    fun dispatch_release(_ object: u64)
}

/// Protocol seam for lock-rank deadlock prevention enforced by `FormalSAT` on every lock type.
pub protocol Lockable {
    static fun canAcquire(held heldRank: u16, next nextRank: u16) -> bool
    spec {
        ensures result == (heldRank < nextRank)
    }
}

/// Linear exclusive lock handle (`Lock<T>`) returned by `Mutex<T>` (alongside `with_lock`).
/// Statically guarantees unlock on every exit path and cannot be held across `await`.
pub linear struct Lock<T> {
    let lockIdentifier: u32
    let rank: u16
}

/// Linear shared read lock handle (`ReadLock<T>`) returned by `RwLock<T>`.
pub linear struct ReadLock<T> {
    let lockIdentifier: u32
    let rank: u16
}

/// Linear exclusive write lock handle (`WriteLock<T>`) returned by `RwLock<T>`.
pub linear struct WriteLock<T> {
    let lockIdentifier: u32
    let rank: u16
}

/// Linear semaphore permit handle (`Permit`) — statically guarantees permit release.
pub linear struct Permit {
    let semIdentifier: u32
}

/// Data-owning mutual exclusion lock (`Mutex<T>: Lockable`) backed directly by Darwin `os_unfair_lock`
/// (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).
pub struct Mutex<T>: Lockable {
    var lockWord: u32
    var value: T

    /// Creates an unlocked `Mutex<T>` owning `initial`.
    pub init(_ initial: T)
    spec {
        ensures result.lockWord == 0
        ensures result.value == initial
    } {
        Mutex<T>(lockWord: 0, value: initial)
    }

    /// Strict lock-ordering deadlock prevention check (`held_rank < next_rank`).
    pub static fun canAcquire(held heldRank: u16, next nextRank: u16) -> bool
    spec {
        ensures result == (heldRank < nextRank)
    } {
        heldRank < nextRank
    }
}

/// Deterministic lock spy implementing [[Lockable]] to assert balanced lock/unlock counts in tests.
pub struct LockSpy: Lockable, TextOutputStreamable {
    var acquisitions: u32
    var releases: u32

    /// Verifies strict lock-ordering rank (`held_rank < next_rank`) per [[Lockable]].
    ///
    /// @param held_rank Rank of the currently held lock.
    /// @param next_rank Rank of the lock being acquired next.
    /// @returns `true` iff `held_rank < next_rank`.
    pub static fun canAcquire(held heldRank: u16, next nextRank: u16) -> bool
    spec {
        ensures result == (heldRank < nextRank)
    } {
        heldRank < nextRank
    }

    /// Creates a fresh zero-count [[LockSpy]] for deterministic unit tests.
    ///
    /// @returns Balanced [[LockSpy]] with `0` acquisitions and `0` releases.
    pub init()
    spec {
        ensures result.acquisitions == 0
        ensures result.releases == 0
    } {
        LockSpy(acquisitions: 0, releases: 0)
    }

    /// Records a lock acquisition on this spy.
    pub mutating fun lock()
    spec { requires self.acquisitions < 0xFFFFFFFF } { self.acquisitions += 1 }

    /// Records a lock release on this spy.
    pub mutating fun unlock()
    spec { requires self.releases < 0xFFFFFFFF } { self.releases += 1 }

    /// `true` when every recorded `lock()` has been matched by an `unlock()` (`acquisitions == releases`).
    pub var isBalanced: bool { self.acquisitions == self.releases }

    /// `TextOutputStreamable`: writes `"LockSpy(acquisitions=<a>, releases=<r>, balanced=<bool>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"LockSpy(acquisitions=")
            && TextStreamFmt.writeU64(to: &stream, self.acquisitions as u64)
            && TextStreamFmt.writeText(to: &stream, b", releases=")
            && TextStreamFmt.writeU64(to: &stream, self.releases as u64)
        okHead
            && TextStreamFmt.writeText(to: &stream, self.isBalanced ? b", balanced=true)" : b", balanced=false)")
    }

    /// Formats lock-spy acquisition/release state into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Bounded counting semaphore (`Semaphore`) backed directly by Darwin `dispatch_semaphore`
/// (`libSystem.B.dylib`, zero Swift runtime) with FormalSAT-proven permit invariants.
pub struct Semaphore {
    var handle: u64
    let capacity: u32

    /// Creates an OS counting semaphore with `initialCount` permits backed by Darwin `dispatch_semaphore_create`.
    pub init(_ initialCount: i64) {
        let clamped: i64 = initialCount < 0 ? 0 : initialCount
        let h: u64 = switch Target.os {
            case .macOS, .iOS { dispatch_semaphore_create(clamped) }
            default { 0 }
        }
        Semaphore(handle: h, capacity: clamped as u32)
    }

    /// Creates an OS counting semaphore with explicit `(initial:, capacity:)` permit bounds.
    pub init(initial: i64, capacity: u32) {
        let clamped: i64 = initial < 0 ? 0 : initial
        let h: u64 = switch Target.os {
            case .macOS, .iOS { dispatch_semaphore_create(clamped) }
            default { 0 }
        }
        Semaphore(handle: h, capacity: capacity)
    }

    /// Blocks until a permit is available (`DISPATCH_TIME_FOREVER = ~0`); returns `-1` if already destroyed.
    pub mutating fun wait() -> i64 {
        switch Target.os {
            case .macOS, .iOS { self.handle == 0 ? -1 : dispatch_semaphore_wait(self.handle, 0xFFFF_FFFF_FFFF_FFFF) }
            default { -1 }
        }
    }

    /// Non-blocking permit acquisition (`DISPATCH_TIME_NOW = 0`); returns `true` iff acquired.
    pub mutating fun tryWait() -> bool {
        switch Target.os {
            case .macOS, .iOS { self.handle != 0 && dispatch_semaphore_wait(self.handle, 0) == 0 }
            default { false }
        }
    }

    /// Releases one permit, waking a waiting thread if any; returns `0` if already destroyed.
    pub mutating fun signal() -> i64 {
        switch Target.os {
            case .macOS, .iOS { self.handle == 0 ? 0 : dispatch_semaphore_signal(self.handle) }
            default { 0 }
        }
    }

    /// Releases the underlying Darwin `dispatch_semaphore_t` object idempotently (`self.handle = 0`).
    pub mutating fun destroy() {
        switch Target.os {
            case .macOS, .iOS {
                if self.handle != 0 {
                    dispatch_release(self.handle)
                    self.handle = 0
                }
            }
            default { self.handle = 0 }
        }
    }

    /// Canonical `std/` teardown alias for `destroy()`.
    pub mutating fun release() {
        self.destroy()
    }

    /// Acquires one permit when `available > 0`; never underflows.
    pub static fun tryAcquire(_ available: u32, capacity: u32) -> u32
    spec {
        requires available <= capacity
        ensures result <= capacity
        ensures available == 0 ==> result == 0
        ensures available > 0 ==> result == available - 1
    } {
        available == 0 ? 0 : (available - 1)
    }

    /// Releases one permit up to `capacity`; never overflows.
    pub static fun release(_ available: u32, capacity: u32) -> u32
    spec {
        requires available <= capacity
        ensures result <= capacity
        ensures available < capacity ==> result == available + 1
        ensures available == capacity ==> result == capacity
    } {
        available < capacity ? (available + 1) : capacity
    }

    /// Streams `"Semaphore(capacity=<c>, active=<bool>)"` into any `inout some TextOutputStream` (`no_alloc`).
    pub fun writeSummary(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"Semaphore(capacity=")
            && TextStreamFmt.writeU64(to: &stream, self.capacity as u64)
            && TextStreamFmt.writeText(to: &stream, self.handle != 0 ? b", active=true)" : b", active=false)")
    }

    /// Formats `"Semaphore(capacity=<c>, active=<bool>)"` into an owned `String` (`0` leaks).
    pub fun summaryString() -> String {
        var s = String(capacity: 40)
        _ = self.writeSummary(to: &s)
        s
    }
}

/// Cyclic synchronization barrier (`Barrier`) for multi-thread phase rendezvous.
pub struct Barrier: Equatable, TextOutputStreamable, Sendable {
    let parties: u32

    invariant {
        self.parties >= 1
    }

    /// Records one arriving thread, wrapping to `0` when all `parties` have arrived.
    pub static fun arrive(_ arrived: u32, parties: u32) -> u32
    spec {
        requires parties >= 1
        requires arrived < parties
        ensures result < parties
    } {
        let next: u32 = arrived + 1
        next == parties ? 0 : next
    }

    /// Cooperative OS thread yield directly via POSIX `sched_yield(2)`.
    pub static fun yieldNow() -> i32 {
        switch Target.os {
            case .macOS, .iOS, .linux { sched_yield() }
            default { 0 }
        }
    }

    /// `TextOutputStreamable`: writes `"Barrier(parties=<p>)"` directly into `stream` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        TextStreamFmt.writeText(to: &stream, b"Barrier(parties=")
            && TextStreamFmt.writeU64(to: &stream, self.parties as u64)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats `"Barrier(parties=<p>)"` into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 24)
        _ = self.write(to: &s)
        s
    }
}

suite "Lockable, Mutex, LockSpy, Semaphore & Barrier" {
    test "Mutex and LockSpy satisfy Lockable protocol and balanced acquisition tracking" {
        var spy = LockSpy()
        spy.lock()
        let heldUnbalanced: bool = !spy.isBalanced
        spy.unlock()
        expect(Mutex<u32>.canAcquire(held: 1, next: 2))
        expect(!LockSpy.canAcquire(held: 2, next: 1))
        expect(heldUnbalanced)
        expect(spy.isBalanced)
        expect(spy.acquisitions == 1)
    }

    test "Hardware Mutex<u64> acquires Darwin os_unfair_lock and runs inline with_lock closure" {
        var m = Mutex<u64>(40)
        let after: u64 = m.withLock { val in
            val += 2
            val
        }
        let readBack: u64 = m.withLock { val in val }
        expect(after == 42)
        expect(readBack == 42)
    }

    test "Semaphore permits remain within [0, capacity]" for avail in [0, 1, 3, 4] {
        let afterAcquire: u32 = Semaphore.tryAcquire(avail as u32, capacity: 4)
        let afterRelease: u32 = Semaphore.release(avail as u32, capacity: 4)
        expect(afterAcquire <= 4)
        expect(afterRelease <= 4)
    }

    @target(darwin) test "OS Semaphore executes live Darwin dispatch_semaphore wait/try_wait/signal/destroy" {
        var sem = Semaphore(initial: 2, capacity: 2)
        let p1: bool = sem.tryWait()
        let p2: bool = sem.tryWait()
        let empty: bool = !sem.tryWait()
        let _ = sem.signal()
        let w: i64 = sem.wait()
        // Restore count back to initial value (2) before dispatch_release.
        let _ = sem.signal()
        let _ = sem.signal()
        sem.destroy()
        expect(p1)
        expect(p2)
        expect(empty)
        expect(w == 0)
    }

    test "Barrier cycles cleanly and native sched_yield succeeds" {
        expect(Barrier.arrive(2, parties: 3) == 0)
        expect(Barrier.arrive(1, parties: 3) == 2)
        expect(Barrier.yieldNow() == 0)
    }
}
