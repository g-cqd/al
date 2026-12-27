/// NIST FIPS 204 ML-DSA (Dilithium) constant-time NEON `Simd4<u32>` Montgomery NTT & rounding arithmetic
/// over `Z_8380417[X]/(X^256 + 1)`.
///
/// Zero-heap, division-free 4-lane `Simd4<u32>` Cooley-Tukey forward NTT, Gentleman-Sande inverse NTT,
/// vectorized `pointwiseMul` / `pointwiseMac` / `polyReduce` / `polyCAddQ`, `Power2Round`, `Decompose`,
/// `MakeHint`, `UseHint`, and infinity-norm checks for ML-DSA-44, ML-DSA-65, and ML-DSA-87.
///
/// ```al
/// var z = Span<i32>(stack: 256)
/// MLDSARing.initZetas(&z)
/// expect(MLDSARing.modulusQ == 8380417 && MLDSARing.freeze(-1) == 8380416 && z[1] == 25847)
/// ```
proven mod al.std.crypto.ml_dsa_ntt

use al.std.crypto.constant_time
use al.std.intrinsics.simd

/// FIPS 204 ML-DSA polynomial ring `R_q` (`q = 8380417`, `n = 256`, `d = 13`).
pub struct MLDSARing: Sendable {
    /// FIPS 204 prime modulus `q = 8380417 = 2^23 - 2^13 + 1`.
    pub static var modulusQ: i32 spec { effects no_alloc, no_recursion; ensures result == 8380417 } { 8380417 }

    /// Constant-time Montgomery reduction: `a * 2^(-32) mod q` in `(-q, q)` for `|a| < 2^31 * q`.
    @inline(always)
    pub static fun montgomeryReduce(_ a: i64) -> i32
    spec { effects no_alloc, no_recursion } {
        let q: i64 = 8380417
        let qinv: i64 = 58728449
        let t: i64 = ((a *% qinv) << 32) >> 32
        let hi: i64 = (a -% (t *% q)) >> 32
        hi as i32
    }

    /// Constant-time 4-lane NEON signed Montgomery multiplication (`a * b * 2^(-32) mod q`) over `Simd4<u32>`.
    @inline(always)
    private static fun montMul4(_ va: Simd4<u32>, _ vb: Simd4<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } {
        let vZero = Simd4<u32>.splat(0)
        let vQ = Simd4<u32>.splat(8380417)
        let pLo: Simd2<u64> = va.umullLo(vb)
        let pHi: Simd2<u64> = va.umullHi(vb)
        let uProdHi = Simd4<u32>.make((pLo.lane(0) >> 32) as u32, (pLo.lane(1) >> 32) as u32, (pHi.lane(0) >> 32) as u32, (pHi.lane(1) >> 32) as u32)
        let sProdHi: Simd4<u32> = uProdHi -% ((vZero -% (va >> 31)) & vb) -% ((vZero -% (vb >> 31)) & va)
        let vt: Simd4<u32> = (va *% vb) *% Simd4<u32>.splat(58728449)
        let rLo: Simd2<u64> = vt.umullLo(vQ)
        let rHi: Simd2<u64> = vt.umullHi(vQ)
        let uTqHi = Simd4<u32>.make((rLo.lane(0) >> 32) as u32, (rLo.lane(1) >> 32) as u32, (rHi.lane(0) >> 32) as u32, (rHi.lane(1) >> 32) as u32)
        sProdHi -% (uTqHi -% ((vZero -% (vt >> 31)) & vQ))
    }

    @inline(always)
    private static fun smulHi8(_ va: Simd8<u32>, _ vb: Simd8<u32>) -> Simd8<u32>
    spec { effects no_alloc, no_recursion } {
        let vZero = Simd8<u32>.splat(0)
        let vMask = Simd8<u32>.splat(0xFFFF)
        let aL: Simd8<u32> = va & vMask
        let aH: Simd8<u32> = va >> 16
        let bL: Simd8<u32> = vb & vMask
        let bH: Simd8<u32> = vb >> 16
        let p0: Simd8<u32> = aL *% bL
        let p1: Simd8<u32> = aL *% bH
        let p2: Simd8<u32> = aH *% bL
        let mid: Simd8<u32> = (p0 >> 16) +% (p1 & vMask) +% (p2 & vMask)
        let uHi: Simd8<u32> = (aH *% bH) +% (p1 >> 16) +% (p2 >> 16) +% (mid >> 16)
        uHi -% ((vZero -% (va >> 31)) & vb) -% ((vZero -% (vb >> 31)) & va)
    }

    /// Constant-time 8-lane 256-bit `Simd8<u32>` signed Montgomery multiplication (`a * b * 2^(-32) mod q`) for AVX2/RVV.
    @inline(always)
    pub static fun montMul8(_ va: Simd8<u32>, _ vb: Simd8<u32>) -> Simd8<u32>
    spec { effects no_alloc, no_recursion } {
        let vQ = Simd8<u32>.splat(8380417)
        let vt: Simd8<u32> = (va *% vb) *% Simd8<u32>.splat(58728449)
        MLDSARing.smulHi8(va, vb) -% MLDSARing.smulHi8(vt, vQ)
    }

    /// Constant-time 8-lane 256-bit `Simd8<u32>` centered reduction modulo `q`.
    @inline(always)
    private static fun reduce32Vec8(_ va: Simd8<u32>) -> Simd8<u32>
    spec { effects no_alloc, no_recursion } {
        let v256 = Simd8<u32>.splat(256)
        let t: Simd8<u32> = (((va +% Simd8<u32>.splat(4_194_304)) >> 23) ^ v256) -% v256
        va -% (t *% Simd8<u32>.splat(8380417))
    }

    /// Constant-time 8-lane 256-bit `Simd8<u32>` branchless add `q` if negative.
    @inline(always)
    private static fun caddqVec8(_ va: Simd8<u32>) -> Simd8<u32>
    spec { effects no_alloc, no_recursion } {
        va +% ((Simd8<u32>.splat(0) -% (va >> 31)) & Simd8<u32>.splat(8380417))
    }

    /// Constant-time 4-lane NEON centered reduction modulo `q` (`(a + 2^22) >>_s 23`).
    @inline(always)
    private static fun reduce32Vec4(_ va: Simd4<u32>) -> Simd4<u32>
    spec { effects no_alloc, no_recursion } {
        let vHalf = Simd4<u32>.splat(4_194_304)
        let v256 = Simd4<u32>.splat(256)
        let vQ = Simd4<u32>.splat(8380417)
        let t: Simd4<u32> = (((va +% vHalf) >> 23) ^ v256) -% v256
        va -% (t *% vQ)
    }

    /// Constant-time 4-lane NEON branchless add `q` if negative.
    @inline(always)
    private static fun caddqVec4(_ va: Simd4<u32>) -> Simd4<u32> spec { effects no_alloc, no_recursion } { va +% ((Simd4<u32>.splat(0) -% (va >> 31)) & Simd4<u32>.splat(8380417)) }

    /// Constant-time centered reduction modulo `q` for `a <= 2^31 - 2^22 - 1`.
    @inline(always)
    pub static fun reduce32(_ a: i32) -> i32 spec { effects no_alloc, no_recursion } { a -% (((a +% (1 << 22)) >> 23) *% 8380417) }

    /// Branchless add `q` if input is negative.
    @inline(always)
    pub static fun caddq(_ a: i32) -> i32 spec { effects no_alloc, no_recursion } { a +% ((a >> 31) & 8380417) }

    /// Fully reduces `a` to canonical `[0, q)` in constant time.
    @inline(always)
    pub static fun freeze(_ a: i32) -> i32 spec { effects no_alloc, no_recursion } { MLDSARing.caddq(MLDSARing.reduce32(a)) }

    /// Loads the 256 FIPS 204 Montgomery NTT roots `zetas[k] = 1753^(BitRev_8(k)) * 2^32 mod q`.
    pub static fun initZetas(z: inout Span<i32>)
    spec { effects no_alloc, no_recursion; requires z.count >= 256 } {
        let t0: Span<i32> = [
            0, 25847, -2608894, -518909, 237124, -777960, -876248, 466468, 1826347, 2353451, -359251, -2091905, 3119733, -2884855, 3111497, 2680103,
            2725464, 1024112, -1079900, 3585928, -549488, -1119584, 2619752, -2108549, -2118186, -3859737, -1399561, -3277672, 1757237, -19422, 4010497, 280005,
            2706023, 95776, 3077325, 3530437, -1661693, -3592148, -2537516, 3915439, -3861115, -3043716, 3574422, -2867647, 3539968, -300467, 2348700, -539299,
            -1699267, -1643818, 3505694, -3821735, 3507263, -2140649, -1600420, 3699596, 811944, 531354, 954230, 3881043, 3900724, -2556880, 2071892, -2797779
        ]
        let t1: Span<i32> = [
            -3930395, -1528703, -3677745, -3041255, -1452451, 3475950, 2176455, -1585221, -1257611, 1939314, -4083598, -1000202, -3190144, -3157330, -3632928, 126922,
            3412210, -983419, 2147896, 2715295, -2967645, -3693493, -411027, -2477047, -671102, -1228525, -22981, -1308169, -381987, 1349076, 1852771, -1430430,
            -3343383, 264944, 508951, 3097992, 44288, -1100098, 904516, 3958618, -3724342, -8578, 1653064, -3249728, 2389356, -210977, 759969, -1316856,
            189548, -3553272, 3159746, -1851402, -2409325, -177440, 1315589, 1341330, 1285669, -1584928, -812732, -1439742, -3019102, -3881060, -3628969, 3839961
        ]
        let t2: Span<i32> = [
            2091667, 3407706, 2316500, 3817976, -3342478, 2244091, -2446433, -3562462, 266997, 2434439, -1235728, 3513181, -3520352, -3759364, -1197226, -3193378,
            900702, 1859098, 909542, 819034, 495491, -1613174, -43260, -522500, -655327, -3122442, 2031748, 3207046, -3556995, -525098, -768622, -3595838,
            342297, 286988, -2437823, 4108315, 3437287, -3342277, 1735879, 203044, 2842341, 2691481, -2590150, 1265009, 4055324, 1247620, 2486353, 1595974,
            -3767016, 1250494, 2635921, -3548272, -2994039, 1869119, 1903435, -1050970, -1333058, 1237275, -3318210, -1430225, -451100, 1312455, 3306115, -1962642
        ]
        let t3: Span<i32> = [
            -1279661, 1917081, -2546312, -1374803, 1500165, 777191, 2235880, 3406031, -542412, -2831860, -1671176, -1846953, -2584293, -3724270, 594136, -3776993,
            -2013608, 2432395, 2454455, -164721, 1957272, 3369112, 185531, -1207385, -3183426, 162844, 1616392, 3014001, 810149, 1652634, -3694233, -1799107,
            -3038916, 3523897, 3866901, 269760, 2213111, -975884, 1717735, 472078, -426683, 1723600, -1803090, 1910376, -1667432, -1104333, -260646, -3833893,
            -2939036, -2235985, -420899, -2286327, 183443, -976891, 1612842, -3545687, -554416, 3919660, -48306, -1362209, 3937738, 1400424, -846154, 1976782
        ]
        for i in 0..64 {
            z[i] = t0[i]
            z[64 + i] = t1[i]
            z[128 + i] = t2[i]
            z[192 + i] = t3[i]
        }
    }

    private static fun nttVecLayer(u: inout Span<u32>, off: usize, len: usize, start: usize, zetaU: u32)
    spec { effects no_alloc, no_recursion; requires off <= 65_536 && off + 256 <= u.count && start + len * 2 <= 256 } {
        if (Target.arch == .x86_64 || Target.arch == .riscv64) && len >= 8 {
            let vz8 = Simd8<u32>.splat(zetaU)
            var j: usize = start
            let end: usize = start +% len
            while j < end limit 32 {
                let va = Simd8<u32>.load(u, off +% j)
                let vb = Simd8<u32>.load(u, off +% j +% len)
                let vt: Simd8<u32> = MLDSARing.montMul8(vz8, vb)
                (va -% vt).store(&u, off +% j +% len)
                (va +% vt).store(&u, off +% j)
                j +%= 8
            }
            return
        }
        let vz = Simd4<u32>.splat(zetaU)
        var j: usize = start
        let end: usize = start +% len
        while j < end limit 64 {
            let va: Simd4<u32> = Simd4<u32>.load(u, at: off +% j)
            let vb: Simd4<u32> = Simd4<u32>.load(u, at: off +% j +% len)
            let vt: Simd4<u32> = MLDSARing.montMul4(vz, vb)
            (va -% vt).store(&u, at: off +% j +% len)
            (va +% vt).store(&u, at: off +% j)
            j +%= 4
        }
    }

    /// In-place Cooley-Tukey forward NTT over `a[off..off+256)` (FIPS 204 Algorithm 41, 4-lane NEON on `len >= 4`).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun ntt(a: inout Span<i32>, at off: usize, _ zetas: Span<i32>)
    spec {
        effects no_alloc, no_recursion
        requires off <= 65_536 && off + 256 <= a.count && zetas.count >= 256
    } {
        var u: Span<u32> = unsafe { Span(a.ptr as *u32, count: a.count) }
        var k: usize = 0
        var len: usize = 128
        for _ in 0..6 invariant len >= 4 && len <= 128 {
            var start: usize = 0
            while start < 256 limit 64 invariant start <= 256 {
                k += 1
                MLDSARing.nttVecLayer(&u, off: off, len: len, start: start, zetaU: zetas[k & 255] as u32)
                start += len * 2
            }
            len = len >> 1
        }
        // Final two narrow stages (len = 2, 1)
        for _ in 0..2 invariant len >= 1 && len <= 2 {
            var start: usize = 0
            while start < 256 limit 128 invariant start <= 256 {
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

    private static fun invNttVecLayer(u: inout Span<u32>, off: usize, len: usize, start: usize, negZetaU: u32)
    spec { effects no_alloc, no_recursion; requires off <= 65_536 && off + 256 <= u.count && start + len * 2 <= 256 } {
        if (Target.arch == .x86_64 || Target.arch == .riscv64) && len >= 8 {
            let vz8 = Simd8<u32>.splat(negZetaU)
            var j: usize = start
            let end: usize = start +% len
            while j < end limit 32 {
                let va = Simd8<u32>.load(u, off +% j)
                let vb = Simd8<u32>.load(u, off +% j +% len)
                (va +% vb).store(&u, off +% j)
                MLDSARing.montMul8(vz8, va -% vb).store(&u, off +% j +% len)
                j +%= 8
            }
            return
        }
        let vz = Simd4<u32>.splat(negZetaU)
        var j: usize = start
        let end: usize = start +% len
        while j < end limit 64 {
            let va: Simd4<u32> = Simd4<u32>.load(u, at: off +% j)
            let vb: Simd4<u32> = Simd4<u32>.load(u, at: off +% j +% len)
            (va +% vb).store(&u, at: off +% j)
            MLDSARing.montMul4(vz, va -% vb).store(&u, at: off +% j +% len)
            j +%= 4
        }
    }

    /// In-place Gentleman-Sande inverse NTT over `a[off..off+256)` outputting `a * 2^32 mod q` (FIPS 204 Algorithm 42, 4-lane NEON).
    @budget(maxTraps: 0, maxHeapAllocs: 0)
    pub static fun invNttToMont(a: inout Span<i32>, at off: usize, _ zetas: Span<i32>)
    spec {
        effects no_alloc, no_recursion
        requires off <= 65_536 && off + 256 <= a.count && zetas.count >= 256
    } {
        var k: usize = 256
        var len: usize = 1
        // First two narrow stages (len = 1, 2)
        for _ in 0..2 invariant len >= 1 && len <= 2 {
            var start: usize = 0
            while start < 256 limit 128 invariant start <= 256 {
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
        var u: Span<u32> = unsafe { Span(a.ptr as *u32, count: a.count) }
        for _ in 0..6 invariant len >= 4 && len <= 128 {
            var start: usize = 0
            while start < 256 limit 64 invariant start <= 256 {
                k -= 1
                let negZ = (0 -% zetas[k & 255]) as u32
                MLDSARing.invNttVecLayer(&u, off: off, len: len, start: start, negZetaU: negZ)
                start += len * 2
            }
            len = len << 1
        }
        if Target.arch == .x86_64 || Target.arch == .riscv64 {
            let vf8 = Simd8<u32>.splat(41978)
            for idx in 0..32 {
                let p: usize = off +% (idx *% 8)
                MLDSARing.montMul8(vf8, Simd8<u32>.load(u, p)).store(&u, p)
            }
        } else {
            let vf = Simd4<u32>.splat(41978)
            for idx in 0..64 {
                let p: usize = off +% (idx *% 4)
                MLDSARing.montMul4(vf, Simd4<u32>.load(u, at: p)).store(&u, at: p)
            }
        }
    }

    /// Vectorized pointwise Montgomery multiplication (`Simd8<u32>` on x86-64/RVV, `Simd4<u32>` NEON on ARM64).
    pub static fun pointwiseMul(
        c: inout Span<i32>, cOff: usize, _ a: Span<i32>, aOff: usize, _ b: Span<i32>, bOff: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires cOff <= 65_536 && cOff + 256 <= c.count && aOff <= 65_536 && aOff + 256 <= a.count && bOff <= 65_536 && bOff + 256 <= b.count
    } {
        var uc: Span<u32> = unsafe { Span(c.ptr as *u32, count: c.count) }
        let ua: Span<u32> = unsafe { Span(a.ptr as *u32, count: a.count) }
        let ub: Span<u32> = unsafe { Span(b.ptr as *u32, count: b.count) }
        if Target.arch == .x86_64 || Target.arch == .riscv64 {
            for idx in 0..32 { let s: usize = idx *% 8
                MLDSARing.montMul8(Simd8<u32>.load(ua, aOff +% s), Simd8<u32>.load(ub, bOff +% s)).store(&uc, cOff +% s) }
        } else {
            for idx in 0..64 { let s: usize = idx *% 4
                MLDSARing.montMul4(Simd4<u32>.load(ua, at: aOff +% s), Simd4<u32>.load(ub, at: bOff +% s)).store(&uc, at: cOff +% s) }
        }
    }

    /// Vectorized pointwise Montgomery multiply-accumulate (`Simd8<u32>` on x86-64/RVV, `Simd4<u32>` NEON on ARM64).
    pub static fun pointwiseMac(
        c: inout Span<i32>, cOff: usize, _ a: Span<i32>, aOff: usize, _ b: Span<i32>, bOff: usize
    )
    spec {
        effects no_alloc, no_recursion
        requires cOff <= 65_536 && cOff + 256 <= c.count && aOff <= 65_536 && aOff + 256 <= a.count && bOff <= 65_536 && bOff + 256 <= b.count
    } {
        var uc: Span<u32> = unsafe { Span(c.ptr as *u32, count: c.count) }
        let ua: Span<u32> = unsafe { Span(a.ptr as *u32, count: a.count) }
        let ub: Span<u32> = unsafe { Span(b.ptr as *u32, count: b.count) }
        if Target.arch == .x86_64 || Target.arch == .riscv64 {
            for idx in 0..32 { let s: usize = idx *% 8
                let prod: Simd8<u32> = MLDSARing.montMul8(Simd8<u32>.load(ua, aOff +% s), Simd8<u32>.load(ub, bOff +% s))
                (Simd8<u32>.load(uc, cOff +% s) +% prod).store(&uc, cOff +% s) }
        } else {
            for idx in 0..64 { let s: usize = idx *% 4
                let prod: Simd4<u32> = MLDSARing.montMul4(Simd4<u32>.load(ua, at: aOff +% s), Simd4<u32>.load(ub, at: bOff +% s))
                (Simd4<u32>.load(uc, at: cOff +% s) +% prod).store(&uc, at: cOff +% s) }
        }
    }

    /// Reduces all 256 coefficients in-place via vectorized `reduce32` (`Simd8<u32>` on x86-64/RVV, `Simd4<u32>` on ARM64).
    pub static fun polyReduce(a: inout Span<i32>, at off: usize)
    spec { effects no_alloc, no_recursion; requires off <= 65_536 && off + 256 <= a.count } {
        var u: Span<u32> = unsafe { Span(a.ptr as *u32, count: a.count) }
        if Target.arch == .x86_64 || Target.arch == .riscv64 {
            for idx in 0..32 { let p: usize = off +% (idx *% 8)
                MLDSARing.reduce32Vec8(Simd8<u32>.load(u, p)).store(&u, p) }
        } else {
            for idx in 0..64 { let p: usize = off +% (idx *% 4)
                MLDSARing.reduce32Vec4(Simd4<u32>.load(u, at: p)).store(&u, at: p) }
        }
    }

    /// Maps all 256 coefficients in-place into `[0, q)` via vectorized `caddq` (`Simd8<u32>` on x86-64/RVV, `Simd4<u32>` on ARM64).
    pub static fun polyCAddQ(a: inout Span<i32>, at off: usize)
    spec { effects no_alloc, no_recursion; requires off <= 65_536 && off + 256 <= a.count } {
        var u: Span<u32> = unsafe { Span(a.ptr as *u32, count: a.count) }
        if Target.arch == .x86_64 || Target.arch == .riscv64 {
            for idx in 0..32 { let p: usize = off +% (idx *% 8)
                MLDSARing.caddqVec8(Simd8<u32>.load(u, p)).store(&u, p) }
        } else {
            for idx in 0..64 { let p: usize = off +% (idx *% 4)
                MLDSARing.caddqVec4(Simd4<u32>.load(u, at: p)).store(&u, at: p) }
        }
    }

    /// FIPS 204 Algorithm 35 `Power2Round(r)` with `d = 13`: writes `r1` into `a1` and `r0` into `a0`.
    @inline(always)
    pub static fun power2Round(_ r: i32, a1: inout i32, a0: inout i32) spec { effects no_alloc, no_recursion } {
        let r1: i32 = (r +% (1 << 12) -% 1) >> 13
        a1 = r1
        a0 = r -% (r1 << 13)
    }

    /// FIPS 204 Algorithm 36 `Decompose(r)` for `gamma2 = (q-1)/88 = 95232` (`mode == 44`) or `(q-1)/32 = 261888` (`mode != 44`).
    @inline(always)
    pub static fun decompose(_ r: i32, gamma2Is95232: bool, a1: inout i32, a0: inout i32) spec { effects no_alloc, no_recursion } {
        var r1: i32 = (r +% 127) >> 7
        if gamma2Is95232 {
            r1 = (r1 *% 11275 +% (1 << 23)) >> 24
            r1 = r1 ^ (((43 -% r1) >> 31) & r1)
            let r0: i32 = r -% (r1 *% 190464)
            a1 = r1
            a0 = r0 -% (((4190208 -% r0) >> 31) & 8380417)
        } else {
            r1 = ((r1 *% 1025 +% (1 << 21)) >> 22) & 15
            let r0: i32 = r -% (r1 *% 523776)
            a1 = r1
            a0 = r0 -% (((4190208 -% r0) >> 31) & 8380417)
        }
    }

    /// FIPS 204 Algorithm 39 `MakeHint(z, r)`: returns `1` iff `HighBits(r) != HighBits(r + z)`.
    @inline(always)
    pub static fun makeHint(_ z: i32, _ r: i32, gamma2Is95232: bool) -> u8 spec { effects no_alloc, no_recursion } {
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
    pub static fun useHint(_ r: i32, hint: u8, gamma2Is95232: bool) -> i32 spec { effects no_alloc, no_recursion } {
        var r1: i32 = 0
        var r0: i32 = 0
        MLDSARing.decompose(r, gamma2Is95232: gamma2Is95232, &r1, &r0)
        if hint == 0 { return r1 }
        if gamma2Is95232 { return r0 > 0 ? (r1 == 43 ? 0 : (r1 +% 1)) : (r1 == 0 ? 43 : (r1 -% 1)) }
        r0 > 0 ? ((r1 +% 1) & 15) : ((r1 -% 1) & 15)
    }

    /// Returns `true` iff all 256 coefficients of `a[off..off+256)` satisfy `|a[i]| < bound`.
    pub static fun checkNorm(_ a: Span<i32>, at off: usize, bound: i32) -> bool
    spec { effects no_alloc, no_recursion; requires off <= 65_536 && off + 256 <= a.count } {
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

suite "FIPS 204 ML-DSA NEON Montgomery NTT, Negacyclic Convolution, Power2Round & Decompose" {
    test "NEON NTT round-trip and negacyclic multiplication match schoolbook mod (X^256 + 1, 8380417)" {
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
        MLDSARing.polyReduce(&cNtt, at: 0)
        MLDSARing.polyCAddQ(&cNtt, at: 0)
        expect(cNtt[0] >= 0 && cNtt[0] < 8380417)
        // Verify 8-lane Simd8<u32> montMul8 matches scalar montgomeryReduce across signed edge lanes
        let va8 = Simd8<u32>.make(0, 1, 0 -% 1, 25847, 0 -% 2608894, 8380416, 0 -% 8380416, 41978)
        let vb8 = Simd8<u32>.make(25847, 0 -% 2608894, 41978, 41978, 0 -% 518909, 8380416, 25847, 0 -% 1)
        let vr8: Simd8<u32> = MLDSARing.montMul8(va8, vb8)
        for lane in 0..8 {
            let ea = (va8[lane] as i32) as i64
            let eb = (vb8[lane] as i32) as i64
            expect((vr8[lane] as i32) == MLDSARing.montgomeryReduce(ea *% eb))
        }
    }

    test "Power2Round & Decompose exact algebraic identities for ML-DSA-44 and ML-DSA-65/87" {
        for step in 0..256 {
            let r = ((step * 32717 + 13) % 8380417) as i32
            var r1: i32 = 0
            var r0: i32 = 0
            MLDSARing.power2Round(r, &r1, &r0)
            expect(r1 * 8192 + r0 == r && r0 > -4096 && r0 <= 4096)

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
