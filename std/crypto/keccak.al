/// NIST FIPS 202 Keccak-f[1600] permutation, SHA3-256 / SHA3-512 and SHAKE128 / SHAKE256 (no heap, no tables in memory).
///
/// ```al
/// var digest = Span<u8>(stack: 32)
/// Keccak.sponge(b"abc", len: 3, rate: 136, pad: 0x06, &digest, outputLength: 32)
/// expect(digest[0] == 0x3a && digest[1] == 0x98 && digest[31] == 0x32)
/// ```
proven mod al.std.crypto.keccak

use al.std.crypto.constant_time

/// Keccak-f[1600] over 25 little-endian 64-bit lanes indexed `x + 5 * y`.
pub struct Keccak: CryptographicDigest, Sendable {
    /// Default SHA3-256 digest length (`32` bytes).
    pub static fun digestByteCount() -> usize spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Default SHA3-256 sponge rate / block length (`136` bytes).
    pub static fun blockByteCount() -> usize spec {
        effects no_alloc, no_recursion
        ensures result == 136
    } { 136 }
    /// Round constant `RC[i]` for round `i` in `[0, 23]` (FIPS 202 §3.2.5).
    pub static fun roundConstant(_ i: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires i < 24
    } {
        switch i {
            case 0 { 0x0000000000000001 }
            case 1 { 0x0000000000008082 }
            case 2 { 0x800000000000808a }
            case 3 { 0x8000000080008000 }
            case 4 { 0x000000000000808b }
            case 5 { 0x0000000080000001 }
            case 6 { 0x8000000080008081 }
            case 7 { 0x8000000000008009 }
            case 8 { 0x000000000000008a }
            case 9 { 0x0000000000000088 }
            case 10 { 0x0000000080008009 }
            case 11 { 0x000000008000000a }
            case 12 { 0x000000008000808b }
            case 13 { 0x800000000000008b }
            case 14 { 0x8000000000008089 }
            case 15 { 0x8000000000008003 }
            case 16 { 0x8000000000008002 }
            case 17 { 0x8000000000000080 }
            case 18 { 0x000000000000800a }
            case 19 { 0x800000008000000a }
            case 20 { 0x8000000080008081 }
            case 21 { 0x8000000000008080 }
            case 22 { 0x0000000080000001 }
            default { 0x8000000080008008 }
        }
    }

    /// Rotation offset of lane `x + 5 * y` for the ρ step (FIPS 202 §3.2.2).
    pub static fun rhoOffset(_ lane: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires lane < 25
        ensures result < 64
    } {
        switch lane {
            case 0 { 0 }
            case 1 { 1 }
            case 2 { 62 }
            case 3 { 28 }
            case 4 { 27 }
            case 5 { 36 }
            case 6 { 44 }
            case 7 { 6 }
            case 8 { 55 }
            case 9 { 20 }
            case 10 { 3 }
            case 11 { 10 }
            case 12 { 43 }
            case 13 { 25 }
            case 14 { 39 }
            case 15 { 41 }
            case 16 { 45 }
            case 17 { 15 }
            case 18 { 21 }
            case 19 { 8 }
            case 20 { 18 }
            case 21 { 2 }
            case 22 { 61 }
            case 23 { 56 }
            default { 14 }
        }
    }

    /// 64-bit left rotation; `n == 0` is the identity.
    pub static fun rotl(_ x: u64, _ n: u64) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires n < 64
    } {
        n == 0 ? x : ((x << n) | (x >> (64 - n)))
    }

    /// One θ, ρ, π, χ, ι round with round constant `rc`.
    private static fun round(a: inout Span<u64>, b: inout Span<u64>, c: inout Span<u64>, rc: u64)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 25 && b.count >= 25 && c.count >= 5
    } {
        for x in 0..5 {
            c[x] = a[x] ^ a[x + 5] ^ a[x + 10] ^ a[x + 15] ^ a[x + 20]
        }
        for x in 0..5 {
            let d: u64 = c[(x + 4) % 5] ^ Keccak.rotl(c[(x + 1) % 5], 1)
            for y in 0..5 {
                a[x + 5 * y] = a[x + 5 * y] ^ d
            }
        }
        for x in 0..5 {
            for y in 0..5 {
                let src: usize = x + 5 * y
                b[y + 5 * ((2 * x + 3 * y) % 5)] = Keccak.rotl(a[src], Keccak.rhoOffset(src))
            }
        }
        for y in 0..5 {
            for x in 0..5 {
                a[x + 5 * y] = b[x + 5 * y] ^ ((b[(x + 1) % 5 + 5 * y] ^ 0xffffffffffffffff) & b[(x + 2) % 5 + 5 * y])
            }
        }
        a[0] = a[0] ^ rc
    }

    /// The full 24-round Keccak-f[1600] permutation applied in place to `a[0..25]`.
    pub static fun permute(a: inout Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 25
    } {
        var b = Span<u64>(stack: 25)
        var c = Span<u64>(stack: 5)
        for i in 0..24 {
            Keccak.round(&a, &b, &c, rc: Keccak.roundConstant(i))
        }
        ConstantTime.wipe(&b)
        ConstantTime.wipe(&c)
    }

    /// XORs `byte` into byte position `pos` (`< 200`) of the little-endian lane state.
    private static fun xorByte(a: inout Span<u64>, at pos: usize, _ byte: u8)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 25 && pos < 200
    } {
        a[pos >> 3] = a[pos >> 3] ^ ((byte as u64) << (((pos & 7) << 3) as u64))
    }

    /// Byte `pos` (`< 200`) of the little-endian lane state.
    private static fun stateByte(_ a: Span<u64>, at pos: usize) -> u8
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 25 && pos < 200
    } {
        ((a[pos >> 3] >> (((pos & 7) << 3) as u64)) & 0xff) as u8
    }

    /// Keccak sponge: absorbs `msg[0..len]` at byte rate `rate`, pads with domain byte `pad`,
    /// and squeezes `out_len` bytes into `out`.
    pub static fun sponge(_ msg: Span<u8>, len count: usize, rate: usize, pad: u8, out: inout Span<u8>, outputLength: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000
        requires rate >= 8 && rate <= 168 && rate % 8 == 0
        requires outputLength <= out.count && outputLength <= 1_000_000_000
    } {
        var a = Span<u64>(stack: 25)
        for i in 0..25 {
            a[i] = 0
        }
        var pos: usize = 0
        for i in 0..count invariant pos < rate {
            Keccak.xorByte(&a, at: pos, msg[i])
            pos += 1
            if pos >= rate {
                Keccak.permute(&a)
                pos = 0
            }
        }
        Keccak.xorByte(&a, at: pos, pad)
        Keccak.xorByte(&a, at: rate - 1, 0x80)
        Keccak.permute(&a)
        var o: usize = 0
        for o < outputLength
        invariant o <= outputLength
        limit outputLength - o {
            let left: usize = outputLength - o
            let take: usize = left < rate ? left : rate
            for j in 0..take {
                out[o + j] = Keccak.stateByte(a, at: j)
            }
            o += take
            if o < outputLength {
                Keccak.permute(&a)
            }
        }
        ConstantTime.wipe(&a)
    }

    /// SHA3-256 (FIPS 202): 32-byte digest of `msg[0..len]` into `out[0..32]`.
    pub static fun sha3Digest256(_ msg: Span<u8>, len count: usize, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000 && out.count >= 32
    } {
        Keccak.sponge(msg, len: count, rate: 136, pad: 0x06, &out, outputLength: 32)
    }

    /// SHA3-512 (FIPS 202): 64-byte digest of `msg[0..len]` into `out[0..64]`.
    pub static fun sha3Digest512(_ msg: Span<u8>, len count: usize, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000 && out.count >= 64
    } {
        Keccak.sponge(msg, len: count, rate: 72, pad: 0x06, &out, outputLength: 64)
    }

    /// SHAKE128 (FIPS 202): `out_len` bytes of output for `msg[0..len]`.
    pub static fun shake128(_ msg: Span<u8>, len count: usize, out: inout Span<u8>, outputLength: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000
        requires outputLength <= out.count && outputLength <= 1_000_000_000
    } {
        Keccak.sponge(msg, len: count, rate: 168, pad: 0x1f, &out, outputLength: outputLength)
    }

    /// Streaming absorb into Keccak state `a[0..25)` with cursor `pos < rate`.
    pub static fun absorb(a: inout Span<u64>, pos: inout usize, rate: usize, _ msg: Span<u8>, len count: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 25 && rate >= 8 && rate <= 168 && rate % 8 == 0
        requires pos < rate && count <= msg.count && count <= 1_000_000_000
        ensures pos < rate
    } {
        for i in 0..count invariant pos < rate {
            Keccak.xorByte(&a, at: pos, msg[i])
            pos += 1
            if pos >= rate {
                Keccak.permute(&a)
                pos = 0
            }
        }
    }

    /// Finalizes Keccak XOF (`pad = 0x1f` for SHAKE128/256, `0x06` for SHA3) and permutes once, ready to squeeze.
    pub static fun finalizeSponge(a: inout Span<u64>, pos: usize, rate: usize, pad: u8)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 25 && rate >= 8 && rate <= 168 && rate % 8 == 0 && pos < rate
    } {
        Keccak.xorByte(&a, at: pos, pad)
        Keccak.xorByte(&a, at: rate - 1, 0x80)
        Keccak.permute(&a)
    }

    /// Squeezes `outputLength` bytes from finalized Keccak state `a` with squeeze cursor `spos <= rate`.
    pub static fun squeeze(a: inout Span<u64>, spos: inout usize, rate: usize, out: inout Span<u8>, outputLength: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 25 && rate >= 8 && rate <= 168 && rate % 8 == 0
        requires spos <= rate && outputLength <= out.count && outputLength <= 1_000_000_000
        ensures spos <= rate
    } {
        var o: usize = 0
        for o < outputLength invariant o <= outputLength && spos <= rate limit outputLength - o {
            if spos >= rate {
                Keccak.permute(&a)
                spos = 0
            }
            let avail: usize = rate - spos
            let left: usize = outputLength - o
            let take: usize = left < avail ? left : avail
            for j in 0..take {
                out[o + j] = Keccak.stateByte(a, at: spos + j)
            }
            spos += take
            o += take
        }
    }

    /// SHAKE256 (FIPS 202): `out_len` bytes of output for `msg[0..len]`.
    pub static fun shake256(_ msg: Span<u8>, len count: usize, out: inout Span<u8>, outputLength: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000
        requires outputLength <= out.count && outputLength <= 1_000_000_000
    } {
        Keccak.sponge(msg, len: count, rate: 136, pad: 0x1f, &out, outputLength: outputLength)
    }
}

suite "FIPS 202 SHA-3 and SHAKE known answers" {
    test "SHA3-256 of the empty string and of 'abc'" {
        let msg: Span<u8> = "abc"
        var d0 = Span<u8>(capacity: 32)
        var d1 = Span<u8>(capacity: 32)
        Keccak.sha3Digest256(msg, len: 0, &d0)
        Keccak.sha3Digest256(msg, len: 3, &d1)
        // a7ffc6f8...8434a and 3a985da7...431532
        expect(d0[0] == 0xa7)
        expect(d0[1] == 0xff)
        expect(d0[30] == 0x43)
        expect(d0[31] == 0x4a)
        expect(d1[0] == 0x3a)
        expect(d1[1] == 0x98)
        expect(d1[30] == 0x15)
        expect(d1[31] == 0x32)
    }

    test "SHA3-256 across rate boundaries (136, 200 and 300 bytes)" {
        var a3 = Span<u8>(capacity: 200)
        for i in 0..200 {
            a3[i] = 0xa3
        }
        var pat = Span<u8>(capacity: 300)
        for i in 0..300 {
            pat[i] = ((i * 7 + 3) & 0xff) as u8
        }
        var d200 = Span<u8>(capacity: 32)
        var d136 = Span<u8>(capacity: 32)
        var d300 = Span<u8>(capacity: 32)
        Keccak.sha3Digest256(a3, len: 200, &d200)
        Keccak.sha3Digest256(pat, len: 136, &d136)
        Keccak.sha3Digest256(pat, len: 300, &d300)
        // 79f38ade...31787, 743bd32e...35cc45, 064af340...d61879
        expect(d200[0] == 0x79)
        expect(d200[1] == 0xf3)
        expect(d200[31] == 0x87)
        expect(d136[0] == 0x74)
        expect(d136[1] == 0x3b)
        expect(d136[31] == 0x45)
        expect(d300[0] == 0x06)
        expect(d300[1] == 0x4a)
        expect(d300[31] == 0x79)
    }

    test "SHA3-512 of 'abc'" {
        let msg: Span<u8> = "abc"
        var d = Span<u8>(capacity: 64)
        Keccak.sha3Digest512(msg, len: 3, &d)
        // b751850b...4eec53f0
        expect(d[0] == 0xb7)
        expect(d[1] == 0x51)
        expect(d[62] == 0x53)
        expect(d[63] == 0xf0)
    }

    test "SHAKE128 and SHAKE256 of the empty string, and multi-block SHAKE128 output" {
        var empty = Span<u8>(capacity: 1)
        var s128 = Span<u8>(capacity: 32)
        var s256 = Span<u8>(capacity: 64)
        Keccak.shake128(empty, len: 0, &s128, outputLength: 32)
        Keccak.shake256(empty, len: 0, &s256, outputLength: 64)
        var pat = Span<u8>(capacity: 300)
        for i in 0..300 {
            pat[i] = ((i * 7 + 3) & 0xff) as u8
        }
        var long = Span<u8>(capacity: 200)
        Keccak.shake128(pat, len: 300, &long, outputLength: 200)
        // 7f9c2ba4...66ef26, 46b9dd2b...b7c4be, e1fe170e...b8a3c5ea
        expect(s128[0] == 0x7f)
        expect(s128[1] == 0x9c)
        expect(s128[31] == 0x26)
        expect(s256[0] == 0x46)
        expect(s256[1] == 0xb9)
        expect(s256[63] == 0xbe)
        expect(long[0] == 0xe1)
        expect(long[1] == 0xfe)
        expect(long[2] == 0x17)
        expect(long[3] == 0x0e)
        expect(long[196] == 0xb8)
        expect(long[197] == 0xa3)
        expect(long[198] == 0xc5)
        expect(long[199] == 0xea)
    }
}
