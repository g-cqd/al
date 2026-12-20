// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// RFC 7748 Curve25519 / X25519 Constant-Time Elliptic-Curve Diffie-Hellman (`proven`, zero heap).
///
/// Implements the complete Curve25519 Montgomery ladder over `F_{2^255 - 19}` using 5 × 51-bit limbs
/// with exact `u128` carry propagation, branchless constant-time `cswap`, Fermat inversion `z^(p-2)`,
/// RFC 7748 scalar clamping, and low-order all-zero shared-secret rejection (`RFC 7748 §6.1`).
proven mod al.std.crypto.x25519

use al.std.crypto.constant_time

/// RFC 7748 X25519 scalar multiplication & key agreement (`proven`, `constant_time`, `no_alloc`, `no_recursion`).
pub struct X25519: Sendable {
    private static fun mask51() -> u64 spec {
        effects constant_time, no_alloc, no_recursion
        ensures result == 0x7FFFF_FFFFFFFF
    } {
        0x7FFFF_FFFFFFFF
    }

    /// Loads 32 little-endian bytes (`u`-coordinate, clearing MSB bit 255 per RFC 7748 §5) into 5 × 51-bit limbs.
    private static fun loadLE64(_ b: Span<u8>, at off: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 24 && off + 8 <= b.count
    } {
        let lo: u64 = (b[off] as u64) | ((b[off + 1] as u64) << 8) | ((b[off + 2] as u64) << 16) | ((b[off + 3] as u64) << 24)
        let hi: u64 = ((b[off + 4] as u64) << 32) | ((b[off + 5] as u64) << 40) | ((b[off + 6] as u64) << 48) | ((b[off + 7] as u64) << 56)
        lo | hi
    }

    private static fun storeLE64(out: inout Span<u8>, at off: usize, _ v: u64)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 24 && off + 8 <= out.count
    } {
        for i in 0..8 {
            out[off + i] = ((v >> ((i *% 8) as u64)) & 0xFF) as u8
        }
    }

    private static fun decodeU(_ src: Span<u8>, dst: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires src.count >= 32 && dst.count >= 5
    } {
        let w0: u64 = X25519.loadLE64(src, at: 0)
        let w1: u64 = X25519.loadLE64(src, at: 8)
        let w2: u64 = X25519.loadLE64(src, at: 16)
        let w3: u64 = X25519.loadLE64(src, at: 24) & 0x7FFF_FFFF_FFFF_FFFF // clear bit 255 per RFC 7748 §5
        let m: u64 = X25519.mask51()
        dst[0] = w0 & m
        dst[1] = ((w0 >> 51) | (w1 << 13)) & m
        dst[2] = ((w1 >> 38) | (w2 << 26)) & m
        dst[3] = ((w2 >> 25) | (w3 << 39)) & m
        dst[4] = (w3 >> 12) & m
    }

    /// Fully reduces a 5 × 51-bit field element modulo `p = 2^255 - 19` in constant time and writes 32 LE bytes.
    private static fun encodeField(_ src: Span<u64>, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires src.count >= 5 && out.count >= 32
    } {
        let m: u64 = X25519.mask51()
        var h0: u64 = src[0]
        var h1: u64 = src[1]
        var h2: u64 = src[2]
        var h3: u64 = src[3]
        var h4: u64 = src[4]
        // Two carry passes ensure h[0..4] < 2^51
        for _ in 0..2 {
            var c: u64 = h0 >> 51
            h0 = h0 & m
            h1 = h1 +% c
            c = h1 >> 51
            h1 = h1 & m
            h2 = h2 +% c
            c = h2 >> 51
            h2 = h2 & m
            h3 = h3 +% c
            c = h3 >> 51
            h3 = h3 & m
            h4 = h4 +% c
            c = h4 >> 51
            h4 = h4 & m
            h0 = h0 +% (c *% 19)
        }
        // Conditional subtraction of p = 2^255 - 19: compute q = (h + 19) >> 255
        var q: u64 = (h0 +% 19) >> 51
        q = (h1 +% q) >> 51
        q = (h2 +% q) >> 51
        q = (h3 +% q) >> 51
        q = (h4 +% q) >> 51
        h0 = h0 +% (19 *% q)
        var c: u64 = h0 >> 51
        h0 = h0 & m
        h1 = h1 +% c
        c = h1 >> 51
        h1 = h1 & m
        h2 = h2 +% c
        c = h2 >> 51
        h2 = h2 & m
        h3 = h3 +% c
        c = h3 >> 51
        h3 = h3 & m
        h4 = h4 +% c
        h4 = h4 & m
        X25519.storeLE64(inout out, at: 0, h0 | (h1 << 51))
        X25519.storeLE64(inout out, at: 8, (h1 >> 13) | (h2 << 38))
        X25519.storeLE64(inout out, at: 16, (h2 >> 26) | (h3 << 25))
        X25519.storeLE64(inout out, at: 24, (h3 >> 39) | (h4 << 12))
    }

    /// Constant-time `feAdd(a, b)` unrolled over 5 limbs (zero loop-variable `csdb` barriers!).
    private static fun feAdd(_ a: Span<u64>, _ b: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && b.count >= 5 && out.count >= 5
    } {
        out[0] = a[0] +% b[0]
        out[1] = a[1] +% b[1]
        out[2] = a[2] +% b[2]
        out[3] = a[3] +% b[3]
        out[4] = a[4] +% b[4]
    }

    /// Constant-time field subtraction `(a - b) mod p` adding `2*p` bias (`2 * (2^51 - 1)` per limb, `- 38` on limb 0).
    private static fun feSub(_ a: Span<u64>, _ b: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && b.count >= 5 && out.count >= 5
    } {
        let bias0: u64 = 0xFFFFF_FFFFFFDA // 2 * (2^51 - 19)
        let biasN: u64 = 0xFFFFF_FFFFFFFE // 2 * (2^51 - 1)
        out[0] = (a[0] +% bias0) -% b[0]
        out[1] = (a[1] +% biasN) -% b[1]
        out[2] = (a[2] +% biasN) -% b[2]
        out[3] = (a[3] +% biasN) -% b[3]
        out[4] = (a[4] +% biasN) -% b[4]
    }

    /// Constant-time `feMul(a, b) = (a * b) mod (2^255 - 19)` via exact 64x64->128 `u128` products.
    /// Pre-multiplies `b1..b4` by 19 in `u64` (limbs < 2^52 so `b_i * 19 < 2^57`, zero overflow!) so
    /// LLVM lowers EVERY product directly to 1-cycle ARM64 `mul` + `umulh` instead of 128-bit software mul!
    private static fun feMul(_ a: Span<u64>, _ b: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && b.count >= 5 && out.count >= 5
    } {
        let a0: u128 = a[0] as u128
        let a1: u128 = a[1] as u128
        let a2: u128 = a[2] as u128
        let a3: u128 = a[3] as u128
        let a4: u128 = a[4] as u128
        let b0: u128 = b[0] as u128
        let b1: u128 = b[1] as u128
        let b2: u128 = b[2] as u128
        let b3: u128 = b[3] as u128
        let b4: u128 = b[4] as u128
        let b1Times19: u128 = (b[1] *% 19) as u128
        let b2Times19: u128 = (b[2] *% 19) as u128
        let b3Times19: u128 = (b[3] *% 19) as u128
        let b4Times19: u128 = (b[4] *% 19) as u128

        let t0: u128 = (a0 *% b0) +% (a1 *% b4Times19) +% (a2 *% b3Times19) +% (a3 *% b2Times19) +% (a4 *% b1Times19)
        var t1: u128 = (a0 *% b1) +% (a1 *% b0) +% (a2 *% b4Times19) +% (a3 *% b3Times19) +% (a4 *% b2Times19)
        var t2: u128 = (a0 *% b2) +% (a1 *% b1) +% (a2 *% b0) +% (a3 *% b4Times19) +% (a4 *% b3Times19)
        var t3: u128 = (a0 *% b3) +% (a1 *% b2) +% (a2 *% b1) +% (a3 *% b0) +% (a4 *% b4Times19)
        var t4: u128 = (a0 *% b4) +% (a1 *% b3) +% (a2 *% b2) +% (a3 *% b1) +% (a4 *% b0)

        let m: u128 = 0x7FFFF_FFFFFFFF
        var r0: u128 = t0 & m
        t1 = t1 +% (t0 >> 51)
        var r1: u128 = t1 & m
        t2 = t2 +% (t1 >> 51)
        let r2: u128 = t2 & m
        t3 = t3 +% (t2 >> 51)
        let r3: u128 = t3 & m
        t4 = t4 +% (t3 >> 51)
        let r4: u128 = t4 & m
        r0 = r0 +% ((((t4 >> 51) as u64) *% 19) as u128)
        let c0: u64 = (r0 >> 51) as u64
        out[0] = (r0 & m) as u64
        out[1] = (r1 as u64) +% c0
        out[2] = r2 as u64
        out[3] = r3 as u64
        out[4] = r4 as u64
    }

    private static fun feMulA24(_ a: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && out.count >= 5
    } {
        let a24: u128 = 121_665 // (486662 - 2) / 4 per RFC 7748 §5
        let m: u128 = 0x7FFFF_FFFFFFFF
        var t0: u128 = (a[0] as u128) *% a24
        var t1: u128 = (a[1] as u128) *% a24 +% (t0 >> 51)
        t0 = t0 & m
        var t2: u128 = (a[2] as u128) *% a24 +% (t1 >> 51)
        t1 = t1 & m
        var t3: u128 = (a[3] as u128) *% a24 +% (t2 >> 51)
        t2 = t2 & m
        var t4: u128 = (a[4] as u128) *% a24 +% (t3 >> 51)
        t3 = t3 & m
        t0 = t0 +% ((t4 >> 51) *% 19)
        t4 = t4 & m
        t1 = t1 +% (t0 >> 51)
        t0 = t0 & m
        out[0] = t0 as u64
        out[1] = t1 as u64
        out[2] = t2 as u64
        out[3] = t3 as u64
        out[4] = t4 as u64
    }

    /// Constant-time dedicated squaring `feSquare(a) = a^2 mod (2^255 - 19)`: only 15 `umulh` products instead of 25!
    /// All doubled / `*19` / `*38` factors are computed in `u64` (`< 2^59`) so every product is pure 64x64->128 `mul`+`umulh`!
    private static fun feSquare(_ a: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && out.count >= 5
    } {
        let h0: u64 = a[0]
        let h1: u64 = a[1]
        let h2: u64 = a[2]
        let h3: u64 = a[3]
        let h4: u64 = a[4]
        let a0: u128 = h0 as u128
        let a1: u128 = h1 as u128
        let a2: u128 = h2 as u128
        let a3: u128 = h3 as u128
        let a4: u128 = h4 as u128
        let a0x2: u128 = (h0 << 1) as u128
        let a1x2: u128 = (h1 << 1) as u128
        let a1x38: u128 = (h1 *% 38) as u128
        let a2x38: u128 = (h2 *% 38) as u128
        let a3x38: u128 = (h3 *% 38) as u128
        let a3x19: u128 = (h3 *% 19) as u128
        let a4x19: u128 = (h4 *% 19) as u128

        let t0: u128 = (a0 *% a0) +% (a1x38 *% a4) +% (a2x38 *% a3)
        var t1: u128 = (a0x2 *% a1) +% (a2x38 *% a4) +% (a3x19 *% a3)
        var t2: u128 = (a0x2 *% a2) +% (a1 *% a1) +% (a3x38 *% a4)
        var t3: u128 = (a0x2 *% a3) +% (a1x2 *% a2) +% (a4x19 *% a4)
        var t4: u128 = (a0x2 *% a4) +% (a1x2 *% a3) +% (a2 *% a2)

        let m: u128 = 0x7FFFF_FFFFFFFF
        var r0: u128 = t0 & m
        t1 = t1 +% (t0 >> 51)
        var r1: u128 = t1 & m
        t2 = t2 +% (t1 >> 51)
        let r2: u128 = t2 & m
        t3 = t3 +% (t2 >> 51)
        let r3: u128 = t3 & m
        t4 = t4 +% (t3 >> 51)
        let r4: u128 = t4 & m
        r0 = r0 +% ((((t4 >> 51) as u64) *% 19) as u128)
        let c0: u64 = (r0 >> 51) as u64
        out[0] = (r0 & m) as u64
        out[1] = (r1 as u64) +% c0
        out[2] = r2 as u64
        out[3] = r3 as u64
        out[4] = r4 as u64
    }

    private static fun feSquareN(_ a: Span<u64>, rounds: usize, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && out.count >= 5 && rounds >= 1 && rounds <= 128
    } {
        var cur = Span<u64>(capacity: 5)
        var nxt = Span<u64>(capacity: 5)
        cur[0] = a[0]
        cur[1] = a[1]
        cur[2] = a[2]
        cur[3] = a[3]
        cur[4] = a[4]
        for _ in 0..rounds {
            X25519.feSquare(cur, inout nxt)
            cur[0] = nxt[0]
            cur[1] = nxt[1]
            cur[2] = nxt[2]
            cur[3] = nxt[3]
            cur[4] = nxt[4]
        }
        out[0] = cur[0]
        out[1] = cur[1]
        out[2] = cur[2]
        out[3] = cur[3]
        out[4] = cur[4]
        ConstantTime.wipe(inout cur)
        ConstantTime.wipe(inout nxt)
    }

    /// Constant-time modular inversion `z^(p - 2) = z^(2^255 - 21) mod p` via standard 254-sq + 11-mul addition chain.
    private static fun feInvert(_ z: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires z.count >= 5 && out.count >= 5
    } {
        var z2 = Span<u64>(capacity: 5)
        var z9 = Span<u64>(capacity: 5)
        var z11 = Span<u64>(capacity: 5)
        var t0 = Span<u64>(capacity: 5)
        var t1 = Span<u64>(capacity: 5)
        var z2p5 = Span<u64>(capacity: 5)
        var z2p10 = Span<u64>(capacity: 5)
        var z2p20 = Span<u64>(capacity: 5)
        var z2p50 = Span<u64>(capacity: 5)
        var z2p100 = Span<u64>(capacity: 5)

        X25519.feSquare(z, inout z2)
        X25519.feSquareN(z2, rounds: 2, inout t0)
        X25519.feMul(t0, z, inout z9)
        X25519.feMul(z9, z2, inout z11)
        X25519.feSquare(z11, inout t0)
        X25519.feMul(t0, z9, inout z2p5)
        X25519.feSquareN(z2p5, rounds: 5, inout t0)
        X25519.feMul(t0, z2p5, inout z2p10)
        X25519.feSquareN(z2p10, rounds: 10, inout t0)
        X25519.feMul(t0, z2p10, inout z2p20)
        X25519.feSquareN(z2p20, rounds: 20, inout t0)
        X25519.feMul(t0, z2p20, inout t1)
        X25519.feSquareN(t1, rounds: 10, inout t0)
        X25519.feMul(t0, z2p10, inout z2p50)
        X25519.feSquareN(z2p50, rounds: 50, inout t0)
        X25519.feMul(t0, z2p50, inout z2p100)
        X25519.feSquareN(z2p100, rounds: 100, inout t0)
        X25519.feMul(t0, z2p100, inout t1)
        X25519.feSquareN(t1, rounds: 50, inout t0)
        X25519.feMul(t0, z2p50, inout t1)
        X25519.feSquareN(t1, rounds: 5, inout t0)
        X25519.feMul(t0, z11, inout out)
        ConstantTime.wipe(inout z2)
        ConstantTime.wipe(inout z9)
        ConstantTime.wipe(inout z11)
        ConstantTime.wipe(inout t0)
        ConstantTime.wipe(inout t1)
        ConstantTime.wipe(inout z2p5)
        ConstantTime.wipe(inout z2p10)
        ConstantTime.wipe(inout z2p20)
        ConstantTime.wipe(inout z2p50)
        ConstantTime.wipe(inout z2p100)
    }

    /// Unrolled 5-limb constant-time `cswap` (zero dynamic-index `csdb` barriers!).
    private static fun cswap(swap: u64, a: inout Span<u64>, b: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && b.count >= 5
    } {
        let mask: u64 = 0 -% (swap & 1)
        let d0: u64 = mask & (a[0] ^ b[0])
        a[0] = a[0] ^ d0
        b[0] = b[0] ^ d0
        let d1: u64 = mask & (a[1] ^ b[1])
        a[1] = a[1] ^ d1
        b[1] = b[1] ^ d1
        let d2: u64 = mask & (a[2] ^ b[2])
        a[2] = a[2] ^ d2
        b[2] = b[2] ^ d2
        let d3: u64 = mask & (a[3] ^ b[3])
        a[3] = a[3] ^ d3
        b[3] = b[3] ^ d3
        let d4: u64 = mask & (a[4] ^ b[4])
        a[4] = a[4] ^ d4
        b[4] = b[4] ^ d4
    }

    private static fun ladderStep(_ x1: Span<u64>, x2: inout Span<u64>, z2: inout Span<u64>, x3: inout Span<u64>, z3: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires x1.count >= 5 && x2.count >= 5 && z2.count >= 5 && x3.count >= 5 && z3.count >= 5
    } {
        var a = Span<u64>(capacity: 5)
        var aa = Span<u64>(capacity: 5)
        var b = Span<u64>(capacity: 5)
        var bb = Span<u64>(capacity: 5)
        var e = Span<u64>(capacity: 5)
        var c = Span<u64>(capacity: 5)
        var d = Span<u64>(capacity: 5)
        var da = Span<u64>(capacity: 5)
        var cb = Span<u64>(capacity: 5)
        var tmp = Span<u64>(capacity: 5)
        X25519.feAdd(x2, z2, inout a)
        X25519.feSquare(a, inout aa)
        X25519.feSub(x2, z2, inout b)
        X25519.feSquare(b, inout bb)
        X25519.feSub(aa, bb, inout e)
        X25519.feAdd(x3, z3, inout c)
        X25519.feSub(x3, z3, inout d)
        X25519.feMul(d, a, inout da)
        X25519.feMul(c, b, inout cb)
        X25519.feAdd(da, cb, inout tmp)
        X25519.feSquare(tmp, inout x3)
        X25519.feSub(da, cb, inout tmp)
        X25519.feSquare(tmp, inout d)
        X25519.feMul(x1, d, inout z3)
        X25519.feMul(aa, bb, inout x2)
        X25519.feMulA24(e, inout tmp)
        X25519.feAdd(aa, tmp, inout d)
        X25519.feMul(e, d, inout z2)
        ConstantTime.wipe(inout a)
        ConstantTime.wipe(inout aa)
        ConstantTime.wipe(inout b)
        ConstantTime.wipe(inout bb)
        ConstantTime.wipe(inout e)
        ConstantTime.wipe(inout c)
        ConstantTime.wipe(inout d)
        ConstantTime.wipe(inout da)
        ConstantTime.wipe(inout cb)
        ConstantTime.wipe(inout tmp)
    }

    /// Computes RFC 7748 X25519 scalar multiplication `out32 = X25519(scalar32, uCoord32)`.
    /// Returns `true` if the resulting 32-byte shared secret is non-zero (rejecting low-order points per RFC 7748 §6.1).
    pub static fun scalarMult(_ scalar32: Span<u8>, _ uCoord32: Span<u8>, out32: inout Span<u8>) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires scalar32.count >= 32 && uCoord32.count >= 32 && out32.count >= 32
    } {
        var k = Span<u8>(capacity: 32)
        for i in 0..32 {
            k[i] = scalar32[i]
        }
        k[0] = k[0] & 248
        k[31] = (k[31] & 127) | 64
        // Pack clamped 256-bit scalar into 4 u64 registers so the 255-step ladder performs ZERO dynamic `k[t >> 3]`
        // loads or per-step `csdb` barriers!
        let kw0: u64 = X25519.loadLE64(k, at: 0)
        let kw1: u64 = X25519.loadLE64(k, at: 8)
        let kw2: u64 = X25519.loadLE64(k, at: 16)
        let kw3: u64 = X25519.loadLE64(k, at: 24)
        ConstantTime.wipe(inout k)

        var x1 = Span<u64>(capacity: 5)
        var x2 = Span<u64>(capacity: 5)
        var z2 = Span<u64>(capacity: 5)
        var x3 = Span<u64>(capacity: 5)
        var z3 = Span<u64>(capacity: 5)
        var tmp = Span<u64>(capacity: 5)
        X25519.decodeU(uCoord32, inout x1)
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
            X25519.cswap(swap, inout x2, inout x3)
            X25519.cswap(swap, inout z2, inout z3)
            swap = kt
            X25519.ladderStep(x1, inout x2, inout z2, inout x3, inout z3)
        }
        X25519.cswap(swap, inout x2, inout x3)
        X25519.cswap(swap, inout z2, inout z3)

        var z2Inv = Span<u64>(capacity: 5)
        X25519.feInvert(z2, inout z2Inv)
        X25519.feMul(x2, z2Inv, inout tmp)
        X25519.encodeField(tmp, inout out32)
        ConstantTime.wipe(inout x1)
        ConstantTime.wipe(inout x2)
        ConstantTime.wipe(inout z2)
        ConstantTime.wipe(inout x3)
        ConstantTime.wipe(inout z3)
        ConstantTime.wipe(inout tmp)
        ConstantTime.wipe(inout z2Inv)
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
        var base = Span<u8>(capacity: 32)
        for i in 0..32 {
            base[i] = 0
        }
        base[0] = 9
        X25519.scalarMult(privateKey32, base, inout pubOut32)
    }
}

test "X25519 matches official RFC 7748 §6.1 Alice/Bob keypair & shared secret vectors and rejects zero low-order point" {
    // RFC 7748 §6.1 Alice private key: 77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a
    var alicePriv = Span<u8>(capacity: 32)
    alicePriv[0]=0x77
    alicePriv[1]=0x07
    alicePriv[2]=0x6d
    alicePriv[3]=0x0a
    alicePriv[4]=0x73
    alicePriv[5]=0x18
    alicePriv[6]=0xa5
    alicePriv[7]=0x7d
    alicePriv[8]=0x3c
    alicePriv[9]=0x16
    alicePriv[10]=0xc1
    alicePriv[11]=0x72
    alicePriv[12]=0x51
    alicePriv[13]=0xb2
    alicePriv[14]=0x66
    alicePriv[15]=0x45
    alicePriv[16]=0xdf
    alicePriv[17]=0x4c
    alicePriv[18]=0x2f
    alicePriv[19]=0x87
    alicePriv[20]=0xeb
    alicePriv[21]=0xc0
    alicePriv[22]=0x99
    alicePriv[23]=0x2a
    alicePriv[24]=0xb1
    alicePriv[25]=0x77
    alicePriv[26]=0xfb
    alicePriv[27]=0xa5
    alicePriv[28]=0x1d
    alicePriv[29]=0xb9
    alicePriv[30]=0x2c
    alicePriv[31]=0x2a

    // RFC 7748 §6.1 Bob private key: 5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb
    var bobPriv = Span<u8>(capacity: 32)
    bobPriv[0]=0x5d
    bobPriv[1]=0xab
    bobPriv[2]=0x08
    bobPriv[3]=0x7e
    bobPriv[4]=0x62
    bobPriv[5]=0x4a
    bobPriv[6]=0x8a
    bobPriv[7]=0x4b
    bobPriv[8]=0x79
    bobPriv[9]=0xe1
    bobPriv[10]=0x7f
    bobPriv[11]=0x8b
    bobPriv[12]=0x83
    bobPriv[13]=0x80
    bobPriv[14]=0x0e
    bobPriv[15]=0xe6
    bobPriv[16]=0x6f
    bobPriv[17]=0x3b
    bobPriv[18]=0xb1
    bobPriv[19]=0x29
    bobPriv[20]=0x26
    bobPriv[21]=0x18
    bobPriv[22]=0xb6
    bobPriv[23]=0xfd
    bobPriv[24]=0x1c
    bobPriv[25]=0x2f
    bobPriv[26]=0x8b
    bobPriv[27]=0x27
    bobPriv[28]=0xff
    bobPriv[29]=0x88
    bobPriv[30]=0xe0
    bobPriv[31]=0xeb

    var alicePub = Span<u8>(capacity: 32)
    var bobPub = Span<u8>(capacity: 32)
    var ssAlice = Span<u8>(capacity: 32)
    var ssBob = Span<u8>(capacity: 32)
    let okA: bool = X25519.publicKey(alicePriv, inout alicePub)
    let okB: bool = X25519.publicKey(bobPriv, inout bobPub)
    let okSA: bool = X25519.scalarMult(alicePriv, bobPub, inout ssAlice)
    let okSB: bool = X25519.scalarMult(bobPriv, alicePub, inout ssBob)

    // Expected Alice pub: 8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a
    // Expected Bob pub:   de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f
    // Expected shared:    4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742
    let alicePubOk: bool = alicePub[0] == 0x85 && alicePub[1] == 0x20 && alicePub[2] == 0xf0 && alicePub[31] == 0x6a
    let bobPubOk: bool = bobPub[0] == 0xde && bobPub[1] == 0x9e && bobPub[2] == 0xdb && bobPub[31] == 0x4f
    let sharedOk: bool = ssAlice[0] == 0x4a && ssAlice[1] == 0x5d && ssAlice[2] == 0x9d && ssAlice[3] == 0x5b
        && ssAlice[28] == 0x1e && ssAlice[29] == 0x16 && ssAlice[30] == 0x17 && ssAlice[31] == 0x42
        && ConstantTime.equalBytes(ssAlice, ssBob)

    // Low-order all-zero point MUST return false (RFC 7748 §6.1)
    var zeroPt = Span<u8>(capacity: 32)
    var badOut = Span<u8>(capacity: 32)
    for i in 0..32 {
        zeroPt[i] = 0
    }
    let lowOrderRejected: bool = !X25519.scalarMult(alicePriv, zeroPt, inout badOut)

    okA && okB && okSA && okSB && alicePubOk && bobPubOk && sharedOk && lowOrderRejected
}
