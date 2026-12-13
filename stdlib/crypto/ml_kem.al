proven mod al.std.crypto.ml_kem

/// NIST FIPS 203 ML-KEM (Post-Quantum Kyber) constant-time modular ring arithmetic (`Z_q`, `q = 3329`,
/// `n = 256`) with `FormalSAT`-proven range bounds and zero dynamic allocation (`effects no_alloc, no_recursion`).
pub struct MlKem {
    /// FIPS 203 prime modulus `q = 3329` (`13 * 2^8 + 1`).
    ///
    /// @req(FIPS-203)
    pub fun modulus_q() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 3329
    } { 3329 }

    /// FIPS 203 polynomial ring degree `n = 256`.
    ///
    /// @req(FIPS-203)
    pub fun ring_degree() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 256
    } { 256 }

    /// Constant-time modular addition `(a + b) mod 3329` using branchless mask reduction.
    ///
    /// @req(FIPS-203)
    pub fun add_mod_q(_ a: u32, _ b: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329
        ensures  result < 3329
    } {
        let s: u32 = a + b
        let ge: bool = s >= 3329
        ConstantTime.select_u32(ge, s -% 3329, s)
    }

    /// Constant-time modular subtraction `(a - b) mod 3329` using branchless select.
    ///
    /// @req(FIPS-203)
    pub fun sub_mod_q(_ a: u32, _ b: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329
        ensures  result < 3329
    } {
        let lt: bool = a < b
        ConstantTime.select_u32(lt, (a +% 3329) -% b, a -% b)
    }

    /// Constant-time 32-bit Barrett reduction modulo `q = 3329` for `x < 3329 * 3329` (no `udiv`, no `u64`!).
    /// Uses `t = ((x >> 8) * 20158) >> 18`, mathematically guaranteeing `0 <= x - t * 3329 <= 4032 < 2 * 3329`.
    ///
    /// @req(FIPS-203)
    pub fun barrett_reduce(_ x: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires x < 11_082_241
        ensures  result < 3329
    } {
        let t: u32 = ((x >> 8) * 20158) >> 18
        let r: u32 = x -% (t *% 3329)
        let ge: bool = r >= 3329
        ConstantTime.select_u32(ge, r -% 3329, r)
    }

    /// Constant-time modular multiplication `(a * b) mod 3329` via Barrett reduction (zero `udiv`).
    ///
    /// @req(FIPS-203)
    pub fun mul_mod_q(_ a: u32, _ b: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329
        ensures  result < 3329
    } {
        MlKem.barrett_reduce(a * b)
    }

    /// Cooley-Tukey NTT butterfly upper output `(a + zeta * b) mod 3329`.
    ///
    /// @req(FIPS-203)
    pub fun ntt_butterfly_hi(_ a: u32, _ b: u32, zeta: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329 && zeta < 3329
        ensures  result < 3329
    } {
        let zb: u32 = MlKem.mul_mod_q(zeta, b)
        MlKem.add_mod_q(a, zb)
    }

    /// Cooley-Tukey NTT butterfly lower output `(a - zeta * b) mod 3329`.
    ///
    /// @req(FIPS-203)
    pub fun ntt_butterfly_lo(_ a: u32, _ b: u32, zeta: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329 && zeta < 3329
        ensures  result < 3329
    } {
        let zb: u32 = MlKem.mul_mod_q(zeta, b)
        MlKem.sub_mod_q(a, zb)
    }

    /// FIPS 203 `Compress_1(x)` mapping a field coefficient `x < 3329` to `{0, 1}` in constant time
    /// without division (`1` iff `833 <= x <= 2496`).
    ///
    /// @req(FIPS-203)
    pub fun compress_1(_ x: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires x < 3329
        ensures  result <= 1
    } {
        let in_mid: bool = x >= 833 && x <= 2496
        ConstantTime.select_u32(in_mid, 1, 0)
    }

    /// Coefficient-wise polynomial addition `out[i] = (a[i] + b[i]) mod 3329` over `Z_q[X]/(X^256 + 1)`.
    ///
    /// @req(FIPS-203)
    pub fun poly_add(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires a.len >= 256 && b.len >= 256 && out.len >= 256
    } {
        for i in 0..256 {
            let ra: u32 = a[i]
            let rb: u32 = b[i]
            let ca: u32 = ra < 3329 ? ra : 0
            let cb: u32 = rb < 3329 ? rb : 0
            out[i] = MlKem.add_mod_q(ca, cb)
        }
    }

    /// Coefficient-wise polynomial subtraction `out[i] = (a[i] - b[i]) mod 3329` over `Z_q[X]/(X^256 + 1)`.
    ///
    /// @req(FIPS-203)
    pub fun poly_sub(_ a: Span<u32>, _ b: Span<u32>, mut out: Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires a.len >= 256 && b.len >= 256 && out.len >= 256
    } {
        for i in 0..256 {
            let ra: u32 = a[i]
            let rb: u32 = b[i]
            let ca: u32 = ra < 3329 ? ra : 0
            let cb: u32 = rb < 3329 ? rb : 0
            out[i] = MlKem.sub_mod_q(ca, cb)
        }
    }
}

suite "NIST FIPS 203 ML-KEM Constant-Time Modular Ring Arithmetic" {
    test "add_mod_q, sub_mod_q, Barrett mul_mod_q, NTT butterfly, poly_add/sub & Compress_1 match exact mod 3329" {
        let a: u32 = MlKem.add_mod_q(3000, 500)
        let s: u32 = MlKem.sub_mod_q(100, 300)
        let m: u32 = MlKem.mul_mod_q(17, 196)
        // 17 is the primitive 256th root of unity mod 3329; zeta=17, a=1000, b=200
        let hi: u32 = MlKem.ntt_butterfly_hi(1000, 200, zeta: 17)
        let lo: u32 = MlKem.ntt_butterfly_lo(1000, 200, zeta: 17)
        // Full 256-coeff polynomial add + sub round-trip: (p + q) - q == p (mod 3329)
        var pa: Span<u32> = StackBuf.alloc_u32(256)
        var pb: Span<u32> = StackBuf.alloc_u32(256)
        var psum: Span<u32> = StackBuf.alloc_u32(256)
        var back: Span<u32> = StackBuf.alloc_u32(256)
        for i in 0..256 {
            pa[i] = ((i as u32) *% 13) % 3329
            pb[i] = ((i as u32) *% 29 +% 100) % 3329
        }
        MlKem.poly_add(pa, pb, mut psum)
        MlKem.poly_sub(psum, pb, mut back)
        var poly_ok: bool = true
        for i in 0..256 {
            if back[i] != pa[i] { poly_ok = false }
        }
        MlKem.modulus_q() == 3329 && MlKem.ring_degree() == 256
            && a == 171
            && s == 3129
            && m == 3
            && hi == 1071
            && lo == 929
            && poly_ok
            && MlKem.compress_1(0) == 0
            && MlKem.compress_1(1665) == 1
            && MlKem.compress_1(3328) == 0
    }
}
