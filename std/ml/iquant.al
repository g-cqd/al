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

use al.std.core.endian
use al.std.math.float_math
use al.std.ml.dequant

/// `al` GGML `IQ4_NL` (`18 B / 32`) & `IQ4_XS` (`136 B / 256`) dequantizers and SIMD dot/MatVec kernels.
pub struct IQuant: Sendable {
    private static fun readU16LE(_ src: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 2 <= src.count && src.count <= 1_000_000_000
    } {
        Endian.loadLE16(src, at: off)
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

    /// Dequantizes `blocks` contiguous GGML `IQ4_NL` blocks (`18` bytes -> `32` `f32` values each) via hardware `FCVT` + 4-wide NEON `FMUL.4S` + `ST1.4S`.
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
            let vD = Simd4<f32>.splat(Math.f16BitsToF32(IQuant.readU16LE(src, at: base)))
            var j: usize = 0
            while j < 16 limit 4 {
                let p0: u8 = src[base +% 2 +% j]
                let p1: u8 = src[base +% 3 +% j]
                let p2: u8 = src[base +% 4 +% j]
                let p3: u8 = src[base +% 5 +% j]
                let vLo = Simd4<f32>.make(
                    lut[(p0 & 0x0F) as usize],
                    lut[(p1 & 0x0F) as usize],
                    lut[(p2 & 0x0F) as usize],
                    lut[(p3 & 0x0F) as usize]
                )
                let vHi = Simd4<f32>.make(
                    lut[(p0 >> 4) as usize],
                    lut[(p1 >> 4) as usize],
                    lut[(p2 >> 4) as usize],
                    lut[(p3 >> 4) as usize]
                )
                vLo.mul(vD).store(&out, at: dOff +% j)
                vHi.mul(vD).store(&out, at: dOff +% 16 +% j)
                j +%= 4
            }
        }
        true
    }

    /// Dequantizes `blocks` contiguous GGML `IQ4_XS` super-blocks (`136` bytes -> `256` `f32` values each) via hardware `FCVT` + 4-wide NEON `FMUL.4S` + `ST1.4S`.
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
            let d: f32 = Math.f16BitsToF32(IQuant.readU16LE(src, at: base))
            let hiScales = IQuant.readU16LE(src, at: base +% 2) as u32
            for grp in 0..8 {
                let packedSc: u8 = src[base +% 4 +% (grp >> 1)]
                let loSc = ((packedSc >> ((grp & 1) *% 4)) & 0x0F) as u32
                let level: i32 = ((loSc | (((hiScales >> (grp *% 2)) & 3) << 4)) as i32) - 32
                let vScale = Simd4<f32>.splat(d * (level as f32))
                let qBase: usize = base +% 8 +% grp *% 16
                let dOff: usize = blk *% 256 +% grp *% 32
                var j: usize = 0
                while j < 16 limit 4 {
                    let p0: u8 = src[qBase +% j]
                    let p1: u8 = src[qBase +% j +% 1]
                    let p2: u8 = src[qBase +% j +% 2]
                    let p3: u8 = src[qBase +% j +% 3]
                    let vLo = Simd4<f32>.make(
                        lut[(p0 & 0x0F) as usize],
                        lut[(p1 & 0x0F) as usize],
                        lut[(p2 & 0x0F) as usize],
                        lut[(p3 & 0x0F) as usize]
                    )
                    let vHi = Simd4<f32>.make(
                        lut[(p0 >> 4) as usize],
                        lut[(p1 >> 4) as usize],
                        lut[(p2 >> 4) as usize],
                        lut[(p3 >> 4) as usize]
                    )
                    vLo.mul(vScale).store(&out, at: dOff +% j)
                    vHi.mul(vScale).store(&out, at: dOff +% 16 +% j)
                    j +%= 4
                }
            }
        }
        true
    }

    /// Fused `IQ4_XS` × `f32` dot product over `blocks` super-blocks (`256` weights/block, zero temp buffer, dual-accumulator NEON `FMLA.4S` + `FCVT`).
    pub static fun dotIq4XsF32(_ src: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 136 > src.count || blocks *% 256 > x.count {
            return 0.0
        }
        var lut = Span<f32>(stack: 16)
        IQuant.fillIq4Levels(&lut)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let base: usize = blk *% 136
            let d: f32 = Math.f16BitsToF32(IQuant.readU16LE(src, at: base))
            let hiScales = IQuant.readU16LE(src, at: base +% 2) as u32
            for grp in 0..8 {
                let packedSc: u8 = src[base +% 4 +% (grp >> 1)]
                let loSc = ((packedSc >> ((grp & 1) *% 4)) & 0x0F) as u32
                let level: i32 = ((loSc | (((hiScales >> (grp *% 2)) & 3) << 4)) as i32) - 32
                let scale: f32 = d * (level as f32)
                let qBase: usize = base +% 8 +% grp *% 16
                let xOff: usize = blk *% 256 +% grp *% 32
                var v0 = Simd4<f32>.splat(0.0)
                var v1 = Simd4<f32>.splat(0.0)
                var j: usize = 0
                while j < 16 limit 4 {
                    let p0: u8 = src[qBase +% j]
                    let p1: u8 = src[qBase +% j +% 1]
                    let p2: u8 = src[qBase +% j +% 2]
                    let p3: u8 = src[qBase +% j +% 3]
                    let vLo = Simd4<f32>.make(
                        lut[(p0 & 0x0F) as usize],
                        lut[(p1 & 0x0F) as usize],
                        lut[(p2 & 0x0F) as usize],
                        lut[(p3 & 0x0F) as usize]
                    )
                    let vHi = Simd4<f32>.make(
                        lut[(p0 >> 4) as usize],
                        lut[(p1 >> 4) as usize],
                        lut[(p2 >> 4) as usize],
                        lut[(p3 >> 4) as usize]
                    )
                    v0 = vLo.fma(Simd4<f32>.load(x, at: xOff +% j), v0)
                    v1 = vHi.fma(Simd4<f32>.load(x, at: xOff +% 16 +% j), v1)
                    j +%= 4
                }
                acc = Math.fma32(scale, v0.add(v1).reduceAdd(), acc)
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
    /// Fused `IQ4_XS` × `Q8_0` integer dot product using **in-register 16-lane `vqtbl1q` (`Simd16<u8>.tbl`)**
    /// with GGML's exact bell-fitted signed `kvalues_iq4nl` table + hardware ARM64 NEON **`SDOT.4S`**!
    ///
    /// Maps all 32 non-linear 4-bit codes per group (`[-127, -104, ..., +89, +113]`) into signed `i8` lanes in
    /// **2 `TBL.16B` instructions** and computes all 32 MACs in **2 `SDOT.4S` instructions** — ZERO scalar lookup!
    pub static fun dotIq4XsQ8Zero(_ wIq4: Span<u8>, _ xQ8: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 262_144 || blocks *% 136 > wIq4.count || blocks *% 272 > xQ8.count {
            return 0.0
        }
        // Exact GGML kvalues_iq4nl signed int8 bytes: [-127,-104,-83,-65,-49,-35,-22,-10, 1,13,25,38,53,69,89,113]
        let iq4Lut: Simd16<u8> = Simd16<u8>.make(129, 152, 173, 191, 207, 221, 234, 246, 1, 13, 25, 38, 53, 69, 89, 113)
        let loMask: Simd16<u8> = Simd16<u8>.splat(0x0F)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let base: usize = blk *% 136
            let d: f32 = Math.f16BitsToF32(IQuant.readU16LE(wIq4, at: base))
            let hiScales = IQuant.readU16LE(wIq4, at: base +% 2) as u32
            for grp in 0..8 {
                let packedSc: u8 = wIq4[base +% 4 +% (grp >> 1)]
                let loSc = ((packedSc >> ((grp & 1) *% 4)) & 0x0F) as u32
                let level: i32 = ((loSc | (((hiScales >> (grp *% 2)) & 3) << 4)) as i32) - 32
                let xOff: usize = (blk *% 8 +% grp) *% 34
                let dx: f32 = Math.f16BitsToF32(IQuant.readU16LE(xQ8, at: xOff))
                let vp: Simd16<u8> = Simd16<u8>.load(wIq4, at: base +% 8 +% grp *% 16)
                let sumI32 = Simd4<u32>.zero()
                    .sdot(iq4Lut.tbl(vp.and(loMask)), Simd16<u8>.load(xQ8, at: xOff +% 2))
                    .sdot(iq4Lut.tbl(vp.shr(4)), Simd16<u8>.load(xQ8, at: xOff +% 18))
                    .reduceAdd() as i32
                acc = Math.fma32(d * (level as f32) * dx, sumI32 as f32, acc)
            }
        }
        acc
    }

    /// Fused `IQ4_NL` × `Q8_0` integer dot product using **in-register 16-lane `vqtbl1q` (`Simd16<u8>.tbl`)**
    /// with GGML's bell-fitted `kvalues_iq4nl` table + hardware ARM64 NEON **`sdot.4s`** (`2 tbl` + `2 sdot` per 32 weights).
    pub static fun dotIq4NlQ8Zero(_ wIq4Nl: Span<u8>, _ xQ8: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 18 > wIq4Nl.count || blocks *% 34 > xQ8.count {
            return 0.0
        }
        let iq4Lut: Simd16<u8> = Simd16<u8>.make(129, 152, 173, 191, 207, 221, 234, 246, 1, 13, 25, 38, 53, 69, 89, 113)
        let loMask: Simd16<u8> = Simd16<u8>.splat(0x0F)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let wOff: usize = blk *% 18
            let xOff: usize = blk *% 34
            let dw: f32 = Math.f16BitsToF32(IQuant.readU16LE(wIq4Nl, at: wOff))
            let dx: f32 = Math.f16BitsToF32(IQuant.readU16LE(xQ8, at: xOff))
            let vp: Simd16<u8> = Simd16<u8>.load(wIq4Nl, at: wOff +% 2)
            let sumI32 = Simd4<u32>.zero()
                .sdot(iq4Lut.tbl(vp.and(loMask)), Simd16<u8>.load(xQ8, at: xOff +% 2))
                .sdot(iq4Lut.tbl(vp.shr(4)), Simd16<u8>.load(xQ8, at: xOff +% 18))
                .reduceAdd() as i32
            acc = Math.fma32(dw * dx, sumI32 as f32, acc)
        }
        acc
    }

    /// Fused `IQ4_NL` × `f32` dot product over `blocks` blocks (`32` weights/block, dual-accumulator NEON `FMLA.4S` + `FCVT`).
    pub static fun dotIq4NlF32(_ src: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 18 > src.count || blocks *% 32 > x.count {
            return 0.0
        }
        var lut = Span<f32>(stack: 16)
        IQuant.fillIq4Levels(&lut)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let base: usize = blk *% 18
            let xOff: usize = blk *% 32
            let d: f32 = Math.f16BitsToF32(IQuant.readU16LE(src, at: base))
            var v0 = Simd4<f32>.splat(0.0)
            var v1 = v0
            var j: usize = 0
            while j < 16 limit 4 {
                let p0: u8 = src[base +% 2 +% j]
                let p1: u8 = src[base +% 3 +% j]
                let p2: u8 = src[base +% 4 +% j]
                let p3: u8 = src[base +% 5 +% j]
                let vLo = Simd4<f32>.make(lut[(p0 & 0x0F) as usize], lut[(p1 & 0x0F) as usize], lut[(p2 & 0x0F) as usize], lut[(p3 & 0x0F) as usize])
                let vHi = Simd4<f32>.make(lut[(p0 >> 4) as usize], lut[(p1 >> 4) as usize], lut[(p2 >> 4) as usize], lut[(p3 >> 4) as usize])
                v0 = vLo.fma(Simd4<f32>.load(x, at: xOff +% j), v0)
                v1 = vHi.fma(Simd4<f32>.load(x, at: xOff +% 16 +% j), v1)
                j +%= 4
            }
            acc = Math.fma32(d, v0.add(v1).reduceAdd(), acc)
        }
        acc
    }

    /// Quantized `IQ4_XS` × `Q8_0` MatVec using **in-register `vqtbl1q` (`TBL.16B`) + ARM64 NEON `SDOT.4S`**!
    /// Pre-decodes activation block scales `xScales` and keeps `iq4Lut` in a NEON register across all rows.
    pub static fun matVecIq4XsSdot(
        _ weights: Span<u8>,
        wByteOffset: usize,
        _ xQ8: Span<u8>,
        rows: usize,
        blocksPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let rowBytes: usize = blocksPerRow *% 136
        let q8Blocks: usize = blocksPerRow *% 8
        if rows > out.count || q8Blocks *% 34 > xQ8.count || rows > 1_048_576 || blocksPerRow > 32 {
            return false
        }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weights.count || weights.count -% wByteOffset < totalBytes {
            return false
        }
        var xScales = Span<f32>(stack: 256)
        for gb in 0..q8Blocks {
            xScales[gb] = Math.f16BitsToF32(IQuant.readU16LE(xQ8, at: gb *% 34))
        }
        let iq4Lut: Simd16<u8> = Simd16<u8>.make(129, 152, 173, 191, 207, 221, 234, 246, 1, 13, 25, 38, 53, 69, 89, 113)
        let loMask: Simd16<u8> = Simd16<u8>.splat(0x0F)
        for r in 0..rows {
            let rStart: usize = wByteOffset +% r *% rowBytes
            var acc0: f32 = 0.0
            var acc1: f32 = 0.0
            for blk in 0..blocksPerRow {
                let base: usize = rStart +% blk *% 136
                let d: f32 = Math.f16BitsToF32(IQuant.readU16LE(weights, at: base))
                let hiScales = IQuant.readU16LE(weights, at: base +% 2) as u32
                var g: usize = 0
                while g < 8 limit 4 {
                    let packedSc: u8 = weights[base +% 4 +% (g >> 1)]
                    let sc0: i32 = (((packedSc & 0x0F) as u32 | (((hiScales >> (g *% 2)) & 3) << 4)) as i32) - 32
                    let sc1: i32 = ((((packedSc >> 4) as u32) | (((hiScales >> ((g +% 1) *% 2)) & 3) << 4)) as i32) - 32
                    let gb0: usize = blk *% 8 +% g
                    let x0: usize = gb0 *% 34
                    let x1: usize = x0 +% 34
                    let vp0: Simd16<u8> = Simd16<u8>.load(weights, at: base +% 8 +% g *% 16)
                    let vp1: Simd16<u8> = Simd16<u8>.load(weights, at: base +% 8 +% (g +% 1) *% 16)
                    let sum0 = Simd4<u32>.zero()
                        .sdot(iq4Lut.tbl(vp0.and(loMask)), Simd16<u8>.load(xQ8, at: x0 +% 2))
                        .sdot(iq4Lut.tbl(vp0.shr(4)), Simd16<u8>.load(xQ8, at: x0 +% 18))
                        .reduceAdd() as i32
                    let sum1 = Simd4<u32>.zero()
                        .sdot(iq4Lut.tbl(vp1.and(loMask)), Simd16<u8>.load(xQ8, at: x1 +% 2))
                        .sdot(iq4Lut.tbl(vp1.shr(4)), Simd16<u8>.load(xQ8, at: x1 +% 18))
                        .reduceAdd() as i32
                    acc0 = Math.fma32(d * (sc0 as f32) * xScales[gb0], sum0 as f32, acc0)
                    acc1 = Math.fma32(d * (sc1 as f32) * xScales[gb0 +% 1], sum1 as f32, acc1)
                    g +%= 2
                }
            }
            out[r] = acc0 + acc1
        }
        true
    }
}

test "IQuant IQ4_NL and IQ4_XS non-linear dequantization, fused SIMD dot & vqtbl1q+SDOT parity" {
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

    // Verify in-register vqtbl1q + NEON SDOT IQ4_XS x Q8_0 (xQ8: 8 blocks, scale=1.0 0x3C00, all weights=+1 => -8064.0)
    var xQ8 = Span<u8>(stack: 272)
    for g in 0..8 {
        xQ8[g *% 34] = 0x00
        xQ8[g *% 34 +% 1] = 0x3C
        for j in 0..32 {
            xQ8[g *% 34 +% 2 +% j] = 1
        }
    }
    expect(FloatMath.abs(IQuant.dotIq4XsQ8Zero(xs, xQ8, blocks: 1) - (-8064.0)) < 0.01)
}
