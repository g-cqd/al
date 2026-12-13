/// First-class portable 128-bit hardware SIMD vectors (`Simd2<u64>`, `Simd4<u32>`, `Simd4<f32>` FMA, `Simd16<u8>`) lowering to NEON, SHA3, AVX2, and WASM `v128`.
mod al.std.simd

/// Portable 128-bit hardware SIMD vector helpers (`Simd2<u64>`, `Simd4<u32>`, `Simd16<u8>`).
///
/// Lowers directly to native LLVM vectors:
///   - Apple Silicon: NEON (`UMULL.2D`, `ADD.2D`, `EXT.16B`, `ZIP1`/`ZIP2`) + ARMv8.2 SHA3 (`XAR`, `EOR3`)
///   - x86-64: SSE4 / AVX2 (`VPMULUDQ`, `VPADDD`, `VPXORD`)
///   - WebAssembly: `v128` SIMD
pub struct SimdOps {
    /// Vectorized `u64` XOR-accumulate over 2-lane `Simd2<u64>` pairs.
    pub fun xor_sum_u64(_ a: Span<u64>, _ b: Span<u64>) -> u64
    spec {
        requires a.len <= b.len && a.len <= 1_000_000_000
    } {
        var acc: Simd2<u64> = Simd2<u64>.zero()
        var i: usize = 0
        for i + 2 <= a.len limit a.len - i invariant i <= a.len {
            let va: Simd2<u64> = Simd2<u64>.load(a, at: i)
            let vb: Simd2<u64> = Simd2<u64>.load(b, at: i)
            acc = acc.eor3(va, vb)
            i += 2
        }
        acc.reduce_xor()
    }

    /// Vectorized 16-byte constant-time equality check using `Simd16<u8>`.
    pub fun equal_16(_ a: Span<u8>, _ b: Span<u8>) -> bool {
        let va: Simd16<u8> = Simd16<u8>.load(a, at: 0)
        let vb: Simd16<u8> = Simd16<u8>.load(b, at: 0)
        va.xor(vb).all_zero()
    }
}

suite "Hardware 128-bit SIMD Primitives (Simd2<u64>, Simd4<u32>, Simd16<u8>)" {
    test "Simd2<u64> executes blamka (UMULL.2D), xar (ARMv8.2 SHA3 XAR), eor3, shuffles & reductions" {
        let a: Simd2<u64> = Simd2<u64>.make(3, 5)
        let b: Simd2<u64> = Simd2<u64>.make(7, 11)
        let bm: Simd2<u64> = a.blamka(b)
        // blamka(3, 7) = 3 + 7 + 2*21 = 52; blamka(5, 11) = 5 + 11 + 2*55 = 126
        let xr: Simd2<u64> = a.xar(b, 32)
        let exp0: u64 = ((3 ^ 7) >> 32) | ((3 ^ 7) << 32)
        let sw: Simd2<u64> = a.swap()
        let bl: Simd2<u64> = a.blend_hl(b)
        let zl: Simd2<u64> = a.zip_lo(b)
        let zh: Simd2<u64> = a.zip_hi(b)
        bm.lane(0) == 52 && bm.lane(1) == 126
            && xr.lane(0) == exp0
            && sw.lane(0) == 5 && sw.lane(1) == 3
            && bl.lane(0) == 5 && bl.lane(1) == 7
            && zl.lane(0) == 3 && zl.lane(1) == 7
            && zh.lane(0) == 5 && zh.lane(1) == 11
            && a.add(b).reduce_add() == 26
    }

    test "Simd4<u32> and Simd16<u8> execute arithmetic, masks, load/store & reductions" {
        var bytes_a: Span<u8> = StackBuf.alloc(16)
        var bytes_b: Span<u8> = StackBuf.alloc(16)
        for i in 0..16 { bytes_a[i] = (i as u8) + 1; bytes_b[i] = (i as u8) + 1 }
        let same: bool = SimdOps.equal_16(bytes_a, bytes_b)
        bytes_b[15] = 99
        let diff: bool = !SimdOps.equal_16(bytes_a, bytes_b)

        let v4a: Simd4<u32> = Simd4<u32>.make(10, 20, 30, 40)
        let v4b: Simd4<u32> = Simd4<u32>.splat(5)
        let v4sum: Simd4<u32> = v4a.add(v4b)
        var out4: Span<u32> = StackBuf.alloc_u32(4)
        v4sum.store(mut out4, at: 0)
        let reloaded: Simd4<u32> = Simd4<u32>.load(out4, at: 0)
        var u64_a: Span<u64> = StackBuf.alloc_u64(4)
        var u64_b: Span<u64> = StackBuf.alloc_u64(4)
        for i in 0..4 {
            u64_a[i] = (i as u64) +% 10
            u64_b[i] = (i as u64) +% 3
        }
        let xor_sum: u64 = SimdOps.xor_sum_u64(u64_a, u64_b)
        same && diff && xor_sum == ((10 ^ 3) ^ (11 ^ 4) ^ (12 ^ 5) ^ (13 ^ 6))
            && reloaded.reduce_add() == 120 && v4a.min(v4b).lane(0) == 5 && v4a.max(v4b).lane(3) == 40
    }

    test "Simd4<f32> executes hardware FMA (NEON fmla.4s), load/store & float reduce_add" {
        let a: Simd4<f32> = Simd4<f32>.make(1.0, 2.0, 3.0, 4.0)
        let b: Simd4<f32> = Simd4<f32>.splat(2.0)
        let c: Simd4<f32> = Simd4<f32>.splat(0.5)
        // fma: [2.5, 4.5, 6.5, 8.5] => sum = 22.0
        let fma_res: Simd4<f32> = a.fma(b, c)
        var buf: Span<f32> = StackBuf.alloc_f32(4)
        fma_res.store(mut buf, at: 0)
        let reloaded: Simd4<f32> = Simd4<f32>.load(buf, at: 0)
        reloaded.lane(0) == 2.5 && reloaded.lane(3) == 8.5 && reloaded.reduce_add() == 22.0
    }
}
