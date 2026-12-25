// style:disable:file lint function_body_length -- Constant-time ECDSA P-256 sign/verify with complete stack secret zeroization
/// NIST FIPS 186-5 ECDSA over P-256 (secp256r1 / SHA-256, DNSSEC Algorithm 13, `proven`, `constant_time`, zero heap).
///
/// Supports raw `r || s` (64-byte IEEE P1363 / RFC 6605 DNSSEC) signing & verification and
/// 64-byte raw `(x || y)` public keys (matching DNSSEC Algorithm 13 DNSKEY RDATA directly).
proven mod al.std.crypto.ecdsa_p256

use al.std.crypto.constant_time
use al.std.crypto.nist_ec
use al.std.crypto.nist_ec_field
use al.std.crypto.nist_ec_jac
use al.std.crypto.nist_ec_mont_mul
use al.std.crypto.nist_ec_mont_sqr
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
        NistField.fromBEBytes(privKey32, at: 0, n: 4, &d)
        if NistField.isZero(d, n: 4) || !NistField.lessThan(d, modN, n: 4) { return false }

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
        NistMontSqr.montInvert(qPt[8..12], modP, m0Inv: 1, pR, n: 4, &zInvM)
        NistMontMul.montMul(qPt[0..4], zInvM, modP, m0Inv: 1, n: 4, &xM)
        NistMontMul.montMul(qPt[4..8], zInvM, modP, m0Inv: 1, n: 4, &yM)
        NistMontMul.montMul(xM, one, modP, m0Inv: 1, n: 4, &x)
        NistMontMul.montMul(yM, one, modP, m0Inv: 1, n: 4, &y)
        NistField.toBEBytes(x, n: 4, &pubKey64, at: 0)
        NistField.toBEBytes(y, n: 4, &pubKey64, at: 32)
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
        NistField.fromBEBytes(privKey32, at: 0, n: 4, &d)
        NistField.fromBEBytes(k32, at: 0, n: 4, &k)
        NistField.fromBEBytes(digest32, at: 0, n: 4, &z)
        if NistField.isZero(d, n: 4) || !NistField.lessThan(d, modN, n: 4) {
            ConstantTime.wipe(&d)
            ConstantTime.wipe(&k)
            return false
        }
        if NistField.isZero(k, n: 4) || !NistField.lessThan(k, modN, n: 4) {
            ConstantTime.wipe(&d)
            ConstantTime.wipe(&k)
            return false
        }
        if !NistField.lessThan(z, modN, n: 4) { NistField.modSub(z, modN, modN, n: 4, &z) }

        var loTbl = Span<u64>(stack: 128)
        var hiTbl = Span<u64>(stack: 128)
        NistECTable.loadP256Lo(&loTbl)
        NistECTable.loadP256Hi(&hiTbl)
        var rPt = Span<u64>(stack: 12)
        NistEC.scalarMultBaseComb(k, loTbl, hiTbl, bM, modP, p0Inv: 1, pR, n: 4, &rPt)
        var zInvM = Span<u64>(stack: 4)
        var rxM = Span<u64>(stack: 4)
        var r = Span<u64>(stack: 4)
        NistMontSqr.montInvert(rPt[8..12], modP, m0Inv: 1, pR, n: 4, &zInvM)
        NistMontMul.montMul(rPt[0..4], zInvM, modP, m0Inv: 1, n: 4, &rxM)
        NistMontMul.montMul(rxM, one, modP, m0Inv: 1, n: 4, &r)
        if !NistField.lessThan(r, modN, n: 4) { NistField.modSub(r, modN, modN, n: 4, &r) }
        if NistField.isZero(r, n: 4) {
            ConstantTime.wipe(&d)
            ConstantTime.wipe(&k)
            ConstantTime.wipe(&rPt)
            ConstantTime.wipe(&zInvM)
            ConstantTime.wipe(&rxM)
            return false
        }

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
        NistMontMul.montMul(k, nR2, modN, m0Inv: n0Inv, n: 4, &kM)
        NistMontSqr.montInvert(kM, modN, m0Inv: n0Inv, nR, n: 4, &kInvM)
        NistMontMul.montMul(r, nR2, modN, m0Inv: n0Inv, n: 4, &rM)
        NistMontMul.montMul(d, nR2, modN, m0Inv: n0Inv, n: 4, &dM)
        NistMontMul.montMul(z, nR2, modN, m0Inv: n0Inv, n: 4, &zM)
        NistMontMul.montMul(rM, dM, modN, m0Inv: n0Inv, n: 4, &rdM)
        NistField.modAdd(zM, rdM, modN, n: 4, &sumM)
        NistMontMul.montMul(kInvM, sumM, modN, m0Inv: n0Inv, n: 4, &sM)
        NistMontMul.montMul(sM, one, modN, m0Inv: n0Inv, n: 4, &s)
        let ok: bool = !NistField.isZero(s, n: 4)
        if ok {
            NistField.toBEBytes(r, n: 4, &sig64, at: 0)
            NistField.toBEBytes(s, n: 4, &sig64, at: 32)
        } else {
            NistField.modAdd(zero, zero, modN, n: 4, &s)
        }
        ConstantTime.wipe(&d)
        ConstantTime.wipe(&dM)
        ConstantTime.wipe(&k)
        ConstantTime.wipe(&kM)
        ConstantTime.wipe(&kInvM)
        ConstantTime.wipe(&rdM)
        ConstantTime.wipe(&sumM)
        ConstantTime.wipe(&rPt)
        ConstantTime.wipe(&zInvM)
        ConstantTime.wipe(&rxM)
        ok
    }

    private static fun decodePublicKey(
        _ pubKey64: Span<u8>, _ bM: Span<u64>, _ modP: Span<u64>, _ pR: Span<u64>, _ pR2: Span<u64>, qPt: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pubKey64.count >= 64 && bM.count >= 4 && modP.count >= 4 && pR.count >= 4 && pR2.count >= 4 && qPt.count >= 12 } {
        var qx = Span<u64>(stack: 4)
        var qy = Span<u64>(stack: 4)
        NistField.fromBEBytes(pubKey64, at: 0, n: 4, &qx)
        NistField.fromBEBytes(pubKey64, at: 32, n: 4, &qy)
        if !NistField.lessThan(qx, modP, n: 4) || !NistField.lessThan(qy, modP, n: 4) { return false }
        var qxM = Span<u64>(stack: 4)
        var qyM = Span<u64>(stack: 4)
        NistMontMul.montMul(qx, pR2, modP, m0Inv: 1, n: 4, &qxM)
        NistMontMul.montMul(qy, pR2, modP, m0Inv: 1, n: 4, &qyM)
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
        NistField.fromBEBytes(sig64, at: 0, n: 4, &r)
        NistField.fromBEBytes(sig64, at: 32, n: 4, &s)
        if NistField.isZero(r, n: 4) || !NistField.lessThan(r, modN, n: 4) { return false }
        if NistField.isZero(s, n: 4) || !NistField.lessThan(s, modN, n: 4) { return false }

        var qPt = Span<u64>(stack: 12)
        if !ECDSAP256.decodePublicKey(pubKey64, bM, modP, pR, pR2, &qPt) { return false }

        var z = Span<u64>(stack: 4)
        NistField.fromBEBytes(digest32, at: 0, n: 4, &z)
        if !NistField.lessThan(z, modN, n: 4) { NistField.modSub(z, modN, modN, n: 4, &z) }

        var wRaw = Span<u64>(stack: 4)
        var wM = Span<u64>(stack: 4)
        var u1 = Span<u64>(stack: 4)
        var u2 = Span<u64>(stack: 4)
        NistField.modInvertModNPublic(s, modN, n: 4, &wRaw)
        NistMontMul.montMul(wRaw, nR2, modN, m0Inv: n0Inv, n: 4, &wM)
        // montMul(z, wM) = z * (w * R) * R^(-1) = z * w mod n directly (saves 4 montMuls + full 256-bit exponentiation!)
        NistMontMul.montMul(z, wM, modN, m0Inv: n0Inv, n: 4, &u1)
        NistMontMul.montMul(r, wM, modN, m0Inv: n0Inv, n: 4, &u2)

        var gOddAff = Span<u64>(stack: 128)
        NistECTable.loadP256OddG(&gOddAff)
        var sum = Span<u64>(stack: 12)
        NistJac.doubleScalarMultJacobianWNAF(u1, gOddAff, u2, qPt, modP, p0Inv: 1, pR, pR2, n: 4, &sum)
        if NistField.isZero(sum[8..12], n: 4) { return false }

        // ZERO-INVERSION JACOBIAN VERIFY CHECK! `x = X / Z^2 == r (mod n)` <-> `X == r * Z^2 (mod p)` OR `X == (r + n) * Z^2 (mod p)`!
        var z2 = Span<u64>(stack: 4)
        NistMontMul.montMul(sum[8..12], sum[8..12], modP, m0Inv: 1, n: 4, &z2)
        var rModP = Span<u64>(stack: 4)
        var rZ2 = Span<u64>(stack: 4)
        NistMontMul.montMul(r, pR2, modP, m0Inv: 1, n: 4, &rModP)
        NistMontMul.montMul(rModP, z2, modP, m0Inv: 1, n: 4, &rZ2)
        var diff1: u64 = 0
        for i in 0..4 { diff1 |= sum[i] ^ rZ2[i] }
        if diff1 == 0 { return true }
        var pMinusN = Span<u64>(stack: 4)
        NistField.modSub(modP, modN, modP, n: 4, &pMinusN)
        if !NistField.lessThan(r, pMinusN, n: 4) { return false }
        var rPlusN = Span<u64>(stack: 4)
        NistField.modAdd(r, modN, modP, n: 4, &rPlusN)
        NistMontMul.montMul(rPlusN, pR2, modP, m0Inv: 1, n: 4, &rModP)
        NistMontMul.montMul(rModP, z2, modP, m0Inv: 1, n: 4, &rZ2)
        var diff2: u64 = 0
        for i in 0..4 { diff2 |= sum[i] ^ rZ2[i] }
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
