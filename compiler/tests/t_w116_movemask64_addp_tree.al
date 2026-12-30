/// Wave 116 (`t1226` / `W116-B`): ARM64 4× `addp.16b` + `fmov` Tree for `Simd16.movemask64` Exhaustive Verification.
proven mod compiler.tests.t_w116_movemask64_addp_tree

use al.std.intrinsics.simd

/// Hot 64-byte `eqMask` + `movemask64` scan kernel (verified via ARM64 `objdump -d`).
pub fun scan64Mask(_ data: Span<u8>, target: u8) -> u64
spec { effects no_alloc, no_recursion; requires data.count >= 64 } {
    let needle = Simd16<u8>.splat(target)
    let m0 = Simd16<u8>.load(data, at: 0).eqMask(needle)
    let m1 = Simd16<u8>.load(data, at: 16).eqMask(needle)
    let m2 = Simd16<u8>.load(data, at: 32).eqMask(needle)
    let m3 = Simd16<u8>.load(data, at: 48).eqMask(needle)
    m0.movemask64(m1, m2, m3)
}

private fun movemask64FromBuf(_ buf: Span<u8>) -> u64
spec { effects no_alloc, no_recursion; requires buf.count >= 64 } {
    Simd16<u8>.load(buf, at: 0).movemask64(
        Simd16<u8>.load(buf, at: 16),
        Simd16<u8>.load(buf, at: 32),
        Simd16<u8>.load(buf, at: 48)
    )
}

suite "W116-B: Simd16.movemask64 4x addp.16b + fmov Bit-Exact MSB Semantics" {
    test "1. Exhaustively verifies all 64 single-bit positions (0..63), all-zeros, all-ones, and alternating masks" {
        var buf = Span<u8>(stack: 64)
        for i in 0..64 { buf[i] = 0 }
        expect(movemask64FromBuf(buf) == 0 && scan64Mask(buf, target: 0xFF) == 0)

        for bit in 0..64 {
            buf[bit] = 0xFF
            let want: u64 = (1 as u64) << (bit as u64)
            expect(movemask64FromBuf(buf) == want && scan64Mask(buf, target: 0xFF) == want)
            buf[bit] = 0
        }

        // All ones
        for i in 0..64 { buf[i] = 0xFF }
        expect(movemask64FromBuf(buf) == 0xFFFF_FFFF_FFFF_FFFF && scan64Mask(buf, target: 0xFF) == 0xFFFF_FFFF_FFFF_FFFF)

        // Alternating 0x5555_5555_5555_5555 (even bits) & 0xAAAA_AAAA_AAAA_AAAA (odd bits)
        for i in 0..64 { buf[i] = (i & 1) == 0 ? 0xFF : 0x00 }
        expect(movemask64FromBuf(buf) == 0x5555_5555_5555_5555 && scan64Mask(buf, target: 0xFF) == 0x5555_5555_5555_5555)
        for i in 0..64 { buf[i] = (i & 1) == 1 ? 0xFF : 0x00 }
        expect(movemask64FromBuf(buf) == 0xAAAA_AAAA_AAAA_AAAA && scan64Mask(buf, target: 0xFF) == 0xAAAA_AAAA_AAAA_AAAA)
    }

    test "2. Preserves exact MSB semantics on non-0xFF bytes (0x80, 0x81, 0xFE -> 1; 0x7F, 0x01, 0x55 -> 0)" {
        var buf = Span<u8>(stack: 64)
        var expected: u64 = 0
        for i in 0..64 {
            let cls: usize = i % 6
            let v: u8 = cls == 0 ? 0x80 : (cls == 1 ? 0x7F : (cls == 2 ? 0x81 : (cls == 3 ? 0x01 : (cls == 4 ? 0xFE : 0x55))))
            buf[i] = v
            if (v & 0x80) != 0 { expected |= (1 as u64) << (i as u64) }
        }
        expect(movemask64FromBuf(buf) == expected)

        // Byte-boundary cross-check: set lane 0, 7, 8, 15 in each of the 4 vectors using 0x80 MSB-only
        for i in 0..64 { buf[i] = 0x7F }
        buf[0] = 0x80
        buf[7] = 0x80
        buf[8] = 0x80
        buf[15] = 0x80
        buf[16] = 0x81
        buf[23] = 0x82
        buf[24] = 0x84
        buf[31] = 0x88
        buf[32] = 0x90
        buf[39] = 0xA0
        buf[40] = 0xC0
        buf[47] = 0xE0
        buf[48] = 0x80
        buf[55] = 0x9F
        buf[56] = 0xF0
        buf[63] = 0xFE
        expect(movemask64FromBuf(buf) == 0x8181_8181_8181_8181)
    }
}
