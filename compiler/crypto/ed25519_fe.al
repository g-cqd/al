/// C11-Seed-Safe `GF(2^255 - 19)` 10 × 26/25-bit Ref10 Prime Field Arithmetic (`proven mod`, `no_alloc`, `no_recursion`).
/// Stores signed 26/25-bit Ref10 limbs as two's-complement bit-patterns in `Span<u64>` (100% ISO C11 `-Wpedantic -Werror` safe, zero `u128`, zero `al.std.*`).
proven mod compiler.crypto.ed25519_fe

/// Ref10 `2^25.5`-radix field arithmetic over `GF(2^255 - 19)` for `Ed25519Verify`.
pub struct Ed25519Fe: Sendable {
    pub static fun loadLe32(_ s: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion; requires off <= 60 && off + 4 <= s.count } {
        (s[off] as u64) | ((s[off + 1] as u64) << 8) | ((s[off + 2] as u64) << 16) | ((s[off + 3] as u64) << 24)
    }

    pub static fun loadLe64(_ s: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion; requires off <= 56 && off + 8 <= s.count } {
        Ed25519Fe.loadLe32(s, at: off) | (Ed25519Fe.loadLe32(s, at: off + 4) << 32)
    }

    pub static fun storeLe64(out: inout Span<u8>, at off: usize, _ v: u64)
    spec { effects no_alloc, no_recursion; requires off <= 56 && off + 8 <= out.count } {
        for i in 0..8 { out[off + i] = ((v >> ((i * 8) as u64)) & 0xFF) as u8 }
    }

    private static fun load3Le(_ s: Span<u8>, at off: usize) -> i64
    spec { effects no_alloc, no_recursion; requires off <= 29 && off + 3 <= s.count } {
        ((s[off] as u64) | ((s[off + 1] as u64) << 8) | ((s[off + 2] as u64) << 16)) as i64
    }

    pub static fun zero(h: inout Span<u64>, off: usize)
    spec { effects no_alloc, no_recursion; requires off <= 30 && off + 10 <= h.count } {
        for i in 0..10 { h[off + i] = 0 }
    }

    pub static fun copy(_ f: Span<u64>, fOff: usize, h: inout Span<u64>, hOff: usize)
    spec { effects no_alloc, no_recursion; requires fOff <= 30 && fOff + 10 <= f.count && hOff <= 30 && hOff + 10 <= h.count } {
        for i in 0..10 { h[hOff + i] = f[fOff + i] }
    }

    pub static fun add(_ f: Span<u64>, fOff: usize, _ g: Span<u64>, gOff: usize, h: inout Span<u64>, hOff: usize)
    spec { effects no_alloc, no_recursion; requires fOff <= 30 && fOff + 10 <= f.count && gOff <= 30 && gOff + 10 <= g.count && hOff <= 30 && hOff + 10 <= h.count } {
        for i in 0..10 { h[hOff + i] = ((f[fOff + i] as i64) +% (g[gOff + i] as i64)) as u64 }
    }

    pub static fun sub(_ f: Span<u64>, fOff: usize, _ g: Span<u64>, gOff: usize, h: inout Span<u64>, hOff: usize)
    spec { effects no_alloc, no_recursion; requires fOff <= 30 && fOff + 10 <= f.count && gOff <= 30 && gOff + 10 <= g.count && hOff <= 30 && hOff + 10 <= h.count } {
        for i in 0..10 { h[hOff + i] = ((f[fOff + i] as i64) -% (g[gOff + i] as i64)) as u64 }
    }

    pub static fun neg(_ f: Span<u64>, fOff: usize, h: inout Span<u64>, hOff: usize)
    spec { effects no_alloc, no_recursion; requires fOff <= 30 && fOff + 10 <= f.count && hOff <= 30 && hOff + 10 <= h.count } {
        for i in 0..10 { h[hOff + i] = (0 -% (f[fOff + i] as i64)) as u64 }
    }

    pub static fun carry(h: inout Span<u64>, off: usize)
    spec { effects no_alloc, no_recursion; requires off <= 30 && off + 10 <= h.count } {
        var h0 = h[off] as i64
        var h1 = h[off + 1] as i64
        var h2 = h[off + 2] as i64
        var h3 = h[off + 3] as i64
        var h4 = h[off + 4] as i64
        var h5 = h[off + 5] as i64
        var h6 = h[off + 6] as i64
        var h7 = h[off + 7] as i64
        var h8 = h[off + 8] as i64
        var h9 = h[off + 9] as i64
        var c: i64 = (h0 +% (1 << 25)) >> 26
        h1 +%= c
        h0 -%= c << 26
        c = (h4 +% (1 << 25)) >> 26
        h5 +%= c
        h4 -%= c << 26
        c = (h1 +% (1 << 24)) >> 25
        h2 +%= c
        h1 -%= c << 25
        c = (h5 +% (1 << 24)) >> 25
        h6 +%= c
        h5 -%= c << 25
        c = (h2 +% (1 << 25)) >> 26
        h3 +%= c
        h2 -%= c << 26
        c = (h6 +% (1 << 25)) >> 26
        h7 +%= c
        h6 -%= c << 26
        c = (h3 +% (1 << 24)) >> 25
        h4 +%= c
        h3 -%= c << 25
        c = (h7 +% (1 << 24)) >> 25
        h8 +%= c
        h7 -%= c << 25
        c = (h4 +% (1 << 25)) >> 26
        h5 +%= c
        h4 -%= c << 26
        c = (h8 +% (1 << 25)) >> 26
        h9 +%= c
        h8 -%= c << 26
        c = (h9 +% (1 << 24)) >> 25
        h0 +%= c *% 19
        h9 -%= c << 25
        c = (h0 +% (1 << 25)) >> 26
        h1 +%= c
        h0 -%= c << 26
        h[off] = h0 as u64
        h[off + 1] = h1 as u64
        h[off + 2] = h2 as u64
        h[off + 3] = h3 as u64
        h[off + 4] = h4 as u64
        h[off + 5] = h5 as u64
        h[off + 6] = h6 as u64
        h[off + 7] = h7 as u64
        h[off + 8] = h8 as u64
        h[off + 9] = h9 as u64
    }

    /// Exact `GF(2^255 - 19)` multiplication `h = f * g (mod p)` in 10 × 26/25-bit limbs (100% 64-bit).
    pub static fun mul(_ f: Span<u64>, fOff: usize, _ g: Span<u64>, gOff: usize, h: inout Span<u64>, hOff: usize)
    spec { effects no_alloc, no_recursion; requires fOff <= 30 && fOff + 10 <= f.count && gOff <= 30 && gOff + 10 <= g.count && hOff <= 30 && hOff + 10 <= h.count } {
        let f0 = f[fOff] as i64
        let f1 = f[fOff + 1] as i64
        let f2 = f[fOff + 2] as i64
        let f3 = f[fOff + 3] as i64
        let f4 = f[fOff + 4] as i64
        let f5 = f[fOff + 5] as i64
        let f6 = f[fOff + 6] as i64
        let f7 = f[fOff + 7] as i64
        let f8 = f[fOff + 8] as i64
        let f9 = f[fOff + 9] as i64
        let g0 = g[gOff] as i64
        let g1 = g[gOff + 1] as i64
        let g2 = g[gOff + 2] as i64
        let g3 = g[gOff + 3] as i64
        let g4 = g[gOff + 4] as i64
        let g5 = g[gOff + 5] as i64
        let g6 = g[gOff + 6] as i64
        let g7 = g[gOff + 7] as i64
        let g8 = g[gOff + 8] as i64
        let g9 = g[gOff + 9] as i64
        let f12: i64 = 2 *% f1
        let f32: i64 = 2 *% f3
        let f52: i64 = 2 *% f5
        let f72: i64 = 2 *% f7
        let f92: i64 = 2 *% f9
        let g19: i64 = 19 *% g1
        let g29: i64 = 19 *% g2
        let g39: i64 = 19 *% g3
        let g49: i64 = 19 *% g4
        let g59: i64 = 19 *% g5
        let g69: i64 = 19 *% g6
        let g79: i64 = 19 *% g7
        let g89: i64 = 19 *% g8
        let g99: i64 = 19 *% g9
        var r = Span<u64>(stack: 10)
        r[0] = ((f0 *% g0) +% (f12 *% g99) +% (f2 *% g89) +% (f32 *% g79) +% (f4 *% g69) +% (f52 *% g59) +% (f6 *% g49) +% (f72 *% g39) +% (f8 *% g29) +% (f92 *% g19)) as u64
        r[1] = ((f0 *% g1) +% (f1 *% g0) +% (f2 *% g99) +% (f3 *% g89) +% (f4 *% g79) +% (f5 *% g69) +% (f6 *% g59) +% (f7 *% g49) +% (f8 *% g39) +% (f9 *% g29)) as u64
        r[2] = ((f0 *% g2) +% (f12 *% g1) +% (f2 *% g0) +% (f32 *% g99) +% (f4 *% g89) +% (f52 *% g79) +% (f6 *% g69) +% (f72 *% g59) +% (f8 *% g49) +% (f92 *% g39)) as u64
        r[3] = ((f0 *% g3) +% (f1 *% g2) +% (f2 *% g1) +% (f3 *% g0) +% (f4 *% g99) +% (f5 *% g89) +% (f6 *% g79) +% (f7 *% g69) +% (f8 *% g59) +% (f9 *% g49)) as u64
        r[4] = ((f0 *% g4) +% (f12 *% g3) +% (f2 *% g2) +% (f32 *% g1) +% (f4 *% g0) +% (f52 *% g99) +% (f6 *% g89) +% (f72 *% g79) +% (f8 *% g69) +% (f92 *% g59)) as u64
        r[5] = ((f0 *% g5) +% (f1 *% g4) +% (f2 *% g3) +% (f3 *% g2) +% (f4 *% g1) +% (f5 *% g0) +% (f6 *% g99) +% (f7 *% g89) +% (f8 *% g79) +% (f9 *% g69)) as u64
        r[6] = ((f0 *% g6) +% (f12 *% g5) +% (f2 *% g4) +% (f32 *% g3) +% (f4 *% g2) +% (f52 *% g1) +% (f6 *% g0) +% (f72 *% g99) +% (f8 *% g89) +% (f92 *% g79)) as u64
        r[7] = ((f0 *% g7) +% (f1 *% g6) +% (f2 *% g5) +% (f3 *% g4) +% (f4 *% g3) +% (f5 *% g2) +% (f6 *% g1) +% (f7 *% g0) +% (f8 *% g99) +% (f9 *% g89)) as u64
        r[8] = ((f0 *% g8) +% (f12 *% g7) +% (f2 *% g6) +% (f32 *% g5) +% (f4 *% g4) +% (f52 *% g3) +% (f6 *% g2) +% (f72 *% g1) +% (f8 *% g0) +% (f92 *% g99)) as u64
        r[9] = ((f0 *% g9) +% (f1 *% g8) +% (f2 *% g7) +% (f3 *% g6) +% (f4 *% g5) +% (f5 *% g4) +% (f6 *% g3) +% (f7 *% g2) +% (f8 *% g1) +% (f9 *% g0)) as u64
        Ed25519Fe.carry(&r, off: 0)
        Ed25519Fe.copy(r, fOff: 0, &h, hOff: hOff)
    }

    pub static fun sqN(_ f: Span<u64>, fOff: usize, rounds: usize, h: inout Span<u64>, hOff: usize)
    spec { effects no_alloc, no_recursion; requires fOff <= 30 && fOff + 10 <= f.count && hOff <= 30 && hOff + 10 <= h.count } {
        var t = Span<u64>(stack: 10)
        Ed25519Fe.copy(f, fOff: fOff, &t, hOff: 0)
        for _ in 0..rounds { Ed25519Fe.mul(t, fOff: 0, t, gOff: 0, &t, hOff: 0) }
        Ed25519Fe.copy(t, fOff: 0, &h, hOff: hOff)
    }

    pub static fun fromBytes(_ s: Span<u8>, h: inout Span<u64>, off: usize)
    spec { effects no_alloc, no_recursion; requires s.count >= 32 && off <= 30 && off + 10 <= h.count } {
        h[off] = Ed25519Fe.loadLe32(s, at: 0) & 0xFFFF_FFFF
        h[off + 1] = (Ed25519Fe.load3Le(s, at: 4) << 6) as u64
        h[off + 2] = (Ed25519Fe.load3Le(s, at: 7) << 5) as u64
        h[off + 3] = (Ed25519Fe.load3Le(s, at: 10) << 3) as u64
        h[off + 4] = (Ed25519Fe.load3Le(s, at: 13) << 2) as u64
        h[off + 5] = Ed25519Fe.loadLe32(s, at: 16) & 0xFFFF_FFFF
        h[off + 6] = (Ed25519Fe.load3Le(s, at: 20) << 7) as u64
        h[off + 7] = (Ed25519Fe.load3Le(s, at: 23) << 5) as u64
        h[off + 8] = (Ed25519Fe.load3Le(s, at: 26) << 4) as u64
        h[off + 9] = ((Ed25519Fe.load3Le(s, at: 29) & 0x7F_FFFF) << 2) as u64
        Ed25519Fe.carry(&h, off: off)
    }

    pub static fun toBytes(_ h: Span<u64>, hOff: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires hOff <= 30 && hOff + 10 <= h.count && out.count >= 32 } {
        var r = Span<u64>(stack: 10)
        Ed25519Fe.copy(h, fOff: hOff, &r, hOff: 0)
        Ed25519Fe.carry(&r, off: 0)
        Ed25519Fe.carry(&r, off: 0)
        var q: i64 = (19 *% (r[9] as i64) +% (1 << 24)) >> 25
        for idx in 0..10 {
            let sh: i64 = (idx & 1) == 0 ? 26 : 25
            q = ((r[idx] as i64) +% q) >> sh
        }
        r[0] = ((r[0] as i64) +% (19 *% q)) as u64
        for idx in 0..10 {
            let sh: i64 = (idx & 1) == 0 ? 26 : 25
            let mask: i64 = (1 << sh) -% 1
            let rv = r[idx] as i64
            let c: i64 = rv >> sh
            r[idx] = (rv & mask) as u64
            if idx + 1 < 10 { r[idx + 1] = ((r[idx + 1] as i64) +% c) as u64 }
        }
        r[9] = r[9] & (((1 as u64) << 25) -% 1)
        let w0: u64 = r[0] | (r[1] << 26) | (r[2] << 51)
        let w1: u64 = (r[2] >> 13) | (r[3] << 13) | (r[4] << 38)
        let w2: u64 = r[5] | (r[6] << 25) | (r[7] << 51)
        let w3: u64 = (r[7] >> 13) | (r[8] << 12) | (r[9] << 38)
        Ed25519Fe.storeLe64(&out, at: 0, w0)
        Ed25519Fe.storeLe64(&out, at: 8, w1)
        Ed25519Fe.storeLe64(&out, at: 16, w2)
        Ed25519Fe.storeLe64(&out, at: 24, w3)
    }

    /// Loads constant `d = -121665 / 121666 mod p` into `out[0..10)`.
    pub static fun loadD(out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 10 } {
        var b = Span<u8>(stack: 32)
        Ed25519Fe.storeLe64(&b, at: 0, 0x75eb4dca135978a3)
        Ed25519Fe.storeLe64(&b, at: 8, 0x00700a4d4141d8ab)
        Ed25519Fe.storeLe64(&b, at: 16, 0x8cc740797779e898)
        Ed25519Fe.storeLe64(&b, at: 24, 0x52036cee2b6ffe73)
        Ed25519Fe.fromBytes(b, &out, off: 0)
    }

    /// Loads `sqrt(-1) = 2^((p-1)/4) mod p` into `out[0..10)`.
    pub static fun loadSqrtM1(out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out.count >= 10 } {
        var b = Span<u8>(stack: 32)
        Ed25519Fe.storeLe64(&b, at: 0, 0xc4ee1b274a0ea0b0)
        Ed25519Fe.storeLe64(&b, at: 8, 0x2f431806ad2fe478)
        Ed25519Fe.storeLe64(&b, at: 16, 0x2b4d00993dfbd7a7)
        Ed25519Fe.storeLe64(&b, at: 24, 0x2b8324804fc1df0b)
        Ed25519Fe.fromBytes(b, &out, off: 0)
    }

    pub static fun pow22523(_ z: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires z.count >= 10 && out.count >= 10 } {
        var t0 = Span<u64>(stack: 10)
        var t1 = Span<u64>(stack: 10)
        var t2 = Span<u64>(stack: 10)
        Ed25519Fe.sqN(z, fOff: 0, rounds: 1, &t0, hOff: 0)
        Ed25519Fe.sqN(t0, fOff: 0, rounds: 2, &t1, hOff: 0)
        Ed25519Fe.mul(z, fOff: 0, t1, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, t1, gOff: 0, &t0, hOff: 0)
        Ed25519Fe.sqN(t0, fOff: 0, rounds: 1, &t0, hOff: 0)
        Ed25519Fe.mul(t1, fOff: 0, t0, gOff: 0, &t0, hOff: 0)
        Ed25519Fe.sqN(t0, fOff: 0, rounds: 5, &t1, hOff: 0)
        Ed25519Fe.mul(t1, fOff: 0, t0, gOff: 0, &t0, hOff: 0)
        Ed25519Fe.sqN(t0, fOff: 0, rounds: 10, &t1, hOff: 0)
        Ed25519Fe.mul(t1, fOff: 0, t0, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.sqN(t1, fOff: 0, rounds: 20, &t2, hOff: 0)
        Ed25519Fe.mul(t2, fOff: 0, t1, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.sqN(t1, fOff: 0, rounds: 10, &t1, hOff: 0)
        Ed25519Fe.mul(t1, fOff: 0, t0, gOff: 0, &t0, hOff: 0)
        Ed25519Fe.sqN(t0, fOff: 0, rounds: 50, &t1, hOff: 0)
        Ed25519Fe.mul(t1, fOff: 0, t0, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.sqN(t1, fOff: 0, rounds: 100, &t2, hOff: 0)
        Ed25519Fe.mul(t2, fOff: 0, t1, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.sqN(t1, fOff: 0, rounds: 50, &t1, hOff: 0)
        Ed25519Fe.mul(t1, fOff: 0, t0, gOff: 0, &t0, hOff: 0)
        Ed25519Fe.sqN(t0, fOff: 0, rounds: 2, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z, gOff: 0, &out, hOff: 0)
    }

    pub static fun invert(_ z: Span<u64>, zOff: usize, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires zOff <= 30 && zOff + 10 <= z.count && out.count >= 10 } {
        var z2 = Span<u64>(stack: 10)
        var z9 = Span<u64>(stack: 10)
        var z11 = Span<u64>(stack: 10)
        var t0 = Span<u64>(stack: 10)
        var t1 = Span<u64>(stack: 10)
        var z2p5 = Span<u64>(stack: 10)
        var z2p10 = Span<u64>(stack: 10)
        var z2p20 = Span<u64>(stack: 10)
        var z2p50 = Span<u64>(stack: 10)
        var z2p100 = Span<u64>(stack: 10)
        Ed25519Fe.sqN(z, fOff: zOff, rounds: 1, &z2, hOff: 0)
        Ed25519Fe.sqN(z2, fOff: 0, rounds: 2, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z, gOff: zOff, &z9, hOff: 0)
        Ed25519Fe.mul(z9, fOff: 0, z2, gOff: 0, &z11, hOff: 0)
        Ed25519Fe.sqN(z11, fOff: 0, rounds: 1, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z9, gOff: 0, &z2p5, hOff: 0)
        Ed25519Fe.sqN(z2p5, fOff: 0, rounds: 5, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z2p5, gOff: 0, &z2p10, hOff: 0)
        Ed25519Fe.sqN(z2p10, fOff: 0, rounds: 10, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z2p10, gOff: 0, &z2p20, hOff: 0)
        Ed25519Fe.sqN(z2p20, fOff: 0, rounds: 20, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z2p20, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.sqN(t1, fOff: 0, rounds: 10, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z2p10, gOff: 0, &z2p50, hOff: 0)
        Ed25519Fe.sqN(z2p50, fOff: 0, rounds: 50, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z2p50, gOff: 0, &z2p100, hOff: 0)
        Ed25519Fe.sqN(z2p100, fOff: 0, rounds: 100, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z2p100, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.sqN(t1, fOff: 0, rounds: 50, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z2p50, gOff: 0, &t1, hOff: 0)
        Ed25519Fe.sqN(t1, fOff: 0, rounds: 5, &t0, hOff: 0)
        Ed25519Fe.mul(t0, fOff: 0, z11, gOff: 0, &out, hOff: 0)
    }
}

test "Ed25519Fe satisfies sqrt(-1)^2 == -1 (mod 2^255 - 19) and invert roundtrips cleanly" {
    var sm1 = Span<u64>(stack: 10)
    var sq = Span<u64>(stack: 10)
    var one = Span<u64>(stack: 10)
    var sum = Span<u64>(stack: 10)
    var out = Span<u8>(stack: 32)
    Ed25519Fe.loadSqrtM1(&sm1)
    Ed25519Fe.mul(sm1, fOff: 0, sm1, gOff: 0, &sq, hOff: 0)
    Ed25519Fe.zero(&one, off: 0)
    one[0] = 1
    Ed25519Fe.add(sq, fOff: 0, one, gOff: 0, &sum, hOff: 0)
    Ed25519Fe.toBytes(sum, hOff: 0, &out)
    var acc: u8 = 0
    for i in 0..32 { acc |= out[i] }
    expect(acc == 0)
    var d = Span<u64>(stack: 10)
    var dInv = Span<u64>(stack: 10)
    Ed25519Fe.loadD(&d)
    Ed25519Fe.invert(d, zOff: 0, &dInv)
    Ed25519Fe.mul(d, fOff: 0, dInv, gOff: 0, &sq, hOff: 0)
    Ed25519Fe.toBytes(sq, hOff: 0, &out)
    expect(out[0] == 1 && out[1] == 0 && out[31] == 0)
}
