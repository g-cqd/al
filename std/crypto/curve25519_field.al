/// Constant-time `GF(2^255 - 19)` 5 × 51-bit limb field arithmetic (`proven`, `constant_time`, `no_alloc`, `no_recursion`).
///
/// Shared prime-field backend for `al.std.crypto.x25519` (RFC 7748 Curve25519 / X25519).
///
/// ```al
/// var a = Span<u64>(stack: 5)
/// var b = Span<u64>(stack: 5)
/// var c = Span<u64>(stack: 5)
/// a[0] = 19
/// b[0] = 23
/// Field25519.add(a, b, &c)
/// expect(c[0] == 42)
/// ```
proven mod al.std.crypto.curve25519_field

use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// Constant-time `GF(2^255 - 19)` arithmetic in 5 × 51-bit limbs with exact `u128` carry propagation.
pub struct Field25519: Sendable {
    /// 51-bit limb mask (`2^51 - 1`).
    @inline(always)
    pub static fun mask51() -> u64 spec {
        effects constant_time, no_alloc, no_recursion
        ensures result == 0x7FFFF_FFFFFFFF
    } {
        0x7FFFF_FFFFFFFF
    }

    /// Loads 8 little-endian bytes from `b[off ..< off + 8]`.
    @inline(always)
    pub static fun loadLE64(_ b: Span<u8>, at off: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 24 && off + 8 <= b.count
    } {
        let lo: u64 = (b[off] as u64) | ((b[off + 1] as u64) << 8) | ((b[off + 2] as u64) << 16) | ((b[off + 3] as u64) << 24)
        let hi: u64 = ((b[off + 4] as u64) << 32) | ((b[off + 5] as u64) << 40) | ((b[off + 6] as u64) << 48) | ((b[off + 7] as u64) << 56)
        lo | hi
    }

    /// Stores `v` as 8 little-endian bytes at `out[off ..< off + 8]`.
    @inline(always)
    pub static fun storeLE64(out: inout Span<u8>, at off: usize, _ v: u64)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 24 && off + 8 <= out.count
    } {
        for i in 0..8 {
            out[off + i] = ((v >> ((i *% 8) as u64)) & 0xFF) as u8
        }
    }

    /// Decodes 32 little-endian bytes (`u`-coordinate, clearing bit 255 per RFC 7748 §5) into 5 × 51-bit limbs.
    @inline(always)
    pub static fun decodeU(_ src: Span<u8>, dst: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires src.count >= 32 && dst.count >= 5
    } {
        let lo: Simd2<u64> = Simd2<u64>.load(src, at: 0)
        let hi: Simd2<u64> = Simd2<u64>.load(src, at: 16)
        let w0: u64 = lo.lane(0)
        let w1: u64 = lo.lane(1)
        let w2: u64 = hi.lane(0)
        let w3: u64 = hi.lane(1) & 0x7FFF_FFFF_FFFF_FFFF
        let m: u64 = Field25519.mask51()
        dst[0] = w0 & m
        dst[1] = ((w0 >> 51) | (w1 << 13)) & m
        dst[2] = ((w1 >> 38) | (w2 << 26)) & m
        dst[3] = ((w2 >> 25) | (w3 << 39)) & m
        dst[4] = (w3 >> 12) & m
    }

    /// Fully reduces a 5 × 51-bit field element modulo `p = 2^255 - 19` in constant time and writes 32 LE bytes.
    pub static fun encode(_ src: Span<u64>, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires src.count >= 5 && out.count >= 32
    } {
        let m: u64 = Field25519.mask51()
        var h0: u64 = src[0]
        var h1: u64 = src[1]
        var h2: u64 = src[2]
        var h3: u64 = src[3]
        var h4: u64 = src[4]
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
        Simd2<u64>.make(h0 | (h1 << 51), (h1 >> 13) | (h2 << 38)).store(&out, at: 0)
        Simd2<u64>.make((h2 >> 26) | (h3 << 25), (h3 >> 39) | (h4 << 12)).store(&out, at: 16)
    }

    /// Constant-time field addition `out = a + b` unrolled over 5 limbs.
    @inline(always)
    pub static fun add(_ a: Span<u64>, _ b: Span<u64>, out: inout Span<u64>)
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

    /// Constant-time field subtraction `(a - b) mod p` with `2*p` bias.
    @inline(always)
    pub static fun sub(_ a: Span<u64>, _ b: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && b.count >= 5 && out.count >= 5
    } {
        let bias0: u64 = 0xFFFFF_FFFFFFDA
        let biasN: u64 = 0xFFFFF_FFFFFFFE
        out[0] = (a[0] +% bias0) -% b[0]
        out[1] = (a[1] +% biasN) -% b[1]
        out[2] = (a[2] +% biasN) -% b[2]
        out[3] = (a[3] +% biasN) -% b[3]
        out[4] = (a[4] +% biasN) -% b[4]
    }

    /// Constant-time field multiplication `out = (a * b) mod (2^255 - 19)` via exact 64x64->128 products.
    @inline(always)
    pub static fun mul(_ a: Span<u64>, _ b: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && b.count >= 5 && out.count >= 5
    } {
        let a0 = a[0] as u128
        let a1 = a[1] as u128
        let a2 = a[2] as u128
        let a3 = a[3] as u128
        let a4 = a[4] as u128
        let b0 = b[0] as u128
        let b1 = b[1] as u128
        let b2 = b[2] as u128
        let b3 = b[3] as u128
        let b4 = b[4] as u128
        let b1Times19 = (b[1] *% 19) as u128
        let b2Times19 = (b[2] *% 19) as u128
        let b3Times19 = (b[3] *% 19) as u128
        let b4Times19 = (b[4] *% 19) as u128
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
        let c0 = (r0 >> 51) as u64
        out[0] = (r0 & m) as u64
        out[1] = (r1 as u64) +% c0
        out[2] = r2 as u64
        out[3] = r3 as u64
        out[4] = r4 as u64
    }

    /// Constant-time multiplication by Curve25519 constant `a24 = 121_665`.
    @inline(always)
    pub static fun mulA24(_ a: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && out.count >= 5
    } {
        let a24: u128 = 121_665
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

    /// Constant-time dedicated squaring `out = a^2 mod (2^255 - 19)` (15 `umulh` products).
    @inline(always)
    pub static fun square(_ a: Span<u64>, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && out.count >= 5
    } {
        let h0: u64 = a[0]
        let h1: u64 = a[1]
        let h2: u64 = a[2]
        let h3: u64 = a[3]
        let h4: u64 = a[4]
        let a0 = h0 as u128
        let a1 = h1 as u128
        let a2 = h2 as u128
        let a3 = h3 as u128
        let a4 = h4 as u128
        let a0x2 = (h0 << 1) as u128
        let a1x2 = (h1 << 1) as u128
        let a1x38 = (h1 *% 38) as u128
        let a2x38 = (h2 *% 38) as u128
        let a3x38 = (h3 *% 38) as u128
        let a3x19 = (h3 *% 19) as u128
        let a4x19 = (h4 *% 19) as u128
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
        let c0 = (r0 >> 51) as u64
        out[0] = (r0 & m) as u64
        out[1] = (r1 as u64) +% c0
        out[2] = r2 as u64
        out[3] = r3 as u64
        out[4] = r4 as u64
    }

    /// Repeated squaring `out = a^(2^rounds) mod (2^255 - 19)` keeping all 5 limbs register-resident across iterations.
    pub static fun squareN(_ a: Span<u64>, rounds: usize, out: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && out.count >= 5 && rounds >= 1 && rounds <= 128
    } {
        var h0: u64 = a[0]
        var h1: u64 = a[1]
        var h2: u64 = a[2]
        var h3: u64 = a[3]
        var h4: u64 = a[4]
        let m: u128 = 0x7FFFF_FFFFFFFF
        for _ in 0..rounds {
            let a0 = h0 as u128
            let a1 = h1 as u128
            let a2 = h2 as u128
            let a3 = h3 as u128
            let a4 = h4 as u128
            let a0x2 = (h0 << 1) as u128
            let a1x2 = (h1 << 1) as u128
            let a1x38 = (h1 *% 38) as u128
            let a2x38 = (h2 *% 38) as u128
            let a3x38 = (h3 *% 38) as u128
            let t0: u128 = (a0 *% a0) +% (a1x38 *% a4) +% (a2x38 *% a3)
            var t1: u128 = (a0x2 *% a1) +% (a2x38 *% a4) +% (((h3 *% 19) as u128) *% a3)
            var t2: u128 = (a0x2 *% a2) +% (a1 *% a1) +% (a3x38 *% a4)
            var t3: u128 = (a0x2 *% a3) +% (a1x2 *% a2) +% (((h4 *% 19) as u128) *% a4)
            var t4: u128 = (a0x2 *% a4) +% (a1x2 *% a3) +% (a2 *% a2)
            var r0: u128 = t0 & m
            t1 = t1 +% (t0 >> 51)
            let r1: u128 = t1 & m
            t2 = t2 +% (t1 >> 51)
            let r2: u128 = t2 & m
            t3 = t3 +% (t2 >> 51)
            let r3: u128 = t3 & m
            t4 = t4 +% (t3 >> 51)
            let r4: u128 = t4 & m
            r0 = r0 +% ((((t4 >> 51) as u64) *% 19) as u128)
            h0 = (r0 & m) as u64
            h1 = (r1 as u64) +% ((r0 >> 51) as u64)
            h2 = r2 as u64
            h3 = r3 as u64
            h4 = r4 as u64
        }
        out[0] = h0
        out[1] = h1
        out[2] = h2
        out[3] = h3
        out[4] = h4
    }

    /// Unrolled 5-limb constant-time conditional swap (`cswap`).
    @inline(always)
    pub static fun cswap(swap: u64, a: inout Span<u64>, b: inout Span<u64>)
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
}

suite "Field25519 Constant-Time GF(2^255 - 19) Arithmetic" {
    test "decodeU/encode round-trips canonical elements, masks bit 255, and cswap swaps conditionally" {
        var raw = Span<u8>(capacity: 32)
        raw[0] = 9
        raw[31] = 0x80 // bit 255 must be masked per RFC 7748 §5
        var limbs = Span<u64>(capacity: 5)
        var out = Span<u8>(capacity: 32)
        Field25519.decodeU(raw, &limbs)
        Field25519.encode(limbs, &out)
        expect(out[0] == 9 && out[31] == 0)

        var a = Span<u64>(capacity: 5)
        var b = Span<u64>(capacity: 5)
        var prod = Span<u64>(capacity: 5)
        a[0] = 7
        b[0] = 11
        Field25519.mul(a, b, &prod)
        Field25519.encode(prod, &out)
        expect(out[0] == 77 && out[1] == 0)

        Field25519.cswap(swap: 0, &a, &b)
        expect(a[0] == 7 && b[0] == 11)
        Field25519.cswap(swap: 1, &a, &b)
        expect(a[0] == 11 && b[0] == 7)
    }
}
