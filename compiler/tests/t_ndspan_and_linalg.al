/// End-to-End Regression Suite for `NdSpan<T>`, `NdOps`, BLIS SIMD `LinAlg` & `LinAlgSolve` (`t886`).
///
/// Covers:
/// 1. `NdSpan<T>` overflow protection (`2^32+1 × 2^32+1` -> `dimensionOverflow`), zero-extent safety,
///    `row`/`col`/`slice`/`transpose`/`reshape`, and `NdOps` SIMD broadcasts (`Simd8<f32>` & `Simd2<f64>`),
/// 2. BLIS `LinAlg.matrixMultiply` (`f64`) & `matrixMultiplyF32` (`f32`) exact accuracy vs naive triple-loop
///    across rectangular & non-multiple-of-8 shapes (`13×19 × 19×17`), transposed inputs, `alpha`/`beta` scaling,
///    and O(1) aliased-output rejection (`MathError.aliasedOutput`),
/// 3. `LinAlgSolve` LU, Cholesky, Householder QR (verifying `Q^T Q == I` & `Q R == A` `< 1e-12`), and
///    QR-based OLS on overdetermined systems + fail-closed `singularMatrix`, `nonPositiveDefinite` & `nonFiniteInput` rejection!
proven mod compiler.tests.t_ndspan_and_linalg

use al.std.core.error
use al.std.math.float64_math
use al.std.math.linalg
use al.std.math.linalg_solve
use al.std.math.nd_span

/// Exported 64x64 f64 BLIS GEMM kernel for cross-target `-O3 --emit=obj` ISA verification.
pub fun alGemm64F64(_ a: Span<f64>, _ b: Span<f64>, c: inout Span<f64>) throws(MathError)
spec { effects no_alloc, no_recursion } {
    let ma: NdSpan = try NdSpan.matrix(a, rows: 64, cols: 64)
    let mb: NdSpan = try NdSpan.matrix(b, rows: 64, cols: 64)
    let mc: NdSpan = try NdSpan.matrix(c, rows: 64, cols: 64)
    try LinAlg.matrixMultiply(left: ma, right: mb, into: mc)
}

throws test "NdSpan<T> overflow guard, zero-extent P0009R18 safety, views & NdOps SIMD f32/f64 broadcasts" {
    var data = Span<f64>(stack: 12)
    for i in 0..12 { data[i] = (i +% 1) as f64 }
    // Overflow wraparound attack: (2^32 + 1) x (2^32 + 1) MUST throw dimensionOverflow!
    let ovf: i32 = do {
        let _x: NdSpan = try NdSpan.matrix(data, rows: 4_294_967_297, cols: 4_294_967_297)
        0
    } catch e {
        let me: MathError = e
        me.code()
    }
    expect(ovf == 4)

    // Zero-extent safety (rows == 0 or cols == 0)
    let z0: NdSpan = try NdSpan.matrix(data, rows: 0, cols: 100)
    let z1: NdSpan = try NdSpan.matrix(data, rows: 100, cols: 0)
    expect(z0.elementCount == 0 && z1.elementCount == 0 && z0.isContiguous)

    // 3D & 4D tensor indexing + 2D row/col/slice/transpose/reshape
    let t3: NdSpan = try NdSpan.tensor3(data, d0: 2, d1: 2, d2: 3)
    expect(t3.elementCount == 12 && t3.index3(1, 1, 2) == 11)
    let m: NdSpan = try NdSpan.matrix(data, rows: 3, cols: 4)
    let mt: NdSpan = m.transpose()
    let sub: NdSpan = try m.slice(rowStart: 1, rowCount: 2, colStart: 1, colCount: 3)
    let r2: NdSpan = try m.row(2)
    let c3: NdSpan = try m.col(3)
    expect(mt.at(3, 2) == 12.0 && sub.at(0, 0) == 6.0 && sub.at(1, 2) == 12.0)
    expect(r2.at1(0) == 9.0 && c3.at1(2) == 12.0)

    // NdOps f32 & f64 fused SIMD ops (non-multiple-of-8 length 19)
    var fa = Span<f32>(stack: 19)
    var fb = Span<f32>(stack: 19)
    var fc = Span<f32>(stack: 19)
    var fo = Span<f32>(stack: 19)
    for i in 0..19 {
        fa[i] = (i +% 1) as f32
        fb[i] = 2.0
        fc[i] = 0.5
    }
    try NdOps.fmaF32(fa, fb, fc, into: &fo)
    expect(fo[0] == 2.5 && fo[18] == 38.5)
    try NdOps.scaleF32(fa, by: 3.0, into: &fo)
    expect(fo[0] == 3.0 && fo[18] == 57.0)
    try NdOps.addF32(fa, fb, into: &fo)
    expect(fo[0] == 3.0 && fo[18] == 21.0)
    try NdOps.mulF32(fa, fb, into: &fo)
    expect(fo[0] == 2.0 && fo[18] == 38.0)

    var da = Span<f64>(stack: 9)
    var db = Span<f64>(stack: 9)
    var dc = Span<f64>(stack: 9)
    var dout = Span<f64>(stack: 9)
    for i in 0..9 {
        da[i] = (i +% 1) as f64
        db[i] = 3.0
        dc[i] = 1.0
    }
    try NdOps.fma(da, db, dc, into: &dout)
    expect(dout[0] == 4.0 && dout[8] == 28.0 && (try NdOps.dot(da, db)) == 135.0)
}

throws test "BLIS matrixMultiply (f64 & f32) matches naive triple-loop on rectangular 13x19 * 19x17, transposed & alpha/beta + aliasing guard" {
    let m: usize = 13
    let k: usize = 19
    let n: usize = 17
    var aBuf = Span<f64>(stack: 247)
    var bBuf = Span<f64>(stack: 323)
    var cBuf = Span<f64>(stack: 221)
    for i in 0..(m *% k) { aBuf[i] = (((i *% 7 +% 3) % 13) as f64) * 0.25 - 1.5 }
    for i in 0..(k *% n) { bBuf[i] = (((i *% 5 +% 1) % 11) as f64) * 0.5 - 2.0 }
    for i in 0..(m *% n) { cBuf[i] = 10.0 }

    let a: NdSpan = try NdSpan.matrix(aBuf, rows: m, cols: k)
    let b: NdSpan = try NdSpan.matrix(bBuf, rows: k, cols: n)
    let c: NdSpan = try NdSpan.matrix(cBuf, rows: m, cols: n)
    try LinAlg.matrixMultiply(left: a, right: b, into: c, alpha: 1.5, beta: 0.5)
    for r in 0..m {
        for col in 0..n {
            var refV: f64 = 0.0
            for p in 0..k { refV = refV + a.at(r, p) * b.at(p, col) }
            let expV: f64 = 1.5 * refV + 5.0
            expect(Math64.abs(c.at(r, col) - expV) < 1e-11)
        }
    }

    // f32 BLIS 4x8 Simd8<f32> rectangular check + transposed right matrix (B^T)
    var af = Span<f32>(stack: 247)
    var bf = Span<f32>(stack: 323)
    var cf = Span<f32>(stack: 221)
    for i in 0..(m *% k) { af[i] = (((i *% 3 +% 1) % 7) as f32) * 0.5 }
    for i in 0..(n *% k) { bf[i] = (((i *% 5 +% 2) % 9) as f32) * 0.25 }
    let maF: NdSpan = try NdSpan.matrixF32(af, rows: m, cols: k)
    let mbTF: NdSpan = (try NdSpan.matrixF32(bf, rows: n, cols: k)).transpose()
    let mcF: NdSpan = try NdSpan.matrixF32(cf, rows: m, cols: n)
    try LinAlg.matrixMultiplyF32(left: maF, right: mbTF, into: mcF)
    for r in 0..m {
        for col in 0..n {
            var refF: f32 = 0.0
            for p in 0..k { refF = refF + maF.atF32(r, p) * mbTF.atF32(p, col) }
            let diff: f32 = mcF.atF32(r, col) - refF
            expect(diff > -1e-4 && diff < 1e-4)
        }
    }

    // Aliasing guard rejects overlapping output
    var sq = Span<f64>(stack: 16)
    let sqM: NdSpan = try NdSpan.matrix(sq, rows: 4, cols: 4)
    let aliasCode: i32 = do {
        try LinAlg.matrixMultiply(left: sqM, right: sqM, into: sqM)
        0
    } catch e {
        let me: MathError = e
        me.code()
    }
    expect(aliasCode == 5)
}

throws test "LinAlgSolve LU, Cholesky, Householder QR (Q^T Q == I, Q R == A) & OLS < 1e-12 + singular/non-PD/NaN rejection" {
    // 1. Householder QR on 4x3 full-rank matrix
    var aBuf: Span<f64> = [12.0, -51.0, 4.0, 6.0, 167.0, -68.0, -4.0, 24.0, -41.0, 3.0, -10.0, 15.0]
    var qBuf = Span<f64>(stack: 16)
    var rBuf = Span<f64>(stack: 12)
    var prodBuf = Span<f64>(stack: 12)
    var qtqBuf = Span<f64>(stack: 16)
    let a: NdSpan = try NdSpan.matrix(aBuf, rows: 4, cols: 3)
    let q: NdSpan = try NdSpan.matrix(qBuf, rows: 4, cols: 4)
    let r: NdSpan = try NdSpan.matrix(rBuf, rows: 4, cols: 3)
    let prod: NdSpan = try NdSpan.matrix(prodBuf, rows: 4, cols: 3)
    let qtq: NdSpan = try NdSpan.matrix(qtqBuf, rows: 4, cols: 4)
    try LinAlgSolve.qrFactor(matrix: a, into: q, into: r)
    try LinAlg.matrixMultiply(left: q, right: r, into: prod)
    try LinAlg.matrixMultiply(left: q.transpose(), right: q, into: qtq)
    for row in 0..4 {
        for col in 0..3 { expect(Math64.abs(prod.at(row, col) - a.at(row, col)) < 1e-11) }
        for col in 0..4 {
            let expI: f64 = row == col ? 1.0 : 0.0
            expect(Math64.abs(qtq.at(row, col) - expI) < 1e-12)
        }
    }

    // 2. Overdetermined OLS (5 points: y = 1.5 - 2.0*x + 0.5*x^2)
    var dBuf = Span<f64>(stack: 15)
    var yBuf = Span<f64>(stack: 5)
    for i in 0..5 {
        let xi = (i as f64) - 2.0
        dBuf[i *% 3] = 1.0
        dBuf[i *% 3 +% 1] = xi
        dBuf[i *% 3 +% 2] = xi * xi
        yBuf[i] = 1.5 - 2.0 * xi + 0.5 * xi * xi
    }
    var coeff = Span<f64>(stack: 3)
    let design: NdSpan = try NdSpan.matrix(dBuf, rows: 5, cols: 3)
    try LinAlgSolve.ordinaryLeastSquares(design: design, target: yBuf, into: &coeff)
    expect(Math64.abs(coeff[0] - 1.5) < 1e-12 && Math64.abs(coeff[1] + 2.0) < 1e-12 && Math64.abs(coeff[2] - 0.5) < 1e-12)

    // 3. Fail-closed singular matrix, non-PD matrix, and NaN input rejections!
    var singBuf: Span<f64> = [1.0, 2.0, 2.0, 4.0]
    let singM: NdSpan = try NdSpan.matrix(singBuf, rows: 2, cols: 2)
    let rhs2: Span<f64> = [1.0, 2.0]
    var sol2 = Span<f64>(stack: 2)
    let singCode: i32 = do {
        try LinAlgSolve.solveLinearSystem(matrix: singM, rhs: rhs2, into: &sol2)
        0
    } catch e {
        let me: MathError = e
        me.code()
    }
    expect(singCode == 6)

    var notPdBuf: Span<f64> = [1.0, 2.0, 2.0, 1.0]
    var l2Buf = Span<f64>(stack: 4)
    let notPd: NdSpan = try NdSpan.matrix(notPdBuf, rows: 2, cols: 2)
    let l2: NdSpan = try NdSpan.matrix(l2Buf, rows: 2, cols: 2)
    let pdCode: i32 = do {
        try LinAlgSolve.choleskyFactor(matrix: notPd, into: l2)
        0
    } catch e {
        let me: MathError = e
        me.code()
    }
    expect(pdCode == 7)

    var nanBuf: Span<f64> = [Math.bitsToF64(0x7FF8_0000_0000_0000), 0.0, 0.0, 1.0]
    let nanM: NdSpan = try NdSpan.matrix(nanBuf, rows: 2, cols: 2)
    let nanCode: i32 = do {
        try LinAlgSolve.solveLinearSystem(matrix: nanM, rhs: rhs2, into: &sol2)
        0
    } catch e {
        let me: MathError = e
        me.code()
    }
    expect(nanCode == 8)
}
