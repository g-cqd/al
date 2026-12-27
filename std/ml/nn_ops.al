/// Verified Hugging Face Transformer neural-network tensor kernels (`proven mod`, zero `unsafe`, zero `libm` drift).
///
/// Provides RMSNorm (Llama/Qwen/Mistral & Gemma `1+w`), LayerNorm (GPT-2/BERT/ViT), fail-closed numerically stable
/// Softmax, SiLU/GELU/SwiGLU/GeGLU activations, SIMD-accelerated dense `f32` and quantized `Q8_0`/`Q4_0` MatVec,
/// residual connections, and bounds-checked token embedding lookup.
///
/// ```al
/// var sm = Span<f32>(stack: 2)
/// sm[0] = 0.0
/// sm[1] = 0.0
/// expect(NnOps.softmaxInPlace(&sm, count: 2) && sm[0] > 0.49 && sm[0] < 0.51)
/// ```
proven mod al.std.ml.nn_ops

use al.std.math.float_math
use al.std.ml.dequant

/// `al` deterministic Transformer math & linear-algebra kernels (`proven`, zero heap).
pub struct NnOps: Sendable {
    private static fun scalePosPow2(_ v: f32, e: u32) -> f32
    spec { effects no_alloc, no_recursion } {
        var r: f32 = v
        if (e & 1) != 0 {
            r = r * 2.0
        }
        if (e & 2) != 0 {
            r = r * 4.0
        }
        if (e & 4) != 0 {
            r = r * 16.0
        }
        if (e & 8) != 0 {
            r = r * 256.0
        }
        if (e & 16) != 0 {
            r = r * 65536.0
        }
        if (e & 32) != 0 {
            r = r * 4294967296.0
        }
        if (e & 64) != 0 {
            r = r * 18446744073709551616.0
        }
        r
    }

    private static fun scaleNegPow2(_ v: f32, ne: u32) -> f32
    spec { effects no_alloc, no_recursion } {
        var r: f32 = v
        if (ne & 1) != 0 {
            r = r * 0.5
        }
        if (ne & 2) != 0 {
            r = r * 0.25
        }
        if (ne & 4) != 0 {
            r = r * 0.0625
        }
        if (ne & 8) != 0 {
            r = r * 0.00390625
        }
        if (ne & 16) != 0 {
            r = r * 0.0000152587890625
        }
        if (ne & 32) != 0 {
            r = r * 0.00000000023283064365386963
        }
        if (ne & 64) != 0 {
            r = r * 0.000000000000000000054210108624275222
        }
        r
    }

    /// O(1) exact binary-squaring `v * 2^exp` (at most 7 multiplies for `|exp| <= 126`, zero serial loop).
    private static fun fastScalePow2(_ v: f32, exp: i32) -> f32
    spec { effects no_alloc, no_recursion } {
        if exp >= 0 {
            return NnOps.scalePosPow2(v, e: (exp > 126 ? 126 : exp) as u32)
        }
        NnOps.scaleNegPow2(v, ne: (exp < -126 ? 126 : (0 - exp)) as u32)
    }

    /// Branchless O(1) `2^k` scaling for `|k| <= 15` (4 ternary `fcsel` ops, zero loops, auto-vectorizable).
    private static fun scaleSmallPow2(_ v: f32, k: i32) -> f32
    spec { effects no_alloc, no_recursion } {
        var r: f32 = v
        if k >= 0 {
            let e = k as u32
            r = (e & 1) != 0 ? (r * 2.0) : r
            r = (e & 2) != 0 ? (r * 4.0) : r
            r = (e & 4) != 0 ? (r * 16.0) : r
            r = (e & 8) != 0 ? (r * 256.0) : r
            return r
        }
        let ne = (0 - k) as u32
        r = (ne & 1) != 0 ? (r * 0.5) : r
        r = (ne & 2) != 0 ? (r * 0.25) : r
        r = (ne & 4) != 0 ? (r * 0.0625) : r
        r = (ne & 8) != 0 ? (r * 0.00390625) : r
        r
    }

    /// Fast branch-minimal `exp(x)` for neural activations (`< 1e-6` relative error, zero `libm` drift).
    pub static fun fastExp(_ value: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if value > 88.0 {
            return 1000000000000000000000000000000000000.0
        }
        if value < -87.0 {
            return 0.0
        }
        let s: f32 = value * 1.44269504
        let k = (s >= 0.0 ? (s + 0.5) : (s - 0.5)) as i32
        let kf = k as f32
        let rem: f32 = (value - kf * 0.693145751953125) - kf * 0.00000142860677
        let high: f32 = 0.041666668 + rem * (0.008333334 + rem * 0.0013888889)
        let poly: f32 = 1.0 + rem * (1.0 + rem * (0.5 + rem * (0.16666667 + rem * high)))
        if k >= -15 && k <= 15 {
            return NnOps.scaleSmallPow2(poly, k: k)
        }
        NnOps.fastScalePow2(poly, exp: k)
    }

    /// Sigmoid Linear Unit `SiLU(x) = x / (1 + exp(-x))` used by Llama, Qwen, Mistral, and SmolLM2 SwiGLU.
    /// Uses branchless `exp(-x) = (P(-x/64))^64` (degree-5 Horner + 6 squarings, `< 2e-6` error on `[-10.5, 10.5]`,
    /// zero integer casts, zero branches -> auto-vectorizes cleanly to NEON `FMLA.4S` + `FMUL.4S` + `FDIV.4S`).
    pub static fun silu(_ x: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let xc: f32 = x > 10.5 ? 10.5 : (x < -10.5 ? -10.5 : x)
        let t: f32 = (0.0 - xc) * 0.015625
        var p: f32 = Math.fma32(t, 0.008333334, 0.041666668)
        p = Math.fma32(t, p, 0.16666667)
        p = Math.fma32(t, p, 0.5)
        p = Math.fma32(t, p, 1.0)
        p = Math.fma32(t, p, 1.0)
        p = p * p
        p = p * p
        p = p * p
        p = p * p
        p = p * p
        p = p * p
        let s: f32 = x / (1.0 + p)
        x > 10.5 ? x : (x < -10.5 ? 0.0 : s)
    }

    /// Hyperbolic tangent `tanh(x)` via `exp`, clamped for large `|x|` so `exp` never overflows.
    pub static fun tanhApprox(_ x: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(x) {
            return 0.0
        }
        if x > 10.0 {
            return 1.0
        }
        if x < -10.0 {
            return -1.0
        }
        let e2: f32 = FloatMath.exp(2.0 * x)
        (e2 - 1.0) / (e2 + 1.0)
    }

    /// Tanh-approximate GELU (`gelu_pytorch_tanh`) used by Gemma, GPT-2, and ViT GeGLU layers.
    pub static fun geluTanh(_ x: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let inner: f32 = 0.79788456 * (x + 0.044715 * x * x * x)
        0.5 * x * (1.0 + NnOps.tanhApprox(inner))
    }

    /// Root-Mean-Square Normalization using 256-bit `Simd8<f32>` (AVX2 `%ymm` / RVV / 2xNEON):
    /// `out[i] = x[i] * rsqrt(mean(x^2) + eps) * (unitOffset ? (1 + w[i]) : w[i])`.
    pub static fun rmsNorm(
        _ x: Span<f32>, _ weight: Span<f32>, count: usize, eps: f32, unitOffset: bool, out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if count == 0 || count > x.count || count > weight.count || count > out.count { return false }
        let denom: f32 = FloatMath.sqrt(dotF32(x, x, count: count) / (count as f32) + eps)
        if denom <= 0.0 || !FloatMath.isFinite(denom) { return false }
        let inv: f32 = 1.0 / denom
        let vInv8: Simd8<f32> = Simd8<f32>.splat(inv)
        let vOne8: Simd8<f32> = Simd8<f32>.splat(unitOffset ? 1.0 : 0.0)
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            let vx: Simd8<f32> = Simd8<f32>.load(x, i)
            let vw: Simd8<f32> = Simd8<f32>.load(weight, i) + vOne8
            (vx * vw * vInv8).store(&out, i)
            i +%= 8
        }
        let addOff: f32 = unitOffset ? 1.0 : 0.0
        while i < count limit 8 {
            out[i] = x[i] * inv * (weight[i] + addOff)
            i +%= 1
        }
        true
    }

    /// Layer Normalization (GPT-2 / BERT / ViT): `out[i] = (x[i] - mean) * rsqrt(var + eps) * gamma[i] + beta[i]`.
    pub static fun layerNorm(
        _ x: Span<f32>,
        _ gamma: Span<f32>,
        _ beta: Span<f32>,
        count: usize,
        eps: f32,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if count == 0 || count > x.count || count > gamma.count || count > beta.count || count > out.count {
            return false
        }
        var sum: f32 = 0.0
        for i in 0..count {
            sum += x[i]
        }
        let mean: f32 = sum / (count as f32)
        var varAcc: f32 = 0.0
        for i in 0..count {
            let d: f32 = x[i] - mean
            varAcc += d * d
        }
        let denom: f32 = FloatMath.sqrt(varAcc / (count as f32) + eps)
        if denom <= 0.0 || !FloatMath.isFinite(denom) {
            return false
        }
        let inv: f32 = 1.0 / denom
        for i in 0..count {
            out[i] = (x[i] - mean) * inv * gamma[i] + beta[i]
        }
        true
    }

    private static fun findMaxFinite(_ values: Span<f32>, count: usize, outMax: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        var found = false
        var best: f32 = negInf
        for i in 0..count {
            let v: f32 = values[i]
            if v == v && v > negInf && (!found || v > best) {
                found = true
                best = v
            }
        }
        outMax[0] = best
        found
    }

    /// Numerically stable in-place Softmax over `values[0..count)`.
    /// Refuses (`false`) empty slices or rows where every entry is `-inf`/`NaN` (never divides by `0`).
    pub static fun softmaxInPlace(values: inout Span<f32>, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if count == 0 || count > values.count {
            return false
        }
        var maxSlot = Span<f32>(stack: 1)
        if !NnOps.findMaxFinite(values, count: count, &maxSlot) {
            return false
        }
        let maxV: f32 = maxSlot[0]
        let negInf: f32 = -1.0 / 0.0
        var sumExp: f32 = 0.0
        for i in 0..count {
            let v: f32 = values[i]
            let e: f32 = (v == v && v > negInf) ? FloatMath.exp(v - maxV) : 0.0
            values[i] = e
            sumExp += e
        }
        if sumExp <= 0.0 || !FloatMath.isFinite(sumExp) {
            return false
        }
        let invSum: f32 = 1.0 / sumExp
        for i in 0..count {
            values[i] = values[i] * invSum
        }
        true
    }

    /// Element-wise SwiGLU activation: `out[i] = SiLU(gate[i]) * up[i]`.
    pub static fun swiglu(_ gate: Span<f32>, _ up: Span<f32>, count: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > gate.count || count > up.count || count > out.count {
            return false
        }
        for i in 0..count {
            out[i] = NnOps.silu(gate[i]) * up[i]
        }
        true
    }

    /// Element-wise GeGLU activation (Gemma): `out[i] = GELU(gate[i]) * up[i]`.
    pub static fun geglu(_ gate: Span<f32>, _ up: Span<f32>, count: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > gate.count || count > up.count || count > out.count {
            return false
        }
        for i in 0..count {
            out[i] = NnOps.geluTanh(gate[i]) * up[i]
        }
        true
    }

    /// Residual connection in place via 256-bit `Simd8<f32>`: `dst[i] += addend[i]` for `0 <= i < count`.
    pub static fun addResidual(dst: inout Span<f32>, _ addend: Span<f32>, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > dst.count || count > addend.count { return false }
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            (Simd8<f32>.load(dst, i) + Simd8<f32>.load(addend, i)).store(&dst, i)
            i +%= 8
        }
        while i < count limit 8 {
            dst[i] = dst[i] + addend[i]
            i +%= 1
        }
        true
    }

    /// Bounds-checked dense `f32` matrix-vector multiply `out[r] = dot(W[rowOff + r*cols .. +cols], x[0..cols])`.
    /// Dispatches each row through multi-target SIMD `dotF32` (`target(scalar|neon|avx2|avx512)`).
    pub static fun matVecF32(
        _ weights: Span<f32>,
        wOffset: usize,
        _ x: Span<f32>,
        rows: usize,
        cols: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if cols > x.count || rows > out.count || rows > 1_048_576 || cols > 1_048_576 {
            return false
        }
        let total: usize = rows *% cols
        if wOffset > weights.count || weights.count -% wOffset < total {
            return false
        }
        for r in 0..rows {
            let rStart: usize = wOffset +% r *% cols
            let rowSlice: Span<f32> = weights[rStart..(rStart +% cols)]
            out[r] = dotF32(rowSlice, x, count: cols)
        }
        true
    }

    /// Quantized `Q8_0` matrix-vector multiply: `rows` rows, each containing `blocksPerRow` `Q8_0` blocks (`34` B/block).
    pub static fun matVecQ8Zero(
        _ weightsQ8: Span<u8>,
        wByteOffset: usize,
        _ x: Span<f32>,
        rows: usize,
        blocksPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let cols: usize = blocksPerRow *% 32
        let rowBytes: usize = blocksPerRow *% 34
        if rows > out.count || cols > x.count || rows > 1_048_576 || blocksPerRow > 32_768 {
            return false
        }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weightsQ8.count || weightsQ8.count -% wByteOffset < totalBytes {
            return false
        }
        for r in 0..rows {
            let rStart: usize = wByteOffset +% r *% rowBytes
            let rowSlice: Span<u8> = weightsQ8[rStart..(rStart +% rowBytes)]
            out[r] = BlockDequant.dotQ8ZeroF32(rowSlice, x, blocks: blocksPerRow)
        }
        true
    }

    /// Quantized `Q4_0` matrix-vector multiply: `rows` rows, each containing `blocksPerRow` `Q4_0` blocks (`18` B/block).
    pub static fun matVecQ4Zero(
        _ weightsQ4: Span<u8>,
        wByteOffset: usize,
        _ x: Span<f32>,
        rows: usize,
        blocksPerRow: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let cols: usize = blocksPerRow *% 32
        let rowBytes: usize = blocksPerRow *% 18
        if rows > out.count || cols > x.count || rows > 1_048_576 || blocksPerRow > 32_768 {
            return false
        }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weightsQ4.count || weightsQ4.count -% wByteOffset < totalBytes {
            return false
        }
        for r in 0..rows {
            let rStart: usize = wByteOffset +% r *% rowBytes
            let rowSlice: Span<u8> = weightsQ4[rStart..(rStart +% rowBytes)]
            out[r] = BlockDequant.dotQ4ZeroF32(rowSlice, x, blocks: blocksPerRow)
        }
        true
    }

    /// Bounds-checked token embedding lookup: copies row `tokenId` of `table[vocabSize, hiddenSize]` into `out`.
    pub static fun embeddingLookupF32(
        _ table: Span<f32>,
        vocabSize: usize,
        hiddenSize: usize,
        tokenId: usize,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if tokenId >= vocabSize || hiddenSize > out.count || vocabSize > 1_048_576 || hiddenSize > 65_536 {
            return false
        }
        let off: usize = tokenId *% hiddenSize
        if off > table.count || table.count -% off < hiddenSize {
            return false
        }
        for i in 0..hiddenSize {
            out[i] = table[off +% i]
        }
        true
    }
}

test "NnOps RMSNorm, LayerNorm, Softmax, SwiGLU, GeGLU, MatVecF32 and embeddingLookupF32" {
    // RMSNorm on [3.0, 4.0] => mean(x^2) = 12.5, sqrt(12.5) ~ 3.535534, weights = [1, 1]
    var x = Span<f32>(stack: 2)
    x[0] = 3.0
    x[1] = 4.0
    var w = Span<f32>(stack: 2)
    w[0] = 1.0
    w[1] = 1.0
    var normOut = Span<f32>(stack: 2)
    expect(NnOps.rmsNorm(x, w, count: 2, eps: 0.0, unitOffset: false, &normOut))
    let rmsSumSq: f32 = normOut[0] * normOut[0] + normOut[1] * normOut[1]
    expect(FloatMath.abs(rmsSumSq - 2.0) < 0.001)

    // Gemma unitOffset RMSNorm with weight=0 behaves identically to weight=1
    var wZero = Span<f32>(stack: 2)
    var gemmaOut = Span<f32>(stack: 2)
    expect(NnOps.rmsNorm(x, wZero, count: 2, eps: 0.0, unitOffset: true, &gemmaOut))
    expect(FloatMath.abs(gemmaOut[0] - normOut[0]) < 0.0001)

    // Softmax sums to 1.0 and refuses all-banned (-inf) rows
    var sm = Span<f32>(stack: 3)
    sm[0] = 1.0
    sm[1] = 2.0
    sm[2] = 3.0
    expect(NnOps.softmaxInPlace(&sm, count: 3))
    expect(FloatMath.abs((sm[0] + sm[1] + sm[2]) - 1.0) < 0.001 && sm[2] > sm[1] && sm[1] > sm[0])
    var banned = Span<f32>(stack: 2)
    banned[0] = -1.0 / 0.0
    banned[1] = -1.0 / 0.0
    expect(!NnOps.softmaxInPlace(&banned, count: 2))

    // SwiGLU & GeGLU
    var gate = Span<f32>(stack: 2)
    var up = Span<f32>(stack: 2)
    var actOut = Span<f32>(stack: 2)
    gate[0] = 0.0
    gate[1] = 2.0
    up[0] = 5.0
    up[1] = 3.0
    expect(NnOps.swiglu(gate, up, count: 2, &actOut))
    expect(FloatMath.abs(actOut[0]) < 0.001 && actOut[1] > 5.0 && actOut[1] < 5.4)
    expect(NnOps.geglu(gate, up, count: 2, &actOut))
    expect(FloatMath.abs(actOut[0]) < 0.001 && actOut[1] > 5.7 && actOut[1] < 6.0)

    // MatVecF32 (2x4 * 4)
    var mat = Span<f32>(stack: 8)
    for i in 0..8 {
        mat[i] = (i +% 1) as f32
    }
    var vec = Span<f32>(stack: 4)
    vec[0] = 1.0
    vec[1] = 1.0
    vec[2] = 1.0
    vec[3] = 1.0
    var mvOut = Span<f32>(stack: 2)
    expect(NnOps.matVecF32(mat, wOffset: 0, vec, rows: 2, cols: 4, &mvOut))
    expect(mvOut[0] == 10.0 && mvOut[1] == 26.0)

    // Embedding lookup
    var embOut = Span<f32>(stack: 4)
    expect(NnOps.embeddingLookupF32(mat, vocabSize: 2, hiddenSize: 4, tokenId: 1, &embOut))
    expect(embOut[0] == 5.0 && embOut[3] == 8.0)
    expect(!NnOps.embeddingLookupF32(mat, vocabSize: 2, hiddenSize: 4, tokenId: 2, &embOut))
}
