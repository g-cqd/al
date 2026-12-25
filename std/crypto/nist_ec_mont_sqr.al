// style:disable:file lint function_body_length,cyclomatic_complexity -- Register-resident P-256/P-384 Montgomery squaring & Fermat inversion
/// Register-resident mul-free Montgomery squaring & constant-time Fermat inversion for NIST P-256 / P-384 (zero heap).
proven mod al.std.crypto.nist_ec_mont_sqr

use al.std.crypto.constant_time
use al.std.crypto.nist_ec_field
use al.std.crypto.nist_ec_mont_mul

/// Specialized Montgomery squaring & modular inversion kernels (`no_alloc`, `no_recursion`).
pub struct NistMontSqr: Sendable {
    /// Specialized squaring `out = a^2 * R^(-1) mod p` for P-256 base field (10 muls vs 16 + mul-free reduction!).
    @inline(always)
    private static fun montSqrP256Field(_ a: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 4 && m.count >= 4 && out.count >= 4 } {
        let a0 = a[0] as u128
        let a1 = a[1] as u128
        let a2 = a[2] as u128
        let a3 = a[3] as u128
        // Accumulate 6 off-diagonal products FIRST, then shift left by 1 (zero u128 overflow!).
        let p01: u128 = a0 *% a1
        let r1a = (p01 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let c2a: u128 = (p01 >> 64) +% (a0 *% a2)
        let r2a = (c2a & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let p03: u128 = a0 *% a3
        let p12: u128 = a1 *% a2
        let c3a: u128 = (c2a >> 64) +% (p03 & 0xFFFF_FFFF_FFFF_FFFF) +% (p12 & 0xFFFF_FFFF_FFFF_FFFF)
        let r3a = (c3a & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let p13: u128 = a1 *% a3
        let c4a: u128 = (c3a >> 64) +% (p03 >> 64) +% (p12 >> 64) +% (p13 & 0xFFFF_FFFF_FFFF_FFFF)
        let r4a = (c4a & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let p23: u128 = a2 *% a3
        let c5a: u128 = (c4a >> 64) +% (p13 >> 64) +% (p23 & 0xFFFF_FFFF_FFFF_FFFF)
        let r5a = (c5a & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let c6a: u128 = (c5a >> 64) +% (p23 >> 64)
        let r6a = (c6a & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let r7a = (c6a >> 64) as u64

        // Double off-diagonal sum + add diagonal squares a[i]^2
        let sq0: u128 = a0 *% a0
        let r0 = (sq0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e1: u128 = (sq0 >> 64) +% ((r1a as u128) << 1)
        let r1 = (e1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let sq1: u128 = a1 *% a1
        let e2: u128 = (e1 >> 64) +% ((r2a as u128) << 1) +% (sq1 & 0xFFFF_FFFF_FFFF_FFFF)
        let r2 = (e2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e3: u128 = (e2 >> 64) +% ((r3a as u128) << 1) +% (sq1 >> 64)
        let r3 = (e3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let sq2: u128 = a2 *% a2
        let e4: u128 = (e3 >> 64) +% ((r4a as u128) << 1) +% (sq2 & 0xFFFF_FFFF_FFFF_FFFF)
        let r4 = (e4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e5: u128 = (e4 >> 64) +% ((r5a as u128) << 1) +% (sq2 >> 64)
        let r5 = (e5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let sq3: u128 = a3 *% a3
        let e6: u128 = (e5 >> 64) +% ((r6a as u128) << 1) +% (sq3 & 0xFFFF_FFFF_FFFF_FFFF)
        let r6 = (e6 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e7: u128 = (e6 >> 64) +% ((r7a as u128) << 1) +% (sq3 >> 64)
        let r7 = (e7 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        var top = (e7 >> 64) as u64

        // 4 mul-free P-256 Montgomery reduction steps on (r0..r7, top)
        var t0: u64 = r0
        var t1: u64 = r1
        var t2: u64 = r2
        var t3: u64 = r3
        var t4: u64 = r4
        var t5: u64 = r5
        var t6: u64 = r6
        var t7: u64 = r7
        for _ in 0..4 {
            let u = t0 as u128
            let s1: u128 = (t1 as u128) +% ((u << 32) -% u) +% u
            t0 = (s1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let s2: u128 = (t2 as u128) +% (s1 >> 64)
            t1 = (s2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let s3: u128 = (t3 as u128) +% ((u << 64) -% (u << 32) +% u) +% (s2 >> 64)
            t2 = (s3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let s4: u128 = (t4 as u128) +% (s3 >> 64)
            t3 = (s4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let s5: u128 = (t5 as u128) +% (s4 >> 64)
            t4 = (s5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let s6: u128 = (t6 as u128) +% (s5 >> 64)
            t5 = (s6 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let s7: u128 = (t7 as u128) +% (s6 >> 64)
            t6 = (s7 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let s8: u128 = (top as u128) +% (s7 >> 64)
            t7 = (s8 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            top = (s8 >> 64) as u64
        }
        let d0s: u64 = t0 -% m[0]
        let b0: u64 = NistField.ctSelectU64(t0 < m[0], 1, 0)
        let d1a: u64 = t1 -% m[1]
        let d1: u64 = d1a -% b0
        let b1: u64 = NistField.ctSelectU64(t1 < m[1], 1, 0) +% NistField.ctSelectU64(d1a < b0, 1, 0)
        let d2: u64 = t2 -% b1
        let b2: u64 = NistField.ctSelectU64(t2 < b1, 1, 0)
        let d3a: u64 = t3 -% m[3]
        let d3: u64 = d3a -% b2
        let borrow: u64 = NistField.ctSelectU64(t3 < m[3], 1, 0) +% NistField.ctSelectU64(d3a < b2, 1, 0)
        let useSub: bool = (t4 != 0) || (borrow == 0)
        out[0] = NistField.ctSelectU64(useSub, d0s, t0)
        out[1] = NistField.ctSelectU64(useSub, d1, t1)
        out[2] = NistField.ctSelectU64(useSub, d2, t2)
        out[3] = NistField.ctSelectU64(useSub, d3, t3)
    }

    /// Fully unrolled register-resident squaring `out = a^2 * R^(-1) mod p` for P-384 base field
    /// (21 muls vs 36, ZERO stack arrays, ZERO nested loops, mul-free reduction!).
    @inline(always)
    private static fun montSqrP384Field(_ a: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 6 && m.count >= 6 && out.count >= 6 } {
        let a0 = a[0] as u128
        let a1 = a[1] as u128
        let a2 = a[2] as u128
        let a3 = a[3] as u128
        let a4 = a[4] as u128
        let a5 = a[5] as u128

        // Row 0: a0 * (a1..a5)
        let q01: u128 = a0 *% a1
        let r1a = (q01 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q02: u128 = (a0 *% a2) +% (q01 >> 64)
        let r2a = (q02 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q03: u128 = (a0 *% a3) +% (q02 >> 64)
        var r3a = (q03 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q04: u128 = (a0 *% a4) +% (q03 >> 64)
        var r4a = (q04 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q05: u128 = (a0 *% a5) +% (q04 >> 64)
        var r5a = (q05 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        var r6a = (q05 >> 64) as u64

        // Row 1: a1 * (a2..a5) added into r3a..r6a -> r7a
        let q12: u128 = (r3a as u128) +% (a1 *% a2)
        r3a = (q12 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q13: u128 = (r4a as u128) +% (a1 *% a3) +% (q12 >> 64)
        r4a = (q13 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q14: u128 = (r5a as u128) +% (a1 *% a4) +% (q13 >> 64)
        r5a = (q14 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q15: u128 = (r6a as u128) +% (a1 *% a5) +% (q14 >> 64)
        r6a = (q15 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        var r7a = (q15 >> 64) as u64

        // Row 2: a2 * (a3..a5) added into r5a..r7a -> r8a
        let q23: u128 = (r5a as u128) +% (a2 *% a3)
        r5a = (q23 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q24: u128 = (r6a as u128) +% (a2 *% a4) +% (q23 >> 64)
        r6a = (q24 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q25: u128 = (r7a as u128) +% (a2 *% a5) +% (q24 >> 64)
        r7a = (q25 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        var r8a = (q25 >> 64) as u64

        // Row 3: a3 * (a4..a5) added into r7a..r8a -> r9a
        let q34: u128 = (r7a as u128) +% (a3 *% a4)
        r7a = (q34 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let q35: u128 = (r8a as u128) +% (a3 *% a5) +% (q34 >> 64)
        r8a = (q35 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        var r9a = (q35 >> 64) as u64

        // Row 4: a4 * a5 added into r9a -> r10a
        let q45: u128 = (r9a as u128) +% (a4 *% a5)
        r9a = (q45 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let r10a = (q45 >> 64) as u64

        // Double off-diagonal sum and add diagonal squares a0^2..a5^2
        let sq0: u128 = a0 *% a0
        var t0 = (sq0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e1: u128 = (sq0 >> 64) +% ((r1a as u128) << 1)
        var t1 = (e1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let sq1: u128 = a1 *% a1
        let e2: u128 = (e1 >> 64) +% ((r2a as u128) << 1) +% (sq1 & 0xFFFF_FFFF_FFFF_FFFF)
        var t2 = (e2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e3: u128 = (e2 >> 64) +% ((r3a as u128) << 1) +% (sq1 >> 64)
        var t3 = (e3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let sq2: u128 = a2 *% a2
        let e4: u128 = (e3 >> 64) +% ((r4a as u128) << 1) +% (sq2 & 0xFFFF_FFFF_FFFF_FFFF)
        var t4 = (e4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e5: u128 = (e4 >> 64) +% ((r5a as u128) << 1) +% (sq2 >> 64)
        var t5 = (e5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let sq3: u128 = a3 *% a3
        let e6: u128 = (e5 >> 64) +% ((r6a as u128) << 1) +% (sq3 & 0xFFFF_FFFF_FFFF_FFFF)
        var t6 = (e6 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e7: u128 = (e6 >> 64) +% ((r7a as u128) << 1) +% (sq3 >> 64)
        var t7 = (e7 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let sq4: u128 = a4 *% a4
        let e8: u128 = (e7 >> 64) +% ((r8a as u128) << 1) +% (sq4 & 0xFFFF_FFFF_FFFF_FFFF)
        var t8 = (e8 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e9: u128 = (e8 >> 64) +% ((r9a as u128) << 1) +% (sq4 >> 64)
        var t9 = (e9 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let sq5: u128 = a5 *% a5
        let e10: u128 = (e9 >> 64) +% ((r10a as u128) << 1) +% (sq5 & 0xFFFF_FFFF_FFFF_FFFF)
        var t10 = (e10 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let e11: u128 = (e10 >> 64) +% (sq5 >> 64)
        var t11 = (e11 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        var top = (e11 >> 64) as u64

        // 6 mul-free P-384 Montgomery reduction steps in pure registers (shifts right 1 limb per round!)
        for _ in 0..6 {
            let u64v: u64 = t0 +% (t0 << 32)
            let u = u64v as u128
            let um: u128 = (u << 64) -% u
            let x0: u128 = (t0 as u128) +% ((u << 32) -% u)
            let x1: u128 = (t1 as u128) +% ((u << 64) -% (u << 32)) +% (x0 >> 64)
            t0 = (x1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x2: u128 = (t2 as u128) +% ((u << 64) -% (u << 1)) +% (x1 >> 64)
            t1 = (x2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x3: u128 = (t3 as u128) +% um +% (x2 >> 64)
            t2 = (x3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x4: u128 = (t4 as u128) +% um +% (x3 >> 64)
            t3 = (x4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x5: u128 = (t5 as u128) +% um +% (x4 >> 64)
            t4 = (x5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x6: u128 = (t6 as u128) +% (x5 >> 64)
            t5 = (x6 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x7: u128 = (t7 as u128) +% (x6 >> 64)
            t6 = (x7 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x8: u128 = (t8 as u128) +% (x7 >> 64)
            t7 = (x8 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x9: u128 = (t9 as u128) +% (x8 >> 64)
            t8 = (x9 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x10: u128 = (t10 as u128) +% (x9 >> 64)
            t9 = (x10 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x11: u128 = (t11 as u128) +% (x10 >> 64)
            t10 = (x11 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let x12: u128 = (top as u128) +% (x11 >> 64)
            t11 = (x12 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            top = (x12 >> 64) as u64
        }
        let d0: u64 = t0 -% m[0]
        let c0: u64 = NistField.ctSelectU64(t0 < m[0], 1, 0)
        let d1a: u64 = t1 -% m[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistField.ctSelectU64(t1 < m[1], 1, 0) +% NistField.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = t2 -% m[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistField.ctSelectU64(t2 < m[2], 1, 0) +% NistField.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = t3 -% m[3]
        let d3: u64 = d3a -% c2
        let c3: u64 = NistField.ctSelectU64(t3 < m[3], 1, 0) +% NistField.ctSelectU64(d3a < c2, 1, 0)
        let d4a: u64 = t4 -% m[4]
        let d4: u64 = d4a -% c3
        let c4: u64 = NistField.ctSelectU64(t4 < m[4], 1, 0) +% NistField.ctSelectU64(d4a < c3, 1, 0)
        let d5a: u64 = t5 -% m[5]
        let d5: u64 = d5a -% c4
        let borrow: u64 = NistField.ctSelectU64(t5 < m[5], 1, 0) +% NistField.ctSelectU64(d5a < c4, 1, 0)
        let useSub: bool = (t6 != 0) || (borrow == 0)
        out[0] = NistField.ctSelectU64(useSub, d0, t0)
        out[1] = NistField.ctSelectU64(useSub, d1, t1)
        out[2] = NistField.ctSelectU64(useSub, d2, t2)
        out[3] = NistField.ctSelectU64(useSub, d3, t3)
        out[4] = NistField.ctSelectU64(useSub, d4, t4)
        out[5] = NistField.ctSelectU64(useSub, d5, t5)
    }

    @inline(always)
    pub static fun montSqr(_ a: Span<u64>, _ m: Span<u64>, m0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && m.count >= n && out.count >= n } {
        if n == 4 && m0Inv == 1 {
            NistMontSqr.montSqrP256Field(a, m, &out)
        } else if n == 6 && m0Inv == 0x100000001 {
            NistMontSqr.montSqrP384Field(a, m, &out)
        } else {
            NistMontMul.montMul(a, a, m, m0Inv: m0Inv, n: n, &out)
        }
    }

    /// Constant-time modular inversion `out = a^(m - 2) mod m` in Montgomery form (`4-bit` fixed-window exponentiation).
    pub static fun montInvert(_ aM: Span<u64>, _ m: Span<u64>, m0Inv: u64, _ oneM: Span<u64>, n: usize, outM: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && aM.count >= n && m.count >= n && oneM.count >= n && outM.count >= n } {
        var exp = Span<u64>(stack: 6)
        var two = Span<u64>(stack: 6)
        for i in 0..6 { two[i] = 0 }
        two[0] = 2
        NistField.modSub(m, two, m, n: n, &exp)
        var tbl = Span<u64>(stack: 96)
        var tmp = Span<u64>(stack: 6)
        var cur = Span<u64>(stack: 6)
        for i in 0..n { tbl[i] = oneM[i] }
        for i in 0..n { tbl[n + i] = aM[i] }
        for w in 2..16 {
            NistMontMul.montMul(tbl[((w - 1) * n)..(w * n)], aM, m, m0Inv: m0Inv, n: n, &tmp)
            for i in 0..n { tbl[w * n + i] = tmp[i] }
        }
        var acc = Span<u64>(stack: 6)
        for i in 0..n { acc[i] = oneM[i] }
        let totalNibbles: usize = n * 16
        for step in 0..totalNibbles {
            let nibIdx: usize = totalNibbles - 1 - step
            let limb: usize = nibIdx >> 4
            let nib = ((exp[limb] >> (((nibIdx & 15) * 4) as u64)) & 0x0F) as usize
            if step > 0 {
                NistMontSqr.montSqr(acc, m, m0Inv: m0Inv, n: n, &tmp)
                NistMontSqr.montSqr(tmp, m, m0Inv: m0Inv, n: n, &acc)
                NistMontSqr.montSqr(acc, m, m0Inv: m0Inv, n: n, &tmp)
                NistMontSqr.montSqr(tmp, m, m0Inv: m0Inv, n: n, &acc)
            }
            for i in 0..n { cur[i] = tbl[i] }
            for w in 1..16 {
                let eq: bool = w == nib
                let off: usize = w * n
                for i in 0..n { cur[i] = NistField.ctSelectU64(eq, tbl[off + i], cur[i]) }
            }
            NistMontMul.montMul(acc, cur, m, m0Inv: m0Inv, n: n, &tmp)
            for i in 0..n { acc[i] = tmp[i] }
        }
        for i in 0..n { outM[i] = acc[i] }
        ConstantTime.wipe(&tbl)
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&cur)
    }
}

suite "al.std.crypto.nist_ec_mont_sqr — Dedicated Squaring Equivalence & Modular Inversion Law" {
    test "montSqr(a) == montMul(a, a) and montInvert(a) * a == oneM for both P-256 and P-384" {
        let p256: Span<u64> = [0xffffffffffffffff, 0xffffffff, 0x0, 0xffffffff00000001]
        let r256: Span<u64> = [0x1, 0xffffffff00000000, 0xffffffffffffffff, 0xfffffffe]
        let a4: Span<u64> = [0x79e730d418a9143c, 0x75ba95fc5fedb601, 0x79fb732b77622510, 0x18905f76a53755c6]
        var sq4 = Span<u64>(stack: 4)
        var mm4 = Span<u64>(stack: 4)
        var inv4 = Span<u64>(stack: 4)
        var chk4 = Span<u64>(stack: 4)
        NistMontSqr.montSqr(a4, p256, m0Inv: 1, n: 4, &sq4)
        NistMontMul.montMul(a4, a4, p256, m0Inv: 1, n: 4, &mm4)
        NistMontSqr.montInvert(a4, p256, m0Inv: 1, r256, n: 4, &inv4)
        NistMontMul.montMul(a4, inv4, p256, m0Inv: 1, n: 4, &chk4)
        var d4: u64 = 0
        for i in 0..4 { d4 |= (sq4[i] ^ mm4[i]) | (chk4[i] ^ r256[i]) }
        expect(d4 == 0)

        let p384: Span<u64> = [0xffffffff, 0xffffffff00000000, 0xfffffffffffffffe, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff]
        let r384: Span<u64> = [0xffffffff00000001, 0xffffffff, 0x1, 0x0, 0x0, 0x0]
        let a6: Span<u64> = [0x3dd0756649c0b528, 0x20e378e2a0d6ce38, 0x879c3afc541b4d6e, 0x6454868459a30eff, 0x812ff723614ede2b, 0x4d3aadc2299e1513]
        var sq6 = Span<u64>(stack: 6)
        var mm6 = Span<u64>(stack: 6)
        var inv6 = Span<u64>(stack: 6)
        var chk6 = Span<u64>(stack: 6)
        NistMontSqr.montSqr(a6, p384, m0Inv: 0x100000001, n: 6, &sq6)
        NistMontMul.montMul(a6, a6, p384, m0Inv: 0x100000001, n: 6, &mm6)
        NistMontSqr.montInvert(a6, p384, m0Inv: 0x100000001, r384, n: 6, &inv6)
        NistMontMul.montMul(a6, inv6, p384, m0Inv: 0x100000001, n: 6, &chk6)
        var d6: u64 = 0
        for i in 0..6 { d6 |= (sq6[i] ^ mm6[i]) | (chk6[i] ^ r384[i]) }
        expect(d6 == 0)
    }
}
