/// RFC 7748 Curve25519 / X25519 Constant-Time Elliptic-Curve Diffie-Hellman (`proven`, zero heap).
///
/// Implements the Curve25519 Montgomery ladder over `GF(2^255 - 19)` (`al.std.crypto.curve25519_field.Field25519`),
/// Fermat inversion `z^(p-2)`, RFC 7748 scalar clamping, and low-order all-zero rejection (`RFC 7748 §6.1`).
///
/// ```al
/// var sk = Span<u8>(stack: 32)
/// var pk = Span<u8>(stack: 32)
/// sk[0] = 0x77
/// expect(X25519.publicKey(sk, &pk))
/// ```
proven mod al.std.crypto.x25519

use al.std.crypto.constant_time
use al.std.crypto.curve25519_field

/// RFC 7748 X25519 scalar multiplication & key agreement (`proven`, `constant_time`, `no_alloc`, `no_recursion`).
pub struct X25519: Sendable {
    /// Constant-time modular inversion `z^(p - 2) = z^(2^255 - 21) mod p` via 254-sq + 11-mul addition chain.
    private static fun feInvert(_ z: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires z.count >= 5 && out.count >= 5
    } {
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

    private static fun ladderStep(_ x1: Span<u64>, x2: inout Span<u64>, z2: inout Span<u64>, x3: inout Span<u64>, z3: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires x1.count >= 5 && x2.count >= 5 && z2.count >= 5 && x3.count >= 5 && z3.count >= 5
    } {
        var a = Span<u64>(stack: 5)
        var aa = Span<u64>(stack: 5)
        var b = Span<u64>(stack: 5)
        var bb = Span<u64>(stack: 5)
        var e = Span<u64>(stack: 5)
        var c = Span<u64>(stack: 5)
        var d = Span<u64>(stack: 5)
        var da = Span<u64>(stack: 5)
        var cb = Span<u64>(stack: 5)
        var tmp = Span<u64>(stack: 5)
        Field25519.add(x2, z2, &a)
        Field25519.square(a, &aa)
        Field25519.sub(x2, z2, &b)
        Field25519.square(b, &bb)
        Field25519.sub(aa, bb, &e)
        Field25519.add(x3, z3, &c)
        Field25519.sub(x3, z3, &d)
        Field25519.mul(d, a, &da)
        Field25519.mul(c, b, &cb)
        Field25519.add(da, cb, &tmp)
        Field25519.square(tmp, &x3)
        Field25519.sub(da, cb, &tmp)
        Field25519.square(tmp, &d)
        Field25519.mul(x1, d, &z3)
        Field25519.mul(aa, bb, &x2)
        Field25519.mulA24(e, &tmp)
        Field25519.add(aa, tmp, &d)
        Field25519.mul(e, d, &z2)
        ConstantTime.wipe(&a)
        ConstantTime.wipe(&aa)
        ConstantTime.wipe(&b)
        ConstantTime.wipe(&bb)
        ConstantTime.wipe(&e)
        ConstantTime.wipe(&c)
        ConstantTime.wipe(&d)
        ConstantTime.wipe(&da)
        ConstantTime.wipe(&cb)
        ConstantTime.wipe(&tmp)
    }

    /// Computes RFC 7748 X25519 scalar multiplication `out32 = X25519(scalar32, uCoord32)`.
    /// Returns `true` if the resulting 32-byte shared secret is non-zero (rejecting low-order points per RFC 7748 §6.1).
    pub static fun scalarMult(_ scalar32: Span<u8>, _ uCoord32: Span<u8>, out32: inout Span<u8>) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires scalar32.count >= 32 && uCoord32.count >= 32 && out32.count >= 32
    } {
        var k = Span<u8>(stack: 32)
        for i in 0..32 {
            k[i] = scalar32[i]
        }
        k[0] = k[0] & 248
        k[31] = (k[31] & 127) | 64
        let kw0: u64 = Field25519.loadLE64(k, at: 0)
        let kw1: u64 = Field25519.loadLE64(k, at: 8)
        let kw2: u64 = Field25519.loadLE64(k, at: 16)
        let kw3: u64 = Field25519.loadLE64(k, at: 24)
        ConstantTime.wipe(&k)

        var x1 = Span<u64>(stack: 5)
        var x2 = Span<u64>(stack: 5)
        var z2 = Span<u64>(stack: 5)
        var x3 = Span<u64>(stack: 5)
        var z3 = Span<u64>(stack: 5)
        var tmp = Span<u64>(stack: 5)
        Field25519.decodeU(uCoord32, &x1)
        for i in 0..5 {
            x2[i] = 0
            z2[i] = 0
            x3[i] = x1[i]
            z3[i] = 0
        }
        x2[0] = 1
        z3[0] = 1

        var swap: u64 = 0
        for step in 0..255 {
            let t: usize = 254 -% step
            let w: u64 = t >= 192 ? kw3 : (t >= 128 ? kw2 : (t >= 64 ? kw1 : kw0))
            let kt: u64 = (w >> ((t & 63) as u64)) & 1
            swap = swap ^ kt
            Field25519.cswap(swap, &x2, &x3)
            Field25519.cswap(swap, &z2, &z3)
            swap = kt
            X25519.ladderStep(x1, &x2, &z2, &x3, &z3)
        }
        Field25519.cswap(swap, &x2, &x3)
        Field25519.cswap(swap, &z2, &z3)

        var z2Inv = Span<u64>(stack: 5)
        X25519.feInvert(z2, &z2Inv)
        Field25519.mul(x2, z2Inv, &tmp)
        Field25519.encode(tmp, &out32)
        ConstantTime.wipe(&x1)
        ConstantTime.wipe(&x2)
        ConstantTime.wipe(&z2)
        ConstantTime.wipe(&x3)
        ConstantTime.wipe(&z3)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&z2Inv)
        var acc: u8 = 0
        for i in 0..32 {
            acc = acc | out32[i]
        }
        acc != 0
    }

    /// Computes the X25519 public key `pubOut32 = X25519(privateKey32, basepoint=9)`.
    pub static fun publicKey(_ privateKey32: Span<u8>, pubOut32: inout Span<u8>) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires privateKey32.count >= 32 && pubOut32.count >= 32
    } {
        var base = Span<u8>(stack: 32)
        for i in 0..32 {
            base[i] = 0
        }
        base[0] = 9
        X25519.scalarMult(privateKey32, base, &pubOut32)
    }
}

test "X25519 matches official RFC 7748 §6.1 Alice/Bob keypair & shared secret vectors and rejects zero low-order point" {
    let alicePriv: Span<u8> = [
        0x77, 0x07, 0x6d, 0x0a, 0x73, 0x18, 0xa5, 0x7d,
        0x3c, 0x16, 0xc1, 0x72, 0x51, 0xb2, 0x66, 0x45,
        0xdf, 0x4c, 0x2f, 0x87, 0xeb, 0xc0, 0x99, 0x2a,
        0xb1, 0x77, 0xfb, 0xa5, 0x1d, 0xb9, 0x2c, 0x2a
    ]
    let bobPriv: Span<u8> = [
        0x5d, 0xab, 0x08, 0x7e, 0x62, 0x4a, 0x8a, 0x4b,
        0x79, 0xe1, 0x7f, 0x8b, 0x83, 0x80, 0x0e, 0xe6,
        0x6f, 0x3b, 0xb1, 0x29, 0x26, 0x18, 0xb6, 0xfd,
        0x1c, 0x2f, 0x8b, 0x27, 0xff, 0x88, 0xe0, 0xeb
    ]
    var alicePub = Span<u8>(stack: 32)
    var bobPub = Span<u8>(stack: 32)
    var ssAlice = Span<u8>(stack: 32)
    var ssBob = Span<u8>(stack: 32)
    let okA: bool = X25519.publicKey(alicePriv, &alicePub)
    let okB: bool = X25519.publicKey(bobPriv, &bobPub)
    let okSA: bool = X25519.scalarMult(alicePriv, bobPub, &ssAlice)
    let okSB: bool = X25519.scalarMult(bobPriv, alicePub, &ssBob)
    let alicePubOk: bool = alicePub[0] == 0x85 && alicePub[1] == 0x20 && alicePub[2] == 0xf0 && alicePub[31] == 0x6a
    let bobPubOk: bool = bobPub[0] == 0xde && bobPub[1] == 0x9e && bobPub[2] == 0xdb && bobPub[31] == 0x4f
    let sharedOk: bool = ssAlice[0] == 0x4a && ssAlice[1] == 0x5d && ssAlice[2] == 0x9d && ssAlice[3] == 0x5b
        && ssAlice[28] == 0x1e && ssAlice[29] == 0x16 && ssAlice[30] == 0x17 && ssAlice[31] == 0x42
        && ConstantTime.equalBytes(ssAlice, ssBob)
    var zeroPt = Span<u8>(stack: 32)
    var badOut = Span<u8>(stack: 32)
    let lowOrderRejected: bool = !X25519.scalarMult(alicePriv, zeroPt, &badOut)
    expect(okA)
    expect(okB)
    expect(okSA)
    expect(okSB)
    expect(alicePubOk)
    expect(bobPubOk)
    expect(sharedOk)
    expect(lowOrderRejected)
}
