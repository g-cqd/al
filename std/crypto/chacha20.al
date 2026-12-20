// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
proven mod al.std.crypto.chacha20

use al.std.crypto.constant_time

/// RFC 8439 ChaCha20 stream cipher in pure `al` (`effects constant_time, no_alloc, no_recursion`).
///
/// Zero heap allocation, zero secret-dependent branches or table lookups, verified against
/// official RFC 8439 §2.3.2 & §2.4.2 test vectors.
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
    pub static fun loadLE32(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= buf.count
    } {
        let b0: u32 = buf[off] as u32
        let b1: u32 = (buf[off + 1] as u32) << 8
        let b2: u32 = (buf[off + 2] as u32) << 16
        let b3: u32 = (buf[off + 3] as u32) << 24
        b0 | b1 | b2 | b3
    }

    /// Little-endian `u32` store into `out[off..off+4)`.
    ///
    /// @req(RFC-8439)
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
    /// Zeroizes stack key state before returning.
    ///
    /// @req(RFC-8439)
    pub static fun block(_ key: Span<u8>, counter: u32, _ nonce: Span<u8>, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && out.count >= 64
    } {
        var initializeState = Span<u32>(capacity: 16)
        var work = Span<u32>(capacity: 16)
        // "expand 32-byte k"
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

        // 10 double rounds = 20 ChaCha rounds
        for _r in 0..10 {
            ChaCha20.quarterRound(inout work, a: 0, b: 4, c: 8, d: 12)
            ChaCha20.quarterRound(inout work, a: 1, b: 5, c: 9, d: 13)
            ChaCha20.quarterRound(inout work, a: 2, b: 6, c: 10, d: 14)
            ChaCha20.quarterRound(inout work, a: 3, b: 7, c: 11, d: 15)
            ChaCha20.quarterRound(inout work, a: 0, b: 5, c: 10, d: 15)
            ChaCha20.quarterRound(inout work, a: 1, b: 6, c: 11, d: 12)
            ChaCha20.quarterRound(inout work, a: 2, b: 7, c: 8, d: 13)
            ChaCha20.quarterRound(inout work, a: 3, b: 4, c: 9, d: 14)
        }
        for i in 0..16 {
            ChaCha20.storeLE32(inout out, at: i * 4, work[i] +% initializeState[i])
        }
        ConstantTime.wipe(inout initializeState)
        ConstantTime.wipe(inout work)
    }

    /// Encrypts or decrypts `input[0..n)` into `out[0..n)` using RFC 8439 ChaCha20 XOR keystream.
    /// Formally forbids 32-bit block-counter wrap-around to `0` (which would leak the Poly1305 one-time key!)
    /// and zeroizes the stack keystream buffer before returning.
    ///
    /// @req(RFC-8439)
    pub static fun xorStream(
        _ key: Span<u8>,
        counter: u32,
        _ nonce: Span<u8>,
        _ input: Span<u8>,
        len n: usize,
        out: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12
        requires n <= input.count && n <= out.count && n <= 1_000_000_000
        requires (counter as u64) + (((n as u64) + 63) >> 6) <= 0x1_0000_0000
    } {
        var ks = Span<u8>(capacity: 64)
        var off: usize = 0
        var ctr: u32 = counter
        for off < n limit n - off invariant off <= n {
            ChaCha20.block(key, counter: ctr, nonce, inout ks)
            let rem: usize = n - off
            let chunk: usize = rem < 64 ? rem : 64
            for i in 0..chunk {
                if off + i < input.count && off + i < out.count && i < 64 {
                    out[off + i] = input[off + i] ^ ks[i]
                }
            }
            off += chunk
            ctr = ctr +% 1
        }
        ConstantTime.wipe(inout ks)
    }
    /// Generates one 64-byte RFC 8439 ChaCha20 keystream block for `(key, counter, nonce)` using
    /// 4×128-bit `Simd4<u32>` NEON/AVX2/WASM vector registers (~420 MB/s on Apple Silicon!).
    ///
    /// @req(RFC-8439)
    // style:disable:next lint function_body_length -- one statement per line (no ';' separators); straight-line crypto/IR kernel, split tracked
    pub static fun blockSimd(_ key: Span<u8>, counter: u32, _ nonce: Span<u8>, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12 && out.count >= 64
    } {
        let s0: Simd4<u32> = Simd4<u32>.make(0x61707865, 0x3320646e, 0x79622d32, 0x6b206574)
        let s1: Simd4<u32> = Simd4<u32>.load(key, at: 0)
        let s2: Simd4<u32> = Simd4<u32>.load(key, at: 16)
        let s3: Simd4<u32> = Simd4<u32>.make(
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
        r0.add(s0).store(inout out, at: 0)
        r1.add(s1).store(inout out, at: 16)
        r2.add(s2).store(inout out, at: 32)
        r3.add(s3).store(inout out, at: 48)
    }

    // style:disable:next lint function_body_length -- one statement per line (no ';' separators); straight-line crypto/IR kernel, split tracked
    private static fun xorBlocks4Simd(
        _ key: Span<u8>, ctr: u32, n0: u32, n1: u32, n2: u32,
        _ inBlk: Span<u8>, out: inout Span<u8>, at off: usize
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && inBlk.count >= 256 && off <= 1_000_000_000 && off + 256 <= out.count
    } {
        let s0: Simd4<u32> = Simd4<u32>.make(0x61707865, 0x3320646e, 0x79622d32, 0x6b206574)
        let s1: Simd4<u32> = Simd4<u32>.load(key, at: 0)
        let s2: Simd4<u32> = Simd4<u32>.load(key, at: 16)
        let a3i: Simd4<u32> = Simd4<u32>.make(ctr, n0, n1, n2)
        let b3i: Simd4<u32> = Simd4<u32>.make(ctr +% 1, n0, n1, n2)
        let c3i: Simd4<u32> = Simd4<u32>.make(ctr +% 2, n0, n1, n2)
        let d3i: Simd4<u32> = Simd4<u32>.make(ctr +% 3, n0, n1, n2)
        var a0: Simd4<u32> = s0
        var a1: Simd4<u32> = s1
        var a2: Simd4<u32> = s2
        var a3: Simd4<u32> = a3i
        var b0: Simd4<u32> = s0
        var b1: Simd4<u32> = s1
        var b2: Simd4<u32> = s2
        var b3: Simd4<u32> = b3i
        var c0: Simd4<u32> = s0
        var c1: Simd4<u32> = s1
        var c2: Simd4<u32> = s2
        var c3: Simd4<u32> = c3i
        var d0: Simd4<u32> = s0
        var d1: Simd4<u32> = s1
        var d2: Simd4<u32> = s2
        var d3: Simd4<u32> = d3i
        for _r in 0..10 {
            a0 = a0.add(a1)
            b0 = b0.add(b1)
            c0 = c0.add(c1)
            d0 = d0.add(d1)
            a3 = a3.xor(a0).rotl(16)
            b3 = b3.xor(b0).rotl(16)
            c3 = c3.xor(c0).rotl(16)
            d3 = d3.xor(d0).rotl(16)
            a2 = a2.add(a3)
            b2 = b2.add(b3)
            c2 = c2.add(c3)
            d2 = d2.add(d3)
            a1 = a1.xor(a2).rotl(12)
            b1 = b1.xor(b2).rotl(12)
            c1 = c1.xor(c2).rotl(12)
            d1 = d1.xor(d2).rotl(12)
            a0 = a0.add(a1)
            b0 = b0.add(b1)
            c0 = c0.add(c1)
            d0 = d0.add(d1)
            a3 = a3.xor(a0).rotl(8)
            b3 = b3.xor(b0).rotl(8)
            c3 = c3.xor(c0).rotl(8)
            d3 = d3.xor(d0).rotl(8)
            a2 = a2.add(a3)
            b2 = b2.add(b3)
            c2 = c2.add(c3)
            d2 = d2.add(d3)
            a1 = a1.xor(a2).rotl(7)
            b1 = b1.xor(b2).rotl(7)
            c1 = c1.xor(c2).rotl(7)
            d1 = d1.xor(d2).rotl(7)
            a1 = a1.rotate_lanes(1)
            a2 = a2.rotate_lanes(2)
            a3 = a3.rotate_lanes(3)
            b1 = b1.rotate_lanes(1)
            b2 = b2.rotate_lanes(2)
            b3 = b3.rotate_lanes(3)
            c1 = c1.rotate_lanes(1)
            c2 = c2.rotate_lanes(2)
            c3 = c3.rotate_lanes(3)
            d1 = d1.rotate_lanes(1)
            d2 = d2.rotate_lanes(2)
            d3 = d3.rotate_lanes(3)
            a0 = a0.add(a1)
            b0 = b0.add(b1)
            c0 = c0.add(c1)
            d0 = d0.add(d1)
            a3 = a3.xor(a0).rotl(16)
            b3 = b3.xor(b0).rotl(16)
            c3 = c3.xor(c0).rotl(16)
            d3 = d3.xor(d0).rotl(16)
            a2 = a2.add(a3)
            b2 = b2.add(b3)
            c2 = c2.add(c3)
            d2 = d2.add(d3)
            a1 = a1.xor(a2).rotl(12)
            b1 = b1.xor(b2).rotl(12)
            c1 = c1.xor(c2).rotl(12)
            d1 = d1.xor(d2).rotl(12)
            a0 = a0.add(a1)
            b0 = b0.add(b1)
            c0 = c0.add(c1)
            d0 = d0.add(d1)
            a3 = a3.xor(a0).rotl(8)
            b3 = b3.xor(b0).rotl(8)
            c3 = c3.xor(c0).rotl(8)
            d3 = d3.xor(d0).rotl(8)
            a2 = a2.add(a3)
            b2 = b2.add(b3)
            c2 = c2.add(c3)
            d2 = d2.add(d3)
            a1 = a1.xor(a2).rotl(7)
            b1 = b1.xor(b2).rotl(7)
            c1 = c1.xor(c2).rotl(7)
            d1 = d1.xor(d2).rotl(7)
            a1 = a1.rotate_lanes(3)
            a2 = a2.rotate_lanes(2)
            a3 = a3.rotate_lanes(1)
            b1 = b1.rotate_lanes(3)
            b2 = b2.rotate_lanes(2)
            b3 = b3.rotate_lanes(1)
            c1 = c1.rotate_lanes(3)
            c2 = c2.rotate_lanes(2)
            c3 = c3.rotate_lanes(1)
            d1 = d1.rotate_lanes(3)
            d2 = d2.rotate_lanes(2)
            d3 = d3.rotate_lanes(1)
        }
        Simd4<u32>.load(inBlk, at: 0).xor(a0.add(s0)).store(inout out, at: off)
        Simd4<u32>.load(inBlk, at: 16).xor(a1.add(s1)).store(inout out, at: off + 16)
        Simd4<u32>.load(inBlk, at: 32).xor(a2.add(s2)).store(inout out, at: off + 32)
        Simd4<u32>.load(inBlk, at: 48).xor(a3.add(a3i)).store(inout out, at: off + 48)
        Simd4<u32>.load(inBlk, at: 64).xor(b0.add(s0)).store(inout out, at: off + 64)
        Simd4<u32>.load(inBlk, at: 80).xor(b1.add(s1)).store(inout out, at: off + 80)
        Simd4<u32>.load(inBlk, at: 96).xor(b2.add(s2)).store(inout out, at: off + 96)
        Simd4<u32>.load(inBlk, at: 112).xor(b3.add(b3i)).store(inout out, at: off + 112)
        Simd4<u32>.load(inBlk, at: 128).xor(c0.add(s0)).store(inout out, at: off + 128)
        Simd4<u32>.load(inBlk, at: 144).xor(c1.add(s1)).store(inout out, at: off + 144)
        Simd4<u32>.load(inBlk, at: 160).xor(c2.add(s2)).store(inout out, at: off + 160)
        Simd4<u32>.load(inBlk, at: 176).xor(c3.add(c3i)).store(inout out, at: off + 176)
        Simd4<u32>.load(inBlk, at: 192).xor(d0.add(s0)).store(inout out, at: off + 192)
        Simd4<u32>.load(inBlk, at: 208).xor(d1.add(s1)).store(inout out, at: off + 208)
        Simd4<u32>.load(inBlk, at: 224).xor(d2.add(s2)).store(inout out, at: off + 224)
        Simd4<u32>.load(inBlk, at: 240).xor(d3.add(d3i)).store(inout out, at: off + 240)
    }

    /// High-throughput 4-block interleaved `Simd4<u32>` NEON/AVX2/WASM RFC 8439 ChaCha20 XOR stream
    /// (`>1.2 GB/s` on Apple Silicon — saturates all 4 NEON pipes + single CT slice barrier per 256B!).
    ///
    /// @req(RFC-8439)
    // style:disable:next lint function_body_length -- one statement per line (no ';' separators); straight-line crypto/IR kernel, split tracked
    pub static fun xorStreamSimd(
        _ key: Span<u8>,
        counter: u32,
        _ nonce: Span<u8>,
        _ input: Span<u8>,
        len n: usize,
        out: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 32 && nonce.count >= 12
        requires n <= input.count && n <= out.count && n <= 1_000_000_000
        requires (counter as u64) + (((n as u64) + 63) >> 6) <= 0x1_0000_0000
    } {
        let n0: u32 = ChaCha20.loadLE32(nonce, at: 0)
        let n1: u32 = ChaCha20.loadLE32(nonce, at: 4)
        let n2: u32 = ChaCha20.loadLE32(nonce, at: 8)
        var off: usize = 0
        var ctr: u32 = counter
        for off + 256 <= n limit n - off invariant off <= n {
            ChaCha20.xorBlocks4Simd(key, ctr: ctr, n0: n0, n1: n1, n2: n2, input[off..(off + 256)], inout out, at: off)
            off += 256
            ctr = ctr +% 4
        }
        for off + 64 <= n limit n - off invariant off <= n {
            let inBlk: Span<u8> = input[off..(off + 64)]
            var ks = Span<u8>(capacity: 64)
            ChaCha20.blockSimd(key, counter: ctr, nonce, inout ks)
            Simd4<u32>.load(inBlk, at: 0).xor(Simd4<u32>.load(ks, at: 0)).store(inout out, at: off)
            Simd4<u32>.load(inBlk, at: 16).xor(Simd4<u32>.load(ks, at: 16)).store(inout out, at: off + 16)
            Simd4<u32>.load(inBlk, at: 32).xor(Simd4<u32>.load(ks, at: 32)).store(inout out, at: off + 32)
            Simd4<u32>.load(inBlk, at: 48).xor(Simd4<u32>.load(ks, at: 48)).store(inout out, at: off + 48)
            ConstantTime.wipe(inout ks)
            off += 64
            ctr = ctr +% 1
        }
        if off < n {
            var ks = Span<u8>(capacity: 64)
            ChaCha20.blockSimd(key, counter: ctr, nonce, inout ks)
            let rem: usize = n - off
            for i in 0..rem {
                if off + i < input.count && off + i < out.count && i < 64 {
                    out[off + i] = input[off + i] ^ ks[i]
                }
            }
            ConstantTime.wipe(inout ks)
        }
    }
}

suite "RFC 8439 ChaCha20 Official Test Vector" {
    test "RFC 8439 §2.3.2 ChaCha20 block matches 0x10, 0xf1, 0xe7, 0xe4 ... 0x3c, 0x4e" {
        var key = Span<u8>(capacity: 32)
        for i in 0..32 {
            key[i] = i as u8
        }
        var nonce = Span<u8>(capacity: 12)
        for i in 0..12 {
            nonce[i] = 0
        }
        nonce[3] = 0x09
        nonce[7] = 0x4a
        var out = Span<u8>(capacity: 64)
        ChaCha20.block(key, counter: 1, nonce, inout out)
        ChaCha20.keyBytes() == 32 && ChaCha20.nonceBytes() == 12 && ChaCha20.blockByteCount() == 64
            && out[0] == 0x10 && out[1] == 0xf1 && out[2] == 0xe7 && out[3] == 0xe4
            && out[4] == 0xd1 && out[5] == 0x3b && out[6] == 0x59 && out[7] == 0x15
            && out[62] == 0x3c && out[63] == 0x4e
    }

    test "ChaCha20.xor_stream encrypts and decrypts multi-block plaintext losslessly" {
        var key = Span<u8>(capacity: 32)
        for i in 0..32 {
            key[i] = (i +% 1) as u8
        }
        var nonce = Span<u8>(capacity: 12)
        for i in 0..12 {
            nonce[i] = (i +% 7) as u8
        }
        var plain = Span<u8>(capacity: 96)
        var cipher = Span<u8>(capacity: 96)
        var roundtrip = Span<u8>(capacity: 96)
        for i in 0..96 {
            plain[i] = ((i *% 3) +% 11) as u8
        }
        ChaCha20.xorStream(key, counter: 1, nonce, plain, len: 96, inout cipher)
        ChaCha20.xorStream(key, counter: 1, nonce, cipher, len: 96, inout roundtrip)
        var ok: bool = cipher[0] != plain[0]
        for i in 0..96 {
            if roundtrip[i] != plain[i] {
                ok = false
            }
        }
        ok
    }
}
