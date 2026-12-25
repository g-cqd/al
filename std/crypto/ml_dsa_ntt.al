/// NIST FIPS 204 ML-DSA (Dilithium) constant-time Montgomery NTT & rounding arithmetic over `Z_8380417[X]/(X^256 + 1)`.
///
/// Zero-heap, division-free Cooley-Tukey forward NTT, Gentleman-Sande inverse NTT, `Power2Round`,
/// `Decompose`, `MakeHint`, `UseHint`, and infinity-norm checks for ML-DSA-44, ML-DSA-65, and ML-DSA-87.
proven mod al.std.crypto.ml_dsa_ntt

use al.std.crypto.constant_time

/// FIPS 204 ML-DSA polynomial ring `R_q` (`q = 8380417`, `n = 256`, `d = 13`).
pub struct MLDSARing: Sendable {
    /// FIPS 204 prime modulus `q = 8380417 = 2^23 - 2^13 + 1`.
    pub static fun modulusQ() -> i32 spec { effects no_alloc, no_recursion; ensures result == 8380417 } { 8380417 }

    /// Constant-time Montgomery reduction: `a * 2^(-32) mod q` in `(-q, q)` for `|a| < 2^31 * q`.
    @inline(always)
    pub static fun montgomeryReduce(_ a: i64) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        let q: i64 = 8380417
        let qinv: i64 = 58728449
        let t: i64 = ((a *% qinv) << 32) >> 32
        let hi: i64 = (a -% (t *% q)) >> 32
        let out = hi as i32
        out
    }

    /// Constant-time centered reduction modulo `q` for `a <= 2^31 - 2^22 - 1`.
    @inline(always)
    pub static fun reduce32(_ a: i32) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        let t: i32 = (a +% (1 << 22)) >> 23
        a -% (t *% 8380417)
    }

    /// Branchless add `q` if input is negative.
    @inline(always)
    pub static fun caddq(_ a: i32) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        a +% ((a >> 31) & 8380417)
    }

    /// Fully reduces `a` to canonical `[0, q)` in constant time.
    @inline(always)
    pub static fun freeze(_ a: i32) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        MLDSARing.caddq(MLDSARing.reduce32(a))
    }

    /// Loads the 256 FIPS 204 Montgomery NTT roots `zetas[k] = 1753^(BitRev_8(k)) * 2^32 mod q`.
    pub static fun initZetas(z: inout Span<i32>)
    spec { effects constant_time, no_alloc, no_recursion; requires z.count >= 256 } {
        let t0: Span<i32> = [
            0, 25847, -2608894, -518909, 237124, -777960, -876248, 466468,
            1826347, 2353451, -359251, -2091905, 3119733, -2884855, 3111497, 2680103,
            2725464, 1024112, -1079900, 3585928, -549488, -1119584, 2619752, -2108549,
            -2118186, -3859737, -1399561, -3277672, 1757237, -19422, 4010497, 280005,
            2706023, 95776, 3077325, 3530437, -1661693, -3592148, -2537516, 3915439,
            -3861115, -3043716, 3574422, -2867647, 3539968, -300467, 2348700, -539299,
            -1699267, -1643818, 3505694, -3821735, 3507263, -2140649, -1600420, 3699596,
            811944, 531354, 954230, 3881043, 3900724, -2556880, 2071892, -2797779
        ]
        let t1: Span<i32> = [
            -3930395, -1528703, -3677745, -3041255, -1452451, 3475950, 2176455, -1585221,
            -1257611, 1939314, -4083598, -1000202, -3190144, -3157330, -3632928, 126922,
            3412210, -983419, 2147896, 2715295, -2967645, -3693493, -411027, -2477047,
            -671102, -1228525, -22981, -1308169, -381987, 1349076, 1852771, -1430430,
            -3343383, 264944, 508951, 3097992, 44288, -1100098, 904516, 3958618,
            -3724342, -8578, 1653064, -3249728, 2389356, -210977, 759969, -1316856,
            189548, -3553272, 3159746, -1851402, -2409325, -177440, 1315589, 1341330,
            1285669, -1584928, -812732, -1439742, -3019102, -3881060, -3628969, 3839961
        ]
        let t2: Span<i32> = [
            2091667, 3407706, 2316500, 3817976, -3342478, 2244091, -2446433, -3562462,
            266997, 2434439, -1235728, 3513181, -3520352, -3759364, -1197226, -3193378,
            900702, 1859098, 909542, 819034, 495491, -1613174, -43260, -522500,
            -655327, -3122442, 2031748, 3207046, -3556995, -525098, -768622, -3595838,
            342297, 286988, -2437823, 4108315, 3437287, -3342277, 1735879, 203044,
            2842341, 2691481, -2590150, 1265009, 4055324, 1247620, 2486353, 1595974,
            -3767016, 1250494, 2635921, -3548272, -2994039, 1869119, 1903435, -1050970,
            -1333058, 1237275, -3318210, -1430225, -451100, 1312455, 3306115, -1962642
        ]
        let t3: Span<i32> = [
            -1279661, 1917081, -2546312, -1374803, 1500165, 777191, 2235880, 3406031,
            -542412, -2831860, -1671176, -1846953, -2584293, -3724270, 594136, -3776993,
            -2013608, 2432395, 2454455, -164721, 1957272, 3369112, 185531, -1207385,
            -3183426, 162844, 1616392, 3014001, 810149, 1652634, -3694233, -1799107,
            -3038916, 3523897, 3866901, 269760, 2213111, -975884, 1717735, 472078,
            -426683, 1723600, -1803090, 1910376, -1667432, -1104333, -260646, -3833893,
            -2939036, -2235985, -420899, -2286327, 183443, -976891, 1612842, -3545687,
            -554416, 3919660, -48306, -1362209, 3937738, 1400424, -846154, 1976782
        ]
        for i in 0..64 {
            z[i] = t0[i]
            z[64 + i] = t1[i]
            z[128 + i] = t2[i]
            z[192 + i] = t3[i]
        }
    }

    /// In-place Cooley-Tukey forward NTT over `a[off..off+256)` (FIPS 204 Algorithm 41).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun ntt(a: inout Span<i32>, at off: usize, _ zetas: Span<i32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 65_536 && off + 256 <= a.count && zetas.count >= 256
    } {
        var k: usize = 0
        var len: usize = 128
        for _ in 0..8 invariant len >= 1 && len <= 128 {
            var start: usize = 0
            for start < 256 limit 256 invariant start <= 256 {
                k += 1
                let zeta = zetas[k & 255] as i64
                for j in start..(start + len) {
                    let t: i32 = MLDSARing.montgomeryReduce(zeta *% (a[off + j + len] as i64))
                    a[off + j + len] = a[off + j] -% t
                    a[off + j] = a[off + j] +% t
                }
                start += len * 2
            }
            len = len >> 1
        }
    }

    /// In-place Gentleman-Sande inverse NTT over `a[off..off+256)` outputting `a * 2^32 mod q` (FIPS 204 Algorithm 42).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun invNttToMont(a: inout Span<i32>, at off: usize, _ zetas: Span<i32>)
    spec {
        effects constant_time, no_alloc, no_recursion
        requires off <= 65_536 && off + 256 <= a.count && zetas.count >= 256
    } {
        let f: i64 = 41978
        var k: usize = 256
        var len: usize = 1
        for _ in 0..8 invariant len >= 1 && len <= 128 {
            var start: usize = 0
            for start < 256 limit 256 invariant start <= 256 {
                k -= 1
                let zeta: i64 = 0 -% (zetas[k & 255] as i64)
                for j in start..(start + len) {
                    let t: i32 = a[off + j]
                    a[off + j] = t +% a[off + j + len]
                    a[off + j + len] = MLDSARing.montgomeryReduce(zeta *% ((t -% a[off + j + len]) as i64))
                }
                start += len * 2
            }
            len = len << 1
        }
        for j in 0..256 {
            a[off + j] = MLDSARing.montgomeryReduce(f *% (a[off + j] as i64))
        }
    }

    /// Pointwise Montgomery multiplication `c[cOff+i] = a[aOff+i] * b[bOff+i] * 2^(-32) mod q`.
    pub static fun pointwiseMul(
        c: inout Span<i32>, cOff: usize,
        _ a: Span<i32>, aOff: usize,
        _ b: Span<i32>, bOff: usize
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires cOff <= 65_536 && cOff + 256 <= c.count
        requires aOff <= 65_536 && aOff + 256 <= a.count
        requires bOff <= 65_536 && bOff + 256 <= b.count
    } {
        for i in 0..256 {
            c[cOff + i] = MLDSARing.montgomeryReduce((a[aOff + i] as i64) *% (b[bOff + i] as i64))
        }
    }

    /// Pointwise Montgomery multiply-accumulate `c[cOff+i] += a[aOff+i] * b[bOff+i] * 2^(-32) mod q`.
    pub static fun pointwiseMac(
        c: inout Span<i32>, cOff: usize,
        _ a: Span<i32>, aOff: usize,
        _ b: Span<i32>, bOff: usize
    )
    spec {
        effects constant_time, no_alloc, no_recursion
        requires cOff <= 65_536 && cOff + 256 <= c.count
        requires aOff <= 65_536 && aOff + 256 <= a.count
        requires bOff <= 65_536 && bOff + 256 <= b.count
    } {
        for i in 0..256 {
            c[cOff + i] = c[cOff + i] +% MLDSARing.montgomeryReduce((a[aOff + i] as i64) *% (b[bOff + i] as i64))
        }
    }

    /// Reduces all 256 coefficients in-place via `reduce32`.
    pub static fun polyReduce(a: inout Span<i32>, at off: usize)
    spec { effects constant_time, no_alloc, no_recursion; requires off <= 65_536 && off + 256 <= a.count } {
        for i in 0..256 { a[off + i] = MLDSARing.reduce32(a[off + i]) }
    }

    /// Maps all 256 coefficients in-place into `[0, q)`.
    pub static fun polyCAddQ(a: inout Span<i32>, at off: usize)
    spec { effects constant_time, no_alloc, no_recursion; requires off <= 65_536 && off + 256 <= a.count } {
        for i in 0..256 { a[off + i] = MLDSARing.caddq(a[off + i]) }
    }

    /// FIPS 204 Algorithm 35 `Power2Round(r)` with `d = 13`: writes `r1` into `a1[0]` and `r0` into `a0[0]`.
    @inline(always)
    pub static fun power2Round(_ r: i32, a1: inout i32, a0: inout i32)
    spec { effects constant_time, no_alloc, no_recursion } {
        let r1: i32 = (r +% (1 << 12) -% 1) >> 13
        a1 = r1
        a0 = r -% (r1 << 13)
    }

    /// FIPS 204 Algorithm 36 `Decompose(r)` for `gamma2 = (q-1)/88 = 95232` (`mode == 44`) or `(q-1)/32 = 261888` (`mode != 44`).
    @inline(always)
    pub static fun decompose(_ r: i32, gamma2Is95232: bool, a1: inout i32, a0: inout i32)
    spec { effects constant_time, no_alloc, no_recursion } {
        var r1: i32 = (r +% 127) >> 7
        if gamma2Is95232 {
            r1 = (r1 *% 11275 +% (1 << 23)) >> 24
            r1 = r1 ^ (((43 -% r1) >> 31) & r1)
            var r0: i32 = r -% (r1 *% 190464)
            r0 = r0 -% ((((4190208 -% r0) >> 31) & 8380417))
            a1 = r1
            a0 = r0
        } else {
            r1 = (r1 *% 1025 +% (1 << 21)) >> 22
            r1 = r1 & 15
            var r0: i32 = r -% (r1 *% 523776)
            r0 = r0 -% ((((4190208 -% r0) >> 31) & 8380417))
            a1 = r1
            a0 = r0
        }
    }

    /// FIPS 204 Algorithm 39 `MakeHint(z, r)`: returns `1` iff `HighBits(r) != HighBits(r + z)`.
    @inline(always)
    pub static fun makeHint(_ z: i32, _ r: i32, gamma2Is95232: bool) -> u8
    spec { effects constant_time, no_alloc, no_recursion } {
        var r1: i32 = 0
        var r0: i32 = 0
        var v1: i32 = 0
        var v0: i32 = 0
        MLDSARing.decompose(MLDSARing.freeze(r), gamma2Is95232: gamma2Is95232, &r1, &r0)
        MLDSARing.decompose(MLDSARing.freeze(r +% z), gamma2Is95232: gamma2Is95232, &v1, &v0)
        r1 != v1 ? 1 : 0
    }

    /// FIPS 204 Algorithm 40 `UseHint(hint, r)` recovering high bits `r1`.
    @inline(always)
    pub static fun useHint(_ r: i32, hint: u8, gamma2Is95232: bool) -> i32
    spec { effects constant_time, no_alloc, no_recursion } {
        var r1: i32 = 0
        var r0: i32 = 0
        MLDSARing.decompose(r, gamma2Is95232: gamma2Is95232, &r1, &r0)
        if hint == 0 { return r1 }
        if gamma2Is95232 {
            if r0 > 0 { return r1 == 43 ? 0 : (r1 +% 1) }
            return r1 == 0 ? 43 : (r1 -% 1)
        }
        if r0 > 0 { (r1 +% 1) & 15 } else { (r1 -% 1) & 15 }
    }

    /// Returns `true` iff all 256 coefficients of `a[off..off+256)` satisfy `|a[i]| < bound`.
    pub static fun checkNorm(_ a: Span<i32>, at off: usize, bound: i32) -> bool
    spec { effects constant_time, no_alloc, no_recursion; requires off <= 65_536 && off + 256 <= a.count } {
        if bound <= 0 || bound > 1_047_552 { return false }
        var fail: i32 = 0
        for i in 0..256 {
            let v: i32 = a[off + i]
            let mask: i32 = v >> 31
            let absV: i32 = (v ^ mask) -% mask
            fail |= (bound -% 1 -% absV) >> 31
        }
        fail == 0
    }
}

suite "FIPS 204 ML-DSA Montgomery NTT, Negacyclic Convolution, Power2Round & Decompose" {
    test "NTT round-trip and negacyclic multiplication match schoolbook mod (X^256 + 1, 8380417)" {
        var zetas = Span<i32>(stack: 256)
        MLDSARing.initZetas(&zetas)
        var a = Span<i32>(stack: 256)
        var b = Span<i32>(stack: 256)
        var aNtt = Span<i32>(stack: 256)
        var bNtt = Span<i32>(stack: 256)
        var cNtt = Span<i32>(stack: 256)
        for i in 0..256 {
            a[i] = ((i * 12345 + 7) % 8380417) as i32
            b[i] = ((i * 54321 + 19) % 8380417) as i32
            aNtt[i] = a[i]
            bNtt[i] = b[i]
        }
        MLDSARing.ntt(&aNtt, at: 0, zetas)
        MLDSARing.ntt(&bNtt, at: 0, zetas)
        MLDSARing.pointwiseMul(&cNtt, cOff: 0, aNtt, aOff: 0, bNtt, bOff: 0)
        MLDSARing.invNttToMont(&cNtt, at: 0, zetas)

        // Compare first 8 coefficients against exact schoolbook negacyclic convolution mod (X^256 + 1, Q)
        for k in 0..8 {
            var acc: i64 = 0
            for i in 0..256 {
                let j: usize = (k + 256 - i) & 255
                let prod: i64 = (a[i] as i64) *% (b[j] as i64)
                if i <= k { acc = acc +% prod } else { acc = acc -% prod }
            }
            var expected: i64 = acc % 8380417
            if expected < 0 { expected += 8380417 }
            let got: i32 = MLDSARing.freeze(cNtt[k])
            expect((got as i64) == expected)
        }
    }

    test "Power2Round & Decompose exact algebraic identities for ML-DSA-44 and ML-DSA-65/87" {
        for step in 0..256 {
            let r = ((step * 32717 + 13) % 8380417) as i32
            var r1: i32 = 0
            var r0: i32 = 0
            MLDSARing.power2Round(r, &r1, &r0)
            expect(r1 * 8192 + r0 == r)
            expect(r0 > -4096 && r0 <= 4096)

            var h1: i32 = 0
            var h0: i32 = 0
            MLDSARing.decompose(r, gamma2Is95232: true, &h1, &h0)
            var recon: i32 = h1 * 190464 + h0
            if recon < 0 { recon += 8380417 }
            expect(recon == r && h1 >= 0 && h1 <= 43)

            MLDSARing.decompose(r, gamma2Is95232: false, &h1, &h0)
            var recon2: i32 = h1 * 523776 + h0
            if recon2 < 0 { recon2 += 8380417 }
            expect(recon2 == r && h1 >= 0 && h1 <= 15)
        }
    }
}
