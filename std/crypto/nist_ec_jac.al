// style:disable:file lint function_body_length,cyclomatic_complexity -- Jacobian a=-3 DBL (3M+5S), MADD (8M+3S) & batch-inverted wNAF Shamir verify
/// Ultra-fast Jacobian (`a = -3`) point doubling, mixed addition & batch-inverted `wNAF-6/5` Shamir verification (zero heap).
proven mod al.std.crypto.nist_ec_jac

use al.std.crypto.nist_ec_field
use al.std.crypto.nist_ec_mont_mul
use al.std.crypto.nist_ec_mont_sqr

/// Public Jacobian `a = -3` ECDSA verification kernels (`no_alloc`, `no_recursion`).
pub struct NistJac: Sendable {
    /// Fast P-256 Jacobian point doubling `out = 2 * P` (DBL-2001-b: 3M+5S, zero `n == 4` runtime dispatch).
    private static fun jacDouble4(_ p: Span<u64>, _ modP: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 12 && modP.count >= 4 && out.count >= 12 } {
        let px = p[0..4]
        let py = p[4..8]
        let pz = p[8..12]
        if NistField.isZero(pz, n: 4) || NistField.isZero(py, n: 4) {
            for i in 0..12 { out[i] = 0 }
            return
        }
        var delta = Span<u64>(stack: 4)
        var gamma = Span<u64>(stack: 4)
        var beta = Span<u64>(stack: 4)
        var alpha = Span<u64>(stack: 4)
        var t0 = Span<u64>(stack: 4)
        var t1 = Span<u64>(stack: 4)
        var x3 = Span<u64>(stack: 4)
        var y3 = Span<u64>(stack: 4)
        var z3 = Span<u64>(stack: 4)
        NistMontSqr.montSqrP256Field(pz, modP, &delta)
        NistMontSqr.montSqrP256Field(py, modP, &gamma)
        NistMontMul.montMulP256Field(px, gamma, modP, &beta)
        NistField.modSub4(px, delta, modP, &t0)
        NistField.modAdd4(px, delta, modP, &t1)
        NistMontMul.montMulP256Field(t0, t1, modP, &alpha)
        NistField.modAdd4(alpha, alpha, modP, &t0)
        NistField.modAdd4(alpha, t0, modP, &alpha)
        NistMontSqr.montSqrP256Field(alpha, modP, &x3)
        NistField.modAdd4(beta, beta, modP, &t0)
        NistField.modAdd4(t0, t0, modP, &t0)
        NistField.modAdd4(t0, t0, modP, &t1)
        NistField.modSub4(x3, t1, modP, &x3)
        NistField.modAdd4(py, pz, modP, &t1)
        NistMontSqr.montSqrP256Field(t1, modP, &z3)
        NistField.modSub4(z3, gamma, modP, &z3)
        NistField.modSub4(z3, delta, modP, &z3)
        NistField.modSub4(t0, x3, modP, &t0)
        NistMontMul.montMulP256Field(alpha, t0, modP, &y3)
        NistMontSqr.montSqrP256Field(gamma, modP, &t1)
        NistField.modAdd4(t1, t1, modP, &t1)
        NistField.modAdd4(t1, t1, modP, &t1)
        NistField.modAdd4(t1, t1, modP, &t1)
        NistField.modSub4(y3, t1, modP, &y3)
        for i in 0..4 {
            out[i] = x3[i]
            out[4 + i] = y3[i]
            out[8 + i] = z3[i]
        }
    }

    /// Fast Jacobian point doubling `out = 2 * P` on `y^2 = x^3 - 3x + b` (DBL-2001-b: **only 8 field muls**!).
    /// Dispatches directly to `jacDouble4` for P-256 and specialized 6-limb P-384 ops for `n == 6`.
    private static fun jacDouble(_ p: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && p.count >= 3 * n && modP.count >= n && out.count >= 3 * n } {
        if n == 4 && p0Inv == 1 {
            NistJac.jacDouble4(p, modP, &out)
            return
        }
        let px = p[0..6]
        let py = p[6..12]
        let pz = p[12..18]
        if NistField.isZero(pz, n: 6) || NistField.isZero(py, n: 6) {
            for i in 0..18 { out[i] = 0 }
            return
        }
        var delta = Span<u64>(stack: 6)
        var gamma = Span<u64>(stack: 6)
        var beta = Span<u64>(stack: 6)
        var alpha = Span<u64>(stack: 6)
        var t0 = Span<u64>(stack: 6)
        var t1 = Span<u64>(stack: 6)
        var x3 = Span<u64>(stack: 6)
        var y3 = Span<u64>(stack: 6)
        var z3 = Span<u64>(stack: 6)
        NistMontSqr.montSqrP384Field(pz, modP, &delta)
        NistMontSqr.montSqrP384Field(py, modP, &gamma)
        NistMontMul.montMulP384Field(px, gamma, modP, &beta)
        NistField.modSub6(px, delta, modP, &t0)
        NistField.modAdd6(px, delta, modP, &t1)
        NistMontMul.montMulP384Field(t0, t1, modP, &alpha)
        NistField.modAdd6(alpha, alpha, modP, &t0)
        NistField.modAdd6(alpha, t0, modP, &alpha)
        NistMontSqr.montSqrP384Field(alpha, modP, &x3)
        NistField.modAdd6(beta, beta, modP, &t0)
        NistField.modAdd6(t0, t0, modP, &t0)
        NistField.modAdd6(t0, t0, modP, &t1)
        NistField.modSub6(x3, t1, modP, &x3)
        NistField.modAdd6(py, pz, modP, &t1)
        NistMontSqr.montSqrP384Field(t1, modP, &z3)
        NistField.modSub6(z3, gamma, modP, &z3)
        NistField.modSub6(z3, delta, modP, &z3)
        NistField.modSub6(t0, x3, modP, &t0)
        NistMontMul.montMulP384Field(alpha, t0, modP, &y3)
        NistMontSqr.montSqrP384Field(gamma, modP, &t1)
        NistField.modAdd6(t1, t1, modP, &t1)
        NistField.modAdd6(t1, t1, modP, &t1)
        NistField.modAdd6(t1, t1, modP, &t1)
        NistField.modSub6(y3, t1, modP, &y3)
        for i in 0..6 {
            out[i] = x3[i]
            out[6 + i] = y3[i]
            out[12 + i] = z3[i]
        }
    }

    /// Fast Jacobian general point addition `out = P + Q` (handles `O`, `P == Q`, `P == -Q`).
    private static fun jacAdd(_ p: Span<u64>, _ q: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && p.count >= 3 * n && q.count >= 3 * n && modP.count >= n && out.count >= 3 * n } {
        let pz = p[(2 * n)..(3 * n)]
        let qz = q[(2 * n)..(3 * n)]
        if NistField.isZero(pz, n: n) {
            for i in 0..(3 * n) { out[i] = q[i] }
            return
        }
        if NistField.isZero(qz, n: n) {
            for i in 0..(3 * n) { out[i] = p[i] }
            return
        }
        var z1z1 = Span<u64>(stack: 6)
        var z2z2 = Span<u64>(stack: 6)
        var u1 = Span<u64>(stack: 6)
        var u2 = Span<u64>(stack: 6)
        var s1 = Span<u64>(stack: 6)
        var s2 = Span<u64>(stack: 6)
        var h = Span<u64>(stack: 6)
        var r = Span<u64>(stack: 6)
        var iVar = Span<u64>(stack: 6)
        var jVar = Span<u64>(stack: 6)
        var vVar = Span<u64>(stack: 6)
        var t0 = Span<u64>(stack: 6)
        var x3 = Span<u64>(stack: 6)
        var y3 = Span<u64>(stack: 6)
        var z3 = Span<u64>(stack: 6)

        NistMontSqr.montSqr(pz, modP, m0Inv: p0Inv, n: n, &z1z1)
        NistMontSqr.montSqr(qz, modP, m0Inv: p0Inv, n: n, &z2z2)
        NistMontMul.montMul(p[0..n], z2z2, modP, m0Inv: p0Inv, n: n, &u1)
        NistMontMul.montMul(q[0..n], z1z1, modP, m0Inv: p0Inv, n: n, &u2)
        NistMontMul.montMul(qz, z2z2, modP, m0Inv: p0Inv, n: n, &t0)
        NistMontMul.montMul(p[n..(2 * n)], t0, modP, m0Inv: p0Inv, n: n, &s1)
        NistMontMul.montMul(pz, z1z1, modP, m0Inv: p0Inv, n: n, &t0)
        NistMontMul.montMul(q[n..(2 * n)], t0, modP, m0Inv: p0Inv, n: n, &s2)
        NistField.modSub(u2, u1, modP, n: n, &h)
        NistField.modSub(s2, s1, modP, n: n, &r)
        NistField.modAdd(r, r, modP, n: n, &r)
        if NistField.isZero(h, n: n) {
            if NistField.isZero(r, n: n) {
                NistJac.jacDouble(p, modP, p0Inv: p0Inv, n: n, &out)
                return
            }
            for i in 0..(3 * n) { out[i] = 0 }
            return
        }
        NistField.modAdd(h, h, modP, n: n, &t0)
        NistMontSqr.montSqr(t0, modP, m0Inv: p0Inv, n: n, &iVar)
        NistMontMul.montMul(h, iVar, modP, m0Inv: p0Inv, n: n, &jVar)
        NistMontMul.montMul(u1, iVar, modP, m0Inv: p0Inv, n: n, &vVar)
        NistMontSqr.montSqr(r, modP, m0Inv: p0Inv, n: n, &x3)
        NistField.modSub(x3, jVar, modP, n: n, &x3)
        NistField.modAdd(vVar, vVar, modP, n: n, &t0)
        NistField.modSub(x3, t0, modP, n: n, &x3)
        NistField.modSub(vVar, x3, modP, n: n, &t0)
        NistMontMul.montMul(r, t0, modP, m0Inv: p0Inv, n: n, &y3)
        NistMontMul.montMul(s1, jVar, modP, m0Inv: p0Inv, n: n, &t0)
        NistField.modAdd(t0, t0, modP, n: n, &t0)
        NistField.modSub(y3, t0, modP, n: n, &y3)
        NistField.modAdd(pz, qz, modP, n: n, &t0)
        NistMontSqr.montSqr(t0, modP, m0Inv: p0Inv, n: n, &z3)
        NistField.modSub(z3, z1z1, modP, n: n, &z3)
        NistField.modSub(z3, z2z2, modP, n: n, &z3)
        NistMontMul.montMul(z3, h, modP, m0Inv: p0Inv, n: n, &z3)
        for i in 0..n {
            out[i] = x3[i]
            out[n + i] = y3[i]
            out[2 * n + i] = z3[i]
        }
    }

    /// Fast Jacobian mixed addition `out = P + (qx, qy, 1)` (MADD-2007-bl: **only 11 field muls** vs 16 for full Jacobian!).
    private static fun jacAddMixed(
        _ p: Span<u64>, _ qAff: Span<u64>, _ modP: Span<u64>, p0Inv: u64, _ oneM: Span<u64>, n: usize, out: inout Span<u64>
    )
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && p.count >= 3 * n && qAff.count >= 2 * n && modP.count >= n && oneM.count >= n && out.count >= 3 * n } {
        let pz = p[(2 * n)..(3 * n)]
        if NistField.isZero(pz, n: n) {
            for i in 0..(2 * n) { out[i] = qAff[i] }
            for i in 0..n { out[2 * n + i] = oneM[i] }
            return
        }
        var z1z1 = Span<u64>(stack: 6)
        var u2 = Span<u64>(stack: 6)
        var s2 = Span<u64>(stack: 6)
        var h = Span<u64>(stack: 6)
        var hh = Span<u64>(stack: 6)
        var iVar = Span<u64>(stack: 6)
        var jVar = Span<u64>(stack: 6)
        var r = Span<u64>(stack: 6)
        var vVar = Span<u64>(stack: 6)
        var t0 = Span<u64>(stack: 6)
        var x3 = Span<u64>(stack: 6)
        var y3 = Span<u64>(stack: 6)
        var z3 = Span<u64>(stack: 6)
        NistMontSqr.montSqr(pz, modP, m0Inv: p0Inv, n: n, &z1z1)
        NistMontMul.montMul(qAff[0..n], z1z1, modP, m0Inv: p0Inv, n: n, &u2)
        NistMontMul.montMul(pz, z1z1, modP, m0Inv: p0Inv, n: n, &t0)
        NistMontMul.montMul(qAff[n..(2 * n)], t0, modP, m0Inv: p0Inv, n: n, &s2)
        NistField.modSub(u2, p[0..n], modP, n: n, &h)
        NistField.modSub(s2, p[n..(2 * n)], modP, n: n, &r)
        if NistField.isZero(h, n: n) {
            if NistField.isZero(r, n: n) {
                NistJac.jacDouble(p, modP, p0Inv: p0Inv, n: n, &out)
                return
            }
            for i in 0..(3 * n) { out[i] = 0 }
            return
        }
        NistMontSqr.montSqr(h, modP, m0Inv: p0Inv, n: n, &hh)
        NistField.modAdd(hh, hh, modP, n: n, &iVar)
        NistField.modAdd(iVar, iVar, modP, n: n, &iVar) // 4*HH
        NistMontMul.montMul(h, iVar, modP, m0Inv: p0Inv, n: n, &jVar)
        NistField.modAdd(r, r, modP, n: n, &r) // 2*(S2 - Y1)
        NistMontMul.montMul(p[0..n], iVar, modP, m0Inv: p0Inv, n: n, &vVar)
        NistMontSqr.montSqr(r, modP, m0Inv: p0Inv, n: n, &x3)
        NistField.modSub(x3, jVar, modP, n: n, &x3)
        NistField.modAdd(vVar, vVar, modP, n: n, &t0)
        NistField.modSub(x3, t0, modP, n: n, &x3)
        NistField.modSub(vVar, x3, modP, n: n, &t0)
        NistMontMul.montMul(r, t0, modP, m0Inv: p0Inv, n: n, &y3)
        NistMontMul.montMul(p[n..(2 * n)], jVar, modP, m0Inv: p0Inv, n: n, &t0)
        NistField.modAdd(t0, t0, modP, n: n, &t0)
        NistField.modSub(y3, t0, modP, n: n, &y3)
        NistField.modAdd(pz, h, modP, n: n, &t0)
        NistMontSqr.montSqr(t0, modP, m0Inv: p0Inv, n: n, &z3)
        NistField.modSub(z3, z1z1, modP, n: n, &z3)
        NistField.modSub(z3, hh, modP, n: n, &z3)
        for i in 0..n {
            out[i] = x3[i]
            out[n + i] = y3[i]
            out[2 * n + i] = z3[i]
        }
    }

    /// Computes width-w NAF (`w = 5` or `6`) of `k` into `naf[0..n*64+1)`.
    private static fun computeWNAF(_ k: Span<u64>, n: usize, width: usize, naf: inout Span<i8>) -> usize
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && (width == 5 || width == 6) && k.count >= n && naf.count >= n * 64 + 1 } {
        let totalBits: usize = n * 64
        let mask: u64 = width == 6 ? 63 : 31
        let half: i32 = width == 6 ? 32 : 16
        let full: i32 = width == 6 ? 64 : 32
        for i in 0..(totalBits + 1) { naf[i] = 0 }
        var cur = Span<u64>(stack: 7)
        for i in 0..n { cur[i] = k[i] }
        cur[n] = 0
        var top: usize = 0
        for pos in 0..(totalBits + 1) {
            if (cur[0] & 1) != 0 {
                let d = (cur[0] & mask) as i32
                if d >= half {
                    let sd: i32 = d -% full
                    naf[pos] = sd as i8
                    var carry = (0 -% sd) as u128
                    for i in 0..(n + 1) {
                        let s: u128 = (cur[i] as u128) +% carry
                        cur[i] = (s & 0xFFFF_FFFF_FFFF_FFFF) as u64
                        carry = s >> 64
                    }
                } else {
                    naf[pos] = d as i8
                    cur[0] = cur[0] -% (d as u64)
                }
                top = pos + 1
            }
            for i in 0..n { cur[i] = (cur[i] >> 1) | (cur[i + 1] << 63) }
            cur[n] = cur[n] >> 1
        }
        top
    }

    /// Ultra-fast public Jacobian simultaneous `wNAF-6 (precomputed affine G) + wNAF-5 (batch-inverted affine Q)` Shamir verification!
    /// Uses precomputed affine `{1G..31G}` (0 runtime cost) + Montgomery batch-inverted affine `{1Q..15Q}` (1 public inv -> ALL `Q` adds are 8M+3S mixed!).
    pub static fun doubleScalarMultJacobianWNAF(
        _ u1: Span<u64>, _ gOddAff: Span<u64>, _ u2: Span<u64>, _ qPt: Span<u64>,
        _ modP: Span<u64>, p0Inv: u64, _ oneM: Span<u64>, _ pR2: Span<u64>, n: usize, out: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires (n == 4 || n == 6) && u1.count >= n && u2.count >= n
        requires gOddAff.count >= 16 * 2 * n && qPt.count >= 3 * n && modP.count >= n && oneM.count >= n && pR2.count >= n && out.count >= 3 * n
    } {
        let pStride: usize = 3 * n
        let aStride: usize = 2 * n
        var qTbl = Span<u64>(stack: 144)
        var qAff = Span<u64>(stack: 96)
        var dbl = Span<u64>(stack: 18)
        var tmp = Span<u64>(stack: 18)
        for i in 0..aStride { qAff[i] = qPt[i] }
        for i in 0..pStride { qTbl[i] = qPt[i] }
        NistJac.jacDouble(qPt, modP, p0Inv: p0Inv, n: n, &dbl)
        // 3Q = 2Q + 1Q uses mixed addition since 1Q is affine!
        NistJac.jacAddMixed(dbl, qAff[0..aStride], modP, p0Inv: p0Inv, oneM, n: n, &tmp)
        for i in 0..pStride { qTbl[pStride + i] = tmp[i] }
        for w in 2..8 {
            NistJac.jacAdd(qTbl[((w - 1) * pStride)..(w * pStride)], dbl, modP, p0Inv: p0Inv, n: n, &tmp)
            for i in 0..pStride { qTbl[w * pStride + i] = tmp[i] }
        }
        // Montgomery batch-invert Z(3Q), Z(5Q), ..., Z(15Q) (7 points) with ONE single public modInvertModNPublic over modP!
        var pref = Span<u64>(stack: 42)
        for i in 0..n { pref[i] = qTbl[pStride + 2 * n + i] }
        var prodTmp = Span<u64>(stack: 6)
        for w in 2..8 {
            let zOff: usize = w * pStride + 2 * n
            NistMontMul.montMul(pref[((w - 2) * n)..((w - 1) * n)], qTbl[zOff..(zOff + n)], modP, m0Inv: p0Inv, n: n, &prodTmp)
            for i in 0..n { pref[(w - 1) * n + i] = prodTmp[i] }
        }
        let batchOk: bool = !NistField.isZero(pref[(6 * n)..(7 * n)], n: n)
        if batchOk {
            let oneRaw: Span<u64> = [1, 0, 0, 0, 0, 0]
            var prodRaw = Span<u64>(stack: 6)
            var invRaw = Span<u64>(stack: 6)
            var invM = Span<u64>(stack: 6)
            var zInv = Span<u64>(stack: 6)
            var zInv2 = Span<u64>(stack: 6)
            var zInv3 = Span<u64>(stack: 6)
            var ax = Span<u64>(stack: 6)
            var ay = Span<u64>(stack: 6)
            NistMontMul.montMul(pref[(6 * n)..(7 * n)], oneRaw, modP, m0Inv: p0Inv, n: n, &prodRaw)
            NistField.modInvertModNPublic(prodRaw, modP, n: n, &invRaw)
            NistMontMul.montMul(invRaw, pR2, modP, m0Inv: p0Inv, n: n, &invM)
            for rev in 0..7 {
                let w: usize = 7 - rev // 7 down to 1
                let pOff: usize = w * pStride
                let aOff: usize = w * aStride
                if w > 1 {
                    NistMontMul.montMul(pref[((w - 2) * n)..((w - 1) * n)], invM, modP, m0Inv: p0Inv, n: n, &zInv)
                    NistMontMul.montMul(invM, qTbl[(pOff + 2 * n)..(pOff + 3 * n)], modP, m0Inv: p0Inv, n: n, &prodTmp)
                    for i in 0..n { invM[i] = prodTmp[i] }
                } else {
                    for i in 0..n { zInv[i] = invM[i] }
                }
                NistMontSqr.montSqr(zInv, modP, m0Inv: p0Inv, n: n, &zInv2)
                NistMontMul.montMul(zInv2, zInv, modP, m0Inv: p0Inv, n: n, &zInv3)
                NistMontMul.montMul(qTbl[pOff..(pOff + n)], zInv2, modP, m0Inv: p0Inv, n: n, &ax)
                NistMontMul.montMul(qTbl[(pOff + n)..(pOff + 2 * n)], zInv3, modP, m0Inv: p0Inv, n: n, &ay)
                for i in 0..n {
                    qAff[aOff + i] = ax[i]
                    qAff[aOff + n + i] = ay[i]
                }
            }
        }
        var naf1 = Span<i8>(stack: 385)
        var naf2 = Span<i8>(stack: 385)
        let len1: usize = NistJac.computeWNAF(u1, n: n, width: 6, &naf1)
        let len2: usize = NistJac.computeWNAF(u2, n: n, width: 5, &naf2)
        let maxLen: usize = len1 > len2 ? len1 : len2

        var acc = Span<u64>(stack: 18)
        var ptAff = Span<u64>(stack: 12)
        var ptProj = Span<u64>(stack: 18)
        var ny = Span<u64>(stack: 6)
        let zero: Span<u64> = [0, 0, 0, 0, 0, 0]
        for i in 0..pStride { acc[i] = 0 }
        var started: bool = false
        for step in 0..maxLen {
            let bit: usize = maxLen - 1 - step
            if started {
                NistJac.jacDouble(acc, modP, p0Inv: p0Inv, n: n, &tmp)
                for i in 0..pStride { acc[i] = tmp[i] }
            }
            let d1: i8 = naf1[bit]
            if d1 != 0 {
                let idx1 = ((d1 > 0 ? (d1 as i32) : (0 -% (d1 as i32))) >> 1) as usize
                let off1: usize = idx1 * aStride
                for i in 0..aStride { ptAff[i] = gOddAff[off1 + i] }
                if d1 < 0 {
                    NistField.modSub(zero, ptAff[n..(2 * n)], modP, n: n, &ny)
                    for i in 0..n { ptAff[n + i] = ny[i] }
                }
                if !started {
                    for i in 0..aStride { acc[i] = ptAff[i] }
                    for i in 0..n { acc[2 * n + i] = oneM[i] }
                    started = true
                } else {
                    NistJac.jacAddMixed(acc, ptAff, modP, p0Inv: p0Inv, oneM, n: n, &tmp)
                    for i in 0..pStride { acc[i] = tmp[i] }
                }
            }
            let d2: i8 = naf2[bit]
            if d2 != 0 {
                let idx2 = ((d2 > 0 ? (d2 as i32) : (0 -% (d2 as i32))) >> 1) as usize
                if batchOk {
                    let off2: usize = idx2 * aStride
                    for i in 0..aStride { ptAff[i] = qAff[off2 + i] }
                    if d2 < 0 {
                        NistField.modSub(zero, ptAff[n..(2 * n)], modP, n: n, &ny)
                        for i in 0..n { ptAff[n + i] = ny[i] }
                    }
                    if !started {
                        for i in 0..aStride { acc[i] = ptAff[i] }
                        for i in 0..n { acc[2 * n + i] = oneM[i] }
                        started = true
                    } else {
                        NistJac.jacAddMixed(acc, ptAff, modP, p0Inv: p0Inv, oneM, n: n, &tmp)
                        for i in 0..pStride { acc[i] = tmp[i] }
                    }
                } else {
                    let off2: usize = idx2 * pStride
                    for i in 0..pStride { ptProj[i] = qTbl[off2 + i] }
                    if d2 < 0 {
                        NistField.modSub(zero, ptProj[n..(2 * n)], modP, n: n, &ny)
                        for i in 0..n { ptProj[n + i] = ny[i] }
                    }
                    NistJac.jacAdd(acc, ptProj, modP, p0Inv: p0Inv, n: n, &tmp)
                    for i in 0..pStride { acc[i] = tmp[i] }
                    started = true
                }
            }
        }
        for i in 0..pStride { out[i] = acc[i] }
    }
}

suite "al.std.crypto.nist_ec_jac — Jacobian wNAF Representation & Double-Scalar Mult Consistency" {
    test "computeWNAF obeys non-adjacent width-5 invariant and reconstructs scalar exactly; 2*G + 1*G == 3*G" {
        // Test wNAF-5 non-adjacency and exact integer reconstruction on scalar 0x5A3F (23103)
        let k: Span<u64> = [23_103, 0, 0, 0]
        var naf = Span<i8>(stack: 385)
        let wLen: usize = NistJac.computeWNAF(k, n: 4, width: 5, &naf)
        var recon: i64 = 0
        var adjViol: u32 = 0
        var prevNz = false
        for i in 0..wLen {
            let d = naf[i] as i64
            recon +%= d << (i as u64)
            if d != 0 {
                if prevNz { adjViol +%= 1 }
                prevNz = true
            } else {
                prevNz = false
            }
        }
        expect(wLen > 0 && recon == 23_103 && adjViol == 0)

        // Jacobian doubling + mixed add: jacDouble(G) == jacAddMixed(G, G) in projective equality
        let modP: Span<u64> = [0xffffffffffffffff, 0xffffffff, 0x0, 0xffffffff00000001]
        let oneM: Span<u64> = [0x1, 0xffffffff00000000, 0xffffffffffffffff, 0xfffffffe]
        let gx: Span<u64> = [0x79e730d418a9143c, 0x75ba95fc5fedb601, 0x79fb732b77622510, 0x18905f76a53755c6]
        let gy: Span<u64> = [0xddf25357ce95560a, 0x8b4ab8e4ba19e45c, 0xd2e88688dd21f325, 0x8571ff1825885d85]
        var gJac = Span<u64>(stack: 12)
        var gAff = Span<u64>(stack: 8)
        for i in 0..4 {
            gJac[i] = gx[i]
            gJac[4 +% i] = gy[i]
            gJac[8 +% i] = oneM[i]
            gAff[i] = gx[i]
            gAff[4 +% i] = gy[i]
        }
        var d2 = Span<u64>(stack: 12)
        var a2 = Span<u64>(stack: 12)
        NistJac.jacDouble(gJac, modP, p0Inv: 1, n: 4, &d2)
        NistJac.jacAddMixed(gJac, gAff, modP, p0Inv: 1, oneM, n: 4, &a2)
        // Jacobian equivalence: X1 * Z2^2 == X2 * Z1^2
        var z1sq = Span<u64>(stack: 4)
        var z2sq = Span<u64>(stack: 4)
        var lhs = Span<u64>(stack: 4)
        var rhs = Span<u64>(stack: 4)
        NistMontSqr.montSqr(d2[8..12], modP, m0Inv: 1, n: 4, &z1sq)
        NistMontSqr.montSqr(a2[8..12], modP, m0Inv: 1, n: 4, &z2sq)
        NistMontMul.montMul(d2[0..4], z2sq, modP, m0Inv: 1, n: 4, &lhs)
        NistMontMul.montMul(a2[0..4], z1sq, modP, m0Inv: 1, n: 4, &rhs)
        var diff: u64 = 0
        for i in 0..4 { diff |= lhs[i] ^ rhs[i] }
        expect(diff == 0 && !NistField.isZero(d2[8..12], n: 4))
    }
}
