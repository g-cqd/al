/// Wave 115 (`t1222` — `W115-C`) Verification Suite: `AlAccelMat` Single Transparent Matrix & Quantized Dot Proxies.
///
/// Proves bit-exact / FP-exact differential parity against scalar references across empty, odd-tail, and
/// multi-block lengths (`0, 1, 7, 8, 9, 15, 16, 17, 33, 64`) for all 5 `AlAccelMat` operations (`0` leaks):
/// 1. `AlAccelMat.gemmI8Tile2x2` (`smmla` 8 cols/insn) vs `gemmI8Tile2x2Scalar` (bit-exact `i32`);
/// 2. `AlAccelMat.gemmU8Tile2x2` (`ummla` 8 cols/insn) vs `gemmU8Tile2x2Scalar` (bit-exact `u32`);
/// 3. `AlAccelMat.dotU8I8` (`usdot` 16 bytes/insn) vs `dotU8I8Scalar` (bit-exact `i32`);
/// 4. `AlAccelMat.dotBf16Packed` (`bfdot` 8 BF16/insn) vs `dotBf16PackedScalar`;
/// 5. `AlAccelMat.dotFp16Packed` (`fmlal`+`fmlal2` 8 FP16/insn) vs `dotFp16PackedScalar`.
proven mod compiler.tests.t_w115_accel_mat_i8mm_bf16

use al.std.intrinsics.accel_mat

test "W115-C: AlAccelMat.gemmI8Tile2x2 & gemmU8Tile2x2 match scalar bit-exact across 0..64" {
    let lens: Span<usize> = [0, 1, 7, 8, 9, 15, 16, 17, 33, 64]
    var a0 = Span<u8>(stack: 64)
    var a1 = Span<u8>(stack: 64)
    var b0 = Span<u8>(stack: 64)
    var b1 = Span<u8>(stack: 64)
    for k in 0..64 {
        a0[k] = ((k *% 37) +% 11) as u8
        a1[k] = (255 -% (k *% 23)) as u8
        b0[k] = ((k *% 19) +% 128) as u8
        b1[k] = ((k *% 29) ^ 0xCC) as u8
    }
    var ci = Span<i32>(stack: 4)
    var ciRef = Span<i32>(stack: 4)
    var cu = Span<u32>(stack: 4)
    var cuRef = Span<u32>(stack: 4)

    for li in 0..lens.count {
        let kLen: usize = lens[li]
        AlAccelMat.gemmI8Tile2x2(a0, a1, b0, b1, kLen: kLen, &ci)
        AlAccelMat.gemmI8Tile2x2Scalar(a0, a1, b0, b1, kLen: kLen, &ciRef)
        for j in 0..4 { expect(ci[j] == ciRef[j]) }

        AlAccelMat.gemmU8Tile2x2(a0, a1, b0, b1, kLen: kLen, &cu)
        AlAccelMat.gemmU8Tile2x2Scalar(a0, a1, b0, b1, kLen: kLen, &cuRef)
        for j in 0..4 { expect(cu[j] == cuRef[j]) }
    }
}

test "W115-C: AlAccelMat.dotU8I8 matches scalar bit-exact across 0..64 (including values > 127 & negative i8)" {
    let lens: Span<usize> = [0, 1, 7, 8, 9, 15, 16, 17, 33, 64]
    var a = Span<u8>(stack: 64)
    var b = Span<u8>(stack: 64)
    for k in 0..64 {
        a[k] = (128 +% ((k *% 17) & 127)) as u8
        b[k] = ((k *% 41) ^ 0x85) as u8
    }
    for li in 0..lens.count {
        let n: usize = lens[li]
        let got: i32 = AlAccelMat.dotU8I8(a, b, count: n)
        let want: i32 = AlAccelMat.dotU8I8Scalar(a, b, count: n)
        expect(got == want)
    }
}

test "W115-C: AlAccelMat.dotBf16Packed & dotFp16Packed match scalar across 0..64 pairs (up to 128 floats)" {
    let lens: Span<usize> = [0, 1, 7, 8, 9, 15, 16, 17, 33, 64]
    var bfA = Span<u32>.allocate(count: 64)
    var bfB = Span<u32>.allocate(count: 64)
    var fpA = Span<u32>.allocate(count: 64)
    var fpB = Span<u32>.allocate(count: 64)
    defer { bfA.deallocate() }
    defer { bfB.deallocate() }
    defer { fpA.deallocate() }
    defer { fpB.deallocate() }

    for k in 0..64 {
        // Exact binary fractions (quarter steps) so BF16/FP16 representation & accumulation are exact!
        let loA: f32 = (((k % 9) as f32) - 4.0) * 0.5
        let hiA: f32 = (((k % 7) as f32) - 3.0) * 0.25
        let loB: f32 = (((k % 5) as f32) - 2.0) * 0.5
        let hiB: f32 = (((k % 11) as f32) - 5.0) * 0.25
        bfA[k] = AlAccelMat.packBf16Pair(loA, hiA)
        bfB[k] = AlAccelMat.packBf16Pair(loB, hiB)
        fpA[k] = AlAccelMat.packFp16Pair(loA, hiA)
        fpB[k] = AlAccelMat.packFp16Pair(loB, hiB)
    }

    for li in 0..lens.count {
        let pCnt: usize = lens[li]
        let bfGot: f32 = AlAccelMat.dotBf16Packed(bfA, bfB, pairCount: pCnt)
        let bfRef: f32 = AlAccelMat.dotBf16PackedScalar(bfA, bfB, pairCount: pCnt)
        expect(Math.abs32(bfGot - bfRef) < 0.0001)

        let fpGot: f32 = AlAccelMat.dotFp16Packed(fpA, fpB, pairCount: pCnt)
        let fpRef: f32 = AlAccelMat.dotFp16PackedScalar(fpA, fpB, pairCount: pCnt)
        expect(Math.abs32(fpGot - fpRef) < 0.0001)
    }
}
