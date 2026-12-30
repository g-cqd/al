/// Verified Dense Text & Multimodal Embedding Poolers, Matryoshka Slicing, Cosine Similarity & Top-K Retrieval
/// (`proven mod`, zero `unsafe`, 4-wide NEON SIMD).
///
/// Ported from Basalt's `EmbeddingModel.swift` (BGE / E5 / Nomic / Qwen3-Embedding / Kusupati et al. Matryoshka):
/// - Supports `mean`, `cls`, `lastToken`, and `weightedMean` pooling over `[seqLen, hiddenDim]` hidden states.
/// - Supports optional Matryoshka prefix truncation (`outDim <= hiddenDim`) and exact L2 normalization.
/// - Provides SIMD-accelerated cosine similarity and top-K dense ANN retrieval over a flat corpus matrix.
///
/// ```al
/// var a = Span<f32>(stack: 2)
/// a[0] = 3.0
/// a[1] = 4.0
/// expect(Embeddings.l2NormalizeInPlace(&a, dim: 2) && a[0] > 0.59 && a[1] > 0.79)
/// ```
proven mod al.std.ml.embeddings

use al.std.intrinsics.accel
use al.std.math.float_math
use al.std.ml.dequant

/// Pooling strategy tag matching Hugging Face `sentence-transformers` & Basalt `EmbeddingConfiguration`.
pub enum PoolingMode: u32 {
    /// Average across all `seqLen` token vectors.
    case mean = 0
    /// First token (`[CLS]` at position `0`).
    case cls = 1
    /// Last token (`pos = seqLen - 1`, standard for causal decoder embeddings like Qwen3-Embedding).
    case lastToken = 2
    /// Position-weighted mean (`w_t = (t + 1) / sum(1..seqLen)`, SGPT / weighted-mean pooling).
    case weightedMean = 3
}

/// `al` embedding pooling, Matryoshka L2 normalization, and SIMD Top-K cosine retrieval engine.
pub struct Embeddings: Sendable {
    /// Normalizes `vec[0..dim)` in place to unit L2 norm (`v / max(||v||_2, 1e-12)`) using single-proxy `AlAccel.dotF32` + NEON SIMD.
    pub static fun l2NormalizeInPlace(vec: inout Span<f32>, dim: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if dim == 0 || dim > vec.count { return false }
        let norm: f32 = Math.sqrt32(AlAccel.dotF32(vec, vec, count: dim))
        if norm <= 0.000000000001 || !FloatMath.isFinite(norm) { return false }
        let inv: f32 = 1.0 / norm
        let vInv8: Simd8<f32> = Simd8<f32>.splat(inv)
        var i: usize = 0
        while i +% 8 <= dim limit 131_072 {
            (Simd8<f32>.load(vec, i) * vInv8).store(&vec, i)
            i +%= 8
        }
        if i +% 4 <= dim {
            Simd4<f32>.load(vec, at: i).mul(Simd4<f32>.splat(inv)).store(&vec, at: i)
            i +%= 4
        }
        while i < dim limit 4 {
            vec[i] = vec[i] * inv
            i +%= 1
        }
        true
    }

    private static fun copySlice(_ src: Span<f32>, srcOff: usize, outDim: usize, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion } {
        var d: usize = 0
        while d +% 4 <= outDim limit 65_536 {
            Simd4<f32>.load(src, at: srcOff +% d).store(&out, at: d)
            d +%= 4
        }
        while d < outDim limit 4 {
            out[d] = src[srcOff +% d]
            d +%= 1
        }
    }

    private static fun poolMeanSimd(_ hidden: Span<f32>, seqLen: usize, hiddenDim: usize, outDim: usize, weighted: bool, out: inout Span<f32>)
    spec { effects no_alloc, no_recursion } {
        let vZero = Simd4<f32>.splat(0.0)
        var z: usize = 0
        while z +% 4 <= outDim limit 65_536 {
            vZero.store(&out, at: z)
            z +%= 4
        }
        while z < outDim limit 4 {
            out[z] = 0.0
            z +%= 1
        }
        var totalWeight: f32 = 0.0
        for t in 0..seqLen {
            let w: f32 = weighted ? ((t +% 1) as f32) : 1.0
            totalWeight += w
            let rowOff: usize = t *% hiddenDim
            let vw8: Simd8<f32> = Simd8<f32>.splat(w)
            var d: usize = 0
            while d +% 8 <= outDim limit 32_768 {
                let cur: Simd8<f32> = Simd8<f32>.load(out, d)
                Simd8<f32>.load(hidden, rowOff +% d).fma(vw8, cur).store(&out, d)
                d +%= 8
            }
            if d +% 4 <= outDim {
                let cur4 = Simd4<f32>.load(out, at: d)
                Simd4<f32>.load(hidden, at: rowOff +% d).fma(Simd4<f32>.splat(w), cur4).store(&out, at: d)
                d +%= 4
            }
            while d < outDim limit 4 {
                out[d] = Math.fma32(w, hidden[rowOff +% d], out[d])
                d +%= 1
            }
        }
        let invW: f32 = 1.0 / totalWeight
        let invW8: Simd8<f32> = Simd8<f32>.splat(invW)
        var d: usize = 0
        while d +% 8 <= outDim limit 32_768 {
            (Simd8<f32>.load(out, d) * invW8).store(&out, d)
            d +%= 8
        }
        if d +% 4 <= outDim {
            Simd4<f32>.load(out, at: d).mul(Simd4<f32>.splat(invW)).store(&out, at: d)
            d +%= 4
        }
        while d < outDim limit 4 {
            out[d] = out[d] * invW
            d +%= 1
        }
    }

    /// Pools `[seqLen, hiddenDim]` hidden states into `out[0..outDim)` (`outDim <= hiddenDim` for Matryoshka slicing)
    /// using `mode` (`0=mean`, `1=cls`, `2=lastToken`, `3=weightedMean`) and optionally L2-normalizes the result.
    pub static fun poolAndNormalize(
        _ hidden: Span<f32>,
        seqLen: usize,
        hiddenDim: usize,
        outDim: usize,
        mode: u32,
        normalize: bool,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if seqLen == 0 || hiddenDim == 0 || outDim == 0 || outDim > hiddenDim || outDim > out.count || seqLen *% hiddenDim > hidden.count {
            return false
        }
        if mode == 1 {
            Embeddings.copySlice(hidden, srcOff: 0, outDim: outDim, &out)
        } else if mode == 2 {
            Embeddings.copySlice(hidden, srcOff: (seqLen -% 1) *% hiddenDim, outDim: outDim, &out)
        } else {
            Embeddings.poolMeanSimd(hidden, seqLen: seqLen, hiddenDim: hiddenDim, outDim: outDim, weighted: mode == 3, &out)
        }
        normalize ? Embeddings.l2NormalizeInPlace(&out, dim: outDim) : true
    }

    /// Exact single-pass dual-accumulator NEON `Simd4<f32>` cosine similarity between `a[0..dim)` and `b[0..dim)` (`0.0` if zero/invalid).
    pub static fun cosineSimilarity(_ a: Span<f32>, _ b: Span<f32>, dim: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        if dim == 0 || dim > a.count || dim > b.count {
            return 0.0
        }
        var vAb0 = Simd4<f32>.splat(0.0)
        var vAb1 = vAb0
        var vAa0 = vAb0
        var vAa1 = vAb0
        var vBb0 = vAb0
        var vBb1 = vAb0
        var i: usize = 0
        while i +% 8 <= dim limit 131_072 {
            let va0 = Simd4<f32>.load(a, at: i)
            let vb0 = Simd4<f32>.load(b, at: i)
            let va1 = Simd4<f32>.load(a, at: i +% 4)
            let vb1 = Simd4<f32>.load(b, at: i +% 4)
            vAb0 = va0.fma(vb0, vAb0)
            vAb1 = va1.fma(vb1, vAb1)
            vAa0 = va0.fma(va0, vAa0)
            vAa1 = va1.fma(va1, vAa1)
            vBb0 = vb0.fma(vb0, vBb0)
            vBb1 = vb1.fma(vb1, vBb1)
            i +%= 8
        }
        if i +% 4 <= dim {
            let va = Simd4<f32>.load(a, at: i)
            let vb = Simd4<f32>.load(b, at: i)
            vAb0 = va.fma(vb, vAb0)
            vAa0 = va.fma(va, vAa0)
            vBb0 = vb.fma(vb, vBb0)
            i +%= 4
        }
        var ab: f32 = vAb0.add(vAb1).reduceAdd()
        var aa: f32 = vAa0.add(vAa1).reduceAdd()
        var bb: f32 = vBb0.add(vBb1).reduceAdd()
        while i < dim limit 4 {
            let xa: f32 = a[i]
            let xb: f32 = b[i]
            ab = Math.fma32(xa, xb, ab)
            aa = Math.fma32(xa, xa, aa)
            bb = Math.fma32(xb, xb, bb)
            i +%= 1
        }
        let denom: f32 = Math.sqrt32(aa * bb)
        denom > 0.000000000001 ? (ab / denom) : 0.0
    }

    private static fun insertTopHit(
        docId: u32,
        score: f32,
        topK: usize,
        filled: usize,
        outIds: inout Span<u32>,
        outScores: inout Span<f32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if filled == topK && score <= outScores[topK -% 1] {
            return filled
        }
        var pos: usize = filled
        while pos > 0 limit 64 {
            if outScores[pos -% 1] >= score {
                break
            }
            if pos < topK {
                outIds[pos] = outIds[pos -% 1]
                outScores[pos] = outScores[pos -% 1]
            }
            pos -%= 1
        }
        if pos < topK {
            outIds[pos] = docId
            outScores[pos] = score
        }
        filled < topK ? (filled +% 1) : topK
    }

    private static fun hasTopKBuffers(
        docCount: usize, dim: usize, topK: usize, _ query: Span<f32>, _ corpus: Span<f32>, _ outIds: Span<u32>, _ outScores: Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        docCount > 0 && dim > 0 && topK > 0 && topK <= docCount && topK <= 64
            && dim <= query.count && docCount *% dim <= corpus.count && topK <= outIds.count && topK <= outScores.count
    }

    /// Top-K nearest-neighbor search over `docCount` unit-normalized `dim`-dimensional corpus embeddings in `corpus`.
    /// Writes sorted descending `(outIds[0..topK), outScores[0..topK))` with lowest-ID tie-breaking.
    pub static fun topKNormalized(
        _ query: Span<f32>,
        _ corpus: Span<f32>,
        docCount: usize,
        dim: usize,
        topK: usize,
        outIds: inout Span<u32>,
        outScores: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !Embeddings.hasTopKBuffers(docCount: docCount, dim: dim, topK: topK, query, corpus, outIds, outScores) {
            return false
        }
        var filled: usize = 0
        var thresh: f32 = -1.0 / 0.0
        for d in 0..docCount {
            let off: usize = d *% dim
            let sc: f32 = AlAccel.dotF32(query, corpus[off..(off +% dim)], count: dim)
            if filled < topK || sc > thresh {
                filled = Embeddings.insertTopHit(docId: d as u32, score: sc, topK: topK, filled: filled, &outIds, &outScores)
                if filled == topK {
                    thresh = outScores[topK -% 1]
                }
            }
        }
        true
    }
}

test "Embeddings mean/cls/lastToken/weightedMean pooling, Matryoshka L2 norm & Top-K retrieval" {
    // 3 tokens × 8 dims
    var hidden = Span<f32>(stack: 24)
    for d in 0..8 {
        hidden[d] = 1.0
        hidden[8 +% d] = 2.0
        hidden[16 +% d] = 3.0
    }
    var out = Span<f32>(stack: 8)
    // Mean pooling -> [2, 2, 2, 2] (Matryoshka slice outDim=4), unit L2 norm => each coord = 0.5
    expect(Embeddings.poolAndNormalize(hidden, seqLen: 3, hiddenDim: 8, outDim: 4, mode: 0, normalize: true, &out))
    expect(FloatMath.abs(out[0] - 0.5) < 0.001 && FloatMath.abs(out[3] - 0.5) < 0.001)

    // Last-token unnormalized -> [3, 3, 3, 3]
    expect(Embeddings.poolAndNormalize(hidden, seqLen: 3, hiddenDim: 8, outDim: 4, mode: 2, normalize: false, &out))
    expect(FloatMath.abs(out[0] - 3.0) < 0.001)

    // Weighted-mean (weights 1, 2, 3 -> sum 6): (1*1 + 2*2 + 3*3)/6 = 14/6 = 2.3333
    expect(Embeddings.poolAndNormalize(hidden, seqLen: 3, hiddenDim: 8, outDim: 4, mode: 3, normalize: false, &out))
    expect(FloatMath.abs(out[0] - 2.333333) < 0.001)

    // Top-K retrieval over 4 orthogonal unit vectors in R^4
    var corpus = Span<f32>(stack: 16)
    corpus[0] = 1.0
    corpus[5] = 1.0
    corpus[10] = 1.0
    corpus[15] = 1.0
    var q = Span<f32>(stack: 4)
    q[0] = 0.2
    q[1] = 0.9
    q[2] = 0.6
    q[3] = 0.1
    var ids = Span<u32>(stack: 2)
    var scs = Span<f32>(stack: 2)
    expect(Embeddings.topKNormalized(q, corpus, docCount: 4, dim: 4, topK: 2, &ids, &scs))
    expect(ids[0] == 1 && ids[1] == 2 && FloatMath.abs(scs[0] - 0.9) < 0.001)
}
