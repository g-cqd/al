/// FIPS 180-4 SHA-512 & SHA-384 cryptographic hashes (`proven`, `constant_time`, zero heap).
///
/// Supports one-shot `SHA512.hash`, `SHA512.hash384`, and zero-copy multi-part hashing
/// (`hashParts2`, `hashParts3`) for RFC 8032 Ed25519 and FIPS 186-5 ECDSA P-384.
proven mod al.std.crypto.sha512

use al.std.crypto.constant_time

/// FIPS 180-4 SHA-512 and SHA-384 cryptographic hashes (`effects constant_time, no_alloc, no_recursion`).
pub struct SHA512: CryptographicDigest, Sendable {
    /// Digest size in bytes for SHA-512 (`64` bytes = 512 bits).
    ///
    /// @req(FIPS-180-4)
    pub static fun digestByteCount() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 64
    } { 64 }

    /// Digest size in bytes for SHA-384 (`48` bytes = 384 bits).
    ///
    /// @req(FIPS-180-4)
    pub static fun digestByteCount384() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 48
    } { 48 }

    /// Block size in bytes (`128` bytes = 1024 bits).
    ///
    /// @req(FIPS-180-4)
    pub static fun blockByteCount() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 128
    } { 128 }

    /// Constant-time 64-bit right rotation (`ROTR^n(x)`).
    @inline(always)
    pub static fun rotr(_ x: u64, by n: u64) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires n >= 1 && n < 64
        ensures result == ((x >> n) | (x << (64 - n)))
    } {
        (x >> n) | (x << (64 - n))
    }

    /// Big-endian `u64` load from `buf[off..off+8)`.
    @inline(always)
    pub static fun loadBE64(_ buf: Span<u8>, at off: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 8 <= buf.count
    } {
        ((buf[off] as u64) << 56) | ((buf[off + 1] as u64) << 48)
            | ((buf[off + 2] as u64) << 40) | ((buf[off + 3] as u64) << 32)
            | ((buf[off + 4] as u64) << 24) | ((buf[off + 5] as u64) << 16)
            | ((buf[off + 6] as u64) << 8) | (buf[off + 7] as u64)
    }

    /// Big-endian `u64` store into `out[off..off+8)`.
    @inline(always)
    pub static fun storeBE64(out: inout Span<u8>, at off: usize, _ v: u64)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 8 <= out.count
    } {
        out[off] = ((v >> 56) & 0xFF) as u8
        out[off + 1] = ((v >> 48) & 0xFF) as u8
        out[off + 2] = ((v >> 40) & 0xFF) as u8
        out[off + 3] = ((v >> 32) & 0xFF) as u8
        out[off + 4] = ((v >> 24) & 0xFF) as u8
        out[off + 5] = ((v >> 16) & 0xFF) as u8
        out[off + 6] = ((v >> 8) & 0xFF) as u8
        out[off + 7] = (v & 0xFF) as u8
    }

    /// Initializes the 80 FIPS 180-4 SHA-512 round constants into `k[0..80)`.
    pub static fun initConstants(k: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires k.count >= 80
    } {
        let vals: Span<u64> = [
            0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc,
            0x3956c25bf348b538, 0x59f111f1b605d019, 0x923f82a4af194f9b, 0xab1c5ed5da6d8118,
            0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2,
            0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694,
            0xe49b69c19ef14ad2, 0xefbe4786384f25e3, 0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65,
            0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5,
            0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4,
            0xc6e00bf33da88fc2, 0xd5a79147930aa725, 0x06ca6351e003826f, 0x142929670a0e6e70,
            0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df,
            0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b,
            0xa2bfe8a14cf10364, 0xa81a664bbc423001, 0xc24b8b70d0f89791, 0xc76c51a30654be30,
            0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8,
            0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8,
            0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb, 0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3,
            0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec,
            0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b,
            0xca273eceea26619c, 0xd186b8c721c0c207, 0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178,
            0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b,
            0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c,
            0x4cc5d4becb3e42b6, 0x597f299cfc657e2a, 0x5fcb6fab3ad6faec, 0x6c44198c4a475817
        ]
        for i in 0..80 {
            k[i] = vals[i]
        }
    }

    /// Initializes the 8-word SHA-512 IV (FIPS 180-4 §5.3.5).
    pub static fun initState512(h: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 8
    } {
        let iv: Span<u64> = [
            0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
            0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179
        ]
        for i in 0..8 { h[i] = iv[i] }
    }

    /// Initializes the 8-word SHA-384 IV (FIPS 180-4 §5.3.4).
    pub static fun initState384(h: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 8
    } {
        let iv: Span<u64> = [
            0xcbbb9d5dc1059ed8, 0x629a292a367cd507, 0x9159015a3070dd17, 0x152fecd8f70e5939,
            0x67332667ffc00b31, 0x8eb44a8768581511, 0xdb0c2e0d64f98fa7, 0x47b5481dbefa4fa4
        ]
        for i in 0..8 { h[i] = iv[i] }
    }

    /// Compresses a single 128-byte block `block[off..off+128)` into `h[0..8)` (8-way unrolled, zero word-copy shifts!).
    @inline(always)
    private static fun roundStep(
        a: u64, b: u64, c: u64, d: inout u64, e: u64, f: u64, g: u64, hh: inout u64, kw: u64
    )
    spec { effects constant_time, no_alloc, no_recursion } {
        let s1: u64 = ((e >> 14) | (e << 50)) ^ ((e >> 18) | (e << 46)) ^ ((e >> 41) | (e << 23))
        let ch: u64 = g ^ (e & (f ^ g))
        let t1: u64 = hh +% s1 +% ch +% kw
        let s0: u64 = ((a >> 28) | (a << 36)) ^ ((a >> 34) | (a << 30)) ^ ((a >> 39) | (a << 25))
        let maj: u64 = (a & b) | (c & (a | b))
        d = d +% t1
        hh = t1 +% s0 +% maj
    }

    /// Compresses a single 128-byte block `block[off..off+128)` into `h[0..8)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun compressBlock(h: inout Span<u64>, _ block: Span<u8>, at off: usize, _ k: Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 8 && k.count >= 80 && off <= 1_000_000_000 && off + 128 <= block.count
    } {
        var w = Span<u64>(stack: 16)
        for i in 0..16 { w[i] = SHA512.loadBE64(block, at: off + i * 8) }
        var a: u64 = h[0]
        var b: u64 = h[1]
        var c: u64 = h[2]
        var d: u64 = h[3]
        var e: u64 = h[4]
        var f: u64 = h[5]
        var g: u64 = h[6]
        var hh: u64 = h[7]
        for r in 0..10 {
            let base: usize = r * 8
            if r >= 2 {
                for j in 0..8 {
                    let idx: usize = (base + j) & 15
                    let w15: u64 = w[(idx + 1) & 15]
                    let w2: u64 = w[(idx + 14) & 15]
                    let s0: u64 = ((w15 >> 1) | (w15 << 63)) ^ ((w15 >> 8) | (w15 << 56)) ^ (w15 >> 7)
                    let s1: u64 = ((w2 >> 19) | (w2 << 45)) ^ ((w2 >> 61) | (w2 << 3)) ^ (w2 >> 6)
                    w[idx] = w[idx] +% s0 +% w[(idx + 9) & 15] +% s1
                }
            }
            let wOff: usize = (r & 1) * 8
            SHA512.roundStep(a, b, c, &d, e, f, g, &hh, kw: k[base] +% w[wOff])
            SHA512.roundStep(hh, a, b, &c, d, e, f, &g, kw: k[base + 1] +% w[wOff + 1])
            SHA512.roundStep(g, hh, a, &b, c, d, e, &f, kw: k[base + 2] +% w[wOff + 2])
            SHA512.roundStep(f, g, hh, &a, b, c, d, &e, kw: k[base + 3] +% w[wOff + 3])
            SHA512.roundStep(e, f, g, &hh, a, b, c, &d, kw: k[base + 4] +% w[wOff + 4])
            SHA512.roundStep(d, e, f, &g, hh, a, b, &c, kw: k[base + 5] +% w[wOff + 5])
            SHA512.roundStep(c, d, e, &f, g, hh, a, &b, kw: k[base + 6] +% w[wOff + 6])
            SHA512.roundStep(b, c, d, &e, f, g, hh, &a, kw: k[base + 7] +% w[wOff + 7])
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

    /// Absorbs `data[0..len)` into streaming state `(h, buf, bufLen, totalBytes)`.
    pub static fun absorb(
        h: inout Span<u64>,
        buf: inout Span<u8>,
        bufLen: inout usize,
        totalBytes: inout u64,
        _ data: Span<u8>,
        len count: usize,
        _ k: Span<u64>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 8 && buf.count >= 128 && k.count >= 80
        requires bufLen < 128 && count <= data.count && count <= 1_000_000_000
        ensures bufLen < 128
    } {
        totalBytes = totalBytes +% (count as u64)
        var pos: usize = 0
        if bufLen > 0 && bufLen + count >= 128 {
            let need: usize = 128 - bufLen
            for i in 0..need {
                buf[bufLen + i] = data[i]
            }
            SHA512.compressBlock(&h, buf, at: 0, k)
            pos = need
            bufLen = 0
        }
        for pos + 128 <= count limit count - pos invariant pos <= count && bufLen < 128 {
            SHA512.compressBlock(&h, data, at: pos, k)
            pos += 128
        }
        let rem: usize = count - pos
        for i in 0..rem {
            buf[bufLen + i] = data[pos + i]
        }
        bufLen += rem
    }

    /// Finalizes streaming state into `out[0..outWords * 8)` (`outWords = 8` for SHA-512, `6` for SHA-384).
    pub static fun finalize(
        h: inout Span<u64>,
        buf: inout Span<u8>,
        bufLen: usize,
        totalBytes: u64,
        _ k: Span<u64>,
        out: inout Span<u8>,
        outWords: usize
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires h.count >= 8 && buf.count >= 128 && k.count >= 80
        requires bufLen < 128 && (outWords == 6 || outWords == 8) && out.count >= outWords * 8
    } {
        buf[bufLen] = 0x80
        var padStart: usize = bufLen + 1
        if padStart > 112 {
            for i in padStart..128 { buf[i] = 0 }
            SHA512.compressBlock(&h, buf, at: 0, k)
            padStart = 0
        }
        for i in padStart..112 { buf[i] = 0 }
        let bitLenHi: u64 = totalBytes >> 61
        let bitLenLo: u64 = totalBytes << 3
        SHA512.storeBE64(&buf, at: 112, bitLenHi)
        SHA512.storeBE64(&buf, at: 120, bitLenLo)
        SHA512.compressBlock(&h, buf, at: 0, k)
        for i in 0..outWords {
            SHA512.storeBE64(&out, at: i * 8, h[i])
        }
        ConstantTime.wipe(&buf)
        ConstantTime.wipe(&h)
    }

    /// Computes FIPS 180-4 SHA-512 of `msg[0..totalLength)` into `out[0..64)`.
    ///
    /// @req(FIPS-180-4)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash(_ msg: Span<u8>, len totalLength: usize, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires totalLength <= msg.count && totalLength <= 1_000_000_000 && out.count >= 64
    } {
        var h = Span<u64>(stack: 8)
        var k = Span<u64>(stack: 80)
        var buf = Span<u8>(stack: 128)
        var bufLen: usize = 0
        var totalBytes: u64 = 0
        SHA512.initState512(&h)
        SHA512.initConstants(&k)
        SHA512.absorb(&h, &buf, &bufLen, &totalBytes, msg, len: totalLength, k)
        SHA512.finalize(&h, &buf, bufLen, totalBytes, k, &out, outWords: 8)
    }

    /// Computes FIPS 180-4 SHA-384 of `msg[0..totalLength)` into `out[0..48)`.
    ///
    /// @req(FIPS-180-4)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash384(_ msg: Span<u8>, len totalLength: usize, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires totalLength <= msg.count && totalLength <= 1_000_000_000 && out.count >= 48
    } {
        var h = Span<u64>(stack: 8)
        var k = Span<u64>(stack: 80)
        var buf = Span<u8>(stack: 128)
        var bufLen: usize = 0
        var totalBytes: u64 = 0
        SHA512.initState384(&h)
        SHA512.initConstants(&k)
        SHA512.absorb(&h, &buf, &bufLen, &totalBytes, msg, len: totalLength, k)
        SHA512.finalize(&h, &buf, bufLen, totalBytes, k, &out, outWords: 6)
    }

    /// Zero-copy two-part SHA-512 (`SHA512(a || b)`) for Ed25519 nonce derivation.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hashParts2(
        _ a: Span<u8>, lenA: usize,
        _ b: Span<u8>, lenB: usize,
        out: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires lenA <= a.count && lenA <= 1_000_000_000
        requires lenB <= b.count && lenB <= 1_000_000_000
        requires out.count >= 64
    } {
        var h = Span<u64>(stack: 8)
        var k = Span<u64>(stack: 80)
        var buf = Span<u8>(stack: 128)
        var bufLen: usize = 0
        var totalBytes: u64 = 0
        SHA512.initState512(&h)
        SHA512.initConstants(&k)
        SHA512.absorb(&h, &buf, &bufLen, &totalBytes, a, len: lenA, k)
        SHA512.absorb(&h, &buf, &bufLen, &totalBytes, b, len: lenB, k)
        SHA512.finalize(&h, &buf, bufLen, totalBytes, k, &out, outWords: 8)
    }

    /// Zero-copy three-part SHA-512 (`SHA512(a || b || c)`) for Ed25519 `H(R || A || M)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hashParts3(
        _ a: Span<u8>, lenA: usize,
        _ b: Span<u8>, lenB: usize,
        _ c: Span<u8>, lenC: usize,
        out: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires lenA <= a.count && lenA <= 1_000_000_000
        requires lenB <= b.count && lenB <= 1_000_000_000
        requires lenC <= c.count && lenC <= 1_000_000_000
        requires out.count >= 64
    } {
        var h = Span<u64>(stack: 8)
        var k = Span<u64>(stack: 80)
        var buf = Span<u8>(stack: 128)
        var bufLen: usize = 0
        var totalBytes: u64 = 0
        SHA512.initState512(&h)
        SHA512.initConstants(&k)
        SHA512.absorb(&h, &buf, &bufLen, &totalBytes, a, len: lenA, k)
        SHA512.absorb(&h, &buf, &bufLen, &totalBytes, b, len: lenB, k)
        SHA512.absorb(&h, &buf, &bufLen, &totalBytes, c, len: lenC, k)
        SHA512.finalize(&h, &buf, bufLen, totalBytes, k, &out, outWords: 8)
    }
}

suite "FIPS 180-4 SHA-512 & SHA-384 Official NIST Test Vectors" {
    test "SHA-512 empty message matches cf83e1357eefb8bd...f927da3e" {
        var msg = Span<u8>(stack: 1)
        var d = Span<u8>(stack: 64)
        SHA512.hash(msg, len: 0, &d)
        expect(SHA512.digestByteCount() == 64 && SHA512.digestByteCount384() == 48 && SHA512.blockByteCount() == 128)
        expect(d[0] == 0xcf && d[1] == 0x83 && d[2] == 0xe1 && d[3] == 0x35)
        expect(d[4] == 0x7e && d[5] == 0xef && d[6] == 0xb8 && d[7] == 0xbd)
        expect(d[60] == 0xf9 && d[61] == 0x27 && d[62] == 0xda && d[63] == 0x3e)
    }

    test "SHA-512 'abc' matches ddaf35a193617aba...a54ca49f" {
        let msg: Span<u8> = "abc"
        var d = Span<u8>(stack: 64)
        SHA512.hash(msg, len: 3, &d)
        expect(d[0] == 0xdd && d[1] == 0xaf && d[2] == 0x35 && d[3] == 0xa1)
        expect(d[4] == 0x93 && d[5] == 0x61 && d[6] == 0x7a && d[7] == 0xba)
        expect(d[60] == 0xa5 && d[61] == 0x4c && d[62] == 0xa4 && d[63] == 0x9f)
    }

    test "SHA-512 112-byte two-block NIST vector matches 8e959b75dae313da...874be909" {
        let msg: Span<u8> = "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
        var d = Span<u8>(stack: 64)
        SHA512.hash(msg, len: 112, &d)
        expect(d[0] == 0x8e && d[1] == 0x95 && d[2] == 0x9b && d[3] == 0x75)
        expect(d[4] == 0xda && d[5] == 0xe3 && d[6] == 0x13 && d[7] == 0xda)
        expect(d[60] == 0x87 && d[61] == 0x4b && d[62] == 0xe9 && d[63] == 0x09)
    }

    test "SHA-384 empty & 'abc' match official NIST FIPS 180-4 vectors" {
        var empty = Span<u8>(stack: 1)
        var d0 = Span<u8>(stack: 48)
        SHA512.hash384(empty, len: 0, &d0)
        expect(d0[0] == 0x38 && d0[1] == 0xb0 && d0[2] == 0x60 && d0[3] == 0xa7)
        expect(d0[44] == 0x48 && d0[45] == 0x98 && d0[46] == 0xb9 && d0[47] == 0x5b)

        let abc: Span<u8> = "abc"
        var d1 = Span<u8>(stack: 48)
        SHA512.hash384(abc, len: 3, &d1)
        expect(d1[0] == 0xcb && d1[1] == 0x00 && d1[2] == 0x75 && d1[3] == 0x3f)
        expect(d1[4] == 0x45 && d1[5] == 0xa3 && d1[6] == 0x5e && d1[7] == 0x8b)
        expect(d1[44] == 0x34 && d1[45] == 0xc8 && d1[46] == 0x25 && d1[47] == 0xa7)
    }

    test "Zero-copy hashParts2 & hashParts3 match contiguous SHA-512 across block boundary" {
        var full = Span<u8>(stack: 150)
        for i in 0..150 { full[i] = ((i * 37 + 11) & 0xFF) as u8 }
        var dFull = Span<u8>(stack: 64)
        var d2 = Span<u8>(stack: 64)
        var d3 = Span<u8>(stack: 64)
        SHA512.hash(full, len: 150, &dFull)
        SHA512.hashParts2(full[0..64], lenA: 64, full[64..150], lenB: 86, &d2)
        SHA512.hashParts3(full[0..32], lenA: 32, full[32..64], lenB: 32, full[64..150], lenC: 86, &d3)
        expect(ConstantTime.equalBytes(dFull, d2))
        expect(ConstantTime.equalBytes(dFull, d3))
    }
}
