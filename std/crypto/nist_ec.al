// style:disable:file lint function_body_length,cyclomatic_complexity -- Renes-Costello-Batina complete projective ECC & 2-stride 4-comb scalar mult
/// Complete projective (`a = -3`) curve arithmetic & constant-time fixed-base comb scalar multiplication for NIST P-256 / P-384 (zero heap).
proven mod al.std.crypto.nist_ec

use al.std.crypto.constant_time
use al.std.crypto.nist_ec_field
use al.std.crypto.nist_ec_mont_mul

/// Complete Renes-Costello-Batina projective group operations & on-curve validation (`no_alloc`, `no_recursion`).
pub struct NistEC: Sendable {
    /// Complete homogeneous projective point doubling `out = 2 * P` (RCB 2015 Alg 6, used in constant-time signing).
    pub static fun pointDouble(
        _ p: Span<u64>, _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize, out: inout Span<u64>
    )
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && p.count >= 3 * n && out.count >= 3 * n && bM.count >= n && modP.count >= n } {
        let px = p[0..n]
        let py = p[n..(2 * n)]
        let pz = p[(2 * n)..(3 * n)]
        var t0 = Span<u64>(stack: 6)
        var t1 = Span<u64>(stack: 6)
        var t2 = Span<u64>(stack: 6)
        var t3 = Span<u64>(stack: 6)
        var x3 = Span<u64>(stack: 6)
        var y3 = Span<u64>(stack: 6)
        var z3 = Span<u64>(stack: 6)
        NistMontMul.montMul(px, px, modP, m0Inv: p0Inv, n: n, &t0)
        NistMontMul.montMul(py, py, modP, m0Inv: p0Inv, n: n, &t1)
        NistMontMul.montMul(pz, pz, modP, m0Inv: p0Inv, n: n, &t2)
        NistMontMul.montMul(px, py, modP, m0Inv: p0Inv, n: n, &t3)
        NistField.modAdd(t3, t3, modP, n: n, &t3)
        NistMontMul.montMul(px, pz, modP, m0Inv: p0Inv, n: n, &z3)
        NistField.modAdd(z3, z3, modP, n: n, &z3)
        NistMontMul.montMul(bM, t2, modP, m0Inv: p0Inv, n: n, &y3)
        NistField.modSub(y3, z3, modP, n: n, &y3)
        NistField.modAdd(y3, y3, modP, n: n, &x3)
        NistField.modAdd(x3, y3, modP, n: n, &y3)
        NistField.modSub(t1, y3, modP, n: n, &x3)
        NistField.modAdd(t1, y3, modP, n: n, &y3)
        NistMontMul.montMul(x3, y3, modP, m0Inv: p0Inv, n: n, &y3)
        NistMontMul.montMul(x3, t3, modP, m0Inv: p0Inv, n: n, &x3)
        NistField.modAdd(t2, t2, modP, n: n, &t3)
        NistField.modAdd(t2, t3, modP, n: n, &t2)
        NistMontMul.montMul(bM, z3, modP, m0Inv: p0Inv, n: n, &z3)
        NistField.modSub(z3, t2, modP, n: n, &z3)
        NistField.modSub(z3, t0, modP, n: n, &z3)
        NistField.modAdd(z3, z3, modP, n: n, &t3)
        NistField.modAdd(z3, t3, modP, n: n, &z3)
        NistField.modAdd(t0, t0, modP, n: n, &t3)
        NistField.modAdd(t0, t3, modP, n: n, &t0)
        NistField.modSub(t0, t2, modP, n: n, &t0)
        NistMontMul.montMul(t0, z3, modP, m0Inv: p0Inv, n: n, &t0)
        NistField.modAdd(y3, t0, modP, n: n, &y3)
        NistMontMul.montMul(py, pz, modP, m0Inv: p0Inv, n: n, &t0)
        NistField.modAdd(t0, t0, modP, n: n, &t0)
        NistMontMul.montMul(t0, z3, modP, m0Inv: p0Inv, n: n, &z3)
        NistField.modSub(x3, z3, modP, n: n, &x3)
        NistMontMul.montMul(t0, t1, modP, m0Inv: p0Inv, n: n, &z3)
        NistField.modAdd(z3, z3, modP, n: n, &z3)
        NistField.modAdd(z3, z3, modP, n: n, &z3)
        for i in 0..n {
            out[i] = x3[i]
            out[n + i] = y3[i]
            out[2 * n + i] = z3[i]
        }
    }

    /// Complete mixed projective + affine addition `out = P + (qx, qy, 1)` (RCB 2015 Alg 5, used in constant-time signing).
    pub static fun pointAddMixed(
        _ p: Span<u64>, _ qAffine: Span<u64>, _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize, out: inout Span<u64>
    )
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && p.count >= 3 * n && qAffine.count >= 2 * n && out.count >= 3 * n && bM.count >= n && modP.count >= n } {
        let px = p[0..n]
        let py = p[n..(2 * n)]
        let pz = p[(2 * n)..(3 * n)]
        let qx = qAffine[0..n]
        let qy = qAffine[n..(2 * n)]
        var t0 = Span<u64>(stack: 6)
        var t1 = Span<u64>(stack: 6)
        var t2 = Span<u64>(stack: 6)
        var t3 = Span<u64>(stack: 6)
        var t4 = Span<u64>(stack: 6)
        var x3 = Span<u64>(stack: 6)
        var y3 = Span<u64>(stack: 6)
        var z3 = Span<u64>(stack: 6)
        NistMontMul.montMul(px, qx, modP, m0Inv: p0Inv, n: n, &t0)
        NistMontMul.montMul(py, qy, modP, m0Inv: p0Inv, n: n, &t1)
        NistField.modAdd(qx, qy, modP, n: n, &t3)
        NistField.modAdd(px, py, modP, n: n, &t4)
        NistMontMul.montMul(t3, t4, modP, m0Inv: p0Inv, n: n, &t3)
        NistField.modAdd(t0, t1, modP, n: n, &t4)
        NistField.modSub(t3, t4, modP, n: n, &t3)
        NistMontMul.montMul(qy, pz, modP, m0Inv: p0Inv, n: n, &t4)
        NistField.modAdd(t4, py, modP, n: n, &t4)
        NistMontMul.montMul(qx, pz, modP, m0Inv: p0Inv, n: n, &y3)
        NistField.modAdd(y3, px, modP, n: n, &y3)
        NistMontMul.montMul(bM, pz, modP, m0Inv: p0Inv, n: n, &z3)
        NistField.modSub(y3, z3, modP, n: n, &x3)
        NistField.modAdd(x3, x3, modP, n: n, &z3)
        NistField.modAdd(x3, z3, modP, n: n, &x3)
        NistField.modSub(t1, x3, modP, n: n, &z3)
        NistField.modAdd(t1, x3, modP, n: n, &x3)
        NistMontMul.montMul(bM, y3, modP, m0Inv: p0Inv, n: n, &y3)
        NistField.modAdd(pz, pz, modP, n: n, &t2)
        NistField.modAdd(t2, pz, modP, n: n, &t2)
        NistField.modSub(y3, t2, modP, n: n, &y3)
        NistField.modSub(y3, t0, modP, n: n, &y3)
        NistField.modAdd(y3, y3, modP, n: n, &t1)
        NistField.modAdd(y3, t1, modP, n: n, &y3)
        NistField.modAdd(t0, t0, modP, n: n, &t1)
        NistField.modAdd(t0, t1, modP, n: n, &t0)
        NistField.modSub(t0, t2, modP, n: n, &t0)
        NistMontMul.montMul(t4, y3, modP, m0Inv: p0Inv, n: n, &t1)
        NistMontMul.montMul(t0, y3, modP, m0Inv: p0Inv, n: n, &t2)
        NistMontMul.montMul(x3, z3, modP, m0Inv: p0Inv, n: n, &y3)
        NistField.modAdd(y3, t2, modP, n: n, &y3)
        NistMontMul.montMul(t3, x3, modP, m0Inv: p0Inv, n: n, &x3)
        NistField.modSub(x3, t1, modP, n: n, &x3)
        NistMontMul.montMul(t4, z3, modP, m0Inv: p0Inv, n: n, &z3)
        NistMontMul.montMul(t3, t0, modP, m0Inv: p0Inv, n: n, &t1)
        NistField.modAdd(z3, t1, modP, n: n, &z3)
        for i in 0..n {
            out[i] = x3[i]
            out[n + i] = y3[i]
            out[2 * n + i] = z3[i]
        }
    }

    /// Constant-time 2-stride 4-comb basepoint multiplication `[k]G` (`31` doubles for P-256, `47` for P-384).
    /// Called strictly inside `ECDSAP256`/`ECDSAP384` outer `effects constant_time` DIT scope (zero nested DIT!).
    pub static fun scalarMultBaseComb(
        _ k: Span<u64>, _ loTbl: Span<u64>, _ hiTbl: Span<u64>,
        _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, _ oneM: Span<u64>, n: usize, out: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires (n == 4 || n == 6) && k.count >= n && loTbl.count >= 16 * 2 * n && hiTbl.count >= 16 * 2 * n
        requires bM.count >= n && modP.count >= n && oneM.count >= n && out.count >= 3 * n
    } {
        let affStride: usize = 2 * n
        let projStride: usize = 3 * n
        let halfBits: usize = n == 4 ? 32 : 48
        let chunkBits: usize = n == 4 ? 64 : 96
        var acc = Span<u64>(stack: 18)
        var tmp = Span<u64>(stack: 18)
        var sel = Span<u64>(stack: 12)
        for i in 0..projStride { acc[i] = 0 }
        for i in 0..n { acc[n + i] = oneM[i] }
        for step in 0..halfBits {
            let bit: usize = halfBits - 1 - step
            if step > 0 {
                NistEC.pointDouble(acc, bM, modP, p0Inv: p0Inv, n: n, &tmp)
                for i in 0..projStride { acc[i] = tmp[i] }
            }
            var m0: usize = 0
            var m1: usize = 0
            for c in 0..4 {
                let b0: usize = c * chunkBits + bit
                let b1: usize = b0 + halfBits
                m0 |= (((k[b0 >> 6] >> ((b0 & 63) as u64)) & 1) as usize) << c
                m1 |= (((k[b1 >> 6] >> ((b1 & 63) as u64)) & 1) as usize) << c
            }
            for i in 0..affStride { sel[i] = 0 }
            for w in 1..16 {
                let eq: bool = w == m0
                let off: usize = w * affStride
                for i in 0..affStride { sel[i] = NistField.ctSelectU64(eq, loTbl[off + i], sel[i]) }
            }
            NistEC.pointAddMixed(acc, sel, bM, modP, p0Inv: p0Inv, n: n, &tmp)
            let nz0: bool = m0 != 0
            for i in 0..projStride { acc[i] = NistField.ctSelectU64(nz0, tmp[i], acc[i]) }
            for i in 0..affStride { sel[i] = 0 }
            for w in 1..16 {
                let eq: bool = w == m1
                let off: usize = w * affStride
                for i in 0..affStride { sel[i] = NistField.ctSelectU64(eq, hiTbl[off + i], sel[i]) }
            }
            NistEC.pointAddMixed(acc, sel, bM, modP, p0Inv: p0Inv, n: n, &tmp)
            let nz1: bool = m1 != 0
            for i in 0..projStride { acc[i] = NistField.ctSelectU64(nz1, tmp[i], acc[i]) }
        }
        for i in 0..projStride { out[i] = acc[i] }
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&sel)
    }

    // MARK: - Ultra-Fast Jacobian (a = -3) Public Verification (`3M + 5S` doubling + `wNAF-5` simultaneous Shamir!)

    /// Verifies affine `(xM, yM)` satisfies `y^2 == x^3 - 3x + b (mod p)` in Montgomery domain.
    pub static fun isOnCurve(
        _ xM: Span<u64>, _ yM: Span<u64>, _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize
    ) -> bool
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && xM.count >= n && yM.count >= n && bM.count >= n && modP.count >= n } {
        var lhs = Span<u64>(stack: 6)
        var x2 = Span<u64>(stack: 6)
        var x3 = Span<u64>(stack: 6)
        var x2x = Span<u64>(stack: 6)
        var threeX = Span<u64>(stack: 6)
        var rhs = Span<u64>(stack: 6)
        NistMontMul.montMul(yM, yM, modP, m0Inv: p0Inv, n: n, &lhs)
        NistMontMul.montMul(xM, xM, modP, m0Inv: p0Inv, n: n, &x2)
        NistMontMul.montMul(x2, xM, modP, m0Inv: p0Inv, n: n, &x3)
        NistField.modAdd(xM, xM, modP, n: n, &x2x)
        NistField.modAdd(x2x, xM, modP, n: n, &threeX)
        NistField.modSub(x3, threeX, modP, n: n, &rhs)
        NistField.modAdd(rhs, bM, modP, n: n, &rhs)
        var diff: u64 = 0
        for i in 0..n { diff |= lhs[i] ^ rhs[i] }
        diff == 0
    }
}

suite "al.std.crypto.nist_ec — Complete Projective P-256 Group Laws & On-Curve Check" {
    test "G is on curve, 1-bit mutated G is rejected, and complete pointDouble(G) matches pointAddMixed(G, G)" {
        let modP: Span<u64> = [0xffffffffffffffff, 0xffffffff, 0x0, 0xffffffff00000001]
        let oneM: Span<u64> = [0x1, 0xffffffff00000000, 0xffffffffffffffff, 0xfffffffe]
        let bM: Span<u64> = [0xd89cdf6229c4bddf, 0xacf005cd78843090, 0xe5a220abf7212ed6, 0xdc30061d04874834]
        var gx: Span<u64> = [0x79e730d418a9143c, 0x75ba95fc5fedb601, 0x79fb732b77622510, 0x18905f76a53755c6]
        let gy: Span<u64> = [0xddf25357ce95560a, 0x8b4ab8e4ba19e45c, 0xd2e88688dd21f325, 0x8571ff1825885d85]
        expect(NistEC.isOnCurve(gx, gy, bM, modP, p0Inv: 1, n: 4))
        gx[0] ^= 1
        expect(!NistEC.isOnCurve(gx, gy, bM, modP, p0Inv: 1, n: 4))
        gx[0] ^= 1

        var gProj = Span<u64>(stack: 12)
        var gAff = Span<u64>(stack: 8)
        for i in 0..4 {
            gProj[i] = gx[i]
            gProj[4 +% i] = gy[i]
            gProj[8 +% i] = oneM[i]
            gAff[i] = gx[i]
            gAff[4 +% i] = gy[i]
        }
        var dbl = Span<u64>(stack: 12)
        var addSelf = Span<u64>(stack: 12)
        NistEC.pointDouble(gProj, bM, modP, p0Inv: 1, n: 4, &dbl)
        NistEC.pointAddMixed(gProj, gAff, bM, modP, p0Inv: 1, n: 4, &addSelf)
        // Projective equivalence: X1*Z2 == X2*Z1 and Y1*Z2 == Y2*Z1
        var x1z2 = Span<u64>(stack: 4)
        var x2z1 = Span<u64>(stack: 4)
        var y1z2 = Span<u64>(stack: 4)
        var y2z1 = Span<u64>(stack: 4)
        NistMontMul.montMul(dbl[0..4], addSelf[8..12], modP, m0Inv: 1, n: 4, &x1z2)
        NistMontMul.montMul(addSelf[0..4], dbl[8..12], modP, m0Inv: 1, n: 4, &x2z1)
        NistMontMul.montMul(dbl[4..8], addSelf[8..12], modP, m0Inv: 1, n: 4, &y1z2)
        NistMontMul.montMul(addSelf[4..8], dbl[8..12], modP, m0Inv: 1, n: 4, &y2z1)
        var diff: u64 = 0
        for i in 0..4 { diff |= (x1z2[i] ^ x2z1[i]) | (y1z2[i] ^ y2z1[i]) }
        expect(diff == 0 && !NistField.isZero(dbl[8..12], n: 4))
    }
}
