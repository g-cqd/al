/// Pure-`al` `draft-irtf-cfrg-xchacha-03` HChaCha20 & AEAD_XChaCha20_Poly1305 using hardware `Simd4<u32>`.
///
/// ```al
/// expect(XChaCha20Poly1305.keyBytes() == 32 && XChaCha20Poly1305.nonceBytes() == 24)
/// ```
proven mod al.std.crypto.xchacha20

use al.std.core.endian
use al.std.crypto.chacha20
use al.std.crypto.constant_time
use al.std.crypto.poly1305
use al.std.intrinsics.simd

/// `draft-irtf-cfrg-xchacha-03` HChaCha20 subkey derivation and XChaCha20-Poly1305 AEAD.
pub struct XChaCha20Poly1305: Sendable {
    /// Key size in bytes (`32`).
    pub static fun keyBytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Extended nonce size in bytes (`24`).
    pub static fun nonceBytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 24
    } { 24 }

    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    private static fun doubleRound(
        r0: inout Simd4<u32>, r1: inout Simd4<u32>, r2: inout Simd4<u32>, r3: inout Simd4<u32>,
        _ rot8Tbl: Simd16<u8>
    )
    spec {
        effects no_alloc, no_recursion
    } {
        r0 = r0.add(r1)
        r3 = r3.xor(r0).rotl(16)
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(12)
        r0 = r0.add(r1)
        r3 = r3.xor(r0).as_simd16().tbl(rot8Tbl).as_simd4()
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(7)
        r1 = r1.rotate_lanes(1)
        r2 = r2.rotate_lanes(2)
        r3 = r3.rotate_lanes(3)
        r0 = r0.add(r1)
        r3 = r3.xor(r0).rotl(16)
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(12)
        r0 = r0.add(r1)
        r3 = r3.xor(r0).as_simd16().tbl(rot8Tbl).as_simd4()
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(7)
        r1 = r1.rotate_lanes(3)
        r2 = r2.rotate_lanes(2)
        r3 = r3.rotate_lanes(1)
    }

    @inline(always)
    private static fun hchacha20Core(_ key32: Span<u8>, nonce16: Span<u8>, out32: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires key32.count >= 32 && nonce16.count >= 16 && out32.count >= 32
    } {
        var r0: Simd4<u32> = Simd4<u32>.make(0x61707865, 0x3320646e, 0x79622d32, 0x6b206574)
        var r1: Simd4<u32> = Simd4<u32>.load(key32, at: 0)
        var r2: Simd4<u32> = Simd4<u32>.load(key32, at: 16)
        var r3: Simd4<u32> = Simd4<u32>.load(nonce16, at: 0)
        let rot8Tbl: Simd16<u8> = Simd4<u32>.make(0x0201_0003, 0x0605_0407, 0x0A09_080B, 0x0E0D_0C0F).as_simd16()
        for _ in 0..10 {
            XChaCha20Poly1305.doubleRound(&r0, &r1, &r2, &r3, rot8Tbl)
        }
        r0.store(&out32, at: 0)
        r3.store(&out32, at: 16)
    }

    @inline(always)
    private static fun buildSubNonce(_ nonce24: Span<u8>, nonce12: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires nonce24.count >= 24 && nonce12.count >= 12
    } {
        let _w0: usize = Endian.storeLE32(&nonce12, at: 0, 0)
        let _w1: usize = Endian.storeLE32(&nonce12, at: 4, Endian.loadLE32(nonce24, at: 16))
        let _w2: usize = Endian.storeLE32(&nonce12, at: 8, Endian.loadLE32(nonce24, at: 20))
    }

    /// Derives a 32-byte HChaCha20 subkey from `(key32, nonce16)` per `draft-irtf-cfrg-xchacha-03 §2.2`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hchacha20(_ key32: Span<u8>, nonce16: Span<u8>, out32: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key32.count >= 32 && nonce16.count >= 16 && out32.count >= 32
    } {
        XChaCha20Poly1305.hchacha20Core(key32, nonce16: nonce16, &out32)
    }

    /// Seals plaintext with AEAD_XChaCha20_Poly1305 (`nonce24` = 24 bytes).
    pub static fun seal(
        _ key32: Span<u8>,
        nonce24: Span<u8>,
        aad: Span<u8>,
        aadLen: usize,
        pt: Span<u8>,
        ptLen: usize,
        ctOut: inout Span<u8>,
        tagOut16: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key32.count >= 32 && nonce24.count >= 24 && tagOut16.count >= 16
        requires aadLen <= aad.count && aadLen <= 1_000_000_000
        requires ptLen <= pt.count && ptLen <= ctOut.count && ptLen <= 1_000_000_000
    } {
        var subkey = Span<u8>(stack: 32)
        var nonce12 = Span<u8>(stack: 12)
        var otk = Span<u8>(stack: 64)
        XChaCha20Poly1305.hchacha20Core(key32, nonce16: nonce24, &subkey)
        XChaCha20Poly1305.buildSubNonce(nonce24, &nonce12)
        ChaCha20.blockSimd(subkey, counter: 0, nonce12, &otk)
        ChaCha20.xorStreamSimd(subkey, counter: 1, nonce12, pt, len: ptLen, &ctOut)
        Poly1305.macAEAD(
            otk, aad: aad, associatedDataLength: aadLen,
            ct: ctOut, ciphertextLength: ptLen, &tagOut16
        )
        ConstantTime.wipe(&otk)
        ConstantTime.wipe(&subkey)
        ConstantTime.wipe(&nonce12)
    }

    /// Opens ciphertext with AEAD_XChaCha20_Poly1305; wipes `ptOut` on tag failure.
    pub static fun open(
        _ key32: Span<u8>,
        nonce24: Span<u8>,
        aad: Span<u8>,
        aadLen: usize,
        ct: Span<u8>,
        ctLen: usize,
        tag16: Span<u8>,
        ptOut: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key32.count >= 32 && nonce24.count >= 24 && tag16.count >= 16
        requires aadLen <= aad.count && aadLen <= 1_000_000_000
        requires ctLen <= ct.count && ctLen <= ptOut.count && ctLen <= 1_000_000_000
    } {
        var subkey = Span<u8>(stack: 32)
        var nonce12 = Span<u8>(stack: 12)
        XChaCha20Poly1305.hchacha20Core(key32, nonce16: nonce24, &subkey)
        XChaCha20Poly1305.buildSubNonce(nonce24, &nonce12)
        let ok: bool = ChaCha20Poly1305.open(
            subkey, nonce: nonce12, aad: aad, associatedDataLength: aadLen,
            ct: ct, ciphertextLength: ctLen, tag: tag16, &ptOut
        )
        ConstantTime.wipe(&subkey)
        ConstantTime.wipe(&nonce12)
        ok
    }
}

suite "draft-irtf-cfrg-xchacha-03 Official Vectors" {
    test "HChaCha20 §2.2.1 official test vector matches exact subkey" {
        var key = Span<u8>(stack: 32)
        for i in 0..32 { key[i] = i as u8 }
        let nonce16: Span<u8> = [
            0x00, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x4a,
            0x00, 0x00, 0x00, 0x00, 0x31, 0x41, 0x59, 0x27
        ]
        var sub = Span<u8>(stack: 32)
        XChaCha20Poly1305.hchacha20(key, nonce16: nonce16, &sub)
        expect(sub[0] == 0x82 && sub[1] == 0x41 && sub[2] == 0x3b && sub[3] == 0x42)
        expect(sub[28] == 0x26 && sub[29] == 0xd3 && sub[30] == 0xec && sub[31] == 0xdc)
    }

    test "XChaCha20-Poly1305 §A.3.1 seals, verifies, and rejects tampered tag" {
        var key = Span<u8>(stack: 32)
        for i in 0..32 { key[i] = (0x80 + i) as u8 }
        let nonce24: Span<u8> = [
            0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47,
            0x48, 0x49, 0x4a, 0x4b, 0x4c, 0x4d, 0x4e, 0x4f,
            0x50, 0x51, 0x52, 0x53, 0x54, 0x55, 0x56, 0x57
        ]
        let aad: Span<u8> = [0x50, 0x51, 0x52, 0x53, 0xc0, 0xc1, 0xc2, 0xc3, 0xc4, 0xc5, 0xc6, 0xc7]
        // style:ignore:next -- draft-irtf-cfrg-xchacha-03 §A.3.1 official 114-byte test plaintext
        let pt: Span<u8> = "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it."
        var ct = Span<u8>(stack: 114)
        var tag = Span<u8>(stack: 16)
        var dec = Span<u8>(stack: 114)
        XChaCha20Poly1305.seal(key, nonce24: nonce24, aad: aad, aadLen: 12, pt: pt, ptLen: 114, &ct, &tag)
        expect(ct[0] == 0xbd && ct[1] == 0x6d && ct[2] == 0x17 && ct[3] == 0x9d)
        expect(tag[0] == 0xc0 && tag[1] == 0x87 && tag[14] == 0xcf && tag[15] == 0x49)
        let ok: bool = XChaCha20Poly1305.open(
            key, nonce24: nonce24, aad: aad, aadLen: 12, ct: ct, ctLen: 114, tag16: tag, &dec
        )
        expect(ok && dec[0] == pt[0] && dec[113] == pt[113])
        ct[5] = ct[5] ^ 1
        let bad: bool = XChaCha20Poly1305.open(
            key, nonce24: nonce24, aad: aad, aadLen: 12, ct: ct, ctLen: 114, tag16: tag, &dec
        )
        expect(!bad && dec[0] == 0)
    }
}
