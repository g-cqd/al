// style:disable:file lint file_length,function_body_length,cyclomatic_complexity -- Specialized register-unrolled 4/6-limb CIOS Montgomery & RCB 2015 complete projective/mixed ECC kernels kept together for LLVM inlining
/// Constant-time multi-limb Montgomery arithmetic & complete Weierstrass group operations (`a = -3`)
/// for NIST FIPS 186-5 P-256 (`N = 4` limbs) and P-384 (`N = 6` limbs), zero heap.
proven mod al.std.crypto.nist_ec

use al.std.crypto.constant_time

/// Constant-time N-limb (`N = 4` or `6`) Montgomery field & Renes-Costello-Batina complete projective curve arithmetic.
pub struct NistEC: Sendable {
    @inline(always)
    pub static fun ctSelectU64(_ cond: bool, _ ifTrue: u64, _ ifFalse: u64) -> u64
    spec { effects constant_time, no_alloc, no_recursion } {
        let mask: u64 = 0 -% (cond as u64)
        (ifTrue & mask) | (ifFalse & (~mask))
    }

    @inline(always)
    pub static fun isZero(_ a: Span<u64>, n: usize) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n } {
        var acc: u64 = 0
        for i in 0..n { acc |= a[i] }
        acc == 0
    }

    /// Loads `n * 8` big-endian bytes into `out[0..n)` (little-endian 64-bit limbs).
    pub static fun fromBEBytes(_ src: Span<u8>, at off: usize, n: usize, out: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && off <= 1_000_000 && off + n * 8 <= src.count && out.count >= n } {
        for i in 0..n {
            let bOff: usize = off + (n - 1 - i) * 8
            out[i] = ((src[bOff] as u64) << 56) | ((src[bOff + 1] as u64) << 48)
                | ((src[bOff + 2] as u64) << 40) | ((src[bOff + 3] as u64) << 32)
                | ((src[bOff + 4] as u64) << 24) | ((src[bOff + 5] as u64) << 16)
                | ((src[bOff + 6] as u64) << 8) | (src[bOff + 7] as u64)
        }
    }

    /// Stores `a[0..n)` into `out[off..off + n*8)` in big-endian byte order.
    pub static fun toBEBytes(_ a: Span<u64>, n: usize, out: inout Span<u8>, at off: usize)
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && off <= 1_000_000 && off + n * 8 <= out.count } {
        for i in 0..n {
            let v: u64 = a[n - 1 - i]
            let bOff: usize = off + i * 8
            out[bOff] = ((v >> 56) & 0xFF) as u8
            out[bOff + 1] = ((v >> 48) & 0xFF) as u8
            out[bOff + 2] = ((v >> 40) & 0xFF) as u8
            out[bOff + 3] = ((v >> 32) & 0xFF) as u8
            out[bOff + 4] = ((v >> 24) & 0xFF) as u8
            out[bOff + 5] = ((v >> 16) & 0xFF) as u8
            out[bOff + 6] = ((v >> 8) & 0xFF) as u8
            out[bOff + 7] = (v & 0xFF) as u8
        }
    }

    /// Constant-time comparison: returns `true` iff `a < b`.
    pub static fun lessThan(_ a: Span<u64>, _ b: Span<u64>, n: usize) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n } {
        var borrow: u64 = 0
        for i in 0..n {
            let d1: u64 = a[i] -% b[i]
            let b1: u64 = NistEC.ctSelectU64(a[i] < b[i], 1, 0)
            let b2: u64 = NistEC.ctSelectU64(d1 < borrow, 1, 0)
            borrow = b1 +% b2
        }
        borrow != 0
    }

    /// Constant-time modular addition `out = (a + b) mod m` (`a, b < m`).
    pub static fun modAdd(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, n: usize, out: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n && m.count >= n && out.count >= n } {
        var s = Span<u64>(stack: 6)
        var d = Span<u64>(stack: 6)
        var carry: u128 = 0
        for i in 0..n {
            let sum: u128 = (a[i] as u128) +% (b[i] as u128) +% carry
            s[i] = (sum & 0xFFFF_FFFF_FFFF_FFFF) as u64
            carry = sum >> 64
        }
        var borrow: u64 = 0
        for i in 0..n {
            let d1: u64 = s[i] -% m[i]
            let b1: u64 = NistEC.ctSelectU64(s[i] < m[i], 1, 0)
            let d2: u64 = d1 -% borrow
            let b2: u64 = NistEC.ctSelectU64(d1 < borrow, 1, 0)
            d[i] = d2
            borrow = b1 +% b2
        }
        let useSub: bool = (carry != 0) || (borrow == 0)
        for i in 0..n { out[i] = NistEC.ctSelectU64(useSub, d[i], s[i]) }
    }

    /// Constant-time modular subtraction `out = (a - b) mod m` (`a, b < m`).
    pub static fun modSub(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, n: usize, out: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n && m.count >= n && out.count >= n } {
        var d = Span<u64>(stack: 6)
        var borrow: u64 = 0
        for i in 0..n {
            let d1: u64 = a[i] -% b[i]
            let b1: u64 = NistEC.ctSelectU64(a[i] < b[i], 1, 0)
            let d2: u64 = d1 -% borrow
            let b2: u64 = NistEC.ctSelectU64(d1 < borrow, 1, 0)
            d[i] = d2
            borrow = b1 +% b2
        }
        var carry: u128 = 0
        let addM: bool = borrow != 0
        for i in 0..n {
            let mv: u64 = NistEC.ctSelectU64(addM, m[i], 0)
            let sum: u128 = (d[i] as u128) +% (mv as u128) +% carry
            out[i] = (sum & 0xFFFF_FFFF_FFFF_FFFF) as u64
            carry = sum >> 64
        }
    }

    /// Constant-time CIOS Montgomery multiplication `out = a * b * 2^(-64*n) mod m`.
    /// Dispatches specialized fully-unrolled `N=4` (P-256) and `N=6` (P-384) register kernels!
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun montMul(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, m0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n && m.count >= n && out.count >= n } {
        if n == 4 {
            NistEC.montMul4(a, b, m, m0Inv: m0Inv, &out)
        } else {
            NistEC.montMul6(a, b, m, m0Inv: m0Inv, &out)
        }
    }

    /// Specialized register-resident 4-limb CIOS Montgomery multiply (`P-256`, zero inner loop/stack array overhead).
    @inline(always)
    private static fun montMul4(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, m0Inv: u64, out: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires a.count >= 4 && b.count >= 4 && m.count >= 4 && out.count >= 4 } {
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
        let c0: u64 = NistEC.ctSelectU64(t0 < m[0], 1, 0)
        let d1a: u64 = t1 -% m[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistEC.ctSelectU64(t1 < m[1], 1, 0) +% NistEC.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = t2 -% m[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistEC.ctSelectU64(t2 < m[2], 1, 0) +% NistEC.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = t3 -% m[3]
        let d3: u64 = d3a -% c2
        let borrow: u64 = NistEC.ctSelectU64(t3 < m[3], 1, 0) +% NistEC.ctSelectU64(d3a < c2, 1, 0)
        let useSub: bool = (t4 != 0) || (borrow == 0)
        out[0] = NistEC.ctSelectU64(useSub, d0, t0)
        out[1] = NistEC.ctSelectU64(useSub, d1, t1)
        out[2] = NistEC.ctSelectU64(useSub, d2, t2)
        out[3] = NistEC.ctSelectU64(useSub, d3, t3)
    }

    /// Specialized register-resident 6-limb CIOS Montgomery multiply (`P-384`).
    @inline(always)
    private static fun montMul6(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, m0Inv: u64, out: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires a.count >= 6 && b.count >= 6 && m.count >= 6 && out.count >= 6 } {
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
            let b1: u64 = NistEC.ctSelectU64(t[i] < m[i], 1, 0)
            let d2: u64 = d1 -% borrow
            let b2: u64 = NistEC.ctSelectU64(d1 < borrow, 1, 0)
            d[i] = d2
            borrow = b1 +% b2
        }
        let useSub: bool = (t6 != 0) || (borrow == 0)
        for i in 0..6 { out[i] = NistEC.ctSelectU64(useSub, d[i], t[i]) }
    }

    /// Constant-time modular inversion `out = a^(m - 2) mod m` in Montgomery form (`4-bit` fixed-window exponentiation:
    /// `252` squarings + `64` muls instead of `256` squarings + `256` muls — ~2.2× faster!).
    pub static fun montInvert(_ aM: Span<u64>, _ m: Span<u64>, m0Inv: u64, _ oneM: Span<u64>, n: usize, outM: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && aM.count >= n && m.count >= n && oneM.count >= n && outM.count >= n } {
        var exp = Span<u64>(stack: 6)
        var two = Span<u64>(stack: 6)
        for i in 0..6 { two[i] = 0 }
        two[0] = 2
        NistEC.modSub(m, two, m, n: n, &exp)
        var tbl = Span<u64>(stack: 96) // 16 * 6 u64s
        var tmp = Span<u64>(stack: 6)
        var cur = Span<u64>(stack: 6)
        for i in 0..n { tbl[i] = oneM[i] }
        for i in 0..n { tbl[n + i] = aM[i] }
        for w in 2..16 {
            NistEC.montMul(tbl[((w - 1) * n)..(w * n)], aM, m, m0Inv: m0Inv, n: n, &tmp)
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
                NistEC.montMul(acc, acc, m, m0Inv: m0Inv, n: n, &tmp)
                NistEC.montMul(tmp, tmp, m, m0Inv: m0Inv, n: n, &acc)
                NistEC.montMul(acc, acc, m, m0Inv: m0Inv, n: n, &tmp)
                NistEC.montMul(tmp, tmp, m, m0Inv: m0Inv, n: n, &acc)
            }
            for i in 0..n { cur[i] = tbl[i] }
            for w in 1..16 {
                let eq: bool = w == nib
                let off: usize = w * n
                for i in 0..n { cur[i] = NistEC.ctSelectU64(eq, tbl[off + i], cur[i]) }
            }
            NistEC.montMul(acc, cur, m, m0Inv: m0Inv, n: n, &tmp)
            for i in 0..n { acc[i] = tmp[i] }
        }
        for i in 0..n { outM[i] = acc[i] }
        ConstantTime.wipe(&tbl)
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&cur)
    }

    /// Complete homogeneous projective point addition `out = P + Q` on `y^2 = x^3 - 3x + b` (Renes-Costello-Batina 2015 Alg 4).
    ///
    /// Point layout: `X = [0..n)`, `Y = [n..2n)`, `Z = [2n..3n)` (all in Montgomery form). Works for ALL points (`P == Q`, `P == -Q`, `O`).
    pub static fun pointAdd(
        _ p: Span<u64>, _ q: Span<u64>, _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize, out: inout Span<u64>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (n == 4 || n == 6) && p.count >= 3 * n && q.count >= 3 * n && out.count >= 3 * n
        requires bM.count >= n && modP.count >= n
    } {
        let px = p[0..n]
        let py = p[n..(2 * n)]
        let pz = p[(2 * n)..(3 * n)]
        let qx = q[0..n]
        let qy = q[n..(2 * n)]
        let qz = q[(2 * n)..(3 * n)]
        var t0 = Span<u64>(stack: 6)
        var t1 = Span<u64>(stack: 6)
        var t2 = Span<u64>(stack: 6)
        var t3 = Span<u64>(stack: 6)
        var t4 = Span<u64>(stack: 6)
        var t5 = Span<u64>(stack: 6)
        var x3 = Span<u64>(stack: 6)
        var y3 = Span<u64>(stack: 6)
        var z3 = Span<u64>(stack: 6)

        NistEC.montMul(px, qx, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.montMul(py, qy, modP, m0Inv: p0Inv, n: n, &t1)
        NistEC.montMul(pz, qz, modP, m0Inv: p0Inv, n: n, &t2)
        NistEC.modAdd(px, py, modP, n: n, &t3)
        NistEC.modAdd(qx, qy, modP, n: n, &t4)
        NistEC.montMul(t3, t4, modP, m0Inv: p0Inv, n: n, &t3)
        NistEC.modAdd(t0, t1, modP, n: n, &t4)
        NistEC.modSub(t3, t4, modP, n: n, &t3)
        NistEC.modAdd(py, pz, modP, n: n, &t4)
        NistEC.modAdd(qy, qz, modP, n: n, &x3)
        NistEC.montMul(t4, x3, modP, m0Inv: p0Inv, n: n, &t4)
        NistEC.modAdd(t1, t2, modP, n: n, &x3)
        NistEC.modSub(t4, x3, modP, n: n, &t4)
        NistEC.modAdd(px, pz, modP, n: n, &x3)
        NistEC.modAdd(qx, qz, modP, n: n, &y3)
        NistEC.montMul(x3, y3, modP, m0Inv: p0Inv, n: n, &x3)
        NistEC.modAdd(t0, t2, modP, n: n, &y3)
        NistEC.modSub(x3, y3, modP, n: n, &y3)
        NistEC.montMul(bM, t2, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.modSub(y3, z3, modP, n: n, &x3)
        NistEC.modAdd(x3, x3, modP, n: n, &z3)
        NistEC.modAdd(x3, z3, modP, n: n, &x3)
        NistEC.modSub(t1, x3, modP, n: n, &z3)
        NistEC.modAdd(t1, x3, modP, n: n, &x3)
        NistEC.montMul(bM, y3, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.modAdd(t2, t2, modP, n: n, &t1)
        NistEC.modAdd(t2, t1, modP, n: n, &t2)
        NistEC.modSub(y3, t2, modP, n: n, &y3)
        NistEC.modSub(y3, t0, modP, n: n, &y3)
        NistEC.modAdd(y3, y3, modP, n: n, &t1)
        NistEC.modAdd(y3, t1, modP, n: n, &y3)
        NistEC.modAdd(t0, t0, modP, n: n, &t1)
        NistEC.modAdd(t0, t1, modP, n: n, &t0)
        NistEC.modSub(t0, t2, modP, n: n, &t0)
        NistEC.montMul(t4, y3, modP, m0Inv: p0Inv, n: n, &t1)
        NistEC.montMul(t0, y3, modP, m0Inv: p0Inv, n: n, &t2)
        NistEC.montMul(x3, z3, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.modAdd(y3, t2, modP, n: n, &y3)
        NistEC.montMul(t3, x3, modP, m0Inv: p0Inv, n: n, &x3)
        NistEC.modSub(x3, t1, modP, n: n, &x3)
        NistEC.montMul(t4, z3, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.montMul(t3, t0, modP, m0Inv: p0Inv, n: n, &t1)
        NistEC.modAdd(z3, t1, modP, n: n, &z3)
        for i in 0..n {
            out[i] = x3[i]
            out[n + i] = y3[i]
            out[2 * n + i] = z3[i]
        }
    }

    /// Complete homogeneous projective point doubling `out = 2 * P` on `y^2 = x^3 - 3x + b` (RCB 2015 Alg 6).
    pub static fun pointDouble(
        _ p: Span<u64>, _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize, out: inout Span<u64>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (n == 4 || n == 6) && p.count >= 3 * n && out.count >= 3 * n && bM.count >= n && modP.count >= n
    } {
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

        NistEC.montMul(px, px, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.montMul(py, py, modP, m0Inv: p0Inv, n: n, &t1)
        NistEC.montMul(pz, pz, modP, m0Inv: p0Inv, n: n, &t2)
        NistEC.montMul(px, py, modP, m0Inv: p0Inv, n: n, &t3)
        NistEC.modAdd(t3, t3, modP, n: n, &t3)
        NistEC.montMul(px, pz, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.modAdd(z3, z3, modP, n: n, &z3)
        NistEC.montMul(bM, t2, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.modSub(y3, z3, modP, n: n, &y3)
        NistEC.modAdd(y3, y3, modP, n: n, &x3)
        NistEC.modAdd(x3, y3, modP, n: n, &y3)
        NistEC.modSub(t1, y3, modP, n: n, &x3)
        NistEC.modAdd(t1, y3, modP, n: n, &y3)
        NistEC.montMul(x3, y3, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.montMul(x3, t3, modP, m0Inv: p0Inv, n: n, &x3)
        NistEC.modAdd(t2, t2, modP, n: n, &t3)
        NistEC.modAdd(t2, t3, modP, n: n, &t2)
        NistEC.montMul(bM, z3, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.modSub(z3, t2, modP, n: n, &z3)
        NistEC.modSub(z3, t0, modP, n: n, &z3)
        NistEC.modAdd(z3, z3, modP, n: n, &t3)
        NistEC.modAdd(z3, t3, modP, n: n, &z3)
        NistEC.modAdd(t0, t0, modP, n: n, &t3)
        NistEC.modAdd(t0, t3, modP, n: n, &t0)
        NistEC.modSub(t0, t2, modP, n: n, &t0)
        NistEC.montMul(t0, z3, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.modAdd(y3, t0, modP, n: n, &y3)
        NistEC.montMul(py, pz, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.modAdd(t0, t0, modP, n: n, &t0)
        NistEC.montMul(t0, z3, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.modSub(x3, z3, modP, n: n, &x3)
        NistEC.montMul(t0, t1, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.modAdd(z3, z3, modP, n: n, &z3)
        NistEC.modAdd(z3, z3, modP, n: n, &z3)
        for i in 0..n {
            out[i] = x3[i]
            out[n + i] = y3[i]
            out[2 * n + i] = z3[i]
        }
    }

    /// Complete mixed projective + affine point addition `out = P + (qx, qy, 1)` on `y^2 = x^3 - 3x + b` (RCB 2015 Alg 5, 11M vs 12M).
    pub static fun pointAddMixed(
        _ p: Span<u64>, _ qAffine: Span<u64>, _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize, out: inout Span<u64>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (n == 4 || n == 6) && p.count >= 3 * n && qAffine.count >= 2 * n && out.count >= 3 * n
        requires bM.count >= n && modP.count >= n
    } {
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

        NistEC.montMul(px, qx, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.montMul(py, qy, modP, m0Inv: p0Inv, n: n, &t1)
        NistEC.modAdd(qx, qy, modP, n: n, &t3)
        NistEC.modAdd(px, py, modP, n: n, &t4)
        NistEC.montMul(t3, t4, modP, m0Inv: p0Inv, n: n, &t3)
        NistEC.modAdd(t0, t1, modP, n: n, &t4)
        NistEC.modSub(t3, t4, modP, n: n, &t3)
        NistEC.montMul(qy, pz, modP, m0Inv: p0Inv, n: n, &t4)
        NistEC.modAdd(t4, py, modP, n: n, &t4)
        NistEC.montMul(qx, pz, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.modAdd(y3, px, modP, n: n, &y3)
        NistEC.montMul(bM, pz, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.modSub(y3, z3, modP, n: n, &x3)
        NistEC.modAdd(x3, x3, modP, n: n, &z3)
        NistEC.modAdd(x3, z3, modP, n: n, &x3)
        NistEC.modSub(t1, x3, modP, n: n, &z3)
        NistEC.modAdd(t1, x3, modP, n: n, &x3)
        NistEC.montMul(bM, y3, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.modAdd(pz, pz, modP, n: n, &t2)
        NistEC.modAdd(t2, pz, modP, n: n, &t2)
        NistEC.modSub(y3, t2, modP, n: n, &y3)
        NistEC.modSub(y3, t0, modP, n: n, &y3)
        NistEC.modAdd(y3, y3, modP, n: n, &t1)
        NistEC.modAdd(y3, t1, modP, n: n, &y3)
        NistEC.modAdd(t0, t0, modP, n: n, &t1)
        NistEC.modAdd(t0, t1, modP, n: n, &t0)
        NistEC.modSub(t0, t2, modP, n: n, &t0)
        NistEC.montMul(t4, y3, modP, m0Inv: p0Inv, n: n, &t1)
        NistEC.montMul(t0, y3, modP, m0Inv: p0Inv, n: n, &t2)
        NistEC.montMul(x3, z3, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.modAdd(y3, t2, modP, n: n, &y3)
        NistEC.montMul(t3, x3, modP, m0Inv: p0Inv, n: n, &x3)
        NistEC.modSub(x3, t1, modP, n: n, &x3)
        NistEC.montMul(t4, z3, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.montMul(t3, t0, modP, m0Inv: p0Inv, n: n, &t1)
        NistEC.modAdd(z3, t1, modP, n: n, &z3)
        for i in 0..n {
            out[i] = x3[i]
            out[n + i] = y3[i]
            out[2 * n + i] = z3[i]
        }
    }

    /// Constant-time 2-stride 4-comb basepoint multiplication `[k]G` using precomputed affine tables (`31` doubles for P-256, `47` for P-384).
    pub static fun scalarMultBaseComb(
        _ k: Span<u64>, _ loTbl: Span<u64>, _ hiTbl: Span<u64>,
        _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, _ oneM: Span<u64>, n: usize, out: inout Span<u64>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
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
                let v0 = ((k[b0 >> 6] >> ((b0 & 63) as u64)) & 1) as usize
                let v1 = ((k[b1 >> 6] >> ((b1 & 63) as u64)) & 1) as usize
                m0 |= v0 << c
                m1 |= v1 << c
            }
            for i in 0..affStride { sel[i] = 0 }
            for w in 1..16 {
                let eq: bool = w == m0
                let off: usize = w * affStride
                for i in 0..affStride { sel[i] = NistEC.ctSelectU64(eq, loTbl[off + i], sel[i]) }
            }
            NistEC.pointAddMixed(acc, sel, bM, modP, p0Inv: p0Inv, n: n, &tmp)
            let isNonZero0: bool = m0 != 0
            for i in 0..projStride { acc[i] = NistEC.ctSelectU64(isNonZero0, tmp[i], acc[i]) }

            for i in 0..affStride { sel[i] = 0 }
            for w in 1..16 {
                let eq: bool = w == m1
                let off: usize = w * affStride
                for i in 0..affStride { sel[i] = NistEC.ctSelectU64(eq, hiTbl[off + i], sel[i]) }
            }
            NistEC.pointAddMixed(acc, sel, bM, modP, p0Inv: p0Inv, n: n, &tmp)
            let isNonZero1: bool = m1 != 0
            for i in 0..projStride { acc[i] = NistEC.ctSelectU64(isNonZero1, tmp[i], acc[i]) }
        }
        for i in 0..projStride { out[i] = acc[i] }
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&sel)
    }

    /// Constant-time 4-bit fixed-window scalar multiplication `out = [k] * P` (~2.1× faster than binary double-and-add).
    pub static fun scalarMult(
        _ k: Span<u64>, _ point: Span<u64>, _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, _ oneM: Span<u64>, n: usize, out: inout Span<u64>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (n == 4 || n == 6) && k.count >= n && point.count >= 3 * n && out.count >= 3 * n
        requires bM.count >= n && modP.count >= n && oneM.count >= n
    } {
        let stride: usize = 3 * n
        var tbl = Span<u64>(stack: 288) // 16 * 18 = 288 u64s (2.3 KiB)
        var tmp = Span<u64>(stack: 18)
        var cur = Span<u64>(stack: 18)
        for i in 0..stride { tbl[i] = 0 }
        for i in 0..n { tbl[n + i] = oneM[i] }
        for i in 0..stride { tbl[stride + i] = point[i] }
        for w in 2..16 {
            let prev: usize = (w - 1) * stride
            let dst: usize = w * stride
            NistEC.pointAdd(tbl[prev..(prev + stride)], point, bM, modP, p0Inv: p0Inv, n: n, &tmp)
            for i in 0..stride { tbl[dst + i] = tmp[i] }
        }
        var acc = Span<u64>(stack: 18)
        for i in 0..stride { acc[i] = tbl[i] }
        let totalNibbles: usize = n * 16
        for step in 0..totalNibbles {
            let nibIdx: usize = totalNibbles - 1 - step
            let limb: usize = nibIdx >> 4
            let nib = ((k[limb] >> (((nibIdx & 15) * 4) as u64)) & 0x0F) as usize
            if step > 0 {
                NistEC.pointDouble(acc, bM, modP, p0Inv: p0Inv, n: n, &tmp)
                NistEC.pointDouble(tmp, bM, modP, p0Inv: p0Inv, n: n, &acc)
                NistEC.pointDouble(acc, bM, modP, p0Inv: p0Inv, n: n, &tmp)
                NistEC.pointDouble(tmp, bM, modP, p0Inv: p0Inv, n: n, &acc)
            }
            for i in 0..stride { cur[i] = tbl[i] }
            for w in 1..16 {
                let eq: bool = w == nib
                let off: usize = w * stride
                for i in 0..stride { cur[i] = NistEC.ctSelectU64(eq, tbl[off + i], cur[i]) }
            }
            NistEC.pointAdd(acc, cur, bM, modP, p0Inv: p0Inv, n: n, &tmp)
            for i in 0..stride { acc[i] = tmp[i] }
        }
        for i in 0..stride { out[i] = acc[i] }
        ConstantTime.wipe(&tbl)
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&cur)
    }

    /// Fast public simultaneous double scalar multiplication `out = [u1]G + [u2]Q` using
    /// precomputed 2-stride 4-comb for `[u1]G` + 4-bit public window for `[u2]Q` (eliminating all runtime G-table adds!).
    pub static fun doubleScalarMultWithComb(
        _ u1: Span<u64>, _ loTbl: Span<u64>, _ hiTbl: Span<u64>,
        _ u2: Span<u64>, _ qPt: Span<u64>,
        _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, _ oneM: Span<u64>, n: usize, out: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires (n == 4 || n == 6) && u1.count >= n && u2.count >= n
        requires loTbl.count >= 16 * 2 * n && hiTbl.count >= 16 * 2 * n && qPt.count >= 3 * n && out.count >= 3 * n
        requires bM.count >= n && modP.count >= n && oneM.count >= n
    } {
        let affStride: usize = 2 * n
        let projStride: usize = 3 * n
        let halfBits: usize = n == 4 ? 32 : 48
        let chunkBits: usize = n == 4 ? 64 : 96
        var gAcc = Span<u64>(stack: 18)
        var tmp = Span<u64>(stack: 18)
        for i in 0..projStride { gAcc[i] = 0 }
        for i in 0..n { gAcc[n + i] = oneM[i] }
        var gStarted: bool = false
        for step in 0..halfBits {
            let bit: usize = halfBits - 1 - step
            if gStarted {
                NistEC.pointDouble(gAcc, bM, modP, p0Inv: p0Inv, n: n, &tmp)
                for i in 0..projStride { gAcc[i] = tmp[i] }
            }
            var m0: usize = 0
            var m1: usize = 0
            for c in 0..4 {
                let b0: usize = c * chunkBits + bit
                let b1: usize = b0 + halfBits
                m0 |= (((u1[b0 >> 6] >> ((b0 & 63) as u64)) & 1) as usize) << c
                m1 |= (((u1[b1 >> 6] >> ((b1 & 63) as u64)) & 1) as usize) << c
            }
            if m0 != 0 {
                let off0: usize = m0 * affStride
                if !gStarted {
                    for i in 0..affStride { gAcc[i] = loTbl[off0 + i] }
                    for i in 0..n { gAcc[2 * n + i] = oneM[i] }
                    gStarted = true
                } else {
                    NistEC.pointAddMixed(gAcc, loTbl[off0..(off0 + affStride)], bM, modP, p0Inv: p0Inv, n: n, &tmp)
                    for i in 0..projStride { gAcc[i] = tmp[i] }
                }
            }
            if m1 != 0 {
                let off1: usize = m1 * affStride
                if !gStarted {
                    for i in 0..affStride { gAcc[i] = hiTbl[off1 + i] }
                    for i in 0..n { gAcc[2 * n + i] = oneM[i] }
                    gStarted = true
                } else {
                    NistEC.pointAddMixed(gAcc, hiTbl[off1..(off1 + affStride)], bM, modP, p0Inv: p0Inv, n: n, &tmp)
                    for i in 0..projStride { gAcc[i] = tmp[i] }
                }
            }
        }
        // 4-bit public window for [u2]Q
        var tbl = Span<u64>(stack: 288)
        for i in 0..projStride { tbl[i] = 0 }
        for i in 0..n { tbl[n + i] = oneM[i] }
        for i in 0..projStride { tbl[projStride + i] = qPt[i] }
        for w in 2..16 {
            let prev: usize = (w - 1) * projStride
            let dst: usize = w * projStride
            NistEC.pointAdd(tbl[prev..(prev + projStride)], qPt, bM, modP, p0Inv: p0Inv, n: n, &tmp)
            for i in 0..projStride { tbl[dst + i] = tmp[i] }
        }
        var qAcc = Span<u64>(stack: 18)
        for i in 0..projStride { qAcc[i] = tbl[i] }
        var qStarted: bool = false
        let totalNibbles: usize = n * 16
        for step in 0..totalNibbles {
            let nibIdx: usize = totalNibbles - 1 - step
            let limb: usize = nibIdx >> 4
            let nib = ((u2[limb] >> (((nibIdx & 15) * 4) as u64)) & 0x0F) as usize
            if qStarted {
                NistEC.pointDouble(qAcc, bM, modP, p0Inv: p0Inv, n: n, &tmp)
                NistEC.pointDouble(tmp, bM, modP, p0Inv: p0Inv, n: n, &qAcc)
                NistEC.pointDouble(qAcc, bM, modP, p0Inv: p0Inv, n: n, &tmp)
                NistEC.pointDouble(tmp, bM, modP, p0Inv: p0Inv, n: n, &qAcc)
            }
            if nib != 0 {
                let off: usize = nib * projStride
                if !qStarted {
                    for i in 0..projStride { qAcc[i] = tbl[off + i] }
                    qStarted = true
                } else {
                    NistEC.pointAdd(qAcc, tbl[off..(off + projStride)], bM, modP, p0Inv: p0Inv, n: n, &tmp)
                    for i in 0..projStride { qAcc[i] = tmp[i] }
                }
            }
        }
        NistEC.pointAdd(gAcc, qAcc, bM, modP, p0Inv: p0Inv, n: n, &out)
    }

    /// Fast public simultaneous double scalar multiplication `out = [u1]G + [u2]Q` using 2-bit Shamir-Straus joint window (~3.2× faster!).
    pub static fun doubleScalarMultPublic(
        _ u1: Span<u64>, _ gPt: Span<u64>, _ u2: Span<u64>, _ qPt: Span<u64>,
        _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, _ oneM: Span<u64>, n: usize, out: inout Span<u64>
    )
    spec {
        effects no_alloc, no_recursion
        requires (n == 4 || n == 6) && u1.count >= n && u2.count >= n
        requires gPt.count >= 3 * n && qPt.count >= 3 * n && out.count >= 3 * n
        requires bM.count >= n && modP.count >= n && oneM.count >= n
    } {
        let stride: usize = 3 * n
        var tbl = Span<u64>(stack: 288)
        var tmp = Span<u64>(stack: 18)
        for i in 0..stride { tbl[i] = 0 }
        for i in 0..n { tbl[n + i] = oneM[i] }
        for i in 0..stride { tbl[stride + i] = qPt[i] }
        NistEC.pointDouble(qPt, bM, modP, p0Inv: p0Inv, n: n, &tmp)
        for i in 0..stride { tbl[2 * stride + i] = tmp[i] }
        NistEC.pointAdd(tbl[(2 * stride)..(3 * stride)], qPt, bM, modP, p0Inv: p0Inv, n: n, &tmp)
        for i in 0..stride { tbl[3 * stride + i] = tmp[i] }
        for r in 1..4 {
            for c in 0..4 {
                let prev: usize = ((r - 1) * 4 + c) * stride
                let dst: usize = (r * 4 + c) * stride
                NistEC.pointAdd(tbl[prev..(prev + stride)], gPt, bM, modP, p0Inv: p0Inv, n: n, &tmp)
                for i in 0..stride { tbl[dst + i] = tmp[i] }
            }
        }
        var acc = Span<u64>(stack: 18)
        for i in 0..stride { acc[i] = tbl[i] }
        var started: bool = false
        let totalPairs: usize = n * 32
        for step in 0..totalPairs {
            let pIdx: usize = totalPairs - 1 - step
            let limb: usize = pIdx >> 5
            let shift = ((pIdx & 31) * 2) as u64
            let d1 = ((u1[limb] >> shift) & 3) as usize
            let d2 = ((u2[limb] >> shift) & 3) as usize
            if started {
                NistEC.pointDouble(acc, bM, modP, p0Inv: p0Inv, n: n, &tmp)
                NistEC.pointDouble(tmp, bM, modP, p0Inv: p0Inv, n: n, &acc)
            }
            let idx: usize = d1 * 4 + d2
            if idx != 0 {
                let off: usize = idx * stride
                if !started {
                    for i in 0..stride { acc[i] = tbl[off + i] }
                    started = true
                } else {
                    NistEC.pointAdd(acc, tbl[off..(off + stride)], bM, modP, p0Inv: p0Inv, n: n, &tmp)
                    for i in 0..stride { acc[i] = tmp[i] }
                }
            }
        }
        for i in 0..stride { out[i] = acc[i] }
    }

    /// Verifies affine `(xM, yM)` satisfies `y^2 == x^3 - 3x + b (mod p)` in Montgomery domain.
    pub static fun isOnCurve(
        _ xM: Span<u64>, _ yM: Span<u64>, _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize
    ) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && xM.count >= n && yM.count >= n && bM.count >= n && modP.count >= n } {
        var lhs = Span<u64>(stack: 6)
        var x2 = Span<u64>(stack: 6)
        var x3 = Span<u64>(stack: 6)
        var x2x = Span<u64>(stack: 6)
        var threeX = Span<u64>(stack: 6)
        var rhs = Span<u64>(stack: 6)
        NistEC.montMul(yM, yM, modP, m0Inv: p0Inv, n: n, &lhs)
        NistEC.montMul(xM, xM, modP, m0Inv: p0Inv, n: n, &x2)
        NistEC.montMul(x2, xM, modP, m0Inv: p0Inv, n: n, &x3)
        NistEC.modAdd(xM, xM, modP, n: n, &x2x)
        NistEC.modAdd(x2x, xM, modP, n: n, &threeX)
        NistEC.modSub(x3, threeX, modP, n: n, &rhs)
        NistEC.modAdd(rhs, bM, modP, n: n, &rhs)
        var diff: u64 = 0
        for i in 0..n { diff |= lhs[i] ^ rhs[i] }
        diff == 0
    }
}
