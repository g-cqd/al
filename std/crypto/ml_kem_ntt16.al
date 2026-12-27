/// NIST FIPS 203 NEON `Simd4<u32>` Signed 16-Bit Montgomery NTT & Branchless FO Implicit Rejection
/// (`std/crypto/ml_kem_ntt16.al`).
///
/// ```al
/// expect(MLKEMNtt16.toCanonical(-1) == 3328)
/// expect(MLKEMNtt16.compress1(1665) == 1 && MLKEMNtt16.compress1(0) == 0)
/// ```
///
/// Closes `AL-SEC-46`, `AL-SEC-47`, and `t625`:
/// - Uses precomputed FIPS 203 Montgomery zetas (zero runtime `% 3329` divisions!), 4-lane `Simd4<u32>`
///   vectorized Montgomery butterflies & Barrett reduction across `half >= 4`, and outer-only `PSTATE.DIT`
///   (`effects constant_time` strictly on outer entrypoints, eliminating inner-loop DIT pipeline flushes!).
/// - Implements branchless arithmetic `compress1` / `decompress1` and CT-6 bitwise-mask Fujisaki-Okamoto
///   implicit rejection (`selectSharedSecret`) immune to LLVM `SelectOptimize` / `SimpleLoopUnswitch`.
proven mod al.std.crypto.ml_kem_ntt16

use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// Signed 16-bit Montgomery arithmetic and FIPS 203 NEON `Simd4<u32>` NTT / FO primitives.
pub struct MLKEMNtt16: Sendable {
    /// Kyber / ML-KEM prime modulus (`q = 3329`).
    pub static let q: i32 = 3329
    /// `q^{-1} mod 2^16` in signed 16-bit arithmetic (`-3327 == 62209 mod 65536`).
    pub static let qInv: i32 = -3327
    /// Inverse NTT scaling factor `f = 128^{-1} * R^2 mod 3329 = 1441`.
    pub static let fMont: i32 = 1441

    /// Sign-extends the low 16 bits of `x` to signed `i32` (`[-32768, 32767]`).
    @inline(always)
    private static fun sext16(_ x: i32) -> i32
    spec { effects no_alloc, no_recursion } {
        (x << 16) >> 16
    }

    /// Reads packed signed 16-bit coefficient `idx` (`0..255`) from `packed[128]` (`512` bytes total).
    @inline(always)
    pub static fun getCoeff(_ packed: Span<u32>, at idx: usize) -> i32
    spec {
        effects no_alloc, no_recursion
        requires (idx >> 1) < packed.count
    } {
        let word: u32 = packed[idx >> 1]
        let shift = ((idx & 1) << 4) as u32
        MLKEMNtt16.sext16(((word >> shift) & 0xFFFF) as i32)
    }

    /// Stores signed 16-bit coefficient `val` into packed slot `idx` (`0..255`) of `packed[128]`.
    @inline(always)
    pub static fun setCoeff(packed: inout Span<u32>, at idx: usize, _ val: i32)
    spec {
        effects no_alloc, no_recursion
        requires (idx >> 1) < packed.count
    } {
        let wi: usize = idx >> 1
        let shift = ((idx & 1) << 4) as u32
        let mask: u32 = (0xFFFF as u32) << shift
        let bits: u32 = ((val as u32) & 0xFFFF) << shift
        packed[wi] = (packed[wi] & (~mask)) | bits
    }

    /// Signed Montgomery reduction: given `a` in `[-q * 2^15, q * 2^15)`, computes `a * 2^{-16} mod q` in `(-q, q)`.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun montgomeryReduce(_ a: i32) -> i32
    spec { effects no_alloc, no_recursion } {
        let t: i32 = MLKEMNtt16.sext16(a *% MLKEMNtt16.qInv)
        (a -% (t *% MLKEMNtt16.q)) >> 16
    }

    /// Signed Barrett reduction: reduces `a` to canonical centered range without division.
    @inline(always)
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun barrettReduce(_ a: i32) -> i32
    spec { effects no_alloc, no_recursion } {
        let t: i32 = ((20159 *% a +% 33_554_432) >> 26) *% MLKEMNtt16.q
        a -% t
    }

    /// Montgomery multiplication `a * b * 2^{-16} mod q`.
    @inline(always)
    pub static fun fqmul(_ a: i32, _ b: i32) -> i32
    spec { effects no_alloc, no_recursion } {
        MLKEMNtt16.montgomeryReduce(a *% b)
    }

    /// 4-lane NEON signed 16-bit Montgomery multiply (`a * b * 2^{-16} mod 3329`) over sign-extended `Simd4<u32>` lanes.
    @inline(always)
    private static fun fqmul4(_ va: Simd4<u32>, _ vb: Simd4<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } {
        let vQ = Simd4<u32>.splat(3329)
        let vQinv = Simd4<u32>.splat(0xFFFF_F301)
        let vMask16 = Simd4<u32>.splat(0xFFFF)
        let vSign16 = Simd4<u32>.splat(0x8000)
        let p: Simd4<u32> = va *% vb
        let t: Simd4<u32> = (((p *% vQinv) & vMask16) ^ vSign16) -% vSign16
        let diff: Simd4<u32> = p -% (t *% vQ)
        ((diff >> 16) ^ vSign16) -% vSign16
    }

    /// 4-lane NEON signed Barrett reduction (`a - floor((20159*a + 2^25)/2^26) * 3329`) over `Simd4<u32>` lanes.
    @inline(always)
    private static fun barrett4(_ va: Simd4<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } {
        let vM = Simd4<u32>.splat(20159)
        let vHalf = Simd4<u32>.splat(33_554_432)
        let v32 = Simd4<u32>.splat(32)
        let vQ = Simd4<u32>.splat(3329)
        let qv: Simd4<u32> = ((((va *% vM) +% vHalf) >> 26) ^ v32) -% v32
        va -% (qv *% vQ)
    }

    /// 8-lane 256-bit `Simd8<u32>` signed 16-bit Montgomery multiply (`a * b * 2^{-16} mod 3329`) for AVX2/RVV.
    @inline(always)
    pub static fun fqmul8(_ va: Simd8<u32>, _ vb: Simd8<u32>) -> Simd8<u32>
    spec { effects no_alloc, no_recursion } {
        let vQ = Simd8<u32>.splat(3329)
        let vQinv = Simd8<u32>.splat(0xFFFF_F301)
        let vMask16 = Simd8<u32>.splat(0xFFFF)
        let vSign16 = Simd8<u32>.splat(0x8000)
        let p: Simd8<u32> = va *% vb
        let t: Simd8<u32> = (((p *% vQinv) & vMask16) ^ vSign16) -% vSign16
        let diff: Simd8<u32> = p -% (t *% vQ)
        ((diff >> 16) ^ vSign16) -% vSign16
    }

    /// 8-lane 256-bit `Simd8<u32>` signed Barrett reduction modulo `3329` for AVX2/RVV.
    @inline(always)
    pub static fun barrett8(_ va: Simd8<u32>) -> Simd8<u32>
    spec { effects no_alloc, no_recursion } {
        let v32 = Simd8<u32>.splat(32)
        let qv: Simd8<u32> = ((((va *% Simd8<u32>.splat(20159)) +% Simd8<u32>.splat(33_554_432)) >> 26) ^ v32) -% v32
        va -% (qv *% Simd8<u32>.splat(3329))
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

    /// CT-6 opaque-mask Fujisaki-Okamoto implicit rejection selector (`AL-SEC-47`).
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

    /// Register-resident constant-time 4-lane Cooley-Tukey Forward NTT butterfly upper output `va + fqmul(vz, vb)`.
    @inline(always)
    pub static fun nttButterflyHi4(_ va: Simd4<u32>, _ vb: Simd4<u32>, _ vz: Simd4<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } { va +% MLKEMNtt16.fqmul4(vz, vb) }

    /// Register-resident constant-time 4-lane Cooley-Tukey Forward NTT butterfly lower output `va - fqmul(vz, vb)`.
    @inline(always)
    pub static fun nttButterflyLo4(_ va: Simd4<u32>, _ vb: Simd4<u32>, _ vz: Simd4<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } { va -% MLKEMNtt16.fqmul4(vz, vb) }

    /// Register-resident constant-time 4-lane Gentleman-Sande Inverse NTT butterfly upper output `barrett(va + vb)`.
    @inline(always)
    pub static fun invNttButterflyHi4(_ va: Simd4<u32>, _ vb: Simd4<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } { MLKEMNtt16.barrett4(va +% vb) }

    /// Register-resident constant-time 4-lane Gentleman-Sande Inverse NTT butterfly lower output `fqmul(vz, vb - va)`.
    @inline(always)
    pub static fun invNttButterflyLo4(_ va: Simd4<u32>, _ vb: Simd4<u32>, _ vz: Simd4<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } { MLKEMNtt16.fqmul4(vz, vb -% va) }

    @inline(always)
    private static fun loadZetasI32(out: inout Span<i32>)
    spec { effects no_alloc, no_recursion; requires out.count >= 128 } {
        let z0: Span<i32> = [
            -1044, -758, -359, -1517, 1493, 1422, 287, 202, -171, 622, 1577, 182, 962, -1202, -1474, 1468,
            573, -1325, 264, 383, -829, 1458, -1602, -130, -681, 1017, 732, 608, -1542, 411, -205, -1571,
            1223, 652, -552, 1015, -1293, 1491, -282, -1544, 516, -8, -320, -666, -1618, -1162, 126, 1469,
            -853, -90, -271, 830, 107, -1421, -247, -951, -398, 961, -1508, -725, 448, -1065, 677, -1275
        ]
        let z1: Span<i32> = [
            -1103, 430, 555, 843, -1251, 871, 1550, 105, 422, 587, 177, -235, -291, -460, 1574, 1653,
            -246, 778, 1159, -147, -777, 1483, -602, 1119, -1590, 644, -872, 349, 418, 329, -156, -75,
            817, 1097, 603, 610, 1322, -1285, -1465, 384, -1215, -136, 1218, -1335, -874, 220, -1187, -1659,
            -1185, -1530, -1278, 794, -1510, -854, -870, 478, -108, -308, 996, 991, 958, -1460, 1522, 1628
        ]
        for i in 0..64 {
            out[i] = z0[i]
            out[64 +% i] = z1[i]
        }
    }

    /// Fills 128 precomputed Montgomery-domain twiddle factors `zetas[i] = (17^{br7(i)} * 2^16) mod 3329` into `u32[64]`.
    pub static fun fillMontZetas(zetas: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires zetas.count >= 64 } {
        var z = Span<i32>(stack: 128)
        MLKEMNtt16.loadZetasI32(&z)
        for i in 0..64 {
            let lo: u32 = (z[i *% 2] as u32) & 0xFFFF
            let hi: u32 = (z[i *% 2 +% 1] as u32) & 0xFFFF
            zetas[i] = lo | (hi << 16)
        }
    }

    private static fun unpackPacked(_ r: Span<u32>, out: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires r.count >= 128 && out.count >= 256 } {
        for i in 0..128 {
            let w: u32 = r[i]
            out[i *% 2] = MLKEMNtt16.sext16((w & 0xFFFF) as i32) as u32
            out[i *% 2 +% 1] = MLKEMNtt16.sext16(((w >> 16) & 0xFFFF) as i32) as u32
        }
    }

    private static fun packBack(_ coeff: Span<u32>, r: inout Span<u32>)
    spec { effects no_alloc, no_recursion; requires r.count >= 128 && coeff.count >= 256 } {
        for i in 0..128 {
            let lo: u32 = coeff[i *% 2] & 0xFFFF
            let hi: u32 = coeff[i *% 2 +% 1] & 0xFFFF
            r[i] = lo | (hi << 16)
        }
    }

    private static fun nttVecBlock(c: inout Span<u32>, start: usize, half: usize, zetaU: u32)
    spec { effects no_alloc, no_recursion; requires c.count >= 256 && start + half * 2 <= 256 } {
        if (Target.arch == .x86_64 || Target.arch == .riscv64) && half >= 8 {
            let vz8 = Simd8<u32>.splat(zetaU)
            var j: usize = start
            let end: usize = start +% half
            while j < end limit 16 {
                let va = Simd8<u32>.load(c, j)
                let vb = Simd8<u32>.load(c, j +% half)
                let vt: Simd8<u32> = MLKEMNtt16.fqmul8(vz8, vb)
                (va -% vt).store(&c, j +% half)
                (va +% vt).store(&c, j)
                j +%= 8
            }
            return
        }
        let vz = Simd4<u32>.splat(zetaU)
        var j: usize = start
        let end: usize = start +% half
        while j < end limit 32 {
            let va: Simd4<u32> = Simd4<u32>.load(c, at: j)
            let vb: Simd4<u32> = Simd4<u32>.load(c, at: j +% half)
            MLKEMNtt16.nttButterflyLo4(va, vb, vz).store(&c, at: j +% half)
            MLKEMNtt16.nttButterflyHi4(va, vb, vz).store(&c, at: j)
            j +%= 4
        }
    }

    /// In-place FIPS 203 NEON `Simd4<u32>` Cooley-Tukey Forward NTT on `r[128]` (256 packed `i16`s).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun ntt(r: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires r.count >= 128
    } {
        var zetas = Span<i32>(stack: 128)
        MLKEMNtt16.loadZetasI32(&zetas)
        var c = Span<u32>(stack: 256)
        MLKEMNtt16.unpackPacked(r, &c)
        var k: usize = 1
        var half: usize = 128
        for _layer in 0..6 invariant half >= 4 && half <= 128 {
            var start: usize = 0
            while start < 256 limit 32 invariant start <= 256 {
                MLKEMNtt16.nttVecBlock(&c, start: start, half: half, zetaU: zetas[k & 127] as u32)
                k +%= 1
                start +%= half *% 2
            }
            half = half >> 1
        }
        // Final layer: half = 2 (64 blocks of 2 scalar butterflies)
        for blk in 0..64 {
            let start: usize = blk *% 4
            let zeta: i32 = zetas[k & 127]
            k +%= 1
            for j in start..(start +% 2) {
                let a = c[j] as i32
                let b = c[j +% 2] as i32
                let t: i32 = MLKEMNtt16.fqmul(zeta, b)
                c[j +% 2] = (a -% t) as u32
                c[j] = (a +% t) as u32
            }
        }
        if Target.arch == .x86_64 || Target.arch == .riscv64 {
            for idx in 0..32 {
                let p: usize = idx *% 8
                MLKEMNtt16.barrett8(Simd8<u32>.load(c, p)).store(&c, p)
            }
        } else {
            for idx in 0..64 {
                let p: usize = idx *% 4
                MLKEMNtt16.barrett4(Simd4<u32>.load(c, at: p)).store(&c, at: p)
            }
        }
        MLKEMNtt16.packBack(c, &r)
    }

    private static fun invNttVecBlock(c: inout Span<u32>, start: usize, half: usize, zetaU: u32)
    spec { effects no_alloc, no_recursion; requires c.count >= 256 && start + half * 2 <= 256 } {
        if (Target.arch == .x86_64 || Target.arch == .riscv64) && half >= 8 {
            let vz8 = Simd8<u32>.splat(zetaU)
            var j: usize = start
            let end: usize = start +% half
            while j < end limit 16 {
                let va = Simd8<u32>.load(c, j)
                let vb = Simd8<u32>.load(c, j +% half)
                MLKEMNtt16.barrett8(va +% vb).store(&c, j)
                MLKEMNtt16.fqmul8(vz8, vb -% va).store(&c, j +% half)
                j +%= 8
            }
            return
        }
        let vz = Simd4<u32>.splat(zetaU)
        var j: usize = start
        let end: usize = start +% half
        while j < end limit 32 {
            let va: Simd4<u32> = Simd4<u32>.load(c, at: j)
            let vb: Simd4<u32> = Simd4<u32>.load(c, at: j +% half)
            MLKEMNtt16.invNttButterflyHi4(va, vb).store(&c, at: j)
            MLKEMNtt16.invNttButterflyLo4(va, vb, vz).store(&c, at: j +% half)
            j +%= 4
        }
    }

    /// In-place FIPS 203 NEON `Simd4<u32>` Gentleman-Sande Inverse NTT on `r[128]` (outputs `* 2^16`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun invNtt(r: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires r.count >= 128
    } {
        var zetas = Span<i32>(stack: 128)
        MLKEMNtt16.loadZetasI32(&zetas)
        var c = Span<u32>(stack: 256)
        MLKEMNtt16.unpackPacked(r, &c)
        var k: usize = 127
        // First layer: half = 2 (64 blocks of 2 scalar butterflies)
        for blk in 0..64 {
            let start: usize = blk *% 4
            let zeta: i32 = zetas[k & 127]
            k -%= 1
            for j in start..(start +% 2) {
                let a = c[j] as i32
                let b = c[j +% 2] as i32
                c[j] = MLKEMNtt16.barrettReduce(a +% b) as u32
                c[j +% 2] = MLKEMNtt16.fqmul(zeta, b -% a) as u32
            }
        }
        var half: usize = 4
        for _layer in 0..6 invariant half >= 4 && half <= 128 {
            var start: usize = 0
            while start < 256 limit 32 invariant start <= 256 {
                MLKEMNtt16.invNttVecBlock(&c, start: start, half: half, zetaU: zetas[k & 127] as u32)
                k -%= 1
                start +%= half *% 2
            }
            half = half << 1
        }
        if Target.arch == .x86_64 || Target.arch == .riscv64 {
            let vf8 = Simd8<u32>.splat(1441)
            for idx in 0..32 {
                let p: usize = idx *% 8
                MLKEMNtt16.fqmul8(Simd8<u32>.load(c, p), vf8).store(&c, p)
            }
        } else {
            let vf = Simd4<u32>.splat(1441)
            for idx in 0..64 {
                let p: usize = idx *% 4
                MLKEMNtt16.fqmul4(Simd4<u32>.load(c, at: p), vf).store(&c, at: p)
            }
        }
        MLKEMNtt16.packBack(c, &r)
    }
}

suite "std.crypto.ml_kem_ntt16 — NEON Signed 16-Bit Montgomery NTT & CT-6 FO Rejection (AL-SEC-46/47)" {
    test "NEON signed i16 Montgomery NTT -> InvNTT round-trips all 256 coefficients exactly mod 3329" {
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
            if unscaled != orig[i] { allMatch = false }
        }
        // Verify 8-lane Simd8<u32> fqmul8 & barrett8 match scalar fqmul & barrettReduce bit-for-bit
        let va8 = Simd8<u32>.make(0, 1, 0 -% 1, 1441, 0 -% 1044, 3328, 0 -% 3328, 1665)
        let vb8 = Simd8<u32>.make(1441, 0 -% 1044, 3328, 1628, 0 -% 1517, 1441, 17, 0 -% 1)
        let vm8: Simd8<u32> = MLKEMNtt16.fqmul8(va8, vb8)
        let vr8: Simd8<u32> = MLKEMNtt16.barrett8(va8)
        for lane in 0..8 {
            if (vm8[lane] as i32) != MLKEMNtt16.fqmul(va8[lane] as i32, vb8[lane] as i32) { allMatch = false }
            if (vr8[lane] as i32) != MLKEMNtt16.barrettReduce(va8[lane] as i32) { allMatch = false }
        }
        expect(allMatch)
    }

    test "branchless Compress_1/Decompress_1 exact across [0, 3328] & CT-6 FO implicit rejection works" {
        var compOk = true
        for x in 0..3329 {
            let got: u8 = MLKEMNtt16.compress1(x as u32)
            let want: u8 = (x >= 833 && x <= 2496) ? 1 : 0
            if got != want { compOk = false }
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
        expect(compOk && d0 == 0 && d1 == 1665 && okValid && okRej)
    }
}
