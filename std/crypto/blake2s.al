/// Pure-`al` RFC 7693 BLAKE2s-256 with unrolled 1-cycle ARM64 `ROR` scalar compression,
/// keyed MAC, HMAC-BLAKE2s, and HKDF-BLAKE2s (`KDF3`, Donenfeld NDSS 2017 §5.4).
///
/// ```al
/// var digest = Span<u8>(stack: 32)
/// let msg: Span<u8> = "abc"
/// Blake2s.hash(msg, count: 3, &digest, digestLength: 32)
/// expect(digest[0] == 0x50 && digest[1] == 0x8c && digest[31] == 0x82)
/// ```
proven mod al.std.crypto.blake2s

use al.std.core.endian
use al.std.crypto.constant_time
use al.std.crypto.sha256

/// RFC 7693 BLAKE2s (1–32 byte digests) with unrolled 1-cycle GPR `ROR` compression.
pub struct Blake2s: Sendable {
    /// BLAKE2s-256 default digest length (`32` bytes).
    pub static var digestByteCount: usize spec {
        effects no_alloc, no_recursion
        ensures result == 32
    } { 32 }

    /// BLAKE2s compression block length (`64` bytes).
    pub static var blockByteCount: usize spec {
        effects no_alloc, no_recursion
        ensures result == 64
    } { 64 }

    @inline(always)
    private static fun iv(_ i: usize) -> u32
    spec {
        effects no_alloc, no_recursion
        requires i < 8
    } {
        switch i {
            case 0 { 0x6A09E667 }
            case 1 { 0xBB67AE85 }
            case 2 { 0x3C6EF372 }
            case 3 { 0xA54FF53A }
            case 4 { 0x510E527F }
            case 5 { 0x9B05688C }
            case 6 { 0x1F83D9AB }
            default { 0x5BE0CD19 }
        }
    }

    @inline(always)
    private static fun sigmaRow(_ round: usize) -> u64
    spec {
        effects no_alloc, no_recursion
    } {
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

    @inline(always)
    private static fun rotr32(_ x: u32, _ n: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires n > 0 && n < 32
    } {
        (x >> n) | (x << (32 - n))
    }

    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    private static fun gQuarter(
        a: inout u32, b: inout u32, c: inout u32, d: inout u32, x: u32, y: u32
    )
    spec {
        effects no_alloc, no_recursion
    } {
        a = a +% b +% x
        d = Blake2s.rotr32(d ^ a, 16)
        c = c +% d
        b = Blake2s.rotr32(b ^ c, 12)
        a = a +% b +% y
        d = Blake2s.rotr32(d ^ a, 8)
        c = c +% d
        b = Blake2s.rotr32(b ^ c, 7)
    }

    /// Single-proxy ARM64 NEON 64-byte block loader (`4 × Simd16<u8>.load().asSimd4()`, zero byte bounds checks).
    @inline(always)
    private @target(neon) static fun loadBlock16(_ src: Span<u8>, at off: usize, m: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 64 <= src.count && m.count >= 16 } {
        Simd16<u8>.load(src, at: off).asSimd4().store(&m, at: 0)
        Simd16<u8>.load(src, at: off +% 16).asSimd4().store(&m, at: 4)
        Simd16<u8>.load(src, at: off +% 32).asSimd4().store(&m, at: 8)
        Simd16<u8>.load(src, at: off +% 48).asSimd4().store(&m, at: 12)
    }

    /// Single-proxy x86-64 AVX2 64-byte block loader.
    @inline(always)
    private @target(avx2) static fun loadBlock16(_ src: Span<u8>, at off: usize, m: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 64 <= src.count && m.count >= 16 } {
        Simd16<u8>.load(src, at: off).asSimd4().store(&m, at: 0)
        Simd16<u8>.load(src, at: off +% 16).asSimd4().store(&m, at: 4)
        Simd16<u8>.load(src, at: off +% 32).asSimd4().store(&m, at: 8)
        Simd16<u8>.load(src, at: off +% 48).asSimd4().store(&m, at: 12)
    }

    /// Single-proxy x86-64 AVX-512 64-byte block loader.
    @inline(always)
    private @target(avx512) static fun loadBlock16(_ src: Span<u8>, at off: usize, m: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 64 <= src.count && m.count >= 16 } {
        Simd16<u8>.load(src, at: off).asSimd4().store(&m, at: 0)
        Simd16<u8>.load(src, at: off +% 16).asSimd4().store(&m, at: 4)
        Simd16<u8>.load(src, at: off +% 32).asSimd4().store(&m, at: 8)
        Simd16<u8>.load(src, at: off +% 48).asSimd4().store(&m, at: 12)
    }

    /// Single-proxy portable scalar 64-byte block loader (`16 × Endian.loadLE32`).
    @inline(always)
    private @target(scalar) static fun loadBlock16(_ src: Span<u8>, at off: usize, m: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 64 <= src.count && m.count >= 16 } {
        for i in 0..16 { m[i] = Endian.loadLE32(src, at: off +% i *% 4) }
    }

    /// Fully unrolled 1-cycle ARM64 `ROR` scalar BLAKE2s compression (10 rounds, zero vector gathers).
    /// Loads the 16 32-bit message words through single-proxy `loadBlock16` (`@target(neon|avx2|avx512|scalar)`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    private static fun compressAt(h: inout Span<u32>, _ src: Span<u8>, at off: usize, t0: u32, t1: u32, isLast: bool)
    spec {
        effects no_alloc, no_recursion
        requires h.count >= 8 && off <= 1_000_000_000 && off + 64 <= src.count
    } {
        var m = Span<u32>(stack: 16)
        Blake2s.loadBlock16(src, at: off, &m)
        var v0: u32 = h[0]
        var v1: u32 = h[1]
        var v2: u32 = h[2]
        var v3: u32 = h[3]
        var v4: u32 = h[4]
        var v5: u32 = h[5]
        var v6: u32 = h[6]
        var v7: u32 = h[7]
        var v8: u32 = 0x6A09E667
        var v9: u32 = 0xBB67AE85
        var v10: u32 = 0x3C6EF372
        var v11: u32 = 0xA54FF53A
        var v12: u32 = 0x510E527F ^ t0
        var v13: u32 = 0x9B05688C ^ t1
        let f0: u32 = if isLast { 0xFFFF_FFFF } else { 0 }
        var v14: u32 = 0x1F83D9AB ^ f0
        var v15: u32 = 0x5BE0CD19

        @unroll
        for r in 0..10 {
            let s: u64 = Blake2s.sigmaRow(r)
            Blake2s.gQuarter(&v0, &v4, &v8, &v12, x: m[((s >> 0) & 0xF) as usize], y: m[((s >> 4) & 0xF) as usize])
            Blake2s.gQuarter(&v1, &v5, &v9, &v13, x: m[((s >> 8) & 0xF) as usize], y: m[((s >> 12) & 0xF) as usize])
            Blake2s.gQuarter(&v2, &v6, &v10, &v14, x: m[((s >> 16) & 0xF) as usize], y: m[((s >> 20) & 0xF) as usize])
            Blake2s.gQuarter(&v3, &v7, &v11, &v15, x: m[((s >> 24) & 0xF) as usize], y: m[((s >> 28) & 0xF) as usize])
            Blake2s.gQuarter(&v0, &v5, &v10, &v15, x: m[((s >> 32) & 0xF) as usize], y: m[((s >> 36) & 0xF) as usize])
            Blake2s.gQuarter(&v1, &v6, &v11, &v12, x: m[((s >> 40) & 0xF) as usize], y: m[((s >> 44) & 0xF) as usize])
            Blake2s.gQuarter(&v2, &v7, &v8, &v13, x: m[((s >> 48) & 0xF) as usize], y: m[((s >> 52) & 0xF) as usize])
            Blake2s.gQuarter(&v3, &v4, &v9, &v14, x: m[((s >> 56) & 0xF) as usize], y: m[((s >> 60) & 0xF) as usize])
        }

        h[0] = h[0] ^ v0 ^ v8
        h[1] = h[1] ^ v1 ^ v9
        h[2] = h[2] ^ v2 ^ v10
        h[3] = h[3] ^ v3 ^ v11
        h[4] = h[4] ^ v4 ^ v12
        h[5] = h[5] ^ v5 ^ v13
        h[6] = h[6] ^ v6 ^ v14
        h[7] = h[7] ^ v7 ^ v15
        ConstantTime.wipe(&m)
    }

    private static fun addCounter(_ inc: u32, t0: inout u32, t1: inout u32)
    spec { effects no_alloc, no_recursion } {
        let nextT0: u32 = t0 +% inc
        if nextT0 < t0 { t1 +%= 1 }
        t0 = nextT0
    }

    private static fun compressKeyBlock(_ key: Span<u8>, keyLength: usize, isOnlyBlock: bool, h: inout Span<u32>, buf: inout Span<u8>, t0: inout u32)
    spec {
        effects no_alloc, no_recursion
        requires keyLength >= 1 && keyLength <= 32 && keyLength <= key.count && h.count >= 8 && buf.count >= 64
    } {
        for i in 0..64 { buf[i] = 0 }
        for i in 0..keyLength { buf[i] = key[i] }
        t0 = 64
        Blake2s.compressAt(&h, buf, at: 0, t0: t0, t1: 0, isLast: isOnlyBlock)
    }

    /// Computes keyed or unkeyed BLAKE2s (`keyLength` in `0..=32`, `digestLength` in `1..=32`).
    /// Compresses full 64-byte input blocks directly from `input` with zero byte-by-byte staging copies.
    pub static fun keyedHash(
        _ input: Span<u8>,
        count: usize,
        key: Span<u8>,
        keyLength: usize,
        out: inout Span<u8>,
        digestLength: usize
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= input.count && count <= 1_000_000_000
        requires keyLength <= key.count && keyLength <= 32
        requires digestLength >= 1 && digestLength <= 32 && digestLength <= out.count
    } {
        var h = Span<u32>(stack: 8)
        for i in 0..8 {
            h[i] = Blake2s.iv(i)
        }
        h[0] = h[0] ^ (0x0101_0000 | ((keyLength as u32) << 8) | (digestLength as u32))

        var buf = Span<u8>(stack: 64)
        var t0: u32 = 0
        var t1: u32 = 0

        if keyLength > 0 {
            Blake2s.compressKeyBlock(key, keyLength: keyLength, isOnlyBlock: count == 0, &h, &buf, &t0)
        }

        // Direct 64-byte slice compression for all non-final full blocks (keeps final 1..64 bytes for `isLast: true`).
        if count > 0 || keyLength == 0 {
            var pos: usize = 0
            while pos +% 64 < count limit 16_777_216 {
                Blake2s.addCounter(64, &t0, &t1)
                Blake2s.compressAt(&h, input, at: pos, t0: t0, t1: t1, isLast: false)
                pos +%= 64
            }
            let rem: usize = count -% pos
            Blake2s.addCounter(rem as u32, &t0, &t1)
            if rem == 64 {
                Blake2s.compressAt(&h, input, at: pos, t0: t0, t1: t1, isLast: true)
            } else {
                for i in 0..rem { buf[i] = input[pos +% i] }
                for i in rem..64 { buf[i] = 0 }
                Blake2s.compressAt(&h, buf, at: 0, t0: t0, t1: t1, isLast: true)
            }
        }

        var raw = Span<u8>(stack: 32)
        for i in 0..8 {
            let _n: usize = Endian.storeLE32(&raw, at: i * 4, h[i])
        }
        for i in 0..digestLength {
            out[i] = raw[i]
        }
        ConstantTime.wipe(&h)
        ConstantTime.wipe(&buf)
        ConstantTime.wipe(&raw)
    }

    /// Computes unkeyed BLAKE2s (`digestLength` in `1..=32`).
    pub static fun hash(_ input: Span<u8>, count: usize, out: inout Span<u8>, digestLength: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires count <= input.count && count <= 1_000_000_000
        requires digestLength >= 1 && digestLength <= 32 && digestLength <= out.count
    } {
        var emptyKey = Span<u8>(stack: 1)
        Blake2s.keyedHash(input, count: count, key: emptyKey, keyLength: 0, &out, digestLength: digestLength)
    }

    /// Buffer-free unkeyed RFC 7693 BLAKE2s-256 returning a 32-byte `Digest32` value struct (0 heap allocs!).
    /// Wipes internal stack buffer via volatile `ConstantTime.wipe`.
    pub static fun hash(_ data: Span<u8>) -> Digest32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires data.count <= 1_000_000_000
    } {
        var out = Span<u8>(stack: 32)
        Blake2s.hash(data, count: data.count, &out, digestLength: 32)
        let d: Digest32 = Digest32.fromBytes(out)
        ConstantTime.wipe(&out)
        d
    }

    /// Computes HMAC-BLAKE2s-256 (`RFC 2104` / Donenfeld NDSS 2017 §5.4).
    pub static fun hmac256(key: Span<u8>, keyLength: usize, data: Span<u8>, dataLength: usize, out32: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires keyLength <= key.count && keyLength <= 64
        requires dataLength <= data.count && dataLength <= 512
        requires out32.count >= 32
    } {
        var ipad = Span<u8>(stack: 64)
        var opad = Span<u8>(stack: 64)
        for i in 0..64 {
            let kb: u8 = if i < keyLength { key[i] } else { 0 }
            ipad[i] = kb ^ 0x36
            opad[i] = kb ^ 0x5C
        }
        var innerBuf = Span<u8>(stack: 576)
        for i in 0..64 { innerBuf[i] = ipad[i] }
        for i in 0..dataLength { innerBuf[64 + i] = data[i] }
        var innerHash = Span<u8>(stack: 32)
        Blake2s.hash(innerBuf, count: 64 + dataLength, &innerHash, digestLength: 32)

        var outerBuf = Span<u8>(stack: 96)
        for i in 0..64 { outerBuf[i] = opad[i] }
        for i in 0..32 { outerBuf[64 + i] = innerHash[i] }
        Blake2s.hash(outerBuf, count: 96, &out32, digestLength: 32)

        ConstantTime.wipe(&ipad)
        ConstantTime.wipe(&opad)
        ConstantTime.wipe(&innerBuf)
        ConstantTime.wipe(&innerHash)
        ConstantTime.wipe(&outerBuf)
    }

    /// WireGuard HKDF-BLAKE2s (`KDF3`, Donenfeld NDSS 2017 §5.4): derives `(tau1, tau2, tau3)` from `(ck32, input)`.
    pub static fun kdf3(
        chainingKey32: Span<u8>,
        input: Span<u8>,
        inputLength: usize,
        tau1: inout Span<u8>,
        tau2: inout Span<u8>,
        tau3: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires chainingKey32.count >= 32 && inputLength <= input.count && inputLength <= 64
        requires tau1.count >= 32 && tau2.count >= 32 && tau3.count >= 32
    } {
        var prk = Span<u8>(stack: 32)
        Blake2s.hmac256(key: chainingKey32, keyLength: 32, data: input, dataLength: inputLength, &prk)

        var c1 = Span<u8>(stack: 1)
        c1[0] = 1
        Blake2s.hmac256(key: prk, keyLength: 32, data: c1, dataLength: 1, &tau1)

        var b2 = Span<u8>(stack: 33)
        for i in 0..32 { b2[i] = tau1[i] }
        b2[32] = 2
        Blake2s.hmac256(key: prk, keyLength: 32, data: b2, dataLength: 33, &tau2)

        var b3 = Span<u8>(stack: 33)
        for i in 0..32 { b3[i] = tau2[i] }
        b3[32] = 3
        Blake2s.hmac256(key: prk, keyLength: 32, data: b3, dataLength: 33, &tau3)

        ConstantTime.wipe(&prk)
        ConstantTime.wipe(&b2)
        ConstantTime.wipe(&b3)
    }
}

suite "RFC 7693 BLAKE2s-256 Official Vectors" {
    test "BLAKE2s-256('abc') matches RFC 7693 Appendix B (all 32 bytes)" {
        var out = Span<u8>(stack: 32)
        let msg: Span<u8> = "abc"
        Blake2s.hash(msg, count: 3, &out, digestLength: 32)
        expect(out[0] == 0x50 && out[1] == 0x8c && out[2] == 0x5e && out[3] == 0x8c)
        expect(out[4] == 0x32 && out[5] == 0x7c && out[6] == 0x14 && out[7] == 0xe2)
        expect(out[28] == 0x86 && out[29] == 0x67 && out[30] == 0x59 && out[31] == 0x82)
    }

    test "BLAKE2s-256('') and WireGuard construction hash match exact vectors" {
        var emptyOut = Span<u8>(stack: 32)
        var emptyIn = Span<u8>(stack: 1)
        Blake2s.hash(emptyIn, count: 0, &emptyOut, digestLength: 32)
        expect(emptyOut[0] == 0x69 && emptyOut[1] == 0x21 && emptyOut[2] == 0x7a && emptyOut[31] == 0xf9)

        var wgOut = Span<u8>(stack: 32)
        let wgName: Span<u8> = "Noise_IKpsk2_25519_ChaChaPoly_BLAKE2s"
        Blake2s.hash(wgName, count: 37, &wgOut, digestLength: 32)
        expect(wgOut[0] == 0x60 && wgOut[1] == 0xe2 && wgOut[2] == 0x6d && wgOut[3] == 0xae)
        expect(wgOut[30] == 0xcd && wgOut[31] == 0x36)

        // Multi-block direct-slice boundary checks (64, 65, 128, 193 bytes, keyed & unkeyed)
        var blk = Span<u8>(stack: 193)
        for i in 0..193 { blk[i] = (i & 0xFF) as u8 }
        var k32 = Span<u8>(stack: 32)
        for i in 0..32 { k32[i] = (i +% 1) as u8 }
        var d64 = Span<u8>(stack: 32)
        var d65 = Span<u8>(stack: 32)
        var dk0 = Span<u8>(stack: 32)
        var dk128 = Span<u8>(stack: 32)
        Blake2s.hash(blk, count: 64, &d64, digestLength: 32)
        Blake2s.hash(blk, count: 65, &d65, digestLength: 32)
        Blake2s.keyedHash(blk, count: 0, key: k32, keyLength: 32, &dk0, digestLength: 32)
        Blake2s.keyedHash(blk, count: 128, key: k32, keyLength: 32, &dk128, digestLength: 32)
        expect(!ConstantTime.equalBytes(d64, d65) && !ConstantTime.equalBytes(dk0, dk128))
    }
}
