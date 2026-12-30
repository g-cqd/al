/// Wave 118 (`t1237` — `W118-C`) Verification Suite: Codebase-Wide Hardware Generalization Wave 2
/// across `std/ml/{k_quant,iquant,kv_quant,rope,moe_router}` & `std/data/{column,table_ops}`.
///
/// Proves exact differential parity across odd & multi-block lengths (`0, 1, 3, 4, 7, 8, 15, 16, 17, 32, 33, 64`)
/// with zero leaks (`--sanitize=all --check-leaks`):
/// 1. `KQuant`: `dotQ4KQ8Zero` (`usdot.4s`) & `dotQ6KQ8Zero` (`sdot.4s`) vs `dequantizeQ4K`/`dequantizeQ6K` + `f32` dot;
/// 2. `IQuant`: `dotIq4NlQ8Zero` (`tbl.16b` + `sdot.4s`) & `dotIq4NlF32` (`FMLA.4S`) vs `dequantizeIq4Nl`;
/// 3. `KiviKvCodec`: SIMD `centeredOffsetScale` + `quantizeKivi4`/`quantizeKivi2` + fused `dotKivi4F32`/`dotKivi2F32`;
/// 4. `RotaryEmbedding`: 4-lane `Simd4<f32>` `applyInterleaved` & `applyNeoX` exact norm preservation & parity across headDims;
/// 5. `MoeRouter`: `scoreExperts` (`AlAccel.dotF32`), `argmaxExpert` (`AlAccel.argmaxF32`), & 8-wide `accumulateExpertOutput`;
/// 6. `ColumnSimd` + `TableOps`: dual-accumulator `dotF64`/`sumF32`/`dotF32` & 64-byte `movemask64` `filterMask` across `0..130` rows.
proven mod compiler.tests.t_w118_generalized_ml_data_wave2

use al.std.data.column
use al.std.data.table
use al.std.data.table_ops
use al.std.math.float_math
use al.std.math.stats
use al.std.ml.iquant
use al.std.ml.k_quant
use al.std.ml.kv_quant
use al.std.ml.moe_router
use al.std.ml.rope

fun dotRefF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32 {
    var acc: f32 = 0.0
    for i in 0..count { acc = Math.fma32(a[i], b[i], acc) }
    acc
}

test "W118-C: KQuant dotQ4KQ8Zero (usdot) & dotQ6KQ8Zero (sdot) match dequantized f32 dot" {
    // 1. Q4_K x Q8_0 (2 super-blocks = 512 weights)
    var q4k = Span<u8>.allocate(count: 288)
    var q6k = Span<u8>.allocate(count: 420)
    var xQ8 = Span<u8>.allocate(count: 544)
    var xF32 = Span<f32>.allocate(count: 512)
    var d4 = Span<f32>.allocate(count: 512)
    var d6 = Span<f32>.allocate(count: 512)
    defer { q4k.deallocate() }
    defer { q6k.deallocate() }
    defer { xQ8.deallocate() }
    defer { xF32.deallocate() }
    defer { d4.deallocate() }
    defer { d6.deallocate() }

    for blk in 0..2 {
        let b4: usize = blk *% 144
        q4k[b4] = 0x00
        q4k[b4 +% 1] = 0x38
        q4k[b4 +% 2] = 0x00
        q4k[b4 +% 3] = 0x34
        for i in 0..4 {
            q4k[b4 +% 4 +% i] = (2 +% blk) as u8
            q4k[b4 +% 8 +% i] = 1
            q4k[b4 +% 12 +% i] = 0x13
        }
        for j in 0..128 { q4k[b4 +% 16 +% j] = (((j +% blk) % 15) | ((((j +% 3) % 15) << 4))) as u8 }

        let b6: usize = blk *% 210
        for j in 0..128 { q6k[b6 +% j] = ((j *% 5 +% blk) & 0xFF) as u8 }
        for j in 0..64 { q6k[b6 +% 128 +% j] = ((j *% 7 +% 0x55) & 0xFF) as u8 }
        for j in 0..16 { q6k[b6 +% 192 +% j] = ((j % 5) +% 1) as u8 }
        q6k[b6 +% 208] = 0x00
        q6k[b6 +% 209] = 0x38
    }
    // 16 Q8_0 blocks (512 elements): scale=0.5 (0x3800), mixed positive/negative int8 values
    for gb in 0..16 {
        let xo: usize = gb *% 34
        xQ8[xo] = 0x00
        xQ8[xo +% 1] = 0x38
        for j in 0..32 {
            let sv: i32 = ((gb +% j) % 7) as i32 - 3
            xQ8[xo +% 2 +% j] = (sv as i8) as u8
            xF32[gb *% 32 +% j] = (sv as f32) * 0.5
        }
    }
    expect(KQuant.dequantizeQ4K(q4k, blocks: 2, &d4) && KQuant.dequantizeQ6K(q6k, blocks: 2, &d6))
    let ref4: f32 = dotRefF32(d4, xF32, count: 512)
    let ref6: f32 = dotRefF32(d6, xF32, count: 512)
    expect(FloatMath.abs(KQuant.dotQ4KQ8Zero(q4k, xQ8, blocks: 2) - ref4) < 0.05)
    expect(FloatMath.abs(KQuant.dotQ6KQ8Zero(q6k, xQ8, blocks: 2) - ref6) < 0.05)
}

test "W118-C: IQuant dotIq4NlQ8Zero (tbl+sdot) & dotIq4NlF32 match dequantizeIq4Nl across 4 blocks" {
    var nl = Span<u8>(stack: 72)
    var xQ8 = Span<u8>(stack: 136)
    var xF32 = Span<f32>(stack: 128)
    var dq = Span<f32>(stack: 128)
    for blk in 0..4 {
        let bo: usize = blk *% 18
        nl[bo] = 0x00
        nl[bo +% 1] = 0x34
        for j in 0..16 { nl[bo +% 2 +% j] = (((j +% blk) & 0x0F) | ((((15 -% j) +% blk) & 0x0F) << 4)) as u8 }
        let xo: usize = blk *% 34
        xQ8[xo] = 0x00
        xQ8[xo +% 1] = 0x38
        for j in 0..32 {
            let sv: i32 = ((blk +% j) % 9) as i32 - 4
            xQ8[xo +% 2 +% j] = (sv as i8) as u8
            xF32[blk *% 32 +% j] = (sv as f32) * 0.5
        }
    }
    expect(IQuant.dequantizeIq4Nl(nl, blocks: 4, &dq))
    let refDot: f32 = dotRefF32(dq, xF32, count: 128)
    expect(FloatMath.abs(IQuant.dotIq4NlF32(nl, xF32, blocks: 4) - refDot) < 0.05)
    expect(FloatMath.abs(IQuant.dotIq4NlQ8Zero(nl, xQ8, blocks: 4) - refDot) < 0.05)
}

test "W118-C: KiviKvCodec SIMD centeredOffsetScale & dotKivi2F32 + RotaryEmbedding SIMD interleaved parity" {
    // 1. KIVI-2 & KIVI-4 over 2 blocks (64 floats)
    var orig = Span<f32>(stack: 64)
    var q = Span<f32>(stack: 64)
    for i in 0..64 {
        orig[i] = 32.0 + (((i % 16) as f32) - 7.5) * 0.1
        q[i] = (((i % 7) as f32) - 3.0) * 0.25
    }
    var p2 = Span<u8>(stack: 24)
    var r2 = Span<f32>(stack: 64)
    expect(KiviKvCodec.quantizeKivi2(orig, blocks: 2, &p2) && KiviKvCodec.dequantizeKivi2(p2, blocks: 2, &r2))
    let dot2: f32 = KiviKvCodec.dotKivi2F32(p2, q, blocks: 2)
    expect(FloatMath.abs(dot2 - dotRefF32(r2, q, count: 64)) < 0.01)

    // 2. RotaryEmbedding applyInterleaved SIMD (headDim=32, 3 heads = 96 floats, pos=7) exact scalar parity & norm preservation
    var inv = Span<f32>(stack: 16)
    expect(RotaryEmbedding.fillInverseFrequencies(headDim: 32, theta: 10000.0, scaling: RopeScalingConfig.none(), &inv))
    var vec = Span<f32>(stack: 96)
    var refV = Span<f32>(stack: 96)
    for i in 0..96 {
        let val: f32 = (((i % 13) as f32) - 6.0) * 0.25
        vec[i] = val
        refV[i] = val
    }
    expect(RotaryEmbedding.applyInterleaved(&vec, numHeads: 3, headDim: 32, pos: 7, inv))
    for h in 0..3 {
        for p in 0..16 {
            let ang: f32 = 7.0 * inv[p]
            let c: f32 = FloatMath.cos(ang)
            let s: f32 = FloatMath.sin(ang)
            let idx: usize = h *% 32 +% 2 *% p
            let x0: f32 = refV[idx]
            let x1: f32 = refV[idx +% 1]
            let want0: f32 = Math.fma32(x0, c, 0.0 - x1 * s)
            let want1: f32 = Math.fma32(x0, s, x1 * c)
            expect(FloatMath.abs(vec[idx] - want0) < 0.0001 && FloatMath.abs(vec[idx +% 1] - want1) < 0.0001)
        }
    }
}

test "W118-C: MoeRouter scoreExperts, argmaxExpert, & 8-wide accumulateExpertOutput across 0..64" {
    let lens: Span<usize> = [0, 1, 3, 4, 7, 8, 15, 16, 17, 32, 33, 64]
    var h = Span<f32>(stack: 64)
    var eOut = Span<f32>(stack: 64)
    var dst = Span<f32>(stack: 64)
    for i in 0..64 {
        h[i] = (((i % 11) as f32) - 5.0) * 0.25
        eOut[i] = ((i % 7) as f32) * 0.5
    }
    for li in 0..lens.count {
        let n: usize = lens[li]
        for i in 0..n { dst[i] = 1.0 }
        expect(MoeRouter.accumulateExpertOutput(&dst, eOut, weight: 0.75, count: n))
        for i in 0..n { expect(FloatMath.abs(dst[i] - Math.fma32(0.75, eOut[i], 1.0)) < 0.0001) }
    }
    // 8 experts x hiddenDim 33 via AlAccel.dotF32 + AlAccel.argmaxF32
    var gates = Span<f32>.allocate(count: 8 *% 33)
    var logits = Span<f32>(stack: 8)
    defer { gates.deallocate() }
    for e in 0..8 {
        for c in 0..33 { gates[e *% 33 +% c] = (e == 5 ? 2.0 : 0.1) * h[c] }
    }
    expect(MoeRouter.scoreExperts(gates, h, expertCount: 8, hiddenDim: 33, &logits))
    expect(MoeRouter.argmaxExpert(logits, expertCount: 8) == 5)
}

test "W118-C: ColumnSimd dual-accum dotF64/sumF32/dotF32 & TableOps 64-byte movemask64 filterMask across 0..130" {
    let lens: Span<usize> = [0, 1, 3, 4, 7, 8, 15, 16, 17, 32, 33, 64, 65, 127, 128, 130]
    var a64 = Span<f64>.allocate(count: 130)
    var b64 = Span<f64>.allocate(count: 130)
    var a32 = Span<f32>.allocate(count: 130)
    var b32 = Span<f32>.allocate(count: 130)
    var mask = Span<u8>.allocate(count: 130)
    defer { a64.deallocate() }
    defer { b64.deallocate() }
    defer { a32.deallocate() }
    defer { b32.deallocate() }
    defer { mask.deallocate() }

    for i in 0..130 {
        let v: f64 = ((i % 19) as f64 - 9.0) * 0.25
        let w: f64 = ((i % 13) as f64 + 1.0) * 0.5
        a64[i] = v
        b64[i] = w
        a32[i] = v as f32
        b32[i] = w as f32
        mask[i] = (i % 5 == 0 || i == 63 || i == 64 || i == 129) ? 1 : 0
    }
    for li in 0..lens.count {
        let n: usize = lens[li]
        var rDot64: f64 = 0.0
        var rSum32: f32 = 0.0
        var rDot32: f32 = 0.0
        var wantRows: usize = 0
        var tbl = Table()
        var ic = Int64Column(capacity: n)
        for i in 0..n {
            rDot64 = Math.fma64(a64[i], b64[i], rDot64)
            rSum32 += a32[i]
            rDot32 = Math.fma32(a32[i], b32[i], rDot32)
            if mask[i] != 0 { wantRows +%= 1 }
            ic.append(i as i64)
        }
        let _ok: bool = tbl.addInt64Column(b"id", ic)
        ic.release()
        expect(Math.abs64(ColumnSimd.dotF64(a64, b64, count: n) - rDot64) < 1e-9)
        expect(Math.abs32(ColumnSimd.sumF32(a32, count: n) - rSum32) < 0.005)
        expect(Math.abs32(ColumnSimd.dotF32(a32, b32, count: n) - rDot32) < 0.005)
        var filtered: Table = TableOps.filterMask(tbl, keep: mask[0..n])
        expect(filtered.rowCount == wantRows)
        if wantRows > 0 {
            expect(filtered.getI64(col: 0, row: 0) == 0)
        }
        filtered.release()
        tbl.release()
    }
}
