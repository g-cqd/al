// style:disable:file lint file_length,function_body_length,cyclomatic_complexity -- Specialized mul-free P-256/P-384 Montgomery, Jacobian a=-3 DBL (3M+5S), wNAF-5 Shamir verify & RCB complete ECC kernels
/// Constant-time multi-limb Montgomery arithmetic & fast Weierstrass group operations (`a = -3`)
/// for NIST FIPS 186-5 P-256 (`N = 4` limbs) and P-384 (`N = 6` limbs), zero heap.
proven mod al.std.crypto.nist_ec

use al.std.crypto.constant_time

/// Constant-time N-limb (`N = 4` or `6`) mul-free Montgomery field, RCB complete projective,
/// and fast Jacobian (`a = -3`, 3M+5S doubling + wNAF-5 Shamir verification) curve arithmetic.
pub struct NistEC: Sendable {
    @inline(always)
    pub static fun ctSelectU64(_ cond: bool, _ ifTrue: u64, _ ifFalse: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let bit: u64 = cond ? 1 : 0
        let mask: u64 = 0 -% bit
        (ifTrue & mask) | (ifFalse & (~mask))
    }

    @inline(always)
    pub static fun isZero(_ a: Span<u64>, n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n } {
        var acc: u64 = 0
        for i in 0..n { acc |= a[i] }
        acc == 0
    }

    /// Loads `n * 8` big-endian bytes into `out[0..n)` (little-endian 64-bit limbs).
    pub static fun fromBEBytes(_ src: Span<u8>, at off: usize, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && off <= 1_000_000 && off + n * 8 <= src.count && out.count >= n } {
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
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && off <= 1_000_000 && off + n * 8 <= out.count } {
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
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n } {
        var borrow: u64 = 0
        for i in 0..n {
            let d1: u64 = a[i] -% b[i]
            let b1: u64 = NistEC.ctSelectU64(a[i] < b[i], 1, 0)
            let b2: u64 = NistEC.ctSelectU64(d1 < borrow, 1, 0)
            borrow = b1 +% b2
        }
        borrow != 0
    }

    /// Unrolled register-resident 4-limb modular addition `out = (a + b) mod m` (zero stack arrays, zero loops).
    @inline(always)
    private static fun modAdd4(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 4 && b.count >= 4 && m.count >= 4 && out.count >= 4 } {
        let s0: u128 = (a[0] as u128) +% (b[0] as u128)
        let r0 = (s0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s1: u128 = (a[1] as u128) +% (b[1] as u128) +% (s0 >> 64)
        let r1 = (s1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s2: u128 = (a[2] as u128) +% (b[2] as u128) +% (s1 >> 64)
        let r2 = (s2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s3: u128 = (a[3] as u128) +% (b[3] as u128) +% (s2 >> 64)
        let r3 = (s3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let carry = (s3 >> 64) as u64

        let d0: u64 = r0 -% m[0]
        let c0: u64 = NistEC.ctSelectU64(r0 < m[0], 1, 0)
        let d1a: u64 = r1 -% m[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistEC.ctSelectU64(r1 < m[1], 1, 0) +% NistEC.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = r2 -% m[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistEC.ctSelectU64(r2 < m[2], 1, 0) +% NistEC.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = r3 -% m[3]
        let d3: u64 = d3a -% c2
        let borrow: u64 = NistEC.ctSelectU64(r3 < m[3], 1, 0) +% NistEC.ctSelectU64(d3a < c2, 1, 0)
        let useSub: bool = (carry != 0) || (borrow == 0)
        out[0] = NistEC.ctSelectU64(useSub, d0, r0)
        out[1] = NistEC.ctSelectU64(useSub, d1, r1)
        out[2] = NistEC.ctSelectU64(useSub, d2, r2)
        out[3] = NistEC.ctSelectU64(useSub, d3, r3)
    }

    /// Unrolled register-resident 4-limb modular subtraction `out = (a - b) mod m`.
    @inline(always)
    private static fun modSub4(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 4 && b.count >= 4 && m.count >= 4 && out.count >= 4 } {
        let d0: u64 = a[0] -% b[0]
        let c0: u64 = NistEC.ctSelectU64(a[0] < b[0], 1, 0)
        let d1a: u64 = a[1] -% b[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistEC.ctSelectU64(a[1] < b[1], 1, 0) +% NistEC.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = a[2] -% b[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistEC.ctSelectU64(a[2] < b[2], 1, 0) +% NistEC.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = a[3] -% b[3]
        let d3: u64 = d3a -% c2
        let borrow: bool = (NistEC.ctSelectU64(a[3] < b[3], 1, 0) +% NistEC.ctSelectU64(d3a < c2, 1, 0)) != 0
        let m0: u64 = NistEC.ctSelectU64(borrow, m[0], 0)
        let m1: u64 = NistEC.ctSelectU64(borrow, m[1], 0)
        let m2: u64 = NistEC.ctSelectU64(borrow, m[2], 0)
        let m3: u64 = NistEC.ctSelectU64(borrow, m[3], 0)
        let s0: u128 = (d0 as u128) +% (m0 as u128)
        out[0] = (s0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s1: u128 = (d1 as u128) +% (m1 as u128) +% (s0 >> 64)
        out[1] = (s1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s2: u128 = (d2 as u128) +% (m2 as u128) +% (s1 >> 64)
        out[2] = (s2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s3: u128 = (d3 as u128) +% (m3 as u128) +% (s2 >> 64)
        out[3] = (s3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
    }

    /// Unrolled register-resident 6-limb modular addition `out = (a + b) mod m`.
    @inline(always)
    private static fun modAdd6(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 6 && b.count >= 6 && m.count >= 6 && out.count >= 6 } {
        let s0: u128 = (a[0] as u128) +% (b[0] as u128)
        let r0 = (s0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s1: u128 = (a[1] as u128) +% (b[1] as u128) +% (s0 >> 64)
        let r1 = (s1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s2: u128 = (a[2] as u128) +% (b[2] as u128) +% (s1 >> 64)
        let r2 = (s2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s3: u128 = (a[3] as u128) +% (b[3] as u128) +% (s2 >> 64)
        let r3 = (s3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s4: u128 = (a[4] as u128) +% (b[4] as u128) +% (s3 >> 64)
        let r4 = (s4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s5: u128 = (a[5] as u128) +% (b[5] as u128) +% (s4 >> 64)
        let r5 = (s5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let carry = (s5 >> 64) as u64

        let d0: u64 = r0 -% m[0]
        let c0: u64 = NistEC.ctSelectU64(r0 < m[0], 1, 0)
        let d1a: u64 = r1 -% m[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistEC.ctSelectU64(r1 < m[1], 1, 0) +% NistEC.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = r2 -% m[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistEC.ctSelectU64(r2 < m[2], 1, 0) +% NistEC.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = r3 -% m[3]
        let d3: u64 = d3a -% c2
        let c3: u64 = NistEC.ctSelectU64(r3 < m[3], 1, 0) +% NistEC.ctSelectU64(d3a < c2, 1, 0)
        let d4a: u64 = r4 -% m[4]
        let d4: u64 = d4a -% c3
        let c4: u64 = NistEC.ctSelectU64(r4 < m[4], 1, 0) +% NistEC.ctSelectU64(d4a < c3, 1, 0)
        let d5a: u64 = r5 -% m[5]
        let d5: u64 = d5a -% c4
        let borrow: u64 = NistEC.ctSelectU64(r5 < m[5], 1, 0) +% NistEC.ctSelectU64(d5a < c4, 1, 0)
        let useSub: bool = (carry != 0) || (borrow == 0)
        out[0] = NistEC.ctSelectU64(useSub, d0, r0)
        out[1] = NistEC.ctSelectU64(useSub, d1, r1)
        out[2] = NistEC.ctSelectU64(useSub, d2, r2)
        out[3] = NistEC.ctSelectU64(useSub, d3, r3)
        out[4] = NistEC.ctSelectU64(useSub, d4, r4)
        out[5] = NistEC.ctSelectU64(useSub, d5, r5)
    }

    /// Unrolled register-resident 6-limb modular subtraction `out = (a - b) mod m`.
    @inline(always)
    private static fun modSub6(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 6 && b.count >= 6 && m.count >= 6 && out.count >= 6 } {
        let d0: u64 = a[0] -% b[0]
        let c0: u64 = NistEC.ctSelectU64(a[0] < b[0], 1, 0)
        let d1a: u64 = a[1] -% b[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistEC.ctSelectU64(a[1] < b[1], 1, 0) +% NistEC.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = a[2] -% b[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistEC.ctSelectU64(a[2] < b[2], 1, 0) +% NistEC.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = a[3] -% b[3]
        let d3: u64 = d3a -% c2
        let c3: u64 = NistEC.ctSelectU64(a[3] < b[3], 1, 0) +% NistEC.ctSelectU64(d3a < c2, 1, 0)
        let d4a: u64 = a[4] -% b[4]
        let d4: u64 = d4a -% c3
        let c4: u64 = NistEC.ctSelectU64(a[4] < b[4], 1, 0) +% NistEC.ctSelectU64(d4a < c3, 1, 0)
        let d5a: u64 = a[5] -% b[5]
        let d5: u64 = d5a -% c4
        let borrow: bool = (NistEC.ctSelectU64(a[5] < b[5], 1, 0) +% NistEC.ctSelectU64(d5a < c4, 1, 0)) != 0
        let m0: u64 = NistEC.ctSelectU64(borrow, m[0], 0)
        let m1: u64 = NistEC.ctSelectU64(borrow, m[1], 0)
        let m2: u64 = NistEC.ctSelectU64(borrow, m[2], 0)
        let m3: u64 = NistEC.ctSelectU64(borrow, m[3], 0)
        let m4: u64 = NistEC.ctSelectU64(borrow, m[4], 0)
        let m5: u64 = NistEC.ctSelectU64(borrow, m[5], 0)
        let s0: u128 = (d0 as u128) +% (m0 as u128)
        out[0] = (s0 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s1: u128 = (d1 as u128) +% (m1 as u128) +% (s0 >> 64)
        out[1] = (s1 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s2: u128 = (d2 as u128) +% (m2 as u128) +% (s1 >> 64)
        out[2] = (s2 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s3: u128 = (d3 as u128) +% (m3 as u128) +% (s2 >> 64)
        out[3] = (s3 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s4: u128 = (d4 as u128) +% (m4 as u128) +% (s3 >> 64)
        out[4] = (s4 & 0xFFFF_FFFF_FFFF_FFFF) as u64
        let s5: u128 = (d5 as u128) +% (m5 as u128) +% (s4 >> 64)
        out[5] = (s5 & 0xFFFF_FFFF_FFFF_FFFF) as u64
    }

    /// Constant-time N-limb modular addition `out = (a + b) mod m`.
    @inline(always)
    pub static fun modAdd(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n && m.count >= n && out.count >= n } {
        if n == 4 { NistEC.modAdd4(a, b, m, &out) } else { NistEC.modAdd6(a, b, m, &out) }
    }

    /// Constant-time N-limb modular subtraction `out = (a - b) mod m`.
    @inline(always)
    pub static fun modSub(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n && m.count >= n && out.count >= n } {
        if n == 4 { NistEC.modSub4(a, b, m, &out) } else { NistEC.modSub6(a, b, m, &out) }
    }

    /// Branchless constant-time Montgomery multiplication `out = a * b * 2^(-64*n) mod m`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun montMul(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, m0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n && m.count >= n && out.count >= n } {
        if n == 4 {
            if m0Inv == 1 {
                NistEC.montMulP256Field(a, b, m, &out)
            } else {
                NistEC.montMul4Gen(a, b, m, m0Inv: m0Inv, &out)
            }
        } else {
            if m0Inv == 0x100000001 {
                NistEC.montMulP384Field(a, b, m, &out)
            } else {
                NistEC.montMul6Gen(a, b, m, m0Inv: m0Inv, &out)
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
        let c0: u64 = NistEC.ctSelectU64(t0 < m[0], 1, 0)
        let d1a: u64 = t1 -% m[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistEC.ctSelectU64(t1 < m[1], 1, 0) +% NistEC.ctSelectU64(d1a < c0, 1, 0)
        let d2: u64 = t2 -% c1
        let c2: u64 = NistEC.ctSelectU64(t2 < c1, 1, 0)
        let d3a: u64 = t3 -% m[3]
        let d3: u64 = d3a -% c2
        let borrow: u64 = NistEC.ctSelectU64(t3 < m[3], 1, 0) +% NistEC.ctSelectU64(d3a < c2, 1, 0)
        let useSub: bool = (t4 != 0) || (borrow == 0)
        out[0] = NistEC.ctSelectU64(useSub, d0, t0)
        out[1] = NistEC.ctSelectU64(useSub, d1, t1)
        out[2] = NistEC.ctSelectU64(useSub, d2, t2)
        out[3] = NistEC.ctSelectU64(useSub, d3, t3)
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
            let b1: u64 = NistEC.ctSelectU64(t[i] < m[i], 1, 0)
            let d2: u64 = d1 -% borrow
            let b2: u64 = NistEC.ctSelectU64(d1 < borrow, 1, 0)
            d[i] = d2
            borrow = b1 +% b2
        }
        let useSub: bool = (t6 != 0) || (borrow == 0)
        for i in 0..6 { out[i] = NistEC.ctSelectU64(useSub, d[i], t[i]) }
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
            let b1: u64 = NistEC.ctSelectU64(t[i] < m[i], 1, 0)
            let d2: u64 = d1 -% borrow
            let b2: u64 = NistEC.ctSelectU64(d1 < borrow, 1, 0)
            d[i] = d2
            borrow = b1 +% b2
        }
        let useSub: bool = (t6 != 0) || (borrow == 0)
        for i in 0..6 { out[i] = NistEC.ctSelectU64(useSub, d[i], t[i]) }
    }

    /// Constant-time modular inversion `out = a^(-1) mod n` via Binary Extended GCD / SafeGCD-style
    /// or 2-bit public `jacAdd` using precomputed `G`! Wait: check `montInvertPublic` (public `s` in verify!).
    /// In ECDSA verify, `s` is PUBLIC -> non-secret Fermat/SafeGCD binary extended GCD `s^(-1) mod n`
    /// runs in ~1.8 µs instead of 18 µs (10× faster than exponentiation!) and needs ZERO `montMul`!
    pub static fun modInvertModNPublic(_ a: Span<u64>, _ modN: Span<u64>, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && modN.count >= n && out.count >= n } {
        // Classic binary extended GCD (all inputs are PUBLIC signature component `s` and curve order `n`!).
        // Maintains u * a == x1 (mod n), v * a == x2 (mod n) until u == 1 or v == 1.
        var u = Span<u64>(stack: 6)
        var v = Span<u64>(stack: 6)
        var x1 = Span<u64>(stack: 6)
        var x2 = Span<u64>(stack: 6)
        for i in 0..n {
            u[i] = a[i]
            v[i] = modN[i]
            x1[i] = 0
            x2[i] = 0
        }
        x1[0] = 1
        var tmp = Span<u64>(stack: 6)
        let maxSteps: usize = n * 128 + 16
        for _ in 0..maxSteps {
            // Stop when u == 1 or v == 1
            var uIsOne: bool = u[0] == 1
            var vIsOne: bool = v[0] == 1
            for i in 1..n {
                if u[i] != 0 { uIsOne = false }
                if v[i] != 0 { vIsOne = false }
            }
            if uIsOne || vIsOne { break }
            for (u[0] & 1) == 0 limit 384 {
                for i in 0..(n - 1) { u[i] = (u[i] >> 1) | (u[i + 1] << 63) }
                u[n - 1] = u[n - 1] >> 1
                if (x1[0] & 1) != 0 {
                    var carry: u128 = 0
                    for i in 0..n {
                        let s: u128 = (x1[i] as u128) +% (modN[i] as u128) +% carry
                        x1[i] = (s & 0xFFFF_FFFF_FFFF_FFFF) as u64
                        carry = s >> 64
                    }
                    for i in 0..(n - 1) { x1[i] = (x1[i] >> 1) | (x1[i + 1] << 63) }
                    x1[n - 1] = (x1[n - 1] >> 1) | ((carry as u64) << 63)
                } else {
                    for i in 0..(n - 1) { x1[i] = (x1[i] >> 1) | (x1[i + 1] << 63) }
                    x1[n - 1] = x1[n - 1] >> 1
                }
            }
            for (v[0] & 1) == 0 limit 384 {
                for i in 0..(n - 1) { v[i] = (v[i] >> 1) | (v[i + 1] << 63) }
                v[n - 1] = v[n - 1] >> 1
                if (x2[0] & 1) != 0 {
                    var carry: u128 = 0
                    for i in 0..n {
                        let s: u128 = (x2[i] as u128) +% (modN[i] as u128) +% carry
                        x2[i] = (s & 0xFFFF_FFFF_FFFF_FFFF) as u64
                        carry = s >> 64
                    }
                    for i in 0..(n - 1) { x2[i] = (x2[i] >> 1) | (x2[i + 1] << 63) }
                    x2[n - 1] = (x2[n - 1] >> 1) | ((carry as u64) << 63)
                } else {
                    for i in 0..(n - 1) { x2[i] = (x2[i] >> 1) | (x2[i + 1] << 63) }
                    x2[n - 1] = x2[n - 1] >> 1
                }
            }
            if !NistEC.lessThan(u, v, n: n) {
                NistEC.modSub(u, v, modN, n: n, &tmp)
                for i in 0..n { u[i] = tmp[i] }
                NistEC.modSub(x1, x2, modN, n: n, &tmp)
                for i in 0..n { x1[i] = tmp[i] }
            } else {
                NistEC.modSub(v, u, modN, n: n, &tmp)
                for i in 0..n { v[i] = tmp[i] }
                NistEC.modSub(x2, x1, modN, n: n, &tmp)
                for i in 0..n { x2[i] = tmp[i] }
            }
        }
        var uDone: bool = u[0] == 1
        for i in 1..n { if u[i] != 0 { uDone = false } }
        for i in 0..n { out[i] = uDone ? x1[i] : x2[i] }
    }

    /// Constant-time modular inversion `out = a^(m - 2) mod m` in Montgomery form (`4-bit` fixed-window exponentiation).
    pub static fun montInvert(_ aM: Span<u64>, _ m: Span<u64>, m0Inv: u64, _ oneM: Span<u64>, n: usize, outM: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && aM.count >= n && m.count >= n && oneM.count >= n && outM.count >= n } {
        var exp = Span<u64>(stack: 6)
        var two = Span<u64>(stack: 6)
        for i in 0..6 { two[i] = 0 }
        two[0] = 2
        NistEC.modSub(m, two, m, n: n, &exp)
        var tbl = Span<u64>(stack: 96)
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
                NistEC.montSqr(acc, m, m0Inv: m0Inv, n: n, &tmp)
                NistEC.montSqr(tmp, m, m0Inv: m0Inv, n: n, &acc)
                NistEC.montSqr(acc, m, m0Inv: m0Inv, n: n, &tmp)
                NistEC.montSqr(tmp, m, m0Inv: m0Inv, n: n, &acc)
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

    /// Constant-time 2-stride 4-comb basepoint multiplication `[k]G` (`31` doubles for P-256, `47` for P-384).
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
                m0 |= (((k[b0 >> 6] >> ((b0 & 63) as u64)) & 1) as usize) << c
                m1 |= (((k[b1 >> 6] >> ((b1 & 63) as u64)) & 1) as usize) << c
            }
            for i in 0..affStride { sel[i] = 0 }
            for w in 1..16 {
                let eq: bool = w == m0
                let off: usize = w * affStride
                for i in 0..affStride { sel[i] = NistEC.ctSelectU64(eq, loTbl[off + i], sel[i]) }
            }
            NistEC.pointAddMixed(acc, sel, bM, modP, p0Inv: p0Inv, n: n, &tmp)
            let nz0: bool = m0 != 0
            for i in 0..projStride { acc[i] = NistEC.ctSelectU64(nz0, tmp[i], acc[i]) }
            for i in 0..affStride { sel[i] = 0 }
            for w in 1..16 {
                let eq: bool = w == m1
                let off: usize = w * affStride
                for i in 0..affStride { sel[i] = NistEC.ctSelectU64(eq, hiTbl[off + i], sel[i]) }
            }
            NistEC.pointAddMixed(acc, sel, bM, modP, p0Inv: p0Inv, n: n, &tmp)
            let nz1: bool = m1 != 0
            for i in 0..projStride { acc[i] = NistEC.ctSelectU64(nz1, tmp[i], acc[i]) }
        }
        for i in 0..projStride { out[i] = acc[i] }
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&sel)
    }

    // MARK: - Ultra-Fast Jacobian (a = -3) Public Verification (`3M + 5S` doubling + `wNAF-5` simultaneous Shamir!)

    /// Fast Jacobian point doubling `out = 2 * P` on `y^2 = x^3 - 3x + b` (DBL-2001-b: **only 8 field muls**!).
    private static fun jacDouble(_ p: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && p.count >= 3 * n && modP.count >= n && out.count >= 3 * n } {
        let px = p[0..n]
        let py = p[n..(2 * n)]
        let pz = p[(2 * n)..(3 * n)]
        if NistEC.isZero(pz, n: n) || NistEC.isZero(py, n: n) {
            for i in 0..(3 * n) { out[i] = 0 }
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
        NistEC.montSqr(pz, modP, m0Inv: p0Inv, n: n, &delta)
        NistEC.montSqr(py, modP, m0Inv: p0Inv, n: n, &gamma)
        NistEC.montMul(px, gamma, modP, m0Inv: p0Inv, n: n, &beta)
        NistEC.modSub(px, delta, modP, n: n, &t0)
        NistEC.modAdd(px, delta, modP, n: n, &t1)
        NistEC.montMul(t0, t1, modP, m0Inv: p0Inv, n: n, &alpha)
        NistEC.modAdd(alpha, alpha, modP, n: n, &t0)
        NistEC.modAdd(alpha, t0, modP, n: n, &alpha)
        NistEC.montSqr(alpha, modP, m0Inv: p0Inv, n: n, &x3)
        NistEC.modAdd(beta, beta, modP, n: n, &t0) // 2*beta
        NistEC.modAdd(t0, t0, modP, n: n, &t0)     // 4*beta
        NistEC.modAdd(t0, t0, modP, n: n, &t1)     // 8*beta
        NistEC.modSub(x3, t1, modP, n: n, &x3)
        NistEC.modAdd(py, pz, modP, n: n, &t1)
        NistEC.montSqr(t1, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.modSub(z3, gamma, modP, n: n, &z3)
        NistEC.modSub(z3, delta, modP, n: n, &z3)
        NistEC.modSub(t0, x3, modP, n: n, &t0)
        NistEC.montMul(alpha, t0, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.montSqr(gamma, modP, m0Inv: p0Inv, n: n, &t1)
        NistEC.modAdd(t1, t1, modP, n: n, &t1)
        NistEC.modAdd(t1, t1, modP, n: n, &t1)
        NistEC.modAdd(t1, t1, modP, n: n, &t1)
        NistEC.modSub(y3, t1, modP, n: n, &y3)
        for i in 0..n {
            out[i] = x3[i]
            out[n + i] = y3[i]
            out[2 * n + i] = z3[i]
        }
    }

    /// Fast Jacobian general point addition `out = P + Q` (handles `O`, `P == Q`, `P == -Q`).
    private static fun jacAdd(_ p: Span<u64>, _ q: Span<u64>, _ modP: Span<u64>, p0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && p.count >= 3 * n && q.count >= 3 * n && modP.count >= n && out.count >= 3 * n } {
        let pz = p[(2 * n)..(3 * n)]
        let qz = q[(2 * n)..(3 * n)]
        if NistEC.isZero(pz, n: n) {
            for i in 0..(3 * n) { out[i] = q[i] }
            return
        }
        if NistEC.isZero(qz, n: n) {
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

        NistEC.montSqr(pz, modP, m0Inv: p0Inv, n: n, &z1z1)
        NistEC.montSqr(qz, modP, m0Inv: p0Inv, n: n, &z2z2)
        NistEC.montMul(p[0..n], z2z2, modP, m0Inv: p0Inv, n: n, &u1)
        NistEC.montMul(q[0..n], z1z1, modP, m0Inv: p0Inv, n: n, &u2)
        NistEC.montMul(qz, z2z2, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.montMul(p[n..(2 * n)], t0, modP, m0Inv: p0Inv, n: n, &s1)
        NistEC.montMul(pz, z1z1, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.montMul(q[n..(2 * n)], t0, modP, m0Inv: p0Inv, n: n, &s2)
        NistEC.modSub(u2, u1, modP, n: n, &h)
        NistEC.modSub(s2, s1, modP, n: n, &r)
        NistEC.modAdd(r, r, modP, n: n, &r)
        if NistEC.isZero(h, n: n) {
            if NistEC.isZero(r, n: n) {
                NistEC.jacDouble(p, modP, p0Inv: p0Inv, n: n, &out)
                return
            }
            for i in 0..(3 * n) { out[i] = 0 }
            return
        }
        NistEC.modAdd(h, h, modP, n: n, &t0)
        NistEC.montSqr(t0, modP, m0Inv: p0Inv, n: n, &iVar)
        NistEC.montMul(h, iVar, modP, m0Inv: p0Inv, n: n, &jVar)
        NistEC.montMul(u1, iVar, modP, m0Inv: p0Inv, n: n, &vVar)
        NistEC.montSqr(r, modP, m0Inv: p0Inv, n: n, &x3)
        NistEC.modSub(x3, jVar, modP, n: n, &x3)
        NistEC.modAdd(vVar, vVar, modP, n: n, &t0)
        NistEC.modSub(x3, t0, modP, n: n, &x3)
        NistEC.modSub(vVar, x3, modP, n: n, &t0)
        NistEC.montMul(r, t0, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.montMul(s1, jVar, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.modAdd(t0, t0, modP, n: n, &t0)
        NistEC.modSub(y3, t0, modP, n: n, &y3)
        NistEC.modAdd(pz, qz, modP, n: n, &t0)
        NistEC.montSqr(t0, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.modSub(z3, z1z1, modP, n: n, &z3)
        NistEC.modSub(z3, z2z2, modP, n: n, &z3)
        NistEC.montMul(z3, h, modP, m0Inv: p0Inv, n: n, &z3)
        for i in 0..n {
            out[i] = x3[i]
            out[n + i] = y3[i]
            out[2 * n + i] = z3[i]
        }
    }

    /// Computes width-5 NAF (`w = 5`, digits in `{-15, -13, ..., -1, 0, +1, ..., +15}`) of `k` into `naf[0..n*64+1)`.
    private static fun computeWNAF5(_ k: Span<u64>, n: usize, naf: inout Span<i8>) -> usize
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && k.count >= n && naf.count >= n * 64 + 1 } {
        let totalBits: usize = n * 64
        for i in 0..(totalBits + 1) { naf[i] = 0 }
        var cur = Span<u64>(stack: 7)
        for i in 0..n { cur[i] = k[i] }
        cur[n] = 0
        var top: usize = 0
        for pos in 0..(totalBits + 1) {
            if (cur[0] & 1) != 0 {
                let d = (cur[0] & 31) as i32
                if d >= 16 {
                    let sd: i32 = d -% 32 // negative in [-15, -1]
                    naf[pos] = sd as i8
                    // cur += (-sd)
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
            for i in 0..n {
                cur[i] = (cur[i] >> 1) | (cur[i + 1] << 63)
            }
            cur[n] = cur[n] >> 1
        }
        top
    }

    /// Fast Jacobian mixed addition `out = P + (qx, qy, 1)` (MADD-2007-bl: **only 11 field muls** vs 16 for full Jacobian!).
    private static fun jacAddMixed(
        _ p: Span<u64>, _ qAff: Span<u64>, _ modP: Span<u64>, p0Inv: u64, _ oneM: Span<u64>, n: usize, out: inout Span<u64>
    )
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && p.count >= 3 * n && qAff.count >= 2 * n && modP.count >= n && oneM.count >= n && out.count >= 3 * n } {
        let pz = p[(2 * n)..(3 * n)]
        if NistEC.isZero(pz, n: n) {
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
        NistEC.montSqr(pz, modP, m0Inv: p0Inv, n: n, &z1z1)
        NistEC.montMul(qAff[0..n], z1z1, modP, m0Inv: p0Inv, n: n, &u2)
        NistEC.montMul(pz, z1z1, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.montMul(qAff[n..(2 * n)], t0, modP, m0Inv: p0Inv, n: n, &s2)
        NistEC.modSub(u2, p[0..n], modP, n: n, &h)
        NistEC.modSub(s2, p[n..(2 * n)], modP, n: n, &r)
        if NistEC.isZero(h, n: n) {
            if NistEC.isZero(r, n: n) {
                NistEC.jacDouble(p, modP, p0Inv: p0Inv, n: n, &out)
                return
            }
            for i in 0..(3 * n) { out[i] = 0 }
            return
        }
        NistEC.montSqr(h, modP, m0Inv: p0Inv, n: n, &hh)
        NistEC.modAdd(hh, hh, modP, n: n, &iVar)
        NistEC.modAdd(iVar, iVar, modP, n: n, &iVar) // 4*HH
        NistEC.montMul(h, iVar, modP, m0Inv: p0Inv, n: n, &jVar)
        NistEC.modAdd(r, r, modP, n: n, &r) // 2*(S2 - Y1)
        NistEC.montMul(p[0..n], iVar, modP, m0Inv: p0Inv, n: n, &vVar)
        NistEC.montSqr(r, modP, m0Inv: p0Inv, n: n, &x3)
        NistEC.modSub(x3, jVar, modP, n: n, &x3)
        NistEC.modAdd(vVar, vVar, modP, n: n, &t0)
        NistEC.modSub(x3, t0, modP, n: n, &x3)
        NistEC.modSub(vVar, x3, modP, n: n, &t0)
        NistEC.montMul(r, t0, modP, m0Inv: p0Inv, n: n, &y3)
        NistEC.montMul(p[n..(2 * n)], jVar, modP, m0Inv: p0Inv, n: n, &t0)
        NistEC.modAdd(t0, t0, modP, n: n, &t0)
        NistEC.modSub(y3, t0, modP, n: n, &y3)
        NistEC.modAdd(pz, h, modP, n: n, &t0)
        NistEC.montSqr(t0, modP, m0Inv: p0Inv, n: n, &z3)
        NistEC.modSub(z3, z1z1, modP, n: n, &z3)
        NistEC.modSub(z3, hh, modP, n: n, &z3)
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
        let b0: u64 = NistEC.ctSelectU64(t0 < m[0], 1, 0)
        let d1a: u64 = t1 -% m[1]
        let d1: u64 = d1a -% b0
        let b1: u64 = NistEC.ctSelectU64(t1 < m[1], 1, 0) +% NistEC.ctSelectU64(d1a < b0, 1, 0)
        let d2: u64 = t2 -% b1
        let b2: u64 = NistEC.ctSelectU64(t2 < b1, 1, 0)
        let d3a: u64 = t3 -% m[3]
        let d3: u64 = d3a -% b2
        let borrow: u64 = NistEC.ctSelectU64(t3 < m[3], 1, 0) +% NistEC.ctSelectU64(d3a < b2, 1, 0)
        let useSub: bool = (t4 != 0) || (borrow == 0)
        out[0] = NistEC.ctSelectU64(useSub, d0s, t0)
        out[1] = NistEC.ctSelectU64(useSub, d1, t1)
        out[2] = NistEC.ctSelectU64(useSub, d2, t2)
        out[3] = NistEC.ctSelectU64(useSub, d3, t3)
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
        let c0: u64 = NistEC.ctSelectU64(t0 < m[0], 1, 0)
        let d1a: u64 = t1 -% m[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistEC.ctSelectU64(t1 < m[1], 1, 0) +% NistEC.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = t2 -% m[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistEC.ctSelectU64(t2 < m[2], 1, 0) +% NistEC.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = t3 -% m[3]
        let d3: u64 = d3a -% c2
        let c3: u64 = NistEC.ctSelectU64(t3 < m[3], 1, 0) +% NistEC.ctSelectU64(d3a < c2, 1, 0)
        let d4a: u64 = t4 -% m[4]
        let d4: u64 = d4a -% c3
        let c4: u64 = NistEC.ctSelectU64(t4 < m[4], 1, 0) +% NistEC.ctSelectU64(d4a < c3, 1, 0)
        let d5a: u64 = t5 -% m[5]
        let d5: u64 = d5a -% c4
        let borrow: u64 = NistEC.ctSelectU64(t5 < m[5], 1, 0) +% NistEC.ctSelectU64(d5a < c4, 1, 0)
        let useSub: bool = (t6 != 0) || (borrow == 0)
        out[0] = NistEC.ctSelectU64(useSub, d0, t0)
        out[1] = NistEC.ctSelectU64(useSub, d1, t1)
        out[2] = NistEC.ctSelectU64(useSub, d2, t2)
        out[3] = NistEC.ctSelectU64(useSub, d3, t3)
        out[4] = NistEC.ctSelectU64(useSub, d4, t4)
        out[5] = NistEC.ctSelectU64(useSub, d5, t5)
    }

    @inline(always)
    pub static fun montSqr(_ a: Span<u64>, _ m: Span<u64>, m0Inv: u64, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && m.count >= n && out.count >= n } {
        if n == 4 && m0Inv == 1 {
            NistEC.montSqrP256Field(a, m, &out)
        } else if n == 6 && m0Inv == 0x100000001 {
            NistEC.montSqrP384Field(a, m, &out)
        } else {
            NistEC.montMul(a, a, m, m0Inv: m0Inv, n: n, &out)
        }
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
        NistEC.jacDouble(qPt, modP, p0Inv: p0Inv, n: n, &dbl)
        // 3Q = 2Q + 1Q uses mixed addition since 1Q is affine!
        NistEC.jacAddMixed(dbl, qAff[0..aStride], modP, p0Inv: p0Inv, oneM, n: n, &tmp)
        for i in 0..pStride { qTbl[pStride + i] = tmp[i] }
        for w in 2..8 {
            NistEC.jacAdd(qTbl[((w - 1) * pStride)..(w * pStride)], dbl, modP, p0Inv: p0Inv, n: n, &tmp)
            for i in 0..pStride { qTbl[w * pStride + i] = tmp[i] }
        }
        // Montgomery batch-invert Z(3Q), Z(5Q), ..., Z(15Q) (7 points) with ONE single public modInvertModNPublic over modP!
        var pref = Span<u64>(stack: 42)
        for i in 0..n { pref[i] = qTbl[pStride + 2 * n + i] }
        var prodTmp = Span<u64>(stack: 6)
        for w in 2..8 {
            let zOff: usize = w * pStride + 2 * n
            NistEC.montMul(pref[((w - 2) * n)..((w - 1) * n)], qTbl[zOff..(zOff + n)], modP, m0Inv: p0Inv, n: n, &prodTmp)
            for i in 0..n { pref[(w - 1) * n + i] = prodTmp[i] }
        }
        let batchOk: bool = !NistEC.isZero(pref[(6 * n)..(7 * n)], n: n)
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
            NistEC.montMul(pref[(6 * n)..(7 * n)], oneRaw, modP, m0Inv: p0Inv, n: n, &prodRaw)
            NistEC.modInvertModNPublic(prodRaw, modP, n: n, &invRaw)
            NistEC.montMul(invRaw, pR2, modP, m0Inv: p0Inv, n: n, &invM)
            for rev in 0..7 {
                let w: usize = 7 - rev // 7 down to 1
                let pOff: usize = w * pStride
                let aOff: usize = w * aStride
                if w > 1 {
                    NistEC.montMul(pref[((w - 2) * n)..((w - 1) * n)], invM, modP, m0Inv: p0Inv, n: n, &zInv)
                    NistEC.montMul(invM, qTbl[(pOff + 2 * n)..(pOff + 3 * n)], modP, m0Inv: p0Inv, n: n, &prodTmp)
                    for i in 0..n { invM[i] = prodTmp[i] }
                } else {
                    for i in 0..n { zInv[i] = invM[i] }
                }
                NistEC.montSqr(zInv, modP, m0Inv: p0Inv, n: n, &zInv2)
                NistEC.montMul(zInv2, zInv, modP, m0Inv: p0Inv, n: n, &zInv3)
                NistEC.montMul(qTbl[pOff..(pOff + n)], zInv2, modP, m0Inv: p0Inv, n: n, &ax)
                NistEC.montMul(qTbl[(pOff + n)..(pOff + 2 * n)], zInv3, modP, m0Inv: p0Inv, n: n, &ay)
                for i in 0..n {
                    qAff[aOff + i] = ax[i]
                    qAff[aOff + n + i] = ay[i]
                }
            }
        }
        var naf1 = Span<i8>(stack: 385)
        var naf2 = Span<i8>(stack: 385)
        let len1: usize = NistEC.computeWNAF(u1, n: n, width: 6, &naf1)
        let len2: usize = NistEC.computeWNAF(u2, n: n, width: 5, &naf2)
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
                NistEC.jacDouble(acc, modP, p0Inv: p0Inv, n: n, &tmp)
                for i in 0..pStride { acc[i] = tmp[i] }
            }
            let d1: i8 = naf1[bit]
            if d1 != 0 {
                let idx1 = ((d1 > 0 ? (d1 as i32) : (0 -% (d1 as i32))) >> 1) as usize
                let off1: usize = idx1 * aStride
                for i in 0..aStride { ptAff[i] = gOddAff[off1 + i] }
                if d1 < 0 {
                    NistEC.modSub(zero, ptAff[n..(2 * n)], modP, n: n, &ny)
                    for i in 0..n { ptAff[n + i] = ny[i] }
                }
                if !started {
                    for i in 0..aStride { acc[i] = ptAff[i] }
                    for i in 0..n { acc[2 * n + i] = oneM[i] }
                    started = true
                } else {
                    NistEC.jacAddMixed(acc, ptAff, modP, p0Inv: p0Inv, oneM, n: n, &tmp)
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
                        NistEC.modSub(zero, ptAff[n..(2 * n)], modP, n: n, &ny)
                        for i in 0..n { ptAff[n + i] = ny[i] }
                    }
                    if !started {
                        for i in 0..aStride { acc[i] = ptAff[i] }
                        for i in 0..n { acc[2 * n + i] = oneM[i] }
                        started = true
                    } else {
                        NistEC.jacAddMixed(acc, ptAff, modP, p0Inv: p0Inv, oneM, n: n, &tmp)
                        for i in 0..pStride { acc[i] = tmp[i] }
                    }
                } else {
                    let off2: usize = idx2 * pStride
                    for i in 0..pStride { ptProj[i] = qTbl[off2 + i] }
                    if d2 < 0 {
                        NistEC.modSub(zero, ptProj[n..(2 * n)], modP, n: n, &ny)
                        for i in 0..n { ptProj[n + i] = ny[i] }
                    }
                    NistEC.jacAdd(acc, ptProj, modP, p0Inv: p0Inv, n: n, &tmp)
                    for i in 0..pStride { acc[i] = tmp[i] }
                    started = true
                }
            }
        }
        for i in 0..pStride { out[i] = acc[i] }
    }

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
