# io/posix.al · Source · al

> Syntax-highlighted source code for al.std.io.posix (io/posix.al) with line anchors.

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
3. io/posix.al

SOURCE · al.std.io.posix

## io/posix.al

[← Back to al.std.io.posix API](https://g-cqd.github.io/al/fr/api/al-std-io-posix) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/io/posix.al)

| [1](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L1) |

mod al.std.io.posix

 |
| [2](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L3) |

/// Typed POSIX I/O error mapped from `errno`.

 |
| [4](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L4) |

pub enum IoErr: i32 {

 |
| [5](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L5) |

    case not_found = 2

 |
| [6](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L6) |

    case interrupted = 4

 |
| [7](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L7) |

    case io_failure = 5

 |
| [8](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L8) |

    case bad_fd = 9

 |
| [9](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L9) |

    case would_block = 35

 |
| [10](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L10) |

    case permission = 13

 |
| [11](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L11) |

    case already_exists = 17

 |
| [12](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L12) |

    case invalid_arg = 22

 |
| [13](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L13) |

    case broken_pipe = 32

 |
| [14](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L14) |

    case unknown = 255

 |
| [15](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L15) | |
| [16](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L16) |

    /// Maps a raw Darwin `errno` integer to a typed `IoErr` tag.

 |
| [17](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L17) |

    pub fun from_errno(_ code: i32) -> i32 {

 |
| [18](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L18) |

        switch code {

 |
| [19](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L19) |

            case 2, 4, 5, 9, 13, 17, 22, 32, 35 { code }

 |
| [20](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L20) |

            default { 255 }

 |
| [21](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L21) |

        }

 |
| [22](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L22) |

    }

 |
| [23](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L23) |

}

 |
| [24](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L24) | |
| [25](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L25) |

/// POSIX / Darwin file descriptor constants & verified slice/chunk bounds.

 |
| [26](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L26) |

pub struct Posix {

 |
| [27](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L27) |

    pub fun o_rdonly() -> i32 { 0x0000 }

 |
| [28](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L28) |

    pub fun o_wronly() -> i32 { 0x0001 }

 |
| [29](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L29) |

    pub fun o_rdwr() -> i32 { 0x0002 }

 |
| [30](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L30) |

    pub fun o_creat() -> i32 { 0x0200 }

 |
| [31](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L31) |

    pub fun o_trunc() -> i32 { 0x0400 }

 |
| [32](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L32) |

    pub fun o_cloexec() -> i32 { 0x01000000 }

 |
| [33](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L33) | |
| [34](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L34) |

    pub fun fd_stdin() -> i32 { 0 }

 |
| [35](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L35) |

    pub fun fd_stdout() -> i32 { 1 }

 |
| [36](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L36) |

    pub fun fd_stderr() -> i32 { 2 }

 |
| [37](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L37) | |
| [38](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L38) |

    /// Computes a bounded POSIX read chunk size guaranteed `<= remaining` and `<= max_chunk`.

 |
| [39](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L39) |

    pub fun bounded_chunk(_ remaining: usize, max_chunk: usize) -> usize

 |
| [40](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L40) |

    spec {

 |
| [41](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L41) |

        requires max_chunk > 0

 |
| [42](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L42) |

        ensures result <= remaining

 |
| [43](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L43) |

        ensures result <= max_chunk

 |
| [44](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L44) |

    } {

 |
| [45](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L45) |

        remaining < max_chunk ? remaining : max_chunk

 |
| [46](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L46) |

    }

 |
| [47](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L47) | |
| [48](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L48) |

    /// Validates that `[offset, offset + count)` fits inside `buf_len` without wraparound.

 |
| [49](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L49) |

    pub fun slice_fits(_ buf_len: usize, offset: usize, count: usize) -> bool

 |
| [50](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L50) |

    spec {

 |
| [51](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L51) |

        ensures result == (offset <= buf_len && count <= buf_len - offset)

 |
| [52](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L52) |

    } {

 |
| [53](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L53) |

        offset <= buf_len && count <= (buf_len - offset)

 |
| [54](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L54) |

    }

 |
| [55](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L55) |

}

 |
| [56](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L56) | |
| [57](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L57) |

suite "Posix I/O Bounds" {

 |
| [58](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L58) |

    test "Posix.bounded_chunk clamps to remaining and max_chunk" {

 |
| [59](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L59) |

        Posix.bounded_chunk(4096, max_chunk: 65536) == 4096

 |
| [60](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L60) |

            && Posix.bounded_chunk(100000, max_chunk: 65536) == 65536

 |
| [61](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L61) |

    }

 |
| [62](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L62) | |
| [63](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L63) |

    test "Posix.slice_fits rejects out-of-bounds and wraparound slices" {

 |
| [64](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L64) |

        Posix.slice_fits(1024, offset: 512, count: 512)

 |
| [65](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L65) |

            && !Posix.slice_fits(1024, offset: 512, count: 513)

 |
| [66](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L66) |

            && !Posix.slice_fits(1024, offset: 2048, count: 0)

 |
| [67](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L67) |

    }

 |
| [68](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L68) |

}

 |
| [69](https://g-cqd.github.io/al/fr/api/source/io-posix-al#L69) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
