# concurrency/task.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.task (concurrency/task.al) with line anchors.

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
3. concurrency/task.al

SOURCE · al.std.concurrency.task

## concurrency/task.al

[← Back to al.std.concurrency.task API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-task) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/task.al)

| [1](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L1) |

mod al.std.concurrency.task

 |
| [2](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L3) |

use al.std.concurrency.atomic

 |
| [4](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L4) |

use al.std.concurrency.sync

 |
| [5](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L5) | |
| [6](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L6) |

/// Global actor serializing main-thread / UI state mutations (`isolated(main)`).

 |
| [7](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L7) |

/// Every method inside `MainActor` is isolated to `MainActor` by default;

 |
| [8](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L8) |

/// use `nonisolated` or `concurrent` to opt individual methods out.

 |
| [9](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L9) |

pub global actor MainActor {

 |
| [10](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L10) |

    let executor_id: u32

 |
| [11](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L11) | |
| [12](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L12) |

    /// Isolated to `MainActor` by default (zero boilerplate!).

 |
| [13](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L13) |

    pub async fun tick(_ frame: u32) -> u32

 |
| [14](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L14) |

    spec {

 |
| [15](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L15) |

        requires frame < 0xFFFFFFFF

 |
| [16](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L16) |

        ensures result == frame + 1

 |
| [17](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L17) |

    } {

 |
| [18](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L18) |

        frame + 1

 |
| [19](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L19) |

    }

 |
| [20](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L20) | |
| [21](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L21) |

    /// Opts a pure helper out of `MainActor` isolation via `nonisolated`.

 |
| [22](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L22) |

    nonisolated

 |
| [23](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L23) |

    pub fun executor_tag() -> u32 { 1 }

 |
| [24](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L24) |

}

 |
| [25](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L25) | |
| [26](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L26) |

/// Structured task lifecycle states (0=pending, 1=running, 2=completed, 3=cancelled).

 |
| [27](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L27) |

pub enum TaskState: u8 {

 |
| [28](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L28) |

    case pending = 0

 |
| [29](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L29) |

    case running = 1

 |
| [30](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L30) |

    case completed = 2

 |
| [31](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L31) |

    case cancelled = 3

 |
| [32](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L32) |

}

 |
| [33](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L33) | |
| [34](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L34) |

/// Structured asynchronous task (`Task<T>`) with FormalSAT-proven lifecycle & cancellation.

 |
| [35](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L35) |

pub struct Task<T> {

 |
| [36](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L36) |

    var state: u8

 |
| [37](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L37) | |
| [38](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L38) |

    /// Transitions a task from `pending (0)` to `running (1)`; terminal states never restart.

 |
| [39](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L39) |

    pub fun start(_ state: u8) -> u8

 |
| [40](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L40) |

    spec {

 |
| [41](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L41) |

        requires state <= 3

 |
| [42](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L42) |

        ensures result <= 3

 |
| [43](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L43) |

        ensures state == 0 ==> result == 1

 |
| [44](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L44) |

        ensures state >= 2 ==> result == state

 |
| [45](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L45) |

    } {

 |
| [46](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L46) |

        state == 0 ? 1 : state

 |
| [47](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L47) |

    }

 |
| [48](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L48) | |
| [49](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L49) |

    /// Cooperatively cancels a `pending` or `running` task (`-> 3`); `completed` stays `2`.

 |
| [50](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L50) |

    pub fun cancel(_ state: u8) -> u8

 |
| [51](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L51) |

    spec {

 |
| [52](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L52) |

        requires state <= 3

 |
| [53](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L53) |

        ensures result <= 3

 |
| [54](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L54) |

        ensures state == 2 ==> result == 2

 |
| [55](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L55) |

        ensures (state == 0 || state == 1) ==> result == 3

 |
| [56](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L56) |

    } {

 |
| [57](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L57) |

        state == 2 ? 2 : 3

 |
| [58](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L58) |

    }

 |
| [59](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L59) | |
| [60](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L60) |

    /// Runs background work on the global cooperative pool and commits on `isolated(main)`.

 |
| [61](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L61) |

    concurrent

 |
| [62](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L62) |

    pub async fun compute_and_commit(_ frame: u32) -> u32

 |
| [63](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L63) |

    spec {

 |
| [64](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L64) |

        requires frame < 0xFFFFFFFE

 |
| [65](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L65) |

        ensures result == frame + 1

 |
| [66](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L66) |

    } {

 |
| [67](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L67) |

        async let next_frame: u32 = MainActor.tick(frame)

 |
| [68](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L68) |

        await next_frame

 |
| [69](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L69) |

    }

 |
| [70](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L70) |

}

 |
| [71](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L71) | |
| [72](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L72) |

/// Structured `TaskGroup<T>` bounding child task lifetimes & in-flight accounting.

 |
| [73](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L73) |

pub struct TaskGroup<T> {

 |
| [74](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L74) |

    var in_flight: u32

 |
| [75](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L75) |

    let max_children: u32

 |
| [76](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L76) | |
| [77](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L77) |

    /// Accounts for spawning one child task up to `max_children`.

 |
| [78](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L78) |

    pub fun spawn(_ in_flight: u32, max_children: u32) -> u32

 |
| [79](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L79) |

    spec {

 |
| [80](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L80) |

        requires in_flight < max_children

 |
| [81](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L81) |

        ensures result == in_flight + 1

 |
| [82](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L82) |

        ensures result <= max_children

 |
| [83](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L83) |

    } {

 |
| [84](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L84) |

        in_flight + 1

 |
| [85](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L85) |

    }

 |
| [86](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L86) | |
| [87](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L87) |

    /// Accounts for joining one completed child task; never underflows `0`.

 |
| [88](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L88) |

    pub fun join(_ in_flight: u32) -> u32

 |
| [89](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L89) |

    spec {

 |
| [90](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L90) |

        ensures in_flight == 0 ==> result == 0

 |
| [91](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L91) |

        ensures in_flight > 0 ==> result == in_flight - 1

 |
| [92](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L92) |

    } {

 |
| [93](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L93) |

        in_flight == 0 ? 0 : (in_flight - 1)

 |
| [94](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L94) |

    }

 |
| [95](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L95) |

}

 |
| [96](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L96) | |
| [97](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L97) |

suite "Task<T> & TaskGroup<T>" {

 |
| [98](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L98) |

    test "Task lifecycle and cooperative cancellation preserve terminal states" {

 |
| [99](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L99) |

        let s1: u8 = Task<u32>.start(0)

 |
| [100](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L100) |

        s1 == 1 && Task<u32>.cancel(s1) == 3 && Task<u32>.cancel(2) == 2

 |
| [101](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L101) |

    }

 |
| [102](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L102) | |
| [103](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L103) |

    test "TaskGroup spawn and join accounting" for count in [0, 1, 4, 7] {

 |
| [104](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L104) |

        TaskGroup<u32>.spawn(count as u32, max_children: 8) == (count as u32) + 1

 |
| [105](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L105) |

            && TaskGroup<u32>.join((count as u32) + 1) == (count as u32)

 |
| [106](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L106) |

    }

 |
| [107](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L107) | |
| [108](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L108) |

    test "Pure-al TaskGroup.run spawns 8 real POSIX threads updating Atomic<u64> and Mutex<u64> with zero C harness" {

 |
| [109](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L109) |

        var hits: Atomic<u64> = Atomic<u64>.create(0)

 |
| [110](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L110) |

        var wid_sum: Mutex<u64> = Mutex<u64>.create(0)

 |
| [111](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L111) |

        TaskGroup<u64>.run(workers: 8) { wid in

 |
| [112](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L112) |

            for _ in 0..5000 {

 |
| [113](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L113) |

                let _ = hits.fetch_add(1)

 |
| [114](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L114) |

            }

 |
| [115](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L115) |

            let _ = wid_sum.with_lock { acc in

 |
| [116](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L116) |

                acc += (wid as u64) + 1

 |
| [117](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L117) |

                acc

 |
| [118](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L118) |

            }

 |
| [119](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L119) |

        }

 |
| [120](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L120) |

        let final_hits: u64 = hits.load()

 |
| [121](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L121) |

        let final_sum: u64 = wid_sum.with_lock { acc in acc }

 |
| [122](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L122) |

        final_hits == 40000 && final_sum == 36

 |
| [123](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L123) |

    }

 |
| [124](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L124) |

}

 |
| [125](https://g-cqd.github.io/al/fr/api/source/concurrency-task-al#L125) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
