/// NIST FIPS 203 ML-KEM constant-time modular ring arithmetic (`Z_3329`, `proven`, zero heap).
///
/// ```al
/// expect(MLKEM.modulusQ() == 3329 && MLKEM.ringDegree() == 256)
/// expect(MLKEM.addModuloQ(3320, 20) == 11)
/// expect(MLKEM.multiplyModuloQ(100, 40) == 671)
/// ```
proven mod al.std.crypto.ml_kem

/// NIST FIPS 203 ML-KEM (Post-Quantum Kyber) constant-time modular ring arithmetic (`Z_q`, `q = 3329`,
/// `n = 256`) with `FormalSAT`-proven range bounds and zero dynamic allocation (`effects no_alloc, no_recursion`).
pub struct MLKEM: Sendable {
    /// FIPS 203 prime modulus `q = 3329` (`13 * 2^8 + 1`).
    ///
    /// @req(FIPS-203)
    pub static fun modulusQ() -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result == 3329
    } { 3329 }

    /// FIPS 203 polynomial ring degree `n = 256`.
    ///
    /// @req(FIPS-203)
    pub static fun ringDegree() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 256
    } { 256 }

    /// Constant-time modular addition `(a + b) mod 3329` using branchless mask reduction.
    ///
    /// @req(FIPS-203)
    pub static fun addModuloQ(_ a: u32, _ b: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329
        ensures result < 3329
    } {
        let s: u32 = a + b
        let ge: bool = s >= 3329
        ConstantTime.select(ge, s -% 3329, s)
    }

    /// Constant-time modular subtraction `(a - b) mod 3329` using branchless select.
    ///
    /// @req(FIPS-203)
    pub static fun subtractModuloQ(_ a: u32, _ b: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329
        ensures result < 3329
    } {
        let lt: bool = a < b
        ConstantTime.select(lt, (a +% 3329) -% b, a -% b)
    }

    /// Constant-time 32-bit Barrett reduction modulo `q = 3329` for `x < 3329 * 3329` (no `udiv`, no `u64`!).
    /// Uses `t = ((x >> 8) * 20158) >> 18`, mathematically guaranteeing `0 <= x - t * 3329 <= 4032 < 2 * 3329`.
    ///
    /// @req(FIPS-203)
    pub static fun barrettReduce(_ x: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires x < 11_082_241
        ensures result < 3329
    } {
        let t: u32 = ((x >> 8) * 20158) >> 18
        let r: u32 = x -% (t *% 3329)
        let ge: bool = r >= 3329
        ConstantTime.select(ge, r -% 3329, r)
    }

    /// Constant-time modular multiplication `(a * b) mod 3329` via Barrett reduction (zero `udiv`).
    ///
    /// @req(FIPS-203)
    pub static fun multiplyModuloQ(_ a: u32, _ b: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329
        ensures result < 3329
    } {
        MLKEM.barrettReduce(a * b)
    }

    /// Cooley-Tukey NTT butterfly upper output `(a + zeta * b) mod 3329`.
    ///
    /// @req(FIPS-203)
    pub static fun nttButterflyHigh(_ a: u32, _ b: u32, zeta: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329 && zeta < 3329
        ensures result < 3329
    } {
        let zb: u32 = MLKEM.multiplyModuloQ(zeta, b)
        MLKEM.addModuloQ(a, zb)
    }

    /// Cooley-Tukey NTT butterfly lower output `(a - zeta * b) mod 3329`.
    ///
    /// @req(FIPS-203)
    pub static fun nttButterflyLow(_ a: u32, _ b: u32, zeta: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a < 3329 && b < 3329 && zeta < 3329
        ensures result < 3329
    } {
        let zb: u32 = MLKEM.multiplyModuloQ(zeta, b)
        MLKEM.subtractModuloQ(a, zb)
    }

    /// FIPS 203 `Compress_1(x)` mapping a field coefficient `x < 3329` to `{0, 1}` in constant time
    /// without division (`1` iff `833 <= x <= 2496`).
    ///
    /// @req(FIPS-203)
    pub static fun compressBit(_ x: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires x < 3329
        ensures result <= 1
        ensures result == ((x >= 833 && x <= 2496) ? 1 : 0)
    } {
        let inMiddle: bool = x >= 833 && x <= 2496
        ConstantTime.select<u32>(inMiddle, 1, 0)
    }

    /// Coefficient-wise polynomial addition `out[i] = (a[i] + b[i]) mod 3329` over `Z_q[X]/(X^256 + 1)`.
    ///
    /// @req(FIPS-203)
    pub static fun polyAdd(_ a: Span<u32>, _ b: Span<u32>, out: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 256 && b.count >= 256 && out.count >= 256
    } {
        for i in 0..256 {
            let ra: u32 = a[i]
            let rb: u32 = b[i]
            let ca: u32 = ConstantTime.select(ra < 3329, ra, 0)
            let cb: u32 = ConstantTime.select(rb < 3329, rb, 0)
            out[i] = MLKEM.addModuloQ(ca, cb)
        }
    }

    /// Coefficient-wise polynomial subtraction `out[i] = (a[i] - b[i]) mod 3329` over `Z_q[X]/(X^256 + 1)`.
    ///
    /// @req(FIPS-203)
    pub static fun polySubtract(_ a: Span<u32>, _ b: Span<u32>, out: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 256 && b.count >= 256 && out.count >= 256
    } {
        for i in 0..256 {
            let ra: u32 = a[i]
            let rb: u32 = b[i]
            let ca: u32 = ConstantTime.select(ra < 3329, ra, 0)
            let cb: u32 = ConstantTime.select(rb < 3329, rb, 0)
            out[i] = MLKEM.subtractModuloQ(ca, cb)
        }
    }
}

suite "NIST FIPS 203 ML-KEM Constant-Time Modular Ring Arithmetic" {
    test "add_mod_q, sub_mod_q, Barrett mul_mod_q, NTT butterfly, poly_add/sub & Compress_1 match exact mod 3329" {
        let a: u32 = MLKEM.addModuloQ(3000, 500)
        let s: u32 = MLKEM.subtractModuloQ(100, 300)
        let m: u32 = MLKEM.multiplyModuloQ(17, 196)
        let hi: u32 = MLKEM.nttButterflyHigh(1000, 200, zeta: 17)
        let lo: u32 = MLKEM.nttButterflyLow(1000, 200, zeta: 17)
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
        for i in 0..256 {
            if back[i] != pa[i] {
                polyValid = false
            }
        }
        expect(MLKEM.modulusQ() == 3329)
        expect(MLKEM.ringDegree() == 256)
        expect(a == 171)
        expect(s == 3129)
        expect(m == 3)
        expect(hi == 1071)
        expect(lo == 929)
        expect(polyValid)
        expect(MLKEM.compressBit(0) == 0)
        expect(MLKEM.compressBit(1665) == 1)
        expect(MLKEM.compressBit(3328) == 0)
    }
}
