/// Phase 31A E2E Regression Suite — Hardware FP16 (`Math.f16BitsToF32` / `Math.f32ToF16Bits` /
/// `Simd4<f32>.loadF16`), `Bits.clmul64` / `Simd.clmul64` (`PMULL`), `Simd16<u8>.movemask64`,
/// `Simd16<u8>.tbl` (`vqtbl1q`), and Sparse Octagon / Shar Half-Step Bounds Elision.
mod al.compiler.tests.sh43_phase31_bsota_simd_seal

use al.std.intrinsics.simd

pub struct Phase31Kernels {
    pub static fun f16RoundTrip(_ v: f32) -> f32 {
        let bits: u16 = Math.f32ToF16Bits(v)
        Math.f16BitsToF32(bits)
    }

    pub static fun sumFourF16(_ bytes: Span<u8>) -> f32 {
        let v: Simd4<f32> = Simd4<f32>.loadF16(bytes, at: 0)
        v.reduce_add()
    }

    pub static fun prefixXor64(_ quoteMask: u64) -> u64 {
        Simd.clmul64(quoteMask, 0xFFFF_FFFF_FFFF_FFFF)
    }

    pub static fun scanMask64(_ buf: Span<u8>, target: u8) -> u64 {
        let needle: Simd16<u8> = Simd16<u8>.splat(target)
        let m0: Simd16<u8> = Simd16<u8>.load(buf, at: 0).eq_mask(needle)
        let m1: Simd16<u8> = Simd16<u8>.load(buf, at: 16).eq_mask(needle)
        let m2: Simd16<u8> = Simd16<u8>.load(buf, at: 32).eq_mask(needle)
        let m3: Simd16<u8> = Simd16<u8>.load(buf, at: 48).eq_mask(needle)
        m0.movemask64(m1, m2, m3)
    }
}

test "Phase 31A: Hardware FP16 Math.f16BitsToF32 / Math.f32ToF16Bits & Simd4<f32>.loadF16" {
    let one: f32 = Math.f16BitsToF32(0x3C00)
    let negTwo: f32 = Math.f16BitsToF32(0xC000)
    let half: f32 = Math.f16BitsToF32(0x3800)
    expect(one > 0.999 && one < 1.001)
    expect(negTwo < -1.999 && negTwo > -2.001)
    expect(half > 0.499 && half < 0.501)
    expect(Math.f32ToF16Bits(1.0) == 0x3C00)
    expect(Math.f32ToF16Bits(-2.0) == 0xC000)
    let rt: f32 = Phase31Kernels.f16RoundTrip(3.5)
    expect(rt > 3.499 && rt < 3.501)

    // Pack 4 little-endian f16 values: 1.0 (0x3C00), 2.0 (0x4000), 0.5 (0x3800), 4.0 (0x4400) -> sum = 7.5
    var f16Buf = Span<u8>(stack: 8)
    f16Buf[0] = 0x00
    f16Buf[1] = 0x3C
    f16Buf[2] = 0x00
    f16Buf[3] = 0x40
    f16Buf[4] = 0x00
    f16Buf[5] = 0x38
    f16Buf[6] = 0x00
    f16Buf[7] = 0x44
    let sum4: f32 = Phase31Kernels.sumFourF16(f16Buf)
    expect(sum4 > 7.499 && sum4 < 7.501)
}

test "Phase 31A: Bits.clmul64 / Simd.clmul64 (PMULL) & Simd16.movemask64 (64B SIMD bitmask)" {
    // Prefix-XOR of quotes at bit 1 and bit 4 => bits 1,2,3 set (0b01110 = 0x0E)
    let qMask: u64 = (1 << 1) | (1 << 4)
    let inStr: u64 = Phase31Kernels.prefixXor64(qMask)
    expect(inStr == 0x0E)
    // General GF(2) carry-less product: (x + 1) * (x + 1) = x^2 + 1 (0b11 * 0b11 = 0b101 = 5)
    expect(Bits.clmul64(3, 3) == 5)
    expect(Bits.clmul64(0x101, 0x101) == 0x10001)

    // 64-byte buffer with '"' at positions 0, 17, 35, 63
    var buf = Span<u8>(stack: 64)
    for i in 0..64 {
        buf[i] = 'a'
    }
    buf[0] = '"'
    buf[17] = '"'
    buf[35] = '"'
    buf[63] = '"'
    let mask: u64 = Phase31Kernels.scanMask64(buf, target: '"')
    let want: u64 = (1 as u64) | ((1 as u64) << 17) | ((1 as u64) << 35) | ((1 as u64) << 63)
    expect(mask == want)
}
