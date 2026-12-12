# crypto/argon2.al · Source · al

> Syntax-highlighted source code for al.std.crypto.argon2 (crypto/argon2.al) with line anchors.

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
3. crypto/argon2.al

SOURCE · al.std.crypto.argon2

## crypto/argon2.al

[← Back to al.std.crypto.argon2 API](https://g-cqd.github.io/al/fr/api/al-std-crypto-argon2) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/crypto/argon2.al)

| [1](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L1) |

mod al.std.crypto.argon2

 |
| [2](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L3) |

use al.std.crypto.blake2b

 |
| [4](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L4) |

use al.std.crypto.constant_time

 |
| [5](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L5) | |
| [6](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L6) |

/// RFC 9106 Argon2 variants (`d = 0`, `i = 1`, `id = 2`).

 |
| [7](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L7) |

pub enum Argon2Variant: u32 { case d = 0; case i = 1; case id = 2 }

 |
| [8](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L8) | |
| [9](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L9) |

/// Timing-safe NEON+SHA3 RFC 9106 Argon2 (`Argon2d`, `Argon2i`, `Argon2id`) in 100% pure `al`:

 |
| [10](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L10) |

/// - Imports `Blake2b` (`al.std.crypto.blake2b`) and `ConstantTime` (`al.std.crypto.constant_time`) via `use`

 |
| [11](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L11) |

/// - Hardware ARMv8.4 `PSTATE.DIT` + 128-bit `Simd2<u64>` (`UMULL.2D` + `XAR` + `EOR3` + `EXT.16B`)

 |
| [12](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L12) |

/// - Page-aligned `mmap`/`munmap` memory arena with volatile zeroing + constant-time `Argon2.verify`

 |
| [13](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L13) |

pub struct Argon2 {

 |
| [14](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L14) |

    /// RFC 9106 parameter validation (proven by FormalSAT).

 |
| [15](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L15) |

    pub fun valid_params(memory_kib: u32, passes: u32, lanes: u32, tag_len: u32) -> bool

 |
| [16](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L16) |

    spec {

 |
| [17](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L17) |

        ensures result == (lanes >= 1 && lanes < 0x01000000 && passes >= 1 && tag_len >= 4 && memory_kib >= 8 * lanes)

 |
| [18](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L18) |

    } {

 |
| [19](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L19) |

        lanes >= 1 && lanes < 0x01000000 && passes >= 1 && tag_len >= 4 && memory_kib >= 8 * lanes

 |
| [20](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L20) |

    }

 |
| [21](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L21) | |
| [22](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L22) |

    /// Computes RFC 9106 `lane_length = (memory_kib / (4 * lanes)) * 4` (proven multiple of 4).

 |
| [23](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L23) |

    pub fun lane_length(memory_kib: u32, lanes: u32) -> u32

 |
| [24](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L24) |

    spec {

 |
| [25](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L25) |

        requires lanes >= 1 && lanes <= 1024

 |
| [26](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L26) |

        requires memory_kib >= 8 * lanes

 |
| [27](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L27) |

        ensures (result & 3) == 0

 |
| [28](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L28) |

    } {

 |
| [29](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L29) |

        (memory_kib / (4 * lanes)) * 4

 |
| [30](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L30) |

    }

 |
| [31](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L31) | |
| [32](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L32) |

    /// RFC 9106 BlaMka multiply-add: `x + y + 2 * lo32(x) * lo32(y) (mod 2^64)`.

 |
| [33](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L33) |

    pub fun blamka(_ x: u64, _ y: u64) -> u64 {

 |
| [34](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L34) |

        x +% y +% (2 *% ((x & 0xFFFFFFFF) *% (y & 0xFFFFFFFF)))

 |
| [35](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L35) |

    }

 |
| [36](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L36) | |
| [37](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L37) |

    private fun permute_stripe(mut z: Span<u64>, base: usize, s: usize) {

 |
| [38](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L38) |

        var a0: Simd2<u64> = Simd2<u64>.load(z, at: base); var a1: Simd2<u64> = Simd2<u64>.load(z, at: base + s)

 |
| [39](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L39) |

        var b0: Simd2<u64> = Simd2<u64>.load(z, at: base + 2 * s); var b1: Simd2<u64> = Simd2<u64>.load(z, at: base + 3 * s)

 |
| [40](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L40) |

        var c0: Simd2<u64> = Simd2<u64>.load(z, at: base + 4 * s); var c1: Simd2<u64> = Simd2<u64>.load(z, at: base + 5 * s)

 |
| [41](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L41) |

        var d0: Simd2<u64> = Simd2<u64>.load(z, at: base + 6 * s); var d1: Simd2<u64> = Simd2<u64>.load(z, at: base + 7 * s)

 |
| [42](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L42) |

        for half in 0..2 {

 |
| [43](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L43) |

            a0 = a0.blamka(b0); a1 = a1.blamka(b1); d0 = d0.xar(a0, 32); d1 = d1.xar(a1, 32)

 |
| [44](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L44) |

            c0 = c0.blamka(d0); c1 = c1.blamka(d1); b0 = b0.xar(c0, 24); b1 = b1.xar(c1, 24)

 |
| [45](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L45) |

            a0 = a0.blamka(b0); a1 = a1.blamka(b1); d0 = d0.xar(a0, 16); d1 = d1.xar(a1, 16)

 |
| [46](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L46) |

            c0 = c0.blamka(d0); c1 = c1.blamka(d1); b0 = b0.xar(c0, 63); b1 = b1.xar(c1, 63)

 |
| [47](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L47) |

            let nb0: Simd2<u64> = half == 0 ? b0.blend_hl(b1) : b1.blend_hl(b0)

 |
| [48](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L48) |

            let nb1: Simd2<u64> = half == 0 ? b1.blend_hl(b0) : b0.blend_hl(b1)

 |
| [49](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L49) |

            let nd0: Simd2<u64> = half == 0 ? d1.blend_hl(d0) : d0.blend_hl(d1)

 |
| [50](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L50) |

            let nd1: Simd2<u64> = half == 0 ? d0.blend_hl(d1) : d1.blend_hl(d0)

 |
| [51](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L51) |

            let tc: Simd2<u64> = c0; c0 = c1; c1 = tc; b0 = nb0; b1 = nb1; d0 = nd0; d1 = nd1

 |
| [52](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L52) |

        }

 |
| [53](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L53) |

        a0.store(mut z, at: base); a1.store(mut z, at: base + s)

 |
| [54](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L54) |

        b0.store(mut z, at: base + 2 * s); b1.store(mut z, at: base + 3 * s)

 |
| [55](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L55) |

        c0.store(mut z, at: base + 4 * s); c1.store(mut z, at: base + 5 * s)

 |
| [56](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L56) |

        d0.store(mut z, at: base + 6 * s); d1.store(mut z, at: base + 7 * s)

 |
| [57](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L57) |

    }

 |
| [58](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L58) | |
| [59](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L59) |

    private fun permute_block(mut z: Span<u64>) {

 |
| [60](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L60) |

        for row in 0..8 { Argon2.permute_stripe(mut z, base: row * 16, s: 2) }

 |
| [61](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L61) |

        for col in 0..8 { Argon2.permute_stripe(mut z, base: col * 2, s: 16) }

 |
| [62](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L62) |

    }

 |
| [63](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L63) | |
| [64](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L64) |

    private fun compress_block_with_scratch(

 |
| [65](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L65) |

        mut mem: Span<u64>, dst_off: usize, prev_off: usize, ref_off: usize, with_xor: bool,

 |
| [66](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L66) |

        mut r: Span<u64>, mut z: Span<u64>

 |
| [67](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L67) |

    ) {

 |
| [68](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L68) |

        for k in 0..64 {

 |
| [69](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L69) |

            let o: usize = k * 2

 |
| [70](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L70) |

            let x: Simd2<u64> = Simd2<u64>.load(mem, at: prev_off + o).xor(Simd2<u64>.load(mem, at: ref_off + o))

 |
| [71](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L71) |

            x.store(mut r, at: o); x.store(mut z, at: o)

 |
| [72](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L72) |

        }

 |
| [73](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L73) |

        Argon2.permute_block(mut z)

 |
| [74](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L74) |

        if with_xor {

 |
| [75](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L75) |

            for k in 0..64 {

 |
| [76](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L76) |

                let o: usize = k * 2

 |
| [77](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L77) |

                Simd2<u64>.load(mem, at: dst_off + o)

 |
| [78](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L78) |

                    .eor3(Simd2<u64>.load(z, at: o), Simd2<u64>.load(r, at: o))

 |
| [79](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L79) |

                    .store(mut mem, at: dst_off + o)

 |
| [80](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L80) |

            }

 |
| [81](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L81) |

        } else {

 |
| [82](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L82) |

            for k in 0..64 {

 |
| [83](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L83) |

                let o: usize = k * 2

 |
| [84](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L84) |

                Simd2<u64>.load(z, at: o).xor(Simd2<u64>.load(r, at: o)).store(mut mem, at: dst_off + o)

 |
| [85](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L85) |

            }

 |
| [86](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L86) |

        }

 |
| [87](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L87) |

    }

 |
| [88](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L88) | |
| [89](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L89) |

    private fun compress_zero_block(mut dst: Span<u64>, _ src: Span<u64>) {

 |
| [90](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L90) |

        var z: Span<u64> = StackBuf.alloc_u64(128)

 |
| [91](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L91) |

        for k in 0..64 { Simd2<u64>.load(src, at: k * 2).store(mut z, at: k * 2) }

 |
| [92](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L92) |

        Argon2.permute_block(mut z)

 |
| [93](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L93) |

        for k in 0..64 { Simd2<u64>.load(z, at: k * 2).xor(Simd2<u64>.load(src, at: k * 2)).store(mut dst, at: k * 2) }

 |
| [94](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L94) |

        ConstantTime.wipe(mut z)

 |
| [95](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L95) |

    }

 |
| [96](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L96) | |
| [97](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L97) |

    private fun next_addresses(mut address: Span<u64>, mut input: Span<u64>, mut scratch: Span<u64>) {

 |
| [98](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L98) |

        input[6] = input[6] +% 1

 |
| [99](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L99) |

        Argon2.compress_zero_block(mut scratch, input)

 |
| [100](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L100) |

        Argon2.compress_zero_block(mut address, scratch)

 |
| [101](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L101) |

    }

 |
| [102](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L102) | |
| [103](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L103) |

    /// RFC 9106 §3.4.1.2 branchless reference column calculation.

 |
| [104](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L104) |

    pub fun reference_column(pass: u32, slice: u32, lane_len: u32, index: u32, pseudo_low: u32, same_lane: bool) -> u32 {

 |
| [105](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L105) |

        let seg: u32 = lane_len >> 2

 |
| [106](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L106) |

        let base: u32 = pass == 0 ? (slice *% seg) : (lane_len -% seg)

 |
| [107](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L107) |

        let area: u32 = same_lane ? (base +% index -% 1) : (index == 0 ? (base -% 1) : base)

 |
| [108](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L108) |

        let p64: u64 = pseudo_low as u64

 |
| [109](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L109) |

        let sq: u64 = (p64 *% p64) >> 32

 |
| [110](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L110) |

        let rel: u64 = (area as u64) -% 1 -% (((area as u64) *% sq) >> 32)

 |
| [111](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L111) |

        let start: u32 = (pass == 0 || slice == 3) ? 0 : ((slice +% 1) *% seg)

 |
| [112](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L112) |

        let col: u64 = (start as u64) +% rel

 |
| [113](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L113) |

        let wrapped: u64 = col >= (lane_len as u64) ? (col -% (lane_len as u64)) : col

 |
| [114](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L114) |

        wrapped as u32

 |
| [115](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L115) |

    }

 |
| [116](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L116) | |
| [117](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L117) |

    private fun init_address_state(

 |
| [118](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L118) |

        mut address: Span<u64>, mut input: Span<u64>, mut scratch: Span<u64>,

 |
| [119](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L119) |

        lanes: u32, lane_len: u32, passes: u32, variant: u32, pass: u32, slice: u32, lane: u32

 |
| [120](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L120) |

    ) {

 |
| [121](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L121) |

        for i in 0..128 { input[i] = 0 }

 |
| [122](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L122) |

        input[0] = pass as u64; input[1] = lane as u64; input[2] = slice as u64

 |
| [123](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L123) |

        input[3] = (lanes as u64) * (lane_len as u64); input[4] = passes as u64; input[5] = variant as u64

 |
| [124](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L124) |

        if pass == 0 && slice == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }

 |
| [125](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L125) |

    }

 |
| [126](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L126) | |
| [127](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L127) |

    private fun next_pseudo(

 |
| [128](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L128) |

        _ mem: Span<u64>, lane_base: usize, prev: u32, idx: u32, independent: bool,

 |
| [129](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L129) |

        mut address: Span<u64>, mut input: Span<u64>, mut scratch: Span<u64>

 |
| [130](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L130) |

    ) -> u64 {

 |
| [131](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L131) |

        if !independent { return mem[(lane_base + (prev as usize)) * 128] }

 |
| [132](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L132) |

        if (idx & 127) == 0 { Argon2.next_addresses(mut address, mut input, mut scratch) }

 |
| [133](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L133) |

        address[(idx & 127) as usize]

 |
| [134](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L134) |

    }

 |
| [135](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L135) | |
| [136](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L136) |

    private fun fill_segment(mut mem: Span<u64>, lanes: u32, lane_len: u32, passes: u32, variant: u32, pass: u32, slice: u32, lane: u32) {

 |
| [137](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L137) |

        let seg: u32 = lane_len >> 2

 |
| [138](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L138) |

        let indep: bool = variant == 1 || (variant == 2 && pass == 0 && slice < 2)

 |
| [139](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L139) |

        var address: Span<u64> = StackBuf.alloc_u64(128); var input: Span<u64> = StackBuf.alloc_u64(128); var scratch: Span<u64> = StackBuf.alloc_u64(128)

 |
| [140](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L140) |

        var r_buf: Span<u64> = StackBuf.alloc_u64(128); var z_buf: Span<u64> = StackBuf.alloc_u64(128)

 |
| [141](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L141) |

        if indep {

 |
| [142](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L142) |

            Argon2.init_address_state(

 |
| [143](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L143) |

                mut address, mut input, mut scratch,

 |
| [144](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L144) |

                lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass, slice: slice, lane: lane

 |
| [145](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L145) |

            )

 |
| [146](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L146) |

        }

 |
| [147](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L147) |

        let lane_base: usize = (lane as usize) * (lane_len as usize)

 |
| [148](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L148) |

        var idx: u32 = (pass == 0 && slice == 0) ? 2 : 0

 |
| [149](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L149) |

        for idx < seg limit seg - idx {

 |
| [150](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L150) |

            let col: u32 = slice *% seg +% idx

 |
| [151](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L151) |

            let prev: u32 = col == 0 ? (lane_len -% 1) : (col -% 1)

 |
| [152](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L152) |

            let pseudo: u64 = Argon2.next_pseudo(mem, lane_base: lane_base, prev: prev, idx: idx, independent: indep, mut address, mut input, mut scratch)

 |
| [153](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L153) |

            let ref_lane: u32 = (pass == 0 && slice == 0) ? lane : (((pseudo >> 32) as u32) % lanes)

 |
| [154](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L154) |

            let ref_col: u32 = Argon2.reference_column(pass: pass, slice: slice, lane_len: lane_len, index: idx, pseudo_low: (pseudo & 0xFFFFFFFF) as u32, same_lane: ref_lane == lane)

 |
| [155](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L155) |

            Argon2.compress_block_with_scratch(

 |
| [156](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L156) |

                mut mem, dst_off: (lane_base + (col as usize)) * 128, prev_off: (lane_base + (prev as usize)) * 128,

 |
| [157](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L157) |

                ref_off: ((ref_lane as usize) * (lane_len as usize) + (ref_col as usize)) * 128, with_xor: pass != 0,

 |
| [158](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L158) |

                mut r_buf, mut z_buf

 |
| [159](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L159) |

            )

 |
| [160](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L160) |

            idx += 1

 |
| [161](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L161) |

        }

 |
| [162](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L162) |

        ConstantTime.wipe(mut r_buf); ConstantTime.wipe(mut z_buf)

 |
| [163](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L163) |

        ConstantTime.wipe(mut address); ConstantTime.wipe(mut input); ConstantTime.wipe(mut scratch)

 |
| [164](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L164) |

    }

 |
| [165](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L165) | |
| [166](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L166) |

    private fun write_le32(mut buf: Span<u8>, at off: usize, _ v: u32) {

 |
| [167](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L167) |

        buf[off] = (v & 0xFF) as u8; buf[off + 1] = ((v >> 8) & 0xFF) as u8

 |
| [168](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L168) |

        buf[off + 2] = ((v >> 16) & 0xFF) as u8; buf[off + 3] = ((v >> 24) & 0xFF) as u8

 |
| [169](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L169) |

    }

 |
| [170](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L170) | |
| [171](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L171) |

    private fun variable_hash(_ input: Span<u8>, in_len: usize, mut out: Span<u8>, target_len: usize) {

 |
| [172](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L172) |

        var prefixed: Span<u8> = HeapBuf.alloc(in_len + 4)

 |
| [173](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L173) |

        Argon2.write_le32(mut prefixed, at: 0, target_len as u32)

 |
| [174](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L174) |

        for i in 0..in_len { prefixed[4 + i] = input[i] }

 |
| [175](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L175) |

        if target_len <= 64 {

 |
| [176](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L176) |

            Blake2b.hash(prefixed, byte_len: in_len + 4, mut out, digest_len: target_len)

 |
| [177](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L177) |

            ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed); return

 |
| [178](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L178) |

        }

 |
| [179](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L179) |

        var cur: Span<u8> = StackBuf.alloc(64); var nxt: Span<u8> = StackBuf.alloc(64)

 |
| [180](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L180) |

        Blake2b.hash(prefixed, byte_len: in_len + 4, mut cur, digest_len: 64)

 |
| [181](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L181) |

        ConstantTime.wipe(mut prefixed); HeapBuf.free(prefixed)

 |
| [182](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L182) |

        for i in 0..32 { out[i] = cur[i] }

 |
| [183](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L183) |

        var pos: usize = 32

 |
| [184](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L184) |

        for (target_len - pos) > 64 limit target_len - pos {

 |
| [185](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L185) |

            Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: 64)

 |
| [186](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L186) |

            for i in 0..32 { out[pos + i] = nxt[i] }

 |
| [187](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L187) |

            for i in 0..64 { cur[i] = nxt[i] }

 |
| [188](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L188) |

            pos += 32

 |
| [189](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L189) |

        }

 |
| [190](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L190) |

        let tail: usize = target_len - pos

 |
| [191](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L191) |

        Blake2b.hash(cur, byte_len: 64, mut nxt, digest_len: tail)

 |
| [192](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L192) |

        for i in 0..tail { out[pos + i] = nxt[i] }

 |
| [193](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L193) |

        ConstantTime.wipe(mut cur); ConstantTime.wipe(mut nxt)

 |
| [194](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L194) |

    }

 |
| [195](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L195) | |
| [196](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L196) |

    private fun initial_seed(

 |
| [197](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L197) |

        _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,

 |
| [198](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L198) |

        memory_kib: u32, passes: u32, lanes: u32, tag_len: u32, variant: u32, mut seed_out: Span<u8>

 |
| [199](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L199) |

    ) {

 |
| [200](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L200) |

        let total: usize = 40 + pwd.len + salt.len + secret.len + ad.len

 |
| [201](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L201) |

        var buf: Span<u8> = HeapBuf.alloc(total)

 |
| [202](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L202) |

        Argon2.write_le32(mut buf, at: 0, lanes); Argon2.write_le32(mut buf, at: 4, tag_len)

 |
| [203](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L203) |

        Argon2.write_le32(mut buf, at: 8, memory_kib); Argon2.write_le32(mut buf, at: 12, passes)

 |
| [204](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L204) |

        Argon2.write_le32(mut buf, at: 16, 0x13); Argon2.write_le32(mut buf, at: 20, variant)

 |
| [205](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L205) |

        var p: usize = 24

 |
| [206](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L206) |

        Argon2.write_le32(mut buf, at: p, pwd.len as u32); p += 4; for i in 0..pwd.len { buf[p + i] = pwd[i] }; p += pwd.len

 |
| [207](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L207) |

        Argon2.write_le32(mut buf, at: p, salt.len as u32); p += 4; for i in 0..salt.len { buf[p + i] = salt[i] }; p += salt.len

 |
| [208](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L208) |

        Argon2.write_le32(mut buf, at: p, secret.len as u32); p += 4; for i in 0..secret.len { buf[p + i] = secret[i] }; p += secret.len

 |
| [209](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L209) |

        Argon2.write_le32(mut buf, at: p, ad.len as u32); p += 4; for i in 0..ad.len { buf[p + i] = ad[i] }

 |
| [210](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L210) |

        Blake2b.hash(buf, byte_len: total, mut seed_out, digest_len: 64)

 |
| [211](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L211) |

        ConstantTime.wipe(mut buf); HeapBuf.free(buf)

 |
| [212](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L212) |

    }

 |
| [213](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L213) | |
| [214](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L214) |

    private fun seed_initial_blocks(mut mem: Span<u64>, _ seed: Span<u8>, lanes: u32, lane_len: u32) {

 |
| [215](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L215) |

        var inp: Span<u8> = StackBuf.alloc(72); var blk: Span<u8> = StackBuf.alloc(1024)

 |
| [216](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L216) |

        for i in 0..64 { inp[i] = seed[i] }

 |
| [217](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L217) |

        for lane in 0..(lanes as usize) {

 |
| [218](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L218) |

            for col in 0..2 {

 |
| [219](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L219) |

                Argon2.write_le32(mut inp, at: 64, col as u32); Argon2.write_le32(mut inp, at: 68, lane as u32)

 |
| [220](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L220) |

                Argon2.variable_hash(inp, in_len: 72, mut blk, target_len: 1024)

 |
| [221](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L221) |

                let base: usize = (lane * (lane_len as usize) + col) * 128

 |
| [222](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L222) |

                for w in 0..128 {

 |
| [223](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L223) |

                    var word: u64 = 0; for b in 0..8 { word = word | ((blk[w * 8 + b] as u64) << ((b as u64) * 8)) }

 |
| [224](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L224) |

                    mem[base + w] = word

 |
| [225](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L225) |

                }

 |
| [226](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L226) |

            }

 |
| [227](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L227) |

        }

 |
| [228](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L228) |

        ConstantTime.wipe(mut inp); ConstantTime.wipe(mut blk)

 |
| [229](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L229) |

    }

 |
| [230](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L230) | |
| [231](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L231) |

    private fun fill_slice(mut mem: Span<u64>, lanes: u32, lane_len: u32, passes: u32, variant: u32, pass: u32, slice: u32, workers: u32) {

 |
| [232](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L232) |

        if workers <= 1 {

 |
| [233](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L233) |

            for lane in 0..(lanes as usize) {

 |
| [234](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L234) |

                Argon2.fill_segment(mut mem, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass, slice: slice, lane: lane as u32)

 |
| [235](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L235) |

            }

 |
| [236](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L236) |

            return

 |
| [237](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L237) |

        }

 |
| [238](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L238) |

        TaskGroup<u64>.run(workers: workers) { wid in

 |
| [239](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L239) |

            let w_dit: u64 = ConstantTime.begin_timing_safe()

 |
| [240](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L240) |

            var ln: u32 = wid as u32

 |
| [241](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L241) |

            for ln < lanes limit lanes - ln {

 |
| [242](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L242) |

                Argon2.fill_segment(mut mem, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass, slice: slice, lane: ln)

 |
| [243](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L243) |

                ln += workers

 |
| [244](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L244) |

            }

 |
| [245](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L245) |

            ConstantTime.end_timing_safe(w_dit)

 |
| [246](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L246) |

        }

 |
| [247](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L247) |

    }

 |
| [248](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L248) | |
| [249](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L249) |

    private fun finalize_tag(_ mem: Span<u64>, lanes: u32, lane_len: u32, mut tag_out: Span<u8>) {

 |
| [250](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L250) |

        var last_bytes: Span<u8> = StackBuf.alloc(1024)

 |
| [251](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L251) |

        for i in 0..1024 { last_bytes[i] = 0 }

 |
| [252](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L252) |

        for lane in 0..(lanes as usize) {

 |
| [253](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L253) |

            let base: usize = (lane * (lane_len as usize) + (lane_len as usize) - 1) * 128

 |
| [254](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L254) |

            for w in 0..128 {

 |
| [255](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L255) |

                let word: u64 = mem[base + w]

 |
| [256](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L256) |

                for b in 0..8 { last_bytes[w * 8 + b] = last_bytes[w * 8 + b] ^ (((word >> ((b as u64) * 8)) & 0xFF) as u8) }

 |
| [257](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L257) |

            }

 |
| [258](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L258) |

        }

 |
| [259](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L259) |

        Argon2.variable_hash(last_bytes, in_len: 1024, mut tag_out, target_len: tag_out.len)

 |
| [260](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L260) |

        ConstantTime.wipe(mut last_bytes)

 |
| [261](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L261) |

    }

 |
| [262](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L262) | |
| [263](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L263) |

    /// Computes full RFC 9106 Argon2 (`variant`: 0=d, 1=i, 2=id) under hardware `PSTATE.DIT` + `mmap`/`munmap` + volatile wipe.

 |
| [264](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L264) |

    pub fun hash(

 |
| [265](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L265) |

        _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,

 |
| [266](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L266) |

        memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32, mut tag_out: Span<u8>

 |
| [267](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L267) |

    ) -> i32 {

 |
| [268](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L268) |

        if !Argon2.valid_params(memory_kib: memory_kib, passes: passes, lanes: lanes, tag_len: tag_out.len as u32) { return -1 }

 |
| [269](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L269) |

        let dit: u64 = ConstantTime.begin_timing_safe()

 |
| [270](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L270) |

        let lane_len: u32 = Argon2.lane_length(memory_kib: memory_kib, lanes: lanes)

 |
| [271](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L271) |

        let total_words: usize = (lanes as usize) * (lane_len as usize) * 128

 |
| [272](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L272) |

        var mem: Span<u64> = HeapBuf.mmap_u64(total_words); var seed: Span<u8> = StackBuf.alloc(64)

 |
| [273](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L273) |

        Argon2.initial_seed(pwd, salt, secret, ad, memory_kib: memory_kib, passes: passes, lanes: lanes, tag_len: tag_out.len as u32, variant: variant, mut seed)

 |
| [274](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L274) |

        Argon2.seed_initial_blocks(mut mem, seed, lanes: lanes, lane_len: lane_len); ConstantTime.wipe(mut seed)

 |
| [275](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L275) |

        let workers: u32 = threads < 1 ? 1 : (threads > lanes ? lanes : threads)

 |
| [276](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L276) |

        for pass in 0..(passes as usize) {

 |
| [277](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L277) |

            for slice in 0..4 {

 |
| [278](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L278) |

                Argon2.fill_slice(mut mem, lanes: lanes, lane_len: lane_len, passes: passes, variant: variant, pass: pass as u32, slice: slice as u32, workers: workers)

 |
| [279](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L279) |

            }

 |
| [280](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L280) |

        }

 |
| [281](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L281) |

        Argon2.finalize_tag(mem, lanes: lanes, lane_len: lane_len, mut tag_out)

 |
| [282](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L282) |

        HeapBuf.munmap_u64(mem); ConstantTime.end_timing_safe(dit)

 |
| [283](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L283) |

        0

 |
| [284](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L284) |

    }

 |
| [285](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L285) | |
| [286](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L286) |

    /// Constant-time password verification: derives tag under `PSTATE.DIT`, compares via `ConstantTime.equal_bytes`, wipes computed tag.

 |
| [287](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L287) |

    pub fun verify(

 |
| [288](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L288) |

        _ expected_tag: Span<u8>, _ pwd: Span<u8>, _ salt: Span<u8>, _ secret: Span<u8>, _ ad: Span<u8>,

 |
| [289](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L289) |

        memory_kib: u32, passes: u32, lanes: u32, variant: u32, threads: u32

 |
| [290](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L290) |

    ) -> bool {

 |
| [291](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L291) |

        var computed: Span<u8> = HeapBuf.alloc(expected_tag.len)

 |
| [292](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L292) |

        let rc: i32 = Argon2.hash(pwd, salt, secret, ad, memory_kib: memory_kib, passes: passes, lanes: lanes, variant: variant, threads: threads, mut computed)

 |
| [293](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L293) |

        let matches: bool = rc == 0 && ConstantTime.equal_bytes(computed, expected_tag)

 |
| [294](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L294) |

        ConstantTime.wipe(mut computed); HeapBuf.free(computed)

 |
| [295](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L295) |

        matches

 |
| [296](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L296) |

    }

 |
| [297](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L297) |

}

 |
| [298](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L298) | |
| [299](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L299) |

suite "Timing-Safe RFC 9106 Argon2 (use Blake2b + ConstantTime + NEON+SHA3)" {

 |
| [300](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L300) |

    test "Argon2id matches RFC 9106 vector (1T & 4T) and constant-time verify accepts exact / rejects 1-bit flip" {

 |
| [301](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L301) |

        var pwd: Span<u8> = StackBuf.alloc(32); var salt: Span<u8> = StackBuf.alloc(16)

 |
| [302](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L302) |

        var sec: Span<u8> = StackBuf.alloc(8); var ad: Span<u8> = StackBuf.alloc(12)

 |
| [303](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L303) |

        for i in 0..32 { pwd[i] = 1 }; for i in 0..16 { salt[i] = 2 }; for i in 0..8 { sec[i] = 3 }; for i in 0..12 { ad[i] = 4 }

 |
| [304](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L304) |

        var tag1: Span<u8> = StackBuf.alloc(32); var tag4: Span<u8> = StackBuf.alloc(32)

 |
| [305](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L305) |

        let rc1: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 1, mut tag1)

 |
| [306](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L306) |

        let rc4: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4, mut tag4)

 |
| [307](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L307) |

        let ok_ver: bool = Argon2.verify(tag1, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)

 |
| [308](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L308) |

        tag4[31] = tag4[31] ^ 1

 |
| [309](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L309) |

        let bad_ver: bool = Argon2.verify(tag4, pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 2, threads: 4)

 |
| [310](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L310) |

        rc1 == 0 && rc4 == 0 && ok_ver && !bad_ver && tag1[0] == 0x0D && tag1[1] == 0x64 && tag1[30] == 0xE6 && tag1[31] == 0x59

 |
| [311](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L311) |

    }

 |
| [312](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L312) | |
| [313](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L313) |

    test "Argon2d and Argon2i match official RFC 9106 section 5 test vectors bit-for-bit" {

 |
| [314](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L314) |

        var pwd: Span<u8> = StackBuf.alloc(32); var salt: Span<u8> = StackBuf.alloc(16)

 |
| [315](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L315) |

        var sec: Span<u8> = StackBuf.alloc(8); var ad: Span<u8> = StackBuf.alloc(12)

 |
| [316](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L316) |

        for i in 0..32 { pwd[i] = 1 }; for i in 0..16 { salt[i] = 2 }; for i in 0..8 { sec[i] = 3 }; for i in 0..12 { ad[i] = 4 }

 |
| [317](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L317) |

        var tag_d: Span<u8> = StackBuf.alloc(32); var tag_i: Span<u8> = StackBuf.alloc(32)

 |
| [318](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L318) |

        let rcd: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 0, threads: 2, mut tag_d)

 |
| [319](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L319) |

        let rci: i32 = Argon2.hash(pwd, salt, sec, ad, memory_kib: 32, passes: 3, lanes: 4, variant: 1, threads: 2, mut tag_i)

 |
| [320](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L320) |

        rcd == 0 && rci == 0 && tag_d[0] == 0x51 && tag_d[31] == 0xCB && tag_i[0] == 0xC8 && tag_i[31] == 0xE8

 |
| [321](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L321) |

    }

 |
| [322](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L322) |

}

 |
| [323](https://g-cqd.github.io/al/fr/api/source/crypto-argon2-al#L323) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
