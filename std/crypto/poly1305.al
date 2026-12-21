/// Verified constant-time RFC 8439 Poly1305 MAC & ChaCha20-Poly1305 AEAD (`Poly1305`, `ChaCha20Poly1305`).
///
/// SOTA Radix-2^44 (3-limb `44 + 44 + 42 = 130` bit, Moon `poly1305-donna-64` / Bernstein) constant-time
/// arithmetic modulo `2^130 - 5` using native 64x64->128 `u128` products (9 multiplies/block vs 25 in
/// radix-2^26) and direct `Simd2<u64>.load` 16-byte loads with zero byte-copy loop, zero heap allocation,
/// zero recursion, FormalSAT-proven memory/overflow safety, and official RFC 8439 §2.5.2 & §2.8.2 vectors.
proven mod al.std.crypto.poly1305

use al.std.crypto.chacha20
use al.std.crypto.constant_time

/// RFC 8439 Poly1305 one-time authenticator (16-byte tag, 32-byte one-time key).
pub struct Poly1305: Sendable {
    /// Returns the RFC 8439 Poly1305 authentication tag length in bytes (`16`).
    /// @req(RFC-8439)
    pub static fun tagBytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }

    /// Returns the RFC 8439 Poly1305 one-time key length in bytes (`32`).
    /// @req(RFC-8439)
    pub static fun keyBytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Processes a single 16-byte word pair `(t0, t1)` with high bit `hibit` (`1<<40` full block, `0` padded)
    /// into Radix-2^44 3-limb accumulator `h[0..3]` using pre-clamped `r[0..5] = [r0, r1, r2, 20*r1, 20*r2]`.
    private static fun processWords(h: inout Span<u64>, _ r: Span<u64>, _ t0: u64, _ t1: u64, hibit: u64)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 3 && r.count >= 5
    } {
        let m44: u64 = 0x0FFF_FFFF_FFFF
        let m42: u64 = 0x03FF_FFFF_FFFF
        let h0: u128 = (h[0] +% (t0 & m44)) as u128
        let h1: u128 = (h[1] +% (((t0 >> 44) | (t1 << 20)) & m44)) as u128
        let h2: u128 = (h[2] +% (((t1 >> 24) & m42) | hibit)) as u128
        let r0: u128 = r[0] as u128
        let r1: u128 = r[1] as u128
        let r2: u128 = r[2] as u128
        let s1: u128 = r[3] as u128
        let s2: u128 = r[4] as u128
        let d0: u128 = (h0 *% r0) +% (h1 *% s2) +% (h2 *% s1)
        let d1: u128 = (h0 *% r1) +% (h1 *% r0) +% (h2 *% s2) +% (d0 >> 44)
        let d2: u128 = (h0 *% r2) +% (h1 *% r1) +% (h2 *% r0) +% (d1 >> 44)
        let c2: u64 = (d2 >> 42) as u64
        let n0: u64 = ((d0 as u64) & m44) +% (c2 *% 5)
        h[0] = n0 & m44
        h[1] = ((d1 as u64) & m44) +% (n0 >> 44)
        h[2] = (d2 as u64) & m42
    }

    /// Feeds `fullBlocks` 16-byte blocks directly from `msg` into `h[0..3]` keeping all 8 limbs in CPU registers
    /// (zero byte-copy loop, zero `Span<u64>` reloads, pure 9x native `mul`+`umulh` per 16 bytes!).
    private static fun feedFullBlocks(h: inout Span<u64>, _ r: Span<u64>, _ msg: Span<u8>, fullBlocks: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 3 && r.count >= 5 && fullBlocks <= 62_500_000 && (fullBlocks << 4) <= msg.count
    } {
        let m44: u64 = 0x0FFF_FFFF_FFFF
        let m42: u64 = 0x03FF_FFFF_FFFF
        let hibit: u64 = (1 as u64) << 40
        let r0: u128 = r[0] as u128
        let r1: u128 = r[1] as u128
        let r2: u128 = r[2] as u128
        let s1: u128 = r[3] as u128
        let s2: u128 = r[4] as u128
        var a0: u64 = h[0]
        var a1: u64 = h[1]
        var a2: u64 = h[2]
        for blkIdx in 0..fullBlocks {
            let v: Simd2<u64> = Simd2<u64>.load(msg, at: blkIdx << 4)
            let t0: u64 = v.lane(0)
            let t1: u64 = v.lane(1)
            let h0: u128 = (a0 +% (t0 & m44)) as u128
            let h1: u128 = (a1 +% (((t0 >> 44) | (t1 << 20)) & m44)) as u128
            let h2: u128 = (a2 +% (((t1 >> 24) & m42) | hibit)) as u128
            let d0: u128 = (h0 *% r0) +% (h1 *% s2) +% (h2 *% s1)
            let d1: u128 = (h0 *% r1) +% (h1 *% r0) +% (h2 *% s2) +% (d0 >> 44)
            let d2: u128 = (h0 *% r2) +% (h1 *% r1) +% (h2 *% r0) +% (d1 >> 44)
            let n0: u64 = ((d0 as u64) & m44) +% (((d2 >> 42) as u64) *% 5)
            a0 = n0 & m44
            a1 = ((d1 as u64) & m44) +% (n0 >> 44)
            a2 = (d2 as u64) & m42
        }
        h[0] = a0
        h[1] = a1
        h[2] = a2
    }

    /// Initializes clamped 3-limb key `r[0..5] = [r0, r1, r2, 20*r1, 20*r2]` from `key[0..16]`.
    private static fun initializeKey(_ key: Span<u8>, r: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && r.count >= 5
    } {
        let kv: Simd2<u64> = Simd2<u64>.load(key, at: 0)
        let k0: u64 = kv.lane(0) & 0x0FFF_FFFC_0FFF_FFFF
        let k1: u64 = kv.lane(1) & 0x0FFF_FFFC_0FFF_FFFC
        let m44: u64 = 0x0FFF_FFFF_FFFF
        let m42: u64 = 0x03FF_FFFF_FFFF
        let r0: u64 = k0 & m44
        let r1: u64 = ((k0 >> 44) | (k1 << 20)) & m44
        let r2: u64 = (k1 >> 24) & m42
        r[0] = r0
        r[1] = r1
        r[2] = r2
        r[3] = r1 *% 20
        r[4] = r2 *% 20
    }

    /// Finalizes Radix-2^44 accumulator `h[0..3]`, adds 128-bit pad `key[16..32]`, and writes 16-byte tag.
    private static fun finalize(h: inout Span<u64>, _ key: Span<u8>, tag: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 3 && key.count >= 32 && tag.count >= 16
    } {
        let m44: u64 = 0x0FFF_FFFF_FFFF
        let m42: u64 = 0x03FF_FFFF_FFFF
        var h0: u64 = h[0]
        var h1: u64 = h[1]
        var h2: u64 = h[2]
        var c: u64 = h1 >> 44
        h1 = h1 & m44
        h2 = h2 +% c
        c = h2 >> 42
        h2 = h2 & m42
        h0 = h0 +% (c *% 5)
        c = h0 >> 44
        h0 = h0 & m44
        h1 = h1 +% c
        c = h1 >> 44
        h1 = h1 & m44
        h2 = h2 +% c
        c = h2 >> 42
        h2 = h2 & m42
        h0 = h0 +% (c *% 5)
        c = h0 >> 44
        h0 = h0 & m44
        h1 = h1 +% c

        var g0: u64 = h0 +% 5
        c = g0 >> 44
        g0 = g0 & m44
        var g1: u64 = h1 +% c
        c = g1 >> 44
        g1 = g1 & m44
        let g2: u64 = h2 +% c -% ((1 as u64) << 42)
        let useG: bool = (g2 >> 63) == 0
        h0 = ConstantTime.select(useG, g0, h0)
        h1 = ConstantTime.select(useG, g1, h1)
        h2 = ConstantTime.select(useG, g2, h2)

        let lo: u128 = (h0 | (h1 << 44)) as u128
        let hi: u128 = ((h1 >> 20) | (h2 << 24)) as u128
        let pad: Simd2<u64> = Simd2<u64>.load(key, at: 16)
        let sumLo: u128 = lo +% (pad.lane(0) as u128)
        let sumHi: u64 = ((hi as u64) +% pad.lane(1)) +% ((sumLo >> 64) as u64)
        Simd2<u64>.make(sumLo as u64, sumHi).store(&tag, at: 0)
    }

    /// Computes RFC 8439 Poly1305 16-byte MAC over `msg[0..count]` using 32-byte `key`.
    /// @req(RFC-8439)
    pub static fun mac(_ key: Span<u8>, _ msg: Span<u8>, len count: usize, tag: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && count <= msg.count && count <= 1_000_000_000 && tag.count >= 16
    } {
        var r = Span<u64>(capacity: 5)
        var h = Span<u64>(capacity: 3)
        h[0] = 0
        h[1] = 0
        h[2] = 0
        Poly1305.initializeKey(key, &r)
        let fullBlocks: usize = count >> 4
        Poly1305.feedFullBlocks(&h, r, msg, fullBlocks: fullBlocks)
        let tailOff: usize = fullBlocks << 4
        if tailOff < count {
            var blk = Span<u8>(capacity: 16)
            let rem: usize = count - tailOff
            for i in 0..16 {
                blk[i] = 0
            }
            for i in 0..rem {
                blk[i] = msg[tailOff + i]
            }
            blk[rem] = 1
            let tv: Simd2<u64> = Simd2<u64>.load(blk, at: 0)
            Poly1305.processWords(&h, r, tv.lane(0), tv.lane(1), hibit: 0)
            ConstantTime.wipe(&blk)
        }
        Poly1305.finalize(&h, key, &tag)
        ConstantTime.wipe(&r)
        ConstantTime.wipe(&h)
    }

    /// Feeds `data[0..length)` zero-padded to a 16-byte boundary with `hibit = 1<<40` (RFC 8439 §2.8 AEAD).
    private static fun feedPadded16(h: inout Span<u64>, _ r: Span<u64>, _ data: Span<u8>, length: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 3 && r.count >= 5 && length <= data.count && length <= 1_000_000_000
    } {
        let fullBlocks: usize = length >> 4
        Poly1305.feedFullBlocks(&h, r, data, fullBlocks: fullBlocks)
        let tailOff: usize = fullBlocks << 4
        if tailOff < length {
            var blk = Span<u8>(capacity: 16)
            let rem: usize = length - tailOff
            for i in 0..16 {
                blk[i] = 0
            }
            for i in 0..rem {
                blk[i] = data[tailOff + i]
            }
            let tv: Simd2<u64> = Simd2<u64>.load(blk, at: 0)
            Poly1305.processWords(&h, r, tv.lane(0), tv.lane(1), hibit: (1 as u64) << 40)
            ConstantTime.wipe(&blk)
        }
    }

    /// Computes the RFC 8439 §2.8 AEAD Poly1305 tag over `(aad || pad16 || ct || pad16 || le64(aadN) || le64(ctN))`.
    /// @req(RFC-8439)
    pub static fun macAEAD(
        _ key: Span<u8>,
        aad: Span<u8>, associatedDataLength aadN: usize,
        ct: Span<u8>, ciphertextLength constantTimeN: usize,
        tag: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && aadN <= aad.count && aadN <= 1_000_000_000
        requires constantTimeN <= ct.count && constantTimeN <= 1_000_000_000 && tag.count >= 16
    } {
        var r = Span<u64>(capacity: 5)
        var h = Span<u64>(capacity: 3)
        h[0] = 0
        h[1] = 0
        h[2] = 0
        Poly1305.initializeKey(key, &r)
        Poly1305.feedPadded16(&h, r, aad, length: aadN)
        Poly1305.feedPadded16(&h, r, ct, length: constantTimeN)
        Poly1305.processWords(&h, r, aadN as u64, constantTimeN as u64, hibit: (1 as u64) << 40)
        Poly1305.finalize(&h, key, &tag)
        ConstantTime.wipe(&r)
        ConstantTime.wipe(&h)
    }
}

/// Complete RFC 8439 §2.8 ChaCha20-Poly1305 Authenticated Encryption with Associated Data (AEAD).
pub struct ChaCha20Poly1305: Sendable {
    /// Encrypts `pt[0..ptN]` into `ct` using NEON `ChaCha20.xorStreamSimd` and emits 16-byte `tag`.
    /// Zeroizes the Poly1305 one-time key `otk` before returning.
    /// @req(RFC-8439)
    pub static fun seal(
        _ key: Span<u8>, nonce: Span<u8>,
        aad: Span<u8>, associatedDataLength aadN: usize,
        pt: Span<u8>, plaintextLength ptN: usize,
        ct: inout Span<u8>, tag: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12
        requires aadN <= aad.count && aadN <= 1_000_000_000
        requires ptN <= pt.count && ptN <= ct.count && ptN <= 1_000_000_000 && tag.count >= 16
    } {
        var otk = Span<u8>(capacity: 64)
        ChaCha20.block(key, counter: 0, nonce: nonce, &otk)
        ChaCha20.xorStreamSimd(key, counter: 1, nonce: nonce, input: pt, len: ptN, &ct)
        Poly1305.macAEAD(otk, aad: aad, associatedDataLength: aadN, ct: ct, ciphertextLength: ptN, &tag)
        ConstantTime.wipe(&otk)
    }

    /// Constant-time authenticates `tag` over `(aad, ct)` and decrypts `ct[0..constantTimeN]` into `pt`.
    /// Branchlessly masks `pt` to zero on authentication failure and zeroizes `otk`/`expected`/`t16`.
    /// @req(RFC-8439)
    pub static fun open(
        _ key: Span<u8>, nonce: Span<u8>,
        aad: Span<u8>, associatedDataLength aadN: usize,
        ct: Span<u8>, ciphertextLength constantTimeN: usize,
        tag: Span<u8>, pt: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12
        requires aadN <= aad.count && aadN <= 1_000_000_000
        requires constantTimeN <= ct.count && constantTimeN <= pt.count
        requires constantTimeN <= 1_000_000_000 && tag.count >= 16
    } {
        var otk = Span<u8>(capacity: 64)
        var expected = Span<u8>(capacity: 16)
        ChaCha20.block(key, counter: 0, nonce: nonce, &otk)
        Poly1305.macAEAD(
            otk, aad: aad, associatedDataLength: aadN, ct: ct, ciphertextLength: constantTimeN, &expected
        )
        var t16 = Span<u8>(capacity: 16)
        for i in 0..16 {
            t16[i] = tag[i]
        }
        let ok: bool = ConstantTime.equalBytes(expected, t16)
        ChaCha20.xorStreamSimd(key, counter: 1, nonce: nonce, input: ct, len: constantTimeN, &pt)
        for i in 0..constantTimeN {
            pt[i] = ConstantTime.select(ok, pt[i] as u32, 0 as u32) as u8
        }
        ConstantTime.wipe(&otk)
        ConstantTime.wipe(&expected)
        ConstantTime.wipe(&t16)
        ok
    }
}

suite "RFC 8439 Poly1305 & ChaCha20-Poly1305 AEAD Official Vectors" {
    test "Poly1305 matches RFC 8439 §2.5.2 official test vector (a8061dc1305136c6...)" {
        let key: Span<u8> = [
            0x85, 0xd6, 0xbe, 0x78, 0x57, 0x55, 0x6d, 0x33,
            0x7f, 0x44, 0x52, 0xfe, 0x42, 0xd5, 0x06, 0xa8,
            0x01, 0x03, 0x80, 0x8a, 0xfb, 0x0d, 0xb2, 0xfd,
            0x4a, 0xbf, 0xf6, 0xaf, 0x41, 0x49, 0xf5, 0x1b
        ]
        let msg: Span<u8> = "Cryptographic Forum Research Group"
        var tag = Span<u8>(capacity: 16)
        Poly1305.mac(key, msg, len: msg.count, &tag)
        expect(Poly1305.tagBytes() == 16)
        expect(Poly1305.keyBytes() == 32)
        expect(tag[0] == 0xa8)
        expect(tag[1] == 0x06)
        expect(tag[2] == 0x1d)
        expect(tag[3] == 0xc1)
        expect(tag[4] == 0x30)
        expect(tag[5] == 0x51)
        expect(tag[6] == 0x36)
        expect(tag[7] == 0xc6)
        expect(tag[8] == 0xc2)
        expect(tag[9] == 0x2b)
        expect(tag[10] == 0x8b)
        expect(tag[11] == 0xaf)
        expect(tag[12] == 0x0c)
        expect(tag[13] == 0x01)
        expect(tag[14] == 0x27)
        expect(tag[15] == 0xa9)
    }

    test "ChaCha20-Poly1305 AEAD matches RFC 8439 §2.8.2 & rejects tampered ciphertext" {
        var key = Span<u8>(capacity: 32)
        for i in 0..32 {
            key[i] = (0x80 + i) as u8
        }
        let nonce: Span<u8> = [0x07, 0x00, 0x00, 0x00, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47]
        let aad: Span<u8> = [0x50, 0x51, 0x52, 0x53, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7]
        // style:ignore:next -- RFC 8439 §2.8.2 official 114-byte test plaintext
        let pt: Span<u8> = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
        var ct = Span<u8>(capacity: 114)
        var tag = Span<u8>(capacity: 16)
        var dec = Span<u8>(capacity: 114)
        ChaCha20Poly1305.seal(
            key, nonce: nonce, aad: aad, associatedDataLength: 12, pt: pt, plaintextLength: 114, &ct, &tag
        )
        let ok: bool = ChaCha20Poly1305.open(
            key, nonce: nonce, aad: aad, associatedDataLength: 12, ct: ct, ciphertextLength: 114, tag: tag, &dec
        )
        let tagValid: bool = tag[0] == 0x1a && tag[1] == 0xe1 && tag[2] == 0x0b && tag[3] == 0x59
            && tag[12] == 0xd0 && tag[13] == 0x60 && tag[14] == 0x06 && tag[15] == 0x91
        let constantTimeValid: bool = ct[0] == 0xd3 && ct[1] == 0x1a && ct[2] == 0x8d && ct[3] == 0x34
        let roundTripValid: bool = dec[0] == pt[0] && dec[50] == pt[50] && dec[113] == pt[113]
        ct[17] = ct[17] ^ 1
        let bad: bool = ChaCha20Poly1305.open(
            key, nonce: nonce, aad: aad, associatedDataLength: 12, ct: ct, ciphertextLength: 114, tag: tag, &dec
        )
        expect(ok)
        expect(tagValid)
        expect(constantTimeValid)
        expect(roundTripValid)
        expect(!bad)
        expect(dec[0] == 0)
        expect(dec[113] == 0)
    }
}
