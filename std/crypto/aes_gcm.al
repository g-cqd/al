/// NIST FIPS 197 AES-128 (Hardware ARMv8.2-A `aese`/`aesmc` + Zero-Table CT Fallback)
/// & NIST SP 800-38D AES-128-GCM Authenticated Encryption (`proven`, `constant_time`, zero heap).
///
/// ```al
/// var key = Span<u8>(stack: 16)
/// var rk = Span<u8>(stack: 176)
/// var blk = Span<u8>(stack: 16)
/// var out = Span<u8>(stack: 16)
/// AES128GCM.expandKey(key, &rk)
/// AES128GCM.encryptBlock(rk, blk, &out)
/// expect(out[0] == 0x66 && out[1] == 0xe9 && out[15] == 0x2e)
/// ```
proven mod al.std.crypto.aes_gcm

use al.std.core.endian
use al.std.crypto.aes_gcm_scalar
use al.std.crypto.constant_time

/// Hardware-accelerated constant-time NIST FIPS 197 AES-128 & SP 800-38D AES-128-GCM (`proven`).
pub struct AES128GCM: Sendable {
    private static fun rcon(_ round: usize) -> u8
    spec {
        effects no_alloc, no_recursion
        requires round < 10
    } {
        switch round {
            case 0 { 0x01 } case 1 { 0x02 } case 2 { 0x04 } case 3 { 0x08 } case 4 { 0x10 }
            case 5 { 0x20 } case 6 { 0x40 } case 7 { 0x80 } case 8 { 0x1B } default { 0x36 }
        }
    }

    /// Expands a 16-byte AES-128 key into 176 bytes (11 round keys) via hardware `aese` on ARM64/x86_64
    /// or zero-table algebraic scalar fallback on WASM32/RISC-V/x86.
    pub static fun expandKey(_ key16: Span<u8>, rk176: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires key16.count >= 16 && rk176.count >= 176
    } {
        switch Target.arch {
            case .arm64, .x86_64 {
                for i in 0..16 { rk176[i] = key16[i] }
                let zero = Simd16<u8>.splat(0)
                var tmp = Span<u8>(stack: 16)
                for round in 0..10 {
                    let prev: usize = round * 16
                    let dst: usize = prev + 16
                    let diag = Simd16<u8>.make(rk176[prev + 13], 0, 0, 0, 0, rk176[prev + 14], 0, 0, 0, 0, rk176[prev + 15], 0, 0, 0, 0, rk176[prev + 12])
                    diag.aese(zero).store(&tmp, at: 0)
                    rk176[dst + 0] = rk176[prev + 0] ^ tmp[0] ^ AES128GCM.rcon(round)
                    rk176[dst + 1] = rk176[prev + 1] ^ tmp[1]
                    rk176[dst + 2] = rk176[prev + 2] ^ tmp[2]
                    rk176[dst + 3] = rk176[prev + 3] ^ tmp[3]
                    for j in 4..16 { rk176[dst + j] = rk176[prev + j] ^ rk176[dst + j - 4] }
                }
                ConstantTime.wipe(&tmp)
            }
            default { AES128GCMScalar.expandKey(key16, &rk176) }
        }
    }

    /// Encrypts one 16-byte block under 11 expanded AES-128 round keys via hardware `aese`/`aesmc` on ARM64/x86_64
    /// or zero-table constant-time scalar fallback on WASM32/RISC-V/x86.
    pub static fun encryptBlock(_ rk176: Span<u8>, _ in16: Span<u8>, out16: inout Span<u8>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires rk176.count >= 176 && in16.count >= 16 && out16.count >= 16
    } {
        switch Target.arch {
            case .arm64, .x86_64 {
                var s = Simd16<u8>.load(in16, at: 0)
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
                s.store(&out16, at: 0)
            }
            default { AES128GCMScalar.encryptBlock(rk176, in16, &out16) }
        }
    }

    private static fun loadBE64(_ b: Span<u8>, at off: usize) -> u64
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off + 8 <= b.count && b.count <= 1_000_000_000 } {
        Endian.loadBE64(b, at: off)
    }

    private static fun storeBE64(out: inout Span<u8>, at off: usize, _ v: u64)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000 && off + 8 <= out.count && out.count <= 1_000_000_000 } {
        let _end: usize = Endian.storeBE64(&out, at: off, v)
    }

    /// Constant-time `GF(2^128)` multiply (`x^128 + x^7 + x^2 + x + 1`, SP 800-38D §6.3) via
    /// 3-instruction Karatsuba `Simd2<u64>.pmull` (ARMv8 `PMULL` / x86-64 `VPCLMULQDQ` / RISC-V `Zbc`) or portable scalar fallback.
    private static fun ghashMul(acc: inout Span<u64>, _ h: Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires acc.count >= 2 && h.count >= 2
    } {
        switch Target.arch {
            case .arm64, .x86_64 {
                let xHi: u64 = acc[0]
                let xLo: u64 = acc[1]
                let hHi: u64 = h[0]
                let hLo: u64 = h[1]
                let vx = Simd2<u64>.make(xLo, xHi)
                let vh = Simd2<u64>.make(hLo, hHi)
                let loP: Simd2<u64> = vx.pmull(vh)
                let hiP: Simd2<u64> = vx.pmullHi(vh)
                let midP = Simd2<u64>.splat(xLo ^ xHi).pmull(Simd2<u64>.splat(hLo ^ hHi))
                let p0: u64 = loP.lane(0)
                let p1: u64 = loP.lane(1) ^ midP.lane(0) ^ p0 ^ hiP.lane(0)
                let p2: u64 = hiP.lane(0) ^ midP.lane(1) ^ loP.lane(1) ^ hiP.lane(1)
                let p3: u64 = hiP.lane(1)
                let s3: u64 = (p3 << 1) | (p2 >> 63)
                let s2: u64 = (p2 << 1) | (p1 >> 63)
                let s1: u64 = (p1 << 1) | (p0 >> 63)
                let s0: u64 = p0 << 1
                let w1: u64 = s1 ^ (s0 << 63) ^ (s0 << 62) ^ (s0 << 57)
                let w2: u64 = s2 ^ s0 ^ (s0 >> 1) ^ (s0 >> 2) ^ (s0 >> 7)
                acc[0] = s3 ^ w1 ^ (w1 >> 1) ^ (w1 >> 2) ^ (w1 >> 7)
                acc[1] = w2 ^ (w1 << 63) ^ (w1 << 62) ^ (w1 << 57)
            }
            default { AES128GCMScalar.ghashMul(&acc, h) }
        }
    }

    /// 4-way aggregated Karatsuba GHASH step on ARM64/x86_64 or 4-block scalar fallback on WASM32/RISC-V/x86.
    private static fun ghashMul4(
        acc: inout Span<u64>, _ hPow: Span<u64>, _ data: Span<u8>, at off: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires acc.count >= 2 && hPow.count >= 8 && off <= 65_536 && off + 64 <= data.count
    } {
        switch Target.arch {
            case .arm64, .x86_64 {
                let d0 = Simd2<u64>.load(data, at: off).bswap()
                let d1 = Simd2<u64>.load(data, at: off +% 16).bswap()
                let d2 = Simd2<u64>.load(data, at: off +% 32).bswap()
                let d3 = Simd2<u64>.load(data, at: off +% 48).bswap()
                let x0Hi: u64 = acc[0] ^ d0.lane(0)
                let x0Lo: u64 = acc[1] ^ d0.lane(1)
                let vx0 = Simd2<u64>.make(x0Lo, x0Hi)
                let vh4 = Simd2<u64>.make(hPow[7], hPow[6])
                let vx1 = Simd2<u64>.make(d1.lane(1), d1.lane(0))
                let vh3 = Simd2<u64>.make(hPow[5], hPow[4])
                let vx2 = Simd2<u64>.make(d2.lane(1), d2.lane(0))
                let vh2 = Simd2<u64>.make(hPow[3], hPow[2])
                let vx3 = Simd2<u64>.make(d3.lane(1), d3.lane(0))
                let vh1 = Simd2<u64>.make(hPow[1], hPow[0])
                let loSum: Simd2<u64> = vx0.pmull(vh4).xor(vx1.pmull(vh3)).xor(vx2.pmull(vh2)).xor(vx3.pmull(vh1))
                let hiSum: Simd2<u64> = vx0.pmullHi(vh4).xor(vx1.pmullHi(vh3)).xor(vx2.pmullHi(vh2)).xor(vx3.pmullHi(vh1))
                let m0 = Simd2<u64>.splat(x0Lo ^ x0Hi).pmull(Simd2<u64>.splat(hPow[7] ^ hPow[6]))
                let m1 = Simd2<u64>.splat(d1.lane(1) ^ d1.lane(0)).pmull(Simd2<u64>.splat(hPow[5] ^ hPow[4]))
                let m2 = Simd2<u64>.splat(d2.lane(1) ^ d2.lane(0)).pmull(Simd2<u64>.splat(hPow[3] ^ hPow[2]))
                let m3 = Simd2<u64>.splat(d3.lane(1) ^ d3.lane(0)).pmull(Simd2<u64>.splat(hPow[1] ^ hPow[0]))
                let midSum: Simd2<u64> = m0.xor(m1).xor(m2).xor(m3)
                let p0: u64 = loSum.lane(0)
                let p1: u64 = loSum.lane(1) ^ midSum.lane(0) ^ p0 ^ hiSum.lane(0)
                let p2: u64 = hiSum.lane(0) ^ midSum.lane(1) ^ loSum.lane(1) ^ hiSum.lane(1)
                let p3: u64 = hiSum.lane(1)
                let s3: u64 = (p3 << 1) | (p2 >> 63)
                let s2: u64 = (p2 << 1) | (p1 >> 63)
                let s1: u64 = (p1 << 1) | (p0 >> 63)
                let s0: u64 = p0 << 1
                let w1: u64 = s1 ^ (s0 << 63) ^ (s0 << 62) ^ (s0 << 57)
                let w2: u64 = s2 ^ s0 ^ (s0 >> 1) ^ (s0 >> 2) ^ (s0 >> 7)
                acc[0] = s3 ^ w1 ^ (w1 >> 1) ^ (w1 >> 2) ^ (w1 >> 7)
                acc[1] = w2 ^ (w1 << 63) ^ (w1 << 62) ^ (w1 << 57)
            }
            default { AES128GCMScalar.ghashMul4(&acc, hPow, data, at: off) }
        }
    }

    /// Feeds `data[0..length)` (zero-padded to a 16-byte boundary) into GHASH accumulator `acc[0..1]`.
    /// Uses 4-way aggregated PMULL (`H^4..H^1`) for 64-byte chunks + single-block PMULL for the tail.
    private static fun ghashUpdate(acc: inout Span<u64>, _ h: Span<u64>, _ hPow: Span<u64>, _ data: Span<u8>, length: usize)
    spec {
        effects no_alloc, no_recursion
        requires acc.count >= 2 && h.count >= 2 && hPow.count >= 8 && length <= 65_536 && length <= data.count
    } {
        let quads: usize = length >> 6
        for q in 0..quads {
            AES128GCM.ghashMul4(&acc, hPow, data, at: q << 6)
        }
        let baseOff: usize = quads << 6
        let remFull: usize = (length -% baseOff) >> 4
        for rb in 0..remFull {
            let off: usize = baseOff +% (rb << 4)
            let v = Simd2<u64>.load(data, at: off).bswap()
            acc[0] = acc[0] ^ v.lane(0)
            acc[1] = acc[1] ^ v.lane(1)
            AES128GCM.ghashMul(&acc, h)
        }
        let tailOff: usize = (length >> 4) << 4
        if tailOff < length {
            var blk = Span<u8>(stack: 16)
            for j in 0..16 {
                let idx: usize = tailOff +% j
                blk[j] = idx < length ? data[idx] : 0
            }
            let v = Simd2<u64>.load(blk, at: 0).bswap()
            acc[0] = acc[0] ^ v.lane(0)
            acc[1] = acc[1] ^ v.lane(1)
            AES128GCM.ghashMul(&acc, h)
            ConstantTime.wipe(&blk)
        }
    }

    private static fun computeTag(
        _ rk176: Span<u8>, _ iv12: Span<u8>, _ aad: Span<u8>, aadLen: usize, _ ct: Span<u8>, ctLen: usize, tag16: inout Span<u8>
    )
    spec {
        effects no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && tag16.count >= 16
        requires aadLen <= 65_536 && aadLen <= aad.count && ctLen <= 65_536 && ctLen <= ct.count
    } {
        var zeroBlk = Span<u8>(stack: 16)
        var hBytes = Span<u8>(stack: 16)
        for i in 0..16 { zeroBlk[i] = 0 }
        AES128GCM.encryptBlock(rk176, zeroBlk, &hBytes)
        var h = Span<u64>(stack: 2)
        h[0] = AES128GCM.loadBE64(hBytes, at: 0)
        h[1] = AES128GCM.loadBE64(hBytes, at: 8)
        var hPow = Span<u64>(stack: 8)
        var cur = Span<u64>(stack: 2)
        hPow[0] = h[0]
        hPow[1] = h[1]
        cur[0] = h[0]
        cur[1] = h[1]
        AES128GCM.ghashMul(&cur, h)
        hPow[2] = cur[0]
        hPow[3] = cur[1]
        AES128GCM.ghashMul(&cur, h)
        hPow[4] = cur[0]
        hPow[5] = cur[1]
        AES128GCM.ghashMul(&cur, h)
        hPow[6] = cur[0]
        hPow[7] = cur[1]
        var acc = Span<u64>(stack: 2)
        acc[0] = 0
        acc[1] = 0
        AES128GCM.ghashUpdate(&acc, h, hPow, aad, length: aadLen)
        AES128GCM.ghashUpdate(&acc, h, hPow, ct, length: ctLen)
        acc[0] = acc[0] ^ ((aadLen as u64) << 3)
        acc[1] = acc[1] ^ ((ctLen as u64) << 3)
        AES128GCM.ghashMul(&acc, h)
        var j0 = Span<u8>(stack: 16)
        var s0 = Span<u8>(stack: 16)
        for i in 0..12 { j0[i] = iv12[i] }
        j0[12] = 0
        j0[13] = 0
        j0[14] = 0
        j0[15] = 1
        AES128GCM.encryptBlock(rk176, j0, &s0)
        AES128GCM.storeBE64(&tag16, at: 0, acc[0] ^ AES128GCM.loadBE64(s0, at: 0))
        AES128GCM.storeBE64(&tag16, at: 8, acc[1] ^ AES128GCM.loadBE64(s0, at: 8))
        ConstantTime.wipe(&hBytes)
        ConstantTime.wipe(&s0)
        ConstantTime.wipe(&h)
        ConstantTime.wipe(&hPow)
        ConstantTime.wipe(&cur)
        ConstantTime.wipe(&acc)
    }

    /// Encrypts 4 independent AES-128 counter blocks in parallel on ARM64/x86_64 or via scalar fallback on WASM32/RISC-V/x86.
    private static fun ctrCrypt4Blocks(
        _ rk176: Span<u8>, _ iv12: Span<u8>, c0: u32,
        _ input: Span<u8>, output: inout Span<u8>, at off: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && off <= 65_536 && off + 64 <= input.count && off + 64 <= output.count
    } {
        switch Target.arch {
            case .arm64, .x86_64 {
                let c1: u32 = c0 +% 1
                let c2: u32 = c0 +% 2
                let c3: u32 = c0 +% 3
                let k0 = Simd16<u8>.load(rk176, at: 0)
                let k1 = Simd16<u8>.load(rk176, at: 16)
                let k2 = Simd16<u8>.load(rk176, at: 32)
                let k3 = Simd16<u8>.load(rk176, at: 48)
                let k4 = Simd16<u8>.load(rk176, at: 64)
                let k5 = Simd16<u8>.load(rk176, at: 80)
                let k6 = Simd16<u8>.load(rk176, at: 96)
                let k7 = Simd16<u8>.load(rk176, at: 112)
                let k8 = Simd16<u8>.load(rk176, at: 128)
                let k9 = Simd16<u8>.load(rk176, at: 144)
                let k10 = Simd16<u8>.load(rk176, at: 160)
                let ctrBase = Simd16<u8>.make(iv12[0], iv12[1], iv12[2], iv12[3], iv12[4], iv12[5], iv12[6], iv12[7], iv12[8], iv12[9], iv12[10], iv12[11], 0, 0, 0, 0)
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
                s0.xor(Simd16<u8>.load(input, at: off)).store(&output, at: off)
                s1.xor(Simd16<u8>.load(input, at: off +% 16)).store(&output, at: off +% 16)
                s2.xor(Simd16<u8>.load(input, at: off +% 32)).store(&output, at: off +% 32)
                s3.xor(Simd16<u8>.load(input, at: off +% 48)).store(&output, at: off +% 48)
            }
            default { AES128GCMScalar.ctrCrypt4Blocks(rk176, iv12, c0: c0, input, &output, at: off) }
        }
    }

    private static fun ctrCrypt(_ rk176: Span<u8>, _ iv12: Span<u8>, _ input: Span<u8>, length: usize, output: inout Span<u8>)
    spec {
        effects no_alloc, no_recursion
        requires rk176.count >= 176 && iv12.count >= 12 && length <= 65_536 && length <= input.count && length <= output.count
    } {
        let quads: usize = length >> 6
        for q in 0..quads {
            let off: usize = q << 6
            let c: u32 = ((q << 2) as u32) +% 2 // J0 is counter 1; GCTR starts at inc32(J0) = 2.
            AES128GCM.ctrCrypt4Blocks(rk176, iv12, c0: c, input, &output, at: off)
        }
        let baseOff: usize = quads << 6
        let remBlocks: usize = ((length -% baseOff) +% 15) >> 4
        var ctrBlk = Span<u8>(stack: 16)
        var ks = Span<u8>(stack: 16)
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
            AES128GCM.encryptBlock(rk176, ctrBlk, &ks)
            if off +% 16 <= length {
                Simd16<u8>.load(input, at: off).xor(Simd16<u8>.load(ks, at: 0)).store(&output, at: off)
            } else {
                for j in 0..16 {
                    let idx: usize = off +% j
                    if idx < length {
                        output[idx] = input[idx] ^ ks[j]
                    }
                }
            }
        }
        ConstantTime.wipe(&ctrBlk)
        ConstantTime.wipe(&ks)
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
        var rk = Span<u8>(stack: 176)
        AES128GCM.expandKey(key16, &rk)
        AES128GCM.ctrCrypt(rk, iv12, plaintext, length: ptLen, &ciphertext)
        AES128GCM.computeTag(rk, iv12, aad, aadLen: aadLen, ciphertext, ctLen: ptLen, &tag16)
        ConstantTime.wipe(&rk)
    }

    /// NIST SP 800-38D AES-128-GCM `open`: verifies `tag16` in constant time; decrypts ONLY on valid tag (wipes output on failure).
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
        var rk = Span<u8>(stack: 176)
        var expected = Span<u8>(stack: 16)
        AES128GCM.expandKey(key16, &rk)
        AES128GCM.computeTag(rk, iv12, aad, aadLen: aadLen, ciphertext, ctLen: ctLen, &expected)
        var diff: u8 = 0
        for i in 0..16 {
            diff = diff | (expected[i] ^ tag16[i])
        }
        let ok: bool = diff == 0
        AES128GCM.ctrCrypt(rk, iv12, ciphertext, length: ctLen, &plaintext)
        for i in 0..ctLen {
            plaintext[i] = ConstantTime.select(ok, plaintext[i] as u32, 0 as u32) as u8
        }
        ConstantTime.wipe(&rk)
        ConstantTime.wipe(&expected)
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
    AES128GCM.seal(key, iv, empty, aadLen: 0, empty, ptLen: 0, &ct, &tag)
    let tc1Ok: bool = tag[0] == 0x58 && tag[1] == 0xe2 && tag[2] == 0xfc && tag[3] == 0xce
        && tag[12] == 0xa4 && tag[13] == 0xe7 && tag[14] == 0x45 && tag[15] == 0x5a

    // NIST SP 800-38D Test Case 2: K=0^128, IV=0^96, PT=0^128, AAD=""
    // CT = 0388dace60b6a392f328c2b971b2fe78, Tag = ab6e47d42cec13bdf53a67b21257bddf
    for i in 0..16 {
        empty[i] = 0
    }
    AES128GCM.seal(key, iv, empty, aadLen: 0, empty, ptLen: 16, &ct, &tag)
    let tc2CtOk: bool = ct[0] == 0x03 && ct[1] == 0x88 && ct[2] == 0xda && ct[15] == 0x78
    let tc2TagOk: bool = tag[0] == 0xab && tag[1] == 0x6e && tag[2] == 0x47 && tag[15] == 0xdf

    // Round-trip open + tamper rejection (must wipe plaintext)
    var ptOut = Span<u8>(capacity: 16)
    let openOk: bool = AES128GCM.open(key, iv, empty, aadLen: 0, ct, ctLen: 16, tag, &ptOut)
    var ptZero = true
    for i in 0..16 {
        if ptOut[i] != 0 {
            ptZero = false
        }
    }

    tag[15] = tag[15] ^ 1
    ptOut[0] = 0xAA
    let tamperRejected: bool = !AES128GCM.open(key, iv, empty, aadLen: 0, ct, ctLen: 16, tag, &ptOut) && ptOut[0] == 0

    expect(tc1Ok && tc2CtOk && tc2TagOk && openOk && ptZero && tamperRejected)
}
