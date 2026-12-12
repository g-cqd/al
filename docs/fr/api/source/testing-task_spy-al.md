# testing/task_spy.al · Source · al

> Syntax-highlighted source code for al.std.testing.task_spy (testing/task_spy.al) with line anchors.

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
3. testing/task_spy.al

SOURCE · al.std.testing.task_spy

## testing/task_spy.al

[← Back to al.std.testing.task_spy API](https://g-cqd.github.io/al/fr/api/al-std-testing-task_spy) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/testing/task_spy.al)

| [1](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L1) |

mod al.std.testing.task_spy

 |
| [2](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L3) |

/// Role of a spawned task in a `TaskProvider`:

 |
| [4](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L4) |

/// - `work`: bounded application work settled transitively by `TaskSpy.wait_for_all_tasks()`

 |
| [5](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L5) |

/// - `observation`: long-lived stream / observation loop excluded from `wait_for_all_tasks()`

 |
| [6](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L6) |

/// so settling never hangs on background observers.

 |
| [7](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L7) |

pub enum TaskRole: u8 {

 |
| [8](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L8) |

    case work = 0

 |
| [9](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L9) |

    case observation = 1

 |
| [10](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L10) | |
| [11](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L11) |

    pub fun is_work(_ role: u8) -> bool

 |
| [12](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L12) |

    spec {

 |
| [13](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L13) |

        requires role <= 1

 |
| [14](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L14) |

        ensures result == (role == 0)

 |
| [15](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L15) |

    } {

 |
| [16](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L16) |

        role == 0

 |
| [17](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L17) |

    }

 |
| [18](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L18) |

}

 |
| [19](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L19) | |
| [20](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L20) |

/// Injectable task-spawning seam mirroring `Task` so library code defaults to `LiveTaskProvider`

 |
| [21](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L21) |

/// in production while tests inject `TaskSpy` to settle all spawned work deterministically.

 |
| [22](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L22) |

pub protocol TaskProvider {

 |
| [23](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L23) |

    fun tracks_handles() -> bool

 |
| [24](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L24) |

}

 |
| [25](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L25) | |
| [26](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L26) |

/// Zero-overhead production `TaskProvider` forwarding directly to `Task`.

 |
| [27](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L27) |

pub struct LiveTaskProvider: TaskProvider {

 |
| [28](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L28) |

    pub fun tracks_handles() -> bool { false }

 |
| [29](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L29) |

}

 |
| [30](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L30) | |
| [31](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L31) |

/// Deterministic test spy implementing `TaskProvider`.

 |
| [32](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L32) |

///

 |
| [33](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L33) |

/// Declared `linear` so the compiler statically enforces teardown (`cancel_all` / `finish`)

 |
| [34](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L34) |

/// on every exit path — preventing leaked background tasks across test suites!

 |
| [35](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L35) |

pub linear struct TaskSpy: TaskProvider {

 |
| [36](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L36) |

    var work_spawned: u64

 |
| [37](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L37) |

    var work_finished: u64

 |
| [38](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L38) |

    var obs_spawned: u64

 |
| [39](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L39) |

    var obs_finished: u64

 |
| [40](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L40) | |
| [41](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L41) |

    pub fun tracks_handles() -> bool { true }

 |
| [42](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L42) | |
| [43](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L43) |

    /// Counts a newly spawned task under its `TaskRole` (`.work` vs `.observation`).

 |
| [44](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L44) |

    pub fun record_spawn(_ current_count: u64) -> u64

 |
| [45](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L45) |

    spec {

 |
| [46](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L46) |

        ensures result >= current_count

 |
| [47](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L47) |

    } {

 |
| [48](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L48) |

        current_count +| 1

 |
| [49](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L49) |

    }

 |
| [50](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L50) | |
| [51](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L51) |

    /// Computes remaining in-flight `.work` tasks (never underflows).

 |
| [52](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L52) |

    pub fun pending_work(_ spawned: u64, finished: u64) -> u64

 |
| [53](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L53) |

    spec {

 |
| [54](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L54) |

        requires finished <= spawned

 |
| [55](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L55) |

        ensures result == spawned - finished

 |
| [56](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L56) |

    } {

 |
| [57](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L57) |

        spawned - finished

 |
| [58](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L58) |

    }

 |
| [59](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L59) | |
| [60](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L60) |

    /// Transitive settling predicate for `wait_for_all_tasks()`:

 |
| [61](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L61) |

    /// settled iff every spawned `.work` task has finished AND spawn count stabilized across checks.

 |
| [62](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L62) |

    /// Long-lived `.observation` tasks are intentionally excluded!

 |
| [63](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L63) |

    pub fun is_work_settled(_ spawned_before: u64, spawned_after: u64, finished: u64) -> bool

 |
| [64](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L64) |

    spec {

 |
| [65](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L65) |

        requires spawned_before <= spawned_after

 |
| [66](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L66) |

        requires finished <= spawned_after

 |
| [67](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L67) |

        ensures result == (spawned_before == spawned_after && finished == spawned_after)

 |
| [68](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L68) |

    } {

 |
| [69](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L69) |

        spawned_before == spawned_after && finished == spawned_after

 |
| [70](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L70) |

    }

 |
| [71](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L71) | |
| [72](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L72) |

    /// Computes remaining live `.observation` tasks awaiting `cancel_observations()`.

 |
| [73](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L73) |

    pub fun active_observations(_ spawned: u64, finished: u64) -> u64

 |
| [74](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L74) |

    spec {

 |
| [75](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L75) |

        requires finished <= spawned

 |
| [76](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L76) |

        ensures result == spawned - finished

 |
| [77](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L77) |

    } {

 |
| [78](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L78) |

        spawned - finished

 |
| [79](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L79) |

    }

 |
| [80](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L80) |

}

 |
| [81](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L81) | |
| [82](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L82) |

suite "TaskRole, TaskProvider & linear TaskSpy" {

 |
| [83](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L83) |

    test "LiveTaskProvider is transparent and TaskSpy tracks work vs observation roles" {

 |
| [84](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L84) |

        !LiveTaskProvider.tracks_handles()

 |
| [85](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L85) |

            && TaskSpy.tracks_handles()

 |
| [86](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L86) |

            && TaskRole.is_work(0)

 |
| [87](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L87) |

            && !TaskRole.is_work(1)

 |
| [88](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L88) |

    }

 |
| [89](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L89) | |
| [90](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L90) |

    test "TaskSpy transitive settling rejects unstable spawn counts" for extra in [0, 1, 3] {

 |
| [91](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L91) |

        let settled: bool = TaskSpy.is_work_settled(4, spawned_after: 4 + (extra as u64), finished: 4)

 |
| [92](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L92) |

        let expected: bool = extra == 0

 |
| [93](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L93) |

        settled == expected

 |
| [94](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L94) |

            && TaskSpy.pending_work(4 + (extra as u64), finished: 4) == (extra as u64)

 |
| [95](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L95) |

            && TaskSpy.active_observations(2, finished: 1) == 1

 |
| [96](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L96) |

    }

 |
| [97](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L97) |

}

 |
| [98](https://g-cqd.github.io/al/fr/api/source/testing-task_spy-al#L98) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
