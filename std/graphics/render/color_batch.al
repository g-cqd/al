/// Single-proxy multi-ISA 4-wide RGBA color compositing, premultiplication, blending, and WCAG luminance
/// (`al.std.graphics.render.color_batch`).
///
/// Every public operation dispatches transparently via `@target(neon | avx2 | wasm_simd | scalar)` with zero
/// feature-detection branches exposed to callers (`proven`, `no_alloc`, `no_recursion`, 0 `unsafe`).
proven mod al.std.graphics.render.color_batch

use al.std.intrinsics.simd
use al.std.math.float_math

/// Hardware-accelerated 4-wide floating-point RGBA compositing and color-space batch kernels.
pub struct ColorBatch: Sendable {
    // MARK: - premultiplyRGBA (`[r, g, b, a]` -> `[r*a, g*a, b*a, a]`)

    private static fun premultiplyScalar(_ src: Span<f32>, out: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= out.count && src.count <= 4_194_304
    } {
        var i: usize = 0
        while i +% 4 <= src.count limit 1_048_576 {
            let a: f32 = src[i +% 3]
            out[i] = src[i] * a
            out[i +% 1] = src[i +% 1] * a
            out[i +% 2] = src[i +% 2] * a
            out[i +% 3] = a
            i +%= 4
        }
    }

    private static fun premultiplySimd4(_ src: Span<f32>, out: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= out.count && src.count <= 4_194_304
    } {
        var i: usize = 0
        while i +% 4 <= src.count limit 1_048_576 {
            let px: Simd4<f32> = Simd4<f32>.load(src, at: i)
            let a: f32 = px.lane(3)
            px.mul(Simd4<f32>.make(a, a, a, 1.0)).store(&out, at: i)
            i +%= 4
        }
    }

    /// Premultiplies interleaved RGBA `f32` pixels (`4` floats/pixel, trailing `< 4` floats untouched; `NEON`).
    pub @target(neon) static fun premultiplyRGBA(_ src: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires src.count <= out.count && src.count <= 4_194_304 } {
        ColorBatch.premultiplySimd4(src, &out)
    }

    /// Premultiplies interleaved RGBA `f32` pixels (`AVX2`).
    pub @target(avx2) static fun premultiplyRGBA(_ src: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires src.count <= out.count && src.count <= 4_194_304 } {
        ColorBatch.premultiplySimd4(src, &out)
    }

    /// Premultiplies interleaved RGBA `f32` pixels (`WASM SIMD`).
    pub @target(wasm_simd) static fun premultiplyRGBA(_ src: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires src.count <= out.count && src.count <= 4_194_304 } {
        ColorBatch.premultiplySimd4(src, &out)
    }

    /// Portable scalar fallback for `premultiplyRGBA`.
    pub @target(scalar) static fun premultiplyRGBA(_ src: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires src.count <= out.count && src.count <= 4_194_304 } {
        ColorBatch.premultiplyScalar(src, &out)
    }

    // MARK: - sourceOverPremulRGBA (`dst = src + dst * (1 - src.a)`)

    private static fun sourceOverScalar(_ src: Span<f32>, dst: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= dst.count && src.count <= 4_194_304
    } {
        var i: usize = 0
        while i +% 4 <= src.count limit 1_048_576 {
            let invA: f32 = 1.0 - src[i +% 3]
            dst[i] = Math.fma32(dst[i], invA, src[i])
            dst[i +% 1] = Math.fma32(dst[i +% 1], invA, src[i +% 1])
            dst[i +% 2] = Math.fma32(dst[i +% 2], invA, src[i +% 2])
            dst[i +% 3] = Math.fma32(dst[i +% 3], invA, src[i +% 3])
            i +%= 4
        }
    }

    private static fun sourceOverSimd4(_ src: Span<f32>, dst: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires src.count <= dst.count && src.count <= 4_194_304
    } {
        var i: usize = 0
        while i +% 4 <= src.count limit 1_048_576 {
            let vs: Simd4<f32> = Simd4<f32>.load(src, at: i)
            let vd: Simd4<f32> = Simd4<f32>.load(dst, at: i)
            let vInvA: Simd4<f32> = Simd4<f32>.splat(1.0 - vs.lane(3))
            vd.fma(vInvA, vs).store(&dst, at: i)
            i +%= 4
        }
    }

    /// Porter-Duff premultiplied source-over compositing (`dst = src + dst * (1 - src.a)`, 1 `FMLA.4S`/pixel; `NEON`).
    pub @target(neon) static fun sourceOverPremulRGBA(_ src: Span<f32>, dst: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires src.count <= dst.count && src.count <= 4_194_304 } {
        ColorBatch.sourceOverSimd4(src, &dst)
    }

    /// Porter-Duff premultiplied source-over compositing (`AVX2`).
    pub @target(avx2) static fun sourceOverPremulRGBA(_ src: Span<f32>, dst: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires src.count <= dst.count && src.count <= 4_194_304 } {
        ColorBatch.sourceOverSimd4(src, &dst)
    }

    /// Porter-Duff premultiplied source-over compositing (`WASM SIMD`).
    pub @target(wasm_simd) static fun sourceOverPremulRGBA(_ src: Span<f32>, dst: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires src.count <= dst.count && src.count <= 4_194_304 } {
        ColorBatch.sourceOverSimd4(src, &dst)
    }

    /// Portable scalar fallback for `sourceOverPremulRGBA`.
    pub @target(scalar) static fun sourceOverPremulRGBA(_ src: Span<f32>, dst: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires src.count <= dst.count && src.count <= 4_194_304 } {
        ColorBatch.sourceOverScalar(src, &dst)
    }

    // MARK: - mixBatch (`out[i] = a[i] * (1 - t) + b[i] * t`)

    private static fun mixScalar(_ a: Span<f32>, _ b: Span<f32>, t: f32, out: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires a.count <= b.count && a.count <= out.count && a.count <= 4_194_304
    } {
        let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(t, fallback: 0.0), lower: 0.0, upper: 1.0)
        let inv: f32 = 1.0 - clamped
        var i: usize = 0
        while i < a.count limit 4_194_304 {
            out[i] = Math.fma32(b[i], clamped, a[i] * inv)
            i +%= 1
        }
    }

    private static fun mixSimd4(_ a: Span<f32>, _ b: Span<f32>, t: f32, out: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires a.count <= b.count && a.count <= out.count && a.count <= 4_194_304
    } {
        let clamped: f32 = FloatMath.clamp(FloatMath.sanitize(t, fallback: 0.0), lower: 0.0, upper: 1.0)
        let inv: f32 = 1.0 - clamped
        let vt = Simd4<f32>.splat(clamped)
        let vInv = Simd4<f32>.splat(inv)
        var i: usize = 0
        while i +% 8 <= a.count limit 524_288 {
            Simd4<f32>.load(b, at: i).fma(vt, Simd4<f32>.load(a, at: i).mul(vInv)).store(&out, at: i)
            Simd4<f32>.load(b, at: i +% 4).fma(vt, Simd4<f32>.load(a, at: i +% 4).mul(vInv)).store(&out, at: i +% 4)
            i +%= 8
        }
        while i +% 4 <= a.count limit 2 {
            Simd4<f32>.load(b, at: i).fma(vt, Simd4<f32>.load(a, at: i).mul(vInv)).store(&out, at: i)
            i +%= 4
        }
        while i < a.count limit 4 {
            out[i] = Math.fma32(b[i], clamped, a[i] * inv)
            i +%= 1
        }
    }

    /// Linearly blends float channel buffers `a` and `b` by clamped `t` in `[0, 1]` (`NEON` 8-wide `FMLA.4S`).
    pub @target(neon) static fun mixBatch(_ a: Span<f32>, _ b: Span<f32>, t: f32, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires a.count <= b.count && a.count <= out.count && a.count <= 4_194_304 } {
        ColorBatch.mixSimd4(a, b, t: t, &out)
    }

    /// Linearly blends float channel buffers `a` and `b` (`AVX2`).
    pub @target(avx2) static fun mixBatch(_ a: Span<f32>, _ b: Span<f32>, t: f32, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires a.count <= b.count && a.count <= out.count && a.count <= 4_194_304 } {
        ColorBatch.mixSimd4(a, b, t: t, &out)
    }

    /// Linearly blends float channel buffers `a` and `b` (`WASM SIMD`).
    pub @target(wasm_simd) static fun mixBatch(_ a: Span<f32>, _ b: Span<f32>, t: f32, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires a.count <= b.count && a.count <= out.count && a.count <= 4_194_304 } {
        ColorBatch.mixSimd4(a, b, t: t, &out)
    }

    /// Portable scalar fallback for `mixBatch`.
    pub @target(scalar) static fun mixBatch(_ a: Span<f32>, _ b: Span<f32>, t: f32, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires a.count <= b.count && a.count <= out.count && a.count <= 4_194_304 } {
        ColorBatch.mixScalar(a, b, t: t, &out)
    }

    // MARK: - linearRGBToLumaBatch (WCAG 2.1 `0.2126*r + 0.7152*g + 0.0722*b`)

    private static fun lumaScalar(_ r: Span<f32>, _ g: Span<f32>, _ b: Span<f32>, out: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires r.count <= g.count && r.count <= b.count && r.count <= out.count && r.count <= 1_048_576
    } {
        var i: usize = 0
        while i < r.count limit 1_048_576 {
            out[i] = Math.fma32(r[i], 0.2126, Math.fma32(g[i], 0.7152, b[i] * 0.0722))
            i +%= 1
        }
    }

    private static fun lumaSimd4(_ r: Span<f32>, _ g: Span<f32>, _ b: Span<f32>, out: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires r.count <= g.count && r.count <= b.count && r.count <= out.count && r.count <= 1_048_576
    } {
        let vKr = Simd4<f32>.splat(0.2126)
        let vKg = Simd4<f32>.splat(0.7152)
        let vKb = Simd4<f32>.splat(0.0722)
        var i: usize = 0
        while i +% 4 <= r.count limit 262_144 {
            let vr: Simd4<f32> = Simd4<f32>.load(r, at: i)
            let vg: Simd4<f32> = Simd4<f32>.load(g, at: i)
            let vb: Simd4<f32> = Simd4<f32>.load(b, at: i)
            vr.fma(vKr, vg.fma(vKg, vb.mul(vKb))).store(&out, at: i)
            i +%= 4
        }
        while i < r.count limit 4 {
            out[i] = Math.fma32(r[i], 0.2126, Math.fma32(g[i], 0.7152, b[i] * 0.0722))
            i +%= 1
        }
    }

    /// Computes WCAG 2.1 linear-light relative luminance across planar RGB buffers (`NEON` 4-wide `FMLA.4S`).
    pub @target(neon) static fun linearRGBToLumaBatch(_ r: Span<f32>, _ g: Span<f32>, _ b: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires r.count <= g.count && r.count <= b.count && r.count <= out.count && r.count <= 1_048_576 } {
        ColorBatch.lumaSimd4(r, g, b, &out)
    }

    /// Computes WCAG 2.1 linear-light relative luminance across planar RGB buffers (`AVX2`).
    pub @target(avx2) static fun linearRGBToLumaBatch(_ r: Span<f32>, _ g: Span<f32>, _ b: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires r.count <= g.count && r.count <= b.count && r.count <= out.count && r.count <= 1_048_576 } {
        ColorBatch.lumaSimd4(r, g, b, &out)
    }

    /// Computes WCAG 2.1 linear-light relative luminance across planar RGB buffers (`WASM SIMD`).
    pub @target(wasm_simd) static fun linearRGBToLumaBatch(_ r: Span<f32>, _ g: Span<f32>, _ b: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires r.count <= g.count && r.count <= b.count && r.count <= out.count && r.count <= 1_048_576 } {
        ColorBatch.lumaSimd4(r, g, b, &out)
    }

    /// Portable scalar fallback for `linearRGBToLumaBatch`.
    pub @target(scalar) static fun linearRGBToLumaBatch(_ r: Span<f32>, _ g: Span<f32>, _ b: Span<f32>, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion; requires r.count <= g.count && r.count <= b.count && r.count <= out.count && r.count <= 1_048_576 } {
        ColorBatch.lumaScalar(r, g, b, &out)
    }
}

suite "ColorBatch Multi-ISA RGBA Compositing & Luminance Parity" {
    test "premultiplyRGBA, sourceOverPremulRGBA, mixBatch, and linearRGBToLumaBatch match scalar across 0, 1, odd tails & NaN" {
        let sizes: Span<usize> = [0, 1, 3, 4, 5, 17]
        for si in 0..sizes.count {
            let n: usize = sizes[si]
            var a = Span<f32>(stack: 17)
            var b = Span<f32>(stack: 17)
            var c = Span<f32>(stack: 17)
            var oSimd = Span<f32>(stack: 17)
            var oRef = Span<f32>(stack: 17)
            for i in 0..n {
                a[i] = ((i *% 7 +% 1) % 11) as f32 * 0.09
                b[i] = ((i *% 5 +% 3) % 11) as f32 * 0.08
                c[i] = ((i *% 3 +% 2) % 11) as f32 * 0.07
            }
            let sA: Span<f32> = a[0..n]
            let sB: Span<f32> = b[0..n]
            let sC: Span<f32> = c[0..n]
            var vS: Span<f32> = oSimd[0..n]
            var vR: Span<f32> = oRef[0..n]

            ColorBatch.mixBatch(sA, sB, t: 0.35, &vS)
            ColorBatch.mixScalar(sA, sB, t: 0.35, &vR)
            for i in 0..n { expect(FloatMath.abs(vS[i] - vR[i]) < 0.000_001) }

            // NaN t sanitizes cleanly to 0.0 (returns a)
            ColorBatch.mixBatch(sA, sB, t: 0.0 / 0.0, &vS)
            for i in 0..n { expect(FloatMath.abs(vS[i] - sA[i]) < 0.000_001) }

            ColorBatch.linearRGBToLumaBatch(sA, sB, sC, &vS)
            ColorBatch.lumaScalar(sA, sB, sC, &vR)
            for i in 0..n { expect(FloatMath.abs(vS[i] - vR[i]) < 0.000_001) }
        }

        // Interleaved RGBA premultiply + source-over on 5 pixels (20 floats)
        var src = Span<f32>(stack: 20)
        var dstSimd = Span<f32>(stack: 20)
        var dstRef = Span<f32>(stack: 20)
        var preSimd = Span<f32>(stack: 20)
        var preRef = Span<f32>(stack: 20)
        for p in 0..5 {
            let k: usize = p *% 4
            src[k] = 0.8
            src[k +% 1] = 0.4
            src[k +% 2] = 0.2
            src[k +% 3] = (p as f32) * 0.25
            dstSimd[k] = 0.1
            dstSimd[k +% 1] = 0.5
            dstSimd[k +% 2] = 0.7
            dstSimd[k +% 3] = 1.0
            dstRef[k] = 0.1
            dstRef[k +% 1] = 0.5
            dstRef[k +% 2] = 0.7
            dstRef[k +% 3] = 1.0
        }
        ColorBatch.premultiplyRGBA(src, &preSimd)
        ColorBatch.premultiplyScalar(src, &preRef)
        for i in 0..20 { expect(FloatMath.abs(preSimd[i] - preRef[i]) < 0.000_001) }

        ColorBatch.sourceOverPremulRGBA(preSimd, &dstSimd)
        ColorBatch.sourceOverScalar(preRef, &dstRef)
        for i in 0..20 { expect(FloatMath.abs(dstSimd[i] - dstRef[i]) < 0.000_001) }
        // Pixel 0 (alpha=0) preserves dst; Pixel 4 (alpha=1) overwrites with src
        expect(FloatMath.abs(dstSimd[0] - 0.1) < 0.000_001 && FloatMath.abs(dstSimd[16] - 0.8) < 0.000_001)
    }
}
