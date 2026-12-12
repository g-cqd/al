# memory/arena.al · Source · al

> Syntax-highlighted source code for al.std.memory.arena (memory/arena.al) with line anchors.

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
3. memory/arena.al

SOURCE · al.std.memory.arena

## memory/arena.al

[← Back to al.std.memory.arena API](https://g-cqd.github.io/al/fr/api/al-std-memory-arena) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/memory/arena.al)

| [1](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L1) |

mod al.std.memory.arena

 |
| [2](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L3) |

/// Branded region bump allocator (`BumpArena`) and zero-copy handle (`Rooted<T>`).

 |
| [4](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L4) |

///

 |
| [5](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L5) |

/// Allocates objects monotonically inside a fixed-capacity page-aligned backing region (`mmap`)

 |
| [6](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L6) |

/// and releases the entire region in `O(1)` via `defer { HeapBuf.munmap_u64(backing) }` — zero

 |
| [7](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L7) |

/// per-object `free`, zero GC pauses, and `FormalSAT`-proven bump cursor alignment & bounds.

 |
| [8](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L8) |

pub struct BumpArena {

 |
| [9](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L9) |

    let capacity_words: usize

 |
| [10](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L10) |

    var cursor: usize

 |
| [11](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L11) | |
| [12](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L12) |

    /// Rounds `words` up to an 8-word (64-byte cache-line) multiple without overflow.

 |
| [13](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L13) |

    pub fun align_words(_ words: usize) -> usize

 |
| [14](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L14) |

    spec {

 |
| [15](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L15) |

        requires words <= 1_000_000_000

 |
| [16](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L16) |

        ensures result >= words

 |
| [17](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L17) |

        ensures (result & 7) == 0

 |
| [18](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L18) |

    } {

 |
| [19](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L19) |

        (words + 7) & (~7)

 |
| [20](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L20) |

    }

 |
| [21](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L21) | |
| [22](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L22) |

    /// Remaining unallocated words in `[0, capacity_words]`.

 |
| [23](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L23) |

    pub fun remaining_words(_ capacity: usize, used: usize) -> usize

 |
| [24](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L24) |

    spec {

 |
| [25](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L25) |

        requires used <= capacity

 |
| [26](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L26) |

        ensures result == capacity - used

 |
| [27](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L27) |

    } {

 |
| [28](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L28) |

        capacity - used

 |
| [29](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L29) |

    }

 |
| [30](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L30) | |
| [31](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L31) |

    /// Returns `true` when `words` fit inside `capacity` starting at `used`.

 |
| [32](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L32) |

    pub fun can_alloc(_ capacity: usize, used: usize, words: usize) -> bool

 |
| [33](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L33) |

    spec {

 |
| [34](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L34) |

        requires used <= capacity

 |
| [35](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L35) |

        ensures result == (words <= capacity - used)

 |
| [36](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L36) |

    } {

 |
| [37](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L37) |

        words <= capacity - used

 |
| [38](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L38) |

    }

 |
| [39](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L39) | |
| [40](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L40) |

    /// Creates a bump cursor over `capacity_words`.

 |
| [41](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L41) |

    pub fun create(capacity_words: usize) -> BumpArena {

 |
| [42](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L42) |

        BumpArena(capacity_words: capacity_words, cursor: 0)

 |
| [43](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L43) |

    }

 |
| [44](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L44) | |
| [45](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L45) |

    /// Allocates `words` (cache-line aligned) and returns the starting word offset, or `self.capacity_words` if full.

 |
| [46](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L46) |

    pub fun alloc(mut self, words: usize) -> usize {

 |
| [47](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L47) |

        if words > 1_000_000_000 { return self.capacity_words }

 |
| [48](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L48) |

        let aligned: usize = BumpArena.align_words(words)

 |
| [49](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L49) |

        if aligned > self.capacity_words - self.cursor { return self.capacity_words }

 |
| [50](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L50) |

        let start: usize = self.cursor

 |
| [51](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L51) |

        self.cursor += aligned

 |
| [52](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L52) |

        start

 |
| [53](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L53) |

    }

 |
| [54](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L54) | |
| [55](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L55) |

    /// O(1) bulk arena reset without releasing backing pages.

 |
| [56](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L56) |

    pub fun reset(mut self) {

 |
| [57](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L57) |

        self.cursor = 0

 |
| [58](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L58) |

    }

 |
| [59](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L59) | |
| [60](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L60) |

    /// Exercises LIFO `defer` execution on both normal exit and early `return` with `mmap` backing.

 |
| [61](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L61) |

    pub fun run_scoped_bump(early_exit: bool, mut trace: Span<u64>) -> u64 {

 |
| [62](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L62) |

        var backing: Span<u64> = HeapBuf.mmap_u64(256)

 |
| [63](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L63) |

        defer {

 |
| [64](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L64) |

            trace[0] = trace[0] *% 10 +% 2

 |
| [65](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L65) |

            HeapBuf.munmap_u64(backing)

 |
| [66](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L66) |

        }

 |
| [67](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L67) |

        defer {

 |
| [68](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L68) |

            trace[0] = trace[0] *% 10 +% 1

 |
| [69](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L69) |

        }

 |
| [70](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L70) |

        var region: BumpArena = BumpArena.create(capacity_words: 256)

 |
| [71](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L71) |

        let off_a: usize = region.alloc(words: 3)

 |
| [72](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L72) |

        let off_b: usize = region.alloc(words: 5)

 |
| [73](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L73) |

        backing[off_a] = 42

 |
| [74](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L74) |

        backing[off_b] = 58

 |
| [75](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L75) |

        if early_exit {

 |
| [76](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L76) |

            return backing[off_a]

 |
| [77](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L77) |

        }

 |
| [78](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L78) |

        backing[off_a] +% backing[off_b]

 |
| [79](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L79) |

    }

 |
| [80](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L80) |

}

 |
| [81](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L81) | |
| [82](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L82) |

/// Zero-copy arena-owned handle (`Rooted<T>`) preserving ownership invariants across transfers.

 |
| [83](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L83) |

pub struct Rooted<T> {

 |
| [84](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L84) |

    let offset: usize

 |
| [85](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L85) |

    let value: T

 |
| [86](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L86) | |
| [87](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L87) |

    pub fun create(offset: usize, _ value: T) -> Rooted<T> {

 |
| [88](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L88) |

        Rooted<T>(offset: offset, value: value)

 |
| [89](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L89) |

    }

 |
| [90](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L90) | |
| [91](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L91) |

    pub fun get(self) -> T {

 |
| [92](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L92) |

        self.value

 |
| [93](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L93) |

    }

 |
| [94](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L94) |

}

 |
| [95](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L95) | |
| [96](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L96) |

suite "Branded BumpArena, Rooted<T> & LIFO defer Cleanup" {

 |
| [97](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L97) |

    test "BumpArena cache-line alignment and remaining bounds hold across sizes" for n in [0, 1, 7, 8, 9, 64] {

 |
| [98](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L98) |

        let a: usize = BumpArena.align_words(n as usize)

 |
| [99](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L99) |

        (a & 7) == 0 && a >= (n as usize) && BumpArena.can_alloc(128, used: 0, words: a)

 |
| [100](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L100) |

    }

 |
| [101](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L101) | |
| [102](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L102) |

    test "BumpArena bump allocation, O(1) reset, Rooted<u64>, and strict LIFO defer (1 then 2 -> 12)" {

 |
| [103](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L103) |

        var region: BumpArena = BumpArena.create(capacity_words: 64)

 |
| [104](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L104) |

        let o0: usize = region.alloc(words: 3)

 |
| [105](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L105) |

        let o1: usize = region.alloc(words: 1)

 |
| [106](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L106) |

        region.reset()

 |
| [107](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L107) |

        let o2: usize = region.alloc(words: 2)

 |
| [108](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L108) |

        let rooted: Rooted<u64> = Rooted<u64>.create(offset: o2, 777)

 |
| [109](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L109) | |
| [110](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L110) |

        var trace_norm: Span<u64> = StackBuf.alloc_u64(1)

 |
| [111](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L111) |

        var trace_early: Span<u64> = StackBuf.alloc_u64(1)

 |
| [112](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L112) |

        trace_norm[0] = 0

 |
| [113](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L113) |

        trace_early[0] = 0

 |
| [114](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L114) |

        let sum_norm: u64 = BumpArena.run_scoped_bump(early_exit: false, mut trace_norm)

 |
| [115](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L115) |

        let sum_early: u64 = BumpArena.run_scoped_bump(early_exit: true, mut trace_early)

 |
| [116](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L116) | |
| [117](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L117) |

        o0 == 0 && o1 == 8 && o2 == 0 && rooted.get() == 777

 |
| [118](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L118) |

            && sum_norm == 100 && trace_norm[0] == 12

 |
| [119](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L119) |

            && sum_early == 42 && trace_early[0] == 12

 |
| [120](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L120) |

    }

 |
| [121](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L121) |

}

 |
| [122](https://g-cqd.github.io/al/fr/api/source/memory-arena-al#L122) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
