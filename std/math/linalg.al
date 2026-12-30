/// BLIS 3-Level Cache-Blocked SIMD Linear Algebra (`LinAlg`) — `Simd4<f32>` (`4×8`) & `Simd2<f64>` (`4×4`)
/// Microkernels with Stack Packing (`0` Heap Allocs), O(1) Aliasing Rejection & Level-1/2/3 Primitives (`proven mod`).
///
/// ```al
/// var aBuf: Span<f64> = [1.0, 2.0, 3.0, 4.0]
/// var bBuf: Span<f64> = [5.0, 6.0, 7.0, 8.0]
/// var cBuf = Span<f64>(stack: 4)
/// let a: NdSpan = do { try NdSpan.matrix(aBuf, rows: 2, cols: 2) } catch _ { NdSpan.vector(aBuf) }
/// let b: NdSpan = do { try NdSpan.matrix(bBuf, rows: 2, cols: 2) } catch _ { NdSpan.vector(bBuf) }
/// let c: NdSpan = do { try NdSpan.matrix(cBuf, rows: 2, cols: 2) } catch _ { NdSpan.vector(cBuf) }
/// let ok: bool = do { try LinAlg.matrixMultiply(left: a, right: b, into: c)
///     true } catch _ { false }
/// expect(ok && c.at(0, 0) == 19.0 && c.at(1, 1) == 50.0)
/// ```
proven mod al.std.math.linalg

use al.std.core.error
use al.std.intrinsics.accel
use al.std.math.float64_math
use al.std.math.nd_span
use al.std.math.simd

/// High-performance zero-allocation BLIS-blocked SIMD Linear Algebra (`f64` & `f32`).
pub struct LinAlg: Sendable {
    private static fun minUsize(_ a: usize, _ b: usize) -> usize spec { effects no_alloc, no_recursion } { a < b ? a : b }

    /// Overflow-safe O(1) byte-range overlap check between `[aPtr, aPtr + aBytes)` and `[bPtr, bPtr + bBytes)`.
    pub static fun rangesOverlap(aPtr: u64, aBytes: u64, bPtr: u64, bBytes: u64) -> bool spec { effects no_alloc, no_recursion } {
        if aPtr == 0 || bPtr == 0 || aBytes == 0 || bBytes == 0 { return false }
        let uMax: u64 = 0xFFFF_FFFF_FFFF_FFFF
        if aBytes > (uMax -% aPtr) || bBytes > (uMax -% bPtr) { return true }
        aPtr < (bPtr +% bBytes) && bPtr < (aPtr +% aBytes)
    }

    private static fun checkGemm(_ a: NdSpan, _ b: NdSpan, _ c: NdSpan, elemBytes: u64) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.rank != 2 || b.rank != 2 || c.rank != 2 || a.cols != b.rows || c.rows != a.rows || c.cols != b.cols { throw .shapeMismatch }
        let cBytes: u64 = (c.dataCount as u64) *% elemBytes
        if LinAlg.rangesOverlap(aPtr: c.dataPtr, aBytes: cBytes, bPtr: a.dataPtr, bBytes: (a.dataCount as u64) *% elemBytes)
            || LinAlg.rangesOverlap(aPtr: c.dataPtr, aBytes: cBytes, bPtr: b.dataPtr, bBytes: (b.dataCount as u64) *% elemBytes) { throw .aliasedOutput }
    }

    // --- BLIS f64 (4×4 Simd2<f64> FMA microkernel, MC=KC=NC=64 stack panels) ---
    private static fun packAF64(_ a: NdSpan, row0: usize, col0: usize, mc: usize, kc: usize, packA: inout Span<f64>) spec { effects no_alloc, no_recursion; requires mc <= 64 && kc <= 64 && packA.count >= 4096 } {
        var r: usize = 0
        while r < mc limit 16 { let mr: usize = LinAlg.minUsize(4, mc -% r)
            for p in 0..kc { for i in 0..4 { packA[r *% kc +% (p << 2) +% i] = i < mr ? a.at(row0 +% r +% i, col0 +% p) : 0.0 } }
            r +%= 4 }
    }
    private static fun packBF64(_ b: NdSpan, row0: usize, col0: usize, kc: usize, nc: usize, packB: inout Span<f64>) spec { effects no_alloc, no_recursion; requires kc <= 64 && nc <= 64 && packB.count >= 4096 } {
        var j: usize = 0
        while j < nc limit 16 { let nr: usize = LinAlg.minUsize(4, nc -% j)
            for p in 0..kc { for jj in 0..4 { packB[j *% kc +% (p << 2) +% jj] = jj < nr ? b.at(row0 +% p, col0 +% j +% jj) : 0.0 } }
            j +%= 4 }
    }
    private static fun storeTile4x4F64(c: NdSpan, cRow: usize, cCol: usize, mr: usize, nr: usize, alpha: f64, _ tile: Span<f64>)
    spec { effects no_alloc, no_recursion; requires tile.count >= 16 } {
        let va: Simd2<f64> = Simd2<f64>.splat(alpha)
        if mr == 4 && nr == 4 && c.stride1 == 1 {
            let off0: usize = c.offset +% cRow *% c.stride0 +% cCol
            let rs: usize = c.stride0
            var cRaw: Span<f64> = unsafe { Span(c.dataPtr as *f64, count: c.dataCount) }
            for r in 0..4 {
                let ro: usize = off0 +% r *% rs
                va.fma(Simd2<f64>.load(tile, at: r << 2), Simd2<f64>.load(cRaw, at: ro)).store(&cRaw, at: ro)
                va.fma(Simd2<f64>.load(tile, at: (r << 2) +% 2), Simd2<f64>.load(cRaw, at: ro +% 2)).store(&cRaw, at: ro +% 2)
            }
            return
        }
        for r in 0..mr {
            for col in 0..nr { c.set(cRow +% r, cCol +% col, Math.fma64(alpha, tile[(r << 2) +% col], c.at(cRow +% r, cCol +% col))) }
        }
    }
    private static fun microKernel4x4F64(_ packA: Span<f64>, aOff: usize, _ packB: Span<f64>, bOff: usize, kc: usize, alpha: f64, c: NdSpan, cRow: usize, cCol: usize, mr: usize, nr: usize)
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
        var tile = Span<f64>(stack: 16)
        c00.store(&tile, at: 0)
        c01.store(&tile, at: 2)
        c10.store(&tile, at: 4)
        c11.store(&tile, at: 6)
        c20.store(&tile, at: 8)
        c21.store(&tile, at: 10)
        c30.store(&tile, at: 12)
        c31.store(&tile, at: 14)
        LinAlg.storeTile4x4F64(c, cRow: cRow, cCol: cCol, mr: mr, nr: nr, alpha: alpha, tile)
    }
    private static fun scaleOrZeroRowF64(_ cRaw: inout Span<f64>, rowOff: usize, cols: usize, beta: f64)
    spec { effects no_alloc, no_recursion; requires rowOff <= cRaw.count && cols <= cRaw.count -% rowOff } {
        let pairs: usize = cols >> 1
        let tail: usize = pairs << 1
        let vBeta: Simd2<f64> = Simd2<f64>.splat(beta)
        if beta == 0.0 {
            for g in 0..pairs { vBeta.store(&cRaw, at: rowOff +% (g << 1)) }
            if tail < cols { cRaw[rowOff +% tail] = 0.0 }
            return
        }
        for g in 0..pairs { let off: usize = rowOff +% (g << 1)
            Simd2<f64>.load(cRaw, at: off).mul(vBeta).store(&cRaw, at: off) }
        if tail < cols { cRaw[rowOff +% tail] = cRaw[rowOff +% tail] * beta }
    }
    private static fun scaleOrZeroF64(_ c: NdSpan, beta: f64) spec { effects no_alloc, no_recursion } {
        if beta == 1.0 { return }
        if c.stride1 == 1 && c.cols > 0 {
            for r in 0..c.rows {
                var cRaw: Span<f64> = unsafe { Span(c.dataPtr as *f64, count: c.dataCount) }
                LinAlg.scaleOrZeroRowF64(&cRaw, rowOff: c.offset +% r *% c.stride0, cols: c.cols, beta: beta)
            }
            return
        }
        for r in 0..c.rows { for col in 0..c.cols { c.set(r, col, beta == 0.0 ? 0.0 : (c.at(r, col) * beta)) } }
    }
    private static fun runPanelF64(_ packA: Span<f64>, _ packB: Span<f64>, ic: usize, jc: usize, mc: usize, nc: usize, kc: usize, alpha: f64, out: NdSpan)
    spec { effects no_alloc, no_recursion; requires mc <= 64 && nc <= 64 && kc <= 64 && packA.count >= 4096 && packB.count >= 4096 } {
        var jr: usize = 0
        while jr < nc limit 16 {
            let nr: usize = LinAlg.minUsize(4, nc -% jr)
            var ir: usize = 0
            while ir < mc limit 16 {
                LinAlg.microKernel4x4F64(packA, aOff: ir *% kc, packB, bOff: jr *% kc, kc: kc, alpha: alpha, out, cRow: ic +% ir, cCol: jc +% jr, mr: LinAlg.minUsize(4, mc -% ir), nr: nr)
                ir +%= 4
            }
            jr +%= 4
        }
    }
    /// BLIS 3-level cache-blocked double-precision GEMM: `out = alpha * left * right + beta * out`.
    /// Uses stack-packed `64×64` panels (`0` heap allocs), `4×4` `Simd2<f64>` FMA microkernels, and O(1) aliasing rejection.
    pub static fun matrixMultiply(left: NdSpan, right: NdSpan, into out: NdSpan, alpha: f64 = 1.0, beta: f64 = 0.0) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        try LinAlg.checkGemm(left, right, out, elemBytes: 8)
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
                    LinAlg.runPanelF64(packA, packB, ic: ic, jc: jc, mc: mc, nc: nc, kc: kc, alpha: alpha, out: out)
                    ic +%= 64
                }
                pc +%= 64
            }
            jc +%= 64
        }
    }

    // --- BLIS f32 (4×8 Simd4<f32> NEON FMLA.4S register microkernel, MC=KC=NC=64 stack panels) ---
    private static fun packAF32(_ a: NdSpan, row0: usize, col0: usize, mc: usize, kc: usize, packA: inout Span<f32>) spec { effects no_alloc, no_recursion; requires mc <= 64 && kc <= 64 && packA.count >= 4096 } {
        var r: usize = 0
        while r < mc limit 16 { let mr: usize = LinAlg.minUsize(4, mc -% r)
            for p in 0..kc { for i in 0..4 { packA[r *% kc +% (p << 2) +% i] = i < mr ? a.atF32(row0 +% r +% i, col0 +% p) : 0.0 } }
            r +%= 4 }
    }
    private static fun packBF32(_ b: NdSpan, row0: usize, col0: usize, kc: usize, nc: usize, packB: inout Span<f32>) spec { effects no_alloc, no_recursion; requires kc <= 64 && nc <= 64 && packB.count >= 4096 } {
        var j: usize = 0
        while j < nc limit 8 { let nr: usize = LinAlg.minUsize(8, nc -% j)
            for p in 0..kc { for jj in 0..8 { packB[j *% kc +% (p << 3) +% jj] = jj < nr ? b.atF32(row0 +% p, col0 +% j +% jj) : 0.0 } }
            j +%= 8 }
    }
    private static fun storeTile4x8F32(c: NdSpan, cRow: usize, cCol: usize, mr: usize, nr: usize, alpha: f32, _ tile: Span<f32>)
    spec { effects no_alloc, no_recursion; requires tile.count >= 32 } {
        let va: Simd4<f32> = Simd4<f32>.splat(alpha)
        if mr == 4 && nr == 8 && c.stride1 == 1 {
            let off0: usize = c.offset +% cRow *% c.stride0 +% cCol
            let rs: usize = c.stride0
            var cRaw: Span<f32> = unsafe { Span(c.dataPtr as *f32, count: c.dataCount) }
            for r in 0..4 {
                let ro: usize = off0 +% r *% rs
                va.fma(Simd4<f32>.load(tile, at: r << 3), Simd4<f32>.load(cRaw, at: ro)).store(&cRaw, at: ro)
                va.fma(Simd4<f32>.load(tile, at: (r << 3) +% 4), Simd4<f32>.load(cRaw, at: ro +% 4)).store(&cRaw, at: ro +% 4)
            }
            return
        }
        for r in 0..mr {
            for col in 0..nr { c.setF32(cRow +% r, cCol +% col, Math.fma32(alpha, tile[(r << 3) +% col], c.atF32(cRow +% r, cCol +% col))) }
        }
    }
    private static fun microKernel4x8F32(_ packA: Span<f32>, aOff: usize, _ packB: Span<f32>, bOff: usize, kc: usize, alpha: f32, c: NdSpan, cRow: usize, cCol: usize, mr: usize, nr: usize)
    spec { effects no_alloc, no_recursion; requires kc <= 64 && packA.count >= 4096 && packB.count >= 4096 } {
        var c00: Simd4<f32> = Simd4<f32>.splat(0.0)
        var c01: Simd4<f32> = Simd4<f32>.splat(0.0)
        var c10: Simd4<f32> = Simd4<f32>.splat(0.0)
        var c11: Simd4<f32> = Simd4<f32>.splat(0.0)
        var c20: Simd4<f32> = Simd4<f32>.splat(0.0)
        var c21: Simd4<f32> = Simd4<f32>.splat(0.0)
        var c30: Simd4<f32> = Simd4<f32>.splat(0.0)
        var c31: Simd4<f32> = Simd4<f32>.splat(0.0)
        for p in 0..kc {
            let ao: usize = aOff +% (p << 2)
            let bo: usize = bOff +% (p << 3)
            let b0: Simd4<f32> = Simd4<f32>.load(packB, at: bo)
            let b1: Simd4<f32> = Simd4<f32>.load(packB, at: bo +% 4)
            let a0: Simd4<f32> = Simd4<f32>.splat(packA[ao])
            let a1: Simd4<f32> = Simd4<f32>.splat(packA[ao +% 1])
            let a2: Simd4<f32> = Simd4<f32>.splat(packA[ao +% 2])
            let a3: Simd4<f32> = Simd4<f32>.splat(packA[ao +% 3])
            c00 = a0.fma(b0, c00)
            c01 = a0.fma(b1, c01)
            c10 = a1.fma(b0, c10)
            c11 = a1.fma(b1, c11)
            c20 = a2.fma(b0, c20)
            c21 = a2.fma(b1, c21)
            c30 = a3.fma(b0, c30)
            c31 = a3.fma(b1, c31)
        }
        var tile = Span<f32>(stack: 32)
        c00.store(&tile, at: 0)
        c01.store(&tile, at: 4)
        c10.store(&tile, at: 8)
        c11.store(&tile, at: 12)
        c20.store(&tile, at: 16)
        c21.store(&tile, at: 20)
        c30.store(&tile, at: 24)
        c31.store(&tile, at: 28)
        LinAlg.storeTile4x8F32(c, cRow: cRow, cCol: cCol, mr: mr, nr: nr, alpha: alpha, tile)
    }
    private static fun scaleOrZeroRowF32(_ cRaw: inout Span<f32>, rowOff: usize, cols: usize, beta: f32)
    spec { effects no_alloc, no_recursion; requires rowOff <= cRaw.count && cols <= cRaw.count -% rowOff } {
        let groups: usize = cols >> 2
        var col: usize = groups << 2
        let vBeta: Simd4<f32> = Simd4<f32>.splat(beta)
        if beta == 0.0 {
            for g in 0..groups { vBeta.store(&cRaw, at: rowOff +% (g << 2)) }
            while col < cols limit 4 { cRaw[rowOff +% col] = 0.0
                col +%= 1 }
            return
        }
        for g in 0..groups { let off: usize = rowOff +% (g << 2)
            Simd4<f32>.load(cRaw, at: off).mul(vBeta).store(&cRaw, at: off) }
        while col < cols limit 4 { cRaw[rowOff +% col] = cRaw[rowOff +% col] * beta
            col +%= 1 }
    }
    private static fun scaleOrZeroF32(_ c: NdSpan, beta: f32) spec { effects no_alloc, no_recursion } {
        if beta == 1.0 { return }
        if c.stride1 == 1 && c.cols > 0 {
            for r in 0..c.rows {
                var cRaw: Span<f32> = unsafe { Span(c.dataPtr as *f32, count: c.dataCount) }
                LinAlg.scaleOrZeroRowF32(&cRaw, rowOff: c.offset +% r *% c.stride0, cols: c.cols, beta: beta)
            }
            return
        }
        for r in 0..c.rows { for col in 0..c.cols { c.setF32(r, col, beta == 0.0 ? 0.0 : (c.atF32(r, col) * beta)) } }
    }
    private static fun runPanelF32(_ packA: Span<f32>, _ packB: Span<f32>, ic: usize, jc: usize, mc: usize, nc: usize, kc: usize, alpha: f32, out: NdSpan)
    spec { effects no_alloc, no_recursion; requires mc <= 64 && nc <= 64 && kc <= 64 && packA.count >= 4096 && packB.count >= 4096 } {
        var jr: usize = 0
        while jr < nc limit 8 {
            let nr: usize = LinAlg.minUsize(8, nc -% jr)
            var ir: usize = 0
            while ir < mc limit 16 {
                LinAlg.microKernel4x8F32(packA, aOff: ir *% kc, packB, bOff: jr *% kc, kc: kc, alpha: alpha, out, cRow: ic +% ir, cCol: jc +% jr, mr: LinAlg.minUsize(4, mc -% ir), nr: nr)
                ir +%= 4
            }
            jr +%= 8
        }
    }
    /// BLIS 3-level cache-blocked single-precision GEMM: `out = alpha * left * right + beta * out`.
    pub static fun matrixMultiplyF32(left: NdSpan, right: NdSpan, into out: NdSpan, alpha: f32 = 1.0, beta: f32 = 0.0) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        try LinAlg.checkGemm(left, right, out, elemBytes: 4)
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
                    LinAlg.runPanelF32(packA, packB, ic: ic, jc: jc, mc: mc, nc: nc, kc: kc, alpha: alpha, out: out)
                    ic +%= 64
                }
                pc +%= 64
            }
            jc +%= 64
        }
    }

    // --- Level-1 / Level-2 Linear Algebra Primitives (f64) ---
    /// Single-proxy hardware-accelerated `f32` dot product via `AlAccel.dotF32` (`FMLA.4S` dual accumulators).
    pub static fun dotF32(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32 spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count } { AlAccel.dotF32(a, b, count: count) }
    /// Overflow-resistant single-precision L2 norm `sqrt(sum x[i]^2)` via `AlAccel.dotF32` / `Simd4<f32>.fma`.
    pub static fun l2NormF32(_ x: Span<f32>, count: usize) -> f32 spec { effects no_alloc, no_recursion; requires count <= x.count } {
        if count == 0 { return 0.0 }
        var maxAbs: f32 = 0.0
        for i in 0..count { let v: f32 = Math.abs32(x[i])
            if v > maxAbs { maxAbs = v } }
        if maxAbs == 0.0 || maxAbs != maxAbs || maxAbs == (1.0 / 0.0) { return maxAbs }
        if maxAbs <= 1.0e15 && maxAbs >= 1.0e-15 { return Math.sqrt32(AlAccel.dotF32(x, x, count: count)) }
        let inv: f32 = 1.0 / maxAbs
        let vInv = Simd4<f32>.splat(inv)
        var acc = Simd4<f32>.splat(0.0)
        var i: usize = 0
        while i +% 4 <= count limit 262_144 { let s: Simd4<f32> = Simd4<f32>.load(x, at: i).mul(vInv)
            acc = s.fma(s, acc)
            i +%= 4 }
        var sum: f32 = acc.reduceAdd()
        while i < count limit 4 { sum = Math.fma32(x[i] * inv, x[i] * inv, sum)
            i +%= 1 }
        maxAbs * Math.sqrt32(sum)
    }
    /// Single-precision matrix-vector multiply `out = alpha * matrix * x + beta * out` via `AlAccel.dotF32`.
    pub static fun matrixVectorMultiplyF32(_ matrix: NdSpan, _ x: Span<f32>, into out: inout Span<f32>, alpha: f32 = 1.0, beta: f32 = 0.0) throws(MathError) spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 || matrix.cols != x.count || out.count != matrix.rows { throw .shapeMismatch }
        let outBytes: u64 = (out.count as u64) *% 4
        if LinAlg.rangesOverlap(aPtr: out.rawPtr as u64, aBytes: outBytes, bPtr: x.rawPtr as u64, bBytes: (x.count as u64) *% 4) || LinAlg.rangesOverlap(aPtr: out.rawPtr as u64, aBytes: outBytes, bPtr: matrix.dataPtr, bBytes: (matrix.dataCount as u64) *% 4) { throw .aliasedOutput }
        let rawA: Span<f32> = unsafe { Span(matrix.dataPtr as *f32, count: matrix.dataCount) }
        for r in 0..matrix.rows {
            var dotV: f32 = 0.0
            if matrix.stride1 == 1 { let ro: usize = matrix.offset +% r *% matrix.stride0
                dotV = AlAccel.dotF32(rawA[ro..(ro +% matrix.cols)], x, count: matrix.cols) }
            else { for c in 0..matrix.cols { dotV = Math.fma32(matrix.atF32(r, c), x[c], dotV) } }
            out[r] = Math.fma32(alpha, dotV, beta == 0.0 ? 0.0 : (out[r] * beta))
        }
    }
    /// Matrix-vector product `out = alpha * matrix * x + beta * out` (`Simd2<f64>` fast path for contiguous rows).
    pub static fun matrixVectorMultiply(_ matrix: NdSpan, _ x: Span<f64>, into out: inout Span<f64>, alpha: f64 = 1.0, beta: f64 = 0.0) throws(MathError)
    spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 || matrix.cols != x.count || out.count != matrix.rows { throw .shapeMismatch }
        let outPtr = out.rawPtr as u64
        let outBytes: u64 = (out.count as u64) *% 8
        if LinAlg.rangesOverlap(aPtr: outPtr, aBytes: outBytes, bPtr: x.rawPtr as u64, bBytes: (x.count as u64) *% 8)
            || LinAlg.rangesOverlap(aPtr: outPtr, aBytes: outBytes, bPtr: matrix.dataPtr, bBytes: (matrix.dataCount as u64) *% 8) { throw .aliasedOutput }
        for r in 0..matrix.rows {
            var dotV: f64 = 0.0
            if matrix.stride1 == 1 && matrix.cols <= 1_000_000_000 { dotV = try NdOps.dot(try matrix.rowSpan(r), x) }
            else { for c in 0..matrix.cols { dotV = Math64.fma(matrix.at(r, c), x[c], dotV) } }
            out[r] = Math64.fma(alpha, dotV, beta == 0.0 ? 0.0 : (out[r] * beta))
        }
    }
    /// Rank-1 outer product `out[r, c] = x[r] * y[c]` (`Simd2<f64>`).
    pub static fun outerProduct(_ x: Span<f64>, _ y: Span<f64>, into out: NdSpan) throws(MathError) spec { effects no_alloc, no_recursion } {
        if out.rank != 2 || out.rows != x.count || out.cols != y.count { throw .shapeMismatch }
        for r in 0..x.count {
            let xr: f64 = x[r]
            if out.stride1 == 1 { var dst: Span<f64> = try out.rowSpan(r)
                try NdOps.scale(y, by: xr, into: &dst) }
            else { for c in 0..y.count { out.set(r, c, xr * y[c]) } }
        }
    }
    private static fun frobeniusRowSumSqSimd(_ rowS: Span<f64>, inv: f64) -> f64 spec { effects no_alloc, no_recursion } {
        let vInv: Simd2<f64> = Simd2<f64>.splat(inv)
        var acc0: Simd2<f64> = Simd2<f64>.splat(0.0)
        var acc1: Simd2<f64> = Simd2<f64>.splat(0.0)
        let quads: usize = rowS.count >> 2
        for g in 0..quads {
            let off: usize = g << 2
            let s0: Simd2<f64> = Simd2<f64>.load(rowS, at: off).mul(vInv)
            let s1: Simd2<f64> = Simd2<f64>.load(rowS, at: off +% 2).mul(vInv)
            acc0 = s0.fma(s0, acc0)
            acc1 = s1.fma(s1, acc1)
        }
        var c: usize = quads << 2
        if c +% 2 <= rowS.count { let s0: Simd2<f64> = Simd2<f64>.load(rowS, at: c).mul(vInv)
            acc0 = s0.fma(s0, acc0)
            c +%= 2 }
        let sum: f64 = acc0.add(acc1).reduceAdd()
        if c < rowS.count { let sr: f64 = rowS[c] * inv
            return Math64.fma(sr, sr, sum) }
        sum
    }
    private static fun frobeniusContiguous(_ matrix: NdSpan) throws(MathError) -> f64 spec { effects no_alloc, no_recursion } {
        var maxAbs: f64 = 0.0
        for r in 0..matrix.rows {
            let rowS: Span<f64> = try matrix.rowSpan(r)
            for c in 0..rowS.count { let v: f64 = Math64.abs(rowS[c])
                if v > maxAbs { maxAbs = v } }
        }
        if maxAbs == 0.0 || !Math64.isFinite(maxAbs) { return maxAbs }
        let inv: f64 = 1.0 / maxAbs
        var sumSq: f64 = 0.0
        for r in 0..matrix.rows { sumSq = sumSq + LinAlg.frobeniusRowSumSqSimd(try matrix.rowSpan(r), inv: inv) }
        maxAbs * Math64.sqrt(sumSq)
    }
    /// Overflow-resistant Frobenius norm `sqrt(sum_{r,c} matrix[r, c]^2)` with `Simd2<f64>` fast path for contiguous rows.
    pub static fun frobeniusNorm(_ matrix: NdSpan) throws(MathError) -> f64 spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 { throw .shapeMismatch }
        if matrix.rows == 0 || matrix.cols == 0 { return 0.0 }
        if matrix.stride1 == 1 { return try LinAlg.frobeniusContiguous(matrix) }
        var scale: f64 = 0.0
        var sumSq: f64 = 1.0
        for r in 0..matrix.rows {
            for c in 0..matrix.cols {
                let v: f64 = Math64.abs(matrix.at(r, c))
                if v == 0.0 { continue }
                if scale < v { let ratio: f64 = scale / v
                    sumSq = 1.0 + sumSq * (ratio * ratio)
                    scale = v }
                else { let ratio: f64 = v / scale
                    sumSq = sumSq + ratio * ratio }
            }
        }
        scale == 0.0 ? 0.0 : (scale * Math64.sqrt(sumSq))
    }
    /// Matrix trace `sum_i matrix[i, i]` (throws `shapeMismatch` on non-square matrices).
    pub static fun trace(_ matrix: NdSpan) throws(MathError) -> f64 spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 || matrix.rows != matrix.cols { throw .shapeMismatch }
        var acc: f64 = 0.0
        for i in 0..matrix.rows { acc = acc + matrix.at(i, i) }
        acc
    }
    /// Cache-tiled out-of-place transpose `out[c, r] = matrix[r, c]` with O(1) aliasing rejection.
    pub static fun transposeInto(_ matrix: NdSpan, into out: NdSpan) throws(MathError) spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 || out.rank != 2 || out.rows != matrix.cols || out.cols != matrix.rows { throw .shapeMismatch }
        if LinAlg.rangesOverlap(aPtr: out.dataPtr, aBytes: (out.dataCount as u64) *% 8, bPtr: matrix.dataPtr, bBytes: (matrix.dataCount as u64) *% 8) { throw .aliasedOutput }
        var r0: usize = 0
        while r0 < matrix.rows limit 16_384 {
            let rHi: usize = LinAlg.minUsize(r0 +% 16, matrix.rows)
            var c0: usize = 0
            while c0 < matrix.cols limit 16_384 { let cHi: usize = LinAlg.minUsize(c0 +% 16, matrix.cols)
                for r in r0..rHi { for c in c0..cHi { out.set(c, r, matrix.at(r, c)) } }
                c0 +%= 16 }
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
        expect(c.at(0, 0) == 58.0 && c.at(0, 1) == 64.0 && c.at(1, 0) == 139.0 && c.at(1, 1) == 154.0 && (try LinAlg.trace(c)) == 212.0)
        let aliasErr: i32 = do { try LinAlg.matrixMultiply(left: c, right: c, into: c)
            0 } catch e { e.code() }
        expect(aliasErr == 5)
        var yv = Span<f64>(stack: 2)
        try LinAlg.matrixVectorMultiply(a, [1.0, 2.0, 3.0], into: &yv)
        var tBuf = Span<f64>(stack: 6)
        let tM: NdSpan = try NdSpan.matrix(tBuf, rows: 3, cols: 2)
        try LinAlg.transposeInto(a, into: tM)
        expect(yv[0] == 14.0 && yv[1] == 32.0 && tM.at(2, 0) == 3.0 && tM.at(2, 1) == 6.0 && Math64.abs((try LinAlg.frobeniusNorm(a)) - Math64.sqrt(91.0)) < 1e-12)
        var faB = Span<f32>(stack: 99)
        var fbB = Span<f32>(stack: 143)
        var fcB = Span<f32>(stack: 117)
        for r in 0..9 { for k in 0..11 { faB[r *% 11 +% k] = ((r +% k +% 1) as f32) * 0.25 } }
        for k in 0..11 { for col in 0..13 { fbB[k *% 13 +% col] = ((k +% col +% 2) as f32) * 0.5 } }
        let faM: NdSpan = try NdSpan.matrixF32(faB, rows: 9, cols: 11)
        let fbM: NdSpan = try NdSpan.matrixF32(fbB, rows: 11, cols: 13)
        let fcM: NdSpan = try NdSpan.matrixF32(fcB, rows: 9, cols: 13)
        try LinAlg.matrixMultiplyF32(left: faM, right: fbM, into: fcM)
        for r in 0..9 { for col in 0..13 { var refVal: f32 = 0.0
            for k in 0..11 { refVal = refVal + faM.atF32(r, k) * fbM.atF32(k, col) }
            expect(Math.abs32(fcM.atF32(r, col) - refVal) < 1e-4) } }
    }
}
