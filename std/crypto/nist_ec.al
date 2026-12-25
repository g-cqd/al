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
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun montMul(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, m0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n && m.count >= n && out.count >= n } {
        var t = Span<u64>(stack: 8)
        for i in 0..8 { t[i] = 0 }
        for i in 0..n {
            var carry: u128 = 0
            let ai = a[i] as u128
            for j in 0..n {
                let prod: u128 = (t[j] as u128) +% (ai *% (b[j] as u128)) +% carry
                t[j] = (prod & 0xFFFF_FFFF_FFFF_FFFF) as u64
                carry = prod >> 64
            }
            let hi1: u128 = (t[n] as u128) +% carry
            t[n] = (hi1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            t[n + 1] = (hi1 >> 64) as u64

            let u = (t[0] *% m0Inv) as u128
            let first: u128 = (t[0] as u128) +% (u *% (m[0] as u128))
            var redCarry: u128 = first >> 64
            for j in 1..n {
                let step: u128 = (t[j] as u128) +% (u *% (m[j] as u128)) +% redCarry
                t[j - 1] = (step & 0xFFFF_FFFF_FFFF_FFFF) as u64
                redCarry = step >> 64
            }
            let hi2: u128 = (t[n] as u128) +% redCarry
            t[n - 1] = (hi2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
            t[n] = t[n + 1] +% ((hi2 >> 64) as u64)
            t[n + 1] = 0
        }
        var d = Span<u64>(stack: 6)
        var borrow: u64 = 0
        for i in 0..n {
            let d1: u64 = t[i] -% m[i]
            let b1: u64 = NistEC.ctSelectU64(t[i] < m[i], 1, 0)
            let d2: u64 = d1 -% borrow
            let b2: u64 = NistEC.ctSelectU64(d1 < borrow, 1, 0)
            d[i] = d2
            borrow = b1 +% b2
        }
        let useSub: bool = (t[n] != 0) || (borrow == 0)
        for i in 0..n { out[i] = NistEC.ctSelectU64(useSub, d[i], t[i]) }
    }

    /// Constant-time modular inversion `out = a^(m - 2) mod m` in Montgomery form (`a` and `out` in Montgomery form).
    pub static fun montInvert(_ aM: Span<u64>, _ m: Span<u64>, m0Inv: u64, _ oneM: Span<u64>, n: usize, outM: inout Span<u64>)
    spec { effects constant_time, no_alloc, no_recursion; requires (n == 4 || n == 6) && aM.count >= n && m.count >= n && oneM.count >= n && outM.count >= n } {
        var exp = Span<u64>(stack: 6)
        var two = Span<u64>(stack: 6)
        for i in 0..6 { two[i] = 0 }
        two[0] = 2
        NistEC.modSub(m, two, m, n: n, &exp)
        var acc = Span<u64>(stack: 6)
        var tmp = Span<u64>(stack: 6)
        var prod = Span<u64>(stack: 6)
        for i in 0..n { acc[i] = oneM[i] }
        let totalBits: usize = n * 64
        for step in 0..totalBits {
            let bitIdx: usize = totalBits - 1 - step
            let limb: usize = bitIdx >> 6
            let bit: bool = ((exp[limb] >> ((bitIdx & 63) as u64)) & 1) != 0
            NistEC.montMul(acc, acc, m, m0Inv: m0Inv, n: n, &tmp)
            NistEC.montMul(tmp, aM, m, m0Inv: m0Inv, n: n, &prod)
            for i in 0..n { acc[i] = NistEC.ctSelectU64(bit, prod[i], tmp[i]) }
        }
        for i in 0..n { outM[i] = acc[i] }
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&prod)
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

    /// Constant-time fixed-schedule scalar multiplication `out = [k] * P` (`k` in little-endian limbs).
    pub static fun scalarMult(
        _ k: Span<u64>, _ point: Span<u64>, _ bM: Span<u64>, _ modP: Span<u64>, p0Inv: u64, _ oneM: Span<u64>, n: usize, out: inout Span<u64>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (n == 4 || n == 6) && k.count >= n && point.count >= 3 * n && out.count >= 3 * n
        requires bM.count >= n && modP.count >= n && oneM.count >= n
    } {
        var acc = Span<u64>(stack: 18)
        var dbl = Span<u64>(stack: 18)
        var sum = Span<u64>(stack: 18)
        for i in 0..18 { acc[i] = 0 }
        for i in 0..n { acc[n + i] = oneM[i] }
        let totalBits: usize = n * 64
        for step in 0..totalBits {
            let bitIdx: usize = totalBits - 1 - step
            let limb: usize = bitIdx >> 6
            let bit: bool = ((k[limb] >> ((bitIdx & 63) as u64)) & 1) != 0
            NistEC.pointDouble(acc, bM, modP, p0Inv: p0Inv, n: n, &dbl)
            NistEC.pointAdd(dbl, point, bM, modP, p0Inv: p0Inv, n: n, &sum)
            for i in 0..(3 * n) {
                acc[i] = NistEC.ctSelectU64(bit, sum[i], dbl[i])
            }
        }
        for i in 0..(3 * n) { out[i] = acc[i] }
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&dbl)
        ConstantTime.wipe(&sum)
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
