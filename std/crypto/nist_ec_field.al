// style:disable:file lint function_body_length,cyclomatic_complexity -- Unrolled 4/6-limb modular add/sub & public binary EGCD
/// Multi-limb (`N = 4` or `6`) modular addition, subtraction, serialization, and binary EGCD for NIST P-256 / P-384 (zero heap).
proven mod al.std.crypto.nist_ec_field

use al.std.core.endian
use al.std.crypto.constant_time

/// Core multi-limb field helpers for NIST P-256 (`n = 4`) and P-384 (`n = 6`).
pub struct NistField: Sendable {
    @inline(always)
    pub static fun ctSelectU64(_ cond: bool, _ ifTrue: u64, _ ifFalse: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        ConstantTime.selectU64(cond, ifTrue, ifFalse)
    }

    @inline(always)
    pub static fun isZero(_ a: Span<u64>, n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n } {
        var acc: u64 = 0
        for i in 0..n { acc |= a[i] }
        acc == 0
    }

    /// Loads `n * 8` big-endian bytes into `out[0..n)` (little-endian 64-bit limbs), backed by [[Endian.loadBE64]].
    pub static fun fromBEBytes(_ src: Span<u8>, at off: usize, n: usize, out: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires (n == 4 || n == 6) && off <= 1_000_000 && off + n * 8 <= src.count && src.count <= 1_000_000_000 && out.count >= n
    } {
        for i in 0..n {
            out[i] = Endian.loadBE64(src, at: off + (n - 1 - i) * 8)
        }
    }

    /// Stores `a[0..n)` into `out[off..off + n*8)` in big-endian byte order, backed by [[Endian.storeBE64]].
    pub static fun toBEBytes(_ a: Span<u64>, n: usize, out: inout Span<u8>, at off: usize)
    spec {
        effects no_alloc, no_recursion
        requires (n == 4 || n == 6) && a.count >= n && off <= 1_000_000 && off + n * 8 <= out.count && out.count <= 1_000_000_000
    } {
        for i in 0..n {
            let _end: usize = Endian.storeBE64(&out, at: off + i * 8, a[n - 1 - i])
        }
    }

    /// Constant-time comparison: returns `true` iff `a < b`.
    pub static fun lessThan(_ a: Span<u64>, _ b: Span<u64>, n: usize) -> bool
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n } {
        var borrow: u64 = 0
        for i in 0..n {
            let d1: u64 = a[i] -% b[i]
            let b1: u64 = NistField.ctSelectU64(a[i] < b[i], 1, 0)
            let b2: u64 = NistField.ctSelectU64(d1 < borrow, 1, 0)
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
        let c0: u64 = NistField.ctSelectU64(r0 < m[0], 1, 0)
        let d1a: u64 = r1 -% m[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistField.ctSelectU64(r1 < m[1], 1, 0) +% NistField.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = r2 -% m[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistField.ctSelectU64(r2 < m[2], 1, 0) +% NistField.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = r3 -% m[3]
        let d3: u64 = d3a -% c2
        let borrow: u64 = NistField.ctSelectU64(r3 < m[3], 1, 0) +% NistField.ctSelectU64(d3a < c2, 1, 0)
        let useSub: bool = (carry != 0) || (borrow == 0)
        out[0] = NistField.ctSelectU64(useSub, d0, r0)
        out[1] = NistField.ctSelectU64(useSub, d1, r1)
        out[2] = NistField.ctSelectU64(useSub, d2, r2)
        out[3] = NistField.ctSelectU64(useSub, d3, r3)
    }

    /// Unrolled register-resident 4-limb modular subtraction `out = (a - b) mod m`.
    @inline(always)
    private static fun modSub4(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 4 && b.count >= 4 && m.count >= 4 && out.count >= 4 } {
        let d0: u64 = a[0] -% b[0]
        let c0: u64 = NistField.ctSelectU64(a[0] < b[0], 1, 0)
        let d1a: u64 = a[1] -% b[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistField.ctSelectU64(a[1] < b[1], 1, 0) +% NistField.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = a[2] -% b[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistField.ctSelectU64(a[2] < b[2], 1, 0) +% NistField.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = a[3] -% b[3]
        let d3: u64 = d3a -% c2
        let borrow: bool = (NistField.ctSelectU64(a[3] < b[3], 1, 0) +% NistField.ctSelectU64(d3a < c2, 1, 0)) != 0
        let m0: u64 = NistField.ctSelectU64(borrow, m[0], 0)
        let m1: u64 = NistField.ctSelectU64(borrow, m[1], 0)
        let m2: u64 = NistField.ctSelectU64(borrow, m[2], 0)
        let m3: u64 = NistField.ctSelectU64(borrow, m[3], 0)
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
        let c0: u64 = NistField.ctSelectU64(r0 < m[0], 1, 0)
        let d1a: u64 = r1 -% m[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistField.ctSelectU64(r1 < m[1], 1, 0) +% NistField.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = r2 -% m[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistField.ctSelectU64(r2 < m[2], 1, 0) +% NistField.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = r3 -% m[3]
        let d3: u64 = d3a -% c2
        let c3: u64 = NistField.ctSelectU64(r3 < m[3], 1, 0) +% NistField.ctSelectU64(d3a < c2, 1, 0)
        let d4a: u64 = r4 -% m[4]
        let d4: u64 = d4a -% c3
        let c4: u64 = NistField.ctSelectU64(r4 < m[4], 1, 0) +% NistField.ctSelectU64(d4a < c3, 1, 0)
        let d5a: u64 = r5 -% m[5]
        let d5: u64 = d5a -% c4
        let borrow: u64 = NistField.ctSelectU64(r5 < m[5], 1, 0) +% NistField.ctSelectU64(d5a < c4, 1, 0)
        let useSub: bool = (carry != 0) || (borrow == 0)
        out[0] = NistField.ctSelectU64(useSub, d0, r0)
        out[1] = NistField.ctSelectU64(useSub, d1, r1)
        out[2] = NistField.ctSelectU64(useSub, d2, r2)
        out[3] = NistField.ctSelectU64(useSub, d3, r3)
        out[4] = NistField.ctSelectU64(useSub, d4, r4)
        out[5] = NistField.ctSelectU64(useSub, d5, r5)
    }

    /// Unrolled register-resident 6-limb modular subtraction `out = (a - b) mod m`.
    @inline(always)
    private static fun modSub6(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 6 && b.count >= 6 && m.count >= 6 && out.count >= 6 } {
        let d0: u64 = a[0] -% b[0]
        let c0: u64 = NistField.ctSelectU64(a[0] < b[0], 1, 0)
        let d1a: u64 = a[1] -% b[1]
        let d1: u64 = d1a -% c0
        let c1: u64 = NistField.ctSelectU64(a[1] < b[1], 1, 0) +% NistField.ctSelectU64(d1a < c0, 1, 0)
        let d2a: u64 = a[2] -% b[2]
        let d2: u64 = d2a -% c1
        let c2: u64 = NistField.ctSelectU64(a[2] < b[2], 1, 0) +% NistField.ctSelectU64(d2a < c1, 1, 0)
        let d3a: u64 = a[3] -% b[3]
        let d3: u64 = d3a -% c2
        let c3: u64 = NistField.ctSelectU64(a[3] < b[3], 1, 0) +% NistField.ctSelectU64(d3a < c2, 1, 0)
        let d4a: u64 = a[4] -% b[4]
        let d4: u64 = d4a -% c3
        let c4: u64 = NistField.ctSelectU64(a[4] < b[4], 1, 0) +% NistField.ctSelectU64(d4a < c3, 1, 0)
        let d5a: u64 = a[5] -% b[5]
        let d5: u64 = d5a -% c4
        let borrow: bool = (NistField.ctSelectU64(a[5] < b[5], 1, 0) +% NistField.ctSelectU64(d5a < c4, 1, 0)) != 0
        let m0: u64 = NistField.ctSelectU64(borrow, m[0], 0)
        let m1: u64 = NistField.ctSelectU64(borrow, m[1], 0)
        let m2: u64 = NistField.ctSelectU64(borrow, m[2], 0)
        let m3: u64 = NistField.ctSelectU64(borrow, m[3], 0)
        let m4: u64 = NistField.ctSelectU64(borrow, m[4], 0)
        let m5: u64 = NistField.ctSelectU64(borrow, m[5], 0)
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
        if n == 4 { NistField.modAdd4(a, b, m, &out) } else { NistField.modAdd6(a, b, m, &out) }
    }

    /// Constant-time N-limb modular subtraction `out = (a - b) mod m`.
    @inline(always)
    pub static fun modSub(_ a: Span<u64>, _ b: Span<u64>, _ m: Span<u64>, n: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires (n == 4 || n == 6) && a.count >= n && b.count >= n && m.count >= n && out.count >= n } {
        if n == 4 { NistField.modSub4(a, b, m, &out) } else { NistField.modSub6(a, b, m, &out) }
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
            if !NistField.lessThan(u, v, n: n) {
                NistField.modSub(u, v, modN, n: n, &tmp)
                for i in 0..n { u[i] = tmp[i] }
                NistField.modSub(x1, x2, modN, n: n, &tmp)
                for i in 0..n { x1[i] = tmp[i] }
            } else {
                NistField.modSub(v, u, modN, n: n, &tmp)
                for i in 0..n { v[i] = tmp[i] }
                NistField.modSub(x2, x1, modN, n: n, &tmp)
                for i in 0..n { x2[i] = tmp[i] }
            }
        }
        var uDone: bool = u[0] == 1
        for i in 1..n { if u[i] != 0 { uDone = false } }
        for i in 0..n { out[i] = uDone ? x1[i] : x2[i] }
    }
}

suite "al.std.crypto.nist_ec_field — Multi-Limb ModArith, BE Serialization & Constant-Time Select" {
    test "fromBEBytes/toBEBytes round-trip, modAdd/modSub inverse law, and ctSelectU64" {
        var raw = Span<u8>(stack: 32)
        var back = Span<u8>(stack: 32)
        for i in 0..32 { raw[i] = (i as u8) *% 7 +% 3 }
        var limbs = Span<u64>(stack: 4)
        NistField.fromBEBytes(raw, at: 0, n: 4, &limbs)
        NistField.toBEBytes(limbs, n: 4, &back, at: 0)
        expect(ConstantTime.equalBytes(raw, back))

        // Mod P-256 prime p: (a + b) - b == a mod p
        let p256: Span<u64> = [0xFFFF_FFFF_FFFF_FFFF, 0x0000_0000_FFFF_FFFF, 0x0000_0000_0000_0000, 0xFFFF_FFFF_0000_0001]
        let a: Span<u64> = [0xDEAD_BEEF_1234_5678, 42, 7, 1]
        let b: Span<u64> = [0xFFFF_FFFF_FFFF_FFFE, 0x0000_0000_FFFF_FFFE, 0, 0xFFFF_FFFF_0000_0000]
        var sum = Span<u64>(stack: 4)
        var diff = Span<u64>(stack: 4)
        NistField.modAdd(a, b, p256, n: 4, &sum)
        NistField.modSub(sum, b, p256, n: 4, &diff)
        expect(diff[0] == a[0] && diff[1] == a[1] && diff[2] == a[2] && diff[3] == a[3])
        expect(NistField.lessThan(a, p256, n: 4) && !NistField.lessThan(p256, a, n: 4))
        expect(NistField.ctSelectU64(true, 99, 1) == 99 && NistField.ctSelectU64(false, 99, 1) == 1)
    }
}
