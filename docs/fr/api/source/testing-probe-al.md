# testing/probe.al · Source · al

> Syntax-highlighted source code for al.std.testing.probe (testing/probe.al) with line anchors.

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

[← Back to al.std.testing.probe API](https://g-cqd.github.io/al/fr/api/al-std-testing-probe) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/probe.al)

| [1](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L1) |

mod al.std.testing.probe

 |
| [2](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L3) |

use al.std.concurrency.atomic

 |
| [4](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L4) |

use al.std.concurrency.sync

 |
| [5](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L5) | |
| [6](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L6) |

/// Suspend-until-count / suspend-until-predicate event probe (`EventProbe<Event>`).

 |
| [7](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L7) |

///

 |
| [8](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L8) |

/// Supports arbitrary payload events (`EventProbe<MyEvent>`) and count-only probes (`EventProbe<Never>`),

 |
| [9](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L9) |

/// fast-path return when already satisfied (zero timer/TaskGroup overhead), exact prefix snapshots,

 |
| [10](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L10) |

/// and bounded diagnostic windows for timeout messages (listing at most 10 recent events).

 |
| [11](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L11) |

pub struct EventProbe<Event> {

 |
| [12](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L12) |

    var recorded: usize

 |
| [13](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L13) |

    var waiters: usize

 |
| [14](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L14) | |
| [15](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L15) |

    /// Maximum number of recent recorded events included in a timeout diagnostic message.

 |
| [16](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L16) |

    pub fun max_listed_events() -> usize { 10 }

 |
| [17](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L17) | |
| [18](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L18) |

    /// Fast-path boundary check: `true` when `recorded >= requested` (skip TaskGroup & timer!).

 |
| [19](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L19) |

    pub fun threshold_met(_ recorded: usize, at_least requested: usize) -> bool

 |
| [20](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L20) |

    spec {

 |
| [21](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L21) |

        ensures result == (recorded >= requested)

 |
| [22](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L22) |

    } {

 |
| [23](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L23) |

        recorded >= requested

 |
| [24](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L24) |

    }

 |
| [25](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L25) | |
| [26](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L26) |

    /// Computes exact snapshot slice length at wake time: never exceeds `recorded`.

 |
| [27](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L27) |

    ///

 |
| [28](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L28) |

    /// When `exact_prefix` is `true`, returns `min(requested, recorded)` so predicate waits

 |
| [29](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L29) |

    /// observe every prefix deterministically regardless of producer/waiter interleaving.

 |
| [30](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L30) |

    pub fun prefix_len(_ recorded: usize, requested: usize, exact_prefix: bool) -> usize

 |
| [31](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L31) |

    spec {

 |
| [32](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L32) |

        ensures result <= recorded

 |
| [33](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L33) |

        ensures (exact_prefix && requested <= recorded) ==> (result == requested)

 |
| [34](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L34) |

    } {

 |
| [35](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L35) |

        (exact_prefix && requested < recorded) ? requested : recorded

 |
| [36](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L36) |

    }

 |
| [37](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L37) | |
| [38](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L38) |

    /// Computes the starting index of the bounded recent-events diagnostic tail.

 |
| [39](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L39) |

    pub fun recent_window_start(_ recorded: usize, max_listed: usize) -> usize

 |
| [40](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L40) |

    spec {

 |
| [41](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L41) |

        ensures result <= recorded

 |
| [42](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L42) |

        ensures (recorded <= max_listed) ==> (result == 0)

 |
| [43](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L43) |

        ensures (recorded > max_listed) ==> (result == recorded - max_listed)

 |
| [44](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L44) |

    } {

 |
| [45](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L45) |

        recorded > max_listed ? (recorded - max_listed) : 0

 |
| [46](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L46) |

    }

 |
| [47](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L47) | |
| [48](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L48) |

    /// Computes how many earlier events were omitted from a bounded timeout message.

 |
| [49](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L49) |

    pub fun omitted_events(_ recorded: usize, listed: usize) -> usize

 |
| [50](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L50) |

    spec {

 |
| [51](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L51) |

        requires listed <= recorded

 |
| [52](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L52) |

        ensures result == recorded - listed

 |
| [53](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L53) |

    } {

 |
| [54](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L54) |

        recorded - listed

 |
| [55](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L55) |

    }

 |
| [56](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L56) |

}

 |
| [57](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L57) | |
| [58](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L58) |

/// One-shot async gate (`AsyncGate`): starts closed (`0`), opens permanently (`1`), waking all waiters.

 |
| [59](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L59) |

pub struct AsyncGate {

 |
| [60](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L60) |

    var is_open: bool

 |
| [61](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L61) | |
| [62](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L62) |

    /// Opens the gate monotonically (`false -> true`, idempotent once open).

 |
| [63](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L63) |

    pub fun open(_ currently_open: bool) -> bool

 |
| [64](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L64) |

    spec {

 |
| [65](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L65) |

        ensures result == true

 |
| [66](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L66) |

    } {

 |
| [67](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L67) |

        currently_open || true

 |
| [68](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L68) |

    }

 |
| [69](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L69) |

}

 |
| [70](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L70) | |
| [71](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L71) |

/// Countdown synchronization latch (`AsyncLatch`): releases once `remaining` reaches `0`.

 |
| [72](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L72) |

pub struct AsyncLatch {

 |
| [73](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L73) |

    var remaining: u32

 |
| [74](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L74) | |
| [75](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L75) |

    /// Decrements remaining count without underflow.

 |
| [76](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L76) |

    pub fun count_down(_ remaining: u32) -> u32

 |
| [77](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L77) |

    spec {

 |
| [78](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L78) |

        ensures remaining == 0 ==> result == 0

 |
| [79](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L79) |

        ensures remaining > 0 ==> result == remaining - 1

 |
| [80](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L80) |

    } {

 |
| [81](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L81) |

        remaining == 0 ? 0 : (remaining - 1)

 |
| [82](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L82) |

    }

 |
| [83](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L83) | |
| [84](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L84) |

    /// Returns `true` once all expected arrivals have counted down.

 |
| [85](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L85) |

    pub fun is_released(_ remaining: u32) -> bool

 |
| [86](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L86) |

    spec {

 |
| [87](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L87) |

        ensures result == (remaining == 0)

 |
| [88](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L88) |

    } {

 |
| [89](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L89) |

        remaining == 0

 |
| [90](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L90) |

    }

 |
| [91](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L91) | |
| [92](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L92) |

    /// Constructs a stateful countdown latch with `count` initial arrivals.

 |
| [93](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L93) |

    pub fun create(_ count: u32) -> AsyncLatch {

 |
| [94](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L94) |

        AsyncLatch(remaining: count)

 |
| [95](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L95) |

    }

 |
| [96](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L96) | |
| [97](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L97) |

    /// Instance method: decrements `self.remaining` in place without underflow.

 |
| [98](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L98) |

    pub fun arrive(mut self) -> u32 {

 |
| [99](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L99) |

        self.remaining = AsyncLatch.count_down(self.remaining)

 |
| [100](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L100) |

        self.remaining

 |
| [101](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L101) |

    }

 |
| [102](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L102) | |
| [103](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L103) |

    /// Instance method: returns `true` when `self.remaining == 0`.

 |
| [104](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L104) |

    pub fun done(self) -> bool {

 |
| [105](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L105) |

        self.remaining == 0

 |
| [106](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L106) |

    }

 |
| [107](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L107) |

}

 |
| [108](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L108) | |
| [109](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L109) |

suite "EventProbe<Event>, AsyncGate & AsyncLatch" {

 |
| [110](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L110) |

    test "EventProbe threshold fast-path and exact prefix snapshot bounds" for n in [0, 3, 10, 25] {

 |
| [111](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L111) |

        let start: usize = EventProbe<u32>.recent_window_start(n as usize, max_listed: 10)

 |
| [112](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L112) |

        let listed: usize = (n as usize) - start

 |
| [113](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L113) |

        listed <= 10

 |
| [114](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L114) |

            && EventProbe<u32>.omitted_events(n as usize, listed: listed) == start

 |
| [115](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L115) |

            && EventProbe<u32>.prefix_len(n as usize, requested: 3, exact_prefix: true) <= (n as usize)

 |
| [116](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L116) |

    }

 |
| [117](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L117) | |
| [118](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L118) |

    test "Stateful AsyncLatch counts down via mut self and AsyncGate opens monotonically" {

 |
| [119](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L119) |

        var latch: AsyncLatch = AsyncLatch.create(2)

 |
| [120](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L120) |

        let r1: u32 = latch.arrive()

 |
| [121](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L121) |

        let r2: u32 = latch.arrive()

 |
| [122](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L122) |

        AsyncGate.open(false)

 |
| [123](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L123) |

            && r1 == 1

 |
| [124](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L124) |

            && r2 == 0

 |
| [125](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L125) |

            && latch.done()

 |
| [126](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L126) |

            && latch.arrive() == 0

 |
| [127](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L127) |

    }

 |
| [128](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L128) | |
| [129](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L129) |

    async test "Live EventProbe rendezvous across real concurrent async let worker returning typed u64" {

 |
| [130](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L130) |

        var count: Atomic<u64> = Atomic<u64>.create(0)

 |
| [131](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L131) |

        var wake: Semaphore = Semaphore.create(0)

 |
| [132](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L132) |

        async let producer_sum: u64 = {

 |
| [133](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L133) |

            var sum: u64 = 0

 |
| [134](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L134) |

            for i in 1..6 {

 |
| [135](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L135) |

                sum += i as u64

 |
| [136](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L136) |

                let prev: u64 = count.fetch_add(1)

 |
| [137](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L137) |

                if prev + 1 == 5 {

 |
| [138](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L138) |

                    wake.signal()

 |
| [139](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L139) |

                }

 |
| [140](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L140) |

            }

 |
| [141](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L141) |

            sum

 |
| [142](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L142) |

        }

 |
| [143](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L143) |

        wake.wait()

 |
| [144](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L144) |

        let observed: u64 = count.load()

 |
| [145](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L145) |

        let total: u64 = await producer_sum

 |
| [146](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L146) |

        wake.destroy()

 |
| [147](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L147) |

        observed == 5 && total == 15

 |
| [148](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L148) |

    }

 |
| [149](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L149) |

}

 |
| [150](https://g-cqd.github.io/al/fr/api/source/testing-probe-al#L150) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
