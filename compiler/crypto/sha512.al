/// Standalone C11-seed-safe FIPS 180-4 SHA-512 kernel (`proven mod`, `no_alloc`, `no_recursion`).
/// Supports single-part and 3-part streaming hashing (`hashParts3`) for RFC 8032 Ed25519 verification
/// with zero `al.std.*` dependencies, zero `u128`, and strict ISO C11 `-Wpedantic -Werror` seed safety.
proven mod compiler.crypto.sha512

/// Self-hosted FIPS 180-4 SHA-512 kernel for compiler cryptographic verification.
pub struct SelfHostSha512: Sendable {
    private static fun rotr64(_ x: u64, by n: u64) -> u64
    spec { effects no_alloc, no_recursion; requires n >= 1 && n < 64 } {
        (x >> n) | (x << (64 - n))
    }

    private static fun loadBe64(_ buf: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 8 <= buf.count } {
        ((buf[off] as u64) << 56) | ((buf[off + 1] as u64) << 48)
            | ((buf[off + 2] as u64) << 40) | ((buf[off + 3] as u64) << 32)
            | ((buf[off + 4] as u64) << 24) | ((buf[off + 5] as u64) << 16)
            | ((buf[off + 6] as u64) << 8) | (buf[off + 7] as u64)
    }

    private static fun storeBe64(out: inout Span<u8>, at off: usize, _ v: u64)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 8 <= out.count } {
        out[off] = ((v >> 56) & 0xFF) as u8
        out[off + 1] = ((v >> 48) & 0xFF) as u8
        out[off + 2] = ((v >> 40) & 0xFF) as u8
        out[off + 3] = ((v >> 32) & 0xFF) as u8
        out[off + 4] = ((v >> 24) & 0xFF) as u8
        out[off + 5] = ((v >> 16) & 0xFF) as u8
        out[off + 6] = ((v >> 8) & 0xFF) as u8
        out[off + 7] = (v & 0xFF) as u8
    }

    private static fun fillKLo(k: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires k.count >= 80 } {
        k[0] = 0x428a2f98d728ae22
        k[1] = 0x7137449123ef65cd
        k[2] = 0xb5c0fbcfec4d3b2f
        k[3] = 0xe9b5dba58189dbbc
        k[4] = 0x3956c25bf348b538
        k[5] = 0x59f111f1b605d019
        k[6] = 0x923f82a4af194f9b
        k[7] = 0xab1c5ed5da6d8118
        k[8] = 0xd807aa98a3030242
        k[9] = 0x12835b0145706fbe
        k[10] = 0x243185be4ee4b28c
        k[11] = 0x550c7dc3d5ffb4e2
        k[12] = 0x72be5d74f27b896f
        k[13] = 0x80deb1fe3b1696b1
        k[14] = 0x9bdc06a725c71235
        k[15] = 0xc19bf174cf692694
        k[16] = 0xe49b69c19ef14ad2
        k[17] = 0xefbe4786384f25e3
        k[18] = 0x0fc19dc68b8cd5b5
        k[19] = 0x240ca1cc77ac9c65
        k[20] = 0x2de92c6f592b0275
        k[21] = 0x4a7484aa6ea6e483
        k[22] = 0x5cb0a9dcbd41fbd4
        k[23] = 0x76f988da831153b5
        k[24] = 0x983e5152ee66dfab
        k[25] = 0xa831c66d2db43210
        k[26] = 0xb00327c898fb213f
        k[27] = 0xbf597fc7beef0ee4
        k[28] = 0xc6e00bf33da88fc2
        k[29] = 0xd5a79147930aa725
        k[30] = 0x06ca6351e003826f
        k[31] = 0x142929670a0e6e70
        k[32] = 0x27b70a8546d22ffc
        k[33] = 0x2e1b21385c26c926
        k[34] = 0x4d2c6dfc5ac42aed
        k[35] = 0x53380d139d95b3df
        k[36] = 0x650a73548baf63de
        k[37] = 0x766a0abb3c77b2a8
        k[38] = 0x81c2c92e47edaee6
        k[39] = 0x92722c851482353b
    }

    private static fun fillKHi(k: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires k.count >= 80 } {
        k[40] = 0xa2bfe8a14cf10364
        k[41] = 0xa81a664bbc423001
        k[42] = 0xc24b8b70d0f89791
        k[43] = 0xc76c51a30654be30
        k[44] = 0xd192e819d6ef5218
        k[45] = 0xd69906245565a910
        k[46] = 0xf40e35855771202a
        k[47] = 0x106aa07032bbd1b8
        k[48] = 0x19a4c116b8d2d0c8
        k[49] = 0x1e376c085141ab53
        k[50] = 0x2748774cdf8eeb99
        k[51] = 0x34b0bcb5e19b48a8
        k[52] = 0x391c0cb3c5c95a63
        k[53] = 0x4ed8aa4ae3418acb
        k[54] = 0x5b9cca4f7763e373
        k[55] = 0x682e6ff3d6b2b8a3
        k[56] = 0x748f82ee5defb2fc
        k[57] = 0x78a5636f43172f60
        k[58] = 0x84c87814a1f0ab72
        k[59] = 0x8cc702081a6439ec
        k[60] = 0x90befffa23631e28
        k[61] = 0xa4506cebde82bde9
        k[62] = 0xbef9a3f7b2c67915
        k[63] = 0xc67178f2e372532b
        k[64] = 0xca273eceea26619c
        k[65] = 0xd186b8c721c0c207
        k[66] = 0xeada7dd6cde0eb1e
        k[67] = 0xf57d4f7fee6ed178
        k[68] = 0x06f067aa72176fba
        k[69] = 0x0a637dc5a2c898a6
        k[70] = 0x113f9804bef90dae
        k[71] = 0x1b710b35131c471b
        k[72] = 0x28db77f523047d84
        k[73] = 0x32caab7b40c72493
        k[74] = 0x3c9ebe0a15c9bebc
        k[75] = 0x431d67c49c100d4c
        k[76] = 0x4cc5d4becb3e42b6
        k[77] = 0x597f299cfc657e2a
        k[78] = 0x5fcb6fab3ad6faec
        k[79] = 0x6c44198c4a475817
    }

    private static fun initIv(h: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires h.count >= 8 } {
        h[0] = 0x6a09e667f3bcc908
        h[1] = 0xbb67ae8584caa73b
        h[2] = 0x3c6ef372fe94f82b
        h[3] = 0xa54ff53a5f1d36f1
        h[4] = 0x510e527fade682d1
        h[5] = 0x9b05688c2b3e6c1f
        h[6] = 0x1f83d9abfb41bd6b
        h[7] = 0x5be0cd19137e2179
    }

    private static fun compressBlock(h: inout Span<u64>, _ blk: Span<u8>, _ k: Span<u64>, w: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && blk.count >= 128 && k.count >= 80 && w.count >= 80 } {
        for i in 0..16 { w[i] = SelfHostSha512.loadBe64(blk, at: i * 8) }
        for i in 16..80 {
            let w15: u64 = w[i - 15]
            let w2: u64 = w[i - 2]
            let s0: u64 = SelfHostSha512.rotr64(w15, by: 1) ^ SelfHostSha512.rotr64(w15, by: 8) ^ (w15 >> 7)
            let s1: u64 = SelfHostSha512.rotr64(w2, by: 19) ^ SelfHostSha512.rotr64(w2, by: 61) ^ (w2 >> 6)
            w[i] = w[i - 16] +% s0 +% w[i - 7] +% s1
        }
        var a: u64 = h[0]
        var b: u64 = h[1]
        var c: u64 = h[2]
        var d: u64 = h[3]
        var e: u64 = h[4]
        var f: u64 = h[5]
        var g: u64 = h[6]
        var hh: u64 = h[7]
        for i in 0..80 {
            let sig1: u64 = SelfHostSha512.rotr64(e, by: 14) ^ SelfHostSha512.rotr64(e, by: 18) ^ SelfHostSha512.rotr64(e, by: 41)
            let t1: u64 = hh +% sig1 +% ((e & f) ^ ((~e) & g)) +% k[i] +% w[i]
            let sig0: u64 = SelfHostSha512.rotr64(a, by: 28) ^ SelfHostSha512.rotr64(a, by: 34) ^ SelfHostSha512.rotr64(a, by: 39)
            let t2: u64 = sig0 +% ((a & b) ^ (a & c) ^ (b & c))
            hh = g
            g = f
            f = e
            e = d +% t1
            d = c
            c = b
            b = a
            a = t1 +% t2
        }
        h[0] +%= a
        h[1] +%= b
        h[2] +%= c
        h[3] +%= d
        h[4] +%= e
        h[5] +%= f
        h[6] +%= g
        h[7] +%= hh
    }

    private static fun feedBytes(
        h: inout Span<u64>, blk: inout Span<u8>, st: inout Span<u64>,
        _ src: Span<u8>, start: usize, len: usize, _ k: Span<u64>, w: inout Span<u64>
    )
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && blk.count >= 128 && st.count >= 2 && k.count >= 80 && w.count >= 80 } {
        var fill = st[0] as usize
        for i in 0..len {
            if start +% i >= src.count { break }
            blk[fill] = src[start +% i]
            fill +%= 1
            st[1] +%= 1
            if fill == 128 {
                SelfHostSha512.compressBlock(&h, blk, k, &w)
                fill = 0
            }
        }
        st[0] = fill as u64
    }

    private static fun finishHash(
        h: inout Span<u64>, blk: inout Span<u8>, _ st: Span<u64>, _ k: Span<u64>, w: inout Span<u64>, out64: inout Span<u8>
    )
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && blk.count >= 128 && st.count >= 2 && k.count >= 80 && w.count >= 80 && out64.count >= 64 } {
        var fill = st[0] as usize
        if fill >= 128 { fill = 0 }
        blk[fill] = 0x80
        fill +%= 1
        if fill > 112 {
            while fill < 128 limit 128 {
                blk[fill] = 0
                fill +%= 1
            }
            SelfHostSha512.compressBlock(&h, blk, k, &w)
            fill = 0
        }
        while fill < 112 limit 128 {
            blk[fill] = 0
            fill +%= 1
        }
        let bitHi: u64 = st[1] >> 61
        let bitLo: u64 = st[1] << 3
        SelfHostSha512.storeBe64(&blk, at: 112, bitHi)
        SelfHostSha512.storeBe64(&blk, at: 120, bitLo)
        SelfHostSha512.compressBlock(&h, blk, k, &w)
        for i in 0..8 { SelfHostSha512.storeBe64(&out64, at: i * 8, h[i]) }
    }

    /// Computes FIPS 180-4 SHA-512 over `a[aOff..aOff+aLen) || b[bOff..bOff+bLen) || c[cOff..cOff+cLen)`.
    pub static fun hashParts3(
        _ a: Span<u8>, aOff: usize, aLen: usize,
        _ b: Span<u8>, bOff: usize, bLen: usize,
        _ c: Span<u8>, cOff: usize, cLen: usize,
        out64: inout Span<u8>
    )
    spec { effects no_alloc, no_recursion; requires out64.count >= 64 } {
        var h = Span<u64>(stack: 8)
        var k = Span<u64>(stack: 80)
        var w = Span<u64>(stack: 80)
        var blk = Span<u8>(stack: 128)
        var st = Span<u64>(stack: 2)
        st[0] = 0
        st[1] = 0
        SelfHostSha512.initIv(&h)
        SelfHostSha512.fillKLo(&k)
        SelfHostSha512.fillKHi(&k)
        SelfHostSha512.feedBytes(&h, &blk, &st, a, start: aOff, len: aLen, k, &w)
        SelfHostSha512.feedBytes(&h, &blk, &st, b, start: bOff, len: bLen, k, &w)
        SelfHostSha512.feedBytes(&h, &blk, &st, c, start: cOff, len: cLen, k, &w)
        SelfHostSha512.finishHash(&h, &blk, st, k, &w, &out64)
    }

    /// Computes FIPS 180-4 SHA-512 over `msg[0..len)` into `out64[0..64)`.
    pub static fun hash(_ msg: Span<u8>, len: usize, out64: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires out64.count >= 64 } {
        SelfHostSha512.hashParts3(msg, aOff: 0, aLen: len, msg, bOff: 0, bLen: 0, msg, cOff: 0, cLen: 0, &out64)
    }
    private static fun feedSha256(
        h: inout Span<u32>, blk: inout Span<u8>, st: inout Span<u64>,
        _ buf: Span<u8>, start: usize, len: usize, _ k: Span<u32>, w: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && blk.count >= 64 && st.count >= 2 && k.count >= 64 && w.count >= 64 } {
        var fill = st[0] as usize
        let maxAvail: usize = start < buf.count ? (buf.count -% start) : 0
        let count: usize = len < maxAvail ? len : maxAvail
        for i in 0..count {
            blk[fill] = buf[start +% i]
            fill +%= 1
            st[1] +%= 1
            if fill == 64 { SelfHostSha512.sha256Compress(&h, blk, k, &w)
                fill = 0 }
        }
        st[0] = fill as u64
    }

    private static fun initSha256K(k: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires k.count >= 64 } {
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

    private static fun rotr32(_ x: u32, by n: u32) -> u32
    spec { effects no_alloc, no_recursion; requires n >= 1 && n < 32 } { (x >> n) | (x << (32 - n)) }

    private static fun sha256Compress(h: inout Span<u32>, _ blk: Span<u8>, _ k: Span<u32>, w: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && blk.count >= 64 && k.count >= 64 && w.count >= 64 } {
        for i in 0..16 {
            let o: usize = i * 4
            w[i] = ((blk[o] as u32) << 24) | ((blk[o + 1] as u32) << 16) | ((blk[o + 2] as u32) << 8) | (blk[o + 3] as u32)
        }
        for i in 16..64 {
            let s0: u32 = SelfHostSha512.rotr32(w[i - 15], by: 7) ^ SelfHostSha512.rotr32(w[i - 15], by: 18) ^ (w[i - 15] >> 3)
            let s1: u32 = SelfHostSha512.rotr32(w[i - 2], by: 17) ^ SelfHostSha512.rotr32(w[i - 2], by: 19) ^ (w[i - 2] >> 10)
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
            let t1: u32 = hh +% (SelfHostSha512.rotr32(e, by: 6) ^ SelfHostSha512.rotr32(e, by: 11) ^ SelfHostSha512.rotr32(e, by: 25)) +% ((e & f) ^ ((~e) & g)) +% k[i] +% w[i]
            let t2: u32 = (SelfHostSha512.rotr32(a, by: 2) ^ SelfHostSha512.rotr32(a, by: 13) ^ SelfHostSha512.rotr32(a, by: 22)) +% ((a & b) ^ (a & c) ^ (b & c))
            hh = g
            g = f
            f = e
            e = d +% t1
            d = c
            c = b
            b = a
            a = t1 +% t2
        }
        h[0] +%= a
        h[1] +%= b
        h[2] +%= c
        h[3] +%= d
        h[4] +%= e
        h[5] +%= f
        h[6] +%= g
        h[7] +%= hh
    }

    /// Full-length streaming FIPS 180-4 SHA-256 over optional 8-byte LE `domain` + `buf[start..start+len)` into `out4[0..4)`.
    pub static fun sha256StreamDomain(_ buf: Span<u8>, start: usize, len: usize, domain: u64, out4: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires out4.count >= 4 } {
        var h = Span<u32>(stack: 8)
        var k = Span<u32>(stack: 64)
        var w = Span<u32>(stack: 64)
        var blk = Span<u8>(stack: 64)
        var st = Span<u64>(stack: 2)
        h[0] = 0x6a09e667
        h[1] = 0xbb67ae85
        h[2] = 0x3c6ef372
        h[3] = 0xa54ff53a
        h[4] = 0x510e527f
        h[5] = 0x9b05688c
        h[6] = 0x1f83d9ab
        h[7] = 0x5be0cd19
        SelfHostSha512.initSha256K(&k)
        st[0] = 0
        st[1] = 0
        if domain != 0 {
            for i in 0..8 { blk[i] = ((domain >> ((i * 8) as u64)) & 0xFF) as u8 }
            st[0] = 8
            st[1] = 8
        }
        SelfHostSha512.feedSha256(&h, &blk, &st, buf, start: start, len: len, k, &w)
        var fill = st[0] as usize
        if fill >= 64 { fill = 0 }
        blk[fill] = 0x80
        fill +%= 1
        if fill > 56 {
            while fill < 64 limit 64 { blk[fill] = 0
                fill +%= 1 }
            SelfHostSha512.sha256Compress(&h, blk, k, &w)
            fill = 0
        }
        while fill < 56 limit 64 { blk[fill] = 0
            fill +%= 1 }
        let bits: u64 = st[1] *% 8
        for i in 0..8 { blk[56 + i] = ((bits >> (((7 - i) * 8) as u64)) & 0xFF) as u8 }
        SelfHostSha512.sha256Compress(&h, blk, k, &w)
        for i in 0..4 { out4[i] = ((h[i * 2] as u64) << 32) | (h[i * 2 + 1] as u64) }
    }
}

test "SelfHostSha512 matches official NIST FIPS 180-4 SHA-512 vector for abc" {
    let abc: Span<u8> = b"abc"
    var dig = Span<u8>(stack: 64)
    SelfHostSha512.hash(abc, len: 3, &dig)
    expect(dig[0] == 0xDD && dig[1] == 0xAF && dig[2] == 0x35 && dig[3] == 0xA1 && dig[62] == 0xA4 && dig[63] == 0x9F)
    var dig3 = Span<u8>(stack: 64)
    SelfHostSha512.hashParts3(abc, aOff: 0, aLen: 1, abc, bOff: 1, bLen: 1, abc, cOff: 2, cLen: 1, &dig3)
    var diff: u8 = 0
    for i in 0..64 { diff |= dig[i] ^ dig3[i] }
    expect(diff == 0)
}
