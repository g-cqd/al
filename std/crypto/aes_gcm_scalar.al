/// Portable Zero-Table Constant-Time NIST FIPS 197 AES-128 & SP 800-38D GHASH Scalar Fallback (`t758`).
///
/// Used automatically by `AES128GCM` on targets without AES-NI / ARMv8 AES hardware (`wasm32`, `riscv64`, `x86`).
/// Computes the AES S-box via branchless algebraic inversion in `GF(2^8)` (`x^8 + x^4 + x^3 + x + 1`) and
/// `GF(2^128)` GHASH via branchless bit-masked shift-XOR — zero S-box LUTs, zero secret-indexed loads (`0` `W0206`),
/// zero heap allocation, `proven mod`.
///
/// ```al
/// var key = Span<u8>(stack: 16)
/// var rk = Span<u8>(stack: 176)
/// var blk = Span<u8>(stack: 16)
/// var out = Span<u8>(stack: 16)
/// AES128GCMScalar.expandKey(key, &rk)
/// AES128GCMScalar.encryptBlock(rk, blk, &out)
/// expect(out[0] == 0x66 && out[1] == 0xe9 && out[15] == 0x2e)
/// ```
proven mod al.std.crypto.aes_gcm_scalar

use al.std.core.endian
use al.std.crypto.constant_time

/// Zero-table constant-time portable scalar FIPS 197 AES-128 & SP 800-38D GF(2^128) GHASH primitives.
pub struct AES128GCMScalar: Sendable {
    private static fun rcon(_ round: usize) -> u8
    spec { effects no_alloc, no_recursion; requires round < 10 } {
        switch round {
            case 0 { 0x01 } case 1 { 0x02 } case 2 { 0x04 } case 3 { 0x08 } case 4 { 0x10 }
            case 5 { 0x20 } case 6 { 0x40 } case 7 { 0x80 } case 8 { 0x1B } default { 0x36 }
        }
    }

    @inline(always)
    private static fun gfMul(_ a0: u32, _ b0: u32) -> u32
    spec { effects no_alloc, no_recursion } {
        var a: u32 = a0 & 0xFF
        var b: u32 = b0 & 0xFF
        var p: u32 = 0
        for _ in 0..8 {
            p ^= a & (0 -% (b & 1))
            let hi: u32 = (a >> 7) & 1
            a = ((a << 1) ^ (0x1B & (0 -% hi))) & 0xFF
            b = b >> 1
        }
        p & 0xFF
    }

    /// Branchless algebraic AES S-box via `GF(2^8)` multiplicative inverse `a^254` + FIPS 197 affine map (zero LUT).
    pub static fun sbox(_ byte: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        let a = byte as u32
        let x2: u32 = AES128GCMScalar.gfMul(a, a)
        let x3: u32 = AES128GCMScalar.gfMul(x2, a)
        let x6: u32 = AES128GCMScalar.gfMul(x3, x3)
        let x12: u32 = AES128GCMScalar.gfMul(x6, x6)
        let x15: u32 = AES128GCMScalar.gfMul(x12, x3)
        let x30: u32 = AES128GCMScalar.gfMul(x15, x15)
        let x60: u32 = AES128GCMScalar.gfMul(x30, x30)
        let x120: u32 = AES128GCMScalar.gfMul(x60, x60)
        let x240: u32 = AES128GCMScalar.gfMul(x120, x120)
        let y: u32 = AES128GCMScalar.gfMul(AES128GCMScalar.gfMul(x240, x12), x2)
        let r1: u32 = ((y << 1) | (y >> 7)) & 0xFF
        let r2: u32 = ((y << 2) | (y >> 6)) & 0xFF
        let r3: u32 = ((y << 3) | (y >> 5)) & 0xFF
        let r4: u32 = ((y << 4) | (y >> 4)) & 0xFF
        ((y ^ r1 ^ r2 ^ r3 ^ r4 ^ 0x63) & 0xFF) as u8
    }

    @inline(always)
    private static fun xtime(_ x: u8) -> u8
    spec { effects no_alloc, no_recursion } {
        let v = x as u32
        (((v << 1) ^ (0x1B & (0 -% ((v >> 7) & 1)))) & 0xFF) as u8
    }

    /// Expands a 16-byte AES-128 key into 176 bytes (11 round keys) using zero-table algebraic S-box.
    pub static fun expandKey(_ key16: Span<u8>, rk176: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires key16.count >= 16 && rk176.count >= 176
    } {
        for i in 0..16 { rk176[i] = key16[i] }
        for round in 0..10 {
            let prev: usize = round *% 16
            let dst: usize = prev +% 16
            rk176[dst] = rk176[prev] ^ AES128GCMScalar.sbox(rk176[prev +% 13]) ^ AES128GCMScalar.rcon(round)
            rk176[dst +% 1] = rk176[prev +% 1] ^ AES128GCMScalar.sbox(rk176[prev +% 14])
            rk176[dst +% 2] = rk176[prev +% 2] ^ AES128GCMScalar.sbox(rk176[prev +% 15])
            rk176[dst +% 3] = rk176[prev +% 3] ^ AES128GCMScalar.sbox(rk176[prev +% 12])
            for j in 4..16 {
                rk176[dst +% j] = rk176[prev +% j] ^ rk176[dst +% j -% 4]
            }
        }
    }

    private static fun shiftRows(s: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires s.count >= 16 } {
        let t1: u8 = s[1]
        s[1] = s[5]
        s[5] = s[9]
        s[9] = s[13]
        s[13] = t1
        let t2: u8 = s[2]
        let t6: u8 = s[6]
        s[2] = s[10]
        s[6] = s[14]
        s[10] = t2
        s[14] = t6
        let t15: u8 = s[15]
        s[15] = s[11]
        s[11] = s[7]
        s[7] = s[3]
        s[3] = t15
    }

    private static fun mixColumns(s: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires s.count >= 16 } {
        for c in 0..4 {
            let o: usize = c *% 4
            let a0: u8 = s[o]
            let a1: u8 = s[o +% 1]
            let a2: u8 = s[o +% 2]
            let a3: u8 = s[o +% 3]
            let t: u8 = a0 ^ a1 ^ a2 ^ a3
            s[o] = a0 ^ t ^ AES128GCMScalar.xtime(a0 ^ a1)
            s[o +% 1] = a1 ^ t ^ AES128GCMScalar.xtime(a1 ^ a2)
            s[o +% 2] = a2 ^ t ^ AES128GCMScalar.xtime(a2 ^ a3)
            s[o +% 3] = a3 ^ t ^ AES128GCMScalar.xtime(a3 ^ a0)
        }
    }

    /// Encrypts one 16-byte block under 11 expanded AES-128 round keys (zero-table constant-time scalar).
    pub static fun encryptBlock(_ rk176: Span<u8>, _ in16: Span<u8>, out16: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires rk176.count >= 176 && in16.count >= 16 && out16.count >= 16
    } {
        var s = Span<u8>(stack: 16)
        for i in 0..16 { s[i] = in16[i] ^ rk176[i] }
        for rd in 1..11 {
            for i in 0..16 { s[i] = AES128GCMScalar.sbox(s[i]) }
            AES128GCMScalar.shiftRows(&s)
            if rd < 10 { AES128GCMScalar.mixColumns(&s) }
            let off: usize = rd *% 16
            for i in 0..16 { s[i] = s[i] ^ rk176[off +% i] }
        }
        for i in 0..16 { out16[i] = s[i] }
        ConstantTime.wipe(&s)
    }

    /// Constant-time portable `GF(2^128)` GHASH multiply (SP 800-38D §6.3, zero CLMUL instructions).
    pub static fun ghashMul(acc: inout Span<u64>, _ h: Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires acc.count >= 2 && h.count >= 2
    } {
        let xHi: u64 = acc[0]
        let xLo: u64 = acc[1]
        var zHi: u64 = 0
        var zLo: u64 = 0
        var vHi: u64 = h[0]
        var vLo: u64 = h[1]
        for bit in 0..128 {
            let b: u64 = bit < 64
                ? ((xHi >> ((63 -% bit) as u64)) & 1)
                : ((xLo >> ((127 -% bit) as u64)) & 1)
            let mask: u64 = 0 -% b
            zHi ^= vHi & mask
            zLo ^= vLo & mask
            let lsbMask: u64 = 0 -% (vLo & 1)
            vLo = (vLo >> 1) | ((vHi & 1) << 63)
            vHi = (vHi >> 1) ^ (0xE100_0000_0000_0000 & lsbMask)
        }
        acc[0] = zHi
        acc[1] = zLo
    }

    /// Feeds 4 contiguous 16-byte blocks (`64` bytes) into GHASH using scalar `ghashMul`.
    pub static fun ghashMul4(acc: inout Span<u64>, _ h: Span<u64>, _ data: Span<u8>, at off: usize)
    spec {
        effects no_alloc, no_recursion
        requires acc.count >= 2 && h.count >= 2 && off <= 65_536 && off + 64 <= data.count
    } {
        for k in 0..4 {
            let bo: usize = off +% (k << 4)
            acc[0] ^= Endian.loadBE64(data, at: bo)
            acc[1] ^= Endian.loadBE64(data, at: bo +% 8)
            AES128GCMScalar.ghashMul(&acc, h)
        }
    }

    /// Encrypts 4 contiguous AES-128 counter blocks (`64` bytes) using scalar `encryptBlock`.
    pub static fun ctrCrypt4Blocks(
        _ rk176: Span<u8>, _ iv12: Span<u8>, c0: u32,
        _ input: Span<u8>, output: inout Span<u8>, at off: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && off <= 65_536 && off + 64 <= input.count && off + 64 <= output.count
    } {
        var ctr = Span<u8>(stack: 16)
        var ks = Span<u8>(stack: 16)
        for i in 0..12 { ctr[i] = iv12[i] }
        for k in 0..4 {
            let c: u32 = c0 +% (k as u32)
            ctr[12] = ((c >> 24) & 0xFF) as u8
            ctr[13] = ((c >> 16) & 0xFF) as u8
            ctr[14] = ((c >> 8) & 0xFF) as u8
            ctr[15] = (c & 0xFF) as u8
            AES128GCMScalar.encryptBlock(rk176, ctr, &ks)
            let bo: usize = off +% (k << 4)
            for j in 0..16 { output[bo +% j] = input[bo +% j] ^ ks[j] }
        }
        ConstantTime.wipe(&ctr)
        ConstantTime.wipe(&ks)
    }
}

test "AES128GCMScalar matches FIPS 197 S-box, AES-128(0,0), and NIST SP 800-38D Test Cases 1 & 2" {
    expect(AES128GCMScalar.sbox(0x00) == 0x63 && AES128GCMScalar.sbox(0x53) == 0xED && AES128GCMScalar.sbox(0xFF) == 0x16)
    var key = Span<u8>(stack: 16)
    var rk = Span<u8>(stack: 176)
    var blk = Span<u8>(stack: 16)
    var hBytes = Span<u8>(stack: 16)
    AES128GCMScalar.expandKey(key, &rk)
    AES128GCMScalar.encryptBlock(rk, blk, &hBytes)
    expect(hBytes[0] == 0x66 && hBytes[1] == 0xe9 && hBytes[15] == 0x2e)

    var h = Span<u64>(stack: 2)
    h[0] = Endian.loadBE64(hBytes, at: 0)
    h[1] = Endian.loadBE64(hBytes, at: 8)
    var j0 = Span<u8>(stack: 16)
    j0[15] = 1
    var s0 = Span<u8>(stack: 16)
    AES128GCMScalar.encryptBlock(rk, j0, &s0)
    // TC1: empty PT/AAD -> tag = s0 = 58e2fcce...a4e7455a
    expect(s0[0] == 0x58 && s0[1] == 0xe2 && s0[15] == 0x5a)

    // TC2: PT = 0^128, counter=2 -> CT = 0388dace...78, Tag = ab6e47d4...df
    j0[15] = 2
    var ct = Span<u8>(stack: 16)
    AES128GCMScalar.encryptBlock(rk, j0, &ct)
    expect(ct[0] == 0x03 && ct[1] == 0x88 && ct[15] == 0x78)
    var acc = Span<u64>(stack: 2)
    acc[0] = Endian.loadBE64(ct, at: 0)
    acc[1] = Endian.loadBE64(ct, at: 8)
    AES128GCMScalar.ghashMul(&acc, h)
    acc[1] ^= 128
    AES128GCMScalar.ghashMul(&acc, h)
    var tag = Span<u8>(stack: 16)
    let _e0: usize = Endian.storeBE64(&tag, at: 0, acc[0] ^ Endian.loadBE64(s0, at: 0))
    let _e1: usize = Endian.storeBE64(&tag, at: 8, acc[1] ^ Endian.loadBE64(s0, at: 8))
    expect(tag[0] == 0xab && tag[1] == 0x6e && tag[15] == 0xdf)
}
