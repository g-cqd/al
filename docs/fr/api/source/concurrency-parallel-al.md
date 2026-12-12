# concurrency/parallel.al · Source · al

> Syntax-highlighted source code for al.std.concurrency.parallel (concurrency/parallel.al) with line anchors.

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
3. concurrency/parallel.al

SOURCE · al.std.concurrency.parallel

## concurrency/parallel.al

[← Back to al.std.concurrency.parallel API](https://g-cqd.github.io/al/fr/api/al-std-concurrency-parallel) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/concurrency/parallel.al)

| [1](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L1) |

mod al.std.concurrency.parallel

 |
| [2](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L3) |

/// Apple Silicon cache-line-aligned parallel work partitioning (`Parallel`)

 |
| [4](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L4) |

/// and bounded lock-free ring math (`RingBuffer`).

 |
| [5](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L5) |

pub struct Parallel {

 |
| [6](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L6) |

    /// Apple Silicon (M1–M4) L1/L2 cache-line size is 128 bytes.

 |
| [7](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L7) |

    pub fun cacheline_bytes() -> usize { 128 }

 |
| [8](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L8) | |
| [9](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L9) |

    /// Rounds `size` up to the next 128-byte Apple Silicon cache-line boundary.

 |
| [10](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L10) |

    pub fun align_cacheline(_ size: usize) -> usize

 |
| [11](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L11) |

    spec {

 |
| [12](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L12) |

        requires size <= 0xFFFFFF00

 |
| [13](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L13) |

        ensures result >= size

 |
| [14](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L14) |

        ensures (result & 127) == 0

 |
| [15](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L15) |

    } {

 |
| [16](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L16) |

        (size + 127) & (~127)

 |
| [17](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L17) |

    }

 |
| [18](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L18) | |
| [19](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L19) |

    /// Clamps requested worker thread count into `[1, max_workers]`.

 |
| [20](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L20) |

    pub fun clamp_workers(_ requested: usize, max_workers: usize) -> usize

 |
| [21](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L21) |

    spec {

 |
| [22](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L22) |

        requires max_workers >= 1

 |
| [23](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L23) |

        ensures result >= 1 && result <= max_workers

 |
| [24](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L24) |

    } {

 |
| [25](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L25) |

        requested < 1 ? 1 : (requested > max_workers ? max_workers : requested)

 |
| [26](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L26) |

    }

 |
| [27](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L27) | |
| [28](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L28) |

    /// Computes the 128-byte cache-line-aligned disjoint chunk stride across `workers` threads.

 |
| [29](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L29) |

    pub fun chunk_stride(_ total_len: usize, workers: usize) -> usize

 |
| [30](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L30) |

    spec {

 |
| [31](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L31) |

        requires workers >= 1 && workers <= 256

 |
| [32](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L32) |

        requires total_len <= 0x7FFFFF00

 |
| [33](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L33) |

        ensures (result & 127) == 0

 |
| [34](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L34) |

    } {

 |
| [35](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L35) |

        let raw: usize = total_len == 0 ? 0 : ((total_len - 1) / workers) + 1

 |
| [36](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L36) |

        Parallel.align_cacheline(raw)

 |
| [37](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L37) |

    }

 |
| [38](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L38) | |
| [39](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L39) |

    /// Computes the start index for `worker_id` given `stride` and `total_len`.

 |
| [40](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L40) |

    pub fun chunk_start(_ worker_id: usize, stride: usize, total_len: usize) -> usize

 |
| [41](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L41) |

    spec {

 |
| [42](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L42) |

        requires worker_id <= 256

 |
| [43](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L43) |

        requires stride <= 0x00FFFFFF

 |
| [44](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L44) |

        ensures result <= total_len

 |
| [45](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L45) |

    } {

 |
| [46](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L46) |

        let pos: usize = worker_id * stride

 |
| [47](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L47) |

        pos < total_len ? pos : total_len

 |
| [48](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L48) |

    }

 |
| [49](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L49) | |
| [50](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L50) |

    /// Computes the exclusive end index (`start <= result <= total_len`).

 |
| [51](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L51) |

    pub fun chunk_end(_ start: usize, stride: usize, total_len: usize) -> usize

 |
| [52](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L52) |

    spec {

 |
| [53](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L53) |

        requires start <= total_len

 |
| [54](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L54) |

        requires stride <= 0x7FFFFFFF

 |
| [55](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L55) |

        requires total_len <= 0x7FFFFFFF

 |
| [56](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L56) |

        ensures result >= start && result <= total_len

 |
| [57](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L57) |

    } {

 |
| [58](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L58) |

        let rem: usize = total_len - start

 |
| [59](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L59) |

        stride < rem ? (start + stride) : total_len

 |
| [60](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L60) |

    }

 |
| [61](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L61) |

}

 |
| [62](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L62) | |
| [63](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L63) |

/// Lock-free bounded SPSC/MPMC ring buffer cursor arithmetic.

 |
| [64](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L64) |

pub struct RingBuffer {

 |
| [65](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L65) |

    var head: usize

 |
| [66](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L66) |

    var tail: usize

 |
| [67](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L67) | |
| [68](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L68) |

    /// Maps a monotonic cursor into `[0, cap)` for a power-of-two capacity `cap`.

 |
| [69](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L69) |

    pub fun slot(_ cursor: usize, cap: usize) -> usize

 |
| [70](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L70) |

    spec {

 |
| [71](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L71) |

        requires cap > 0 && (cap & (cap - 1)) == 0

 |
| [72](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L72) |

        ensures result < cap

 |
| [73](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L73) |

    } {

 |
| [74](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L74) |

        cursor & (cap - 1)

 |
| [75](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L75) |

    }

 |
| [76](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L76) | |
| [77](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L77) |

    /// Computes queued item count (`tail - head`).

 |
| [78](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L78) |

    pub fun len(_ head: usize, tail: usize) -> usize

 |
| [79](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L79) |

    spec {

 |
| [80](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L80) |

        requires tail >= head

 |
| [81](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L81) |

        ensures result == tail - head

 |
| [82](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L82) |

    } {

 |
| [83](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L83) |

        tail - head

 |
| [84](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L84) |

    }

 |
| [85](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L85) |

}

 |
| [86](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L86) | |
| [87](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L87) |

suite "Parallel & RingBuffer" {

 |
| [88](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L88) |

    test "Parallel 128-byte alignment and disjoint chunk bounds" for w in [1, 4, 8] {

 |
| [89](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L89) |

        let stride: usize = Parallel.chunk_stride(4096, workers: w as usize)

 |
| [90](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L90) |

        let s: usize = Parallel.chunk_start(0, stride: stride, total_len: 4096)

 |
| [91](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L91) |

        let e: usize = Parallel.chunk_end(s, stride: stride, total_len: 4096)

 |
| [92](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L92) |

        (stride & 127) == 0 && s <= e && e <= 4096

 |
| [93](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L93) |

    }

 |
| [94](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L94) | |
| [95](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L95) |

    test "RingBuffer power-of-two slot wraps inside capacity" {

 |
| [96](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L96) |

        RingBuffer.slot(1029, cap: 1024) == 5 && RingBuffer.len(10, tail: 16) == 6

 |
| [97](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L97) |

    }

 |
| [98](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L98) |

}

 |
| [99](https://g-cqd.github.io/al/fr/api/source/concurrency-parallel-al#L99) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
