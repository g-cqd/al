/// FIPS 180-4 SHA-512 & SHA-384 cryptographic hashes + `Digest64` value struct (`proven`, `constant_time`, zero heap).
///
/// ```al
/// let d: Digest64 = SHA512.hash(b"abc")
/// expect(d.byte(at: 0) == 0xdd && d.byte(at: 1) == 0xaf && d.byte(at: 63) == 0x9f)
/// ```
proven mod al.std.crypto.sha512

use al.std.core.endian
use al.std.core.ops
use al.std.crypto.constant_time
use al.std.intrinsics.simd
use al.std.text.string
use al.std.text.text_stream

/// 64-byte value-struct SHA-512 / BLAKE2b-512 digest (`8 x u64` big-endian words) eliminating caller `Span<u8>(stack: 64)` ceremony.
/// Conforms to `Equatable`, `Hashable`, `TextOutputStreamable` (128-char lowercase hex), and `Sendable`.
pub struct Digest64: Equatable, Hashable, TextOutputStreamable, Sendable {
    pub let w0: u64
    pub let w1: u64
    pub let w2: u64
    pub let w3: u64
    pub let w4: u64
    pub let w5: u64
    pub let w6: u64
    pub let w7: u64

    /// Packs the first 64 bytes of `bytes` into a `Digest64` value struct (`requires bytes.count >= 64`).
    pub static fun fromBytes(_ bytes: Span<u8>) -> Digest64
    spec { effects constant_time, no_alloc, no_recursion; requires bytes.count >= 64 } {
        Digest64(
            w0: Endian.loadBE64(bytes, at: 0), w1: Endian.loadBE64(bytes, at: 8),
            w2: Endian.loadBE64(bytes, at: 16), w3: Endian.loadBE64(bytes, at: 24),
            w4: Endian.loadBE64(bytes, at: 32), w5: Endian.loadBE64(bytes, at: 40),
            w6: Endian.loadBE64(bytes, at: 48), w7: Endian.loadBE64(bytes, at: 56)
        )
    }

    /// Returns digest byte `index` (`0..63`) in big-endian byte order (constant-time branchless select).
    pub fun byte(at index: usize) -> u8
    spec { effects constant_time, no_alloc, no_recursion; requires index < 64 } {
        let q: usize = index >> 3
        let lo: u64 = ConstantTime.select(q == 0, self.w0, ConstantTime.select(q == 1, self.w1, ConstantTime.select(q == 2, self.w2, self.w3)))
        let hi: u64 = ConstantTime.select(q == 4, self.w4, ConstantTime.select(q == 5, self.w5, ConstantTime.select(q == 6, self.w6, self.w7)))
        let w: u64 = ConstantTime.select(q < 4, lo, hi)
        ((w >> ((7 -% (index & 7)) *% 8)) & 0xFF) as u8
    }

    /// Constant-time equality comparison between two 64-byte digests (zero secret-dependent branches).
    pub fun constantTimeEquals(_ other: Digest64) -> bool
    spec { effects constant_time, no_alloc, no_recursion } {
        let d0: u64 = (self.w0 ^ other.w0) | (self.w1 ^ other.w1) | (self.w2 ^ other.w2) | (self.w3 ^ other.w3)
        let d1: u64 = (self.w4 ^ other.w4) | (self.w5 ^ other.w5) | (self.w6 ^ other.w6) | (self.w7 ^ other.w7)
        ConstantTime.barrier(d0 | d1) == 0
    }

    private static fun hexNibble(_ v: u8) -> u8 spec { effects no_alloc, no_recursion } {
        let n: u8 = v & 0x0F
        ConstantTime.select(n < 10, ('0' +% n) as u64, ('a' +% (n -% 10)) as u64) as u8
    }

    /// `TextOutputStreamable`: writes all 128 lowercase hexadecimal digest characters straight into `out`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        var hex = Span<u8>(stack: 128)
        for i in 0..64 {
            let b: u8 = self.byte(at: i)
            hex[i << 1] = Digest64.hexNibble(b >> 4)
            hex[(i << 1) +% 1] = Digest64.hexNibble(b)
        }
        out.write(text: hex)
    }

    /// Formats all 128 lowercase hexadecimal characters into an owned `String`.
    pub fun toHexString() -> String {
        var s = String(capacity: 128)
        _ = self.write(to: &s)
        s
    }
}

/// FIPS 180-4 SHA-512 and SHA-384 cryptographic hashes (`effects no_alloc, no_recursion`).
pub struct SHA512: CryptographicDigest, Sendable {
    /// Digest size in bytes for SHA-512 (`64` bytes = 512 bits). @req(FIPS-180-4)
    pub static var digestByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    /// Digest size in bytes for SHA-384 (`48` bytes = 384 bits). @req(FIPS-180-4)
    pub static var digestByteCount384: usize spec { effects no_alloc, no_recursion; ensures result == 48 } { 48 }
    /// Block size in bytes (`128` bytes = 1024 bits). @req(FIPS-180-4)
    pub static var blockByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 128 } { 128 }

    /// Constant-time 64-bit right rotation (`ROTR^n(x)`).
    @inline(always)
    pub static fun rotr(_ x: u64, by n: u64) -> u64
    spec { effects no_alloc, no_recursion; requires n >= 1 && n < 64; ensures result == ((x >> n) | (x << (64 - n))) } { (x >> n) | (x << (64 - n)) }

    /// Big-endian `u64` load from `buf[off..off+8)`, backed by [[Endian.loadBE64]].
    @inline(always)
    pub static fun loadBE64(_ buf: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 8 <= buf.count && buf.count <= 1_000_000_000 } { Endian.loadBE64(buf, at: off) }

    /// Big-endian `u64` store into `out[off..off+8)`, backed by [[Endian.storeBE64]].
    @inline(always)
    pub static fun storeBE64(out: inout Span<u8>, at off: usize, _ v: u64)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 8 <= out.count && out.count <= 1_000_000_000 } { _ = Endian.storeBE64(&out, at: off, v) }

    /// Initializes the 80 FIPS 180-4 SHA-512 round constants into `k[0..80)`.
    pub static fun initConstants(k: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires k.count >= 80 } {
        let vals: Span<u64> = [
            0x428a2f98d728ae22, 0x7137449123ef65cd, 0xb5c0fbcfec4d3b2f, 0xe9b5dba58189dbbc, 0x3956c25bf348b538, 0x59f111f1b605d019, 0x923f82a4af194f9b, 0xab1c5ed5da6d8118,
            0xd807aa98a3030242, 0x12835b0145706fbe, 0x243185be4ee4b28c, 0x550c7dc3d5ffb4e2, 0x72be5d74f27b896f, 0x80deb1fe3b1696b1, 0x9bdc06a725c71235, 0xc19bf174cf692694,
            0xe49b69c19ef14ad2, 0xefbe4786384f25e3, 0x0fc19dc68b8cd5b5, 0x240ca1cc77ac9c65, 0x2de92c6f592b0275, 0x4a7484aa6ea6e483, 0x5cb0a9dcbd41fbd4, 0x76f988da831153b5,
            0x983e5152ee66dfab, 0xa831c66d2db43210, 0xb00327c898fb213f, 0xbf597fc7beef0ee4, 0xc6e00bf33da88fc2, 0xd5a79147930aa725, 0x06ca6351e003826f, 0x142929670a0e6e70,
            0x27b70a8546d22ffc, 0x2e1b21385c26c926, 0x4d2c6dfc5ac42aed, 0x53380d139d95b3df, 0x650a73548baf63de, 0x766a0abb3c77b2a8, 0x81c2c92e47edaee6, 0x92722c851482353b,
            0xa2bfe8a14cf10364, 0xa81a664bbc423001, 0xc24b8b70d0f89791, 0xc76c51a30654be30, 0xd192e819d6ef5218, 0xd69906245565a910, 0xf40e35855771202a, 0x106aa07032bbd1b8,
            0x19a4c116b8d2d0c8, 0x1e376c085141ab53, 0x2748774cdf8eeb99, 0x34b0bcb5e19b48a8, 0x391c0cb3c5c95a63, 0x4ed8aa4ae3418acb, 0x5b9cca4f7763e373, 0x682e6ff3d6b2b8a3,
            0x748f82ee5defb2fc, 0x78a5636f43172f60, 0x84c87814a1f0ab72, 0x8cc702081a6439ec, 0x90befffa23631e28, 0xa4506cebde82bde9, 0xbef9a3f7b2c67915, 0xc67178f2e372532b,
            0xca273eceea26619c, 0xd186b8c721c0c207, 0xeada7dd6cde0eb1e, 0xf57d4f7fee6ed178, 0x06f067aa72176fba, 0x0a637dc5a2c898a6, 0x113f9804bef90dae, 0x1b710b35131c471b,
            0x28db77f523047d84, 0x32caab7b40c72493, 0x3c9ebe0a15c9bebc, 0x431d67c49c100d4c, 0x4cc5d4becb3e42b6, 0x597f299cfc657e2a, 0x5fcb6fab3ad6faec, 0x6c44198c4a475817
        ]
        for i in 0..80 { k[i] = vals[i] }
    }

    /// Initializes the 8-word SHA-512 IV (FIPS 180-4 §5.3.5).
    pub static fun initState512(h: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires h.count >= 8 } {
        let iv: Span<u64> = [0x6a09e667f3bcc908, 0xbb67ae8584caa73b, 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1, 0x510e527fade682d1, 0x9b05688c2b3e6c1f, 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179]
        for i in 0..8 { h[i] = iv[i] }
    }

    /// Initializes the 8-word SHA-384 IV (FIPS 180-4 §5.3.4).
    pub static fun initState384(h: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires h.count >= 8 } {
        let iv: Span<u64> = [0xcbbb9d5dc1059ed8, 0x629a292a367cd507, 0x9159015a3070dd17, 0x152fecd8f70e5939, 0x67332667ffc00b31, 0x8eb44a8768581511, 0xdb0c2e0d64f98fa7, 0x47b5481dbefa4fa4]
        for i in 0..8 { h[i] = iv[i] }
    }

    @inline(always)
    private @target(neon) static fun round2Hw(s0: inout Simd2<u64>, s1: inout Simd2<u64>, s2: inout Simd2<u64>, s3: inout Simd2<u64>, wk: Simd2<u64>)
    spec { effects no_alloc, no_recursion } {
        let t1: Simd2<u64> = s3.add(wk.swap()).sha512h(s2.blendHL(s3), s1.blendHL(s2))
        let newCd: Simd2<u64> = s1.add(t1)
        let newAb: Simd2<u64> = t1.sha512h2(s0.blendHL(s1).swap(), s0)
        s3 = s2
        s2 = newCd
        s1 = s0
        s0 = newAb
    }

    @inline(always)
    private @target(neon) static fun sched2Hw(_ w0: Simd2<u64>, _ w1: Simd2<u64>, _ w4: Simd2<u64>, _ w5: Simd2<u64>, _ w7: Simd2<u64>) -> Simd2<u64>
    spec { effects no_alloc, no_recursion } { w0.sha512su0(w1).sha512su1(w7, w4.blendHL(w5)) }

    /// Compresses a single 128-byte block `block[off..off+128)` into `h[0..8)` using ARMv8.2 hardware SHA-512 instructions (`SHA512H`/`H2`/`SU0`/`SU1`).
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub @target(neon) static fun compressBlock(h: inout Span<u64>, _ block: Span<u8>, at off: usize, _ k: Span<u64>)
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && k.count >= 80 && off <= 1_000_000_000 && off + 128 <= block.count } {
        var v0: Simd2<u64> = Simd2<u64>.load(block, at: off).bswap()
        var v1: Simd2<u64> = Simd2<u64>.load(block, at: off +% 16).bswap()
        var v2: Simd2<u64> = Simd2<u64>.load(block, at: off +% 32).bswap()
        var v3: Simd2<u64> = Simd2<u64>.load(block, at: off +% 48).bswap()
        var v4: Simd2<u64> = Simd2<u64>.load(block, at: off +% 64).bswap()
        var v5: Simd2<u64> = Simd2<u64>.load(block, at: off +% 80).bswap()
        var v6: Simd2<u64> = Simd2<u64>.load(block, at: off +% 96).bswap()
        var v7: Simd2<u64> = Simd2<u64>.load(block, at: off +% 112).bswap()
        let o0: Simd2<u64> = Simd2<u64>.load(h, at: 0)
        let o1: Simd2<u64> = Simd2<u64>.load(h, at: 2)
        let o2: Simd2<u64> = Simd2<u64>.load(h, at: 4)
        let o3: Simd2<u64> = Simd2<u64>.load(h, at: 6)
        var s0: Simd2<u64> = o0
        var s1: Simd2<u64> = o1
        var s2: Simd2<u64> = o2
        var s3: Simd2<u64> = o3
        SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v0.add(Simd2<u64>.load(k, at: 0)))
        SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v1.add(Simd2<u64>.load(k, at: 2)))
        SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v2.add(Simd2<u64>.load(k, at: 4)))
        SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v3.add(Simd2<u64>.load(k, at: 6)))
        SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v4.add(Simd2<u64>.load(k, at: 8)))
        SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v5.add(Simd2<u64>.load(k, at: 10)))
        SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v6.add(Simd2<u64>.load(k, at: 12)))
        SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v7.add(Simd2<u64>.load(k, at: 14)))
        for blk in 1..5 {
            let kb: usize = blk *% 16
            v0 = SHA512.sched2Hw(v0, v1, v4, v5, v7)
            SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v0.add(Simd2<u64>.load(k, at: kb)))
            v1 = SHA512.sched2Hw(v1, v2, v5, v6, v0)
            SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v1.add(Simd2<u64>.load(k, at: kb +% 2)))
            v2 = SHA512.sched2Hw(v2, v3, v6, v7, v1)
            SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v2.add(Simd2<u64>.load(k, at: kb +% 4)))
            v3 = SHA512.sched2Hw(v3, v4, v7, v0, v2)
            SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v3.add(Simd2<u64>.load(k, at: kb +% 6)))
            v4 = SHA512.sched2Hw(v4, v5, v0, v1, v3)
            SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v4.add(Simd2<u64>.load(k, at: kb +% 8)))
            v5 = SHA512.sched2Hw(v5, v6, v1, v2, v4)
            SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v5.add(Simd2<u64>.load(k, at: kb +% 10)))
            v6 = SHA512.sched2Hw(v6, v7, v2, v3, v5)
            SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v6.add(Simd2<u64>.load(k, at: kb +% 12)))
            v7 = SHA512.sched2Hw(v7, v0, v3, v4, v6)
            SHA512.round2Hw(&s0, &s1, &s2, &s3, wk: v7.add(Simd2<u64>.load(k, at: kb +% 14)))
        }
        o0.add(s0).store(&h, at: 0)
        o1.add(s1).store(&h, at: 2)
        o2.add(s2).store(&h, at: 4)
        o3.add(s3).store(&h, at: 6)
    }

    @inline(always)
    private static fun roundStep(a: u64, b: u64, c: u64, d: inout u64, e: u64, f: u64, g: u64, hh: inout u64, kw: u64)
    spec { effects no_alloc, no_recursion } {
        let s1: u64 = (((e >> 14) | (e << 50)) ^ ((e >> 18) | (e << 46))) ^ ((e >> 41) | (e << 23))
        let t1: u64 = ((hh +% kw) +% (g ^ (e & (f ^ g)))) +% s1
        let s0: u64 = (((a >> 28) | (a << 36)) ^ ((a >> 34) | (a << 30))) ^ ((a >> 39) | (a << 25))
        d +%= t1
        hh = t1 +% (s0 +% ((b & c) | (a & (b | c))))
    }

    @inline(always)
    private static fun schedVec2(_ w0: Simd2<u64>, _ w1: Simd2<u64>, _ w4: Simd2<u64>, _ w5: Simd2<u64>, _ w7: Simd2<u64>) -> Simd2<u64>
    spec { effects no_alloc, no_recursion } {
        let w15: Simd2<u64> = w0.blendHL(w1)
        let z = Simd2<u64>.splat(0)
        let s0: Simd2<u64> = w15.xar(z, 1).eor3(w15.xar(z, 8), w15.shr(7))
        let s1: Simd2<u64> = w7.xar(z, 19).eor3(w7.xar(z, 61), w7.shr(6))
        w0.add(s0).add(w4.blendHL(w5)).add(s1)
    }

    @inline(always)
    private static fun schedScalar(_ w0: u64, _ w1: u64, _ w9: u64, _ w14: u64) -> u64
    spec { effects no_alloc, no_recursion } {
        let s0: u64 = ((w1 >> 1) | (w1 << 63)) ^ ((w1 >> 8) | (w1 << 56)) ^ (w1 >> 7)
        let s1: u64 = ((w14 >> 19) | (w14 << 45)) ^ ((w14 >> 61) | (w14 << 3)) ^ (w14 >> 6)
        w0 +% s0 +% w9 +% s1
    }

    @inline(always)
    private static fun roundPair(a: u64, b: u64, c: inout u64, d: inout u64, e: u64, f: u64, g: inout u64, hh: inout u64, kw: Simd2<u64>)
    spec { effects no_alloc, no_recursion } {
        SHA512.roundStep(a, b, c, &d, e, f, g, &hh, kw: kw.lane(0))
        SHA512.roundStep(hh, a, b, &c, d, e, f, &g, kw: kw.lane(1))
    }

    /// Compresses a single 128-byte block `block[off..off+128)` into `h[0..8)` using portable SIMD `Simd2<u64>` message schedule (x86-64/WASM).
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub @target(simd) static fun compressBlock(h: inout Span<u64>, _ block: Span<u8>, at off: usize, _ k: Span<u64>)
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && k.count >= 80 && off <= 1_000_000_000 && off + 128 <= block.count } {
        var v0: Simd2<u64> = Simd2<u64>.load(block, at: off).bswap()
        var v1: Simd2<u64> = Simd2<u64>.load(block, at: off +% 16).bswap()
        var v2: Simd2<u64> = Simd2<u64>.load(block, at: off +% 32).bswap()
        var v3: Simd2<u64> = Simd2<u64>.load(block, at: off +% 48).bswap()
        var v4: Simd2<u64> = Simd2<u64>.load(block, at: off +% 64).bswap()
        var v5: Simd2<u64> = Simd2<u64>.load(block, at: off +% 80).bswap()
        var v6: Simd2<u64> = Simd2<u64>.load(block, at: off +% 96).bswap()
        var v7: Simd2<u64> = Simd2<u64>.load(block, at: off +% 112).bswap()
        var a: u64 = h[0]
        var b: u64 = h[1]
        var c: u64 = h[2]
        var d: u64 = h[3]
        var e: u64 = h[4]
        var f: u64 = h[5]
        var g: u64 = h[6]
        var hh: u64 = h[7]
        SHA512.roundPair(a, b, &c, &d, e, f, &g, &hh, kw: v0.add(Simd2<u64>.load(k, at: 0)))
        SHA512.roundPair(g, hh, &a, &b, c, d, &e, &f, kw: v1.add(Simd2<u64>.load(k, at: 2)))
        SHA512.roundPair(e, f, &g, &hh, a, b, &c, &d, kw: v2.add(Simd2<u64>.load(k, at: 4)))
        SHA512.roundPair(c, d, &e, &f, g, hh, &a, &b, kw: v3.add(Simd2<u64>.load(k, at: 6)))
        SHA512.roundPair(a, b, &c, &d, e, f, &g, &hh, kw: v4.add(Simd2<u64>.load(k, at: 8)))
        SHA512.roundPair(g, hh, &a, &b, c, d, &e, &f, kw: v5.add(Simd2<u64>.load(k, at: 10)))
        SHA512.roundPair(e, f, &g, &hh, a, b, &c, &d, kw: v6.add(Simd2<u64>.load(k, at: 12)))
        SHA512.roundPair(c, d, &e, &f, g, hh, &a, &b, kw: v7.add(Simd2<u64>.load(k, at: 14)))
        for blk in 1..5 {
            let kb: usize = blk *% 16
            v0 = SHA512.schedVec2(v0, v1, v4, v5, v7)
            SHA512.roundPair(a, b, &c, &d, e, f, &g, &hh, kw: v0.add(Simd2<u64>.load(k, at: kb)))
            v1 = SHA512.schedVec2(v1, v2, v5, v6, v0)
            SHA512.roundPair(g, hh, &a, &b, c, d, &e, &f, kw: v1.add(Simd2<u64>.load(k, at: kb +% 2)))
            v2 = SHA512.schedVec2(v2, v3, v6, v7, v1)
            SHA512.roundPair(e, f, &g, &hh, a, b, &c, &d, kw: v2.add(Simd2<u64>.load(k, at: kb +% 4)))
            v3 = SHA512.schedVec2(v3, v4, v7, v0, v2)
            SHA512.roundPair(c, d, &e, &f, g, hh, &a, &b, kw: v3.add(Simd2<u64>.load(k, at: kb +% 6)))
            v4 = SHA512.schedVec2(v4, v5, v0, v1, v3)
            SHA512.roundPair(a, b, &c, &d, e, f, &g, &hh, kw: v4.add(Simd2<u64>.load(k, at: kb +% 8)))
            v5 = SHA512.schedVec2(v5, v6, v1, v2, v4)
            SHA512.roundPair(g, hh, &a, &b, c, d, &e, &f, kw: v5.add(Simd2<u64>.load(k, at: kb +% 10)))
            v6 = SHA512.schedVec2(v6, v7, v2, v3, v5)
            SHA512.roundPair(e, f, &g, &hh, a, b, &c, &d, kw: v6.add(Simd2<u64>.load(k, at: kb +% 12)))
            v7 = SHA512.schedVec2(v7, v0, v3, v4, v6)
            SHA512.roundPair(c, d, &e, &f, g, hh, &a, &b, kw: v7.add(Simd2<u64>.load(k, at: kb +% 14)))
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

    /// Portable scalar fallback for `compressBlock` (register-resident `w0..w15`, zero `SIGILL`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub @target(scalar) static fun compressBlock(h: inout Span<u64>, _ block: Span<u8>, at off: usize, _ k: Span<u64>)
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && k.count >= 80 && off <= 1_000_000_000 && off + 128 <= block.count } {
        var w = Span<u64>(stack: 16)
        for i in 0..16 { w[i] = Endian.loadBE64(block, at: off +% (i *% 8)) }
        var a: u64 = h[0]
        var b: u64 = h[1]
        var c: u64 = h[2]
        var d: u64 = h[3]
        var e: u64 = h[4]
        var f: u64 = h[5]
        var g: u64 = h[6]
        var hh: u64 = h[7]
        for r in 0..10 {
            let base: usize = r *% 8
            if r >= 2 {
                for j in 0..8 {
                    let idx: usize = (base +% j) & 15
                    w[idx] = SHA512.schedScalar(w[idx], w[(idx +% 1) & 15], w[(idx +% 9) & 15], w[(idx +% 14) & 15])
                }
            }
            let wOff: usize = (r & 1) *% 8
            SHA512.roundStep(a, b, c, &d, e, f, g, &hh, kw: k[base] +% w[wOff])
            SHA512.roundStep(hh, a, b, &c, d, e, f, &g, kw: k[base +% 1] +% w[wOff +% 1])
            SHA512.roundStep(g, hh, a, &b, c, d, e, &f, kw: k[base +% 2] +% w[wOff +% 2])
            SHA512.roundStep(f, g, hh, &a, b, c, d, &e, kw: k[base +% 3] +% w[wOff +% 3])
            SHA512.roundStep(e, f, g, &hh, a, b, c, &d, kw: k[base +% 4] +% w[wOff +% 4])
            SHA512.roundStep(d, e, f, &g, hh, a, b, &c, kw: k[base +% 5] +% w[wOff +% 5])
            SHA512.roundStep(c, d, e, &f, g, hh, a, &b, kw: k[base +% 6] +% w[wOff +% 6])
            SHA512.roundStep(b, c, d, &e, f, g, hh, &a, kw: k[base +% 7] +% w[wOff +% 7])
        }
        h[0] +%= a
        h[1] +%= b
        h[2] +%= c
        h[3] +%= d
        h[4] +%= e
        h[5] +%= f
        h[6] +%= g
        h[7] +%= hh
        ConstantTime.wipe(&w)
    }

    /// Absorbs `data[0..len)` into streaming state `(h, buf, bufLen, totalBytes)`.
    pub static fun absorb(
        h: inout Span<u64>, buf: inout Span<u8>, bufLen: inout usize, totalBytes: inout u64,
        _ data: Span<u8>, len count: usize, _ k: Span<u64>
    )
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && buf.count >= 128 && k.count >= 80 && bufLen < 128 && count <= data.count && count <= 1_000_000_000; ensures bufLen < 128 } {
        totalBytes +%= count as u64
        var pos: usize = 0
        if bufLen > 0 && bufLen + count >= 128 {
            let need: usize = 128 - bufLen
            for i in 0..need { buf[bufLen +% i] = data[i] }
            SHA512.compressBlock(&h, buf, at: 0, k)
            pos = need
            bufLen = 0
        }
        while pos + 128 <= count limit count - pos invariant pos <= count && bufLen < 128 {
            SHA512.compressBlock(&h, data, at: pos, k)
            pos += 128
        }
        let rem: usize = count - pos
        for i in 0..rem { buf[bufLen +% i] = data[pos +% i] }
        bufLen += rem
    }

    /// Finalizes streaming state into `out[0..outWords * 8)` (`outWords = 8` for SHA-512, `6` for SHA-384).
    pub static fun finalize(
        h: inout Span<u64>, buf: inout Span<u8>, bufLen: usize, totalBytes: u64,
        _ k: Span<u64>, out: inout Span<u8>, outWords: usize
    )
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && buf.count >= 128 && k.count >= 80 && bufLen < 128 && (outWords == 6 || outWords == 8) && out.count >= outWords * 8 } {
        buf[bufLen] = 0x80
        var padStart: usize = bufLen + 1
        if padStart > 112 {
            for i in padStart..128 { buf[i] = 0 }
            SHA512.compressBlock(&h, buf, at: 0, k)
            padStart = 0
        }
        for i in padStart..112 { buf[i] = 0 }
        SHA512.storeBE64(&buf, at: 112, totalBytes >> 61)
        SHA512.storeBE64(&buf, at: 120, totalBytes << 3)
        SHA512.compressBlock(&h, buf, at: 0, k)
        for i in 0..outWords { SHA512.storeBE64(&out, at: i *% 8, h[i]) }
        ConstantTime.wipe(&buf)
        ConstantTime.wipe(&h)
    }

    /// Computes FIPS 180-4 SHA-512 of `msg` into `out[0..64)`. @req(FIPS-180-4)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 64 } {
        var h = Span<u64>(stack: 8)
        var k = Span<u64>(stack: 80)
        var buf = Span<u8>(stack: 128)
        var bufLen: usize = 0
        var totalBytes: u64 = 0
        SHA512.initState512(&h)
        SHA512.initConstants(&k)
        SHA512.absorb(&h, &buf, &bufLen, &totalBytes, msg, len: msg.count, k)
        SHA512.finalize(&h, &buf, bufLen, totalBytes, k, &out, outWords: 8)
    }

    /// Buffer-free ergonomic FIPS 180-4 SHA-512 returning a 64-byte `Digest64` value struct (0 heap allocs!).
    /// Wipes internal stack buffer via volatile `ConstantTime.wipe`. @req(FIPS-180-4)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash(_ data: Span<u8>) -> Digest64
    spec { effects constant_time, no_alloc, no_recursion; requires data.count <= 1_000_000_000 } {
        var out = Span<u8>(stack: 64)
        SHA512.hash(data, &out)
        let d: Digest64 = Digest64.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }

    /// Computes FIPS 180-4 SHA-384 of `msg` into `out[0..48)`. @req(FIPS-180-4)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash384(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 48 } {
        var h = Span<u64>(stack: 8)
        var k = Span<u64>(stack: 80)
        var buf = Span<u8>(stack: 128)
        var bufLen: usize = 0
        var totalBytes: u64 = 0
        SHA512.initState384(&h)
        SHA512.initConstants(&k)
        SHA512.absorb(&h, &buf, &bufLen, &totalBytes, msg, len: msg.count, k)
        SHA512.finalize(&h, &buf, bufLen, totalBytes, k, &out, outWords: 6)
    }

    /// Zero-copy two-part SHA-512 (`SHA512(a || b)`) for Ed25519 nonce derivation.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hashParts2(_ a: Span<u8>, lenA: usize, _ b: Span<u8>, lenB: usize, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires lenA <= a.count && lenA <= 1_000_000_000 && lenB <= b.count && lenB <= 1_000_000_000 && out.count >= 64 } {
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
    pub static fun hashParts3(_ a: Span<u8>, lenA: usize, _ b: Span<u8>, lenB: usize, _ c: Span<u8>, lenC: usize, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires lenA <= a.count && lenA <= 1_000_000_000 && lenB <= b.count && lenB <= 1_000_000_000 && lenC <= c.count && lenC <= 1_000_000_000 && out.count >= 64 } {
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
    test "SHA-512 empty, 'abc', 112-byte two-block, SHA-384 & zero-copy hashParts2/3 match FIPS 180-4" {
        var msg0 = Span<u8>(stack: 1)
        var d0 = Span<u8>(stack: 64)
        SHA512.hash(msg0[0..0], &d0)
        expect(SHA512.digestByteCount == 64 && SHA512.digestByteCount384 == 48 && SHA512.blockByteCount == 128)
        expect(d0[0] == 0xcf && d0[1] == 0x83 && d0[2] == 0xe1 && d0[3] == 0x35 && d0[60] == 0xf9 && d0[63] == 0x3e)
        var d1 = Span<u8>(stack: 64)
        SHA512.hash(b"abc", &d1)
        expect(d1[0] == 0xdd && d1[1] == 0xaf && d1[2] == 0x35 && d1[3] == 0xa1 && d1[60] == 0xa5 && d1[63] == 0x9f)
        let msg2: Span<u8> = "abcdefghbcdefghicdefghijdefghijkefghijklfghijklmghijklmnhijklmnoijklmnopjklmnopqklmnopqrlmnopqrsmnopqrstnopqrstu"
        var d2 = Span<u8>(stack: 64)
        SHA512.hash(msg2, &d2)
        expect(d2[0] == 0x8e && d2[1] == 0x95 && d2[2] == 0x9b && d2[3] == 0x75 && d2[60] == 0x87 && d2[63] == 0x09)
        var d384e = Span<u8>(stack: 48)
        var d384a = Span<u8>(stack: 48)
        SHA512.hash384(msg0[0..0], &d384e)
        SHA512.hash384(b"abc", &d384a)
        expect(d384e[0] == 0x38 && d384e[47] == 0x5b && d384a[0] == 0xcb && d384a[47] == 0xa7)
        var full = Span<u8>(stack: 300)
        for i in 0..300 { full[i] = ((i *% 37 +% 11) & 0xFF) as u8 }
        var dFull = Span<u8>(stack: 64)
        var dp2 = Span<u8>(stack: 64)
        var dp3 = Span<u8>(stack: 64)
        SHA512.hash(full, &dFull)
        SHA512.hashParts2(full[0..64], lenA: 64, full[64..300], lenB: 236, &dp2)
        SHA512.hashParts3(full[0..32], lenA: 32, full[32..160], lenB: 128, full[160..300], lenC: 140, &dp3)
        expect(ConstantTime.equalBytes(dFull, dp2) && ConstantTime.equalBytes(dFull, dp3))
    }
}
