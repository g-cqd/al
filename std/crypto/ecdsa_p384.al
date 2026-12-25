// style:disable:file lint function_body_length -- Constant-time ECDSA P-384 sign/verify with complete stack secret zeroization
/// NIST FIPS 186-5 ECDSA over P-384 (secp384r1 / SHA-384, DNSSEC Algorithm 14, `proven`, `constant_time`, zero heap).
///
/// Supports raw `r || s` (96-byte IEEE P1363 / RFC 6605 DNSSEC) signing & verification and
/// 96-byte raw `(x || y)` public keys (matching DNSSEC Algorithm 14 DNSKEY RDATA directly).
proven mod al.std.crypto.ecdsa_p384

use al.std.crypto.constant_time
use al.std.crypto.nist_ec
use al.std.crypto.nist_ec_field
use al.std.crypto.nist_ec_jac
use al.std.crypto.nist_ec_mont_mul
use al.std.crypto.nist_ec_mont_sqr
use al.std.crypto.nist_ec_table
use al.std.crypto.sha512

/// FIPS 186-5 ECDSA P-384 (secp384r1 + SHA-384, DNSSEC Alg 14, `effects no_alloc, no_recursion`).
pub struct ECDSAP384: Sendable {
    pub static fun publicKeyByteCount() -> usize spec { effects no_alloc, no_recursion; ensures result == 96 } { 96 }
    pub static fun signatureByteCount() -> usize spec { effects no_alloc, no_recursion; ensures result == 96 } { 96 }

    private static fun loadCurve(
        modP: inout Span<u64>, pR: inout Span<u64>, pR2: inout Span<u64>,
        modN: inout Span<u64>, nR: inout Span<u64>, nR2: inout Span<u64>,
        bM: inout Span<u64>, gPt: inout Span<u64>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires modP.count >= 6 && pR.count >= 6 && pR2.count >= 6
        requires modN.count >= 6 && nR.count >= 6 && nR2.count >= 6 && bM.count >= 6 && gPt.count >= 18
    } {
        let pv: Span<u64> = [0xffffffff, 0xffffffff00000000, 0xfffffffffffffffe, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff]
        let prv: Span<u64> = [0xffffffff00000001, 0xffffffff, 0x1, 0x0, 0x0, 0x0]
        let pr2v: Span<u64> = [0xfffffffe00000001, 0x200000000, 0xfffffffe00000000, 0x200000000, 0x1, 0x0]
        let nv: Span<u64> = [0xecec196accc52973, 0x581a0db248b0a77a, 0xc7634d81f4372ddf, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff]
        let nrv: Span<u64> = [0x1313e695333ad68d, 0xa7e5f24db74f5885, 0x389cb27e0bc8d220, 0x0, 0x0, 0x0]
        let nr2v: Span<u64> = [0x2d319b2419b409a9, 0xff3d81e5df1aa419, 0xbc3e483afcb82947, 0xd40d49174aab1cc5, 0x3fb05b7a28266895, 0xc84ee012b39bf21]
        let bv: Span<u64> = [0x81188719d412dcc, 0xf729add87a4c32ec, 0x77f2209b1920022e, 0xe3374bee94938ae2, 0xb62b21f41f022094, 0xcd08114b604fbff9]
        let gxv: Span<u64> = [0x3dd0756649c0b528, 0x20e378e2a0d6ce38, 0x879c3afc541b4d6e, 0x6454868459a30eff, 0x812ff723614ede2b, 0x4d3aadc2299e1513]
        let gyv: Span<u64> = [0x23043dad4b03a4fe, 0xa1bfa8bf7bb4a9ac, 0x8bade7562e83b050, 0xc6c3521968f4ffd9, 0xdd8002263969a840, 0x2b78abc25a15c5e9]
        for i in 0..6 {
            modP[i] = pv[i]
            pR[i] = prv[i]
            pR2[i] = pr2v[i]
            modN[i] = nv[i]
            nR[i] = nrv[i]
            nR2[i] = nr2v[i]
            bM[i] = bv[i]
            gPt[i] = gxv[i]
            gPt[6 + i] = gyv[i]
            gPt[12 + i] = prv[i]
        }
    }

    /// Derives the 96-byte raw `(X || Y)` P-384 public key from a 48-byte big-endian private scalar `d`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun publicKey(_ privKey48: Span<u8>, pubKey96: inout Span<u8>) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires privKey48.count >= 48 && pubKey96.count >= 96 } {
        let p0Inv: u64 = 0x100000001
        let one: Span<u64> = [1, 0, 0, 0, 0, 0]
        var modP = Span<u64>(stack: 6)
        var pR = Span<u64>(stack: 6)
        var pR2 = Span<u64>(stack: 6)
        var modN = Span<u64>(stack: 6)
        var nR = Span<u64>(stack: 6)
        var nR2 = Span<u64>(stack: 6)
        var bM = Span<u64>(stack: 6)
        var gPt = Span<u64>(stack: 18)
        ECDSAP384.loadCurve(&modP, &pR, &pR2, &modN, &nR, &nR2, &bM, &gPt)

        var d = Span<u64>(stack: 6)
        NistField.fromBEBytes(privKey48, at: 0, n: 6, &d)
        if NistField.isZero(d, n: 6) || !NistField.lessThan(d, modN, n: 6) { return false }

        var loTbl = Span<u64>(stack: 192)
        var hiTbl = Span<u64>(stack: 192)
        NistECTable.loadP384Lo(&loTbl)
        NistECTable.loadP384Hi(&hiTbl)
        var qPt = Span<u64>(stack: 18)
        NistEC.scalarMultBaseComb(d, loTbl, hiTbl, bM, modP, p0Inv: p0Inv, pR, n: 6, &qPt)
        var zInvM = Span<u64>(stack: 6)
        var xM = Span<u64>(stack: 6)
        var yM = Span<u64>(stack: 6)
        var x = Span<u64>(stack: 6)
        var y = Span<u64>(stack: 6)
        NistMontSqr.montInvert(qPt[12..18], modP, m0Inv: p0Inv, pR, n: 6, &zInvM)
        NistMontMul.montMul(qPt[0..6], zInvM, modP, m0Inv: p0Inv, n: 6, &xM)
        NistMontMul.montMul(qPt[6..12], zInvM, modP, m0Inv: p0Inv, n: 6, &yM)
        NistMontMul.montMul(xM, one, modP, m0Inv: p0Inv, n: 6, &x)
        NistMontMul.montMul(yM, one, modP, m0Inv: p0Inv, n: 6, &y)
        NistField.toBEBytes(x, n: 6, &pubKey96, at: 0)
        NistField.toBEBytes(y, n: 6, &pubKey96, at: 48)
        ConstantTime.wipe(&d)
        true
    }

    /// Signs a 48-byte SHA-384 digest with private key `privKey48` and nonce `k48` into 96-byte raw `(r || s)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun signDigest(_ privKey48: Span<u8>, _ digest48: Span<u8>, _ k48: Span<u8>, sig96: inout Span<u8>) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires privKey48.count >= 48 && digest48.count >= 48 && k48.count >= 48 && sig96.count >= 96 } {
        let p0Inv: u64 = 0x100000001
        let n0Inv: u64 = 0x6ed46089e88fdc45
        let one: Span<u64> = [1, 0, 0, 0, 0, 0]
        var modP = Span<u64>(stack: 6)
        var pR = Span<u64>(stack: 6)
        var pR2 = Span<u64>(stack: 6)
        var modN = Span<u64>(stack: 6)
        var nR = Span<u64>(stack: 6)
        var nR2 = Span<u64>(stack: 6)
        var bM = Span<u64>(stack: 6)
        var gPt = Span<u64>(stack: 18)
        ECDSAP384.loadCurve(&modP, &pR, &pR2, &modN, &nR, &nR2, &bM, &gPt)

        var d = Span<u64>(stack: 6)
        var k = Span<u64>(stack: 6)
        var z = Span<u64>(stack: 6)
        NistField.fromBEBytes(privKey48, at: 0, n: 6, &d)
        NistField.fromBEBytes(k48, at: 0, n: 6, &k)
        NistField.fromBEBytes(digest48, at: 0, n: 6, &z)
        if NistField.isZero(d, n: 6) || !NistField.lessThan(d, modN, n: 6) {
            ConstantTime.wipe(&d)
            ConstantTime.wipe(&k)
            return false
        }
        if NistField.isZero(k, n: 6) || !NistField.lessThan(k, modN, n: 6) {
            ConstantTime.wipe(&d)
            ConstantTime.wipe(&k)
            return false
        }
        if !NistField.lessThan(z, modN, n: 6) { NistField.modSub(z, modN, modN, n: 6, &z) }

        var loTbl = Span<u64>(stack: 192)
        var hiTbl = Span<u64>(stack: 192)
        NistECTable.loadP384Lo(&loTbl)
        NistECTable.loadP384Hi(&hiTbl)
        var rPt = Span<u64>(stack: 18)
        NistEC.scalarMultBaseComb(k, loTbl, hiTbl, bM, modP, p0Inv: p0Inv, pR, n: 6, &rPt)
        var zInvM = Span<u64>(stack: 6)
        var rxM = Span<u64>(stack: 6)
        var r = Span<u64>(stack: 6)
        NistMontSqr.montInvert(rPt[12..18], modP, m0Inv: p0Inv, pR, n: 6, &zInvM)
        NistMontMul.montMul(rPt[0..6], zInvM, modP, m0Inv: p0Inv, n: 6, &rxM)
        NistMontMul.montMul(rxM, one, modP, m0Inv: p0Inv, n: 6, &r)
        if !NistField.lessThan(r, modN, n: 6) { NistField.modSub(r, modN, modN, n: 6, &r) }
        if NistField.isZero(r, n: 6) {
            ConstantTime.wipe(&d)
            ConstantTime.wipe(&k)
            ConstantTime.wipe(&rPt)
            ConstantTime.wipe(&zInvM)
            ConstantTime.wipe(&rxM)
            return false
        }

        var kM = Span<u64>(stack: 6)
        var kInvM = Span<u64>(stack: 6)
        var rM = Span<u64>(stack: 6)
        var dM = Span<u64>(stack: 6)
        var zM = Span<u64>(stack: 6)
        var rdM = Span<u64>(stack: 6)
        var sumM = Span<u64>(stack: 6)
        var sM = Span<u64>(stack: 6)
        var s = Span<u64>(stack: 6)
        NistMontMul.montMul(k, nR2, modN, m0Inv: n0Inv, n: 6, &kM)
        NistMontSqr.montInvert(kM, modN, m0Inv: n0Inv, nR, n: 6, &kInvM)
        NistMontMul.montMul(r, nR2, modN, m0Inv: n0Inv, n: 6, &rM)
        NistMontMul.montMul(d, nR2, modN, m0Inv: n0Inv, n: 6, &dM)
        NistMontMul.montMul(z, nR2, modN, m0Inv: n0Inv, n: 6, &zM)
        NistMontMul.montMul(rM, dM, modN, m0Inv: n0Inv, n: 6, &rdM)
        NistField.modAdd(zM, rdM, modN, n: 6, &sumM)
        NistMontMul.montMul(kInvM, sumM, modN, m0Inv: n0Inv, n: 6, &sM)
        NistMontMul.montMul(sM, one, modN, m0Inv: n0Inv, n: 6, &s)
        let ok: bool = !NistField.isZero(s, n: 6)
        if ok {
            NistField.toBEBytes(r, n: 6, &sig96, at: 0)
            NistField.toBEBytes(s, n: 6, &sig96, at: 48)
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
        _ pubKey96: Span<u8>, _ bM: Span<u64>, _ modP: Span<u64>, _ pR: Span<u64>, _ pR2: Span<u64>, qPt: inout Span<u64>
    ) -> bool
    spec { effects no_alloc, no_recursion; requires pubKey96.count >= 96 && bM.count >= 6 && modP.count >= 6 && pR.count >= 6 && pR2.count >= 6 && qPt.count >= 18 } {
        let p0Inv: u64 = 0x100000001
        var qx = Span<u64>(stack: 6)
        var qy = Span<u64>(stack: 6)
        NistField.fromBEBytes(pubKey96, at: 0, n: 6, &qx)
        NistField.fromBEBytes(pubKey96, at: 48, n: 6, &qy)
        if !NistField.lessThan(qx, modP, n: 6) || !NistField.lessThan(qy, modP, n: 6) { return false }
        var qxM = Span<u64>(stack: 6)
        var qyM = Span<u64>(stack: 6)
        NistMontMul.montMul(qx, pR2, modP, m0Inv: p0Inv, n: 6, &qxM)
        NistMontMul.montMul(qy, pR2, modP, m0Inv: p0Inv, n: 6, &qyM)
        if !NistEC.isOnCurve(qxM, qyM, bM, modP, p0Inv: p0Inv, n: 6) { return false }
        for i in 0..6 {
            qPt[i] = qxM[i]
            qPt[6 + i] = qyM[i]
            qPt[12 + i] = pR[i]
        }
        true
    }

    /// Verifies a 96-byte raw `(r || s)` ECDSA P-384 signature over 48-byte digest `digest48` with 96-byte raw `(X || Y)` public key.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verifyDigest(_ pubKey96: Span<u8>, _ digest48: Span<u8>, _ sig96: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires pubKey96.count >= 96 && digest48.count >= 48 && sig96.count >= 96 } {
        let p0Inv: u64 = 0x100000001
        let n0Inv: u64 = 0x6ed46089e88fdc45
        let one: Span<u64> = [1, 0, 0, 0, 0, 0]
        var modP = Span<u64>(stack: 6)
        var pR = Span<u64>(stack: 6)
        var pR2 = Span<u64>(stack: 6)
        var modN = Span<u64>(stack: 6)
        var nR = Span<u64>(stack: 6)
        var nR2 = Span<u64>(stack: 6)
        var bM = Span<u64>(stack: 6)
        var gPt = Span<u64>(stack: 18)
        ECDSAP384.loadCurve(&modP, &pR, &pR2, &modN, &nR, &nR2, &bM, &gPt)

        var r = Span<u64>(stack: 6)
        var s = Span<u64>(stack: 6)
        NistField.fromBEBytes(sig96, at: 0, n: 6, &r)
        NistField.fromBEBytes(sig96, at: 48, n: 6, &s)
        if NistField.isZero(r, n: 6) || !NistField.lessThan(r, modN, n: 6) { return false }
        if NistField.isZero(s, n: 6) || !NistField.lessThan(s, modN, n: 6) { return false }

        var qPt = Span<u64>(stack: 18)
        if !ECDSAP384.decodePublicKey(pubKey96, bM, modP, pR, pR2, &qPt) { return false }

        var z = Span<u64>(stack: 6)
        NistField.fromBEBytes(digest48, at: 0, n: 6, &z)
        if !NistField.lessThan(z, modN, n: 6) { NistField.modSub(z, modN, modN, n: 6, &z) }

        var wRaw = Span<u64>(stack: 6)
        var wM = Span<u64>(stack: 6)
        var u1 = Span<u64>(stack: 6)
        var u2 = Span<u64>(stack: 6)
        NistField.modInvertModNPublic(s, modN, n: 6, &wRaw)
        NistMontMul.montMul(wRaw, nR2, modN, m0Inv: n0Inv, n: 6, &wM)
        NistMontMul.montMul(z, wM, modN, m0Inv: n0Inv, n: 6, &u1)
        NistMontMul.montMul(r, wM, modN, m0Inv: n0Inv, n: 6, &u2)

        var gOddAff = Span<u64>(stack: 192)
        NistECTable.loadP384OddG(&gOddAff)
        var sum = Span<u64>(stack: 18)
        NistJac.doubleScalarMultJacobianWNAF(u1, gOddAff, u2, qPt, modP, p0Inv: p0Inv, pR, pR2, n: 6, &sum)
        if NistField.isZero(sum[12..18], n: 6) { return false }

        // ZERO-INVERSION JACOBIAN VERIFY CHECK! `X == r * Z^2 (mod p)` or `X == (r + n) * Z^2 (mod p)`
        var z2 = Span<u64>(stack: 6)
        NistMontMul.montMul(sum[12..18], sum[12..18], modP, m0Inv: p0Inv, n: 6, &z2)
        var rModP = Span<u64>(stack: 6)
        var rZ2 = Span<u64>(stack: 6)
        NistMontMul.montMul(r, pR2, modP, m0Inv: p0Inv, n: 6, &rModP)
        NistMontMul.montMul(rModP, z2, modP, m0Inv: p0Inv, n: 6, &rZ2)
        var diff1: u64 = 0
        for i in 0..6 { diff1 |= sum[i] ^ rZ2[i] }
        if diff1 == 0 { return true }
        var pMinusN = Span<u64>(stack: 6)
        NistField.modSub(modP, modN, modP, n: 6, &pMinusN)
        if !NistField.lessThan(r, pMinusN, n: 6) { return false }
        var rPlusN = Span<u64>(stack: 6)
        NistField.modAdd(r, modN, modP, n: 6, &rPlusN)
        NistMontMul.montMul(rPlusN, pR2, modP, m0Inv: p0Inv, n: 6, &rModP)
        NistMontMul.montMul(rModP, z2, modP, m0Inv: p0Inv, n: 6, &rZ2)
        var diff2: u64 = 0
        for i in 0..6 { diff2 |= sum[i] ^ rZ2[i] }
        diff2 == 0
    }

    /// Verifies an ECDSA P-384 + SHA-384 signature over raw message `msg[0..msgLen)` (DNSSEC Algorithm 14).
    ///
    /// @req(FIPS-186-5)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun verify(_ pubKey96: Span<u8>, _ msg: Span<u8>, len msgLen: usize, _ sig96: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires pubKey96.count >= 96 && msgLen <= msg.count && msgLen <= 1_000_000_000 && sig96.count >= 96 } {
        var digest = Span<u8>(stack: 48)
        SHA512.hash384(msg, len: msgLen, &digest)
        ECDSAP384.verifyDigest(pubKey96, digest, sig96)
    }
}

suite "FIPS 186-5 ECDSA P-384 (DNSSEC Alg 14) KeyGen, Sign, Verify & On-Curve Validation" {
    test "P-384 keygen, sign, verify, 1-bit tamper & off-curve key rejection" {
        var priv = Span<u8>(stack: 48)
        var k = Span<u8>(stack: 48)
        for i in 0..48 {
            priv[i] = ((i * 7 + 3) & 0xFF) as u8
            k[i] = ((i * 19 + 5) & 0xFF) as u8
        }
        priv[0] = 0x13
        k[0] = 0x29
        var pk = Span<u8>(stack: 96)
        var sig = Span<u8>(stack: 96)
        var digest = Span<u8>(stack: 48)
        let msg: Span<u8> = "DNSSEC-Alg14-ECDSAP384SHA384"
        SHA512.hash384(msg, len: 28, &digest)
        expect(ECDSAP384.publicKey(priv, &pk))
        expect(ECDSAP384.signDigest(priv, digest, k, &sig))
        expect(ECDSAP384.verify(pk, msg, len: 28, sig))
        sig[95] = sig[95] ^ 0x01
        expect(!ECDSAP384.verify(pk, msg, len: 28, sig))
        sig[95] = sig[95] ^ 0x01
        pk[0] = pk[0] ^ 0x01
        expect(!ECDSAP384.verify(pk, msg, len: 28, sig))
    }
}
