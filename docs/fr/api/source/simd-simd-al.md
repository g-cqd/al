# simd/simd.al · Source · al

> Syntax-highlighted source code for al.std.simd (simd/simd.al) with line anchors and clickable API links.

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

First-class portable 128-bit hardware SIMD vectors (`Simd2<u64>`, `Simd4<u32>`, `Simd4<f32>` FMA, `Simd16<u8>`) lowering to NEON, SHA3, AVX2, and WASM `v128`.

[← Back to al.std.simd API](https://g-cqd.github.io/al/fr/api/al-std-simd) [View simd/simd.al on GitHub](https://github.com/g-cqd/al/blob/main/stdlib/simd/simd.al)

Jump to definition

[SimdOps :10](https://g-cqd.github.io/al/fr/api/source/simd-simd-al#L10)

1.

/// First-class portable 128-bit hardware SIMD vectors (`Simd2<u64>`, `Simd4<u32>`, `Simd4<f32>` FMA, `Simd16<u8>`) lowering to NEON, SHA3, AVX2, and WASM `v128`.

2.

mod al.std.simd

3.
4.

/// Portable 128-bit hardware SIMD vector helpers (`Simd2<u64>`, `Simd4<u32>`, `Simd16<u8>`).

5.

///

6.

/// Lowers directly to native LLVM vectors:

7.

/// - Apple Silicon: NEON (`UMULL.2D`, `ADD.2D`, `EXT.16B`, `ZIP1`/`ZIP2`) + ARMv8.2 SHA3 (`XAR`, `EOR3`)

8.

/// - x86-64: SSE4 / AVX2 (`VPMULUDQ`, `VPADDD`, `VPXORD`)

9.

/// - WebAssembly: `v128` SIMD

10.

pub struct SimdOps {

11.

    /// Vectorized `u64` XOR-accumulate over 2-lane `Simd2<u64>` pairs.

12.

    pub fun xor_sum_u64(_ a: Span<u64>, _ b: Span<u64>) -> u64 {

13.

        var acc: Simd2<u64> = Simd2<u64>.zero()

14.

        var i: usize = 0

15.

        for i + 2 <= a.len limit a.len - i {

16.

            let va: Simd2<u64> = Simd2<u64>.load(a, at: i)

17.

            let vb: Simd2<u64> = Simd2<u64>.load(b, at: i)

18.

            acc = acc.eor3(va, vb)

19.

            i += 2

20.

        }

21.

        acc.reduce_xor()

22.

    }

23.
24.

    /// Vectorized 16-byte constant-time equality check using `Simd16<u8>`.

25.

    pub fun equal_16(_ a: Span<u8>, _ b: Span<u8>) -> bool {

26.

        let va: Simd16<u8> = Simd16<u8>.load(a, at: 0)

27.

        let vb: Simd16<u8> = Simd16<u8>.load(b, at: 0)

28.

        va.xor(vb).all_zero()

29.

    }

30.

}

31.
32.

suite "Hardware 128-bit SIMD Primitives (Simd2<u64>, Simd4<u32>, Simd16<u8>)" {

33.

    test "Simd2<u64> executes blamka (UMULL.2D), xar (ARMv8.2 SHA3 XAR), eor3, shuffles & reductions" {

34.

        let a: Simd2<u64> = Simd2<u64>.make(3, 5)

35.

        let b: Simd2<u64> = Simd2<u64>.make(7, 11)

36.

        let bm: Simd2<u64> = a.blamka(b)

37.

        // blamka(3, 7) = 3 + 7 + 2*21 = 52; blamka(5, 11) = 5 + 11 + 2*55 = 126

38.

        let xr: Simd2<u64> = a.xar(b, 32)

39.

        let exp0: u64 = ((3 ^ 7) >> 32) | ((3 ^ 7) << 32)

40.

        let sw: Simd2<u64> = a.swap()

41.

        let bl: Simd2<u64> = a.blend_hl(b)

42.

        let zl: Simd2<u64> = a.zip_lo(b)

43.

        let zh: Simd2<u64> = a.zip_hi(b)

44.

        bm.lane(0) == 52 && bm.lane(1) == 126

45.

            && xr.lane(0) == exp0

46.

            && sw.lane(0) == 5 && sw.lane(1) == 3

47.

            && bl.lane(0) == 5 && bl.lane(1) == 7

48.

            && zl.lane(0) == 3 && zl.lane(1) == 7

49.

            && zh.lane(0) == 5 && zh.lane(1) == 11

50.

            && a.add(b).reduce_add() == 26

51.

    }

52.
53.

    test "Simd4<u32> and Simd16<u8> execute arithmetic, masks, load/store & reductions" {

54.

        var bytes_a: Span<u8> = StackBuf.alloc(16)

55.

        var bytes_b: Span<u8> = StackBuf.alloc(16)

56.

        for i in 0..16 { bytes_a[i] = (i as u8) + 1; bytes_b[i] = (i as u8) + 1 }

57.

        let same: bool = SimdOps.equal_16(bytes_a, bytes_b)

58.

        bytes_b[15] = 99

59.

        let diff: bool = !SimdOps.equal_16(bytes_a, bytes_b)

60.
61.

        let v4a: Simd4<u32> = Simd4<u32>.make(10, 20, 30, 40)

62.

        let v4b: Simd4<u32> = Simd4<u32>.splat(5)

63.

        let v4sum: Simd4<u32> = v4a.add(v4b)

64.

        var out4: Span<u32> = StackBuf.alloc_u32(4)

65.

        v4sum.store(mut out4, at: 0)

66.

        let reloaded: Simd4<u32> = Simd4<u32>.load(out4, at: 0)

67.

        same && diff && reloaded.reduce_add() == 120 && v4a.min(v4b).lane(0) == 5 && v4a.max(v4b).lane(3) == 40

68.

    }

69.
70.

    test "Simd4<f32> executes hardware FMA (NEON fmla.4s), load/store & float reduce_add" {

71.

        let a: Simd4<f32> = Simd4<f32>.make(1.0, 2.0, 3.0, 4.0)

72.

        let b: Simd4<f32> = Simd4<f32>.splat(2.0)

73.

        let c: Simd4<f32> = Simd4<f32>.splat(0.5)

74.

        // fma: [2.5, 4.5, 6.5, 8.5] => sum = 22.0

75.

        let fma_res: Simd4<f32> = a.fma(b, c)

76.

        var buf: Span<f32> = StackBuf.alloc_f32(4)

77.

        fma_res.store(mut buf, at: 0)

78.

        let reloaded: Simd4<f32> = Simd4<f32>.load(buf, at: 0)

79.

        reloaded.lane(0) == 2.5 && reloaded.lane(3) == 8.5 && reloaded.reduce_add() == 22.0

80.

    }

81.

}

82.

[al](https://g-cqd.github.io/al/fr/) [Guides](https://g-cqd.github.io/al/fr/guides) [API](https://g-cqd.github.io/al/fr/api) [Architecture](https://g-cqd.github.io/al/fr/architecture) [GitHub](https://github.com/g-cqd/al)

al · Built with Esperluette
