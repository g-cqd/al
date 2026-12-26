/// E2E Regression & Codegen Proof Suite — `t729` First-Class 256-Bit `Simd8<f32>` (`<8 x float>`) & `Simd8<u32>` (`<8 x i32>`).
///
/// Exercises:
/// - `Simd8<f32>.{splat, make, load, store, lane, add, sub, mul, div, fma, sqrt, min, max, reduceAdd}` + `+`, `-`, `*`, `/`, unary `-`, `v[i]`
/// - `Simd8<u32>.{splat, make, load, store, lane, add, sub, mul, and, or, xor, shl, shr}` + `+%`, `-%`, `*%`, `&`, `|`, `^`, `~`, `<<`, `>>`, `v[i]`
/// - Exported 256-bit AVX2 YMM (`vaddps`/`vmulps`/`vfmadd213ps`/`vpaddd`) & RVV (`vfadd.vv`/`vadd.vv`) kernel functions.
proven mod al.compiler.tests.t_simd8_256bit

@export("al_simd8_f32_axpy")
pub fun simd8F32Axpy(_ a: Span<f32>, _ b: Span<f32>, _ c: Span<f32>, _ dst: inout Span<f32>) -> f32
spec { effects no_alloc, no_recursion } {
    if a.count < 8 || b.count < 8 || c.count < 8 || dst.count < 8 { return 0.0 }
    let va: Simd8<f32> = Simd8<f32>.load(a, 0)
    let vb: Simd8<f32> = Simd8<f32>.load(b, 0)
    let vc: Simd8<f32> = Simd8<f32>.load(c, 0)
    let fused: Simd8<f32> = va.fma(vb, vc)
    let scaled: Simd8<f32> = (fused + va) * vb
    scaled.store(&dst, 0)
    scaled.reduceAdd()
}

@export("al_simd8_u32_mix")
pub fun simd8U32Mix(_ a: Span<u32>, _ b: Span<u32>, _ dst: inout Span<u32>) -> u32
spec { effects no_alloc, no_recursion } {
    if a.count < 8 || b.count < 8 || dst.count < 8 { return 0 }
    let va: Simd8<u32> = Simd8<u32>.load(a, 0)
    let vb: Simd8<u32> = Simd8<u32>.load(b, 0)
    let sum: Simd8<u32> = (va +% vb) ^ (va << 1)
    sum.store(&dst, 0)
    sum[0] +% sum[7]
}

test "256-bit Simd8<f32> (<8 x float>) splat/make/load/store/methods/operators/subscripts" {
    var src = Span<f32>(stack: 8)
    var dst = Span<f32>(stack: 8)
    for i in 0..8 { src[i] = ((i +% 1) as f32) * ((i +% 1) as f32) }
    let loaded: Simd8<f32> = Simd8<f32>.load(src, 0)
    let roots: Simd8<f32> = loaded.sqrt()
    expect(roots[0] == 1.0 && roots[3] == 4.0 && roots[7] == 8.0)

    let m: Simd8<f32> = Simd8<f32>.make(1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0)
    let two: Simd8<f32> = Simd8<f32>.splat(2.0)
    let one: Simd8<f32> = Simd8<f32>.splat(1.0)
    let opSum: Simd8<f32> = m + two
    let opDiff: Simd8<f32> = opSum - one
    let opProd: Simd8<f32> = opDiff * two
    let opQuot: Simd8<f32> = opProd / two
    let opNeg: Simd8<f32> = -opQuot
    expect(opQuot[0] == 2.0 && opQuot[7] == 9.0 && opNeg[0] == -2.0 && opNeg[7] == -9.0)

    let mth: Simd8<f32> = m.add(two).sub(one).mul(two).div(two)
    expect(mth.lane(0) == 2.0 && mth.lane(7) == 9.0)

    let fm: Simd8<f32> = m.fma(two, one)
    expect(fm[0] == 3.0 && fm[7] == 17.0)
    let lo: Simd8<f32> = fm.min(Simd8<f32>.splat(10.0))
    let hi: Simd8<f32> = lo.max(Simd8<f32>.splat(5.0))
    expect(hi[0] == 5.0 && hi[2] == 7.0 && hi[7] == 10.0)
    hi.store(&dst, 0)
    expect(dst[0] == 5.0 && dst[7] == 10.0)
    // m.reduceAdd() = 1+2+3+4+5+6+7+8 = 36.0
    expect(m.reduceAdd() == 36.0)

    // Verify exported AXPY kernel
    var c = Span<f32>(stack: 8)
    for i in 0..8 { c[i] = 1.0 }
    let axTot: f32 = simd8F32Axpy(src, c, c, &dst)
    // dst[0] = (1*1+1 + 1)*1 = 3.0, dst[7] = (64*1+1 + 64)*1 = 129.0
    expect(dst[0] == 3.0 && dst[7] == 129.0 && axTot > 400.0)
}

test "256-bit Simd8<u32> (<8 x i32>) splat/make/load/store/methods/operators/subscripts" {
    var aBuf = Span<u32>(stack: 8)
    var bBuf = Span<u32>(stack: 8)
    var outBuf = Span<u32>(stack: 8)
    for i in 0..8 {
        aBuf[i] = (i +% 1) as u32
        bBuf[i] = 10
    }
    let va: Simd8<u32> = Simd8<u32>.load(aBuf, 0)
    let vb: Simd8<u32> = Simd8<u32>.splat(10)
    let vm: Simd8<u32> = Simd8<u32>.make(1, 2, 3, 4, 5, 6, 7, 8)
    expect(va[0] == 1 && va[7] == 8 && vm.lane(3) == 4)

    let opRes: Simd8<u32> = ((va +% vb) -% vm) *% Simd8<u32>.splat(3)
    expect(opRes[0] == 30 && opRes[7] == 30)

    let bits: Simd8<u32> = ((va & vb) | vm) ^ vb
    let inv: Simd8<u32> = ~bits
    expect((bits[0] ^ inv[0]) == 0xFFFF_FFFF && (bits[7] ^ inv[7]) == 0xFFFF_FFFF)

    let shL: Simd8<u32> = va << 2
    let shR: Simd8<u32> = shL >> 1
    expect(shL[0] == 4 && shL[7] == 32 && shR[0] == 2 && shR[7] == 16)

    let mth: Simd8<u32> = va.add(vb).sub(vm).mul(Simd8<u32>.splat(2)).shl(1).shr(1)
    let bMth: Simd8<u32> = va.and(vb).or(vm).xor(vb)
    expect(mth.lane(0) == 20 && mth.lane(7) == 20 && bMth.lane(0) == bits[0] && bMth.lane(7) == bits[7])

    mth.store(&outBuf, 0)
    expect(outBuf[0] == 20 && outBuf[7] == 20)

    let mixR: u32 = simd8U32Mix(aBuf, bBuf, &outBuf)
    // outBuf[0] = (1+10) ^ 2 = 11 ^ 2 = 9; outBuf[7] = (8+10) ^ 16 = 18 ^ 16 = 2 -> mixR = 11
    expect(outBuf[0] == 9 && outBuf[7] == 2 && mixR == 11)
}
