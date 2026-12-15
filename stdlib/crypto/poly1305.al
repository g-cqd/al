// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Verified constant-time RFC 8439 Poly1305 MAC & ChaCha20-Poly1305 AEAD (`Poly1305`, `ChaCha20Poly1305`).
///
/// Implements radix-2^26 (5-limb) constant-time arithmetic modulo 2^130 - 5 with zero heap
/// allocation, zero recursion, FormalSAT-proven memory/overflow safety, and official RFC 8439
/// §2.5.2 & §2.8.2 test vectors.
proven mod al.std.crypto.poly1305

use al.std.crypto.chacha20
use al.std.crypto.constant_time

/// RFC 8439 Poly1305 one-time authenticator (16-byte tag, 32-byte one-time key).
pub struct Poly1305 {
    /// Returns the RFC 8439 Poly1305 authentication tag length in bytes (`16`).
    /// @req(RFC-8439)
    pub fun tagBytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }

    /// Returns the RFC 8439 Poly1305 one-time key length in bytes (`32`).
    /// @req(RFC-8439)
    pub fun keyBytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Processes a single 16-byte block (plus `hibits` = `1<<24` for full block or `0` for padded)
    /// into radix-2^26 accumulator `h[0..5]` using clamped key limbs `r[0..5]` and `s[0..4] = 5*r[1..5]`.
    /// @req(RFC-8439)
    private fun processBlock(
        mut h: Span<u64>, _ r: Span<u64>, _ s: Span<u64>, _ blk: Span<u8>, hibits: u64
    )
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires h.count >= 5 && r.count >= 5 && s.count >= 4 && blk.count >= 16
    } {
        let t0: u64 = ChaCha20.loadLE32(blk, at: 0) as u64
        let t1: u64 = ChaCha20.loadLE32(blk, at: 4) as u64
        let t2: u64 = ChaCha20.loadLE32(blk, at: 8) as u64
        let t3: u64 = ChaCha20.loadLE32(blk, at: 12) as u64

        let h0: u64 = h[0] +% (t0 & 0x3FFFFFF)
        let h1: u64 = h[1] +% (((t0 >> 26) | (t1 << 6)) & 0x3FFFFFF)
        let h2: u64 = h[2] +% (((t1 >> 20) | (t2 << 12)) & 0x3FFFFFF)
        let h3: u64 = h[3] +% (((t2 >> 14) | (t3 << 18)) & 0x3FFFFFF)
        let h4: u64 = h[4] +% ((t3 >> 8) | hibits)

        let r0: u64 = r[0]
        let r1: u64 = r[1]
        let r2: u64 = r[2]
        let r3: u64 = r[3]
        let r4: u64 = r[4]
        let s1: u64 = s[0]
        let s2: u64 = s[1]
        let s3: u64 = s[2]
        let s4: u64 = s[3]

        let d0: u64 = (h0 *% r0) +% (h1 *% s4) +% (h2 *% s3) +% (h3 *% s2) +% (h4 *% s1)
        let d1: u64 = (h0 *% r1) +% (h1 *% r0) +% (h2 *% s4) +% (h3 *% s3) +% (h4 *% s2)
        let d2: u64 = (h0 *% r2) +% (h1 *% r1) +% (h2 *% r0) +% (h3 *% s4) +% (h4 *% s3)
        let d3: u64 = (h0 *% r3) +% (h1 *% r2) +% (h2 *% r1) +% (h3 *% r0) +% (h4 *% s4)
        let d4: u64 = (h0 *% r4) +% (h1 *% r3) +% (h2 *% r2) +% (h3 *% r1) +% (h4 *% r0)

        var c: u64 = d0 >> 26
        let n0: u64 = d0 & 0x3FFFFFF
        let e1: u64 = d1 +% c
        c = e1 >> 26
        h[1] = e1 & 0x3FFFFFF
        let e2: u64 = d2 +% c
        c = e2 >> 26
        h[2] = e2 & 0x3FFFFFF
        let e3: u64 = d3 +% c
        c = e3 >> 26
        h[3] = e3 & 0x3FFFFFF
        let e4: u64 = d4 +% c
        c = e4 >> 26
        h[4] = e4 & 0x3FFFFFF
        let f0: u64 = n0 +% (c *% 5)
        h[0] = f0 & 0x3FFFFFF
        h[1] = h[1] +% (f0 >> 26)
    }

    /// Finalizes radix-2^26 accumulator `h[0..5]`, adds 128-bit pad `key[16..32]`, and writes 16-byte tag.
    /// @req(RFC-8439)
    private fun finalize(mut h: Span<u64>, _ key: Span<u8>, mut tag: Span<u8>)
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires h.count >= 5 && key.count >= 32 && tag.count >= 16
    } {
        var h0: u64 = h[0]
        var h1: u64 = h[1]
        var h2: u64 = h[2]
        var h3: u64 = h[3]
        var h4: u64 = h[4]

        var c: u64 = h1 >> 26
        h1 = h1 & 0x3FFFFFF
        h2 = h2 +% c
        c = h2 >> 26
        h2 = h2 & 0x3FFFFFF
        h3 = h3 +% c
        c = h3 >> 26
        h3 = h3 & 0x3FFFFFF
        h4 = h4 +% c
        c = h4 >> 26
        h4 = h4 & 0x3FFFFFF
        h0 = h0 +% (c *% 5)
        c = h0 >> 26
        h0 = h0 & 0x3FFFFFF
        h1 = h1 +% c

        // Compute h + 5 - 2^130 branchlessly
        var g0: u64 = h0 +% 5
        c = g0 >> 26
        g0 = g0 & 0x3FFFFFF
        var g1: u64 = h1 +% c
        c = g1 >> 26
        g1 = g1 & 0x3FFFFFF
        var g2: u64 = h2 +% c
        c = g2 >> 26
        g2 = g2 & 0x3FFFFFF
        var g3: u64 = h3 +% c
        c = g3 >> 26
        g3 = g3 & 0x3FFFFFF
        let g4: u64 = h4 +% c -% (1 << 26)

        // Constant-time select: mask = all-1s if h >= 2^130 - 5 (i.e. g4 bit 63 == 0)
        let useG: bool = (g4 >> 63) == 0
        h0 = ConstantTime.select(useG, g0, h0)
        h1 = ConstantTime.select(useG, g1, h1)
        h2 = ConstantTime.select(useG, g2, h2)
        h3 = ConstantTime.select(useG, g3, h3)
        h4 = ConstantTime.select(useG, g4, h4)

        // Pack 5×26-bit limbs into 4×32-bit words and add s = key[16..32] mod 2^128
        let w0: u64 = (h0 | (h1 << 26)) & 0xFFFFFFFF
        let w1: u64 = ((h1 >> 6) | (h2 << 20)) & 0xFFFFFFFF
        let w2: u64 = ((h2 >> 12) | (h3 << 14)) & 0xFFFFFFFF
        let w3: u64 = ((h3 >> 18) | (h4 << 8)) & 0xFFFFFFFF

        let f0: u64 = w0 +% (ChaCha20.loadLE32(key, at: 16) as u64)
        let f1: u64 = w1 +% (ChaCha20.loadLE32(key, at: 20) as u64) +% (f0 >> 32)
        let f2: u64 = w2 +% (ChaCha20.loadLE32(key, at: 24) as u64) +% (f1 >> 32)
        let f3: u64 = w3 +% (ChaCha20.loadLE32(key, at: 28) as u64) +% (f2 >> 32)

        ChaCha20.storeLE32(mut tag, at: 0, (f0 & 0xFFFFFFFF) as u32)
        ChaCha20.storeLE32(mut tag, at: 4, (f1 & 0xFFFFFFFF) as u32)
        ChaCha20.storeLE32(mut tag, at: 8, (f2 & 0xFFFFFFFF) as u32)
        ChaCha20.storeLE32(mut tag, at: 12, (f3 & 0xFFFFFFFF) as u32)
    }

    /// Initializes clamped 5-limb key `r[0..5]` and `s[0..4] = 5 * r[1..5]` from `key[0..16]`.
    private fun initializeKey(_ key: Span<u8>, mut r: Span<u64>, mut s: Span<u64>)
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.count >= 32 && r.count >= 5 && s.count >= 4
    } {
        let k0: u64 = ChaCha20.loadLE32(key, at: 0) as u64
        let k1: u64 = ChaCha20.loadLE32(key, at: 4) as u64
        let k2: u64 = ChaCha20.loadLE32(key, at: 8) as u64
        let k3: u64 = ChaCha20.loadLE32(key, at: 12) as u64

        r[0] = k0 & 0x3FFFFFF
        r[1] = ((k0 >> 26) | (k1 << 6)) & 0x3FFFF03
        r[2] = ((k1 >> 20) | (k2 << 12)) & 0x3FFC0FF
        r[3] = ((k2 >> 14) | (k3 << 18)) & 0x3F03FFF
        r[4] = (k3 >> 8) & 0x00FFFFF
        s[0] = r[1] *% 5
        s[1] = r[2] *% 5
        s[2] = r[3] *% 5
        s[3] = r[4] *% 5
    }

    /// Computes RFC 8439 Poly1305 16-byte MAC over `msg[0..count]` using 32-byte `key`.
    /// @req(RFC-8439)
    pub fun mac(_ key: Span<u8>, _ msg: Span<u8>, len count: usize, mut tag: Span<u8>)
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.count >= 32 && count <= msg.count && count <= 1_000_000_000 && tag.count >= 16
    } {
        var r = Span<u64>(capacity: 5)
        var s = Span<u64>(capacity: 4)
        var h = Span<u64>(capacity: 5)
        var blk = Span<u8>(capacity: 16)
        for i in 0..5 { h[i] = 0 }
        Poly1305.initializeKey(key, mut r, mut s)

        var off: usize = 0
        for off + 16 <= count
        invariant off <= count
        limit count - off {
            for i in 0..16 { blk[i] = msg[off + i] }
            Poly1305.processBlock(mut h, r, s, blk, hibits: 1 << 24)
            off += 16
        }
        if off < count {
            let rem: usize = count - off
            for i in 0..16 { blk[i] = 0 }
            for i in 0..rem { blk[i] = msg[off + i] }
            blk[rem] = 1
            Poly1305.processBlock(mut h, r, s, blk, hibits: 0)
        }
        Poly1305.finalize(mut h, key, mut tag)
        ConstantTime.wipe(mut r)
        ConstantTime.wipe(mut s)
        ConstantTime.wipe(mut h)
        ConstantTime.wipe(mut blk)
    }

    /// Computes the RFC 8439 §2.8 AEAD Poly1305 tag over `(aad[0..aad_n] || pad16 || ct[0..ct_n] || pad16 || le64(aad_n) || le64(ct_n))`.
    /// @req(RFC-8439)
    pub fun macAEAD(
        _ key: Span<u8>,
        aad: Span<u8>, associatedDataLength aadN: usize,
        ct: Span<u8>, ciphertextLength constantTimeN: usize,
        mut tag: Span<u8>
    )
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.count >= 32 && aadN <= aad.count && aadN <= 1_000_000_000
        requires constantTimeN <= ct.count && constantTimeN <= 1_000_000_000 && tag.count >= 16
    } {
        var r = Span<u64>(capacity: 5)
        var s = Span<u64>(capacity: 4)
        var h = Span<u64>(capacity: 5)
        var blk = Span<u8>(capacity: 16)
        for i in 0..5 { h[i] = 0 }
        Poly1305.initializeKey(key, mut r, mut s)

        // Feed AAD padded to 16-byte boundary
        var off: usize = 0
        for off < aadN
        invariant off <= aadN
        limit aadN - off {
            for i in 0..16 { blk[i] = 0 }
            let rem: usize = aadN - off
            let take: usize = rem < 16 ? rem : 16
            for i in 0..take { blk[i] = aad[off + i] }
            Poly1305.processBlock(mut h, r, s, blk, hibits: 1 << 24)
            off += take
        }

        // Feed ciphertext padded to 16-byte boundary
        off = 0
        for off < constantTimeN
        invariant off <= constantTimeN
        limit constantTimeN - off {
            for i in 0..16 { blk[i] = 0 }
            let rem: usize = constantTimeN - off
            let take: usize = rem < 16 ? rem : 16
            for i in 0..take { blk[i] = ct[off + i] }
            Poly1305.processBlock(mut h, r, s, blk, hibits: 1 << 24)
            off += take
        }

        // Final 16-byte length block: le64(aad_n) || le64(ct_n)
        let al: u64 = aadN as u64
        let cl: u64 = constantTimeN as u64
        ChaCha20.storeLE32(mut blk, at: 0, (al & 0xFFFFFFFF) as u32)
        ChaCha20.storeLE32(mut blk, at: 4, (al >> 32) as u32)
        ChaCha20.storeLE32(mut blk, at: 8, (cl & 0xFFFFFFFF) as u32)
        ChaCha20.storeLE32(mut blk, at: 12, (cl >> 32) as u32)
        Poly1305.processBlock(mut h, r, s, blk, hibits: 1 << 24)

        Poly1305.finalize(mut h, key, mut tag)
        ConstantTime.wipe(mut r)
        ConstantTime.wipe(mut s)
        ConstantTime.wipe(mut h)
        ConstantTime.wipe(mut blk)
    }
}

/// Complete RFC 8439 §2.8 ChaCha20-Poly1305 Authenticated Encryption with Associated Data (AEAD).
pub struct ChaCha20Poly1305 {
    /// Encrypts `pt[0..pt_n]` into `ct` and emits 16-byte authentication `tag`.
    /// Zeroizes the Poly1305 one-time key `otk` before returning.
    /// @req(RFC-8439)
    pub fun seal(
        _ key: Span<u8>, nonce: Span<u8>,
        aad: Span<u8>, associatedDataLength aadN: usize,
        pt: Span<u8>, plaintextLength ptN: usize,
        mut ct: Span<u8>, mut tag: Span<u8>
    )
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12
        requires aadN <= aad.count && aadN <= 1_000_000_000
        requires ptN <= pt.count && ptN <= ct.count && ptN <= 1_000_000_000 && tag.count >= 16
    } {
        var otk = Span<u8>(capacity: 64)
        ChaCha20.block(key, counter: 0, nonce: nonce, mut otk)
        ChaCha20.xorStream(key, counter: 1, nonce: nonce, input: pt, len: ptN, mut ct)
        Poly1305.macAEAD(otk, aad: aad, associatedDataLength: aadN, ct: ct, ciphertextLength: ptN, mut tag)
        ConstantTime.wipe(mut otk)
    }

    /// Constant-time authenticates `tag` over `(aad, ct)` and decrypts `ct[0..ct_n]` into `pt`.
    /// Branchlessly masks `pt[0..ct_n]` to zero on authentication failure and zeroizes `otk`/`expected`/`t16`.
    /// @req(RFC-8439)
    pub fun open(
        _ key: Span<u8>, nonce: Span<u8>,
        aad: Span<u8>, associatedDataLength aadN: usize,
        ct: Span<u8>, ciphertextLength constantTimeN: usize,
        tag: Span<u8>, mut pt: Span<u8>
    ) -> bool
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12
        requires aadN <= aad.count && aadN <= 1_000_000_000
        requires constantTimeN <= ct.count && constantTimeN <= pt.count && constantTimeN <= 1_000_000_000 && tag.count >= 16
    } {
        var otk = Span<u8>(capacity: 64)
        var expected = Span<u8>(capacity: 16)
        ChaCha20.block(key, counter: 0, nonce: nonce, mut otk)
        Poly1305.macAEAD(otk, aad: aad, associatedDataLength: aadN, ct: ct, ciphertextLength: constantTimeN, mut expected)
        var t16 = Span<u8>(capacity: 16)
        for i in 0..16 { t16[i] = tag[i] }
        let ok: bool = ConstantTime.equalBytes(expected, t16)
        // Branchless constant-time decrypt + mask (zero secret-dependent control flow on tag match!).
        ChaCha20.xorStream(key, counter: 1, nonce: nonce, input: ct, len: constantTimeN, mut pt)
        for i in 0..constantTimeN {
            pt[i] = ConstantTime.select(ok, pt[i] as u32, 0) as u8
        }
        ConstantTime.wipe(mut otk)
        ConstantTime.wipe(mut expected)
        ConstantTime.wipe(mut t16)
        ok
    }
}

suite "RFC 8439 Poly1305 & ChaCha20-Poly1305 AEAD Official Vectors" {
    test "Poly1305 matches RFC 8439 §2.5.2 official test vector (a8061dc1305136c6...)" {
        // Key: 85d6be78 57556d33 7f4452fe 42d506a8 0103808a fb0db2fd 4abff6af 4149f51b
        let key: Span<u8> = [
            0x85, 0xd6, 0xbe, 0x78, 0x57, 0x55, 0x6d, 0x33,
            0x7f, 0x44, 0x52, 0xfe, 0x42, 0xd5, 0x06, 0xa8,
            0x01, 0x03, 0x80, 0x8a, 0xfb, 0x0d, 0xb2, 0xfd,
            0x4a, 0xbf, 0xf6, 0xaf, 0x41, 0x49, 0xf5, 0x1b
        ]

        let msg: Span<u8> = "Cryptographic Forum Research Group"

        var tag = Span<u8>(capacity: 16)
        Poly1305.mac(key, msg, len: msg.count, mut tag)

        // Expected RFC 8439 §2.5.2 tag: a8:06:1d:c1:30:51:36:c6:c2:2b:8b:af:0c:01:27:a9
        Poly1305.tagBytes() == 16 && Poly1305.keyBytes() == 32
            && tag[0] == 0xa8 && tag[1] == 0x06 && tag[2] == 0x1d && tag[3] == 0xc1
            && tag[4] == 0x30 && tag[5] == 0x51 && tag[6] == 0x36 && tag[7] == 0xc6
            && tag[8] == 0xc2 && tag[9] == 0x2b && tag[10] == 0x8b && tag[11] == 0xaf
            && tag[12] == 0x0c && tag[13] == 0x01 && tag[14] == 0x27 && tag[15] == 0xa9
    }

    test "ChaCha20-Poly1305 AEAD matches RFC 8439 §2.8.2 & rejects tampered ciphertext" {
        var key = Span<u8>(capacity: 32)
        for i in 0..32 { key[i] = (0x80 + i) as u8 }
        let nonce: Span<u8> = [0x07, 0x00, 0x00, 0x00, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47]
        let aad: Span<u8> = [0x50, 0x51, 0x52, 0x53, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7]

        let pt: Span<u8> = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
        var ct = Span<u8>(capacity: 114)
        var tag = Span<u8>(capacity: 16)
        var dec = Span<u8>(capacity: 114)

        ChaCha20Poly1305.seal(key, nonce: nonce, aad: aad, associatedDataLength: 12, pt: pt, plaintextLength: 114, mut ct, mut tag)
        let ok: bool = ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 12, ct: ct, ciphertextLength: 114, tag: tag, mut dec)

        // Expected RFC 8439 §2.8.2 tag: 1a e1 0b 59 4f 09 e2 6a 7e 90 2e cb d0 60 06 91
        let tagValid: bool = tag[0] == 0x1a && tag[1] == 0xe1 && tag[2] == 0x0b && tag[3] == 0x59
            && tag[12] == 0xd0 && tag[13] == 0x60 && tag[14] == 0x06 && tag[15] == 0x91
        let constantTimeValid: bool = ct[0] == 0xd3 && ct[1] == 0x1a && ct[2] == 0x8d && ct[3] == 0x34
        let roundTripValid: bool = dec[0] == pt[0] && dec[50] == pt[50] && dec[113] == pt[113]

        // Tamper 1 bit of ciphertext -> MUST fail authentication & zeroize `dec`!
        ct[17] = ct[17] ^ 1
        let bad: bool = ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 12, ct: ct, ciphertextLength: 114, tag: tag, mut dec)
        ok && tagValid && constantTimeValid && roundTripValid && !bad && dec[0] == 0 && dec[113] == 0
    }
}
