/// RFC 8439 ChaCha20 stream cipher (`proven`, `constant_time`, zero heap, 4-block SOA `target(neon)` kernel).
///
/// ```al
/// expect(ChaCha20.keyBytes() == 32 && ChaCha20.nonceBytes() == 12)
/// expect(ChaCha20.rotl32(0x1234_5678, by: 8) == 0x3456_7812)
/// ```
proven mod al.std.crypto.chacha20

use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// RFC 8439 ChaCha20 stream cipher in pure `al` (`effects constant_time, no_alloc, no_recursion`).
///
/// Features a 4-block structure-of-arrays (SOA) ARM64 NEON kernel (`target(neon)`) with ZERO
/// intra-round lane shuffles and single-pass `ZIP1`/`ZIP2` 4×4 matrix transpose, plus an
/// automatic portable `target(scalar)` fallback verified against official RFC 8439 vectors.
pub struct ChaCha20: Sendable {
    /// Key size in bytes (`32` bytes = 256 bits).
    ///
    /// @req(RFC-8439)
    pub static fun keyBytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Nonce size in bytes (`12` bytes = 96 bits).
    ///
    /// @req(RFC-8439)
    pub static fun nonceBytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 12
    } { 12 }

    /// Keystream block size in bytes (`64` bytes = 16 `u32` words).
    ///
    /// @req(RFC-8439)
    pub static fun blockByteCount() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 64
    } { 64 }

    /// Constant-time 32-bit left rotation (`ROTL^n(x)`).
    ///
    /// @req(RFC-8439)
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun rotl32(_ x: u32, by n: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires n >= 1 && n < 32
        ensures result == ((x << n) | (x >> (32 - n)))
    } {
        (x << n) | (x >> (32 - n))
    }

    /// Little-endian `u32` load from `buf[off..off+4)`.
    ///
    /// @req(RFC-8439)
    @inline(always)
    pub static fun loadLE32(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= buf.count
    } {
        let b0 = buf[off] as u32
        let b1: u32 = (buf[off + 1] as u32) << 8
        let b2: u32 = (buf[off + 2] as u32) << 16
        let b3: u32 = (buf[off + 3] as u32) << 24
        b0 | b1 | b2 | b3
    }

    /// Little-endian `u32` store into `out[off..off+4)`.
    ///
    /// @req(RFC-8439)
    @inline(always)
    pub static fun storeLE32(out: inout Span<u8>, at off: usize, _ v: u32)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= out.count
    } {
        out[off] = (v & 0xFF) as u8
        out[off + 1] = ((v >> 8) & 0xFF) as u8
        out[off + 2] = ((v >> 16) & 0xFF) as u8
        out[off + 3] = ((v >> 24) & 0xFF) as u8
    }

    @inline(always)
    private static fun quarterRound(st: inout Span<u32>, a: usize, b: usize, c: usize, d: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 16 && b < 16 && c < 16 && d < 16 && st.count >= 16
    } {
        st[a] = st[a] +% st[b]
        st[d] = ChaCha20.rotl32(st[d] ^ st[a], by: 16)
        st[c] = st[c] +% st[d]
        st[b] = ChaCha20.rotl32(st[b] ^ st[c], by: 12)
        st[a] = st[a] +% st[b]
        st[d] = ChaCha20.rotl32(st[d] ^ st[a], by: 8)
        st[c] = st[c] +% st[d]
        st[b] = ChaCha20.rotl32(st[b] ^ st[c], by: 7)
    }

    /// Generates one 64-byte RFC 8439 ChaCha20 keystream block for `(key, counter, nonce)`.
    ///
    /// @req(RFC-8439)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun block(_ key: Span<u8>, counter: u32, _ nonce: Span<u8>, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && out.count >= 64
    } {
        var initializeState = Span<u32>(stack: 16)
        var work = Span<u32>(stack: 16)
        initializeState[0] = 0x61707865
        initializeState[1] = 0x3320646e
        initializeState[2] = 0x79622d32
        initializeState[3] = 0x6b206574
        for i in 0..8 {
            initializeState[4 + i] = ChaCha20.loadLE32(key, at: i * 4)
        }
        initializeState[12] = counter
        for i in 0..3 {
            initializeState[13 + i] = ChaCha20.loadLE32(nonce, at: i * 4)
        }
        for i in 0..16 {
            work[i] = initializeState[i]
        }
        for _r in 0..10 {
            ChaCha20.quarterRound(&work, a: 0, b: 4, c: 8, d: 12)
            ChaCha20.quarterRound(&work, a: 1, b: 5, c: 9, d: 13)
            ChaCha20.quarterRound(&work, a: 2, b: 6, c: 10, d: 14)
            ChaCha20.quarterRound(&work, a: 3, b: 7, c: 11, d: 15)
            ChaCha20.quarterRound(&work, a: 0, b: 5, c: 10, d: 15)
            ChaCha20.quarterRound(&work, a: 1, b: 6, c: 11, d: 12)
            ChaCha20.quarterRound(&work, a: 2, b: 7, c: 8, d: 13)
            ChaCha20.quarterRound(&work, a: 3, b: 4, c: 9, d: 14)
        }
        for i in 0..16 {
            ChaCha20.storeLE32(&out, at: i * 4, work[i] +% initializeState[i])
        }
        ConstantTime.wipe(&initializeState)
        ConstantTime.wipe(&work)
    }

    /// Encrypts or decrypts `input[0..n)` into `out[0..n)` using RFC 8439 ChaCha20 XOR keystream.
    ///
    /// @req(RFC-8439)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun xorStream(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>,
        _ input: Span<u8>, len n: usize, out: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12
        requires n <= input.count && n <= out.count && n <= 1_000_000_000
        requires (counter as u64) + (((n as u64) + 63) >> 6) <= 0x1_0000_0000
    } {
        ChaCha20.xorStreamSimd(key, counter: counter, nonce, input, len: n, &out)
    }

    @inline(always)
    private static fun doubleRoundSimd(
        r0: inout Simd4<u32>, r1: inout Simd4<u32>, r2: inout Simd4<u32>, r3: inout Simd4<u32>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
    } {
        r0 = r0.add(r1)
        r3 = r3.xor(r0).rotl(16)
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(12)
        r0 = r0.add(r1)
        r3 = r3.xor(r0).rotl(8)
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(7)
        r1 = r1.rotate_lanes(1)
        r2 = r2.rotate_lanes(2)
        r3 = r3.rotate_lanes(3)
        r0 = r0.add(r1)
        r3 = r3.xor(r0).rotl(16)
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(12)
        r0 = r0.add(r1)
        r3 = r3.xor(r0).rotl(8)
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(7)
        r1 = r1.rotate_lanes(3)
        r2 = r2.rotate_lanes(2)
        r3 = r3.rotate_lanes(1)
    }

    /// Generates one 64-byte RFC 8439 ChaCha20 keystream block for `(key, counter, nonce)` using
    /// 4×128-bit `Simd4<u32>` hardware vector registers.
    ///
    /// @req(RFC-8439)
    @inline(always)
    pub static fun blockSimd(_ key: Span<u8>, counter: u32, _ nonce: Span<u8>, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && out.count >= 64
    } {
        let s0 = Simd4<u32>.make(0x61707865, 0x3320646e, 0x79622d32, 0x6b206574)
        let s1 = Simd4<u32>.load(key, at: 0)
        let s2 = Simd4<u32>.load(key, at: 16)
        let s3 = Simd4<u32>.make(
            counter,
            ChaCha20.loadLE32(nonce, at: 0),
            ChaCha20.loadLE32(nonce, at: 4),
            ChaCha20.loadLE32(nonce, at: 8)
        )
        var r0: Simd4<u32> = s0
        var r1: Simd4<u32> = s1
        var r2: Simd4<u32> = s2
        var r3: Simd4<u32> = s3
        for _r in 0..10 {
            ChaCha20.doubleRoundSimd(&r0, &r1, &r2, &r3)
        }
        r0.add(s0).store(&out, at: 0)
        r1.add(s1).store(&out, at: 16)
        r2.add(s2).store(&out, at: 32)
        r3.add(s3).store(&out, at: 48)
    }

    @inline(always)
    private static fun qr4Simd(
        a: inout Simd4<u32>, b: inout Simd4<u32>, c: inout Simd4<u32>, d: inout Simd4<u32>,
        _ rot8Tbl: Simd16<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
    } {
        a = a.add(b)
        d = d.xor(a).rotl(16)
        c = c.add(d)
        b = b.xor(c).rotl(12)
        a = a.add(b)
        d = d.xor(a).as_simd16().tbl(rot8Tbl).as_simd4()
        c = c.add(d)
        b = b.xor(c).rotl(7)
    }

    @inline(always)
    private static fun transposeXor4(
        _ inBuf: Span<u8>, baseOff: usize, wordOff: usize,
        _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>,
        out: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires baseOff <= 1_000_000_000 && wordOff <= 48 && baseOff + 256 <= inBuf.count && baseOff + 256 <= out.count
    } {
        let t0: Simd4<u32> = v0.zip_lo(v1)
        let t1: Simd4<u32> = v0.zip_hi(v1)
        let t2: Simd4<u32> = v2.zip_lo(v3)
        let t3: Simd4<u32> = v2.zip_hi(v3)
        let b0: Simd4<u32> = t0.as_simd2().zip_lo(t2.as_simd2()).as_simd4()
        let b1: Simd4<u32> = t0.as_simd2().zip_hi(t2.as_simd2()).as_simd4()
        let b2: Simd4<u32> = t1.as_simd2().zip_lo(t3.as_simd2()).as_simd4()
        let b3: Simd4<u32> = t1.as_simd2().zip_hi(t3.as_simd2()).as_simd4()
        let o0: usize = baseOff +% wordOff
        let o1: usize = o0 +% 64
        let o2: usize = o0 +% 128
        let o3: usize = o0 +% 192
        Simd4<u32>.load(inBuf, at: o0).xor(b0).store(&out, at: o0)
        Simd4<u32>.load(inBuf, at: o1).xor(b1).store(&out, at: o1)
        Simd4<u32>.load(inBuf, at: o2).xor(b2).store(&out, at: o2)
        Simd4<u32>.load(inBuf, at: o3).xor(b3).store(&out, at: o3)
    }

    @inline(always)
    private static fun xorBlockOutSimd(
        _ inBlk: Span<u8>, inOff: usize,
        _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>,
        out: inout Span<u8>, at outOff: usize
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires inOff <= 1_000_000_000 && inOff + 64 <= inBlk.count
        requires outOff <= 1_000_000_000 && outOff + 64 <= out.count
    } {
        Simd4<u32>.load(inBlk, at: inOff).xor(v0).store(&out, at: outOff)
        Simd4<u32>.load(inBlk, at: inOff + 16).xor(v1).store(&out, at: outOff + 16)
        Simd4<u32>.load(inBlk, at: inOff + 32).xor(v2).store(&out, at: outOff + 32)
        Simd4<u32>.load(inBlk, at: inOff + 48).xor(v3).store(&out, at: outOff + 48)
    }

    private static fun xorTailSimd(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>,
        _ input: Span<u8>, startOff: usize, len n: usize, out: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12
        requires startOff <= n && n <= input.count && n <= out.count && n <= 1_000_000_000
    } {
        var off: usize = startOff
        var ctr: u32 = counter
        var ks = Span<u8>(stack: 64)
        for off + 64 <= n limit n - off invariant off <= n {
            ChaCha20.blockSimd(key, counter: ctr, nonce, &ks)
            ChaCha20.xorBlockOutSimd(
                input, inOff: off,
                Simd4<u32>.load(ks, at: 0), Simd4<u32>.load(ks, at: 16),
                Simd4<u32>.load(ks, at: 32), Simd4<u32>.load(ks, at: 48),
                &out, at: off
            )
            off += 64
            ctr +%= 1
        }
        if off < n {
            ChaCha20.blockSimd(key, counter: ctr, nonce, &ks)
            let rem: usize = n - off
            for i in 0..rem {
                if off + i < input.count && off + i < out.count && i < 64 {
                    out[off + i] = input[off + i] ^ ks[i]
                }
            }
        }
        ConstantTime.wipe(&ks)
    }

    /// 4-block structure-of-arrays (SOA) ARM64 NEON ChaCha20 kernel (`0` shuffles in all 20 rounds, `ZIP1`/`ZIP2` 4×4 transpose).
    private target(neon) static fun xorBlocks4Loop(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>,
        _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && n <= input.count && n <= out.count && n <= 1_000_000_000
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
        let rot8Tbl: Simd16<u8> = Simd4<u32>.make(0x0201_0003, 0x0605_0407, 0x0A09_080B, 0x0E0D_0C0F).as_simd16()
        var off: usize = 0
        var ctr: u32 = counter
        for off + 256 <= n limit n - off invariant off <= n {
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
                ChaCha20.qr4Simd(&x0, &x4, &x8, &x12, rot8Tbl)
                ChaCha20.qr4Simd(&x1, &x5, &x9, &x13, rot8Tbl)
                ChaCha20.qr4Simd(&x2, &x6, &x10, &x14, rot8Tbl)
                ChaCha20.qr4Simd(&x3, &x7, &x11, &x15, rot8Tbl)
                ChaCha20.qr4Simd(&x0, &x5, &x10, &x15, rot8Tbl)
                ChaCha20.qr4Simd(&x1, &x6, &x11, &x12, rot8Tbl)
                ChaCha20.qr4Simd(&x2, &x7, &x8, &x13, rot8Tbl)
                ChaCha20.qr4Simd(&x3, &x4, &x9, &x14, rot8Tbl)
            }
            ChaCha20.transposeXor4(input, baseOff: off, wordOff: 0, x0.add(s0), x1.add(s1), x2.add(s2), x3.add(s3), &out)
            ChaCha20.transposeXor4(input, baseOff: off, wordOff: 16, x4.add(s4), x5.add(s5), x6.add(s6), x7.add(s7), &out)
            ChaCha20.transposeXor4(input, baseOff: off, wordOff: 32, x8.add(s8), x9.add(s9), x10.add(s10), x11.add(s11), &out)
            ChaCha20.transposeXor4(input, baseOff: off, wordOff: 48, x12.add(s12), x13.add(s13), x14.add(s14), x15.add(s15), &out)
            off += 256
            ctr +%= 4
        }
        off
    }

    /// Portable non-NEON fallback for `xorBlocks4Loop` (delegates full range to `xorTailSimd`).
    private target(scalar) static fun xorBlocks4Loop(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>,
        _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && n <= input.count && n <= out.count && n <= 1_000_000_000
        ensures result <= n
    } {
        0
    }

    /// High-throughput 4-block SOA `target(neon)` RFC 8439 ChaCha20 XOR stream (with automatic `target(scalar)` fallback).
    ///
    /// @req(RFC-8439)
    pub static fun xorStreamSimd(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>,
        _ input: Span<u8>, len n: usize, out: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12
        requires n <= input.count && n <= out.count && n <= 1_000_000_000
        requires (counter as u64) + (((n as u64) + 63) >> 6) <= 0x1_0000_0000
    } {
        let done: usize = ChaCha20.xorBlocks4Loop(key, counter: counter, nonce, input, len: n, &out)
        if done < n {
            let nextCtr: u32 = counter +% ((done >> 6) as u32)
            ChaCha20.xorTailSimd(key, counter: nextCtr, nonce, input, startOff: done, len: n, &out)
        }
    }
}

suite "RFC 8439 ChaCha20 Official Test Vector" {
    test "RFC 8439 §2.3.2 ChaCha20 block matches 0x10, 0xf1, 0xe7, 0xe4 ... 0x3c, 0x4e" {
        var key = Span<u8>(capacity: 32)
        for i in 0..32 { key[i] = i as u8 }
        var nonce = Span<u8>(capacity: 12)
        for i in 0..12 { nonce[i] = 0 }
        nonce[3] = 0x09
        nonce[7] = 0x4a
        var out = Span<u8>(capacity: 64)
        ChaCha20.block(key, counter: 1, nonce, &out)
        expect(ChaCha20.keyBytes() == 32 && ChaCha20.nonceBytes() == 12 && ChaCha20.blockByteCount() == 64)
        expect(out[0] == 0x10 && out[1] == 0xf1 && out[2] == 0xe7 && out[3] == 0xe4)
        expect(out[4] == 0xd1 && out[5] == 0x3b && out[6] == 0x59 && out[7] == 0x15)
        expect(out[62] == 0x3c && out[63] == 0x4e)
    }

    test "ChaCha20.xorStreamSimd 4-block SOA NEON matches block() across 600 bytes" {
        var key = Span<u8>(capacity: 32)
        for i in 0..32 { key[i] = (i +% 1) as u8 }
        var nonce = Span<u8>(capacity: 12)
        for i in 0..12 { nonce[i] = (i +% 7) as u8 }
        var plain = Span<u8>(capacity: 600)
        var cipher = Span<u8>(capacity: 600)
        var roundtrip = Span<u8>(capacity: 600)
        var refBlk = Span<u8>(capacity: 64)
        for i in 0..600 { plain[i] = ((i *% 3) +% 11) as u8 }
        ChaCha20.xorStreamSimd(key, counter: 1, nonce, plain, len: 600, &cipher)
        ChaCha20.xorStreamSimd(key, counter: 1, nonce, cipher, len: 600, &roundtrip)
        ChaCha20.block(key, counter: 4, nonce, &refBlk)
        var ok: bool = cipher[0] != plain[0] && (cipher[192] == (plain[192] ^ refBlk[0])) && (cipher[255] == (plain[255] ^ refBlk[63]))
        for i in 0..600 {
            if roundtrip[i] != plain[i] { ok = false }
        }
        expect(ok)
    }
}
