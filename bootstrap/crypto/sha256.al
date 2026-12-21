// style:disable:file lint file_length -- standalone C-ABI seed FIPS 180-4 SHA-256 kernel
proven mod bootstrap.crypto.sha256

/// Standalone FormalSAT-verified pure-`al` FIPS 180-4 SHA-256 kernel exported into `CAlBootstrap`
/// (`al_sha256_bytes` & `al_sha256_hex`) so Stage-0 Swift toolchain targets (`AlVerify`, `AlAuditKernel`,
/// `AlPackage`, `AlHarness`) compute zero-dependency cryptographic digests without `AemiDigest`.
pub struct SelfHostSha256: Sendable {
    private static fun rotr(_ x: u32, by n: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires n >= 1 && n < 32
    } {
        (x >> n) | (x << (32 - n))
    }

    private static fun loadBe32(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_064 && off + 4 <= buf.count
    } {
        let b0: u32 = (buf[off] as u32) << 24
        let b1: u32 = (buf[off + 1] as u32) << 16
        let b2: u32 = (buf[off + 2] as u32) << 8
        let b3: u32 = buf[off + 3] as u32
        b0 | b1 | b2 | b3
    }

    private static fun storeBe32(out: inout Span<u8>, at off: usize, _ v: u32)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= out.count
    } {
        out[off] = ((v >> 24) & 0xFF) as u8
        out[off + 1] = ((v >> 16) & 0xFF) as u8
        out[off + 2] = ((v >> 8) & 0xFF) as u8
        out[off + 3] = (v & 0xFF) as u8
    }

    private static fun fillKLow(k: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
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

    private static fun fillKHigh(k: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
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

    // style:disable:next lint function_body_length -- straight-line FIPS 180-4 64-round compression
    private static fun compressAt(
        h: inout Span<u32>,
        _ buf: Span<u8>,
        at base: usize,
        _ k: Span<u32>,
        w: inout Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires h.count >= 8 && k.count >= 64 && w.count >= 64
        requires base <= 1_000_000_000 && base + 64 <= buf.count
    } {
        for i in 0..16 {
            w[i] = SelfHostSha256.loadBe32(buf, at: base + i * 4)
        }
        for i in 16..64 {
            let w15: u32 = w[i - 15]
            let w2: u32 = w[i - 2]
            let s0: u32 = SelfHostSha256.rotr(w15, by: 7)
            ^ SelfHostSha256.rotr(w15, by: 18)
            ^ (w15 >> 3)
            let s1: u32 = SelfHostSha256.rotr(w2, by: 17)
            ^ SelfHostSha256.rotr(w2, by: 19)
            ^ (w2 >> 10)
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
            let sig1: u32 = SelfHostSha256.rotr(e, by: 6)
            ^ SelfHostSha256.rotr(e, by: 11)
            ^ SelfHostSha256.rotr(e, by: 25)
            let ch: u32 = (e & f) ^ ((~e) & g)
            let temp1: u32 = hh +% sig1 +% ch +% k[i] +% w[i]
            let sig0: u32 = SelfHostSha256.rotr(a, by: 2)
            ^ SelfHostSha256.rotr(a, by: 13)
            ^ SelfHostSha256.rotr(a, by: 22)
            let maj: u32 = (a & b) ^ (a & c) ^ (b & c)
            let temp2: u32 = sig0 +% maj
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
    }

    private static fun initHash(h: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires h.count >= 8
    } {
        h[0] = 0x6a09e667
        h[1] = 0xbb67ae85
        h[2] = 0x3c6ef372
        h[3] = 0xa54ff53a
        h[4] = 0x510e527f
        h[5] = 0x9b05688c
        h[6] = 0x1f83d9ab
        h[7] = 0x5be0cd19
    }

    /// Computes FIPS 180-4 SHA-256 of `msg[0..totalLen)` into `outDigest[0..32)`.
    pub static fun hashBytes(_ msg: Span<u8>, totalLen: usize, outDigest: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires totalLen <= msg.count && totalLen <= 1_000_000_000
        requires outDigest.count >= 32
    } {
        var h: Span<u32> = Span<u32>(capacity: 8)
        var k: Span<u32> = Span<u32>(capacity: 64)
        var w: Span<u32> = Span<u32>(capacity: 64)
        var blk: Span<u8> = Span<u8>(capacity: 64)
        SelfHostSha256.initHash(&h)
        SelfHostSha256.fillKLow(&k)
        SelfHostSha256.fillKHigh(&k)
        var off: usize = 0
        for off + 64 <= totalLen limit totalLen - off invariant off <= totalLen {
            SelfHostSha256.compressAt(&h, msg, at: off, k, &w)
            off += 64
        }
        for i in 0..64 {
            blk[i] = 0
        }
        let rem: usize = totalLen - off
        if rem < 64 {
            for i in 0..rem {
                blk[i] = msg[off + i]
            }
            blk[rem] = 0x80
            if rem >= 56 {
                SelfHostSha256.compressAt(&h, blk, at: 0, k, &w)
                for i in 0..64 {
                    blk[i] = 0
                }
            }
            let bitLen: u64 = (totalLen as u64) *% 8
            SelfHostSha256.storeBe32(&blk, at: 56, ((bitLen >> 32) & 0xFFFFFFFF) as u32)
            SelfHostSha256.storeBe32(&blk, at: 60, (bitLen & 0xFFFFFFFF) as u32)
            SelfHostSha256.compressAt(&h, blk, at: 0, k, &w)
        }
        for i in 0..8 {
            SelfHostSha256.storeBe32(&outDigest, at: i * 4, h[i])
        }
    }

    private static fun nibbleHex(_ nib: u8) -> u8
    spec {
        effects no_alloc, no_recursion
    } {
        let lo: u8 = nib & 0x0F
        lo < 10 ? (48 +% lo) : (87 +% lo)
    }

    /// Computes lowercase 64-byte ASCII hex SHA-256 of `msg[0..totalLen)` into `outHex[0..64)`.
    pub static fun hashHex(_ msg: Span<u8>, totalLen: usize, outHex: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires totalLen <= msg.count && totalLen <= 1_000_000_000
        requires outHex.count >= 64
    } {
        var dig: Span<u8> = Span<u8>(capacity: 32)
        SelfHostSha256.hashBytes(msg, totalLen: totalLen, &dig)
        for i in 0..32 {
            let b: u8 = dig[i]
            outHex[i * 2] = SelfHostSha256.nibbleHex(b >> 4)
            outHex[i * 2 + 1] = SelfHostSha256.nibbleHex(b)
        }
    }
}

/// Top-level C-ABI bootstrap entry point: FIPS 180-4 SHA-256 raw 32-byte digest.
pub fun al_sha256_bytes(_ msg: Span<u8>, totalLen: usize, outDigest: inout Span<u8>)
spec {
    effects no_alloc, no_recursion
    requires totalLen <= msg.count && totalLen <= 1_000_000_000
    requires outDigest.count >= 32
} {
    SelfHostSha256.hashBytes(msg, totalLen: totalLen, &outDigest)
}

/// Top-level C-ABI bootstrap entry point: FIPS 180-4 SHA-256 lowercase 64-byte hex digest.
pub fun al_sha256_hex(_ msg: Span<u8>, totalLen: usize, outHex: inout Span<u8>)
spec {
    effects no_alloc, no_recursion
    requires totalLen <= msg.count && totalLen <= 1_000_000_000
    requires outHex.count >= 64
} {
    SelfHostSha256.hashHex(msg, totalLen: totalLen, &outHex)
}

suite "SelfHostSha256 C-ABI Seed NIST FIPS 180-4 Vectors" {
    test "empty message and abc match official NIST hex digests" {
        var empty: Span<u8> = Span<u8>(capacity: 1)
        var hex0: Span<u8> = Span<u8>(capacity: 64)
        al_sha256_hex(empty, totalLen: 0, &hex0)
        // e3b0c442 ... b855
        let ok0: bool = hex0[0] == 101 && hex0[1] == 51 && hex0[2] == 98 && hex0[3] == 48
            && hex0[60] == 98 && hex0[61] == 56 && hex0[62] == 53 && hex0[63] == 53
        let abc: Span<u8> = "abc"
        var hex1: Span<u8> = Span<u8>(capacity: 64)
        al_sha256_hex(abc, totalLen: 3, &hex1)
        // ba7816bf ... 15ad
        let ok1: bool = hex1[0] == 98 && hex1[1] == 97 && hex1[2] == 55 && hex1[3] == 56
            && hex1[60] == 49 && hex1[61] == 53 && hex1[62] == 97 && hex1[63] == 100
        ok0 && ok1
    }
}
