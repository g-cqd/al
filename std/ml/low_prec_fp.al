/// Bit-exact IEEE-754 `binary16` (`f16`), `bfloat16` (`bf16`), and OCP FP8 (`E4M3FN`, `E5M2`) codecs
/// (`proven mod`, zero `unsafe`, zero rounding loss on widening to `f32`).
///
/// ```al
/// expect(LowPrecFp.f16ToF32(0x3C00) == 1.0 && LowPrecFp.bf16ToF32(0xC060) == -3.5)
/// expect(LowPrecFp.fp8E4M3ToF32(0x7E) == 448.0 && LowPrecFp.fp8E5M2ToF32(0x3C) == 1.0)
/// ```
proven mod al.std.ml.low_prec_fp

use al.std.formal.ieee_fp
use al.std.intrinsics.accel_mat

/// `al` IEEE-754 `f16` / `bf16` / OCP `fp8` bit-exact conversions.
pub struct LowPrecFp: Sendable {
    private static fun normSubnormalMantissa(_ frac: u32, topBit: u32, baseExp: u32, fracShift: u32, fracMask: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        var m: u32 = frac
        var e: u32 = baseExp
        while (m & topBit) == 0 limit 12 {
            m = m << 1
            e -%= 1
        }
        (e << 23) | ((m & fracMask) << fracShift)
    }

    /// Bit-exact IEEE-754 `binary16` (`f16`) -> `binary32` (`u32` IEEE-754 bit pattern).
    pub static fun f16ToF32Bits(_ h: u16) -> u32
    spec { effects no_alloc, no_recursion } {
        let hu = h as u32
        let sign: u32 = (hu & 0x8000) << 16
        let exp: u32 = (hu >> 10) & 0x1F
        let frac: u32 = hu & 0x03FF
        if exp == 0 {
            return frac == 0 ? sign : (sign | LowPrecFp.normSubnormalMantissa(frac, topBit: 0x0400, baseExp: 113, fracShift: 13, fracMask: 0x03FF))
        }
        if exp == 31 {
            let payload: u32 = frac == 0 ? 0x7F80_0000 : (0x7FC0_0000 | (frac << 13))
            return sign | payload
        }
        sign | ((exp +% 112) << 23) | (frac << 13)
    }

    /// Fills a 32-entry table of exact `2^(exp - 25)` powers for `f16` exponents `1..30` (`O(1)` 1-load scale decoding!).
    /// Eliminates `scalePow2F32`'s 7-branch binary-squaring ladder inside hot `Q8_0`/`Q4_0`/`Q4_K`/`IQ4_XS` dot loops!
    pub static fun fillF16ExpPowLut(lut: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires lut.count >= 32
    } {
        lut[0] = 0.000000059604644775390625
        var p: f32 = 0.000000059604644775390625
        for e in 1..31 {
            lut[e] = p
            p *= 2.0
        }
        lut[31] = 0.0
    }

    /// Hardware 1-cycle IEEE-754 `f16` -> `f32` (`Math.f16BitsToF32` -> ARM64 `FCVT s, h` / x86 F16C `vcvtph2ps`).
    /// Keeps the `_ expLut` signature for backward compatibility while emitting zero LUT loads.
    pub static fun f16ToF32Fast(_ h: u16, _ expLut: Span<f32>) -> f32
    spec {
        effects no_alloc, no_recursion
        requires expLut.count >= 32
    } {
        Math.f16BitsToF32(h)
    }

    /// Bit-exact hardware IEEE-754 `binary16` (`f16`) -> `f32` (`Math.f16BitsToF32` -> 1-cycle ARM64 `FCVT s, h`).
    pub static fun f16ToF32(_ h: u16) -> f32
    spec { effects no_alloc, no_recursion } {
        Math.f16BitsToF32(h)
    }

    /// Bit-exact hardware IEEE-754 `f32` -> `binary16` (`f16`) bits (`Math.f32ToF16Bits` -> 1-cycle ARM64 `FCVT h, s`).
    pub static fun f32ToF16(_ v: f32) -> u16
    spec { effects no_alloc, no_recursion } {
        Math.f32ToF16Bits(v)
    }

    private static fun f32SubnormalToF16(sign: u32, frac: u32, unbiased: i32) -> u16
    spec { effects no_alloc, no_recursion } {
        let fullM: u32 = 0x0080_0000 | frac
        let shift = (-14 - unbiased +% 13) as u32
        let subM: u32 = fullM >> shift
        let remMask: u32 = (1 << shift) -% 1
        let halfBit: u32 = 1 << (shift -% 1)
        let rem: u32 = fullM & remMask
        let up: u32 = (rem > halfBit || (rem == halfBit && (subM & 1) == 1)) ? 1 : 0
        (sign | (subM +% up)) as u16
    }

    /// Rounds an IEEE-754 `binary32` bit pattern (`u32`) to `binary16` (`u16`) using Round-to-Nearest-Even (RNE).
    pub static fun f32BitsToF16(_ bits: u32) -> u16
    spec { effects no_alloc, no_recursion } {
        let sign: u32 = (bits >> 16) & 0x8000
        let exp: u32 = (bits >> 23) & 0xFF
        let frac: u32 = bits & 0x7F_FFFF
        if exp == 0xFF {
            let payload: u32 = frac == 0 ? 0x7C00 : (0x7E00 | (frac >> 13))
            return (sign | payload) as u16
        }
        let unbiased: i32 = (exp as i32) - 127
        if unbiased > 15 {
            return (sign | 0x7C00) as u16
        }
        if unbiased < -25 {
            return sign as u16
        }
        if unbiased < -14 {
            return LowPrecFp.f32SubnormalToF16(sign: sign, frac: frac, unbiased: unbiased)
        }
        let hExp: u32 = ((unbiased + 15) as u32) << 10
        let hFrac: u32 = frac >> 13
        let rem: u32 = frac & 0x1FFF
        let up: u32 = (rem > 0x1000 || (rem == 0x1000 && (hFrac & 1) == 1)) ? 1 : 0
        (sign | (hExp +% hFrac +% up)) as u16
    }

    /// Exact `bfloat16` (`bf16`) -> `binary32` (`u32` bit pattern): lossless 16-bit left shift.
    pub static fun bf16ToF32Bits(_ b: u16) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == ((b as u32) << 16)
    } {
        (b as u32) << 16
    }

    /// Rounds `binary32` (`u32` bits) to `bfloat16` (`u16`) using IEEE-754 RNE (preserving NaN payload).
    pub static fun f32BitsToBf16(_ bits: u32) -> u16
    spec { effects no_alloc, no_recursion } {
        if IeeeFp.isNaN32(bits) {
            return (((bits >> 16) & 0xFFFF) | 0x0040) as u16
        }
        let lsb: u32 = (bits >> 16) & 1
        let rounded: u32 = bits +% 0x7FFF +% lsb
        ((rounded >> 16) & 0xFFFF) as u16
    }

    /// Bit-exact 1-cycle hardware `bfloat16` (`bf16`) -> `f32` (`LSL #16` + `FMOV s, w`).
    pub static fun bf16ToF32(_ b: u16) -> f32
    spec { effects no_alloc, no_recursion } {
        Math.bitsToF32((b as u32) << 16)
    }

    /// Exact OCP FP8 `E4M3FN` (`u8`) -> `binary32` (`u32` IEEE-754 bit pattern; `0x7F`/`0xFF` = NaN, max `448.0`, no Inf).
    pub static fun fp8E4M3ToF32Bits(_ v: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        let sign: u32 = ((v as u32) & 0x80) << 24
        let exp: u32 = ((v as u32) >> 3) & 0x0F
        let frac: u32 = (v as u32) & 0x07
        if exp == 15 && frac == 7 {
            return sign | 0x7FC0_0000
        }
        if exp == 0 {
            return frac == 0 ? sign : (sign | LowPrecFp.normSubnormalMantissa(frac, topBit: 0x08, baseExp: 121, fracShift: 20, fracMask: 0x07))
        }
        sign | ((exp +% 120) << 23) | (frac << 20)
    }

    /// Exact 1-cycle `FMOV` OCP FP8 `E4M3FN` (`u8`) -> `f32` value.
    pub static fun fp8E4M3ToF32(_ v: u8) -> f32
    spec { effects no_alloc, no_recursion } {
        Math.bitsToF32(LowPrecFp.fp8E4M3ToF32Bits(v))
    }

    /// Exact OCP FP8 `E5M2` (`u8`) -> `binary32` (`u32` IEEE-754 bit pattern; supports ±Inf and NaN).
    pub static fun fp8E5M2ToF32Bits(_ v: u8) -> u32
    spec { effects no_alloc, no_recursion } {
        let sign: u32 = ((v as u32) & 0x80) << 24
        let exp: u32 = ((v as u32) >> 2) & 0x1F
        let frac: u32 = (v as u32) & 0x03
        if exp == 31 {
            let payload: u32 = frac == 0 ? 0x7F80_0000 : (0x7FC0_0000 | (frac << 21))
            return sign | payload
        }
        if exp == 0 {
            return frac == 0 ? sign : (sign | LowPrecFp.normSubnormalMantissa(frac, topBit: 0x04, baseExp: 113, fracShift: 21, fracMask: 0x03))
        }
        sign | ((exp +% 112) << 23) | (frac << 21)
    }

    /// Exact 1-cycle `FMOV` OCP FP8 `E5M2` (`u8`) -> `f32` value.
    pub static fun fp8E5M2ToF32(_ v: u8) -> f32
    spec { effects no_alloc, no_recursion } {
        Math.bitsToF32(LowPrecFp.fp8E5M2ToF32Bits(v))
    }

    /// Exact 1-cycle `FMOV` OCP `E8M0` half-scale (`ggml_e8m0_to_fp32_half`: `0.5 * 2^(x - 127)`).
    pub static fun e8m0ToF32Half(_ x: u8) -> f32
    spec { effects no_alloc, no_recursion } {
        let xu = x as u32
        let bits: u32 = (xu < 2) ? (0x0020_0000 << xu) : ((xu -% 1) << 23)
        Math.bitsToF32(bits)
    }

    /// Exact 1-cycle `FMOV` NVIDIA `UE4M3` half-scale (`ggml_ue4m3_to_fp32 * 0.5`; `0x00` and `0x7F` -> `0.0`).
    pub static fun ue4m3ToF32Half(_ x: u8) -> f32
    spec { effects no_alloc, no_recursion } {
        let xu = x as u32
        if xu == 0 || xu == 0x7F { return 0.0 }
        let exp: u32 = (xu >> 3) & 0x0F
        let man: u32 = xu & 0x07
        if exp == 0 {
            return (man as f32) * 0.0009765625
        }
        Math.bitsToF32(((exp +% 119) << 23) | (man << 20))
    }

    /// Packs two `f32` values into one packed BF16 `u32` word (`lo` in bits `0..15`, `hi` in bits `16..31`).
    pub static fun packBf16Pair(_ lo: f32, _ hi: f32) -> u32
    spec { effects no_alloc, no_recursion } {
        AlAccelMat.packBf16Pair(lo, hi)
    }

    /// Packs two `f32` values into one packed IEEE-754 FP16 `u32` word (`evenLo` in bits `0..15`, `oddHi` in bits `16..31`).
    pub static fun packFp16Pair(_ evenLo: f32, _ oddHi: f32) -> u32
    spec { effects no_alloc, no_recursion } {
        AlAccelMat.packFp16Pair(evenLo, oddHi)
    }

    /// Hardware-accelerated packed BF16 dot product (`8` BF16s per ARM64 `bfdot.4s` via `AlAccelMat.dotBf16Packed`).
    pub static fun dotBf16Packed(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec {
        effects no_alloc, no_recursion
        requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576
    } {
        AlAccelMat.dotBf16Packed(a, b, pairCount: pairCount)
    }

    /// Hardware-accelerated packed IEEE-754 FP16 dot product (`8` FP16s per ARM64 `fmlal` + `fmlal2` via `AlAccelMat.dotFp16Packed`).
    pub static fun dotFp16Packed(_ a: Span<u32>, _ b: Span<u32>, pairCount: usize) -> f32
    spec {
        effects no_alloc, no_recursion
        requires pairCount <= a.count && pairCount <= b.count && pairCount <= 1_048_576
    } {
        AlAccelMat.dotFp16Packed(a, b, pairCount: pairCount)
    }

    /// Hardware-accelerated 2x2 packed BF16 GEMM micro-tile (`16` FMAs per ARM64 `bfmmla.4s` via `AlAccelMat.gemmBf16Tile2x2`).
    pub static fun gemmBf16Tile2x2(
        _ aRow0: Span<u32>, _ aRow1: Span<u32>, _ bRow0: Span<u32>, _ bRow1: Span<u32>,
        pairCount: usize, outC: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires pairCount <= aRow0.count && pairCount <= aRow1.count && pairCount <= bRow0.count && pairCount <= bRow1.count
        requires pairCount <= 1_048_576 && outC.count >= 4
    } {
        AlAccelMat.gemmBf16Tile2x2(aRow0, aRow1, bRow0, bRow1, pairCount: pairCount, &outC)
    }
}

test "LowPrecFp f16/bf16/fp8_e4m3/fp8_e5m2 bit-exact conversions" {
    // IEEE-754 f16: 1.0 (0x3C00), -2.5 (0xC100), min subnormal 2^-24 (0x0001), max 65504 (0x7BFF), +Inf (0x7C00)
    expect(LowPrecFp.f16ToF32Bits(0x3C00) == 0x3F80_0000)
    expect(LowPrecFp.f16ToF32Bits(0xC100) == 0xC020_0000)
    expect(LowPrecFp.f16ToF32Bits(0x0001) == 0x3380_0000)
    expect(LowPrecFp.f16ToF32Bits(0x7C00) == 0x7F80_0000)
    expect(LowPrecFp.f16ToF32(0x3C00) == 1.0)
    expect(LowPrecFp.f16ToF32(0xC100) == -2.5)
    expect(LowPrecFp.f16ToF32(0x7BFF) == 65504.0)
    expect(LowPrecFp.f32BitsToF16(0x3F80_0000) == 0x3C00)
    expect(LowPrecFp.f32BitsToF16(0xC020_0000) == 0xC100)
    expect(LowPrecFp.f32BitsToF16(0x3380_0000) == 0x0001)

    // bfloat16: 1.0 (0x3F80), -3.5 (0xC060)
    expect(LowPrecFp.bf16ToF32Bits(0x3F80) == 0x3F80_0000)
    expect(LowPrecFp.bf16ToF32(0x3F80) == 1.0)
    expect(LowPrecFp.bf16ToF32(0xC060) == -3.5)
    expect(LowPrecFp.f32BitsToBf16(0x3F80_0000) == 0x3F80)

    // OCP FP8 E4M3FN: 1.0 (0x38), max 448.0 (0x7E), NaN (0x7F)
    expect(LowPrecFp.fp8E4M3ToF32Bits(0x38) == 0x3F80_0000)
    expect(LowPrecFp.fp8E4M3ToF32(0x38) == 1.0)
    expect(LowPrecFp.fp8E4M3ToF32(0x7E) == 448.0)
    expect(IeeeFp.isNaN32(LowPrecFp.fp8E4M3ToF32Bits(0x7F)))

    // OCP FP8 E5M2: 1.0 (0x3C), max normal 57344.0 (0x7B), +Inf (0x7C)
    expect(LowPrecFp.fp8E5M2ToF32Bits(0x3C) == 0x3F80_0000)
    expect(LowPrecFp.fp8E5M2ToF32(0x3C) == 1.0)
    expect(LowPrecFp.fp8E5M2ToF32(0x7B) == 57344.0)
    expect(IeeeFp.isInf32(LowPrecFp.fp8E5M2ToF32Bits(0x7C)))

    // OCP E8M0 & NVIDIA UE4M3 microscaling half-scales (1-cycle FMOV)
    expect(LowPrecFp.e8m0ToF32Half(127) == 0.5)
    expect(LowPrecFp.e8m0ToF32Half(128) == 1.0)
    expect(LowPrecFp.ue4m3ToF32Half(0x00) == 0.0)
    expect(LowPrecFp.ue4m3ToF32Half(0x7F) == 0.0)
    expect(LowPrecFp.ue4m3ToF32Half(0x38) == 0.5)
}
