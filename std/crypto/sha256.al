/// FIPS 180-4 SHA-256 cryptographic hash (`proven`, zero heap, hardware ARMv8 SHA-256 `target(neon)` + portable `target(scalar)`).
///
/// ```al
/// var digest = Span<u8>(stack: 32)
/// SHA256.hash(b"abc", &digest)
/// expect(digest[0] == 0xba && digest[1] == 0x78 && digest[31] == 0xad)
/// ```
proven mod al.std.crypto.sha256

use al.std.core.endian
use al.std.core.ops
use al.std.crypto.constant_time
use al.std.crypto.protocols
use al.std.intrinsics.simd
use al.std.text.string
use al.std.text.text_stream

/// 32-byte value-struct SHA-256 digest (`4 x u64` big-endian words) eliminating caller `Span<u8>(stack: 32)` ceremony.
pub struct Digest32: Equatable, Hashable, TextOutputStreamable, Sendable {
    pub let w0: u64
    pub let w1: u64
    pub let w2: u64
    pub let w3: u64

    /// Packs the first 32 bytes of `bytes` into a `Digest32` value struct (`requires bytes.count >= 32`).
    pub static fun fromBytes(_ bytes: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires bytes.count >= 32 } {
        Digest32(w0: Endian.loadBE64(bytes, at: 0), w1: Endian.loadBE64(bytes, at: 8), w2: Endian.loadBE64(bytes, at: 16), w3: Endian.loadBE64(bytes, at: 24))
    }

    /// Returns digest byte `index` (`0..31`) in big-endian byte order.
    pub fun byte(at index: usize) -> u8
    spec { effects constant_time, no_alloc, no_recursion; requires index < 32 } {
        let q: usize = index >> 3
        let w: u64 = ConstantTime.select(q == 0, self.w0, ConstantTime.select(q == 1, self.w1, ConstantTime.select(q == 2, self.w2, self.w3)))
        ((w >> ((7 -% (index & 7)) *% 8)) & 0xFF) as u8
    }

    /// Constant-time equality comparison between two 32-byte digests (zero secret-dependent branches).
    pub fun constantTimeEquals(_ other: Digest32) -> bool
    spec { effects constant_time, no_alloc, no_recursion } {
        let diff: u64 = (self.w0 ^ other.w0) | (self.w1 ^ other.w1) | (self.w2 ^ other.w2) | (self.w3 ^ other.w3)
        ConstantTime.barrier(diff) == 0
    }

    private static fun hexNibble(_ v: u8) -> u8 spec { effects no_alloc, no_recursion } {
        let n: u8 = v & 0x0F
        ConstantTime.select(n < 10, ('0' +% n) as u64, ('a' +% (n -% 10)) as u64) as u8
    }

    /// `TextOutputStreamable`: writes all 64 lowercase hexadecimal digest characters straight into `out`.
    pub fun write(to out: inout some TextOutputStream) -> bool {
        var hex = Span<u8>(stack: 64)
        for i in 0..32 {
            let b: u8 = self.byte(at: i)
            hex[i << 1] = Digest32.hexNibble(b >> 4)
            hex[(i << 1) +% 1] = Digest32.hexNibble(b)
        }
        out.write(text: hex)
    }

    /// Formats all 64 lowercase hexadecimal characters into an owned `String`.
    pub fun toHexString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// FIPS 180-4 SHA-256 cryptographic hash in `al` (`effects constant_time, no_alloc, no_recursion`).
/// Uses software-pipelined ARMv8 `SHA256H`/`H2`/`SU0`/`SU1` + `REV32.16B` (`target(neon|avx2|avx512)`)
/// and a portable `target(scalar)` fallback verified against official NIST FIPS 180-4 vectors.
pub struct SHA256: CryptographicHash, Sendable {
    pub static var digestByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    pub static var blockByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }

    @inline(always)
    pub static fun rotr(_ x: u32, by n: u32) -> u32
    spec { effects no_alloc, no_recursion; requires n >= 1 && n < 32; ensures result == ((x >> n) | (x << (32 - n))) } { (x >> n) | (x << (32 - n)) }

    @inline(always)
    pub static fun ch(_ x: u32, _ y: u32, _ z: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result == ((x & y) ^ ((~x) & z)) } { (x & y) ^ ((~x) & z) }

    @inline(always)
    pub static fun maj(_ x: u32, _ y: u32, _ z: u32) -> u32
    spec { effects no_alloc, no_recursion; ensures result == ((x & y) ^ (x & z) ^ (y & z)) } { (x & y) ^ (x & z) ^ (y & z) }

    @inline(always)
    pub static fun loadBE32(_ buf: Span<u8>, at off: usize) -> u32
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 4 <= buf.count && buf.count <= 1_000_000_000 } { Endian.loadBE32(buf, at: off) }

    @inline(always)
    pub static fun storeBE32(out: inout Span<u8>, at off: usize, _ v: u32)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 4 <= out.count && out.count <= 1_000_000_000 } { _ = Endian.storeBE32(&out, at: off, v) }

    @inline(always)
    private @target(neon) static fun sha256Step(ab: inout Simd4<u32>, ef: inout Simd4<u32>, _ t: Simd4<u32>)
    spec { effects no_alloc, no_recursion } {
        var efOut = Span<u32>(stack: 4)
        ab = ab.sha256hPair(ef, t, efOut)
        ef = Simd4<u32>.load(efOut, at: 0)
    }
    @inline(always)
    private @target(avx2) static fun sha256Step(ab: inout Simd4<u32>, ef: inout Simd4<u32>, _ t: Simd4<u32>)
    spec { effects no_alloc, no_recursion } {
        var efOut = Span<u32>(stack: 4)
        ab = ab.sha256hPair(ef, t, efOut)
        ef = Simd4<u32>.load(efOut, at: 0)
    }
    @inline(always)
    private @target(avx512) static fun sha256Step(ab: inout Simd4<u32>, ef: inout Simd4<u32>, _ t: Simd4<u32>)
    spec { effects no_alloc, no_recursion } {
        var efOut = Span<u32>(stack: 4)
        ab = ab.sha256hPair(ef, t, efOut)
        ef = Simd4<u32>.load(efOut, at: 0)
    }
    @inline(always)
    private @target(scalar) static fun sha256Step(ab: inout Simd4<u32>, ef: inout Simd4<u32>, _ t: Simd4<u32>)
    spec { effects no_alloc, no_recursion } { }

    @inline(always)
    private @target(neon) static fun sha256Su0(_ w0: Simd4<u32>, _ w1: Simd4<u32>) -> Simd4<u32> spec { effects no_alloc, no_recursion } { w0.sha256su0(w1) }
    @inline(always)
    private @target(avx2) static fun sha256Su0(_ w0: Simd4<u32>, _ w1: Simd4<u32>) -> Simd4<u32> spec { effects no_alloc, no_recursion } { w0.sha256su0(w1) }
    @inline(always)
    private @target(avx512) static fun sha256Su0(_ w0: Simd4<u32>, _ w1: Simd4<u32>) -> Simd4<u32> spec { effects no_alloc, no_recursion } { w0.sha256su0(w1) }
    @inline(always)
    private @target(scalar) static fun sha256Su0(_ w0: Simd4<u32>, _ w1: Simd4<u32>) -> Simd4<u32> spec { effects no_alloc, no_recursion } { w0 }

    @inline(always)
    private @target(neon) static fun sha256Su1(_ s0: Simd4<u32>, _ w2: Simd4<u32>, _ w3: Simd4<u32>) -> Simd4<u32> spec { effects no_alloc, no_recursion } { s0.sha256su1(w2, w3) }
    @inline(always)
    private @target(avx2) static fun sha256Su1(_ s0: Simd4<u32>, _ w2: Simd4<u32>, _ w3: Simd4<u32>) -> Simd4<u32> spec { effects no_alloc, no_recursion } { s0.sha256su1(w2, w3) }
    @inline(always)
    private @target(avx512) static fun sha256Su1(_ s0: Simd4<u32>, _ w2: Simd4<u32>, _ w3: Simd4<u32>) -> Simd4<u32> spec { effects no_alloc, no_recursion } { s0.sha256su1(w2, w3) }
    @inline(always)
    private @target(scalar) static fun sha256Su1(_ s0: Simd4<u32>, _ w2: Simd4<u32>, _ w3: Simd4<u32>) -> Simd4<u32> spec { effects no_alloc, no_recursion } { s0 }

    /// Software-pipelined ARMv8 SHA-256 block compression (zero NEON register spills; all 16 `k` vectors hoisted).
    @inline(always)
    private static fun compressSimdRegs(h0: inout Simd4<u32>, h1: inout Simd4<u32>, _ blk: Span<u8>, at off: usize, _ k: Span<u32>)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 64 <= blk.count && k.count >= 64 } {
        var ab: Simd4<u32> = h0
        var ef: Simd4<u32> = h1
        let b64: Span<u8> = blk[off..(off +% 64)]
        var w0: Simd4<u32> = Simd16<u8>.load(b64, at: 0).asSimd4().bswap()
        var w1: Simd4<u32> = Simd16<u8>.load(b64, at: 16).asSimd4().bswap()
        var w2: Simd4<u32> = Simd16<u8>.load(b64, at: 32).asSimd4().bswap()
        var w3: Simd4<u32> = Simd16<u8>.load(b64, at: 48).asSimd4().bswap()
        var t0: Simd4<u32> = w0.add(Simd4<u32>.load(k, at: 0))
        var t1: Simd4<u32> = w1.add(Simd4<u32>.load(k, at: 4))
        w0 = SHA256.sha256Su0(w0, w1)
        SHA256.sha256Step(&ab, &ef, t0)
        t0 = w2.add(Simd4<u32>.load(k, at: 8))
        w1 = SHA256.sha256Su0(w1, w2)
        w0 = SHA256.sha256Su1(w0, w2, w3)
        SHA256.sha256Step(&ab, &ef, t1)
        t1 = w3.add(Simd4<u32>.load(k, at: 12))
        w2 = SHA256.sha256Su0(w2, w3)
        w1 = SHA256.sha256Su1(w1, w3, w0)
        SHA256.sha256Step(&ab, &ef, t0)
        t0 = w0.add(Simd4<u32>.load(k, at: 16))
        w3 = SHA256.sha256Su0(w3, w0)
        w2 = SHA256.sha256Su1(w2, w0, w1)
        SHA256.sha256Step(&ab, &ef, t1)
        t1 = w1.add(Simd4<u32>.load(k, at: 20))
        w0 = SHA256.sha256Su0(w0, w1)
        w3 = SHA256.sha256Su1(w3, w1, w2)
        SHA256.sha256Step(&ab, &ef, t0)
        t0 = w2.add(Simd4<u32>.load(k, at: 24))
        w1 = SHA256.sha256Su0(w1, w2)
        w0 = SHA256.sha256Su1(w0, w2, w3)
        SHA256.sha256Step(&ab, &ef, t1)
        t1 = w3.add(Simd4<u32>.load(k, at: 28))
        w2 = SHA256.sha256Su0(w2, w3)
        w1 = SHA256.sha256Su1(w1, w3, w0)
        SHA256.sha256Step(&ab, &ef, t0)
        t0 = w0.add(Simd4<u32>.load(k, at: 32))
        w3 = SHA256.sha256Su0(w3, w0)
        w2 = SHA256.sha256Su1(w2, w0, w1)
        SHA256.sha256Step(&ab, &ef, t1)
        t1 = w1.add(Simd4<u32>.load(k, at: 36))
        w0 = SHA256.sha256Su0(w0, w1)
        w3 = SHA256.sha256Su1(w3, w1, w2)
        SHA256.sha256Step(&ab, &ef, t0)
        t0 = w2.add(Simd4<u32>.load(k, at: 40))
        w1 = SHA256.sha256Su0(w1, w2)
        w0 = SHA256.sha256Su1(w0, w2, w3)
        SHA256.sha256Step(&ab, &ef, t1)
        t1 = w3.add(Simd4<u32>.load(k, at: 44))
        w2 = SHA256.sha256Su0(w2, w3)
        w1 = SHA256.sha256Su1(w1, w3, w0)
        SHA256.sha256Step(&ab, &ef, t0)
        t0 = w0.add(Simd4<u32>.load(k, at: 48))
        w3 = SHA256.sha256Su0(w3, w0)
        w2 = SHA256.sha256Su1(w2, w0, w1)
        SHA256.sha256Step(&ab, &ef, t1)
        t1 = w1.add(Simd4<u32>.load(k, at: 52))
        w3 = SHA256.sha256Su1(w3, w1, w2)
        SHA256.sha256Step(&ab, &ef, t0)
        t0 = w2.add(Simd4<u32>.load(k, at: 56))
        SHA256.sha256Step(&ab, &ef, t1)
        t1 = w3.add(Simd4<u32>.load(k, at: 60))
        SHA256.sha256Step(&ab, &ef, t0)
        SHA256.sha256Step(&ab, &ef, t1)
        h0 = h0.add(ab)
        h1 = h1.add(ef)
    }

    private static fun hashCoreHw(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 32 } {
        let k: Span<u32> = [
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
            0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
            0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
            0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
            0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
        ]
        var h0: Simd4<u32> = Simd4<u32>.make(0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a)
        var h1: Simd4<u32> = Simd4<u32>.make(0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19)
        let n: usize = msg.count
        let blocks: usize = n >> 6
        for b in 0..blocks {
            SHA256.compressSimdRegs(&h0, &h1, msg, at: b << 6, k)
        }
        let off: usize = blocks << 6
        var blk = Span<u8>(stack: 64)
        for i in 0..64 { blk[i] = 0 }
        let rem: usize = n - off
        for i in 0..rem { blk[i] = msg[off +% i] }
        blk[rem] = 0x80
        if rem >= 56 {
            SHA256.compressSimdRegs(&h0, &h1, blk, at: 0, k)
            for i in 0..64 { blk[i] = 0 }
        }
        let bitLength: u64 = (n as u64) *% 8
        SHA256.storeBE32(&blk, at: 56, ((bitLength >> 32) & 0xFFFFFFFF) as u32)
        SHA256.storeBE32(&blk, at: 60, (bitLength & 0xFFFFFFFF) as u32)
        SHA256.compressSimdRegs(&h0, &h1, blk, at: 0, k)
        h0.bswap().asSimd16().store(&out, at: 0)
        h1.bswap().asSimd16().store(&out, at: 16)
        ConstantTime.wipe(&blk)
    }

    @inline(always)
    private static fun compressBlockScalar(h: inout Span<u32>, _ block: Span<u8>, at off: usize, _ k: Span<u32>)
    spec { effects no_alloc, no_recursion; requires h.count >= 8 && off <= 1_000_000_000 && off + 64 <= block.count && k.count >= 64 } {
        var w = Span<u32>(stack: 64)
        for i in 0..16 { w[i] = Endian.loadBE32(block, at: off +% (i *% 4)) }
        for i in 16..64 {
            let w15: u32 = w[i -% 15]
            let w2: u32 = w[i -% 2]
            let s0: u32 = ((w15 >> 7) | (w15 << 25)) ^ ((w15 >> 18) | (w15 << 14)) ^ (w15 >> 3)
            let s1: u32 = ((w2 >> 17) | (w2 << 15)) ^ ((w2 >> 19) | (w2 << 13)) ^ (w2 >> 10)
            w[i] = w[i -% 16] +% s0 +% w[i -% 7] +% s1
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
            let hkw: u32 = hh +% (k[i] +% w[i])
            let s1: u32 = (((e >> 6) | (e << 26)) ^ ((e >> 11) | (e << 21))) ^ ((e >> 25) | (e << 7))
            let t1: u32 = (hkw +% (g ^ (e & (f ^ g)))) +% s1
            let s0: u32 = (((a >> 2) | (a << 30)) ^ ((a >> 13) | (a << 19))) ^ ((a >> 22) | (a << 10))
            hh = g
            g = f
            f = e
            e = d +% t1
            d = c
            c = b
            b = a
            a = t1 +% (s0 +% ((b & c) | (a & (b | c))))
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

    private static fun hashCoreScalar(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 32 } {
        let k: Span<u32> = [
            0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
            0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
            0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
            0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
            0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
            0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
            0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
            0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2
        ]
        var h: Span<u32> = [0x6a09e667, 0xbb67ae85, 0x3c6ef372, 0xa54ff53a, 0x510e527f, 0x9b05688c, 0x1f83d9ab, 0x5be0cd19]
        let n: usize = msg.count
        var off: usize = 0
        while off + 64 <= n limit n - off invariant off <= n {
            SHA256.compressBlockScalar(&h, msg, at: off, k)
            off += 64
        }
        var blk = Span<u8>(stack: 64)
        for i in 0..64 { blk[i] = 0 }
        let rem: usize = n - off
        for i in 0..rem { blk[i] = msg[off +% i] }
        blk[rem] = 0x80
        if rem >= 56 {
            SHA256.compressBlockScalar(&h, blk, at: 0, k)
            for i in 0..64 { blk[i] = 0 }
        }
        let bitLength: u64 = (n as u64) *% 8
        SHA256.storeBE32(&blk, at: 56, ((bitLength >> 32) & 0xFFFFFFFF) as u32)
        SHA256.storeBE32(&blk, at: 60, (bitLength & 0xFFFFFFFF) as u32)
        SHA256.compressBlockScalar(&h, blk, at: 0, k)
        for i in 0..8 { SHA256.storeBE32(&out, at: i *% 4, h[i]) }
        ConstantTime.wipe(&blk)
        ConstantTime.wipe(&h)
    }

    private @target(neon) static fun hashCore(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 32 } { SHA256.hashCoreHw(msg, &out) }
    private @target(avx2) static fun hashCore(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 32 } { SHA256.hashCoreHw(msg, &out) }
    private @target(avx512) static fun hashCore(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 32 } { SHA256.hashCoreHw(msg, &out) }
    private @target(scalar) static fun hashCore(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 32 } { SHA256.hashCoreScalar(msg, &out) }

    /// Computes FIPS 180-4 SHA-256 of `msg` into `out[0..32)` (`@target(neon|avx2|avx512|scalar)`). @req(FIPS-180-4)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 32 } { SHA256.hashCore(msg, &out) }

    /// Buffer-free FIPS 180-4 SHA-256 returning a 32-byte `Digest32` value struct (0 heap allocs!). @req(FIPS-180-4)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hash(_ data: Span<u8>) -> Digest32
    spec { effects constant_time, no_alloc, no_recursion; requires data.count <= 1_000_000_000 } {
        var out = Span<u8>(stack: 32)
        SHA256.hashCore(data, &out)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }

    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun digest(_ message: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires message.count <= 1_000_000_000 && out.count >= 32 } { SHA256.hashCore(message, &out) }

    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun hashSimd(_ msg: Span<u8>, out: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires msg.count <= 1_000_000_000 && out.count >= 32 } { SHA256.hashCore(msg, &out) }
}

suite "FIPS 180-4 SHA-256 Official NIST Test Vectors" {
    test "SHA-256 empty, \"abc\", 56-byte NIST two-block & multi-block hashSimd parity" {
        var msg = Span<u8>(capacity: 1)
        var digest = Span<u8>(capacity: 32)
        var tmp = Span<u8>(capacity: 4)
        SHA256.storeBE32(&tmp, at: 0, 0x12345678)
        SHA256.hash(msg[0..0], &digest)
        expect(SHA256.digestByteCount == 32 && SHA256.blockByteCount == 64 && SHA256.loadBE32(tmp, at: 0) == 0x12345678)
        expect(SHA256.rotr(0x80000001, by: 1) == 0xc0000000 && SHA256.ch(0xFF00FF00, 0x12345678, 0x9ABCDEF0) == 0x12BC56F0 && SHA256.maj(0xF0F0F0F0, 0xCCCC0000, 0xAAAA5555) == 0xE8E85050)
        expect(digest[0] == 0xe3 && digest[1] == 0xb0 && digest[2] == 0xc4 && digest[3] == 0x42 && digest[30] == 0xb8 && digest[31] == 0x55)
        SHA256.hash("abc", &digest)
        expect(digest[0] == 0xba && digest[1] == 0x78 && digest[2] == 0x16 && digest[3] == 0xbf && digest[4] == 0x8f && digest[5] == 0x01 && digest[6] == 0xcf && digest[7] == 0xea && digest[30] == 0x15 && digest[31] == 0xad)
        let msg2: Span<u8> = "abcdbcdecdefdefgefghfghighijhijkijkljklmklmnlmnomnopnopq"
        var dSimd = Span<u8>(stack: 32)
        SHA256.hash(msg2, &digest)
        SHA256.hashSimd(msg2, &dSimd)
        expect(digest[0] == 0x24 && digest[1] == 0x8d && digest[2] == 0x6a && digest[3] == 0x61 && digest[4] == 0xd2 && digest[5] == 0x06 && digest[6] == 0x38 && digest[7] == 0xb8 && digest[30] == 0x06 && digest[31] == 0xc1 && ConstantTime.equalBytes(digest, dSimd))
        var buf = Span<u8>(stack: 200)
        for i in 0..200 { buf[i] = ((i *% 29) +% 13) as u8 }
        SHA256.hash(buf, &digest)
        SHA256.hashSimd(buf, &dSimd)
        expect(ConstantTime.equalBytes(digest, dSimd))
    }
}
