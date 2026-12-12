# testing/registry.al · Source · al

> Syntax-highlighted source code for al.std.testing.registry (testing/registry.al) with line anchors and clickable API links.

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
3. testing/registry.al

SOURCE · al.std.testing.registry

## testing/registry.al

Explicit continuation suspension registry ([`ContinuationRegistry`](/fr/api/al-std-testing-registry#continuationregistry)) preventing lost wakeups and double-resume bugs in async tests.

[← Back to al.std.testing.registry API](https://g-cqd.github.io/al/fr/api/al-std-testing-registry) [View testing/registry.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al)

Jump to definition

[ContinuationRegistry :9](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L9)

```al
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
    pub fun compaction_floor() -> usize { 32 }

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
    pub fun next_waiter_id(_ current: u64) -> u64 {
        current +% 1
    }
}

suite "ContinuationRegistry" {
    test "counted_live excludes untracked harness timers" for u in [0, 1, 3] {
        ContinuationRegistry<u64, u32>.counted_live(5, uncounted: u as usize) == 5 - (u as usize)
    }

    test "compaction waits for floor=32 and stale > live" {
        !ContinuationRegistry<u64, u32>.should_compact(20, live_total: 2)
            && !ContinuationRegistry<u64, u32>.should_compact(32, live_total: 16)
            && ContinuationRegistry<u64, u32>.should_compact(33, live_total: 16)
            && ContinuationRegistry<u64, u32>.stale_slots(40, live_total: 12) == 28
    }
}

```

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
