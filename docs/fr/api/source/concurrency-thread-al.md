# concurrency/thread.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.thread (concurrency/thread.al) with line anchors.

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
3. concurrency/thread.al

SOURCE · al.std.concurrency.thread

## concurrency/thread.al

[← Back to al.std.concurrency.thread API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-thread) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/thread.al)

| [1](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L1) |

mod al.std.concurrency.thread

 |
| [2](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L3) |

/// POSIX `sysconf(3)` (`_SC_NPROCESSORS_ONLN = 58` on macOS / Apple Silicon).

 |
| [4](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L4) |

native fun sysconf(_ name: i32) -> i64

 |
| [5](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L5) | |
| [6](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L6) |

/// OS hardware thread topology helpers written directly in `al` via `native` syscalls.

 |
| [7](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L7) |

pub struct Thread {

 |
| [8](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L8) |

    pub fun sc_nprocessors_onln() -> i32 { 58 }

 |
| [9](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L9) | |
| [10](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L10) |

    /// Queries the live online CPU core count directly from the macOS kernel via `sysconf(3)`.

 |
| [11](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L11) |

    pub fun online_cpus() -> usize {

 |
| [12](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L12) |

        let raw: i64 = sysconf(Thread.sc_nprocessors_onln())

 |
| [13](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L13) |

        raw > 0 ? (raw as usize) : 1

 |
| [14](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L14) |

    }

 |
| [15](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L15) |

}

 |
| [16](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L16) | |
| [17](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L17) |

/// Chase-Lev work-stealing deque circular slot & victim selection arithmetic.

 |
| [18](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L18) |

pub struct WorkStealingDeque<T> {

 |
| [19](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L19) |

    var top: usize

 |
| [20](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L20) |

    var bottom: usize

 |
| [21](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L21) | |
| [22](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L22) |

    /// Maps an unbounded deque cursor into `[0, cap)` for a power-of-two capacity `cap`.

 |
| [23](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L23) |

    pub fun slot(_ index: usize, cap: usize) -> usize

 |
| [24](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L24) |

    spec {

 |
| [25](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L25) |

        requires cap > 0 && (cap & (cap - 1)) == 0

 |
| [26](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L26) |

        ensures result < cap

 |
| [27](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L27) |

    } {

 |
| [28](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L28) |

        index & (cap - 1)

 |
| [29](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L29) |

    }

 |
| [30](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L30) | |
| [31](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L31) |

    /// Selects a victim worker index guaranteed never to equal `self_id`.

 |
| [32](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L32) |

    pub fun steal_victim(_ self_id: u32, attempt: u32, workers: u32) -> u32

 |
| [33](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L33) |

    spec {

 |
| [34](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L34) |

        requires workers >= 2 && workers <= 256

 |
| [35](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L35) |

        requires self_id < workers

 |
| [36](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L36) |

        requires attempt >= 1 && attempt < workers

 |
| [37](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L37) |

        ensures result < workers

 |
| [38](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L38) |

        ensures result != self_id

 |
| [39](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L39) |

    } {

 |
| [40](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L40) |

        let sum: u32 = self_id + attempt

 |
| [41](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L41) |

        sum >= workers ? (sum - workers) : sum

 |
| [42](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L42) |

    }

 |
| [43](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L43) |

}

 |
| [44](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L44) | |
| [45](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L45) |

suite "Thread & WorkStealingDeque" {

 |
| [46](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L46) |

    test "kernel reports >= 1 online Apple Silicon CPU cores via native sysconf" {

 |
| [47](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L47) |

        Thread.online_cpus() >= 1

 |
| [48](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L48) |

    }

 |
| [49](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L49) | |
| [50](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L50) |

    test "WorkStealingDeque victim selection never targets self" for attempt in [1, 2, 3, 7] {

 |
| [51](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L51) |

        let victim: u32 = WorkStealingDeque<u64>.steal_victim(2, attempt: attempt as u32, workers: 8)

 |
| [52](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L52) |

        victim < 8 && victim != 2

 |
| [53](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L53) |

    }

 |
| [54](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L54) |

}

 |
| [55](https://g-cqd.github.io/al/fr/api/source/concurrency-thread-al#L55) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
