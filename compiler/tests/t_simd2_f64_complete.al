/// End-to-End Verification for Complete `Simd2<f64>` (`NUM-0` / `BSOTA-41` / `t882`):
/// `load`, `store`, `fma`, `sqrt`, `min`, `max`, `reduceAdd` + `SIMDOperations.{dot2F64, axpy2F64}`.
///
/// Exported kernels `alSimd2F64FmaKernel` & `alSimd2F64DotKernel` also enable cross-target object
/// disassembly verification (`fmla.2d` on ARM64, `vfmadd*pd` on x86-64 AVX2, `vfmacc.vv` on RVV,
/// and `wasm32` SIMD lowering).
proven mod compiler.tests.t_simd2_f64_complete

use al.std.math.simd

/// Exported 2-lane double-precision FMA micro-kernel for native ISA verification (`fmla.2d` / `vfmadd*pd` / `vfmacc.vv`).
pub fun alSimd2F64FmaKernel(_ a: Span<f64>, _ b: Span<f64>, c: inout Span<f64>)
spec {
    effects no_alloc, no_recursion
    requires a.count >= 2 && b.count >= 2 && c.count >= 2
} {
    let va: Simd2<f64> = Simd2<f64>.load(a, at: 0)
    let vb: Simd2<f64> = Simd2<f64>.load(b, at: 0)
    let vc: Simd2<f64> = Simd2<f64>.load(c, at: 0)
    va.fma(vb, vc).store(&c, at: 0)
}

/// Exported `Simd2<f64>` FMA dot-product kernel (`dot2F64`) with counted loop + scalar tail.
pub fun alSimd2F64DotKernel(_ a: Span<f64>, _ b: Span<f64>) -> f64
spec {
    effects no_alloc, no_recursion
    requires a.count <= b.count && a.count <= 1_000_000_000
} {
    SIMDOperations.dot2F64(a, b)
}

test "Simd2<f64> executes load, store, fma, sqrt, min, max, reduceAdd with IEEE-754 single rounding" {
    var aBuf = Span<f64>(stack: 4)
    var bBuf = Span<f64>(stack: 4)
    var cBuf = Span<f64>(stack: 4)
    var out = Span<f64>(stack: 4)
    aBuf[0] = 4.0
    aBuf[1] = 9.0
    aBuf[2] = 16.0
    aBuf[3] = 25.0
    bBuf[0] = 2.5
    bBuf[1] = 3.0
    bBuf[2] = 10.0
    bBuf[3] = 1.0
    cBuf[0] = 0.5
    cBuf[1] = -1.5
    cBuf[2] = 2.0
    cBuf[3] = 3.0

    let va: Simd2<f64> = Simd2<f64>.load(aBuf, at: 0)
    let vb: Simd2<f64> = Simd2<f64>.load(bBuf, at: 0)
    let vc: Simd2<f64> = Simd2<f64>.load(cBuf, at: 0)

    // FMA: [4.0*2.5 + 0.5, 9.0*3.0 - 1.5] = [10.5, 25.5] -> reduceAdd = 36.0
    let fmaV: Simd2<f64> = va.fma(vb, vc)
    fmaV.store(&out, at: 0)
    expect(out[0] == 10.5 && out[1] == 25.5 && fmaV.reduceAdd() == 36.0)

    // sqrt, min, max on offset 2 ([16.0, 25.0] vs [10.0, 1.0])
    let vaHi: Simd2<f64> = Simd2<f64>.load(aBuf, at: 2)
    let vbHi: Simd2<f64> = Simd2<f64>.load(bBuf, at: 2)
    let sqV: Simd2<f64> = vaHi.sqrt()
    let mnV: Simd2<f64> = vaHi.min(vbHi)
    let mxV: Simd2<f64> = vaHi.max(vbHi)
    sqV.store(&out, at: 2)
    expect(out[2] == 4.0 && out[3] == 5.0 && sqV.reduceAdd() == 9.0)
    expect(mnV.lane(0) == 10.0 && mnV.lane(1) == 1.0 && mxV.lane(0) == 16.0 && mxV.lane(1) == 25.0)

    // IEEE-754 single-rounding FMA proof: (1 + 2^-27) * (1 - 2^-27) - 1 == -2^-54 (non-zero ONLY with true hardware FMA!)
    let eps: f64 = 1.0 / 134_217_728.0
    let p: Simd2<f64> = Simd2<f64>.splat(1.0 + eps)
    let q: Simd2<f64> = Simd2<f64>.splat(1.0 - eps)
    let m1: Simd2<f64> = Simd2<f64>.splat(-1.0)
    let exact: Simd2<f64> = p.fma(q, m1)
    expect(exact[0] == -(eps * eps) && exact[0] != 0.0 && exact[1] == -(eps * eps))

    // Exported kernel + dot2F64 + axpy2F64 end-to-end
    alSimd2F64FmaKernel(aBuf, bBuf, &cBuf)
    expect(cBuf[0] == 10.5 && cBuf[1] == 25.5)
    var x = Span<f64>(stack: 9)
    var y = Span<f64>(stack: 9)
    var expDot: f64 = 0.0
    for i in 0..9 {
        let fx = (i +% 1) as f64
        let fy = (9 -% i) as f64
        x[i] = fx
        y[i] = fy
        expDot = expDot + fx * fy
    }
    expect(alSimd2F64DotKernel(x, y) == expDot)
    SIMDOperations.axpy2F64(alpha: 2.0, x, &y)
    expect(y[0] == 11.0 && y[4] == 15.0 && y[8] == 19.0)
}
