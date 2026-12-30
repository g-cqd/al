/// Numerically Stable Direct Linear Solvers & Matrix Factorizations (`LinAlgSolve`):
/// - Partial-pivoting LU (`luFactor`, `solveLinearSystem`),
/// - Lower-triangular Cholesky $A = L L^T$ (`choleskyFactor`, rejecting non-SPD matrices),
/// - Householder QR $A = Q R$ (`qrFactor`, sign-stabilized reflections),
/// - QR-based Ordinary Least Squares (`ordinaryLeastSquares`, never forming ill-conditioned $X^T X$).
/// Zero heap allocations (`no_alloc`, `no_recursion`, `proven mod`) for dimensions up to `128 × 128`.
///
/// ```al
/// var aBuf: Span<f64> = [2.0, 1.0, 5.0, 7.0]
/// let b: Span<f64> = [11.0, 13.0]
/// var x = Span<f64>(stack: 2)
/// let a: NdSpan = do { try NdSpan.matrix(aBuf, rows: 2, cols: 2) } catch _ { NdSpan.vector(aBuf) }
/// let ok: bool = do { try LinAlgSolve.solveLinearSystem(matrix: a, rhs: b, into: &x)
///     true } catch _ { false }
/// expect(ok && x[0] > 7.1 && x[0] < 7.12)
/// ```
proven mod al.std.math.linalg_solve

use al.std.core.error
use al.std.core.protocols
use al.std.math.float64_math
use al.std.math.linalg
use al.std.math.nd_span
use al.std.math.simd
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Diagnostic residual report for a direct linear system or OLS solution (`A * x ~= b`, `no_alloc`, `proven`).
pub struct SolveReport: Equatable, TextOutputStreamable, Sendable {
    pub let rows: usize
    pub let cols: usize
    pub let residualNorm: f64
    pub let maxAbsResidual: f64
    pub let valid: bool

    private static fun writeFixed6(to out: inout some TextOutputStream, _ val: f64) -> bool {
        if !Math64.isFinite(val) { return TextStreamFmt.writeText(to: &out, val != val ? b"NaN" : (val < 0.0 ? b"-Inf" : b"Inf")) }
        var buf = Span<u8>(stack: 32)
        let n: usize = StringFmt.formatFixed(val, decimals: 6, &buf)
        TextStreamFmt.writeText(to: &out, buf[0..n])
    }
    /// `TextOutputStreamable`: streams `"SolveReport(shape=<r>x<c>, residualL2=<l2>, residualMax=<max>)"` (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool {
        if !self.valid { return TextStreamFmt.writeText(to: &out, b"SolveReport(invalid)") }
        TextStreamFmt.writeText(to: &out, b"SolveReport(shape=")
            && TextStreamFmt.writeU64(to: &out, self.rows as u64)
            && TextStreamFmt.writeByte(to: &out, 'x')
            && TextStreamFmt.writeU64(to: &out, self.cols as u64)
            && TextStreamFmt.writeText(to: &out, b", residualL2=")
            && SolveReport.writeFixed6(to: &out, self.residualNorm)
            && TextStreamFmt.writeText(to: &out, b", residualMax=")
            && SolveReport.writeFixed6(to: &out, self.maxAbsResidual)
            && TextStreamFmt.writeByte(to: &out, ')')
    }
    /// Formats this solver diagnostic report into an owned `String`.
    pub fun toString() -> String { var s = String(capacity: 96)
        _ = self.write(to: &s)
        s }
}

/// Direct factorizations and linear/least-squares solvers over `NdSpan` (`proven mod`).
pub struct LinAlgSolve: Sendable {
    private static fun checkFiniteMatrix(_ m: NdSpan) throws(MathError) spec { effects no_alloc, no_recursion } {
        for r in 0..m.rows { for c in 0..m.cols { if !Math64.isFinite(m.at(r, c)) { throw .nonFiniteInput } } }
    }
    private static fun checkFiniteSpan(_ v: Span<f64>) throws(MathError) spec { effects no_alloc, no_recursion } {
        for i in 0..v.count { if !Math64.isFinite(v[i]) { throw .nonFiniteInput } }
    }
    private static fun maxAbsMatrix(_ m: NdSpan) -> f64 spec { effects no_alloc, no_recursion } {
        var best: f64 = 0.0
        for r in 0..m.rows { for c in 0..m.cols { let a: f64 = Math64.abs(m.at(r, c))
            if a > best { best = a } } }
        best
    }
    private static fun swapRows(_ m: NdSpan, rowA: usize, rowB: usize, n: usize) spec { effects no_alloc, no_recursion } {
        if rowA == rowB { return }
        for c in 0..n { let tmp: f64 = m.at(rowA, c)
            m.set(rowA, c, m.at(rowB, c))
            m.set(rowB, c, tmp) }
    }
    private static fun findPivotRow(_ lu: NdSpan, col: usize, n: usize) -> usize spec { effects no_alloc, no_recursion } {
        var bestRow: usize = col
        var bestVal: f64 = Math64.abs(lu.at(col, col))
        for r in (col +% 1)..n { let v: f64 = Math64.abs(lu.at(r, col))
            if v > bestVal { bestVal = v
                bestRow = r } }
        bestRow
    }
    /// Contiguous `Simd2<f64>` FMA dot product over `a[start..end)` and `b[start..end)` (`FMLA.2D`).
    private static fun dotSliceSimd2(_ a: Span<f64>, _ b: Span<f64>, start: usize, end: usize) -> f64
    spec { effects no_alloc, no_recursion; requires start <= end && end <= a.count && end <= b.count } {
        let len: usize = end -% start
        var acc0: Simd2<f64> = Simd2<f64>.splat(0.0)
        var acc1: Simd2<f64> = Simd2<f64>.splat(0.0)
        let quads: usize = len >> 2
        for g in 0..quads {
            let off: usize = start +% (g << 2)
            acc0 = Simd2<f64>.load(a, at: off).fma(Simd2<f64>.load(b, at: off), acc0)
            acc1 = Simd2<f64>.load(a, at: off +% 2).fma(Simd2<f64>.load(b, at: off +% 2), acc1)
        }
        var i: usize = start +% (quads << 2)
        if i +% 2 <= end { acc0 = Simd2<f64>.load(a, at: i).fma(Simd2<f64>.load(b, at: i), acc0)
            i +%= 2 }
        let sum: f64 = acc0.add(acc1).reduceAdd()
        i < end ? Math.fma64(a[i], b[i], sum) : sum
    }
    /// Contiguous `Simd2<f64>` in-place AXPY `y[start..end) += alpha * x[start..end)` (`FMLA.2D`).
    private static fun axpySliceSimd2(alpha: f64, _ x: Span<f64>, into y: inout Span<f64>, start: usize, end: usize)
    spec { effects no_alloc, no_recursion; requires start <= end && end <= x.count && end <= y.count } {
        let len: usize = end -% start
        let va: Simd2<f64> = Simd2<f64>.splat(alpha)
        let quads: usize = len >> 2
        for g in 0..quads {
            let off: usize = start +% (g << 2)
            va.fma(Simd2<f64>.load(x, at: off), Simd2<f64>.load(y, at: off)).store(&y, at: off)
            va.fma(Simd2<f64>.load(x, at: off +% 2), Simd2<f64>.load(y, at: off +% 2)).store(&y, at: off +% 2)
        }
        var i: usize = start +% (quads << 2)
        if i +% 2 <= end { va.fma(Simd2<f64>.load(x, at: i), Simd2<f64>.load(y, at: i)).store(&y, at: i)
            i +%= 2 }
        if i < end { y[i] = Math.fma64(alpha, x[i], y[i]) }
    }
    private static fun eliminateColumn(_ lu: NdSpan, col: usize, n: usize) spec { effects no_alloc, no_recursion } {
        let piv: f64 = lu.at(col, col)
        let startCol: usize = col +% 1
        if lu.stride1 == 1 && startCol < n {
            let pivRow: Span<f64> = do { try lu.rowSpan(col) } catch _ { return }
            for r in startCol..n {
                var dstRow: Span<f64> = do { try lu.rowSpan(r) } catch _ { return }
                let factor: f64 = dstRow[col] / piv
                dstRow[col] = factor
                LinAlgSolve.axpySliceSimd2(alpha: -factor, pivRow, into: &dstRow, start: startCol, end: n)
            }
            return
        }
        for r in startCol..n {
            let factor: f64 = lu.at(r, col) / piv
            lu.set(r, col, factor)
            for c in startCol..n { lu.set(r, c, Math64.fma(-factor, lu.at(col, c), lu.at(r, c))) }
        }
    }
    private static fun isExactSameLayout(_ src: NdSpan, _ dst: NdSpan) -> bool spec { effects no_alloc, no_recursion } {
        dst.dataPtr == src.dataPtr && dst.offset == src.offset && dst.stride0 == src.stride0 && dst.stride1 == src.stride1
    }
    private static fun copyIfDisjoint(_ src: NdSpan, into dst: NdSpan, n: usize) throws(MathError) spec { effects no_alloc, no_recursion } {
        if LinAlgSolve.isExactSameLayout(src, dst) { return }
        let sBase: u64 = src.dataPtr +% ((src.offset as u64) *% 8)
        let dBase: u64 = dst.dataPtr +% ((dst.offset as u64) *% 8)
        let sSpan: u64 = n > 0 ? (((((n -% 1) *% src.stride0 +% (n -% 1) *% src.stride1) +% 1) as u64) *% 8) : 0
        let dSpan: u64 = n > 0 ? (((((n -% 1) *% dst.stride0 +% (n -% 1) *% dst.stride1) +% 1) as u64) *% 8) : 0
        if LinAlg.rangesOverlap(aPtr: dBase, aBytes: dSpan, bPtr: sBase, bBytes: sSpan) { throw .aliasedOutput }
        for r in 0..n { for c in 0..n { dst.set(r, c, src.at(r, c)) } }
    }
    private static fun validateSquarePair(_ a: NdSpan, _ b: NdSpan, minPivots: usize) throws(MathError) spec { effects no_alloc, no_recursion } {
        if a.rank != 2 || b.rank != 2 || a.rows != a.cols || b.rows != a.rows || b.cols != a.cols || minPivots < a.rows { throw .shapeMismatch }
    }
    /// Computes in-place partial-pivoting LU factorization `P * A = L * U` into `lu` (unit diagonal of `L` implicit)
    /// and row permutation indices into `pivots[0..n)`. Throws `singularMatrix` or `nonFiniteInput` fail-closed.
    pub static fun luFactor(_ matrix: NdSpan, into lu: NdSpan, pivots: inout Span<usize>) throws(MathError) spec { effects no_alloc, no_recursion } {
        try LinAlgSolve.validateSquarePair(matrix, lu, minPivots: pivots.count)
        try LinAlgSolve.checkFiniteMatrix(matrix)
        let n: usize = matrix.rows
        if n == 0 { return }
        try LinAlgSolve.copyIfDisjoint(matrix, into: lu, n: n)
        for i in 0..n { pivots[i] = i }
        let tol: f64 = LinAlgSolve.maxAbsMatrix(lu) * 1e-14
        if tol == 0.0 { throw .singularMatrix }
        for k in 0..n {
            let bestRow: usize = LinAlgSolve.findPivotRow(lu, col: k, n: n)
            let bestVal: f64 = Math64.abs(lu.at(bestRow, k))
            if bestVal <= tol || !Math64.isFinite(bestVal) { throw .singularMatrix }
            if bestRow != k {
                let tmpP: usize = pivots[k]
                pivots[k] = pivots[bestRow]
                pivots[bestRow] = tmpP
                LinAlgSolve.swapRows(lu, rowA: k, rowB: bestRow, n: n)
            }
            LinAlgSolve.eliminateColumn(lu, col: k, n: n)
        }
    }
    private static fun backSubstituteUpper(_ u: NdSpan, _ rhs: Span<f64>, n: usize, tol: f64, into dst: inout Span<f64>) throws(MathError)
    spec { effects no_alloc, no_recursion; requires n <= rhs.count && n <= dst.count } {
        let unitStride: bool = u.stride1 == 1
        var rev: usize = n
        while rev > 0 limit 16_384 {
            rev -%= 1
            var s: f64 = rhs[rev]
            if unitStride {
                let uRow: Span<f64> = try u.rowSpan(rev)
                s = s - LinAlgSolve.dotSliceSimd2(uRow, dst, start: rev +% 1, end: n)
                let diag: f64 = uRow[rev]
                if Math64.abs(diag) <= tol || !Math64.isFinite(diag) { throw .singularMatrix }
                dst[rev] = s / diag
            } else {
                for j in (rev +% 1)..n { s = Math64.fma(-u.at(rev, j), dst[j], s) }
                let diag: f64 = u.at(rev, rev)
                if Math64.abs(diag) <= tol || !Math64.isFinite(diag) { throw .singularMatrix }
                dst[rev] = s / diag
            }
        }
    }
    /// Solves `P * A * x = P * rhs` using pre-factored `(lu, pivots)` from [[luFactor]].
    pub static fun luSubstitute(_ lu: NdSpan, _ pivots: Span<usize>, rhs: Span<f64>, into solution: inout Span<f64>) throws(MathError) spec { effects no_alloc, no_recursion } {
        let n: usize = lu.rows
        if lu.rank != 2 || n != lu.cols || pivots.count < n || rhs.count != n || solution.count != n { throw .shapeMismatch }
        try LinAlgSolve.checkFiniteSpan(rhs)
        if n == 0 { return }
        for i in 0..n { solution[i] = rhs[pivots[i]] }
        if lu.stride1 == 1 {
            for i in 1..n { solution[i] = solution[i] - LinAlgSolve.dotSliceSimd2(try lu.rowSpan(i), solution, start: 0, end: i) }
        } else {
            for i in 1..n {
                var s: f64 = solution[i]
                for j in 0..i { s = Math64.fma(-lu.at(i, j), solution[j], s) }
                solution[i] = s
            }
        }
        try LinAlgSolve.backSubstituteUpper(lu, solution, n: n, tol: 0.0, into: &solution)
    }
    /// Solves dense `n × n` linear system `matrix * solution = rhs` via partial-pivoting LU (`0` heap allocs for `n <= 64`).
    pub static fun solveLinearSystem(matrix: NdSpan, rhs: Span<f64>, into solution: inout Span<f64>) throws(MathError) spec { effects no_alloc, no_recursion } {
        let n: usize = matrix.rows
        if matrix.rank != 2 || n != matrix.cols || rhs.count != n || solution.count != n || n > 64 { throw .shapeMismatch }
        if n == 0 { return }
        var luBuf = Span<f64>(stack: 4096)
        var pivs = Span<usize>(stack: 64)
        let luView: NdSpan = try NdSpan.matrix(luBuf[0..(n *% n)], rows: n, cols: n)
        try LinAlgSolve.luFactor(matrix, into: luView, &pivs)
        try LinAlgSolve.luSubstitute(luView, pivs, rhs: rhs, into: &solution)
    }
    private static fun checkSymmetricAndZero(_ matrix: NdSpan, into lower: NdSpan, n: usize) throws(MathError) spec { effects no_alloc, no_recursion } {
        for r in 0..n {
            for c in (r +% 1)..n { if Math64.abs(matrix.at(r, c) - matrix.at(c, r)) > 1e-12 { throw .nonPositiveDefinite } }
            for c in 0..n { lower.set(r, c, 0.0) }
        }
    }
    private static fun choleskyRow(_ matrix: NdSpan, into lower: NdSpan, i: usize) throws(MathError) spec { effects no_alloc, no_recursion } {
        if lower.stride1 == 1 {
            var rowI: Span<f64> = try lower.rowSpan(i)
            for j in 0..(i +% 1) {
                let rowJ: Span<f64> = try lower.rowSpan(j)
                let sum: f64 = matrix.at(i, j) - LinAlgSolve.dotSliceSimd2(rowI, rowJ, start: 0, end: j)
                if i == j { if sum <= 0.0 || !Math64.isFinite(sum) { throw .nonPositiveDefinite }
                    rowI[j] = Math64.sqrt(sum) }
                else { rowI[j] = sum / rowJ[j] }
            }
            return
        }
        for j in 0..(i +% 1) {
            var sum: f64 = matrix.at(i, j)
            for k in 0..j { sum = Math64.fma(-lower.at(i, k), lower.at(j, k), sum) }
            if i == j { if sum <= 0.0 || !Math64.isFinite(sum) { throw .nonPositiveDefinite }
                lower.set(i, j, Math64.sqrt(sum)) }
            else { lower.set(i, j, sum / lower.at(j, j)) }
        }
    }
    /// Computes lower-triangular Cholesky factorization `matrix = L * L^T` into `lower` (upper triangle strictly zeroed).
    pub static fun choleskyFactor(matrix: NdSpan, into lower: NdSpan) throws(MathError) spec { effects no_alloc, no_recursion } {
        try LinAlgSolve.validateSquarePair(matrix, lower, minPivots: matrix.rows)
        if LinAlg.rangesOverlap(aPtr: lower.dataPtr, aBytes: (lower.dataCount as u64) *% 8, bPtr: matrix.dataPtr, bBytes: (matrix.dataCount as u64) *% 8) { throw .aliasedOutput }
        try LinAlgSolve.checkFiniteMatrix(matrix)
        try LinAlgSolve.checkSymmetricAndZero(matrix, into: lower, n: matrix.rows)
        for i in 0..matrix.rows { try LinAlgSolve.choleskyRow(matrix, into: lower, i: i) }
    }
    private static fun householderReflect(r: NdSpan, k: usize, m: usize, v: inout Span<f64>) -> f64
    spec { effects no_alloc, no_recursion; requires m <= v.count } {
        var normSq: f64 = 0.0
        for i in k..m { let xi: f64 = r.at(i, k)
            v[i] = xi
            normSq = Math64.fma(xi, xi, normSq) }
        let normX: f64 = Math64.sqrt(normSq)
        if normX == 0.0 { return 0.0 }
        let x0: f64 = v[k]
        v[k] = x0 - (x0 >= 0.0 ? -normX : normX)
        var vNormSq: f64 = 0.0
        for i in k..m { vNormSq = Math64.fma(v[i], v[i], vNormSq) }
        vNormSq > 0.0 ? (2.0 / vNormSq) : 0.0
    }
    private static fun applyHouseholderLeft(mat: NdSpan, k: usize, cStart: usize, _ v: Span<f64>, beta: f64)
    spec { effects no_alloc, no_recursion; requires mat.rows <= v.count } {
        if beta == 0.0 { return }
        if mat.stride1 == 1 && mat.cols <= 128 && cStart < mat.cols {
            var w = Span<f64>(stack: 128)
            for c in cStart..mat.cols { w[c] = 0.0 }
            for i in k..mat.rows {
                let rowI: Span<f64> = do { try mat.rowSpan(i) } catch _ { return }
                LinAlgSolve.axpySliceSimd2(alpha: v[i], rowI, into: &w, start: cStart, end: mat.cols)
            }
            for i in k..mat.rows {
                var rowI: Span<f64> = do { try mat.rowSpan(i) } catch _ { return }
                LinAlgSolve.axpySliceSimd2(alpha: -(beta * v[i]), w, into: &rowI, start: cStart, end: mat.cols)
            }
            return
        }
        for c in cStart..mat.cols {
            var dotV: f64 = 0.0
            for i in k..mat.rows { dotV = Math64.fma(v[i], mat.at(i, c), dotV) }
            let scale: f64 = beta * dotV
            for i in k..mat.rows { mat.set(i, c, Math64.fma(-scale, v[i], mat.at(i, c))) }
        }
    }
    private static fun applyHouseholderRight(q: NdSpan, k: usize, _ v: Span<f64>, beta: f64)
    spec { effects no_alloc, no_recursion; requires q.cols <= v.count } {
        if beta == 0.0 { return }
        if q.stride1 == 1 {
            for r in 0..q.rows {
                var qRow: Span<f64> = do { try q.rowSpan(r) } catch _ { return }
                let dotV: f64 = LinAlgSolve.dotSliceSimd2(qRow, v, start: k, end: q.cols)
                LinAlgSolve.axpySliceSimd2(alpha: -(beta * dotV), v, into: &qRow, start: k, end: q.cols)
            }
            return
        }
        for r in 0..q.rows {
            var dotV: f64 = 0.0
            for i in k..q.cols { dotV = Math64.fma(q.at(r, i), v[i], dotV) }
            let scale: f64 = beta * dotV
            for i in k..q.cols { q.set(r, i, Math64.fma(-scale, v[i], q.at(r, i))) }
        }
    }
    private static fun validateQrShape(_ matrix: NdSpan, _ q: NdSpan, _ r: NdSpan) throws(MathError) spec { effects no_alloc, no_recursion } {
        let m: usize = matrix.rows
        let n: usize = matrix.cols
        if matrix.rank != 2 || q.rank != 2 || r.rank != 2 || m < n || m > 128 || q.rows != m || q.cols != m || r.rows != m || r.cols != n { throw .shapeMismatch }
    }
    /// Computes numerically stable Householder QR factorization `matrix = q * r` (`m >= n`, `q` is `m × m` orthogonal, `r` is `m × n` upper triangular).
    pub static fun qrFactor(matrix: NdSpan, into q: NdSpan, into r: NdSpan) throws(MathError) spec { effects no_alloc, no_recursion } {
        try LinAlgSolve.validateQrShape(matrix, q, r)
        let qB: u64 = (q.dataCount as u64) *% 8
        let rB: u64 = (r.dataCount as u64) *% 8
        let mB: u64 = (matrix.dataCount as u64) *% 8
        if LinAlg.rangesOverlap(aPtr: q.dataPtr, aBytes: qB, bPtr: r.dataPtr, bBytes: rB)
            || LinAlg.rangesOverlap(aPtr: q.dataPtr, aBytes: qB, bPtr: matrix.dataPtr, bBytes: mB)
            || (!LinAlgSolve.isExactSameLayout(matrix, r) && LinAlg.rangesOverlap(aPtr: r.dataPtr, aBytes: rB, bPtr: matrix.dataPtr, bBytes: mB)) { throw .aliasedOutput }
        try LinAlgSolve.checkFiniteMatrix(matrix)
        let m: usize = matrix.rows
        let n: usize = matrix.cols
        for row in 0..m {
            for col in 0..n { r.set(row, col, matrix.at(row, col)) }
            for col in 0..m { q.set(row, col, row == col ? 1.0 : 0.0) }
        }
        var v = Span<f64>(stack: 128)
        for k in 0..n {
            let beta: f64 = LinAlgSolve.householderReflect(r, k: k, m: m, &v)
            LinAlgSolve.applyHouseholderLeft(r, k: k, cStart: k, v, beta: beta)
            for i in (k +% 1)..m { r.set(i, k, 0.0) }
            LinAlgSolve.applyHouseholderRight(q, k: k, v, beta: beta)
        }
    }
    private static fun applyHouseholderVec(qtb: inout Span<f64>, _ v: Span<f64>, k: usize, m: usize, beta: f64)
    spec { effects no_alloc, no_recursion; requires m <= qtb.count && m <= v.count } {
        if beta == 0.0 { return }
        LinAlgSolve.axpySliceSimd2(alpha: -(beta * LinAlgSolve.dotSliceSimd2(v, qtb, start: k, end: m)), v, into: &qtb, start: k, end: m)
    }
    private static fun validateOlsShape(_ design: NdSpan, targetCount: usize, coeffCount: usize) throws(MathError) spec { effects no_alloc, no_recursion } {
        if design.rank != 2 || design.rows < design.cols || design.cols == 0
            || design.rows > 64 || design.cols > 64 || targetCount != design.rows || coeffCount != design.cols { throw .shapeMismatch }
    }
    /// Solves Ordinary Least Squares `min_x || design * x - target ||_2` via Householder QR
    /// (numerically stable — NEVER forms ill-conditioned normal equations `X^T X`!).
    pub static fun ordinaryLeastSquares(design: NdSpan, target: Span<f64>, into coefficients: inout Span<f64>) throws(MathError) spec { effects no_alloc, no_recursion } {
        try LinAlgSolve.validateOlsShape(design, targetCount: target.count, coeffCount: coefficients.count)
        try LinAlgSolve.checkFiniteMatrix(design)
        try LinAlgSolve.checkFiniteSpan(target)
        let m: usize = design.rows
        let n: usize = design.cols
        var rBuf = Span<f64>(stack: 4096)
        let rMat: NdSpan = try NdSpan.matrix(rBuf[0..(m *% n)], rows: m, cols: n)
        var qtb = Span<f64>(stack: 64)
        for row in 0..m { qtb[row] = target[row]
            for col in 0..n { rMat.set(row, col, design.at(row, col)) } }
        let tol: f64 = LinAlgSolve.maxAbsMatrix(rMat) * 1e-13
        if tol == 0.0 { throw .singularMatrix }
        var v = Span<f64>(stack: 64)
        for k in 0..n {
            let beta: f64 = LinAlgSolve.householderReflect(rMat, k: k, m: m, &v)
            LinAlgSolve.applyHouseholderLeft(rMat, k: k, cStart: k, v, beta: beta)
            LinAlgSolve.applyHouseholderVec(&qtb, v, k: k, m: m, beta: beta)
        }
        try LinAlgSolve.backSubstituteUpper(rMat, qtb, n: n, tol: tol, into: &coefficients)
    }
    /// Computes a zero-allocation `SolveReport` measuring `||matrix * solution - rhs||_2` and `||...||_inf`.
    pub static fun residualReport(matrix: NdSpan, solution: Span<f64>, rhs: Span<f64>) -> SolveReport spec { effects no_alloc, no_recursion } {
        if matrix.rank != 2 || matrix.cols != solution.count || matrix.rows != rhs.count {
            return SolveReport(rows: matrix.rows, cols: matrix.cols, residualNorm: 0.0, maxAbsResidual: 0.0, valid: false)
        }
        let unitStride: bool = matrix.stride1 == 1
        var sumSq: f64 = 0.0
        var maxAbs: f64 = 0.0
        for r in 0..matrix.rows {
            var acc: f64 = 0.0
            if unitStride {
                let rowS: Span<f64> = do { try matrix.rowSpan(r) } catch _ { return SolveReport(rows: matrix.rows, cols: matrix.cols, residualNorm: 0.0, maxAbsResidual: 0.0, valid: false) }
                acc = LinAlgSolve.dotSliceSimd2(rowS, solution, start: 0, end: matrix.cols)
            } else { for c in 0..matrix.cols { acc = Math64.fma(matrix.at(r, c), solution[c], acc) } }
            let diff: f64 = acc - rhs[r]
            if !Math64.isFinite(diff) { return SolveReport(rows: matrix.rows, cols: matrix.cols, residualNorm: 0.0, maxAbsResidual: 0.0, valid: false) }
            let ad: f64 = Math64.abs(diff)
            if ad > maxAbs { maxAbs = ad }
            sumSq = Math64.fma(diff, diff, sumSq)
        }
        SolveReport(rows: matrix.rows, cols: matrix.cols, residualNorm: Math64.sqrt(sumSq), maxAbsResidual: maxAbs, valid: true)
    }
}

suite "al.std.math.linalg_solve — LU, Cholesky, Householder QR & Ordinary Least Squares" {
    throws test "LU solveLinearSystem, Cholesky, Householder QR & OLS match exact analytic solutions < 1e-12" {
        var aBuf: Span<f64> = [3.0, 2.0, -1.0, 2.0, -2.0, 4.0, -1.0, 0.5, -1.0]
        let rhs: Span<f64> = [1.0, -2.0, 0.0]
        var sol = Span<f64>(stack: 3)
        let a: NdSpan = try NdSpan.matrix(aBuf, rows: 3, cols: 3)
        try LinAlgSolve.solveLinearSystem(matrix: a, rhs: rhs, into: &sol)
        expect(Math64.abs(sol[0] - 1.0) < 1e-12 && Math64.abs(sol[1] + 2.0) < 1e-12 && Math64.abs(sol[2] + 2.0) < 1e-12)
        var spdBuf: Span<f64> = [4.0, 12.0, -16.0, 12.0, 37.0, -43.0, -16.0, -43.0, 98.0]
        var lBuf = Span<f64>(stack: 9)
        let spd: NdSpan = try NdSpan.matrix(spdBuf, rows: 3, cols: 3)
        let lMat: NdSpan = try NdSpan.matrix(lBuf, rows: 3, cols: 3)
        try LinAlgSolve.choleskyFactor(matrix: spd, into: lMat)
        expect(Math64.abs(lMat.at(0, 0) - 2.0) < 1e-12 && Math64.abs(lMat.at(1, 0) - 6.0) < 1e-12 && Math64.abs(lMat.at(2, 1) - 5.0) < 1e-12 && Math64.abs(lMat.at(2, 2) - 3.0) < 1e-12)
        var xBuf: Span<f64> = [1.0, 0.0, 1.0, 1.0, 1.0, 2.0, 1.0, 3.0]
        let yBuf: Span<f64> = [2.0, 5.0, 8.0, 11.0]
        var beta = Span<f64>(stack: 2)
        try LinAlgSolve.ordinaryLeastSquares(design: try NdSpan.matrix(xBuf, rows: 4, cols: 2), target: yBuf, into: &beta)
        expect(Math64.abs(beta[0] - 2.0) < 1e-12 && Math64.abs(beta[1] - 3.0) < 1e-12)
        var sA = Span<f64>(stack: 121)
        var sL = Span<f64>(stack: 121)
        var sQ = Span<f64>(stack: 121)
        var sR = Span<f64>(stack: 121)
        var sB = Span<f64>(stack: 11)
        var sX = Span<f64>(stack: 11)
        for r in 0..11 { sB[r] = (r +% 1) as f64
            for c in 0..11 { sA[r *% 11 +% c] = r == c ? 20.0 : (1.0 / ((r +% c +% 2) as f64)) } }
        let m11: NdSpan = try NdSpan.matrix(sA, rows: 11, cols: 11)
        let l11: NdSpan = try NdSpan.matrix(sL, rows: 11, cols: 11)
        let q11: NdSpan = try NdSpan.matrix(sQ, rows: 11, cols: 11)
        let r11: NdSpan = try NdSpan.matrix(sR, rows: 11, cols: 11)
        try LinAlgSolve.solveLinearSystem(matrix: m11, rhs: sB, into: &sX)
        let rep: SolveReport = LinAlgSolve.residualReport(matrix: m11, solution: sX, rhs: sB)
        expect(rep.valid && rep.maxAbsResidual < 1e-12)
        try LinAlgSolve.choleskyFactor(matrix: m11, into: l11)
        var ltBuf = Span<f64>(stack: 121)
        let prod11: NdSpan = try NdSpan.matrix(ltBuf, rows: 11, cols: 11)
        try LinAlg.matrixMultiply(left: l11, right: l11.transpose(), into: prod11)
        expect(Math64.abs(prod11.at(0, 0) - m11.at(0, 0)) < 1e-11 && Math64.abs(prod11.at(10, 10) - m11.at(10, 10)) < 1e-11)
        try LinAlgSolve.qrFactor(matrix: m11, into: q11, into: r11)
        try LinAlg.matrixMultiply(left: q11, right: r11, into: prod11)
        expect(Math64.abs(prod11.at(0, 10) - m11.at(0, 10)) < 1e-11 && Math64.abs(prod11.at(10, 0) - m11.at(10, 0)) < 1e-11)
    }
}
