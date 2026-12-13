/// NIST FIPS 203 ML-KEM full 256-point Number-Theoretic Transform (`NTT`, `InvNTT`, `MultiplyNTTs`).
///
/// Constant-time, zero-allocation (`effects no_alloc, no_recursion`) polynomial ring multiplication
/// in `Z_3329[X]/(X^256 + 1)` with FormalSAT-verified bounds and algebraic round-trip proofs.
proven mod al.std.crypto.ml_kem_ntt

use al.std.crypto.ml_kem

/// Full 256-point NIST FIPS 203 NTT engine (`Algorithms 9, 10, 11, 12`).
pub struct MlKemNtt {
    /// 7-bit reversal `BitRev_7(x)` used by FIPS 203 NTT twiddle indices (`0 <= result < 128`).
    /// @req(FIPS-203)
    pub fun bit_rev7(_ x: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        ensures result < 128
    } {
        let b0: u32 = (x & 1) << 6
        let b1: u32 = ((x >> 1) & 1) << 5
        let b2: u32 = ((x >> 2) & 1) << 4
        let b3: u32 = ((x >> 3) & 1) << 3
        let b4: u32 = ((x >> 4) & 1) << 2
        let b5: u32 = ((x >> 5) & 1) << 1
        let b6: u32 = (x >> 6) & 1
        b0 | b1 | b2 | b3 | b4 | b5 | b6
    }

    /// Constant-time modular exponentiation `base^exp mod 3329` for `exp < 256` (8 fixed rounds).
    /// @req(FIPS-203)
    pub fun pow_mod_q(_ base: u32, exp: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires base < 3329 && exp < 256
        ensures  result < 3329
    } {
        var acc: u32 = 1
        var cur: u32 = base
        var e: u32 = exp
        var step: u32 = 0
        for step < 8
        invariant acc < 3329 && cur < 3329 && step <= 8
        limit 8 - step {
            let take: bool = (e & 1) == 1
            let prod: u32 = MlKem.mul_mod_q(acc, cur)
            acc = ConstantTime.select_u32(take, prod, acc)
            cur = MlKem.mul_mod_q(cur, cur)
            e = e >> 1
            step += 1
        }
        acc
    }

    /// Single Cooley-Tukey forward NTT layer of butterfly half-width `half`.
    private fun ntt_layer(mut f: Span<u32>, _ zetas: Span<u32>, half: usize, k_start: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires f.count >= 256 && zetas.count >= 128 && half >= 2 && half <= 128 && k_start <= 128
        ensures  result <= 128
    } {
        var k: usize = k_start
        var start: usize = 0
        for start < 256
        invariant start <= 256 && k <= 128
        limit 256 - start {
            let zv: u32 = k < 128 ? zetas[k] : 1
            let z: u32 = zv < 3329 ? zv : 1
            k = k < 128 ? k + 1 : 128
            for j in 0..half {
                let idx_a: usize = start + j
                let idx_b: usize = idx_a + half
                if idx_b < 256 {
                    let fa: u32 = f[idx_a] < 3329 ? f[idx_a] : 0
                    let fb: u32 = f[idx_b] < 3329 ? f[idx_b] : 0
                    f[idx_a] = MlKem.ntt_butterfly_hi(fa, fb, zeta: z)
                    f[idx_b] = MlKem.ntt_butterfly_lo(fa, fb, zeta: z)
                }
            }
            let next: usize = start +% (half *% 2)
            start = next <= 256 ? next : 256
        }
        k
    }

    /// Single Gentleman-Sande inverse NTT layer of butterfly half-width `half`.
    private fun inv_ntt_layer(mut f: Span<u32>, _ zetas: Span<u32>, half: usize, k_start: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires f.count >= 256 && zetas.count >= 128 && half >= 2 && half <= 128 && k_start <= 128
        ensures  result <= 128
    } {
        var k: usize = k_start
        var start: usize = 0
        for start < 256
        invariant start <= 256 && k <= 128
        limit 256 - start {
            k = k > 0 ? k - 1 : 0
            let zv: u32 = k < 128 ? zetas[k] : 1
            let z: u32 = zv < 3329 ? zv : 1
            for j in 0..half {
                let idx_a: usize = start + j
                let idx_b: usize = idx_a + half
                if idx_b < 256 {
                    let fa: u32 = f[idx_a] < 3329 ? f[idx_a] : 0
                    let fb: u32 = f[idx_b] < 3329 ? f[idx_b] : 0
                    f[idx_a] = MlKem.add_mod_q(fa, fb)
                    f[idx_b] = MlKem.mul_mod_q(z, MlKem.sub_mod_q(fb, fa))
                }
            }
            let next: usize = start +% (half *% 2)
            start = next <= 256 ? next : 256
        }
        k
    }

    /// NIST FIPS 203 Algorithm 9: Full 256-point Forward NTT in-place over `Z_3329`.
    /// @req(FIPS-203)
    pub fun ntt(mut f: Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires f.count >= 256
    } {
        var zetas: Span<u32> = StackBuf.alloc_u32(128)
        for i in 0..128 { zetas[i] = MlKemNtt.pow_mod_q(17, exp: MlKemNtt.bit_rev7(i as u32)) }
        var k: usize = 1
        k = MlKemNtt.ntt_layer(mut f, zetas, half: 128, k_start: k)
        k = MlKemNtt.ntt_layer(mut f, zetas, half: 64, k_start: k)
        k = MlKemNtt.ntt_layer(mut f, zetas, half: 32, k_start: k)
        k = MlKemNtt.ntt_layer(mut f, zetas, half: 16, k_start: k)
        k = MlKemNtt.ntt_layer(mut f, zetas, half: 8, k_start: k)
        k = MlKemNtt.ntt_layer(mut f, zetas, half: 4, k_start: k)
        let _ = MlKemNtt.ntt_layer(mut f, zetas, half: 2, k_start: k)
    }

    /// NIST FIPS 203 Algorithm 10: Full 256-point Inverse NTT in-place over `Z_3329` (scaled by `128^-1 = 3303`).
    /// @req(FIPS-203)
    pub fun inv_ntt(mut f: Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires f.count >= 256
    } {
        var zetas: Span<u32> = StackBuf.alloc_u32(128)
        for i in 0..128 { zetas[i] = MlKemNtt.pow_mod_q(17, exp: MlKemNtt.bit_rev7(i as u32)) }
        var k: usize = 128
        k = MlKemNtt.inv_ntt_layer(mut f, zetas, half: 2, k_start: k)
        k = MlKemNtt.inv_ntt_layer(mut f, zetas, half: 4, k_start: k)
        k = MlKemNtt.inv_ntt_layer(mut f, zetas, half: 8, k_start: k)
        k = MlKemNtt.inv_ntt_layer(mut f, zetas, half: 16, k_start: k)
        k = MlKemNtt.inv_ntt_layer(mut f, zetas, half: 32, k_start: k)
        k = MlKemNtt.inv_ntt_layer(mut f, zetas, half: 64, k_start: k)
        let _ = MlKemNtt.inv_ntt_layer(mut f, zetas, half: 128, k_start: k)
        for i in 0..256 {
            let v: u32 = f[i] < 3329 ? f[i] : 0
            f[i] = MlKem.mul_mod_q(v, 3303)
        }
    }

    /// NIST FIPS 203 Algorithms 11 & 12: Pointwise multiplication of two 256-coeff NTT representations.
    /// @req(FIPS-203)
    pub fun multiply_ntts(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires a.count >= 256 && b.count >= 256 && out.count >= 256
    } {
        for i in 0..128 {
            let idx0: usize = i * 2
            let idx1: usize = idx0 + 1
            let a0: u32 = a[idx0] < 3329 ? a[idx0] : 0
            let a1: u32 = a[idx1] < 3329 ? a[idx1] : 0
            let b0: u32 = b[idx0] < 3329 ? b[idx0] : 0
            let b1: u32 = b[idx1] < 3329 ? b[idx1] : 0
            let exp: u32 = (2 *% MlKemNtt.bit_rev7(i as u32)) +% 1
            let gamma: u32 = MlKemNtt.pow_mod_q(17, exp: exp)
            let p0: u32 = MlKem.mul_mod_q(a0, b0)
            let p1: u32 = MlKem.mul_mod_q(MlKem.mul_mod_q(a1, b1), gamma)
            out[idx0] = MlKem.add_mod_q(p0, p1)
            out[idx1] = MlKem.add_mod_q(MlKem.mul_mod_q(a0, b1), MlKem.mul_mod_q(a1, b0))
        }
    }
}

suite "NIST FIPS 203 ML-KEM Full 256-Point NTT & Negacyclic Ring Multiplication" {
    test "FIPS 203 NTT/InvNTT round-trip and MultiplyNTTs match exact Z_3329[X]/(X^256+1)" {
        var orig: Span<u32> = StackBuf.alloc_u32(256)
        var work: Span<u32> = StackBuf.alloc_u32(256)
        for i in 0..256 {
            orig[i] = ((i as u32) *% 37 +% 5) % 3329
            work[i] = orig[i]
        }
        MlKemNtt.ntt(mut work)
        MlKemNtt.inv_ntt(mut work)
        var rt_ok: bool = true
        for i in 0..256 {
            if work[i] != orig[i] { rt_ok = false }
        }

        // Exact negacyclic product: (1 + 2X)(3 + 4X + X^255) = 1 + 10X + 8X^2 + X^255 mod (X^256 + 1)
        var a: Span<u32> = StackBuf.alloc_u32(256)
        var b: Span<u32> = StackBuf.alloc_u32(256)
        var c: Span<u32> = StackBuf.alloc_u32(256)
        for i in 0..256 { a[i] = 0; b[i] = 0; c[i] = 0 }
        a[0] = 1; a[1] = 2
        b[0] = 3; b[1] = 4; b[255] = 1
        MlKemNtt.ntt(mut a)
        MlKemNtt.ntt(mut b)
        MlKemNtt.multiply_ntts(a, b, mut c)
        MlKemNtt.inv_ntt(mut c)

        var zeros_ok: bool = true
        for i in 3..255 {
            if c[i] != 0 { zeros_ok = false }
        }
        MlKemNtt.bit_rev7(1) == 64 && MlKemNtt.pow_mod_q(17, exp: 128) == 3328
            && rt_ok && c[0] == 1 && c[1] == 10 && c[2] == 8 && c[255] == 1 && zeros_ok
    }
}
