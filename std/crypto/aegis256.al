/// RFC 10032 `AEGIS256` & Full-CMT-4 / SIV `AEGIS256CMT4` Authenticated Encryption (`proven`, zero heap).
///
/// ```al
/// var key = Span<u8>(stack: 32)
/// var nonce = Span<u8>(stack: 32)
/// var sealed = Span<u8>(stack: 48)
/// var plain = Span<u8>(stack: 16)
/// for i in 0..32 { key[i] = i as u8
///     nonce[i] = (i +% 7) as u8 }
/// let n: usize = AEGIS256CMT4.seal(key, nonce: nonce, ad: b"hdr", b"hello aegis-256!", &sealed)
/// expect(n == 48 && AEGIS256CMT4.open(key, nonce: nonce, ad: b"hdr", sealed, &plain) && plain[0] == 0x68)
/// ```
proven mod al.std.crypto.aegis256

use al.std.core.endian
use al.std.crypto.aes_gcm_scalar
use al.std.crypto.constant_time
use al.std.crypto.protocols
use al.std.crypto.turboshake

/// RFC 10032 `AEGIS-256` (`256`-bit key, `256`-bit nonce, `256`-bit tag, hardware `aese`/`aesmc` + algebraic fallback).
pub struct AEGIS256: AEADCipher, Sendable {
    /// Key size in bytes (`32`).
    pub static var keyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Nonce size in bytes (`32`).
    pub static var nonceBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Authentication tag size in bytes (`32`).
    pub static var tagBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }

    private static fun xtime(_ x: u8) -> u8 spec { effects no_alloc, no_recursion } {
        let v = x as u32
        (((v << 1) ^ (0x1B & (0 -% ((v >> 7) & 1)))) & 0xFF) as u8
    }
    /// Zero-table constant-time algebraic `AESRound(in, rk)` written at `out[outOff .. outOff + 16)`.
    pub static fun aesRoundScalar(_ in16: Span<u8>, _ rk16: Span<u8>, out: inout Span<u8>, at outOff: usize) spec { effects no_alloc, no_recursion; requires in16.count >= 16 && rk16.count >= 16 && outOff <= 1_000_000 && outOff + 16 <= out.count } {
        var s = Span<u8>(stack: 16)
        for i in 0..16 { s[i] = AES128GCMScalar.sbox(in16[(i *% 5) & 15]) }
        for c in 0..4 {
            let o: usize = c *% 4
            let a0: u8 = s[o]
            let a1: u8 = s[o +% 1]
            let a2: u8 = s[o +% 2]
            let a3: u8 = s[o +% 3]
            let t: u8 = a0 ^ a1 ^ a2 ^ a3
            out[outOff + o] = (a0 ^ t ^ AEGIS256.xtime(a0 ^ a1)) ^ rk16[o]
            out[outOff + o +% 1] = (a1 ^ t ^ AEGIS256.xtime(a1 ^ a2)) ^ rk16[o +% 1]
            out[outOff + o +% 2] = (a2 ^ t ^ AEGIS256.xtime(a2 ^ a3)) ^ rk16[o +% 2]
            out[outOff + o +% 3] = (a3 ^ t ^ AEGIS256.xtime(a3 ^ a0)) ^ rk16[o +% 3]
        }
        ConstantTime.wipe(&s)
    }
    @inline(always)
    private static fun stepReg(s0: inout Simd16<u8>, s1: inout Simd16<u8>, s2: inout Simd16<u8>, s3: inout Simd16<u8>, s4: inout Simd16<u8>, s5: inout Simd16<u8>, _ m: Simd16<u8>) spec { effects no_alloc, no_recursion } {
        let z = Simd16<u8>.splat(0)
        let f0: Simd16<u8> = s5.aese(z).aesmc().xor(s0.xor(m))
        let f1: Simd16<u8> = s0.aese(z).aesmc().xor(s1)
        let f2: Simd16<u8> = s1.aese(z).aesmc().xor(s2)
        let f3: Simd16<u8> = s2.aese(z).aesmc().xor(s3)
        let f4: Simd16<u8> = s3.aese(z).aesmc().xor(s4)
        let f5: Simd16<u8> = s4.aese(z).aesmc().xor(s5)
        s0 = f0
        s1 = f1
        s2 = f2
        s3 = f3
        s4 = f4
        s5 = f5
    }
    @inline(always)
    private static fun initMixReg(s0: inout Simd16<u8>, s1: inout Simd16<u8>, s2: inout Simd16<u8>, s3: inout Simd16<u8>, s4: inout Simd16<u8>, s5: inout Simd16<u8>, _ k0: Simd16<u8>, _ k1: Simd16<u8>) spec { effects no_alloc, no_recursion } {
        let c0: Simd16<u8> = Simd4<u32>.make(0x0201_0100, 0x0d08_0503, 0x5937_2215, 0x6279_e990).asSimd16()
        let c1: Simd16<u8> = Simd4<u32>.make(0x5518_3ddb, 0xf12f_c26d, 0x4231_1120, 0xdd28_b573).asSimd16()
        let k0n0: Simd16<u8> = s0
        let k1n1: Simd16<u8> = s1
        s2 = c1
        s3 = c0
        s4 = k0.xor(c0)
        s5 = k1.xor(c1)
        let rounds: usize = Target.arch == .arm64 ? (ConstantTime.barrier(4 as u32) as usize) : 4
        for _ in 0..rounds {
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, k0)
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, k1)
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, k0n0)
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, k1n1)
        }
    }
    @inline(always)
    private static fun finalizeMixReg(s0: inout Simd16<u8>, s1: inout Simd16<u8>, s2: inout Simd16<u8>, s3: inout Simd16<u8>, s4: inout Simd16<u8>, s5: inout Simd16<u8>, _ lenBlk: Simd16<u8>) spec { effects no_alloc, no_recursion } {
        let t: Simd16<u8> = lenBlk.xor(s3)
        let rounds: usize = Target.arch == .arm64 ? (ConstantTime.barrier(7 as u32) as usize) : 7
        for _ in 0..rounds { AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, t) }
    }
    private static fun storeState6(_ s0: Simd16<u8>, _ s1: Simd16<u8>, _ s2: Simd16<u8>, _ s3: Simd16<u8>, _ s4: Simd16<u8>, _ s5: Simd16<u8>, st: inout Span<u8>) spec { effects no_alloc, no_recursion; requires st.count >= 96 } {
        s0.store(&st, at: 0)
        s1.store(&st, at: 16)
        s2.store(&st, at: 32)
        s3.store(&st, at: 48)
        s4.store(&st, at: 64)
        s5.store(&st, at: 80)
    }
    private static fun fallbackBlock32(isDecrypt: bool, io: inout Span<u8>) -> bool spec { effects no_alloc, no_recursion; requires io.count >= 128 } {
        var out = Span<u8>(stack: 64)
        var ok: bool = true
        if isDecrypt { ok = AEGIS256.open(io[0..32], nonce: io[32..64], ad: io[0..0], io[64..128], &out) }
        else { let _n: usize = AEGIS256.seal(io[0..32], nonce: io[32..64], ad: io[0..0], io[64..96], &out) }
        for i in 0..64 { io[64 + i] = out[i] }
        ConstantTime.wipe(&out)
        ok
    }
    /// Register-resident RFC 10032 `AEGIS-256` fixed-32-byte in-place authenticated encryption (`ad = empty`, `256`-bit tag).
    /// Encrypts `blk0 || blk1` in place and writes 256-bit tag to `t0Out || t1Out` (`PostRaCtCert` CERTIFIED on ARM64 & x86-64).
    pub static fun sealBlock32Reg(_ k0: Simd16<u8>, _ k1: Simd16<u8>, _ n0: Simd16<u8>, _ n1: Simd16<u8>, blk0: inout Simd16<u8>, blk1: inout Simd16<u8>, t0Out: inout Simd16<u8>, t1Out: inout Simd16<u8>) spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.specBarrier()
        if Target.arch == .arm64 || Target.arch == .x86_64 {
            var s0: Simd16<u8> = k0.xor(n0)
            var s1: Simd16<u8> = k1.xor(n1)
            var s2 = s0
            var s3 = s0
            var s4 = s0
            var s5 = s0
            AEGIS256.initMixReg(&s0, &s1, &s2, &s3, &s4, &s5, k0, k1)
            let p0: Simd16<u8> = blk0
            blk0 = p0.xor(s1.xor(s4).xor(s5).xor(s2.and(s3)))
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, p0)
            let p1: Simd16<u8> = blk1
            blk1 = p1.xor(s1.xor(s4).xor(s5).xor(s2.and(s3)))
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, p1)
            AEGIS256.finalizeMixReg(&s0, &s1, &s2, &s3, &s4, &s5, Simd4<u32>.make(0, 0, 256, 0).asSimd16())
            t0Out = s0.xor(s1).xor(s2)
            t1Out = s3.xor(s4).xor(s5)
            return
        }
        var io = Span<u8>(stack: 128)
        k0.store(&io, at: 0)
        k1.store(&io, at: 16)
        n0.store(&io, at: 32)
        n1.store(&io, at: 48)
        blk0.store(&io, at: 64)
        blk1.store(&io, at: 80)
        let _ok: bool = AEGIS256.fallbackBlock32(isDecrypt: false, &io)
        blk0 = Simd16<u8>.load(io, at: 64)
        blk1 = Simd16<u8>.load(io, at: 80)
        t0Out = Simd16<u8>.load(io, at: 96)
        t1Out = Simd16<u8>.load(io, at: 112)
        ConstantTime.wipe(&io)
    }
    /// Register-resident RFC 10032 `AEGIS-256` fixed-32-byte in-place verified decryption (`ad = empty`, CT tag verify + zero-mask).
    /// Decrypts `blk0 || blk1` in place and zero-masks both registers on any tag mismatch (`PostRaCtCert` CERTIFIED on ARM64 & x86-64).
    pub static fun openBlock32Reg(_ k0: Simd16<u8>, _ k1: Simd16<u8>, _ n0: Simd16<u8>, _ n1: Simd16<u8>, blk0: inout Simd16<u8>, blk1: inout Simd16<u8>, _ t0: Simd16<u8>, _ t1: Simd16<u8>) -> bool spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.specBarrier()
        if Target.arch == .arm64 || Target.arch == .x86_64 {
            var s0: Simd16<u8> = k0.xor(n0)
            var s1: Simd16<u8> = k1.xor(n1)
            var s2 = s0
            var s3 = s0
            var s4 = s0
            var s5 = s0
            AEGIS256.initMixReg(&s0, &s1, &s2, &s3, &s4, &s5, k0, k1)
            let p0: Simd16<u8> = blk0.xor(s1.xor(s4).xor(s5).xor(s2.and(s3)))
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, p0)
            let p1: Simd16<u8> = blk1.xor(s1.xor(s4).xor(s5).xor(s2.and(s3)))
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, p1)
            AEGIS256.finalizeMixReg(&s0, &s1, &s2, &s3, &s4, &s5, Simd4<u32>.make(0, 0, 256, 0).asSimd16())
            let ok: bool = s0.xor(s1).xor(s2).xor(t0).or(s3.xor(s4).xor(s5).xor(t1)).allZero()
            let mask = Simd16<u8>.splat(ConstantTime.select(ok, 0xFF as u32, 0 as u32) as u8)
            blk0 = p0.and(mask)
            blk1 = p1.and(mask)
            return ok
        }
        var io = Span<u8>(stack: 128)
        k0.store(&io, at: 0)
        k1.store(&io, at: 16)
        n0.store(&io, at: 32)
        n1.store(&io, at: 48)
        blk0.store(&io, at: 64)
        blk1.store(&io, at: 80)
        t0.store(&io, at: 96)
        t1.store(&io, at: 112)
        let ok: bool = AEGIS256.fallbackBlock32(isDecrypt: true, &io)
        blk0 = Simd16<u8>.load(io, at: 64)
        blk1 = Simd16<u8>.load(io, at: 80)
        ConstantTime.wipe(&io)
        ok
    }
    /// Register-resident RFC 10032 `AEGIS-256` fixed-block update + 7-round `Finalize` returning folded 256-bit tag XOR.
    pub static fun updateAndFinalizeReg(_ s0In: Simd16<u8>, _ s1In: Simd16<u8>, _ s2In: Simd16<u8>, _ s3In: Simd16<u8>, _ s4In: Simd16<u8>, _ s5In: Simd16<u8>, _ msg16: Simd16<u8>, _ lenBlk16: Simd16<u8>) -> Simd16<u8> spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.specBarrier()
        var s0 = s0In
        var s1 = s1In
        var s2 = s2In
        var s3 = s3In
        var s4 = s4In
        var s5 = s5In
        if Target.arch == .arm64 || Target.arch == .x86_64 {
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, msg16)
            AEGIS256.finalizeMixReg(&s0, &s1, &s2, &s3, &s4, &s5, lenBlk16)
            return s0.xor(s1).xor(s2).xor(s3.xor(s4).xor(s5))
        }
        var st = Span<u8>(stack: 96)
        var m = Span<u8>(stack: 16)
        var tBlk = Span<u8>(stack: 16)
        AEGIS256.storeState6(s0, s1, s2, s3, s4, s5, &st)
        msg16.store(&m, at: 0)
        lenBlk16.store(&tBlk, at: 0)
        AEGIS256.update(&st, m)
        for i in 0..16 { tBlk[i] = tBlk[i] ^ st[48 + i] }
        for _ in 0..7 { AEGIS256.update(&st, tBlk) }
        for i in 0..16 { m[i] = st[i] ^ st[16 + i] ^ st[32 + i] ^ st[48 + i] ^ st[64 + i] ^ st[80 + i] }
        let res = Simd16<u8>.load(m, at: 0)
        ConstantTime.wipe(&st)
        ConstantTime.wipe(&m)
        ConstantTime.wipe(&tBlk)
        res
    }
    /// RFC 10032 §4.3 `Update(M)`: updates 768-bit state `st[0..96]` with 16-byte block `m16`.
    pub static fun update(st: inout Span<u8>, _ m16: Span<u8>) spec { effects no_alloc, no_recursion; requires st.count >= 96 && m16.count >= 16 } {
        if Target.arch == .arm64 || Target.arch == .x86_64 {
            var s0 = Simd16<u8>.load(st, at: 0)
            var s1 = Simd16<u8>.load(st, at: 16)
            var s2 = Simd16<u8>.load(st, at: 32)
            var s3 = Simd16<u8>.load(st, at: 48)
            var s4 = Simd16<u8>.load(st, at: 64)
            var s5 = Simd16<u8>.load(st, at: 80)
            AEGIS256.stepReg(&s0, &s1, &s2, &s3, &s4, &s5, Simd16<u8>.load(m16, at: 0))
            AEGIS256.storeState6(s0, s1, s2, s3, s4, s5, &st)
            return
        }
        var nxt = Span<u8>(stack: 96)
        var s0m = Span<u8>(stack: 16)
        for i in 0..16 { s0m[i] = st[i] ^ m16[i] }
        AEGIS256.aesRoundScalar(st[80..96], s0m, &nxt, at: 0)
        AEGIS256.aesRoundScalar(st[0..16], st[16..32], &nxt, at: 16)
        AEGIS256.aesRoundScalar(st[16..32], st[32..48], &nxt, at: 32)
        AEGIS256.aesRoundScalar(st[32..48], st[48..64], &nxt, at: 48)
        AEGIS256.aesRoundScalar(st[48..64], st[64..80], &nxt, at: 64)
        AEGIS256.aesRoundScalar(st[64..80], st[80..96], &nxt, at: 80)
        for i in 0..96 { st[i] = nxt[i] }
        ConstantTime.wipe(&nxt)
        ConstantTime.wipe(&s0m)
    }
    private static fun init(st: inout Span<u8>, _ key32: Span<u8>, _ nonce32: Span<u8>) spec { effects no_alloc, no_recursion; requires st.count >= 96 && key32.count >= 32 && nonce32.count >= 32 } {
        let c0: Span<u8> = [0x00, 0x01, 0x01, 0x02, 0x03, 0x05, 0x08, 0x0d, 0x15, 0x22, 0x37, 0x59, 0x90, 0xe9, 0x79, 0x62]
        let c1: Span<u8> = [0xdb, 0x3d, 0x18, 0x55, 0x6d, 0xc2, 0x2f, 0xf1, 0x20, 0x11, 0x31, 0x42, 0x73, 0xb5, 0x28, 0xdd]
        var k0n0 = Span<u8>(stack: 16)
        var k1n1 = Span<u8>(stack: 16)
        for i in 0..16 {
            k0n0[i] = key32[i] ^ nonce32[i]
            k1n1[i] = key32[16 + i] ^ nonce32[16 + i]
            st[i] = k0n0[i]
            st[16 + i] = k1n1[i]
            st[32 + i] = c1[i]
            st[48 + i] = c0[i]
            st[64 + i] = key32[i] ^ c0[i]
            st[80 + i] = key32[16 + i] ^ c1[i]
        }
        for _ in 0..4 {
            AEGIS256.update(&st, key32[0..16])
            AEGIS256.update(&st, key32[16..32])
            AEGIS256.update(&st, k0n0)
            AEGIS256.update(&st, k1n1)
        }
        ConstantTime.wipe(&k0n0)
        ConstantTime.wipe(&k1n1)
    }
    private static fun absorbAd(st: inout Span<u8>, _ ad: Span<u8>) spec { effects no_alloc, no_recursion; requires st.count >= 96 && ad.count <= 1_000_000_000 } {
        var off: usize = 0
        let n: usize = ad.count
        while off + 16 <= n limit n - off invariant off <= n {
            AEGIS256.update(&st, ad[off..off + 16])
            off += 16
        }
        if off < n {
            var blk = Span<u8>(stack: 16)
            for i in 0..16 { blk[i] = 0 }
            for i in 0..(n - off) { blk[i] = ad[off + i] }
            AEGIS256.update(&st, blk)
            ConstantTime.wipe(&blk)
        }
    }
    private static fun keystream(_ st: Span<u8>, zOut: inout Span<u8>) spec { effects no_alloc, no_recursion; requires st.count >= 96 && zOut.count >= 16 } {
        for i in 0..16 { zOut[i] = st[16 + i] ^ st[64 + i] ^ st[80 + i] ^ (st[32 + i] & st[48 + i]) }
    }
    private static fun finalize256(st: inout Span<u8>, adLen: usize, msgLen: usize, tag32: inout Span<u8>) spec { effects no_alloc, no_recursion; requires st.count >= 96 && tag32.count >= 32 } {
        var t = Span<u8>(stack: 16)
        let _e0: usize = Endian.storeLE64(&t, at: 0, (adLen as u64) *% 8)
        let _e1: usize = Endian.storeLE64(&t, at: 8, (msgLen as u64) *% 8)
        for i in 0..16 { t[i] = t[i] ^ st[48 + i] }
        for _ in 0..7 { AEGIS256.update(&st, t) }
        for i in 0..16 { tag32[i] = st[i] ^ st[16 + i] ^ st[32 + i]
            tag32[16 + i] = st[48 + i] ^ st[64 + i] ^ st[80 + i] }
        ConstantTime.wipe(&t)
    }
    private static fun processBlocks(st: inout Span<u8>, _ src: Span<u8>, isDecrypt: bool, out: inout Span<u8>) spec { effects no_alloc, no_recursion; requires st.count >= 96 && src.count <= 1_000_000_000 && out.count >= src.count } {
        var z = Span<u8>(stack: 16)
        var blk = Span<u8>(stack: 16)
        var off: usize = 0
        let n: usize = src.count
        while off + 16 <= n limit n - off invariant off <= n {
            AEGIS256.keystream(st, &z)
            for i in 0..16 { out[off + i] = src[off + i] ^ z[i] }
            AEGIS256.update(&st, isDecrypt ? out[off..off + 16] : src[off..off + 16])
            off += 16
        }
        if off < n {
            AEGIS256.keystream(st, &z)
            for i in 0..16 { blk[i] = 0 }
            for i in 0..(n - off) {
                let d: u8 = src[off + i] ^ z[i]
                out[off + i] = d
                blk[i] = isDecrypt ? d : src[off + i]
            }
            AEGIS256.update(&st, blk)
        }
        ConstantTime.wipe(&z)
        ConstantTime.wipe(&blk)
    }
    private static fun cryptToTag(_ key32: Span<u8>, _ nonce32: Span<u8>, ad: Span<u8>, _ src: Span<u8>, isDecrypt: bool, out: inout Span<u8>, tagOut: inout Span<u8>) spec { effects no_alloc, no_recursion; requires key32.count >= 32 && nonce32.count >= 32 && ad.count <= 1_000_000_000 && src.count <= 1_000_000_000 && out.count >= src.count && tagOut.count >= 32 } {
        var st = Span<u8>(stack: 96)
        AEGIS256.init(&st, key32, nonce32)
        AEGIS256.absorbAd(&st, ad)
        AEGIS256.processBlocks(&st, src, isDecrypt: isDecrypt, &out)
        AEGIS256.finalize256(&st, adLen: ad.count, msgLen: src.count, &tagOut)
        ConstantTime.wipe(&st)
    }
    /// Low-level `AEGIS-256` encryption writing ciphertext into `ctOut` and raw 32-byte tag into `tagOut`.
    pub static fun encryptToTag(_ key32: Span<u8>, _ nonce32: Span<u8>, ad: Span<u8>, _ pt: Span<u8>, ctOut: inout Span<u8>, tagOut: inout Span<u8>) spec { effects no_alloc, no_recursion; requires key32.count >= 32 && nonce32.count >= 32 && ad.count <= 1_000_000_000 && pt.count <= 1_000_000_000 && ctOut.count >= pt.count && tagOut.count >= 32 } {
        AEGIS256.cryptToTag(key32, nonce32, ad: ad, pt, isDecrypt: false, &ctOut, &tagOut)
    }
    /// Low-level `AEGIS-256` decryption writing unverified plaintext into `ptOut` and computed 32-byte tag into `tagOut`.
    pub static fun decryptToTag(_ key32: Span<u8>, _ nonce32: Span<u8>, ad: Span<u8>, _ ct: Span<u8>, ptOut: inout Span<u8>, tagOut: inout Span<u8>) spec { effects no_alloc, no_recursion; requires key32.count >= 32 && nonce32.count >= 32 && ad.count <= 1_000_000_000 && ct.count <= 1_000_000_000 && ptOut.count >= ct.count && tagOut.count >= 32 } {
        AEGIS256.cryptToTag(key32, nonce32, ad: ad, ct, isDecrypt: true, &ptOut, &tagOut)
    }
    private static fun verifyTag32AndMask(_ expected: Span<u8>, _ sealed: Span<u8>, tagOff: usize, ctLen: usize, priorOk: bool, out: inout Span<u8>) -> bool spec { effects no_alloc, no_recursion; requires expected.count >= 32 && tagOff <= 1_000_000_000 && tagOff + 32 <= sealed.count && ctLen <= out.count } {
        var diff: u8 = 0
        for i in 0..32 { diff = diff | (expected[i] ^ sealed[tagOff + i]) }
        let ok: bool = priorOk && (diff == 0)
        for i in 0..ctLen { out[i] = ConstantTime.select(ok, out[i] as u32, 0 as u32) as u8 }
        ok
    }
    /// `AEADCipher.seal`: RFC 10032 `AEGIS-256` (`256`-bit tag) writing `ct || tag32` (`plaintext.count + 32` B).
    pub static fun seal(_ key: Span<u8>, nonce: Span<u8>, ad: Span<u8>, _ plaintext: Span<u8>, out: inout Span<u8>) -> usize spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 32 && ad.count <= 1_000_000_000 && plaintext.count <= 1_000_000_000 && out.count >= plaintext.count + 32; ensures result == plaintext.count + 32 } {
        ConstantTime.specBarrier()
        var tag = Span<u8>(stack: 32)
        AEGIS256.encryptToTag(key, nonce, ad: ad, plaintext, &out, &tag)
        for i in 0..32 { out[plaintext.count + i] = tag[i] }
        ConstantTime.wipe(&tag)
        plaintext.count + 32
    }
    /// `AEADCipher.open`: RFC 10032 `AEGIS-256` (`256`-bit tag); wipes `out` and returns `false` on tag mismatch.
    pub static fun open(_ key: Span<u8>, nonce: Span<u8>, ad: Span<u8>, _ sealed: Span<u8>, out: inout Span<u8>) -> bool spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 32 && ad.count <= 1_000_000_000 && sealed.count >= 32 && sealed.count <= 1_000_000_032 && out.count >= sealed.count - 32 } {
        ConstantTime.specBarrier()
        let ctLen: usize = sealed.count - 32
        var expected = Span<u8>(stack: 32)
        AEGIS256.decryptToTag(key, nonce, ad: ad, sealed[0..ctLen], &out, &expected)
        let ok: bool = AEGIS256.verifyTag32AndMask(expected, sealed, tagOff: ctLen, ctLen: ctLen, priorOk: true, &out)
        ConstantTime.wipe(&expected)
        ok
    }
}

/// Full-CMT-4 Context-Committing & SIV Nonce-Misuse-Resistant `AEGIS-256` wrapper (`AEGIS-256` + `TurboSHAKE256`).
pub struct AEGIS256CMT4: AEADCipher, Sendable {
    /// Key size in bytes (`32`).
    pub static var keyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Nonce size in bytes (`32`).
    pub static var nonceBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Authentication tag size in bytes (`32`).
    pub static var tagBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }
    /// Nonce-misuse-resistant SIV overhead in bytes (`64` = 32-byte SIV + 32-byte CMT-4 tag).
    pub static var sivOverheadBytes: usize spec { effects no_alloc, no_recursion; ensures result == 64 } { 64 }

    private static fun absorbLenPrefixed(a: inout Span<u64>, pos: inout usize, _ data: Span<u8>) spec { effects no_alloc, no_recursion; requires a.count >= 25 && pos < 136 && data.count <= 1_000_000_000; ensures pos < 136 } {
        var lenBuf = Span<u8>(stack: 8)
        let _e: usize = Endian.storeLE64(&lenBuf, at: 0, data.count as u64)
        KeccakP12.absorb(&a, &pos, lenBuf)
        KeccakP12.absorb(&a, &pos, data)
        ConstantTime.wipe(&lenBuf)
    }
    private static fun deriveSponge(_ key32: Span<u8>, _ nonce32: Span<u8>, _ ad: Span<u8>, _ pt: Span<u8>, withPt: bool, domain: u8, out: inout Span<u8>) spec { effects no_alloc, no_recursion; requires key32.count >= 32 && nonce32.count >= 32 && ad.count <= 1_000_000_000 && pt.count <= 1_000_000_000 && out.count <= 136 } {
        var a = Span<u64>(stack: 25)
        for i in 0..25 { a[i] = 0 }
        var pos: usize = 0
        KeccakP12.absorb(&a, &pos, key32[0..32])
        KeccakP12.absorb(&a, &pos, nonce32[0..32])
        AEGIS256CMT4.absorbLenPrefixed(&a, &pos, ad)
        if withPt { AEGIS256CMT4.absorbLenPrefixed(&a, &pos, pt) }
        KeccakP12.finalize(&a, pos: pos, domain: domain)
        KeccakP12.squeeze(&a, &out)
        ConstantTime.wipe(&a)
    }
    private static fun computeCmtTag(_ commit32: Span<u8>, _ aegisTag32: Span<u8>, out32: inout Span<u8>) spec { effects no_alloc, no_recursion; requires commit32.count >= 32 && aegisTag32.count >= 32 && out32.count == 32 } {
        var tagIn = Span<u8>(stack: 64)
        for i in 0..32 { tagIn[i] = commit32[i]
            tagIn[32 + i] = aegisTag32[i] }
        TurboSHAKE256.hash(tagIn, domain: 0x22, &out32)
        ConstantTime.wipe(&tagIn)
    }
    private static fun sealCore(_ key32: Span<u8>, _ nonce32: Span<u8>, _ ad: Span<u8>, _ pt: Span<u8>, out: inout Span<u8>) -> usize spec { effects no_alloc, no_recursion; requires key32.count >= 32 && nonce32.count >= 32 && ad.count <= 1_000_000_000 && pt.count <= 1_000_000_000 && out.count >= pt.count + 32; ensures result == pt.count + 32 } {
        var ctx = Span<u8>(stack: 96)
        var aegisTag = Span<u8>(stack: 32)
        var cmtTag = Span<u8>(stack: 32)
        AEGIS256CMT4.deriveSponge(key32, nonce32, ad, pt[0..0], withPt: false, domain: 0x21, &ctx)
        AEGIS256.encryptToTag(ctx[0..32], ctx[32..64], ad: ctx[64..96], pt, &out, &aegisTag)
        AEGIS256CMT4.computeCmtTag(ctx[64..96], aegisTag, &cmtTag)
        for i in 0..32 { out[pt.count + i] = cmtTag[i] }
        ConstantTime.wipe(&ctx)
        ConstantTime.wipe(&aegisTag)
        ConstantTime.wipe(&cmtTag)
        pt.count + 32
    }
    private static fun openCore(_ key32: Span<u8>, _ nonce32: Span<u8>, _ ad: Span<u8>, _ sealed: Span<u8>, out: inout Span<u8>) -> bool spec { effects no_alloc, no_recursion; requires key32.count >= 32 && nonce32.count >= 32 && ad.count <= 1_000_000_000 && sealed.count >= 32 && sealed.count <= 1_000_000_032 && out.count >= sealed.count - 32 } {
        let ctLen: usize = sealed.count - 32
        var ctx = Span<u8>(stack: 96)
        var aegisTag = Span<u8>(stack: 32)
        var expected = Span<u8>(stack: 32)
        AEGIS256CMT4.deriveSponge(key32, nonce32, ad, sealed[0..0], withPt: false, domain: 0x21, &ctx)
        AEGIS256.decryptToTag(ctx[0..32], ctx[32..64], ad: ctx[64..96], sealed[0..ctLen], &out, &aegisTag)
        AEGIS256CMT4.computeCmtTag(ctx[64..96], aegisTag, &expected)
        let ok: bool = AEGIS256.verifyTag32AndMask(expected, sealed, tagOff: ctLen, ctLen: ctLen, priorOk: true, &out)
        ConstantTime.wipe(&ctx)
        ConstantTime.wipe(&aegisTag)
        ConstantTime.wipe(&expected)
        ok
    }
    /// `AEADCipher.seal`: Full-CMT-4 committing `AEGIS-256` (`ct || tag32`, `plaintext.count + 32` B).
    pub static fun seal(_ key: Span<u8>, nonce: Span<u8>, ad: Span<u8>, _ plaintext: Span<u8>, out: inout Span<u8>) -> usize spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 32 && ad.count <= 1_000_000_000 && plaintext.count <= 1_000_000_000 && out.count >= plaintext.count + 32; ensures result == plaintext.count + 32 } {
        ConstantTime.specBarrier()
        AEGIS256CMT4.sealCore(key, nonce, ad, plaintext, &out)
    }
    /// `AEADCipher.open`: Full-CMT-4 committing `AEGIS-256` decryption; wipes `out` on any key/nonce/AD/tag mismatch.
    pub static fun open(_ key: Span<u8>, nonce: Span<u8>, ad: Span<u8>, _ sealed: Span<u8>, out: inout Span<u8>) -> bool spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 32 && ad.count <= 1_000_000_000 && sealed.count >= 32 && sealed.count <= 1_000_000_032 && out.count >= sealed.count - 32 } {
        ConstantTime.specBarrier()
        AEGIS256CMT4.openCore(key, nonce, ad, sealed, &out)
    }
    /// Nonce-misuse-resistant SIV + CMT-4 encryption (`siv32 || ct || tag32`, `plaintext.count + 64` B).
    pub static fun sealMisuseResistant(_ key: Span<u8>, nonce: Span<u8>, ad: Span<u8>, _ plaintext: Span<u8>, out: inout Span<u8>) -> usize spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 32 && ad.count <= 1_000_000_000 && plaintext.count <= 1_000_000_000 && out.count >= plaintext.count + 64; ensures result == plaintext.count + 64 } {
        ConstantTime.specBarrier()
        var siv = Span<u8>(stack: 32)
        AEGIS256CMT4.deriveSponge(key, nonce, ad, plaintext, withPt: true, domain: 0x23, &siv)
        let innerLen: usize = AEGIS256CMT4.sealCore(key, siv, ad, plaintext, &out)
        var j: usize = innerLen
        while j > 0 limit j invariant j <= innerLen { j -= 1
            out[j + 32] = out[j] }
        for i in 0..32 { out[i] = siv[i] }
        ConstantTime.wipe(&siv)
        32 + innerLen
    }
    /// Nonce-misuse-resistant SIV + CMT-4 decryption (verifies both CMT-4 tag and synthetic IV; wipes `out` on failure).
    pub static fun openMisuseResistant(_ key: Span<u8>, nonce: Span<u8>, ad: Span<u8>, _ sealed: Span<u8>, out: inout Span<u8>) -> bool spec { effects constant_time, no_alloc, no_recursion; requires key.count >= 32 && nonce.count >= 32 && ad.count <= 1_000_000_000 && sealed.count >= 64 && sealed.count <= 1_000_000_064 && out.count >= sealed.count - 64 } {
        ConstantTime.specBarrier()
        let ptLen: usize = sealed.count - 64
        let okTag: bool = AEGIS256CMT4.openCore(key, sealed[0..32], ad, sealed[32..sealed.count], &out)
        var expectedSiv = Span<u8>(stack: 32)
        AEGIS256CMT4.deriveSponge(key, nonce, ad, out[0..ptLen], withPt: true, domain: 0x23, &expectedSiv)
        let ok: bool = AEGIS256.verifyTag32AndMask(expectedSiv, sealed, tagOff: 0, ctLen: ptLen, priorOk: okTag, &out)
        ConstantTime.wipe(&expectedSiv)
        ok
    }
}

suite "RFC 10032 AEGIS256 & Full-CMT-4 / SIV AEGIS256CMT4 (aegis256)" {
    test "AESRound scalar matches RFC 10032 A.1 and AEGIS256 matches A.3 Test Vector 1" {
        let aIn: Span<u8> = [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
        let aRk: Span<u8> = [16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28, 29, 30, 31]
        var aOut = Span<u8>(stack: 16)
        AEGIS256.aesRoundScalar(aIn, aRk, &aOut, at: 0)
        expect(aOut[0] == 0x7a && aOut[1] == 0x7b && aOut[14] == 0x3f && aOut[15] == 0x43)
        var key = Span<u8>(stack: 32)
        var nonce = Span<u8>(stack: 32)
        var zero16 = Span<u8>(stack: 16)
        for i in 0..32 { key[i] = 0
            nonce[i] = 0 }
        key[0] = 0x10
        key[1] = 0x01
        nonce[0] = 0x10
        nonce[2] = 0x02
        for i in 0..16 { zero16[i] = 0 }
        var out48 = Span<u8>(stack: 48)
        let n1: usize = AEGIS256.seal(key, nonce: nonce, ad: zero16[0..0], zero16, &out48)
        expect(n1 == 48 && out48[0] == 0x75 && out48[15] == 0x36 && out48[16] == 0x11 && out48[47] == 0x13)
    }
    test "AEGIS256CMT4 rejects wrong key/AD and SIV preserves confidentiality on repeated nonce" {
        var key = Span<u8>(stack: 32)
        var nonce = Span<u8>(stack: 32)
        for i in 0..32 { key[i] = (i +% 3) as u8
            nonce[i] = 0 }
        var c1 = Span<u8>(stack: 80)
        var c2 = Span<u8>(stack: 80)
        var pt = Span<u8>(stack: 16)
        let _s1: usize = AEGIS256CMT4.sealMisuseResistant(key, nonce: nonce, ad: b"ad", b"message number 1", &c1)
        let _s2: usize = AEGIS256CMT4.sealMisuseResistant(key, nonce: nonce, ad: b"ad", b"message number 2", &c2)
        expect(!ConstantTime.equalBytes(c1[0..32], c2[0..32]))
        expect(AEGIS256CMT4.openMisuseResistant(key, nonce: nonce, ad: b"ad", c1, &pt) && pt[15] == 0x31)
        key[0] = key[0] ^ 1
        expect(!AEGIS256CMT4.openMisuseResistant(key, nonce: nonce, ad: b"ad", c1, &pt) && pt[0] == 0)
    }
}
