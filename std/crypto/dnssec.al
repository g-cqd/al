/// Pure-`al` DNSSEC Cryptographic Signature & DS Digest Verifier (`proven`, zero heap).
///
/// Supports:
/// - **Algorithm 13:** ECDSA P-256 / SHA-256 (`al.std.crypto.ecdsa_p256.ECDSAP256`)
/// - **Algorithm 14:** ECDSA P-384 / SHA-384 (`al.std.crypto.ecdsa_p384.ECDSAP384`)
/// - **Algorithm 15:** Ed25519 (`al.std.crypto.ed25519.Ed25519`)
/// - **Algorithm 18:** Post-Quantum ML-DSA-44 (`al.std.crypto.ml_dsa.MLDSA`, FIPS 204)
/// - **DS Digest Verification:** SHA-256 (Type 2) & SHA-384 (Type 4), plus RFC 4034 Appendix B Key Tag.
///
/// ```al
/// let rdata: Span<u8> = [0x01, 0x01, 0x03, 0x12, 0xAA, 0xBB, 0xCC, 0xDD]
/// expect(DNSSECCrypto.computeKeyTag(rdata, len: 8) != 0)
/// ```
proven mod al.std.crypto.dnssec

use al.std.crypto.constant_time
use al.std.crypto.ecdsa_p256
use al.std.crypto.ecdsa_p384
use al.std.crypto.ed25519
use al.std.crypto.ml_dsa
use al.std.crypto.sha256
use al.std.crypto.sha512

/// Pure-`al` DNSSEC cryptographic verifier (`effects no_alloc, no_recursion`).
pub struct DNSSECCrypto: Sendable {
    /// RFC 4034 Appendix B DNSKEY key tag calculation over raw DNSKEY RDATA (`flags || proto || alg || pubkey`).
    pub static fun computeKeyTag(_ rdata: Span<u8>, len rdataLen: usize) -> u16
    spec { effects no_alloc, no_recursion; requires rdataLen <= rdata.count && rdataLen <= 16_384 } {
        var ac: u32 = 0
        for i in 0..rdataLen {
            let b = rdata[i] as u32
            if (i & 1) == 0 {
                ac = ac +% (b << 8)
            } else {
                ac = ac +% b
            }
        }
        ac = ac +% ((ac >> 16) & 0xFFFF)
        (ac & 0xFFFF) as u16
    }

    /// Verifies an RFC 4034 DS digest (`digestType = 2` SHA-256 or `4` SHA-384) over `wireOwner || dnskeyRdata`.
    pub static fun verifyDSDigest(
        digestType: u8,
        _ wireOwner: Span<u8>, ownerLen: usize,
        _ dnskeyRdata: Span<u8>, rdataLen: usize,
        _ expectedDigest: Span<u8>, digestLen: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires ownerLen <= wireOwner.count && ownerLen <= 255
        requires rdataLen <= dnskeyRdata.count && rdataLen <= 4096
        requires digestLen <= expectedDigest.count && digestLen <= 64
    } {
        let totalLen: usize = ownerLen + rdataLen
        var buf = Span<u8>(stack: 4352)
        for i in 0..ownerLen { buf[i] = wireOwner[i] }
        for i in 0..rdataLen { buf[ownerLen + i] = dnskeyRdata[i] }
        if digestType == 2 {
            if digestLen != 32 { return false }
            var out = Span<u8>(stack: 32)
            SHA256.hash(buf, len: totalLen, &out)
            return ConstantTime.equalBytes(out, expectedDigest[0..32])
        }
        if digestType == 4 {
            if digestLen != 48 { return false }
            var out = Span<u8>(stack: 48)
            SHA512.hash384(buf, len: totalLen, &out)
            return ConstantTime.equalBytes(out, expectedDigest[0..48])
        }
        false
    }

    private static fun verifyECDSA(
        algorithm: u8, _ pubKey: Span<u8>, pkLen: usize, _ signedData: Span<u8>, signedLen: usize, _ sig: Span<u8>, sigLen: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pkLen <= pubKey.count && signedLen <= signedData.count && signedLen <= 65_536 && sigLen <= sig.count
    } {
        if algorithm == 13 && pkLen == 64 && sigLen == 64 {
            return ECDSAP256.verify(pubKey[0..64], signedData, len: signedLen, sig[0..64])
        }
        if algorithm == 14 && pkLen == 96 && sigLen == 96 {
            return ECDSAP384.verify(pubKey[0..96], signedData, len: signedLen, sig[0..96])
        }
        false
    }

    /// Verifies a DNSSEC RRSIG signature for algorithms `13` (P-256), `14` (P-384), `15` (Ed25519),
    /// and `18` (Post-Quantum ML-DSA-44) over canonical RFC 4034 §3.1.8.1 signed data `signedData[0..signedLen)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verifyRRSIG(
        algorithm: u8,
        _ pubKey: Span<u8>, pkLen: usize,
        _ signedData: Span<u8>, signedLen: usize,
        _ sig: Span<u8>, sigLen: usize
    ) -> bool
    spec {
        effects no_alloc, no_recursion
        requires pkLen <= pubKey.count && pkLen <= 4096
        requires signedLen <= signedData.count && signedLen <= 65_536
        requires sigLen <= sig.count && sigLen <= 8192
    } {
        if algorithm == 13 || algorithm == 14 {
            return DNSSECCrypto.verifyECDSA(
                algorithm: algorithm, pubKey, pkLen: pkLen, signedData, signedLen: signedLen, sig, sigLen: sigLen
            )
        }
        if algorithm == 15 && pkLen == 32 && sigLen == 64 {
            return Ed25519.verify(pubKey[0..32], signedData, len: signedLen, sig[0..64])
        }
        if algorithm == 18 && pkLen == 1312 && sigLen == 2420 {
            var emptyCtx = Span<u8>(stack: 1)
            return MLDSA.verify(
                level: 44, pubKey[0..1312], signedData, len: signedLen,
                emptyCtx, ctxLen: 0, pure: true, sig[0..2420]
            )
        }
        false
    }
}

suite "Pure-al DNSSEC Verifier (Alg 13 P-256, Alg 14 P-384, Alg 15 Ed25519, Alg 18 ML-DSA-44)" {
    test "Verifies Alg 15 (Ed25519) & Alg 18 (ML-DSA-44) RRSIGs and rejects 1-bit tamper" {
        var seed = Span<u8>(stack: 32)
        var rnd = Span<u8>(stack: 32)
        for i in 0..32 {
            seed[i] = ((i * 9 + 1) & 0xFF) as u8
            rnd[i] = 0
        }
        let msg: Span<u8> = "RFC4034-Canonical-RRSIG-Test-Payload"

        var edPk = Span<u8>(stack: 32)
        var edSig = Span<u8>(stack: 64)
        Ed25519.publicKey(seed, &edPk)
        Ed25519.sign(seed, msg, len: 36, &edSig)
        expect(DNSSECCrypto.verifyRRSIG(algorithm: 15, edPk, pkLen: 32, msg, signedLen: 36, edSig, sigLen: 64))
        edSig[0] = edSig[0] ^ 0x01
        expect(!DNSSECCrypto.verifyRRSIG(algorithm: 15, edPk, pkLen: 32, msg, signedLen: 36, edSig, sigLen: 64))

        var pqPk = Span<u8>(stack: 1312)
        var pqSk = Span<u8>(stack: 2560)
        var pqSig = Span<u8>(stack: 2420)
        var ctx = Span<u8>(stack: 1)
        MLDSA.keyGen(level: 44, seed, &pqPk, &pqSk)
        expect(MLDSA.sign(level: 44, pqSk, msg, len: 36, ctx, ctxLen: 0, rnd, pure: true, &pqSig))
        expect(DNSSECCrypto.verifyRRSIG(algorithm: 18, pqPk, pkLen: 1312, msg, signedLen: 36, pqSig, sigLen: 2420))
        pqSig[500] = pqSig[500] ^ 0x02
        expect(!DNSSECCrypto.verifyRRSIG(algorithm: 18, pqPk, pkLen: 1312, msg, signedLen: 36, pqSig, sigLen: 2420))
    }

    test "Computes RFC 4034 key tag and verifies SHA-256 DS digest" {
        let owner: Span<u8> = [0x04, 0x74, 0x65, 0x73, 0x74, 0x00]
        let rdata: Span<u8> = [0x01, 0x01, 0x03, 0x12, 0xAA, 0xBB, 0xCC, 0xDD]
        let tag: u16 = DNSSECCrypto.computeKeyTag(rdata, len: 8)
        expect(tag != 0)
        var concat = Span<u8>(stack: 14)
        for i in 0..6 { concat[i] = owner[i] }
        for i in 0..8 { concat[6 + i] = rdata[i] }
        var dig = Span<u8>(stack: 32)
        SHA256.hash(concat, len: 14, &dig)
        expect(DNSSECCrypto.verifyDSDigest(digestType: 2, owner, ownerLen: 6, rdata, rdataLen: 8, dig, digestLen: 32))
        dig[31] = dig[31] ^ 0x01
        expect(!DNSSECCrypto.verifyDSDigest(digestType: 2, owner, ownerLen: 6, rdata, rdataLen: 8, dig, digestLen: 32))
    }
}
