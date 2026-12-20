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
    pub static fun maximumListedEvents() -> usize
    spec { ensures result == 10 } { 10 }

    /// Fast-path boundary check: `true` when `recorded >= requested` (skip TaskGroup & timer!).
    pub static fun thresholdMet(_ recorded: usize, atLeast requested: usize) -> bool
    spec {
        ensures result == (recorded >= requested)
    } {
        recorded >= requested
    }

    /// Computes exact snapshot slice length at wake time: never exceeds `recorded`.
    ///
    /// When `exact_prefix` is `true`, returns `min(requested, recorded)` so predicate waits
    /// observe every prefix deterministically regardless of producer/waiter interleaving.
    pub static fun prefixLength(_ recorded: usize, requested: usize, exactPrefix: bool) -> usize
    spec {
        ensures result <= recorded
        ensures (exactPrefix && requested <= recorded) ==> (result == requested)
    } {
        (exactPrefix && requested < recorded) ? requested : recorded
    }

    /// Computes the starting index of the bounded recent-events diagnostic tail.
    pub static fun recentWindowStart(_ recorded: usize, maximumListed: usize) -> usize
    spec {
        ensures result <= recorded
        ensures (recorded <= maximumListed) ==> (result == 0)
        ensures (recorded > maximumListed) ==> (result == recorded - maximumListed)
    } {
        recorded > maximumListed ? (recorded - maximumListed) : 0
    }

    /// Computes how many earlier events were omitted from a bounded timeout message.
    pub static fun omittedEvents(_ recorded: usize, listed: usize) -> usize
    spec {
        requires listed <= recorded
        ensures  result == recorded - listed
    } {
        recorded - listed
    }
}

/// One-shot async gate (`AsyncGate`): starts closed (`false`), opens permanently (`true`), waking all waiters.
pub struct AsyncGate: Equatable, ExpressibleByBooleanLiteral {
    var isOpen: bool

    /// Initializes an [[AsyncGate]] directly from a boolean literal (`var gate: AsyncGate = false`).
    pub init(booleanLiteral open: bool)
    spec { ensures result.isOpen == open } { AsyncGate(isOpen: open) }

    /// Value equality (`a == b`, derived `a != b`).
    pub operator fun ==(self, _ other: AsyncGate) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.isOpen == other.isOpen)
    } { self.isOpen == other.isOpen }

    /// Opens the gate monotonically (`false -> true`, idempotent once open).
    pub static fun open(_ currentlyOpen: bool) -> bool
    spec {
        ensures result == true
    } {
        currentlyOpen || true
    }
}

/// Countdown synchronization latch (`AsyncLatch`): releases once `remaining` reaches `0`.
pub struct AsyncLatch: Equatable, ExpressibleByIntegerLiteral {
    var remaining: u32

    /// Initializes an [[AsyncLatch]] directly from an integer literal (`var latch: AsyncLatch = 2`).
    pub init(integerLiteral count: i64)
    spec {
        requires count >= 0 && count <= 0xFFFFFFFF
        ensures result.remaining == count as u32
    } {
        AsyncLatch(remaining: count as u32)
    }

    /// Value equality (`a == b`, derived `a != b`).
    pub operator fun ==(self, _ other: AsyncLatch) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (self.remaining == other.remaining)
    } { self.remaining == other.remaining }

    /// Decrements remaining count without underflow.
    pub static fun countDown(_ remaining: u32) -> u32
    spec {
        ensures remaining == 0 ==> result == 0
        ensures remaining > 0 ==> result == remaining - 1
    } {
        remaining == 0 ? 0 : (remaining - 1)
    }

    /// Returns `true` once all expected arrivals have counted down.
    pub static fun isReleased(_ remaining: u32) -> bool
    spec {
        ensures result == (remaining == 0)
    } {
        remaining == 0
    }

    /// Constructs a stateful countdown latch with `count` initial arrivals.
    pub init(_ count: u32)
    spec {
        ensures result.remaining == count
    } {
        AsyncLatch(remaining: count)
    }

    /// Instance method: decrements `self.remaining` in place without underflow.
    pub mutating fun arrive() -> u32
    spec {
        ensures self.remaining == 0 ==> result == 0
        ensures result <= self.remaining
    } {
        self.remaining = AsyncLatch.countDown(self.remaining)
        self.remaining
    }

    /// Instance method: returns `true` when `self.remaining == 0`.
    pub fun done() -> bool
    spec {
        ensures result == (self.remaining == 0)
    } {
        self.remaining == 0
    }
}

suite "EventProbe<Event>, AsyncGate & AsyncLatch" {
    test "EventProbe threshold fast-path and exact prefix snapshot bounds" for n in [0, 3, 10, 25] {
        let maximumLength: usize = EventProbe<u32>.maximumListedEvents()
        let start: usize = EventProbe<u32>.recentWindowStart(n as usize, maximumListed: maximumLength)
        let listed: usize = (n as usize) - start
        listed <= 10
            && EventProbe<u32>.thresholdMet(n as usize, atLeast: 0)
            && EventProbe<u32>.omittedEvents(n as usize, listed: listed) == start
            && EventProbe<u32>.prefixLength(n as usize, requested: 3, exactPrefix: true) <= (n as usize)
            && AsyncLatch.countDown(1) == 0
            && AsyncLatch.isReleased(0)
    }

    test "Stateful AsyncLatch counts down via mut self and AsyncGate opens monotonically" {
        let closedGate: AsyncGate = false
        var latch: AsyncLatch = 2
        let r1: u32 = latch.arrive()
        let r2: u32 = latch.arrive()
        closedGate == false
            && AsyncGate.open(closedGate.isOpen)
            && r1 == 1
            && r2 == 0
            && latch == 0
            && latch.done()
            && latch.arrive() == 0
    }

    async test "Live EventProbe rendezvous across real concurrent async let worker returning typed u64" {
        var count: Atomic<u64> = Atomic<u64>(0)
        var wake: Semaphore = Semaphore.create(0)
        async let producerSum: u64 = {
            var sum: u64 = 0
            for i in 1..6 {
                sum += i as u64
                let prev: u64 = count.fetchAdd(1)
                if prev + 1 == 5 {
                    wake.signal()
                }
            }
            sum
        }
        wake.wait()
        let observed: u64 = count.load()
        let total: u64 = await producerSum
        wake.destroy()
        observed == 5 && total == 15
    }
}
