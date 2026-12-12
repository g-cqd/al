# testing/registry.al · Source · al

> Syntax-highlighted source code for al.std.testing.registry (testing/registry.al) with line anchors.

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

[← Back to al.std.testing.registry API](https://g-cqd.github.io/al/fr/api/al-std-testing-registry) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/registry.al)

| [1](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L1) |

mod al.std.testing.registry

 |
| [2](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L3) |

/// Shared ordered continuation registry backing both `TestClock` (key = deadline)

 |
| [4](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L4) |

/// and `EventProbe<Event>` (key = event threshold).

 |
| [5](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L5) |

///

 |
| [6](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L6) |

/// Uses an ordered min-heap paired with an `O(1)` liveness table for lazy cancellation

 |
| [7](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L7) |

/// and amortized `O(1)` heap compaction once stale slots exceed live entries above the floor.

 |
| [8](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L8) |

pub struct ContinuationRegistry<Key, Value> {

 |
| [9](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L9) |

    var live_total: usize

 |
| [10](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L10) |

    var uncounted: usize

 |
| [11](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L11) |

    var stored_slots: usize

 |
| [12](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L12) |

    var next_id: u64

 |
| [13](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L13) | |
| [14](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L14) |

    /// Minimum stored slot count before lazy-deletion compaction triggers.

 |
| [15](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L15) |

    pub fun compaction_floor() -> usize { 32 }

 |
| [16](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L16) | |
| [17](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L17) |

    /// Returns the number of counted (non-harness) live parked continuations.

 |
| [18](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L18) |

    ///

 |
| [19](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L19) |

    /// Verified by FormalSAT: never underflows when `uncounted <= live_total`.

 |
| [20](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L20) |

    pub fun counted_live(_ live_total: usize, uncounted: usize) -> usize

 |
| [21](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L21) |

    spec {

 |
| [22](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L22) |

        requires uncounted <= live_total

 |
| [23](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L23) |

        ensures result == live_total - uncounted

 |
| [24](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L24) |

        ensures result <= live_total

 |
| [25](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L25) |

    } {

 |
| [26](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L26) |

        live_total - uncounted

 |
| [27](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L27) |

    }

 |
| [28](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L28) | |
| [29](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L29) |

    /// Returns the number of stale (lazily cancelled) slots currently occupying the heap.

 |
| [30](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L30) |

    pub fun stale_slots(_ stored_slots: usize, live_total: usize) -> usize

 |
| [31](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L31) |

    spec {

 |
| [32](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L32) |

        requires live_total <= stored_slots

 |
| [33](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L33) |

        ensures result == stored_slots - live_total

 |
| [34](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L34) |

    } {

 |
| [35](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L35) |

        stored_slots - live_total

 |
| [36](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L36) |

    }

 |
| [37](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L37) | |
| [38](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L38) |

    /// Decides whether to compact the heap: triggers only when `stored_slots >= 32`

 |
| [39](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L39) |

    /// and stale slots strictly outnumber live entries (`stale > live`), ensuring amortized `O(1)`.

 |
| [40](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L40) |

    pub fun should_compact(_ stored_slots: usize, live_total: usize) -> bool

 |
| [41](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L41) |

    spec {

 |
| [42](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L42) |

        requires live_total <= stored_slots

 |
| [43](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L43) |

        requires stored_slots <= 0x3FFFFFFF

 |
| [44](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L44) |

        ensures result == (stored_slots >= 32 && (stored_slots - live_total) > live_total)

 |
| [45](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L45) |

    } {

 |
| [46](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L46) |

        stored_slots >= 32 && (stored_slots - live_total) > live_total

 |
| [47](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L47) |

    }

 |
| [48](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L48) | |
| [49](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L49) |

    /// Advances the monotonic waiter ID sequence with wrapping `u64` semantics.

 |
| [50](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L50) |

    pub fun next_waiter_id(_ current: u64) -> u64 {

 |
| [51](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L51) |

        current +% 1

 |
| [52](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L52) |

    }

 |
| [53](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L53) |

}

 |
| [54](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L54) | |
| [55](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L55) |

suite "ContinuationRegistry" {

 |
| [56](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L56) |

    test "counted_live excludes untracked harness timers" for u in [0, 1, 3] {

 |
| [57](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L57) |

        ContinuationRegistry<u64, u32>.counted_live(5, uncounted: u as usize) == 5 - (u as usize)

 |
| [58](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L58) |

    }

 |
| [59](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L59) | |
| [60](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L60) |

    test "compaction waits for floor=32 and stale > live" {

 |
| [61](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L61) |

        !ContinuationRegistry<u64, u32>.should_compact(20, live_total: 2)

 |
| [62](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L62) |

            && !ContinuationRegistry<u64, u32>.should_compact(32, live_total: 16)

 |
| [63](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L63) |

            && ContinuationRegistry<u64, u32>.should_compact(33, live_total: 16)

 |
| [64](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L64) |

            && ContinuationRegistry<u64, u32>.stale_slots(40, live_total: 12) == 28

 |
| [65](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L65) |

    }

 |
| [66](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L66) |

}

 |
| [67](https://g-cqd.github.io/al/fr/api/source/testing-registry-al#L67) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
