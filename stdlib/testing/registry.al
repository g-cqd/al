/// Explicit continuation suspension registry (`ContinuationRegistry`) preventing lost wakeups and double-resume bugs in async tests.
mod al.std.testing.registry

/// Shared ordered continuation registry backing both `TestClock` (key = deadline)
/// and `EventProbe<Event>` (key = event threshold).
///
/// Uses an ordered min-heap paired with an `O(1)` liveness table for lazy cancellation
/// and amortized `O(1)` heap compaction once stale slots exceed live entries above the floor.
pub struct ContinuationRegistry<Key, Value> {
    var live_total: usize
    var uncounted: usize
    var stored_slots: usize
    var next_id: u64

    /// Minimum stored slot count before lazy-deletion compaction triggers.
    pub fun compaction_floor() -> usize
    spec { ensures result == 32 } { 32 }

    /// Returns the number of counted (non-harness) live parked continuations.
    ///
    /// Verified by FormalSAT: never underflows when `uncounted <= live_total`.
    pub fun counted_live(_ live_total: usize, uncounted: usize) -> usize
    spec {
        requires uncounted <= live_total
        ensures  result == live_total - uncounted
        ensures  result <= live_total
    } {
        live_total - uncounted
    }

    /// Returns the number of stale (lazily cancelled) slots currently occupying the heap.
    pub fun stale_slots(_ stored_slots: usize, live_total: usize) -> usize
    spec {
        requires live_total <= stored_slots
        ensures  result == stored_slots - live_total
    } {
        stored_slots - live_total
    }

    /// Decides whether to compact the heap: triggers only when `stored_slots >= 32`
    /// and stale slots strictly outnumber live entries (`stale > live`), ensuring amortized `O(1)`.
    pub fun should_compact(_ stored_slots: usize, live_total: usize) -> bool
    spec {
        requires live_total <= stored_slots
        requires stored_slots <= 0x3FFFFFFF
        ensures  result == (stored_slots >= 32 && (stored_slots - live_total) > live_total)
    } {
        stored_slots >= 32 && (stored_slots - live_total) > live_total
    }

    /// Advances the monotonic waiter ID sequence with wrapping `u64` semantics.
    pub fun next_waiter_id(_ current: u64) -> u64
    spec { ensures result == (current +% 1) } {
        current +% 1
    }
}

suite "ContinuationRegistry" {
    test "counted_live excludes untracked harness timers" for u in [0, 1, 3] {
        ContinuationRegistry<u64, u32>.counted_live(5, uncounted: u as usize) == 5 - (u as usize)
    }

    test "compaction waits for floor=32 and stale > live" {
        ContinuationRegistry<u64, u32>.compaction_floor() == 32
            && ContinuationRegistry<u64, u32>.next_waiter_id(41) == 42
            && !ContinuationRegistry<u64, u32>.should_compact(20, live_total: 2)
            && !ContinuationRegistry<u64, u32>.should_compact(32, live_total: 16)
            && ContinuationRegistry<u64, u32>.should_compact(33, live_total: 16)
            && ContinuationRegistry<u64, u32>.stale_slots(40, live_total: 12) == 28
    }
}
