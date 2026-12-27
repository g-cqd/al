/// First-class portable 128-bit & 256-bit hardware SIMD vectors (`Simd2<u64>`, `Simd4<u32>`, `Simd4<f32>`, `Simd16<u8>`, `Simd8<f32>`, `Simd8<u32>`).
///
/// ```al
/// let a = Simd2<u64>.make(3, 5)
/// let b = Simd2<u64>.make(7, 11)
/// let bm: Simd2<u64> = a.blamka(b)
/// expect(bm.lane(0) == 52 && bm.lane(1) == 126)
/// ```
proven mod al.std.math.simd

/// Verified dual-body `target(scalar)` + `target(neon)` + `target(avx2)` + `target(avx512)`
/// 64-bit mixing kernel (proven QF_BV bit-equivalent across all targets).
@target(scalar)
pub fun mixU64(_ x: u64, _ y: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (x ^ y) +% (x & y)
}

/// ARM64 NEON specialization of `mixU64` (proven QF_BV bit-equivalent to `target(scalar)`).
@target(neon)
pub fun mixU64(_ x: u64, _ y: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (y ^ x) +% (y & x)
}

/// x86-64 AVX2 specialization of `mixU64` (proven QF_BV bit-equivalent to `target(scalar)`).
@target(avx2)
pub fun mixU64(_ x: u64, _ y: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (x & y) +% (x ^ y)
}

/// x86-64 AVX-512 specialization of `mixU64` (proven QF_BV bit-equivalent to `target(scalar)`).
@target(avx512)
pub fun mixU64(_ x: u64, _ y: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (y & x) +% (y ^ x)
}

/// Dual-body `target(scalar)` + `target(neon)` byte-XOR checksum kernel.
/// On ARM64, the compiler routes calls to `xorFoldBytes` directly to the 16-byte NEON vector loop;
/// on targets without NEON, it falls back seamlessly to the scalar loop.
@target(scalar)
pub fun xorFoldBytes(_ data: Span<u8>) -> u8 {
    var acc: u8 = 0
    var i: usize = 0
    while i < data.count limit data.count {
        acc ^= data[i]
        i +%= 1
    }
    acc
}

/// 16-byte NEON-vectorized `Simd16<u8>.xor` body for `xorFoldBytes`.
@target(neon)
pub fun xorFoldBytes(_ data: Span<u8>) -> u8 {
    var vec = Simd16<u8>.splat(0)
    var i: usize = 0
    while i +% 16 <= data.count limit data.count {
        vec = vec.xor(Simd16<u8>.load(data, at: i))
        i +%= 16
    }
    var acc: u8 = 0
    var lane = Span<u8>(stack: 16)
    vec.store(&lane, at: 0)
    for k in 0..16 {
        acc ^= lane[k]
    }
    while i < data.count limit 16 {
        acc ^= data[i]
        i +%= 1
    }
    acc
}

/// Portable 128-bit hardware SIMD vector helpers (`Simd2<u64>`, `Simd4<u32>`, `Simd16<u8>`).
/// Lowers directly to native NEON / SHA3 / AVX2 / WASM `v128` vector instructions.
pub struct SIMDOperations: Sendable {
    /// Vectorized `u64` XOR-accumulate over 2-lane `Simd2<u64>` pairs.
    pub static fun xorSumU64(_ a: Span<u64>, _ b: Span<u64>) -> u64
    spec {
        requires a.count <= b.count && a.count <= 1_000_000_000
    } {
        var acc = Simd2<u64>.zero()
        var i: usize = 0
        while i + 2 <= a.count limit a.count - i invariant i <= a.count {
            let va = Simd2<u64>.load(a, at: i)
            let vb = Simd2<u64>.load(b, at: i)
            acc = acc.eor3(va, vb)
            i += 2
        }
        acc.reduceXor()
    }

    /// Vectorized 16-byte constant-time equality check using `Simd16<u8>`.
    pub static fun equals16(_ a: Span<u8>, _ b: Span<u8>) -> bool {
        let va = Simd16<u8>.load(a, at: 0)
        let vb = Simd16<u8>.load(b, at: 0)
        va.xor(vb).allZero()
    }

    /// 256-bit `Simd8<f32>` horizontal sum (`<8 x float>`, AVX2 `vaddps %ymm` / RVV `vfadd.vv` / 2x NEON) with trap-free counted loop + scalar tail.
    pub static fun sum8(_ a: Span<f32>) -> f32
    spec {
        effects no_alloc, no_recursion
        requires a.count <= 1_000_000_000
    } {
        var acc: Simd8<f32> = Simd8<f32>.splat(0.0)
        let groups: usize = a.count >> 3
        for g in 0..groups {
            acc = acc + Simd8<f32>.load(a, at: g << 3)
        }
        var total: f32 = acc.reduceAdd()
        var i: usize = groups << 3
        while i < a.count limit 8 invariant i <= a.count {
            total = total + a[i]
            i +%= 1
        }
        total
    }

    /// 256-bit `Simd8<f32>` fused multiply-accumulate dot product (`fma` + `reduceAdd`) with trap-free counted loop + scalar tail.
    pub static fun dot8(_ a: Span<f32>, _ b: Span<f32>) -> f32
    spec {
        effects no_alloc, no_recursion
        requires a.count <= b.count && a.count <= 1_000_000_000
    } {
        var acc: Simd8<f32> = Simd8<f32>.splat(0.0)
        let groups: usize = a.count >> 3
        for g in 0..groups {
            let off: usize = g << 3
            let va: Simd8<f32> = Simd8<f32>.load(a, at: off)
            let vb: Simd8<f32> = Simd8<f32>.load(b, at: off)
            acc = va.fma(vb, acc)
        }
        var total: f32 = acc.reduceAdd()
        var i: usize = groups << 3
        while i < a.count limit 8 invariant i <= a.count {
            total = total + a[i] * b[i]
            i +%= 1
        }
        total
    }

    /// 256-bit `Simd8<f32>` in-place AXPY kernel (`y[i] = alpha * x[i] + y[i]`) using `Simd8<f32>.fma` with trap-free counted loop + scalar tail.
    pub static fun axpy8(alpha: f32, _ x: Span<f32>, _ y: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires x.count <= y.count && x.count <= 1_000_000_000
    } {
        let va: Simd8<f32> = Simd8<f32>.splat(alpha)
        let groups: usize = x.count >> 3
        for g in 0..groups {
            let off: usize = g << 3
            let vx: Simd8<f32> = Simd8<f32>.load(x, at: off)
            let vy: Simd8<f32> = Simd8<f32>.load(y, at: off)
            va.fma(vx, vy).store(&y, at: off)
        }
        var i: usize = groups << 3
        while i < x.count limit 8 invariant i <= x.count {
            y[i] = alpha * x[i] + y[i]
            i +%= 1
        }
    }

    /// 256-bit `Simd8<u32>` vectorized XOR-mix fold (`(va +% vb) ^ vb`) across 8-lane `u32` chunks with trap-free counted loop + scalar tail.
    pub static fun xorMix8(_ a: Span<u32>, _ b: Span<u32>) -> u32
    spec {
        effects no_alloc, no_recursion
        requires a.count <= b.count && a.count <= 1_000_000_000
    } {
        var acc: Simd8<u32> = Simd8<u32>.splat(0)
        let groups: usize = a.count >> 3
        for g in 0..groups {
            let off: usize = g << 3
            let va: Simd8<u32> = Simd8<u32>.load(a, at: off)
            let vb: Simd8<u32> = Simd8<u32>.load(b, at: off)
            acc = acc ^ ((va +% vb) ^ vb)
        }
        var folded: u32 = 0
        for k in 0..8 {
            folded ^= acc[k]
        }
        var i: usize = groups << 3
        while i < a.count limit 8 invariant i <= a.count {
            folded ^= (a[i] +% b[i]) ^ b[i]
            i +%= 1
        }
        folded
    }

    /// 128-bit `Simd2<f64>` double-precision FMA dot product (`FMLA.2D` / `VFMADD231PD`) with counted loop + scalar tail.
    pub static fun dot2F64(_ a: Span<f64>, _ b: Span<f64>) -> f64
    spec {
        effects no_alloc, no_recursion
        requires a.count <= b.count && a.count <= 1_000_000_000
    } {
        var acc: Simd2<f64> = Simd2<f64>.splat(0.0)
        let pairs: usize = a.count >> 1
        for g in 0..pairs {
            let off: usize = g << 1
            let va: Simd2<f64> = Simd2<f64>.load(a, at: off)
            let vb: Simd2<f64> = Simd2<f64>.load(b, at: off)
            acc = va.fma(vb, acc)
        }
        var total: f64 = acc.reduceAdd()
        let tail: usize = pairs << 1
        if tail < a.count {
            total = total + a[tail] * b[tail]
        }
        total
    }

    /// 128-bit `Simd2<f64>` double-precision in-place AXPY (`y[i] = alpha * x[i] + y[i]`) using `Simd2<f64>.fma` + scalar tail.
    pub static fun axpy2F64(alpha: f64, _ x: Span<f64>, _ y: inout Span<f64>)
    spec {
        effects no_alloc, no_recursion
        requires x.count <= y.count && x.count <= 1_000_000_000
    } {
        let va: Simd2<f64> = Simd2<f64>.splat(alpha)
        let pairs: usize = x.count >> 1
        for g in 0..pairs {
            let off: usize = g << 1
            let vx: Simd2<f64> = Simd2<f64>.load(x, at: off)
            let vy: Simd2<f64> = Simd2<f64>.load(y, at: off)
            va.fma(vx, vy).store(&y, at: off)
        }
        let tail: usize = pairs << 1
        if tail < x.count {
            y[tail] = alpha * x[tail] + y[tail]
        }
    }
}

suite "Hardware 128-bit SIMD Primitives (Simd2<u64>, Simd4<u32>, Simd16<u8>)" {
    test "Simd2<u64> executes blamka (UMULL.2D), xar (ARMv8.2 SHA3 XAR), eor3, shuffles & reductions" {
        let a = Simd2<u64>.make(3, 5)
        let b = Simd2<u64>.make(7, 11)
        let bm: Simd2<u64> = a.blamka(b)
        // blamka(3, 7) = 3 + 7 + 2*21 = 52; blamka(5, 11) = 5 + 11 + 2*55 = 126
        let xr: Simd2<u64> = a.xar(b, 32)
        let exp0: u64 = ((3 ^ 7) >> 32) | ((3 ^ 7) << 32)
        let sw: Simd2<u64> = a.swap()
        let bl: Simd2<u64> = a.blendHL(b)
        let zl: Simd2<u64> = a.zipLo(b)
        let zh: Simd2<u64> = a.zipHi(b)
        expect(bm.lane(0) == 52)
        expect(bm.lane(1) == 126)
        expect(xr.lane(0) == exp0)
        expect(sw.lane(0) == 5)
        expect(sw.lane(1) == 3)
        expect(bl.lane(0) == 5)
        expect(bl.lane(1) == 7)
        expect(zl.lane(0) == 3)
        expect(zl.lane(1) == 7)
        expect(zh.lane(0) == 5)
        expect(zh.lane(1) == 11)
        expect(a.add(b).reduceAdd() == 26)
    }

    test "Simd4<u32> and Simd16<u8> execute arithmetic, masks, load/store & reductions" {
        let bytesA: Span<u8> = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
        var bytesB: Span<u8> = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
        let same: bool = SIMDOperations.equals16(bytesA, bytesB)
        bytesB[15] = 99
        let diff: bool = !SIMDOperations.equals16(bytesA, bytesB)

        let v4a = Simd4<u32>.make(10, 20, 30, 40)
        let v4b = Simd4<u32>.splat(5)
        let v4sum: Simd4<u32> = v4a.add(v4b)
        var out4 = Span<u32>(stack: 4)
        v4sum.store(&out4, at: 0)
        let reloaded = Simd4<u32>.load(out4, at: 0)
        let wordsA: Span<u64> = [10, 11, 12, 13]
        let wordsB: Span<u64> = [3, 4, 5, 6]
        let xorSum: u64 = SIMDOperations.xorSumU64(wordsA, wordsB)
        expect(same)
        expect(diff)
        expect(xorSum == ((10 ^ 3) ^ (11 ^ 4) ^ (12 ^ 5) ^ (13 ^ 6)))
        expect(reloaded.reduceAdd() == 120)
        expect(v4a.min(v4b).lane(0) == 5)
        expect(v4a.max(v4b).lane(3) == 40)
    }

    test "Simd4<f32> executes hardware FMA (NEON fmla.4s), load/store & float reduce_add" {
        let a = Simd4<f32>.make(1.0, 2.0, 3.0, 4.0)
        let b = Simd4<f32>.splat(2.0)
        let c = Simd4<f32>.splat(0.5)
        // fma: [2.5, 4.5, 6.5, 8.5] => sum = 22.0
        let fmaResult: Simd4<f32> = a.fma(b, c)
        var buf = Span<f32>(stack: 4)
        fmaResult.store(&buf, at: 0)
        let reloaded = Simd4<f32>.load(buf, at: 0)
        expect(reloaded.lane(0) == 2.5)
        expect(reloaded.lane(3) == 8.5)
        expect(reloaded.reduceAdd() == 22.0)
    }

    test "dual-body target(scalar|neon) xorFoldBytes matches across arbitrary lengths" {
        var buf = Span<u8>(stack: 53)
        var expected: u8 = 0
        for i in 0..53 {
            let v = ((i *% 73 +% 19) & 0xFF) as u8
            buf[i] = v
            expected ^= v
        }
        expect(xorFoldBytes(buf) == expected)
    }

    test "256-bit Simd8<f32> (sum8, dot8, axpy8) and Simd8<u32> (xorMix8) handle vector + scalar tail cleanly" {
        var x = Span<f32>(stack: 19)
        var y = Span<f32>(stack: 19)
        var expSum: f32 = 0.0
        var expDot: f32 = 0.0
        for i in 0..19 {
            let fx = (i +% 1) as f32
            let fy = ((i % 4) +% 1) as f32
            x[i] = fx
            y[i] = fy
            expSum = expSum + fx
            expDot = expDot + fx * fy
        }
        expect(SIMDOperations.sum8(x) == expSum)
        expect(SIMDOperations.dot8(x, y) == expDot)
        SIMDOperations.axpy8(alpha: 2.0, x, &y)
        // y[0] = 2*1 + 1 = 3.0; y[18] = 2*19 + 3 = 41.0
        expect(y[0] == 3.0 && y[8] == 19.0 && y[18] == 41.0)

        var ua = Span<u32>(stack: 19)
        var ub = Span<u32>(stack: 19)
        var expMix: u32 = 0
        for i in 0..19 {
            let av = (i *% 13 +% 7) as u32
            let bv = (i *% 5 +% 3) as u32
            ua[i] = av
            ub[i] = bv
            expMix ^= (av +% bv) ^ bv
        }
        expect(SIMDOperations.xorMix8(ua, ub) == expMix)

        // Verify double-precision Simd2<f64> dot2F64 & axpy2F64 (odd length 7 exercises vector pairs + tail!)
        var dx = Span<f64>(stack: 7)
        var dy = Span<f64>(stack: 7)
        var expDot64: f64 = 0.0
        for i in 0..7 {
            let vx = (i +% 1) as f64
            let vy = ((i +% 2) as f64) * 0.5
            dx[i] = vx
            dy[i] = vy
            expDot64 = expDot64 + vx * vy
        }
        expect(SIMDOperations.dot2F64(dx, dy) == expDot64)
        SIMDOperations.axpy2F64(alpha: 3.0, dx, &dy)
        expect(dy[0] == 4.0 && dy[4] == 18.0 && dy[6] == 25.0)
    }
}
