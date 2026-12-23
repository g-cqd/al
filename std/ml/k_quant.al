/// Verified GGML K-Quant (`Q4_K`, `Q6_K`) and Hugging Face MLX Affine 4-bit dequantizers & SIMD MatVec kernels
/// (`proven mod`, zero `unsafe`, exact byte-for-byte parity with GGML & Basalt `BlockDequantiser+KQuant.swift`).
///
/// ```al
/// var mlxP = Span<u8>(stack: 32)
/// var sc = Span<u8>(stack: 2)
/// var bi = Span<u8>(stack: 2)
/// sc[1] = 0x3C
/// mlxP[0] = 0x21
/// var out = Span<f32>(stack: 64)
/// expect(KQuant.dequantizeMlx4G64(mlxP, sc, bi, groups: 1, &out) && out[0] == 1.0 && out[1] == 2.0)
/// ```
proven mod al.std.ml.k_quant

use al.std.math.float_math
use al.std.ml.dequant
use al.std.ml.low_prec_fp

/// Pure-`al` byte-offset `Q4_K`, `Q6_K`, and MLX Affine 4-bit dequantizers and fused SIMD dot-product / MatVec kernels.
pub struct KQuant: Sendable {
    private static fun readU16LE(_ src: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off +% 2 <= src.count
    } {
        (src[off] as u16) | ((src[off +% 1] as u16) << 8)
    }

    private static fun byteToSignedI32(_ b: u8) -> i32
    spec {
        effects no_alloc, no_recursion
        ensures result >= -128 && result <= 127
    } {
        let v = b as i32
        v >= 128 ? (v - 256) : v
    }

    /// Exact `get_scale_min_k4` from `ggml-quants.c` & Basalt `BlockDequantiser+KQuant.swift`.
    /// Writes `(scale, minimum)` (`0..63`) into `outPair[0..2)` for sub-block `idx` (`0..7`).
    private static fun scaleAndMinK4(_ src: Span<u8>, scalesBase: usize, idx: usize, outPair: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires idx < 8 && scalesBase +% 12 <= src.count && outPair.count >= 2
    } {
        if idx < 4 {
            outPair[0] = (src[scalesBase +% idx] & 63) as u32
            outPair[1] = (src[scalesBase +% idx +% 4] & 63) as u32
            return
        }
        let low = src[scalesBase +% idx +% 4] as u32
        let hiSc = ((src[scalesBase +% idx -% 4] >> 6) & 3) as u32
        let hiMin = ((src[scalesBase +% idx] >> 6) & 3) as u32
        outPair[0] = (low & 0x0F) | (hiSc << 4)
        outPair[1] = (low >> 4) | (hiMin << 4)
    }

    /// Dequantizes `blocks` contiguous GGML `Q4_K` super-blocks (`144` bytes -> `256` `f32` values each).
    /// Layout: `[0..2)` `f16 d`, `[2..4)` `f16 dmin`, `[4..16)` `scales[12]`, `[16..144)` `qs[128]`.
    pub static fun dequantizeQ4K(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 144 > src.count || blocks *% 256 > out.count {
            return false
        }
        var sm0 = Span<u32>(stack: 2)
        var sm1 = Span<u32>(stack: 2)
        for blk in 0..blocks {
            let base: usize = blk *% 144
            let d: f32 = LowPrecFp.f16ToF32(KQuant.readU16LE(src, at: base))
            let dmin: f32 = LowPrecFp.f16ToF32(KQuant.readU16LE(src, at: base +% 2))
            let sBase: usize = base +% 4
            let qBase: usize = base +% 16
            for pair in 0..4 {
                KQuant.scaleAndMinK4(src, scalesBase: sBase, idx: pair *% 2, &sm0)
                KQuant.scaleAndMinK4(src, scalesBase: sBase, idx: pair *% 2 +% 1, &sm1)
                let d1: f32 = d * (sm0[0] as f32)
                let m1: f32 = dmin * (sm0[1] as f32)
                let d2: f32 = d * (sm1[0] as f32)
                let m2: f32 = dmin * (sm1[1] as f32)
                let qOff: usize = qBase +% pair *% 32
                let dOff: usize = blk *% 256 +% pair *% 64
                for j in 0..32 {
                    let packed: u8 = src[qOff +% j]
                    out[dOff +% j] = Math.fma32(d1, (packed & 0x0F) as f32, 0.0 - m1)
                    out[dOff +% 32 +% j] = Math.fma32(d2, (packed >> 4) as f32, 0.0 - m2)
                }
            }
        }
        true
    }

    /// SIMD horizontal sum of 32 contiguous `f32` values (`Simd4<f32>.add` -> `FADD.4S`).
    private static fun sum32F32(_ x: Span<f32>, at off: usize) -> f32
    spec {
        effects no_alloc, no_recursion
        requires off +% 32 <= x.count
    } {
        var acc = Simd4<f32>.splat(0.0)
        for k in 0..8 {
            acc = acc.add(Simd4<f32>.load(x, at: off +% k *% 4))
        }
        acc.reduce_add()
    }

    /// Fused `Q4_K` × `f32` dot product over `blocks` super-blocks (`256` weights/block, zero `x` copy, SIMD `dotF32` + `sum32F32`).
    pub static fun dotQ4KF32(_ src: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 144 > src.count || blocks *% 256 > x.count {
            return 0.0
        }
        var sm0 = Span<u32>(stack: 2)
        var sm1 = Span<u32>(stack: 2)
        var tmpLo = Span<f32>(stack: 32)
        var tmpHi = Span<f32>(stack: 32)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let base: usize = blk *% 144
            let d: f32 = LowPrecFp.f16ToF32(KQuant.readU16LE(src, at: base))
            let dmin: f32 = LowPrecFp.f16ToF32(KQuant.readU16LE(src, at: base +% 2))
            let sBase: usize = base +% 4
            let qBase: usize = base +% 16
            for pair in 0..4 {
                KQuant.scaleAndMinK4(src, scalesBase: sBase, idx: pair *% 2, &sm0)
                KQuant.scaleAndMinK4(src, scalesBase: sBase, idx: pair *% 2 +% 1, &sm1)
                let d1: f32 = d * (sm0[0] as f32)
                let m1: f32 = dmin * (sm0[1] as f32)
                let d2: f32 = d * (sm1[0] as f32)
                let m2: f32 = dmin * (sm1[1] as f32)
                let qOff: usize = qBase +% pair *% 32
                let xOff: usize = blk *% 256 +% pair *% 64
                for j in 0..32 {
                    let packed: u8 = src[qOff +% j]
                    tmpLo[j] = (packed & 0x0F) as f32
                    tmpHi[j] = (packed >> 4) as f32
                }
                let xLo: Span<f32> = x[xOff..(xOff +% 32)]
                let xHi: Span<f32> = x[(xOff +% 32)..(xOff +% 64)]
                let sumX1: f32 = KQuant.sum32F32(x, at: xOff)
                let sumX2: f32 = KQuant.sum32F32(x, at: xOff +% 32)
                acc = Math.fma32(d1, dotF32(tmpLo, xLo, count: 32), acc) - m1 * sumX1
                acc = Math.fma32(d2, dotF32(tmpHi, xHi, count: 32), acc) - m2 * sumX2
            }
        }
        acc
    }

    /// Quantized `Q4_K` matrix-vector multiply (`rows` rows, each containing `blocksPerRow` 256-weight super-blocks).
    pub static fun matVecQ4K(
        _ weightsQ4K: Span<u8>,
        wByteOffset: usize,
        _ x: Span<f32>,
        rows: usize,
        blocksPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let cols: usize = blocksPerRow *% 256
        let rowBytes: usize = blocksPerRow *% 144
        if rows > out.count || cols > x.count || rows > 1_048_576 || blocksPerRow > 4096 {
            return false
        }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weightsQ4K.count || weightsQ4K.count -% wByteOffset < totalBytes {
            return false
        }
        for r in 0..rows {
            let rStart: usize = wByteOffset +% r *% rowBytes
            let rowSlice: Span<u8> = weightsQ4K[rStart..(rStart +% rowBytes)]
            out[r] = KQuant.dotQ4KF32(rowSlice, x, blocks: blocksPerRow)
        }
        true
    }

    /// Dequantizes `blocks` contiguous GGML `Q6_K` super-blocks (`210` bytes -> `256` `f32` values each).
    /// Layout: `[0..128)` `ql`, `[128..192)` `qh`, `[192..208)` `int8 scales[16]`, `[208..210)` `f16 d`.
    pub static fun dequantizeQ6K(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 210 > src.count || blocks *% 256 > out.count {
            return false
        }
        for blk in 0..blocks {
            let base: usize = blk *% 210
            let d: f32 = LowPrecFp.f16ToF32(KQuant.readU16LE(src, at: base +% 208))
            for part in 0..2 {
                let loBase: usize = base +% part *% 64
                let hiBase: usize = base +% 128 +% part *% 32
                let scBase: usize = base +% 192 +% part *% 8
                let dOff: usize = blk *% 256 +% part *% 128
                for j in 0..32 {
                    let grp: usize = j >> 4
                    let lb0: u8 = src[loBase +% j]
                    let lb1: u8 = src[loBase +% 32 +% j]
                    let hb: u8 = src[hiBase +% j]
                    let q1: i32 = ((lb0 & 0x0F) as i32 | (((hb & 3) as i32) << 4)) - 32
                    let q2: i32 = ((lb1 & 0x0F) as i32 | ((((hb >> 2) & 3) as i32) << 4)) - 32
                    let q3: i32 = ((lb0 >> 4) as i32 | ((((hb >> 4) & 3) as i32) << 4)) - 32
                    let q4: i32 = ((lb1 >> 4) as i32 | ((((hb >> 6) & 3) as i32) << 4)) - 32
                    let s0 = KQuant.byteToSignedI32(src[scBase +% grp]) as f32
                    let s1 = KQuant.byteToSignedI32(src[scBase +% grp +% 2]) as f32
                    let s2 = KQuant.byteToSignedI32(src[scBase +% grp +% 4]) as f32
                    let s3 = KQuant.byteToSignedI32(src[scBase +% grp +% 6]) as f32
                    out[dOff +% j] = d * s0 * (q1 as f32)
                    out[dOff +% 32 +% j] = d * s1 * (q2 as f32)
                    out[dOff +% 64 +% j] = d * s2 * (q3 as f32)
                    out[dOff +% 96 +% j] = d * s3 * (q4 as f32)
                }
            }
        }
        true
    }

    /// Dequantizes Hugging Face MLX Affine 4-bit groups (`groupSize = 64` -> `32` packed bytes/group + sibling `f16` scales/biases).
    /// Weights are low-order-first sequential nibbles (`byte & 0x0F` = elem `2j`, `byte >> 4` = elem `2j + 1`): `w = q * scale + bias`.
    pub static fun dequantizeMlx4G64(
        _ packed: Span<u8>,
        _ scalesF16: Span<u8>,
        _ biasesF16: Span<u8>,
        groups: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if groups > 1_048_576 || groups *% 32 > packed.count || groups *% 2 > scalesF16.count || groups *% 2 > biasesF16.count || groups *% 64 > out.count {
            return false
        }
        for g in 0..groups {
            let scale: f32 = LowPrecFp.f16ToF32(KQuant.readU16LE(scalesF16, at: g *% 2))
            let bias: f32 = LowPrecFp.f16ToF32(KQuant.readU16LE(biasesF16, at: g *% 2))
            let pOff: usize = g *% 32
            let dOff: usize = g *% 64
            for j in 0..32 {
                let b: u8 = packed[pOff +% j]
                out[dOff +% j *% 2] = Math.fma32((b & 0x0F) as f32, scale, bias)
                out[dOff +% j *% 2 +% 1] = Math.fma32((b >> 4) as f32, scale, bias)
            }
        }
        true
    }

    /// Fused MLX Affine 4-bit (`groupSize = 64`) × `f32` dot product over `groups` groups (SIMD `dotF32`, zero `x` copy).
    pub static fun dotMlx4G64F32(
        _ packed: Span<u8>,
        _ scalesF16: Span<u8>,
        _ biasesF16: Span<u8>,
        _ x: Span<f32>,
        groups: usize
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        if groups > 1_048_576 || groups *% 32 > packed.count || groups *% 2 > scalesF16.count || groups *% 2 > biasesF16.count || groups *% 64 > x.count {
            return 0.0
        }
        var expLut = Span<f32>(stack: 32)
        LowPrecFp.fillF16ExpPowLut(&expLut)
        var tmpQ = Span<f32>(stack: 64)
        var acc: f32 = 0.0
        for g in 0..groups {
            let scale: f32 = LowPrecFp.f16ToF32Fast(KQuant.readU16LE(scalesF16, at: g *% 2), expLut)
            let bias: f32 = LowPrecFp.f16ToF32Fast(KQuant.readU16LE(biasesF16, at: g *% 2), expLut)
            let pOff: usize = g *% 32
            let xOff: usize = g *% 64
            for j in 0..32 {
                let b: u8 = packed[pOff +% j]
                tmpQ[j *% 2] = (b & 0x0F) as f32
                tmpQ[j *% 2 +% 1] = (b >> 4) as f32
            }
            let sumX: f32 = KQuant.sum32F32(x, at: xOff) + KQuant.sum32F32(x, at: xOff +% 32)
            let xSlice: Span<f32> = x[xOff..(xOff +% 64)]
            acc = Math.fma32(scale, dotF32(tmpQ, xSlice, count: 64), acc) + bias * sumX
        }
        acc
    }

    /// Quantized MLX Affine 4-bit (`groupSize = 64`) MatVec (`rows` × `groupsPerRow * 64`).
    pub static fun matVecMlx4G64(
        _ packed: Span<u8>,
        _ scalesF16: Span<u8>,
        _ biasesF16: Span<u8>,
        _ x: Span<f32>,
        rows: usize,
        groupsPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let cols: usize = groupsPerRow *% 64
        let pStride: usize = groupsPerRow *% 32
        let sbStride: usize = groupsPerRow *% 2
        if rows > out.count || cols > x.count || rows *% pStride > packed.count || rows *% sbStride > scalesF16.count || rows *% sbStride > biasesF16.count {
            return false
        }
        for r in 0..rows {
            let pOff: usize = r *% pStride
            let sbOff: usize = r *% sbStride
            out[r] = KQuant.dotMlx4G64F32(
                packed[pOff..(pOff +% pStride)],
                scalesF16[sbOff..(sbOff +% sbStride)],
                biasesF16[sbOff..(sbOff +% sbStride)],
                x,
                groups: groupsPerRow
            )
        }
        true
    }
}

test "KQuant Q4_K, Q6_K and MLX Affine 4-bit dequantizers & fused dot products match exact values" {
    // 1. Q4_K super-block: d = 0.5 (0x3800), dmin = 0.25 (0x3400), sc[0..3]=2, min[0..3]=1, qs=0x32 => lo=2*1.0-0.25=1.75, hi=3*1.0-0.25=2.75
    var q4k = Span<u8>(stack: 144)
    q4k[0] = 0x00
    q4k[1] = 0x38
    q4k[2] = 0x00
    q4k[3] = 0x34
    for i in 0..4 {
        q4k[4 +% i] = 2
        q4k[8 +% i] = 1
        q4k[12 +% i] = 0x12
    }
    for j in 0..128 {
        q4k[16 +% j] = 0x32
    }
    var out4k = Span<f32>(stack: 256)
    expect(KQuant.dequantizeQ4K(q4k, blocks: 1, &out4k))
    expect(FloatMath.abs(out4k[0] - 1.75) < 0.001 && FloatMath.abs(out4k[32] - 2.75) < 0.001)
    var x256 = Span<f32>(stack: 256)
    for i in 0..256 {
        x256[i] = 1.0
    }
    var refSum: f32 = 0.0
    for i in 0..256 {
        refSum += out4k[i]
    }
    expect(FloatMath.abs(KQuant.dotQ4KF32(q4k, x256, blocks: 1) - refSum) < 0.01)

    // 2. Q6_K super-block: d = 0.5 (0x3800), scales = +2, ql = 0x22, qh = 0xAA => q = 2 + (2<<4) = 34 => (34-32)*2*0.5 = +2.0
    var q6k = Span<u8>(stack: 210)
    for i in 0..128 {
        q6k[i] = 0x22
    }
    for i in 0..64 {
        q6k[128 +% i] = 0xAA
    }
    for i in 0..16 {
        q6k[192 +% i] = 2
    }
    q6k[208] = 0x00
    q6k[209] = 0x38
    var out6k = Span<f32>(stack: 256)
    expect(KQuant.dequantizeQ6K(q6k, blocks: 1, &out6k))
    expect(FloatMath.abs(out6k[0] - 2.0) < 0.001 && FloatMath.abs(out6k[255] - 2.0) < 0.001)

    // 3. MLX Affine 4-bit (groupSize=64): scale=0.5 (0x3800), bias=-1.0 (0xBC00), byte 0x62 => even=2*0.5-1=0.0, odd=6*0.5-1=2.0
    var mlxP = Span<u8>(stack: 32)
    for i in 0..32 {
        mlxP[i] = 0x62
    }
    var sc = Span<u8>(stack: 2)
    sc[0] = 0x00
    sc[1] = 0x38
    var bi = Span<u8>(stack: 2)
    bi[0] = 0x00
    bi[1] = 0xBC
    var outMlx = Span<f32>(stack: 64)
    expect(KQuant.dequantizeMlx4G64(mlxP, sc, bi, groups: 1, &outMlx))
    expect(FloatMath.abs(outMlx[0]) < 0.001 && FloatMath.abs(outMlx[1] - 2.0) < 0.001)
    var x64 = Span<f32>(stack: 64)
    for i in 0..64 {
        x64[i] = 1.0
    }
    expect(FloatMath.abs(KQuant.dotMlx4G64F32(mlxP, sc, bi, x64, groups: 1) - 64.0) < 0.01)
}
