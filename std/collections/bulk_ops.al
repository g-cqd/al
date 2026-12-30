/// Single-proxy multi-ISA bulk bitset algebra (`BitSetBulk`, `proven`, `no_alloc`, `no_recursion`, 0 `unsafe`).
///
/// Every public operation dispatches transparently via `@target(neon | avx2 | wasm_simd | scalar)` with zero
/// feature-detection branches exposed to callers.
proven mod al.std.collections.bulk_ops

use al.std.intrinsics.simd

/// Hardware-accelerated word-parallel bitset bulk algebra over caller-owned `Span<u64>` buffers.
pub struct BitSetBulk: Sendable {
    private static fun minUsize(_ a: usize, _ b: usize) -> usize
    spec { effects no_alloc, no_recursion; ensures result <= a && result <= b } {
        a < b ? a : b
    }

    // MARK: - unionInPlace (`dst |= src`)

    private static fun unionScalar(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        let n: usize = BitSetBulk.minUsize(dst.count, src.count)
        var i: usize = 0
        while i < n limit 1_048_576 {
            dst[i] |= src[i]
            i +%= 1
        }
    }

    private static fun unionSimd2(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        let n: usize = BitSetBulk.minUsize(dst.count, src.count)
        let n4: usize = n & 0xFFFF_FFFF_FFFF_FFFC
        var i: usize = 0
        while i < n4 limit 262_144 invariant i <= n4 {
            let d0: Simd2<u64> = Simd2<u64>.load(dst, at: i)
            let d1: Simd2<u64> = Simd2<u64>.load(dst, at: i + 2)
            let s0: Simd2<u64> = Simd2<u64>.load(src, at: i)
            let s1: Simd2<u64> = Simd2<u64>.load(src, at: i + 2)
            d0.or(s0).store(&dst, at: i)
            d1.or(s1).store(&dst, at: i + 2)
            i += 4
        }
        while i < n limit 4 invariant i <= n {
            dst[i] |= src[i]
            i += 1
        }
    }

    /// Computes `dst |= src` in-place across `min(dst.count, src.count)` 64-bit words (`NEON`).
    pub @target(neon) static fun unionInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.unionSimd2(&dst, src)
    }

    /// Computes `dst |= src` in-place across `min(dst.count, src.count)` 64-bit words (`AVX2`).
    pub @target(avx2) static fun unionInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.unionSimd2(&dst, src)
    }

    /// Computes `dst |= src` in-place across `min(dst.count, src.count)` 64-bit words (`WASM SIMD`).
    pub @target(wasm_simd) static fun unionInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.unionSimd2(&dst, src)
    }

    /// Portable scalar fallback for `unionInPlace`.
    pub @target(scalar) static fun unionInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.unionScalar(&dst, src)
    }

    // MARK: - intersectInPlace (`dst &= src`)

    private static fun intersectScalar(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        let n: usize = BitSetBulk.minUsize(dst.count, src.count)
        var i: usize = 0
        while i < n limit 1_048_576 {
            dst[i] &= src[i]
            i +%= 1
        }
    }

    private static fun intersectSimd2(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        let n: usize = BitSetBulk.minUsize(dst.count, src.count)
        let n4: usize = n & 0xFFFF_FFFF_FFFF_FFFC
        var i: usize = 0
        while i < n4 limit 262_144 invariant i <= n4 {
            let d0: Simd2<u64> = Simd2<u64>.load(dst, at: i)
            let d1: Simd2<u64> = Simd2<u64>.load(dst, at: i + 2)
            let s0: Simd2<u64> = Simd2<u64>.load(src, at: i)
            let s1: Simd2<u64> = Simd2<u64>.load(src, at: i + 2)
            d0.and(s0).store(&dst, at: i)
            d1.and(s1).store(&dst, at: i + 2)
            i += 4
        }
        while i < n limit 4 invariant i <= n {
            dst[i] &= src[i]
            i += 1
        }
    }

    /// Computes `dst &= src` in-place across `min(dst.count, src.count)` 64-bit words (`NEON`).
    pub @target(neon) static fun intersectInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.intersectSimd2(&dst, src)
    }

    /// Computes `dst &= src` in-place across `min(dst.count, src.count)` 64-bit words (`AVX2`).
    pub @target(avx2) static fun intersectInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.intersectSimd2(&dst, src)
    }

    /// Computes `dst &= src` in-place across `min(dst.count, src.count)` 64-bit words (`WASM SIMD`).
    pub @target(wasm_simd) static fun intersectInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.intersectSimd2(&dst, src)
    }

    /// Portable scalar fallback for `intersectInPlace`.
    pub @target(scalar) static fun intersectInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.intersectScalar(&dst, src)
    }

    // MARK: - xorInPlace (`dst ^= src`)

    private static fun xorScalar(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        let n: usize = BitSetBulk.minUsize(dst.count, src.count)
        var i: usize = 0
        while i < n limit 1_048_576 {
            dst[i] ^= src[i]
            i +%= 1
        }
    }

    private static fun xorSimd2(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        let n: usize = BitSetBulk.minUsize(dst.count, src.count)
        let n4: usize = n & 0xFFFF_FFFF_FFFF_FFFC
        var i: usize = 0
        while i < n4 limit 262_144 invariant i <= n4 {
            let d0: Simd2<u64> = Simd2<u64>.load(dst, at: i)
            let d1: Simd2<u64> = Simd2<u64>.load(dst, at: i + 2)
            let s0: Simd2<u64> = Simd2<u64>.load(src, at: i)
            let s1: Simd2<u64> = Simd2<u64>.load(src, at: i + 2)
            d0.xor(s0).store(&dst, at: i)
            d1.xor(s1).store(&dst, at: i + 2)
            i += 4
        }
        while i < n limit 4 invariant i <= n {
            dst[i] ^= src[i]
            i += 1
        }
    }

    /// Computes `dst ^= src` in-place across `min(dst.count, src.count)` 64-bit words (`NEON`).
    pub @target(neon) static fun xorInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.xorSimd2(&dst, src)
    }

    /// Computes `dst ^= src` in-place across `min(dst.count, src.count)` 64-bit words (`AVX2`).
    pub @target(avx2) static fun xorInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.xorSimd2(&dst, src)
    }

    /// Computes `dst ^= src` in-place across `min(dst.count, src.count)` 64-bit words (`WASM SIMD`).
    pub @target(wasm_simd) static fun xorInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.xorSimd2(&dst, src)
    }

    /// Portable scalar fallback for `xorInPlace`.
    pub @target(scalar) static fun xorInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.xorScalar(&dst, src)
    }

    // MARK: - differenceInPlace (`dst &= ~src`)

    private static fun differenceScalar(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        let all: u64 = 0xFFFF_FFFF_FFFF_FFFF
        let n: usize = BitSetBulk.minUsize(dst.count, src.count)
        var i: usize = 0
        while i < n limit 1_048_576 {
            dst[i] &= all ^ src[i]
            i +%= 1
        }
    }

    private static fun differenceSimd2(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        let all: u64 = 0xFFFF_FFFF_FFFF_FFFF
        let vAll = Simd2<u64>.splat(all)
        let n: usize = BitSetBulk.minUsize(dst.count, src.count)
        let n4: usize = n & 0xFFFF_FFFF_FFFF_FFFC
        var i: usize = 0
        while i < n4 limit 262_144 invariant i <= n4 {
            let d0: Simd2<u64> = Simd2<u64>.load(dst, at: i)
            let d1: Simd2<u64> = Simd2<u64>.load(dst, at: i + 2)
            let s0: Simd2<u64> = Simd2<u64>.load(src, at: i)
            let s1: Simd2<u64> = Simd2<u64>.load(src, at: i + 2)
            d0.and(s0.xor(vAll)).store(&dst, at: i)
            d1.and(s1.xor(vAll)).store(&dst, at: i + 2)
            i += 4
        }
        while i < n limit 4 invariant i <= n {
            dst[i] &= all ^ src[i]
            i += 1
        }
    }

    /// Computes `dst &= ~src` in-place across `min(dst.count, src.count)` 64-bit words (`NEON`).
    pub @target(neon) static fun differenceInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.differenceSimd2(&dst, src)
    }

    /// Computes `dst &= ~src` in-place across `min(dst.count, src.count)` 64-bit words (`AVX2`).
    pub @target(avx2) static fun differenceInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.differenceSimd2(&dst, src)
    }

    /// Computes `dst &= ~src` in-place across `min(dst.count, src.count)` 64-bit words (`WASM SIMD`).
    pub @target(wasm_simd) static fun differenceInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.differenceSimd2(&dst, src)
    }

    /// Portable scalar fallback for `differenceInPlace`.
    pub @target(scalar) static fun differenceInPlace(dst: inout Span<u64>, _ src: Span<u64>)
    spec { effects no_alloc, no_recursion; requires dst.count <= 1_048_576 && src.count <= 1_048_576 } {
        BitSetBulk.differenceScalar(&dst, src)
    }

    // MARK: - popcountWords & countIntersection

    private static fun popcountScalar(_ words: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 1_048_576 } {
        var total: usize = 0
        var i: usize = 0
        while i < words.count limit 1_048_576 {
            total +%= Bits.popcount64(words[i]) as usize
            i +%= 1
        }
        total
    }

    private static fun popcountUnrolled(_ words: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 1_048_576 } {
        var t0: u64 = 0
        var t1: u64 = 0
        var t2: u64 = 0
        var t3: u64 = 0
        var i: usize = 0
        while i +% 4 <= words.count limit 262_144 {
            t0 +%= Bits.popcount64(words[i])
            t1 +%= Bits.popcount64(words[i +% 1])
            t2 +%= Bits.popcount64(words[i +% 2])
            t3 +%= Bits.popcount64(words[i +% 3])
            i +%= 4
        }
        var total: u64 = (t0 +% t1) +% (t2 +% t3)
        while i < words.count limit 4 {
            total +%= Bits.popcount64(words[i])
            i +%= 1
        }
        total as usize
    }

    /// Counts total set bits across `words` (`NEON` 4-way unrolled hardware `CNT`).
    pub @target(neon) static fun popcountWords(_ words: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 1_048_576 } {
        BitSetBulk.popcountUnrolled(words)
    }

    /// Counts total set bits across `words` (`AVX2` 4-way unrolled `POPCNT`).
    pub @target(avx2) static fun popcountWords(_ words: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 1_048_576 } {
        BitSetBulk.popcountUnrolled(words)
    }

    /// Counts total set bits across `words` (`WASM SIMD`).
    pub @target(wasm_simd) static fun popcountWords(_ words: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 1_048_576 } {
        BitSetBulk.popcountUnrolled(words)
    }

    /// Portable scalar fallback for `popcountWords`.
    pub @target(scalar) static fun popcountWords(_ words: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires words.count <= 1_048_576 } {
        BitSetBulk.popcountScalar(words)
    }

    private static fun countIntersectionScalar(_ a: Span<u64>, _ b: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires a.count <= 1_048_576 && b.count <= 1_048_576 } {
        let n: usize = BitSetBulk.minUsize(a.count, b.count)
        var total: usize = 0
        var i: usize = 0
        while i < n limit 1_048_576 {
            total +%= Bits.popcount64(a[i] & b[i]) as usize
            i +%= 1
        }
        total
    }

    private static fun countIntersectionSimd2(_ a: Span<u64>, _ b: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires a.count <= 1_048_576 && b.count <= 1_048_576 } {
        let n: usize = BitSetBulk.minUsize(a.count, b.count)
        var t0: u64 = 0
        var t1: u64 = 0
        var i: usize = 0
        while i +% 2 <= n limit 524_288 {
            let v: Simd2<u64> = Simd2<u64>.load(a, at: i).and(Simd2<u64>.load(b, at: i))
            t0 +%= Bits.popcount64(v.lane(0))
            t1 +%= Bits.popcount64(v.lane(1))
            i +%= 2
        }
        var total: u64 = t0 +% t1
        while i < n limit 2 {
            total +%= Bits.popcount64(a[i] & b[i])
            i +%= 1
        }
        total as usize
    }

    /// Counts set bits in `a & b` without mutating either bitset (`NEON`).
    pub @target(neon) static fun countIntersection(_ a: Span<u64>, _ b: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires a.count <= 1_048_576 && b.count <= 1_048_576 } {
        BitSetBulk.countIntersectionSimd2(a, b)
    }

    /// Counts set bits in `a & b` without mutating either bitset (`AVX2`).
    pub @target(avx2) static fun countIntersection(_ a: Span<u64>, _ b: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires a.count <= 1_048_576 && b.count <= 1_048_576 } {
        BitSetBulk.countIntersectionSimd2(a, b)
    }

    /// Counts set bits in `a & b` without mutating either bitset (`WASM SIMD`).
    pub @target(wasm_simd) static fun countIntersection(_ a: Span<u64>, _ b: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires a.count <= 1_048_576 && b.count <= 1_048_576 } {
        BitSetBulk.countIntersectionSimd2(a, b)
    }

    /// Portable scalar fallback for `countIntersection`.
    pub @target(scalar) static fun countIntersection(_ a: Span<u64>, _ b: Span<u64>) -> usize
    spec { effects no_alloc, no_recursion; requires a.count <= 1_048_576 && b.count <= 1_048_576 } {
        BitSetBulk.countIntersectionScalar(a, b)
    }
}

suite "BitSetBulk Multi-ISA Differential Parity" {
    test "BitSetBulk matches scalar reference across empty, 1, odd tails (3, 5, 17), and boundary patterns" {
        let sizes: Span<usize> = [0, 1, 2, 3, 5, 17]
        for si in 0..sizes.count {
            let n: usize = sizes[si]
            var aSimd = Span<u64>(stack: 17)
            var aRef = Span<u64>(stack: 17)
            var b = Span<u64>(stack: 17)
            for i in 0..n {
                let va: u64 = ((i as u64) *% 0x9E37_79B9_7F4A_7C15) ^ 0xA5A5_5A5A_F0F0_0F0F
                let vb: u64 = ((i as u64) *% 0xBF58_476D_1CE4_E5B9) ^ 0xFFFF_0000_00FF_FF00
                aSimd[i] = va
                aRef[i] = va
                b[i] = vb
            }
            var sA: Span<u64> = aSimd[0..n]
            var rA: Span<u64> = aRef[0..n]
            let sB: Span<u64> = b[0..n]
            expect(BitSetBulk.popcountWords(sA) == BitSetBulk.popcountScalar(rA))
            expect(BitSetBulk.countIntersection(sA, sB) == BitSetBulk.countIntersectionScalar(rA, sB))
            BitSetBulk.unionInPlace(&sA, sB)
            BitSetBulk.unionScalar(&rA, sB)
            for i in 0..n { expect(sA[i] == rA[i]) }
            BitSetBulk.xorInPlace(&sA, sB)
            BitSetBulk.xorScalar(&rA, sB)
            for i in 0..n { expect(sA[i] == rA[i]) }
            BitSetBulk.differenceInPlace(&sA, sB)
            BitSetBulk.differenceScalar(&rA, sB)
            for i in 0..n { expect(sA[i] == rA[i]) }
            BitSetBulk.intersectInPlace(&sA, sB)
            BitSetBulk.intersectScalar(&rA, sB)
            for i in 0..n { expect(sA[i] == rA[i]) }
        }
    }
}
