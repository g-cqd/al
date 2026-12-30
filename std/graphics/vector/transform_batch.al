/// Single-proxy multi-ISA 4-wide 2D affine, `Mat4 × Vec4`, and point-morph batch transforms
/// (`al.std.graphics.vector.transform_batch`).
///
/// Every public operation dispatches transparently via `@target(neon | avx2 | wasm_simd | scalar)` with zero
/// feature-detection branches exposed to callers (`proven`, `no_alloc`, `no_recursion`, 0 `unsafe`).
proven mod al.std.graphics.vector.transform_batch

use al.std.graphics.vector.svg_math
use al.std.intrinsics.simd
use al.std.math.float_math

/// Hardware-accelerated 4-wide `Simd4<f32>` affine, `Mat4 × Vec4`, and morphing batch transforms.
pub struct TransformBatch: Sendable {
    // MARK: - transformAffine2DBatch (`x' = a*x + c*y + e`, `y' = b*x + d*y + f`)

    private static fun affine2DScalar(
        _ m: SVGMatrix, _ xs: Span<f32>, _ ys: Span<f32>, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires xs.count <= ys.count && xs.count <= outX.count && xs.count <= outY.count && xs.count <= 1_048_576
    } {
        var i: usize = 0
        while i < xs.count limit 1_048_576 {
            let x: f32 = xs[i]
            let y: f32 = ys[i]
            outX[i] = Math.fma32(m.a, x, Math.fma32(m.c, y, m.e))
            outY[i] = Math.fma32(m.b, x, Math.fma32(m.d, y, m.f))
            i +%= 1
        }
    }

    private static fun affine2DSimd4(
        _ m: SVGMatrix, _ xs: Span<f32>, _ ys: Span<f32>, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires xs.count <= ys.count && xs.count <= outX.count && xs.count <= outY.count && xs.count <= 1_048_576
    } {
        let va = Simd4<f32>.splat(m.a)
        let vb = Simd4<f32>.splat(m.b)
        let vc = Simd4<f32>.splat(m.c)
        let vd = Simd4<f32>.splat(m.d)
        let ve = Simd4<f32>.splat(m.e)
        let vf = Simd4<f32>.splat(m.f)
        var i: usize = 0
        while i +% 4 <= xs.count limit 262_144 {
            let vx: Simd4<f32> = Simd4<f32>.load(xs, at: i)
            let vy: Simd4<f32> = Simd4<f32>.load(ys, at: i)
            va.fma(vx, vc.fma(vy, ve)).store(&outX, at: i)
            vb.fma(vx, vd.fma(vy, vf)).store(&outY, at: i)
            i +%= 4
        }
        while i < xs.count limit 4 {
            let x: f32 = xs[i]
            let y: f32 = ys[i]
            outX[i] = Math.fma32(m.a, x, Math.fma32(m.c, y, m.e))
            outY[i] = Math.fma32(m.b, x, Math.fma32(m.d, y, m.f))
            i +%= 1
        }
    }

    /// Transforms planar `(xs, ys)` 2D vertices by `SVGMatrix` `m` (`NEON` 4-wide `FMLA.4S`).
    pub @target(neon) static fun transformAffine2DBatch(
        _ m: SVGMatrix, _ xs: Span<f32>, _ ys: Span<f32>, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion; requires xs.count <= ys.count && xs.count <= outX.count && xs.count <= outY.count && xs.count <= 1_048_576 } {
        TransformBatch.affine2DSimd4(m, xs, ys, &outX, &outY)
    }

    /// Transforms planar `(xs, ys)` 2D vertices by `SVGMatrix` `m` (`AVX2`).
    pub @target(avx2) static fun transformAffine2DBatch(
        _ m: SVGMatrix, _ xs: Span<f32>, _ ys: Span<f32>, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion; requires xs.count <= ys.count && xs.count <= outX.count && xs.count <= outY.count && xs.count <= 1_048_576 } {
        TransformBatch.affine2DSimd4(m, xs, ys, &outX, &outY)
    }

    /// Transforms planar `(xs, ys)` 2D vertices by `SVGMatrix` `m` (`WASM SIMD`).
    pub @target(wasm_simd) static fun transformAffine2DBatch(
        _ m: SVGMatrix, _ xs: Span<f32>, _ ys: Span<f32>, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion; requires xs.count <= ys.count && xs.count <= outX.count && xs.count <= outY.count && xs.count <= 1_048_576 } {
        TransformBatch.affine2DSimd4(m, xs, ys, &outX, &outY)
    }

    /// Portable scalar fallback for `transformAffine2DBatch`.
    pub @target(scalar) static fun transformAffine2DBatch(
        _ m: SVGMatrix, _ xs: Span<f32>, _ ys: Span<f32>, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion; requires xs.count <= ys.count && xs.count <= outX.count && xs.count <= outY.count && xs.count <= 1_048_576 } {
        TransformBatch.affine2DScalar(m, xs, ys, &outX, &outY)
    }

    // MARK: - transformVec4Mat4Batch (column-major `Mat4[16] × Vec4[4*N]`)

    private static fun mat4Vec4Scalar(_ mat: Span<f32>, _ vecs: Span<f32>, out: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires mat.count >= 16 && vecs.count <= out.count && vecs.count <= 4_194_304
    } {
        var i: usize = 0
        while i +% 4 <= vecs.count limit 1_048_576 {
            let x: f32 = vecs[i]
            let y: f32 = vecs[i +% 1]
            let z: f32 = vecs[i +% 2]
            let w: f32 = vecs[i +% 3]
            out[i] = Math.fma32(mat[0], x, Math.fma32(mat[4], y, Math.fma32(mat[8], z, mat[12] * w)))
            out[i +% 1] = Math.fma32(mat[1], x, Math.fma32(mat[5], y, Math.fma32(mat[9], z, mat[13] * w)))
            out[i +% 2] = Math.fma32(mat[2], x, Math.fma32(mat[6], y, Math.fma32(mat[10], z, mat[14] * w)))
            out[i +% 3] = Math.fma32(mat[3], x, Math.fma32(mat[7], y, Math.fma32(mat[11], z, mat[15] * w)))
            i +%= 4
        }
    }

    private static fun mat4Vec4Simd4(_ mat: Span<f32>, _ vecs: Span<f32>, out: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires mat.count >= 16 && vecs.count <= out.count && vecs.count <= 4_194_304
    } {
        let c0: Simd4<f32> = Simd4<f32>.load(mat, at: 0)
        let c1: Simd4<f32> = Simd4<f32>.load(mat, at: 4)
        let c2: Simd4<f32> = Simd4<f32>.load(mat, at: 8)
        let c3: Simd4<f32> = Simd4<f32>.load(mat, at: 12)
        var i: usize = 0
        while i +% 4 <= vecs.count limit 1_048_576 {
            let v: Simd4<f32> = Simd4<f32>.load(vecs, at: i)
            let acc: Simd4<f32> = c0.fma(
                Simd4<f32>.splat(v.lane(0)),
                c1.fma(
                    Simd4<f32>.splat(v.lane(1)),
                    c2.fma(Simd4<f32>.splat(v.lane(2)), c3.mul(Simd4<f32>.splat(v.lane(3))))
                )
            )
            acc.store(&out, at: i)
            i +%= 4
        }
    }

    /// Multiplies a column-major 4×4 matrix (`mat[0..16]`) across packed `Vec4` vectors (`NEON` 4-`FMLA.4S`).
    pub @target(neon) static fun transformVec4Mat4Batch(_ mat: Span<f32>, _ vecs: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires mat.count >= 16 && vecs.count <= out.count && vecs.count <= 4_194_304 } {
        TransformBatch.mat4Vec4Simd4(mat, vecs, &out)
    }

    /// Multiplies a column-major 4×4 matrix across packed `Vec4` vectors (`AVX2`).
    pub @target(avx2) static fun transformVec4Mat4Batch(_ mat: Span<f32>, _ vecs: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires mat.count >= 16 && vecs.count <= out.count && vecs.count <= 4_194_304 } {
        TransformBatch.mat4Vec4Simd4(mat, vecs, &out)
    }

    /// Multiplies a column-major 4×4 matrix across packed `Vec4` vectors (`WASM SIMD`).
    pub @target(wasm_simd) static fun transformVec4Mat4Batch(_ mat: Span<f32>, _ vecs: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires mat.count >= 16 && vecs.count <= out.count && vecs.count <= 4_194_304 } {
        TransformBatch.mat4Vec4Simd4(mat, vecs, &out)
    }

    /// Portable scalar fallback for `transformVec4Mat4Batch`.
    pub @target(scalar) static fun transformVec4Mat4Batch(_ mat: Span<f32>, _ vecs: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires mat.count >= 16 && vecs.count <= out.count && vecs.count <= 4_194_304 } {
        TransformBatch.mat4Vec4Scalar(mat, vecs, &out)
    }

    // MARK: - lerpPointsBatch (overshoot-safe `VectorMorph` point interpolation)

    private static fun lerpPointsScalar(
        _ fromX: Span<f32>, _ fromY: Span<f32>, _ toX: Span<f32>, _ toY: Span<f32>,
        t: f32, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires fromX.count <= fromY.count && fromX.count <= toX.count && fromX.count <= toY.count
        requires fromX.count <= outX.count && fromX.count <= outY.count && fromX.count <= 1_048_576
    } {
        let safeT: f32 = FloatMath.clamp(FloatMath.sanitize(t, fallback: 0.0), lower: -0.5, upper: 1.5)
        let u: f32 = 1.0 - safeT
        var i: usize = 0
        while i < fromX.count limit 1_048_576 {
            outX[i] = Math.fma32(toX[i], safeT, fromX[i] * u)
            outY[i] = Math.fma32(toY[i], safeT, fromY[i] * u)
            i +%= 1
        }
    }

    private static fun lerpPointsSimd4(
        _ fromX: Span<f32>, _ fromY: Span<f32>, _ toX: Span<f32>, _ toY: Span<f32>,
        t: f32, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires fromX.count <= fromY.count && fromX.count <= toX.count && fromX.count <= toY.count
        requires fromX.count <= outX.count && fromX.count <= outY.count && fromX.count <= 1_048_576
    } {
        let safeT: f32 = FloatMath.clamp(FloatMath.sanitize(t, fallback: 0.0), lower: -0.5, upper: 1.5)
        let u: f32 = 1.0 - safeT
        let vt = Simd4<f32>.splat(safeT)
        let vu = Simd4<f32>.splat(u)
        var i: usize = 0
        while i +% 4 <= fromX.count limit 262_144 {
            Simd4<f32>.load(toX, at: i).fma(vt, Simd4<f32>.load(fromX, at: i).mul(vu)).store(&outX, at: i)
            Simd4<f32>.load(toY, at: i).fma(vt, Simd4<f32>.load(fromY, at: i).mul(vu)).store(&outY, at: i)
            i +%= 4
        }
        while i < fromX.count limit 4 {
            outX[i] = Math.fma32(toX[i], safeT, fromX[i] * u)
            outY[i] = Math.fma32(toY[i], safeT, fromY[i] * u)
            i +%= 1
        }
    }

    /// Interpolates planar 2D point arrays `from -> to` by overshoot-safe `t` (`NEON` 4-wide `FMLA.4S`).
    pub @target(neon) static fun lerpPointsBatch(
        _ fromX: Span<f32>, _ fromY: Span<f32>, _ toX: Span<f32>, _ toY: Span<f32>,
        t: f32, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires fromX.count <= fromY.count && fromX.count <= toX.count && fromX.count <= toY.count
        requires fromX.count <= outX.count && fromX.count <= outY.count && fromX.count <= 1_048_576
    } {
        TransformBatch.lerpPointsSimd4(fromX, fromY, toX, toY, t: t, &outX, &outY)
    }

    /// Interpolates planar 2D point arrays (`AVX2`).
    pub @target(avx2) static fun lerpPointsBatch(
        _ fromX: Span<f32>, _ fromY: Span<f32>, _ toX: Span<f32>, _ toY: Span<f32>,
        t: f32, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires fromX.count <= fromY.count && fromX.count <= toX.count && fromX.count <= toY.count
        requires fromX.count <= outX.count && fromX.count <= outY.count && fromX.count <= 1_048_576
    } {
        TransformBatch.lerpPointsSimd4(fromX, fromY, toX, toY, t: t, &outX, &outY)
    }

    /// Interpolates planar 2D point arrays (`WASM SIMD`).
    pub @target(wasm_simd) static fun lerpPointsBatch(
        _ fromX: Span<f32>, _ fromY: Span<f32>, _ toX: Span<f32>, _ toY: Span<f32>,
        t: f32, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires fromX.count <= fromY.count && fromX.count <= toX.count && fromX.count <= toY.count
        requires fromX.count <= outX.count && fromX.count <= outY.count && fromX.count <= 1_048_576
    } {
        TransformBatch.lerpPointsSimd4(fromX, fromY, toX, toY, t: t, &outX, &outY)
    }

    /// Portable scalar fallback for `lerpPointsBatch`.
    pub @target(scalar) static fun lerpPointsBatch(
        _ fromX: Span<f32>, _ fromY: Span<f32>, _ toX: Span<f32>, _ toY: Span<f32>,
        t: f32, outX: inout Span<f32>, outY: inout Span<f32>
    )
    spec {
        effects no_alloc, no_recursion
        requires fromX.count <= fromY.count && fromX.count <= toX.count && fromX.count <= toY.count
        requires fromX.count <= outX.count && fromX.count <= outY.count && fromX.count <= 1_048_576
    } {
        TransformBatch.lerpPointsScalar(fromX, fromY, toX, toY, t: t, &outX, &outY)
    }
}

suite "TransformBatch Multi-ISA Affine2D, Mat4×Vec4 & Morph Parity" {
    test "transformAffine2DBatch, transformVec4Mat4Batch & lerpPointsBatch match scalar across 0, 1, odd tails & NaN" {
        let m = SVGMatrix(a: 0.866, b: 0.5, c: -0.5, d: 0.866, e: 12.5, f: -7.25)
        let sizes: Span<usize> = [0, 1, 3, 4, 5, 17]
        for si in 0..sizes.count {
            let n: usize = sizes[si]
            var xs = Span<f32>(stack: 17)
            var ys = Span<f32>(stack: 17)
            var tx = Span<f32>(stack: 17)
            var ty = Span<f32>(stack: 17)
            var oxS = Span<f32>(stack: 17)
            var oyS = Span<f32>(stack: 17)
            var oxR = Span<f32>(stack: 17)
            var oyR = Span<f32>(stack: 17)
            for i in 0..n {
                xs[i] = ((i as i32) - 8) as f32 * 4.25
                ys[i] = ((i as i32) - 3) as f32 * 2.75
                tx[i] = xs[i] + 10.0
                ty[i] = ys[i] - 5.0
            }
            let sX: Span<f32> = xs[0..n]
            let sY: Span<f32> = ys[0..n]
            let sTX: Span<f32> = tx[0..n]
            let sTY: Span<f32> = ty[0..n]
            var oXS: Span<f32> = oxS[0..n]
            var oYS: Span<f32> = oyS[0..n]
            var oXR: Span<f32> = oxR[0..n]
            var oYR: Span<f32> = oyR[0..n]

            TransformBatch.transformAffine2DBatch(m, sX, sY, &oXS, &oYS)
            TransformBatch.affine2DScalar(m, sX, sY, &oXR, &oYR)
            for i in 0..n {
                expect(FloatMath.abs(oXS[i] - oXR[i]) < 0.000_01)
                expect(FloatMath.abs(oYS[i] - oYR[i]) < 0.000_01)
            }

            TransformBatch.lerpPointsBatch(sX, sY, sTX, sTY, t: 0.4, &oXS, &oYS)
            TransformBatch.lerpPointsScalar(sX, sY, sTX, sTY, t: 0.4, &oXR, &oYR)
            for i in 0..n {
                expect(FloatMath.abs(oXS[i] - oXR[i]) < 0.000_01)
                expect(FloatMath.abs(oYS[i] - oYR[i]) < 0.000_01)
            }

            // NaN progress sanitizes to 0.0
            TransformBatch.lerpPointsBatch(sX, sY, sTX, sTY, t: 0.0 / 0.0, &oXS, &oYS)
            for i in 0..n { expect(FloatMath.abs(oXS[i] - sX[i]) < 0.000_01) }
        }

        // Column-major Mat4 × 5 Vec4s (20 floats)
        let mat: Span<f32> = [
            2.0, 0.0, 0.0, 0.0,
            0.0, 3.0, 0.0, 0.0,
            0.0, 0.0, 4.0, 0.0,
            10.0, -20.0, 30.0, 1.0
        ]
        var vecs = Span<f32>(stack: 20)
        var outS = Span<f32>(stack: 20)
        var outR = Span<f32>(stack: 20)
        for v in 0..5 {
            let k: usize = v *% 4
            vecs[k] = (v as f32) + 1.0
            vecs[k +% 1] = (v as f32) - 2.0
            vecs[k +% 2] = (v as f32) * 0.5
            vecs[k +% 3] = 1.0
        }
        TransformBatch.transformVec4Mat4Batch(mat, vecs, &outS)
        TransformBatch.mat4Vec4Scalar(mat, vecs, &outR)
        for i in 0..20 { expect(FloatMath.abs(outS[i] - outR[i]) < 0.000_01) }
        // Vertex 0 = (1, -2, 0, 1) -> (2*1+10, 3*(-2)-20, 4*0+30, 1) = (12, -26, 30, 1)
        expect(FloatMath.abs(outS[0] - 12.0) < 0.000_01 && FloatMath.abs(outS[1] + 26.0) < 0.000_01 && FloatMath.abs(outS[2] - 30.0) < 0.000_01)
    }
}
