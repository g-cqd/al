/// Verified GGML Non-Linear I-Quants (`IQ4_NL`, `IQ4_XS`) Dequantizers & SIMD MatVec Kernels
/// (`proven mod`, zero `unsafe`, exact bit-for-byte parity with `ggml-quants.c` & Basalt `BlockDequantiser+IQuant.swift`).
///
/// Uses GGML's offline bell-fitted 16-entry non-linear quantization table (`kvalues_iq4nl`), delivering
/// noticeably lower perplexity than uniform `Q4_0` at `4.25 bits/weight` (`IQ4_XS`: `136 B` / `256` weights).
///
/// ```al
/// var lut = Span<f32>(stack: 16)
/// IQuant.fillIq4Levels(&lut)
/// expect(lut[0] == -127.0 && lut[8] == 1.0 && lut[15] == 113.0)
/// ```
proven mod al.std.ml.iquant

use al.std.math.float_math
use al.std.ml.dequant
use al.std.ml.low_prec_fp

/// Pure-`al` GGML `IQ4_NL` (`18 B / 32`) & `IQ4_XS` (`136 B / 256`) dequantizers and SIMD dot/MatVec kernels.
pub struct IQuant: Sendable {
    private static fun readU16LE(_ src: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off +% 2 <= src.count
    } {
        (src[off] as u16) | ((src[off +% 1] as u16) << 8)
    }

    /// Exact GGML `kvalues_iq4nl` bell-fitted 16-entry table (`[-127, -104, ..., 89, 113]`).
    pub static fun fillIq4Levels(lut: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires lut.count >= 16
    } {
        lut[0] = -127.0
        lut[1] = -104.0
        lut[2] = -83.0
        lut[3] = -65.0
        lut[4] = -49.0
        lut[5] = -35.0
        lut[6] = -22.0
        lut[7] = -10.0
        lut[8] = 1.0
        lut[9] = 13.0
        lut[10] = 25.0
        lut[11] = 38.0
        lut[12] = 53.0
        lut[13] = 69.0
        lut[14] = 89.0
        lut[15] = 113.0
    }

    /// Dequantizes `blocks` contiguous GGML `IQ4_NL` blocks (`18` bytes -> `32` `f32` values each).
    /// Layout: `[0..2)` `f16 d`, `[2..18)` `qs[16]` (low nibble -> `0..15`, high nibble -> `16..31`).
    pub static fun dequantizeIq4Nl(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 18 > src.count || blocks *% 32 > out.count {
            return false
        }
        var lut = Span<f32>(stack: 16)
        IQuant.fillIq4Levels(&lut)
        for blk in 0..blocks {
            let base: usize = blk *% 18
            let dOff: usize = blk *% 32
            let d: f32 = LowPrecFp.f16ToF32(IQuant.readU16LE(src, at: base))
            for j in 0..16 {
                let p: u8 = src[base +% 2 +% j]
                out[dOff +% j] = d * lut[(p & 0x0F) as usize]
                out[dOff +% 16 +% j] = d * lut[(p >> 4) as usize]
            }
        }
        true
    }

    /// Dequantizes `blocks` contiguous GGML `IQ4_XS` super-blocks (`136` bytes -> `256` `f32` values each).
    /// Layout: `[0..2)` `f16 d`, `[2..4)` `u16 scales_h`, `[4..8)` `u8 scales_l[4]`, `[8..136)` `qs[128]`.
    pub static fun dequantizeIq4Xs(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 136 > src.count || blocks *% 256 > out.count {
            return false
        }
        var lut = Span<f32>(stack: 16)
        IQuant.fillIq4Levels(&lut)
        for blk in 0..blocks {
            let base: usize = blk *% 136
            let d: f32 = LowPrecFp.f16ToF32(IQuant.readU16LE(src, at: base))
            let hiScales = IQuant.readU16LE(src, at: base +% 2) as u32
            for grp in 0..8 {
                let packedSc: u8 = src[base +% 4 +% (grp >> 1)]
                let loSc = ((packedSc >> ((grp & 1) *% 4)) & 0x0F) as u32
                let level: i32 = ((loSc | (((hiScales >> (grp *% 2)) & 3) << 4)) as i32) - 32
                let scale: f32 = d * (level as f32)
                let qBase: usize = base +% 8 +% grp *% 16
                let dOff: usize = blk *% 256 +% grp *% 32
                for j in 0..16 {
                    let p: u8 = src[qBase +% j]
                    out[dOff +% j] = scale * lut[(p & 0x0F) as usize]
                    out[dOff +% 16 +% j] = scale * lut[(p >> 4) as usize]
                }
            }
        }
        true
    }

    /// Fused `IQ4_XS` × `f32` dot product over `blocks` super-blocks (`256` weights/block, zero `x` copy, SIMD `dotF32`).
    pub static fun dotIq4XsF32(_ src: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 136 > src.count || blocks *% 256 > x.count {
            return 0.0
        }
        var expLut = Span<f32>(stack: 32)
        LowPrecFp.fillF16ExpPowLut(&expLut)
        var lut = Span<f32>(stack: 16)
        IQuant.fillIq4Levels(&lut)
        var tmpW = Span<f32>(stack: 32)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let base: usize = blk *% 136
            let d: f32 = LowPrecFp.f16ToF32Fast(IQuant.readU16LE(src, at: base), expLut)
            let hiScales = IQuant.readU16LE(src, at: base +% 2) as u32
            for grp in 0..8 {
                let packedSc: u8 = src[base +% 4 +% (grp >> 1)]
                let loSc = ((packedSc >> ((grp & 1) *% 4)) & 0x0F) as u32
                let level: i32 = ((loSc | (((hiScales >> (grp *% 2)) & 3) << 4)) as i32) - 32
                let scale: f32 = d * (level as f32)
                let qBase: usize = base +% 8 +% grp *% 16
                let xOff: usize = blk *% 256 +% grp *% 32
                for j in 0..16 {
                    let p: u8 = src[qBase +% j]
                    tmpW[j] = lut[(p & 0x0F) as usize]
                    tmpW[16 +% j] = lut[(p >> 4) as usize]
                }
                acc = Math.fma32(scale, dotF32(tmpW, x[xOff..(xOff +% 32)], count: 32), acc)
            }
        }
        acc
    }

    /// Quantized `IQ4_XS` MatVec (`rows` × `blocksPerRow * 256` weights, `136 B` per super-block).
    pub static fun matVecIq4Xs(
        _ weights: Span<u8>,
        wByteOffset: usize,
        _ x: Span<f32>,
        rows: usize,
        blocksPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let cols: usize = blocksPerRow *% 256
        let rowBytes: usize = blocksPerRow *% 136
        if rows > out.count || cols > x.count || rows > 1_048_576 || blocksPerRow > 4096 {
            return false
        }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weights.count || weights.count -% wByteOffset < totalBytes {
            return false
        }
        for r in 0..rows {
            let rStart: usize = wByteOffset +% r *% rowBytes
            out[r] = IQuant.dotIq4XsF32(weights[rStart..(rStart +% rowBytes)], x, blocks: blocksPerRow)
        }
        true
    }
}

test "IQuant IQ4_NL and IQ4_XS non-linear dequantization & fused SIMD dot parity" {
    // 1. IQ4_NL: d=0.5 (0x3800), byte 0xF0 => lo=0 -> -127*0.5=-63.5, hi=15 -> +113*0.5=+56.5
    var nl = Span<u8>(stack: 18)
    nl[0] = 0x00
    nl[1] = 0x38
    for j in 0..16 {
        nl[2 +% j] = 0xF0
    }
    var outNl = Span<f32>(stack: 32)
    expect(IQuant.dequantizeIq4Nl(nl, blocks: 1, &outNl))
    expect(FloatMath.abs(outNl[0] - (-63.5)) < 0.001 && FloatMath.abs(outNl[16] - 56.5) < 0.001)

    // 2. IQ4_XS: d=0.25 (0x3400), hiScales=0xAAAA (every 2-bit pair = 2 -> +32), loSc=2 => level=34-32=+2 => scale=0.5
    var xs = Span<u8>(stack: 136)
    xs[0] = 0x00
    xs[1] = 0x34
    xs[2] = 0xAA
    xs[3] = 0xAA
    for i in 0..4 {
        xs[4 +% i] = 0x22
    }
    for j in 0..128 {
        xs[8 +% j] = 0x80
    }
    // lo=0 (-127 * 0.5 = -63.5), hi=8 (+1 * 0.5 = +0.5)
    var outXs = Span<f32>(stack: 256)
    expect(IQuant.dequantizeIq4Xs(xs, blocks: 1, &outXs))
    expect(FloatMath.abs(outXs[0] - (-63.5)) < 0.001 && FloatMath.abs(outXs[16] - 0.5) < 0.001)
    var x = Span<f32>(stack: 256)
    for i in 0..256 {
        x[i] = 1.0
    }
    // 128 * (-63.5) + 128 * 0.5 = -8128 + 64 = -8064.0
    expect(FloatMath.abs(IQuant.dotIq4XsF32(xs, x, blocks: 1) - (-8064.0)) < 0.01)
}
