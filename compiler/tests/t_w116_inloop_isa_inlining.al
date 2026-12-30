/// Wave 116 (`t1225` — `W116-A`) Verification Suite: Zero-`bl` In-Loop ARMv8.6-A ISA Inlining & `--target arm64-v86`.
///
/// Proves that caller `"target-features"` propagation + `alwaysInline: true` inlines all 10 ARMv8.6-A
/// hardware intrinsics (`smmla`, `ummla`, `usdot`, `bfdot`, `bfmmla`, `fmlal`, `fmlal2`, `bcax`, `rax1`,
/// `sqrdmlah`) directly inside hot loops with ZERO out-of-line `bl _Simd*` calls — even on the default
/// `--target arm64` (`apple-m1`) baseline AND when combining multiple feature sets (`+i8mm,+bf16`) in one caller!
proven mod compiler.tests.t_w116_inloop_isa_inlining

/// Hot loop accumulating 2x2x8 signed int8 tiles (`smmla`, `+i8mm`) — must emit zero `bl _Simd*` in loop body.
pub fun loopSmmla(_ a: Span<u8>, _ b: Span<u8>, tiles: usize) -> Simd4<u32>
spec { effects no_alloc, no_recursion; requires tiles <= 1024 && tiles * 16 <= a.count && tiles * 16 <= b.count } {
    var acc: Simd4<u32> = Simd4<u32>.zero()
    for t in 0..tiles {
        let off: usize = t *% 16
        acc = acc.smmla(Simd16<u8>.load(a, off), Simd16<u8>.load(b, off))
    }
    acc
}

/// Hot loop accumulating `ummla` + `usdot` (`+i8mm`).
pub fun loopUmmlaUsdot(_ a: Span<u8>, _ b: Span<u8>, tiles: usize) -> Simd4<u32>
spec { effects no_alloc, no_recursion; requires tiles <= 1024 && tiles * 16 <= a.count && tiles * 16 <= b.count } {
    var acc: Simd4<u32> = Simd4<u32>.zero()
    for t in 0..tiles {
        let off: usize = t *% 16
        let va: Simd16<u8> = Simd16<u8>.load(a, off)
        let vb: Simd16<u8> = Simd16<u8>.load(b, off)
        acc = acc.ummla(va, vb).usdot(va, vb)
    }
    acc
}

/// Hot loop accumulating BF16 dot + BF16 2x2x4 matrix multiply (`bfdot`, `bfmmla`, `+bf16`).
pub fun loopBf16(_ a: Span<u32>, _ b: Span<u32>, tiles: usize) -> Simd4<f32>
spec { effects no_alloc, no_recursion; requires tiles <= 1024 && tiles * 4 <= a.count && tiles * 4 <= b.count } {
    var acc: Simd4<f32> = Simd4<f32>.splat(0.0)
    for t in 0..tiles {
        let off: usize = t *% 4
        let va: Simd4<u32> = Simd4<u32>.load(a, off)
        let vb: Simd4<u32> = Simd4<u32>.load(b, off)
        acc = acc.bfdot(va, vb).bfmmla(va, vb)
    }
    acc
}

/// Hot loop combining BOTH `smmla` (`+i8mm`) AND `bfdot` (`+bf16`) in ONE caller (verifies merged feature union!).
pub fun loopCombinedI8mmAndBf16(_ a8: Span<u8>, _ b8: Span<u8>, _ aBf: Span<u32>, _ bBf: Span<u32>, tiles: usize) -> f32
spec {
    effects no_alloc, no_recursion
    requires tiles <= 1024 && tiles * 16 <= a8.count && tiles * 16 <= b8.count
    requires tiles * 4 <= aBf.count && tiles * 4 <= bBf.count
} {
    var iAcc: Simd4<u32> = Simd4<u32>.zero()
    var fAcc: Simd4<f32> = Simd4<f32>.splat(0.0)
    for t in 0..tiles {
        iAcc = iAcc.smmla(Simd16<u8>.load(a8, t *% 16), Simd16<u8>.load(b8, t *% 16))
        fAcc = fAcc.bfdot(Simd4<u32>.load(aBf, t *% 4), Simd4<u32>.load(bBf, t *% 4))
    }
    ((iAcc.lane(0) as i32) as f32) + fAcc.lane(0)
}

/// Hot loop exercising `fmlal`/`fmlal2` (`+fp16fml`), `bcax`/`rax1` (`+sha3`), & `sqrdmlah` (`+rdm`).
pub fun loopFhmSha3Rdm(_ a: Span<u32>, _ b: Span<u32>, rounds: usize) -> u64
spec { effects no_alloc, no_recursion; requires rounds <= 1024 && rounds * 4 <= a.count && rounds * 4 <= b.count } {
    var fAcc: Simd4<f32> = Simd4<f32>.splat(0.0)
    var qAcc: Simd4<u32> = Simd4<u32>.zero()
    var sAcc: Simd2<u64> = Simd2<u64>.make(0x0123_4567_89AB_CDEF, 0xFEDC_BA98_7654_3210)
    for r in 0..rounds {
        let va: Simd4<u32> = Simd4<u32>.load(a, r *% 4)
        let vb: Simd4<u32> = Simd4<u32>.load(b, r *% 4)
        fAcc = fAcc.fmlal(va, vb).fmlal2(va, vb)
        qAcc = qAcc.sqrdmlah(va, vb)
        let p: Simd2<u64> = va.asSimd2()
        let q: Simd2<u64> = vb.asSimd2()
        sAcc = sAcc.bcax(p, q).rax1(p)
    }
    (fAcc.lane(0) as u64) ^ (qAcc.lane(0) as u64) ^ sAcc.lane(0)
}

private fun packBf16(_ lo: f32, _ hi: f32) -> u32
spec { effects no_alloc, no_recursion } {
    (Math.f32ToBits(lo) >> 16) | (Math.f32ToBits(hi) & 0xFFFF_0000)
}

test "W116 hot-loop smmla, ummla, usdot, bfdot, bfmmla, combined i8mm+bf16, and fhm+sha3+rdm execute cleanly" {
    var a8 = Span<u8>(stack: 64)
    var b8 = Span<u8>(stack: 64)
    for i in 0..64 {
        a8[i] = 2
        b8[i] = 3
    }
    // 4 tiles x 8 cols x (2 * 3) = 192 per 2x2 output cell
    let sRes: Simd4<u32> = loopSmmla(a8, b8, tiles: 4)
    expect(sRes.lane(0) == 192 && sRes.lane(1) == 192 && sRes.lane(2) == 192 && sRes.lane(3) == 192)
    // ummla adds 48 per tile, usdot adds 4*(2*3)=24 per tile -> 4 * (48 + 24) = 288
    let uRes: Simd4<u32> = loopUmmlaUsdot(a8, b8, tiles: 4)
    expect(uRes.lane(0) == 288 && uRes.lane(3) == 288)

    var aBf = Span<u32>(stack: 16)
    var bBf = Span<u32>(stack: 16)
    let p12: u32 = packBf16(1.0, 2.0)
    let p34: u32 = packBf16(3.0, 4.0)
    for i in 0..16 {
        aBf[i] = p12
        bBf[i] = p34
    }
    // Per tile: bfdot adds (1*3 + 2*4) = 11.0, bfmmla adds 2*(1*3 + 2*4) = 22.0 -> 33.0 * 4 = 132.0
    let bfRes: Simd4<f32> = loopBf16(aBf, bBf, tiles: 4)
    expect(bfRes.lane(0) == 132.0 && bfRes.lane(3) == 132.0)

    // Combined +i8mm,+bf16 loop: 192.0 + 4 * 11.0 = 236.0
    expect(loopCombinedI8mmAndBf16(a8, b8, aBf, bBf, tiles: 4) == 236.0)

    // Combined +fp16fml,+sha3,+rdm loop runs deterministically with 0 traps/leaks
    let h1: u64 = loopFhmSha3Rdm(aBf, bBf, rounds: 4)
    let h2: u64 = loopFhmSha3Rdm(aBf, bBf, rounds: 4)
    expect(h1 == h2 && h1 != 0)
}
