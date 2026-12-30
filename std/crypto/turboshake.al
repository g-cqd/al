/// RFC 9861 `TurboSHAKE128`, `TurboSHAKE256`, `KT256` (KangarooTwelve-256), and `HopMAC256`
/// (`proven`, zero heap, hardware `FEAT_SHA3` `eor3`/`rax1`/`bcax` 12-round `Keccak-p[1600, 12]`, PQ Level 5).
///
/// ```al
/// var out = Span<u8>(stack: 64)
/// var empty = Span<u8>(stack: 1)
/// KT256.digest(empty[0..0], &out)
/// expect(out[0] == 0xB2 && out[1] == 0x3D && out[63] == 0xA9)
/// ```
proven mod al.std.crypto.turboshake

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.protocols
use al.std.crypto.sha256
use al.std.crypto.sha512
use al.std.intrinsics.simd

/// 12-round `Keccak-p[1600, 12]` permutation (hardware `FEAT_SHA3` `eor3`/`rax1`/`bcax`) and sponge primitives (RFC 9861 §2.2).
pub struct KeccakP12: Sendable {
    @inline(always) private static fun rotl(_ x: u64, _ n: u64) -> u64 spec { effects no_alloc, no_recursion; requires n >= 1 && n < 64 } { (x << n) | (x >> (64 - n)) }
    @inline(always) private @target(neon) static fun eor3Vec(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64> spec { effects no_alloc, no_recursion } { a.eor3(b, c) }
    @inline(always) private @target(scalar) static fun eor3Vec(_ a: Simd2<u64>, _ b: Simd2<u64>, _ c: Simd2<u64>) -> Simd2<u64> spec { effects no_alloc, no_recursion } { a.xor(b).xor(c) }

    @inline(always)
    private static fun chiStoreRow(out: inout Span<u64>, at base: usize, _ b0: u64, _ b1: u64, _ b2: u64, _ b3: u64, _ b4: u64)
    spec { effects no_alloc, no_recursion; requires base + 5 <= out.count } {
        Simd2<u64>.make(b0, b1).bcax(Simd2<u64>.make(b2, b3), Simd2<u64>.make(b1, b2)).store(&out, at: base)
        Simd2<u64>.make(b2, b3).bcax(Simd2<u64>.make(b4, b0), Simd2<u64>.make(b3, b4)).store(&out, at: base +% 2)
        out[base +% 4] = b4 ^ ((~b0) & b1)
    }

    @inline(always)
    private static fun thetaD(_ a: Span<u64>, d: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && d.count >= 5 } {
        let c01: Simd2<u64> = KeccakP12.eor3Vec(KeccakP12.eor3Vec(Simd2<u64>.load(a, at: 0), Simd2<u64>.load(a, at: 5), Simd2<u64>.load(a, at: 10)), Simd2<u64>.load(a, at: 15), Simd2<u64>.load(a, at: 20))
        let c23: Simd2<u64> = KeccakP12.eor3Vec(KeccakP12.eor3Vec(Simd2<u64>.load(a, at: 2), Simd2<u64>.load(a, at: 7), Simd2<u64>.load(a, at: 12)), Simd2<u64>.load(a, at: 17), Simd2<u64>.load(a, at: 22))
        let c0: u64 = c01.lane(0)
        let c1: u64 = c01.lane(1)
        let c2: u64 = c23.lane(0)
        let c3: u64 = c23.lane(1)
        let c4: u64 = a[4] ^ a[9] ^ a[14] ^ a[19] ^ a[24]
        Simd2<u64>.make(c4, c0).rax1(Simd2<u64>.make(c1, c2)).store(&d, at: 0)
        Simd2<u64>.make(c1, c2).rax1(Simd2<u64>.make(c3, c4)).store(&d, at: 2)
        d[4] = c3 ^ ((c0 << 1) | (c0 >> 63))
    }

    @inline(always)
    private static fun roundRows012(_ a: Span<u64>, _ d: Span<u64>, out: inout Span<u64>, rc: u64)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && d.count >= 5 && out.count >= 25 } {
        KeccakP12.chiStoreRow(&out, at: 0, a[0] ^ d[0], KeccakP12.rotl(a[6] ^ d[1], 44), KeccakP12.rotl(a[12] ^ d[2], 43), KeccakP12.rotl(a[18] ^ d[3], 21), KeccakP12.rotl(a[24] ^ d[4], 14))
        out[0] = out[0] ^ rc
        KeccakP12.chiStoreRow(&out, at: 5, KeccakP12.rotl(a[3] ^ d[3], 28), KeccakP12.rotl(a[9] ^ d[4], 20), KeccakP12.rotl(a[10] ^ d[0], 3), KeccakP12.rotl(a[16] ^ d[1], 45), KeccakP12.rotl(a[22] ^ d[2], 61))
        KeccakP12.chiStoreRow(&out, at: 10, KeccakP12.rotl(a[1] ^ d[1], 1), KeccakP12.rotl(a[7] ^ d[2], 6), KeccakP12.rotl(a[13] ^ d[3], 25), KeccakP12.rotl(a[19] ^ d[4], 8), KeccakP12.rotl(a[20] ^ d[0], 18))
    }

    @inline(always)
    private static fun roundRows34(_ a: Span<u64>, _ d: Span<u64>, out: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && d.count >= 5 && out.count >= 25 } {
        KeccakP12.chiStoreRow(&out, at: 15, KeccakP12.rotl(a[4] ^ d[4], 27), KeccakP12.rotl(a[5] ^ d[0], 36), KeccakP12.rotl(a[11] ^ d[1], 10), KeccakP12.rotl(a[17] ^ d[2], 15), KeccakP12.rotl(a[23] ^ d[3], 56))
        KeccakP12.chiStoreRow(&out, at: 20, KeccakP12.rotl(a[2] ^ d[2], 62), KeccakP12.rotl(a[8] ^ d[3], 55), KeccakP12.rotl(a[14] ^ d[4], 39), KeccakP12.rotl(a[15] ^ d[0], 41), KeccakP12.rotl(a[21] ^ d[1], 2))
    }

    /// Applies 12-round `Keccak-p[1600, 12]` in place (rounds 12..23 of FIPS 202, RFC 9861 Appendix A.1).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun permute(a: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 } {
        var b = Span<u64>(stack: 25)
        var d = Span<u64>(stack: 5)
        let rcs12: Span<u64> = [
            0x000000008000808b, 0x800000000000008b, 0x8000000000008089, 0x8000000000008003,
            0x8000000000008002, 0x8000000000000080, 0x000000000000800a, 0x800000008000000a,
            0x8000000080008081, 0x8000000000008080, 0x0000000080000001, 0x8000000080008008
        ]
        for r in 0..6 {
            KeccakP12.thetaD(a, &d)
            KeccakP12.roundRows012(a, d, &b, rc: rcs12[r * 2])
            KeccakP12.roundRows34(a, d, &b)
            KeccakP12.thetaD(b, &d)
            KeccakP12.roundRows012(b, d, &a, rc: rcs12[r * 2 + 1])
            KeccakP12.roundRows34(b, d, &a)
        }
        ConstantTime.wipe(&b)
        ConstantTime.wipe(&d)
    }

    /// XORs one byte into little-endian lane `pos / 8`.
    pub static fun xorByte(a: inout Span<u64>, at pos: usize, _ byte: u8)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && pos < 200 } {
        a[pos >> 3] = a[pos >> 3] ^ ((byte as u64) << (((pos & 7) << 3) as u64))
    }

    /// Reads byte `pos` from little-endian state `a[0..25]`.
    pub static fun stateByte(_ a: Span<u64>, at pos: usize) -> u8
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && pos < 200 } {
        ((a[pos >> 3] >> (((pos & 7) << 3) as u64)) & 0xFF) as u8
    }

    /// Streaming absorb into 12-round `Keccak-p[1600, 12]` sponge with rate `rate` (`136` or `168`).
    pub static fun absorbRate(a: inout Span<u64>, pos: inout usize, _ data: Span<u8>, rate: usize)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && (rate == 136 || rate == 168) && pos < rate && data.count <= 1_000_000_000; ensures pos < rate } {
        var i: usize = 0
        let count: usize = data.count
        let words: usize = rate >> 3
        if pos == 0 { while i + rate <= count limit count - i invariant i <= count && pos < rate {
                for w in 0..words { a[w] = a[w] ^ Endian.loadLE64(data, at: i + w * 8) }
                KeccakP12.permute(&a)
                i += rate } }
        while i < count limit count - i invariant i <= count && pos < rate {
            KeccakP12.xorByte(&a, at: pos, data[i])
            pos += 1
            if pos >= rate { KeccakP12.permute(&a)
                pos = 0 }
            i += 1 }
    }

    /// Streaming absorb into 12-round `TurboSHAKE256` sponge (`rate = 136`, `capacity = 64`).
    pub static fun absorb(a: inout Span<u64>, pos: inout usize, _ data: Span<u8>)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && pos < 136 && data.count <= 1_000_000_000; ensures pos < 136 } {
        KeccakP12.absorbRate(&a, &pos, data, rate: 136)
    }

    /// Finalizes `Keccak-p[1600, 12]` sponge with `domain` in `[0x01, 0x7F]` at `rate` (`136` or `168`).
    pub static fun finalizeRate(a: inout Span<u64>, pos: usize, domain: u8, rate: usize)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && (rate == 136 || rate == 168) && pos < rate && domain >= 1 && domain <= 0x7F } {
        KeccakP12.xorByte(&a, at: pos, domain)
        KeccakP12.xorByte(&a, at: rate - 1, 0x80)
        KeccakP12.permute(&a)
    }

    /// Finalizes `TurboSHAKE256` with domain byte `domain` in `[0x01, 0x7F]` (`pad10*1` at rate 136).
    pub static fun finalize(a: inout Span<u64>, pos: usize, domain: u8)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && pos < 136 && domain >= 1 && domain <= 0x7F } {
        KeccakP12.finalizeRate(&a, pos: pos, domain: domain, rate: 136)
    }

    /// Squeezes `out.count` bytes from finalized `Keccak-p[1600, 12]` state `a` at `rate` (`136` or `168`).
    pub static fun squeezeRate(a: inout Span<u64>, out: inout Span<u8>, rate: usize)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && (rate == 136 || rate == 168) && out.count <= 1_000_000_000 } {
        var o: usize = 0
        var spos: usize = 0
        let total: usize = out.count
        while o < total limit total - o invariant o <= total && spos <= rate {
            if spos >= rate { KeccakP12.permute(&a)
                spos = 0 }
            let take: usize = (total - o) < (rate - spos) ? (total - o) : (rate - spos)
            for j in 0..take { out[o + j] = KeccakP12.stateByte(a, at: spos + j) }
            spos += take
            o += take }
    }

    /// Squeezes `out.count` bytes from finalized `TurboSHAKE256` state `a` (`rate = 136`).
    pub static fun squeeze(a: inout Span<u64>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires a.count >= 25 && out.count <= 1_000_000_000 } {
        KeccakP12.squeezeRate(&a, &out, rate: 136)
    }

    /// RFC 9861 §3.3 `length_encode(x)`: minimal big-endian bytes of `x` followed by byte-count byte.
    pub static fun lengthEncode(_ x0: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires out.count >= 9; ensures result >= 1 && result <= 9 } {
        var rev = Span<u8>(stack: 8)
        var x: usize = x0
        var n: usize = 0
        while x > 0 && n < 8 limit 8 - n invariant n <= 8 {
            rev[n] = (x & 0xFF) as u8
            x = x >> 8
            n += 1
        }
        for i in 0..n { out[i] = rev[n - 1 - i] }
        out[n] = n as u8
        n + 1
    }
}

/// RFC 9861 §2.2 `TurboSHAKE256` (`Keccak-p[1600, 12]`, `rate = 136`, `capacity = 64` — NIST PQ Level 5).
pub struct TurboSHAKE256: CryptographicHash, Sendable {
    /// Default digest length (`64` bytes / 512 bits).
    pub static var digestByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    /// Sponge rate / block length (`136` bytes).
    pub static var blockByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 136 } { 136 }

    /// RFC 9861 §2.2 `TurboSHAKE256(message, domain, out.count)` with explicit domain byte `domain` in `0x01..0x7F`.
    pub static fun hash(_ message: Span<u8>, domain: u8, out: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires domain >= 1 && domain <= 0x7F && message.count <= 1_000_000_000 && out.count <= 1_000_000_000
    } {
        var a = Span<u64>(stack: 25)
        for i in 0..25 { a[i] = 0 }
        var pos: usize = 0
        KeccakP12.absorb(&a, &pos, message)
        KeccakP12.finalize(&a, pos: pos, domain: domain)
        KeccakP12.squeeze(&a, &out)
        ConstantTime.wipe(&a)
    }

    /// `CryptographicHash.digest`: default-domain (`0x1F`) `TurboSHAKE256(message, 0x1F, out.count)`.
    pub static fun digest(_ message: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires message.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        TurboSHAKE256.hash(message, domain: 0x1F, &out)
    }

    /// Injective length-prefixed PQ Level 5 key derivation (`TurboSHAKE256`, `D = 0x1F`) under hardware `PSTATE.DIT`.
    pub static fun deriveKey(_ secret: Span<u8>, context: Span<u8>, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires secret.count >= 16 && secret.count <= 1_000_000_000
        requires context.count <= 1_000_000_000 && out.count >= 16 && out.count <= 1_000_000_000
    } {
        ConstantTime.specBarrier()
        var a = Span<u64>(stack: 25)
        var lenBuf = Span<u8>(stack: 8)
        for i in 0..25 { a[i] = 0 }
        var pos: usize = 0
        let _e0: usize = Endian.storeLE64(&lenBuf, at: 0, secret.count as u64)
        KeccakP12.absorb(&a, &pos, lenBuf)
        KeccakP12.absorb(&a, &pos, secret)
        let _e1: usize = Endian.storeLE64(&lenBuf, at: 0, context.count as u64)
        KeccakP12.absorb(&a, &pos, lenBuf)
        KeccakP12.absorb(&a, &pos, context)
        KeccakP12.finalize(&a, pos: pos, domain: 0x1F)
        KeccakP12.squeeze(&a, &out)
        ConstantTime.wipe(&a)
        ConstantTime.wipe(&lenBuf)
    }

    /// Buffer-free `TurboSHAKE256` returning a 64-byte `Digest64` value struct (wipes internal stack buffer).
    pub static fun hash64(_ message: Span<u8>, domain: u8 = 0x1F) -> Digest64
    spec { effects no_alloc, no_recursion; requires domain >= 1 && domain <= 0x7F && message.count <= 1_000_000_000 } {
        var buf = Span<u8>(stack: 64)
        TurboSHAKE256.hash(message, domain: domain, &buf)
        let d: Digest64 = Digest64.fromBytes(buf)
        ConstantTime.wipe(&buf)
        d
    }
}

/// RFC 9861 §2.2 `TurboSHAKE128` (`Keccak-p[1600, 12]`, `rate = 168`, `capacity = 32` — 128-bit security).
pub struct TurboShake128: CryptographicHash, Sendable {
    /// Default digest length (`32` bytes / 256 bits).
    pub static var digestByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Sponge rate / block length (`168` bytes).
    pub static var blockByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 168 } { 168 }

    /// RFC 9861 §2.2 `TurboSHAKE128(message, domain, out.count)` with domain byte `domain` in `0x01..0x7F`.
    pub static fun hash(_ message: Span<u8>, domain: u8, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires domain >= 1 && domain <= 0x7F && message.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        var a = Span<u64>(stack: 25)
        for i in 0..25 { a[i] = 0 }
        var pos: usize = 0
        KeccakP12.absorbRate(&a, &pos, message, rate: 168)
        KeccakP12.finalizeRate(&a, pos: pos, domain: domain, rate: 168)
        KeccakP12.squeezeRate(&a, &out, rate: 168)
        ConstantTime.wipe(&a)
    }

    /// `CryptographicHash.digest`: default-domain (`0x1F`) `TurboSHAKE128(message, 0x1F, out.count)`.
    pub static fun digest(_ message: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires message.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        TurboShake128.hash(message, domain: 0x1F, &out)
    }

    /// Buffer-free `TurboSHAKE128` returning a 32-byte `Digest32` value struct (wipes internal stack buffer).
    pub static fun hash32(_ msg: Span<u8>, domain: u8 = 0x1F) -> Digest32
    spec { effects no_alloc, no_recursion; requires domain >= 1 && domain <= 0x7F && msg.count <= 1_000_000_000 } {
        var buf = Span<u8>(stack: 32)
        TurboShake128.hash(msg, domain: domain, &buf)
        let d: Digest32 = Digest32.fromBytes(buf)
        ConstantTime.wipe(&buf)
        d
    }
}

/// Camel-case `TurboShake256` facade delegating directly to `TurboSHAKE256` (includes buffer-free `hash64`).
pub struct TurboShake256: Sendable {
    @inline(always) pub static fun hash(_ message: Span<u8>, domain: u8, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires domain >= 1 && domain <= 0x7F && message.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        TurboSHAKE256.hash(message, domain: domain, &out)
    }
    @inline(always) pub static fun digest(_ message: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires message.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        TurboSHAKE256.digest(message, &out)
    }
    @inline(always) pub static fun hash64(_ msg: Span<u8>, domain: u8 = 0x1F) -> Digest64
    spec { effects no_alloc, no_recursion; requires domain >= 1 && domain <= 0x7F && msg.count <= 1_000_000_000 } {
        TurboSHAKE256.hash64(msg, domain: domain)
    }
}

/// RFC 9861 §3.4 `KT256` (KangarooTwelve-256) Sakura tree-hashing XOF over `TurboSHAKE256` (`8,192 B` leaves, zero heap).
pub struct KT256: ExtendableOutputHash, Sendable {
    /// Default PQ Level 5 digest length (`64` bytes / 512 bits).
    pub static var digestByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }
    /// Sponge rate / block length (`136` bytes).
    pub static var blockByteCount: usize spec { effects no_alloc, no_recursion; ensures result == 136 } { 136 }

    private static fun flushLeaf(
        root: inout Span<u64>, rpos: inout usize, leaf: inout Span<u64>, lpos: inout usize
    )
    spec {
        effects no_alloc, no_recursion
        requires root.count >= 25 && rpos < 136 && leaf.count >= 25 && lpos < 136
        ensures rpos < 136 && lpos == 0
    } {
        var cv = Span<u8>(stack: 64)
        KeccakP12.finalize(&leaf, pos: lpos, domain: 0x0B)
        KeccakP12.squeeze(&leaf, &cv)
        KeccakP12.absorb(&root, &rpos, cv)
        for i in 0..25 { leaf[i] = 0 }
        lpos = 0
        ConstantTime.wipe(&cv)
    }

    private static fun feedSegment(
        root: inout Span<u64>, leaf: inout Span<u64>,
        pos: inout Span<usize>, meta: inout Span<usize>, _ seg: Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires root.count >= 25 && leaf.count >= 25 && pos.count >= 2 && meta.count >= 3
        requires pos[0] < 136 && pos[1] < 136 && meta[0] <= 8192 && meta[1] < 8192 && seg.count <= 1_000_000_000
        ensures pos[0] < 136 && pos[1] < 136 && meta[0] <= 8192 && meta[1] < 8192
    } {
        var rpos: usize = pos[0]
        var lpos: usize = pos[1]
        var i: usize = 0
        let n: usize = seg.count
        let hopPad: Span<u8> = [0x03, 0, 0, 0, 0, 0, 0, 0]
        while i < n limit n - i invariant i <= n && rpos < 136 && lpos < 136 && meta[0] <= 8192 && meta[1] < 8192 {
            if meta[0] < 8192 {
                let take: usize = (n - i) < (8192 - meta[0]) ? (n - i) : (8192 - meta[0])
                KeccakP12.absorb(&root, &rpos, seg[i..i + take])
                meta[0] = meta[0] + take
                i += take
                if meta[0] == 8192 { KeccakP12.absorb(&root, &rpos, hopPad) }
            } else {
                let take: usize = (n - i) < (8192 - meta[1]) ? (n - i) : (8192 - meta[1])
                KeccakP12.absorb(&leaf, &lpos, seg[i..i + take])
                meta[1] = meta[1] + take
                i += take
                if meta[1] == 8192 { KT256.flushLeaf(&root, &rpos, &leaf, &lpos)
                    meta[1] = 0
                    meta[2] = meta[2] +% 1 }
            }
        }
        pos[0] = rpos
        pos[1] = lpos
    }

    private static fun hashTree(_ msg: Span<u8>, _ custom: Span<u8>, _ lenEnc: Span<u8>, out: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires msg.count <= 1_000_000_000 && custom.count <= 1_000_000_000 && lenEnc.count <= 9
        requires out.count <= 1_000_000_000
    } {
        var root = Span<u64>(stack: 25)
        var leaf = Span<u64>(stack: 25)
        var pos = Span<usize>(stack: 2)
        var meta = Span<usize>(stack: 3)
        for i in 0..25 { root[i] = 0
            leaf[i] = 0 }
        pos[0] = 0
        pos[1] = 0
        for i in 0..3 { meta[i] = 0 }
        KT256.feedSegment(&root, &leaf, &pos, &meta, msg)
        KT256.feedSegment(&root, &leaf, &pos, &meta, custom)
        KT256.feedSegment(&root, &leaf, &pos, &meta, lenEnc)
        var rpos: usize = pos[0]
        var lpos: usize = pos[1]
        if meta[1] > 0 { KT256.flushLeaf(&root, &rpos, &leaf, &lpos)
            meta[2] = meta[2] +% 1 }
        var nbEnc = Span<u8>(stack: 9)
        let nbLen: usize = KeccakP12.lengthEncode(meta[2], &nbEnc)
        KeccakP12.absorb(&root, &rpos, nbEnc[0..nbLen])
        let trailer: Span<u8> = [0xFF, 0xFF]
        KeccakP12.absorb(&root, &rpos, trailer)
        KeccakP12.finalize(&root, pos: rpos, domain: 0x06)
        KeccakP12.squeeze(&root, &out)
        ConstantTime.wipe(&root)
        ConstantTime.wipe(&leaf)
    }

    /// `ExtendableOutputHash.xof`: RFC 9861 §3.4 `KT256(message, custom, out.count)`.
    pub static fun xof(_ message: Span<u8>, custom: Span<u8>, out: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires message.count <= 1_000_000_000 && custom.count <= 1_000_000_000 && out.count <= 1_000_000_000
    } {
        var lenEnc = Span<u8>(stack: 9)
        let leN: usize = KeccakP12.lengthEncode(custom.count, &lenEnc)
        if message.count + custom.count + leN <= 8192 {
            var a = Span<u64>(stack: 25)
            for i in 0..25 { a[i] = 0 }
            var pos: usize = 0
            KeccakP12.absorb(&a, &pos, message)
            KeccakP12.absorb(&a, &pos, custom)
            KeccakP12.absorb(&a, &pos, lenEnc[0..leN])
            KeccakP12.finalize(&a, pos: pos, domain: 0x07)
            KeccakP12.squeeze(&a, &out)
            ConstantTime.wipe(&a)
        } else {
            KT256.hashTree(message, custom, lenEnc[0..leN], &out)
        }
    }

    /// `CryptographicHash.digest`: `KT256(message, custom: empty, out.count)`.
    pub static fun digest(_ message: Span<u8>, out: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires message.count <= 1_000_000_000 && out.count <= 1_000_000_000 } {
        var empty = Span<u8>(stack: 1)
        KT256.xof(message, custom: empty[0..0], &out)
    }
}

/// RFC 9861 §4 `HopMAC256(key, message, custom, out.count) = KT256(key, KT256(message, custom, 64), out.count)`.
pub struct HopMAC256: MessageAuthenticator, Sendable {
    /// Recommended key length (`32` bytes / 256 bits).
    pub static var keyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Default PQ Level 5 tag length (`64` bytes / 512 bits).
    pub static var tagBytes: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }

    /// Computes `HopMAC256` with keyless inner `KT256` and `PSTATE.DIT`-protected outer keyed `KT256`.
    pub static fun mac(_ key: Span<u8>, _ message: Span<u8>, custom: Span<u8>, out: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key.count >= 16 && key.count <= 1_000_000_000
        requires message.count <= 1_000_000_000 && custom.count <= 1_000_000_000
        requires out.count >= 32 && out.count <= 1_000_000_000
    } {
        ConstantTime.specBarrier()
        var inner = Span<u8>(stack: 64)
        KT256.xof(message, custom: custom, &inner)
        KT256.xof(key, custom: inner, &out)
        ConstantTime.wipe(&inner)
    }
}

suite "RFC 9861 TurboSHAKE256, KT256 & HopMAC256 (turboshake)" {
    test "TurboSHAKE256 & KT256 match official RFC 9861 section 5 test vectors" {
        var out = Span<u8>(stack: 64)
        var empty = Span<u8>(stack: 1)
        let ff3: Span<u8> = [0xFF, 0xFF, 0xFF]
        TurboSHAKE256.hash(ff3, domain: 0x01, &out)
        expect(out[0] == 0xD2 && out[1] == 0x1C && out[31] == 0x33 && out[63] == 0x24)
        TurboSHAKE256.hash(ff3, domain: 0x7F, &out)
        expect(out[0] == 0xAB && out[1] == 0xE5 && out[62] == 0x87 && out[63] == 0x76)

        KT256.digest(empty[0..0], &out)
        expect(out[0] == 0xB2 && out[1] == 0x3D && out[31] == 0x04 && out[63] == 0xA9)

        var p17 = Span<u8>(stack: 17)
        for i in 0..17 { p17[i] = i as u8 }
        KT256.digest(p17, &out)
        expect(out[0] == 0x1B && out[1] == 0xA3 && out[31] == 0x3E && out[63] == 0x7B)
    }

    test "KT256 multi-chunk boundary (8191 vs 8192 bytes) and HopMAC256 domain separation" {
        var msg = Span<u8>(stack: 8192)
        for i in 0..8192 { msg[i] = (i % 251) as u8 }
        var out = Span<u8>(stack: 64)
        KT256.digest(msg[0..8191], &out)
        expect(out[0] == 0x30 && out[1] == 0x81 && out[62] == 0x5B && out[63] == 0x20)
        KT256.digest(msg, &out)
        expect(out[0] == 0xC6 && out[1] == 0xEE && out[62] == 0x41 && out[63] == 0xFA)

        var key = Span<u8>(stack: 32)
        for i in 0..32 { key[i] = (i + 1) as u8 }
        var m1 = Span<u8>(stack: 32)
        var m2 = Span<u8>(stack: 32)
        HopMAC256.mac(key, b"payload", custom: b"ctx-a", &m1)
        HopMAC256.mac(key, b"payload", custom: b"ctx-b", &m2)
        expect(!ConstantTime.equalBytes(m1, m2))
    }
}
