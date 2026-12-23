/// Explicit continuation suspension registry (`ContinuationRegistry`) preventing lost wakeups and double-resume bugs in async tests.
///
/// ```al
/// expect(ContinuationRegistry<u64, u32>.compactionFloor() == 32)
/// expect(ContinuationRegistry<u64, u32>.countedLive(5, uncounted: 2) == 3)
/// ```
proven mod al.std.testing.registry

/// Shared ordered continuation registry backing both `TestClock` (key = deadline)
/// and `EventProbe<Event>` (key = event threshold).
///
/// Uses an ordered min-heap paired with an `O(1)` liveness table for lazy cancellation
/// and amortized `O(1)` heap compaction once stale slots exceed live entries above the floor.
pub struct ContinuationRegistry<Key, Value> {
    var liveTotal: usize
    var uncounted: usize
    var storedSlots: usize
    var nextIdentifier: u64

    /// Minimum stored slot count before lazy-deletion compaction triggers.
    pub static fun compactionFloor() -> usize
    spec { ensures result == 32 } { 32 }

    /// Returns the number of counted (non-harness) live parked continuations.
    ///
    /// Verified by FormalSAT: never underflows when `uncounted <= live_total`.
    pub static fun countedLive(_ liveTotal: usize, uncounted: usize) -> usize
    spec {
        requires uncounted <= liveTotal
        ensures result == liveTotal - uncounted
        ensures result <= liveTotal
    } {
        liveTotal - uncounted
    }

    /// Returns the number of stale (lazily cancelled) slots currently occupying the heap.
    pub static fun staleSlots(_ storedSlots: usize, liveTotal: usize) -> usize
    spec {
        requires liveTotal <= storedSlots
        ensures result == storedSlots - liveTotal
    } {
        storedSlots - liveTotal
    }

    /// Decides whether to compact the heap: triggers only when `stored_slots >= 32`
    /// and stale slots strictly outnumber live entries (`stale > live`), ensuring amortized `O(1)`.
    pub static fun shouldCompact(_ storedSlots: usize, liveTotal: usize) -> bool
    spec {
        requires liveTotal <= storedSlots
        requires storedSlots <= 0x3FFFFFFF
        ensures result == (storedSlots >= 32 && (storedSlots - liveTotal) > liveTotal)
    } {
        storedSlots >= 32 && (storedSlots - liveTotal) > liveTotal
    }

    /// Advances the monotonic waiter ID sequence with wrapping `u64` semantics.
    pub static fun nextWaiterIdentifier(_ current: u64) -> u64
    spec { ensures result == (current +% 1) } {
        current +% 1
    }
}

suite "ContinuationRegistry" {
    test "counted_live excludes untracked harness timers" for u in [0, 1, 3] {
        expect(ContinuationRegistry<u64, u32>.countedLive(5, uncounted: u as usize) == 5 - (u as usize))
    }

    test "compaction waits for floor=32 and stale > live" {
        expect(ContinuationRegistry<u64, u32>.compactionFloor() == 32)
        expect(ContinuationRegistry<u64, u32>.nextWaiterIdentifier(41) == 42)
        expect(!ContinuationRegistry<u64, u32>.shouldCompact(20, liveTotal: 2))
        expect(!ContinuationRegistry<u64, u32>.shouldCompact(32, liveTotal: 16))
        expect(ContinuationRegistry<u64, u32>.shouldCompact(33, liveTotal: 16))
        expect(ContinuationRegistry<u64, u32>.staleSlots(40, liveTotal: 12) == 28)
    }
}
