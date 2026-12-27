/// Verified constant-time RFC 8439 Poly1305 MAC & ChaCha20-Poly1305 AEAD (`Poly1305`, `ChaCha20Poly1305`).
///
/// ```al
/// var key = Span<u8>(stack: 32)
/// var tag = Span<u8>(stack: 16)
/// Poly1305.mac(key, b"al", len: 2, &tag)
/// expect(Poly1305.tagBytes == 16 && Poly1305.keyBytes == 32)
/// ```
///
/// Features a **4-way parallel SIMD Poly1305 kernel (`target(simd)`)** via `Poly1305Neon`
/// (ARM64 NEON `UMULL.2D`/`UMLAL.2D`, x86-64 AVX2, WASM SIMD128 — 64 bytes per carry chain),
/// paired with a Radix-2^44 `target(scalar)` fallback, zero heap allocation, zero recursion,
/// FormalSAT-proven memory safety, and official RFC 8439 §2.5.2 & §2.8.2 test vectors.
proven mod al.std.crypto.poly1305

use al.std.crypto.chacha20
use al.std.crypto.chacha20_neon
use al.std.crypto.constant_time
use al.std.crypto.poly1305_neon
use al.std.intrinsics.simd

/// RFC 8439 Poly1305 one-time authenticator (16-byte tag, 32-byte one-time key).
pub struct Poly1305: Sendable {
    /// Returns the RFC 8439 Poly1305 authentication tag length in bytes (`16`).
    /// @req(RFC-8439)
    pub static var tagBytes: usize spec {
        effects no_alloc, no_recursion
        ensures result == 16
    } { 16 }

    /// RFC 8439 Poly1305 one-time key length in bytes (`32`).
    /// @req(RFC-8439)
    pub static var keyBytes: usize spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    @inline(always)
    private static fun processWords(h: inout Span<u64>, _ r: Span<u64>, _ t0: u64, _ t1: u64, hibit: u64)
    spec {
        effects no_alloc, no_recursion
        requires h.count >= 3 && r.count >= 5
    } {
        let m44: u64 = 0x0FFF_FFFF_FFFF
        let m42: u64 = 0x03FF_FFFF_FFFF
        let h0 = (h[0] +% (t0 & m44)) as u128
        let h1 = (h[1] +% (((t0 >> 44) | (t1 << 20)) & m44)) as u128
        let h2 = (h[2] +% (((t1 >> 24) & m42) | hibit)) as u128
        let r0 = r[0] as u128
        let r1 = r[1] as u128
        let r2 = r[2] as u128
        let s1 = r[3] as u128
        let s2 = r[4] as u128
        let d0: u128 = (h0 *% r0) +% (h1 *% s2) +% (h2 *% s1)
        let d1: u128 = (h0 *% r1) +% (h1 *% r0) +% (h2 *% s2) +% (d0 >> 44)
        let d2: u128 = (h0 *% r2) +% (h1 *% r1) +% (h2 *% r0) +% (d1 >> 44)
        let c2 = (d2 >> 42) as u64
        let n0: u64 = ((d0 as u64) & m44) +% (c2 *% 5)
        h[0] = n0 & m44
        h[1] = ((d1 as u64) & m44) +% (n0 >> 44)
        h[2] = (d2 as u64) & m42
    }

    private static fun feedScalarRange(h: inout Span<u64>, _ r: Span<u64>, _ msg: Span<u8>, startBlk: usize, fullBlocks: usize)
    spec {
        effects no_alloc, no_recursion
        requires h.count >= 3 && r.count >= 5 && startBlk <= fullBlocks && fullBlocks <= 62_500_000 && (fullBlocks << 4) <= msg.count
    } {
        let m44: u64 = 0x0FFF_FFFF_FFFF
        let m42: u64 = 0x03FF_FFFF_FFFF
        let hibit: u64 = (1 as u64) << 40
        let r0 = r[0] as u128
        let r1 = r[1] as u128
        let r2 = r[2] as u128
        let s1 = r[3] as u128
        let s2 = r[4] as u128
        var a0: u64 = h[0]
        var a1: u64 = h[1]
        var a2: u64 = h[2]
        for blkIdx in startBlk..fullBlocks {
            let v = Simd2<u64>.load(msg, at: blkIdx << 4)
            let t0: u64 = v.lane(0)
            let t1: u64 = v.lane(1)
            let h0 = (a0 +% (t0 & m44)) as u128
            let h1 = (a1 +% (((t0 >> 44) | (t1 << 20)) & m44)) as u128
            let h2 = (a2 +% (((t1 >> 24) & m42) | hibit)) as u128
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

    /// 4-way parallel SIMD Poly1305 (`Poly1305Neon.feedQuads`, 64 bytes/iter on ARM64/x86-64/WASM) + Radix-2^44 tail.
    private @target(simd) static fun feedFullBlocks(h: inout Span<u64>, _ r: Span<u64>, _ msg: Span<u8>, fullBlocks: usize)
    spec {
        effects no_alloc, no_recursion
        requires h.count >= 3 && r.count >= 5 && fullBlocks <= 62_500_000 && (fullBlocks << 4) <= msg.count
    } {
        if fullBlocks < 4 {
            Poly1305.feedScalarRange(&h, r, msg, startBlk: 0, fullBlocks: fullBlocks)
            return
        }
        let quads: usize = fullBlocks >> 2
        Poly1305Neon.feedQuads(&h, r, msg, quads: quads)
        let doneBlks: usize = quads << 2
        if doneBlks < fullBlocks {
            Poly1305.feedScalarRange(&h, r, msg, startBlk: doneBlks, fullBlocks: fullBlocks)
        }
    }

    /// Portable Radix-2^44 scalar fallback for `feedFullBlocks` on non-NEON targets.
    private @target(scalar) static fun feedFullBlocks(h: inout Span<u64>, _ r: Span<u64>, _ msg: Span<u8>, fullBlocks: usize)
    spec {
        effects no_alloc, no_recursion
        requires h.count >= 3 && r.count >= 5 && fullBlocks <= 62_500_000 && (fullBlocks << 4) <= msg.count
    } {
        Poly1305.feedScalarRange(&h, r, msg, startBlk: 0, fullBlocks: fullBlocks)
    }

    @inline(always)
    private static fun initializeKey(_ key: Span<u8>, r: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && r.count >= 5
    } {
        let kv = Simd2<u64>.load(key, at: 0)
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

    @inline(always)
    private static fun finalize(h: inout Span<u64>, _ key: Span<u8>, tag: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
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
        let lo = (h0 | (h1 << 44)) as u128
        let hi = ((h1 >> 20) | (h2 << 24)) as u128
        let pad = Simd2<u64>.load(key, at: 16)
        let sumLo: u128 = lo +% (pad.lane(0) as u128)
        let sumHi: u64 = ((hi as u64) +% pad.lane(1)) +% ((sumLo >> 64) as u64)
        Simd2<u64>.make(sumLo as u64, sumHi).store(&tag, at: 0)
    }

    /// Slice-first RFC 8439 Poly1305 16-byte MAC over all bytes of `msg` using 32-byte `key`. @req(RFC-8439)
    pub static fun macSpan(_ key: Span<u8>, _ msg: Span<u8>, tag: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && msg.count <= 1_000_000_000 && tag.count >= 16 } {
        Poly1305.mac(key, msg, len: msg.count, &tag)
    }

    /// Computes RFC 8439 Poly1305 16-byte MAC over `msg[0..count]` using 32-byte `key`.
    /// @req(RFC-8439)
    pub static fun mac(_ key: Span<u8>, _ msg: Span<u8>, len count: usize, tag: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && count <= msg.count && count <= 1_000_000_000 && tag.count >= 16
    } {
        var r = Span<u64>(stack: 5)
        var h = Span<u64>(stack: 3)
        h[0] = 0
        h[1] = 0
        h[2] = 0
        Poly1305.initializeKey(key, &r)
        let fullBlocks: usize = count >> 4
        Poly1305.feedFullBlocks(&h, r, msg, fullBlocks: fullBlocks)
        let tailOff: usize = fullBlocks << 4
        if tailOff < count {
            var blk = Span<u8>(stack: 16)
            let rem: usize = count - tailOff
            for i in 0..16 { blk[i] = 0 }
            for i in 0..rem { blk[i] = msg[tailOff + i] }
            blk[rem] = 1
            let tv = Simd2<u64>.load(blk, at: 0)
            Poly1305.processWords(&h, r, tv.lane(0), tv.lane(1), hibit: 0)
            ConstantTime.wipe(&blk)
        }
        Poly1305.finalize(&h, key, &tag)
        ConstantTime.wipe(&r)
        ConstantTime.wipe(&h)
    }

    private static fun feedPadded16(h: inout Span<u64>, _ r: Span<u64>, _ data: Span<u8>, length: usize)
    spec {
        effects no_alloc, no_recursion
        requires h.count >= 3 && r.count >= 5 && length <= data.count && length <= 1_000_000_000
    } {
        let fullBlocks: usize = length >> 4
        Poly1305.feedFullBlocks(&h, r, data, fullBlocks: fullBlocks)
        let tailOff: usize = fullBlocks << 4
        if tailOff < length {
            var blk = Span<u8>(stack: 16)
            let rem: usize = length - tailOff
            for i in 0..16 { blk[i] = 0 }
            for i in 0..rem { blk[i] = data[tailOff + i] }
            let tv = Simd2<u64>.load(blk, at: 0)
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
        var r = Span<u64>(stack: 5)
        var h = Span<u64>(stack: 3)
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
    /// Encrypts `pt[0..ptN]` into `ct` using 4-block SOA NEON `ChaCha20.xorStreamSimd` + 4-way NEON `Poly1305` and emits 16-byte `tag`.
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
        var otk = Span<u8>(stack: 32)
        ChaCha20Neon.otkAndXorStream(key, nonce: nonce, input: pt, len: ptN, &ct, &otk)
        Poly1305.macAEAD(otk, aad: aad, associatedDataLength: aadN, ct: ct, ciphertextLength: ptN, &tag)
        ConstantTime.wipe(&otk)
    }

    /// Constant-time authenticates `tag` over `(aad, ct)` and decrypts `ct[0..constantTimeN]` into `pt`.
    /// Branchlessly masks `pt` to zero via 16-byte SIMD on authentication failure and zeroizes `otk`/`expected`.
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
        var otk = Span<u8>(stack: 64)
        var expected = Span<u8>(stack: 16)
        ChaCha20.blockSimd(key, counter: 0, nonce: nonce, &otk)
        Poly1305.macAEAD(
            otk, aad: aad, associatedDataLength: aadN, ct: ct, ciphertextLength: constantTimeN, &expected
        )
        let ev: Simd2<u64> = Simd2<u64>.load(expected, at: 0)
        let tv: Simd2<u64> = Simd2<u64>.load(tag, at: 0)
        let diff: Simd2<u64> = ev.xor(tv)
        let ok: bool = (diff.lane(0) | diff.lane(1)) == 0
        ChaCha20.xorStreamSimd(key, counter: 1, nonce: nonce, input: ct, len: constantTimeN, &pt)
        let maskByte: u8 = ok ? 0xFF : 0
        let maskVec: Simd16<u8> = Simd16<u8>.splat(maskByte)
        var off: usize = 0
        while off + 16 <= constantTimeN limit constantTimeN - off invariant off <= constantTimeN {
            Simd16<u8>.load(pt, at: off).and(maskVec).store(&pt, at: off)
            off += 16
        }
        for i in off..constantTimeN {
            pt[i] = pt[i] & maskByte
        }
        ConstantTime.wipe(&otk)
        ConstantTime.wipe(&expected)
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
        expect(Poly1305.tagBytes == 16 && Poly1305.keyBytes == 32)
        expect(tag[0] == 0xa8 && tag[1] == 0x06 && tag[2] == 0x1d && tag[3] == 0xc1)
        expect(tag[4] == 0x30 && tag[5] == 0x51 && tag[6] == 0x36 && tag[7] == 0xc6)
        expect(tag[8] == 0xc2 && tag[9] == 0x2b && tag[10] == 0x8b && tag[11] == 0xaf)
        expect(tag[12] == 0x0c && tag[13] == 0x01 && tag[14] == 0x27 && tag[15] == 0xa9)
    }

    test "ChaCha20-Poly1305 AEAD matches RFC 8439 §2.8.2 & 1280B 4-way NEON multi-block roundtrip" {
        var key = Span<u8>(capacity: 32)
        for i in 0..32 { key[i] = (0x80 + i) as u8 }
        let nonce: Span<u8> = [0x07, 0x00, 0x00, 0x00, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47]
        let aad: Span<u8> = [0x50, 0x51, 0x52, 0x53, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7]
        // style:ignore:next -- RFC 8439 §2.8.2 official 114-byte test plaintext
        let pt: Span<u8> = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
        var ct = Span<u8>(capacity: 114)
        var tag = Span<u8>(capacity: 16)
        var dec = Span<u8>(capacity: 114)
        ChaCha20Poly1305.seal(key, nonce: nonce, aad: aad, associatedDataLength: 12, pt: pt, plaintextLength: 114, &ct, &tag)
        let ok: bool = ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 12, ct: ct, ciphertextLength: 114, tag: tag, &dec)
        expect(ok && tag[0] == 0x1a && tag[1] == 0xe1 && tag[2] == 0x0b && tag[3] == 0x59 && tag[15] == 0x91)
        expect(ct[0] == 0xd3 && ct[1] == 0x1a && ct[2] == 0x8d && ct[3] == 0x34 && dec[0] == pt[0] && dec[113] == pt[113])
        ct[17] = ct[17] ^ 1
        let bad: bool = ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 12, ct: ct, ciphertextLength: 114, tag: tag, &dec)
        expect(!bad && dec[0] == 0 && dec[113] == 0)
        // 1280B packet exercises BOTH 4-block SOA NEON ChaCha20 AND 4-way NEON Poly1305!
        var bigPt = Span<u8>(capacity: 1280)
        var bigCt = Span<u8>(capacity: 1280)
        var bigDec = Span<u8>(capacity: 1280)
        var bigTag = Span<u8>(capacity: 16)
        for i in 0..1280 { bigPt[i] = ((i *% 13) +% 7) as u8 }
        ChaCha20Poly1305.seal(key, nonce: nonce, aad: aad, associatedDataLength: 12, pt: bigPt, plaintextLength: 1280, &bigCt, &bigTag)
        let bigOk: bool = ChaCha20Poly1305.open(key, nonce: nonce, aad: aad, associatedDataLength: 12, ct: bigCt, ciphertextLength: 1280, tag: bigTag, &bigDec)
        expect(bigOk && bigDec[0] == bigPt[0] && bigDec[777] == bigPt[777] && bigDec[1279] == bigPt[1279])
    }
}
