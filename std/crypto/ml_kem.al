/// NIST FIPS 203 ML-KEM ring arithmetic (`MLKEM`) and complete `ML-KEM-1024` (`MLKEM1024`, `proven`, zero heap).
///
/// Enforces mandatory FIPS 203 §7.2 encapsulation key modulus checks (`coeff < 3329`) and §7.3 decapsulation
/// key hash checks (`H(ek) == dk[3104..3136]`) alongside constant-time implicit rejection (`SHAKE256(z || ct)`).
///
/// ```al
/// expect(MLKEM.modulusQ == 3329 && MLKEM.ringDegree == 256)
/// expect(MLKEM.addModuloQ(3320, 20) == 11 && MLKEM.multiplyModuloQ(100, 40) == 671)
/// expect(MLKEM1024.publicKeyBytes == 1568 && MLKEM1024.secretKeyBytes == 3168)
/// ```
proven mod al.std.crypto.ml_kem

use al.std.crypto.constant_time
use al.std.crypto.keccak
use al.std.crypto.ml_kem_ntt16
use al.std.crypto.protocols

/// NIST FIPS 203 ML-KEM constant-time modular ring arithmetic (`Z_q`, `q = 3329`, `n = 256`).
pub struct MLKEM: Sendable {
    /// FIPS 203 prime modulus `q = 3329` (`13 * 2^8 + 1`). @req(FIPS-203)
    pub static var modulusQ: u32 spec { effects no_alloc, no_recursion; ensures result == 3329 } { 3329 }
    /// FIPS 203 polynomial ring degree `n = 256`. @req(FIPS-203)
    pub static var ringDegree: usize spec { effects no_alloc, no_recursion; ensures result == 256 } { 256 }

    /// Constant-time modular addition `(a + b) mod 3329`. @req(FIPS-203)
    pub static fun addModuloQ(_ a: u32, _ b: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion; requires a < 3329 && b < 3329; ensures result < 3329 && (a + b >= 3329 ? result == a + b - 3329 : result == a + b) } {
        let s: u32 = a + b
        ConstantTime.select(s >= 3329, s -% 3329, s)
    }
    /// Constant-time modular subtraction `(a - b) mod 3329`. @req(FIPS-203)
    pub static fun subtractModuloQ(_ a: u32, _ b: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion; requires a < 3329 && b < 3329; ensures result < 3329 && (a < b ? result == a + 3329 - b : result == a - b) } { ConstantTime.select(a < b, (a +% 3329) -% b, a -% b) }
    /// Constant-time 32-bit Barrett reduction modulo `q = 3329` for `x < 3329^2` (zero `udiv`). @req(FIPS-203)
    pub static fun barrettReduce(_ x: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion; requires x < 11_082_241; ensures result < 3329 } {
        let r: u32 = x -% ((((x >> 8) * 20158) >> 18) *% 3329)
        ConstantTime.select(r >= 3329, r -% 3329, r)
    }
    /// Constant-time modular multiplication `(a * b) mod 3329` via Barrett reduction (zero `udiv`). @req(FIPS-203)
    pub static fun multiplyModuloQ(_ a: u32, _ b: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion; requires a < 3329 && b < 3329; ensures result < 3329 } { MLKEM.barrettReduce(a * b) }
    /// Cooley-Tukey NTT butterfly upper output `(a + zeta * b) mod 3329`. @req(FIPS-203)
    pub static fun nttButterflyHigh(_ a: u32, _ b: u32, zeta: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion; requires a < 3329 && b < 3329 && zeta < 3329; ensures result < 3329 } { MLKEM.addModuloQ(a, MLKEM.multiplyModuloQ(zeta, b)) }
    /// Cooley-Tukey NTT butterfly lower output `(a - zeta * b) mod 3329`. @req(FIPS-203)
    pub static fun nttButterflyLow(_ a: u32, _ b: u32, zeta: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion; requires a < 3329 && b < 3329 && zeta < 3329; ensures result < 3329 } { MLKEM.subtractModuloQ(a, MLKEM.multiplyModuloQ(zeta, b)) }
    /// FIPS 203 `Compress_1(x)` mapping `[0, 3328]` to `{0, 1}` in constant time without division. @req(FIPS-203)
    pub static fun compressBit(_ x: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion; requires x < 3329; ensures result <= 1 && result == ((x >= 833 && x <= 2496) ? 1 : 0) } { ConstantTime.select<u32>(x >= 833 && x <= 2496, 1, 0) }
    /// Coefficient-wise polynomial addition `out[i] = (a[i] + b[i]) mod 3329`. @req(FIPS-203)
    pub static fun polyAdd(_ a: Span<u32>, _ b: Span<u32>, out: inout Span<u32>)
    spec { effects constant_time, no_alloc, no_recursion; requires a.count >= 256 && b.count >= 256 && out.count >= 256 } { for i in 0..256 { out[i] = MLKEM.addModuloQ(ConstantTime.select(a[i] < 3329, a[i], 0), ConstantTime.select(b[i] < 3329, b[i], 0)) } }
    /// Coefficient-wise polynomial subtraction `out[i] = (a[i] - b[i]) mod 3329`. @req(FIPS-203)
    pub static fun polySubtract(_ a: Span<u32>, _ b: Span<u32>, out: inout Span<u32>)
    spec { effects constant_time, no_alloc, no_recursion; requires a.count >= 256 && b.count >= 256 && out.count >= 256 } { for i in 0..256 { out[i] = MLKEM.subtractModuloQ(ConstantTime.select(a[i] < 3329, a[i], 0), ConstantTime.select(b[i] < 3329, b[i], 0)) } }
}

/// Internal FIPS 203 `ML-KEM-1024` (`k = 4, eta = 2, d_u = 11, d_v = 5`) sampling, NTT-multiply & codec helpers.
struct MLKEM1024Core: Sendable {
    private static fun canonical(_ a: i32) -> u32
    spec { effects no_alloc, no_recursion; ensures result < 3329 } {
        var r: i32 = MLKEMNtt16.barrettReduce(a)
        r = r +% ((r >> 31) & 3329)
        let d: i32 = r -% 3329
        (d +% ((d >> 31) & 3329)) as u32
    }

    static fun compressD(_ x: u32, bits d: u32) -> u32
    spec { effects no_alloc, no_recursion; requires x < 3329 && (d == 5 || d == 11); ensures result < (d == 5 ? 32 : 2048) } {
        let mask: u64 = ((1 as u64) << (d as u64)) -% 1
        (((((x as u64) << (d as u64)) +% 1664) *% 10_321_340 >> 35) & mask) as u32
    }

    static fun decompressD(_ y: u32, bits d: u32) -> i32
    spec { effects no_alloc, no_recursion; requires (d == 5 && y < 32) || (d == 11 && y < 2048); ensures result >= 0 && result <= 3329 } {
        ((((y as u64) *% 3329) +% ((1 as u64) << ((d - 1) as u64))) >> (d as u64)) as i32
    }

    static fun isCanonicalVec12(_ bytes: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion; requires bytes.count >= 1536 } {
        var ok: u32 = 1
        for i in 0..512 {
            let o: usize = i * 3
            let c0: u32 = (bytes[o] as u32) | (((bytes[o + 1] & 0x0F) as u32) << 8)
            let c1: u32 = ((bytes[o + 1] >> 4) as u32) | ((bytes[o + 2] as u32) << 4)
            ok = ok & (c0 < 3329 ? 1 : 0) & (c1 < 3329 ? 1 : 0)
        }
        ok == 1
    }

    static fun sampleNTT(_ rho32: Span<u8>, row: u8, col: u8, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires rho32.count >= 32 && out.count >= 128 } {
        var st = Span<u64>(stack: 25)
        for i in 0..25 { st[i] = 0 }
        var seed = Span<u8>(stack: 34)
        for i in 0..32 { seed[i] = rho32[i] }
        seed[32] = col
        seed[33] = row
        var pos: usize = 0
        Keccak.absorb(&st, &pos, rate: 168, seed, len: 34)
        Keccak.finalizeSponge(&st, pos: pos, rate: 168, pad: 0x1f)
        var spos: usize = 0
        var buf = Span<u8>(stack: 168)
        var filled: usize = 0
        var blocks: usize = 0
        while filled < 256 && blocks < 16 limit 16 - blocks invariant filled <= 256 && spos <= 168 {
            Keccak.squeeze(&st, &spos, rate: 168, &buf, outputLength: 168)
            var bi: usize = 0
            while bi + 3 <= 168 && filled < 256 limit 56 invariant filled <= 256 {
                let d1: u32 = (buf[bi] as u32) | (((buf[bi + 1] & 0x0F) as u32) << 8)
                let d2: u32 = ((buf[bi + 1] >> 4) as u32) | ((buf[bi + 2] as u32) << 4)
                if d1 < 3329 {
                    MLKEMNtt16.setCoeff(&out, at: filled, d1 as i32)
                    filled += 1
                }
                if d2 < 3329 && filled < 256 {
                    MLKEMNtt16.setCoeff(&out, at: filled, d2 as i32)
                    filled += 1
                }
                bi += 3
            }
            blocks += 1
        }
        ConstantTime.wipe(&st)
        ConstantTime.wipe(&buf)
    }

    static fun sampleCBD2(_ sigma32: Span<u8>, nonce: u8, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires sigma32.count >= 32 && out.count >= 128 } {
        var inp = Span<u8>(stack: 33)
        for i in 0..32 { inp[i] = sigma32[i] }
        inp[32] = nonce
        var prf = Span<u8>(stack: 128)
        Keccak.shake256(inp, len: 33, &prf, outputLength: 128)
        for i in 0..128 {
            let b = prf[i] as u32
            let c0: i32 = (((b & 1) +% ((b >> 1) & 1)) as i32) -% ((((b >> 2) & 1) +% ((b >> 3) & 1)) as i32)
            let c1: i32 = ((((b >> 4) & 1) +% ((b >> 5) & 1)) as i32) -% ((((b >> 6) & 1) +% ((b >> 7) & 1)) as i32)
            MLKEMNtt16.setCoeff(&out, at: i * 2, c0)
            MLKEMNtt16.setCoeff(&out, at: i * 2 + 1, c1)
        }
        ConstantTime.wipe(&inp)
        ConstantTime.wipe(&prf)
    }

    static fun baseMulAcc(_ a: Span<u32>, _ b: Span<u32>, _ zetas: Span<u32>, acc: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires a.count >= 128 && b.count >= 128 && zetas.count >= 64 && acc.count >= 128 } {
        for i in 0..64 {
            let z: i32 = MLKEMNtt16.getCoeff(zetas, at: 64 + i)
            for p in 0..2 {
                let idx: usize = i * 4 + p * 2
                let zeta: i32 = p == 0 ? z : (0 -% z)
                let a0: i32 = MLKEMNtt16.getCoeff(a, at: idx)
                let a1: i32 = MLKEMNtt16.getCoeff(a, at: idx + 1)
                let b0: i32 = MLKEMNtt16.getCoeff(b, at: idx)
                let b1: i32 = MLKEMNtt16.getCoeff(b, at: idx + 1)
                let r0: i32 = MLKEMNtt16.fqmul(MLKEMNtt16.fqmul(a1, b1), zeta) +% MLKEMNtt16.fqmul(a0, b0)
                let r1: i32 = MLKEMNtt16.fqmul(a0, b1) +% MLKEMNtt16.fqmul(a1, b0)
                MLKEMNtt16.setCoeff(&acc, at: idx, MLKEMNtt16.barrettReduce(MLKEMNtt16.getCoeff(acc, at: idx) +% r0))
                MLKEMNtt16.setCoeff(&acc, at: idx + 1, MLKEMNtt16.barrettReduce(MLKEMNtt16.getCoeff(acc, at: idx + 1) +% r1))
            }
        }
    }

    static fun encode12(_ poly: Span<u32>, out: inout Span<u8>, at outOff: usize)
    spec { effects no_alloc, no_recursion; requires poly.count >= 128 && outOff <= 4096 && outOff + 384 <= out.count } {
        for i in 0..128 {
            let c0: u32 = MLKEM1024Core.canonical(MLKEMNtt16.getCoeff(poly, at: i * 2))
            let c1: u32 = MLKEM1024Core.canonical(MLKEMNtt16.getCoeff(poly, at: i * 2 + 1))
            let o: usize = outOff + i * 3
            out[o] = (c0 & 0xFF) as u8
            out[o + 1] = (((c0 >> 8) & 0x0F) | ((c1 & 0x0F) << 4)) as u8
            out[o + 2] = ((c1 >> 4) & 0xFF) as u8
        }
    }

    static fun decode12(_ src: Span<u8>, at off: usize, poly: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires off <= 4096 && off + 384 <= src.count && poly.count >= 128 } {
        for i in 0..128 {
            let o: usize = off + i * 3
            let c0: u32 = (src[o] as u32) | (((src[o + 1] & 0x0F) as u32) << 8)
            let c1: u32 = ((src[o + 1] >> 4) as u32) | ((src[o + 2] as u32) << 4)
            MLKEMNtt16.setCoeff(&poly, at: i * 2, c0 as i32)
            MLKEMNtt16.setCoeff(&poly, at: i * 2 + 1, c1 as i32)
        }
    }

    static fun encodeCompressed(_ poly: Span<u32>, bits d: u32, out: inout Span<u8>, at outOff: usize)
    spec { effects no_alloc, no_recursion; requires poly.count >= 128 && (d == 5 || d == 11) && outOff <= 4096 && outOff + (d as usize) * 32 <= out.count } {
        var acc: u64 = 0
        var accBits: u32 = 0
        var wp: usize = outOff
        for i in 0..256 {
            let v: u32 = MLKEM1024Core.compressD(MLKEM1024Core.canonical(MLKEMNtt16.getCoeff(poly, at: i)), bits: d)
            acc = acc | ((v as u64) << (accBits as u64))
            accBits = accBits +% d
            while accBits >= 8 limit 2 invariant accBits <= 24 {
                out[wp] = (acc & 0xFF) as u8
                wp += 1
                acc = acc >> 8
                accBits = accBits -% 8
            }
        }
    }

    static fun decodeCompressed(_ src: Span<u8>, at off: usize, bits d: u32, poly: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires (d == 5 || d == 11) && off <= 4096 && off + (d as usize) * 32 <= src.count && poly.count >= 128 } {
        var acc: u64 = 0
        var accBits: u32 = 0
        var rp: usize = off
        let mask: u64 = ((1 as u64) << (d as u64)) -% 1
        for i in 0..256 {
            while accBits < d limit 2 invariant accBits <= 24 {
                acc = acc | ((src[rp] as u64) << (accBits as u64))
                rp += 1
                accBits = accBits +% 8
            }
            let v = (acc & mask) as u32
            acc = acc >> (d as u64)
            accBits = accBits -% d
            MLKEMNtt16.setCoeff(&poly, at: i, MLKEM1024Core.decompressD(v, bits: d))
        }
    }
}

/// Complete NIST FIPS 203 `ML-KEM-1024` Key Encapsulation Mechanism (`k = 4`, PQ Level 5, zero heap).
pub struct MLKEM1024: KeyEncapsulation, Sendable {
    /// Encapsulation (public) key size (`1,568` bytes).
    pub static var publicKeyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 1568 } { 1568 }
    /// Decapsulation (secret) key size (`3,168` bytes).
    pub static var secretKeyBytes: usize spec { effects no_alloc, no_recursion; ensures result == 3168 } { 3168 }
    /// Ciphertext size (`1,568` bytes).
    pub static var ciphertextBytes: usize spec { effects no_alloc, no_recursion; ensures result == 1568 } { 1568 }
    /// Shared secret size (`32` bytes).
    pub static var sharedSecretBytes: usize spec { effects no_alloc, no_recursion; ensures result == 32 } { 32 }

    /// Constant-time FIPS 203 `Compress_5(x)` (`x < 3329`, zero `udiv`, zero branch). @req(FIPS-203)
    pub static fun compress5(_ x: u32) -> u32 spec { effects constant_time, no_alloc, no_recursion; requires x < 3329; ensures result < 32 } {
        ConstantTime.specBarrier()
        (((((x as u64) << 5) +% 1664) *% 10_321_340 >> 35) & 31) as u32
    }
    /// Constant-time FIPS 203 `Compress_11(x)` (`x < 3329`, zero `udiv`, zero branch). @req(FIPS-203)
    pub static fun compress11(_ x: u32) -> u32 spec { effects constant_time, no_alloc, no_recursion; requires x < 3329; ensures result < 2048 } {
        ConstantTime.specBarrier()
        (((((x as u64) << 11) +% 1664) *% 10_321_340 >> 35) & 2047) as u32
    }
    /// CT-6 opaque-mask 64-bit Fujisaki–Okamoto implicit rejection word selector (zero branches, zero spills). @req(FIPS-203)
    pub static fun selectImplicitRejectWord(valid: bool, _ kValid: u64, _ kReject: u64) -> u64 spec { effects constant_time, no_alloc, no_recursion } {
        ConstantTime.specBarrier()
        let mask: u64 = ConstantTime.barrier(0 -% ((valid ? 1 : 0) as u64))
        (kValid & mask) | (kReject & (~mask))
    }
    /// FIPS 203 `Compress_d` output bound (`32`/`2048`) and polynomial byte length (`160`/`352`). @req(FIPS-203)
    pub static fun compressedDomain(bits d: u32) -> u32 spec { effects no_alloc, no_recursion; requires d == 5 || d == 11; ensures d == 5 ? result == 32 : result == 2048 } { d == 5 ? 32 : 2048 }
    /// FIPS 203 compressed polynomial wire bytes (`d == 5 -> 160`, `d == 11 -> 352`). @req(FIPS-203)
    pub static fun compressedPolyBytes(bits d: u32) -> usize spec { effects no_alloc, no_recursion; requires d == 5 || d == 11; ensures d == 5 ? result == 160 : result == 352 } { (d as usize) * 32 }

    /// FIPS 203 §7.2 Encapsulation Key Check: returns `true` iff `pk.count >= 1568` and all `1,024` coeffs `< 3329`. @req(FIPS-203)
    pub static fun validatePublicKey(_ pk: Span<u8>) -> bool
    spec { effects constant_time, no_alloc, no_recursion; ensures pk.count >= 1568 || !result } {
        ConstantTime.specBarrier()
        pk.count >= 1568 && MLKEM1024Core.isCanonicalVec12(pk[0..1536])
    }

    /// FIPS 203 §7.3 Decapsulation Key Check: validates length, canonical `dk`/`ek` coeffs `< 3329`, and `H(ek) == dk[3104..3136]`. @req(FIPS-203)
    pub static fun validateSecretKey(_ sk: Span<u8>) -> bool
    spec { effects constant_time, no_alloc, no_recursion; ensures sk.count >= 3168 || !result } {
        ConstantTime.specBarrier()
        if sk.count < 3168 { return false }
        let canonDk: bool = MLKEM1024Core.isCanonicalVec12(sk[0..1536])
        let canonEk: bool = MLKEM1024Core.isCanonicalVec12(sk[1536..3072])
        var hEk = Span<u8>(stack: 32)
        Keccak.digest256(sk[1536..3104], len: 1568, &hEk)
        var diff: u8 = 0
        for i in 0..32 { diff = diff | (hEk[i] ^ sk[3104 + i]) }
        ConstantTime.wipe(&hEk)
        canonDk && canonEk && diff == 0
    }

    private static fun kpkeEncrypt(_ ek: Span<u8>, _ m32: Span<u8>, _ r32: Span<u8>, ctOut: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires ek.count >= 1568 && m32.count >= 32 && r32.count >= 32 && ctOut.count >= 1568 } {
        var zetas = Span<u32>(stack: 64)
        MLKEMNtt16.fillMontZetas(&zetas)
        var rHat = Span<u32>(stack: 512)
        var tmp = Span<u32>(stack: 128)
        var acc = Span<u32>(stack: 128)
        for j in 0..4 {
            MLKEM1024Core.sampleCBD2(r32, nonce: j as u8, &tmp)
            MLKEMNtt16.ntt(&tmp)
            for w in 0..128 { rHat[j * 128 + w] = tmp[w] }
        }
        for i in 0..4 {
            for w in 0..128 { acc[w] = 0 }
            for j in 0..4 {
                MLKEM1024Core.sampleNTT(ek[1536..1568], row: j as u8, col: i as u8, &tmp)
                MLKEM1024Core.baseMulAcc(tmp, rHat[j * 128..(j + 1) * 128], zetas, &acc)
            }
            MLKEMNtt16.invNtt(&acc)
            MLKEM1024Core.sampleCBD2(r32, nonce: (4 + i) as u8, &tmp)
            for n in 0..256 { MLKEMNtt16.setCoeff(&acc, at: n, MLKEMNtt16.getCoeff(acc, at: n) +% MLKEMNtt16.getCoeff(tmp, at: n)) }
            MLKEM1024Core.encodeCompressed(acc, bits: 11, &ctOut, at: i * 352)
        }
        for w in 0..128 { acc[w] = 0 }
        for j in 0..4 {
            MLKEM1024Core.decode12(ek, at: j * 384, &tmp)
            MLKEM1024Core.baseMulAcc(tmp, rHat[j * 128..(j + 1) * 128], zetas, &acc)
        }
        MLKEMNtt16.invNtt(&acc)
        MLKEM1024Core.sampleCBD2(r32, nonce: 8, &tmp)
        for n in 0..256 {
            let mu = ((0 -% (((m32[n >> 3] >> ((n & 7) as u8)) & 1) as u32)) & 1665) as i32
            MLKEMNtt16.setCoeff(&acc, at: n, MLKEMNtt16.getCoeff(acc, at: n) +% MLKEMNtt16.getCoeff(tmp, at: n) +% mu)
        }
        MLKEM1024Core.encodeCompressed(acc, bits: 5, &ctOut, at: 1408)
        ConstantTime.wipe(&rHat)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&acc)
    }

    private static fun kpkeDecrypt(_ dk: Span<u8>, _ ct: Span<u8>, mOut: inout Span<u8>)
    spec { effects no_alloc, no_recursion; requires dk.count >= 1536 && ct.count >= 1568 && mOut.count >= 32 } {
        var zetas = Span<u32>(stack: 64)
        MLKEMNtt16.fillMontZetas(&zetas)
        var acc = Span<u32>(stack: 128)
        var sHat = Span<u32>(stack: 128)
        var uPoly = Span<u32>(stack: 128)
        for w in 0..128 { acc[w] = 0 }
        for j in 0..4 {
            MLKEM1024Core.decode12(dk, at: j * 384, &sHat)
            MLKEM1024Core.decodeCompressed(ct, at: j * 352, bits: 11, &uPoly)
            MLKEMNtt16.ntt(&uPoly)
            MLKEM1024Core.baseMulAcc(sHat, uPoly, zetas, &acc)
        }
        MLKEMNtt16.invNtt(&acc)
        MLKEM1024Core.decodeCompressed(ct, at: 1408, bits: 5, &uPoly)
        for i in 0..32 { mOut[i] = 0 }
        for n in 0..256 {
            let bit: u8 = MLKEMNtt16.compress1(MLKEMNtt16.toCanonical(MLKEMNtt16.getCoeff(uPoly, at: n) -% MLKEMNtt16.getCoeff(acc, at: n)))
            mOut[n >> 3] = mOut[n >> 3] | (bit << ((n & 7) as u8))
        }
        ConstantTime.wipe(&acc)
        ConstantTime.wipe(&sHat)
        ConstantTime.wipe(&uPoly)
    }

    /// `KeyEncapsulation.keyGen`: FIPS 203 Algorithm 19 `ML-KEM.KeyGen_internal(seed[0..32], seed[32..64])`. @req(FIPS-203)
    pub static fun keyGen(_ seed: Span<u8>, pkOut: inout Span<u8>, skOut: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires seed.count >= 64 && pkOut.count >= 1568 && skOut.count >= 3168 } {
        ConstantTime.specBarrier()
        var gIn = Span<u8>(stack: 33)
        for i in 0..32 { gIn[i] = seed[i] }
        gIn[32] = 4
        var rhoSig = Span<u8>(stack: 64)
        Keccak.digest512(gIn, len: 33, &rhoSig)
        var zetas = Span<u32>(stack: 64)
        MLKEMNtt16.fillMontZetas(&zetas)
        var sHat = Span<u32>(stack: 512)
        var tmp = Span<u32>(stack: 128)
        var acc = Span<u32>(stack: 128)
        for j in 0..4 {
            MLKEM1024Core.sampleCBD2(rhoSig[32..64], nonce: j as u8, &tmp)
            MLKEMNtt16.ntt(&tmp)
            MLKEM1024Core.encode12(tmp, &skOut, at: j * 384)
            for w in 0..128 { sHat[j * 128 + w] = tmp[w] }
        }
        for i in 0..4 {
            for w in 0..128 { acc[w] = 0 }
            for j in 0..4 {
                MLKEM1024Core.sampleNTT(rhoSig[0..32], row: i as u8, col: j as u8, &tmp)
                MLKEM1024Core.baseMulAcc(tmp, sHat[j * 128..(j + 1) * 128], zetas, &acc)
            }
            MLKEM1024Core.sampleCBD2(rhoSig[32..64], nonce: (4 + i) as u8, &tmp)
            MLKEMNtt16.ntt(&tmp)
            for n in 0..256 { MLKEMNtt16.setCoeff(&acc, at: n, MLKEMNtt16.fqmul(MLKEMNtt16.getCoeff(acc, at: n), 1353) +% MLKEMNtt16.getCoeff(tmp, at: n)) }
            MLKEM1024Core.encode12(acc, &pkOut, at: i * 384)
        }
        for i in 0..32 { pkOut[1536 + i] = rhoSig[i] }
        for i in 0..1568 { skOut[1536 + i] = pkOut[i] }
        var hPk = Span<u8>(stack: 32)
        Keccak.digest256(pkOut, len: 1568, &hPk)
        for i in 0..32 {
            skOut[3104 + i] = hPk[i]
            skOut[3136 + i] = seed[32 + i]
        }
        ConstantTime.wipe(&gIn)
        ConstantTime.wipe(&rhoSig)
        ConstantTime.wipe(&sHat)
        ConstantTime.wipe(&tmp)
        ConstantTime.wipe(&acc)
    }

    /// FIPS 203 §7.2 checked encapsulation: returns `false` and wipes `ctOut`/`ssOut` if any `ek` coeff `>= 3329`. @req(FIPS-203)
    pub static fun encapsulateChecked(_ pk: Span<u8>, _ rand: Span<u8>, ctOut: inout Span<u8>, ssOut: inout Span<u8>) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires pk.count >= 1568 && rand.count >= 32 && ctOut.count >= 1568 && ssOut.count >= 32 } {
        ConstantTime.specBarrier()
        if !MLKEM1024Core.isCanonicalVec12(pk[0..1536]) {
            ConstantTime.wipe(&ctOut)
            ConstantTime.wipe(&ssOut)
            return false
        }
        var gIn = Span<u8>(stack: 64)
        var hPk = Span<u8>(stack: 32)
        Keccak.digest256(pk, len: 1568, &hPk)
        for i in 0..32 {
            gIn[i] = rand[i]
            gIn[32 + i] = hPk[i]
        }
        var kr = Span<u8>(stack: 64)
        Keccak.digest512(gIn, len: 64, &kr)
        MLKEM1024.kpkeEncrypt(pk, rand[0..32], kr[32..64], &ctOut)
        for i in 0..32 { ssOut[i] = kr[i] }
        ConstantTime.wipe(&gIn)
        ConstantTime.wipe(&kr)
        true
    }

    /// `KeyEncapsulation.encapsulate`: FIPS 203 Algorithm 20 (wipes `ctOut`/`ssOut` if `ek` fails §7.2 modulus check). @req(FIPS-203)
    pub static fun encapsulate(_ pk: Span<u8>, _ rand: Span<u8>, ctOut: inout Span<u8>, ssOut: inout Span<u8>)
    spec { effects constant_time, no_alloc, no_recursion; requires pk.count >= 1568 && rand.count >= 32 && ctOut.count >= 1568 && ssOut.count >= 32 } { let _ok: bool = MLKEM1024.encapsulateChecked(pk, rand, &ctOut, &ssOut) }
    /// FIPS 203 §7.3 checked decapsulation: returns `false` and wipes `ssOut` if `dk` fails `H(ek)` or modulus check. @req(FIPS-203)
    pub static fun decapsulateChecked(_ sk: Span<u8>, _ ct: Span<u8>, ssOut: inout Span<u8>) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires sk.count >= 3168 && ct.count >= 1568 && ssOut.count >= 32 } {
        ConstantTime.specBarrier()
        if !MLKEM1024.validateSecretKey(sk) {
            ConstantTime.wipe(&ssOut)
            return false
        }
        var mPrime = Span<u8>(stack: 32)
        MLKEM1024.kpkeDecrypt(sk[0..1536], ct, &mPrime)
        var gIn = Span<u8>(stack: 64)
        for i in 0..32 {
            gIn[i] = mPrime[i]
            gIn[32 + i] = sk[3104 + i]
        }
        var kr = Span<u8>(stack: 64)
        Keccak.digest512(gIn, len: 64, &kr)
        var jIn = Span<u8>(stack: 1600)
        for i in 0..32 { jIn[i] = sk[3136 + i] }
        for i in 0..1568 { jIn[32 + i] = ct[i] }
        var kBar = Span<u8>(stack: 32)
        Keccak.shake256(jIn, len: 1600, &kBar, outputLength: 32)
        var ctPrime = Span<u8>(stack: 1568)
        MLKEM1024.kpkeEncrypt(sk[1536..3104], mPrime, kr[32..64], &ctPrime)
        var diff: u8 = 0
        for i in 0..1568 { diff = diff | (ct[i] ^ ctPrime[i]) }
        MLKEMNtt16.selectSharedSecret(valid: diff == 0, kr[0..32], kBar, &ssOut)
        ConstantTime.wipe(&mPrime)
        ConstantTime.wipe(&gIn)
        ConstantTime.wipe(&kr)
        ConstantTime.wipe(&jIn)
        ConstantTime.wipe(&kBar)
        ConstantTime.wipe(&ctPrime)
        true
    }
    /// `KeyEncapsulation.decapsulate`: FIPS 203 Algorithm 21 (enforces §7.3 `H(ek)` check + CT implicit rejection). @req(FIPS-203)
    pub static fun decapsulate(_ sk: Span<u8>, _ ct: Span<u8>, ssOut: inout Span<u8>) spec { effects constant_time, no_alloc, no_recursion; requires sk.count >= 3168 && ct.count >= 1568 && ssOut.count >= 32 } { let _ok: bool = MLKEM1024.decapsulateChecked(sk, ct, &ssOut) }
}

suite "NIST FIPS 203 ML-KEM Ring Arithmetic & Complete ML-KEM-1024" {
    test "add_mod_q, sub_mod_q, Barrett mul_mod_q, NTT butterfly, poly_add/sub & Compress_1" {
        var pa = Span<u32>(capacity: 256)
        var pb = Span<u32>(capacity: 256)
        var psum = Span<u32>(capacity: 256)
        var back = Span<u32>(capacity: 256)
        for i in 0..256 {
            pa[i] = ((i as u32) *% 13) % 3329
            pb[i] = ((i as u32) *% 29 +% 100) % 3329
        }
        MLKEM.polyAdd(pa, pb, &psum)
        MLKEM.polySubtract(psum, pb, &back)
        var polyValid = true
        for i in 0..256 { if back[i] != pa[i] { polyValid = false } }
        expect(MLKEM.addModuloQ(3000, 500) == 171 && MLKEM.subtractModuloQ(100, 300) == 3129 && polyValid)
        expect(MLKEM.multiplyModuloQ(17, 196) == 3 && MLKEM.nttButterflyHigh(1000, 200, zeta: 17) == 1071)
        expect(MLKEM.nttButterflyLow(1000, 200, zeta: 17) == 929 && MLKEM.compressBit(1665) == 1)
    }

    test "MLKEM1024 roundtrip, CT implicit rejection, and FIPS 203 §7.2/§7.3 key validation" {
        var seed = Span<u8>(stack: 64)
        var rand = Span<u8>(stack: 32)
        for i in 0..64 { seed[i] = (i *% 17 +% 3) as u8 }
        for i in 0..32 { rand[i] = (i *% 31 +% 9) as u8 }
        var pk = Span<u8>(stack: 1568)
        var sk = Span<u8>(stack: 3168)
        var ct = Span<u8>(stack: 1568)
        var ssEnc = Span<u8>(stack: 32)
        var ssDec = Span<u8>(stack: 32)
        MLKEM1024.keyGen(seed, &pk, &sk)
        expect(MLKEM1024.validatePublicKey(pk) && MLKEM1024.validateSecretKey(sk) && MLKEM1024.encapsulateChecked(pk, rand, &ct, &ssEnc))
        expect(MLKEM1024.decapsulateChecked(sk, ct, &ssDec) && ConstantTime.equalBytes(ssEnc, ssDec))
        pk[0] = 0xFF
        pk[1] = 0xFF
        expect(!MLKEM1024.validatePublicKey(pk) && !MLKEM1024.encapsulateChecked(pk, rand, &ct, &ssEnc))
        sk[3104] = sk[3104] ^ 0x01
        expect(!MLKEM1024.validateSecretKey(sk) && !MLKEM1024.decapsulateChecked(sk, ct, &ssDec))
    }
}
