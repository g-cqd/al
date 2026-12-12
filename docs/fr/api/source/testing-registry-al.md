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

Explicit continuation suspension registry ([`ContinuationRegistry`](/fr/api/al-std-testing-registry/continuationregistry)) preventing lost wakeups and double-resume bugs in async tests.

[← Back to al.std.testing.registry API](https://g-cqd.github.io/al/fr/api/al-std-testing-registry) [View testing/registry.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al)

Jump to definition

[ContinuationRegistry :9](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L9)

1.

/// Explicit continuation suspension registry (`ContinuationRegistry`) preventing lost wakeups and double-resume bugs in async tests.

2.

mod al.std.testing.registry

3.
4.

/// Shared ordered continuation registry backing both `TestClock` (key = deadline)

5.

/// and `EventProbe<Event>` (key = event threshold).

6.

///

7.

/// Uses an ordered min-heap paired with an `O(1)` liveness table for lazy cancellation

8.

/// and amortized `O(1)` heap compaction once stale slots exceed live entries above the floor.

9.

pub struct ContinuationRegistry<Key, Value> {

10.

    var live_total: usize

11.

    var uncounted: usize

12.

    var stored_slots: usize

13.

    var next_id: u64

14.
15.

    /// Minimum stored slot count before lazy-deletion compaction triggers.

16.

    pub fun compaction_floor() -> usize { 32 }

17.
18.

    /// Returns the number of counted (non-harness) live parked continuations.

19.

    ///

20.

    /// Verified by FormalSAT: never underflows when `uncounted <= live_total`.

21.

    pub fun counted_live(_ live_total: usize, uncounted: usize) -> usize

22.

    spec {

23.

        requires uncounted <= live_total

24.

        ensures result == live_total - uncounted

25.

        ensures result <= live_total

26.

    } {

27.

        live_total - uncounted

28.

    }

29.
30.

    /// Returns the number of stale (lazily cancelled) slots currently occupying the heap.

31.

    pub fun stale_slots(_ stored_slots: usize, live_total: usize) -> usize

32.

    spec {

33.

        requires live_total <= stored_slots

34.

        ensures result == stored_slots - live_total

35.

    } {

36.

        stored_slots - live_total

37.

    }

38.
39.

    /// Decides whether to compact the heap: triggers only when `stored_slots >= 32`

40.

    /// and stale slots strictly outnumber live entries (`stale > live`), ensuring amortized `O(1)`.

41.

    pub fun should_compact(_ stored_slots: usize, live_total: usize) -> bool

42.

    spec {

43.

        requires live_total <= stored_slots

44.

        requires stored_slots <= 0x3FFFFFFF

45.

        ensures result == (stored_slots >= 32 && (stored_slots - live_total) > live_total)

46.

    } {

47.

        stored_slots >= 32 && (stored_slots - live_total) > live_total

48.

    }

49.
50.

    /// Advances the monotonic waiter ID sequence with wrapping `u64` semantics.

51.

    pub fun next_waiter_id(_ current: u64) -> u64 {

52.

        current +% 1

53.

    }

54.

}

55.
56.

suite "ContinuationRegistry" {

57.

    test "counted_live excludes untracked harness timers" for u in [0, 1, 3] {

58.

        ContinuationRegistry<u64, u32>.counted_live(5, uncounted: u as usize) == 5 - (u as usize)

59.

    }

60.
61.

    test "compaction waits for floor=32 and stale > live" {

62.

        !ContinuationRegistry<u64, u32>.should_compact(20, live_total: 2)

63.

            && !ContinuationRegistry<u64, u32>.should_compact(32, live_total: 16)

64.

            && ContinuationRegistry<u64, u32>.should_compact(33, live_total: 16)

65.

            && ContinuationRegistry<u64, u32>.stale_slots(40, live_total: 12) == 28

66.

    }

67.

}

68.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
