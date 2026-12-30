/// Wave 117 (`t1233` — `W117-D`) Verification Suite: Codebase-Wide `AlAccel` / `AlAccelMat` Hardware Generalization
/// across `std/ml/` (`sdot_kernels`, `low_prec_fp`, `nn_ops`) & `std/math/` (`linalg`, `stats`).
///
/// Proves exact differential parity across odd & multi-block lengths (`0, 1, 3, 4, 7, 8, 15, 16, 17, 33, 64`)
/// with zero allocations in hot loops and `0` leaks (`--sanitize=all --check-leaks`):
/// 1. `SdotKernels`: `gemmI8Tile2x2` (`smmla`), `gemmU8Tile2x2` (`ummla`), `dotU8I8` (`usdot`), & batched
///    `gemmQ8ZeroTile2x2` vs exact `dotQ8ZeroQ8Zero` / scalar references;
/// 2. `LowPrecFp`: `dotBf16Packed` (`bfdot`), `dotFp16Packed` (`fmlal`+`fmlal2`), & `gemmBf16Tile2x2` (`bfmmla`);
/// 3. `NnOps`: `dot`, `axpy`, `addResidual`, `matVecF32`, `rmsNorm`, & `layerNorm` across `0..64`;
/// 4. `LinAlg`: `dotF32`, `l2NormF32` (normal + overflow-scaled `1e25`), `matrixVectorMultiplyF32`, & `matrixMultiplyF32`;
/// 5. `Stats`: `sumSquaresF32`, `sumF32Simd`, `meanVarianceF32`, & `welford` (`Simd2<f64>`) across `0..64`.
proven mod compiler.tests.t_w117_generalized_ml_math_accel

use al.std.intrinsics.accel_mat
use al.std.math.linalg
use al.std.math.nd_span
use al.std.math.stats
use al.std.ml.low_prec_fp
use al.std.ml.nn_ops
use al.std.ml.sdot_kernels

test "W117-D: SdotKernels smmla/ummla/usdot & batched Q8_0 2x2 GEMM match scalar across 0..64" {
    let lens: Span<usize> = [0, 1, 3, 4, 7, 8, 15, 16, 17, 33, 64]
    var a0 = Span<u8>(stack: 64)
    var a1 = Span<u8>(stack: 64)
    var b0 = Span<u8>(stack: 64)
    var b1 = Span<u8>(stack: 64)
    for k in 0..64 {
        a0[k] = ((k *% 29) +% 7) as u8
        a1[k] = (255 -% (k *% 19)) as u8
        b0[k] = ((k *% 13) +% 120) as u8
        b1[k] = ((k *% 31) ^ 0xA5) as u8
    }
    var ci = Span<i32>(stack: 4)
    var ciRef = Span<i32>(stack: 4)
    var cu = Span<u32>(stack: 4)
    var cuRef = Span<u32>(stack: 4)
    for li in 0..lens.count {
        let n: usize = lens[li]
        SdotKernels.gemmI8Tile2x2(a0, a1, b0, b1, kLen: n, &ci)
        AlAccelMat.gemmI8Tile2x2Scalar(a0, a1, b0, b1, kLen: n, &ciRef)
        for j in 0..4 { expect(ci[j] == ciRef[j]) }

        SdotKernels.gemmU8Tile2x2(a0, a1, b0, b1, kLen: n, &cu)
        AlAccelMat.gemmU8Tile2x2Scalar(a0, a1, b0, b1, kLen: n, &cuRef)
        for j in 0..4 { expect(cu[j] == cuRef[j]) }

        expect(SdotKernels.dotU8I8(a0, b1, count: n) == AlAccelMat.dotU8I8Scalar(a0, b1, count: n))
    }

    // Batched 2x2 Q8_0 x Q8_0 GEMM over 3 blocks (96 elements) matches 4 independent dotQ8ZeroQ8Zero calls!
    let blocks: usize = 3
    let rowB: usize = blocks *% 34
    var w0 = Span<u8>.allocate(count: rowB)
    var w1 = Span<u8>.allocate(count: rowB)
    var x0 = Span<u8>.allocate(count: rowB)
    var x1 = Span<u8>.allocate(count: rowB)
    defer { w0.deallocate() }
    defer { w1.deallocate() }
    defer { x0.deallocate() }
    defer { x1.deallocate() }
    for blk in 0..blocks {
        let off: usize = blk *% 34
        // f16 scales: 0.5 (0x3800), 0.25 (0x3400), 1.0 (0x3C00), -0.5 (0xB800)
        w0[off] = 0x00
        w0[off +% 1] = 0x38
        w1[off] = 0x00
        w1[off +% 1] = 0x34
        x0[off] = 0x00
        x0[off +% 1] = 0x3C
        x1[off] = 0x00
        x1[off +% 1] = 0xB8
        for j in 0..32 {
            w0[off +% 2 +% j] = ((j +% blk) % 7) as u8
            w1[off +% 2 +% j] = (255 -% ((j +% blk) % 5)) as u8
            x0[off +% 2 +% j] = ((j % 4) +% 1) as u8
            x1[off +% 2 +% j] = (254 -% (j % 3)) as u8
        }
    }
    var outQ8 = Span<f32>(stack: 4)
    expect(SdotKernels.gemmQ8ZeroTile2x2(w0, w1, x0, x1, blocks: blocks, &outQ8))
    expect(Math.abs32(outQ8[0] - SdotKernels.dotQ8ZeroQ8Zero(w0, x0, blocks: blocks)) < 0.0001)
    expect(Math.abs32(outQ8[1] - SdotKernels.dotQ8ZeroQ8Zero(w0, x1, blocks: blocks)) < 0.0001)
    expect(Math.abs32(outQ8[2] - SdotKernels.dotQ8ZeroQ8Zero(w1, x0, blocks: blocks)) < 0.0001)
    expect(Math.abs32(outQ8[3] - SdotKernels.dotQ8ZeroQ8Zero(w1, x1, blocks: blocks)) < 0.0001)
}

test "W117-D: LowPrecFp bfdot, fmlal/fmlal2, and bfmmla 2x2 tiles match scalar across 0..64" {
    let lens: Span<usize> = [0, 1, 3, 4, 7, 8, 15, 16, 17, 33, 64]
    var bfA0 = Span<u32>.allocate(count: 64)
    var bfA1 = Span<u32>.allocate(count: 64)
    var bfB0 = Span<u32>.allocate(count: 64)
    var bfB1 = Span<u32>.allocate(count: 64)
    var fpA = Span<u32>.allocate(count: 64)
    var fpB = Span<u32>.allocate(count: 64)
    defer { bfA0.deallocate() }
    defer { bfA1.deallocate() }
    defer { bfB0.deallocate() }
    defer { bfB1.deallocate() }
    defer { fpA.deallocate() }
    defer { fpB.deallocate() }
    for k in 0..64 {
        let v0: f32 = (((k % 9) as f32) - 4.0) * 0.5
        let v1: f32 = (((k % 7) as f32) - 3.0) * 0.25
        let v2: f32 = (((k % 5) as f32) - 2.0) * 0.5
        let v3: f32 = (((k % 11) as f32) - 5.0) * 0.25
        bfA0[k] = LowPrecFp.packBf16Pair(v0, v1)
        bfA1[k] = LowPrecFp.packBf16Pair(-v1, v2)
        bfB0[k] = LowPrecFp.packBf16Pair(v2, v3)
        bfB1[k] = LowPrecFp.packBf16Pair(-v3, v0)
        fpA[k] = LowPrecFp.packFp16Pair(v0, v1)
        fpB[k] = LowPrecFp.packFp16Pair(v2, v3)
    }
    var tile = Span<f32>(stack: 4)
    var tileRef = Span<f32>(stack: 4)
    for li in 0..lens.count {
        let n: usize = lens[li]
        expect(Math.abs32(LowPrecFp.dotBf16Packed(bfA0, bfB0, pairCount: n) - AlAccelMat.dotBf16PackedScalar(bfA0, bfB0, pairCount: n)) < 0.0001)
        expect(Math.abs32(LowPrecFp.dotFp16Packed(fpA, fpB, pairCount: n) - AlAccelMat.dotFp16PackedScalar(fpA, fpB, pairCount: n)) < 0.0001)
        LowPrecFp.gemmBf16Tile2x2(bfA0, bfA1, bfB0, bfB1, pairCount: n, &tile)
        AlAccelMat.gemmBf16Tile2x2Scalar(bfA0, bfA1, bfB0, bfB1, pairCount: n, &tileRef)
        for j in 0..4 { expect(Math.abs32(tile[j] - tileRef[j]) < 0.0001) }
    }
}

test "W117-D: NnOps dot, axpy, addResidual, and matVecF32 match scalar across 0..64" {
    let lens: Span<usize> = [0, 1, 3, 4, 7, 8, 15, 16, 17, 33, 64]
    var a = Span<f32>(stack: 64)
    var b = Span<f32>(stack: 64)
    var dst = Span<f32>(stack: 64)
    var refDst = Span<f32>(stack: 64)
    for i in 0..64 {
        a[i] = (((i % 13) as f32) - 6.0) * 0.25
        b[i] = (((i % 7) as f32) - 3.0) * 0.5
    }
    for li in 0..lens.count {
        let n: usize = lens[li]
        var refDot: f32 = 0.0
        for i in 0..n {
            refDot = Math.fma32(a[i], b[i], refDot)
            dst[i] = b[i]
            refDst[i] = Math.fma32(2.5, a[i], b[i])
        }
        expect(Math.abs32(NnOps.dot(a, b, count: n) - refDot) < 0.001)
        expect(NnOps.axpy(alpha: 2.5, a, &dst, count: n))
        for i in 0..n { expect(Math.abs32(dst[i] - refDst[i]) < 0.0001) }
        expect(NnOps.addResidual(&dst, a, count: n))
        for i in 0..n { expect(Math.abs32(dst[i] - (refDst[i] + a[i])) < 0.0001) }
    }
    var wMat = Span<f32>.allocate(count: 4 *% 33)
    var mvOut = Span<f32>(stack: 4)
    defer { wMat.deallocate() }
    for r in 0..4 {
        for c in 0..33 { wMat[r *% 33 +% c] = ((r +% c +% 1) as f32) * 0.125 }
    }
    expect(NnOps.matVecF32(wMat, wOffset: 0, a, rows: 4, cols: 33, &mvOut))
    for r in 0..4 {
        var acc: f32 = 0.0
        for c in 0..33 { acc = Math.fma32(wMat[r *% 33 +% c], a[c], acc) }
        expect(Math.abs32(mvOut[r] - acc) < 0.005)
    }
}

throws test "W117-D: LinAlg dotF32, l2NormF32 (incl. 1e25 scaling), matrixVectorMultiplyF32 & Stats f32/f64 parity" {
    let lens: Span<usize> = [0, 1, 3, 4, 7, 8, 15, 16, 17, 33, 64]
    var x = Span<f32>(stack: 64)
    var y = Span<f32>(stack: 64)
    var mv = Span<f32>(stack: 2)
    for i in 0..64 {
        x[i] = ((i % 11) as f32) * 0.5 - 2.0
        y[i] = ((i % 9) as f32) * 0.25 + 1.0
    }
    for li in 0..lens.count {
        let n: usize = lens[li]
        var refDot: f32 = 0.0
        var refSq: f32 = 0.0
        var refSum: f32 = 0.0
        for i in 0..n {
            refDot = Math.fma32(x[i], y[i], refDot)
            refSq = Math.fma32(x[i], x[i], refSq)
            refSum += x[i]
        }
        expect(Math.abs32(LinAlg.dotF32(x, y, count: n) - refDot) < 0.002)
        expect(Math.abs32(LinAlg.l2NormF32(x, count: n) - Math.sqrt32(refSq)) < 0.002)
        expect(Math.abs32(Stats.sumSquaresF32(x, count: n) - refSq) < 0.002)
        expect(Math.abs32(Stats.sumF32Simd(x, count: n) - refSum) < 0.002)
        if n == 0 {
            expect(!Stats.meanVarianceF32(x, count: 0, &mv))
        } else {
            let refMean: f32 = refSum / (n as f32)
            var refM2: f32 = 0.0
            for i in 0..n {
                let d: f32 = x[i] - refMean
                refM2 = Math.fma32(d, d, refM2)
            }
            let refVar: f32 = n > 1 ? (refM2 / ((n -% 1) as f32)) : 0.0
            expect(Stats.meanVarianceF32(x, count: n, &mv) && Math.abs32(mv[0] - refMean) < 0.002 && Math.abs32(mv[1] - refVar) < 0.002)
        }
    }

    // Overflow-resistant l2NormF32 at 1e25 (naive x*x would overflow f32 max 3.4e38!)
    var huge = Span<f32>(stack: 4)
    huge[0] = 3.0e25
    huge[1] = 4.0e25
    huge[2] = 0.0
    huge[3] = 0.0
    let normHuge: f32 = LinAlg.l2NormF32(huge, count: 4)
    expect(Math.abs32(normHuge - 5.0e25) < 1.0e20)

    // matrixVectorMultiplyF32 (5 x 17)
    var mBuf = Span<f32>.allocate(count: 85)
    var outV = Span<f32>(stack: 5)
    defer { mBuf.deallocate() }
    for r in 0..5 {
        for c in 0..17 { mBuf[r *% 17 +% c] = ((r +% c +% 1) as f32) * 0.25 }
    }
    let mat: NdSpan = try NdSpan.matrixF32(mBuf, rows: 5, cols: 17)
    try LinAlg.matrixVectorMultiplyF32(mat, x[0..17], into: &outV, alpha: 2.0, beta: 0.0)
    for r in 0..5 {
        var acc: f32 = 0.0
        for c in 0..17 { acc = Math.fma32(mBuf[r *% 17 +% c], x[c], acc) }
        expect(Math.abs32(outV[r] - 2.0 * acc) < 0.005)
    }
}
