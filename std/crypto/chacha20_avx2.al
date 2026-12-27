/// 8-Block (`512 B`) 256-Bit `Simd8<u32>` SOA RFC 8439 ChaCha20 Kernel for AVX2 (`%ymm`) & RVV 1.0 (`t768`).
///
/// Computes 8 independent ChaCha20 blocks in parallel across 16×256-bit `Simd8<u32>` registers (`vpaddd`/`vpxor`/
/// `vpslld`/`vpsrld` on x86-64 AVX2, `vadd.vv`/`vxor.vv` on RISC-V RVV 1.0), zero heap, zero LUTs (`0` `W0206`),
/// `proven mod`. Selected automatically by `ChaCha20` and `ChaCha20Neon` on `x86_64` and `riscv64`.
///
/// ```al
/// expect(ChaCha20Avx2.strideBytes == 512)
/// ```
proven mod al.std.crypto.chacha20_avx2

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// 256-bit 8-block SOA `Simd8<u32>` ChaCha20 stream kernel (`effects no_alloc, no_recursion`, called under outer `constant_time`).
pub struct ChaCha20Avx2: Sendable {
    /// Bytes processed per 8-block `Simd8<u32>` SOA pass (`512` bytes = `8 × 64 B`).
    pub static var strideBytes: usize spec { effects no_alloc, no_recursion; ensures result == 512 } { 512 }

    @inline(always)
    private static fun qr8(a: inout Simd8<u32>, b: inout Simd8<u32>, c: inout Simd8<u32>, d: inout Simd8<u32>)
    spec { effects no_alloc, no_recursion } {
        a = a +% b
        let d0: Simd8<u32> = d ^ a
        d = (d0 << 16) | (d0 >> 16)
        c = c +% d
        let b0: Simd8<u32> = b ^ c
        b = (b0 << 12) | (b0 >> 20)
        a = a +% b
        let d1: Simd8<u32> = d ^ a
        d = (d1 << 8) | (d1 >> 24)
        c = c +% d
        let b1: Simd8<u32> = b ^ c
        b = (b1 << 7) | (b1 >> 25)
    }

    @inline(always)
    private static fun transposeXor4Half(
        _ inBuf: Span<u8>, baseOff: usize, wordOff: usize,
        _ v0: Simd4<u32>, _ v1: Simd4<u32>, _ v2: Simd4<u32>, _ v3: Simd4<u32>, out: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires baseOff <= 1_000_000_000 && wordOff <= 48 && baseOff + 256 <= inBuf.count && baseOff + 256 <= out.count
    } {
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
    private static fun lo4(_ v: Simd8<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } {
        Simd4<u32>.make(v[0], v[1], v[2], v[3])
    }

    @inline(always)
    private static fun hi4(_ v: Simd8<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } {
        Simd4<u32>.make(v[4], v[5], v[6], v[7])
    }

    @inline(always)
    private static fun xorRow8(
        _ input: Span<u8>, baseOff: usize, wordOff: usize,
        _ v0: Simd8<u32>, _ v1: Simd8<u32>, _ v2: Simd8<u32>, _ v3: Simd8<u32>, out: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires baseOff <= 1_000_000_000 && wordOff <= 48 && baseOff + 512 <= input.count && baseOff + 512 <= out.count
    } {
        ChaCha20Avx2.transposeXor4Half(
            input, baseOff: baseOff, wordOff: wordOff,
            ChaCha20Avx2.lo4(v0), ChaCha20Avx2.lo4(v1), ChaCha20Avx2.lo4(v2), ChaCha20Avx2.lo4(v3), &out
        )
        ChaCha20Avx2.transposeXor4Half(
            input, baseOff: baseOff +% 256, wordOff: wordOff,
            ChaCha20Avx2.hi4(v0), ChaCha20Avx2.hi4(v1), ChaCha20Avx2.hi4(v2), ChaCha20Avx2.hi4(v3), &out
        )
    }

    @inline(always)
    private static fun pass8Block(
        _ initW: Span<u32>, ctr: u32, _ input: Span<u8>, at off: usize, out: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires initW.count >= 16 && off <= 1_000_000_000 && off + 512 <= input.count && off + 512 <= out.count
    } {
        let s0 = Simd8<u32>.splat(initW[0])
        let s1 = Simd8<u32>.splat(initW[1])
        let s2 = Simd8<u32>.splat(initW[2])
        let s3 = Simd8<u32>.splat(initW[3])
        let s4 = Simd8<u32>.splat(initW[4])
        let s5 = Simd8<u32>.splat(initW[5])
        let s6 = Simd8<u32>.splat(initW[6])
        let s7 = Simd8<u32>.splat(initW[7])
        let s8 = Simd8<u32>.splat(initW[8])
        let s9 = Simd8<u32>.splat(initW[9])
        let s10 = Simd8<u32>.splat(initW[10])
        let s11 = Simd8<u32>.splat(initW[11])
        let s12: Simd8<u32> = Simd8<u32>.splat(ctr) +% Simd8<u32>.make(0, 1, 2, 3, 4, 5, 6, 7)
        let s13 = Simd8<u32>.splat(initW[13])
        let s14 = Simd8<u32>.splat(initW[14])
        let s15 = Simd8<u32>.splat(initW[15])
        var x0: Simd8<u32> = s0
        var x1: Simd8<u32> = s1
        var x2: Simd8<u32> = s2
        var x3: Simd8<u32> = s3
        var x4: Simd8<u32> = s4
        var x5: Simd8<u32> = s5
        var x6: Simd8<u32> = s6
        var x7: Simd8<u32> = s7
        var x8: Simd8<u32> = s8
        var x9: Simd8<u32> = s9
        var x10: Simd8<u32> = s10
        var x11: Simd8<u32> = s11
        var x12: Simd8<u32> = s12
        var x13: Simd8<u32> = s13
        var x14: Simd8<u32> = s14
        var x15: Simd8<u32> = s15
        for _r in 0..10 {
            ChaCha20Avx2.qr8(&x0, &x4, &x8, &x12)
            ChaCha20Avx2.qr8(&x1, &x5, &x9, &x13)
            ChaCha20Avx2.qr8(&x2, &x6, &x10, &x14)
            ChaCha20Avx2.qr8(&x3, &x7, &x11, &x15)
            ChaCha20Avx2.qr8(&x0, &x5, &x10, &x15)
            ChaCha20Avx2.qr8(&x1, &x6, &x11, &x12)
            ChaCha20Avx2.qr8(&x2, &x7, &x8, &x13)
            ChaCha20Avx2.qr8(&x3, &x4, &x9, &x14)
        }
        ChaCha20Avx2.xorRow8(input, baseOff: off, wordOff: 0, x0 +% s0, x1 +% s1, x2 +% s2, x3 +% s3, &out)
        ChaCha20Avx2.xorRow8(input, baseOff: off, wordOff: 16, x4 +% s4, x5 +% s5, x6 +% s6, x7 +% s7, &out)
        ChaCha20Avx2.xorRow8(input, baseOff: off, wordOff: 32, x8 +% s8, x9 +% s9, x10 +% s10, x11 +% s11, &out)
        ChaCha20Avx2.xorRow8(input, baseOff: off, wordOff: 48, x12 +% s12, x13 +% s13, x14 +% s14, x15 +% s15, &out)
    }

    /// Processes full 512-byte (`8`-block) chunks from `startOff` into `out` via 256-bit `Simd8<u32>`, returning next byte offset.
    pub static fun xorBlocks8Loop(
        _ key: Span<u8>, counter: u32, _ nonce: Span<u8>, _ input: Span<u8>,
        startOff: usize, len n: usize, out: inout Span<u8>
    ) -> usize
    spec {
        effects no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && startOff <= n && n <= input.count && n <= out.count && n <= 1_000_000_000
        ensures result <= n
    } {
        var initW = Span<u32>(stack: 16)
        initW[0] = 0x61707865
        initW[1] = 0x3320646e
        initW[2] = 0x79622d32
        initW[3] = 0x6b206574
        for i in 0..8 { initW[4 +% i] = Endian.loadLE32(key, at: i *% 4) }
        initW[12] = counter
        for i in 0..3 { initW[13 +% i] = Endian.loadLE32(nonce, at: i *% 4) }
        var off: usize = startOff
        var ctr: u32 = counter
        while off + 512 <= n limit n - off invariant off <= n {
            ChaCha20Avx2.pass8Block(initW, ctr: ctr, input, at: off, &out)
            off += 512
            ctr +%= 8
        }
        ConstantTime.wipe(&initW)
        off
    }
}

test "ChaCha20Avx2 8-block Simd8<u32> kernel matches RFC 8439 §2.3.2 & involution across 1536 bytes" {
    var key = Span<u8>(stack: 32)
    for i in 0..32 { key[i] = i as u8 }
    var nonce = Span<u8>(stack: 12)
    nonce[3] = 0x09
    nonce[7] = 0x4a
    var zeros = Span<u8>(stack: 1536)
    var ks = Span<u8>(stack: 1536)
    let done: usize = ChaCha20Avx2.xorBlocks8Loop(key, counter: 1, nonce, zeros, startOff: 0, len: 1536, &ks)
    expect(done == 1536)
    // Block 0 (counter=1) matches official RFC 8439 §2.3.2 vector: 10 f1 e7 e4 d1 ... 3c 4e
    expect(ks[0] == 0x10 && ks[1] == 0xf1 && ks[2] == 0xe7 && ks[3] == 0xe4 && ks[4] == 0xd1 && ks[62] == 0x3c && ks[63] == 0x4e)
    // Involution across all 3×512B (24 blocks) including non-zero startOff=512
    var plain = Span<u8>(stack: 1536)
    var ct = Span<u8>(stack: 1536)
    var rt = Span<u8>(stack: 1536)
    for i in 0..1536 { plain[i] = ((i *% 7) +% 13) as u8 }
    let d1: usize = ChaCha20Avx2.xorBlocks8Loop(key, counter: 1, nonce, plain, startOff: 0, len: 1536, &ct)
    let d2: usize = ChaCha20Avx2.xorBlocks8Loop(key, counter: 1, nonce, ct, startOff: 0, len: 1536, &rt)
    expect(d1 == 1536 && d2 == 1536 && ConstantTime.equalBytes(plain, rt))
    // Non-zero startOff=512 (counter=9) matches second 512B chunk bit-for-bit
    var sub = Span<u8>(stack: 1536)
    let d3: usize = ChaCha20Avx2.xorBlocks8Loop(key, counter: 9, nonce, plain, startOff: 512, len: 1536, &sub)
    expect(d3 == 1536 && ConstantTime.equalBytes(sub[512..1536], ct[512..1536]))
}
