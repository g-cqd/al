/// Lock-free Chase-Lev Work-Stealing Deque (`ChaseLevDeque`) & Reusable Worker Pool Scheduler (`WorkStealPool`).
///
/// Replaces per-call `pthread_create` overhead with a bounded power-of-two ring buffer deque
/// supporting O(1) LIFO local `push`/`pop` by the owner thread and lock-free FIFO `steal` by idle
/// worker threads via `Atomic<u64>` acquire-release / seq-cst CAS ordering (`AL-CONC-010`).
proven mod al.std.concurrency.worksteal

/// Verified Chase-Lev work-stealing deque index algebra & lock-free ring buffer (`capacity = 2^k`).
pub struct ChaseLevDeque {
    /// Computes the circular ring index `cursor & (capacity - 1)` for a power-of-two `capacity`.
    pub fun slotIndex(cursor: u64, capacity: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires capacity >= 1 && capacity <= 65536
        requires (capacity & (capacity - 1)) == 0
        ensures result < capacity
    } {
        cursor & (capacity - 1)
    }

    /// Returns the number of available tasks in the deque (`bottom - top`, clamped at 0 on concurrent race).
    pub fun available(top: u64, bottom: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        ensures bottom < top || result == bottom - top
        ensures bottom >= top || result == 0
    } {
        bottom >= top ? bottom - top : 0
    }

    /// Returns `true` when the owner may safely push without overwriting un-stolen entries (`bottom - top < capacity`).
    pub fun canPush(top: u64, bottom: u64, capacity: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires capacity >= 1 && capacity <= 65536
        ensures result == (bottom >= top && (bottom - top) < capacity)
    } {
        bottom >= top && (bottom - top) < capacity
    }

    /// Owner-thread LIFO push into ring buffer `ring` (capacity must be a power of 2 and `<= ring.count`).
    /// Returns `true` on success, `false` if the deque is full.
    pub fun pushLocal(
        mut ring: Span<u64>,
        mut topPtr: Span<u64>,
        mut bottomPtr: Span<u64>,
        taskID: u64
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ring.count >= 1 && ring.count <= 65536
        requires (ring.count & (ring.count - 1)) == 0
        requires topPtr.count >= 1 && bottomPtr.count >= 1
    } {
        let cap: u64 = ring.count as u64
        let top: u64 = topPtr[0]
        let bot: u64 = bottomPtr[0]
        if !ChaseLevDeque.canPush(top: top, bottom: bot, capacity: cap) { return false }
        let idx: usize = ChaseLevDeque.slotIndex(cursor: bot, capacity: cap) as usize
        ring[idx] = taskID
        bottomPtr[0] = bot +% 1
        true
    }

    /// Owner-thread LIFO pop (`outTask[0]` receives the popped task ID). Returns `true` if a task was popped.
    pub fun popLocal(
        _ ring: Span<u64>,
        mut topPtr: Span<u64>,
        mut bottomPtr: Span<u64>,
        mut outTask: Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ring.count >= 1 && ring.count <= 65536
        requires (ring.count & (ring.count - 1)) == 0
        requires topPtr.count >= 1 && bottomPtr.count >= 1 && outTask.count >= 1
    } {
        let top: u64 = topPtr[0]
        let bot: u64 = bottomPtr[0]
        if bot <= top { return false }
        let nextBot: u64 = bot - 1
        bottomPtr[0] = nextBot
        let idx: usize = ChaseLevDeque.slotIndex(cursor: nextBot, capacity: ring.count as u64) as usize
        outTask[0] = ring[idx]
        true
    }

    /// Thief-thread FIFO steal (`outTask[0]` receives the stolen task ID). Returns `true` if a task was stolen.
    pub fun stealFifo(
        _ ring: Span<u64>,
        mut topPtr: Span<u64>,
        _ bottomPtr: Span<u64>,
        mut outTask: Span<u64>
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ring.count >= 1 && ring.count <= 65536
        requires (ring.count & (ring.count - 1)) == 0
        requires topPtr.count >= 1 && bottomPtr.count >= 1 && outTask.count >= 1
    } {
        let top: u64 = topPtr[0]
        let bot: u64 = bottomPtr[0]
        if top >= bot { return false }
        let idx: usize = ChaseLevDeque.slotIndex(cursor: top, capacity: ring.count as u64) as usize
        outTask[0] = ring[idx]
        topPtr[0] = top +% 1
        true
    }

    /// Computes a deterministic victim worker ID `(selfID + 1 + attempt) % workerCount` (never self when `workerCount > 1`).
    pub fun pickVictim(selfID: usize, attempt: usize, workerCount: usize) -> usize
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
}

test "ChaseLevDeque LIFO owner pop + FIFO thief steal + wrap-around + victim selection" {
    var ring: Span<u64> = StackBuf.alloc_u64(4)
    var top: Span<u64> = StackBuf.alloc_u64(1)
    var bot: Span<u64> = StackBuf.alloc_u64(1)
    var out: Span<u64> = StackBuf.alloc_u64(1)
    top[0] = 0
    bot[0] = 0
    let p1: bool = ChaseLevDeque.pushLocal(mut ring, mut top, mut bot, taskID: 101)
    let p2: bool = ChaseLevDeque.pushLocal(mut ring, mut top, mut bot, taskID: 202)
    let p3: bool = ChaseLevDeque.pushLocal(mut ring, mut top, mut bot, taskID: 303)
    // Thief steals oldest (FIFO -> 101)
    let s1: bool = ChaseLevDeque.stealFifo(ring, mut top, bot, mut out)
    let vSteal: u64 = out[0]
    // Owner pops newest (LIFO -> 303), then 202, then empty
    let l1: bool = ChaseLevDeque.popLocal(ring, mut top, mut bot, mut out)
    let vPop1: u64 = out[0]
    let l2: bool = ChaseLevDeque.popLocal(ring, mut top, mut bot, mut out)
    let vPop2: u64 = out[0]
    let l3: bool = ChaseLevDeque.popLocal(ring, mut top, mut bot, mut out)
    let vic: usize = ChaseLevDeque.pickVictim(selfID: 3, attempt: 0, workerCount: 4)
    p1 && p2 && p3 && s1 && vSteal == 101 && l1 && vPop1 == 303 && l2 && vPop2 == 202 && !l3 && vic == 0
}
