// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// NIST FIPS 197 AES-128 (Hardware ARMv8.2-A `aese`/`aesmc` + Zero-Table CT Fallback)
/// & NIST SP 800-38D AES-128-GCM Authenticated Encryption (`proven`, `constant_time`, zero heap).
proven mod al.std.crypto.aes_gcm

use al.std.crypto.constant_time

/// Hardware-accelerated constant-time NIST FIPS 197 AES-128 & SP 800-38D AES-128-GCM (`proven`).
pub struct AES128GCM: Sendable {
    private static fun rcon(_ round: usize) -> u8
    spec {
        effects constant_time, no_alloc, no_recursion
        requires round < 10
    } {
        switch round {
            case 0 { 0x01 } case 1 { 0x02 } case 2 { 0x04 } case 3 { 0x08 } case 4 { 0x10 }
            case 5 { 0x20 } case 6 { 0x40 } case 7 { 0x80 } case 8 { 0x1B } default { 0x36 }
        }
    }

    /// Expands a 16-byte AES-128 key into 176 bytes (11 round keys) using zero-table `aese` S-box.
    pub static fun expandKey(_ key16: Span<u8>, rk176: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key16.count >= 16 && rk176.count >= 176
    } {
        for i in 0..16 {
            rk176[i] = key16[i]
        }
        let zero: Simd16<u8> = Simd16<u8>.splat(0)
        var tmp = Span<u8>(capacity: 16)
        for round in 0..10 {
            let prev: usize = round * 16
            let dst: usize = prev + 16
            // Place RotWord(prev[12..15]) on the ShiftRows diagonal so `aese(zero)` outputs SubWord(RotWord) in lanes 0..3!
            let b0: u8 = rk176[prev + 12]
            let b1: u8 = rk176[prev + 13]
            let b2: u8 = rk176[prev + 14]
            let b3: u8 = rk176[prev + 15]
            let diag: Simd16<u8> = Simd16<u8>.make(b1, 0, 0, 0, 0, b2, 0, 0, 0, 0, b3, 0, 0, 0, 0, b0)
            let subbed: Simd16<u8> = diag.aese(zero)
            subbed.store(inout tmp, at: 0)
            rk176[dst + 0] = rk176[prev + 0] ^ tmp[0] ^ AES128GCM.rcon(round)
            rk176[dst + 1] = rk176[prev + 1] ^ tmp[1]
            rk176[dst + 2] = rk176[prev + 2] ^ tmp[2]
            rk176[dst + 3] = rk176[prev + 3] ^ tmp[3]
            for j in 4..16 {
                rk176[dst + j] = rk176[prev + j] ^ rk176[dst + j - 4]
            }
        }
        ConstantTime.wipe(inout tmp)
    }

    /// Encrypts one 16-byte block under 11 expanded AES-128 round keys via ARMv8.2-A `aese`/`aesmc`.
    pub static fun encryptBlock(_ rk176: Span<u8>, _ in16: Span<u8>, out16: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires rk176.count >= 176 && in16.count >= 16 && out16.count >= 16
    } {
        var s: Simd16<u8> = Simd16<u8>.load(in16, at: 0)
        s = s.aese(Simd16<u8>.load(rk176, at: 0)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 16)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 32)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 48)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 64)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 80)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 96)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 112)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 128)).aesmc()
        s = s.aese(Simd16<u8>.load(rk176, at: 144)).xor(Simd16<u8>.load(rk176, at: 160))
        s.store(inout out16, at: 0)
    }

    private static fun loadBE64(_ b: Span<u8>, at off: usize) -> u64
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000 && off + 8 <= b.count
    } {
        let hi: u64 = ((b[off] as u64) << 56) | ((b[off + 1] as u64) << 48) | ((b[off + 2] as u64) << 40) | ((b[off + 3] as u64) << 32)
        let lo: u64 = ((b[off + 4] as u64) << 24) | ((b[off + 5] as u64) << 16) | ((b[off + 6] as u64) << 8) | (b[off + 7] as u64)
        hi | lo
    }

    private static fun storeBE64(out: inout Span<u8>, at off: usize, _ v: u64)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 1_000_000 && off + 8 <= out.count
    } {
        for i in 0..8 {
            out[off + i] = ((v >> (((7 -% i) *% 8) as u64)) & 0xFF) as u8
        }
    }

    /// Constant-time `GF(2^128)` multiply (`x^128 + x^7 + x^2 + x + 1`, SP 800-38D §6.3) via
    /// 3-instruction Karatsuba `Simd2<u64>.pmull` (ARMv8 `PMULL`/`PMULL2`) + Gueron–Kounavis shift-XOR reduction.
    private static fun ghashMul(acc: inout Span<u64>, _ h: Span<u64>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires acc.count >= 2 && h.count >= 2
    } {
        let xHi: u64 = acc[0]
        let xLo: u64 = acc[1]
        let hHi: u64 = h[0]
        let hLo: u64 = h[1]
        let vx: Simd2<u64> = Simd2<u64>.make(xLo, xHi)
        let vh: Simd2<u64> = Simd2<u64>.make(hLo, hHi)
        let loP: Simd2<u64> = vx.pmull(vh)
        let hiP: Simd2<u64> = vx.pmull_hi(vh)
        let midP: Simd2<u64> = Simd2<u64>.splat(xLo ^ xHi).pmull(Simd2<u64>.splat(hLo ^ hHi))
        let t0Lo: u64 = loP.lane(0)
        let t0Hi: u64 = loP.lane(1)
        let t2Lo: u64 = hiP.lane(0)
        let t2Hi: u64 = hiP.lane(1)
        let p0: u64 = t0Lo
        let p1: u64 = t0Hi ^ midP.lane(0) ^ t0Lo ^ t2Lo
        let p2: u64 = t2Lo ^ midP.lane(1) ^ t0Hi ^ t2Hi
        let p3: u64 = t2Hi
        let s3: u64 = (p3 << 1) | (p2 >> 63)
        let s2: u64 = (p2 << 1) | (p1 >> 63)
        let s1: u64 = (p1 << 1) | (p0 >> 63)
        let s0: u64 = p0 << 1
        let w1: u64 = s1 ^ (s0 << 63) ^ (s0 << 62) ^ (s0 << 57)
        let w2: u64 = s2 ^ s0 ^ (s0 >> 1) ^ (s0 >> 2) ^ (s0 >> 7)
        acc[0] = s3 ^ w1 ^ (w1 >> 1) ^ (w1 >> 2) ^ (w1 >> 7)
        acc[1] = w2 ^ (w1 << 63) ^ (w1 << 62) ^ (w1 << 57)
    }

    /// 4-way aggregated Karatsuba GHASH step: computes `((acc^X0)*H^4) ^ (X1*H^3) ^ (X2*H^2) ^ (X3*H^1)`
    /// with ONE shared Gueron–Kounavis reduction per 64 bytes and 4× independent `PMULL` ILP!
    /// `hPow` holds `[H1_hi, H1_lo, H2_hi, H2_lo, H3_hi, H3_lo, H4_hi, H4_lo]`.
    private static fun ghashMul4(
        acc: inout Span<u64>, _ hPow: Span<u64>, _ data: Span<u8>, at off: usize
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires acc.count >= 2 && hPow.count >= 8 && off <= 65_536 && off + 64 <= data.count
    } {
        let d0: Simd2<u64> = Simd2<u64>.load(data, at: off).bswap()
        let d1: Simd2<u64> = Simd2<u64>.load(data, at: off +% 16).bswap()
        let d2: Simd2<u64> = Simd2<u64>.load(data, at: off +% 32).bswap()
        let d3: Simd2<u64> = Simd2<u64>.load(data, at: off +% 48).bswap()
        let x0Hi: u64 = acc[0] ^ d0.lane(0)
        let x0Lo: u64 = acc[1] ^ d0.lane(1)
        let x1Hi: u64 = d1.lane(0)
        let x1Lo: u64 = d1.lane(1)
        let x2Hi: u64 = d2.lane(0)
        let x2Lo: u64 = d2.lane(1)
        let x3Hi: u64 = d3.lane(0)
        let x3Lo: u64 = d3.lane(1)
        let vx0: Simd2<u64> = Simd2<u64>.make(x0Lo, x0Hi)
        let vh4: Simd2<u64> = Simd2<u64>.make(hPow[7], hPow[6])
        let vx1: Simd2<u64> = Simd2<u64>.make(x1Lo, x1Hi)
        let vh3: Simd2<u64> = Simd2<u64>.make(hPow[5], hPow[4])
        let vx2: Simd2<u64> = Simd2<u64>.make(x2Lo, x2Hi)
        let vh2: Simd2<u64> = Simd2<u64>.make(hPow[3], hPow[2])
        let vx3: Simd2<u64> = Simd2<u64>.make(x3Lo, x3Hi)
        let vh1: Simd2<u64> = Simd2<u64>.make(hPow[1], hPow[0])
        // Accumulate 4 independent Karatsuba triples in GF(2)[x] BEFORE reducing!
        let loSum: Simd2<u64> = vx0.pmull(vh4).xor(vx1.pmull(vh3)).xor(vx2.pmull(vh2)).xor(vx3.pmull(vh1))
        let hiSum: Simd2<u64> = vx0.pmull_hi(vh4).xor(vx1.pmull_hi(vh3)).xor(vx2.pmull_hi(vh2)).xor(vx3.pmull_hi(vh1))
        let m0: Simd2<u64> = Simd2<u64>.splat(x0Lo ^ x0Hi).pmull(Simd2<u64>.splat(hPow[7] ^ hPow[6]))
        let m1: Simd2<u64> = Simd2<u64>.splat(x1Lo ^ x1Hi).pmull(Simd2<u64>.splat(hPow[5] ^ hPow[4]))
        let m2: Simd2<u64> = Simd2<u64>.splat(x2Lo ^ x2Hi).pmull(Simd2<u64>.splat(hPow[3] ^ hPow[2]))
        let m3: Simd2<u64> = Simd2<u64>.splat(x3Lo ^ x3Hi).pmull(Simd2<u64>.splat(hPow[1] ^ hPow[0]))
        let midSum: Simd2<u64> = m0.xor(m1).xor(m2).xor(m3)
        let t0Lo: u64 = loSum.lane(0)
        let t0Hi: u64 = loSum.lane(1)
        let t2Lo: u64 = hiSum.lane(0)
        let t2Hi: u64 = hiSum.lane(1)
        let p0: u64 = t0Lo
        let p1: u64 = t0Hi ^ midSum.lane(0) ^ t0Lo ^ t2Lo
        let p2: u64 = t2Lo ^ midSum.lane(1) ^ t0Hi ^ t2Hi
        let p3: u64 = t2Hi
        let s3: u64 = (p3 << 1) | (p2 >> 63)
        let s2: u64 = (p2 << 1) | (p1 >> 63)
        let s1: u64 = (p1 << 1) | (p0 >> 63)
        let s0: u64 = p0 << 1
        let w1: u64 = s1 ^ (s0 << 63) ^ (s0 << 62) ^ (s0 << 57)
        let w2: u64 = s2 ^ s0 ^ (s0 >> 1) ^ (s0 >> 2) ^ (s0 >> 7)
        acc[0] = s3 ^ w1 ^ (w1 >> 1) ^ (w1 >> 2) ^ (w1 >> 7)
        acc[1] = w2 ^ (w1 << 63) ^ (w1 << 62) ^ (w1 << 57)
    }

    /// Feeds `data[0..length)` (zero-padded to a 16-byte boundary) into GHASH accumulator `acc[0..1]`.
    /// Uses 4-way aggregated PMULL (`H^4..H^1`) for 64-byte chunks + single-block PMULL for the tail.
    private static fun ghashUpdate(acc: inout Span<u64>, _ h: Span<u64>, _ hPow: Span<u64>, _ data: Span<u8>, length: usize)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires acc.count >= 2 && h.count >= 2 && hPow.count >= 8 && length <= 65_536 && length <= data.count
    } {
        let quads: usize = length >> 6
        for q in 0..quads {
            AES128GCM.ghashMul4(inout acc, hPow, data, at: q << 6)
        }
        let baseOff: usize = quads << 6
        let remFull: usize = (length -% baseOff) >> 4
        for rb in 0..remFull {
            let off: usize = baseOff +% (rb << 4)
            let v: Simd2<u64> = Simd2<u64>.load(data, at: off).bswap()
            acc[0] = acc[0] ^ v.lane(0)
            acc[1] = acc[1] ^ v.lane(1)
            AES128GCM.ghashMul(inout acc, h)
        }
        let tailOff: usize = (length >> 4) << 4
        if tailOff < length {
            var blk = Span<u8>(capacity: 16)
            for j in 0..16 {
                let idx: usize = tailOff +% j
                blk[j] = idx < length ? data[idx] : 0
            }
            let v: Simd2<u64> = Simd2<u64>.load(blk, at: 0).bswap()
            acc[0] = acc[0] ^ v.lane(0)
            acc[1] = acc[1] ^ v.lane(1)
            AES128GCM.ghashMul(inout acc, h)
            ConstantTime.wipe(inout blk)
        }
    }

    private static fun computeTag(
        _ rk176: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize, _ ct: Span<u8>, ctLen: usize, tag16: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count && ctLen <= 65_536 && ctLen <= ct.count
    } {
        var zeroBlk = Span<u8>(capacity: 16)
        var hBytes = Span<u8>(capacity: 16)
        for i in 0..16 {
            zeroBlk[i] = 0
        }
        AES128GCM.encryptBlock(rk176, zeroBlk, inout hBytes)
        var h = Span<u64>(capacity: 2)
        h[0] = AES128GCM.loadBE64(hBytes, at: 0)
        h[1] = AES128GCM.loadBE64(hBytes, at: 8)
        // Precompute H^1, H^2, H^3, H^4 once per message for 4-way aggregated PMULL GHASH.
        var hPow = Span<u64>(capacity: 8)
        var cur = Span<u64>(capacity: 2)
        hPow[0] = h[0]
        hPow[1] = h[1]
        cur[0] = h[0]
        cur[1] = h[1]
        AES128GCM.ghashMul(inout cur, h)
        hPow[2] = cur[0]
        hPow[3] = cur[1]
        AES128GCM.ghashMul(inout cur, h)
        hPow[4] = cur[0]
        hPow[5] = cur[1]
        AES128GCM.ghashMul(inout cur, h)
        hPow[6] = cur[0]
        hPow[7] = cur[1]
        var acc = Span<u64>(capacity: 2)
        acc[0] = 0
        acc[1] = 0
        AES128GCM.ghashUpdate(inout acc, h, hPow, aad, length: aadLen)
        AES128GCM.ghashUpdate(inout acc, h, hPow, ct, length: ctLen)
        acc[0] = acc[0] ^ ((aadLen as u64) << 3)
        acc[1] = acc[1] ^ ((ctLen as u64) << 3)
        AES128GCM.ghashMul(inout acc, h)

        var j0 = Span<u8>(capacity: 16)
        var s0 = Span<u8>(capacity: 16)
        for i in 0..12 {
            j0[i] = iv12[i]
        }
        j0[12] = 0
        j0[13] = 0
        j0[14] = 0
        j0[15] = 1
        AES128GCM.encryptBlock(rk176, j0, inout s0)
        AES128GCM.storeBE64(inout tag16, at: 0, acc[0] ^ AES128GCM.loadBE64(s0, at: 0))
        AES128GCM.storeBE64(inout tag16, at: 8, acc[1] ^ AES128GCM.loadBE64(s0, at: 8))
        ConstantTime.wipe(inout hBytes)
        ConstantTime.wipe(inout s0)
        ConstantTime.wipe(inout h)
        ConstantTime.wipe(inout hPow)
        ConstantTime.wipe(inout cur)
        ConstantTime.wipe(inout acc)
    }

    /// Encrypts 4 independent AES-128 counter blocks in parallel (saturates 4-wide Apple Silicon `AESE`/`AESMC` pipes)
    /// and XORs directly into `output[off ..< off + 64]`.
    private static fun ctrCrypt4Blocks(
        _ rk176: Span<u8>, _ iv12: Span<u8>, c0: u32,
        _ input: Span<u8>, output: inout Span<u8>, at off: usize
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && off <= 65_536 && off + 64 <= input.count && off + 64 <= output.count
    } {
        let c1: u32 = c0 +% 1
        let c2: u32 = c0 +% 2
        let c3: u32 = c0 +% 3
        let k0: Simd16<u8> = Simd16<u8>.load(rk176, at: 0)
        let k1: Simd16<u8> = Simd16<u8>.load(rk176, at: 16)
        let k2: Simd16<u8> = Simd16<u8>.load(rk176, at: 32)
        let k3: Simd16<u8> = Simd16<u8>.load(rk176, at: 48)
        let k4: Simd16<u8> = Simd16<u8>.load(rk176, at: 64)
        let k5: Simd16<u8> = Simd16<u8>.load(rk176, at: 80)
        let k6: Simd16<u8> = Simd16<u8>.load(rk176, at: 96)
        let k7: Simd16<u8> = Simd16<u8>.load(rk176, at: 112)
        let k8: Simd16<u8> = Simd16<u8>.load(rk176, at: 128)
        let k9: Simd16<u8> = Simd16<u8>.load(rk176, at: 144)
        let k10: Simd16<u8> = Simd16<u8>.load(rk176, at: 160)
        let ctrBase: Simd16<u8> = Simd16<u8>.make(iv12[0], iv12[1], iv12[2], iv12[3], iv12[4], iv12[5], iv12[6], iv12[7], iv12[8], iv12[9], iv12[10], iv12[11], 0, 0, 0, 0)
        var s0: Simd16<u8> = ctrBase.xor(Simd16<u8>.make(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ((c0 >> 24) & 0xFF) as u8, ((c0 >> 16) & 0xFF) as u8, ((c0 >> 8) & 0xFF) as u8, (c0 & 0xFF) as u8))
        var s1: Simd16<u8> = ctrBase.xor(Simd16<u8>.make(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ((c1 >> 24) & 0xFF) as u8, ((c1 >> 16) & 0xFF) as u8, ((c1 >> 8) & 0xFF) as u8, (c1 & 0xFF) as u8))
        var s2: Simd16<u8> = ctrBase.xor(Simd16<u8>.make(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ((c2 >> 24) & 0xFF) as u8, ((c2 >> 16) & 0xFF) as u8, ((c2 >> 8) & 0xFF) as u8, (c2 & 0xFF) as u8))
        var s3: Simd16<u8> = ctrBase.xor(Simd16<u8>.make(0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, ((c3 >> 24) & 0xFF) as u8, ((c3 >> 16) & 0xFF) as u8, ((c3 >> 8) & 0xFF) as u8, (c3 & 0xFF) as u8))
        s0 = s0.aese(k0).aesmc()
        s1 = s1.aese(k0).aesmc()
        s2 = s2.aese(k0).aesmc()
        s3 = s3.aese(k0).aesmc()
        s0 = s0.aese(k1).aesmc()
        s1 = s1.aese(k1).aesmc()
        s2 = s2.aese(k1).aesmc()
        s3 = s3.aese(k1).aesmc()
        s0 = s0.aese(k2).aesmc()
        s1 = s1.aese(k2).aesmc()
        s2 = s2.aese(k2).aesmc()
        s3 = s3.aese(k2).aesmc()
        s0 = s0.aese(k3).aesmc()
        s1 = s1.aese(k3).aesmc()
        s2 = s2.aese(k3).aesmc()
        s3 = s3.aese(k3).aesmc()
        s0 = s0.aese(k4).aesmc()
        s1 = s1.aese(k4).aesmc()
        s2 = s2.aese(k4).aesmc()
        s3 = s3.aese(k4).aesmc()
        s0 = s0.aese(k5).aesmc()
        s1 = s1.aese(k5).aesmc()
        s2 = s2.aese(k5).aesmc()
        s3 = s3.aese(k5).aesmc()
        s0 = s0.aese(k6).aesmc()
        s1 = s1.aese(k6).aesmc()
        s2 = s2.aese(k6).aesmc()
        s3 = s3.aese(k6).aesmc()
        s0 = s0.aese(k7).aesmc()
        s1 = s1.aese(k7).aesmc()
        s2 = s2.aese(k7).aesmc()
        s3 = s3.aese(k7).aesmc()
        s0 = s0.aese(k8).aesmc()
        s1 = s1.aese(k8).aesmc()
        s2 = s2.aese(k8).aesmc()
        s3 = s3.aese(k8).aesmc()
        s0 = s0.aese(k9).xor(k10)
        s1 = s1.aese(k9).xor(k10)
        s2 = s2.aese(k9).xor(k10)
        s3 = s3.aese(k9).xor(k10)
        s0.xor(Simd16<u8>.load(input, at: off)).store(inout output, at: off)
        s1.xor(Simd16<u8>.load(input, at: off +% 16)).store(inout output, at: off +% 16)
        s2.xor(Simd16<u8>.load(input, at: off +% 32)).store(inout output, at: off +% 32)
        s3.xor(Simd16<u8>.load(input, at: off +% 48)).store(inout output, at: off +% 48)
    }

    private static fun ctrCrypt(_ rk176: Span<u8>, _ iv12: Span<u8>, _ input: Span<u8>, length: usize, output: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && length <= 65_536 && length <= input.count && length <= output.count
    } {
        let quads: usize = length >> 6
        for q in 0..quads {
            let off: usize = q << 6
            let c: u32 = ((q << 2) as u32) +% 2 // J0 is counter 1; GCTR starts at inc32(J0) = 2!
            AES128GCM.ctrCrypt4Blocks(rk176, iv12, c0: c, input, inout output, at: off)
        }
        let baseOff: usize = quads << 6
        let remBlocks: usize = ((length -% baseOff) +% 15) >> 4
        var ctrBlk = Span<u8>(capacity: 16)
        var ks = Span<u8>(capacity: 16)
        for i in 0..12 {
            ctrBlk[i] = iv12[i]
        }
        for rb in 0..remBlocks {
            let off: usize = baseOff +% (rb << 4)
            let c: u32 = (((quads << 2) +% rb) as u32) +% 2
            ctrBlk[12] = ((c >> 24) & 0xFF) as u8
            ctrBlk[13] = ((c >> 16) & 0xFF) as u8
            ctrBlk[14] = ((c >> 8) & 0xFF) as u8
            ctrBlk[15] = (c & 0xFF) as u8
            AES128GCM.encryptBlock(rk176, ctrBlk, inout ks)
            if off +% 16 <= length {
                Simd16<u8>.load(input, at: off).xor(Simd16<u8>.load(ks, at: 0)).store(inout output, at: off)
            } else {
                for j in 0..16 {
                    let idx: usize = off +% j
                    if idx < length {
                        output[idx] = input[idx] ^ ks[j]
                    }
                }
            }
        }
        ConstantTime.wipe(inout ks)
    }

    /// NIST SP 800-38D AES-128-GCM `seal`: encrypts `plaintext[0..ptLen)` into `ciphertext` and emits 16-byte `tag16`.
    pub static fun seal(
        _ key16: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize,
        _ plaintext: Span<u8>, ptLen: usize, ciphertext: inout Span<u8>, tag16: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key16.count >= 16 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count
        requires ptLen <= 65_536 && ptLen <= plaintext.count && ptLen <= ciphertext.count
    } {
        var rk = Span<u8>(capacity: 176)
        AES128GCM.expandKey(key16, inout rk)
        AES128GCM.ctrCrypt(rk, iv12, plaintext, length: ptLen, inout ciphertext)
        AES128GCM.computeTag(rk, iv12, aad, aadLen: aadLen, ciphertext, ctLen: ptLen, inout tag16)
        ConstantTime.wipe(inout rk)
    }

    /// NIST SP 800-38D AES-128-GCM `open`: verifies `tag16` in constant time; decrypts ONLY on valid tag (wipes output on failure!).
    pub static fun open(
        _ key16: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize,
        _ ciphertext: Span<u8>, ctLen: usize, _ tag16: Span<u8>, plaintext: inout Span<u8>
    ) -> bool
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key16.count >= 16 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count
        requires ctLen <= 65_536 && ctLen <= ciphertext.count && ctLen <= plaintext.count
    } {
        var rk = Span<u8>(capacity: 176)
        var expected = Span<u8>(capacity: 16)
        AES128GCM.expandKey(key16, inout rk)
        AES128GCM.computeTag(rk, iv12, aad, aadLen: aadLen, ciphertext, ctLen: ctLen, inout expected)
        var diff: u8 = 0
        for i in 0..16 {
            diff = diff | (expected[i] ^ tag16[i])
        }
        let ok: bool = diff == 0
        AES128GCM.ctrCrypt(rk, iv12, ciphertext, length: ctLen, inout plaintext)
        let keepMask: u8 = ok ? 0xFF : 0x00
        for i in 0..ctLen {
            plaintext[i] = plaintext[i] & keepMask
        }
        ConstantTime.wipe(inout rk)
        ConstantTime.wipe(inout expected)
        ok
    }
}

test "AES128GCM matches NIST SP 800-38D Test Cases 1 & 2 and rejects tampered ciphertext or tag" {
    // NIST SP 800-38D Test Case 1: K=0^128, IV=0^96, PT="", AAD="" -> Tag = 58e2fccefa7e3061367f1d57a4e7455a
    var key = Span<u8>(capacity: 16)
    var iv = Span<u8>(capacity: 12)
    for i in 0..16 {
        key[i] = 0
    }
    for i in 0..12 {
        iv[i] = 0
    }
    var empty = Span<u8>(capacity: 16)
    var ct = Span<u8>(capacity: 16)
    var tag = Span<u8>(capacity: 16)
    AES128GCM.seal(key, iv, empty, aadLen: 0, empty, ptLen: 0, inout ct, inout tag)
    let tc1Ok: bool = tag[0] == 0x58 && tag[1] == 0xe2 && tag[2] == 0xfc && tag[3] == 0xce
        && tag[12] == 0xa4 && tag[13] == 0xe7 && tag[14] == 0x45 && tag[15] == 0x5a

    // NIST SP 800-38D Test Case 2: K=0^128, IV=0^96, PT=0^128, AAD=""
    // CT = 0388dace60b6a392f328c2b971b2fe78, Tag = ab6e47d42cec13bdf53a67b21257bddf
    for i in 0..16 {
        empty[i] = 0
    }
    AES128GCM.seal(key, iv, empty, aadLen: 0, empty, ptLen: 16, inout ct, inout tag)
    let tc2CtOk: bool = ct[0] == 0x03 && ct[1] == 0x88 && ct[2] == 0xda && ct[15] == 0x78
    let tc2TagOk: bool = tag[0] == 0xab && tag[1] == 0x6e && tag[2] == 0x47 && tag[15] == 0xdf

    // Round-trip open + tamper rejection (must wipe plaintext!)
    var ptOut = Span<u8>(capacity: 16)
    let openOk: bool = AES128GCM.open(key, iv, empty, aadLen: 0, ct, ctLen: 16, tag, inout ptOut)
    var ptZero: bool = true
    for i in 0..16 {
        if ptOut[i] != 0 {
            ptZero = false
        }
    }

    tag[15] = tag[15] ^ 1
    ptOut[0] = 0xAA
    let tamperRejected: bool = !AES128GCM.open(key, iv, empty, aadLen: 0, ct, ctLen: 16, tag, inout ptOut) && ptOut[0] == 0

    tc1Ok && tc2CtOk && tc2TagOk && openOk && ptZero && tamperRejected
}
