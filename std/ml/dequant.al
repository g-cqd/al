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

use al.std.core.endian
use al.std.ml.low_prec_fp
use al.std.ml.sdot_kernels

/// Multi-target `f32` vector dot product (`target(scalar)` reference spec).
@target(scalar)
pub fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
spec {
    effects no_alloc, no_recursion
    requires count <= a.count && count <= b.count
} {
    var acc: f32 = 0.0
    var i: usize = 0
    while i < count limit 1_048_576 {
        acc = Math.fma32(a[i], b[i], acc)
        i +%= 1
    }
    acc
}

/// WebAssembly SIMD128 4-wide `f32x4` (`mul`+`add`, zero `fmaf` import) specialization of `dotF32`.
@target(wasm_simd)
pub fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
spec {
    effects no_alloc, no_recursion
    requires count <= a.count && count <= b.count
} {
    var v0 = Simd4<f32>.splat(0.0)
    var v1 = Simd4<f32>.splat(0.0)
    var i: usize = 0
    while i +% 8 <= count limit 131_072 {
        v0 = v0.add(Simd4<f32>.load(a, at: i).mul(Simd4<f32>.load(b, at: i)))
        v1 = v1.add(Simd4<f32>.load(a, at: i +% 4).mul(Simd4<f32>.load(b, at: i +% 4)))
        i +%= 8
    }
    var vAcc: Simd4<f32> = v0.add(v1)
    while i +% 4 <= count limit 2 {
        vAcc = vAcc.add(Simd4<f32>.load(a, at: i).mul(Simd4<f32>.load(b, at: i)))
        i +%= 4
    }
    var acc: f32 = vAcc.reduceAdd()
    while i < count limit 4 {
        acc += a[i] * b[i]
        i +%= 1
    }
    acc
}

/// Single-proxy SIMD (`NEON`/`AVX2`/`AVX-512`/`RVV`) 4-wide FMA specialization of `dotF32`.
@target(simd)
pub fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
spec {
    effects no_alloc, no_recursion
    requires count <= a.count && count <= b.count
} {
    var vAcc = Simd4<f32>.splat(0.0)
    var i: usize = 0
    while i +% 4 <= count limit 262_144 {
        vAcc = Simd4<f32>.load(a, at: i).fma(Simd4<f32>.load(b, at: i), vAcc)
        i +%= 4
    }
    var acc: f32 = vAcc.reduceAdd()
    while i < count limit 4 {
        acc = Math.fma32(a[i], b[i], acc)
        i +%= 1
    }
    acc
}

/// Pure byte-offset block dequantizers and fused quantized dot products matching GGML & Basalt byte-for-byte.
pub struct BlockDequant: Sendable {
    /// Reads a little-endian `u16` from `src[off..off+2)` without alignment assumptions, backed by [[Endian.loadLE16]].
    private static fun readU16LE(_ src: Span<u8>, at off: usize) -> u16
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 2 <= src.count && src.count <= 1_000_000_000
    } {
        Endian.loadLE16(src, at: off)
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

    /// Dequantizes `blocks` contiguous GGML `Q4_0` blocks (`18` bytes -> `32` `f32` values each) via 4-wide NEON `FMUL.4S` + `ST1.4S`.
    /// Layout: `[0..2)` `f16` scale `d`, `[2..18)` 16 packed bytes where low nibbles fill `0..15` and high nibbles fill `16..31`, centered by `-8`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun dequantizeQ4Zero(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 18 > src.count || blocks *% 32 > out.count {
            return false
        }
        for blk in 0..blocks {
            let sOff: usize = blk *% 18
            let dOff: usize = blk *% 32
            let vScale = Simd4<f32>.splat(BlockDequant.f16Scale(BlockDequant.readU16LE(src, at: sOff)))
            var j: usize = 0
            while j < 16 limit 4 {
                let p0: u8 = src[sOff +% 2 +% j]
                let p1: u8 = src[sOff +% 3 +% j]
                let p2: u8 = src[sOff +% 4 +% j]
                let p3: u8 = src[sOff +% 5 +% j]
                Simd4<f32>.make((((p0 & 0x0F) as i32) - 8) as f32, (((p1 & 0x0F) as i32) - 8) as f32, (((p2 & 0x0F) as i32) - 8) as f32, (((p3 & 0x0F) as i32) - 8) as f32).mul(vScale).store(&out, at: dOff +% j)
                Simd4<f32>.make(((((p0 >> 4) & 0x0F) as i32) - 8) as f32, ((((p1 >> 4) & 0x0F) as i32) - 8) as f32, ((((p2 >> 4) & 0x0F) as i32) - 8) as f32, ((((p3 >> 4) & 0x0F) as i32) - 8) as f32).mul(vScale).store(&out, at: dOff +% 16 +% j)
                j +%= 4
            }
        }
        true
    }

    /// Dequantizes `blocks` contiguous GGML `Q4_1` blocks (`20` bytes -> `32` `f32` values each) via 4-wide NEON `FMLA.4S` + `ST1.4S`.
    /// Layout: `[0..2)` `f16` scale `d`, `[2..4)` `f16` bias `m`, `[4..20)` 16 packed unsigned nibble bytes.
    pub static fun dequantizeQ4One(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 20 > src.count || blocks *% 32 > out.count { return false }
        for blk in 0..blocks {
            let sOff: usize = blk *% 20
            let dOff: usize = blk *% 32
            let vScale = Simd4<f32>.splat(BlockDequant.f16Scale(BlockDequant.readU16LE(src, at: sOff)))
            let vBias = Simd4<f32>.splat(BlockDequant.f16Scale(BlockDequant.readU16LE(src, at: sOff +% 2)))
            var j: usize = 0
            while j < 16 limit 4 {
                let p0: u8 = src[sOff +% 4 +% j]
                let p1: u8 = src[sOff +% 5 +% j]
                let p2: u8 = src[sOff +% 6 +% j]
                let p3: u8 = src[sOff +% 7 +% j]
                Simd4<f32>.make((p0 & 0x0F) as f32, (p1 & 0x0F) as f32, (p2 & 0x0F) as f32, (p3 & 0x0F) as f32).fma(vScale, vBias).store(&out, at: dOff +% j)
                Simd4<f32>.make(((p0 >> 4) & 0x0F) as f32, ((p1 >> 4) & 0x0F) as f32, ((p2 >> 4) & 0x0F) as f32, ((p3 >> 4) & 0x0F) as f32).fma(vScale, vBias).store(&out, at: dOff +% 16 +% j)
                j +%= 4
            }
        }
        true
    }

    /// Dequantizes `blocks` contiguous GGML `Q8_0` blocks (`34` bytes -> `32` `f32` values each) via 4-wide NEON `FMUL.4S` + `ST1.4S`.
    /// Layout: `[0..2)` `f16` scale `d`, `[2..34)` 32 signed `i8` weights.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun dequantizeQ8Zero(_ src: Span<u8>, blocks: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 34 > src.count || blocks *% 32 > out.count { return false }
        for blk in 0..blocks {
            let sOff: usize = blk *% 34
            let dOff: usize = blk *% 32
            let vScale = Simd4<f32>.splat(BlockDequant.f16Scale(BlockDequant.readU16LE(src, at: sOff)))
            var j: usize = 0
            while j < 32 limit 8 {
                Simd4<f32>.make(
                    BlockDequant.byteToSignedI32(src[sOff +% 2 +% j]) as f32,
                    BlockDequant.byteToSignedI32(src[sOff +% 3 +% j]) as f32,
                    BlockDequant.byteToSignedI32(src[sOff +% 4 +% j]) as f32,
                    BlockDequant.byteToSignedI32(src[sOff +% 5 +% j]) as f32
                ).mul(vScale).store(&out, at: dOff +% j)
                j +%= 4
            }
        }
        true
    }

    /// Dequantizes `count` little-endian IEEE-754 `f16` values into `out[0..count)` using 4-wide NEON `FCVTL` (`Simd4<f32>.loadF16`).
    pub static fun dequantizeF16(_ src: Span<u8>, count: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > 4_194_304 || count *% 2 > src.count || count > out.count {
            return false
        }
        var i: usize = 0
        while i +% 4 <= count limit 1_048_576 {
            Simd4<f32>.loadF16(src, at: i *% 2).store(&out, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            out[i] = Math.f16BitsToF32(BlockDequant.readU16LE(src, at: i *% 2))
            i +%= 1
        }
        true
    }

    /// Dequantizes `count` little-endian `bf16` values into `out[0..count)` using 4-wide hardware `FMOV` (`Math.bitsToF32`) + `ST1.4S`.
    pub static fun dequantizeBf16(_ src: Span<u8>, count: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > 4_194_304 || count *% 2 > src.count || count > out.count {
            return false
        }
        var i: usize = 0
        while i +% 4 <= count limit 1_048_576 {
            let bOff: usize = i *% 2
            let v = Simd4<f32>.make(
                Math.bitsToF32((BlockDequant.readU16LE(src, at: bOff) as u32) << 16),
                Math.bitsToF32((BlockDequant.readU16LE(src, at: bOff +% 2) as u32) << 16),
                Math.bitsToF32((BlockDequant.readU16LE(src, at: bOff +% 4) as u32) << 16),
                Math.bitsToF32((BlockDequant.readU16LE(src, at: bOff +% 6) as u32) << 16)
            )
            v.store(&out, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            out[i] = Math.bitsToF32((BlockDequant.readU16LE(src, at: i *% 2) as u32) << 16)
            i +%= 1
        }
        true
    }

    /// Fused `Q8_0` × `f32` dot product over `blocks` blocks (hardware `FCVT` + dual-accumulator NEON `FMLA.4S`, zero stack temp).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun dotQ8ZeroF32(_ wQ8: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 34 > wQ8.count || blocks *% 32 > x.count { return 0.0 }
        var acc: f32 = 0.0
        for blk in 0..blocks {
            let sOff: usize = blk *% 34
            let xOff: usize = blk *% 32
            let scale: f32 = BlockDequant.f16Scale(BlockDequant.readU16LE(wQ8, at: sOff))
            var v0 = Simd4<f32>.splat(0.0)
            var v1 = Simd4<f32>.splat(0.0)
            var j: usize = 0
            while j < 32 limit 4 {
                let w0 = Simd4<f32>.make(BlockDequant.byteToSignedI32(wQ8[sOff +% 2 +% j]) as f32, BlockDequant.byteToSignedI32(wQ8[sOff +% 3 +% j]) as f32, BlockDequant.byteToSignedI32(wQ8[sOff +% 4 +% j]) as f32, BlockDequant.byteToSignedI32(wQ8[sOff +% 5 +% j]) as f32)
                let w1 = Simd4<f32>.make(BlockDequant.byteToSignedI32(wQ8[sOff +% 6 +% j]) as f32, BlockDequant.byteToSignedI32(wQ8[sOff +% 7 +% j]) as f32, BlockDequant.byteToSignedI32(wQ8[sOff +% 8 +% j]) as f32, BlockDequant.byteToSignedI32(wQ8[sOff +% 9 +% j]) as f32)
                v0 = w0.fma(Simd4<f32>.load(x, at: xOff +% j), v0)
                v1 = w1.fma(Simd4<f32>.load(x, at: xOff +% j +% 4), v1)
                j +%= 8
            }
            acc = Math.fma32(scale, v0.add(v1).reduceAdd(), acc)
        }
        acc
    }

    @inline(always)
    private @target(wasm_simd) static fun dotQ4BlockF32(_ tmpW: Span<f32>, _ x: Span<f32>, xOff: usize) -> f32
    spec { effects no_alloc, no_recursion; requires tmpW.count >= 32 && xOff <= 1_000_000_000 && xOff + 32 <= x.count } {
        var v0: Simd4<f32> = Simd4<f32>.load(tmpW, at: 0).mul(Simd4<f32>.load(x, at: xOff))
        var v1: Simd4<f32> = Simd4<f32>.load(tmpW, at: 4).mul(Simd4<f32>.load(x, at: xOff +% 4))
        v0 = v0.add(Simd4<f32>.load(tmpW, at: 8).mul(Simd4<f32>.load(x, at: xOff +% 8)))
        v1 = v1.add(Simd4<f32>.load(tmpW, at: 12).mul(Simd4<f32>.load(x, at: xOff +% 12)))
        v0 = v0.add(Simd4<f32>.load(tmpW, at: 16).mul(Simd4<f32>.load(x, at: xOff +% 16)))
        v1 = v1.add(Simd4<f32>.load(tmpW, at: 20).mul(Simd4<f32>.load(x, at: xOff +% 20)))
        v0 = v0.add(Simd4<f32>.load(tmpW, at: 24).mul(Simd4<f32>.load(x, at: xOff +% 24)))
        v1 = v1.add(Simd4<f32>.load(tmpW, at: 28).mul(Simd4<f32>.load(x, at: xOff +% 28)))
        v0.add(v1).reduceAdd()
    }

    @inline(always)
    private @target(scalar) static fun dotQ4BlockF32(_ tmpW: Span<f32>, _ x: Span<f32>, xOff: usize) -> f32
    spec { effects no_alloc, no_recursion; requires tmpW.count >= 32 && xOff <= 1_000_000_000 && xOff + 32 <= x.count } {
        var v0: Simd4<f32> = Simd4<f32>.load(tmpW, at: 0).mul(Simd4<f32>.load(x, at: xOff))
        var v1: Simd4<f32> = Simd4<f32>.load(tmpW, at: 4).mul(Simd4<f32>.load(x, at: xOff +% 4))
        v0 = Simd4<f32>.load(tmpW, at: 8).fma(Simd4<f32>.load(x, at: xOff +% 8), v0)
        v1 = Simd4<f32>.load(tmpW, at: 12).fma(Simd4<f32>.load(x, at: xOff +% 12), v1)
        v0 = Simd4<f32>.load(tmpW, at: 16).fma(Simd4<f32>.load(x, at: xOff +% 16), v0)
        v1 = Simd4<f32>.load(tmpW, at: 20).fma(Simd4<f32>.load(x, at: xOff +% 20), v1)
        v0 = Simd4<f32>.load(tmpW, at: 24).fma(Simd4<f32>.load(x, at: xOff +% 24), v0)
        v1 = Simd4<f32>.load(tmpW, at: 28).fma(Simd4<f32>.load(x, at: xOff +% 28), v1)
        v0.add(v1).reduceAdd()
    }

    @inline(always)
    private @target(wasm_simd) static fun f16Scale(_ bits: u16) -> f32
    spec { effects no_alloc, no_recursion } {
        LowPrecFp.f16ToF32(bits)
    }

    @inline(always)
    private @target(scalar) static fun f16Scale(_ bits: u16) -> f32
    spec { effects no_alloc, no_recursion } {
        Math.f16BitsToF32(bits)
    }

    /// Fused `Q4_0` × `f32` dot product over `blocks` blocks (hardware `FMLA.4S` / `VFMADD` / WASM `f32x4.mul+add`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun dotQ4ZeroF32(_ wQ4: Span<u8>, _ x: Span<f32>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if blocks > 1_048_576 || blocks *% 18 > wQ4.count || blocks *% 32 > x.count {
            return 0.0
        }
        var acc: f32 = 0.0
        var tmpW = Span<f32>(stack: 32)
        for blk in 0..blocks {
            let sOff: usize = blk *% 18
            let xOff: usize = blk *% 32
            let scale: f32 = BlockDequant.f16Scale(BlockDequant.readU16LE(wQ4, at: sOff))
            for j in 0..16 {
                let packed: u8 = wQ4[sOff +% 2 +% j]
                tmpW[j] = (((packed & 0x0F) as i32) - 8) as f32
                tmpW[16 +% j] = ((((packed >> 4) & 0x0F) as i32) - 8) as f32
            }
            acc += scale * BlockDequant.dotQ4BlockF32(tmpW, x, xOff: xOff)
        }
        acc
    }
    /// Fused `Q8_0` × `Q8_0` integer dot product (delegates to `SdotKernels.dotQ8ZeroQ8Zero`).
    pub static fun dotQ8ZeroQ8Zero(_ a: Span<u8>, _ b: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        SdotKernels.dotQ8ZeroQ8Zero(a, b, blocks: blocks)
    }

    /// Fused `Q4_0` × `Q8_0` integer dot product using `vqtbl1q` + `SDOT.4S` (delegates to `SdotKernels.dotQ4ZeroQ8Zero`).
    pub static fun dotQ4ZeroQ8Zero(_ wQ4: Span<u8>, _ xQ8: Span<u8>, blocks: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        SdotKernels.dotQ4ZeroQ8Zero(wQ4, xQ8, blocks: blocks)
    }

    /// Quantized `Q8_0` × `Q8_0` MatVec using `SDOT.4S` (delegates to `SdotKernels.matVecQ8ZeroSdot`).
    pub static fun matVecQ8ZeroSdot(
        _ weightsQ8: Span<u8>, wByteOffset: usize, _ xQ8: Span<u8>, rows: usize, blocksPerRow: usize, out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        SdotKernels.matVecQ8ZeroSdot(weightsQ8, wByteOffset: wByteOffset, xQ8, rows: rows, blocksPerRow: blocksPerRow, &out)
    }

    /// Quantized `Q4_0` × `Q8_0` MatVec using `vqtbl1q` + `SDOT.4S` (delegates to `SdotKernels.matVecQ4ZeroSdot`).
    pub static fun matVecQ4ZeroSdot(
        _ weightsQ4: Span<u8>, wByteOffset: usize, _ xQ8: Span<u8>, rows: usize, blocksPerRow: usize, out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        SdotKernels.matVecQ4ZeroSdot(weightsQ4, wByteOffset: wByteOffset, xQ8, rows: rows, blocksPerRow: blocksPerRow, &out)
    }

    /// Single-proxy `@target(simd)` packed FP16 dot product (`FEAT_FHM`: `fmlal` + `fmlal2`, 8 FP16 pairs/iter).
    pub @target(simd) static fun dotF16Packed(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec { effects no_alloc, no_recursion; requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576 } {
        var vAcc = Simd4<f32>.splat(0.0)
        var i: usize = 0
        while i +% 4 <= pairCount limit 262_144 {
            let va: Simd4<u32> = Simd4<u32>.load(a, at: i)
            let vb: Simd4<u32> = Simd4<u32>.load(b, at: i)
            vAcc = vAcc.fmlal(va, vb).fmlal2(va, vb)
            i +%= 4
        }
        var acc: f32 = vAcc.reduceAdd()
        while i < pairCount limit 4 {
            let aw: u32 = a[i]
            let bw: u32 = b[i]
            acc = Math.fma32(Math.f16BitsToF32((aw >> 16) as u16), Math.f16BitsToF32((bw >> 16) as u16), Math.fma32(Math.f16BitsToF32((aw & 0xFFFF) as u16), Math.f16BitsToF32((bw & 0xFFFF) as u16), acc))
            i +%= 1
        }
        acc
    }

    /// Single-proxy `@target(scalar)` packed FP16 dot product fallback.
    pub @target(scalar) static fun dotF16Packed(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec { effects no_alloc, no_recursion; requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576 } {
        var acc: f32 = 0.0
        var i: usize = 0
        while i < pairCount limit 1_048_576 {
            let aw: u32 = a[i]
            let bw: u32 = b[i]
            acc = Math.fma32(Math.f16BitsToF32((aw >> 16) as u16), Math.f16BitsToF32((bw >> 16) as u16), Math.fma32(Math.f16BitsToF32((aw & 0xFFFF) as u16), Math.f16BitsToF32((bw & 0xFFFF) as u16), acc))
            i +%= 1
        }
        acc
    }

    /// Single-proxy `@target(simd)` packed BF16 dot product (`FEAT_BF16`: `bfdot`, 8 BF16 pairs/iter).
    pub @target(simd) static fun dotBf16Packed(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec { effects no_alloc, no_recursion; requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576 } {
        var vAcc = Simd4<f32>.splat(0.0)
        var i: usize = 0
        while i +% 4 <= pairCount limit 262_144 {
            vAcc = vAcc.bfdot(Simd4<u32>.load(a, at: i), Simd4<u32>.load(b, at: i))
            i +%= 4
        }
        var acc: f32 = vAcc.reduceAdd()
        while i < pairCount limit 4 {
            let aw: u32 = a[i]
            let bw: u32 = b[i]
            acc += Math.bitsToF32((aw & 0xFFFF) << 16) * Math.bitsToF32((bw & 0xFFFF) << 16) + Math.bitsToF32(aw & 0xFFFF_0000) * Math.bitsToF32(bw & 0xFFFF_0000)
            i +%= 1
        }
        acc
    }

    /// Single-proxy `@target(scalar)` packed BF16 dot product fallback.
    pub @target(scalar) static fun dotBf16Packed(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec { effects no_alloc, no_recursion; requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576 } {
        var acc: f32 = 0.0
        var i: usize = 0
        while i < pairCount limit 1_048_576 {
            let aw: u32 = a[i]
            let bw: u32 = b[i]
            acc += Math.bitsToF32((aw & 0xFFFF) << 16) * Math.bitsToF32((bw & 0xFFFF) << 16) + Math.bitsToF32(aw & 0xFFFF_0000) * Math.bitsToF32(bw & 0xFFFF_0000)
            i +%= 1
        }
        acc
    }
}

test "BlockDequant Q4_0, Q4_1, Q8_0, F16, BF16, SIMD fused dot & NEON SDOT Q8xQ8/Q4xQ8 match exact values" {
    var q4 = Span<u8>(stack: 18)
    q4[0] = 0x00
    q4[1] = 0x38
    for j in 0..16 { q4[2 +% j] = 0xA9 }
    var out4 = Span<f32>(stack: 32)
    expect(BlockDequant.dequantizeQ4Zero(q4, blocks: 1, &out4) && out4[0] == 0.5 && out4[16] == 1.0 && out4[31] == 1.0)
    var q41 = Span<u8>(stack: 20)
    q41[1] = 0x3C
    q41[3] = 0x40
    for j in 0..16 { q41[4 +% j] = 0x31 }
    var out41 = Span<f32>(stack: 32)
    expect(BlockDequant.dequantizeQ4One(q41, blocks: 1, &out41) && out41[0] == 3.0 && out41[16] == 5.0)
    var q8 = Span<u8>(stack: 34)
    q8[1] = 0x34
    for j in 0..16 {
        q8[2 +% j] = 4
        q8[18 +% j] = 0xFE
    }
    var out8 = Span<f32>(stack: 32)
    expect(BlockDequant.dequantizeQ8Zero(q8, blocks: 1, &out8) && out8[0] == 1.0 && out8[16] == -0.5)
    var x = Span<f32>(stack: 32)
    for j in 0..32 { x[j] = 2.0 }
    expect(BlockDequant.dotQ8ZeroF32(q8, x, blocks: 1) == 16.0 && BlockDequant.dotQ4ZeroF32(q4, x, blocks: 1) == 48.0)
    var xQ8 = Span<u8>(stack: 34)
    xQ8[1] = 0x3C
    for j in 0..32 { xQ8[2 +% j] = 2 }
    expect(BlockDequant.dotQ8ZeroQ8Zero(q8, xQ8, blocks: 1) == 16.0 && BlockDequant.dotQ4ZeroQ8Zero(q4, xQ8, blocks: 1) == 48.0)

    // Also test F16 (1.0,-2.5,0.5,4.0,-1.0) and BF16 (1.0,-3.5,2.0,-0.5,8.0) 4-wide NEON + scalar tail
    let f16Buf: Span<u8> = [0x00, 0x3C, 0x00, 0xC1, 0x00, 0x38, 0x00, 0x44, 0x00, 0xBC]
    var outF16 = Span<f32>(stack: 5)
    expect(BlockDequant.dequantizeF16(f16Buf, count: 5, &outF16))
    expect(outF16[0] == 1.0 && outF16[1] == -2.5 && outF16[2] == 0.5 && outF16[3] == 4.0 && outF16[4] == -1.0)
    let bfBuf: Span<u8> = [0x80, 0x3F, 0x60, 0xC0, 0x00, 0x40, 0x00, 0xBF, 0x00, 0x41]
    var outBf = Span<f32>(stack: 5)
    expect(BlockDequant.dequantizeBf16(bfBuf, count: 5, &outBf))
    expect(outBf[0] == 1.0 && outBf[1] == -3.5 && outBf[2] == 2.0 && outBf[3] == -0.5 && outBf[4] == 8.0)
    expect(!BlockDequant.dequantizeQ4Zero(q4, blocks: 2, &out4))

    // Differential parity for FEAT_FHM dotF16Packed & FEAT_BF16 dotBf16Packed across [0, 1, 4, 7, 8, 17, 64] pairs
    var fpA = Span<u32>(stack: 64)
    var fpB = Span<u32>(stack: 64)
    var bfA = Span<u32>(stack: 64)
    var bfB = Span<u32>(stack: 64)
    for k in 0..64 {
        let loA: f32 = (((k *% 5 +% 1) % 13) as f32 - 6.0) * 0.25
        let hiA: f32 = (((k *% 3 +% 2) % 11) as f32 - 5.0) * 0.25
        let loB: f32 = (((k *% 7 +% 3) % 9) as f32 - 4.0) * 0.5
        let hiB: f32 = (((k *% 11 +% 4) % 7) as f32 - 3.0) * 0.5
        fpA[k] = (Math.f32ToF16Bits(loA) as u32) | ((Math.f32ToF16Bits(hiA) as u32) << 16)
        fpB[k] = (Math.f32ToF16Bits(loB) as u32) | ((Math.f32ToF16Bits(hiB) as u32) << 16)
        bfA[k] = (Math.f32ToBits(loA) >> 16) | (Math.f32ToBits(hiA) & 0xFFFF_0000)
        bfB[k] = (Math.f32ToBits(loB) >> 16) | (Math.f32ToBits(hiB) & 0xFFFF_0000)
    }
    let lengths: Span<usize> = [0, 1, 4, 7, 8, 17, 64]
    for li in 0..7 {
        let n: usize = lengths[li]
        var refF16: f32 = 0.0
        var refBf16: f32 = 0.0
        for k in 0..n {
            let aw: u32 = fpA[k]
            let bw: u32 = fpB[k]
            refF16 = Math.fma32(Math.f16BitsToF32((aw >> 16) as u16), Math.f16BitsToF32((bw >> 16) as u16),
                Math.fma32(Math.f16BitsToF32((aw & 0xFFFF) as u16), Math.f16BitsToF32((bw & 0xFFFF) as u16), refF16))
            let ba: u32 = bfA[k]
            let bb: u32 = bfB[k]
            refBf16 += Math.bitsToF32((ba & 0xFFFF) << 16) * Math.bitsToF32((bb & 0xFFFF) << 16)
                + Math.bitsToF32(ba & 0xFFFF_0000) * Math.bitsToF32(bb & 0xFFFF_0000)
        }
        expect(Math.abs32(BlockDequant.dotF16Packed(fpA, fpB, pairCount: n) - refF16) < 0.0001)
        expect(Math.abs32(BlockDequant.dotBf16Packed(bfA, bfB, pairCount: n) - refBf16) < 0.0001)
    }
}
