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

use al.std.math.float_math
use al.std.ml.dequant
use al.std.ml.low_prec_fp

/// Pure-`al` mean-centered KIVI-4 & KIVI-2 KV-cache quantizer, dequantizer, and fused dot-product kernels.
pub struct KiviKvCodec: Sendable {
    private static fun readU16LE(_ src: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off +% 2 <= src.count
    } {
        (src[off] as u16) | ((src[off +% 1] as u16) << 8)
    }

    private static fun writeU16LE(_ v: u16, dst: inout Span<u8>, at off: usize)
    spec {
        effects no_alloc, no_recursion
        requires off +% 2 <= dst.count
    } {
        dst[off] = (v & 0xFF) as u8
        dst[off +% 1] = ((v >> 8) & 0xFF) as u8
    }

    private static fun encodeNormalF16(neg: u32, magIn: f32) -> u16
    spec { effects no_alloc, no_recursion } {
        var mag: f32 = magIn
        var exp: i32 = 15
        for mag >= 2.0 limit 20 {
            mag *= 0.5
            exp += 1
        }
        for mag < 1.0 limit 20 {
            mag *= 2.0
            exp -= 1
        }
        let m: i32 = FloatMath.roundToInt32((mag - 1.0) * 1024.0)
        if m >= 1024 {
            exp += 1
            return (neg | (((exp > 30 ? 30 : exp) as u32) << 10)) as u16
        }
        let frac: u32 = m < 0 ? 0 : (m as u32)
        (neg | ((exp as u32) << 10) | frac) as u16
    }

    /// Encodes a finite `f32` to IEEE-754 `f16` bits (`u16`) via pure arithmetic (zero `unsafe` bitcast).
    private static fun f32ToF16Approx(_ x: f32) -> u16
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(x) || x == 0.0 {
            return 0
        }
        let neg: u32 = x < 0.0 ? 0x8000 : 0
        let mag: f32 = x < 0.0 ? (0.0 - x) : x
        if mag > 65504.0 {
            return (neg | 0x7BFF) as u16
        }
        if mag < 0.00006103515625 {
            let sub: i32 = FloatMath.roundToInt32(mag * 16777216.0)
            let clamped: u32 = sub < 0 ? 0 : (sub > 1023 ? 1023 : (sub as u32))
            return (neg | clamped) as u16
        }
        KiviKvCodec.encodeNormalF16(neg: neg, magIn: mag)
    }

    /// Computes mean-centered `(offset, scale)` over `src[base .. base + 32)` for `maxCode` (`15.0` or `3.0`).
    private static fun centeredOffsetScale(_ src: Span<f32>, base: usize, maxCode: f32, outParams: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires base +% 32 <= src.count && outParams.count >= 2
    } {
        var sum: f32 = 0.0
        for i in 0..32 {
            sum += src[base +% i]
        }
        let mu: f32 = sum * 0.03125
        var lo: f32 = src[base] - mu
        var hi: f32 = lo
        for i in 1..32 {
            let c: f32 = src[base +% i] - mu
            if c < lo {
                lo = c
            }
            if c > hi {
                hi = c
            }
        }
        let offset: f32 = mu + lo
        let span: f32 = hi - lo
        outParams[0] = offset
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
            let offF: f32 = LowPrecFp.f16ToF32(off16)
            let scF: f32 = LowPrecFp.f16ToF32(sc16)
            let invSc: f32 = scF > 0.0 ? (1.0 / scF) : 0.0
            for j in 0..16 {
                let q0: u8 = KiviKvCodec.clampU4(FloatMath.roundToInt32((src[sOff +% j *% 2] - offF) * invSc))
                let q1: u8 = KiviKvCodec.clampU4(FloatMath.roundToInt32((src[sOff +% j *% 2 +% 1] - offF) * invSc))
                dst[dOff +% 4 +% j] = q0 | (q1 << 4)
            }
        }
        true
    }

    /// Dequantizes `blocks` KIVI-4 blocks (`20` bytes -> `32` `f32` values each).
    pub static fun dequantizeKivi4(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 20 > src.count || blocks *% 32 > out.count {
            return false
        }
        for blk in 0..blocks {
            let sOff: usize = blk *% 20
            let dOff: usize = blk *% 32
            let scale: f32 = LowPrecFp.f16ToF32(KiviKvCodec.readU16LE(src, at: sOff))
            let offset: f32 = LowPrecFp.f16ToF32(KiviKvCodec.readU16LE(src, at: sOff +% 2))
            for j in 0..16 {
                let b: u8 = src[sOff +% 4 +% j]
                out[dOff +% j *% 2] = Math.fma32((b & 0x0F) as f32, scale, offset)
                out[dOff +% j *% 2 +% 1] = Math.fma32((b >> 4) as f32, scale, offset)
            }
        }
        true
    }

    /// Fused KIVI-4 KV-cache × query `f32` dot product over `blocks` blocks (zero `q` copy, SIMD `dotF32`).
    pub static fun dotKivi4F32(_ kv: Span<u8>, _ q: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 20 > kv.count || blocks *% 32 > q.count {
            return 0.0
        }
        var tmp = Span<f32>(stack: 32)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let sOff: usize = blk *% 20
            let qOff: usize = blk *% 32
            let scale: f32 = LowPrecFp.f16ToF32(KiviKvCodec.readU16LE(kv, at: sOff))
            let offset: f32 = LowPrecFp.f16ToF32(KiviKvCodec.readU16LE(kv, at: sOff +% 2))
            for j in 0..16 {
                let b: u8 = kv[sOff +% 4 +% j]
                tmp[j *% 2] = (b & 0x0F) as f32
                tmp[j *% 2 +% 1] = (b >> 4) as f32
            }
            var vSum = Simd4<f32>.splat(0.0)
            for k in 0..8 {
                vSum = vSum.add(Simd4<f32>.load(q, at: qOff +% k *% 4))
            }
            let sumQ: f32 = vSum.reduce_add()
            let qSlice: Span<f32> = q[qOff..(qOff +% 32)]
            acc = Math.fma32(scale, dotF32(tmp, qSlice, count: 32), acc) + offset * sumQ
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
            let offF: f32 = LowPrecFp.f16ToF32(off16)
            let scF: f32 = LowPrecFp.f16ToF32(sc16)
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

    /// Dequantizes `blocks` KIVI-2 blocks (`12` bytes -> `32` `f32` values each).
    pub static fun dequantizeKivi2(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 12 > src.count || blocks *% 32 > out.count {
            return false
        }
        for blk in 0..blocks {
            let sOff: usize = blk *% 12
            let dOff: usize = blk *% 32
            let scale: f32 = LowPrecFp.f16ToF32(KiviKvCodec.readU16LE(src, at: sOff))
            let offset: f32 = LowPrecFp.f16ToF32(KiviKvCodec.readU16LE(src, at: sOff +% 2))
            for j in 0..8 {
                let b: u8 = src[sOff +% 4 +% j]
                let p: usize = dOff +% j *% 4
                out[p] = Math.fma32((b & 3) as f32, scale, offset)
                out[p +% 1] = Math.fma32(((b >> 2) & 3) as f32, scale, offset)
                out[p +% 2] = Math.fma32(((b >> 4) & 3) as f32, scale, offset)
                out[p +% 3] = Math.fma32((b >> 6) as f32, scale, offset)
            }
        }
        true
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
