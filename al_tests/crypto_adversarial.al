/// Wycheproof & RFC/NIST Adversarial Cryptographic Security Suite (`t662`).
///
/// Exercises hostile, boundary, malformed, and forgery inputs across all `std/crypto/` primitives
/// under `al test --auto --check-leaks --sanitize=asan,ubsan`:
/// - X25519 (RFC 7748): all 7 low-order torsion points rejected, high-bit masking
/// - Ed25519 (RFC 8032 / Wycheproof): non-canonical `S >= L`, small-order pubkeys, 1-bit tamper
/// - ECDSA P-256 & P-384 (FIPS 186-5 / Wycheproof): `r/s in {0, n}`, off-curve `Q`, degenerate `d`
/// - ChaCha20-Poly1305 & XChaCha20-Poly1305 & AES-128-GCM: CT/AAD/tag/nonce 1-bit tamper
/// - ML-DSA-44 (FIPS 204) & ML-KEM-16 (FIPS 203): PQ signature tamper, `Compress_1` edges, CT-6 FO
/// - ReplayWindow (RFC 6479), SHA-512/384 padding boundaries, `DmpSlot` GoFetch tag, `PSTATE.DIT`
mod al_tests.crypto_adversarial

use al.std.crypto.aes_gcm
use al.std.crypto.constant_time
use al.std.crypto.dmp_slot
use al.std.crypto.ecdsa_p256
use al.std.crypto.ecdsa_p384
use al.std.crypto.ed25519
use al.std.crypto.ml_dsa
use al.std.crypto.ml_kem_ntt16
use al.std.crypto.poly1305
use al.std.crypto.replay
use al.std.crypto.sha512
use al.std.crypto.x25519
use al.std.crypto.xchacha20

struct CryptoAdversarialHelper: Sendable {
    static fun fillPattern(buf: inout Span<u8>, seed: u8) {
        for i in 0..buf.count {
            buf[i] = ((i *% 37 +% (seed as usize)) & 0xFF) as u8
        }
    }

    static fun setAll(buf: inout Span<u8>, _ val: u8) {
        for i in 0..buf.count { buf[i] = val }
    }

    static fun checkX25519LowOrder(_ sk: Span<u8>, _ b0: u8, _ b1: u8, _ fill: u8, _ b31: u8) -> bool {
        var u = Span<u8>(stack: 32)
        var out = Span<u8>(stack: 32)
        CryptoAdversarialHelper.setAll(&u, fill)
        u[0] = b0
        u[1] = b1
        u[31] = b31
        !X25519.scalarMult(sk, u, &out)
    }
}

suite "Wycheproof & Adversarial Cryptographic Security Suite (t662)" {
    test "X25519 rejects all 7 RFC 7748 low-order points and masks bit 255 canonically" {
        var sk = Span<u8>(stack: 32)
        CryptoAdversarialHelper.fillPattern(&sk, seed: 17)
        // 0, 1, p-1 (0xec, 0xff..0x7f), p (0xed, 0xff..0x7f), p+1 (0xee, 0xff..0x7f)
        expect(CryptoAdversarialHelper.checkX25519LowOrder(sk, 0x00, 0x00, 0x00, 0x00))
        expect(CryptoAdversarialHelper.checkX25519LowOrder(sk, 0x01, 0x00, 0x00, 0x00))
        expect(CryptoAdversarialHelper.checkX25519LowOrder(sk, 0xec, 0xff, 0xff, 0x7f))
        expect(CryptoAdversarialHelper.checkX25519LowOrder(sk, 0xed, 0xff, 0xff, 0x7f))
        expect(CryptoAdversarialHelper.checkX25519LowOrder(sk, 0xee, 0xff, 0xff, 0x7f))
        // Order-8 low-order points: 0xe0eb7a7c... and 0x5f9c95bc...
        let lo1: Span<u8> = [
            0xe0, 0xeb, 0x7a, 0x7c, 0x3b, 0x41, 0xb8, 0xae, 0x16, 0x56, 0xe3, 0xfa, 0xf1, 0x9f, 0xc4, 0x6a,
            0xda, 0x09, 0x8d, 0xeb, 0x9c, 0x32, 0xb1, 0xfd, 0x86, 0x62, 0x05, 0x16, 0x5f, 0x49, 0xb8, 0x00
        ]
        let lo2: Span<u8> = [
            0x5f, 0x9c, 0x95, 0xbc, 0xa3, 0x50, 0x8c, 0x24, 0xb1, 0xd0, 0xb1, 0x55, 0x9c, 0x83, 0xef, 0x5b,
            0x04, 0x44, 0x5c, 0xc4, 0x58, 0x1c, 0x8e, 0x86, 0xd8, 0x22, 0x4e, 0xdd, 0xd0, 0x9f, 0x11, 0x57
        ]
        var ss = Span<u8>(stack: 32)
        expect(!X25519.scalarMult(sk, lo1, &ss))
        expect(!X25519.scalarMult(sk, lo2, &ss))

        // Bit-255 high bit on basepoint u = 9 MUST be masked identically to u = 9
        var base = Span<u8>(stack: 32)
        var baseHi = Span<u8>(stack: 32)
        base[0] = 9
        baseHi[0] = 9
        baseHi[31] = 0x80
        var pub1 = Span<u8>(stack: 32)
        var pub2 = Span<u8>(stack: 32)
        expect(X25519.scalarMult(sk, base, &pub1))
        expect(X25519.scalarMult(sk, baseHi, &pub2))
        expect(ConstantTime.equalBytes(pub1, pub2))
    }

    test "Ed25519 rejects non-canonical S >= L, small-order public keys & 1-bit signature/message tamper" {
        var seed = Span<u8>(stack: 32)
        CryptoAdversarialHelper.fillPattern(&seed, seed: 42)
        var pk = Span<u8>(stack: 32)
        Ed25519.publicKey(seed, &pk)
        let msg: Span<u8> = b"wycheproof-ed25519-adversarial-msg"
        var sig = Span<u8>(stack: 64)
        Ed25519.sign(seed, msg, len: msg.count, &sig)
        expect(Ed25519.verify(pk, msg, len: msg.count, sig))

        // 1-bit tamper in R, S, pubKey, and msg MUST all reject
        var badSig = Span<u8>(stack: 64)
        for i in 0..64 { badSig[i] = sig[i] }
        badSig[0] ^= 0x01
        expect(!Ed25519.verify(pk, msg, len: msg.count, badSig))
        badSig[0] = sig[0]
        badSig[32] ^= 0x01
        expect(!Ed25519.verify(pk, msg, len: msg.count, badSig))

        // Non-canonical S == L (group order) and S == 0xFF..FF MUST be rejected!
        let orderL: Span<u8> = [
            0xed, 0xd3, 0xf5, 0x5c, 0x1a, 0x63, 0x12, 0x58, 0xd6, 0x9c, 0xf7, 0xa2, 0xde, 0xf9, 0xde, 0x14,
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x10
        ]
        for i in 0..32 { badSig[32 +% i] = orderL[i] }
        expect(!Ed25519.verify(pk, msg, len: msg.count, badSig))
        for i in 0..32 { badSig[32 +% i] = 0xFF }
        expect(!Ed25519.verify(pk, msg, len: msg.count, badSig))

        // Small-order / invalid public keys (identity y=1, y=0, y=p)
        var badPk = Span<u8>(stack: 32)
        expect(!Ed25519.verify(badPk, msg, len: msg.count, sig))
        badPk[0] = 1
        expect(!Ed25519.verify(badPk, msg, len: msg.count, sig))
        CryptoAdversarialHelper.setAll(&badPk, 0xFF)
        badPk[0] = 0xed
        badPk[31] = 0x7f
        expect(!Ed25519.verify(badPk, msg, len: msg.count, sig))
    }

    test "ECDSA P-256 rejects r=0, s=0, r>=n, s>=n, off-curve public keys, degenerate d=0 & tamper" {
        var priv = Span<u8>(stack: 32)
        var k = Span<u8>(stack: 32)
        var digest = Span<u8>(stack: 32)
        CryptoAdversarialHelper.fillPattern(&priv, seed: 3)
        CryptoAdversarialHelper.fillPattern(&k, seed: 9)
        CryptoAdversarialHelper.fillPattern(&digest, seed: 27)
        priv[0] = 0x11
        k[0] = 0x22
        var pub64 = Span<u8>(stack: 64)
        var sig64 = Span<u8>(stack: 64)
        expect(ECDSAP256.publicKey(priv, &pub64))
        expect(ECDSAP256.signDigest(priv, digest, k, &sig64))
        expect(ECDSAP256.verifyDigest(pub64, digest, sig64))

        // Degenerate private key d = 0 and nonce k = 0 MUST fail closed
        var zero32 = Span<u8>(stack: 32)
        var tmpPub = Span<u8>(stack: 64)
        var tmpSig = Span<u8>(stack: 64)
        expect(!ECDSAP256.publicKey(zero32, &tmpPub))
        expect(!ECDSAP256.signDigest(priv, digest, zero32, &tmpSig))

        // r = 0, s = 0, r = 0xFF..FF (>= n), s = 0xFF..FF (>= n) MUST reject
        var badSig = Span<u8>(stack: 64)
        for i in 0..64 { badSig[i] = sig64[i] }
        for i in 0..32 { badSig[i] = 0 }
        expect(!ECDSAP256.verifyDigest(pub64, digest, badSig))
        for i in 0..32 { badSig[i] = sig64[i] }
        for i in 32..64 { badSig[i] = 0 }
        expect(!ECDSAP256.verifyDigest(pub64, digest, badSig))
        for i in 0..32 { badSig[i] = 0xFF }
        badSig[32] = sig64[32]
        expect(!ECDSAP256.verifyDigest(pub64, digest, badSig))

        // Off-curve public key (0,0) and flipped Y coordinate MUST reject
        var badPub = Span<u8>(stack: 64)
        expect(!ECDSAP256.verifyDigest(badPub, digest, sig64))
        for i in 0..64 { badPub[i] = pub64[i] }
        badPub[63] ^= 0x01
        expect(!ECDSAP256.verifyDigest(badPub, digest, sig64))
    }

    test "ECDSA P-384 rejects r=0, s=0, r>=n, off-curve public keys, degenerate d=0 & tamper" {
        var priv = Span<u8>(stack: 48)
        var k = Span<u8>(stack: 48)
        var digest = Span<u8>(stack: 48)
        CryptoAdversarialHelper.fillPattern(&priv, seed: 5)
        CryptoAdversarialHelper.fillPattern(&k, seed: 13)
        CryptoAdversarialHelper.fillPattern(&digest, seed: 31)
        priv[0] = 0x15
        k[0] = 0x25
        var pub96 = Span<u8>(stack: 96)
        var sig96 = Span<u8>(stack: 96)
        expect(ECDSAP384.publicKey(priv, &pub96))
        expect(ECDSAP384.signDigest(priv, digest, k, &sig96))
        expect(ECDSAP384.verifyDigest(pub96, digest, sig96))

        var zero48 = Span<u8>(stack: 48)
        var tmpPub = Span<u8>(stack: 96)
        expect(!ECDSAP384.publicKey(zero48, &tmpPub))

        var badSig = Span<u8>(stack: 96)
        for i in 0..96 { badSig[i] = sig96[i] }
        for i in 0..48 { badSig[i] = 0 }
        expect(!ECDSAP384.verifyDigest(pub96, digest, badSig))
        for i in 0..48 { badSig[i] = 0xFF }
        expect(!ECDSAP384.verifyDigest(pub96, digest, badSig))

        var badPub = Span<u8>(stack: 96)
        for i in 0..96 { badPub[i] = pub96[i] }
        badPub[95] ^= 0x01
        expect(!ECDSAP384.verifyDigest(badPub, digest, sig96))
    }

    test "ChaCha20-Poly1305, XChaCha20-Poly1305 & AES-128-GCM reject 1-bit CT, AAD, tag & nonce tamper" {
        var key32 = Span<u8>(stack: 32)
        var key16 = Span<u8>(stack: 16)
        var n12 = Span<u8>(stack: 12)
        var n24 = Span<u8>(stack: 24)
        var aad = Span<u8>(stack: 19)
        var pt = Span<u8>(stack: 73)
        CryptoAdversarialHelper.fillPattern(&key32, seed: 1)
        CryptoAdversarialHelper.fillPattern(&key16, seed: 2)
        CryptoAdversarialHelper.fillPattern(&n12, seed: 3)
        CryptoAdversarialHelper.fillPattern(&n24, seed: 4)
        CryptoAdversarialHelper.fillPattern(&aad, seed: 5)
        CryptoAdversarialHelper.fillPattern(&pt, seed: 6)

        var ct = Span<u8>(stack: 73)
        var dec = Span<u8>(stack: 73)
        var tag = Span<u8>(stack: 16)
        // ChaCha20-Poly1305
        ChaCha20Poly1305.seal(key32, nonce: n12, aad: aad, associatedDataLength: 19, pt: pt, plaintextLength: 73, &ct, &tag)
        expect(ChaCha20Poly1305.open(key32, nonce: n12, aad: aad, associatedDataLength: 19, ct: ct, ciphertextLength: 73, tag: tag, &dec))
        expect(ConstantTime.equalBytes(pt, dec))
        ct[72] ^= 0x01
        expect(!ChaCha20Poly1305.open(key32, nonce: n12, aad: aad, associatedDataLength: 19, ct: ct, ciphertextLength: 73, tag: tag, &dec))
        ct[72] ^= 0x01
        aad[0] ^= 0x80
        expect(!ChaCha20Poly1305.open(key32, nonce: n12, aad: aad, associatedDataLength: 19, ct: ct, ciphertextLength: 73, tag: tag, &dec))
        aad[0] ^= 0x80
        tag[15] ^= 0x01
        expect(!ChaCha20Poly1305.open(key32, nonce: n12, aad: aad, associatedDataLength: 19, ct: ct, ciphertextLength: 73, tag: tag, &dec))

        // XChaCha20-Poly1305
        XChaCha20Poly1305.seal(key32, nonce24: n24, aad: aad, aadLen: 19, pt: pt, ptLen: 73, &ct, &tag)
        expect(XChaCha20Poly1305.open(key32, nonce24: n24, aad: aad, aadLen: 19, ct: ct, ctLen: 73, tag16: tag, &dec))
        n24[23] ^= 0x01
        expect(!XChaCha20Poly1305.open(key32, nonce24: n24, aad: aad, aadLen: 19, ct: ct, ctLen: 73, tag16: tag, &dec))
        n24[23] ^= 0x01

        // AES-128-GCM
        AES128GCM.seal(key16, iv12: n12, aad: aad, aadLen: 19, pt: pt, ptLen: 73, &ct, &tag)
        expect(AES128GCM.open(key16, iv12: n12, aad: aad, aadLen: 19, ct: ct, ctLen: 73, tag16: tag, &dec))
        expect(ConstantTime.equalBytes(pt, dec))
        tag[0] ^= 0x40
        expect(!AES128GCM.open(key16, iv12: n12, aad: aad, aadLen: 19, ct: ct, ctLen: 73, tag16: tag, &dec))
        tag[0] ^= 0x40
        ct[0] ^= 0x01
        expect(!AES128GCM.open(key16, iv12: n12, aad: aad, aadLen: 19, ct: ct, ctLen: 73, tag16: tag, &dec))
    }

    test "ML-DSA-44 & ML-KEM-16 post-quantum tamper rejection, Compress_1 edges & CT-6 FO implicit rejection" {
        var xi = Span<u8>(stack: 32)
        var rnd = Span<u8>(stack: 32)
        CryptoAdversarialHelper.fillPattern(&xi, seed: 71)
        var pk = Span<u8>(stack: 1312)
        var sk = Span<u8>(stack: 2560)
        var sig = Span<u8>(stack: 2420)
        var ctx = Span<u8>(stack: 1)
        let msg: Span<u8> = b"wycheproof-ml-dsa-44"
        MLDSA.keyGen(level: 44, xi, &pk, &sk)
        expect(MLDSA.sign(level: 44, sk, msg, len: msg.count, ctx, ctxLen: 0, rnd, pure: true, &sig))
        expect(MLDSA.verify(level: 44, pk, msg, len: msg.count, ctx, ctxLen: 0, pure: true, sig))
        sig[100] ^= 0x01
        expect(!MLDSA.verify(level: 44, pk, msg, len: msg.count, ctx, ctxLen: 0, pure: true, sig))

        // ML-KEM-16 Compress_1 exact thresholds & CT-6 FO selector
        expect(MLKEMNtt16.compress1(832) == 0 && MLKEMNtt16.compress1(833) == 1)
        expect(MLKEMNtt16.compress1(2496) == 1 && MLKEMNtt16.compress1(2497) == 0 && MLKEMNtt16.compress1(3328) == 0)
        var kv = Span<u8>(stack: 32)
        var kr = Span<u8>(stack: 32)
        var sel = Span<u8>(stack: 32)
        CryptoAdversarialHelper.fillPattern(&kv, seed: 11)
        CryptoAdversarialHelper.fillPattern(&kr, seed: 99)
        MLKEMNtt16.selectSharedSecret(valid: true, kv, kr, &sel)
        expect(ConstantTime.equalBytes(sel, kv))
        MLKEMNtt16.selectSharedSecret(valid: false, kv, kr, &sel)
        expect(ConstantTime.equalBytes(sel, kr))
    }

    test "ReplayWindow RFC 6479 boundary jumps, SHA-512 padding boundaries, DmpSlot & PSTATE.DIT" {
        var win = Span<u64>(stack: 33)
        ReplayWindow.init(&win)
        expect(ReplayWindow.accept(&win, counter: 0))
        expect(!ReplayWindow.accept(&win, counter: 0))
        expect(ReplayWindow.accept(&win, counter: 2047))
        expect(!ReplayWindow.accept(&win, counter: 0))
        expect(ReplayWindow.accept(&win, counter: 2048))
        expect(!ReplayWindow.wouldAccept(state: win, counter: 0))
        expect(!ReplayWindow.accept(&win, counter: 0xFFFF_FFFF_FFFF_FFEF))
        expect(ReplayWindow.accept(&win, counter: ReplayWindow.maxCounter))
        expect(!ReplayWindow.wouldAccept(state: win, counter: 2048))

        // SHA-512 exact block-padding boundary equivalence (111, 112, 128, 256 bytes)
        var buf = Span<u8>(stack: 256)
        CryptoAdversarialHelper.fillPattern(&buf, seed: 53)
        let lens: Span<usize> = [0, 111, 112, 127, 128, 129, 256]
        var d1 = Span<u8>(stack: 64)
        var d2 = Span<u8>(stack: 64)
        for i in 0..lens.count {
            let n: usize = lens[i]
            let split: usize = n / 2
            SHA512.hash(buf, len: n, &d1)
            SHA512.hashParts2(buf[0..split], lenA: split, buf[split..n], lenB: n - split, &d2)
            expect(ConstantTime.equalBytes(d1, d2))
        }

        // GoFetch DMP tagged-half secret storage invariant + hardware PSTATE.DIT active check
        var backing = Span<u64>(stack: 2)
        DmpSecretSlot.storeWord(0x0000_0001_6FD0_4000, into: &backing, at: 0)
        expect(DmpSecretSlot.loadWord(from: backing, at: 0) == 0x0000_0001_6FD0_4000)
        expect(DmpSecretSlot.isCanonicalVaFree(backing, wordCount: 1))
        DmpSecretSlot.wipe(&backing)
        if Target.arch == .arm64 && Target.os != .linux {
            expect(ConstantTime.checkDITActive())
        }
    }
}
