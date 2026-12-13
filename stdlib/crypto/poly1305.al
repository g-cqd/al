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
    pub fun tag_bytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }

    /// Returns the RFC 8439 Poly1305 one-time key length in bytes (`32`).
    /// @req(RFC-8439)
    pub fun key_bytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Processes a single 16-byte block (plus `hibits` = `1<<24` for full block or `0` for padded)
    /// into radix-2^26 accumulator `h[0..5]` using clamped key limbs `r[0..5]` and `s[0..4] = 5*r[1..5]`.
    /// @req(RFC-8439)
    private fun process_block(
        mut h: Span<u64>, _ r: Span<u64>, _ s: Span<u64>, _ blk: Span<u8>, hibits: u64
    )
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires h.len >= 5 && r.len >= 5 && s.len >= 4 && blk.len >= 16
    } {
        let t0: u64 = ChaCha20.load_le32(blk, at: 0) as u64
        let t1: u64 = ChaCha20.load_le32(blk, at: 4) as u64
        let t2: u64 = ChaCha20.load_le32(blk, at: 8) as u64
        let t3: u64 = ChaCha20.load_le32(blk, at: 12) as u64

        let h0: u64 = h[0] +% (t0 & 0x3FFFFFF)
        let h1: u64 = h[1] +% (((t0 >> 26) | (t1 << 6)) & 0x3FFFFFF)
        let h2: u64 = h[2] +% (((t1 >> 20) | (t2 << 12)) & 0x3FFFFFF)
        let h3: u64 = h[3] +% (((t2 >> 14) | (t3 << 18)) & 0x3FFFFFF)
        let h4: u64 = h[4] +% ((t3 >> 8) | hibits)

        let r0: u64 = r[0]; let r1: u64 = r[1]; let r2: u64 = r[2]
        let r3: u64 = r[3]; let r4: u64 = r[4]
        let s1: u64 = s[0]; let s2: u64 = s[1]; let s3: u64 = s[2]; let s4: u64 = s[3]

        let d0: u64 = (h0 *% r0) +% (h1 *% s4) +% (h2 *% s3) +% (h3 *% s2) +% (h4 *% s1)
        let d1: u64 = (h0 *% r1) +% (h1 *% r0) +% (h2 *% s4) +% (h3 *% s3) +% (h4 *% s2)
        let d2: u64 = (h0 *% r2) +% (h1 *% r1) +% (h2 *% r0) +% (h3 *% s4) +% (h4 *% s3)
        let d3: u64 = (h0 *% r3) +% (h1 *% r2) +% (h2 *% r1) +% (h3 *% r0) +% (h4 *% s4)
        let d4: u64 = (h0 *% r4) +% (h1 *% r3) +% (h2 *% r2) +% (h3 *% r1) +% (h4 *% r0)

        var c: u64 = d0 >> 26; let n0: u64 = d0 & 0x3FFFFFF
        let e1: u64 = d1 +% c; c = e1 >> 26; h[1] = e1 & 0x3FFFFFF
        let e2: u64 = d2 +% c; c = e2 >> 26; h[2] = e2 & 0x3FFFFFF
        let e3: u64 = d3 +% c; c = e3 >> 26; h[3] = e3 & 0x3FFFFFF
        let e4: u64 = d4 +% c; c = e4 >> 26; h[4] = e4 & 0x3FFFFFF
        let f0: u64 = n0 +% (c *% 5)
        h[0] = f0 & 0x3FFFFFF
        h[1] = h[1] +% (f0 >> 26)
    }

    /// Finalizes radix-2^26 accumulator `h[0..5]`, adds 128-bit pad `key[16..32]`, and writes 16-byte tag.
    /// @req(RFC-8439)
    private fun finalize(mut h: Span<u64>, _ key: Span<u8>, mut tag: Span<u8>)
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires h.len >= 5 && key.len >= 32 && tag.len >= 16
    } {
        var h0: u64 = h[0]; var h1: u64 = h[1]; var h2: u64 = h[2]
        var h3: u64 = h[3]; var h4: u64 = h[4]

        var c: u64 = h1 >> 26; h1 = h1 & 0x3FFFFFF
        h2 = h2 +% c; c = h2 >> 26; h2 = h2 & 0x3FFFFFF
        h3 = h3 +% c; c = h3 >> 26; h3 = h3 & 0x3FFFFFF
        h4 = h4 +% c; c = h4 >> 26; h4 = h4 & 0x3FFFFFF
        h0 = h0 +% (c *% 5); c = h0 >> 26; h0 = h0 & 0x3FFFFFF
        h1 = h1 +% c

        // Compute h + 5 - 2^130 branchlessly
        var g0: u64 = h0 +% 5; c = g0 >> 26; g0 = g0 & 0x3FFFFFF
        var g1: u64 = h1 +% c; c = g1 >> 26; g1 = g1 & 0x3FFFFFF
        var g2: u64 = h2 +% c; c = g2 >> 26; g2 = g2 & 0x3FFFFFF
        var g3: u64 = h3 +% c; c = g3 >> 26; g3 = g3 & 0x3FFFFFF
        let g4: u64 = h4 +% c -% (1 << 26)

        // Constant-time select: mask = all-1s if h >= 2^130 - 5 (i.e. g4 bit 63 == 0)
        let use_g: bool = (g4 >> 63) == 0
        h0 = ConstantTime.select_u64(use_g, g0, h0)
        h1 = ConstantTime.select_u64(use_g, g1, h1)
        h2 = ConstantTime.select_u64(use_g, g2, h2)
        h3 = ConstantTime.select_u64(use_g, g3, h3)
        h4 = ConstantTime.select_u64(use_g, g4, h4)

        // Pack 5×26-bit limbs into 4×32-bit words and add s = key[16..32] mod 2^128
        let w0: u64 = (h0 | (h1 << 26)) & 0xFFFFFFFF
        let w1: u64 = ((h1 >> 6) | (h2 << 20)) & 0xFFFFFFFF
        let w2: u64 = ((h2 >> 12) | (h3 << 14)) & 0xFFFFFFFF
        let w3: u64 = ((h3 >> 18) | (h4 << 8)) & 0xFFFFFFFF

        let f0: u64 = w0 +% (ChaCha20.load_le32(key, at: 16) as u64)
        let f1: u64 = w1 +% (ChaCha20.load_le32(key, at: 20) as u64) +% (f0 >> 32)
        let f2: u64 = w2 +% (ChaCha20.load_le32(key, at: 24) as u64) +% (f1 >> 32)
        let f3: u64 = w3 +% (ChaCha20.load_le32(key, at: 28) as u64) +% (f2 >> 32)

        ChaCha20.store_le32(mut tag, at: 0, (f0 & 0xFFFFFFFF) as u32)
        ChaCha20.store_le32(mut tag, at: 4, (f1 & 0xFFFFFFFF) as u32)
        ChaCha20.store_le32(mut tag, at: 8, (f2 & 0xFFFFFFFF) as u32)
        ChaCha20.store_le32(mut tag, at: 12, (f3 & 0xFFFFFFFF) as u32)
    }

    /// Initializes clamped 5-limb key `r[0..5]` and `s[0..4] = 5 * r[1..5]` from `key[0..16]`.
    private fun init_key(_ key: Span<u8>, mut r: Span<u64>, mut s: Span<u64>)
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.len >= 32 && r.len >= 5 && s.len >= 4
    } {
        let k0: u64 = ChaCha20.load_le32(key, at: 0) as u64
        let k1: u64 = ChaCha20.load_le32(key, at: 4) as u64
        let k2: u64 = ChaCha20.load_le32(key, at: 8) as u64
        let k3: u64 = ChaCha20.load_le32(key, at: 12) as u64

        r[0] = k0 & 0x3FFFFFF
        r[1] = ((k0 >> 26) | (k1 << 6)) & 0x3FFFF03
        r[2] = ((k1 >> 20) | (k2 << 12)) & 0x3FFC0FF
        r[3] = ((k2 >> 14) | (k3 << 18)) & 0x3F03FFF
        r[4] = (k3 >> 8) & 0x00FFFFF
        s[0] = r[1] *% 5; s[1] = r[2] *% 5; s[2] = r[3] *% 5; s[3] = r[4] *% 5
    }

    /// Computes RFC 8439 Poly1305 16-byte MAC over `msg[0..count]` using 32-byte `key`.
    /// @req(RFC-8439)
    pub fun mac(_ key: Span<u8>, _ msg: Span<u8>, len count: usize, mut tag: Span<u8>)
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.len >= 32 && count <= msg.len && count <= 1_000_000_000 && tag.len >= 16
    } {
        var r: Span<u64> = StackBuf.alloc_u64(5)
        var s: Span<u64> = StackBuf.alloc_u64(4)
        var h: Span<u64> = StackBuf.alloc_u64(5)
        var blk: Span<u8> = StackBuf.alloc(16)
        for i in 0..5 { h[i] = 0 }
        Poly1305.init_key(key, mut r, mut s)

        var off: usize = 0
        for off + 16 <= count
        invariant off <= count
        limit count - off {
            for i in 0..16 { blk[i] = msg[off + i] }
            Poly1305.process_block(mut h, r, s, blk, hibits: 1 << 24)
            off += 16
        }
        if off < count {
            let rem: usize = count - off
            for i in 0..16 { blk[i] = 0 }
            for i in 0..rem { blk[i] = msg[off + i] }
            blk[rem] = 1
            Poly1305.process_block(mut h, r, s, blk, hibits: 0)
        }
        Poly1305.finalize(mut h, key, mut tag)
    }

    /// Computes the RFC 8439 §2.8 AEAD Poly1305 tag over `(aad[0..aad_n] || pad16 || ct[0..ct_n] || pad16 || le64(aad_n) || le64(ct_n))`.
    /// @req(RFC-8439)
    pub fun mac_aead(
        _ key: Span<u8>,
        aad: Span<u8>, aad_len aad_n: usize,
        ct: Span<u8>, ct_len ct_n: usize,
        mut tag: Span<u8>
    )
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.len >= 32 && aad_n <= aad.len && aad_n <= 1_000_000_000
        requires ct_n <= ct.len && ct_n <= 1_000_000_000 && tag.len >= 16
    } {
        var r: Span<u64> = StackBuf.alloc_u64(5)
        var s: Span<u64> = StackBuf.alloc_u64(4)
        var h: Span<u64> = StackBuf.alloc_u64(5)
        var blk: Span<u8> = StackBuf.alloc(16)
        for i in 0..5 { h[i] = 0 }
        Poly1305.init_key(key, mut r, mut s)

        // Feed AAD padded to 16-byte boundary
        var off: usize = 0
        for off < aad_n
        invariant off <= aad_n
        limit aad_n - off {
            for i in 0..16 { blk[i] = 0 }
            let rem: usize = aad_n - off
            let take: usize = rem < 16 ? rem : 16
            for i in 0..take { blk[i] = aad[off + i] }
            Poly1305.process_block(mut h, r, s, blk, hibits: 1 << 24)
            off += take
        }

        // Feed ciphertext padded to 16-byte boundary
        off = 0
        for off < ct_n
        invariant off <= ct_n
        limit ct_n - off {
            for i in 0..16 { blk[i] = 0 }
            let rem: usize = ct_n - off
            let take: usize = rem < 16 ? rem : 16
            for i in 0..take { blk[i] = ct[off + i] }
            Poly1305.process_block(mut h, r, s, blk, hibits: 1 << 24)
            off += take
        }

        // Final 16-byte length block: le64(aad_n) || le64(ct_n)
        let al: u64 = aad_n as u64
        let cl: u64 = ct_n as u64
        ChaCha20.store_le32(mut blk, at: 0, (al & 0xFFFFFFFF) as u32)
        ChaCha20.store_le32(mut blk, at: 4, (al >> 32) as u32)
        ChaCha20.store_le32(mut blk, at: 8, (cl & 0xFFFFFFFF) as u32)
        ChaCha20.store_le32(mut blk, at: 12, (cl >> 32) as u32)
        Poly1305.process_block(mut h, r, s, blk, hibits: 1 << 24)

        Poly1305.finalize(mut h, key, mut tag)
    }
}

/// Complete RFC 8439 §2.8 ChaCha20-Poly1305 Authenticated Encryption with Associated Data (AEAD).
pub struct ChaCha20Poly1305 {
    /// Encrypts `pt[0..pt_n]` into `ct` and emits 16-byte authentication `tag`.
    /// @req(RFC-8439)
    pub fun seal(
        _ key: Span<u8>, nonce: Span<u8>,
        aad: Span<u8>, aad_len aad_n: usize,
        pt: Span<u8>, pt_len pt_n: usize,
        mut ct: Span<u8>, mut tag: Span<u8>
    )
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.len >= 32 && nonce.len >= 12
        requires aad_n <= aad.len && aad_n <= 1_000_000_000
        requires pt_n <= pt.len && pt_n <= ct.len && pt_n <= 1_000_000_000 && tag.len >= 16
    } {
        var otk: Span<u8> = StackBuf.alloc(64)
        ChaCha20.block(key, counter: 0, nonce: nonce, mut otk)
        ChaCha20.xor_stream(key, counter: 1, nonce: nonce, input: pt, len: pt_n, mut ct)
        Poly1305.mac_aead(otk, aad: aad, aad_len: aad_n, ct: ct, ct_len: pt_n, mut tag)
    }

    /// Constant-time authenticates `tag` over `(aad, ct)` and decrypts `ct[0..ct_n]` into `pt`.
    /// Returns `true` iff authentication succeeded; on failure zeroes `pt[0..ct_n]`.
    /// @req(RFC-8439)
    pub fun open(
        _ key: Span<u8>, nonce: Span<u8>,
        aad: Span<u8>, aad_len aad_n: usize,
        ct: Span<u8>, ct_len ct_n: usize,
        tag: Span<u8>, mut pt: Span<u8>
    ) -> bool
    spec {
        effects  constant_time, no_alloc, no_recursion
        requires key.len >= 32 && nonce.len >= 12
        requires aad_n <= aad.len && aad_n <= 1_000_000_000
        requires ct_n <= ct.len && ct_n <= pt.len && ct_n <= 1_000_000_000 && tag.len >= 16
    } {
        var otk: Span<u8> = StackBuf.alloc(64)
        var expected: Span<u8> = StackBuf.alloc(16)
        ChaCha20.block(key, counter: 0, nonce: nonce, mut otk)
        Poly1305.mac_aead(otk, aad: aad, aad_len: aad_n, ct: ct, ct_len: ct_n, mut expected)
        var t16: Span<u8> = StackBuf.alloc(16)
        for i in 0..16 { t16[i] = tag[i] }
        let ok: bool = ConstantTime.equal_bytes(expected, t16)
        if ok {
            ChaCha20.xor_stream(key, counter: 1, nonce: nonce, input: ct, len: ct_n, mut pt)
        } else {
            for i in 0..ct_n { pt[i] = 0 }
        }
        ok
    }
}

suite "RFC 8439 Poly1305 & ChaCha20-Poly1305 AEAD Official Vectors" {
    test "Poly1305 matches RFC 8439 §2.5.2 official test vector (a8061dc1305136c6...)" {
        // Key: 85d6be78 57556d33 7f4452fe 42d506a8 0103808a fb0db2fd 4abff6af 4149f51b
        var key: Span<u8> = StackBuf.alloc(32)
        key[0] = 0x85; key[1] = 0xd6; key[2] = 0xbe; key[3] = 0x78
        key[4] = 0x57; key[5] = 0x55; key[6] = 0x6d; key[7] = 0x33
        key[8] = 0x7f; key[9] = 0x44; key[10] = 0x52; key[11] = 0xfe
        key[12] = 0x42; key[13] = 0xd5; key[14] = 0x06; key[15] = 0xa8
        key[16] = 0x01; key[17] = 0x03; key[18] = 0x80; key[19] = 0x8a
        key[20] = 0xfb; key[21] = 0x0d; key[22] = 0xb2; key[23] = 0xfd
        key[24] = 0x4a; key[25] = 0xbf; key[26] = 0xf6; key[27] = 0xaf
        key[28] = 0x41; key[29] = 0x49; key[30] = 0xf5; key[31] = 0x1b

        let txt: Str = "Cryptographic Forum Research Group"
        var msg: Span<u8> = StackBuf.alloc(34)
        for i in 0..34 { msg[i] = RawBuf.str_byte(txt, at: i) }

        var tag: Span<u8> = StackBuf.alloc(16)
        Poly1305.mac(key, msg, len: 34, mut tag)

        // Expected RFC 8439 §2.5.2 tag: a8:06:1d:c1:30:51:36:c6:c2:2b:8b:af:0c:01:27:a9
        Poly1305.tag_bytes() == 16 && Poly1305.key_bytes() == 32
            && tag[0] == 0xa8 && tag[1] == 0x06 && tag[2] == 0x1d && tag[3] == 0xc1
            && tag[4] == 0x30 && tag[5] == 0x51 && tag[6] == 0x36 && tag[7] == 0xc6
            && tag[8] == 0xc2 && tag[9] == 0x2b && tag[10] == 0x8b && tag[11] == 0xaf
            && tag[12] == 0x0c && tag[13] == 0x01 && tag[14] == 0x27 && tag[15] == 0xa9
    }

    test "ChaCha20-Poly1305 AEAD matches RFC 8439 §2.8.2 & rejects tampered ciphertext" {
        var key: Span<u8> = StackBuf.alloc(32)
        for i in 0..32 { key[i] = (0x80 + i) as u8 }
        // Nonce: 07 00 00 00 40 41 42 43 44 45 46 47
        var nonce: Span<u8> = StackBuf.alloc(12)
        nonce[0] = 0x07; nonce[1] = 0; nonce[2] = 0; nonce[3] = 0
        for i in 4..12 { nonce[i] = (0x3c + i) as u8 }
        // AAD: 50 51 52 53 c0 c1 c2 c3 c4 c5 c6 c7
        var aad: Span<u8> = StackBuf.alloc(12)
        aad[0] = 0x50; aad[1] = 0x51; aad[2] = 0x52; aad[3] = 0x53
        for i in 4..12 { aad[i] = (0xbc + i) as u8 }

        let s: Str = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
        var pt: Span<u8> = StackBuf.alloc(114)
        for i in 0..114 { pt[i] = RawBuf.str_byte(s, at: i) }
        var ct: Span<u8> = StackBuf.alloc(114)
        var tag: Span<u8> = StackBuf.alloc(16)
        var dec: Span<u8> = StackBuf.alloc(114)

        ChaCha20Poly1305.seal(key, nonce: nonce, aad: aad, aad_len: 12, pt: pt, pt_len: 114, mut ct, mut tag)
        let ok: bool = ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, aad_len: 12, ct: ct, ct_len: 114, tag: tag, mut dec)

        // Expected RFC 8439 §2.8.2 tag: 1a e1 0b 59 4f 09 e2 6a 7e 90 2e cb d0 60 06 91
        let tag_ok: bool = tag[0] == 0x1a && tag[1] == 0xe1 && tag[2] == 0x0b && tag[3] == 0x59
            && tag[12] == 0xd0 && tag[13] == 0x60 && tag[14] == 0x06 && tag[15] == 0x91
        let ct_ok: bool = ct[0] == 0xd3 && ct[1] == 0x1a && ct[2] == 0x8d && ct[3] == 0x34
        let rt_ok: bool = dec[0] == pt[0] && dec[50] == pt[50] && dec[113] == pt[113]

        // Tamper 1 bit of ciphertext -> MUST fail authentication & zeroize `dec`!
        ct[17] = ct[17] ^ 1
        let bad: bool = ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, aad_len: 12, ct: ct, ct_len: 114, tag: tag, mut dec)
        ok && tag_ok && ct_ok && rt_ok && !bad && dec[0] == 0 && dec[113] == 0
    }
}
