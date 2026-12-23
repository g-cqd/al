/// Verified GGML/Basalt block dequantizers (`Q4_0`, `Q4_1`, `Q8_0`, `F16`, `BF16`, `FP8`) and
/// multi-target SIMD quantized dot products (`target(scalar|neon|avx2|avx512)`) (`proven mod`, zero `unsafe`).
///
/// Follows Basalt's `BlockDequantiser.swift` byte-offset discipline: every block field is decoded via
/// explicit little-endian byte arithmetic, avoiding misaligned struct-cast UB on packed 18/20/34-byte blocks.
///
/// ```al
/// var a = Span<f32>(stack: 4)
/// var b = Span<f32>(stack: 4)
/// for i in 0..4 {
///     a[i] = 2.0
///     b[i] = 3.0
/// }
/// expect(dotF32(a, b, count: 4) == 24.0)
/// ```
proven mod al.std.ml.dequant

use al.std.ml.low_prec_fp

/// Multi-target `f32` vector dot product (`target(scalar)` reference spec).
target(scalar)
pub fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
spec {
    effects no_alloc, no_recursion
    requires count <= a.count && count <= b.count
} {
    var acc: f32 = 0.0
    var i: usize = 0
    for i < count limit 1_048_576 {
        acc = Math.fma32(a[i], b[i], acc)
        i +%= 1
    }
    acc
}

/// ARM64 NEON 4-wide `Simd4<f32>.fma` (`FMLA.4S`) specialization of `dotF32`.
target(neon)
pub fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
spec {
    effects no_alloc, no_recursion
    requires count <= a.count && count <= b.count
} {
    var vAcc = Simd4<f32>.splat(0.0)
    var i: usize = 0
    for i +% 4 <= count limit 262_144 {
        let va = Simd4<f32>.load(a, at: i)
        let vb = Simd4<f32>.load(b, at: i)
        vAcc = va.fma(vb, vAcc)
        i +%= 4
    }
    var acc: f32 = vAcc.reduce_add()
    for i < count limit 4 {
        acc = Math.fma32(a[i], b[i], acc)
        i +%= 1
    }
    acc
}

/// x86-64 AVX2 4-wide FMA specialization of `dotF32`.
target(avx2)
pub fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
spec {
    effects no_alloc, no_recursion
    requires count <= a.count && count <= b.count
} {
    var vAcc = Simd4<f32>.splat(0.0)
    var i: usize = 0
    for i +% 4 <= count limit 262_144 {
        let va = Simd4<f32>.load(a, at: i)
        let vb = Simd4<f32>.load(b, at: i)
        vAcc = va.fma(vb, vAcc)
        i +%= 4
    }
    var acc: f32 = vAcc.reduce_add()
    for i < count limit 4 {
        acc = Math.fma32(a[i], b[i], acc)
        i +%= 1
    }
    acc
}

/// x86-64 AVX-512 specialization of `dotF32` (never banned alongside foreign C/Python/GPU linking).
target(avx512)
pub fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
spec {
    effects no_alloc, no_recursion
    requires count <= a.count && count <= b.count
} {
    var vAcc = Simd4<f32>.splat(0.0)
    var i: usize = 0
    for i +% 4 <= count limit 262_144 {
        let va = Simd4<f32>.load(a, at: i)
        let vb = Simd4<f32>.load(b, at: i)
        vAcc = va.fma(vb, vAcc)
        i +%= 4
    }
    var acc: f32 = vAcc.reduce_add()
    for i < count limit 4 {
        acc = Math.fma32(a[i], b[i], acc)
        i +%= 1
    }
    acc
}

/// Pure byte-offset block dequantizers and fused quantized dot products matching GGML & Basalt byte-for-byte.
pub struct BlockDequant: Sendable {
    /// Reads a little-endian `u16` from `src[off..off+2)` without alignment assumptions.
    private static fun readU16LE(_ src: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off +% 2 <= src.count
    } {
        ((src[off] as u16) | ((src[off +% 1] as u16) << 8))
    }

    /// Converts an unsigned byte encoding a two's-complement `i8` (`0..255`) into signed `i32` (`-128..127`).
    private static fun byteToSignedI32(_ b: u8) -> i32
    spec {
        effects no_alloc, no_recursion
        ensures result >= -128 && result <= 127
    } {
        let v = b as i32
        v >= 128 ? (v - 256) : v
    }

    /// Dequantizes `blocks` contiguous GGML `Q4_0` blocks (`18` bytes -> `32` `f32` values each).
    /// Layout: `[0..2)` `f16` scale `d`, `[2..18)` 16 packed bytes where low nibbles fill `0..15` and high nibbles fill `16..31`, centered by `-8`.
    pub static fun dequantizeQ4Zero(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 18 > src.count || blocks *% 32 > out.count {
            return false
        }
        for blk in 0..blocks {
            let sOff: usize = blk *% 18
            let dOff: usize = blk *% 32
            let scale: f32 = LowPrecFp.f16ToF32(BlockDequant.readU16LE(src, at: sOff))
            for j in 0..16 {
                let packed: u8 = src[sOff +% 2 +% j]
                let lo: i32 = ((packed & 0x0F) as i32) - 8
                let hi: i32 = (((packed >> 4) & 0x0F) as i32) - 8
                out[dOff +% j] = (lo as f32) * scale
                out[dOff +% 16 +% j] = (hi as f32) * scale
            }
        }
        true
    }

    /// Dequantizes `blocks` contiguous GGML `Q4_1` blocks (`20` bytes -> `32` `f32` values each).
    /// Layout: `[0..2)` `f16` scale `d`, `[2..4)` `f16` bias `m`, `[4..20)` 16 packed unsigned nibble bytes.
    pub static fun dequantizeQ4One(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 20 > src.count || blocks *% 32 > out.count {
            return false
        }
        for blk in 0..blocks {
            let sOff: usize = blk *% 20
            let dOff: usize = blk *% 32
            let scale: f32 = LowPrecFp.f16ToF32(BlockDequant.readU16LE(src, at: sOff))
            let bias: f32 = LowPrecFp.f16ToF32(BlockDequant.readU16LE(src, at: sOff +% 2))
            for j in 0..16 {
                let packed: u8 = src[sOff +% 4 +% j]
                let lo = (packed & 0x0F) as f32
                let hi = ((packed >> 4) & 0x0F) as f32
                out[dOff +% j] = Math.fma32(lo, scale, bias)
                out[dOff +% 16 +% j] = Math.fma32(hi, scale, bias)
            }
        }
        true
    }

    /// Dequantizes `blocks` contiguous GGML `Q8_0` blocks (`34` bytes -> `32` `f32` values each).
    /// Layout: `[0..2)` `f16` scale `d`, `[2..34)` 32 signed `i8` weights.
    pub static fun dequantizeQ8Zero(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 34 > src.count || blocks *% 32 > out.count {
            return false
        }
        for blk in 0..blocks {
            let sOff: usize = blk *% 34
            let dOff: usize = blk *% 32
            let scale: f32 = LowPrecFp.f16ToF32(BlockDequant.readU16LE(src, at: sOff))
            for j in 0..32 {
                let q: i32 = BlockDequant.byteToSignedI32(src[sOff +% 2 +% j])
                out[dOff +% j] = (q as f32) * scale
            }
        }
        true
    }

    /// Dequantizes `count` little-endian IEEE-754 `f16` values into `out[0..count)`.
    pub static fun dequantizeF16(_ src: Span<u8>, count: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > 4_194_304 || count *% 2 > src.count || count > out.count {
            return false
        }
        for i in 0..count {
            out[i] = LowPrecFp.f16ToF32(BlockDequant.readU16LE(src, at: i *% 2))
        }
        true
    }

    /// Dequantizes `count` little-endian `bf16` values into `out[0..count)`.
    pub static fun dequantizeBf16(_ src: Span<u8>, count: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > 4_194_304 || count *% 2 > src.count || count > out.count {
            return false
        }
        for i in 0..count {
            out[i] = LowPrecFp.bf16ToF32(BlockDequant.readU16LE(src, at: i *% 2))
        }
        true
    }

    /// Fused `Q8_0` × `f32` dot product over `blocks` blocks (zero `x` copy, O(1) `f16ToF32Fast` + SIMD `dotF32`).
    pub static fun dotQ8ZeroF32(_ wQ8: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 34 > wQ8.count || blocks *% 32 > x.count {
            return 0.0
        }
        var expLut = Span<f32>(stack: 32)
        LowPrecFp.fillF16ExpPowLut(&expLut)
        var acc: f32 = 0.0
        var tmpW = Span<f32>(stack: 32)
        for blk in 0..blocks {
            let sOff: usize = blk *% 34
            let xOff: usize = blk *% 32
            let scale: f32 = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(wQ8, at: sOff), expLut)
            for j in 0..32 {
                tmpW[j] = BlockDequant.byteToSignedI32(wQ8[sOff +% 2 +% j]) as f32
            }
            let xSlice: Span<f32> = x[xOff..(xOff +% 32)]
            acc = Math.fma32(scale, dotF32(tmpW, xSlice, count: 32), acc)
        }
        acc
    }

    /// Fused `Q4_0` × `f32` dot product over `blocks` blocks (zero `x` copy, O(1) `f16ToF32Fast` + SIMD `dotF32`).
    pub static fun dotQ4ZeroF32(_ wQ4: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 18 > wQ4.count || blocks *% 32 > x.count {
            return 0.0
        }
        var expLut = Span<f32>(stack: 32)
        LowPrecFp.fillF16ExpPowLut(&expLut)
        var acc: f32 = 0.0
        var tmpW = Span<f32>(stack: 32)
        for blk in 0..blocks {
            let sOff: usize = blk *% 18
            let xOff: usize = blk *% 32
            let scale: f32 = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(wQ4, at: sOff), expLut)
            for j in 0..16 {
                let packed: u8 = wQ4[sOff +% 2 +% j]
                tmpW[j] = (((packed & 0x0F) as i32) - 8) as f32
                tmpW[16 +% j] = ((((packed >> 4) & 0x0F) as i32) - 8) as f32
            }
            let xSlice: Span<f32> = x[xOff..(xOff +% 32)]
            acc = Math.fma32(scale, dotF32(tmpW, xSlice, count: 32), acc)
        }
        acc
    }
    /// Fused `Q8_0` × `Q8_0` integer dot product using hardware ARM64 NEON `SDOT.4S` (`Simd4<u32>.sdot`,
    /// 16 signed int8 MACs per instruction — 2 `sdot.4s` ops per 32-weight block) + O(1) `f16ToF32Fast` LUT!
    pub static fun dotQ8ZeroQ8Zero(_ a: Span<u8>, _ b: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 34 > a.count || blocks *% 34 > b.count {
            return 0.0
        }
        var expLut = Span<f32>(stack: 32)
        LowPrecFp.fillF16ExpPowLut(&expLut)
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let off: usize = blk *% 34
            let da: f32 = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(a, at: off), expLut)
            let db: f32 = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(b, at: off), expLut)
            let va0: Simd16<u8> = Simd16<u8>.load(a, at: off +% 2)
            let vb0: Simd16<u8> = Simd16<u8>.load(b, at: off +% 2)
            let va1: Simd16<u8> = Simd16<u8>.load(a, at: off +% 18)
            let vb1: Simd16<u8> = Simd16<u8>.load(b, at: off +% 18)
            let s0: Simd4<u32> = Simd4<u32>.zero().sdot(va0, vb0)
            let sumI32 = s0.sdot(va1, vb1).reduce_add() as i32
            acc = Math.fma32(da * db, sumI32 as f32, acc)
        }
        acc
    }

    /// Fused `Q4_0` × `Q8_0` integer dot product using hardware ARM64 NEON `SDOT.4S` (`Simd4<u32>.sdot`)
    /// + O(1) `f16ToF32Fast` LUT matching llama.cpp's `ggml_vec_dot_q4_0_q8_0`.
    pub static fun dotQ4ZeroQ8Zero(_ wQ4: Span<u8>, _ xQ8: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 18 > wQ4.count || blocks *% 34 > xQ8.count {
            return 0.0
        }
        var expLut = Span<f32>(stack: 32)
        LowPrecFp.fillF16ExpPowLut(&expLut)
        var acc: f32 = 0.0
        var qLo = Span<u8>(stack: 16)
        var qHi = Span<u8>(stack: 16)
        for blk in 0..blocks {
            let wOff: usize = blk *% 18
            let xOff: usize = blk *% 34
            let dw: f32 = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(wQ4, at: wOff), expLut)
            let dx: f32 = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(xQ8, at: xOff), expLut)
            for j in 0..16 {
                let p: u8 = wQ4[wOff +% 2 +% j]
                qLo[j] = ((p & 0x0F) -% 8) as u8
                qHi[j] = ((p >> 4) -% 8) as u8
            }
            let vx0: Simd16<u8> = Simd16<u8>.load(xQ8, at: xOff +% 2)
            let vx1: Simd16<u8> = Simd16<u8>.load(xQ8, at: xOff +% 18)
            let s0: Simd4<u32> = Simd4<u32>.zero().sdot(Simd16<u8>.load(qLo, at: 0), vx0)
            let sumI32 = s0.sdot(Simd16<u8>.load(qHi, at: 0), vx1).reduce_add() as i32
            acc = Math.fma32(dw * dx, sumI32 as f32, acc)
        }
        acc
    }

    /// Quantized `Q8_0` × `Q8_0` MatVec using hardware ARM64 NEON `SDOT.4S` (`rows` × `blocksPerRow * 32` weights).
    /// Pre-decodes the activation block scales `xScales[0..blocksPerRow)` once across all `rows`!
    pub static fun matVecQ8ZeroSdot(
        _ weightsQ8: Span<u8>,
        wByteOffset: usize,
        _ xQ8: Span<u8>,
        rows: usize,
        blocksPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let rowBytes: usize = blocksPerRow *% 34
        if rows > out.count || rowBytes > xQ8.count || rows > 1_048_576 || blocksPerRow > 256 {
            return false
        }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weightsQ8.count || weightsQ8.count -% wByteOffset < totalBytes {
            return false
        }
        var expLut = Span<f32>(stack: 32)
        LowPrecFp.fillF16ExpPowLut(&expLut)
        var xScales = Span<f32>(stack: 256)
        for blk in 0..blocksPerRow {
            xScales[blk] = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(xQ8, at: blk *% 34), expLut)
        }
        for r in 0..rows {
            let rBase: usize = wByteOffset +% r *% rowBytes
            var acc0: f32 = 0.0
            var acc1: f32 = 0.0
            var blk: usize = 0
            for blk +% 2 <= blocksPerRow limit 128 {
                let wOff0: usize = rBase +% blk *% 34
                let wOff1: usize = wOff0 +% 34
                let xOff0: usize = blk *% 34
                let xOff1: usize = xOff0 +% 34
                let da0: f32 = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(weightsQ8, at: wOff0), expLut)
                let da1: f32 = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(weightsQ8, at: wOff1), expLut)
                let sum0 = Simd4<u32>.zero()
                    .sdot(Simd16<u8>.load(weightsQ8, at: wOff0 +% 2), Simd16<u8>.load(xQ8, at: xOff0 +% 2))
                    .sdot(Simd16<u8>.load(weightsQ8, at: wOff0 +% 18), Simd16<u8>.load(xQ8, at: xOff0 +% 18))
                    .reduce_add() as i32
                let sum1 = Simd4<u32>.zero()
                    .sdot(Simd16<u8>.load(weightsQ8, at: wOff1 +% 2), Simd16<u8>.load(xQ8, at: xOff1 +% 2))
                    .sdot(Simd16<u8>.load(weightsQ8, at: wOff1 +% 18), Simd16<u8>.load(xQ8, at: xOff1 +% 18))
                    .reduce_add() as i32
                acc0 = Math.fma32(da0 * xScales[blk], sum0 as f32, acc0)
                acc1 = Math.fma32(da1 * xScales[blk +% 1], sum1 as f32, acc1)
                blk +%= 2
            }
            var acc: f32 = acc0 + acc1
            for blk < blocksPerRow limit 2 {
                let wOff: usize = rBase +% blk *% 34
                let xOff: usize = blk *% 34
                let da: f32 = LowPrecFp.f16ToF32Fast(BlockDequant.readU16LE(weightsQ8, at: wOff), expLut)
                let sumI32 = Simd4<u32>.zero()
                    .sdot(Simd16<u8>.load(weightsQ8, at: wOff +% 2), Simd16<u8>.load(xQ8, at: xOff +% 2))
                    .sdot(Simd16<u8>.load(weightsQ8, at: wOff +% 18), Simd16<u8>.load(xQ8, at: xOff +% 18))
                    .reduce_add() as i32
                acc = Math.fma32(da * xScales[blk], sumI32 as f32, acc)
                blk +%= 1
            }
            out[r] = acc
        }
        true
    }

    /// Quantized `Q4_0` × `Q8_0` MatVec using hardware ARM64 NEON `SDOT.4S` (`rows` × `blocksPerRow * 32` weights).
    pub static fun matVecQ4ZeroSdot(
        _ weightsQ4: Span<u8>,
        wByteOffset: usize,
        _ xQ8: Span<u8>,
        rows: usize,
        blocksPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let rowBytes: usize = blocksPerRow *% 18
        if rows > out.count || blocksPerRow *% 34 > xQ8.count || rows > 1_048_576 || blocksPerRow > 32_768 {
            return false
        }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weightsQ4.count || weightsQ4.count -% wByteOffset < totalBytes {
            return false
        }
        for r in 0..rows {
            let rStart: usize = wByteOffset +% r *% rowBytes
            out[r] = BlockDequant.dotQ4ZeroQ8Zero(weightsQ4[rStart..(rStart +% rowBytes)], xQ8, blocks: blocksPerRow)
        }
        true
    }
}

test "BlockDequant Q4_0, Q4_1, Q8_0, F16, BF16, SIMD fused dot & NEON SDOT Q8xQ8/Q4xQ8 match exact values" {
    // Q4_0 block: scale = 0.5 (f16 0x3800), nibble byte 0xA9 => lo=9-8=+1 (+0.5), hi=10-8=+2 (+1.0)
    var q4 = Span<u8>(stack: 18)
    q4[0] = 0x00
    q4[1] = 0x38
    for j in 0..16 {
        q4[2 +% j] = 0xA9
    }
    var out4 = Span<f32>(stack: 32)
    expect(BlockDequant.dequantizeQ4Zero(q4, blocks: 1, &out4))
    expect(out4[0] == 0.5 && out4[15] == 0.5 && out4[16] == 1.0 && out4[31] == 1.0)

    // Q4_1 block: scale = 1.0 (0x3C00), bias = 2.0 (0x4000), byte 0x31 => lo=1*1+2=3.0, hi=3*1+2=5.0
    var q41 = Span<u8>(stack: 20)
    q41[0] = 0x00
    q41[1] = 0x3C
    q41[2] = 0x00
    q41[3] = 0x40
    for j in 0..16 {
        q41[4 +% j] = 0x31
    }
    var out41 = Span<f32>(stack: 32)
    expect(BlockDequant.dequantizeQ4One(q41, blocks: 1, &out41))
    expect(out41[0] == 3.0 && out41[16] == 5.0)

    // Q8_0 block: scale = 0.25 (0x3400), weights[0..16) = +4 (+1.0), weights[16..32) = -2 (0xFE => -0.5)
    var q8 = Span<u8>(stack: 34)
    q8[0] = 0x00
    q8[1] = 0x34
    for j in 0..16 {
        q8[2 +% j] = 4
        q8[18 +% j] = 0xFE
    }
    var out8 = Span<f32>(stack: 32)
    expect(BlockDequant.dequantizeQ8Zero(q8, blocks: 1, &out8))
    expect(out8[0] == 1.0 && out8[16] == -0.5)

    // Fused Q8_0 & Q4_0 dot products against all-2.0 activation vector
    var x = Span<f32>(stack: 32)
    for j in 0..32 {
        x[j] = 2.0
    }
    // Q8_0 dot: 16*(1.0*2.0) + 16*(-0.5*2.0) = 32 - 16 = 16.0
    expect(BlockDequant.dotQ8ZeroF32(q8, x, blocks: 1) == 16.0)
    // Q4_0 dot: 16*(0.5*2.0) + 16*(1.0*2.0) = 16 + 32 = 48.0
    expect(BlockDequant.dotQ4ZeroF32(q4, x, blocks: 1) == 48.0)

    // Hardware NEON SDOT Q8_0 x Q8_0 & Q4_0 x Q8_0 (xQ8: scale=1.0 0x3C00, all weights=+2)
    var xQ8 = Span<u8>(stack: 34)
    xQ8[0] = 0x00
    xQ8[1] = 0x3C
    for j in 0..32 {
        xQ8[2 +% j] = 2
    }
    expect(BlockDequant.dotQ8ZeroQ8Zero(q8, xQ8, blocks: 1) == 16.0)
    expect(BlockDequant.dotQ4ZeroQ8Zero(q4, xQ8, blocks: 1) == 48.0)

    // Rejects truncated input cleanly
    expect(!BlockDequant.dequantizeQ4Zero(q4, blocks: 2, &out4))
}
