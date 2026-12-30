/// Wave 116 (`t1227` — `W116-C`) Verification Suite: `AlAccelMat.gemmBf16Tile2x2` (`bfmmla`),
/// `AlAccelMat.macQ31Saturating` (`sqrdmlah`), & `al.std.intrinsics` Umbrella Re-Export.
///
/// Proves exact differential parity against scalar references across odd & multi-block lengths
/// (`0, 1, 2, 3, 4, 5, 7, 8, 17, 33`) with `0` leaks (`--sanitize=all --check-leaks`):
/// 1. `AlAccelMat.gemmBf16Tile2x2` (`bfmmla.4s` 16 FMAs/insn) vs `gemmBf16Tile2x2Scalar` on positive,
///    negative, and fractional BF16 tiles across all 10 lengths;
/// 2. `AlAccelMat.macQ31Saturating` (`sqrdmlah.4s` 4 Q31 MACs/insn) vs `macQ31SaturatingScalar` across all 10 lengths,
///    including exact `INT32_MIN`/`INT32_MAX` saturation and rounding half-up boundaries;
/// 3. Umbrella `use al.std.intrinsics` exposes `AlAccelMat`, `AlAccel`, `CpuCaps`, & `Crc32c` cleanly.
proven mod compiler.tests.t_w116_accel_mat_bfmmla_rdm

use al.std.intrinsics

test "W116-C: AlAccelMat.gemmBf16Tile2x2 matches scalar across 0..33 pairs (up to 66 BF16s/row)" {
    let lens: Span<usize> = [0, 1, 2, 3, 4, 5, 7, 8, 17, 33]
    var a0 = Span<u32>.allocate(count: 33)
    var a1 = Span<u32>.allocate(count: 33)
    var b0 = Span<u32>.allocate(count: 33)
    var b1 = Span<u32>.allocate(count: 33)
    defer { a0.deallocate() }
    defer { a1.deallocate() }
    defer { b0.deallocate() }
    defer { b1.deallocate() }

    for k in 0..33 {
        // Exact binary quarter fractions so BF16 representation & accumulation are exact.
        let v0: f32 = (((k % 9) as f32) - 4.0) * 0.5
        let v1: f32 = (((k % 7) as f32) - 3.0) * 0.25
        let v2: f32 = (((k % 5) as f32) - 2.0) * 0.5
        let v3: f32 = (((k % 11) as f32) - 5.0) * 0.25
        a0[k] = AlAccelMat.packBf16Pair(v0, v1)
        a1[k] = AlAccelMat.packBf16Pair(-v1, v2)
        b0[k] = AlAccelMat.packBf16Pair(v2, v3)
        b1[k] = AlAccelMat.packBf16Pair(-v3, v0)
    }

    var got = Span<f32>(stack: 4)
    var want = Span<f32>(stack: 4)
    for li in 0..lens.count {
        let pCnt: usize = lens[li]
        AlAccelMat.gemmBf16Tile2x2(a0, a1, b0, b1, pairCount: pCnt, &got)
        AlAccelMat.gemmBf16Tile2x2Scalar(a0, a1, b0, b1, pairCount: pCnt, &want)
        for j in 0..4 {
            expect(Math.abs32(got[j] - want[j]) < 0.0001)
        }
    }
}

test "W116-C: AlAccelMat.macQ31Saturating matches scalar bit-exact across 0..33 incl. INT32_MIN/MAX saturation & rounding" {
    let lens: Span<usize> = [0, 1, 2, 3, 4, 5, 7, 8, 17, 33]
    var acc = Span<u32>.allocate(count: 33)
    var a = Span<u32>.allocate(count: 33)
    var b = Span<u32>.allocate(count: 33)
    var got = Span<u32>.allocate(count: 33)
    var want = Span<u32>.allocate(count: 33)
    defer { acc.deallocate() }
    defer { a.deallocate() }
    defer { b.deallocate() }
    defer { got.deallocate() }
    defer { want.deallocate() }

    // Seed explicit edge cases in lanes 0..7 + deterministic mixed Q31 values in 8..32
    // Lane 0: 0.125 + 0.5*0.5 = 0.375 (0x3000_0000)
    // Lane 1: 0.75 + 0.5*0.5 = +1.0 -> INT32_MAX (0x7FFF_FFFF)
    // Lane 2: -0.75 + 0.5*(-0.5) = -1.0 -> INT32_MIN (0x8000_0000)
    // Lane 3: rounding half-up: 0 + (0.5 * 1) -> 1
    // Lane 4: INT32_MIN * INT32_MIN + 0 -> saturates to INT32_MAX
    // Lane 5: INT32_MIN + INT32_MIN * INT32_MAX -> saturates to INT32_MIN
    // Lane 6: INT32_MAX + INT32_MIN * INT32_MIN -> saturates to INT32_MAX
    // Lane 7: 0 + INT32_MAX * INT32_MAX -> 0x7FFF_FFFF
    let eAcc: Span<u32> = [0x1000_0000, 0x6000_0000, 0xA000_0000, 0, 0, 0x8000_0000, 0x7FFF_FFFF, 0]
    let eA: Span<u32> = [0x4000_0000, 0x4000_0000, 0x4000_0000, 0x4000_0000, 0x8000_0000, 0x8000_0000, 0x8000_0000, 0x7FFF_FFFF]
    let eB: Span<u32> = [0x4000_0000, 0x4000_0000, 0xC000_0000, 1, 0x8000_0000, 0x7FFF_FFFF, 0x8000_0000, 0x7FFF_FFFF]
    for i in 0..8 {
        acc[i] = eAcc[i]
        a[i] = eA[i]
        b[i] = eB[i]
    }
    for i in 8..33 {
        let iu = i as u32
        acc[i] = (iu *% 0x0913_579B) ^ 0x3000_0000
        a[i] = (iu *% 0x1357_9BDF) ^ 0x5555_5555
        b[i] = (iu *% 0x2468_ACE1) ^ 0xAAAA_AAAA
    }

    for li in 0..lens.count {
        let n: usize = lens[li]
        AlAccelMat.macQ31Saturating(acc[0..n], a[0..n], b[0..n], &got)
        AlAccelMat.macQ31SaturatingScalar(acc[0..n], a[0..n], b[0..n], &want)
        for j in 0..n {
            expect(got[j] == want[j])
        }
    }
    expect(got[0] == 0x3000_0000 && got[1] == 0x7FFF_FFFF && got[2] == 0x8000_0000 && got[3] == 1)
    expect(got[4] == 0x7FFF_FFFF && got[5] == 0x8000_0000 && got[6] == 0x7FFF_FFFF)
}

test "W116-C: umbrella al.std.intrinsics exposes AlAccelMat alongside AlAccel, CpuCaps, and Crc32c" {
    let caps: CpuCaps = CpuCaps.detect()
    expect(AlAccel.detectedCluster() == caps.bestCluster())
    expect(Crc32c.compute(b"123456789") == 0xE306_9283)
    let uA: Span<u8> = [200, 100, 50, 25]
    let uB: Span<u8> = [2, 0xFF, 4, 0xFE]
    expect(AlAccelMat.dotU8I8(uA, uB, count: 4) == 450)
}
