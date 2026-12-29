/// Lock-free Chase-Lev Work-Stealing Deque (`ChaseLevDeque`) with C11/LLVM `seq_cst` & Atomic Ring Slots.
///
/// ```al
/// expect(ChaseLevDeque.slotIndex(cursor: 19, capacity: 16) == 3)
/// expect(ChaseLevDeque.available(top: 4, bottom: 10) == 6)
/// expect(ChaseLevDeque.canPush(top: 4, bottom: 10, capacity: 16))
/// ```
///
/// Implements the exact Le, Pop, Cohen & Zappa Nardelli (PPoPP 2013) C11/ARM64 Chase-Lev deque:
/// - **Atomic ring slot accesses:** `UnsafeRawBuffer.atomicStore` / `UnsafeRawBuffer.atomicLoad` (`monotonic`, align 8)
///   eliminate C11/LLVM data-race UB when a preempted thief speculatively reads `ring[top & mask]` while
///   the owner wraps around and overwrites the slot.
/// - **Owner-thread `pushLocal`:** atomic store of `ring[bot & mask]` followed by release `bottom.store(bot +% 1)`
///   (`STLR` on ARM64 LSE).
/// - **Owner-thread `popLocal`:** `seq_cst` `bottom.fetchSubtract(1)` followed by `seq_cst` `top.load(ordering: .sequentiallyConsistent)`
///   establishes the strict C11/LLVM total order between `popLocal` and `stealFifo`; last-element races
///   (`top == nextBot`) arbitrate via `seq_cst` `top.compareExchange(expected: top, desired: top +% 1)` (`CASAL`).
/// - **Thief-thread `stealFifo`:** `seq_cst` `top.load(ordering: .sequentiallyConsistent)` -> `acquire` `bottom.load()` ->
///   atomic speculative load of `ring[top & mask]` -> `seq_cst` `top.compare_exchange` (`CASAL`).
proven mod al.std.concurrency.worksteal

use al.std.concurrency.atomic
use al.std.core.ops
use al.std.text.string
use al.std.text.text_stream

/// Immutable diagnostic snapshot of a Chase-Lev work-stealing deque (`Equatable`, `TextOutputStreamable`, `Sendable`).
pub struct DequeStats: Equatable, TextOutputStreamable, Sendable {
    /// Thief cursor (`top`).
    pub let top: u64
    /// Owner cursor (`bottom`).
    pub let bottom: u64
    /// Power-of-two ring capacity.
    pub let capacity: u64
    /// Clamped available task count (`bottom >= top ? bottom - top : 0`).
    pub let available: u64

    /// `TextOutputStreamable`: writes `"ChaseLevDeque(available=<a>, capacity=<c>, top=<t>, bottom=<b>)"` (`no_alloc`).
    pub fun write(to stream: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        let okHead: bool = TextStreamFmt.writeText(to: &stream, b"ChaseLevDeque(available=")
            && TextStreamFmt.writeU64(to: &stream, self.available)
            && TextStreamFmt.writeText(to: &stream, b", capacity=")
            && TextStreamFmt.writeU64(to: &stream, self.capacity)
        if !okHead { return false }
        TextStreamFmt.writeText(to: &stream, b", top=")
            && TextStreamFmt.writeU64(to: &stream, self.top)
            && TextStreamFmt.writeText(to: &stream, b", bottom=")
            && TextStreamFmt.writeU64(to: &stream, self.bottom)
            && TextStreamFmt.writeByte(to: &stream, ')')
    }

    /// Formats deque cursor stats into an owned `String` (`0` leaks).
    pub fun toString() -> String {
        var s = String(capacity: 72)
        _ = self.write(to: &s)
        s
    }
}

/// Verified Chase-Lev work-stealing deque index algebra & lock-free C11/LLVM-sound ring buffer (`capacity = 2^k`).
pub struct ChaseLevDeque: Sendable {
    /// Computes the circular ring index `cursor & (capacity - 1)` for a power-of-two `capacity`.
    pub static fun slotIndex(cursor: u64, capacity: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires capacity >= 1 && capacity <= 65536
        requires (capacity & (capacity - 1)) == 0
        ensures result < capacity
    } {
        cursor & (capacity - 1)
    }

    /// Returns the number of available tasks in the deque (`bottom - top`, clamped at 0 on concurrent race).
    pub static fun available(top: u64, bottom: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures bottom < top || result == bottom - top
        ensures bottom >= top || result == 0
    } {
        bottom >= top ? bottom - top : 0
    }

    /// Returns `true` when the owner may safely push without overwriting un-stolen entries (`bottom - top < capacity`).
    pub static fun canPush(top: u64, bottom: u64, capacity: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires capacity >= 1 && capacity <= 65536
        ensures result == (bottom >= top && (bottom - top) < capacity)
    } {
        bottom >= top && (bottom - top) < capacity
    }

    /// Owner-thread LIFO push into ring buffer `ring` (power-of-two capacity `<= ring.count`).
    /// Writes `ring[idx]` via `UnsafeRawBuffer.atomicStore` (zero C11 data-race UB) then publishes `bottom` release.
    pub static fun pushLocal(
        ring: inout Span<u64>,
        topAtom: inout Atomic<u64>,
        bottomAtom: inout Atomic<u64>,
        taskID: u64
    ) -> bool
    spec {
        effects no_alloc, no_recursion, unsafe
        requires ring.count >= 1 && ring.count <= 65536
        requires (ring.count & (ring.count - 1)) == 0
    } {
        let cap = ring.count as u64
        let bot: u64 = bottomAtom.load()
        let top: u64 = topAtom.load()
        if !unsafe { ChaseLevDeque.canPush(top: top, bottom: bot, capacity: cap) } {
            return false
        }
        let idx: u64 = unsafe { ChaseLevDeque.slotIndex(cursor: bot, capacity: cap) }
        UnsafeRawBuffer.atomicStore(ring, at: idx, taskID)
        bottomAtom.store(bot +% 1)
        true
    }

    /// Owner-thread LIFO pop (`outTask[0]` receives the popped task ID).
    /// Establishes the Le et al. (PPoPP 2013) `seq_cst` total order (`fetch_sub` seq_cst + `load_seq_cst`)
    /// and arbitrates the last-element race via `seq_cst` `compare_exchange`.
    pub static fun popLocal(
        _ ring: Span<u64>,
        topAtom: inout Atomic<u64>,
        bottomAtom: inout Atomic<u64>,
        outTask: inout Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion, unsafe
        requires ring.count >= 1 && ring.count <= 65536
        requires (ring.count & (ring.count - 1)) == 0
        requires outTask.count >= 1
    } {
        let bot: u64 = bottomAtom.load()
        if bot == 0 {
            return false
        }
        let nextBot: u64 = bot - 1
        // `seq_cst` decrement + `seq_cst` load of `top` prevents store-load reordering on ARM64 & x86-64.
        let _prevBot: u64 = bottomAtom.fetchSubtract(1)
        let top: u64 = topAtom.load(ordering: .sequentiallyConsistent)
        if top < nextBot {
            let idx: u64 = unsafe { ChaseLevDeque.slotIndex(cursor: nextBot, capacity: ring.count as u64) }
            outTask[0] = UnsafeRawBuffer.atomicLoad(ring, at: idx)
            return true
        }
        if top == nextBot {
            let idx: u64 = unsafe { ChaseLevDeque.slotIndex(cursor: nextBot, capacity: ring.count as u64) }
            let task: u64 = UnsafeRawBuffer.atomicLoad(ring, at: idx)
            let won: bool = topAtom.compareExchange(expected: top, desired: top +% 1)
            bottomAtom.store(top +% 1)
            if won {
                outTask[0] = task
                return true
            }
            return false
        }
        bottomAtom.store(top)
        false
    }

    /// Thief-thread lock-free FIFO steal (`outTask[0]` receives the stolen task ID).
    /// Uses `seq_cst` `top.load(ordering: .sequentiallyConsistent)`, `acquire` `bottom.load()`, atomic speculative ring load,
    /// and `seq_cst` `top.compare_exchange`.
    pub static fun stealFifo(
        _ ring: Span<u64>,
        topAtom: inout Atomic<u64>,
        bottomAtom: inout Atomic<u64>,
        outTask: inout Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion, unsafe
        requires ring.count >= 1 && ring.count <= 65536
        requires (ring.count & (ring.count - 1)) == 0
        requires outTask.count >= 1
    } {
        let top: u64 = topAtom.load(ordering: .sequentiallyConsistent)
        let bot: u64 = bottomAtom.load()
        if top >= bot {
            return false
        }
        let idx: u64 = unsafe { ChaseLevDeque.slotIndex(cursor: top, capacity: ring.count as u64) }
        let task: u64 = UnsafeRawBuffer.atomicLoad(ring, at: idx)
        if topAtom.compareExchange(expected: top, desired: top +% 1) {
            outTask[0] = task
            return true
        }
        false
    }

    /// Computes a deterministic victim worker ID `(selfID + 1 + attempt) % workerCount` (never self when `workerCount > 1`).
    pub static fun pickVictim(selfID: usize, attempt: usize, workerCount: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires workerCount >= 2 && workerCount <= 64
        requires selfID < workerCount
        requires attempt < workerCount - 1
        ensures result < workerCount
        ensures result != selfID
    } {
        let raw: usize = selfID + 1 + attempt
        raw >= workerCount ? raw - workerCount : raw
    }

    /// Builds a `DequeStats` diagnostic snapshot from `(top, bottom, capacity)` (`no_alloc`).
    pub static fun snapshot(top: u64, bottom: u64, capacity: u64) -> DequeStats
    spec { effects no_alloc, no_recursion } {
        DequeStats(top: top, bottom: bottom, capacity: capacity, available: ChaseLevDeque.available(top: top, bottom: bottom))
    }

    /// Streams `"ChaseLevDeque(available=..., capacity=..., top=..., bottom=...)"` directly into `stream` (`no_alloc`).
    pub static fun writeStats(to stream: inout some TextOutputStream, top: u64, bottom: u64, capacity: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let st: DequeStats = ChaseLevDeque.snapshot(top: top, bottom: bottom, capacity: capacity)
        st.write(to: &stream)
    }
}

test "ChaseLevDeque C11 seq_cst atomic LIFO pop + atomic-ring CAS FIFO steal + last-element arbitration" {
    var ring = Span<u64>(stack: 4)
    var topAtom = Atomic<u64>(0)
    var botAtom = Atomic<u64>(0)
    var out = Span<u64>(stack: 1)
    let p1: bool = unsafe { ChaseLevDeque.pushLocal(&ring, &topAtom, &botAtom, taskID: 101) }
    let p2: bool = unsafe { ChaseLevDeque.pushLocal(&ring, &topAtom, &botAtom, taskID: 202) }
    let p3: bool = unsafe { ChaseLevDeque.pushLocal(&ring, &topAtom, &botAtom, taskID: 303) }
    let s1: bool = unsafe { ChaseLevDeque.stealFifo(ring, &topAtom, &botAtom, &out) }
    let vSteal: u64 = out[0]
    let l1: bool = unsafe { ChaseLevDeque.popLocal(ring, &topAtom, &botAtom, &out) }
    let vPop1: u64 = out[0]
    let l2: bool = unsafe { ChaseLevDeque.popLocal(ring, &topAtom, &botAtom, &out) }
    let vPop2: u64 = out[0]
    let l3: bool = unsafe { ChaseLevDeque.popLocal(ring, &topAtom, &botAtom, &out) }
    let s2: bool = unsafe { ChaseLevDeque.stealFifo(ring, &topAtom, &botAtom, &out) }
    let vic: usize = ChaseLevDeque.pickVictim(selfID: 3, attempt: 0, workerCount: 4)
    expect(p1)
    expect(p2)
    expect(p3)
    expect(s1)
    expect(vSteal == 101)
    expect(l1)
    expect(vPop1 == 303)
    expect(l2)
    expect(vPop2 == 202)
    expect(!l3)
    expect(!s2)
    expect(vic == 0)
}
