/// RFC 8439 ChaCha20 stream cipher (`proven`, `constant_time`, zero heap, 9-block `2×4-SOA NEON + 1 Scalar` kernel).
///
/// ```al
/// expect(ChaCha20.keyBytes == 32 && ChaCha20.nonceBytes == 12)
/// expect(ChaCha20.rotl32(0x1234_5678, by: 8) == 0x3456_7812)
/// ```
proven mod al.std.crypto.chacha20

use al.std.core.endian
use al.std.crypto.chacha20_avx2
use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// RFC 8439 ChaCha20 stream cipher in `al` (`effects constant_time, no_alloc, no_recursion`).
///
/// Features a **9-block (`576 B`/pass) `target(neon)` kernel** horizontally interleaving two 4-block
/// SOA NEON streams with one scalar GP-ALU block, a 4-block SOA (`256 B`) remainder pass, and an
/// automatic portable `target(scalar)` fallback verified against official RFC 8439 test vectors.
pub struct ChaCha20: Sendable {
    /// Key size in bytes (`32` bytes = 256 bits). @req(RFC-8439)
    pub static var keyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }

    /// Nonce size in bytes (`12` bytes = 96 bits). @req(RFC-8439)
    pub static var nonceBytes: usize spec { effects no_alloc, no_recursion; ensures result == 12 } { 12 }

    /// Keystream block size in bytes (`64` bytes = 16 `u32` words). @req(RFC-8439)
    pub static var blockByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }

    /// Constant-time 32-bit left rotation (`ROTL^n(x)`). @req(RFC-8439)
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun rotl32(_ x: u32, by n: u32) -> u32
    spec { effects no_alloc, no_recursion; requires n >= 1 && n < 32; ensures result == ((x << n) | (x >> (32 - n))) } { (x << n) | (x >> (32 - n)) }

    /// Little-endian `u32` load from `buf[off..off+4)`, backed by [[Endian.loadLE32]]. @req(RFC-8439)
    @inline(always)
    pub static fun loadLE32(_ buf: Span<u8>, at off: usize) -> u32
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 4 <= buf.count && buf.count <= 1_000_000_000 } { Endian.loadLE32(buf, at: off) }

    /// Little-endian `u32` store into `out[off..off+4)`, backed by [[Endian.storeLE32]]. @req(RFC-8439)
    @inline(always)
    pub static fun storeLE32(out: inout Span<u8>, at off: usize, _ v: u32)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 4 <= out.count && out.count <= 1_000_000_000 } { let _end: usize = Endian.storeLE32(&out, at: off, v) }

    @inline(always)
    private static fun quarterRound(st: inout Span<u32>, a: usize, b: usize, c: usize, d: usize)
    spec { effects no_alloc, no_recursion; requires a < 16 && b < 16 && c < 16 && d < 16 && st.count >= 16 } {
        st[a] = st[a] +% st[b]
        st[d] = ChaCha20.rotl32(st[d] ^ st[a], by: 16)
        st[c] = st[c] +% st[d]
        st[b] = ChaCha20.rotl32(st[b] ^ st[c], by: 12)
        st[a] = st[a] +% st[b]
        st[d] = ChaCha20.rotl32(st[d] ^ st[a], by: 8)
        st[c] = st[c] +% st[d]
        st[b] = ChaCha20.rotl32(st[b] ^ st[c], by: 7)
    }

    @inline(always)
    private static fun scalarColRound(st: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires st.count >= 16 } {
        ChaCha20.quarterRound(&st, a: 0, b: 4, c: 8, d: 12)
        ChaCha20.quarterRound(&st, a: 1, b: 5, c: 9, d: 13)
        ChaCha20.quarterRound(&st, a: 2, b: 6, c: 10, d: 14)
        ChaCha20.quarterRound(&st, a: 3, b: 7, c: 11, d: 15)
    }

    @inline(always)
    private static fun scalarDiagRound(st: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires st.count >= 16 } {
        ChaCha20.quarterRound(&st, a: 0, b: 5, c: 10, d: 15)
        ChaCha20.quarterRound(&st, a: 1, b: 6, c: 11, d: 12)
        ChaCha20.quarterRound(&st, a: 2, b: 7, c: 8, d: 13)
        ChaCha20.quarterRound(&st, a: 3, b: 4, c: 9, d: 14)
    }

    /// Generates one 64-byte RFC 8439 ChaCha20 keystream block for `(key, counter, nonce)`. @req(RFC-8439)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun block(_ key: Span<u8>, counter: u32, _ nonce: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && out.count >= 64 } {
        var initSt = Span<u32>(stack: 16)
        var work = Span<u32>(stack: 16)
        ChaCha20.loadInitWords(key, counter: counter, nonce, &initSt)
        for i in 0..16 { work[i] = initSt[i] }
        for _r in 0..10 {
            ChaCha20.scalarColRound(&work)
            ChaCha20.scalarDiagRound(&work)
        }
        for i in 0..16 { ChaCha20.storeLE32(&out, at: i * 4, work[i] +% initSt[i]) }
        ConstantTime.wipe(&initSt)
        ConstantTime.wipe(&work)
    }

    /// Encrypts or decrypts `input` into `out` using RFC 8439 ChaCha20 XOR keystream. @req(RFC-8439)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun xorStream(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, out: inout Span<u8>
    )
    spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && input.count <= out.count && input.count <= 1_000_000_000 && (counter as u64) + (((input.count as u64) + 63) >> 6) <= 0x1_0000_0000 } {
        ChaCha20.xorStreamCore(key, counter: counter, nonce, input, len: input.count, &out)
    }

    @inline(always)
    private static fun simdQrStep(r0: inout Simd4<u32>, r1: inout Simd4<u32>, r2: inout Simd4<u32>, r3: inout Simd4<u32>)
    spec { effects no_alloc, no_recursion } {
        r0 = r0.add(r1)
        r3 = r3.xor(r0).rotl(16)
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(12)
        r0 = r0.add(r1)
        r3 = r3.xor(r0).rotl(8)
        r2 = r2.add(r3)
        r1 = r1.xor(r2).rotl(7)
    }

    @inline(always)
    private static fun blockSimdCore(_ key: Span<u8>, counter: u32, _ nonce: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && out.count >= 64 } {
        let s0 = Simd4<u32>.make(0x61707865, 0x3320646e, 0x79622d32, 0x6b206574)
        let s1 = Simd4<u32>.load(key, at: 0)
        let s2 = Simd4<u32>.load(key, at: 16)
        let s3 = Simd4<u32>.make(counter, ChaCha20.loadLE32(nonce, at: 0), ChaCha20.loadLE32(nonce, at: 4), ChaCha20.loadLE32(nonce, at: 8))
        var r0: Simd4<u32> = s0
        var r1: Simd4<u32> = s1
        var r2: Simd4<u32> = s2
        var r3: Simd4<u32> = s3
        for _r in 0..10 {
            ChaCha20.simdQrStep(&r0, &r1, &r2, &r3)
            r1 = r1.rotateLanes(1)
            r2 = r2.rotateLanes(2)
            r3 = r3.rotateLanes(3)
            ChaCha20.simdQrStep(&r0, &r1, &r2, &r3)
            r1 = r1.rotateLanes(3)
            r2 = r2.rotateLanes(2)
            r3 = r3.rotateLanes(1)
        }
        r0.add(s0).store(&out, at: 0)
        r1.add(s1).store(&out, at: 16)
        r2.add(s2).store(&out, at: 32)
        r3.add(s3).store(&out, at: 48)
    }

    /// Generates one 64-byte RFC 8439 ChaCha20 keystream block using 4×128-bit `Simd4<u32>` registers. @req(RFC-8439)
    pub static fun blockSimd(_ key: Span<u8>, counter: u32, _ nonce: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && out.count >= 64 } {
        ChaCha20.blockSimdCore(key, counter: counter, nonce, &out)
    }

    @inline(always)
    private static fun qr2Cols(
        a0: inout Simd4<u32>, b0: inout Simd4<u32>, c0: inout Simd4<u32>, d0: inout Simd4<u32>,
        a1: inout Simd4<u32>, b1: inout Simd4<u32>, c1: inout Simd4<u32>, d1: inout Simd4<u32>,
        _ rot8Tbl: Simd16<u8>
    )
    spec { effects no_alloc, no_recursion } {
        a0 = a0.add(b0)
        a1 = a1.add(b1)
        d0 = d0.xor(a0).rotl(16)
        d1 = d1.xor(a1).rotl(16)
        c0 = c0.add(d0)
        c1 = c1.add(d1)
        b0 = b0.xor(c0).rotl(12)
        b1 = b1.xor(c1).rotl(12)
        a0 = a0.add(b0)
        a1 = a1.add(b1)
        d0 = d0.xor(a0).asSimd16().tbl(rot8Tbl).asSimd4()
        d1 = d1.xor(a1).asSimd16().tbl(rot8Tbl).asSimd4()
        c0 = c0.add(d0)
        c1 = c1.add(d1)
        b0 = b0.xor(c0).rotl(7)
        b1 = b1.xor(c1).rotl(7)
    }

    @inline(always)
    private static fun transposeXor4(
        _ inBuf: Span<u8>, baseOff: usize, wordOff: usize,
        _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>, out: inout Span<u8>
    )
    spec { effects no_alloc, no_recursion; requires baseOff <= 1_000_000_000 && wordOff <= 48 && baseOff + 256 <= inBuf.count && baseOff + 256 <= out.count } {
        let t0: Simd4<u32> = v0.zipLo(v1)
        let t1: Simd4<u32> = v0.zipHi(v1)
        let t2: Simd4<u32> = v2.zipLo(v3)
        let t3: Simd4<u32> = v2.zipHi(v3)
        let o0: usize = baseOff +% wordOff
        Simd4<u32>.load(inBuf, at: o0).xor(t0.asSimd2().zipLo(t2.asSimd2()).asSimd4()).store(&out, at: o0)
        Simd4<u32>.load(inBuf, at: o0 +% 64).xor(t0.asSimd2().zipHi(t2.asSimd2()).asSimd4()).store(&out, at: o0 +% 64)
        Simd4<u32>.load(inBuf, at: o0 +% 128).xor(t1.asSimd2().zipLo(t3.asSimd2()).asSimd4()).store(&out, at: o0 +% 128)
        Simd4<u32>.load(inBuf, at: o0 +% 192).xor(t1.asSimd2().zipHi(t3.asSimd2()).asSimd4()).store(&out, at: o0 +% 192)
    }

    @inline(always)
    private static fun addAndTransposeRow(
        _ input: Span<u8>, baseOff: usize, wordOff: usize, _ initW: Span<u32>,
        _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>, out: inout Span<u8>
    )
    spec { effects no_alloc, no_recursion; requires baseOff <= 1_000_000_000 && wordOff <= 48 && (wordOff >> 2) + 4 <= initW.count && baseOff + 256 <= input.count && baseOff + 256 <= out.count } {
        let wi: usize = wordOff >> 2
        ChaCha20.transposeXor4(
            input, baseOff: baseOff, wordOff: wordOff,
            v0.add(Simd4<u32>.splat(initW[wi])), v1.add(Simd4<u32>.splat(initW[wi +% 1])),
            v2.add(Simd4<u32>.splat(initW[wi +% 2])), v3.add(Simd4<u32>.splat(initW[wi +% 3])), &out
        )
    }

    @inline(always)
    private static fun xorBlockOutSimd(
        _ inBlk: Span<u8>, inOff: usize,
        _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>,
        out: inout Span<u8>, at outOff: usize
    )
    spec { effects no_alloc, no_recursion; requires inOff <= 1_000_000_000 && inOff + 64 <= inBlk.count && outOff <= 1_000_000_000 && outOff + 64 <= out.count } {
        Simd4<u32>.load(inBlk, at: inOff).xor(v0).store(&out, at: outOff)
        Simd4<u32>.load(inBlk, at: inOff +% 16).xor(v1).store(&out, at: outOff +% 16)
        Simd4<u32>.load(inBlk, at: inOff +% 32).xor(v2).store(&out, at: outOff +% 32)
        Simd4<u32>.load(inBlk, at: inOff +% 48).xor(v3).store(&out, at: outOff +% 48)
    }

    private static fun xorTailCore(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, startOff: usize, len n: usize, out: inout Span<u8>
    )
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && startOff <= n && n <= input.count && n <= out.count && n <= 1_000_000_000 } {
        var off: usize = startOff
        var ctr: u32 = counter
        var ks = Span<u8>(stack: 64)
        while off + 64 <= n limit n - off invariant off <= n {
            ChaCha20.blockSimdCore(key, counter: ctr, nonce, &ks)
            ChaCha20.xorBlockOutSimd(input, inOff: off, Simd4<u32>.load(ks, at: 0), Simd4<u32>.load(ks, at: 16), Simd4<u32>.load(ks, at: 32), Simd4<u32>.load(ks, at: 48), &out, at: off)
            off += 64
            ctr +%= 1
        }
        if off < n {
            ChaCha20.blockSimdCore(key, counter: ctr, nonce, &ks)
            let rem: usize = n - off
            for i in 0..rem { if off + i < input.count && off + i < out.count && i < 64 { out[off + i] = input[off + i] ^ ks[i] } }
        }
        ConstantTime.wipe(&ks)
    }

    /// Processes `< 256`-byte ChaCha20 tail blocks using single-block `Simd4<u32>` keystream.
    pub static fun xorTailSimd(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, startOff: usize, len n: usize, out: inout Span<u8>
    )
    spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && startOff <= n && n <= input.count && n <= out.count && n <= 1_000_000_000 } {
        ChaCha20.xorTailCore(key, counter: counter, nonce, input, startOff: startOff, len: n, &out)
    }

    @inline(always)
    private static fun loadInitWords(_ key: Span<u8>, counter: u32, _ nonce: Span<u8>, initW: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && initW.count >= 16 } {
        initW[0] = 0x61707865
        initW[1] = 0x3320646e
        initW[2] = 0x79622d32
        initW[3] = 0x6b206574
        for i in 0..8 { initW[4 +% i] = ChaCha20.loadLE32(key, at: i *% 4) }
        initW[12] = counter
        for i in 0..3 { initW[13 +% i] = ChaCha20.loadLE32(nonce, at: i *% 4) }
    }

    @inline(always)
    private static fun pass4Block(_ initW: Span<u32>, ctr: u32, _ rot8Tbl: Simd16<u8>, _ input: Span<u8>, at off: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires initW.count >= 16 && off <= 1_000_000_000 && off + 256 <= input.count && off + 256 <= out.count } {
        var x0 = Simd4<u32>.splat(initW[0])
        var x1 = Simd4<u32>.splat(initW[1])
        var x2 = Simd4<u32>.splat(initW[2])
        var x3 = Simd4<u32>.splat(initW[3])
        var x4 = Simd4<u32>.splat(initW[4])
        var x5 = Simd4<u32>.splat(initW[5])
        var x6 = Simd4<u32>.splat(initW[6])
        var x7 = Simd4<u32>.splat(initW[7])
        var x8 = Simd4<u32>.splat(initW[8])
        var x9 = Simd4<u32>.splat(initW[9])
        var x10 = Simd4<u32>.splat(initW[10])
        var x11 = Simd4<u32>.splat(initW[11])
        let s12 = Simd4<u32>.splat(ctr).add(Simd4<u32>.make(0, 1, 2, 3))
        var x12: Simd4<u32> = s12
        var x13 = Simd4<u32>.splat(initW[13])
        var x14 = Simd4<u32>.splat(initW[14])
        var x15 = Simd4<u32>.splat(initW[15])
        for _r in 0..10 {
            ChaCha20.qr2Cols(&x0, &x4, &x8, &x12, &x1, &x5, &x9, &x13, rot8Tbl)
            ChaCha20.qr2Cols(&x2, &x6, &x10, &x14, &x3, &x7, &x11, &x15, rot8Tbl)
            ChaCha20.qr2Cols(&x0, &x5, &x10, &x15, &x1, &x6, &x11, &x12, rot8Tbl)
            ChaCha20.qr2Cols(&x2, &x7, &x8, &x13, &x3, &x4, &x9, &x14, rot8Tbl)
        }
        ChaCha20.addAndTransposeRow(input, baseOff: off, wordOff: 0, initW, x0, x1, x2, x3, &out)
        ChaCha20.addAndTransposeRow(input, baseOff: off, wordOff: 16, initW, x4, x5, x6, x7, &out)
        ChaCha20.addAndTransposeRow(input, baseOff: off, wordOff: 32, initW, x8, x9, x10, x11, &out)
        ChaCha20.transposeXor4(input, baseOff: off, wordOff: 48, x12.add(s12), x13.add(Simd4<u32>.splat(initW[13])), x14.add(Simd4<u32>.splat(initW[14])), x15.add(Simd4<u32>.splat(initW[15])), &out)
    }

    @inline(always)
    private static fun pass9Block(_ initW: Span<u32>, ctr: u32, _ rot8Tbl: Simd16<u8>, _ input: Span<u8>, at off: usize, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires initW.count >= 16 && off <= 1_000_000_000 && off + 576 <= input.count && off + 576 <= out.count } {
        var x0 = Simd4<u32>.splat(initW[0])
        var x1 = Simd4<u32>.splat(initW[1])
        var x2 = Simd4<u32>.splat(initW[2])
        var x3 = Simd4<u32>.splat(initW[3])
        var x4 = Simd4<u32>.splat(initW[4])
        var x5 = Simd4<u32>.splat(initW[5])
        var x6 = Simd4<u32>.splat(initW[6])
        var x7 = Simd4<u32>.splat(initW[7])
        var x8 = Simd4<u32>.splat(initW[8])
        var x9 = Simd4<u32>.splat(initW[9])
        var x10 = Simd4<u32>.splat(initW[10])
        var x11 = Simd4<u32>.splat(initW[11])
        let s12x = Simd4<u32>.splat(ctr).add(Simd4<u32>.make(0, 1, 2, 3))
        var x12: Simd4<u32> = s12x
        var x13 = Simd4<u32>.splat(initW[13])
        var x14 = Simd4<u32>.splat(initW[14])
        var x15 = Simd4<u32>.splat(initW[15])
        var y0 = x0
        var y1 = x1
        var y2 = x2
        var y3 = x3
        var y4 = x4
        var y5 = x5
        var y6 = x6
        var y7 = x7
        var y8 = x8
        var y9 = x9
        var y10 = x10
        var y11 = x11
        let s12y = Simd4<u32>.splat(ctr).add(Simd4<u32>.make(4, 5, 6, 7))
        var y12: Simd4<u32> = s12y
        var y13 = x13
        var y14 = x14
        var y15 = x15
        var s = Span<u32>(stack: 16)
        for i in 0..16 { s[i] = initW[i] }
        s[12] = ctr +% 8
        for _r in 0..10 {
            ChaCha20.qr2Cols(&x0, &x4, &x8, &x12, &y0, &y4, &y8, &y12, rot8Tbl)
            ChaCha20.qr2Cols(&x1, &x5, &x9, &x13, &y1, &y5, &y9, &y13, rot8Tbl)
            ChaCha20.scalarColRound(&s)
            ChaCha20.qr2Cols(&x2, &x6, &x10, &x14, &y2, &y6, &y10, &y14, rot8Tbl)
            ChaCha20.qr2Cols(&x3, &x7, &x11, &x15, &y3, &y7, &y11, &y15, rot8Tbl)
            ChaCha20.qr2Cols(&x0, &x5, &x10, &x15, &y0, &y5, &y10, &y15, rot8Tbl)
            ChaCha20.qr2Cols(&x1, &x6, &x11, &x12, &y1, &y6, &y11, &y12, rot8Tbl)
            ChaCha20.scalarDiagRound(&s)
            ChaCha20.qr2Cols(&x2, &x7, &x8, &x13, &y2, &y7, &y8, &y13, rot8Tbl)
            ChaCha20.qr2Cols(&x3, &x4, &x9, &x14, &y3, &y4, &y9, &y14, rot8Tbl)
        }
        ChaCha20.addAndTransposeRow(input, baseOff: off, wordOff: 0, initW, x0, x1, x2, x3, &out)
        ChaCha20.addAndTransposeRow(input, baseOff: off, wordOff: 16, initW, x4, x5, x6, x7, &out)
        ChaCha20.addAndTransposeRow(input, baseOff: off, wordOff: 32, initW, x8, x9, x10, x11, &out)
        ChaCha20.transposeXor4(input, baseOff: off, wordOff: 48, x12.add(s12x), x13.add(Simd4<u32>.splat(initW[13])), x14.add(Simd4<u32>.splat(initW[14])), x15.add(Simd4<u32>.splat(initW[15])), &out)
        ChaCha20.addAndTransposeRow(input, baseOff: off +% 256, wordOff: 0, initW, y0, y1, y2, y3, &out)
        ChaCha20.addAndTransposeRow(input, baseOff: off +% 256, wordOff: 16, initW, y4, y5, y6, y7, &out)
        ChaCha20.addAndTransposeRow(input, baseOff: off +% 256, wordOff: 32, initW, y8, y9, y10, y11, &out)
        ChaCha20.transposeXor4(input, baseOff: off +% 256, wordOff: 48, y12.add(s12y), y13.add(Simd4<u32>.splat(initW[13])), y14.add(Simd4<u32>.splat(initW[14])), y15.add(Simd4<u32>.splat(initW[15])), &out)
        ChaCha20.xorBlockOutSimd(
            input, inOff: off +% 512,
            Simd4<u32>.make(s[0] +% initW[0], s[1] +% initW[1], s[2] +% initW[2], s[3] +% initW[3]),
            Simd4<u32>.make(s[4] +% initW[4], s[5] +% initW[5], s[6] +% initW[6], s[7] +% initW[7]),
            Simd4<u32>.make(s[8] +% initW[8], s[9] +% initW[9], s[10] +% initW[10], s[11] +% initW[11]),
            Simd4<u32>.make(s[12] +% (ctr +% 8), s[13] +% initW[13], s[14] +% initW[14], s[15] +% initW[15]), &out, at: off +% 512
        )
    }

    private @target(avx512) static fun xorBlocksBulk(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && n <= input.count && n <= out.count && n <= 1_000_000_000; ensures result <= n } {
        ChaCha20Avx2.xorBlocks8Loop(key, counter: counter, nonce, input, startOff: 0, len: n, &out)
    }

    private @target(avx2) static fun xorBlocksBulk(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && n <= input.count && n <= out.count && n <= 1_000_000_000; ensures result <= n } {
        ChaCha20Avx2.xorBlocks8Loop(key, counter: counter, nonce, input, startOff: 0, len: n, &out)
    }

    private @target(simd) static fun xorBlocksBulk(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && n <= input.count && n <= out.count && n <= 1_000_000_000; ensures result <= n } {
        var initW = Span<u32>(stack: 16)
        ChaCha20.loadInitWords(key, counter: counter, nonce, &initW)
        let rot8Tbl: Simd16<u8> = Simd4<u32>.make(0x0201_0003, 0x0605_0407, 0x0A09_080B, 0x0E0D_0C0F).asSimd16()
        var off: usize = 0
        var ctr: u32 = counter
        while off + 256 <= n limit n - off invariant off <= n {
            ChaCha20.pass4Block(initW, ctr: ctr, rot8Tbl, input, at: off, &out)
            off += 256
            ctr +%= 4
        }
        ConstantTime.wipe(&initW)
        off
    }

    private @target(neon) static fun xorBlocksBulk(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && n <= input.count && n <= out.count && n <= 1_000_000_000; ensures result <= n } {
        var initW = Span<u32>(stack: 16)
        ChaCha20.loadInitWords(key, counter: counter, nonce, &initW)
        let rot8Tbl: Simd16<u8> = Simd4<u32>.make(0x0201_0003, 0x0605_0407, 0x0A09_080B, 0x0E0D_0C0F).asSimd16()
        var off: usize = 0
        var ctr: u32 = counter
        while off + 576 <= n limit n - off invariant off <= n {
            ChaCha20.pass9Block(initW, ctr: ctr, rot8Tbl, input, at: off, &out)
            off += 576
            ctr +%= 9
        }
        while off + 256 <= n limit n - off invariant off <= n {
            ChaCha20.pass4Block(initW, ctr: ctr, rot8Tbl, input, at: off, &out)
            off += 256
            ctr +%= 4
        }
        ConstantTime.wipe(&initW)
        off
    }

    private @target(scalar) static fun xorBlocksBulk(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && n <= input.count && n <= out.count && n <= 1_000_000_000; ensures result <= n } { 0 }

    private static fun xorStreamCore(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, len n: usize, out: inout Span<u8>
    )
    spec { effects no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && n <= input.count && n <= out.count && n <= 1_000_000_000 && (counter as u64) + (((n as u64) + 63) >> 6) <= 0x1_0000_0000 } {
        let done: usize = ChaCha20.xorBlocksBulk(key, counter: counter, nonce, input, len: n, &out)
        if done < n { ChaCha20.xorTailCore(key, counter: counter +% ((done >> 6) as u32), nonce, input, startOff: done, len: n, &out) }
    }

    /// High-throughput 9-block + 4-block `target(neon)` / 8-block `Simd8<u32>` RFC 8439 ChaCha20 XOR stream. @req(RFC-8439)
    pub static fun xorStreamSimd(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>, out: inout Span<u8>
    )
    spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 12 && input.count <= out.count && input.count <= 1_000_000_000 && (counter as u64) + (((input.count as u64) + 63) >> 6) <= 0x1_0000_0000 } {
        ChaCha20.xorStreamCore(key, counter: counter, nonce, input, len: input.count, &out)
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
        expect(ChaCha20.keyBytes == 32 && ChaCha20.nonceBytes == 12 && ChaCha20.blockByteCount == 64)
        expect(out[0] == 0x10 && out[1] == 0xf1 && out[2] == 0xe7 && out[3] == 0xe4 && out[4] == 0xd1 && out[62] == 0x3c && out[63] == 0x4e)
    }

    test "ChaCha20.xorStreamSimd 9-block + 4-block NEON matches block() across 1500 bytes (2x576B + 256B + 92B)" {
        var key = Span<u8>(capacity: 32)
        for i in 0..32 { key[i] = (i +% 1) as u8 }
        var nonce = Span<u8>(capacity: 12)
        for i in 0..12 { nonce[i] = (i +% 7) as u8 }
        var plain = Span<u8>(capacity: 1500)
        var cipher = Span<u8>(capacity: 1500)
        var roundtrip = Span<u8>(capacity: 1500)
        var refBlk = Span<u8>(capacity: 64)
        for i in 0..1500 { plain[i] = ((i *% 3) +% 11) as u8 }
        ChaCha20.xorStreamSimd(key, counter: 1, nonce, plain, &cipher)
        ChaCha20.xorStreamSimd(key, counter: 1, nonce, cipher, &roundtrip)
        var ok: bool = cipher[0] != plain[0]
        ChaCha20.block(key, counter: 4, nonce, &refBlk)
        if cipher[192] != (plain[192] ^ refBlk[0]) || cipher[255] != (plain[255] ^ refBlk[63]) { ok = false }
        ChaCha20.block(key, counter: 9, nonce, &refBlk)
        if cipher[512] != (plain[512] ^ refBlk[0]) || cipher[575] != (plain[575] ^ refBlk[63]) { ok = false }
        ChaCha20.block(key, counter: 19, nonce, &refBlk)
        if cipher[1152] != (plain[1152] ^ refBlk[0]) || cipher[1215] != (plain[1215] ^ refBlk[63]) { ok = false }
        ChaCha20.block(key, counter: 24, nonce, &refBlk)
        if cipher[1472] != (plain[1472] ^ refBlk[0]) || cipher[1499] != (plain[1499] ^ refBlk[27]) { ok = false }
        for i in 0..1500 { if roundtrip[i] != plain[i] { ok = false } }
        expect(ok)
    }
}
