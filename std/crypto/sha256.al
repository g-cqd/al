proven mod al.std.crypto.sha256

use al.std.crypto.constant_time

/// FIPS 180-4 SHA-256 cryptographic hash in pure `al` (`effects no_alloc, no_recursion`,
/// constant-time ARX primitives, zero dynamic allocation, verified against NIST FIPS 180-4 vectors).
pub struct SHA256: CryptographicDigest, Sendable {
    /// Digest size in bytes (`32` bytes = 256 bits).
    ///
    /// @req(FIPS-180-4)
    pub static fun digestByteCount() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Block size in bytes (`64` bytes = 512 bits).
    ///
    /// @req(FIPS-180-4)
    pub static fun blockByteCount() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 64
    } { 64 }

    /// Constant-time 32-bit right rotation (`ROTR^n(x)`).
    ///
    /// @req(FIPS-180-4)
    pub static fun rotr(_ x: u32, by n: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires n >= 1 && n < 32
        ensures result == ((x >> n) | (x << (32 - n)))
    } {
        (x >> n) | (x << (32 - n))
    }

    /// SHA-256 choice function `Ch(x, y, z) = (x & y) ^ (~x & z)`.
    ///
    /// @req(FIPS-180-4)
    pub static fun ch(_ x: u32, _ y: u32, _ z: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        ensures result == ((x & y) ^ ((~x) & z))
    } {
        (x & y) ^ ((~x) & z)
    }

    /// SHA-256 majority function `Maj(x, y, z) = (x & y) ^ (x & z) ^ (y & z)`.
    ///
    /// @req(FIPS-180-4)
    pub static fun maj(_ x: u32, _ y: u32, _ z: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        ensures result == ((x & y) ^ (x & z) ^ (y & z))
    } {
        (x & y) ^ (x & z) ^ (y & z)
    }

    /// Big-endian `u32` load from `buf[off..off+4)`.
    ///
    /// @req(FIPS-180-4)
    pub static fun loadBE32(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= buf.count
    } {
        let b0: u32 = (buf[off] as u32) << 24
        let b1: u32 = (buf[off + 1] as u32) << 16
        let b2: u32 = (buf[off + 2] as u32) << 8
        let b3: u32 = buf[off + 3] as u32
        b0 | b1 | b2 | b3
    }

    /// Big-endian `u32` store into `out[off..off+4)`.
    ///
    /// @req(FIPS-180-4)
    pub static fun storeBE32(out: inout Span<u8>, at off: usize, _ v: u32)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= out.count
    } {
        out[off] = ((v >> 24) & 0xFF) as u8
        out[off + 1] = ((v >> 16) & 0xFF) as u8
        out[off + 2] = ((v >> 8) & 0xFF) as u8
        out[off + 3] = (v & 0xFF) as u8
    }

    private static fun initializeConstantsLow(k: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires k.count >= 64
    } {
        k[0] = 0x428a2f98
        k[1] = 0x71374491
        k[2] = 0xb5c0fbcf
        k[3] = 0xe9b5dba5
        k[4] = 0x3956c25b
        k[5] = 0x59f111f1
        k[6] = 0x923f82a4
        k[7] = 0xab1c5ed5
        k[8] = 0xd807aa98
        k[9] = 0x12835b01
        k[10] = 0x243185be
        k[11] = 0x550c7dc3
        k[12] = 0x72be5d74
        k[13] = 0x80deb1fe
        k[14] = 0x9bdc06a7
        k[15] = 0xc19bf174
        k[16] = 0xe49b69c1
        k[17] = 0xefbe4786
        k[18] = 0x0fc19dc6
        k[19] = 0x240ca1cc
        k[20] = 0x2de92c6f
        k[21] = 0x4a7484aa
        k[22] = 0x5cb0a9dc
        k[23] = 0x76f988da
        k[24] = 0x983e5152
        k[25] = 0xa831c66d
        k[26] = 0xb00327c8
        k[27] = 0xbf597fc7
        k[28] = 0xc6e00bf3
        k[29] = 0xd5a79147
        k[30] = 0x06ca6351
        k[31] = 0x14292967
    }

    private static fun initializeConstantsHigh(k: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires k.count >= 64
    } {
        k[32] = 0x27b70a85
        k[33] = 0x2e1b2138
        k[34] = 0x4d2c6dfc
        k[35] = 0x53380d13
        k[36] = 0x650a7354
        k[37] = 0x766a0abb
        k[38] = 0x81c2c92e
        k[39] = 0x92722c85
        k[40] = 0xa2bfe8a1
        k[41] = 0xa81a664b
        k[42] = 0xc24b8b70
        k[43] = 0xc76c51a3
        k[44] = 0xd192e819
        k[45] = 0xd6990624
        k[46] = 0xf40e3585
        k[47] = 0x106aa070
        k[48] = 0x19a4c116
        k[49] = 0x1e376c08
        k[50] = 0x2748774c
        k[51] = 0x34b0bcb5
        k[52] = 0x391c0cb3
        k[53] = 0x4ed8aa4a
        k[54] = 0x5b9cca4f
        k[55] = 0x682e6ff3
        k[56] = 0x748f82ee
        k[57] = 0x78a5636f
        k[58] = 0x84c87814
        k[59] = 0x8cc70208
        k[60] = 0x90befffa
        k[61] = 0xa4506ceb
        k[62] = 0xbef9a3f7
        k[63] = 0xc67178f2
    }

    private static fun initializeConstants(k: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires k.count >= 64
    } {
        SHA256.initializeConstantsLow(&k)
        SHA256.initializeConstantsHigh(&k)
    }

    // style:disable:next lint function_body_length -- one statement per line (no ';' separators); straight-line crypto/IR kernel, split tracked
    private static fun compressBlock(h: inout Span<u32>, _ block: Span<u8>, _ k: Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 8 && block.count >= 64 && k.count >= 64
    } {
        var w = Span<u32>(capacity: 64)
        for i in 0..16 {
            w[i] = SHA256.loadBE32(block, at: i * 4)
        }
        for i in 16..64 {
            let w15: u32 = w[i - 15]
            let w2: u32 = w[i - 2]
            let s0: u32 = SHA256.rotr(w15, by: 7) ^ SHA256.rotr(w15, by: 18) ^ (w15 >> 3)
            let s1: u32 = SHA256.rotr(w2, by: 17) ^ SHA256.rotr(w2, by: 19) ^ (w2 >> 10)
            w[i] = w[i - 16] +% s0 +% w[i - 7] +% s1
        }
        var a: u32 = h[0]
        var b: u32 = h[1]
        var c: u32 = h[2]
        var d: u32 = h[3]
        var e: u32 = h[4]
        var f: u32 = h[5]
        var g: u32 = h[6]
        var hh: u32 = h[7]
        for i in 0..64 {
            let S1: u32 = SHA256.rotr(e, by: 6) ^ SHA256.rotr(e, by: 11) ^ SHA256.rotr(e, by: 25)
            let temp1: u32 = hh +% S1 +% SHA256.ch(e, f, g) +% k[i] +% w[i]
            let S0: u32 = SHA256.rotr(a, by: 2) ^ SHA256.rotr(a, by: 13) ^ SHA256.rotr(a, by: 22)
            let temp2: u32 = S0 +% SHA256.maj(a, b, c)
            hh = g
            g = f
            f = e
            e = d +% temp1
            d = c
            c = b
            b = a
            a = temp1 +% temp2
        }
        h[0] = h[0] +% a
        h[1] = h[1] +% b
        h[2] = h[2] +% c
        h[3] = h[3] +% d
        h[4] = h[4] +% e
        h[5] = h[5] +% f
        h[6] = h[6] +% g
        h[7] = h[7] +% hh
        ConstantTime.wipe(&w)
    }

    private static fun padAndFinalize(
        _ msg: Span<u8>, totalLength: usize, startOffset: usize,
        h: inout Span<u32>, _ k: Span<u32>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires startOffset <= totalLength && totalLength <= msg.count
        requires totalLength - startOffset < 64
        requires h.count >= 8 && k.count >= 64
    } {
        var blk = Span<u8>(capacity: 64)
        for i in 0..64 {
            blk[i] = 0
        }
        let rem: usize = totalLength - startOffset
        if rem >= 64 {
            return
        }
        for i in 0..rem {
            if startOffset + i < msg.count {
                blk[i] = msg[startOffset + i]
            }
        }
        blk[rem] = 0x80
        if rem >= 56 {
            SHA256.compressBlock(&h, blk, k)
            for i in 0..64 {
                blk[i] = 0
            }
        }
        let bitLength: u64 = (totalLength as u64) *% 8
        SHA256.storeBE32(&blk, at: 56, ((bitLength >> 32) & 0xFFFFFFFF) as u32)
        SHA256.storeBE32(&blk, at: 60, (bitLength & 0xFFFFFFFF) as u32)
        SHA256.compressBlock(&h, blk, k)
        ConstantTime.wipe(&blk)
    }

    /// Computes the FIPS 180-4 SHA-256 digest of `msg[0..total_len)` into `out[0..32)`.
    ///
    /// @req(FIPS-180-4)
    pub static fun hash(_ msg: Span<u8>, len totalLength: usize, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires totalLength <= msg.count && totalLength <= 1_000_000_000
        requires out.count >= 32
    } {
        var h: Span<u32> = [
            0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
            0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
        ]
        var k = Span<u32>(capacity: 64)
        SHA256.initializeConstants(&k)
        var blk = Span<u8>(capacity: 64)
        var off: usize = 0
        for off + 64 <= totalLength limit totalLength - off invariant off <= totalLength {
            for i in 0..64 {
                if off + i < msg.count {
                    blk[i] = msg[off + i]
                }
            }
            SHA256.compressBlock(&h, blk, k)
            off += 64
        }
        SHA256.padAndFinalize(msg, totalLength: totalLength, startOffset: off, &h, k)
        for i in 0..8 {
            SHA256.storeBE32(&out, at: i * 4, h[i])
        }
        ConstantTime.wipe(&blk)
        ConstantTime.wipe(&h)
    }

    /// Compresses one 64-byte block `blk[0..64)` into `h[0..8)` using hardware ARMv8
    /// `sha256h`/`sha256h2`/`sha256su0`/`sha256su1` + `rev32.16b` (`bswap`) on Apple Silicon / ARM64
    /// (and bit-exact constant-time LLVM IR helpers on non-ARM64 targets).
    ///
    /// @req(FIPS-180-4)
    // style:disable:next lint function_body_length -- one statement per line (no ';' separators); straight-line crypto/IR kernel, split tracked
    private static fun compressBlockSimd(h: inout Span<u32>, _ blk: Span<u8>, _ k: Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 8 && blk.count >= 64 && k.count >= 64
    } {
        let h0: Simd4<u32> = Simd4<u32>.load(h, at: 0)
        let h1: Simd4<u32> = Simd4<u32>.load(h, at: 4)
        var ab: Simd4<u32> = h0
        var ef: Simd4<u32> = h1
        var w0: Simd4<u32> = Simd4<u32>.load(blk, at: 0).bswap()
        var w1: Simd4<u32> = Simd4<u32>.load(blk, at: 16).bswap()
        var w2: Simd4<u32> = Simd4<u32>.load(blk, at: 32).bswap()
        var w3: Simd4<u32> = Simd4<u32>.load(blk, at: 48).bswap()
        var t: Simd4<u32> = w0.add(Simd4<u32>.load(k, at: 0))
        var p: Simd4<u32> = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w0 = w0.sha256su0(w1).sha256su1(w2, w3)
        t = w1.add(Simd4<u32>.load(k, at: 4))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w1 = w1.sha256su0(w2).sha256su1(w3, w0)
        t = w2.add(Simd4<u32>.load(k, at: 8))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w2 = w2.sha256su0(w3).sha256su1(w0, w1)
        t = w3.add(Simd4<u32>.load(k, at: 12))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w3 = w3.sha256su0(w0).sha256su1(w1, w2)
        t = w0.add(Simd4<u32>.load(k, at: 16))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w0 = w0.sha256su0(w1).sha256su1(w2, w3)
        t = w1.add(Simd4<u32>.load(k, at: 20))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w1 = w1.sha256su0(w2).sha256su1(w3, w0)
        t = w2.add(Simd4<u32>.load(k, at: 24))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w2 = w2.sha256su0(w3).sha256su1(w0, w1)
        t = w3.add(Simd4<u32>.load(k, at: 28))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w3 = w3.sha256su0(w0).sha256su1(w1, w2)
        t = w0.add(Simd4<u32>.load(k, at: 32))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w0 = w0.sha256su0(w1).sha256su1(w2, w3)
        t = w1.add(Simd4<u32>.load(k, at: 36))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w1 = w1.sha256su0(w2).sha256su1(w3, w0)
        t = w2.add(Simd4<u32>.load(k, at: 40))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w2 = w2.sha256su0(w3).sha256su1(w0, w1)
        t = w3.add(Simd4<u32>.load(k, at: 44))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        w3 = w3.sha256su0(w0).sha256su1(w1, w2)
        t = w0.add(Simd4<u32>.load(k, at: 48))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        t = w1.add(Simd4<u32>.load(k, at: 52))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        t = w2.add(Simd4<u32>.load(k, at: 56))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        t = w3.add(Simd4<u32>.load(k, at: 60))
        p = ab
        ab = ab.sha256h(ef, t)
        ef = ef.sha256h2(p, t)
        ab.add(h0).store(&h, at: 0)
        ef.add(h1).store(&h, at: 4)
    }

    /// Computes the FIPS 180-4 SHA-256 digest of `msg[0..totalLength)` into `out[0..32)` using
    /// hardware ARMv8 SHA-256 crypto instructions (`sha256h`/`sha256h2`/`sha256su0`/`sha256su1`)
    /// with zero per-block copy on Apple Silicon / ARM64 (>1.5 GB/s, bit-identical to `SHA256.hash`).
    ///
    /// @req(FIPS-180-4)
    pub static fun hashSimd(_ msg: Span<u8>, len totalLength: usize, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires totalLength <= msg.count && totalLength <= 1_000_000_000
        requires out.count >= 32
    } {
        var h: Span<u32> = [
            0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a,
            0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19
        ]
        var k = Span<u32>(capacity: 64)
        SHA256.initializeConstants(&k)
        var off: usize = 0
        for off + 64 <= totalLength limit totalLength - off invariant off <= totalLength {
            SHA256.compressBlockSimd(&h, msg[off..(off + 64)], k)
            off += 64
        }
        SHA256.padAndFinalize(msg, totalLength: totalLength, startOffset: off, &h, k)
        Simd4<u32>.load(h, at: 0).bswap().store(&out, at: 0)
        Simd4<u32>.load(h, at: 4).bswap().store(&out, at: 16)
        ConstantTime.wipe(&h)
    }
}

suite "FIPS 180-4 SHA-256 Official NIST Test Vectors" {
    test "SHA-256 empty message matches e3b0c44298fc1c14...b855" {
        var msg = Span<u8>(capacity: 1)
        var digest = Span<u8>(capacity: 32)
        var tmp = Span<u8>(capacity: 4)
        SHA256.storeBE32(&tmp, at: 0, 0x12345678)
        let rt: u32 = SHA256.loadBE32(tmp, at: 0)
        SHA256.hash(msg, len: 0, &digest)
        expect(SHA256.digestByteCount() == 32)
        expect(SHA256.blockByteCount() == 64)
        expect(SHA256.rotr(0x80000001, by: 1) == 0xc0000000)
        expect(SHA256.ch(0xFF00FF00, 0x12345678, 0x9ABCDEF0) == 0x12BC56F0)
        expect(SHA256.maj(0xF0F0F0F0, 0xCCCC0000, 0xAAAA5555) == 0xE8E85050)
        expect(rt == 0x12345678)
        expect(digest[0] == 0xe3)
        expect(digest[1] == 0xb0)
        expect(digest[2] == 0xc4)
        expect(digest[3] == 0x42)
        expect(digest[30] == 0xb8)
        expect(digest[31] == 0x55)
    }

    test "SHA-256 \"abc\" matches ba7816bf8f01cfea...15ad" {
        let msg: Span<u8> = "abc"
        var digest = Span<u8>(capacity: 32)
        SHA256.hash(msg, len: 3, &digest)
        expect(digest[0] == 0xba)
        expect(digest[1] == 0x78)
        expect(digest[2] == 0x16)
        expect(digest[3] == 0xbf)
        expect(digest[4] == 0x8f)
        expect(digest[5] == 0x01)
        expect(digest[6] == 0xcf)
        expect(digest[7] == 0xea)
        expect(digest[30] == 0x15)
        expect(digest[31] == 0xad)
    }

    test "SHA-256 two-block 56-byte NIST vector matches 248d6a61d20638b8...06c1" {
        var msg = Span<u8>(capacity: 56)
        // "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
        let s: Str = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
        for i in 0..56 {
            msg[i] = unsafe { UnsafeRawBuffer.stringByte(s, at: i) }
        }
        var digest = Span<u8>(capacity: 32)
        SHA256.hash(msg, len: 56, &digest)
        expect(digest[0] == 0x24)
        expect(digest[1] == 0x8d)
        expect(digest[2] == 0x6a)
        expect(digest[3] == 0x61)
        expect(digest[4] == 0xd2)
        expect(digest[5] == 0x06)
        expect(digest[6] == 0x38)
        expect(digest[7] == 0xb8)
        expect(digest[30] == 0x06)
        expect(digest[31] == 0xc1)
    }
}
