/// Fused Block-0 Poly1305 OTK + Blocks 1..N 4-block SOA ARM64 NEON ChaCha20 kernel (`proven`, `constant_time`, zero heap).
///
/// Interleaves all 4 independent ChaCha20 columns/diagonals per round step to saturate 4-wide Apple Silicon NEON pipes,
/// computes the 32-byte Poly1305 OTK (counter `0`, lane 0) alongside blocks `1, 2, 3` in one 4-block pass, and skips
/// scratch buffers on `n >= 192` and `n == 64` fast paths.
///
/// ```al
/// expect(ChaCha20Neon.fusedLeadBytes == 192)
/// ```
proven mod al.std.crypto.chacha20_neon

use al.std.crypto.chacha20
use al.std.crypto.chacha20_avx2
use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// Hardware 4-block SOA NEON fused OTK + 4-way interleaved stream kernel with `target(scalar)` fallback.
pub struct ChaCha20Neon: Sendable {
    /// Bytes encrypted alongside the 32-byte Poly1305 OTK in the first 4-block SOA pass (`192`).
    pub static var fusedLeadBytes: usize spec {
        effects no_alloc, no_recursion
        ensures result == 192
    } { 192 }

    @inline(always)
    private static fun qr4(
        a: inout Simd4<u32>, b: inout Simd4<u32>, c: inout Simd4<u32>, d: inout Simd4<u32>,
        _ rot8Tbl: Simd16<u8>
    )
    spec { effects no_alloc, no_recursion } {
        a = a.add(b)
        d = d.xor(a).rotl(16)
        c = c.add(d)
        b = b.xor(c).rotl(12)
        a = a.add(b)
        d = d.xor(a).asSimd16().tbl(rot8Tbl).asSimd4()
        c = c.add(d)
        b = b.xor(c).rotl(7)
    }

    @inline(always)
    private static fun transpose4(
        _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>,
        b0: inout Simd4<u32>, b1: inout Simd4<u32>, b2: inout Simd4<u32>, b3: inout Simd4<u32>
    )
    spec { effects no_alloc, no_recursion } {
        let t0: Simd4<u32> = v0.zipLo(v1)
        let t1: Simd4<u32> = v0.zipHi(v1)
        let t2: Simd4<u32> = v2.zipLo(v3)
        let t3: Simd4<u32> = v2.zipHi(v3)
        b0 = t0.asSimd2().zipLo(t2.asSimd2()).asSimd4()
        b1 = t0.asSimd2().zipHi(t2.asSimd2()).asSimd4()
        b2 = t1.asSimd2().zipLo(t3.asSimd2()).asSimd4()
        b3 = t1.asSimd2().zipHi(t3.asSimd2()).asSimd4()
    }

    @inline(always)
    private static fun transposeXor4(
        _ inBuf: Span<u8>, baseOff: usize, wordOff: usize,
        _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>,
        out: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires baseOff <= 1_000_000_000 && wordOff <= 48 && baseOff + 256 <= inBuf.count && baseOff + 256 <= out.count
    } {
        var b0 = Simd4<u32>.splat(0)
        var b1 = Simd4<u32>.splat(0)
        var b2 = Simd4<u32>.splat(0)
        var b3 = Simd4<u32>.splat(0)
        ChaCha20Neon.transpose4(v0, v1, v2, v3, &b0, &b1, &b2, &b3)
        let o0: usize = baseOff +% wordOff
        Simd4<u32>.load(inBuf, at: o0).xor(b0).store(&out, at: o0)
        Simd4<u32>.load(inBuf, at: o0 +% 64).xor(b1).store(&out, at: o0 +% 64)
        Simd4<u32>.load(inBuf, at: o0 +% 128).xor(b2).store(&out, at: o0 +% 128)
        Simd4<u32>.load(inBuf, at: o0 +% 192).xor(b3).store(&out, at: o0 +% 192)
    }

    @inline(always)
    private static fun storeRowToKs(
        _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>,
        wordOff: usize, ks256: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires wordOff <= 48 && ks256.count >= 256
    } {
        var b0 = Simd4<u32>.splat(0)
        var b1 = Simd4<u32>.splat(0)
        var b2 = Simd4<u32>.splat(0)
        var b3 = Simd4<u32>.splat(0)
        ChaCha20Neon.transpose4(v0, v1, v2, v3, &b0, &b1, &b2, &b3)
        b0.store(&ks256, at: wordOff)
        b1.store(&ks256, at: wordOff +% 64)
        b2.store(&ks256, at: wordOff +% 128)
        b3.store(&ks256, at: wordOff +% 192)
    }

    @inline(always)
    private static fun xorRowDirect3(
        _ input: Span<u8>, wordOff: usize, _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>,
        out: inout Span<u8>, otk: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires wordOff <= 48 && 192 <= input.count && 192 <= out.count && otk.count >= 32
    } {
        var b0 = Simd4<u32>.splat(0)
        var b1 = Simd4<u32>.splat(0)
        var b2 = Simd4<u32>.splat(0)
        var b3 = Simd4<u32>.splat(0)
        ChaCha20Neon.transpose4(v0, v1, v2, v3, &b0, &b1, &b2, &b3)
        if wordOff <= 16 { b0.store(&otk, at: wordOff) }
        Simd4<u32>.load(input, at: wordOff).xor(b1).store(&out, at: wordOff)
        Simd4<u32>.load(input, at: wordOff +% 64).xor(b2).store(&out, at: wordOff +% 64)
        Simd4<u32>.load(input, at: wordOff +% 128).xor(b3).store(&out, at: wordOff +% 128)
    }

    @inline(always)
    private static fun xorRowDirect1(
        _ input: Span<u8>, wordOff: usize, _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>,
        out: inout Span<u8>, otk: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires wordOff <= 48 && 64 <= input.count && 64 <= out.count && otk.count >= 32
    } {
        var b0 = Simd4<u32>.splat(0)
        var b1 = Simd4<u32>.splat(0)
        var b2 = Simd4<u32>.splat(0)
        var b3 = Simd4<u32>.splat(0)
        ChaCha20Neon.transpose4(v0, v1, v2, v3, &b0, &b1, &b2, &b3)
        if wordOff <= 16 { b0.store(&otk, at: wordOff) }
        Simd4<u32>.load(input, at: wordOff).xor(b1).store(&out, at: wordOff)
    }

    @inline(always)
    private static fun finishSmallFromKs256(
        _ input: Span<u8>, _ ks256: Span<u8>, len n: usize, out: inout Span<u8>, otk: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires n < 192 && n <= input.count && n <= out.count && ks256.count >= 256 && otk.count >= 32
    } {
        Simd4<u32>.load(ks256, at: 0).store(&otk, at: 0)
        Simd4<u32>.load(ks256, at: 16).store(&otk, at: 16)
        var off: usize = 0
        while off + 16 <= n limit 12 invariant off <= n {
            Simd4<u32>.load(input, at: off).xor(Simd4<u32>.load(ks256, at: off +% 64)).store(&out, at: off)
            off += 16
        }
        for i in off..n {
            out[i] = input[i] ^ ks256[i +% 64]
        }
    }

    @inline(always)
    private static fun fusedPass0(
        _ key: Span<u8>, _ nonce: Span<u8>, _ input: Span<u8>, len n: usize,
        out: inout Span<u8>, otk: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && otk.count >= 32
        requires n <= input.count && n <= out.count && n <= 1_000_000_000
    } {
        let s0 = Simd4<u32>.splat(0x61707865)
        let s1 = Simd4<u32>.splat(0x3320646e)
        let s2 = Simd4<u32>.splat(0x79622d32)
        let s3 = Simd4<u32>.splat(0x6b206574)
        let k0 = Simd4<u32>.load(key, at: 0)
        let k1 = Simd4<u32>.load(key, at: 16)
        let s4 = Simd4<u32>.splat(k0.lane(0))
        let s5 = Simd4<u32>.splat(k0.lane(1))
        let s6 = Simd4<u32>.splat(k0.lane(2))
        let s7 = Simd4<u32>.splat(k0.lane(3))
        let s8 = Simd4<u32>.splat(k1.lane(0))
        let s9 = Simd4<u32>.splat(k1.lane(1))
        let s10 = Simd4<u32>.splat(k1.lane(2))
        let s11 = Simd4<u32>.splat(k1.lane(3))
        let s13 = Simd4<u32>.splat(ChaCha20.loadLE32(nonce, at: 0))
        let s14 = Simd4<u32>.splat(ChaCha20.loadLE32(nonce, at: 4))
        let s15 = Simd4<u32>.splat(ChaCha20.loadLE32(nonce, at: 8))
        let step = Simd4<u32>.make(0, 1, 2, 3)
        let rot8Tbl: Simd16<u8> = Simd4<u32>.make(0x0201_0003, 0x0605_0407, 0x0A09_080B, 0x0E0D_0C0F).asSimd16()
        var x0: Simd4<u32> = s0
        var x1: Simd4<u32> = s1
        var x2: Simd4<u32> = s2
        var x3: Simd4<u32> = s3
        var x4: Simd4<u32> = s4
        var x5: Simd4<u32> = s5
        var x6: Simd4<u32> = s6
        var x7: Simd4<u32> = s7
        var x8: Simd4<u32> = s8
        var x9: Simd4<u32> = s9
        var x10: Simd4<u32> = s10
        var x11: Simd4<u32> = s11
        var x12: Simd4<u32> = step
        var x13: Simd4<u32> = s13
        var x14: Simd4<u32> = s14
        var x15: Simd4<u32> = s15
        for _r in 0..10 {
            ChaCha20Neon.qr4(&x0, &x4, &x8, &x12, rot8Tbl)
            ChaCha20Neon.qr4(&x1, &x5, &x9, &x13, rot8Tbl)
            ChaCha20Neon.qr4(&x2, &x6, &x10, &x14, rot8Tbl)
            ChaCha20Neon.qr4(&x3, &x7, &x11, &x15, rot8Tbl)
            ChaCha20Neon.qr4(&x0, &x5, &x10, &x15, rot8Tbl)
            ChaCha20Neon.qr4(&x1, &x6, &x11, &x12, rot8Tbl)
            ChaCha20Neon.qr4(&x2, &x7, &x8, &x13, rot8Tbl)
            ChaCha20Neon.qr4(&x3, &x4, &x9, &x14, rot8Tbl)
        }
        if n >= 192 {
            ChaCha20Neon.xorRowDirect3(input, wordOff: 0, x0.add(s0), x1.add(s1), x2.add(s2), x3.add(s3), &out, &otk)
            ChaCha20Neon.xorRowDirect3(input, wordOff: 16, x4.add(s4), x5.add(s5), x6.add(s6), x7.add(s7), &out, &otk)
            ChaCha20Neon.xorRowDirect3(input, wordOff: 32, x8.add(s8), x9.add(s9), x10.add(s10), x11.add(s11), &out, &otk)
            ChaCha20Neon.xorRowDirect3(input, wordOff: 48, x12.add(step), x13.add(s13), x14.add(s14), x15.add(s15), &out, &otk)
        } else if n == 64 {
            ChaCha20Neon.xorRowDirect1(input, wordOff: 0, x0.add(s0), x1.add(s1), x2.add(s2), x3.add(s3), &out, &otk)
            ChaCha20Neon.xorRowDirect1(input, wordOff: 16, x4.add(s4), x5.add(s5), x6.add(s6), x7.add(s7), &out, &otk)
            ChaCha20Neon.xorRowDirect1(input, wordOff: 32, x8.add(s8), x9.add(s9), x10.add(s10), x11.add(s11), &out, &otk)
            ChaCha20Neon.xorRowDirect1(input, wordOff: 48, x12.add(step), x13.add(s13), x14.add(s14), x15.add(s15), &out, &otk)
        } else {
            var ks256 = Span<u8>(stack: 256)
            ChaCha20Neon.storeRowToKs(x0.add(s0), x1.add(s1), x2.add(s2), x3.add(s3), wordOff: 0, &ks256)
            ChaCha20Neon.storeRowToKs(x4.add(s4), x5.add(s5), x6.add(s6), x7.add(s7), wordOff: 16, &ks256)
            ChaCha20Neon.storeRowToKs(x8.add(s8), x9.add(s9), x10.add(s10), x11.add(s11), wordOff: 32, &ks256)
            ChaCha20Neon.storeRowToKs(x12.add(step), x13.add(s13), x14.add(s14), x15.add(s15), wordOff: 48, &ks256)
            ChaCha20Neon.finishSmallFromKs256(input, ks256, len: n, &out, &otk)
            ConstantTime.wipe(&ks256)
        }
    }

    @inline(always)
    private static fun xorBlocks4From(
        _ key: Span<u8>, _ nonce: Span<u8>, _ input: Span<u8>, startOff: usize, startCtr: u32, len n: usize,
        out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && startOff <= n && n <= input.count && n <= out.count && n <= 1_000_000_000
        ensures result <= n
    } {
        let s0 = Simd4<u32>.splat(0x61707865)
        let s1 = Simd4<u32>.splat(0x3320646e)
        let s2 = Simd4<u32>.splat(0x79622d32)
        let s3 = Simd4<u32>.splat(0x6b206574)
        let k0 = Simd4<u32>.load(key, at: 0)
        let k1 = Simd4<u32>.load(key, at: 16)
        let s4 = Simd4<u32>.splat(k0.lane(0))
        let s5 = Simd4<u32>.splat(k0.lane(1))
        let s6 = Simd4<u32>.splat(k0.lane(2))
        let s7 = Simd4<u32>.splat(k0.lane(3))
        let s8 = Simd4<u32>.splat(k1.lane(0))
        let s9 = Simd4<u32>.splat(k1.lane(1))
        let s10 = Simd4<u32>.splat(k1.lane(2))
        let s11 = Simd4<u32>.splat(k1.lane(3))
        let s13 = Simd4<u32>.splat(ChaCha20.loadLE32(nonce, at: 0))
        let s14 = Simd4<u32>.splat(ChaCha20.loadLE32(nonce, at: 4))
        let s15 = Simd4<u32>.splat(ChaCha20.loadLE32(nonce, at: 8))
        let step = Simd4<u32>.make(0, 1, 2, 3)
        let rot8Tbl: Simd16<u8> = Simd4<u32>.make(0x0201_0003, 0x0605_0407, 0x0A09_080B, 0x0E0D_0C0F).asSimd16()
        var off: usize = startOff
        var ctr: u32 = startCtr
        while off + 256 <= n limit n - off invariant off <= n {
            let s12: Simd4<u32> = Simd4<u32>.splat(ctr).add(step)
            var x0: Simd4<u32> = s0
            var x1: Simd4<u32> = s1
            var x2: Simd4<u32> = s2
            var x3: Simd4<u32> = s3
            var x4: Simd4<u32> = s4
            var x5: Simd4<u32> = s5
            var x6: Simd4<u32> = s6
            var x7: Simd4<u32> = s7
            var x8: Simd4<u32> = s8
            var x9: Simd4<u32> = s9
            var x10: Simd4<u32> = s10
            var x11: Simd4<u32> = s11
            var x12: Simd4<u32> = s12
            var x13: Simd4<u32> = s13
            var x14: Simd4<u32> = s14
            var x15: Simd4<u32> = s15
            for _r in 0..10 {
                ChaCha20Neon.qr4(&x0, &x4, &x8, &x12, rot8Tbl)
                ChaCha20Neon.qr4(&x1, &x5, &x9, &x13, rot8Tbl)
                ChaCha20Neon.qr4(&x2, &x6, &x10, &x14, rot8Tbl)
                ChaCha20Neon.qr4(&x3, &x7, &x11, &x15, rot8Tbl)
                ChaCha20Neon.qr4(&x0, &x5, &x10, &x15, rot8Tbl)
                ChaCha20Neon.qr4(&x1, &x6, &x11, &x12, rot8Tbl)
                ChaCha20Neon.qr4(&x2, &x7, &x8, &x13, rot8Tbl)
                ChaCha20Neon.qr4(&x3, &x4, &x9, &x14, rot8Tbl)
            }
            ChaCha20Neon.transposeXor4(input, baseOff: off, wordOff: 0, x0.add(s0), x1.add(s1), x2.add(s2), x3.add(s3), &out)
            ChaCha20Neon.transposeXor4(input, baseOff: off, wordOff: 16, x4.add(s4), x5.add(s5), x6.add(s6), x7.add(s7), &out)
            ChaCha20Neon.transposeXor4(input, baseOff: off, wordOff: 32, x8.add(s8), x9.add(s9), x10.add(s10), x11.add(s11), &out)
            ChaCha20Neon.transposeXor4(input, baseOff: off, wordOff: 48, x12.add(s12), x13.add(s13), x14.add(s14), x15.add(s15), &out)
            off += 256
            ctr +%= 4
        }
        off
    }

    private @target(avx512) static fun xorBlocksFrom192(
        _ key: Span<u8>, nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && 192 <= n && n <= input.count && n <= out.count && n <= 1_000_000_000
        ensures result <= n
    } {
        ChaCha20Avx2.xorBlocks8Loop(key, counter: 4, nonce, input, startOff: 192, len: n, &out)
    }

    private @target(avx2) static fun xorBlocksFrom192(
        _ key: Span<u8>, nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && 192 <= n && n <= input.count && n <= out.count && n <= 1_000_000_000
        ensures result <= n
    } {
        ChaCha20Avx2.xorBlocks8Loop(key, counter: 4, nonce, input, startOff: 192, len: n, &out)
    }

    private @target(neon) static fun xorBlocksFrom192(
        _ key: Span<u8>, nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && 192 <= n && n <= input.count && n <= out.count && n <= 1_000_000_000
        ensures result <= n
    } {
        ChaCha20Neon.xorBlocks4From(key, nonce, input, startOff: 192, startCtr: 4, len: n, &out)
    }

    private @target(scalar) static fun xorBlocksFrom192(
        _ key: Span<u8>, nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && 192 <= n && n <= input.count && n <= out.count && n <= 1_000_000_000
        ensures result <= n
    } {
        ChaCha20Neon.xorBlocks4From(key, nonce, input, startOff: 192, startCtr: 4, len: n, &out)
    }

    /// Fused `target(simd)` pass: generates 32-byte Poly1305 `otk` (counter `0`) + encrypts `input[0..n)` -> `out[0..n)`.
    pub @target(simd) static fun otkAndXorStream(
        _ key: Span<u8>, nonce: Span<u8>, _ input: Span<u8>, len n: usize,
        out: inout Span<u8>, otk: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && otk.count >= 32
        requires n <= input.count && n <= out.count && n <= 1_000_000_000
    } {
        ChaCha20Neon.fusedPass0(key, nonce, input, len: n, &out, &otk)
        if n > 192 {
            let done: usize = ChaCha20Neon.xorBlocksFrom192(key, nonce: nonce, input, len: n, &out)
            if done < n {
                let nextCtr: u32 = 1 +% ((done >> 6) as u32)
                ChaCha20.xorTailSimd(key, counter: nextCtr, nonce, input, startOff: done, len: n, &out)
            }
        }
    }

    /// Portable non-NEON fallback for `otkAndXorStream`.
    pub @target(scalar) static fun otkAndXorStream(
        _ key: Span<u8>, nonce: Span<u8>, _ input: Span<u8>, len n: usize,
        out: inout Span<u8>, otk: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && otk.count >= 32
        requires n <= input.count && n <= out.count && n <= 1_000_000_000
    } {
        var fullOtk = Span<u8>(stack: 64)
        ChaCha20.blockSimd(key, counter: 0, nonce: nonce, &fullOtk)
        for i in 0..32 { otk[i] = fullOtk[i] }
        ConstantTime.wipe(&fullOtk)
        ChaCha20.xorStreamSimd(key, counter: 1, nonce: nonce, input: input[0..n], &out)
    }
}

suite "al.std.crypto.chacha20_neon — Fused OTK + 4-Block SOA NEON vs Scalar Equivalence" {
    test "otkAndXorStream matches ChaCha20 scalar OTK & ciphertext across 256 bytes and decrypts back" {
        var key = Span<u8>(stack: 32)
        var nonce = Span<u8>(stack: 12)
        var pt = Span<u8>(stack: 256)
        for i in 0..32 { key[i] = (i as u8) +% 1 }
        for i in 0..12 { nonce[i] = (i as u8) *% 3 +% 5 }
        for i in 0..256 { pt[i] = (i as u8) ^ 0x5A }

        var ctNeon = Span<u8>(stack: 256)
        var otkNeon = Span<u8>(stack: 32)
        ChaCha20Neon.otkAndXorStream(key, nonce: nonce, pt, len: 256, &ctNeon, &otkNeon)

        var fullRef = Span<u8>(stack: 64)
        var ctRef = Span<u8>(stack: 256)
        ChaCha20.blockSimd(key, counter: 0, nonce: nonce, &fullRef)
        ChaCha20.xorStreamSimd(key, counter: 1, nonce: nonce, input: pt[0..256], &ctRef)

        expect(ConstantTime.equalBytes(otkNeon, fullRef[0..32]))
        expect(ConstantTime.equalBytes(ctNeon, ctRef))
        // Involution property: encrypting ciphertext again recovers plaintext!
        var dec = Span<u8>(stack: 256)
        var otk2 = Span<u8>(stack: 32)
        ChaCha20Neon.otkAndXorStream(key, nonce: nonce, ctNeon, len: 256, &dec, &otk2)
        expect(ConstantTime.equalBytes(dec, pt))
    }
}
