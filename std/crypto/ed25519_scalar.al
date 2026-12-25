// style:disable:file lint file_length,cyclomatic_complexity,function_body_length -- extended twisted Edwards curve group + wNAF-5 Shamir + 2-stride 4-comb Niels arithmetic kept together for LLVM inlining
/// RFC 8032 Ed25519 group arithmetic (`GF(2^255 - 19)` extended twisted Edwards points & scalar ring `Z_L`).
///
/// Zero-heap, constant-time scalar multiplication and exact 512-bit -> 256-bit reduction modulo
/// `L = 2^252 + 27742317777372353535851937790883648493`.
proven mod al.std.crypto.ed25519_scalar

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.curve25519_field
use al.std.crypto.ed25519_table

/// Constant-time Ed25519 scalar & extended twisted Edwards group operations (`effects no_alloc, no_recursion`).
pub struct Ed25519Group: Sendable {
    /// Branchless constant-time 64-bit select (caller holds outer `constant_time` DIT scope).
    @inline(always)
    pub static fun ctSelectU64(_ cond: bool, _ ifTrue: u64, _ ifFalse: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let mask: u64 = 0 -% (cond as u64)
        (ifTrue & mask) | (ifFalse & (~mask))
    }

    @inline(always)
    pub static fun feCopy(_ src: Span<u64>, dst: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires src.count >= 5 && dst.count >= 5 } {
        for i in 0..5 { dst[i] = src[i] }
    }

    @inline(always)
    pub static fun feCarry(a: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 5 } {
        let m: u64 = Field25519.mask51()
        var c: u64 = a[0] >> 51
        a[0] = a[0] & m
        a[1] = a[1] +% c
        c = a[1] >> 51
        a[1] = a[1] & m
        a[2] = a[2] +% c
        c = a[2] >> 51
        a[2] = a[2] & m
        a[3] = a[3] +% c
        c = a[3] >> 51
        a[3] = a[3] & m
        a[4] = a[4] +% c
        c = a[4] >> 51
        a[4] = a[4] & m
        a[0] = a[0] +% (c *% 19)
    }

    @inline(always)
    pub static fun feNeg(_ a: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 5 && out.count >= 5 } {
        let z: Span<u64> = [0, 0, 0, 0, 0]
        var t = Span<u64>(stack: 5)
        Ed25519Group.feCopy(a, &t)
        Ed25519Group.feCarry(&t)
        Field25519.sub(z, t, &out)
        Ed25519Group.feCarry(&out)
    }

    @inline(always)
    pub static fun feSubNorm(_ a: Span<u64>, _ b: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 5 && b.count >= 5 && out.count >= 5 } {
        var bn = Span<u64>(stack: 5)
        Ed25519Group.feCopy(b, &bn)
        Ed25519Group.feCarry(&bn)
        Field25519.sub(a, bn, &out)
        Ed25519Group.feCarry(&out)
    }

    /// Constant-time modular inversion `z^(p - 2) mod p` (outer `publicKey`/`sign` holds `DIT`).
    pub static fun feInvert(_ z: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires z.count >= 5 && out.count >= 5 } {
        var z2 = Span<u64>(stack: 5)
        var z9 = Span<u64>(stack: 5)
        var z11 = Span<u64>(stack: 5)
        var t0 = Span<u64>(stack: 5)
        var t1 = Span<u64>(stack: 5)
        var z2p5 = Span<u64>(stack: 5)
        var z2p10 = Span<u64>(stack: 5)
        var z2p20 = Span<u64>(stack: 5)
        var z2p50 = Span<u64>(stack: 5)
        var z2p100 = Span<u64>(stack: 5)
        Field25519.square(z, &z2)
        Field25519.squareN(z2, rounds: 2, &t0)
        Field25519.mul(t0, z, &z9)
        Field25519.mul(z9, z2, &z11)
        Field25519.square(z11, &t0)
        Field25519.mul(t0, z9, &z2p5)
        Field25519.squareN(z2p5, rounds: 5, &t0)
        Field25519.mul(t0, z2p5, &z2p10)
        Field25519.squareN(z2p10, rounds: 10, &t0)
        Field25519.mul(t0, z2p10, &z2p20)
        Field25519.squareN(z2p20, rounds: 20, &t0)
        Field25519.mul(t0, z2p20, &t1)
        Field25519.squareN(t1, rounds: 10, &t0)
        Field25519.mul(t0, z2p10, &z2p50)
        Field25519.squareN(z2p50, rounds: 50, &t0)
        Field25519.mul(t0, z2p50, &z2p100)
        Field25519.squareN(z2p100, rounds: 100, &t0)
        Field25519.mul(t0, z2p100, &t1)
        Field25519.squareN(t1, rounds: 50, &t0)
        Field25519.mul(t0, z2p50, &t1)
        Field25519.squareN(t1, rounds: 5, &t0)
        Field25519.mul(t0, z11, &out)
        ConstantTime.wipe(&z2)
        ConstantTime.wipe(&z9)
        ConstantTime.wipe(&z11)
        ConstantTime.wipe(&t0)
        ConstantTime.wipe(&t1)
        ConstantTime.wipe(&z2p5)
        ConstantTime.wipe(&z2p10)
        ConstantTime.wipe(&z2p20)
        ConstantTime.wipe(&z2p50)
        ConstantTime.wipe(&z2p100)
    }

    /// Computes `z^((p - 5) / 8) = z^(2^252 - 3) mod p`.
    pub static fun fePow22523(_ z: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires z.count >= 5 && out.count >= 5 } {
        var t0 = Span<u64>(stack: 5)
        var t1 = Span<u64>(stack: 5)
        var t2 = Span<u64>(stack: 5)
        var t3 = Span<u64>(stack: 5)
        Field25519.square(z, &t0)
        Field25519.squareN(t0, rounds: 2, &t1)
        Field25519.mul(z, t1, &t1)
        Field25519.mul(t0, t1, &t0)
        Field25519.square(t0, &t0)
        Field25519.mul(t1, t0, &t0)
        Field25519.squareN(t0, rounds: 5, &t1)
        Field25519.mul(t1, t0, &t0)
        Field25519.squareN(t0, rounds: 10, &t1)
        Field25519.mul(t1, t0, &t1)
        Field25519.squareN(t1, rounds: 20, &t2)
        Field25519.mul(t2, t1, &t1)
        Field25519.squareN(t1, rounds: 10, &t1)
        Field25519.mul(t1, t0, &t0)
        Field25519.squareN(t0, rounds: 50, &t1)
        Field25519.mul(t1, t0, &t1)
        Field25519.squareN(t1, rounds: 100, &t2)
        Field25519.mul(t2, t1, &t1)
        Field25519.squareN(t1, rounds: 50, &t1)
        Field25519.mul(t1, t0, &t0)
        Field25519.squareN(t0, rounds: 2, &t3)
        Field25519.mul(t3, z, &out)
    }

    pub static fun pointIdentity(p: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 20 } {
        for i in 0..20 { p[i] = 0 }
        p[5] = 1
        p[10] = 1
    }

    pub static fun pointBase(p: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 20 } {
        let bx: Span<u64> = [0x62d608f25d51a, 0x412a4b4f6592a, 0x75b7171a4b31d, 0x1ff60527118fe, 0x216936d3cd6e5]
        let by: Span<u64> = [0x6666666666658, 0x4cccccccccccc, 0x1999999999999, 0x3333333333333, 0x6666666666666]
        let bt: Span<u64> = [0x68ab3a5b7dda3, 0x00eea2a5eadbb, 0x2af8df483c27e, 0x332b375274732, 0x67875f0fd78b7]
        for i in 0..5 {
            p[i] = bx[i]
            p[5 + i] = by[i]
            p[10 + i] = 0
            p[15 + i] = bt[i]
        }
        p[10] = 1
    }

    /// Unified complete extended twisted Edwards point addition `out = p + q` (HWCD 2008 §3.1, `a = -1`).
    pub static fun pointAdd(_ p: Span<u64>, _ q: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 20 && q.count >= 20 && out.count >= 20 } {
        let d2: Span<u64> = [0x69b9426b2f159, 0x35050762add7a, 0x3cf44c0038052, 0x6738cc7407977, 0x2406d9dc56dff]
        var a = Span<u64>(stack: 5)
        var b = Span<u64>(stack: 5)
        var c = Span<u64>(stack: 5)
        var d = Span<u64>(stack: 5)
        var e = Span<u64>(stack: 5)
        var f = Span<u64>(stack: 5)
        var g = Span<u64>(stack: 5)
        var h = Span<u64>(stack: 5)
        var t0 = Span<u64>(stack: 5)
        var t1 = Span<u64>(stack: 5)
        Ed25519Group.feSubNorm(p[5..10], p[0..5], &t0)
        Ed25519Group.feSubNorm(q[5..10], q[0..5], &t1)
        Field25519.mul(t0, t1, &a)
        Field25519.add(p[5..10], p[0..5], &t0)
        Field25519.add(q[5..10], q[0..5], &t1)
        Field25519.mul(t0, t1, &b)
        Field25519.mul(p[15..20], q[15..20], &t0)
        Field25519.mul(t0, d2, &c)
        Field25519.mul(p[10..15], q[10..15], &t0)
        Field25519.add(t0, t0, &d)
        Ed25519Group.feSubNorm(b, a, &e)
        Ed25519Group.feSubNorm(d, c, &f)
        Field25519.add(d, c, &g)
        Field25519.add(b, a, &h)
        var ox = Span<u64>(stack: 5)
        var oy = Span<u64>(stack: 5)
        var oz = Span<u64>(stack: 5)
        var ot = Span<u64>(stack: 5)
        Field25519.mul(e, f, &ox)
        Field25519.mul(g, h, &oy)
        Field25519.mul(f, g, &oz)
        Field25519.mul(e, h, &ot)
        for i in 0..5 {
            out[i] = ox[i]
            out[5 + i] = oy[i]
            out[10 + i] = oz[i]
            out[15 + i] = ot[i]
        }
    }

    /// Dedicated extended twisted Edwards point doubling `out = 2 * p` (`a = -1`, 4M + 4S).
    pub static fun pointDouble(_ p: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 20 && out.count >= 20 } {
        var a = Span<u64>(stack: 5)
        var b = Span<u64>(stack: 5)
        var c = Span<u64>(stack: 5)
        var e = Span<u64>(stack: 5)
        var f = Span<u64>(stack: 5)
        var g = Span<u64>(stack: 5)
        var h = Span<u64>(stack: 5)
        var t0 = Span<u64>(stack: 5)
        var t1 = Span<u64>(stack: 5)
        Field25519.square(p[0..5], &a)
        Field25519.square(p[5..10], &b)
        Field25519.square(p[10..15], &t0)
        Field25519.add(t0, t0, &c)
        Field25519.add(a, b, &h)
        Field25519.add(p[0..5], p[5..10], &t0)
        Field25519.square(t0, &t1)
        Ed25519Group.feSubNorm(h, t1, &e)
        Ed25519Group.feSubNorm(a, b, &g)
        Field25519.add(c, g, &f)
        Ed25519Group.feCarry(&f)
        var ox = Span<u64>(stack: 5)
        var oy = Span<u64>(stack: 5)
        var oz = Span<u64>(stack: 5)
        var ot = Span<u64>(stack: 5)
        Field25519.mul(e, f, &ox)
        Field25519.mul(g, h, &oy)
        Field25519.mul(f, g, &oz)
        Field25519.mul(e, h, &ot)
        for i in 0..5 {
            out[i] = ox[i]
            out[5 + i] = oy[i]
            out[10 + i] = oz[i]
            out[15 + i] = ot[i]
        }
    }

    pub static fun pointNegate(_ p: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 20 && out.count >= 20 } {
        var nx = Span<u64>(stack: 5)
        var nt = Span<u64>(stack: 5)
        Ed25519Group.feNeg(p[0..5], &nx)
        Ed25519Group.feNeg(p[15..20], &nt)
        for i in 0..5 {
            out[i] = nx[i]
            out[5 + i] = p[5 + i]
            out[10 + i] = p[10 + i]
            out[15 + i] = nt[i]
        }
    }

    /// Fast mixed extended + affine Niels addition `out = p + niels` (`niels = (y+x, y-x, 2d*x*y)`, 7M, zero `Z` mul!).
    pub static fun pointAddNiels(_ p: Span<u64>, _ niels: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 20 && niels.count >= 15 && out.count >= 20 } {
        var a = Span<u64>(stack: 5)
        var b = Span<u64>(stack: 5)
        var c = Span<u64>(stack: 5)
        var d = Span<u64>(stack: 5)
        var e = Span<u64>(stack: 5)
        var f = Span<u64>(stack: 5)
        var g = Span<u64>(stack: 5)
        var h = Span<u64>(stack: 5)
        var t0 = Span<u64>(stack: 5)
        Ed25519Group.feSubNorm(p[5..10], p[0..5], &t0)
        Field25519.mul(t0, niels[5..10], &a)
        Field25519.add(p[5..10], p[0..5], &t0)
        Field25519.mul(t0, niels[0..5], &b)
        Field25519.mul(p[15..20], niels[10..15], &c)
        Field25519.add(p[10..15], p[10..15], &d)
        Ed25519Group.feSubNorm(b, a, &e)
        Ed25519Group.feSubNorm(d, c, &f)
        Field25519.add(d, c, &g)
        Field25519.add(b, a, &h)
        var ox = Span<u64>(stack: 5)
        var oy = Span<u64>(stack: 5)
        var oz = Span<u64>(stack: 5)
        var ot = Span<u64>(stack: 5)
        Field25519.mul(e, f, &ox)
        Field25519.mul(g, h, &oy)
        Field25519.mul(f, g, &oz)
        Field25519.mul(e, h, &ot)
        for i in 0..5 {
            out[i] = ox[i]
            out[5 + i] = oy[i]
            out[10 + i] = oz[i]
            out[15 + i] = ot[i]
        }
    }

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
        Ed25519Group.pointIdentity(&acc)
        for step in 0..32 {
            let bit = (31 - step) as u64
            if step > 0 {
                Ed25519Group.pointDouble(acc, &tmp)
                for i in 0..20 { acc[i] = tmp[i] }
            }
            let m0 = (((w0 >> bit) & 1) | (((w1 >> bit) & 1) << 1)
                | (((w2 >> bit) & 1) << 2) | (((w3 >> bit) & 1) << 3)) as usize
            for i in 0..15 { niels[i] = loTbl[i] }
            for w in 1..16 {
                let eq: bool = w == m0
                let off: usize = w * 15
                for i in 0..15 { niels[i] = Ed25519Group.ctSelectU64(eq, loTbl[off + i], niels[i]) }
            }
            Ed25519Group.pointAddNiels(acc, niels, &tmp)
            let bHi: u64 = bit + 32
            let m1 = (((w0 >> bHi) & 1) | (((w1 >> bHi) & 1) << 1)
                | (((w2 >> bHi) & 1) << 2) | (((w3 >> bHi) & 1) << 3)) as usize
            for i in 0..15 { niels[i] = hiTbl[i] }
            for w in 1..16 {
                let eq: bool = w == m1
                let off: usize = w * 15
                for i in 0..15 { niels[i] = Ed25519Group.ctSelectU64(eq, hiTbl[off + i], niels[i]) }
            }
            Ed25519Group.pointAddNiels(tmp, niels, &acc)
        }
        for i in 0..20 { out[i] = acc[i] }
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&niels)
    }

    /// Public 2-stride 4-comb basepoint multiplication `out = [scalar] * B` (skips zero masks: avg 31 doubles + 60 direct Niels adds, ~4× faster!).
    pub static fun scalarMultBasePublic(_ scalar: Span<u8>, out: inout Span<u64>)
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
        Ed25519Group.pointIdentity(&acc)
        for step in 0..32 {
            let bit = (31 - step) as u64
            if step > 0 {
                Ed25519Group.pointDouble(acc, &tmp)
                for i in 0..20 { acc[i] = tmp[i] }
            }
            let m0 = (((w0 >> bit) & 1) | (((w1 >> bit) & 1) << 1)
                | (((w2 >> bit) & 1) << 2) | (((w3 >> bit) & 1) << 3)) as usize
            if m0 != 0 {
                let off0: usize = m0 * 15
                Ed25519Group.pointAddNiels(acc, loTbl[off0..(off0 + 15)], &tmp)
                for i in 0..20 { acc[i] = tmp[i] }
            }
            let bHi: u64 = bit + 32
            let m1 = (((w0 >> bHi) & 1) | (((w1 >> bHi) & 1) << 1)
                | (((w2 >> bHi) & 1) << 2) | (((w3 >> bHi) & 1) << 3)) as usize
            if m1 != 0 {
                let off1: usize = m1 * 15
                Ed25519Group.pointAddNiels(acc, hiTbl[off1..(off1 + 15)], &tmp)
                for i in 0..20 { acc[i] = tmp[i] }
            }
        }
        for i in 0..20 { out[i] = acc[i] }
    }

    /// Fast mixed extended + affine Niels subtraction `out = p - niels` (swaps `y+x`/`y-x`, negates `2d*x*y`!).
    pub static fun pointSubNiels(_ p: Span<u64>, _ niels: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 20 && niels.count >= 15 && out.count >= 20 } {
        var a = Span<u64>(stack: 5)
        var b = Span<u64>(stack: 5)
        var c = Span<u64>(stack: 5)
        var d = Span<u64>(stack: 5)
        var e = Span<u64>(stack: 5)
        var f = Span<u64>(stack: 5)
        var g = Span<u64>(stack: 5)
        var h = Span<u64>(stack: 5)
        var t0 = Span<u64>(stack: 5)
        Ed25519Group.feSubNorm(p[5..10], p[0..5], &t0)
        Field25519.mul(t0, niels[0..5], &a)
        Field25519.add(p[5..10], p[0..5], &t0)
        Field25519.mul(t0, niels[5..10], &b)
        Field25519.mul(p[15..20], niels[10..15], &c)
        Field25519.add(p[10..15], p[10..15], &d)
        Ed25519Group.feSubNorm(b, a, &e)
        Field25519.add(d, c, &f)
        Ed25519Group.feSubNorm(d, c, &g)
        Field25519.add(b, a, &h)
        var ox = Span<u64>(stack: 5)
        var oy = Span<u64>(stack: 5)
        var oz = Span<u64>(stack: 5)
        var ot = Span<u64>(stack: 5)
        Field25519.mul(e, f, &ox)
        Field25519.mul(g, h, &oy)
        Field25519.mul(f, g, &oz)
        Field25519.mul(e, h, &ot)
        for i in 0..5 {
            out[i] = ox[i]
            out[5 + i] = oy[i]
            out[10 + i] = oz[i]
            out[15 + i] = ot[i]
        }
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
        Ed25519Group.pointDouble(qPt, &dbl)
        for w in 1..8 {
            Ed25519Group.pointAdd(qTbl[((w - 1) * 20)..(w * 20)], dbl, &tmp)
            for k in 0..20 { qTbl[w * 20 + k] = tmp[k] }
        }
        var naf1 = Span<i8>(stack: 257)
        var naf2 = Span<i8>(stack: 257)
        let len1: usize = Ed25519Group.computeWNAFBytes(s1, width: 6, &naf1)
        let len2: usize = Ed25519Group.computeWNAFBytes(s2, width: 5, &naf2)
        let maxLen: usize = len1 > len2 ? len1 : len2

        var acc = Span<u64>(stack: 20)
        var pt = Span<u64>(stack: 20)
        Ed25519Group.pointIdentity(&acc)
        var started: bool = false
        for step in 0..maxLen {
            let bit: usize = maxLen - 1 - step
            if started {
                Ed25519Group.pointDouble(acc, &tmp)
                for k in 0..20 { acc[k] = tmp[k] }
            }
            let d1: i8 = naf1[bit]
            if d1 != 0 {
                let idx1 = ((d1 > 0 ? (d1 as i32) : (0 -% (d1 as i32))) >> 1) as usize
                let off1: usize = idx1 * 15
                if d1 > 0 {
                    Ed25519Group.pointAddNiels(acc, bOdd[off1..(off1 + 15)], &tmp)
                } else {
                    Ed25519Group.pointSubNiels(acc, bOdd[off1..(off1 + 15)], &tmp)
                }
                for k in 0..20 { acc[k] = tmp[k] }
                started = true
            }
            let d2: i8 = naf2[bit]
            if d2 != 0 {
                let idx2 = ((d2 > 0 ? (d2 as i32) : (0 -% (d2 as i32))) >> 1) as usize
                let off2: usize = idx2 * 20
                if d2 < 0 {
                    Ed25519Group.pointNegate(qTbl[off2..(off2 + 20)], &pt)
                } else {
                    for k in 0..20 { pt[k] = qTbl[off2 + k] }
                }
                if !started {
                    for k in 0..20 { acc[k] = pt[k] }
                    started = true
                } else {
                    Ed25519Group.pointAdd(acc, pt, &tmp)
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
            let b0: u64 = Ed25519Group.ctSelectU64(a0 < l0, 1, 0)
            let d1a: u64 = a1 -% l1
            let b1a: u64 = Ed25519Group.ctSelectU64(a1 < l1, 1, 0)
            let d1: u64 = d1a -% b0
            let b1: u64 = b1a +% Ed25519Group.ctSelectU64(d1a < b0, 1, 0)
            let d2: u64 = a2 -% b1
            let b2: u64 = Ed25519Group.ctSelectU64(a2 < b1, 1, 0)
            let d3a: u64 = a3 -% l3
            let b3a: u64 = Ed25519Group.ctSelectU64(a3 < l3, 1, 0)
            let d3: u64 = d3a -% b2
            let borrow: bool = (b3a +% Ed25519Group.ctSelectU64(d3a < b2, 1, 0)) != 0
            a0 = Ed25519Group.ctSelectU64(borrow, a0, d0)
            a1 = Ed25519Group.ctSelectU64(borrow, a1, d1)
            a2 = Ed25519Group.ctSelectU64(borrow, a2, d2)
            a3 = Ed25519Group.ctSelectU64(borrow, a3, d3)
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
            var pos: usize = i + 4
            for carry > 0 && pos < 8 limit 8 invariant pos <= 8 {
                let sum: u128 = (acc[pos] as u128) +% carry
                acc[pos] = (sum & 0xFFFF_FFFF_FFFF_FFFF) as u64
                carry = sum >> 64
                pos += 1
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
