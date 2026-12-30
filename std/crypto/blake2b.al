/// `al` RFC 7693 BLAKE2b cryptographic hash function (`Blake2b.hash`) verified against official RFC test vectors.
///
/// ```al
/// var digest = Span<u8>(stack: 64)
/// Blake2b.hash(b"abc", &digest, digestLength: 64)
/// expect(digest[0] == 0xba && digest[1] == 0x80 && digest[63] == 0x23)
/// ```
proven mod al.std.crypto.blake2b

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.protocols
use al.std.crypto.sha512
use al.std.intrinsics.simd

/// RFC 7693 BLAKE2b cryptographic hash (1–64 byte digests) written in `al`.
/// Uses SWAR nibble-packed `sigma` message schedule (zero table memory traffic).
pub struct Blake2b: CryptographicHash, Sendable {
    /// Default BLAKE2b-512 digest length (`64` bytes).
    pub static var digestByteCount: usize spec {
        effects no_alloc, no_recursion
        ensures result == 64
    } { 64 }

    /// BLAKE2b compression block length (`128` bytes).
    pub static var blockByteCount: usize spec {
        effects no_alloc, no_recursion
        ensures result == 128
    } { 128 }
    private static fun iv(_ i: usize) -> u64 {
        switch i {
            case 0 { 0x6a09e667f3bcc908 }
            case 1 { 0xbb67ae8584caa73b }
            case 2 { 0x3c6ef372fe94f82b }
            case 3 { 0xa54ff53a5f1d36f1 }
            case 4 { 0x510e527fade682d1 }
            case 5 { 0x9b05688c2b3e6c1f }
            case 6 { 0x1f83d9abfb41bd6b }
            default { 0x5be0cd19137e2179 }
        }
    }

    private static fun sigmaRow(_ round: usize) -> u64 {
        switch round % 10 {
            case 0 { 0xFEDCBA9876543210 }
            case 1 { 0x357B20C16DF984AE }
            case 2 { 0x491763EADF250C8B }
            case 3 { 0x8F04A562EBCD1397 }
            case 4 { 0xD386CB1EFA427509 }
            case 5 { 0x91EF57D438B0A6C2 }
            case 6 { 0xB8293670A4DEF15C }
            case 7 { 0xA2684F05931CE7BD }
            case 8 { 0x5A417D2C803B9EF6 }
            default { 0x0DC3E9BF5167482A }
        }
    }

    private static fun rotr64(_ x: u64, _ n: u64) -> u64
    spec {
        requires n >= 1 && n < 64
    } {
        (x >> n) | (x << (64 - n))
    }

    private static fun mixQuarter(v: inout Span<u64>, a: usize, b: usize, c: usize, d: usize, x: u64, y: u64)
    spec { effects no_alloc, no_recursion; requires a < 16 && b < 16 && c < 16 && d < 16 && v.count >= 16 } {
        var va: u64 = v[a] +% v[b] +% x
        var vd: u64 = Blake2b.rotr64(v[d] ^ va, 32)
        var vc: u64 = v[c] +% vd
        var vb: u64 = Blake2b.rotr64(v[b] ^ vc, 24)
        va = va +% vb +% y
        vd = Blake2b.rotr64(vd ^ va, 16)
        vc = vc +% vd
        vb = Blake2b.rotr64(vb ^ vc, 63)
        v[a] = va
        v[b] = vb
        v[c] = vc
        v[d] = vd
    }

    /// 4-column parallel BLAKE2b G-mix using ARMv8.2 SHA3 `Simd2<u64>.xar` (`32, 24, 16, 63`).
    @inline(always)
    private static fun mixRowXar(
        v: inout Span<u64>, _ m: Span<u64>, row: u64, shift: u64
    )
    spec { effects no_alloc, no_recursion; requires v.count >= 16 && m.count >= 16 } {
        var a0: Simd2<u64> = Simd2<u64>.load(v, at: 0)
        var a1: Simd2<u64> = Simd2<u64>.load(v, at: 2)
        var b0: Simd2<u64> = Simd2<u64>.load(v, at: 4)
        var b1: Simd2<u64> = Simd2<u64>.load(v, at: 6)
        var c0: Simd2<u64> = Simd2<u64>.load(v, at: 8)
        var c1: Simd2<u64> = Simd2<u64>.load(v, at: 10)
        var d0: Simd2<u64> = Simd2<u64>.load(v, at: 12)
        var d1: Simd2<u64> = Simd2<u64>.load(v, at: 14)
        let x0 = Simd2<u64>.make(m[((row >> shift) & 15) as usize], m[((row >> (shift +% 8)) & 15) as usize])
        let y0 = Simd2<u64>.make(m[((row >> (shift +% 4)) & 15) as usize], m[((row >> (shift +% 12)) & 15) as usize])
        let x1 = Simd2<u64>.make(m[((row >> (shift +% 16)) & 15) as usize], m[((row >> (shift +% 24)) & 15) as usize])
        let y1 = Simd2<u64>.make(m[((row >> (shift +% 20)) & 15) as usize], m[((row >> (shift +% 28)) & 15) as usize])
        a0 = a0.add(b0).add(x0)
        a1 = a1.add(b1).add(x1)
        d0 = d0.xar(a0, 32)
        d1 = d1.xar(a1, 32)
        c0 = c0.add(d0)
        c1 = c1.add(d1)
        b0 = b0.xar(c0, 24)
        b1 = b1.xar(c1, 24)
        a0 = a0.add(b0).add(y0)
        a1 = a1.add(b1).add(y1)
        d0 = d0.xar(a0, 16)
        d1 = d1.xar(a1, 16)
        c0 = c0.add(d0)
        c1 = c1.add(d1)
        b0 = b0.xar(c0, 63)
        b1 = b1.xar(c1, 63)
        let toDiag: bool = shift == 0
        let nb0: Simd2<u64> = toDiag ? b0.blendHL(b1) : b1.blendHL(b0)
        let nb1: Simd2<u64> = toDiag ? b1.blendHL(b0) : b0.blendHL(b1)
        let nd0: Simd2<u64> = toDiag ? d1.blendHL(d0) : d0.blendHL(d1)
        let nd1: Simd2<u64> = toDiag ? d0.blendHL(d1) : d1.blendHL(d0)
        a0.store(&v, at: 0)
        a1.store(&v, at: 2)
        nb0.store(&v, at: 4)
        nb1.store(&v, at: 6)
        c1.store(&v, at: 8)
        c0.store(&v, at: 10)
        nd0.store(&v, at: 12)
        nd1.store(&v, at: 14)
    }

    /// Single-proxy `@target(neon)` BLAKE2b 12-round compression using ARMv8.2 SHA3 `Simd2<u64>.xar`
    /// (`32, 24, 16, 63` fused XOR+rotate) & `eor3` across 4 parallel columns (2 lanes per instruction).
    pub @target(neon) static fun compress(state: inout Span<u64>, _ m: Span<u64>, countLow: u64, countHigh: u64, isLast: bool)
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 8 && m.count >= 16 } {
        var v = Span<u64>(stack: 16)
        for i in 0..8 {
            v[i] = state[i]
            v[i +% 8] = Blake2b.iv(i)
        }
        v[12] = v[12] ^ countLow
        v[13] = v[13] ^ countHigh
        if isLast {
            v[14] = v[14] ^ 0xFFFF_FFFF_FFFF_FFFF
        }
        for r in 0..12 {
            let row: u64 = Blake2b.sigmaRow(r)
            Blake2b.mixRowXar(&v, m, row: row, shift: 0)
            Blake2b.mixRowXar(&v, m, row: row, shift: 32)
        }
        for w in 0..4 {
            let off: usize = w *% 2
            Simd2<u64>.load(state, at: off)
                .eor3(Simd2<u64>.load(v, at: off), Simd2<u64>.load(v, at: off +% 8))
                .store(&state, at: off)
        }
        ConstantTime.wipe(&v)
    }

    /// Single-proxy `@target(scalar)` BLAKE2b 12-round compression fallback.
    pub @target(scalar) static fun compress(state: inout Span<u64>, _ m: Span<u64>, countLow: u64, countHigh: u64, isLast: bool)
    spec { effects constant_time, no_alloc, no_recursion; requires state.count >= 8 && m.count >= 16 } {
        var v = Span<u64>(stack: 16)
        for i in 0..8 {
            v[i] = state[i]
            v[i + 8] = Blake2b.iv(i)
        }
        v[12] = v[12] ^ countLow
        v[13] = v[13] ^ countHigh
        if isLast {
            v[14] = v[14] ^ 0xFFFFFFFFFFFFFFFF
        }
        for r in 0..12 {
            let row: u64 = Blake2b.sigmaRow(r)
            Blake2b.mixQuarter(&v, a: 0, b: 4, c: 8, d: 12, x: m[((row >> 0) & 15) as usize], y: m[((row >> 4) & 15) as usize])
            Blake2b.mixQuarter(&v, a: 1, b: 5, c: 9, d: 13, x: m[((row >> 8) & 15) as usize], y: m[((row >> 12) & 15) as usize])
            Blake2b.mixQuarter(&v, a: 2, b: 6, c: 10, d: 14, x: m[((row >> 16) & 15) as usize], y: m[((row >> 20) & 15) as usize])
            Blake2b.mixQuarter(&v, a: 3, b: 7, c: 11, d: 15, x: m[((row >> 24) & 15) as usize], y: m[((row >> 28) & 15) as usize])
            Blake2b.mixQuarter(&v, a: 0, b: 5, c: 10, d: 15, x: m[((row >> 32) & 15) as usize], y: m[((row >> 36) & 15) as usize])
            Blake2b.mixQuarter(&v, a: 1, b: 6, c: 11, d: 12, x: m[((row >> 40) & 15) as usize], y: m[((row >> 44) & 15) as usize])
            Blake2b.mixQuarter(&v, a: 2, b: 7, c: 8, d: 13, x: m[((row >> 48) & 15) as usize], y: m[((row >> 52) & 15) as usize])
            Blake2b.mixQuarter(&v, a: 3, b: 4, c: 9, d: 14, x: m[((row >> 56) & 15) as usize], y: m[((row >> 60) & 15) as usize])
        }
        for i in 0..8 {
            state[i] = state[i] ^ v[i] ^ v[i + 8]
        }
        ConstantTime.wipe(&v)
    }

    /// Single-proxy ARM64 NEON 128-byte block loader (`8 × Simd16<u8>.load().asSimd4().asSimd2()`).
    private @target(neon) static fun loadFullBlock128(_ data: Span<u8>, at offset: usize, m: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000_000 && offset + 128 <= data.count && m.count >= 16 } {
        for w in 0..8 {
            Simd16<u8>.load(data, at: offset +% w *% 16).asSimd4().asSimd2().store(&m, at: w *% 2)
        }
    }

    /// Single-proxy x86-64 AVX2 128-byte block loader (`8 × Simd16<u8>.load().asSimd4().asSimd2()`).
    private @target(avx2) static fun loadFullBlock128(_ data: Span<u8>, at offset: usize, m: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000_000 && offset + 128 <= data.count && m.count >= 16 } {
        for w in 0..8 {
            Simd16<u8>.load(data, at: offset +% w *% 16).asSimd4().asSimd2().store(&m, at: w *% 2)
        }
    }

    /// Single-proxy x86-64 AVX-512 128-byte block loader (`8 × Simd16<u8>.load().asSimd4().asSimd2()`).
    private @target(avx512) static fun loadFullBlock128(_ data: Span<u8>, at offset: usize, m: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000_000 && offset + 128 <= data.count && m.count >= 16 } {
        for w in 0..8 {
            Simd16<u8>.load(data, at: offset +% w *% 16).asSimd4().asSimd2().store(&m, at: w *% 2)
        }
    }

    /// Single-proxy portable scalar 128-byte block loader (`16 × Endian.loadLE64`).
    private @target(scalar) static fun loadFullBlock128(_ data: Span<u8>, at offset: usize, m: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires offset <= 1_000_000_000 && offset + 128 <= data.count && m.count >= 16 } {
        for w in 0..16 {
            m[w] = Endian.loadLE64(data, at: offset +% w *% 8)
        }
    }

    private static fun loadBlock(_ data: Span<u8>, offset: usize, count: usize, m: inout Span<u64>)
    spec { effects no_alloc, no_recursion; requires count <= 128 && offset <= 1_000_000_000 && offset + count <= data.count && m.count >= 16 } {
        if count == 128 {
            Blake2b.loadFullBlock128(data, at: offset, &m)
            return
        }
        for w in 0..16 {
            m[w] = 0
        }
        for i in 0..count {
            let word: usize = i >> 3
            let shift: u64 = ((i & 7) as u64) * 8
            m[word] = m[word] | ((data[offset + i] as u64) << shift)
        }
    }

    /// Computes unkeyed RFC 7693 BLAKE2b digest (`1 <= digestLength <= 64`) of `data` under hardware `PSTATE.DIT`.
    pub static fun hash(_ data: Span<u8>, out: inout Span<u8>, digestLength: usize = 64)
    spec {
        requires digestLength >= 1 && digestLength <= 64 && digestLength <= out.count
    } {
        let count: usize = data.count
        let ditToken: u64 = ConstantTime.beginTimingSafe()
        var state = Span<u64>(stack: 8)
        for i in 0..8 {
            state[i] = Blake2b.iv(i)
        }
        state[0] = state[0] ^ (0x01010000 | (digestLength as u64))

        var m = Span<u64>(stack: 16)
        var offset: usize = 0
        var total: u64 = 0
        while (count - offset) > 128
        invariant offset <= count
        limit count - offset {
            Blake2b.loadBlock(data, offset: offset, count: 128, &m)
            total = total +% 128
            Blake2b.compress(&state, m, countLow: total, countHigh: 0, isLast: false)
            offset += 128
        }
        let rem: usize = count - offset
        Blake2b.loadBlock(data, offset: offset, count: rem, &m)
        total = total +% (rem as u64)
        Blake2b.compress(&state, m, countLow: total, countHigh: 0, isLast: true)

        for i in 0..digestLength {
            let word: u64 = state[i >> 3]
            out[i] = ((word >> (((i & 7) as u64) * 8)) & 0xFF) as u8
        }
        ConstantTime.wipe(&state)
        ConstantTime.wipe(&m)
        ConstantTime.endTimingSafe(ditToken)
    }

    /// `CryptographicHash.digest`: RFC 7693 BLAKE2b-512 64-byte digest (`out.count >= 64`).
    pub static fun digest(_ message: Span<u8>, out: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires out.count >= 64
    } {
        Blake2b.hash(message, &out, digestLength: 64)
    }

    /// Buffer-free unkeyed RFC 7693 BLAKE2b-512 returning a 64-byte `Digest64` value struct (0 heap allocs!).
    /// Wipes internal stack buffer via volatile `ConstantTime.wipe`.
    pub static fun hash(_ data: Span<u8>) -> Digest64
    spec { effects no_alloc, no_recursion } {
        var out = Span<u8>(stack: 64)
        Blake2b.hash(data, &out, digestLength: 64)
        let d: Digest64 = Digest64.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }
}

suite "RFC 7693 BLAKE2b (al)" {
    test "BLAKE2b-512 matches official RFC 7693 test vector for empty input" {
        var empty = Span<u8>(capacity: 1)
        var digest = Span<u8>(capacity: 64)
        Blake2b.hash(empty[0..0], &digest, digestLength: 64)
        // RFC 7693 BLAKE2b-512("") = 786a02f742015903...fe9be2ce
        expect(digest[0] == 0x78)
        expect(digest[1] == 0x6A)
        expect(digest[2] == 0x02)
        expect(digest[3] == 0xF7)
        expect(digest[60] == 0xFE)
        expect(digest[61] == 0x9B)
        expect(digest[62] == 0xE2)
        expect(digest[63] == 0xCE)
    }

    test "BLAKE2b-512 matches official RFC 7693 test vector for 'abc'" {
        let msg: Span<u8> = "abc"
        var digest = Span<u8>(capacity: 64)
        Blake2b.hash(msg, &digest, digestLength: 64)
        // RFC 7693 BLAKE2b-512("abc") = ba80a53f981c4d0d...d4009923
        var st = Span<u64>(capacity: 8)
        var blk = Span<u64>(capacity: 16)
        for i in 0..8 {
            st[i] = Blake2b.iv(i)
        }
        st[0] = st[0] ^ 0x01010040
        for i in 0..16 {
            blk[i] = 0
        }
        Blake2b.compress(&st, blk, countLow: 0, countHigh: 0, isLast: true)
        let directByte0 = (st[0] & 0xFF) as u8

        expect(digest[0] == 0xBA)
        expect(digest[1] == 0x80)
        expect(digest[2] == 0xA5)
        expect(digest[3] == 0x3F)
        expect(digest[60] == 0xD4)
        expect(digest[61] == 0x00)
        expect(digest[62] == 0x99)
        expect(digest[63] == 0x23)
        expect(directByte0 == 0x78)

        // Exercise full 128-byte SIMD block path + odd-tail boundaries (128, 129, 256, 257 bytes)
        var multi = Span<u8>(stack: 257)
        for i in 0..257 { multi[i] = (i % 251) as u8 }
        var d128 = Span<u8>(stack: 64)
        var d129 = Span<u8>(stack: 64)
        var d256 = Span<u8>(stack: 64)
        var d257 = Span<u8>(stack: 64)
        Blake2b.hash(multi[0..128], &d128, digestLength: 64)
        Blake2b.hash(multi[0..129], &d129, digestLength: 64)
        Blake2b.hash(multi[0..256], &d256, digestLength: 64)
        Blake2b.hash(multi[0..257], &d257, digestLength: 64)
        expect(!ConstantTime.equalBytes(d128, d129) && !ConstantTime.equalBytes(d256, d257))
    }
}
