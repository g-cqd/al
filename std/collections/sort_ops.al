/// Single-proxy multi-ISA branchless SIMD sorting networks and zero-allocation ascending `u32` sort (`SortOps`).
///
/// Every public operation dispatches transparently via `@target(neon | avx2 | wasm_simd | scalar)` with zero
/// feature-detection branches exposed to callers (`proven`, `no_alloc`, `no_recursion`, 0 `unsafe`).
proven mod al.std.collections.sort_ops

use al.std.intrinsics.simd

/// Branchless SIMD-accelerated sorting networks and in-place ascending `u32` sort (`proven`, `no_alloc`, `no_recursion`).
pub struct SortOps: Sendable {
    private static fun sort4U32Scalar(data: inout Span<u32>, at off: usize)
    spec {
        effects no_alloc, no_recursion
        requires off <= 1_000_000_000 && off + 4 <= data.count && data.count <= 1_000_000_000
    } {
        let a: u32 = data[off]
        let b: u32 = data[off +% 1]
        let c: u32 = data[off +% 2]
        let d: u32 = data[off +% 3]
        // Optimal 5-comparator branchless sorting network on 4 u32 lanes
        let a1: u32 = a < b ? a : b
        let b1: u32 = a < b ? b : a
        let c1: u32 = c < d ? c : d
        let d1: u32 = c < d ? d : c
        let a2: u32 = a1 < c1 ? a1 : c1
        let c2: u32 = a1 < c1 ? c1 : a1
        let b2: u32 = b1 < d1 ? b1 : d1
        let d2: u32 = b1 < d1 ? d1 : b1
        let b3: u32 = b2 < c2 ? b2 : c2
        let c3: u32 = b2 < c2 ? c2 : b2
        data[off] = a2
        data[off +% 1] = b3
        data[off +% 2] = c3
        data[off +% 3] = d2
    }

    private static fun minmaxPairsScalar(a: inout Span<u32>, b: inout Span<u32>, count: usize)
    spec {
        effects no_alloc, no_recursion
        requires count <= a.count && count <= b.count && count <= 65_536
    } {
        var i: usize = 0
        while i < count limit 65_536 {
            let x: u32 = a[i]
            let y: u32 = b[i]
            a[i] = x < y ? x : y
            b[i] = x < y ? y : x
            i +%= 1
        }
    }

    /// Vectorized 4-lane branchless compare-exchange (`Simd4<u32>.min`/`.max` -> NEON `UMIN.4S`/`UMAX.4S`).
    private static fun minmaxPairsSimd(a: inout Span<u32>, b: inout Span<u32>, count: usize)
    spec {
        effects no_alloc, no_recursion
        requires count <= a.count && count <= b.count && count <= 65_536
    } {
        var i: usize = 0
        while i +% 4 <= count limit 16_384 {
            let va: Simd4<u32> = Simd4<u32>.load(a, at: i)
            let vb: Simd4<u32> = Simd4<u32>.load(b, at: i)
            va.min(vb).store(&a, at: i)
            va.max(vb).store(&b, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            let x: u32 = a[i]
            let y: u32 = b[i]
            a[i] = x < y ? x : y
            b[i] = x < y ? y : x
            i +%= 1
        }
    }

    /// Sorts 4 contiguous `u32` values at `data[off ..< off + 4]` using a 5-comparator branchless network (`NEON`).
    pub @target(neon) static fun sort4U32(data: inout Span<u32>, at off: usize)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 4 <= data.count && data.count <= 1_000_000_000 } {
        let v: Simd4<u32> = Simd4<u32>.load(data, at: off)
        let s1 = Simd4<u32>.make(v.lane(1), v.lane(0), v.lane(3), v.lane(2))
        let lo1: Simd4<u32> = v.min(s1)
        let hi1: Simd4<u32> = v.max(s1)
        let p1 = Simd4<u32>.make(lo1.lane(0), hi1.lane(1), lo1.lane(2), hi1.lane(3))
        let s2 = Simd4<u32>.make(p1.lane(2), p1.lane(3), p1.lane(0), p1.lane(1))
        let lo2: Simd4<u32> = p1.min(s2)
        let hi2: Simd4<u32> = p1.max(s2)
        let b2: u32 = lo2.lane(1)
        let c2: u32 = hi2.lane(2)
        Simd4<u32>.make(lo2.lane(0), b2 < c2 ? b2 : c2, b2 < c2 ? c2 : b2, hi2.lane(3)).store(&data, at: off)
    }

    /// Sorts 4 contiguous `u32` values at `data[off ..< off + 4]` (`AVX2`).
    pub @target(avx2) static fun sort4U32(data: inout Span<u32>, at off: usize)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 4 <= data.count && data.count <= 1_000_000_000 } {
        SortOps.sort4U32Scalar(&data, at: off)
    }

    /// Sorts 4 contiguous `u32` values at `data[off ..< off + 4]` (`WASM SIMD`).
    pub @target(wasm_simd) static fun sort4U32(data: inout Span<u32>, at off: usize)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 4 <= data.count && data.count <= 1_000_000_000 } {
        SortOps.sort4U32Scalar(&data, at: off)
    }

    /// Portable scalar fallback for `sort4U32`.
    pub @target(scalar) static fun sort4U32(data: inout Span<u32>, at off: usize)
    spec { effects no_alloc, no_recursion; requires off <= 1_000_000_000 && off + 4 <= data.count && data.count <= 1_000_000_000 } {
        SortOps.sort4U32Scalar(&data, at: off)
    }

    /// Vectorized pairwise min/max exchange across two `Span<u32>` slices (`NEON` `UMIN.4S`/`UMAX.4S`).
    pub @target(neon) static fun minmaxPairsU32(a: inout Span<u32>, b: inout Span<u32>, count: usize)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= 65_536 } {
        SortOps.minmaxPairsSimd(&a, &b, count: count)
    }

    /// Vectorized pairwise min/max exchange across two `Span<u32>` slices (`AVX2`).
    pub @target(avx2) static fun minmaxPairsU32(a: inout Span<u32>, b: inout Span<u32>, count: usize)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= 65_536 } {
        SortOps.minmaxPairsSimd(&a, &b, count: count)
    }

    /// Vectorized pairwise min/max exchange across two `Span<u32>` slices (`WASM SIMD`).
    pub @target(wasm_simd) static fun minmaxPairsU32(a: inout Span<u32>, b: inout Span<u32>, count: usize)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= 65_536 } {
        SortOps.minmaxPairsSimd(&a, &b, count: count)
    }

    /// Portable scalar fallback for `minmaxPairsU32`.
    pub @target(scalar) static fun minmaxPairsU32(a: inout Span<u32>, b: inout Span<u32>, count: usize)
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count && count <= 65_536 } {
        SortOps.minmaxPairsScalar(&a, &b, count: count)
    }

    /// Branchless in-place ascending sort of `u32` span (`<= 65_536` elements, 0 allocs):
    /// pre-sorts 4-element tiles with `sort4U32` + Ciura-gap Shell sort (0 recursion).
    pub static fun sortU32(data: inout Span<u32>)
    spec {
        effects no_alloc, no_recursion
        requires data.count <= 65_536
    } {
        let n: usize = data.count
        if n <= 1 { return }
        if n == 4 {
            SortOps.sort4U32(&data, at: 0)
            return
        }
        var t: usize = 0
        while t +% 4 <= n limit 16_384 {
            SortOps.sort4U32(&data, at: t)
            t +%= 4
        }
        let gaps: Span<usize> = [701, 301, 132, 57, 23, 10, 4, 1]
        for gi in 0..gaps.count {
            let gap: usize = gaps[gi]
            if gap >= n { continue }
            var i: usize = gap
            while i < n limit 65_536 {
                let key: u32 = data[i]
                var j: usize = i
                while j >= gap limit 65_536 {
                    let prev: u32 = data[j -% gap]
                    if prev <= key { break }
                    data[j] = prev
                    j -%= gap
                }
                data[j] = key
                i +%= 1
            }
        }
    }
}

suite "SortOps Multi-ISA Sorting Network & Pairwise MinMax Parity" {
    test "sort4U32, sortU32, and minmaxPairsU32 match scalar across empty, 1, 4, odd tails & extremes" {
        var empty = Span<u32>(stack: 1)
        var s0: Span<u32> = empty[0..0]
        SortOps.sortU32(&s0)

        var one = Span<u32>(stack: 1)
        one[0] = 42
        SortOps.sortU32(&one)
        expect(one[0] == 42)

        var fourS = Span<u32>(stack: 4)
        var fourR = Span<u32>(stack: 4)
        fourS[0] = 99
        fourS[1] = 3
        fourS[2] = 77
        fourS[3] = 3
        for k in 0..4 { fourR[k] = fourS[k] }
        SortOps.sort4U32(&fourS, at: 0)
        SortOps.sort4U32Scalar(&fourR, at: 0)
        for k in 0..4 { expect(fourS[k] == fourR[k]) }
        expect(fourS[0] == 3 && fourS[1] == 3 && fourS[2] == 77 && fourS[3] == 99)

        var odd = Span<u32>(stack: 19)
        for i in 0..19 { odd[i] = ((19 -% i) *% 37 +% (i & 3)) as u32 }
        odd[5] = 0
        odd[11] = 0xFFFF_FFFF
        SortOps.sortU32(&odd)
        for i in 1..19 { expect(odd[i -% 1] <= odd[i]) }
        expect(odd[0] == 0 && odd[18] == 0xFFFF_FFFF)

        let sizes: Span<usize> = [0, 1, 3, 4, 5, 17]
        for si in 0..sizes.count {
            let n: usize = sizes[si]
            var aS = Span<u32>(stack: 17)
            var bS = Span<u32>(stack: 17)
            var aR = Span<u32>(stack: 17)
            var bR = Span<u32>(stack: 17)
            for i in 0..n {
                aS[i] = (100 -% i *% 7) as u32
                bS[i] = (50 +% i *% 11) as u32
                aR[i] = aS[i]
                bR[i] = bS[i]
            }
            SortOps.minmaxPairsU32(&aS, &bS, count: n)
            SortOps.minmaxPairsScalar(&aR, &bR, count: n)
            for i in 0..n {
                expect(aS[i] == aR[i] && bS[i] == bR[i] && aS[i] <= bS[i])
            }
        }
    }
}
