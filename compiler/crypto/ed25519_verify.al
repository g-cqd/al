/// Standalone C11-Seed-Safe RFC 8032 Ed25519 Signature Verification & Signing Kernel
/// (`proven mod`, `no_alloc`, `no_recursion`, zero `u128`, zero `al.std.*` dependencies).
///
/// Built on `Ed25519Fe` (`GF(2^255 - 19)`) and `SelfHostSha512` with strict RFC 8032 §5.1.7
/// canonical verification (`S < L`, `y < p`, no negative-zero `x`, small-order torsion rejection).
proven mod compiler.crypto.ed25519_verify

use compiler.crypto.ed25519_fe
use compiler.crypto.sha512

/// RFC 8032 Ed25519 strict verifier & deterministic signer (`Ed25519Verify`).
pub struct Ed25519Verify: Sendable {
    private static fun ctEq32(_ a: Span<u8>, _ b: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires a.count >= 32 && b.count >= 32 } {
        var diff: u8 = 0
        for i in 0..32 { diff |= a[i] ^ b[i] }
        diff == 0
    }

    private static fun isCanonicalField(_ s: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires s.count >= 32 } {
        let w0: u64 = Ed25519Fe.loadLe64(s, at: 0)
        let w1: u64 = Ed25519Fe.loadLe64(s, at: 8)
        let w2: u64 = Ed25519Fe.loadLe64(s, at: 16)
        let w3: u64 = Ed25519Fe.loadLe64(s, at: 24) & 0x7FFF_FFFF_FFFF_FFFF
        if w3 < 0x7FFF_FFFF_FFFF_FFFF { return true }
        if w2 < 0xFFFF_FFFF_FFFF_FFFF { return true }
        if w1 < 0xFFFF_FFFF_FFFF_FFFF { return true }
        w0 < 0xFFFF_FFFF_FFFF_FFED
    }

    private static fun isCanonicalScalar(_ s: Span<u8>, at off: usize) -> bool
    spec { effects no_alloc, no_recursion; requires off <= 32 && off + 32 <= s.count } {
        let w0: u64 = Ed25519Fe.loadLe64(s, at: off)
        let w1: u64 = Ed25519Fe.loadLe64(s, at: off + 8)
        let w2: u64 = Ed25519Fe.loadLe64(s, at: off + 16)
        let w3: u64 = Ed25519Fe.loadLe64(s, at: off + 24)
        if w3 != 0x1000_0000_0000_0000 { return w3 < 0x1000_0000_0000_0000 }
        if w2 != 0 { return false }
        if w1 != 0x14de_f9de_a2f7_9cd6 { return w1 < 0x14de_f9de_a2f7_9cd6 }
        w0 < 0x5812_631a_5cf5_d3ed
    }

    private static fun reduceScalar512(_ x64: Span<u8>, out32: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires x64.count >= 64 && out32.count >= 32 } {
        let l0: u64 = 0x5812631a5cf5d3ed
        let l1: u64 = 0x14def9dea2f79cd6
        let l3: u64 = 0x1000000000000000
        var a0: u64 = 0
        var a1: u64 = 0
        var a2: u64 = 0
        var a3: u64 = 0
        for step in 0..512 {
            let bi: usize = 511 - step
            let bit = ((x64[bi >> 3] >> ((bi & 7) as u8)) & 1) as u64
            a3 = (a3 << 1) | (a2 >> 63)
            a2 = (a2 << 1) | (a1 >> 63)
            a1 = (a1 << 1) | (a0 >> 63)
            a0 = (a0 << 1) | bit
            let d0: u64 = a0 -% l0
            let b0: u64 = a0 < l0 ? 1 : 0
            let d1a: u64 = a1 -% l1
            let b1: u64 = (a1 < l1 ? 1 : 0) +% (d1a < b0 ? 1 : 0)
            let d1: u64 = d1a -% b0
            let d2: u64 = a2 -% b1
            let b2: u64 = a2 < b1 ? 1 : 0
            let d3a: u64 = a3 -% l3
            let borrow: bool = ((a3 < l3 ? 1 : 0) +% (d3a < b2 ? 1 : 0)) != 0
            let d3: u64 = d3a -% b2
            if !borrow { a0 = d0
                a1 = d1
                a2 = d2
                a3 = d3 }
        }
        Ed25519Fe.storeLe64(&out32, at: 0, a0)
        Ed25519Fe.storeLe64(&out32, at: 8, a1)
        Ed25519Fe.storeLe64(&out32, at: 16, a2)
        Ed25519Fe.storeLe64(&out32, at: 24, a3)
    }

    private static fun pointId(p: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 40 } {
        for i in 0..40 { p[i] = 0 }
        p[10] = 1
        p[20] = 1
    }

    private static fun pointBase(p: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 40 } {
        var bx = Span<u8>(stack: 32)
        var by = Span<u8>(stack: 32)
        Ed25519Fe.storeLe64(&bx, at: 0, 0xc9562d608f25d51a)
        Ed25519Fe.storeLe64(&bx, at: 8, 0x692cc7609525a7b2)
        Ed25519Fe.storeLe64(&bx, at: 16, 0xc0a4e231fdd6dc5c)
        Ed25519Fe.storeLe64(&bx, at: 24, 0x216936d3cd6e53fe)
        Ed25519Fe.storeLe64(&by, at: 0, 0x6666666666666658)
        Ed25519Fe.storeLe64(&by, at: 8, 0x6666666666666666)
        Ed25519Fe.storeLe64(&by, at: 16, 0x6666666666666666)
        Ed25519Fe.storeLe64(&by, at: 24, 0x6666666666666666)
        Ed25519Fe.fromBytes(bx, &p, off: 0)
        Ed25519Fe.fromBytes(by, &p, off: 10)
        Ed25519Fe.zero(&p, off: 20)
        p[20] = 1
        Ed25519Fe.mul(p, fOff: 0, p, gOff: 10, &p, hOff: 30)
    }

    private static fun pointAdd(_ p: Span<u64>, _ q: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires p.count >= 40 && q.count >= 40 && out.count >= 40 } {
        var d2 = Span<u64>(stack: 10)
        var a = Span<u64>(stack: 10)
        var b = Span<u64>(stack: 10)
        var c = Span<u64>(stack: 10)
        var d = Span<u64>(stack: 10)
        var e = Span<u64>(stack: 10)
        var f = Span<u64>(stack: 10)
        var g = Span<u64>(stack: 10)
        var h = Span<u64>(stack: 10)
        var t0 = Span<u64>(stack: 10)
        var t1 = Span<u64>(stack: 10)
        Ed25519Fe.loadD(&t0)
        Ed25519Fe.add(t0, fOff: 0, t0, gOff: 0, &d2, hOff: 0)
        Ed25519Fe.sub(p, fOff: 10, p, gOff: 0, &t0, hOff: 0)
        Ed25519Fe.sub(q, fOff: 10, q, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, t1, gOff: 0, &a, hOff: 0)
        Ed25519Fe.add(p, fOff: 10, p, gOff: 0, &t0, hOff: 0)
        Ed25519Fe.add(q, fOff: 10, q, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, t1, gOff: 0, &b, hOff: 0)
        Ed25519Fe.mul(p, fOff: 30, q, gOff: 30, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, d2, gOff: 0, &c, hOff: 0)
        Ed25519Fe.mul(p, fOff: 20, q, gOff: 20, &t0, hOff: 0)
        Ed25519Fe.add(t0, fOff: 0, t0, gOff: 0, &d, hOff: 0)
        Ed25519Fe.sub(b, fOff: 0, a, gOff: 0, &e, hOff: 0)
        Ed25519Fe.sub(d, fOff: 0, c, gOff: 0, &f, hOff: 0)
        Ed25519Fe.add(d, fOff: 0, c, gOff: 0, &g, hOff: 0)
        Ed25519Fe.add(b, fOff: 0, a, gOff: 0, &h, hOff: 0)
        Ed25519Fe.mul(e, fOff: 0, f, gOff: 0, &out, hOff: 0)
        Ed25519Fe.mul(g, fOff: 0, h, gOff: 0, &out, hOff: 10)
        Ed25519Fe.mul(f, fOff: 0, g, gOff: 0, &out, hOff: 20)
        Ed25519Fe.mul(e, fOff: 0, h, gOff: 0, &out, hOff: 30)
    }

    private static fun pointDecode(_ src: Span<u8>, out: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires src.count >= 32 && out.count >= 40 } {
        if !Ed25519Verify.isCanonicalField(src) { return false }
        let signBit: u8 = (src[31] >> 7) & 1
        var y = Span<u64>(stack: 10)
        var one = Span<u64>(stack: 10)
        var d = Span<u64>(stack: 10)
        var sm1 = Span<u64>(stack: 10)
        var y2 = Span<u64>(stack: 10)
        var u = Span<u64>(stack: 10)
        var v = Span<u64>(stack: 10)
        var v3 = Span<u64>(stack: 10)
        var v7 = Span<u64>(stack: 10)
        var uv7 = Span<u64>(stack: 10)
        var pw = Span<u64>(stack: 10)
        var x = Span<u64>(stack: 10)
        var vx2 = Span<u64>(stack: 10)
        var uB = Span<u8>(stack: 32)
        var vx2B = Span<u8>(stack: 32)
        Ed25519Fe.zero(&one, off: 0)
        one[0] = 1
        Ed25519Fe.fromBytes(src, &y, off: 0)
        Ed25519Fe.loadD(&d)
        Ed25519Fe.loadSqrtM1(&sm1)
        Ed25519Fe.sqN(y, fOff: 0, rounds: 1, &y2, hOff: 0)
        Ed25519Fe.sub(y2, fOff: 0, one, gOff: 0, &u, hOff: 0)
        Ed25519Fe.mul(d, fOff: 0, y2, gOff: 0, &v, hOff: 0)
        Ed25519Fe.add(v, fOff: 0, one, gOff: 0, &v, hOff: 0)
        Ed25519Fe.carry(&v, off: 0)
        Ed25519Fe.sqN(v, fOff: 0, rounds: 1, &x, hOff: 0)
        Ed25519Fe.mul(x, fOff: 0, v, gOff: 0, &v3, hOff: 0)
        Ed25519Fe.sqN(v3, fOff: 0, rounds: 1, &v7, hOff: 0)
        Ed25519Fe.mul(v7, fOff: 0, v, gOff: 0, &v7, hOff: 0)
        Ed25519Fe.mul(u, fOff: 0, v7, gOff: 0, &uv7, hOff: 0)
        Ed25519Fe.pow22523(uv7, &pw)
        Ed25519Fe.mul(u, fOff: 0, v3, gOff: 0, &x, hOff: 0)
        Ed25519Fe.mul(x, fOff: 0, pw, gOff: 0, &x, hOff: 0)
        Ed25519Fe.sqN(x, fOff: 0, rounds: 1, &vx2, hOff: 0)
        Ed25519Fe.mul(v, fOff: 0, vx2, gOff: 0, &vx2, hOff: 0)
        Ed25519Fe.toBytes(u, hOff: 0, &uB)
        Ed25519Fe.toBytes(vx2, hOff: 0, &vx2B)
        if !Ed25519Verify.ctEq32(vx2B, uB) {
            var negU = Span<u64>(stack: 10)
            var negUB = Span<u8>(stack: 32)
            Ed25519Fe.neg(u, fOff: 0, &negU, hOff: 0)
            Ed25519Fe.toBytes(negU, hOff: 0, &negUB)
            if !Ed25519Verify.ctEq32(vx2B, negUB) { return false }
            Ed25519Fe.mul(x, fOff: 0, sm1, gOff: 0, &x, hOff: 0)
        }
        var xB = Span<u8>(stack: 32)
        Ed25519Fe.toBytes(x, hOff: 0, &xB)
        var xOr: u8 = 0
        for i in 0..32 { xOr |= xB[i] }
        if xOr == 0 && signBit == 1 { return false }
        if (xB[0] & 1) != signBit { Ed25519Fe.neg(x, fOff: 0, &x, hOff: 0) }
        Ed25519Fe.copy(x, fOff: 0, &out, hOff: 0)
        Ed25519Fe.copy(y, fOff: 0, &out, hOff: 10)
        Ed25519Fe.copy(one, fOff: 0, &out, hOff: 20)
        Ed25519Fe.mul(x, fOff: 0, y, gOff: 0, &out, hOff: 30)
        true
    }

    private static fun pointEncode(_ p: Span<u64>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires p.count >= 40 && out.count >= 32 } {
        var zi = Span<u64>(stack: 10)
        var x = Span<u64>(stack: 10)
        var y = Span<u64>(stack: 10)
        var xB = Span<u8>(stack: 32)
        Ed25519Fe.invert(p, zOff: 20, &zi)
        Ed25519Fe.mul(p, fOff: 0, zi, gOff: 0, &x, hOff: 0)
        Ed25519Fe.mul(p, fOff: 10, zi, gOff: 0, &y, hOff: 0)
        Ed25519Fe.toBytes(x, hOff: 0, &xB)
        Ed25519Fe.toBytes(y, hOff: 0, &out)
        out[31] = out[31] | ((xB[0] & 1) << 7)
    }

    private static fun scalarMult(_ s: Span<u8>, sOff: usize, _ basePt: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires sOff <= 32 && sOff + 32 <= s.count && basePt.count >= 40 && out.count >= 40 } {
        var acc = Span<u64>(stack: 40)
        var tmp = Span<u64>(stack: 40)
        Ed25519Verify.pointId(&acc)
        for step in 0..256 {
            let bi: usize = 255 - step
            Ed25519Verify.pointAdd(acc, acc, &tmp)
            for k in 0..40 { acc[k] = tmp[k] }
            if ((s[sOff + (bi >> 3)] >> ((bi & 7) as u8)) & 1) != 0 {
                Ed25519Verify.pointAdd(acc, basePt, &tmp)
                for k in 0..40 { acc[k] = tmp[k] }
            }
        }
        for k in 0..40 { out[k] = acc[k] }
    }

    private static fun isSmallOrder(_ p: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion; requires p.count >= 40 } {
        var d = Span<u64>(stack: 40)
        var t = Span<u64>(stack: 40)
        Ed25519Verify.pointAdd(p, p, &d)
        Ed25519Verify.pointAdd(d, d, &t)
        Ed25519Verify.pointAdd(t, t, &d)
        var xB = Span<u8>(stack: 32)
        Ed25519Fe.toBytes(d, hOff: 0, &xB)
        var acc: u8 = 0
        for i in 0..32 { acc |= xB[i] }
        acc == 0
    }

    private static fun scalarMulAddModL(_ r32: Span<u8>, _ k32: Span<u8>, _ s32: Span<u8>, out32: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires r32.count >= 32 && k32.count >= 32 && s32.count >= 32 && out32.count >= 32 } {
        var k = Span<u64>(stack: 8)
        var s = Span<u64>(stack: 8)
        var acc = Span<u64>(stack: 16)
        for i in 0..8 {
            k[i] = Ed25519Fe.loadLe32(k32, at: i * 4)
            s[i] = Ed25519Fe.loadLe32(s32, at: i * 4)
            acc[i] = Ed25519Fe.loadLe32(r32, at: i * 4)
            acc[8 + i] = 0
        }
        for i in 0..8 {
            var carry: u64 = 0
            for j in 0..8 {
                let prod: u64 = (k[i] *% s[j]) +% acc[i + j] +% carry
                acc[i + j] = prod & 0xFFFF_FFFF
                carry = prod >> 32
            }
            for pos in (i + 8)..16 {
                let sum: u64 = acc[pos] +% carry
                acc[pos] = sum & 0xFFFF_FFFF
                carry = sum >> 32
            }
        }
        var p64 = Span<u8>(stack: 64)
        for i in 0..16 {
            let v: u64 = acc[i]
            p64[i * 4] = (v & 0xFF) as u8
            p64[i * 4 + 1] = ((v >> 8) & 0xFF) as u8
            p64[i * 4 + 2] = ((v >> 16) & 0xFF) as u8
            p64[i * 4 + 3] = ((v >> 24) & 0xFF) as u8
        }
        Ed25519Verify.reduceScalar512(p64, &out32)
    }

    /// Derives the 32-byte RFC 8032 Ed25519 public key from a 32-byte seed into `outPk32[0..32)`.
    pub static fun publicKey(_ seed32: Span<u8>, outPk32: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires seed32.count >= 32 && outPk32.count >= 32 } {
        var az = Span<u8>(stack: 64)
        SelfHostSha512.hash(seed32, len: 32, &az)
        az[0] = az[0] & 248
        az[31] = (az[31] & 127) | 64
        var base = Span<u64>(stack: 40)
        var pt = Span<u64>(stack: 40)
        Ed25519Verify.pointBase(&base)
        Ed25519Verify.scalarMult(az, sOff: 0, base, &pt)
        Ed25519Verify.pointEncode(pt, &outPk32)
    }

    /// Produces a deterministic 64-byte RFC 8032 Ed25519 signature over `msg[msgOff..msgOff+msgLen)`.
    pub static fun sign(_ seed32: Span<u8>, _ msg: Span<u8>, msgOff: usize, msgLen: usize, outSig64: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires seed32.count >= 32 && outSig64.count >= 64 } {
        var az = Span<u8>(stack: 64)
        SelfHostSha512.hash(seed32, len: 32, &az)
        az[0] = az[0] & 248
        az[31] = (az[31] & 127) | 64
        var base = Span<u64>(stack: 40)
        var aPt = Span<u64>(stack: 40)
        var aB = Span<u8>(stack: 32)
        Ed25519Verify.pointBase(&base)
        Ed25519Verify.scalarMult(az, sOff: 0, base, &aPt)
        Ed25519Verify.pointEncode(aPt, &aB)
        var rH = Span<u8>(stack: 64)
        var rS = Span<u8>(stack: 32)
        SelfHostSha512.hashParts3(az, aOff: 32, aLen: 32, msg, bOff: msgOff, bLen: msgLen, msg, cOff: 0, cLen: 0, &rH)
        Ed25519Verify.reduceScalar512(rH, &rS)
        var rPt = Span<u64>(stack: 40)
        var rB = Span<u8>(stack: 32)
        Ed25519Verify.scalarMult(rS, sOff: 0, base, &rPt)
        Ed25519Verify.pointEncode(rPt, &rB)
        var kH = Span<u8>(stack: 64)
        var kS = Span<u8>(stack: 32)
        SelfHostSha512.hashParts3(rB, aOff: 0, aLen: 32, aB, bOff: 0, bLen: 32, msg, cOff: msgOff, cLen: msgLen, &kH)
        Ed25519Verify.reduceScalar512(kH, &kS)
        var sB = Span<u8>(stack: 32)
        Ed25519Verify.scalarMulAddModL(rS, kS, az, &sB)
        for i in 0..32 {
            outSig64[i] = rB[i]
            outSig64[32 + i] = sB[i]
        }
    }

    /// Strict RFC 8032 §5.1.7 Ed25519 verification (`[S]B == R + [k]A`, canonical `S < L` & `y < p`, rejects torsion keys).
    pub static fun verify(_ pubKey32: Span<u8>, _ msg: Span<u8>, msgOff: usize, msgLen: usize, _ sig64: Span<u8>, sigOff: usize) -> bool
    spec { effects no_alloc, no_recursion; requires pubKey32.count >= 32 && sigOff <= 1_000_000 && sigOff + 64 <= sig64.count } {
        var sigLoc = Span<u8>(stack: 64)
        for i in 0..64 { sigLoc[i] = sig64[sigOff + i] }
        if !Ed25519Verify.isCanonicalScalar(sigLoc, at: 32) { return false }
        var aPt = Span<u64>(stack: 40)
        if !Ed25519Verify.pointDecode(pubKey32, &aPt) || Ed25519Verify.isSmallOrder(aPt) { return false }
        var rPt = Span<u64>(stack: 40)
        if !Ed25519Verify.pointDecode(sigLoc, &rPt) { return false }
        var kH = Span<u8>(stack: 64)
        var kS = Span<u8>(stack: 32)
        SelfHostSha512.hashParts3(sigLoc, aOff: 0, aLen: 32, pubKey32, bOff: 0, bLen: 32, msg, cOff: msgOff, cLen: msgLen, &kH)
        Ed25519Verify.reduceScalar512(kH, &kS)
        var base = Span<u64>(stack: 40)
        var sb = Span<u64>(stack: 40)
        var ka = Span<u64>(stack: 40)
        var rhs = Span<u64>(stack: 40)
        Ed25519Verify.pointBase(&base)
        Ed25519Verify.scalarMult(sigLoc, sOff: 32, base, &sb)
        Ed25519Verify.scalarMult(kS, sOff: 0, aPt, &ka)
        Ed25519Verify.pointAdd(rPt, ka, &rhs)
        var lhsX = Span<u64>(stack: 10)
        var rhsX = Span<u64>(stack: 10)
        var lhsY = Span<u64>(stack: 10)
        var rhsY = Span<u64>(stack: 10)
        Ed25519Fe.mul(sb, fOff: 0, rhs, gOff: 20, &lhsX, hOff: 0)
        Ed25519Fe.mul(rhs, fOff: 0, sb, gOff: 20, &rhsX, hOff: 0)
        Ed25519Fe.mul(sb, fOff: 10, rhs, gOff: 20, &lhsY, hOff: 0)
        Ed25519Fe.mul(rhs, fOff: 10, sb, gOff: 20, &rhsY, hOff: 0)
        var b1 = Span<u8>(stack: 32)
        var b2 = Span<u8>(stack: 32)
        var b3 = Span<u8>(stack: 32)
        var b4 = Span<u8>(stack: 32)
        Ed25519Fe.toBytes(lhsX, hOff: 0, &b1)
        Ed25519Fe.toBytes(rhsX, hOff: 0, &b2)
        Ed25519Fe.toBytes(lhsY, hOff: 0, &b3)
        Ed25519Fe.toBytes(rhsY, hOff: 0, &b4)
        Ed25519Verify.ctEq32(b1, b2) && Ed25519Verify.ctEq32(b3, b4)
    }
}

test "Ed25519Verify matches RFC 8032 §7.1 Test Vectors 1 & 2 and rejects forged/tampered signatures" {
    var seed1 = Span<u8>(stack: 32)
    Ed25519Fe.storeLe64(&seed1, at: 0, 0x605afdef9db1619d)
    Ed25519Fe.storeLe64(&seed1, at: 8, 0xc42cec92f44a84ba)
    Ed25519Fe.storeLe64(&seed1, at: 16, 0x1969327b69c54944)
    Ed25519Fe.storeLe64(&seed1, at: 24, 0x607fae1c03ac3b70)
    var pk1 = Span<u8>(stack: 32)
    var sig1 = Span<u8>(stack: 64)
    var empty = Span<u8>(stack: 1)
    Ed25519Verify.publicKey(seed1, &pk1)
    expect(pk1[0] == 0xd7 && pk1[1] == 0x5a && pk1[2] == 0x98 && pk1[3] == 0x01 && pk1[31] == 0x1a)
    Ed25519Verify.sign(seed1, empty, msgOff: 0, msgLen: 0, &sig1)
    expect(sig1[0] == 0xe5 && sig1[1] == 0x56 && sig1[2] == 0x43 && sig1[62] == 0x10 && sig1[63] == 0x0b)
    expect(Ed25519Verify.verify(pk1, empty, msgOff: 0, msgLen: 0, sig1, sigOff: 0))
    sig1[0] = sig1[0] ^ 1
    expect(!Ed25519Verify.verify(pk1, empty, msgOff: 0, msgLen: 0, sig1, sigOff: 0))
    var fakeSig = Span<u8>(stack: 64)
    fakeSig[0] = 1
    expect(!Ed25519Verify.verify(pk1, empty, msgOff: 0, msgLen: 0, fakeSig, sigOff: 0))

    var seed2 = Span<u8>(stack: 32)
    Ed25519Fe.storeLe64(&seed2, at: 0, 0xda96ff289b08cd4c)
    Ed25519Fe.storeLe64(&seed2, at: 8, 0x0f4e11ec46c3b69d)
    Ed25519Fe.storeLe64(&seed2, at: 16, 0x24a6ab359f318a5b)
    Ed25519Fe.storeLe64(&seed2, at: 24, 0xfba6b84fedf68cda)
    var msg2 = Span<u8>(stack: 1)
    msg2[0] = 0x72
    var pk2 = Span<u8>(stack: 32)
    var sig2 = Span<u8>(stack: 64)
    Ed25519Verify.publicKey(seed2, &pk2)
    expect(pk2[0] == 0x3d && pk2[1] == 0x40 && pk2[2] == 0x17 && pk2[31] == 0x0c)
    Ed25519Verify.sign(seed2, msg2, msgOff: 0, msgLen: 1, &sig2)
    expect(sig2[0] == 0x92 && sig2[1] == 0xa0 && sig2[2] == 0x09 && sig2[62] == 0x0c && sig2[63] == 0x00)
    expect(Ed25519Verify.verify(pk2, msg2, msgOff: 0, msgLen: 1, sig2, sigOff: 0))
}
