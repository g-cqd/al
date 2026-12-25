/// NIST FIPS 186-5 ECDSA over P-256 (secp256r1 / SHA-256, DNSSEC Algorithm 13, `proven`, `constant_time`, zero heap).
///
/// Supports raw `r || s` (64-byte IEEE P1363 / RFC 6605 DNSSEC) signing & verification and
/// 64-byte raw `(x || y)` public keys (matching DNSSEC Algorithm 13 DNSKEY RDATA directly).
proven mod al.std.crypto.ecdsa_p256

use al.std.crypto.constant_time
use al.std.crypto.nist_ec
use al.std.crypto.nist_ec_table
use al.std.crypto.sha256

/// FIPS 186-5 ECDSA P-256 (secp256r1 + SHA-256, DNSSEC Alg 13, `effects no_alloc, no_recursion`).
pub struct ECDSAP256: Sendable {
    pub static fun publicKeyByteCount() -> usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    pub static fun signatureByteCount() -> usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }

    private static fun loadCurve(
        modP: inout Span<u64>, pR: inout Span<u64>, pR2: inout Span<u64>,
        modN: inout Span<u64>, nR: inout Span<u64>, nR2: inout Span<u64>,
        bM: inout Span<u64>, gPt: inout Span<u64>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires modP.count >= 4 && pR.count >= 4 && pR2.count >= 4
        requires modN.count >= 4 && nR.count >= 4 && nR2.count >= 4 && bM.count >= 4 && gPt.count >= 12
    } {
        let pv: Span<u64> = [0xffffffffffffffff, 0xffffffff, 0x0, 0xffffffff00000001]
        let prv: Span<u64> = [0x1, 0xffffffff00000000, 0xffffffffffffffff, 0xfffffffe]
        let pr2v: Span<u64> = [0x3, 0xfffffffbffffffff, 0xfffffffffffffffe, 0x4fffffffd]
        let nv: Span<u64> = [0xf3b9cac2fc632551, 0xbce6faada7179e84, 0xffffffffffffffff, 0xffffffff00000000]
        let nrv: Span<u64> = [0xc46353d039cdaaf, 0x4319055258e8617b, 0x0, 0xffffffff]
        let nr2v: Span<u64> = [0x83244c95be79eea2, 0x4699799c49bd6fa6, 0x2845b2392b6bec59, 0x66e12d94f3d95620]
        let bv: Span<u64> = [0xd89cdf6229c4bddf, 0xacf005cd78843090, 0xe5a220abf7212ed6, 0xdc30061d04874834]
        let gxv: Span<u64> = [0x79e730d418a9143c, 0x75ba95fc5fedb601, 0x79fb732b77622510, 0x18905f76a53755c6]
        let gyv: Span<u64> = [0xddf25357ce95560a, 0x8b4ab8e4ba19e45c, 0xd2e88688dd21f325, 0x8571ff1825885d85]
        for i in 0..4 {
            modP[i] = pv[i]
            pR[i] = prv[i]
            pR2[i] = pr2v[i]
            modN[i] = nv[i]
            nR[i] = nrv[i]
            nR2[i] = nr2v[i]
            bM[i] = bv[i]
            gPt[i] = gxv[i]
            gPt[4 + i] = gyv[i]
            gPt[8 + i] = prv[i]
        }
    }

    /// Derives the 64-byte raw `(X || Y)` P-256 public key from a 32-byte big-endian private scalar `d`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun publicKey(_ privKey32: Span<u8>, pubKey64: inout Span<u8>) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires privKey32.count >= 32 && pubKey64.count >= 64 } {
        var modP = Span<u64>(stack: 4)
        var pR = Span<u64>(stack: 4)
        var pR2 = Span<u64>(stack: 4)
        var modN = Span<u64>(stack: 4)
        var nR = Span<u64>(stack: 4)
        var nR2 = Span<u64>(stack: 4)
        var bM = Span<u64>(stack: 4)
        var gPt = Span<u64>(stack: 12)
        ECDSAP256.loadCurve(&modP, &pR, &pR2, &modN, &nR, &nR2, &bM, &gPt)

        var d = Span<u64>(stack: 4)
        NistEC.fromBEBytes(privKey32, at: 0, n: 4, &d)
        if NistEC.isZero(d, n: 4) || !NistEC.lessThan(d, modN, n: 4) { return false }

        var loTbl = Span<u64>(stack: 128)
        var hiTbl = Span<u64>(stack: 128)
        NistECTable.loadP256Lo(&loTbl)
        NistECTable.loadP256Hi(&hiTbl)
        var qPt = Span<u64>(stack: 12)
        NistEC.scalarMultBaseComb(d, loTbl, hiTbl, bM, modP, p0Inv: 1, pR, n: 4, &qPt)
        var zInvM = Span<u64>(stack: 4)
        var xM = Span<u64>(stack: 4)
        var yM = Span<u64>(stack: 4)
        var x = Span<u64>(stack: 4)
        var y = Span<u64>(stack: 4)
        let one: Span<u64> = [1, 0, 0, 0]
        NistEC.montInvert(qPt[8..12], modP, m0Inv: 1, pR, n: 4, &zInvM)
        NistEC.montMul(qPt[0..4], zInvM, modP, m0Inv: 1, n: 4, &xM)
        NistEC.montMul(qPt[4..8], zInvM, modP, m0Inv: 1, n: 4, &yM)
        NistEC.montMul(xM, one, modP, m0Inv: 1, n: 4, &x)
        NistEC.montMul(yM, one, modP, m0Inv: 1, n: 4, &y)
        NistEC.toBEBytes(x, n: 4, &pubKey64, at: 0)
        NistEC.toBEBytes(y, n: 4, &pubKey64, at: 32)
        ConstantTime.wipe(&d)
        true
    }

    /// Signs a 32-byte digest with private key `privKey32` and nonce `k32` into 64-byte raw `(r || s)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun signDigest(_ privKey32: Span<u8>, _ digest32: Span<u8>, _ k32: Span<u8>, sig64: inout Span<u8>) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires privKey32.count >= 32 && digest32.count >= 32 && k32.count >= 32 && sig64.count >= 64 } {
        let n0Inv: u64 = 0xccd1c8aaee00bc4f
        let one: Span<u64> = [1, 0, 0, 0]
        let zero: Span<u64> = [0, 0, 0, 0]
        var modP = Span<u64>(stack: 4)
        var pR = Span<u64>(stack: 4)
        var pR2 = Span<u64>(stack: 4)
        var modN = Span<u64>(stack: 4)
        var nR = Span<u64>(stack: 4)
        var nR2 = Span<u64>(stack: 4)
        var bM = Span<u64>(stack: 4)
        var gPt = Span<u64>(stack: 12)
        ECDSAP256.loadCurve(&modP, &pR, &pR2, &modN, &nR, &nR2, &bM, &gPt)

        var d = Span<u64>(stack: 4)
        var k = Span<u64>(stack: 4)
        var z = Span<u64>(stack: 4)
        NistEC.fromBEBytes(privKey32, at: 0, n: 4, &d)
        NistEC.fromBEBytes(k32, at: 0, n: 4, &k)
        NistEC.fromBEBytes(digest32, at: 0, n: 4, &z)
        if NistEC.isZero(d, n: 4) || !NistEC.lessThan(d, modN, n: 4) { return false }
        if NistEC.isZero(k, n: 4) || !NistEC.lessThan(k, modN, n: 4) { return false }
        if !NistEC.lessThan(z, modN, n: 4) { NistEC.modSub(z, modN, modN, n: 4, &z) }

        var loTbl = Span<u64>(stack: 128)
        var hiTbl = Span<u64>(stack: 128)
        NistECTable.loadP256Lo(&loTbl)
        NistECTable.loadP256Hi(&hiTbl)
        var rPt = Span<u64>(stack: 12)
        NistEC.scalarMultBaseComb(k, loTbl, hiTbl, bM, modP, p0Inv: 1, pR, n: 4, &rPt)
        var zInvM = Span<u64>(stack: 4)
        var rxM = Span<u64>(stack: 4)
        var r = Span<u64>(stack: 4)
        NistEC.montInvert(rPt[8..12], modP, m0Inv: 1, pR, n: 4, &zInvM)
        NistEC.montMul(rPt[0..4], zInvM, modP, m0Inv: 1, n: 4, &rxM)
        NistEC.montMul(rxM, one, modP, m0Inv: 1, n: 4, &r)
        if !NistEC.lessThan(r, modN, n: 4) { NistEC.modSub(r, modN, modN, n: 4, &r) }
        if NistEC.isZero(r, n: 4) { return false }

        // s = k^(-1) * (z + r * d) mod n
        var kM = Span<u64>(stack: 4)
        var kInvM = Span<u64>(stack: 4)
        var rM = Span<u64>(stack: 4)
        var dM = Span<u64>(stack: 4)
        var zM = Span<u64>(stack: 4)
        var rdM = Span<u64>(stack: 4)
        var sumM = Span<u64>(stack: 4)
        var sM = Span<u64>(stack: 4)
        var s = Span<u64>(stack: 4)
        NistEC.montMul(k, nR2, modN, m0Inv: n0Inv, n: 4, &kM)
        NistEC.montInvert(kM, modN, m0Inv: n0Inv, nR, n: 4, &kInvM)
        NistEC.montMul(r, nR2, modN, m0Inv: n0Inv, n: 4, &rM)
        NistEC.montMul(d, nR2, modN, m0Inv: n0Inv, n: 4, &dM)
        NistEC.montMul(z, nR2, modN, m0Inv: n0Inv, n: 4, &zM)
        NistEC.montMul(rM, dM, modN, m0Inv: n0Inv, n: 4, &rdM)
        NistEC.modAdd(zM, rdM, modN, n: 4, &sumM)
        NistEC.montMul(kInvM, sumM, modN, m0Inv: n0Inv, n: 4, &sM)
        NistEC.montMul(sM, one, modN, m0Inv: n0Inv, n: 4, &s)
        let ok: bool = !NistEC.isZero(s, n: 4)
        if ok {
            NistEC.toBEBytes(r, n: 4, &sig64, at: 0)
            NistEC.toBEBytes(s, n: 4, &sig64, at: 32)
        } else {
            NistEC.modAdd(zero, zero, modN, n: 4, &s)
        }
        ConstantTime.wipe(&d)
        ConstantTime.wipe(&k)
        ConstantTime.wipe(&kM)
        ConstantTime.wipe(&kInvM)
        ok
    }

    private static fun decodePublicKey(
        _ pubKey64: Span<u8>, _ bM: Span<u64>, _ modP: Span<u64>, _ pR: Span<u64>, _ pR2: Span<u64>, qPt: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pubKey64.count >= 64 && bM.count >= 4 && modP.count >= 4 && pR.count >= 4 && pR2.count >= 4 && qPt.count >= 12 } {
        var qx = Span<u64>(stack: 4)
        var qy = Span<u64>(stack: 4)
        NistEC.fromBEBytes(pubKey64, at: 0, n: 4, &qx)
        NistEC.fromBEBytes(pubKey64, at: 32, n: 4, &qy)
        if !NistEC.lessThan(qx, modP, n: 4) || !NistEC.lessThan(qy, modP, n: 4) { return false }
        var qxM = Span<u64>(stack: 4)
        var qyM = Span<u64>(stack: 4)
        NistEC.montMul(qx, pR2, modP, m0Inv: 1, n: 4, &qxM)
        NistEC.montMul(qy, pR2, modP, m0Inv: 1, n: 4, &qyM)
        if !NistEC.isOnCurve(qxM, qyM, bM, modP, p0Inv: 1, n: 4) { return false }
        for i in 0..4 {
            qPt[i] = qxM[i]
            qPt[4 + i] = qyM[i]
            qPt[8 + i] = pR[i]
        }
        true
    }

    /// Verifies a 64-byte raw `(r || s)` ECDSA P-256 signature over 32-byte digest `digest32` with 64-byte raw `(X || Y)` public key.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verifyDigest(_ pubKey64: Span<u8>, _ digest32: Span<u8>, _ sig64: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires pubKey64.count >= 64 && digest32.count >= 32 && sig64.count >= 64 } {
        let n0Inv: u64 = 0xccd1c8aaee00bc4f
        let one: Span<u64> = [1, 0, 0, 0]
        var modP = Span<u64>(stack: 4)
        var pR = Span<u64>(stack: 4)
        var pR2 = Span<u64>(stack: 4)
        var modN = Span<u64>(stack: 4)
        var nR = Span<u64>(stack: 4)
        var nR2 = Span<u64>(stack: 4)
        var bM = Span<u64>(stack: 4)
        var gPt = Span<u64>(stack: 12)
        ECDSAP256.loadCurve(&modP, &pR, &pR2, &modN, &nR, &nR2, &bM, &gPt)

        var r = Span<u64>(stack: 4)
        var s = Span<u64>(stack: 4)
        NistEC.fromBEBytes(sig64, at: 0, n: 4, &r)
        NistEC.fromBEBytes(sig64, at: 32, n: 4, &s)
        if NistEC.isZero(r, n: 4) || !NistEC.lessThan(r, modN, n: 4) { return false }
        if NistEC.isZero(s, n: 4) || !NistEC.lessThan(s, modN, n: 4) { return false }

        var qPt = Span<u64>(stack: 12)
        if !ECDSAP256.decodePublicKey(pubKey64, bM, modP, pR, pR2, &qPt) { return false }

        var z = Span<u64>(stack: 4)
        NistEC.fromBEBytes(digest32, at: 0, n: 4, &z)
        if !NistEC.lessThan(z, modN, n: 4) { NistEC.modSub(z, modN, modN, n: 4, &z) }

        var sM = Span<u64>(stack: 4)
        var wM = Span<u64>(stack: 4)
        var zM = Span<u64>(stack: 4)
        var rM = Span<u64>(stack: 4)
        var u1M = Span<u64>(stack: 4)
        var u2M = Span<u64>(stack: 4)
        var u1 = Span<u64>(stack: 4)
        var u2 = Span<u64>(stack: 4)
        NistEC.montMul(s, nR2, modN, m0Inv: n0Inv, n: 4, &sM)
        NistEC.montInvert(sM, modN, m0Inv: n0Inv, nR, n: 4, &wM)
        NistEC.montMul(z, nR2, modN, m0Inv: n0Inv, n: 4, &zM)
        NistEC.montMul(r, nR2, modN, m0Inv: n0Inv, n: 4, &rM)
        NistEC.montMul(zM, wM, modN, m0Inv: n0Inv, n: 4, &u1M)
        NistEC.montMul(rM, wM, modN, m0Inv: n0Inv, n: 4, &u2M)
        NistEC.montMul(u1M, one, modN, m0Inv: n0Inv, n: 4, &u1)
        NistEC.montMul(u2M, one, modN, m0Inv: n0Inv, n: 4, &u2)

        var loTbl = Span<u64>(stack: 128)
        var hiTbl = Span<u64>(stack: 128)
        NistECTable.loadP256Lo(&loTbl)
        NistECTable.loadP256Hi(&hiTbl)
        var sum = Span<u64>(stack: 12)
        NistEC.doubleScalarMultWithComb(u1, loTbl, hiTbl, u2, qPt, bM, modP, p0Inv: 1, pR, n: 4, &sum)
        if NistEC.isZero(sum[8..12], n: 4) { return false }

        // ZERO-INVERSION VERIFY CHECK! `x = X / Z == r (mod n)` <-> `X == r * Z (mod p)` OR `X == (r + n) * Z (mod p)`!
        // Eliminates the final 256-bit `montInvert(Z)` completely (~45µs saved per P-256 verify)!
        var rModP = Span<u64>(stack: 4)
        var rZ = Span<u64>(stack: 4)
        NistEC.montMul(r, pR2, modP, m0Inv: 1, n: 4, &rModP)
        NistEC.montMul(rModP, sum[8..12], modP, m0Inv: 1, n: 4, &rZ)
        var diff1: u64 = 0
        for i in 0..4 { diff1 |= sum[i] ^ rZ[i] }
        if diff1 == 0 { return true }
        // Check rare case `x = r + n < p` (only possible when `r < p - n`):
        var pMinusN = Span<u64>(stack: 4)
        NistEC.modSub(modP, modN, modP, n: 4, &pMinusN)
        if !NistEC.lessThan(r, pMinusN, n: 4) { return false }
        var rPlusN = Span<u64>(stack: 4)
        NistEC.modAdd(r, modN, modP, n: 4, &rPlusN)
        NistEC.montMul(rPlusN, pR2, modP, m0Inv: 1, n: 4, &rModP)
        NistEC.montMul(rModP, sum[8..12], modP, m0Inv: 1, n: 4, &rZ)
        var diff2: u64 = 0
        for i in 0..4 { diff2 |= sum[i] ^ rZ[i] }
        diff2 == 0
    }

    /// Verifies an ECDSA P-256 + SHA-256 signature over raw message `msg[0..msgLen)` (DNSSEC Algorithm 13).
    ///
    /// @req(FIPS-186-5)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verify(_ pubKey64: Span<u8>, _ msg: Span<u8>, len msgLen: usize, _ sig64: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires pubKey64.count >= 64 && msgLen <= msg.count && msgLen <= 1_000_000_000 && sig64.count >= 64 } {
        var digest = Span<u8>(stack: 32)
        SHA256.hash(msg, len: msgLen, &digest)
        ECDSAP256.verifyDigest(pubKey64, digest, sig64)
    }
}

suite "FIPS 186-5 ECDSA P-256 (DNSSEC Alg 13) KeyGen, Sign, Verify & On-Curve Validation" {
    test "P-256 keygen, sign, verify, 1-bit tamper & off-curve key rejection" {
        var priv = Span<u8>(stack: 32)
        var k = Span<u8>(stack: 32)
        for i in 0..32 {
            priv[i] = ((i * 5 + 1) & 0xFF) as u8
            k[i] = ((i * 13 + 7) & 0xFF) as u8
        }
        priv[0] = 0x11
        k[0] = 0x22
        var pk = Span<u8>(stack: 64)
        var sig = Span<u8>(stack: 64)
        var digest = Span<u8>(stack: 32)
        let msg: Span<u8> = "DNSSEC-Alg13-ECDSAP256SHA256"
        SHA256.hash(msg, len: 28, &digest)
        expect(ECDSAP256.publicKey(priv, &pk))
        expect(ECDSAP256.signDigest(priv, digest, k, &sig))
        expect(ECDSAP256.verify(pk, msg, len: 28, sig))
        sig[63] = sig[63] ^ 0x01
        expect(!ECDSAP256.verify(pk, msg, len: 28, sig))
        sig[63] = sig[63] ^ 0x01
        pk[0] = pk[0] ^ 0x01
        expect(!ECDSAP256.verify(pk, msg, len: 28, sig))
    }
}
