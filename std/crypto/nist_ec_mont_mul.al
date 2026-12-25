// style:disable:file lint function_body_length,cyclomatic_complexity -- Specialized mul-free CIOS Montgomery multiply for P-256 & P-384
/// Mul-free CIOS Montgomery multiplication for NIST P-256 (`N = 4`) and P-384 (`N = 6`), zero heap.
proven mod al.std.crypto.nist_ec_mont_mul

use al.std.crypto.nist_ec_field

/// Specialized CIOS Montgomery multiplication kernels (`no_alloc`, `no_recursion`).
pub struct NistMontMul: Sendable {
    /// Branchless constant-time Montgomery multiplication `out = a * b * 2^(-64*n) mod m`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun montMul(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, m0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n && m.count >= n && out.count >= n } {
        if n == 4 {
            if m0Inv == 1 {
                NistMontMul.montMulP256Field(a, b, m, &out)
            } else {
                NistMontMul.montMul4Gen(a, b, m, m0Inv: m0Inv, &out)
            }
        } else {
            if m0Inv == 0x100000001 {
                NistMontMul.montMulP384Field(a, b, m, &out)
            } else {
                NistMontMul.montMul6Gen(a, b, m, m0Inv: m0Inv, &out)
            }
        }
    }

    /// Specialized mul-free CIOS Montgomery multiply for P-256 base field (`a * b * R^(-1) mod p`, ZERO 64×64 muls in reduction).
    @inline(always)
    private static fun montMulP256Field(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 4 && b.count >= 4 && m.count >= 4 && out.count >= 4 } {
        let b0 = b[0] as u128
        let b1 = b[1] as u128
        let b2 = b[2] as u128
        let b3 = b[3] as u128
        var t0: u64 = 0
        var t1: u64 = 0
        var t2: u64 = 0
        var t3: u64 = 0
        var t4: u64 = 0
        for i in 0..4 {
            let ai = a[i] as u128
            let p0: u128 = (t0 as u128) +% (ai *% b0)
            t0 = (p0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p1: u128 = (t1 as u128) +% (ai *% b1) +% (p0 >> 64)
            t1 = (p1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p2: u128 = (t2 as u128) +% (ai *% b2) +% (p1 >> 64)
            t2 = (p2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p3: u128 = (t3 as u128) +% (ai *% b3) +% (p2 >> 64)
            t3 = (p3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p4: u128 = (t4 as u128) +% (p3 >> 64)
            t4 = (p4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let t5 = (p4 >> 64) as u64

            // Mul-free reduction: u = t0, (t0 + u*p0)>>64 = u, u*p1 = (u<<32)-u, u*p2 = 0, u*p3 = (u<<64)-(u<<32)+u!
            let u = t0 as u128
            let r1: u128 = (t1 as u128) +% ((u << 32) -% u) +% u
            t0 = (r1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r2: u128 = (t2 as u128) +% (r1 >> 64)
            t1 = (r2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r3: u128 = (t3 as u128) +% ((u << 64) -% (u << 32) +% u) +% (r2 >> 64)
            t2 = (r3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r4: u128 = (t4 as u128) +% (r3 >> 64)
            t3 = (r4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            t4 = t5 +% ((r4 >> 64) as u64)
        }
        let d0: u64 = t0 -% m[0]
        let c0: u64 = NistField.ctSelectU64(t0 < m[0], 1, 0)
        let d1a: u64 = t1 -% m[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistField.ctSelectU64(t1 < m[1], 1, 0) +% NistField.ctSelectU64(d1a < c0, 1, 0)
        let d2: u64 = t2 -% c1
        let c2: u64 = NistField.ctSelectU64(t2 < c1, 1, 0)
        let d3a: u64 = t3 -% m[3]
        let d3: u64 = d3a -% c2
        let borrow: u64 = NistField.ctSelectU64(t3 < m[3], 1, 0) +% NistField.ctSelectU64(d3a < c2, 1, 0)
        let useSub: bool = (t4 != 0) || (borrow == 0)
        out[0] = NistField.ctSelectU64(useSub, d0, t0)
        out[1] = NistField.ctSelectU64(useSub, d1, t1)
        out[2] = NistField.ctSelectU64(useSub, d2, t2)
        out[3] = NistField.ctSelectU64(useSub, d3, t3)
    }

    /// General 4-limb CIOS Montgomery multiply (used for P-256 scalar ring `mod n`).
    @inline(always)
    private static fun montMul4Gen(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, m0Inv: u64, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 4 && b.count >= 4 && m.count >= 4 && out.count >= 4 } {
        let b0 = b[0] as u128
        let b1 = b[1] as u128
        let b2 = b[2] as u128
        let b3 = b[3] as u128
        let m0 = m[0] as u128
        let m1 = m[1] as u128
        let m2 = m[2] as u128
        let m3 = m[3] as u128
        var t0: u64 = 0
        var t1: u64 = 0
        var t2: u64 = 0
        var t3: u64 = 0
        var t4: u64 = 0
        for i in 0..4 {
            let ai = a[i] as u128
            let p0: u128 = (t0 as u128) +% (ai *% b0)
            t0 = (p0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p1: u128 = (t1 as u128) +% (ai *% b1) +% (p0 >> 64)
            t1 = (p1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p2: u128 = (t2 as u128) +% (ai *% b2) +% (p1 >> 64)
            t2 = (p2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p3: u128 = (t3 as u128) +% (ai *% b3) +% (p2 >> 64)
            t3 = (p3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p4: u128 = (t4 as u128) +% (p3 >> 64)
            t4 = (p4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let t5 = (p4 >> 64) as u64
            let u = (t0 *% m0Inv) as u128
            let r0: u128 = (t0 as u128) +% (u *% m0)
            let r1: u128 = (t1 as u128) +% (u *% m1) +% (r0 >> 64)
            t0 = (r1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r2: u128 = (t2 as u128) +% (u *% m2) +% (r1 >> 64)
            t1 = (r2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r3: u128 = (t3 as u128) +% (u *% m3) +% (r2 >> 64)
            t2 = (r3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r4: u128 = (t4 as u128) +% (r3 >> 64)
            t3 = (r4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            t4 = t5 +% ((r4 >> 64) as u64)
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
        let borrow: u64 = NistField.ctSelectU64(t3 < m[3], 1, 0) +% NistField.ctSelectU64(d3a < c2, 1, 0)
        let useSub: bool = (t4 != 0) || (borrow == 0)
        out[0] = NistField.ctSelectU64(useSub, d0, t0)
        out[1] = NistField.ctSelectU64(useSub, d1, t1)
        out[2] = NistField.ctSelectU64(useSub, d2, t2)
        out[3] = NistField.ctSelectU64(useSub, d3, t3)
    }

    /// Specialized mul-free CIOS Montgomery multiply for P-384 base field (ZERO 64×64 multiplies in all 36 reduction steps!).
    @inline(always)
    private static fun montMulP384Field(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 6 && b.count >= 6 && m.count >= 6 && out.count >= 6 } {
        let b0 = b[0] as u128
        let b1 = b[1] as u128
        let b2 = b[2] as u128
        let b3 = b[3] as u128
        let b4 = b[4] as u128
        let b5 = b[5] as u128
        var t0: u64 = 0
        var t1: u64 = 0
        var t2: u64 = 0
        var t3: u64 = 0
        var t4: u64 = 0
        var t5: u64 = 0
        var t6: u64 = 0
        for i in 0..6 {
            let ai = a[i] as u128
            let p0: u128 = (t0 as u128) +% (ai *% b0)
            t0 = (p0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p1: u128 = (t1 as u128) +% (ai *% b1) +% (p0 >> 64)
            t1 = (p1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p2: u128 = (t2 as u128) +% (ai *% b2) +% (p1 >> 64)
            t2 = (p2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p3: u128 = (t3 as u128) +% (ai *% b3) +% (p2 >> 64)
            t3 = (p3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p4: u128 = (t4 as u128) +% (ai *% b4) +% (p3 >> 64)
            t4 = (p4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p5: u128 = (t5 as u128) +% (ai *% b5) +% (p4 >> 64)
            t5 = (p5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p6: u128 = (t6 as u128) +% (p5 >> 64)
            t6 = (p6 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let t7 = (p6 >> 64) as u64

            let u64v: u64 = t0 +% (t0 << 32)
            let u = u64v as u128
            let um: u128 = (u << 64) -% u
            let r0: u128 = (t0 as u128) +% ((u << 32) -% u)
            let r1: u128 = (t1 as u128) +% ((u << 64) -% (u << 32)) +% (r0 >> 64)
            t0 = (r1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r2: u128 = (t2 as u128) +% ((u << 64) -% (u << 1)) +% (r1 >> 64)
            t1 = (r2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r3: u128 = (t3 as u128) +% um +% (r2 >> 64)
            t2 = (r3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r4: u128 = (t4 as u128) +% um +% (r3 >> 64)
            t3 = (r4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r5: u128 = (t5 as u128) +% um +% (r4 >> 64)
            t4 = (r5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r6: u128 = (t6 as u128) +% (r5 >> 64)
            t5 = (r6 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            t6 = t7 +% ((r6 >> 64) as u64)
        }
        var d = Span<u64>(stack: 6)
        var t = Span<u64>(stack: 6)
        t[0] = t0
        t[1] = t1
        t[2] = t2
        t[3] = t3
        t[4] = t4
        t[5] = t5
        var borrow: u64 = 0
        for i in 0..6 {
            let d1: u64 = t[i] -% m[i]
            let b1: u64 = NistField.ctSelectU64(t[i] < m[i], 1, 0)
            let d2: u64 = d1 -% borrow
            let b2: u64 = NistField.ctSelectU64(d1 < borrow, 1, 0)
            d[i] = d2
            borrow = b1 +% b2
        }
        let useSub: bool = (t6 != 0) || (borrow == 0)
        for i in 0..6 { out[i] = NistField.ctSelectU64(useSub, d[i], t[i]) }
    }

    /// General 6-limb CIOS Montgomery multiply (used for P-384 scalar ring `mod n`).
    @inline(always)
    private static fun montMul6Gen(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, m0Inv: u64, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 6 && b.count >= 6 && m.count >= 6 && out.count >= 6 } {
        let b0 = b[0] as u128
        let b1 = b[1] as u128
        let b2 = b[2] as u128
        let b3 = b[3] as u128
        let b4 = b[4] as u128
        let b5 = b[5] as u128
        let m0 = m[0] as u128
        let m1 = m[1] as u128
        let m2 = m[2] as u128
        let m3 = m[3] as u128
        let m4 = m[4] as u128
        let m5 = m[5] as u128
        var t0: u64 = 0
        var t1: u64 = 0
        var t2: u64 = 0
        var t3: u64 = 0
        var t4: u64 = 0
        var t5: u64 = 0
        var t6: u64 = 0
        for i in 0..6 {
            let ai = a[i] as u128
            let p0: u128 = (t0 as u128) +% (ai *% b0)
            t0 = (p0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p1: u128 = (t1 as u128) +% (ai *% b1) +% (p0 >> 64)
            t1 = (p1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p2: u128 = (t2 as u128) +% (ai *% b2) +% (p1 >> 64)
            t2 = (p2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p3: u128 = (t3 as u128) +% (ai *% b3) +% (p2 >> 64)
            t3 = (p3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p4: u128 = (t4 as u128) +% (ai *% b4) +% (p3 >> 64)
            t4 = (p4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p5: u128 = (t5 as u128) +% (ai *% b5) +% (p4 >> 64)
            t5 = (p5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let p6: u128 = (t6 as u128) +% (p5 >> 64)
            t6 = (p6 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let t7 = (p6 >> 64) as u64
            let u = (t0 *% m0Inv) as u128
            let r0: u128 = (t0 as u128) +% (u *% m0)
            let r1: u128 = (t1 as u128) +% (u *% m1) +% (r0 >> 64)
            t0 = (r1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r2: u128 = (t2 as u128) +% (u *% m2) +% (r1 >> 64)
            t1 = (r2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r3: u128 = (t3 as u128) +% (u *% m3) +% (r2 >> 64)
            t2 = (r3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r4: u128 = (t4 as u128) +% (u *% m4) +% (r3 >> 64)
            t3 = (r4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r5: u128 = (t5 as u128) +% (u *% m5) +% (r4 >> 64)
            t4 = (r5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            let r6: u128 = (t6 as u128) +% (r5 >> 64)
            t5 = (r6 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            t6 = t7 +% ((r6 >> 64) as u64)
        }
        var d = Span<u64>(stack: 6)
        var t = Span<u64>(stack: 6)
        t[0] = t0
        t[1] = t1
        t[2] = t2
        t[3] = t3
        t[4] = t4
        t[5] = t5
        var borrow: u64 = 0
        for i in 0..6 {
            let d1: u64 = t[i] -% m[i]
            let b1: u64 = NistField.ctSelectU64(t[i] < m[i], 1, 0)
            let d2: u64 = d1 -% borrow
            let b2: u64 = NistField.ctSelectU64(d1 < borrow, 1, 0)
            d[i] = d2
            borrow = b1 +% b2
        }
        let useSub: bool = (t6 != 0) || (borrow == 0)
        for i in 0..6 { out[i] = NistField.ctSelectU64(useSub, d[i], t[i]) }
    }
}

suite "al.std.crypto.nist_ec_mont_mul — P-256 & P-384 Montgomery Ring Laws" {
    test "P-256 and P-384 montMul satisfy identity, commutativity, associativity, distributivity, and mutation sensitivity" {
        // P-256 prime p, R mod p, R^2 mod p (p0Inv = 1)
        let p256: Span<u64> = [0xffffffffffffffff, 0xffffffff, 0x0, 0xffffffff00000001]
        let r256: Span<u64> = [0x1, 0xffffffff00000000, 0xffffffffffffffff, 0xfffffffe]
        let a: Span<u64> = [0x1234_5678_9abc_def0, 0x0fed_cba9_8765_4321, 0x55aa_55aa_1122_3344, 0x0102_0304_0506_0708]
        let b: Span<u64> = [0xdead_beef_cafe_babe, 0x0011_2233_4455_6677, 0x8899_aabb_ccdd_eeff, 0x0000_0000_0000_0007]
        let c: Span<u64> = [0x1111_2222_3333_4444, 0x5555_6666_7777_8888, 0x9999_aaaa_bbbb_cccc, 0x0000_0000_0000_0003]
        var idOut = Span<u64>(stack: 4)
        var ab = Span<u64>(stack: 4)
        var ba = Span<u64>(stack: 4)
        var abc1 = Span<u64>(stack: 4)
        var bc = Span<u64>(stack: 4)
        var abc2 = Span<u64>(stack: 4)
        var bPlusC = Span<u64>(stack: 4)
        var distL = Span<u64>(stack: 4)
        var ac = Span<u64>(stack: 4)
        var distR = Span<u64>(stack: 4)
        NistMontMul.montMul(a, r256, p256, m0Inv: 1, n: 4, &idOut)
        NistMontMul.montMul(a, b, p256, m0Inv: 1, n: 4, &ab)
        NistMontMul.montMul(b, a, p256, m0Inv: 1, n: 4, &ba)
        NistMontMul.montMul(ab, c, p256, m0Inv: 1, n: 4, &abc1)
        NistMontMul.montMul(b, c, p256, m0Inv: 1, n: 4, &bc)
        NistMontMul.montMul(a, bc, p256, m0Inv: 1, n: 4, &abc2)
        NistField.modAdd(b, c, p256, n: 4, &bPlusC)
        NistMontMul.montMul(a, bPlusC, p256, m0Inv: 1, n: 4, &distL)
        NistMontMul.montMul(a, c, p256, m0Inv: 1, n: 4, &ac)
        NistField.modAdd(ab, ac, p256, n: 4, &distR)
        var diff256: u64 = 0
        for i in 0..4 { diff256 |= (idOut[i] ^ a[i]) | (ab[i] ^ ba[i]) | (abc1[i] ^ abc2[i]) | (distL[i] ^ distR[i]) }
        expect(diff256 == 0)

        // P-384 prime p, R mod p (p0Inv = 0x100000001): identity + commutativity + 1-bit mutation check
        let p384: Span<u64> = [0xffffffff, 0xffffffff00000000, 0xfffffffffffffffe, 0xffffffffffffffff, 0xffffffffffffffff, 0xffffffffffffffff]
        let r384: Span<u64> = [0xffffffff00000001, 0xffffffff, 0x1, 0x0, 0x0, 0x0]
        let x384: Span<u64> = [0x11, 0x22, 0x33, 0x44, 0x55, 0x66]
        var y384: Span<u64> = [0x77, 0x88, 0x99, 0xaa, 0xbb, 0xcc]
        var id384 = Span<u64>(stack: 6)
        var xy = Span<u64>(stack: 6)
        var yx = Span<u64>(stack: 6)
        var xyMut = Span<u64>(stack: 6)
        NistMontMul.montMul(x384, r384, p384, m0Inv: 0x100000001, n: 6, &id384)
        NistMontMul.montMul(x384, y384, p384, m0Inv: 0x100000001, n: 6, &xy)
        NistMontMul.montMul(y384, x384, p384, m0Inv: 0x100000001, n: 6, &yx)
        y384[0] ^= 1
        NistMontMul.montMul(x384, y384, p384, m0Inv: 0x100000001, n: 6, &xyMut)
        var d384: u64 = 0
        var mutDiff: u64 = 0
        for i in 0..6 {
            d384 |= (id384[i] ^ x384[i]) | (xy[i] ^ yx[i])
            mutDiff |= xy[i] ^ xyMut[i]
        }
        expect(d384 == 0 && mutDiff != 0)
    }
}
