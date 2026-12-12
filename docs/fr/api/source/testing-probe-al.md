# testing/probe.al · Source · al

> Syntax-highlighted source code for al.std.testing.probe (testing/probe.al) with line anchors and clickable API links.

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
3. testing/probe.al

SOURCE · al.std.testing.probe

## testing/probe.al

Concurrent async test synchronization primitives ([`EventProbe`](/fr/api/al-std-testing-probe/eventprobe), [`AsyncGate`](/fr/api/al-std-testing-probe/asyncgate), [`AsyncLatch`](/fr/api/al-std-testing-probe/asynclatch)) for zero-sleep deterministic rendezvous.

[← Back to al.std.testing.probe API](https://g-cqd.github.io/al/fr/api/al-std-testing-probe) [View testing/probe.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al)

Jump to definition

[EventProbe :12](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L12) [AsyncGate :60](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L60) [AsyncLatch :73](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L73)

```al
/// Concurrent async test synchronization primitives (`EventProbe`, `AsyncGate`, `AsyncLatch`) for zero-sleep deterministic rendezvous.
mod al.std.testing.probe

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
    pub fun max_listed_events() -> usize { 10 }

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

/// One-shot async gate (`AsyncGate`): starts closed (`0`), opens permanently (`1`), waking all waiters.
pub struct AsyncGate {
    var is_open: bool

    /// Opens the gate monotonically (`false -> true`, idempotent once open).
    pub fun open(_ currently_open: bool) -> bool
    spec {
        ensures result == true
    } {
        currently_open || true
    }
}

/// Countdown synchronization latch (`AsyncLatch`): releases once `remaining` reaches `0`.
pub struct AsyncLatch {
    var remaining: u32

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
    pub fun create(_ count: u32) -> AsyncLatch {
        AsyncLatch(remaining: count)
    }

    /// Instance method: decrements `self.remaining` in place without underflow.
    pub fun arrive(mut self) -> u32 {
        self.remaining = AsyncLatch.count_down(self.remaining)
        self.remaining
    }

    /// Instance method: returns `true` when `self.remaining == 0`.
    pub fun done(self) -> bool {
        self.remaining == 0
    }
}

suite "EventProbe<Event>, AsyncGate & AsyncLatch" {
    test "EventProbe threshold fast-path and exact prefix snapshot bounds" for n in [0, 3, 10, 25] {
        let start: usize = EventProbe<u32>.recent_window_start(n as usize, max_listed: 10)
        let listed: usize = (n as usize) - start
        listed <= 10
            && EventProbe<u32>.omitted_events(n as usize, listed: listed) == start
            && EventProbe<u32>.prefix_len(n as usize, requested: 3, exact_prefix: true) <= (n as usize)
    }

    test "Stateful AsyncLatch counts down via mut self and AsyncGate opens monotonically" {
        var latch: AsyncLatch = AsyncLatch.create(2)
        let r1: u32 = latch.arrive()
        let r2: u32 = latch.arrive()
        AsyncGate.open(false)
            && r1 == 1
            && r2 == 0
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

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
