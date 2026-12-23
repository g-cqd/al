/// NIST FIPS 203 Signed 16-Bit Montgomery NTT & Branchless FO Implicit Rejection (`std/crypto/ml_kem_ntt16.al`).
///
/// ```al
/// expect(MLKEMNtt16.toCanonical(-1) == 3328)
/// expect(MLKEMNtt16.compress1(1665) == 1 && MLKEMNtt16.compress1(0) == 0)
/// ```
///
/// Closes `AL-SEC-46` and `AL-SEC-47`:
/// - Uses signed 16-bit Montgomery representation (`q = 3329`, `R = 2^16`, `QINV = -3327`) packed
///   2-per-`u32` (`Span<u32>` of 128 words = 512 bytes total — 2x denser than `u32[256]`) with
///   single-multiply fused butterflies and zero secret-dependent branches or divisions.
/// - Implements branchless arithmetic `compress1` / `decompress1` and CT-6 bitwise-mask Fujisaki-Okamoto
///   implicit rejection (`selectSharedSecret`) immune to LLVM `SelectOptimize` / `SimpleLoopUnswitch`.
proven mod al.std.crypto.ml_kem_ntt16

use al.std.crypto.constant_time

/// Signed 16-bit Montgomery arithmetic and FIPS 203 NTT / FO primitives.
pub struct MLKEMNtt16: Sendable {
    /// Kyber / ML-KEM prime modulus (`q = 3329`).
    pub static let q: i32 = 3329
    /// `q^{-1} mod 2^16` in signed 16-bit arithmetic (`-3327 == 62209 mod 65536`).
    pub static let qInv: i32 = -3327
    /// Inverse NTT scaling factor `f = 128^{-1} * R^2 mod 3329 = 1441`.
    pub static let fMont: i32 = 1441

    /// Sign-extends the low 16 bits of `x` to signed `i32` (`[-32768, 32767]`).
    private static fun sext16(_ x: i32) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        (x << 16) >> 16
    }

    /// Reads packed signed 16-bit coefficient `idx` (`0..255`) from `packed[128]` (`512` bytes total).
    pub static fun getCoeff(_ packed: Span<u32>, at idx: usize) -> i32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (idx >> 1) < packed.count
    } {
        let word: u32 = packed[idx >> 1]
        let shift = ((idx & 1) << 4) as u32
        MLKEMNtt16.sext16(((word >> shift) & 0xFFFF) as i32)
    }

    /// Stores signed 16-bit coefficient `val` into packed slot `idx` (`0..255`) of `packed[128]`.
    pub static fun setCoeff(packed: inout Span<u32>, at idx: usize, _ val: i32)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires (idx >> 1) < packed.count
    } {
        let wi: usize = idx >> 1
        let shift = ((idx & 1) << 4) as u32
        let mask: u32 = (0xFFFF as u32) << shift
        let bits: u32 = ((val as u32) & 0xFFFF) << shift
        packed[wi] = (packed[wi] & (~mask)) | bits
    }

    /// Signed Montgomery reduction: given `a` in `[-q * 2^15, q * 2^15)`, computes `a * 2^{-16} mod q` in `(-q, q)`.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun montgomeryReduce(_ a: i32) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        let t: i32 = MLKEMNtt16.sext16(a *% MLKEMNtt16.qInv)
        (a -% (t *% MLKEMNtt16.q)) >> 16
    }

    /// Signed Barrett reduction: reduces `a` to canonical centered range without division.
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun barrettReduce(_ a: i32) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        let t: i32 = ((20159 *% a +% 33_554_432) >> 26) *% MLKEMNtt16.q
        a -% t
    }

    /// Montgomery multiplication `a * b * 2^{-16} mod q`.
    pub static fun fqmul(_ a: i32, _ b: i32) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        MLKEMNtt16.montgomeryReduce(a *% b)
    }

    /// Canonicalizes signed centered residue `a` into `[0, 3328]` branchlessly using arithmetic sign mask.
    pub static fun toCanonical(_ a: i32) -> u32
    spec { effects constant_time, no_alloc, no_recursion } {
        var r: i32 = MLKEMNtt16.barrettReduce(a)
        r = r +% ((r >> 31) & MLKEMNtt16.q)
        let d: i32 = r -% MLKEMNtt16.q
        (d +% ((d >> 31) & MLKEMNtt16.q)) as u32
    }

    /// Branchless arithmetic FIPS 203 `Compress_1(x)`: maps `[0, 3328]` to `{0, 1}` with zero division (`AL-SEC-47`).
    /// `round(2 * x / 3329) mod 2 == floor(((x << 1) + 1664) * 80636 >> 28) & 1` (exact for all `0 <= x < 3329`!).
    pub static fun compress1(_ x: u32) -> u8
    spec {
        effects constant_time, no_alloc, no_recursion
        requires x < 3329
        ensures result <= 1
    } {
        let num: u64 = (((x as u64) << 1) +% 1664) *% 80_636
        ((num >> 28) & 1) as u8
    }

    /// Branchless FIPS 203 `Decompress_1(b)`: maps `0 -> 0`, `1 -> 1665 = ceil(3329/2)`.
    pub static fun decompress1(_ bit: u8) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires bit <= 1
    } {
        (0 -% ((bit & 1) as u32)) & 1665
    }

    /// CT-6 opaque-mask Fujisaki-Okamoto implicit rejection selector (`AL-SEC-47`):
    /// writes `kValid[i]` when `valid == true`, or `kReject[i]` when `valid == false`,
    /// using an opaque `ConstantTime.barrier` bitmask so LLVM `SelectOptimize` cannot insert a branch.
    pub static fun selectSharedSecret(
        valid: bool,
        _ kValid: Span<u8>,
        _ kReject: Span<u8>,
        out: inout Span<u8>
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires kValid.count >= 32 && kReject.count >= 32 && out.count >= 32
    } {
        let bit: u32 = valid ? 1 : 0
        let mask32: u32 = ConstantTime.barrier(0 -% bit)
        let mask = (mask32 & 0xFF) as u8
        let invMask: u8 = mask ^ 0xFF
        for i in 0..32 {
            out[i] = (kValid[i] & mask) | (kReject[i] & invMask)
        }
    }

    private static fun modPow17(_ exp: u32) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        var acc: i32 = 1
        var cur: i32 = 17
        var e: u32 = exp
        for _step in 0..8 {
            let take: i32 = (e & 1) != 0 ? -1 : 0
            let prod: i32 = (acc *% cur) % MLKEMNtt16.q
            acc = (prod & take) | (acc & (~take))
            cur = (cur *% cur) % MLKEMNtt16.q
            e = e >> 1
        }
        acc
    }

    private static fun bitRev7(_ x: u32) -> u32
    spec { effects constant_time, no_alloc, no_recursion } {
        var r: u32 = 0
        var v: u32 = x
        for _b in 0..7 {
            r = (r << 1) | (v & 1)
            v = v >> 1
        }
        r
    }

    /// Fills 128 Montgomery-domain twiddle factors `zetas[i] = (17^{br7(i)} * 2^16) mod 3329` packed into `u32[64]`.
    pub static fun fillMontZetas(zetas: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires zetas.count >= 64
    } {
        for i in 0..128 {
            let z: i32 = (MLKEMNtt16.modPow17(MLKEMNtt16.bitRev7(i as u32)) *% 65_536) % MLKEMNtt16.q
            let centered: i32 = z > 1664 ? (z -% MLKEMNtt16.q) : z
            MLKEMNtt16.setCoeff(&zetas, at: i, centered)
        }
    }

    /// In-place FIPS 203 Cooley-Tukey signed 16-bit Montgomery Forward NTT on `r[128]` (256 packed `i16`s).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun ntt(r: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires r.count >= 128
    } {
        var zetas = Span<u32>(stack: 64)
        MLKEMNtt16.fillMontZetas(&zetas)
        var k: usize = 1
        var half: usize = 128
        for _layer in 0..7 {
            var start: usize = 0
            for _blk in 0..128 {
                if start >= 256 {
                    break
                }
                let zeta: i32 = MLKEMNtt16.getCoeff(zetas, at: k)
                k = k +% 1
                for j in start..(start +% half) {
                    let a: i32 = MLKEMNtt16.getCoeff(r, at: j)
                    let b: i32 = MLKEMNtt16.getCoeff(r, at: j +% half)
                    let t: i32 = MLKEMNtt16.fqmul(zeta, b)
                    MLKEMNtt16.setCoeff(&r, at: j +% half, a -% t)
                    MLKEMNtt16.setCoeff(&r, at: j, a +% t)
                }
                start = start +% (half *% 2)
            }
            half = half >> 1
        }
        for i in 0..256 {
            MLKEMNtt16.setCoeff(&r, at: i, MLKEMNtt16.barrettReduce(MLKEMNtt16.getCoeff(r, at: i)))
        }
    }

    /// In-place FIPS 203 Gentleman-Sande signed 16-bit Montgomery Inverse NTT on `r[128]` (outputs `* 2^16`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun invNtt(r: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires r.count >= 128
    } {
        var zetas = Span<u32>(stack: 64)
        MLKEMNtt16.fillMontZetas(&zetas)
        var k: usize = 127
        var half: usize = 2
        for _layer in 0..7 {
            var start: usize = 0
            for _blk in 0..128 {
                if start >= 256 {
                    break
                }
                let zeta: i32 = MLKEMNtt16.getCoeff(zetas, at: k)
                k = k -% 1
                for j in start..(start +% half) {
                    let a: i32 = MLKEMNtt16.getCoeff(r, at: j)
                    let b: i32 = MLKEMNtt16.getCoeff(r, at: j +% half)
                    MLKEMNtt16.setCoeff(&r, at: j, MLKEMNtt16.barrettReduce(a +% b))
                    MLKEMNtt16.setCoeff(&r, at: j +% half, MLKEMNtt16.fqmul(zeta, b -% a))
                }
                start = start +% (half *% 2)
            }
            half = half << 1
        }
        for i in 0..256 {
            let c: i32 = MLKEMNtt16.getCoeff(r, at: i)
            MLKEMNtt16.setCoeff(&r, at: i, MLKEMNtt16.fqmul(c, MLKEMNtt16.fMont))
        }
    }
}

suite "std.crypto.ml_kem_ntt16 — Signed 16-Bit Montgomery NTT & CT-6 FO Rejection (AL-SEC-46/47)" {
    test "signed i16 Montgomery NTT -> InvNTT round-trips all 256 coefficients exactly mod 3329" {
        var poly = Span<u32>(stack: 128)
        var orig = Span<u32>(stack: 256)
        for i in 0..256 {
            let v = ((i *% 73 +% 19) % 3329) as u32
            orig[i] = v
            MLKEMNtt16.setCoeff(&poly, at: i, v as i32)
        }
        MLKEMNtt16.ntt(&poly)
        MLKEMNtt16.invNtt(&poly)
        var allMatch = true
        for i in 0..256 {
            let c: i32 = MLKEMNtt16.getCoeff(poly, at: i)
            let unscaled: u32 = MLKEMNtt16.toCanonical(MLKEMNtt16.montgomeryReduce(c))
            if unscaled != orig[i] {
                allMatch = false
            }
        }
        expect(allMatch)
    }

    test "branchless Compress_1/Decompress_1 exact across [0, 3328] & CT-6 FO implicit rejection works" {
        var compOk = true
        for x in 0..3329 {
            let got: u8 = MLKEMNtt16.compress1(x as u32)
            let want: u8 = (x >= 833 && x <= 2496) ? 1 : 0
            if got != want {
                compOk = false
            }
        }
        let d0: u32 = MLKEMNtt16.decompress1(0)
        let d1: u32 = MLKEMNtt16.decompress1(1)
        var kv = Span<u8>(stack: 32)
        var kr = Span<u8>(stack: 32)
        var out = Span<u8>(stack: 32)
        for i in 0..32 {
            kv[i] = (i as u8) +% 10
            kr[i] = (i as u8) +% 90
        }
        MLKEMNtt16.selectSharedSecret(valid: true, kv, kr, &out)
        let okValid: bool = out[0] == 10 && out[31] == 41
        MLKEMNtt16.selectSharedSecret(valid: false, kv, kr, &out)
        let okRej: bool = out[0] == 90 && out[31] == 121
        expect(compOk)
        expect(d0 == 0 && d1 == 1665)
        expect(okValid && okRej)
    }
}
