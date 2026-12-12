# concurrency/atomic.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.atomic (concurrency/atomic.al) with line anchors.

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
3. concurrency/atomic.al

SOURCE · al.std.concurrency.atomic

## concurrency/atomic.al

[← Back to al.std.concurrency.atomic API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-atomic) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/atomic.al)

| [1](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L1) |

mod al.std.concurrency.atomic

 |
| [2](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L3) |

/// C++20 / Rust / ARM64 LSE memory ordering semantics for `Atomic<T>`.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L4) |

pub enum MemoryOrder: u8 {

 |
| [5](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L5) |

    case relaxed = 0

 |
| [6](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L6) |

    case acquire = 1

 |
| [7](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L7) |

    case release = 2

 |
| [8](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L8) |

    case acq_rel = 3

 |
| [9](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L9) |

    case seq_cst = 4

 |
| [10](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L10) | |
| [11](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L11) |

    /// Returns `true` when `order` guarantees acquire visibility for subsequent reads.

 |
| [12](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L12) |

    pub fun has_acquire(_ order: u8) -> bool

 |
| [13](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L13) |

    spec {

 |
| [14](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L14) |

        requires order <= 4

 |
| [15](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L15) |

        ensures result == (order == 1 || order == 3 || order == 4)

 |
| [16](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L16) |

    } {

 |
| [17](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L17) |

        order == 1 || order == 3 || order == 4

 |
| [18](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L18) |

    }

 |
| [19](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L19) | |
| [20](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L20) |

    /// Returns `true` when `order` guarantees release visibility for prior writes.

 |
| [21](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L21) |

    pub fun has_release(_ order: u8) -> bool

 |
| [22](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L22) |

    spec {

 |
| [23](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L23) |

        requires order <= 4

 |
| [24](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L24) |

        ensures result == (order == 2 || order == 3 || order == 4)

 |
| [25](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L25) |

    } {

 |
| [26](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L26) |

        order == 2 || order == 3 || order == 4

 |
| [27](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L27) |

    }

 |
| [28](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L28) |

}

 |
| [29](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L29) | |
| [30](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L30) |

/// Hardware lock-free atomic value (`Atomic<T>`) lowering directly to ARM64 LSE instructions:

 |
| [31](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L31) |

/// - `load()` -> `load atomic acquire` (`LDAR`)

 |
| [32](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L32) |

/// - `store(v)` -> `store atomic release` (`STLR`)

 |
| [33](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L33) |

/// - `fetch_add(d)` -> `atomicrmw add acq_rel` (`LDADDAL`)

 |
| [34](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L34) |

/// - `fetch_sub(d)` -> `atomicrmw sub acq_rel` (`LDADDAL`)

 |
| [35](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L35) |

/// - `compare_exchange()` -> `cmpxchg acq_rel acquire` (`CASAL`)

 |
| [36](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L36) |

pub struct Atomic<T> {

 |
| [37](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L37) |

    var value: T

 |
| [38](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L38) | |
| [39](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L39) |

    /// Creates a new hardware atomic initialized to `initial`.

 |
| [40](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L40) |

    pub fun create(_ initial: T) -> Atomic<T> {

 |
| [41](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L41) |

        Atomic<T>(value: initial)

 |
| [42](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L42) |

    }

 |
| [43](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L43) | |
| [44](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L44) |

    /// Packs a 16-bit ABA generation counter and 16-bit slot index into one 32-bit atomic word.

 |
| [45](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L45) |

    pub fun pack_aba(_ gen: u16, index idx: u16) -> u32

 |
| [46](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L46) |

    spec {

 |
| [47](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L47) |

        ensures ((result & 0xFFFF) as u16) == idx

 |
| [48](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L48) |

        ensures (((result >> 16) & 0xFFFF) as u16) == gen

 |
| [49](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L49) |

    } {

 |
| [50](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L50) |

        ((gen as u32) << 16) | (idx as u32)

 |
| [51](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L51) |

    }

 |
| [52](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L52) | |
| [53](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L53) |

    /// Extracts the 16-bit slot index from a packed ABA atomic word.

 |
| [54](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L54) |

    pub fun unpack_aba_index(_ word: u32) -> u16 {

 |
| [55](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L55) |

        (word & 0xFFFF) as u16

 |
| [56](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L56) |

    }

 |
| [57](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L57) | |
| [58](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L58) |

    /// Extracts the 16-bit monotonic generation counter from a packed ABA atomic word.

 |
| [59](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L59) |

    pub fun unpack_aba_gen(_ word: u32) -> u16 {

 |
| [60](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L60) |

        ((word >> 16) & 0xFFFF) as u16

 |
| [61](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L61) |

    }

 |
| [62](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L62) | |
| [63](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L63) |

    /// Models an atomic compare-and-swap transition on a lock-free state word.

 |
| [64](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L64) |

    pub fun cas_step(_ current: u32, expected: u32, desired: u32) -> u32

 |
| [65](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L65) |

    spec {

 |
| [66](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L66) |

        ensures (current == expected) ==> (result == desired)

 |
| [67](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L67) |

        ensures (current != expected) ==> (result == current)

 |
| [68](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L68) |

    } {

 |
| [69](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L69) |

        current == expected ? desired : current

 |
| [70](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L70) |

    }

 |
| [71](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L71) |

}

 |
| [72](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L72) | |
| [73](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L73) |

suite "MemoryOrder & Hardware Atomic<T>" {

 |
| [74](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L74) |

    test "MemoryOrder predicates, ABA packing, and CAS model" {

 |
| [75](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L75) |

        let w: u32 = Atomic<u32>.pack_aba(7, index: 42)

 |
| [76](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L76) |

        MemoryOrder.has_acquire(1)

 |
| [77](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L77) |

            && MemoryOrder.has_acquire(3)

 |
| [78](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L78) |

            && !MemoryOrder.has_acquire(2)

 |
| [79](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L79) |

            && MemoryOrder.has_release(2)

 |
| [80](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L80) |

            && MemoryOrder.has_release(4)

 |
| [81](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L81) |

            && Atomic<u32>.unpack_aba_gen(w) == 7

 |
| [82](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L82) |

            && Atomic<u32>.unpack_aba_index(w) == 42

 |
| [83](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L83) |

            && Atomic<u32>.cas_step(10, expected: 10, desired: 20) == 20

 |
| [84](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L84) |

            && Atomic<u32>.cas_step(10, expected: 99, desired: 20) == 10

 |
| [85](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L85) |

    }

 |
| [86](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L86) | |
| [87](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L87) |

    test "Hardware Atomic<u64> executes real LLVM load/store/fetch_add/fetch_sub/cmpxchg" {

 |
| [88](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L88) |

        var counter: Atomic<u64> = Atomic<u64>.create(10)

 |
| [89](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L89) |

        let prev1: u64 = counter.fetch_add(5)

 |
| [90](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L90) |

        let prev2: u64 = counter.fetch_sub(3)

 |
| [91](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L91) |

        let swapped: bool = counter.compare_exchange(expected: 12, desired: 99)

 |
| [92](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L92) |

        let failed: bool = counter.compare_exchange(expected: 12, desired: 0)

 |
| [93](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L93) |

        counter.store(123)

 |
| [94](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L94) |

        prev1 == 10 && prev2 == 15 && swapped && !failed && counter.load() == 123

 |
| [95](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L95) |

    }

 |
| [96](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L96) |

}

 |
| [97](https://g-cqd.github.io/al/fr/api/source/concurrency-atomic-al#L97) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
