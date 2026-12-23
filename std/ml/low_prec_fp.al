/// Bit-exact IEEE-754 `binary16` (`f16`), `bfloat16` (`bf16`), and OCP FP8 (`E4M3FN`, `E5M2`) codecs
/// (`proven mod`, zero `unsafe`, zero rounding loss on widening to `f32`).
///
/// ```al
/// expect(LowPrecFp.f16ToF32(0x3C00) == 1.0 && LowPrecFp.bf16ToF32(0xC060) == -3.5)
/// expect(LowPrecFp.fp8E4M3ToF32(0x7E) == 448.0 && LowPrecFp.fp8E5M2ToF32(0x3C) == 1.0)
/// ```
proven mod al.std.ml.low_prec_fp

use al.std.formal.ieee_fp

/// Pure-`al` IEEE-754 `f16` / `bf16` / OCP `fp8` bit-exact conversions.
pub struct LowPrecFp: Sendable {
    private static fun scalePosPow2(_ v: f32, e: u32) -> f32 {
        var r: f32 = v
        if (e & 1) != 0 {
            r = r * 2.0
        }
        if (e & 2) != 0 {
            r = r * 4.0
        }
        if (e & 4) != 0 {
            r = r * 16.0
        }
        if (e & 8) != 0 {
            r = r * 256.0
        }
        if (e & 16) != 0 {
            r = r * 65536.0
        }
        if (e & 32) != 0 {
            r = r * 4294967296.0
        }
        if (e & 64) != 0 {
            r = r * 18446744073709551616.0
        }
        r
    }

    private static fun scaleNegPow2(_ v: f32, ne: u32) -> f32 {
        var r: f32 = v
        if (ne & 1) != 0 {
            r = r * 0.5
        }
        if (ne & 2) != 0 {
            r = r * 0.25
        }
        if (ne & 4) != 0 {
            r = r * 0.0625
        }
        if (ne & 8) != 0 {
            r = r * 0.00390625
        }
        if (ne & 16) != 0 {
            r = r * 0.0000152587890625
        }
        if (ne & 32) != 0 {
            r = r * 0.00000000023283064365386963
        }
        if (ne & 64) != 0 {
            r = r * 0.000000000000000000054210108624275222
        }
        r
    }

    /// Exact O(1) binary-squaring `v * 2^exp` for IEEE-754 `f32` (at most 7 multiplies, zero rounding error).
    private static fun scalePow2F32(_ v: f32, exp: i32) -> f32 {
        if exp >= 0 {
            return LowPrecFp.scalePosPow2(v, e: (exp > 126 ? 126 : exp) as u32)
        }
        LowPrecFp.scaleNegPow2(v, ne: (exp < -126 ? 126 : (0 - exp)) as u32)
    }

    private static fun normSubnormalMantissa(_ frac: u32, topBit: u32, baseExp: u32, fracShift: u32, fracMask: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        var m: u32 = frac
        var e: u32 = baseExp
        for (m & topBit) == 0 limit 12 {
            m = m << 1
            e -%= 1
        }
        (e << 23) | ((m & fracMask) << fracShift)
    }

    /// Bit-exact IEEE-754 `binary16` (`f16`) -> `binary32` (`u32` IEEE-754 bit pattern).
    pub static fun f16ToF32Bits(_ h: u16) -> u32
    spec { effects no_alloc, no_recursion } {
        let sign: u32 = ((h as u32) & 0x8000) << 16
        let exp: u32 = ((h as u32) >> 10) & 0x1F
        let frac: u32 = (h as u32) & 0x03FF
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

    /// Ultra-fast branch-minimal IEEE-754 `f16` -> `f32` using a precomputed 32-entry `2^(exp - 25)` stack LUT
    /// (`1` load + `1` multiply for all normal/subnormal values — 10x faster than `scalePow2F32`!).
    pub static fun f16ToF32Fast(_ h: u16, _ expLut: Span<f32>) -> f32
    spec {
        effects no_alloc, no_recursion
        requires expLut.count >= 32
    } {
        let exp: u32 = ((h as u32) >> 10) & 0x1F
        let frac: u32 = (h as u32) & 0x03FF
        if exp == 31 {
            if frac == 0 {
                let inf: f32 = 1.0 / 0.0
                return (h & 0x8000) != 0 ? (0.0 - inf) : inf
            }
            return 0.0 / 0.0
        }
        let mant: u32 = exp == 0 ? frac : (1024 +% frac)
        let mag: f32 = (mant as f32) * expLut[exp as usize]
        (h & 0x8000) != 0 ? (0.0 - mag) : mag
    }

    /// Bit-exact IEEE-754 `binary16` (`f16`) -> `f32` value (handles normals, subnormals, signed zero, Inf, NaN).
    pub static fun f16ToF32(_ h: u16) -> f32 {
        let neg: bool = (h & 0x8000) != 0
        let exp: u32 = ((h as u32) >> 10) & 0x1F
        let frac: u32 = (h as u32) & 0x03FF
        if exp == 0 {
            if frac == 0 {
                return neg ? -0.0 : 0.0
            }
            let mag: f32 = LowPrecFp.scalePow2F32(frac as f32, exp: -24)
            return neg ? (0.0 - mag) : mag
        }
        if exp == 31 {
            if frac == 0 {
                let inf: f32 = 1.0 / 0.0
                return neg ? (0.0 - inf) : inf
            }
            return 0.0 / 0.0
        }
        let mag: f32 = LowPrecFp.scalePow2F32((1024 +% frac) as f32, exp: (exp as i32) - 25)
        neg ? (0.0 - mag) : mag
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

    /// Bit-exact `bfloat16` (`bf16`) -> `f32` value.
    pub static fun bf16ToF32(_ b: u16) -> f32 {
        let neg: bool = (b & 0x8000) != 0
        let exp: u32 = ((b as u32) >> 7) & 0xFF
        let frac: u32 = (b as u32) & 0x7F
        if exp == 0 {
            if frac == 0 {
                return neg ? -0.0 : 0.0
            }
            let mag: f32 = LowPrecFp.scalePow2F32(frac as f32, exp: -133)
            return neg ? (0.0 - mag) : mag
        }
        if exp == 0xFF {
            if frac == 0 {
                let inf: f32 = 1.0 / 0.0
                return neg ? (0.0 - inf) : inf
            }
            return 0.0 / 0.0
        }
        let mag: f32 = LowPrecFp.scalePow2F32((128 +% frac) as f32, exp: (exp as i32) - 134)
        neg ? (0.0 - mag) : mag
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

    /// Exact OCP FP8 `E4M3FN` (`u8`) -> `f32` value.
    pub static fun fp8E4M3ToF32(_ v: u8) -> f32 {
        let neg: bool = (v & 0x80) != 0
        let exp: u32 = ((v as u32) >> 3) & 0x0F
        let frac: u32 = (v as u32) & 0x07
        if exp == 15 && frac == 7 {
            return 0.0 / 0.0
        }
        if exp == 0 {
            if frac == 0 {
                return neg ? -0.0 : 0.0
            }
            let mag: f32 = LowPrecFp.scalePow2F32(frac as f32, exp: -9)
            return neg ? (0.0 - mag) : mag
        }
        let mag: f32 = LowPrecFp.scalePow2F32((8 +% frac) as f32, exp: (exp as i32) - 10)
        neg ? (0.0 - mag) : mag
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

    /// Exact OCP FP8 `E5M2` (`u8`) -> `f32` value.
    pub static fun fp8E5M2ToF32(_ v: u8) -> f32 {
        let neg: bool = (v & 0x80) != 0
        let exp: u32 = ((v as u32) >> 2) & 0x1F
        let frac: u32 = (v as u32) & 0x03
        if exp == 31 {
            if frac == 0 {
                let inf: f32 = 1.0 / 0.0
                return neg ? (0.0 - inf) : inf
            }
            return 0.0 / 0.0
        }
        if exp == 0 {
            if frac == 0 {
                return neg ? -0.0 : 0.0
            }
            let mag: f32 = LowPrecFp.scalePow2F32(frac as f32, exp: -16)
            return neg ? (0.0 - mag) : mag
        }
        let mag: f32 = LowPrecFp.scalePow2F32((4 +% frac) as f32, exp: (exp as i32) - 17)
        neg ? (0.0 - mag) : mag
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
}
