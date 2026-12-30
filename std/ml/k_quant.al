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

use al.std.core.endian
use al.std.math.float_math
use al.std.ml.dequant

/// `al` byte-offset `Q4_K`, `Q6_K`, and MLX Affine 4-bit dequantizers and fused SIMD dot-product / MatVec kernels.
pub struct KQuant: Sendable {
    private static fun readU16LE(_ src: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 2 <= src.count && src.count <= 1_000_000_000
    } {
        Endian.loadLE16(src, at: off)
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

    /// Dequantizes `blocks` contiguous GGML `Q4_K` super-blocks (`144` bytes -> `256` `f32` values each) via hardware `FCVT` + 4-wide NEON `FMLA.4S` + `ST1.4S`.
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
            let d: f32 = Math.f16BitsToF32(KQuant.readU16LE(src, at: base))
            let dmin: f32 = Math.f16BitsToF32(KQuant.readU16LE(src, at: base +% 2))
            let sBase: usize = base +% 4
            let qBase: usize = base +% 16
            for pair in 0..4 {
                KQuant.scaleAndMinK4(src, scalesBase: sBase, idx: pair *% 2, &sm0)
                KQuant.scaleAndMinK4(src, scalesBase: sBase, idx: pair *% 2 +% 1, &sm1)
                let vD1 = Simd4<f32>.splat(d * (sm0[0] as f32))
                let vNegM1 = Simd4<f32>.splat(0.0 - dmin * (sm0[1] as f32))
                let vD2 = Simd4<f32>.splat(d * (sm1[0] as f32))
                let vNegM2 = Simd4<f32>.splat(0.0 - dmin * (sm1[1] as f32))
                let qOff: usize = qBase +% pair *% 32
                let dOff: usize = blk *% 256 +% pair *% 64
                var j: usize = 0
                while j < 32 limit 8 {
                    let p0: u8 = src[qOff +% j]
                    let p1: u8 = src[qOff +% j +% 1]
                    let p2: u8 = src[qOff +% j +% 2]
                    let p3: u8 = src[qOff +% j +% 3]
                    let vLo = Simd4<f32>.make((p0 & 0x0F) as f32, (p1 & 0x0F) as f32, (p2 & 0x0F) as f32, (p3 & 0x0F) as f32)
                    let vHi = Simd4<f32>.make((p0 >> 4) as f32, (p1 >> 4) as f32, (p2 >> 4) as f32, (p3 >> 4) as f32)
                    vLo.fma(vD1, vNegM1).store(&out, at: dOff +% j)
                    vHi.fma(vD2, vNegM2).store(&out, at: dOff +% 32 +% j)
                    j +%= 4
                }
            }
        }
        true
    }

    /// Fused `Q4_K` × `f32` dot product over `blocks` super-blocks (`256` weights/block, zero temp buffer, single-pass NEON `FMLA.4S` + `FCVT`).
    pub static fun dotQ4KF32(_ src: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 144 > src.count || blocks *% 256 > x.count {
            return 0.0
        }
        var sm0 = Span<u32>(stack: 2)
        var sm1 = Span<u32>(stack: 2)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let base: usize = blk *% 144
            let d: f32 = Math.f16BitsToF32(KQuant.readU16LE(src, at: base))
            let dmin: f32 = Math.f16BitsToF32(KQuant.readU16LE(src, at: base +% 2))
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
                var vDot1 = Simd4<f32>.splat(0.0)
                var vDot2 = Simd4<f32>.splat(0.0)
                var vSum1 = Simd4<f32>.splat(0.0)
                var vSum2 = Simd4<f32>.splat(0.0)
                var j: usize = 0
                while j < 32 limit 8 {
                    let p0: u8 = src[qOff +% j]
                    let p1: u8 = src[qOff +% j +% 1]
                    let p2: u8 = src[qOff +% j +% 2]
                    let p3: u8 = src[qOff +% j +% 3]
                    let vx1 = Simd4<f32>.load(x, at: xOff +% j)
                    let vx2 = Simd4<f32>.load(x, at: xOff +% 32 +% j)
                    let vLo = Simd4<f32>.make((p0 & 0x0F) as f32, (p1 & 0x0F) as f32, (p2 & 0x0F) as f32, (p3 & 0x0F) as f32)
                    let vHi = Simd4<f32>.make((p0 >> 4) as f32, (p1 >> 4) as f32, (p2 >> 4) as f32, (p3 >> 4) as f32)
                    vDot1 = vLo.fma(vx1, vDot1)
                    vDot2 = vHi.fma(vx2, vDot2)
                    vSum1 = vSum1.add(vx1)
                    vSum2 = vSum2.add(vx2)
                    j +%= 4
                }
                acc = Math.fma32(d1, vDot1.reduceAdd(), acc) - m1 * vSum1.reduceAdd()
                acc = Math.fma32(d2, vDot2.reduceAdd(), acc) - m2 * vSum2.reduceAdd()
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

    /// Dequantizes `blocks` contiguous GGML `Q6_K` super-blocks (`210` bytes -> `256` `f32` values each) via hardware `FCVT` + 4-wide NEON `FMUL.4S` + `ST1.4S`.
    /// Layout: `[0..128)` `ql`, `[128..192)` `qh`, `[192..208)` `int8 scales[16]`, `[208..210)` `f16 d`.
    pub static fun dequantizeQ6K(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 210 > src.count || blocks *% 256 > out.count {
            return false
        }
        for blk in 0..blocks {
            let base: usize = blk *% 210
            let d: f32 = Math.f16BitsToF32(KQuant.readU16LE(src, at: base +% 208))
            for part in 0..2 {
                let loBase: usize = base +% part *% 64
                let hiBase: usize = base +% 128 +% part *% 32
                let scBase: usize = base +% 192 +% part *% 8
                let dOff: usize = blk *% 256 +% part *% 128
                for grp in 0..2 {
                    let vS0 = Simd4<f32>.splat(d * (KQuant.byteToSignedI32(src[scBase +% grp]) as f32))
                    let vS1 = Simd4<f32>.splat(d * (KQuant.byteToSignedI32(src[scBase +% grp +% 2]) as f32))
                    let vS2 = Simd4<f32>.splat(d * (KQuant.byteToSignedI32(src[scBase +% grp +% 4]) as f32))
                    let vS3 = Simd4<f32>.splat(d * (KQuant.byteToSignedI32(src[scBase +% grp +% 6]) as f32))
                    let gOff: usize = grp *% 16
                    var k: usize = 0
                    while k < 16 limit 4 {
                        let j: usize = gOff +% k
                        let lb00: u8 = src[loBase +% j]
                        let lb01: u8 = src[loBase +% j +% 1]
                        let lb02: u8 = src[loBase +% j +% 2]
                        let lb03: u8 = src[loBase +% j +% 3]
                        let lb10: u8 = src[loBase +% 32 +% j]
                        let lb11: u8 = src[loBase +% 33 +% j]
                        let lb12: u8 = src[loBase +% 34 +% j]
                        let lb13: u8 = src[loBase +% 35 +% j]
                        let hb0: u8 = src[hiBase +% j]
                        let hb1: u8 = src[hiBase +% j +% 1]
                        let hb2: u8 = src[hiBase +% j +% 2]
                        let hb3: u8 = src[hiBase +% j +% 3]
                        let vq1 = Simd4<f32>.make(
                            (((lb00 & 0x0F) as i32 | (((hb0 & 3) as i32) << 4)) - 32) as f32,
                            (((lb01 & 0x0F) as i32 | (((hb1 & 3) as i32) << 4)) - 32) as f32,
                            (((lb02 & 0x0F) as i32 | (((hb2 & 3) as i32) << 4)) - 32) as f32,
                            (((lb03 & 0x0F) as i32 | (((hb3 & 3) as i32) << 4)) - 32) as f32
                        )
                        let vq2 = Simd4<f32>.make(
                            (((lb10 & 0x0F) as i32 | ((((hb0 >> 2) & 3) as i32) << 4)) - 32) as f32,
                            (((lb11 & 0x0F) as i32 | ((((hb1 >> 2) & 3) as i32) << 4)) - 32) as f32,
                            (((lb12 & 0x0F) as i32 | ((((hb2 >> 2) & 3) as i32) << 4)) - 32) as f32,
                            (((lb13 & 0x0F) as i32 | ((((hb3 >> 2) & 3) as i32) << 4)) - 32) as f32
                        )
                        let vq3 = Simd4<f32>.make(
                            (((lb00 >> 4) as i32 | ((((hb0 >> 4) & 3) as i32) << 4)) - 32) as f32,
                            (((lb01 >> 4) as i32 | ((((hb1 >> 4) & 3) as i32) << 4)) - 32) as f32,
                            (((lb02 >> 4) as i32 | ((((hb2 >> 4) & 3) as i32) << 4)) - 32) as f32,
                            (((lb03 >> 4) as i32 | ((((hb3 >> 4) & 3) as i32) << 4)) - 32) as f32
                        )
                        let vq4 = Simd4<f32>.make(
                            (((lb10 >> 4) as i32 | ((((hb0 >> 6) & 3) as i32) << 4)) - 32) as f32,
                            (((lb11 >> 4) as i32 | ((((hb1 >> 6) & 3) as i32) << 4)) - 32) as f32,
                            (((lb12 >> 4) as i32 | ((((hb2 >> 6) & 3) as i32) << 4)) - 32) as f32,
                            (((lb13 >> 4) as i32 | ((((hb3 >> 6) & 3) as i32) << 4)) - 32) as f32
                        )
                        vq1.mul(vS0).store(&out, at: dOff +% j)
                        vq2.mul(vS1).store(&out, at: dOff +% 32 +% j)
                        vq3.mul(vS2).store(&out, at: dOff +% 64 +% j)
                        vq4.mul(vS3).store(&out, at: dOff +% 96 +% j)
                        k +%= 4
                    }
                }
            }
        }
        true
    }

    /// Dequantizes Hugging Face MLX Affine 4-bit groups (`groupSize = 64` -> `32` packed bytes/group + sibling `f16` scales/biases) via hardware `FCVT` + 4-wide NEON `FMLA.4S` + `ST1.4S`.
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
            let vScale = Simd4<f32>.splat(Math.f16BitsToF32(KQuant.readU16LE(scalesF16, at: g *% 2)))
            let vBias = Simd4<f32>.splat(Math.f16BitsToF32(KQuant.readU16LE(biasesF16, at: g *% 2)))
            let pOff: usize = g *% 32
            let dOff: usize = g *% 64
            var j: usize = 0
            while j < 32 limit 16 {
                let b0: u8 = packed[pOff +% j]
                let b1: u8 = packed[pOff +% j +% 1]
                let vq = Simd4<f32>.make((b0 & 0x0F) as f32, (b0 >> 4) as f32, (b1 & 0x0F) as f32, (b1 >> 4) as f32)
                vq.fma(vScale, vBias).store(&out, at: dOff +% j *% 2)
                j +%= 2
            }
        }
        true
    }

    /// Fused MLX Affine 4-bit (`groupSize = 64`) × `f32` dot product over `groups` groups (single-pass NEON `FMLA.4S` + `FCVT`, zero temp buffer).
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
        var acc: f32 = 0.0
        for g in 0..groups {
            let scale: f32 = Math.f16BitsToF32(KQuant.readU16LE(scalesF16, at: g *% 2))
            let bias: f32 = Math.f16BitsToF32(KQuant.readU16LE(biasesF16, at: g *% 2))
            let pOff: usize = g *% 32
            let xOff: usize = g *% 64
            var vDot = Simd4<f32>.splat(0.0)
            var vSum = Simd4<f32>.splat(0.0)
            var j: usize = 0
            while j < 32 limit 16 {
                let b0: u8 = packed[pOff +% j]
                let b1: u8 = packed[pOff +% j +% 1]
                let vx = Simd4<f32>.load(x, at: xOff +% j *% 2)
                let vq = Simd4<f32>.make((b0 & 0x0F) as f32, (b0 >> 4) as f32, (b1 & 0x0F) as f32, (b1 >> 4) as f32)
                vDot = vq.fma(vx, vDot)
                vSum = vSum.add(vx)
                j +%= 2
            }
            acc = Math.fma32(scale, vDot.reduceAdd(), acc) + bias * vSum.reduceAdd()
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

    /// Fused `Q4_K` × `Q8_0` integer dot product using hardware ARM64 `FEAT_I8MM` **`usdot.4s`**
    /// (unsigned 4-bit nibbles `0..15` × signed `Q8_0` int8 activations, 16 elements per `usdot` + `FCVT s, h` scales).
    pub static fun dotQ4KQ8Zero(_ wQ4K: Span<u8>, _ xQ8: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 144 > wQ4K.count || blocks *% 272 > xQ8.count { return 0.0 }
        let loMask = Simd16<u8>.splat(0x0F)
        let ones = Simd16<u8>.splat(1)
        var sm0 = Span<u32>(stack: 2)
        var sm1 = Span<u32>(stack: 2)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let base: usize = blk *% 144
            let d: f32 = Math.f16BitsToF32(KQuant.readU16LE(wQ4K, at: base))
            let dmin: f32 = Math.f16BitsToF32(KQuant.readU16LE(wQ4K, at: base +% 2))
            for pair in 0..4 {
                KQuant.scaleAndMinK4(wQ4K, scalesBase: base +% 4, idx: pair *% 2, &sm0)
                KQuant.scaleAndMinK4(wQ4K, scalesBase: base +% 4, idx: pair *% 2 +% 1, &sm1)
                let qOff: usize = base +% 16 +% pair *% 32
                let x0Off: usize = (blk *% 8 +% pair *% 2) *% 34
                let x1Off: usize = x0Off +% 34
                let dx0: f32 = Math.f16BitsToF32(KQuant.readU16LE(xQ8, at: x0Off))
                let dx1: f32 = Math.f16BitsToF32(KQuant.readU16LE(xQ8, at: x1Off))
                let vp0 = Simd16<u8>.load(wQ4K, at: qOff)
                let vp1 = Simd16<u8>.load(wQ4K, at: qOff +% 16)
                let xa0 = Simd16<u8>.load(xQ8, at: x0Off +% 2)
                let xa1 = Simd16<u8>.load(xQ8, at: x0Off +% 18)
                let xb0 = Simd16<u8>.load(xQ8, at: x1Off +% 2)
                let xb1 = Simd16<u8>.load(xQ8, at: x1Off +% 18)
                let d0I = Simd4<u32>.zero().usdot(vp0.and(loMask), xa0).usdot(vp1.and(loMask), xa1).reduceAdd() as i32
                let s0I = Simd4<u32>.zero().usdot(ones, xa0).usdot(ones, xa1).reduceAdd() as i32
                let d1I = Simd4<u32>.zero().usdot(vp0.shr(4), xb0).usdot(vp1.shr(4), xb1).reduceAdd() as i32
                let s1I = Simd4<u32>.zero().usdot(ones, xb0).usdot(ones, xb1).reduceAdd() as i32
                acc = Math.fma32(d * (sm0[0] as f32) * dx0, d0I as f32, acc) - (dmin * (sm0[1] as f32) * dx0) * (s0I as f32)
                acc = Math.fma32(d * (sm1[0] as f32) * dx1, d1I as f32, acc) - (dmin * (sm1[1] as f32) * dx1) * (s1I as f32)
            }
        }
        acc
    }

    /// Fused `Q6_K` × `Q8_0` integer dot product using hardware ARM64 NEON **`sdot.4s`** + `FCVT s, h`.
    pub static fun dotQ6KQ8Zero(_ wQ6K: Span<u8>, _ xQ8: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 210 > wQ6K.count || blocks *% 272 > xQ8.count { return 0.0 }
        let m4 = Simd16<u8>.splat(0x0F)
        let m2 = Simd16<u8>.splat(0x03)
        let v32 = Simd16<u8>.splat(32)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let base: usize = blk *% 210
            let d: f32 = Math.f16BitsToF32(KQuant.readU16LE(wQ6K, at: base +% 208))
            for part in 0..2 {
                let loBase: usize = base +% part *% 64
                let hiBase: usize = base +% 128 +% part *% 32
                let scBase: usize = base +% 192 +% part *% 8
                for grp in 0..2 {
                    let gOff: usize = grp *% 16
                    let lb0 = Simd16<u8>.load(wQ6K, at: loBase +% gOff)
                    let lb1 = Simd16<u8>.load(wQ6K, at: loBase +% 32 +% gOff)
                    let hb = Simd16<u8>.load(wQ6K, at: hiBase +% gOff)
                    let q0 = lb0.and(m4).or(hb.and(m2).shl(4)).sub(v32)
                    let q1 = lb1.and(m4).or(hb.shr(2).and(m2).shl(4)).sub(v32)
                    let q2 = lb0.shr(4).or(hb.shr(4).and(m2).shl(4)).sub(v32)
                    let q3 = lb1.shr(4).or(hb.shr(6).and(m2).shl(4)).sub(v32)
                    let xb0: usize = (blk *% 8 +% part *% 4) *% 34
                    let subOff: usize = grp *% 16 +% 2
                    let i0 = Simd4<u32>.zero().sdot(q0, Simd16<u8>.load(xQ8, at: xb0 +% subOff)).reduceAdd() as i32
                    let i1 = Simd4<u32>.zero().sdot(q1, Simd16<u8>.load(xQ8, at: xb0 +% 34 +% subOff)).reduceAdd() as i32
                    let i2 = Simd4<u32>.zero().sdot(q2, Simd16<u8>.load(xQ8, at: xb0 +% 68 +% subOff)).reduceAdd() as i32
                    let i3 = Simd4<u32>.zero().sdot(q3, Simd16<u8>.load(xQ8, at: xb0 +% 102 +% subOff)).reduceAdd() as i32
                    acc = Math.fma32(d * (KQuant.byteToSignedI32(wQ6K[scBase +% grp]) as f32) * Math.f16BitsToF32(KQuant.readU16LE(xQ8, at: xb0)), i0 as f32, acc)
                    acc = Math.fma32(d * (KQuant.byteToSignedI32(wQ6K[scBase +% grp +% 2]) as f32) * Math.f16BitsToF32(KQuant.readU16LE(xQ8, at: xb0 +% 34)), i1 as f32, acc)
                    acc = Math.fma32(d * (KQuant.byteToSignedI32(wQ6K[scBase +% grp +% 4]) as f32) * Math.f16BitsToF32(KQuant.readU16LE(xQ8, at: xb0 +% 68)), i2 as f32, acc)
                    acc = Math.fma32(d * (KQuant.byteToSignedI32(wQ6K[scBase +% grp +% 6]) as f32) * Math.f16BitsToF32(KQuant.readU16LE(xQ8, at: xb0 +% 102)), i3 as f32, acc)
                }
            }
        }
        acc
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
