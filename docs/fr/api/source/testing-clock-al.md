# testing/clock.al · Source · al

> Syntax-highlighted source code for al.std.testing.clock (testing/clock.al) with line anchors.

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
3. testing/clock.al

SOURCE · al.std.testing.clock

## testing/clock.al

[← Back to al.std.testing.clock API](https://g-cqd.github.io/al/fr/api/al-std-testing-clock) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/clock.al)

| [1](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L1) |

mod al.std.testing.clock

 |
| [2](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L3) |

use al.std.concurrency.atomic

 |
| [4](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L4) |

use al.std.concurrency.sync

 |
| [5](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L5) | |
| [6](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L6) |

/// Protocol describing a monotonic instant unit for `Clock<T: Instant>`.

 |
| [7](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L7) |

/// Its `spec` behavioral law (`ensures result == 0`) is enforced by `FormalSAT` on every conforming type!

 |
| [8](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L8) |

pub protocol Instant {

 |
| [9](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L9) |

    fun zero() -> u64

 |
| [10](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L10) |

    spec {

 |
| [11](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L11) |

        ensures result == 0

 |
| [12](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L12) |

    }

 |
| [13](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L13) |

}

 |
| [14](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L14) | |
| [15](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L15) |

/// Protocol seam separating real wall-clock time (`SystemClock`) from deterministic virtual time (`TestClock`).

 |
| [16](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L16) |

pub protocol ClockSource {

 |
| [17](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L17) |

    fun is_deterministic() -> bool

 |
| [18](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L18) |

}

 |
| [19](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L19) | |
| [20](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L20) |

/// Inherited protocol for controllable test clocks (`TestClock: ControllableClock`).

 |
| [21](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L21) |

pub protocol ControllableClock: ClockSource {

 |
| [22](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L22) |

    fun sleeper_count(_ live_total: usize, untracked: usize) -> usize

 |
| [23](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L23) |

}

 |
| [24](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L24) | |
| [25](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L25) |

/// Monotonic nanosecond instant unit conforming to `Instant`.

 |
| [26](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L26) |

pub struct Nanoseconds: Instant {

 |
| [27](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L27) |

    let raw_ns: u64

 |
| [28](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L28) | |
| [29](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L29) |

    pub fun zero() -> u64 { 0 }

 |
| [30](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L30) |

}

 |
| [31](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L31) | |
| [32](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L32) |

/// Extension adding millisecond conversion onto `Nanoseconds` — verified by FormalSAT.

 |
| [33](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L33) |

extend Nanoseconds {

 |
| [34](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L34) |

    pub fun from_ms(_ ms: u64) -> u64

 |
| [35](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L35) |

    spec {

 |
| [36](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L36) |

        requires ms <= 1_000_000_000

 |
| [37](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L37) |

        ensures result == ms * 1_000_000

 |
| [38](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L38) |

    } {

 |
| [39](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L39) |

        ms * 1_000_000

 |
| [40](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L40) |

    }

 |
| [41](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L41) |

}

 |
| [42](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L42) | |
| [43](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L43) |

/// Live monotonic OS clock seam (`SystemClock: ClockSource`).

 |
| [44](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L44) |

pub struct SystemClock: ClockSource {

 |
| [45](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L45) |

    pub fun is_deterministic() -> bool { false }

 |
| [46](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L46) |

}

 |
| [47](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L47) | |
| [48](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L48) |

/// Generic clock operations parameterized by an `Instant` unit (`Clock<Nanoseconds>`).

 |
| [49](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L49) |

pub struct Clock<T: Instant> {

 |
| [50](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L50) |

    var now_ns: u64

 |
| [51](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L51) | |
| [52](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L52) |

    /// Advances a monotonic timestamp by `delta_ns` with saturating overflow protection.

 |
| [53](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L53) |

    pub fun advance(_ now_ns: u64, by delta_ns: u64) -> u64

 |
| [54](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L54) |

    spec {

 |
| [55](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L55) |

        ensures result >= now_ns

 |
| [56](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L56) |

    } {

 |
| [57](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L57) |

        now_ns +| delta_ns

 |
| [58](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L58) |

    }

 |
| [59](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L59) | |
| [60](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L60) |

    /// Advances to `target_ns` if `target_ns > now_ns`; never rewinds time.

 |
| [61](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L61) |

    pub fun advance_to(_ now_ns: u64, target target_ns: u64) -> u64

 |
| [62](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L62) |

    spec {

 |
| [63](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L63) |

        ensures result >= now_ns

 |
| [64](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L64) |

        ensures result >= target_ns

 |
| [65](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L65) |

    } {

 |
| [66](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L66) |

        target_ns > now_ns ? target_ns : now_ns

 |
| [67](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L67) |

    }

 |
| [68](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L68) | |
| [69](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L69) |

    /// Returns `true` when `now_ns` has reached or passed `deadline_ns`.

 |
| [70](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L70) |

    pub fun deadline_reached(_ now_ns: u64, deadline deadline_ns: u64) -> bool

 |
| [71](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L71) |

    spec {

 |
| [72](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L72) |

        ensures result == (now_ns >= deadline_ns)

 |
| [73](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L73) |

    } {

 |
| [74](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L74) |

        now_ns >= deadline_ns

 |
| [75](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L75) |

    }

 |
| [76](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L76) | |
| [77](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L77) |

    /// Returns remaining nanoseconds until `deadline_ns` (`0` if already expired).

 |
| [78](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L78) |

    pub fun remaining(_ now_ns: u64, until deadline_ns: u64) -> u64

 |
| [79](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L79) |

    spec {

 |
| [80](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L80) |

        ensures (now_ns >= deadline_ns) ==> (result == 0)

 |
| [81](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L81) |

        ensures (now_ns < deadline_ns) ==> (result == deadline_ns - now_ns)

 |
| [82](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L82) |

    } {

 |
| [83](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L83) |

        now_ns >= deadline_ns ? 0 : (deadline_ns - now_ns)

 |
| [84](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L84) |

    }

 |
| [85](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L85) |

}

 |
| [86](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L86) | |
| [87](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L87) |

/// Deterministic `TestClock: ControllableClock` with sleeper rendezvous, monotonic registration marks,

 |
| [88](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L88) |

/// untracked harness timers, and `run_to_last_sleeper`.

 |
| [89](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L89) |

pub struct TestClock: ControllableClock {

 |
| [90](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L90) |

    var now_ns: u64

 |
| [91](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L91) |

    var registrations: u64

 |
| [92](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L92) |

    var live_sleepers: usize

 |
| [93](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L93) |

    var untracked_sleepers: usize

 |
| [94](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L94) | |
| [95](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L95) |

    pub fun is_deterministic() -> bool { true }

 |
| [96](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L96) | |
| [97](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L97) |

    /// Records a sleeper registration; untracked harness timeouts do not increment `registrations`.

 |
| [98](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L98) |

    pub fun note_registration(_ registrations: u64, counted: bool) -> u64

 |
| [99](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L99) |

    spec {

 |
| [100](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L100) |

        ensures result >= registrations

 |
| [101](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L101) |

    } {

 |
| [102](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L102) |

        counted ? (registrations +| 1) : registrations

 |
| [103](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L103) |

    }

 |
| [104](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L104) | |
| [105](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L105) |

    /// Returns counted sleepers currently parked (excluding untracked harness timers).

 |
| [106](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L106) |

    pub fun sleeper_count(_ live_total: usize, untracked: usize) -> usize

 |
| [107](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L107) |

    spec {

 |
| [108](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L108) |

        requires untracked <= live_total

 |
| [109](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L109) |

        ensures result == live_total - untracked

 |
| [110](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L110) |

    } {

 |
| [111](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L111) |

        live_total - untracked

 |
| [112](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L112) |

    }

 |
| [113](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L113) | |
| [114](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L114) |

    /// Checks whether a live sleeper rendezvous (`wait_for_sleepers(at_least:)`) is satisfied.

 |
| [115](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L115) |

    pub fun rendezvous_met(_ live_sleepers: usize, at_least target: usize) -> bool

 |
| [116](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L116) |

    spec {

 |
| [117](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L117) |

        ensures result == (live_sleepers >= target)

 |
| [118](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L118) |

    } {

 |
| [119](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L119) |

        live_sleepers >= target

 |
| [120](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L120) |

    }

 |
| [121](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L121) | |
| [122](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L122) |

    /// Checks whether `count` new sleepers have registered since `mark`.

 |
| [123](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L123) |

    pub fun registrations_met(_ current: u64, after mark: u64, count: u64) -> bool

 |
| [124](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L124) |

    spec {

 |
| [125](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L125) |

        requires mark <= current

 |
| [126](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L126) |

        ensures result == ((current - mark) >= count)

 |
| [127](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L127) |

    } {

 |
| [128](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L128) |

        (current - mark) >= count

 |
| [129](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L129) |

    }

 |
| [130](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L130) | |
| [131](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L131) |

    /// Advances `now_ns` to `max_deadline_ns` for `run_to_last_sleeper()`, never rewinding.

 |
| [132](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L132) |

    pub fun run_to_last_sleeper(_ now_ns: u64, furthest_deadline_ns: u64) -> u64

 |
| [133](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L133) |

    spec {

 |
| [134](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L134) |

        ensures result >= now_ns

 |
| [135](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L135) |

        ensures result >= furthest_deadline_ns

 |
| [136](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L136) |

    } {

 |
| [137](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L137) |

        Clock<Nanoseconds>.advance_to(now_ns, target: furthest_deadline_ns)

 |
| [138](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L138) |

    }

 |
| [139](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L139) | |
| [140](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L140) |

    /// Constructs a fresh `TestClock` starting at `initial_ns`.

 |
| [141](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L141) |

    pub fun create(now_ns initial_ns: u64) -> TestClock {

 |
| [142](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L142) |

        TestClock(now_ns: initial_ns, registrations: 0, live_sleepers: 0, untracked_sleepers: 0)

 |
| [143](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L143) |

    }

 |
| [144](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L144) | |
| [145](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L145) |

    /// Instance method: returns the current virtual timestamp (`self.now_ns`).

 |
| [146](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L146) |

    pub fun now(self) -> u64 { self.now_ns }

 |
| [147](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L147) | |
| [148](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L148) |

    /// Instance method: advances this clock in place by `delta_ns`.

 |
| [149](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L149) |

    pub fun advance_by(mut self, _ delta_ns: u64) -> u64 {

 |
| [150](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L150) |

        self.now_ns = Clock<Nanoseconds>.advance(self.now_ns, by: delta_ns)

 |
| [151](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L151) |

        self.now_ns

 |
| [152](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L152) |

    }

 |
| [153](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L153) | |
| [154](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L154) |

    /// Instance method: records a sleeper parking on this clock (`counted: false` for harness timers).

 |
| [155](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L155) |

    pub fun park_sleeper(mut self, counted: bool) -> u64 {

 |
| [156](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L156) |

        self.live_sleepers += 1

 |
| [157](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L157) |

        if !counted {

 |
| [158](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L158) |

            self.untracked_sleepers += 1

 |
| [159](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L159) |

        }

 |
| [160](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L160) |

        self.registrations = TestClock.note_registration(self.registrations, counted: counted)

 |
| [161](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L161) |

        self.registrations

 |
| [162](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L162) |

    }

 |
| [163](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L163) | |
| [164](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L164) |

    /// Instance method: returns the number of counted sleepers currently parked.

 |
| [165](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L165) |

    pub fun active_sleepers(self) -> usize {

 |
| [166](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L166) |

        TestClock.sleeper_count(self.live_sleepers, untracked: self.untracked_sleepers)

 |
| [167](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L167) |

    }

 |
| [168](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L168) |

}

 |
| [169](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L169) | |
| [170](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L170) |

suite "ClockSource, ControllableClock & TestClock" {

 |
| [171](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L171) |

    test "SystemClock and TestClock satisfy ClockSource / ControllableClock protocols" {

 |
| [172](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L172) |

        !SystemClock.is_deterministic() && TestClock.is_deterministic()

 |
| [173](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L173) |

    }

 |
| [174](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L174) | |
| [175](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L175) |

    test "Clock advances monotonically across arbitrary deltas" for delta in [0, 1, 500_000, 1_000_000] {

 |
| [176](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L176) |

        let t1: u64 = Clock<Nanoseconds>.advance(1_000_000, by: delta as u64)

 |
| [177](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L177) |

        let t2: u64 = Clock<Nanoseconds>.advance_to(t1, target: 1_200_000)

 |
| [178](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L178) |

        t1 >= 1_000_000 && t2 >= t1 && t2 >= 1_200_000

 |
| [179](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L179) |

    }

 |
| [180](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L180) | |
| [181](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L181) |

    test "Stateful TestClock instance advances time and tracks counted vs untracked sleepers" {

 |
| [182](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L182) |

        var clk: TestClock = TestClock.create(now_ns: 1_000_000)

 |
| [183](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L183) |

        let t1: u64 = clk.advance_by(500_000)

 |
| [184](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L184) |

        let r1: u64 = clk.park_sleeper(counted: true)

 |
| [185](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L185) |

        let r2: u64 = clk.park_sleeper(counted: false)

 |
| [186](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L186) |

        let two_ms: u64 = Nanoseconds.from_ms(2)

 |
| [187](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L187) |

        Nanoseconds.zero() == 0

 |
| [188](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L188) |

            && t1 == 1_500_000

 |
| [189](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L189) |

            && clk.now() == 1_500_000

 |
| [190](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L190) |

            && r1 == 1

 |
| [191](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L191) |

            && r2 == 1

 |
| [192](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L192) |

            && clk.active_sleepers() == 1

 |
| [193](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L193) |

            && TestClock.run_to_last_sleeper(clk.now(), furthest_deadline_ns: two_ms) == two_ms

 |
| [194](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L194) |

    }

 |
| [195](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L195) | |
| [196](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L196) |

    async test "Live virtual TestClock sleeper rendezvous across concurrent async let pthread (zero wall sleep)" {

 |
| [197](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L197) |

        var virtual_now: Atomic<u64> = Atomic<u64>.create(1_000_000)

 |
| [198](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L198) |

        var parked_sem: Semaphore = Semaphore.create(0)

 |
| [199](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L199) |

        var wake_sem: Semaphore = Semaphore.create(0)

 |
| [200](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L200) |

        async let woke_at: u64 = {

 |
| [201](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L201) |

            parked_sem.signal()

 |
| [202](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L202) |

            wake_sem.wait()

 |
| [203](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L203) |

            virtual_now.load()

 |
| [204](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L204) |

        }

 |
| [205](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L205) |

        parked_sem.wait()

 |
| [206](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L206) |

        let prev: u64 = virtual_now.fetch_add(Nanoseconds.from_ms(5))

 |
| [207](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L207) |

        wake_sem.signal()

 |
| [208](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L208) |

        let observed_ns: u64 = await woke_at

 |
| [209](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L209) |

        parked_sem.destroy()

 |
| [210](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L210) |

        wake_sem.destroy()

 |
| [211](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L211) |

        prev == 1_000_000 && observed_ns == 6_000_000

 |
| [212](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L212) |

    }

 |
| [213](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L213) |

}

 |
| [214](https://g-cqd.github.io/al/fr/api/source/testing-clock-al#L214) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
