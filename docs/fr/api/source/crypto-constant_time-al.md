# crypto/constant_time.al · Source · al

> Syntax-highlighted source code for al.std.crypto.constant_time (crypto/constant_time.al) with line anchors.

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
3. crypto/constant_time.al

SOURCE · al.std.crypto.constant_time

## crypto/constant_time.al

[← Back to al.std.crypto.constant_time API](https://g-cqd.github.io/al/fr/api/al-std-crypto-constant_time) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/constant_time.al)

| [1](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L1) |

mod al.std.crypto.constant_time

 |
| [2](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L3) |

/// Hardware timing-safety & constant-time primitives for Apple Silicon (ARMv8.4 `PSTATE.DIT` + `CSDB`)

 |
| [4](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L4) |

/// and LLVM non-eliminable secret zeroization.

 |
| [5](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L5) |

///

 |
| [6](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L6) |

/// Functions marked `effects constant_time` automatically enable Apple's `timingsafe_enable_if_supported()`

 |
| [7](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L7) |

/// (`PSTATE.DIT` bit 24) on entry, emit an ARM64 `csdb` speculative barrier, and restore `PSTATE.DIT`

 |
| [8](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L8) |

/// before every return.

 |
| [9](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L9) |

pub struct ConstantTime {

 |
| [10](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L10) |

    /// Constant-time byte-slice comparison whose runtime depends ONLY on `a.len` (never on content).

 |
| [11](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L11) |

    /// Runs under hardware `PSTATE.DIT` with a compiler optimization barrier on every byte and ARM64 `CSDB`.

 |
| [12](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L12) |

    pub fun equal(_ a: Span<secret u8>, _ b: Span<secret u8>) -> secret bool

 |
| [13](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L13) |

    spec {

 |
| [14](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L14) |

        effects constant_time

 |
| [15](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L15) |

        requires a.len == b.len

 |
| [16](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L16) |

    } {

 |
| [17](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L17) |

        var diff: secret u32 = 0

 |
| [18](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L18) |

        for i in 0..a.len {

 |
| [19](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L19) |

            diff = ConstantTime.barrier(diff | ((a[i] ^ b[i]) as secret u32))

 |
| [20](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L20) |

        }

 |
| [21](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L21) |

        (1 & ((diff -% 1) >> 8)) == 1

 |
| [22](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L22) |

    }

 |
| [23](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L23) | |
| [24](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L24) |

    /// Plain-span constant-time comparison wrapper for verified tags.

 |
| [25](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L25) |

    pub fun equal_bytes(_ a: Span<u8>, _ b: Span<u8>) -> bool

 |
| [26](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L26) |

    spec {

 |
| [27](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L27) |

        effects constant_time

 |
| [28](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L28) |

        requires a.len == b.len

 |
| [29](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L29) |

    } {

 |
| [30](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L30) |

        var diff: u32 = 0

 |
| [31](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L31) |

        for i in 0..a.len {

 |
| [32](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L32) |

            diff = ConstantTime.barrier(diff | ((a[i] ^ b[i]) as u32))

 |
| [33](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L33) |

        }

 |
| [34](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L34) |

        (1 & ((diff -% 1) >> 8)) == 1

 |
| [35](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L35) |

    }

 |
| [36](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L36) | |
| [37](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L37) |

    /// Helper verifying hardware `PSTATE.DIT` is active inside any `effects constant_time` function!

 |
| [38](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L38) |

    pub fun check_dit_active() -> bool

 |
| [39](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L39) |

    spec {

 |
| [40](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L40) |

        effects constant_time

 |
| [41](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L41) |

    } {

 |
| [42](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L42) |

        ConstantTime.is_dit_enabled()

 |
| [43](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L43) |

    }

 |
| [44](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L44) |

}

 |
| [45](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L45) | |
| [46](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L46) |

suite "Hardware Timing-Safety (PSTATE.DIT, CSDB, Volatile Wipe & ConstantTime.equal)" {

 |
| [47](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L47) |

    test "effects constant_time enables hardware ARMv8.4 PSTATE.DIT and restores cleanly on return" {

 |
| [48](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L48) |

        let inside_dit: bool = ConstantTime.check_dit_active()

 |
| [49](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L49) |

        let tok: u64 = ConstantTime.begin_timing_safe()

 |
| [50](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L50) |

        let manual_dit: bool = ConstantTime.is_dit_enabled()

 |
| [51](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L51) |

        ConstantTime.end_timing_safe(tok)

 |
| [52](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L52) |

        inside_dit && manual_dit

 |
| [53](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L53) |

    }

 |
| [54](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L54) | |
| [55](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L55) |

    test "ConstantTime.equal_bytes detects single-bit differences and ConstantTime.wipe zeroes memory" {

 |
| [56](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L56) |

        var a: Span<u8> = StackBuf.alloc(32)

 |
| [57](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L57) |

        var b: Span<u8> = StackBuf.alloc(32)

 |
| [58](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L58) |

        for i in 0..32 {

 |
| [59](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L59) |

            a[i] = (i as u8) ^ 0xA5

 |
| [60](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L60) |

            b[i] = (i as u8) ^ 0xA5

 |
| [61](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L61) |

        }

 |
| [62](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L62) |

        let eq1: bool = ConstantTime.equal_bytes(a, b)

 |
| [63](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L63) |

        b[31] = b[31] ^ 1

 |
| [64](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L64) |

        let eq2: bool = ConstantTime.equal_bytes(a, b)

 |
| [65](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L65) | |
| [66](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L66) |

        ConstantTime.wipe(mut a)

 |
| [67](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L67) |

        ConstantTime.wipe(mut b)

 |
| [68](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L68) |

        var wiped: bool = true

 |
| [69](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L69) |

        for i in 0..32 {

 |
| [70](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L70) |

            if a[i] != 0 || b[i] != 0 { wiped = false }

 |
| [71](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L71) |

        }

 |
| [72](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L72) |

        eq1 && !eq2 && wiped

 |
| [73](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L73) |

    }

 |
| [74](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L74) |

}

 |
| [75](https://g-cqd.github.io/al/fr/api/source/crypto-constant_time-al#L75) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
