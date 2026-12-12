# concurrency/sync.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.sync (concurrency/sync.al) with line anchors.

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
3. concurrency/sync.al

SOURCE · al.std.concurrency.sync

## concurrency/sync.al

[← Back to al.std.concurrency.sync API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-sync) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/sync.al)

| [1](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L1) |

mod al.std.concurrency.sync

 |
| [2](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L3) |

/// Direct POSIX scheduler yield syscall (`libSystem.B.dylib`, zero Swift bridge).

 |
| [4](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L4) |

native fun sched_yield() -> i32

 |
| [5](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L5) | |
| [6](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L6) |

/// Protocol seam for lock-rank deadlock prevention enforced by `FormalSAT` on every lock type.

 |
| [7](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L7) |

pub protocol Lockable {

 |
| [8](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L8) |

    fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool

 |
| [9](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L9) |

    spec {

 |
| [10](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L10) |

        ensures result == (held_rank < next_rank)

 |
| [11](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L11) |

    }

 |
| [12](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L12) |

}

 |
| [13](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L13) | |
| [14](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L14) |

/// Linear exclusive lock handle (`Lock<T>`) returned by `Mutex<T>` (alongside `with_lock`).

 |
| [15](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L15) |

/// Statically guarantees unlock on every exit path and cannot be held across `await`.

 |
| [16](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L16) |

pub linear struct Lock<T> {

 |
| [17](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L17) |

    let lock_id: u32

 |
| [18](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L18) |

    let rank: u16

 |
| [19](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L19) |

}

 |
| [20](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L20) | |
| [21](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L21) |

/// Linear shared read lock handle (`ReadLock<T>`) returned by `RwLock<T>`.

 |
| [22](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L22) |

pub linear struct ReadLock<T> {

 |
| [23](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L23) |

    let lock_id: u32

 |
| [24](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L24) |

    let rank: u16

 |
| [25](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L25) |

}

 |
| [26](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L26) | |
| [27](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L27) |

/// Linear exclusive write lock handle (`WriteLock<T>`) returned by `RwLock<T>`.

 |
| [28](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L28) |

pub linear struct WriteLock<T> {

 |
| [29](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L29) |

    let lock_id: u32

 |
| [30](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L30) |

    let rank: u16

 |
| [31](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L31) |

}

 |
| [32](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L32) | |
| [33](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L33) |

/// Linear semaphore permit handle (`Permit`) — statically guarantees permit release.

 |
| [34](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L34) |

pub linear struct Permit {

 |
| [35](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L35) |

    let sem_id: u32

 |
| [36](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L36) |

}

 |
| [37](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L37) | |
| [38](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L38) |

/// Data-owning mutual exclusion lock (`Mutex<T>: Lockable`) backed directly by Darwin `os_unfair_lock`

 |
| [39](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L39) |

/// (`lock_word: u32` is ABI-identical to `os_unfair_lock_s`, zero-initialized = `OS_UNFAIR_LOCK_INIT`).

 |
| [40](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L40) |

pub struct Mutex<T>: Lockable {

 |
| [41](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L41) |

    var lock_word: u32

 |
| [42](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L42) |

    var value: T

 |
| [43](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L43) | |
| [44](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L44) |

    /// Creates an unlocked `Mutex<T>` owning `initial`.

 |
| [45](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L45) |

    pub fun create(_ initial: T) -> Mutex<T> {

 |
| [46](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L46) |

        Mutex<T>(lock_word: 0, value: initial)

 |
| [47](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L47) |

    }

 |
| [48](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L48) | |
| [49](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L49) |

    /// Strict lock-ordering deadlock prevention check (`held_rank < next_rank`).

 |
| [50](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L50) |

    pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool

 |
| [51](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L51) |

    spec {

 |
| [52](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L52) |

        ensures result == (held_rank < next_rank)

 |
| [53](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L53) |

    } {

 |
| [54](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L54) |

        held_rank < next_rank

 |
| [55](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L55) |

    }

 |
| [56](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L56) |

}

 |
| [57](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L57) | |
| [58](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L58) |

/// Deterministic lock spy implementing `Lockable` to assert balanced lock/unlock counts in tests.

 |
| [59](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L59) |

pub struct LockSpy: Lockable {

 |
| [60](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L60) |

    var acquisitions: u32

 |
| [61](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L61) |

    var releases: u32

 |
| [62](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L62) | |
| [63](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L63) |

    pub fun can_acquire(held held_rank: u16, next next_rank: u16) -> bool

 |
| [64](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L64) |

    spec {

 |
| [65](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L65) |

        ensures result == (held_rank < next_rank)

 |
| [66](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L66) |

    } {

 |
| [67](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L67) |

        held_rank < next_rank

 |
| [68](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L68) |

    }

 |
| [69](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L69) | |
| [70](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L70) |

    pub fun create() -> LockSpy {

 |
| [71](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L71) |

        LockSpy(acquisitions: 0, releases: 0)

 |
| [72](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L72) |

    }

 |
| [73](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L73) | |
| [74](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L74) |

    pub fun lock(mut self) { self.acquisitions += 1 }

 |
| [75](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L75) |

    pub fun unlock(mut self) { self.releases += 1 }

 |
| [76](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L76) |

    pub fun is_balanced(self) -> bool { self.acquisitions == self.releases }

 |
| [77](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L77) |

}

 |
| [78](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L78) | |
| [79](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L79) |

/// Bounded counting semaphore (`Semaphore`) backed directly by Darwin `dispatch_semaphore`

 |
| [80](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L80) |

/// (`libSystem.B.dylib`, zero Swift runtime!) with FormalSAT-proven permit invariants.

 |
| [81](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L81) |

pub struct Semaphore {

 |
| [82](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L82) |

    let handle: u64

 |
| [83](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L83) |

    let capacity: u32

 |
| [84](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L84) | |
| [85](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L85) |

    /// Acquires one permit when `available > 0`; never underflows.

 |
| [86](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L86) |

    pub fun try_acquire(_ available: u32, capacity: u32) -> u32

 |
| [87](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L87) |

    spec {

 |
| [88](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L88) |

        requires available <= capacity

 |
| [89](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L89) |

        ensures result <= capacity

 |
| [90](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L90) |

        ensures available == 0 ==> result == 0

 |
| [91](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L91) |

        ensures available > 0 ==> result == available - 1

 |
| [92](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L92) |

    } {

 |
| [93](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L93) |

        available == 0 ? 0 : (available - 1)

 |
| [94](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L94) |

    }

 |
| [95](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L95) | |
| [96](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L96) |

    /// Releases one permit up to `capacity`; never overflows.

 |
| [97](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L97) |

    pub fun release(_ available: u32, capacity: u32) -> u32

 |
| [98](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L98) |

    spec {

 |
| [99](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L99) |

        requires available <= capacity

 |
| [100](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L100) |

        ensures result <= capacity

 |
| [101](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L101) |

        ensures available < capacity ==> result == available + 1

 |
| [102](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L102) |

        ensures available == capacity ==> result == capacity

 |
| [103](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L103) |

    } {

 |
| [104](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L104) |

        available < capacity ? (available + 1) : capacity

 |
| [105](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L105) |

    }

 |
| [106](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L106) |

}

 |
| [107](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L107) | |
| [108](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L108) |

/// Cyclic synchronization barrier (`Barrier`) for multi-thread phase rendezvous.

 |
| [109](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L109) |

pub struct Barrier {

 |
| [110](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L110) |

    let parties: u32

 |
| [111](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L111) | |
| [112](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L112) |

    /// Records one arriving thread, wrapping to `0` when all `parties` have arrived.

 |
| [113](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L113) |

    pub fun arrive(_ arrived: u32, parties: u32) -> u32

 |
| [114](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L114) |

    spec {

 |
| [115](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L115) |

        requires parties >= 1

 |
| [116](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L116) |

        requires arrived < parties

 |
| [117](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L117) |

        ensures result < parties

 |
| [118](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L118) |

    } {

 |
| [119](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L119) |

        let next: u32 = arrived + 1

 |
| [120](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L120) |

        next == parties ? 0 : next

 |
| [121](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L121) |

    }

 |
| [122](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L122) | |
| [123](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L123) |

    /// Cooperative OS thread yield directly via POSIX `sched_yield(2)`.

 |
| [124](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L124) |

    pub fun yield_now() -> i32 {

 |
| [125](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L125) |

        sched_yield()

 |
| [126](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L126) |

    }

 |
| [127](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L127) |

}

 |
| [128](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L128) | |
| [129](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L129) |

suite "Lockable, Mutex, LockSpy, Semaphore & Barrier" {

 |
| [130](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L130) |

    test "Mutex and LockSpy satisfy Lockable protocol and balanced acquisition tracking" {

 |
| [131](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L131) |

        var spy: LockSpy = LockSpy.create()

 |
| [132](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L132) |

        spy.lock()

 |
| [133](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L133) |

        let held_unbalanced: bool = !spy.is_balanced()

 |
| [134](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L134) |

        spy.unlock()

 |
| [135](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L135) |

        Mutex<u32>.can_acquire(held: 1, next: 2)

 |
| [136](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L136) |

            && !LockSpy.can_acquire(held: 2, next: 1)

 |
| [137](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L137) |

            && held_unbalanced

 |
| [138](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L138) |

            && spy.is_balanced()

 |
| [139](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L139) |

            && spy.acquisitions == 1

 |
| [140](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L140) |

    }

 |
| [141](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L141) | |
| [142](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L142) |

    test "Hardware Mutex<u64> acquires Darwin os_unfair_lock and runs inline with_lock closure" {

 |
| [143](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L143) |

        var m: Mutex<u64> = Mutex<u64>.create(40)

 |
| [144](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L144) |

        let after: u64 = m.with_lock { val in

 |
| [145](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L145) |

            val += 2

 |
| [146](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L146) |

            val

 |
| [147](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L147) |

        }

 |
| [148](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L148) |

        let read_back: u64 = m.with_lock { val in val }

 |
| [149](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L149) |

        after == 42 && read_back == 42

 |
| [150](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L150) |

    }

 |
| [151](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L151) | |
| [152](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L152) |

    test "Semaphore permits remain within [0, capacity]" for avail in [0, 1, 3, 4] {

 |
| [153](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L153) |

        let after_acq: u32 = Semaphore.try_acquire(avail as u32, capacity: 4)

 |
| [154](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L154) |

        let after_rel: u32 = Semaphore.release(avail as u32, capacity: 4)

 |
| [155](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L155) |

        after_acq <= 4 && after_rel <= 4

 |
| [156](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L156) |

    }

 |
| [157](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L157) | |
| [158](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L158) |

    test "OS Semaphore executes live Darwin dispatch_semaphore wait/try_wait/signal/destroy" {

 |
| [159](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L159) |

        var sem: Semaphore = Semaphore.create(initial: 2, capacity: 2)

 |
| [160](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L160) |

        let p1: bool = sem.try_wait()

 |
| [161](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L161) |

        let p2: bool = sem.try_wait()

 |
| [162](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L162) |

        let empty: bool = !sem.try_wait()

 |
| [163](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L163) |

        let _ = sem.signal()

 |
| [164](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L164) |

        let w: i64 = sem.wait()

 |
| [165](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L165) |

        // Restore count back to initial value (2) before dispatch_release!

 |
| [166](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L166) |

        let _ = sem.signal()

 |
| [167](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L167) |

        let _ = sem.signal()

 |
| [168](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L168) |

        sem.destroy()

 |
| [169](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L169) |

        p1 && p2 && empty && w == 0

 |
| [170](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L170) |

    }

 |
| [171](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L171) | |
| [172](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L172) |

    test "Barrier cycles cleanly and native sched_yield succeeds" {

 |
| [173](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L173) |

        Barrier.arrive(2, parties: 3) == 0 && Barrier.arrive(1, parties: 3) == 2 && Barrier.yield_now() == 0

 |
| [174](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L174) |

    }

 |
| [175](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L175) |

}

 |
| [176](https://g-cqd.github.io/al/fr/api/source/concurrency-sync-al#L176) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
