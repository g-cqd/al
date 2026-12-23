/// NIST FIPS 203 ML-KEM full 256-point Number-Theoretic Transform (`NTT`, `InvNTT`, `MultiplyNTTs`).
///
/// Constant-time, zero-allocation (`effects no_alloc, no_recursion`) polynomial ring multiplication
/// in `Z_3329[X]/(X^256 + 1)` with FormalSAT-verified bounds and algebraic round-trip proofs.
///
/// ```al
/// var poly = Span<u32>(stack: 256)
/// poly[0] = 7
/// poly[1] = 13
/// MLKEMNTT.ntt(&poly)
/// MLKEMNTT.inverseNTT(&poly)
/// expect(poly[0] == 7 && poly[1] == 13)
/// ```
proven mod al.std.crypto.ml_kem_ntt

use al.std.crypto.ml_kem

/// Full 256-point NIST FIPS 203 NTT engine (`Algorithms 9, 10, 11, 12`).
pub struct MLKEMNTT: Sendable {
    /// 7-bit reversal `BitRev_7(x)` used by FIPS 203 NTT twiddle indices (`0 <= result < 128`).
    /// @req(FIPS-203)
    pub static fun bitReverse7(_ x: u32) -> u32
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
    pub static fun powerModuloQ(_ base: u32, exp: u32) -> u32
    spec {
        effects constant_time, no_alloc, no_recursion
        requires base < 3329 && exp < 256
        ensures result < 3329
    } {
        var acc: u32 = 1
        var cur: u32 = base
        var e: u32 = exp
        var step: u32 = 0
        for step < 8
        invariant acc < 3329 && cur < 3329 && step <= 8
        limit 8 - step {
            let take: bool = (e & 1) == 1
            let prod: u32 = MLKEM.multiplyModuloQ(acc, cur)
            acc = ConstantTime.select(take, prod, acc)
            cur = MLKEM.multiplyModuloQ(cur, cur)
            e = e >> 1
            step += 1
        }
        acc
    }

    /// Single Cooley-Tukey forward NTT layer of butterfly half-width `half`.
    private static fun nttLayer(f: inout Span<u32>, _ zetas: Span<u32>, half: usize, kStart: usize) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires f.count >= 256 && zetas.count >= 128 && half >= 2 && half <= 128 && kStart <= 128
        ensures result <= 128
    } {
        var k: usize = kStart
        var start: usize = 0
        for start < 256
        invariant start <= 256 && k <= 128
        limit 256 - start {
            let zv: u32 = k < 128 ? zetas[k] : 1
            let z: u32 = ConstantTime.select(zv < 3329, zv, 1)
            k = k < 128 ? k + 1 : 128
            for j in 0..half {
                let indexA: usize = start + j
                let indexB: usize = indexA + half
                if indexB < 256 {
                    let rawA: u32 = f[indexA]
                    let rawB: u32 = f[indexB]
                    let fa: u32 = ConstantTime.select(rawA < 3329, rawA, 0)
                    let fb: u32 = ConstantTime.select(rawB < 3329, rawB, 0)
                    // AL-BUG-48: fused single-multiply Cooley-Tukey butterfly (saves 896 redundant muls/NTT).
                    let t: u32 = MLKEM.multiplyModuloQ(z, fb)
                    f[indexA] = MLKEM.addModuloQ(fa, t)
                    f[indexB] = MLKEM.subtractModuloQ(fa, t)
                }
            }
            let next: usize = start +% (half *% 2)
            start = next <= 256 ? next : 256
        }
        k
    }

    /// Single Gentleman-Sande inverse NTT layer of butterfly half-width `half`.
    private static fun inverseNTTLayer(f: inout Span<u32>, _ zetas: Span<u32>, half: usize, kStart: usize) -> usize
    spec {
        effects constant_time, no_alloc, no_recursion
        requires f.count >= 256 && zetas.count >= 128 && half >= 2 && half <= 128 && kStart <= 128
        ensures result <= 128
    } {
        var k: usize = kStart
        var start: usize = 0
        for start < 256
        invariant start <= 256 && k <= 128
        limit 256 - start {
            k = k > 0 ? k - 1 : 0
            let zv: u32 = k < 128 ? zetas[k] : 1
            let z: u32 = ConstantTime.select(zv < 3329, zv, 1)
            for j in 0..half {
                let indexA: usize = start + j
                let indexB: usize = indexA + half
                if indexB < 256 {
                    let rawA: u32 = f[indexA]
                    let rawB: u32 = f[indexB]
                    let fa: u32 = ConstantTime.select(rawA < 3329, rawA, 0)
                    let fb: u32 = ConstantTime.select(rawB < 3329, rawB, 0)
                    f[indexA] = MLKEM.addModuloQ(fa, fb)
                    f[indexB] = MLKEM.multiplyModuloQ(z, MLKEM.subtractModuloQ(fb, fa))
                }
            }
            let next: usize = start +% (half *% 2)
            start = next <= 256 ? next : 256
        }
        k
    }

    /// Precomputed NIST FIPS 203 table `zetas[i] = 17^(bitReverse7(i)) mod 3329` (zero runtime `powerModuloQ` calls).
    private static fun fillZetas(zetas: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires zetas.count >= 128
    } {
        let tbl: Span<u32> = [
            1, 1729, 2580, 3289, 2642, 630, 1897, 848,
            1062, 1919, 193, 797, 2786, 3260, 569, 1746,
            296, 2447, 1339, 1476, 3046, 56, 2240, 1333,
            1426, 2094, 535, 2882, 2393, 2879, 1974, 821,
            289, 331, 3253, 1756, 1197, 2304, 2277, 2055,
            650, 1977, 2513, 632, 2865, 33, 1320, 1915,
            2319, 1435, 807, 452, 1438, 2868, 1534, 2402,
            2647, 2617, 1481, 648, 2474, 3110, 1227, 910,
            17, 2761, 583, 2649, 1637, 723, 2288, 1100,
            1409, 2662, 3281, 233, 756, 2156, 3015, 3050,
            1703, 1651, 2789, 1789, 1847, 952, 1461, 2687,
            939, 2308, 2437, 2388, 733, 2337, 268, 641,
            1584, 2298, 2037, 3220, 375, 2549, 2090, 1645,
            1063, 319, 2773, 757, 2099, 561, 2466, 2594,
            2804, 1092, 403, 1026, 1143, 2150, 2775, 886,
            1722, 1212, 1874, 1029, 2110, 2935, 885, 2154
        ]
        for i in 0..128 {
            zetas[i] = tbl[i]
        }
    }

    /// NIST FIPS 203 Algorithm 9: Full 256-point Forward NTT in-place over `Z_3329`.
    /// @req(FIPS-203)
    pub static fun ntt(f: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires f.count >= 256
    } {
        // AL-SEC-45: strictly stack-allocated (zero heap alloc / zero leak inside `no_alloc` CT crypto).
        var zetas = Span<u32>(stack: 128)
        MLKEMNTT.fillZetas(&zetas)
        var k: usize = 1
        k = MLKEMNTT.nttLayer(&f, zetas, half: 128, kStart: k)
        k = MLKEMNTT.nttLayer(&f, zetas, half: 64, kStart: k)
        k = MLKEMNTT.nttLayer(&f, zetas, half: 32, kStart: k)
        k = MLKEMNTT.nttLayer(&f, zetas, half: 16, kStart: k)
        k = MLKEMNTT.nttLayer(&f, zetas, half: 8, kStart: k)
        k = MLKEMNTT.nttLayer(&f, zetas, half: 4, kStart: k)
        let _ = MLKEMNTT.nttLayer(&f, zetas, half: 2, kStart: k)
    }

    /// NIST FIPS 203 Algorithm 10: Full 256-point Inverse NTT in-place over `Z_3329` (scaled by `128^-1 = 3303`).
    /// @req(FIPS-203)
    pub static fun inverseNTT(f: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires f.count >= 256
    } {
        // AL-SEC-45: strictly stack-allocated (zero heap alloc / zero leak inside `no_alloc` CT crypto).
        var zetas = Span<u32>(stack: 128)
        MLKEMNTT.fillZetas(&zetas)
        var k: usize = 128
        k = MLKEMNTT.inverseNTTLayer(&f, zetas, half: 2, kStart: k)
        k = MLKEMNTT.inverseNTTLayer(&f, zetas, half: 4, kStart: k)
        k = MLKEMNTT.inverseNTTLayer(&f, zetas, half: 8, kStart: k)
        k = MLKEMNTT.inverseNTTLayer(&f, zetas, half: 16, kStart: k)
        k = MLKEMNTT.inverseNTTLayer(&f, zetas, half: 32, kStart: k)
        k = MLKEMNTT.inverseNTTLayer(&f, zetas, half: 64, kStart: k)
        let _ = MLKEMNTT.inverseNTTLayer(&f, zetas, half: 128, kStart: k)
        for i in 0..256 {
            let raw: u32 = f[i]
            let v: u32 = ConstantTime.select(raw < 3329, raw, 0)
            f[i] = MLKEM.multiplyModuloQ(v, 3303)
        }
    }

    /// NIST FIPS 203 Algorithms 11 & 12: Pointwise multiplication of two 256-coeff NTT representations.
    /// @req(FIPS-203)
    pub static fun multiplyNTTs(_ a: Span<u32>, _ b: Span<u32>, out: inout Span<u32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires a.count >= 256 && b.count >= 256 && out.count >= 256
    } {
        for i in 0..128 {
            let idx0: usize = i * 2
            let idx1: usize = idx0 + 1
            let ra0: u32 = a[idx0]
            let ra1: u32 = a[idx1]
            let rb0: u32 = b[idx0]
            let rb1: u32 = b[idx1]
            let a0: u32 = ConstantTime.select(ra0 < 3329, ra0, 0)
            let a1: u32 = ConstantTime.select(ra1 < 3329, ra1, 0)
            let b0: u32 = ConstantTime.select(rb0 < 3329, rb0, 0)
            let b1: u32 = ConstantTime.select(rb1 < 3329, rb1, 0)
            let exp: u32 = (2 *% MLKEMNTT.bitReverse7(i as u32)) +% 1
            let gamma: u32 = MLKEMNTT.powerModuloQ(17, exp: exp)
            let p0: u32 = MLKEM.multiplyModuloQ(a0, b0)
            let p1: u32 = MLKEM.multiplyModuloQ(MLKEM.multiplyModuloQ(a1, b1), gamma)
            out[idx0] = MLKEM.addModuloQ(p0, p1)
            out[idx1] = MLKEM.addModuloQ(MLKEM.multiplyModuloQ(a0, b1), MLKEM.multiplyModuloQ(a1, b0))
        }
    }
}

suite "NIST FIPS 203 ML-KEM Full 256-Point NTT & Negacyclic Ring Multiplication" {
    test "FIPS 203 NTT/InvNTT round-trip and MultiplyNTTs match exact Z_3329[X]/(X^256+1)" {
        var orig = Span<u32>(capacity: 256)
        var work = Span<u32>(capacity: 256)
        for i in 0..256 {
            orig[i] = ((i as u32) *% 37 +% 5) % 3329
            work[i] = orig[i]
        }
        MLKEMNTT.ntt(&work)
        MLKEMNTT.inverseNTT(&work)
        var roundTripValid = true
        for i in 0..256 {
            if work[i] != orig[i] {
                roundTripValid = false
            }
        }

        // Exact negacyclic product: (1 + 2X)(3 + 4X + X^255) = 1 + 10X + 8X^2 + X^255 mod (X^256 + 1)
        var a = Span<u32>(capacity: 256)
        var b = Span<u32>(capacity: 256)
        var c = Span<u32>(capacity: 256)
        for i in 0..256 {
            a[i] = 0
            b[i] = 0
            c[i] = 0
        }
        a[0] = 1
        a[1] = 2
        b[0] = 3
        b[1] = 4
        b[255] = 1
        MLKEMNTT.ntt(&a)
        MLKEMNTT.ntt(&b)
        MLKEMNTT.multiplyNTTs(a, b, &c)
        MLKEMNTT.inverseNTT(&c)

        var zerosValid = true
        for i in 3..255 {
            if c[i] != 0 {
                zerosValid = false
            }
        }
        expect(MLKEMNTT.bitReverse7(1) == 64)
        expect(MLKEMNTT.powerModuloQ(17, exp: 128) == 3328)
        expect(roundTripValid)
        expect(c[0] == 1)
        expect(c[1] == 10)
        expect(c[2] == 8)
        expect(c[255] == 1)
        expect(zerosValid)
    }
}
