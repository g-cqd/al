/// Wave 113 (`t1210` — `W113-A`) Verification Suite: Hardware `Simd16<u8>.tbl4` & `Bits.crc32c*` Intrinsics.
///
/// Proves zero-overhead hardware lowering (ARM64 NEON `TBL4` + ARMv8 `+crc` `crc32cb`/`crc32cw`/`crc32cx`,
/// x86_64 SSSE3 `pshufb` + SSE4.2 `crc32`, WASM32 SIMD128 `i8x16.swizzle` + portable Castagnoli) with 0 leaks:
/// 1. `Simd16<u8>.tbl4` 64-byte Base64 LUT covering all 4 table registers (`0..63`) and OOB zeroing (`>= 64 -> 0`);
/// 2. `Bits.crc32cU8`, `Bits.crc32cU32`, and `Bits.crc32cU64` verified against official RFC 3720 / iSCSI check
///    vectors (`"123456789" -> 0xE306_9283`, 32x `0x00 -> 0x8A91_36AA`, 32x `0xFF -> 0x62A8_AB43`, `0..31 -> 0x46DD_794E`).
proven mod compiler.tests.t_w113_tbl4_crc32c_intrinsics

/// Exported Base64 64-byte hardware LUT kernel (lowers to 1 ARM64 `tbl` instruction).
pub fun kernelBase64Tbl4(_ table: Span<u8>, _ idx: Simd16<u8>) -> Simd16<u8>
spec { effects no_alloc, no_recursion; requires table.count >= 64 } {
    let t0: Simd16<u8> = Simd16<u8>.load(table, 0)
    let t1: Simd16<u8> = Simd16<u8>.load(table, 16)
    let t2: Simd16<u8> = Simd16<u8>.load(table, 32)
    let t3: Simd16<u8> = Simd16<u8>.load(table, 48)
    Simd16<u8>.tbl4(t0, t1, t2, t3, idx)
}

/// Exported hardware CRC32C kernel exercising `crc32cU64`, `crc32cU32`, and `crc32cU8`.
pub fun kernelCrc32cMixed(_ seed: u32, _ w64: u64, _ w32: u32, _ tail: u8) -> u32
spec { effects no_alloc, no_recursion } {
    let c1: u32 = Bits.crc32cU64(seed, w64)
    let c2: u32 = Bits.crc32cU32(c1, w32)
    Bits.crc32cU8(c2, tail)
}

private fun crc32cBytes(_ data: Span<u8>) -> u32
spec { effects no_alloc, no_recursion } {
    var crc: u32 = 0xFFFF_FFFF
    for i in 0..data.count {
        crc = Bits.crc32cU8(crc, data[i])
    }
    ~crc
}

test "W113 Simd16<u8>.tbl4 maps all 64 LUT entries across t0..t3 and zeroes out-of-range indices >= 64" {
    let b64: Span<u8> = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
    expect(b64.count == 64)

    // Mixed probe across all 4 table registers (t0: 0,15; t1: 16,25,26,31; t2: 32,47; t3: 48,51,52,61,62,63) + OOB (64, 255)
    let probeIdx: Simd16<u8> = Simd16<u8>.make(0, 15, 16, 25, 26, 31, 32, 47, 48, 51, 52, 61, 62, 63, 64, 255)
    let out: Simd16<u8> = kernelBase64Tbl4(b64, probeIdx)
    expect(out[0] == 'A' && out[1] == 'P' && out[2] == 'Q' && out[3] == 'Z')
    expect(out[4] == 'a' && out[5] == 'f' && out[6] == 'g' && out[7] == 'v')
    expect(out[8] == 'w' && out[9] == 'z' && out[10] == '0' && out[11] == '9')
    expect(out[12] == '+' && out[13] == '/' && out[14] == 0 && out[15] == 0)

    // Exhaustive sweep of all 64 valid entries (4 chunks of 16)
    var idxBuf = Span<u8>(stack: 16)
    var outBuf = Span<u8>(stack: 16)
    for chunk in 0..4 {
        let base = (chunk *% 16) as u8
        for lane in 0..16 { idxBuf[lane] = base +% (lane as u8) }
        let res: Simd16<u8> = kernelBase64Tbl4(b64, Simd16<u8>.load(idxBuf, 0))
        res.store(outBuf, 0)
        for lane in 0..16 {
            expect(outBuf[lane] == b64[(base as usize) +% lane])
        }
    }

    // Out-of-range sweep (64..255) must produce all zeroes
    let oobIdx: Simd16<u8> = Simd16<u8>.make(64, 65, 79, 80, 95, 96, 112, 127, 128, 144, 160, 192, 200, 240, 254, 255)
    let oobOut: Simd16<u8> = kernelBase64Tbl4(b64, oobIdx)
    expect(oobOut.allZero())
}

test "W113 Bits.crc32cU8/U32/U64 match official RFC 3720 / iSCSI Castagnoli check vectors" {
    // 1. RFC 3720 standard check value: CRC32C("123456789") == 0xE306_9283
    let checkBytes: Span<u8> = b"123456789"
    expect(crc32cBytes(checkBytes) == 0xE306_9283)

    // Mixed u32 + u32 + u8 on "123456789" (little-endian: "1234"=0x34333231, "5678"=0x38373635, '9'=0x39)
    let c32A: u32 = Bits.crc32cU32(0xFFFF_FFFF, 0x3433_3231)
    let c32B: u32 = Bits.crc32cU32(c32A, 0x3837_3635)
    let c32C: u32 = Bits.crc32cU8(c32B, 0x39)
    expect(~c32C == 0xE306_9283)

    // Mixed u64 + u8 on "123456789" ("12345678" = 0x3837363534333231)
    let c64A: u32 = Bits.crc32cU64(0xFFFF_FFFF, 0x3837_3635_3433_3231)
    let c64B: u32 = Bits.crc32cU8(c64A, 0x39)
    expect(~c64B == 0xE306_9283)

    // 2. RFC 3720: 32 bytes of 0x00 -> 0x8A91_36AA (u8, u32, and u64 paths identical)
    var z32 = Span<u8>(stack: 32)
    for i in 0..32 { z32[i] = 0 }
    expect(crc32cBytes(z32) == 0x8A91_36AA)
    var zCrc32: u32 = 0xFFFF_FFFF
    for _ in 0..8 { zCrc32 = Bits.crc32cU32(zCrc32, 0) }
    expect(~zCrc32 == 0x8A91_36AA)
    var zCrc64: u32 = 0xFFFF_FFFF
    for _ in 0..4 { zCrc64 = Bits.crc32cU64(zCrc64, 0) }
    expect(~zCrc64 == 0x8A91_36AA)

    // 3. RFC 3720: 32 bytes of 0xFF -> 0x62A8_AB43
    var f32 = Span<u8>(stack: 32)
    for i in 0..32 { f32[i] = 0xFF }
    expect(crc32cBytes(f32) == 0x62A8_AB43)
    var fCrc64: u32 = 0xFFFF_FFFF
    for _ in 0..4 { fCrc64 = Bits.crc32cU64(fCrc64, 0xFFFF_FFFF_FFFF_FFFF) }
    expect(~fCrc64 == 0x62A8_AB43)

    // 4. RFC 3720: 32 ascending bytes 0x00..0x1F -> 0x46DD_794E (byte-by-byte vs 4x u64 & mixed kernel)
    var asc = Span<u8>(stack: 32)
    for i in 0..32 { asc[i] = i as u8 }
    expect(crc32cBytes(asc) == 0x46DD_794E)
    var aCrc: u32 = 0xFFFF_FFFF
    aCrc = Bits.crc32cU64(aCrc, 0x0706_0504_0302_0100)
    aCrc = Bits.crc32cU64(aCrc, 0x0F0E_0D0C_0B0A_0908)
    aCrc = Bits.crc32cU64(aCrc, 0x1716_1514_1312_1110)
    aCrc = Bits.crc32cU64(aCrc, 0x1F1E_1D1C_1B1A_1918)
    expect(~aCrc == 0x46DD_794E)

    // Verify exported mixed kernel (13 bytes: 0..7 + 8..11 + 12) matches byte-by-byte
    let mixedOut: u32 = ~kernelCrc32cMixed(0xFFFF_FFFF, 0x0706_0504_0302_0100, 0x0B0A_0908, 0x0C)
    expect(mixedOut == crc32cBytes(asc[0..13]))
}
