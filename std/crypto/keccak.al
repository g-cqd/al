/// NIST FIPS 202 Keccak-f[1600] permutation, SHA3-256 / SHA3-512 and SHAKE128 / SHAKE256 (no heap, no tables in memory).
proven mod al.std.crypto.keccak

use al.std.crypto.constant_time

/// Keccak-f[1600] over 25 little-endian 64-bit lanes indexed `x + 5 * y`.
pub struct Keccak: CryptographicDigest {
    /// Default SHA3-256 digest length (`32` bytes).
    pub fun digestByteCount() -> usize spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// Default SHA3-256 sponge rate / block length (`136` bytes).
    pub fun blockByteCount() -> usize spec {
        effects no_alloc, no_recursion
        ensures result == 136
    } { 136 }
    /// Round constant `RC[i]` for round `i` in `[0, 23]` (FIPS 202 §3.2.5).
    pub fun roundConstant(_ i: usize) -> u64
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
    pub fun rhoOffset(_ lane: usize) -> u64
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
    pub fun rotl(_ x: u64, _ n: u64) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires n < 64
    } {
        n == 0 ? x : ((x << n) | (x >> (64 - n)))
    }

    /// One θ, ρ, π, χ, ι round with round constant `rc`.
    private fun round(mut a: Span<u64>, mut b: Span<u64>, mut c: Span<u64>, rc: u64)
    spec {
        effects no_alloc, no_recursion
        requires a.count >= 25 && b.count >= 25 && c.count >= 5
    } {
        for x in 0..5 { c[x] = a[x] ^ a[x + 5] ^ a[x + 10] ^ a[x + 15] ^ a[x + 20] }
        for x in 0..5 {
            let d: u64 = c[(x + 4) % 5] ^ Keccak.rotl(c[(x + 1) % 5], 1)
            for y in 0..5 { a[x + 5 * y] = a[x + 5 * y] ^ d }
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
    pub fun permute(mut a: Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires a.count >= 25
    } {
        var b = Span<u64>(capacity: 25)
        var c = Span<u64>(capacity: 5)
        for i in 0..24 { Keccak.round(mut a, mut b, mut c, rc: Keccak.roundConstant(i)) }
        ConstantTime.wipe(mut b)
        ConstantTime.wipe(mut c)
    }

    /// XORs `byte` into byte position `pos` (`< 200`) of the little-endian lane state.
    private fun xorByte(mut a: Span<u64>, at pos: usize, _ byte: u8)
    spec {
        effects no_alloc, no_recursion
        requires a.count >= 25 && pos < 200
    } {
        a[pos / 8] = a[pos / 8] ^ ((byte as u64) << ((8 * (pos % 8)) as u64))
    }

    /// Byte `pos` (`< 200`) of the little-endian lane state.
    private fun stateByte(_ a: Span<u64>, at pos: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires a.count >= 25 && pos < 200
    } {
        ((a[pos / 8] >> ((8 * (pos % 8)) as u64)) & 0xff) as u8
    }

    /// Keccak sponge: absorbs `msg[0..len]` at byte rate `rate`, pads with domain byte `pad`,
    /// and squeezes `out_len` bytes into `out`.
    pub fun sponge(_ msg: Span<u8>, len count: usize, rate: usize, pad: u8, mut out: Span<u8>, outputLength: usize)
    spec {
        effects no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000
        requires rate >= 8 && rate <= 168 && rate % 8 == 0
        requires outputLength <= out.count && outputLength <= 1_000_000_000
    } {
        var a = Span<u64>(capacity: 25)
        for i in 0..25 { a[i] = 0 }
        var pos: usize = 0
        for i in 0..count invariant pos < rate {
            Keccak.xorByte(mut a, at: pos, msg[i])
            pos += 1
            if pos >= rate {
                Keccak.permute(mut a)
                pos = 0
            }
        }
        Keccak.xorByte(mut a, at: pos, pad)
        Keccak.xorByte(mut a, at: rate - 1, 0x80)
        Keccak.permute(mut a)
        var o: usize = 0
        for o < outputLength
        invariant o <= outputLength
        limit outputLength - o {
            let left: usize = outputLength - o
            let take: usize = left < rate ? left : rate
            for j in 0..take { out[o + j] = Keccak.stateByte(a, at: j) }
            o += take
            if o < outputLength { Keccak.permute(mut a) }
        }
        ConstantTime.wipe(mut a)
    }

    /// SHA3-256 (FIPS 202): 32-byte digest of `msg[0..len]` into `out[0..32]`.
    pub fun sha3Digest256(_ msg: Span<u8>, len count: usize, mut out: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000 && out.count >= 32
    } {
        Keccak.sponge(msg, len: count, rate: 136, pad: 0x06, mut out, outputLength: 32)
    }

    /// SHA3-512 (FIPS 202): 64-byte digest of `msg[0..len]` into `out[0..64]`.
    pub fun sha3Digest512(_ msg: Span<u8>, len count: usize, mut out: Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000 && out.count >= 64
    } {
        Keccak.sponge(msg, len: count, rate: 72, pad: 0x06, mut out, outputLength: 64)
    }

    /// SHAKE128 (FIPS 202): `out_len` bytes of output for `msg[0..len]`.
    pub fun shake128(_ msg: Span<u8>, len count: usize, mut out: Span<u8>, outputLength: usize)
    spec {
        effects no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000
        requires outputLength <= out.count && outputLength <= 1_000_000_000
    } {
        Keccak.sponge(msg, len: count, rate: 168, pad: 0x1f, mut out, outputLength: outputLength)
    }

    /// SHAKE256 (FIPS 202): `out_len` bytes of output for `msg[0..len]`.
    pub fun shake256(_ msg: Span<u8>, len count: usize, mut out: Span<u8>, outputLength: usize)
    spec {
        effects no_alloc, no_recursion
        requires count <= msg.count && count <= 1_000_000_000
        requires outputLength <= out.count && outputLength <= 1_000_000_000
    } {
        Keccak.sponge(msg, len: count, rate: 136, pad: 0x1f, mut out, outputLength: outputLength)
    }
}
