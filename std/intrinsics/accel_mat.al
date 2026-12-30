/// Single Transparent Matrix & Quantized Dot-Product Acceleration Proxy (`proven mod al.std.intrinsics.accel_mat`).
///
/// Consumers call **one canonical entry point** without checking ISA flags:
/// - `AlAccelMat.gemmI8Tile2x2` — 2x2 signed int8 GEMM micro-tile (`8` K-columns per ARM64 `smmla`);
/// - `AlAccelMat.gemmU8Tile2x2` — 2x2 unsigned uint8 GEMM micro-tile (`8` K-columns per ARM64 `ummla`);
/// - `AlAccelMat.dotU8I8` — unsigned x signed byte dot product (`16` elements per ARM64 `usdot`);
/// - `AlAccelMat.dotBf16Packed` — packed BF16 dot product (`8` BF16 elements per ARM64 `bfdot`);
/// - `AlAccelMat.dotFp16Packed` — packed FP16 dot product (`8` FP16 elements per ARM64 `fmlal` + `fmlal2`).
///
/// Lowers directly to hardware `FEAT_I8MM` / `FEAT_BF16` / `FEAT_FHM` instructions on Apple Silicon M2–M6 /
/// ARMv8.6-A and portable SIMD/scalar code on x86_64, RISC-V 64, and WASM32 with zero allocations.
///
/// ```al
/// let a: Span<u8> = [200, 100, 50, 25]
/// let b: Span<u8> = [2, 0xFF, 4, 0xFE]
/// expect(AlAccelMat.dotU8I8(a, b, count: 4) == 450)
/// ```
proven mod al.std.intrinsics.accel_mat

/// Single transparent proxy for quantized matrix micro-tiles and packed half/bfloat16 dot products.
pub struct AlAccelMat: Sendable {
    /// Sign-extends an unsigned byte `0..255` to signed `i32` (`-128..127`).
    private static fun sx8(_ byte: u8) -> i32
    spec { effects no_alloc, no_recursion } {
        (byte as i8) as i32
    }

    /// Loads 8 bytes from `row0[at..at+8)` into lanes `0..7` and `row1[at..at+8)` into lanes `8..15`.
    @inline(always)
    private static fun packTwoRows8(_ row0: Span<u8>, _ row1: Span<u8>, at k: usize) -> Simd16<u8>
    spec {
        effects no_alloc, no_recursion
        requires k <= 1_048_576 && k + 8 <= row0.count && k + 8 <= row1.count
    } {
        Simd16<u8>.make(
            row0[k], row0[k +% 1], row0[k +% 2], row0[k +% 3],
            row0[k +% 4], row0[k +% 5], row0[k +% 6], row0[k +% 7],
            row1[k], row1[k +% 1], row1[k +% 2], row1[k +% 3],
            row1[k +% 4], row1[k +% 5], row1[k +% 6], row1[k +% 7]
        )
    }

    /// Packs two `f32` values into one packed BF16 `u32` word (`lo` in bits `0..15`, `hi` in bits `16..31`).
    pub static fun packBf16Pair(_ lo: f32, _ hi: f32) -> u32
    spec { effects no_alloc, no_recursion } {
        (Math.f32ToBits(lo) >> 16) | (Math.f32ToBits(hi) & 0xFFFF_0000)
    }

    /// Packs two `f32` values into one packed IEEE-754 FP16 `u32` word (`evenLo` in bits `0..15`, `oddHi` in bits `16..31`).
    pub static fun packFp16Pair(_ evenLo: f32, _ oddHi: f32) -> u32
    spec { effects no_alloc, no_recursion } {
        (Math.f32ToF16Bits(evenLo) as u32) | ((Math.f32ToF16Bits(oddHi) as u32) << 16)
    }

    // MARK: - 1. 2x2 Signed Int8 GEMM Micro-Tile (`gemmI8Tile2x2`, 8 K-cols per `smmla`)

    /// Computes a 2x2 signed int8 matrix-multiply tile:
    /// `outC[0] = dot(aRow0, bRow0)`, `outC[1] = dot(aRow0, bRow1)`,
    /// `outC[2] = dot(aRow1, bRow0)`, `outC[3] = dot(aRow1, bRow1)` using `Simd4<u32>.smmla`.
    pub static fun gemmI8Tile2x2(
        _ aRow0: Span<u8>, _ aRow1: Span<u8>,
        _ bRow0: Span<u8>, _ bRow1: Span<u8>,
        kLen: usize, outC: inout Span<i32>
    )
    spec {
        effects no_alloc, no_recursion
        requires kLen <= aRow0.count && kLen <= aRow1.count
        requires kLen <= bRow0.count && kLen <= bRow1.count
        requires kLen <= 1_048_576 && outC.count >= 4
    } {
        var acc = Simd4<u32>.splat(0)
        var k: usize = 0
        while k +% 8 <= kLen limit 131_072 {
            let va: Simd16<u8> = AlAccelMat.packTwoRows8(aRow0, aRow1, at: k)
            let vb: Simd16<u8> = AlAccelMat.packTwoRows8(bRow0, bRow1, at: k)
            acc = acc.smmla(va, vb)
            k +%= 8
        }
        var c00 = acc.lane(0) as i32
        var c01 = acc.lane(1) as i32
        var c10 = acc.lane(2) as i32
        var c11 = acc.lane(3) as i32
        while k < kLen limit 8 {
            let a0: i32 = AlAccelMat.sx8(aRow0[k])
            let a1: i32 = AlAccelMat.sx8(aRow1[k])
            let b0: i32 = AlAccelMat.sx8(bRow0[k])
            let b1: i32 = AlAccelMat.sx8(bRow1[k])
            c00 +%= a0 *% b0
            c01 +%= a0 *% b1
            c10 +%= a1 *% b0
            c11 +%= a1 *% b1
            k +%= 1
        }
        outC[0] = c00
        outC[1] = c01
        outC[2] = c10
        outC[3] = c11
    }

    /// Exact scalar reference for `gemmI8Tile2x2` (differential parity testing).
    pub static fun gemmI8Tile2x2Scalar(
        _ aRow0: Span<u8>, _ aRow1: Span<u8>,
        _ bRow0: Span<u8>, _ bRow1: Span<u8>,
        kLen: usize, outC: inout Span<i32>
    )
    spec {
        effects no_alloc, no_recursion
        requires kLen <= aRow0.count && kLen <= aRow1.count
        requires kLen <= bRow0.count && kLen <= bRow1.count
        requires kLen <= 1_048_576 && outC.count >= 4
    } {
        var c00: i32 = 0
        var c01: i32 = 0
        var c10: i32 = 0
        var c11: i32 = 0
        var k: usize = 0
        while k < kLen limit 1_048_576 {
            let a0: i32 = AlAccelMat.sx8(aRow0[k])
            let a1: i32 = AlAccelMat.sx8(aRow1[k])
            let b0: i32 = AlAccelMat.sx8(bRow0[k])
            let b1: i32 = AlAccelMat.sx8(bRow1[k])
            c00 +%= a0 *% b0
            c01 +%= a0 *% b1
            c10 +%= a1 *% b0
            c11 +%= a1 *% b1
            k +%= 1
        }
        outC[0] = c00
        outC[1] = c01
        outC[2] = c10
        outC[3] = c11
    }

    // MARK: - 2. 2x2 Unsigned Uint8 GEMM Micro-Tile (`gemmU8Tile2x2`, 8 K-cols per `ummla`)

    /// Computes a 2x2 unsigned uint8 matrix-multiply tile using `Simd4<u32>.ummla` (`8` columns per instruction).
    pub static fun gemmU8Tile2x2(
        _ aRow0: Span<u8>, _ aRow1: Span<u8>,
        _ bRow0: Span<u8>, _ bRow1: Span<u8>,
        kLen: usize, outC: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires kLen <= aRow0.count && kLen <= aRow1.count
        requires kLen <= bRow0.count && kLen <= bRow1.count
        requires kLen <= 1_048_576 && outC.count >= 4
    } {
        var acc = Simd4<u32>.splat(0)
        var k: usize = 0
        while k +% 8 <= kLen limit 131_072 {
            let va: Simd16<u8> = AlAccelMat.packTwoRows8(aRow0, aRow1, at: k)
            let vb: Simd16<u8> = AlAccelMat.packTwoRows8(bRow0, bRow1, at: k)
            acc = acc.ummla(va, vb)
            k +%= 8
        }
        var c00: u32 = acc.lane(0)
        var c01: u32 = acc.lane(1)
        var c10: u32 = acc.lane(2)
        var c11: u32 = acc.lane(3)
        while k < kLen limit 8 {
            let a0 = aRow0[k] as u32
            let a1 = aRow1[k] as u32
            let b0 = bRow0[k] as u32
            let b1 = bRow1[k] as u32
            c00 +%= a0 *% b0
            c01 +%= a0 *% b1
            c10 +%= a1 *% b0
            c11 +%= a1 *% b1
            k +%= 1
        }
        outC[0] = c00
        outC[1] = c01
        outC[2] = c10
        outC[3] = c11
    }

    /// Exact scalar reference for `gemmU8Tile2x2` (differential parity testing).
    pub static fun gemmU8Tile2x2Scalar(
        _ aRow0: Span<u8>, _ aRow1: Span<u8>,
        _ bRow0: Span<u8>, _ bRow1: Span<u8>,
        kLen: usize, outC: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires kLen <= aRow0.count && kLen <= aRow1.count
        requires kLen <= bRow0.count && kLen <= bRow1.count
        requires kLen <= 1_048_576 && outC.count >= 4
    } {
        var c00: u32 = 0
        var c01: u32 = 0
        var c10: u32 = 0
        var c11: u32 = 0
        var k: usize = 0
        while k < kLen limit 1_048_576 {
            let a0 = aRow0[k] as u32
            let a1 = aRow1[k] as u32
            let b0 = bRow0[k] as u32
            let b1 = bRow1[k] as u32
            c00 +%= a0 *% b0
            c01 +%= a0 *% b1
            c10 +%= a1 *% b0
            c11 +%= a1 *% b1
            k +%= 1
        }
        outC[0] = c00
        outC[1] = c01
        outC[2] = c10
        outC[3] = c11
    }

    // MARK: - 3. Unsigned x Signed Byte Dot Product (`dotU8I8`, 16 bytes per `usdot`)

    /// Computes `sum_{i=0..count} (a[i] as u8) * (b[i] as i8)` using `Simd4<u32>.usdot` (`16` bytes per instruction).
    pub static fun dotU8I8(_ a: Span<u8>, _ b: Span<u8>, count: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count <= a.count && count <= b.count && count <= 1_048_576
    } {
        var acc = Simd4<u32>.splat(0)
        var i: usize = 0
        while i +% 16 <= count limit 65_536 {
            acc = acc.usdot(Simd16<u8>.load(a, at: i), Simd16<u8>.load(b, at: i))
            i +%= 16
        }
        var sum: i32 = (acc.lane(0) as i32) +% (acc.lane(1) as i32) +% (acc.lane(2) as i32) +% (acc.lane(3) as i32)
        while i < count limit 16 {
            sum +%= (a[i] as i32) *% AlAccelMat.sx8(b[i])
            i +%= 1
        }
        sum
    }

    /// Exact scalar reference for `dotU8I8` (differential parity testing).
    pub static fun dotU8I8Scalar(_ a: Span<u8>, _ b: Span<u8>, count: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires count <= a.count && count <= b.count && count <= 1_048_576
    } {
        var sum: i32 = 0
        var i: usize = 0
        while i < count limit 1_048_576 {
            sum +%= (a[i] as i32) *% AlAccelMat.sx8(b[i])
            i +%= 1
        }
        sum
    }

    // MARK: - 4. Packed BF16 Dot Product (`dotBf16Packed`, 8 BF16 elements per `bfdot`)

    /// Computes dot product over `pairCount` packed BF16 pairs (`2 * pairCount` BF16 values) using `Simd4<f32>.bfdot`.
    pub static fun dotBf16Packed(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec {
        effects no_alloc, no_recursion
        requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576
    } {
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
            let aLo: f32 = Math.bitsToF32((aw & 0xFFFF) << 16)
            let bLo: f32 = Math.bitsToF32((bw & 0xFFFF) << 16)
            let aHi: f32 = Math.bitsToF32(aw & 0xFFFF_0000)
            let bHi: f32 = Math.bitsToF32(bw & 0xFFFF_0000)
            acc += (aLo * bLo) + (aHi * bHi)
            i +%= 1
        }
        acc
    }

    /// Exact scalar reference for `dotBf16Packed` (differential parity testing).
    pub static fun dotBf16PackedScalar(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec {
        effects no_alloc, no_recursion
        requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576
    } {
        var acc: f32 = 0.0
        var i: usize = 0
        while i < pairCount limit 1_048_576 {
            let aw: u32 = a[i]
            let bw: u32 = b[i]
            let aLo: f32 = Math.bitsToF32((aw & 0xFFFF) << 16)
            let bLo: f32 = Math.bitsToF32((bw & 0xFFFF) << 16)
            let aHi: f32 = Math.bitsToF32(aw & 0xFFFF_0000)
            let bHi: f32 = Math.bitsToF32(bw & 0xFFFF_0000)
            acc += (aLo * bLo) + (aHi * bHi)
            i +%= 1
        }
        acc
    }

    // MARK: - 5. Packed FP16 Dot Product (`dotFp16Packed`, 8 FP16 elements per `fmlal` + `fmlal2`)

    /// Computes dot product over `pairCount` packed FP16 pairs (`2 * pairCount` FP16 values) using `fmlal` + `fmlal2`.
    pub static fun dotFp16Packed(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec {
        effects no_alloc, no_recursion
        requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576
    } {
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
            let aLo: f32 = Math.f16BitsToF32((aw & 0xFFFF) as u16)
            let bLo: f32 = Math.f16BitsToF32((bw & 0xFFFF) as u16)
            let aHi: f32 = Math.f16BitsToF32((aw >> 16) as u16)
            let bHi: f32 = Math.f16BitsToF32((bw >> 16) as u16)
            acc = Math.fma32(aHi, bHi, Math.fma32(aLo, bLo, acc))
            i +%= 1
        }
        acc
    }

    /// Exact scalar reference for `dotFp16Packed` (differential parity testing).
    pub static fun dotFp16PackedScalar(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec {
        effects no_alloc, no_recursion
        requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576
    } {
        var acc: f32 = 0.0
        var i: usize = 0
        while i < pairCount limit 1_048_576 {
            let aw: u32 = a[i]
            let bw: u32 = b[i]
            let aLo: f32 = Math.f16BitsToF32((aw & 0xFFFF) as u16)
            let bLo: f32 = Math.f16BitsToF32((bw & 0xFFFF) as u16)
            let aHi: f32 = Math.f16BitsToF32((aw >> 16) as u16)
            let bHi: f32 = Math.f16BitsToF32((bw >> 16) as u16)
            acc = Math.fma32(aHi, bHi, Math.fma32(aLo, bLo, acc))
            i +%= 1
        }
        acc
    }
}

suite "al.std.intrinsics.accel_mat — Single Transparent Matrix & Quantized Dot Proxies" {
    test "gemmI8Tile2x2, gemmU8Tile2x2, dotU8I8, dotBf16Packed, and dotFp16Packed match scalar references" {
        var a0 = Span<u8>(stack: 19)
        var a1 = Span<u8>(stack: 19)
        var b0 = Span<u8>(stack: 19)
        var b1 = Span<u8>(stack: 19)
        for k in 0..19 {
            a0[k] = ((k *% 17) +% 5) as u8
            a1[k] = (255 -% (k *% 11)) as u8
            b0[k] = ((k *% 7) +% 120) as u8
            b1[k] = ((k *% 13) ^ 0xA5) as u8
        }
        var ci = Span<i32>(stack: 4)
        var ciRef = Span<i32>(stack: 4)
        AlAccelMat.gemmI8Tile2x2(a0, a1, b0, b1, kLen: 19, &ci)
        AlAccelMat.gemmI8Tile2x2Scalar(a0, a1, b0, b1, kLen: 19, &ciRef)
        for i in 0..4 { expect(ci[i] == ciRef[i]) }

        var cu = Span<u32>(stack: 4)
        var cuRef = Span<u32>(stack: 4)
        AlAccelMat.gemmU8Tile2x2(a0, a1, b0, b1, kLen: 19, &cu)
        AlAccelMat.gemmU8Tile2x2Scalar(a0, a1, b0, b1, kLen: 19, &cuRef)
        for i in 0..4 { expect(cu[i] == cuRef[i]) }

        expect(AlAccelMat.dotU8I8(a0, b1, count: 19) == AlAccelMat.dotU8I8Scalar(a0, b1, count: 19))

        var bfA = Span<u32>(stack: 7)
        var bfB = Span<u32>(stack: 7)
        var fpA = Span<u32>(stack: 7)
        var fpB = Span<u32>(stack: 7)
        for k in 0..7 {
            let x = ((k as f32) - 3.0) * 0.5
            let y = ((k as f32) + 1.0) * 0.25
            bfA[k] = AlAccelMat.packBf16Pair(x, y)
            bfB[k] = AlAccelMat.packBf16Pair(y, -x)
            fpA[k] = AlAccelMat.packFp16Pair(x, y)
            fpB[k] = AlAccelMat.packFp16Pair(y, -x)
        }
        expect(Math.abs32(AlAccelMat.dotBf16Packed(bfA, bfB, pairCount: 7) - AlAccelMat.dotBf16PackedScalar(bfA, bfB, pairCount: 7)) < 0.001)
        expect(Math.abs32(AlAccelMat.dotFp16Packed(fpA, fpB, pairCount: 7) - AlAccelMat.dotFp16PackedScalar(fpA, fpB, pairCount: 7)) < 0.001)
    }
}
