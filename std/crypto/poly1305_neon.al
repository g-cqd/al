/// 4-way parallel ARM64 NEON Poly1305 kernel (`proven`, `constant_time`, zero heap).
///
/// Implements Goll & Gueron (2015) 4-block parallel Poly1305 modulo `2^130 - 5` using hardware
/// `Simd4<u32>.umull_lo`/`umull_hi` + `Simd2<u64>.umlal_lo`/`umlal_hi` (`UMULL.2D`/`UMLAL.2D`),
/// processing 64 bytes per carry chain.
///
/// ```al
/// expect(Poly1305Neon.quadBlockBytes() == 64)
/// ```
proven mod al.std.crypto.poly1305_neon

use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// Hardware 4-way NEON Poly1305 block engine (64 bytes/iteration via `UMULL.2D` + `UMLAL.2D`).
pub struct Poly1305Neon: Sendable {
    /// Bytes processed per 4-way parallel NEON iteration (`64`).
    pub static fun quadBlockBytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 64
    } { 64 }

    @inline(always)
    private static fun mul26(_ a: Span<u32>, _ b: Span<u32>, out: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && b.count >= 5 && out.count >= 5
    } {
        let a0 = a[0] as u64
        let a1 = a[1] as u64
        let a2 = a[2] as u64
        let a3 = a[3] as u64
        let a4 = a[4] as u64
        let b0 = b[0] as u64
        let b1 = b[1] as u64
        let b2 = b[2] as u64
        let b3 = b[3] as u64
        let b4 = b[4] as u64
        let s1: u64 = b1 *% 5
        let s2: u64 = b2 *% 5
        let s3: u64 = b3 *% 5
        let s4: u64 = b4 *% 5
        let d0: u64 = (a0 *% b0) +% (a1 *% s4) +% (a2 *% s3) +% (a3 *% s2) +% (a4 *% s1)
        var d1: u64 = (a0 *% b1) +% (a1 *% b0) +% (a2 *% s4) +% (a3 *% s3) +% (a4 *% s2)
        var d2: u64 = (a0 *% b2) +% (a1 *% b1) +% (a2 *% b0) +% (a3 *% s4) +% (a4 *% s3)
        var d3: u64 = (a0 *% b3) +% (a1 *% b2) +% (a2 *% b1) +% (a3 *% b0) +% (a4 *% s4)
        var d4: u64 = (a0 *% b4) +% (a1 *% b3) +% (a2 *% b2) +% (a3 *% b1) +% (a4 *% b0)
        var c: u64 = d0 >> 26
        let o0: u64 = d0 & 0x3FF_FFFF
        d1 +%= c
        c = d1 >> 26
        let o1: u64 = d1 & 0x3FF_FFFF
        d2 +%= c
        c = d2 >> 26
        out[2] = (d2 & 0x3FF_FFFF) as u32
        d3 +%= c
        c = d3 >> 26
        out[3] = (d3 & 0x3FF_FFFF) as u32
        d4 +%= c
        c = d4 >> 26
        out[4] = (d4 & 0x3FF_FFFF) as u32
        let f0: u64 = o0 +% (c *% 5)
        out[0] = (f0 & 0x3FF_FFFF) as u32
        out[1] = (o1 +% (f0 >> 26)) as u32
    }

    @inline(always)
    private static fun r44To26(_ lo44: u64, _ mid44: u64, _ hi42: u64, dst: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires dst.count >= 5
    } {
        let m44: u64 = 0x0FFF_FFFF_FFFF
        let m42: u64 = 0x03FF_FFFF_FFFF
        var h0: u64 = lo44
        var h1: u64 = mid44
        var h2: u64 = hi42
        var c: u64 = h1 >> 44
        h1 = h1 & m44
        h2 +%= c
        let c4: u64 = h2 >> 42
        h2 = h2 & m42
        h0 +%= c4 *% 5
        let c0: u64 = h0 >> 44
        h0 = h0 & m44
        h1 +%= c0
        let c1: u64 = h1 >> 44
        h1 = h1 & m44
        h2 +%= c1
        dst[0] = (h0 & 0x3FF_FFFF) as u32
        dst[1] = (((h0 >> 26) | (h1 << 18)) & 0x3FF_FFFF) as u32
        dst[2] = ((h1 >> 8) & 0x3FF_FFFF) as u32
        dst[3] = (((h1 >> 34) | (h2 << 10)) & 0x3FF_FFFF) as u32
        dst[4] = (h2 >> 16) as u32
    }

    @inline(always)
    private static fun pack26To44(a: inout Span<u32>, h: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 5 && h.count >= 3
    } {
        var a0: u32 = a[0]
        var a1: u32 = a[1]
        var a2: u32 = a[2]
        var a3: u32 = a[3]
        var a4: u32 = a[4]
        let c1: u32 = a1 >> 26
        a1 = a1 & 0x3FF_FFFF
        a2 +%= c1
        let c2: u32 = a2 >> 26
        a2 = a2 & 0x3FF_FFFF
        a3 +%= c2
        let c3: u32 = a3 >> 26
        a3 = a3 & 0x3FF_FFFF
        a4 +%= c3
        let c4: u32 = a4 >> 26
        a4 = a4 & 0x3FF_FFFF
        a0 +%= c4 *% 5
        let c0: u32 = a0 >> 26
        a0 = a0 & 0x3FF_FFFF
        a1 +%= c0
        let c1b: u32 = a1 >> 26
        a1 = a1 & 0x3FF_FFFF
        a2 +%= c1b
        h[0] = (a0 as u64) | (((a1 as u64) & 0x3_FFFF) << 26)
        h[1] = ((a1 as u64) >> 18) | ((a2 as u64) << 8) | (((a3 as u64) & 0x3FF) << 34)
        h[2] = ((a3 as u64) >> 10) | ((a4 as u64) << 16)
    }

    @inline(always)
    private static fun neonDot5(
        _ xm0: Simd4<u32>, _ xm1: Simd4<u32>, _ xm2: Simd4<u32>, _ xm3: Simd4<u32>, _ xm4: Simd4<u32>,
        _ k0: Simd4<u32>, _ k1: Simd4<u32>, _ k2: Simd4<u32>, _ k3: Simd4<u32>, _ k4: Simd4<u32>
    ) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
    } {
        var d: Simd2<u64> = xm0.umull_lo(k0).umlal_hi(xm0, k0)
        d = d.umlal_lo(xm1, k1).umlal_hi(xm1, k1)
        d = d.umlal_lo(xm2, k2).umlal_hi(xm2, k2)
        d = d.umlal_lo(xm3, k3).umlal_hi(xm3, k3)
        d.umlal_lo(xm4, k4).umlal_hi(xm4, k4).reduce_add()
    }

    /// Processes `quads * 4` contiguous 16-byte blocks (`quads * 64` bytes) via 4-way NEON `UMULL`/`UMLAL`.
    pub static fun feedQuads(h: inout Span<u64>, _ r: Span<u64>, _ msg: Span<u8>, quads: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 3 && r.count >= 5 && quads <= 15_625_000 && (quads << 6) <= msg.count
    } {
        var r1 = Span<u32>(stack: 5)
        var r2 = Span<u32>(stack: 5)
        var r3 = Span<u32>(stack: 5)
        var r4 = Span<u32>(stack: 5)
        var acc = Span<u32>(stack: 5)
        Poly1305Neon.r44To26(r[0], r[1], r[2], &r1)
        Poly1305Neon.mul26(r1, r1, &r2)
        Poly1305Neon.mul26(r2, r1, &r3)
        Poly1305Neon.mul26(r2, r2, &r4)
        Poly1305Neon.r44To26(h[0], h[1], h[2], &acc)

        let vr0 = Simd4<u32>.make(r4[0], r3[0], r2[0], r1[0])
        let vr1 = Simd4<u32>.make(r4[1], r3[1], r2[1], r1[1])
        let vr2 = Simd4<u32>.make(r4[2], r3[2], r2[2], r1[2])
        let vr3 = Simd4<u32>.make(r4[3], r3[3], r2[3], r1[3])
        let vr4 = Simd4<u32>.make(r4[4], r3[4], r2[4], r1[4])
        let vs1 = Simd4<u32>.make(r4[1] *% 5, r3[1] *% 5, r2[1] *% 5, r1[1] *% 5)
        let vs2 = Simd4<u32>.make(r4[2] *% 5, r3[2] *% 5, r2[2] *% 5, r1[2] *% 5)
        let vs3 = Simd4<u32>.make(r4[3] *% 5, r3[3] *% 5, r2[3] *% 5, r1[3] *% 5)
        let vs4 = Simd4<u32>.make(r4[4] *% 5, r3[4] *% 5, r2[4] *% 5, r1[4] *% 5)

        var a0: u32 = acc[0]
        var a1: u32 = acc[1]
        var a2: u32 = acc[2]
        var a3: u32 = acc[3]
        var a4: u32 = acc[4]
        let m26: u64 = 0x3FF_FFFF
        let hb24: u64 = (1 as u64) << 24
        for q in 0..quads {
            let base: usize = q << 6
            let v0: Simd2<u64> = Simd2<u64>.load(msg, at: base)
            let v1: Simd2<u64> = Simd2<u64>.load(msg, at: base +% 16)
            let v2: Simd2<u64> = Simd2<u64>.load(msg, at: base +% 32)
            let v3: Simd2<u64> = Simd2<u64>.load(msg, at: base +% 48)
            let l00: u64 = v0.lane(0)
            let l01: u64 = v0.lane(1)
            let l10: u64 = v1.lane(0)
            let l11: u64 = v1.lane(1)
            let l20: u64 = v2.lane(0)
            let l21: u64 = v2.lane(1)
            let l30: u64 = v3.lane(0)
            let l31: u64 = v3.lane(1)
            let xm0 = Simd4<u32>.make((l00 & m26) as u32 +% a0, (l10 & m26) as u32, (l20 & m26) as u32, (l30 & m26) as u32)
            let xm1 = Simd4<u32>.make(((l00 >> 26) & m26) as u32 +% a1, ((l10 >> 26) & m26) as u32, ((l20 >> 26) & m26) as u32, ((l30 >> 26) & m26) as u32)
            let xm2 = Simd4<u32>.make((((l00 >> 52) | (l01 << 12)) & m26) as u32 +% a2, (((l10 >> 52) | (l11 << 12)) & m26) as u32, (((l20 >> 52) | (l21 << 12)) & m26) as u32, (((l30 >> 52) | (l31 << 12)) & m26) as u32)
            let xm3 = Simd4<u32>.make(((l01 >> 14) & m26) as u32 +% a3, ((l11 >> 14) & m26) as u32, ((l21 >> 14) & m26) as u32, ((l31 >> 14) & m26) as u32)
            let xm4 = Simd4<u32>.make(((l01 >> 40) | hb24) as u32 +% a4, ((l11 >> 40) | hb24) as u32, ((l21 >> 40) | hb24) as u32, ((l31 >> 40) | hb24) as u32)

            let s0: u64 = Poly1305Neon.neonDot5(xm0, xm1, xm2, xm3, xm4, vr0, vs4, vs3, vs2, vs1)
            let s1: u64 = Poly1305Neon.neonDot5(xm0, xm1, xm2, xm3, xm4, vr1, vr0, vs4, vs3, vs2) +% (s0 >> 26)
            let s2: u64 = Poly1305Neon.neonDot5(xm0, xm1, xm2, xm3, xm4, vr2, vr1, vr0, vs4, vs3) +% (s1 >> 26)
            let s3: u64 = Poly1305Neon.neonDot5(xm0, xm1, xm2, xm3, xm4, vr3, vr2, vr1, vr0, vs4) +% (s2 >> 26)
            let s4: u64 = Poly1305Neon.neonDot5(xm0, xm1, xm2, xm3, xm4, vr4, vr3, vr2, vr1, vr0) +% (s3 >> 26)
            let n0: u64 = (s0 & m26) +% ((s4 >> 26) *% 5)
            a0 = (n0 & m26) as u32
            a1 = ((s1 & m26) +% (n0 >> 26)) as u32
            a2 = (s2 & m26) as u32
            a3 = (s3 & m26) as u32
            a4 = (s4 & m26) as u32
        }
        acc[0] = a0
        acc[1] = a1
        acc[2] = a2
        acc[3] = a3
        acc[4] = a4
        Poly1305Neon.pack26To44(&acc, &h)
        ConstantTime.wipe(&r1)
        ConstantTime.wipe(&r2)
        ConstantTime.wipe(&r3)
        ConstantTime.wipe(&r4)
        ConstantTime.wipe(&acc)
    }
}

suite "al.std.crypto.poly1305_neon — 4-Way Parallel NEON Accumulator Sanity & Mutation Resistance" {
    test "feedQuads updates 44-bit limbs deterministically and detects 1-bit message mutation" {
        var r44: Span<u64> = [0x0123_4567_89AB, 0x0FED_CBA9_8765, 0x0011_2233_4455, 0, 0]
        var msg = Span<u8>(stack: 128)
        for i in 0..128 { msg[i] = (i as u8) +% 1 }
        var h1: Span<u64> = [0, 0, 0]
        var h2: Span<u64> = [0, 0, 0]
        Poly1305Neon.feedQuads(&h1, r44, msg, quads: 2)
        Poly1305Neon.feedQuads(&h2, r44, msg, quads: 2)
        expect(h1[0] == h2[0] && h1[1] == h2[1] && h1[2] == h2[2] && (h1[0] | h1[1] | h1[2]) != 0)

        msg[63] ^= 1
        var h3: Span<u64> = [0, 0, 0]
        Poly1305Neon.feedQuads(&h3, r44, msg, quads: 2)
        expect(h3[0] != h1[0] || h3[1] != h1[1] || h3[2] != h1[2])
    }
}
