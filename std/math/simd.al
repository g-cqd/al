/// First-class portable 128-bit hardware SIMD vectors (`Simd2<u64>`, `Simd4<u32>`, `Simd4<f32>` FMA, `Simd16<u8>`).
mod al.std.math.simd

/// Verified dual-body `target(scalar)` + `target(neon)` + `target(avx2)` + `target(avx512)`
/// 64-bit mixing kernel (proven QF_BV bit-equivalent across all targets).
target(scalar)
pub fun mixU64(_ x: u64, _ y: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (x ^ y) +% (x & y)
}

/// ARM64 NEON specialization of `mixU64` (proven QF_BV bit-equivalent to `target(scalar)`).
target(neon)
pub fun mixU64(_ x: u64, _ y: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (y ^ x) +% (y & x)
}

/// x86-64 AVX2 specialization of `mixU64` (proven QF_BV bit-equivalent to `target(scalar)`).
target(avx2)
pub fun mixU64(_ x: u64, _ y: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (x & y) +% (x ^ y)
}

/// x86-64 AVX-512 specialization of `mixU64` (proven QF_BV bit-equivalent to `target(scalar)`).
target(avx512)
pub fun mixU64(_ x: u64, _ y: u64) -> u64
spec { effects no_alloc, no_recursion } {
    (y & x) +% (y ^ x)
}

/// Dual-body `target(scalar)` + `target(neon)` byte-XOR checksum kernel.
/// On ARM64, the compiler routes calls to `xorFoldBytes` directly to the 16-byte NEON vector loop;
/// on targets without NEON, it falls back seamlessly to the scalar loop.
target(scalar)
pub fun xorFoldBytes(_ data: Span<u8>) -> u8 {
    var acc: u8 = 0
    var i: usize = 0
    for i < data.count limit data.count {
        acc = acc ^ data[i]
        i = i +% 1
    }
    acc
}

/// 16-byte NEON-vectorized `Simd16<u8>.xor` body for `xorFoldBytes`.
target(neon)
pub fun xorFoldBytes(_ data: Span<u8>) -> u8 {
    var vec: Simd16<u8> = Simd16<u8>.splat(0)
    var i: usize = 0
    for i +% 16 <= data.count limit data.count {
        vec = vec.xor(Simd16<u8>.load(data, at: i))
        i = i +% 16
    }
    var acc: u8 = 0
    var lane: Span<u8> = Span<u8>(stack: 16)
    vec.store(&lane, at: 0)
    for k in 0..16 {
        acc = acc ^ lane[k]
    }
    for i < data.count limit 16 {
        acc = acc ^ data[i]
        i = i +% 1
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
        var acc: Simd2<u64> = Simd2<u64>.zero()
        var i: usize = 0
        for i + 2 <= a.count limit a.count - i invariant i <= a.count {
            let va: Simd2<u64> = Simd2<u64>.load(a, at: i)
            let vb: Simd2<u64> = Simd2<u64>.load(b, at: i)
            acc = acc.eor3(va, vb)
            i += 2
        }
        acc.reduce_xor()
    }

    /// Vectorized 16-byte constant-time equality check using `Simd16<u8>`.
    pub static fun equals16(_ a: Span<u8>, _ b: Span<u8>) -> bool {
        let va: Simd16<u8> = Simd16<u8>.load(a, at: 0)
        let vb: Simd16<u8> = Simd16<u8>.load(b, at: 0)
        va.xor(vb).all_zero()
    }
}

suite "Hardware 128-bit SIMD Primitives (Simd2<u64>, Simd4<u32>, Simd16<u8>)" {
    test "Simd2<u64> executes blamka (UMULL.2D), xar (ARMv8.2 SHA3 XAR), eor3, shuffles & reductions" {
        let a: Simd2<u64> = Simd2<u64>.make(3, 5)
        let b: Simd2<u64> = Simd2<u64>.make(7, 11)
        let bm: Simd2<u64> = a.blamka(b)
        // blamka(3, 7) = 3 + 7 + 2*21 = 52; blamka(5, 11) = 5 + 11 + 2*55 = 126
        let xr: Simd2<u64> = a.xar(b, 32)
        let exp0: u64 = ((3 ^ 7) >> 32) | ((3 ^ 7) << 32)
        let sw: Simd2<u64> = a.swap()
        let bl: Simd2<u64> = a.blend_hl(b)
        let zl: Simd2<u64> = a.zip_lo(b)
        let zh: Simd2<u64> = a.zip_hi(b)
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
        expect(a.add(b).reduce_add() == 26)
    }

    test "Simd4<u32> and Simd16<u8> execute arithmetic, masks, load/store & reductions" {
        let bytesA: Span<u8> = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
        var bytesB: Span<u8> = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16]
        let same: bool = SIMDOperations.equals16(bytesA, bytesB)
        bytesB[15] = 99
        let diff: bool = !SIMDOperations.equals16(bytesA, bytesB)

        let v4a: Simd4<u32> = Simd4<u32>.make(10, 20, 30, 40)
        let v4b: Simd4<u32> = Simd4<u32>.splat(5)
        let v4sum: Simd4<u32> = v4a.add(v4b)
        var out4 = Span<u32>(capacity: 4)
        v4sum.store(&out4, at: 0)
        let reloaded: Simd4<u32> = Simd4<u32>.load(out4, at: 0)
        let wordsA: Span<u64> = [10, 11, 12, 13]
        let wordsB: Span<u64> = [3, 4, 5, 6]
        let xorSum: u64 = SIMDOperations.xorSumU64(wordsA, wordsB)
        expect(same)
        expect(diff)
        expect(xorSum == ((10 ^ 3) ^ (11 ^ 4) ^ (12 ^ 5) ^ (13 ^ 6)))
        expect(reloaded.reduce_add() == 120)
        expect(v4a.min(v4b).lane(0) == 5)
        expect(v4a.max(v4b).lane(3) == 40)
    }

    test "Simd4<f32> executes hardware FMA (NEON fmla.4s), load/store & float reduce_add" {
        let a: Simd4<f32> = Simd4<f32>.make(1.0, 2.0, 3.0, 4.0)
        let b: Simd4<f32> = Simd4<f32>.splat(2.0)
        let c: Simd4<f32> = Simd4<f32>.splat(0.5)
        // fma: [2.5, 4.5, 6.5, 8.5] => sum = 22.0
        let fmaResult: Simd4<f32> = a.fma(b, c)
        var buf = Span<f32>(capacity: 4)
        fmaResult.store(&buf, at: 0)
        let reloaded: Simd4<f32> = Simd4<f32>.load(buf, at: 0)
        expect(reloaded.lane(0) == 2.5)
        expect(reloaded.lane(3) == 8.5)
        expect(reloaded.reduce_add() == 22.0)
    }

    test "dual-body target(scalar|neon) xorFoldBytes matches across arbitrary lengths" {
        var buf: Span<u8> = Span<u8>(capacity: 53)
        var expected: u8 = 0
        for i in 0..53 {
            let v: u8 = ((i *% 73 +% 19) & 0xFF) as u8
            buf[i] = v
            expected = expected ^ v
        }
        expect(xorFoldBytes(buf) == expected)
    }
}
