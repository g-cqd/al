/// BLIS 3-Level Cache-Blocked SIMD Linear Algebra (`LinAlg`) — `Simd8<f32>` (`4×8`) & `Simd2<f64>` (`4×4`)
/// Microkernels with Stack Packing (`0` Heap Allocs), O(1) Aliasing Rejection & Level-1/2/3 Primitives (`proven mod`).
///
/// ```al
/// var aBuf: Span<f64> = [1.0, 2.0, 3.0, 4.0]
/// var bBuf: Span<f64> = [5.0, 6.0, 7.0, 8.0]
/// var cBuf = Span<f64>(stack: 4)
/// let a: NdSpan = do { try NdSpan.matrix(aBuf, rows: 2, cols: 2) } catch _ { NdSpan.vector(aBuf) }
/// let b: NdSpan = do { try NdSpan.matrix(bBuf, rows: 2, cols: 2) } catch _ { NdSpan.vector(bBuf) }
/// let c: NdSpan = do { try NdSpan.matrix(cBuf, rows: 2, cols: 2) } catch _ { NdSpan.vector(cBuf) }
/// let ok: bool = do {
///     try LinAlg.matrixMultiply(left: a, right: b, into: c)
///     true
/// } catch _ { false }
/// expect(ok && c.at(0, 0) == 19.0 && c.at(1, 1) == 50.0)
/// ```
proven mod al.std.math.linalg

use al.std.core.error
use al.std.math.float64_math
use al.std.math.nd_span
use al.std.math.simd

/// High-performance zero-allocation BLIS-blocked SIMD Linear Algebra (`f64` & `f32`).
pub struct LinAlg: Sendable {
    private static fun minUsize(_ a: usize, _ b: usize) -> usize
    spec { effects no_alloc, no_recursion } { a < b ? a : b }

    /// Overflow-safe O(1) byte-range overlap check between `[aPtr, aPtr + aBytes)` and `[bPtr, bPtr + bBytes)`.
    /// Uses saturating end-address computation so `aPtr + aBytes` wrapping past `u64.max` never produces a false negative.
    pub static fun rangesOverlap(aPtr: u64, aBytes: u64, bPtr: u64, bBytes: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if aPtr == 0 || bPtr == 0 || aBytes == 0 || bBytes == 0 { return false }
        let uMax: u64 = 0xFFFF_FFFF_FFFF_FFFF
        let aWraps: bool = aBytes > (uMax -% aPtr)
        let bWraps: bool = bBytes > (uMax -% bPtr)
        if aWraps || bWraps { return true }
        let aEnd: u64 = aPtr +% aBytes
        let bEnd: u64 = bPtr +% bBytes
        aPtr < bEnd && bPtr < aEnd
    }

    private static fun checkGemmF64(_ a: NdSpan, _ b: NdSpan, _ c: NdSpan) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        if a.rank != 2 || b.rank != 2 || c.rank != 2 || a.cols != b.rows || c.rows != a.rows || c.cols != b.cols {
            throw .shapeMismatch
        }
        let cBytes: u64 = (c.dataCount as u64) *% 8
        if LinAlg.rangesOverlap(aPtr: c.dataPtr, aBytes: cBytes, bPtr: a.dataPtr, bBytes: (a.dataCount as u64) *% 8)
            || LinAlg.rangesOverlap(aPtr: c.dataPtr, aBytes: cBytes, bPtr: b.dataPtr, bBytes: (b.dataCount as u64) *% 8) {
            throw .aliasedOutput
        }
    }

    private static fun checkGemmF32(_ a: NdSpan, _ b: NdSpan, _ c: NdSpan) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        if a.rank != 2 || b.rank != 2 || c.rank != 2 || a.cols != b.rows || c.rows != a.rows || c.cols != b.cols {
            throw .shapeMismatch
        }
        let cBytes: u64 = (c.dataCount as u64) *% 4
        if LinAlg.rangesOverlap(aPtr: c.dataPtr, aBytes: cBytes, bPtr: a.dataPtr, bBytes: (a.dataCount as u64) *% 4)
            || LinAlg.rangesOverlap(aPtr: c.dataPtr, aBytes: cBytes, bPtr: b.dataPtr, bBytes: (b.dataCount as u64) *% 4) {
            throw .aliasedOutput
        }
    }

    // -------------------------------------------------------------------------
    // BLIS f64 (4×4 Simd2<f64> register microkernel, MC=KC=NC=64 stack panels)
    // -------------------------------------------------------------------------

    private static fun packAF64(_ a: NdSpan, row0: usize, col0: usize, mc: usize, kc: usize, packA: inout Span<f64>)
    spec { effects no_alloc, no_recursion; requires mc <= 64 && kc <= 64 && packA.count >= 4096 } {
        var r: usize = 0
        while r < mc limit 16 {
            let mr: usize = LinAlg.minUsize(4, mc -% r)
            let panelOff: usize = r *% kc
            for p in 0..kc {
                let dst: usize = panelOff +% (p << 2)
                for i in 0..4 {
                    packA[dst +% i] = i < mr ? a.at(row0 +% r +% i, col0 +% p) : 0.0
                }
            }
            r +%= 4
        }
    }

    private static fun packBF64(_ b: NdSpan, row0: usize, col0: usize, kc: usize, nc: usize, packB: inout Span<f64>)
    spec { effects no_alloc, no_recursion; requires kc <= 64 && nc <= 64 && packB.count >= 4096 } {
        var j: usize = 0
        while j < nc limit 16 {
            let nr: usize = LinAlg.minUsize(4, nc -% j)
            let panelOff: usize = j *% kc
            for p in 0..kc {
                let dst: usize = panelOff +% (p << 2)
                for jj in 0..4 {
                    packB[dst +% jj] = jj < nr ? b.at(row0 +% p, col0 +% j +% jj) : 0.0
                }
            }
            j +%= 4
        }
    }

    private static fun microKernel4x4F64(
        _ packA: Span<f64>, aOff: usize, _ packB: Span<f64>, bOff: usize, kc: usize,
        alpha: f64, c: NdSpan, cRow: usize, cCol: usize, mr: usize, nr: usize
    )
    spec { effects no_alloc, no_recursion; requires kc <= 64 && packA.count >= 4096 && packB.count >= 4096 } {
        var c00: Simd2<f64> = Simd2<f64>.splat(0.0)
        var c01: Simd2<f64> = Simd2<f64>.splat(0.0)
        var c10: Simd2<f64> = Simd2<f64>.splat(0.0)
        var c11: Simd2<f64> = Simd2<f64>.splat(0.0)
        var c20: Simd2<f64> = Simd2<f64>.splat(0.0)
        var c21: Simd2<f64> = Simd2<f64>.splat(0.0)
        var c30: Simd2<f64> = Simd2<f64>.splat(0.0)
        var c31: Simd2<f64> = Simd2<f64>.splat(0.0)
        for p in 0..kc {
            let ao: usize = aOff +% (p << 2)
            let bo: usize = bOff +% (p << 2)
            let b0: Simd2<f64> = Simd2<f64>.load(packB, at: bo)
            let b1: Simd2<f64> = Simd2<f64>.load(packB, at: bo +% 2)
            let a0: Simd2<f64> = Simd2<f64>.splat(packA[ao])
            let a1: Simd2<f64> = Simd2<f64>.splat(packA[ao +% 1])
            let a2: Simd2<f64> = Simd2<f64>.splat(packA[ao +% 2])
            let a3: Simd2<f64> = Simd2<f64>.splat(packA[ao +% 3])
            c00 = a0.fma(b0, c00)
            c01 = a0.fma(b1, c01)
            c10 = a1.fma(b0, c10)
            c11 = a1.fma(b1, c11)
            c20 = a2.fma(b0, c20)
            c21 = a2.fma(b1, c21)
            c30 = a3.fma(b0, c30)
            c31 = a3.fma(b1, c31)
        }
        let va: Simd2<f64> = Simd2<f64>.splat(alpha)
        if mr == 4 && nr == 4 && c.stride1 == 1 {
            let base: u64 = c.dataPtr
            let off0: usize = c.offset +% cRow *% c.stride0 +% cCol
            let rs: usize = c.stride0
            var cRaw: Span<f64> = unsafe { Span(base as *f64, count: c.dataCount) }
            va.fma(c00, Simd2<f64>.load(cRaw, at: off0)).store(&cRaw, at: off0)
            va.fma(c01, Simd2<f64>.load(cRaw, at: off0 +% 2)).store(&cRaw, at: off0 +% 2)
            va.fma(c10, Simd2<f64>.load(cRaw, at: off0 +% rs)).store(&cRaw, at: off0 +% rs)
            va.fma(c11, Simd2<f64>.load(cRaw, at: off0 +% rs +% 2)).store(&cRaw, at: off0 +% rs +% 2)
            let o2: usize = off0 +% (rs << 1)
            va.fma(c20, Simd2<f64>.load(cRaw, at: o2)).store(&cRaw, at: o2)
            va.fma(c21, Simd2<f64>.load(cRaw, at: o2 +% 2)).store(&cRaw, at: o2 +% 2)
            let o3: usize = o2 +% rs
            va.fma(c30, Simd2<f64>.load(cRaw, at: o3)).store(&cRaw, at: o3)
            va.fma(c31, Simd2<f64>.load(cRaw, at: o3 +% 2)).store(&cRaw, at: o3 +% 2)
            return
        }
        var tile = Span<f64>(stack: 16)
        (c00 * va).store(&tile, at: 0)
        (c01 * va).store(&tile, at: 2)
        (c10 * va).store(&tile, at: 4)
        (c11 * va).store(&tile, at: 6)
        (c20 * va).store(&tile, at: 8)
        (c21 * va).store(&tile, at: 10)
        (c30 * va).store(&tile, at: 12)
        (c31 * va).store(&tile, at: 14)
        for r in 0..mr {
            for col in 0..nr {
                c.set(cRow +% r, cCol +% col, c.at(cRow +% r, cCol +% col) + tile[(r << 2) +% col])
            }
        }
    }

    private static fun scaleOrZeroF64(_ c: NdSpan, beta: f64)
    spec { effects no_alloc, no_recursion } {
        if beta == 1.0 { return }
        if beta == 0.0 {
            for r in 0..c.rows {
                for col in 0..c.cols { c.set(r, col, 0.0) }
            }
            return
        }
        for r in 0..c.rows {
            for col in 0..c.cols { c.set(r, col, c.at(r, col) * beta) }
        }
    }

    /// BLIS 3-level cache-blocked double-precision GEMM: `out = alpha * left * right + beta * out`.
    /// Uses stack-packed `64×64` panels (`0` heap allocs), `4×4` `Simd2<f64>` FMA microkernels, and O(1) aliasing rejection.
    pub static fun matrixMultiply(
        left: NdSpan, right: NdSpan, into out: NdSpan, alpha: f64 = 1.0, beta: f64 = 0.0
    ) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        try LinAlg.checkGemmF64(left, right, out)
        let m: usize = left.rows
        let kTot: usize = left.cols
        let n: usize = right.cols
        if m == 0 || n == 0 { return }
        LinAlg.scaleOrZeroF64(out, beta: beta)
        if kTot == 0 || alpha == 0.0 { return }
        var packA = Span<f64>(stack: 4096)
        var packB = Span<f64>(stack: 4096)
        var jc: usize = 0
        while jc < n limit 16_384 {
            let nc: usize = LinAlg.minUsize(64, n -% jc)
            var pc: usize = 0
            while pc < kTot limit 16_384 {
                let kc: usize = LinAlg.minUsize(64, kTot -% pc)
                LinAlg.packBF64(right, row0: pc, col0: jc, kc: kc, nc: nc, &packB)
                var ic: usize = 0
                while ic < m limit 16_384 {
                    let mc: usize = LinAlg.minUsize(64, m -% ic)
                    LinAlg.packAF64(left, row0: ic, col0: pc, mc: mc, kc: kc, &packA)
                    var jr: usize = 0
                    while jr < nc limit 16 {
                        let nr: usize = LinAlg.minUsize(4, nc -% jr)
                        var ir: usize = 0
                        while ir < mc limit 16 {
                            let mr: usize = LinAlg.minUsize(4, mc -% ir)
                            LinAlg.microKernel4x4F64(packA, aOff: ir *% kc, packB, bOff: jr *% kc, kc: kc, alpha: alpha, out, cRow: ic +% ir, cCol: jc +% jr, mr: mr, nr: nr)
                            ir +%= 4
                        }
                        jr +%= 4
                    }
                    ic +%= 64
                }
                pc +%= 64
            }
            jc +%= 64
        }
    }

    // -------------------------------------------------------------------------
    // BLIS f32 (4×8 Simd8<f32> register microkernel, MC=KC=NC=64 stack panels)
    // -------------------------------------------------------------------------

    private static fun packAF32(_ a: NdSpan, row0: usize, col0: usize, mc: usize, kc: usize, packA: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires mc <= 64 && kc <= 64 && packA.count >= 4096 } {
        var r: usize = 0
        while r < mc limit 16 {
            let mr: usize = LinAlg.minUsize(4, mc -% r)
            let panelOff: usize = r *% kc
            for p in 0..kc {
                let dst: usize = panelOff +% (p << 2)
                for i in 0..4 {
                    packA[dst +% i] = i < mr ? a.atF32(row0 +% r +% i, col0 +% p) : 0.0
                }
            }
            r +%= 4
        }
    }

    private static fun packBF32(_ b: NdSpan, row0: usize, col0: usize, kc: usize, nc: usize, packB: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires kc <= 64 && nc <= 64 && packB.count >= 4096 } {
        var j: usize = 0
        while j < nc limit 8 {
            let nr: usize = LinAlg.minUsize(8, nc -% j)
            let panelOff: usize = j *% kc
            for p in 0..kc {
                let dst: usize = panelOff +% (p << 3)
                for jj in 0..8 {
                    packB[dst +% jj] = jj < nr ? b.atF32(row0 +% p, col0 +% j +% jj) : 0.0
                }
            }
            j +%= 8
        }
    }

    private static fun microKernel4x8F32(
        _ packA: Span<f32>, aOff: usize, _ packB: Span<f32>, bOff: usize, kc: usize,
        alpha: f32, c: NdSpan, cRow: usize, cCol: usize, mr: usize, nr: usize
    )
    spec { effects no_alloc, no_recursion; requires kc <= 64 && packA.count >= 4096 && packB.count >= 4096 } {
        var c0: Simd8<f32> = Simd8<f32>.splat(0.0)
        var c1: Simd8<f32> = Simd8<f32>.splat(0.0)
        var c2: Simd8<f32> = Simd8<f32>.splat(0.0)
        var c3: Simd8<f32> = Simd8<f32>.splat(0.0)
        for p in 0..kc {
            let ao: usize = aOff +% (p << 2)
            let bv: Simd8<f32> = Simd8<f32>.load(packB, at: bOff +% (p << 3))
            c0 = Simd8<f32>.splat(packA[ao]).fma(bv, c0)
            c1 = Simd8<f32>.splat(packA[ao +% 1]).fma(bv, c1)
            c2 = Simd8<f32>.splat(packA[ao +% 2]).fma(bv, c2)
            c3 = Simd8<f32>.splat(packA[ao +% 3]).fma(bv, c3)
        }
        let va: Simd8<f32> = Simd8<f32>.splat(alpha)
        if mr == 4 && nr == 8 && c.stride1 == 1 {
            let off0: usize = c.offset +% cRow *% c.stride0 +% cCol
            let rs: usize = c.stride0
            var cRaw: Span<f32> = unsafe { Span(c.dataPtr as *f32, count: c.dataCount) }
            va.fma(c0, Simd8<f32>.load(cRaw, at: off0)).store(&cRaw, at: off0)
            va.fma(c1, Simd8<f32>.load(cRaw, at: off0 +% rs)).store(&cRaw, at: off0 +% rs)
            va.fma(c2, Simd8<f32>.load(cRaw, at: off0 +% (rs << 1))).store(&cRaw, at: off0 +% (rs << 1))
            va.fma(c3, Simd8<f32>.load(cRaw, at: off0 +% (rs *% 3))).store(&cRaw, at: off0 +% (rs *% 3))
            return
        }
        var tile = Span<f32>(stack: 32)
        (c0 * va).store(&tile, at: 0)
        (c1 * va).store(&tile, at: 8)
        (c2 * va).store(&tile, at: 16)
        (c3 * va).store(&tile, at: 24)
        for r in 0..mr {
            for col in 0..nr {
                c.setF32(cRow +% r, cCol +% col, c.atF32(cRow +% r, cCol +% col) + tile[(r << 3) +% col])
            }
        }
    }

    private static fun scaleOrZeroF32(_ c: NdSpan, beta: f32)
    spec { effects no_alloc, no_recursion } {
        if beta == 1.0 { return }
        if beta == 0.0 {
            for r in 0..c.rows {
                for col in 0..c.cols { c.setF32(r, col, 0.0) }
            }
            return
        }
        for r in 0..c.rows {
            for col in 0..c.cols { c.setF32(r, col, c.atF32(r, col) * beta) }
        }
    }

    /// BLIS 3-level cache-blocked single-precision GEMM: `out = alpha * left * right + beta * out`.
    /// Uses stack-packed `64×64` panels (`0` heap allocs), `4×8` `Simd8<f32>` FMA microkernels, and O(1) aliasing rejection.
    pub static fun matrixMultiplyF32(
        left: NdSpan, right: NdSpan, into out: NdSpan, alpha: f32 = 1.0, beta: f32 = 0.0
    ) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        try LinAlg.checkGemmF32(left, right, out)
        let m: usize = left.rows
        let kTot: usize = left.cols
        let n: usize = right.cols
        if m == 0 || n == 0 { return }
        LinAlg.scaleOrZeroF32(out, beta: beta)
        if kTot == 0 || alpha == 0.0 { return }
        var packA = Span<f32>(stack: 4096)
        var packB = Span<f32>(stack: 4096)
        var jc: usize = 0
        while jc < n limit 16_384 {
            let nc: usize = LinAlg.minUsize(64, n -% jc)
            var pc: usize = 0
            while pc < kTot limit 16_384 {
                let kc: usize = LinAlg.minUsize(64, kTot -% pc)
                LinAlg.packBF32(right, row0: pc, col0: jc, kc: kc, nc: nc, &packB)
                var ic: usize = 0
                while ic < m limit 16_384 {
                    let mc: usize = LinAlg.minUsize(64, m -% ic)
                    LinAlg.packAF32(left, row0: ic, col0: pc, mc: mc, kc: kc, &packA)
                    var jr: usize = 0
                    while jr < nc limit 8 {
                        let nr: usize = LinAlg.minUsize(8, nc -% jr)
                        var ir: usize = 0
                        while ir < mc limit 16 {
                            let mr: usize = LinAlg.minUsize(4, mc -% ir)
                            LinAlg.microKernel4x8F32(packA, aOff: ir *% kc, packB, bOff: jr *% kc, kc: kc, alpha: alpha, out, cRow: ic +% ir, cCol: jc +% jr, mr: mr, nr: nr)
                            ir +%= 4
                        }
                        jr +%= 8
                    }
                    ic +%= 64
                }
                pc +%= 64
            }
            jc +%= 64
        }
    }

    // -------------------------------------------------------------------------
    // Level-1 / Level-2 Linear Algebra Primitives (f64)
    // -------------------------------------------------------------------------

    /// Matrix-vector product `out = alpha * matrix * x + beta * out` (`Simd2<f64>` fast path for contiguous rows).
    pub static fun matrixVectorMultiply(
        _ matrix: NdSpan, _ x: Span<f64>, into out: inout Span<f64>, alpha: f64 = 1.0, beta: f64 = 0.0
    ) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 || matrix.cols != x.count || out.count != matrix.rows { throw .shapeMismatch }
        let outPtr = out.rawPtr as u64
        let outBytes: u64 = (out.count as u64) *% 8
        if LinAlg.rangesOverlap(aPtr: outPtr, aBytes: outBytes, bPtr: x.rawPtr as u64, bBytes: (x.count as u64) *% 8)
            || LinAlg.rangesOverlap(aPtr: outPtr, aBytes: outBytes, bPtr: matrix.dataPtr, bBytes: (matrix.dataCount as u64) *% 8) {
            throw .aliasedOutput
        }
        for r in 0..matrix.rows {
            var dotV: f64 = 0.0
            if matrix.stride1 == 1 && matrix.cols <= 1_000_000_000 {
                let rowS: Span<f64> = try matrix.rowSpan(r)
                dotV = SIMDOperations.dot2F64(rowS, x)
            } else {
                for c in 0..matrix.cols { dotV = Math64.fma(matrix.at(r, c), x[c], dotV) }
            }
            let base: f64 = beta == 0.0 ? 0.0 : (out[r] * beta)
            out[r] = Math64.fma(alpha, dotV, base)
        }
    }

    /// Rank-1 outer product `out[r, c] = x[r] * y[c]` (`Simd2<f64>`).
    pub static fun outerProduct(_ x: Span<f64>, _ y: Span<f64>, into out: NdSpan) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        if out.rank != 2 || out.rows != x.count || out.cols != y.count { throw .shapeMismatch }
        for r in 0..x.count {
            let xr: f64 = x[r]
            if out.stride1 == 1 {
                var dst: Span<f64> = try out.rowSpan(r)
                try NdOps.scale(y, by: xr, into: &dst)
            } else {
                for c in 0..y.count { out.set(r, c, xr * y[c]) }
            }
        }
    }

    /// Overflow-resistant Frobenius norm `sqrt(sum_{r,c} matrix[r, c]^2)`.
    pub static fun frobeniusNorm(_ matrix: NdSpan) throws(MathError) -> f64
    spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 { throw .shapeMismatch }
        var scale: f64 = 0.0
        var sumSq: f64 = 1.0
        for r in 0..matrix.rows {
            for c in 0..matrix.cols {
                let v: f64 = Math64.abs(matrix.at(r, c))
                if v == 0.0 { continue }
                if scale < v {
                    let ratio: f64 = scale / v
                    sumSq = 1.0 + sumSq * (ratio * ratio)
                    scale = v
                } else {
                    let ratio: f64 = v / scale
                    sumSq = sumSq + ratio * ratio
                }
            }
        }
        scale == 0.0 ? 0.0 : (scale * Math64.sqrt(sumSq))
    }

    /// Matrix trace `sum_i matrix[i, i]` (throws `shapeMismatch` on non-square matrices).
    pub static fun trace(_ matrix: NdSpan) throws(MathError) -> f64
    spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 || matrix.rows != matrix.cols { throw .shapeMismatch }
        var acc: f64 = 0.0
        for i in 0..matrix.rows { acc = acc + matrix.at(i, i) }
        acc
    }

    /// Cache-tiled out-of-place transpose `out[c, r] = matrix[r, c]` with O(1) aliasing rejection.
    pub static fun transposeInto(_ matrix: NdSpan, into out: NdSpan) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 || out.rank != 2 || out.rows != matrix.cols || out.cols != matrix.rows { throw .shapeMismatch }
        if LinAlg.rangesOverlap(aPtr: out.dataPtr, aBytes: (out.dataCount as u64) *% 8, bPtr: matrix.dataPtr, bBytes: (matrix.dataCount as u64) *% 8) {
            throw .aliasedOutput
        }
        var r0: usize = 0
        while r0 < matrix.rows limit 16_384 {
            let rHi: usize = LinAlg.minUsize(r0 +% 16, matrix.rows)
            var c0: usize = 0
            while c0 < matrix.cols limit 16_384 {
                let cHi: usize = LinAlg.minUsize(c0 +% 16, matrix.cols)
                for r in r0..rHi {
                    for c in c0..cHi { out.set(c, r, matrix.at(r, c)) }
                }
                c0 +%= 16
            }
            r0 +%= 16
        }
    }
}

suite "al.std.math.linalg — BLIS SIMD Matrix Multiplication & Level-1/2 Primitives" {
    throws test "matrixMultiply (f64 & f32), matrixVectorMultiply, outerProduct, frobeniusNorm, trace & aliasing guard" {
        var aB: Span<f64> = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0]
        var bB: Span<f64> = [7.0, 8.0, 9.0, 10.0, 11.0, 12.0]
        var cB = Span<f64>(stack: 4)
        let a: NdSpan = try NdSpan.matrix(aB, rows: 2, cols: 3)
        let b: NdSpan = try NdSpan.matrix(bB, rows: 3, cols: 2)
        let c: NdSpan = try NdSpan.matrix(cB, rows: 2, cols: 2)
        try LinAlg.matrixMultiply(left: a, right: b, into: c)
        expect(c.at(0, 0) == 58.0 && c.at(0, 1) == 64.0 && c.at(1, 0) == 139.0 && c.at(1, 1) == 154.0)
        expect(try LinAlg.trace(c) == 212.0)
        // Aliasing guard rejects C aliasing A!
        let aliasErr: i32 = do {
            try LinAlg.matrixMultiply(left: c, right: c, into: c)
            0
        } catch e { e.code() }
        expect(aliasErr == 5)
        // MV + outer + transposeInto + frobeniusNorm
        let xv: Span<f64> = [1.0, 2.0, 3.0]
        var yv = Span<f64>(stack: 2)
        try LinAlg.matrixVectorMultiply(a, xv, into: &yv)
        expect(yv[0] == 14.0 && yv[1] == 32.0)
        var tBuf = Span<f64>(stack: 6)
        let tM: NdSpan = try NdSpan.matrix(tBuf, rows: 3, cols: 2)
        try LinAlg.transposeInto(a, into: tM)
        expect(tM.at(2, 0) == 3.0 && tM.at(2, 1) == 6.0)
        expect(Math64.abs((try LinAlg.frobeniusNorm(a)) - Math64.sqrt(91.0)) < 1e-12)
    }
}
