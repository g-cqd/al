# simd/simd.al · Source · al

> Syntax-highlighted source code for al.std.simd (simd/simd.al) with line anchors.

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
3. simd/simd.al

SOURCE · al.std.simd

## simd/simd.al

[← Back to al.std.simd API](https://g-cqd.github.io/al/fr/api/al-std-simd) · [View on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al)

| [1](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L1) |

mod al.std.simd

 |
| [2](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L2) | |
| [3](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L3) |

/// Portable 128-bit hardware SIMD vector helpers (`Simd2<u64>`, `Simd4<u32>`, `Simd16<u8>`).

 |
| [4](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L4) |

///

 |
| [5](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L5) |

/// Lowers directly to native LLVM vectors:

 |
| [6](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L6) |

/// - Apple Silicon: NEON (`UMULL.2D`, `ADD.2D`, `EXT.16B`, `ZIP1`/`ZIP2`) + ARMv8.2 SHA3 (`XAR`, `EOR3`)

 |
| [7](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L7) |

/// - x86-64: SSE4 / AVX2 (`VPMULUDQ`, `VPADDD`, `VPXORD`)

 |
| [8](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L8) |

/// - WebAssembly: `v128` SIMD

 |
| [9](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L9) |

pub struct SimdOps {

 |
| [10](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L10) |

    /// Vectorized `u64` XOR-accumulate over 2-lane `Simd2<u64>` pairs.

 |
| [11](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L11) |

    pub fun xor_sum_u64(_ a: Span<u64>, _ b: Span<u64>) -> u64 {

 |
| [12](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L12) |

        var acc: Simd2<u64> = Simd2<u64>.zero()

 |
| [13](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L13) |

        var i: usize = 0

 |
| [14](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L14) |

        for i + 2 <= a.len limit a.len - i {

 |
| [15](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L15) |

            let va: Simd2<u64> = Simd2<u64>.load(a, at: i)

 |
| [16](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L16) |

            let vb: Simd2<u64> = Simd2<u64>.load(b, at: i)

 |
| [17](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L17) |

            acc = acc.eor3(va, vb)

 |
| [18](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L18) |

            i += 2

 |
| [19](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L19) |

        }

 |
| [20](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L20) |

        acc.reduce_xor()

 |
| [21](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L21) |

    }

 |
| [22](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L22) | |
| [23](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L23) |

    /// Vectorized 16-byte constant-time equality check using `Simd16<u8>`.

 |
| [24](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L24) |

    pub fun equal_16(_ a: Span<u8>, _ b: Span<u8>) -> bool {

 |
| [25](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L25) |

        let va: Simd16<u8> = Simd16<u8>.load(a, at: 0)

 |
| [26](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L26) |

        let vb: Simd16<u8> = Simd16<u8>.load(b, at: 0)

 |
| [27](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L27) |

        va.xor(vb).all_zero()

 |
| [28](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L28) |

    }

 |
| [29](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L29) |

}

 |
| [30](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L30) | |
| [31](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L31) |

suite "Hardware 128-bit SIMD Primitives (Simd2<u64>, Simd4<u32>, Simd16<u8>)" {

 |
| [32](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L32) |

    test "Simd2<u64> executes blamka (UMULL.2D), xar (ARMv8.2 SHA3 XAR), eor3, shuffles & reductions" {

 |
| [33](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L33) |

        let a: Simd2<u64> = Simd2<u64>.make(3, 5)

 |
| [34](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L34) |

        let b: Simd2<u64> = Simd2<u64>.make(7, 11)

 |
| [35](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L35) |

        let bm: Simd2<u64> = a.blamka(b)

 |
| [36](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L36) |

        // blamka(3, 7) = 3 + 7 + 2*21 = 52; blamka(5, 11) = 5 + 11 + 2*55 = 126

 |
| [37](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L37) |

        let xr: Simd2<u64> = a.xar(b, 32)

 |
| [38](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L38) |

        let exp0: u64 = ((3 ^ 7) >> 32) | ((3 ^ 7) << 32)

 |
| [39](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L39) |

        let sw: Simd2<u64> = a.swap()

 |
| [40](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L40) |

        let bl: Simd2<u64> = a.blend_hl(b)

 |
| [41](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L41) |

        let zl: Simd2<u64> = a.zip_lo(b)

 |
| [42](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L42) |

        let zh: Simd2<u64> = a.zip_hi(b)

 |
| [43](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L43) |

        bm.lane(0) == 52 && bm.lane(1) == 126

 |
| [44](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L44) |

            && xr.lane(0) == exp0

 |
| [45](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L45) |

            && sw.lane(0) == 5 && sw.lane(1) == 3

 |
| [46](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L46) |

            && bl.lane(0) == 5 && bl.lane(1) == 7

 |
| [47](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L47) |

            && zl.lane(0) == 3 && zl.lane(1) == 7

 |
| [48](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L48) |

            && zh.lane(0) == 5 && zh.lane(1) == 11

 |
| [49](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L49) |

            && a.add(b).reduce_add() == 26

 |
| [50](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L50) |

    }

 |
| [51](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L51) | |
| [52](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L52) |

    test "Simd4<u32> and Simd16<u8> execute arithmetic, masks, load/store & reductions" {

 |
| [53](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L53) |

        var bytes_a: Span<u8> = StackBuf.alloc(16)

 |
| [54](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L54) |

        var bytes_b: Span<u8> = StackBuf.alloc(16)

 |
| [55](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L55) |

        for i in 0..16 { bytes_a[i] = (i as u8) + 1; bytes_b[i] = (i as u8) + 1 }

 |
| [56](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L56) |

        let same: bool = SimdOps.equal_16(bytes_a, bytes_b)

 |
| [57](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L57) |

        bytes_b[15] = 99

 |
| [58](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L58) |

        let diff: bool = !SimdOps.equal_16(bytes_a, bytes_b)

 |
| [59](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L59) | |
| [60](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L60) |

        let v4a: Simd4<u32> = Simd4<u32>.make(10, 20, 30, 40)

 |
| [61](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L61) |

        let v4b: Simd4<u32> = Simd4<u32>.splat(5)

 |
| [62](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L62) |

        let v4sum: Simd4<u32> = v4a.add(v4b)

 |
| [63](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L63) |

        var out4: Span<u32> = StackBuf.alloc_u32(4)

 |
| [64](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L64) |

        v4sum.store(mut out4, at: 0)

 |
| [65](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L65) |

        let reloaded: Simd4<u32> = Simd4<u32>.load(out4, at: 0)

 |
| [66](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L66) |

        same && diff && reloaded.reduce_add() == 120 && v4a.min(v4b).lane(0) == 5 && v4a.max(v4b).lane(3) == 40

 |
| [67](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L67) |

    }

 |
| [68](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L68) | |
| [69](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L69) |

    test "Simd4<f32> executes hardware FMA (NEON fmla.4s), load/store & float reduce_add" {

 |
| [70](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L70) |

        let a: Simd4<f32> = Simd4<f32>.make(1.0, 2.0, 3.0, 4.0)

 |
| [71](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L71) |

        let b: Simd4<f32> = Simd4<f32>.splat(2.0)

 |
| [72](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L72) |

        let c: Simd4<f32> = Simd4<f32>.splat(0.5)

 |
| [73](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L73) |

        // fma: [2.5, 4.5, 6.5, 8.5] => sum = 22.0

 |
| [74](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L74) |

        let fma_res: Simd4<f32> = a.fma(b, c)

 |
| [75](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L75) |

        var buf: Span<f32> = StackBuf.alloc_f32(4)

 |
| [76](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L76) |

        fma_res.store(mut buf, at: 0)

 |
| [77](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L77) |

        let reloaded: Simd4<f32> = Simd4<f32>.load(buf, at: 0)

 |
| [78](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L78) |

        reloaded.lane(0) == 2.5 && reloaded.lane(3) == 8.5 && reloaded.reduce_add() == 22.0

 |
| [79](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L79) |

    }

 |
| [80](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L80) |

}

 |
| [81](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L81) | |

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
