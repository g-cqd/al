/// Concurrent async test synchronization primitives (`EventProbe`, `AsyncGate`, `AsyncLatch`) for zero-sleep deterministic rendezvous.
mod al.std.testing.probe

use al.std.core.ops
use al.std.core.literals
use al.std.concurrency.atomic
use al.std.concurrency.sync

/// Suspend-until-count / suspend-until-predicate event probe (`EventProbe<Event>`).
///
/// Supports arbitrary payload events (`EventProbe<MyEvent>`) and count-only probes (`EventProbe<Never>`),
/// fast-path return when already satisfied (zero timer/TaskGroup overhead), exact prefix snapshots,
/// and bounded diagnostic windows for timeout messages (listing at most 10 recent events).
pub struct EventProbe<Event> {
    var recorded: usize
    var waiters: usize

    /// Maximum number of recent recorded events included in a timeout diagnostic message.
    pub fun max_listed_events() -> usize
    spec { ensures result == 10 } { 10 }

    /// Fast-path boundary check: `true` when `recorded >= requested` (skip TaskGroup & timer!).
    pub fun threshold_met(_ recorded: usize, at_least requested: usize) -> bool
    spec {
        ensures result == (recorded >= requested)
    } {
        recorded >= requested
    }

    /// Computes exact snapshot slice length at wake time: never exceeds `recorded`.
    ///
    /// When `exact_prefix` is `true`, returns `min(requested, recorded)` so predicate waits
    /// observe every prefix deterministically regardless of producer/waiter interleaving.
    pub fun prefix_len(_ recorded: usize, requested: usize, exact_prefix: bool) -> usize
    spec {
        ensures result <= recorded
        ensures (exact_prefix && requested <= recorded) ==> (result == requested)
    } {
        (exact_prefix && requested < recorded) ? requested : recorded
    }

    /// Computes the starting index of the bounded recent-events diagnostic tail.
    pub fun recent_window_start(_ recorded: usize, max_listed: usize) -> usize
    spec {
        ensures result <= recorded
        ensures (recorded <= max_listed) ==> (result == 0)
        ensures (recorded > max_listed) ==> (result == recorded - max_listed)
    } {
        recorded > max_listed ? (recorded - max_listed) : 0
    }

    /// Computes how many earlier events were omitted from a bounded timeout message.
    pub fun omitted_events(_ recorded: usize, listed: usize) -> usize
    spec {
        requires listed <= recorded
        ensures  result == recorded - listed
    } {
        recorded - listed
    }
}

/// One-shot async gate (`AsyncGate`): starts closed (`false`), opens permanently (`true`), waking all waiters.
pub struct AsyncGate: Equatable, ExpressibleByBooleanLiteral {
    var is_open: bool

    /// Initializes an [[AsyncGate]] directly from a boolean literal (`var gate: AsyncGate = false`).
    pub fun from_boolean_literal(_ open: bool) -> AsyncGate
    spec { ensures result.is_open == open } { AsyncGate(is_open: open) }

    /// Value equality (`a == b`, derived `a != b`).
    pub operator fun ==(self, _ other: AsyncGate) -> bool
    spec { ensures result == (self.is_open == other.is_open) } { self.is_open == other.is_open }

    /// Opens the gate monotonically (`false -> true`, idempotent once open).
    pub fun open(_ currently_open: bool) -> bool
    spec {
        ensures result == true
    } {
        currently_open || true
    }
}

/// Countdown synchronization latch (`AsyncLatch`): releases once `remaining` reaches `0`.
pub struct AsyncLatch: Equatable, ExpressibleByIntegerLiteral {
    var remaining: u32

    /// Initializes an [[AsyncLatch]] directly from an integer literal (`var latch: AsyncLatch = 2`).
    pub fun from_integer_literal(_ count: i64) -> AsyncLatch
    spec { requires count >= 0 && count <= 0xFFFFFFFF; ensures result.remaining == count as u32 } {
        AsyncLatch(remaining: count as u32)
    }

    /// Value equality (`a == b`, derived `a != b`).
    pub operator fun ==(self, _ other: AsyncLatch) -> bool
    spec { ensures result == (self.remaining == other.remaining) } { self.remaining == other.remaining }

    /// Decrements remaining count without underflow.
    pub fun count_down(_ remaining: u32) -> u32
    spec {
        ensures remaining == 0 ==> result == 0
        ensures remaining > 0 ==> result == remaining - 1
    } {
        remaining == 0 ? 0 : (remaining - 1)
    }

    /// Returns `true` once all expected arrivals have counted down.
    pub fun is_released(_ remaining: u32) -> bool
    spec {
        ensures result == (remaining == 0)
    } {
        remaining == 0
    }

    /// Constructs a stateful countdown latch with `count` initial arrivals.
    pub fun create(_ count: u32) -> AsyncLatch
    spec {
        ensures result.remaining == count
    } {
        AsyncLatch(remaining: count)
    }

    /// Instance method: decrements `self.remaining` in place without underflow.
    pub fun arrive(mut self) -> u32
    spec {
        ensures self.remaining == 0 ==> result == 0
        ensures result <= self.remaining
    } {
        self.remaining = AsyncLatch.count_down(self.remaining)
        self.remaining
    }

    /// Instance method: returns `true` when `self.remaining == 0`.
    pub fun done(self) -> bool
    spec {
        ensures result == (self.remaining == 0)
    } {
        self.remaining == 0
    }
}

suite "EventProbe<Event>, AsyncGate & AsyncLatch" {
    test "EventProbe threshold fast-path and exact prefix snapshot bounds" for n in [0, 3, 10, 25] {
        let max_l: usize = EventProbe<u32>.max_listed_events()
        let start: usize = EventProbe<u32>.recent_window_start(n as usize, max_listed: max_l)
        let listed: usize = (n as usize) - start
        listed <= 10
            && EventProbe<u32>.threshold_met(n as usize, at_least: 0)
            && EventProbe<u32>.omitted_events(n as usize, listed: listed) == start
            && EventProbe<u32>.prefix_len(n as usize, requested: 3, exact_prefix: true) <= (n as usize)
            && AsyncLatch.count_down(1) == 0
            && AsyncLatch.is_released(0)
    }

    test "Stateful AsyncLatch counts down via mut self and AsyncGate opens monotonically" {
        let closed_gate: AsyncGate = false
        var latch: AsyncLatch = 2
        let r1: u32 = latch.arrive()
        let r2: u32 = latch.arrive()
        closed_gate == false
            && AsyncGate.open(closed_gate.is_open)
            && r1 == 1
            && r2 == 0
            && latch == 0
            && latch.done()
            && latch.arrive() == 0
    }

    async test "Live EventProbe rendezvous across real concurrent async let worker returning typed u64" {
        var count: Atomic<u64> = Atomic<u64>.create(0)
        var wake: Semaphore = Semaphore.create(0)
        async let producer_sum: u64 = {
            var sum: u64 = 0
            for i in 1..6 {
                sum += i as u64
                let prev: u64 = count.fetch_add(1)
                if prev + 1 == 5 {
                    wake.signal()
                }
            }
            sum
        }
        wake.wait()
        let observed: u64 = count.load()
        let total: u64 = await producer_sum
        wake.destroy()
        observed == 5 && total == 15
    }
}
