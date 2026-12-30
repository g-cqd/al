/// Verified Vision Transformer (ViT / SigLIP / CLIP / Qwen2-VL / Gemma3) Patch & Projector Primitives
/// (`proven mod`, zero `unsafe`, SIMD-accelerated).
///
/// Ported from Basalt's `VisionEncoder.swift`:
/// 1. **2D RGB Patchify (`patchifyRgbHwc`):** extracts `gridH × gridW` non-overlapping `patchSize × patchSize`
///    RGB patches from an HWC image `[H, W, 3]` into flat `[patchCount, 3 * patchSize * patchSize]` vectors.
/// 2. **Patch Embedding Projection (`patchEmbedF32`):** projects flattened patches via SIMD `matVecF32` + bias.
/// 3. **2×2 Spatial Merge / Pixel Shuffle (`spatialMerge2x2`):** Qwen2-VL / Gemma3 4-to-1 spatial token
///    compression concatenating `(2r, 2c), (2r, 2c+1), (2r+1, 2c), (2r+1, 2c+1)` patches into `[G/2 × G/2, 4*D]`.
/// 4. **Bidirectional ViT Self-Attention (`bidirectionalAttentionHead`):** unmasked full-patch multi-head attention.
///
/// ```al
/// var tokens = Span<f32>(stack: 8)
/// for i in 0..8 { tokens[i] = (i +% 1) as f32 }
/// var merged = Span<f32>(stack: 8)
/// expect(VisionPatch.spatialMerge2x2(tokens, gridH: 2, gridW: 2, dim: 2, &merged) && merged[0] == 1.0 && merged[7] == 8.0)
/// ```
proven mod al.std.ml.vision_patch

use al.std.math.float_math
use al.std.ml.dequant
use al.std.ml.nn_ops

/// `al` Vision Transformer patchify, spatial merge, and bidirectional self-attention engine.
pub struct VisionPatch: Sendable {
    /// Extracts `gridH × gridW` non-overlapping patches of size `patchSize × patchSize × 3` from HWC `image[H*W*3]`
    /// into `outPatches[patchCount * patchDim]` (`patchDim = 3 * patchSize * patchSize`).
    pub static fun patchifyRgbHwc(
        _ image: Span<f32>,
        height: usize,
        width: usize,
        patchSize: usize,
        outPatches: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if patchSize == 0 || height == 0 || width == 0 || (height % patchSize) != 0 || (width % patchSize) != 0 {
            return false
        }
        let gridH: usize = height / patchSize
        let gridW: usize = width / patchSize
        let patchDim: usize = 3 *% patchSize *% patchSize
        if height *% width *% 3 > image.count || gridH *% gridW *% patchDim > outPatches.count {
            return false
        }
        var pIdx: usize = 0
        for gy in 0..gridH {
            for gx in 0..gridW {
                let dstBase: usize = pIdx *% patchDim
                var k: usize = 0
                for py in 0..patchSize {
                    let y: usize = gy *% patchSize +% py
                    for px in 0..patchSize {
                        let x: usize = gx *% patchSize +% px
                        let srcOff: usize = (y *% width +% x) *% 3
                        outPatches[dstBase +% k] = image[srcOff]
                        outPatches[dstBase +% k +% 1] = image[srcOff +% 1]
                        outPatches[dstBase +% k +% 2] = image[srcOff +% 2]
                        k +%= 3
                    }
                }
                pIdx +%= 1
            }
        }
        true
    }

    /// Projects `patchCount` flattened patches `[patchCount, patchDim]` to `[patchCount, hiddenDim]` using
    /// `projWeight[hiddenDim, patchDim]` + `projBias[hiddenDim]` and optional learned `posEmbd[patchCount, hiddenDim]`.
    pub static fun patchEmbedF32(
        _ patches: Span<f32>,
        _ projWeight: Span<f32>,
        _ projBias: Span<f32>,
        _ posEmbd: Span<f32>,
        patchCount: usize,
        patchDim: usize,
        hiddenDim: usize,
        outTokens: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if patchCount == 0 || patchDim == 0 || hiddenDim == 0 {
            return false
        }
        if patchCount *% patchDim > patches.count || hiddenDim *% patchDim > projWeight.count || hiddenDim > projBias.count || patchCount *% hiddenDim > outTokens.count {
            return false
        }
        let hasPos: bool = posEmbd.count >= patchCount *% hiddenDim
        for p in 0..patchCount {
            let pOff: usize = p *% patchDim
            let oOff: usize = p *% hiddenDim
            var dstSlice: Span<f32> = outTokens[oOff..(oOff +% hiddenDim)]
            if !NnOps.matVecF32(projWeight, wOffset: 0, patches[pOff..(pOff +% patchDim)], rows: hiddenDim, cols: patchDim, &dstSlice) {
                return false
            }
            var d: usize = 0
            if hasPos {
                while d +% 4 <= hiddenDim limit 32_768 {
                    let vt = Simd4<f32>.load(outTokens, at: oOff +% d)
                    let vb = Simd4<f32>.load(projBias, at: d)
                    let vp = Simd4<f32>.load(posEmbd, at: oOff +% d)
                    vt.add(vb).add(vp).store(&outTokens, at: oOff +% d)
                    d +%= 4
                }
                while d < hiddenDim limit 4 {
                    outTokens[oOff +% d] = outTokens[oOff +% d] + projBias[d] + posEmbd[oOff +% d]
                    d +%= 1
                }
            } else {
                while d +% 4 <= hiddenDim limit 32_768 {
                    let vt = Simd4<f32>.load(outTokens, at: oOff +% d)
                    let vb = Simd4<f32>.load(projBias, at: d)
                    vt.add(vb).store(&outTokens, at: oOff +% d)
                    d +%= 4
                }
                while d < hiddenDim limit 4 {
                    outTokens[oOff +% d] = outTokens[oOff +% d] + projBias[d]
                    d +%= 1
                }
            }
        }
        true
    }

    /// Qwen2-VL / Gemma3 2×2 spatial token merge: packs 2×2 neighborhoods of a `gridH × gridW` token grid
    /// (`gridH, gridW` even, width `dim`) into `(gridH/2)*(gridW/2)` merged tokens of width `4 * dim`.
    pub static fun spatialMerge2x2(
        _ tokens: Span<f32>,
        gridH: usize,
        gridW: usize,
        dim: usize,
        outMerged: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if gridH == 0 || gridW == 0 || dim == 0 || (gridH % 2) != 0 || (gridW % 2) != 0 {
            return false
        }
        if gridH *% gridW *% dim > tokens.count || gridH *% gridW *% dim > outMerged.count {
            return false
        }
        let outH: usize = gridH / 2
        let outW: usize = gridW / 2
        let mergedDim: usize = 4 *% dim
        var mIdx: usize = 0
        for oy in 0..outH {
            for ox in 0..outW {
                let dstBase: usize = mIdx *% mergedDim
                let r0: usize = (oy *% 2 *% gridW +% ox *% 2) *% dim
                let r1: usize = (oy *% 2 *% gridW +% ox *% 2 +% 1) *% dim
                let r2: usize = ((oy *% 2 +% 1) *% gridW +% ox *% 2) *% dim
                let r3: usize = ((oy *% 2 +% 1) *% gridW +% ox *% 2 +% 1) *% dim
                var d: usize = 0
                while d +% 4 <= dim limit 32_768 {
                    Simd4<f32>.load(tokens, at: r0 +% d).store(&outMerged, at: dstBase +% d)
                    Simd4<f32>.load(tokens, at: r1 +% d).store(&outMerged, at: dstBase +% dim +% d)
                    Simd4<f32>.load(tokens, at: r2 +% d).store(&outMerged, at: dstBase +% 2 *% dim +% d)
                    Simd4<f32>.load(tokens, at: r3 +% d).store(&outMerged, at: dstBase +% 3 *% dim +% d)
                    d +%= 4
                }
                while d < dim limit 4 {
                    outMerged[dstBase +% d] = tokens[r0 +% d]
                    outMerged[dstBase +% dim +% d] = tokens[r1 +% d]
                    outMerged[dstBase +% 2 *% dim +% d] = tokens[r2 +% d]
                    outMerged[dstBase +% 3 *% dim +% d] = tokens[r3 +% d]
                    d +%= 1
                }
                mIdx +%= 1
            }
        }
        true
    }

    private static fun hasBidirectionalBuffers(
        seqLen: usize, headDim: usize, _ q: Span<f32>, _ k: Span<f32>, _ v: Span<f32>, _ scores: Span<f32>, _ out: Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let tot: usize = seqLen *% headDim
        seqLen > 0 && headDim > 0 && seqLen <= scores.count && tot <= q.count && tot <= k.count && tot <= v.count && tot <= out.count
    }

    private static fun weightedAccumV(
        out: inout Span<f32>, qOff: usize, _ v: Span<f32>, vOff: usize, headDim: usize, weight: f32
    )
    spec { effects no_alloc, no_recursion } {
        let vw = Simd4<f32>.splat(weight)
        var d: usize = 0
        while d +% 8 <= headDim limit 512 {
            let cur0 = Simd4<f32>.load(out, at: qOff +% d)
            let cur1 = Simd4<f32>.load(out, at: qOff +% d +% 4)
            let vv0 = Simd4<f32>.load(v, at: vOff +% d)
            let vv1 = Simd4<f32>.load(v, at: vOff +% d +% 4)
            vv0.fma(vw, cur0).store(&out, at: qOff +% d)
            vv1.fma(vw, cur1).store(&out, at: qOff +% d +% 4)
            d +%= 8
        }
        if d +% 4 <= headDim {
            let cur = Simd4<f32>.load(out, at: qOff +% d)
            let vv = Simd4<f32>.load(v, at: vOff +% d)
            vv.fma(vw, cur).store(&out, at: qOff +% d)
            d +%= 4
        }
        while d < headDim limit 4 {
            out[qOff +% d] = Math.fma32(weight, v[vOff +% d], out[qOff +% d])
            d +%= 1
        }
    }

    /// Bidirectional (unmasked) ViT self-attention over `seqLen` tokens of head dimension `headDim`.
    /// `q`, `k`, `v`, `out` have shape `[seqLen, headDim]`; `scores` has length `>= seqLen`.
    pub static fun bidirectionalAttentionHead(
        _ q: Span<f32>,
        _ k: Span<f32>,
        _ v: Span<f32>,
        seqLen: usize,
        headDim: usize,
        scores: inout Span<f32>,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !VisionPatch.hasBidirectionalBuffers(seqLen: seqLen, headDim: headDim, q, k, v, scores, out) {
            return false
        }
        let invSqrtD: f32 = 1.0 / Math.sqrt32(headDim as f32)
        let vZero = Simd4<f32>.splat(0.0)
        for qi in 0..seqLen {
            let qOff: usize = qi *% headDim
            let qSlice: Span<f32> = q[qOff..(qOff +% headDim)]
            for ki in 0..seqLen {
                let kOff: usize = ki *% headDim
                scores[ki] = dotF32(qSlice, k[kOff..(kOff +% headDim)], count: headDim) * invSqrtD
            }
            if !NnOps.softmaxInPlace(&scores, count: seqLen) {
                return false
            }
            var d: usize = 0
            while d +% 4 <= headDim limit 1024 {
                vZero.store(&out, at: qOff +% d)
                d +%= 4
            }
            while d < headDim limit 4 {
                out[qOff +% d] = 0.0
                d +%= 1
            }
            for ki in 0..seqLen {
                VisionPatch.weightedAccumV(&out, qOff: qOff, v, vOff: ki *% headDim, headDim: headDim, weight: scores[ki])
            }
        }
        true
    }
}

test "VisionPatch RGB patchify, patchEmbedF32, 2x2 spatialMerge & bidirectional ViT attention" {
    // 4x4 RGB image, patchSize=2 => 2x2=4 patches, each 2*2*3=12 floats
    var img = Span<f32>(stack: 48)
    for i in 0..48 {
        img[i] = (i +% 1) as f32 * 0.1
    }
    var patches = Span<f32>(stack: 48)
    expect(VisionPatch.patchifyRgbHwc(img, height: 4, width: 4, patchSize: 2, &patches))
    // Patch (0,0) pixel (0,0) = img[0..3]; pixel (1,0) = img[12..15] at offset 6
    expect(FloatMath.abs(patches[0] - img[0]) < 0.0001 && FloatMath.abs(patches[6] - img[12]) < 0.0001)

    // Project 4 patches (dim 12) -> hiddenDim 4 + bias + posEmbd
    var projW = Span<f32>(stack: 48)
    for i in 0..48 {
        projW[i] = 0.1
    }
    var projB = Span<f32>(stack: 4)
    var posE = Span<f32>(stack: 16)
    for i in 0..4 {
        projB[i] = 0.5
    }
    var tokens = Span<f32>(stack: 16)
    expect(VisionPatch.patchEmbedF32(patches, projW, projB, posE, patchCount: 4, patchDim: 12, hiddenDim: 4, &tokens))
    expect(tokens[0] > 0.5 && tokens[12] > tokens[0])

    // 2x2 spatial merge: 2x2 grid of dim 4 -> 1 merged token of dim 16
    var merged = Span<f32>(stack: 16)
    expect(VisionPatch.spatialMerge2x2(tokens, gridH: 2, gridW: 2, dim: 4, &merged))
    expect(merged[0] == tokens[0] && merged[12] == tokens[12])

    // Bidirectional ViT attention over 4 tokens of headDim 4
    var scores = Span<f32>(stack: 4)
    var attnOut = Span<f32>(stack: 16)
    expect(VisionPatch.bidirectionalAttentionHead(tokens, tokens, tokens, seqLen: 4, headDim: 4, &scores, &attnOut))
    expect(FloatMath.isFinite(attnOut[0]) && FloatMath.isFinite(attnOut[15]))
}
