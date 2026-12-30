/// Verified Hardware ARM64 NEON `SDOT.4S` + `vqtbl1q` (`TBL.16B`) + `FCVT` FP16 GEMV Kernels (`proven mod`, zero `unsafe`).
///
/// Implements llama.cpp-grade integer-domain quantized inference kernels (`Q8_0 × Q8_0`, `Q4_0 × Q8_0`)
/// using in-register 16-lane nibble-LUT expansion (`Simd16<u8>.tbl` -> `TBL.16B` / `PSHUFB`) fused directly into
/// hardware ARM64 NEON `SDOT.4S` (`Simd4<u32>.sdot`, 16 signed int8 MACs/insn) + 1-cycle hardware `Math.f16BitsToF32` (`FCVT s, h`).
///
/// ```al
/// var q4 = Span<u8>(stack: 18)
/// q4[1] = 0x38
/// for j in 0..16 { q4[2 +% j] = 0xA9 }
/// var xQ8 = Span<u8>(stack: 34)
/// xQ8[1] = 0x3C
/// for j in 0..32 { xQ8[2 +% j] = 2 }
/// expect(SdotKernels.dotQ4ZeroQ8Zero(q4, xQ8, blocks: 1) == 48.0)
/// ```
proven mod al.std.ml.sdot_kernels

use al.std.core.endian
use al.std.intrinsics.accel_mat

/// Hardware ARM64 NEON `vqtbl1q` (`TBL.16B`) + `SDOT.4S` + `FCVT` FP16 quantized matrix-vector kernels.
pub struct SdotKernels: Sendable {
    private static fun readU16LE(_ src: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 2 <= src.count && src.count <= 1_000_000_000
    } {
        Endian.loadLE16(src, at: off)
    }

    /// Fused `Q8_0` × `Q8_0` integer dot product using hardware ARM64 NEON `SDOT.4S` + 1-cycle `FCVT s, h`.
    pub static fun dotQ8ZeroQ8Zero(_ a: Span<u8>, _ b: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 34 > a.count || blocks *% 34 > b.count {
            return 0.0
        }
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let off: usize = blk *% 34
            let da: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(a, at: off))
            let db: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(b, at: off))
            let sumI32 = Simd4<u32>.zero()
                .sdot(Simd16<u8>.load(a, at: off +% 2), Simd16<u8>.load(b, at: off +% 2))
                .sdot(Simd16<u8>.load(a, at: off +% 18), Simd16<u8>.load(b, at: off +% 18))
                .reduceAdd() as i32
            acc = Math.fma32(da * db, sumI32 as f32, acc)
        }
        acc
    }

    /// Fused `Q4_0` × `Q8_0` integer dot product using **in-register 16-lane `vqtbl1q` (`TBL.16B`)** nibble-to-i8 LUT
    /// + hardware ARM64 NEON **`SDOT.4S`** + 1-cycle **`FCVT s, h`** (`2` `tbl.16b` + `2` `sdot.4s` per 32 weights).
    pub static fun dotQ4ZeroQ8Zero(_ wQ4: Span<u8>, _ xQ8: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 18 > wQ4.count || blocks *% 34 > xQ8.count {
            return 0.0
        }
        let q4Lut: Simd16<u8> = Simd16<u8>.make(248, 249, 250, 251, 252, 253, 254, 255, 0, 1, 2, 3, 4, 5, 6, 7)
        let loMask: Simd16<u8> = Simd16<u8>.splat(0x0F)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let wOff: usize = blk *% 18
            let xOff: usize = blk *% 34
            let dw: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(wQ4, at: wOff))
            let dx: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(xQ8, at: xOff))
            let vp: Simd16<u8> = Simd16<u8>.load(wQ4, at: wOff +% 2)
            let sumI32 = Simd4<u32>.zero()
                .sdot(q4Lut.tbl(vp.and(loMask)), Simd16<u8>.load(xQ8, at: xOff +% 2))
                .sdot(q4Lut.tbl(vp.shr(4)), Simd16<u8>.load(xQ8, at: xOff +% 18))
                .reduceAdd() as i32
            acc = Math.fma32(dw * dx, sumI32 as f32, acc)
        }
        acc
    }

    /// Quantized `Q8_0` × `Q8_0` MatVec using hardware ARM64 NEON `SDOT.4S` + 1-cycle `FCVT s, h` (`rows` × `blocksPerRow * 32`).
    /// Pre-decodes activation block scales once and unrolls 4 blocks per inner step to saturate M-series NEON/FMA pipes.
    pub static fun matVecQ8ZeroSdot(
        _ weightsQ8: Span<u8>,
        wByteOffset: usize,
        _ xQ8: Span<u8>,
        rows: usize,
        blocksPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let rowBytes: usize = blocksPerRow *% 34
        if rows > out.count || rowBytes > xQ8.count || rows > 1_048_576 || blocksPerRow > 256 {
            return false
        }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weightsQ8.count || weightsQ8.count -% wByteOffset < totalBytes {
            return false
        }
        var xScales = Span<f32>(stack: 256)
        for blk in 0..blocksPerRow {
            xScales[blk] = Math.f16BitsToF32(SdotKernels.readU16LE(xQ8, at: blk *% 34))
        }
        for r in 0..rows {
            let rBase: usize = wByteOffset +% r *% rowBytes
            var acc0: f32 = 0.0
            var acc1: f32 = 0.0
            var acc2: f32 = 0.0
            var acc3: f32 = 0.0
            var blk: usize = 0
            while blk +% 4 <= blocksPerRow limit 64 {
                let w0: usize = rBase +% blk *% 34
                let w1: usize = w0 +% 34
                let w2: usize = w0 +% 68
                let w3: usize = w0 +% 102
                let x0: usize = blk *% 34
                let x1: usize = x0 +% 34
                let x2: usize = x0 +% 68
                let x3: usize = x0 +% 102
                let s0 = Simd4<u32>.zero()
                    .sdot(Simd16<u8>.load(weightsQ8, at: w0 +% 2), Simd16<u8>.load(xQ8, at: x0 +% 2))
                    .sdot(Simd16<u8>.load(weightsQ8, at: w0 +% 18), Simd16<u8>.load(xQ8, at: x0 +% 18))
                    .reduceAdd() as i32
                let s1 = Simd4<u32>.zero()
                    .sdot(Simd16<u8>.load(weightsQ8, at: w1 +% 2), Simd16<u8>.load(xQ8, at: x1 +% 2))
                    .sdot(Simd16<u8>.load(weightsQ8, at: w1 +% 18), Simd16<u8>.load(xQ8, at: x1 +% 18))
                    .reduceAdd() as i32
                let s2 = Simd4<u32>.zero()
                    .sdot(Simd16<u8>.load(weightsQ8, at: w2 +% 2), Simd16<u8>.load(xQ8, at: x2 +% 2))
                    .sdot(Simd16<u8>.load(weightsQ8, at: w2 +% 18), Simd16<u8>.load(xQ8, at: x2 +% 18))
                    .reduceAdd() as i32
                let s3 = Simd4<u32>.zero()
                    .sdot(Simd16<u8>.load(weightsQ8, at: w3 +% 2), Simd16<u8>.load(xQ8, at: x3 +% 2))
                    .sdot(Simd16<u8>.load(weightsQ8, at: w3 +% 18), Simd16<u8>.load(xQ8, at: x3 +% 18))
                    .reduceAdd() as i32
                let da0: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ8, at: w0))
                let da1: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ8, at: w1))
                let da2: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ8, at: w2))
                let da3: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ8, at: w3))
                acc0 = Math.fma32(da0 * xScales[blk], s0 as f32, acc0)
                acc1 = Math.fma32(da1 * xScales[blk +% 1], s1 as f32, acc1)
                acc2 = Math.fma32(da2 * xScales[blk +% 2], s2 as f32, acc2)
                acc3 = Math.fma32(da3 * xScales[blk +% 3], s3 as f32, acc3)
                blk +%= 4
            }
            var acc: f32 = (acc0 + acc1) + (acc2 + acc3)
            while blk < blocksPerRow limit 4 {
                let wOff: usize = rBase +% blk *% 34
                let xOff: usize = blk *% 34
                let da: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ8, at: wOff))
                let sumI32 = Simd4<u32>.zero()
                    .sdot(Simd16<u8>.load(weightsQ8, at: wOff +% 2), Simd16<u8>.load(xQ8, at: xOff +% 2))
                    .sdot(Simd16<u8>.load(weightsQ8, at: wOff +% 18), Simd16<u8>.load(xQ8, at: xOff +% 18))
                    .reduceAdd() as i32
                acc = Math.fma32(da * xScales[blk], sumI32 as f32, acc)
                blk +%= 1
            }
            out[r] = acc
        }
        true
    }

    /// Quantized `Q4_0` × `Q8_0` MatVec using **in-register `vqtbl1q` (`TBL.16B`) + ARM64 NEON `SDOT.4S` + `FCVT s, h`**
    /// (`rows` × `blocksPerRow * 32` weights). Pre-decodes activation block scales once and unrolls 4 blocks per step.
    pub static fun matVecQ4ZeroSdot(
        _ weightsQ4: Span<u8>,
        wByteOffset: usize,
        _ xQ8: Span<u8>,
        rows: usize,
        blocksPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let rowBytes: usize = blocksPerRow *% 18
        if rows > out.count || blocksPerRow *% 34 > xQ8.count || rows > 1_048_576 || blocksPerRow > 256 {
            return false
        }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weightsQ4.count || weightsQ4.count -% wByteOffset < totalBytes {
            return false
        }
        var xScales = Span<f32>(stack: 256)
        for blk in 0..blocksPerRow {
            xScales[blk] = Math.f16BitsToF32(SdotKernels.readU16LE(xQ8, at: blk *% 34))
        }
        let q4Lut: Simd16<u8> = Simd16<u8>.make(248, 249, 250, 251, 252, 253, 254, 255, 0, 1, 2, 3, 4, 5, 6, 7)
        let loMask: Simd16<u8> = Simd16<u8>.splat(0x0F)
        for r in 0..rows {
            let rBase: usize = wByteOffset +% r *% rowBytes
            var acc0: f32 = 0.0
            var acc1: f32 = 0.0
            var acc2: f32 = 0.0
            var acc3: f32 = 0.0
            var blk: usize = 0
            while blk +% 4 <= blocksPerRow limit 64 {
                let w0: usize = rBase +% blk *% 18
                let w1: usize = w0 +% 18
                let w2: usize = w0 +% 36
                let w3: usize = w0 +% 54
                let x0: usize = blk *% 34
                let x1: usize = x0 +% 34
                let x2: usize = x0 +% 68
                let x3: usize = x0 +% 102
                let vp0: Simd16<u8> = Simd16<u8>.load(weightsQ4, at: w0 +% 2)
                let vp1: Simd16<u8> = Simd16<u8>.load(weightsQ4, at: w1 +% 2)
                let vp2: Simd16<u8> = Simd16<u8>.load(weightsQ4, at: w2 +% 2)
                let vp3: Simd16<u8> = Simd16<u8>.load(weightsQ4, at: w3 +% 2)
                let s0 = Simd4<u32>.zero()
                    .sdot(q4Lut.tbl(vp0.and(loMask)), Simd16<u8>.load(xQ8, at: x0 +% 2))
                    .sdot(q4Lut.tbl(vp0.shr(4)), Simd16<u8>.load(xQ8, at: x0 +% 18))
                    .reduceAdd() as i32
                let s1 = Simd4<u32>.zero()
                    .sdot(q4Lut.tbl(vp1.and(loMask)), Simd16<u8>.load(xQ8, at: x1 +% 2))
                    .sdot(q4Lut.tbl(vp1.shr(4)), Simd16<u8>.load(xQ8, at: x1 +% 18))
                    .reduceAdd() as i32
                let s2 = Simd4<u32>.zero()
                    .sdot(q4Lut.tbl(vp2.and(loMask)), Simd16<u8>.load(xQ8, at: x2 +% 2))
                    .sdot(q4Lut.tbl(vp2.shr(4)), Simd16<u8>.load(xQ8, at: x2 +% 18))
                    .reduceAdd() as i32
                let s3 = Simd4<u32>.zero()
                    .sdot(q4Lut.tbl(vp3.and(loMask)), Simd16<u8>.load(xQ8, at: x3 +% 2))
                    .sdot(q4Lut.tbl(vp3.shr(4)), Simd16<u8>.load(xQ8, at: x3 +% 18))
                    .reduceAdd() as i32
                let dw0: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ4, at: w0))
                let dw1: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ4, at: w1))
                let dw2: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ4, at: w2))
                let dw3: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ4, at: w3))
                acc0 = Math.fma32(dw0 * xScales[blk], s0 as f32, acc0)
                acc1 = Math.fma32(dw1 * xScales[blk +% 1], s1 as f32, acc1)
                acc2 = Math.fma32(dw2 * xScales[blk +% 2], s2 as f32, acc2)
                acc3 = Math.fma32(dw3 * xScales[blk +% 3], s3 as f32, acc3)
                blk +%= 4
            }
            var acc: f32 = (acc0 + acc1) + (acc2 + acc3)
            while blk < blocksPerRow limit 4 {
                let wOff: usize = rBase +% blk *% 18
                let xOff: usize = blk *% 34
                let dw: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(weightsQ4, at: wOff))
                let vp: Simd16<u8> = Simd16<u8>.load(weightsQ4, at: wOff +% 2)
                let sumI32 = Simd4<u32>.zero()
                    .sdot(q4Lut.tbl(vp.and(loMask)), Simd16<u8>.load(xQ8, at: xOff +% 2))
                    .sdot(q4Lut.tbl(vp.shr(4)), Simd16<u8>.load(xQ8, at: xOff +% 18))
                    .reduceAdd() as i32
                acc = Math.fma32(dw * xScales[blk], sumI32 as f32, acc)
                blk +%= 1
            }
            out[r] = acc
        }
        true
    }

    /// Batched 2x2 signed int8 quantized GEMM micro-tile (`rows=2`, `cols=2`) delegating to `AlAccelMat.gemmI8Tile2x2`
    /// (`8` K-columns per single ARM64 `FEAT_I8MM` `smmla` instruction, zero allocations).
    pub static fun gemmI8Tile2x2(
        _ aRow0: Span<u8>, _ aRow1: Span<u8>, _ bRow0: Span<u8>, _ bRow1: Span<u8>,
        kLen: usize, outC: inout Span<i32>
    )
    spec {
        effects no_alloc, no_recursion
        requires kLen <= aRow0.count && kLen <= aRow1.count && kLen <= bRow0.count && kLen <= bRow1.count
        requires kLen <= 1_048_576 && outC.count >= 4
    } {
        AlAccelMat.gemmI8Tile2x2(aRow0, aRow1, bRow0, bRow1, kLen: kLen, &outC)
    }

    /// Batched 2x2 unsigned uint8 quantized GEMM micro-tile (`rows=2`, `cols=2`) delegating to `AlAccelMat.gemmU8Tile2x2`
    /// (`8` K-columns per single ARM64 `FEAT_I8MM` `ummla` instruction, zero allocations).
    pub static fun gemmU8Tile2x2(
        _ aRow0: Span<u8>, _ aRow1: Span<u8>, _ bRow0: Span<u8>, _ bRow1: Span<u8>,
        kLen: usize, outC: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires kLen <= aRow0.count && kLen <= aRow1.count && kLen <= bRow0.count && kLen <= bRow1.count
        requires kLen <= 1_048_576 && outC.count >= 4
    } {
        AlAccelMat.gemmU8Tile2x2(aRow0, aRow1, bRow0, bRow1, kLen: kLen, &outC)
    }

    /// Mixed unsigned-activation x signed-weight byte dot product delegating to `AlAccelMat.dotU8I8`
    /// (`16` bytes per single ARM64 `FEAT_I8MM` `usdot.4s` instruction, zero allocations).
    pub static fun dotU8I8(_ unsignedAct: Span<u8>, _ signedWeights: Span<u8>, count: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count <= unsignedAct.count && count <= signedWeights.count && count <= 1_048_576
    } {
        AlAccelMat.dotU8I8(unsignedAct, signedWeights, count: count)
    }

    /// Batched 2-row x 2-column `Q8_0` x `Q8_0` GEMM micro-tile using hardware `FEAT_I8MM` `smmla`
    /// (`32` K-elements = `4` `smmla` instructions per block, fused with 1-cycle `FCVT s, h` block scales).
    pub static fun gemmQ8ZeroTile2x2(
        _ wRow0: Span<u8>, _ wRow1: Span<u8>, _ xCol0: Span<u8>, _ xCol1: Span<u8>,
        blocks: usize, outC: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let rowBytes: usize = blocks *% 34
        if blocks > 1_048_576 || outC.count < 4 || rowBytes > wRow0.count || rowBytes > wRow1.count || rowBytes > xCol0.count || rowBytes > xCol1.count {
            return false
        }
        var c00: f32 = 0.0
        var c01: f32 = 0.0
        var c10: f32 = 0.0
        var c11: f32 = 0.0
        var tile = Span<i32>(stack: 4)
        for blk in 0..blocks {
            let off: usize = blk *% 34
            let dw0: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(wRow0, at: off))
            let dw1: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(wRow1, at: off))
            let dx0: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(xCol0, at: off))
            let dx1: f32 = Math.f16BitsToF32(SdotKernels.readU16LE(xCol1, at: off))
            let lo: usize = off +% 2
            let hi: usize = off +% 34
            AlAccelMat.gemmI8Tile2x2(wRow0[lo..hi], wRow1[lo..hi], xCol0[lo..hi], xCol1[lo..hi], kLen: 32, &tile)
            c00 = Math.fma32(dw0 * dx0, tile[0] as f32, c00)
            c01 = Math.fma32(dw0 * dx1, tile[1] as f32, c01)
            c10 = Math.fma32(dw1 * dx0, tile[2] as f32, c10)
            c11 = Math.fma32(dw1 * dx1, tile[3] as f32, c11)
        }
        outC[0] = c00
        outC[1] = c01
        outC[2] = c10
        outC[3] = c11
        true
    }
}

test "SdotKernels vqtbl1q + ARM64 NEON SDOT + FCVT Q4xQ8 and Q8xQ8 match exact analytical values" {
    var q4 = Span<u8>(stack: 18)
    q4[0] = 0x00
    q4[1] = 0x38
    for j in 0..16 {
        q4[2 +% j] = 0xA9
    }
    var q8 = Span<u8>(stack: 34)
    q8[0] = 0x00
    q8[1] = 0x34
    for j in 0..16 {
        q8[2 +% j] = 4
        q8[18 +% j] = 0xFE
    }
    var xQ8 = Span<u8>(stack: 34)
    xQ8[0] = 0x00
    xQ8[1] = 0x3C
    for j in 0..32 {
        xQ8[2 +% j] = 2
    }
    expect(SdotKernels.dotQ8ZeroQ8Zero(q8, xQ8, blocks: 1) == 16.0)
    expect(SdotKernels.dotQ4ZeroQ8Zero(q4, xQ8, blocks: 1) == 48.0)

    var out4 = Span<f32>(stack: 1)
    var out8 = Span<f32>(stack: 1)
    expect(SdotKernels.matVecQ4ZeroSdot(q4, wByteOffset: 0, xQ8, rows: 1, blocksPerRow: 1, &out4) && out4[0] == 48.0)
    expect(SdotKernels.matVecQ8ZeroSdot(q8, wByteOffset: 0, xQ8, rows: 1, blocksPerRow: 1, &out8) && out8[0] == 16.0)
}
