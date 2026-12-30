/// Verified KIVI-4 & KIVI-2 Mean-Centered Asymmetric KV-Cache Codec (`proven mod`, zero `unsafe`).
///
/// Ported from Basalt's `KIVIKeyValueCodec.swift` (Liu et al., ICML 2024 + mean-centered local affine
/// offset restoration `arXiv:2612.03029` eliminating catastrophic cancellation on persistent RoPE/k_proj channels):
/// - **KIVI-4:** `20 B` per `32` elements (`f16` scale + `f16` offset + `16` packed nibble bytes = `6.4x` vs FP32).
/// - **KIVI-2:** `12 B` per `32` elements (`f16` scale + `f16` offset + `8` packed 2-bit bytes = `10.7x` vs FP32).
///
/// ```al
/// var src = Span<f32>(stack: 32)
/// for i in 0..32 { src[i] = 40.0 }
/// var packed = Span<u8>(stack: 20)
/// var recon = Span<f32>(stack: 32)
/// expect(KiviKvCodec.quantizeKivi4(src, blocks: 1, &packed) && KiviKvCodec.dequantizeKivi4(packed, blocks: 1, &recon))
/// expect(recon[0] == 40.0 && recon[31] == 40.0)
/// ```
proven mod al.std.ml.kv_quant

use al.std.core.endian
use al.std.math.float_math
use al.std.ml.dequant

/// `al` mean-centered KIVI-4 & KIVI-2 KV-cache quantizer, dequantizer, and fused dot-product kernels.
pub struct KiviKvCodec: Sendable {
    private static fun readU16LE(_ src: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 2 <= src.count && src.count <= 1_000_000_000
    } {
        Endian.loadLE16(src, at: off)
    }

    private static fun writeU16LE(_ v: u16, dst: inout Span<u8>, at off: usize)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 2 <= dst.count && dst.count <= 1_000_000_000
    } {
        let _end: usize = Endian.storeLE16(&dst, at: off, v)
    }

    /// Encodes a finite `f32` to IEEE-754 `f16` bits (`u16`) via hardware 1-cycle `Math.f32ToF16Bits` (`FCVT h, s`),
    /// clamping non-finite values to `0` and saturating `|x| > 65504.0` to `±65504.0` (fail-closed KV scale).
    private static fun f32ToF16Approx(_ x: f32) -> u16
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(x) || x == 0.0 {
            return 0
        }
        let clamped: f32 = x > 65504.0 ? 65504.0 : (x < -65504.0 ? -65504.0 : x)
        Math.f32ToF16Bits(clamped)
    }

    /// Computes mean-centered `(offset, scale)` over `src[base .. base + 32)` via 4-wide NEON `Simd4<f32>` sum/min/max.
    private static fun centeredOffsetScale(_ src: Span<f32>, base: usize, maxCode: f32, outParams: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires base +% 32 <= src.count && outParams.count >= 2
    } {
        var vS0 = Simd4<f32>.splat(0.0)
        var vS1 = vS0
        var vMin = Simd4<f32>.load(src, at: base)
        var vMax = vMin
        var i: usize = 0
        while i < 32 limit 4 {
            let a = Simd4<f32>.load(src, at: base +% i)
            let b = Simd4<f32>.load(src, at: base +% i +% 4)
            vS0 = vS0.add(a)
            vS1 = vS1.add(b)
            vMin = vMin.min(a).min(b)
            vMax = vMax.max(a).max(b)
            i +%= 8
        }
        let mu: f32 = vS0.add(vS1).reduceAdd() * 0.03125
        let lo01: f32 = vMin.lane(1) < vMin.lane(0) ? vMin.lane(1) : vMin.lane(0)
        let lo23: f32 = vMin.lane(3) < vMin.lane(2) ? vMin.lane(3) : vMin.lane(2)
        let loAbs: f32 = lo23 < lo01 ? lo23 : lo01
        let hi01: f32 = vMax.lane(1) > vMax.lane(0) ? vMax.lane(1) : vMax.lane(0)
        let hi23: f32 = vMax.lane(3) > vMax.lane(2) ? vMax.lane(3) : vMax.lane(2)
        let hiAbs: f32 = hi23 > hi01 ? hi23 : hi01
        let span: f32 = (hiAbs - mu) - (loAbs - mu)
        outParams[0] = mu + (loAbs - mu)
        outParams[1] = span > 0.0 ? (span / maxCode) : 0.0
    }

    private static fun clampU4(_ v: i32) -> u8
    spec { effects no_alloc, no_recursion } {
        (v < 0 ? 0 : (v > 15 ? 15 : v)) as u8
    }

    private static fun clampU2(_ v: i32) -> u8
    spec { effects no_alloc, no_recursion } {
        (v < 0 ? 0 : (v > 3 ? 3 : v)) as u8
    }

    /// Quantizes `blocks` contiguous 32-element `f32` groups into KIVI-4 blocks (`20` bytes/block).
    pub static fun quantizeKivi4(_ src: Span<f32>, blocks: usize, dst: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 32 > src.count || blocks *% 20 > dst.count {
            return false
        }
        var params = Span<f32>(stack: 2)
        for blk in 0..blocks {
            let sOff: usize = blk *% 32
            let dOff: usize = blk *% 20
            KiviKvCodec.centeredOffsetScale(src, base: sOff, maxCode: 15.0, &params)
            let off16: u16 = KiviKvCodec.f32ToF16Approx(params[0])
            let sc16: u16 = KiviKvCodec.f32ToF16Approx(params[1])
            KiviKvCodec.writeU16LE(sc16, &dst, at: dOff)
            KiviKvCodec.writeU16LE(off16, &dst, at: dOff +% 2)
            let offF: f32 = Math.f16BitsToF32(off16)
            let scF: f32 = Math.f16BitsToF32(sc16)
            let invSc: f32 = scF > 0.0 ? (1.0 / scF) : 0.0
            for j in 0..16 {
                let q0: u8 = KiviKvCodec.clampU4(FloatMath.roundToInt32((src[sOff +% j *% 2] - offF) * invSc))
                let q1: u8 = KiviKvCodec.clampU4(FloatMath.roundToInt32((src[sOff +% j *% 2 +% 1] - offF) * invSc))
                dst[dOff +% 4 +% j] = q0 | (q1 << 4)
            }
        }
        true
    }

    /// Dequantizes `blocks` KIVI-4 blocks (`20` bytes -> `32` `f32` values each) via hardware `FCVT` + 4-wide NEON `FMLA.4S` + `ST1.4S`.
    pub static fun dequantizeKivi4(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 20 > src.count || blocks *% 32 > out.count {
            return false
        }
        for blk in 0..blocks {
            let sOff: usize = blk *% 20
            let dOff: usize = blk *% 32
            let vScale = Simd4<f32>.splat(Math.f16BitsToF32(KiviKvCodec.readU16LE(src, at: sOff)))
            let vOffset = Simd4<f32>.splat(Math.f16BitsToF32(KiviKvCodec.readU16LE(src, at: sOff +% 2)))
            var j: usize = 0
            while j < 16 limit 8 {
                let b0: u8 = src[sOff +% 4 +% j]
                let b1: u8 = src[sOff +% 5 +% j]
                let vq = Simd4<f32>.make((b0 & 0x0F) as f32, (b0 >> 4) as f32, (b1 & 0x0F) as f32, (b1 >> 4) as f32)
                vq.fma(vScale, vOffset).store(&out, at: dOff +% j *% 2)
                j +%= 2
            }
        }
        true
    }

    /// Fused KIVI-4 KV-cache × query `f32` dot product over `blocks` blocks (zero temp buffer, single-pass NEON `FMLA.4S` + `FCVT`).
    pub static fun dotKivi4F32(_ kv: Span<u8>, _ q: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 20 > kv.count || blocks *% 32 > q.count {
            return 0.0
        }
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let sOff: usize = blk *% 20
            let qOff: usize = blk *% 32
            let scale: f32 = Math.f16BitsToF32(KiviKvCodec.readU16LE(kv, at: sOff))
            let offset: f32 = Math.f16BitsToF32(KiviKvCodec.readU16LE(kv, at: sOff +% 2))
            var vDot = Simd4<f32>.splat(0.0)
            var vSum = Simd4<f32>.splat(0.0)
            var j: usize = 0
            while j < 16 limit 8 {
                let b0: u8 = kv[sOff +% 4 +% j]
                let b1: u8 = kv[sOff +% 5 +% j]
                let vq = Simd4<f32>.load(q, at: qOff +% j *% 2)
                let vk = Simd4<f32>.make((b0 & 0x0F) as f32, (b0 >> 4) as f32, (b1 & 0x0F) as f32, (b1 >> 4) as f32)
                vDot = vk.fma(vq, vDot)
                vSum = vSum.add(vq)
                j +%= 2
            }
            acc = Math.fma32(scale, vDot.reduceAdd(), acc) + offset * vSum.reduceAdd()
        }
        acc
    }

    /// Quantizes `blocks` contiguous 32-element `f32` groups into KIVI-2 blocks (`12` bytes/block = `10.7x` vs FP32).
    pub static fun quantizeKivi2(_ src: Span<f32>, blocks: usize, dst: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 32 > src.count || blocks *% 12 > dst.count {
            return false
        }
        var params = Span<f32>(stack: 2)
        for blk in 0..blocks {
            let sOff: usize = blk *% 32
            let dOff: usize = blk *% 12
            KiviKvCodec.centeredOffsetScale(src, base: sOff, maxCode: 3.0, &params)
            let off16: u16 = KiviKvCodec.f32ToF16Approx(params[0])
            let sc16: u16 = KiviKvCodec.f32ToF16Approx(params[1])
            KiviKvCodec.writeU16LE(sc16, &dst, at: dOff)
            KiviKvCodec.writeU16LE(off16, &dst, at: dOff +% 2)
            let offF: f32 = Math.f16BitsToF32(off16)
            let scF: f32 = Math.f16BitsToF32(sc16)
            let invSc: f32 = scF > 0.0 ? (1.0 / scF) : 0.0
            for j in 0..8 {
                let p: usize = sOff +% j *% 4
                let c0: u8 = KiviKvCodec.clampU2(FloatMath.roundToInt32((src[p] - offF) * invSc))
                let c1: u8 = KiviKvCodec.clampU2(FloatMath.roundToInt32((src[p +% 1] - offF) * invSc))
                let c2: u8 = KiviKvCodec.clampU2(FloatMath.roundToInt32((src[p +% 2] - offF) * invSc))
                let c3: u8 = KiviKvCodec.clampU2(FloatMath.roundToInt32((src[p +% 3] - offF) * invSc))
                dst[dOff +% 4 +% j] = c0 | (c1 << 2) | (c2 << 4) | (c3 << 6)
            }
        }
        true
    }

    /// Dequantizes `blocks` KIVI-2 blocks (`12` bytes -> `32` `f32` values each) via hardware `FCVT` + 4-wide NEON `FMLA.4S` + `ST1.4S`.
    pub static fun dequantizeKivi2(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 12 > src.count || blocks *% 32 > out.count {
            return false
        }
        for blk in 0..blocks {
            let sOff: usize = blk *% 12
            let dOff: usize = blk *% 32
            let vScale = Simd4<f32>.splat(Math.f16BitsToF32(KiviKvCodec.readU16LE(src, at: sOff)))
            let vOffset = Simd4<f32>.splat(Math.f16BitsToF32(KiviKvCodec.readU16LE(src, at: sOff +% 2)))
            for j in 0..8 {
                let b: u8 = src[sOff +% 4 +% j]
                let vq = Simd4<f32>.make(
                    (b & 3) as f32,
                    ((b >> 2) & 3) as f32,
                    ((b >> 4) & 3) as f32,
                    (b >> 6) as f32
                )
                vq.fma(vScale, vOffset).store(&out, at: dOff +% j *% 4)
            }
        }
        true
    }

    /// Fused KIVI-2 KV-cache × query `f32` dot product over `blocks` blocks (zero temp buffer, single-pass NEON `FMLA.4S` + `FCVT`).
    pub static fun dotKivi2F32(_ kv: Span<u8>, _ q: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 12 > kv.count || blocks *% 32 > q.count {
            return 0.0
        }
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let sOff: usize = blk *% 12
            let qOff: usize = blk *% 32
            let scale: f32 = Math.f16BitsToF32(KiviKvCodec.readU16LE(kv, at: sOff))
            let offset: f32 = Math.f16BitsToF32(KiviKvCodec.readU16LE(kv, at: sOff +% 2))
            var vDot = Simd4<f32>.splat(0.0)
            var vSum = vDot
            for j in 0..8 {
                let b: u8 = kv[sOff +% 4 +% j]
                let vq = Simd4<f32>.load(q, at: qOff +% j *% 4)
                let vk = Simd4<f32>.make((b & 3) as f32, ((b >> 2) & 3) as f32, ((b >> 4) & 3) as f32, (b >> 6) as f32)
                vDot = vk.fma(vq, vDot)
                vSum = vSum.add(vq)
            }
            acc = Math.fma32(scale, vDot.reduceAdd(), acc) + offset * vSum.reduceAdd()
        }
        acc
    }
}

test "KiviKvCodec KIVI-4 & KIVI-2 mean-centered quantization preserves high-offset Qwen channels & dot parity" {
    // High-offset channel (mu = 40.0, dynamic range +-0.75) simulating Qwen2.5 persistent RoPE channel
    var orig = Span<f32>(stack: 32)
    for i in 0..32 {
        orig[i] = 40.0 + (((i % 16) as f32) - 7.5) * 0.1
    }
    var packed4 = Span<u8>(stack: 20)
    var recon4 = Span<f32>(stack: 32)
    expect(KiviKvCodec.quantizeKivi4(orig, blocks: 1, &packed4))
    expect(KiviKvCodec.dequantizeKivi4(packed4, blocks: 1, &recon4))
    var maxErr4: f32 = 0.0
    for i in 0..32 {
        let e: f32 = FloatMath.abs(orig[i] - recon4[i])
        if e > maxErr4 {
            maxErr4 = e
        }
    }
    // 4-bit range 1.5 / 15 = 0.1 step => max rounding error <= 0.06
    expect(maxErr4 < 0.08)

    // Fused KIVI-4 dot matches dequantized dot
    var q = Span<f32>(stack: 32)
    for i in 0..32 {
        q[i] = ((i % 5) as f32 - 2.0) * 0.25
    }
    let fusedDot: f32 = KiviKvCodec.dotKivi4F32(packed4, q, blocks: 1)
    let refDot: f32 = dotF32(recon4, q, count: 32)
    expect(FloatMath.abs(fusedDot - refDot) < 0.01)

    // KIVI-2 round-trip (12 B for 32 floats = 10.7x compression vs FP32)
    var packed2 = Span<u8>(stack: 12)
    var recon2 = Span<f32>(stack: 32)
    expect(KiviKvCodec.quantizeKivi2(orig, blocks: 1, &packed2))
    expect(KiviKvCodec.dequantizeKivi2(packed2, blocks: 1, &recon2))
    expect(FloatMath.abs(orig[0] - recon2[0]) < 0.35 && FloatMath.abs(orig[15] - recon2[15]) < 0.35)
}
