// style:disable:file lint function_body_length,cyclomatic_complexity -- Comb/wNAF scalar multiplication & mod-L reduction
/// Constant-time Ed25519 scalar arithmetic & comb/wNAF scalar multiplication (zero heap).
proven mod al.std.crypto.ed25519_scalar

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.curve25519_field
use al.std.crypto.ed25519_curve
use al.std.crypto.ed25519_table

/// Ed25519 scalar multiplication & group-order `L` arithmetic (`no_alloc`, `no_recursion`).
pub struct Ed25519Group: Sendable {
    /// Constant-time 2-stride 4-comb basepoint multiplication `out = [scalar] * B` (ONLY 31 doubles + 64 mixed Niels adds!).
    pub static fun scalarMultBase(_ scalar: Span<u8>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires scalar.count >= 32 && out.count >= 20 } {
        var loTbl = Span<u64>(stack: 240)
        var hiTbl = Span<u64>(stack: 240)
        Ed25519Table.loadCombLo(&loTbl)
        Ed25519Table.loadCombHi(&hiTbl)
        let w0: u64 = Field25519.loadLE64(scalar, at: 0)
        let w1: u64 = Field25519.loadLE64(scalar, at: 8)
        let w2: u64 = Field25519.loadLE64(scalar, at: 16)
        let w3: u64 = Field25519.loadLE64(scalar, at: 24)
        var acc = Span<u64>(stack: 20)
        var tmp = Span<u64>(stack: 20)
        var niels = Span<u64>(stack: 15)
        Ed25519Curve.pointIdentity(&acc)
        for step in 0..32 {
            let bit = (31 - step) as u64
            if step > 0 {
                Ed25519Curve.pointDouble(acc, &tmp)
                for i in 0..20 { acc[i] = tmp[i] }
            }
            let m0 = (((w0 >> bit) & 1) | (((w1 >> bit) & 1) << 1)
                | (((w2 >> bit) & 1) << 2) | (((w3 >> bit) & 1) << 3)) as usize
            for i in 0..15 { niels[i] = loTbl[i] }
            for w in 1..16 {
                let eq: bool = w == m0
                let off: usize = w * 15
                for i in 0..15 { niels[i] = Ed25519Curve.ctSelectU64(eq, loTbl[off + i], niels[i]) }
            }
            Ed25519Curve.pointAddNiels(acc, niels, &tmp)
            let bHi: u64 = bit + 32
            let m1 = (((w0 >> bHi) & 1) | (((w1 >> bHi) & 1) << 1)
                | (((w2 >> bHi) & 1) << 2) | (((w3 >> bHi) & 1) << 3)) as usize
            for i in 0..15 { niels[i] = hiTbl[i] }
            for w in 1..16 {
                let eq: bool = w == m1
                let off: usize = w * 15
                for i in 0..15 { niels[i] = Ed25519Curve.ctSelectU64(eq, hiTbl[off + i], niels[i]) }
            }
            Ed25519Curve.pointAddNiels(tmp, niels, &acc)
        }
        for i in 0..20 { out[i] = acc[i] }
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&niels)
    }

    /// Computes width-w NAF (`w = 5` or `6`) of 32-byte LE scalar `s` into `naf[0..257)`.
    private static fun computeWNAFBytes(_ s: Span<u8>, width: usize, naf: inout Span<i8>) -> usize
    spec { effects no_alloc, no_recursion; requires s.count >= 32 && (width == 5 || width == 6) && naf.count >= 257 } {
        let mask: u64 = width == 6 ? 63 : 31
        let half: i32 = width == 6 ? 32 : 16
        let full: i32 = width == 6 ? 64 : 32
        for i in 0..257 { naf[i] = 0 }
        var cur = Span<u64>(stack: 5)
        for i in 0..4 { cur[i] = Field25519.loadLE64(s, at: i * 8) }
        cur[4] = 0
        var top: usize = 0
        for pos in 0..257 {
            if (cur[0] & 1) != 0 {
                let d = (cur[0] & mask) as i32
                if d >= half {
                    let sd: i32 = d -% full
                    naf[pos] = sd as i8
                    var carry = (0 -% sd) as u128
                    for i in 0..5 {
                        let sum: u128 = (cur[i] as u128) +% carry
                        cur[i] = (sum & 0xFFFF_FFFF_FFFF_FFFF) as u64
                        carry = sum >> 64
                    }
                } else {
                    naf[pos] = d as i8
                    cur[0] = cur[0] -% (d as u64)
                }
                top = pos + 1
            }
            for i in 0..4 { cur[i] = (cur[i] >> 1) | (cur[i + 1] << 63) }
            cur[4] = cur[4] >> 1
        }
        top
    }

    /// Ultra-fast public simultaneous `wNAF-6 (precomputed affine Niels B) + wNAF-5 (Q)` Shamir verification!
    pub static fun doubleScalarMultPublic(_ s1: Span<u8>, _ s2: Span<u8>, _ qPt: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires s1.count >= 32 && s2.count >= 32 && qPt.count >= 20 && out.count >= 20 } {
        var bOdd = Span<u64>(stack: 240) // 16 precomputed affine Niels {1B, 3B, ..., 31B} (ZERO runtime precomp!)
        Ed25519Table.loadOddBNiels(&bOdd)
        var qTbl = Span<u64>(stack: 160) // 8 odd multiples {1Q, 3Q, ..., 15Q}
        var dbl = Span<u64>(stack: 20)
        var tmp = Span<u64>(stack: 20)
        for k in 0..20 { qTbl[k] = qPt[k] }
        Ed25519Curve.pointDouble(qPt, &dbl)
        for w in 1..8 {
            Ed25519Curve.pointAdd(qTbl[((w - 1) * 20)..(w * 20)], dbl, &tmp)
            for k in 0..20 { qTbl[w * 20 + k] = tmp[k] }
        }
        var naf1 = Span<i8>(stack: 257)
        var naf2 = Span<i8>(stack: 257)
        let len1: usize = Ed25519Group.computeWNAFBytes(s1, width: 6, &naf1)
        let len2: usize = Ed25519Group.computeWNAFBytes(s2, width: 5, &naf2)
        let maxLen: usize = len1 > len2 ? len1 : len2

        var acc = Span<u64>(stack: 20)
        var pt = Span<u64>(stack: 20)
        Ed25519Curve.pointIdentity(&acc)
        var started: bool = false
        for step in 0..maxLen {
            let bit: usize = maxLen - 1 - step
            if started {
                Ed25519Curve.pointDouble(acc, &tmp)
                for k in 0..20 { acc[k] = tmp[k] }
            }
            let d1: i8 = naf1[bit]
            if d1 != 0 {
                let idx1 = ((d1 > 0 ? (d1 as i32) : (0 -% (d1 as i32))) >> 1) as usize
                let off1: usize = idx1 * 15
                if d1 > 0 {
                    Ed25519Curve.pointAddNiels(acc, bOdd[off1..(off1 + 15)], &tmp)
                } else {
                    Ed25519Curve.pointSubNiels(acc, bOdd[off1..(off1 + 15)], &tmp)
                }
                for k in 0..20 { acc[k] = tmp[k] }
                started = true
            }
            let d2: i8 = naf2[bit]
            if d2 != 0 {
                let idx2 = ((d2 > 0 ? (d2 as i32) : (0 -% (d2 as i32))) >> 1) as usize
                let off2: usize = idx2 * 20
                if d2 < 0 {
                    Ed25519Curve.pointNegate(qTbl[off2..(off2 + 20)], &pt)
                } else {
                    for k in 0..20 { pt[k] = qTbl[off2 + k] }
                }
                if !started {
                    for k in 0..20 { acc[k] = pt[k] }
                    started = true
                } else {
                    Ed25519Curve.pointAdd(acc, pt, &tmp)
                    for k in 0..20 { acc[k] = tmp[k] }
                }
            }
        }
        for k in 0..20 { out[k] = acc[k] }
    }

    /// Checks strictly canonical scalar `s < L`.
    pub static fun isCanonicalScalar(_ s: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires s.count >= 32 } {
        let l0: u64 = 0x5812631a5cf5d3ed
        let l1: u64 = 0x14def9dea2f79cd6
        let l3: u64 = 0x1000000000000000
        let w0: u64 = Field25519.loadLE64(s, at: 0)
        let w1: u64 = Field25519.loadLE64(s, at: 8)
        let w2: u64 = Field25519.loadLE64(s, at: 16)
        let w3: u64 = Field25519.loadLE64(s, at: 24)
        if w3 != l3 { return w3 < l3 }
        if w2 != 0 { return false }
        if w1 != l1 { return w1 < l1 }
        w0 < l0
    }

    /// Constant-time exact reduction of 64 LE bytes modulo group order `L`.
    pub static fun reduceScalar512(_ x64: Span<u8>, out32: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires x64.count >= 64 && out32.count >= 32 } {
        let l0: u64 = 0x5812631a5cf5d3ed
        let l1: u64 = 0x14def9dea2f79cd6
        let l3: u64 = 0x1000000000000000
        var a0: u64 = 0
        var a1: u64 = 0
        var a2: u64 = 0
        var a3: u64 = 0
        for step in 0..512 {
            let bitIdx: usize = 511 - step
            let bit = ((x64[bitIdx >> 3] >> ((bitIdx & 7) as u8)) & 1) as u64
            a3 = (a3 << 1) | (a2 >> 63)
            a2 = (a2 << 1) | (a1 >> 63)
            a1 = (a1 << 1) | (a0 >> 63)
            a0 = (a0 << 1) | bit
            let d0: u64 = a0 -% l0
            let b0: u64 = Ed25519Curve.ctSelectU64(a0 < l0, 1, 0)
            let d1a: u64 = a1 -% l1
            let b1a: u64 = Ed25519Curve.ctSelectU64(a1 < l1, 1, 0)
            let d1: u64 = d1a -% b0
            let b1: u64 = b1a +% Ed25519Curve.ctSelectU64(d1a < b0, 1, 0)
            let d2: u64 = a2 -% b1
            let b2: u64 = Ed25519Curve.ctSelectU64(a2 < b1, 1, 0)
            let d3a: u64 = a3 -% l3
            let b3a: u64 = Ed25519Curve.ctSelectU64(a3 < l3, 1, 0)
            let d3: u64 = d3a -% b2
            let borrow: bool = (b3a +% Ed25519Curve.ctSelectU64(d3a < b2, 1, 0)) != 0
            a0 = Ed25519Curve.ctSelectU64(borrow, a0, d0)
            a1 = Ed25519Curve.ctSelectU64(borrow, a1, d1)
            a2 = Ed25519Curve.ctSelectU64(borrow, a2, d2)
            a3 = Ed25519Curve.ctSelectU64(borrow, a3, d3)
        }
        Field25519.storeLE64(&out32, at: 0, a0)
        Field25519.storeLE64(&out32, at: 8, a1)
        Field25519.storeLE64(&out32, at: 16, a2)
        Field25519.storeLE64(&out32, at: 24, a3)
    }

    /// Computes canonical `out32 = (r + k * s) mod L`.
    pub static fun scalarMulAddModL(_ r32: Span<u8>, _ k32: Span<u8>, _ s32: Span<u8>, out32: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires r32.count >= 32 && k32.count >= 32 && s32.count >= 32 && out32.count >= 32 } {
        var k = Span<u64>(stack: 4)
        var s = Span<u64>(stack: 4)
        var acc = Span<u64>(stack: 8)
        for i in 0..4 {
            k[i] = Field25519.loadLE64(k32, at: i * 8)
            s[i] = Field25519.loadLE64(s32, at: i * 8)
            acc[i] = Field25519.loadLE64(r32, at: i * 8)
            acc[4 + i] = 0
        }
        for i in 0..4 {
            var carry: u128 = 0
            for j in 0..4 {
                let prod: u128 = ((k[i] as u128) *% (s[j] as u128)) +% (acc[i + j] as u128) +% carry
                acc[i + j] = (prod & 0xFFFF_FFFF_FFFF_FFFF) as u64
                carry = prod >> 64
            }
            for pos in (i + 4)..8 {
                let sum: u128 = (acc[pos] as u128) +% carry
                acc[pos] = (sum & 0xFFFF_FFFF_FFFF_FFFF) as u64
                carry = sum >> 64
            }
        }
        var prod64 = Span<u8>(stack: 64)
        for i in 0..8 { let _e: usize = Endian.storeLE64(&prod64, at: i * 8, acc[i]) }
        Ed25519Group.reduceScalar512(prod64, &out32)
        ConstantTime.wipe(&k)
        ConstantTime.wipe(&s)
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&prod64)
    }
}

suite "al.std.crypto.ed25519_scalar — Mod-L Scalar Arithmetic & Basepoint Mult" {
    test "scalarMulAddModL computes (r + k*s) mod L exactly and [0]*B == identity" {
        var r = Span<u8>(stack: 32)
        var k = Span<u8>(stack: 32)
        var s = Span<u8>(stack: 32)
        var out = Span<u8>(stack: 32)
        for i in 0..32 {
            r[i] = 0
            k[i] = 0
            s[i] = 0
        }
        r[0] = 5
        k[0] = 7
        s[0] = 11
        Ed25519Group.scalarMulAddModL(r, k, s, &out)
        expect(out[0] == 82 && out[1] == 0 && out[31] == 0)

        var zero = Span<u8>(stack: 32)
        for i in 0..32 { zero[i] = 0 }
        var pt = Span<u64>(stack: 20)
        Ed25519Group.scalarMultBase(zero, &pt)
        // Neutral element in extended coordinates has X == 0 and Y == Z (nonzero)
        var xBytes = Span<u8>(stack: 32)
        var yBytes = Span<u8>(stack: 32)
        var zBytes = Span<u8>(stack: 32)
        Field25519.encode(pt[0..5], &xBytes)
        Field25519.encode(pt[5..10], &yBytes)
        Field25519.encode(pt[10..15], &zBytes)
        expect(xBytes[0] == 0 && xBytes[31] == 0 && ConstantTime.equalBytes(yBytes, zBytes))
    }
}
