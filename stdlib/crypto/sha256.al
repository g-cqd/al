proven mod al.std.crypto.sha256

/// FIPS 180-4 SHA-256 cryptographic hash in pure `al` (`effects no_alloc, no_recursion`,
/// constant-time ARX primitives, zero dynamic allocation, verified against NIST FIPS 180-4 vectors).
pub struct Sha256 {
    /// Digest size in bytes (`32` bytes = 256 bits).
    ///
    /// @req(FIPS-180-4)
    pub fun digest_bytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Block size in bytes (`64` bytes = 512 bits).
    ///
    /// @req(FIPS-180-4)
    pub fun block_bytes() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 64
    } { 64 }

    /// Constant-time 32-bit right rotation (`ROTR^n(x)`).
    ///
    /// @req(FIPS-180-4)
    pub fun rotr(_ x: u32, by n: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires n >= 1 && n < 32
        ensures  result == ((x >> n) | (x << (32 - n)))
    } {
        (x >> n) | (x << (32 - n))
    }

    /// SHA-256 choice function `Ch(x, y, z) = (x & y) ^ (~x & z)`.
    ///
    /// @req(FIPS-180-4)
    pub fun ch(_ x: u32, _ y: u32, _ z: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        ensures result == ((x & y) ^ ((~x) & z))
    } {
        (x & y) ^ ((~x) & z)
    }

    /// SHA-256 majority function `Maj(x, y, z) = (x & y) ^ (x & z) ^ (y & z)`.
    ///
    /// @req(FIPS-180-4)
    pub fun maj(_ x: u32, _ y: u32, _ z: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        ensures result == ((x & y) ^ (x & z) ^ (y & z))
    } {
        (x & y) ^ (x & z) ^ (y & z)
    }

    /// Big-endian `u32` load from `buf[off..off+4)`.
    ///
    /// @req(FIPS-180-4)
    pub fun load_be32(_ buf: Span<u8>, at off: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= buf.len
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
    pub fun store_be32(mut out: Span<u8>, at off: usize, _ v: u32)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= out.len
    } {
        out[off] = ((v >> 24) & 0xFF) as u8
        out[off + 1] = ((v >> 16) & 0xFF) as u8
        out[off + 2] = ((v >> 8) & 0xFF) as u8
        out[off + 3] = (v & 0xFF) as u8
    }

    private fun init_k_lo(mut k: Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires k.len >= 64
    } {
        k[0] = 0x428a2f98;  k[1] = 0x71374491;  k[2] = 0xb5c0fbcf;  k[3] = 0xe9b5dba5
        k[4] = 0x3956c25b;  k[5] = 0x59f111f1;  k[6] = 0x923f82a4;  k[7] = 0xab1c5ed5
        k[8] = 0xd807aa98;  k[9] = 0x12835b01;  k[10] = 0x243185be; k[11] = 0x550c7dc3
        k[12] = 0x72be5d74; k[13] = 0x80deb1fe; k[14] = 0x9bdc06a7; k[15] = 0xc19bf174
        k[16] = 0xe49b69c1; k[17] = 0xefbe4786; k[18] = 0x0fc19dc6; k[19] = 0x240ca1cc
        k[20] = 0x2de92c6f; k[21] = 0x4a7484aa; k[22] = 0x5cb0a9dc; k[23] = 0x76f988da
        k[24] = 0x983e5152; k[25] = 0xa831c66d; k[26] = 0xb00327c8; k[27] = 0xbf597fc7
        k[28] = 0xc6e00bf3; k[29] = 0xd5a79147; k[30] = 0x06ca6351; k[31] = 0x14292967
    }

    private fun init_k_hi(mut k: Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires k.len >= 64
    } {
        k[32] = 0x27b70a85; k[33] = 0x2e1b2138; k[34] = 0x4d2c6dfc; k[35] = 0x53380d13
        k[36] = 0x650a7354; k[37] = 0x766a0abb; k[38] = 0x81c2c92e; k[39] = 0x92722c85
        k[40] = 0xa2bfe8a1; k[41] = 0xa81a664b; k[42] = 0xc24b8b70; k[43] = 0xc76c51a3
        k[44] = 0xd192e819; k[45] = 0xd6990624; k[46] = 0xf40e3585; k[47] = 0x106aa070
        k[48] = 0x19a4c116; k[49] = 0x1e376c08; k[50] = 0x2748774c; k[51] = 0x34b0bcb5
        k[52] = 0x391c0cb3; k[53] = 0x4ed8aa4a; k[54] = 0x5b9cca4f; k[55] = 0x682e6ff3
        k[56] = 0x748f82ee; k[57] = 0x78a5636f; k[58] = 0x84c87814; k[59] = 0x8cc70208
        k[60] = 0x90befffa; k[61] = 0xa4506ceb; k[62] = 0xbef9a3f7; k[63] = 0xc67178f2
    }

    private fun init_k(mut k: Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires k.len >= 64
    } {
        Sha256.init_k_lo(mut k)
        Sha256.init_k_hi(mut k)
    }

    private fun compress_block(mut h: Span<u32>, _ block: Span<u8>, _ k: Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires h.len >= 8 && block.len >= 64 && k.len >= 64
    } {
        var w: Span<u32> = StackBuf.alloc_u32(64)
        for i in 0..16 { w[i] = Sha256.load_be32(block, at: i * 4) }
        for i in 16..64 {
            let w15: u32 = w[i - 15]
            let w2: u32 = w[i - 2]
            let s0: u32 = Sha256.rotr(w15, by: 7) ^ Sha256.rotr(w15, by: 18) ^ (w15 >> 3)
            let s1: u32 = Sha256.rotr(w2, by: 17) ^ Sha256.rotr(w2, by: 19) ^ (w2 >> 10)
            w[i] = w[i - 16] +% s0 +% w[i - 7] +% s1
        }
        var a: u32 = h[0]; var b: u32 = h[1]; var c: u32 = h[2]; var d: u32 = h[3]
        var e: u32 = h[4]; var f: u32 = h[5]; var g: u32 = h[6]; var hh: u32 = h[7]
        for i in 0..64 {
            let S1: u32 = Sha256.rotr(e, by: 6) ^ Sha256.rotr(e, by: 11) ^ Sha256.rotr(e, by: 25)
            let temp1: u32 = hh +% S1 +% Sha256.ch(e, f, g) +% k[i] +% w[i]
            let S0: u32 = Sha256.rotr(a, by: 2) ^ Sha256.rotr(a, by: 13) ^ Sha256.rotr(a, by: 22)
            let temp2: u32 = S0 +% Sha256.maj(a, b, c)
            hh = g; g = f; f = e; e = d +% temp1
            d = c; c = b; b = a; a = temp1 +% temp2
        }
        h[0] = h[0] +% a; h[1] = h[1] +% b; h[2] = h[2] +% c; h[3] = h[3] +% d
        h[4] = h[4] +% e; h[5] = h[5] +% f; h[6] = h[6] +% g; h[7] = h[7] +% hh
    }

    private fun pad_and_finalize(
        _ msg: Span<u8>, total_len: usize, start_off: usize,
        mut h: Span<u32>, _ k: Span<u32>
    )
    spec {
        effects no_alloc, no_recursion
        requires start_off <= total_len && total_len <= msg.len
        requires total_len - start_off < 64
        requires h.len >= 8 && k.len >= 64
    } {
        var blk: Span<u8> = StackBuf.alloc(64)
        for i in 0..64 { blk[i] = 0 }
        let rem: usize = total_len - start_off
        if rem >= 64 { return }
        for i in 0..rem {
            if start_off + i < msg.len { blk[i] = msg[start_off + i] }
        }
        blk[rem] = 0x80
        if rem >= 56 {
            Sha256.compress_block(mut h, blk, k)
            for i in 0..64 { blk[i] = 0 }
        }
        let bit_len: u64 = (total_len as u64) *% 8
        Sha256.store_be32(mut blk, at: 56, ((bit_len >> 32) & 0xFFFFFFFF) as u32)
        Sha256.store_be32(mut blk, at: 60, (bit_len & 0xFFFFFFFF) as u32)
        Sha256.compress_block(mut h, blk, k)
    }

    /// Computes the FIPS 180-4 SHA-256 digest of `msg[0..total_len)` into `out[0..32)`.
    ///
    /// @req(FIPS-180-4)
    pub fun hash(_ msg: Span<u8>, len total_len: usize, mut out: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires total_len <= msg.len && total_len <= 1_000_000_000
        requires out.len >= 32
    } {
        var h: Span<u32> = StackBuf.alloc_u32(8)
        h[0] = 0x6a09e667; h[1] = 0xbb67ae85; h[2] = 0x3c6ef372; h[3] = 0xa54ff53a
        h[4] = 0x510e527f; h[5] = 0x9b05688c; h[6] = 0x1f83d9ab; h[7] = 0x5be0cd19
        var k: Span<u32> = StackBuf.alloc_u32(64)
        Sha256.init_k(mut k)
        var blk: Span<u8> = StackBuf.alloc(64)
        var off: usize = 0
        for off + 64 <= total_len limit total_len - off invariant off <= total_len {
            for i in 0..64 {
                if off + i < msg.len { blk[i] = msg[off + i] }
            }
            Sha256.compress_block(mut h, blk, k)
            off += 64
        }
        Sha256.pad_and_finalize(msg, total_len: total_len, start_off: off, mut h, k)
        for i in 0..8 { Sha256.store_be32(mut out, at: i * 4, h[i]) }
    }
}

suite "FIPS 180-4 SHA-256 Official NIST Test Vectors" {
    test "SHA-256 empty message matches e3b0c44298fc1c14...b855" {
        var msg: Span<u8> = StackBuf.alloc(1)
        var digest: Span<u8> = StackBuf.alloc(32)
        var tmp: Span<u8> = StackBuf.alloc(4)
        Sha256.store_be32(mut tmp, at: 0, 0x12345678)
        let rt: u32 = Sha256.load_be32(tmp, at: 0)
        Sha256.hash(msg, len: 0, mut digest)
        Sha256.digest_bytes() == 32 && Sha256.block_bytes() == 64
            && Sha256.rotr(0x80000001, by: 1) == 0xc0000000
            && Sha256.ch(0xFF00FF00, 0x12345678, 0x9ABCDEF0) == 0x12BC56F0
            && Sha256.maj(0xF0F0F0F0, 0xCCCC0000, 0xAAAA5555) == 0xE8E85050
            && rt == 0x12345678
            && digest[0] == 0xe3 && digest[1] == 0xb0 && digest[2] == 0xc4 && digest[3] == 0x42
            && digest[30] == 0xb8 && digest[31] == 0x55
    }

    test "SHA-256 \"abc\" matches ba7816bf8f01cfea...15ad" {
        var msg: Span<u8> = StackBuf.alloc(3)
        msg[0] = 97; msg[1] = 98; msg[2] = 99
        var digest: Span<u8> = StackBuf.alloc(32)
        Sha256.hash(msg, len: 3, mut digest)
        digest[0] == 0xba && digest[1] == 0x78 && digest[2] == 0x16 && digest[3] == 0xbf
            && digest[4] == 0x8f && digest[5] == 0x01 && digest[6] == 0xcf && digest[7] == 0xea
            && digest[30] == 0x15 && digest[31] == 0xad
    }

    test "SHA-256 two-block 56-byte NIST vector matches 248d6a61d20638b8...06c1" {
        var msg: Span<u8> = StackBuf.alloc(56)
        // "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
        let s: Str = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
        for i in 0..56 { msg[i] = RawBuf.str_byte(s, at: i) }
        var digest: Span<u8> = StackBuf.alloc(32)
        Sha256.hash(msg, len: 56, mut digest)
        digest[0] == 0x24 && digest[1] == 0x8d && digest[2] == 0x6a && digest[3] == 0x61
            && digest[4] == 0xd2 && digest[5] == 0x06 && digest[6] == 0x38 && digest[7] == 0xb8
            && digest[30] == 0x06 && digest[31] == 0xc1
    }
}
