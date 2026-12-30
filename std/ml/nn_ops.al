/// Verified Hugging Face Transformer neural-network tensor kernels (`proven mod`, zero `unsafe`, zero `libm` drift).
///
/// Provides ARM64 NEON `Simd4<f32>`-accelerated RMSNorm (Llama/Qwen/Mistral & Gemma `1+w`), LayerNorm
/// (GPT-2/BERT/ViT), fail-closed numerically stable Softmax, Cody-Waite 1-ULP `exp`, SiLU/GELU/SwiGLU/GeGLU
/// activations, SIMD-accelerated dense `f32` and quantized `Q8_0`/`Q4_0` MatVec, residual connections,
/// and bounds-checked token embedding lookup.
///
/// ```al
/// var sm = Span<f32>(stack: 2)
/// sm[0] = 0.0
/// sm[1] = 0.0
/// expect(NnOps.softmaxInPlace(&sm, count: 2) && sm[0] > 0.49 && sm[0] < 0.51)
/// ```
proven mod al.std.ml.nn_ops

use al.std.intrinsics.accel
use al.std.math.float_math
use al.std.ml.dequant

/// `al` deterministic Transformer math & linear-algebra kernels (`proven`, zero heap, NEON `Simd4<f32>`).
pub struct NnOps: Sendable {
    /// Exact Cody-Waite 1-ULP `exp(x)` using `Math.fma32` + O(1) IEEE-754 `Math.bitsToF32` `2^k` scaling
    /// (`< 1e-6` relative error across `[-87, 88]`, zero `libm` drift, zero branching loops).
    pub static fun fastExp(_ value: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(value) {
            return 0.0
        }
        if value > 88.0 {
            return 1000000000000000000000000000000000000.0
        }
        if value < -87.0 {
            return 0.0
        }
        let s: f32 = value * 1.44269504
        let k = (s >= 0.0 ? (s + 0.5) : (s - 0.5)) as i32
        let kf = k as f32
        let r0: f32 = Math.fma32(kf, -0.693145751953125, value)
        let rem: f32 = Math.fma32(kf, -0.00000142860677, r0)
        var poly: f32 = Math.fma32(rem, 0.00019841270, 0.0013888889)
        poly = Math.fma32(rem, poly, 0.008333334)
        poly = Math.fma32(rem, poly, 0.041666668)
        poly = Math.fma32(rem, poly, 0.16666667)
        poly = Math.fma32(rem, poly, 0.5)
        poly = Math.fma32(rem, poly, 1.0)
        poly = Math.fma32(rem, poly, 1.0)
        let kc: i32 = k > 127 ? 127 : (k < -126 ? -126 : k)
        poly * Math.bitsToF32(((kc +% 127) as u32) << 23)
    }

    /// Sigmoid Linear Unit `SiLU(x) = x / (1 + exp(-x))` used by Llama, Qwen, Mistral, and SmolLM2 SwiGLU.
    /// Uses exact Cody-Waite `exp(-x)` (`< 1e-6` relative error) with clean saturation outside `[-16, 16]`.
    pub static fun silu(_ x: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if !FloatMath.isFinite(x) {
            return 0.0
        }
        if x > 16.0 {
            return x
        }
        if x < -16.0 {
            return 0.0
        }
        x / (1.0 + NnOps.fastExp(0.0 - x))
    }

    /// Hyperbolic tangent `tanh(x)` via `fastExp`, clamped for large `|x|` so `exp` never overflows.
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
        let e2: f32 = NnOps.fastExp(2.0 * x)
        (e2 - 1.0) / (e2 + 1.0)
    }

    /// Tanh-approximate GELU (`gelu_pytorch_tanh`) used by Gemma, GPT-2, and ViT GeGLU layers.
    pub static fun geluTanh(_ x: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let inner: f32 = 0.79788456 * Math.fma32(0.044715 * x * x, x, x)
        0.5 * x * (1.0 + NnOps.tanhApprox(inner))
    }

    /// 4-wide NEON `Simd4<f32>.fma` (`FMLA.4S`) sum-of-squares with dual accumulators to hide FMA latency.
    private static fun sumSquaresSimd4(_ x: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        var a0 = Simd4<f32>.splat(0.0)
        var a1 = Simd4<f32>.splat(0.0)
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            let v0 = Simd4<f32>.load(x, at: i)
            let v1 = Simd4<f32>.load(x, at: i +% 4)
            a0 = v0.fma(v0, a0)
            a1 = v1.fma(v1, a1)
            i +%= 8
        }
        var acc: Simd4<f32> = a0.add(a1)
        if i +% 4 <= count {
            let v = Simd4<f32>.load(x, at: i)
            acc = v.fma(v, acc)
            i +%= 4
        }
        var total: f32 = acc.reduceAdd()
        while i < count limit 4 {
            let xv: f32 = x[i]
            total = Math.fma32(xv, xv, total)
            i +%= 1
        }
        total
    }

    /// Root-Mean-Square Normalization using 4-wide NEON `Simd4<f32>.fma` (`FMLA.4S`) + `Simd4<f32>.mul` (`FMUL.4S`):
    /// `out[i] = x[i] * rsqrt(mean(x^2) + eps) * (unitOffset ? (1 + w[i]) : w[i])`.
    pub static fun rmsNorm(
        _ x: Span<f32>, _ weight: Span<f32>, count: usize, eps: f32, unitOffset: bool, out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if count == 0 || count > x.count || count > weight.count || count > out.count { return false }
        let ss: f32 = NnOps.sumSquaresSimd4(x, count: count)
        let denom: f32 = FloatMath.sqrt(ss / (count as f32) + eps)
        if denom <= 0.0 || !FloatMath.isFinite(denom) { return false }
        let inv: f32 = 1.0 / denom
        let vInv = Simd4<f32>.splat(inv)
        let addOff: f32 = unitOffset ? 1.0 : 0.0
        let vOff = Simd4<f32>.splat(addOff)
        var i: usize = 0
        while i +% 4 <= count limit 262_144 {
            let vx = Simd4<f32>.load(x, at: i)
            let vw = Simd4<f32>.load(weight, at: i).add(vOff)
            vx.mul(vInv).mul(vw).store(&out, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            out[i] = x[i] * inv * (weight[i] + addOff)
            i +%= 1
        }
        true
    }

    /// Layer Normalization (GPT-2 / BERT / ViT) using 4-wide NEON `Simd4<f32>` (`FADD.4S`, `FMLA.4S`, `FMUL.4S`):
    /// `out[i] = (x[i] - mean) * rsqrt(var + eps) * gamma[i] + beta[i]`.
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
        var vSum = Simd4<f32>.splat(0.0)
        var i: usize = 0
        while i +% 4 <= count limit 262_144 {
            vSum = vSum.add(Simd4<f32>.load(x, at: i))
            i +%= 4
        }
        var sum: f32 = vSum.reduceAdd()
        while i < count limit 4 {
            sum += x[i]
            i +%= 1
        }
        let mean: f32 = sum / (count as f32)
        let vMean = Simd4<f32>.splat(mean)
        var vVar = Simd4<f32>.splat(0.0)
        i = 0
        while i +% 4 <= count limit 262_144 {
            let vd = Simd4<f32>.load(x, at: i).sub(vMean)
            vVar = vd.fma(vd, vVar)
            i +%= 4
        }
        var varAcc: f32 = vVar.reduceAdd()
        while i < count limit 4 {
            let d: f32 = x[i] - mean
            varAcc = Math.fma32(d, d, varAcc)
            i +%= 1
        }
        let denom: f32 = FloatMath.sqrt(varAcc / (count as f32) + eps)
        if denom <= 0.0 || !FloatMath.isFinite(denom) {
            return false
        }
        let inv: f32 = 1.0 / denom
        let vInv = Simd4<f32>.splat(inv)
        i = 0
        while i +% 4 <= count limit 262_144 {
            let vn = Simd4<f32>.load(x, at: i).sub(vMean).mul(vInv)
            let vg = Simd4<f32>.load(gamma, at: i)
            let vb = Simd4<f32>.load(beta, at: i)
            vn.fma(vg, vb).store(&out, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            out[i] = Math.fma32((x[i] - mean) * inv, gamma[i], beta[i])
            i +%= 1
        }
        true
    }

    /// 4-wide NEON `Simd4<f32>.max` (`FMAXNM.4S`) scan finding the maximum finite non-`-inf` value.
    private static fun findMaxFinite(_ values: Span<f32>, count: usize, outMax: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        var vMax = Simd4<f32>.splat(negInf)
        var i: usize = 0
        while i +% 4 <= count limit 262_144 {
            vMax = vMax.max(Simd4<f32>.load(values, at: i))
            i +%= 4
        }
        let l0: f32 = vMax.lane(0)
        let l1: f32 = vMax.lane(1)
        let l2: f32 = vMax.lane(2)
        let l3: f32 = vMax.lane(3)
        let t01: f32 = l1 > l0 ? l1 : l0
        let t23: f32 = l3 > l2 ? l3 : l2
        var best: f32 = t23 > t01 ? t23 : t01
        while i < count limit 4 {
            let v: f32 = values[i]
            if v == v && v > best {
                best = v
            }
            i +%= 1
        }
        outMax[0] = best
        best == best && best > negInf
    }

    /// Numerically stable in-place Softmax over `values[0..count)` using 4-wide NEON `FMAXNM.4S` max,
    /// exact Cody-Waite `fastExp`, and 4-wide NEON `FMUL.4S` normalization.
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
            let e: f32 = (v == v && v > negInf) ? NnOps.fastExp(v - maxV) : 0.0
            values[i] = e
            sumExp += e
        }
        if sumExp <= 0.0 || !FloatMath.isFinite(sumExp) {
            return false
        }
        let invSum: f32 = 1.0 / sumExp
        let vInv = Simd4<f32>.splat(invSum)
        var i: usize = 0
        while i +% 4 <= count limit 262_144 {
            Simd4<f32>.load(values, at: i).mul(vInv).store(&values, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            values[i] = values[i] * invSum
            i +%= 1
        }
        true
    }

    /// Element-wise SwiGLU activation: `out[i] = SiLU(gate[i]) * up[i]` with 4-wide NEON `FMUL.4S` gating.
    pub static fun swiglu(_ gate: Span<f32>, _ up: Span<f32>, count: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > gate.count || count > up.count || count > out.count {
            return false
        }
        var tmp = Span<f32>(stack: 4)
        var i: usize = 0
        while i +% 4 <= count limit 262_144 {
            tmp[0] = NnOps.silu(gate[i])
            tmp[1] = NnOps.silu(gate[i +% 1])
            tmp[2] = NnOps.silu(gate[i +% 2])
            tmp[3] = NnOps.silu(gate[i +% 3])
            let vs = Simd4<f32>.load(tmp, at: 0)
            let vu = Simd4<f32>.load(up, at: i)
            vs.mul(vu).store(&out, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            out[i] = NnOps.silu(gate[i]) * up[i]
            i +%= 1
        }
        true
    }

    /// Element-wise GeGLU activation (Gemma): `out[i] = GELU(gate[i]) * up[i]` with 4-wide NEON `FMUL.4S` gating.
    pub static fun geglu(_ gate: Span<f32>, _ up: Span<f32>, count: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > gate.count || count > up.count || count > out.count {
            return false
        }
        var tmp = Span<f32>(stack: 4)
        var i: usize = 0
        while i +% 4 <= count limit 262_144 {
            tmp[0] = NnOps.geluTanh(gate[i])
            tmp[1] = NnOps.geluTanh(gate[i +% 1])
            tmp[2] = NnOps.geluTanh(gate[i +% 2])
            tmp[3] = NnOps.geluTanh(gate[i +% 3])
            let vg = Simd4<f32>.load(tmp, at: 0)
            let vu = Simd4<f32>.load(up, at: i)
            vg.mul(vu).store(&out, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            out[i] = NnOps.geluTanh(gate[i]) * up[i]
            i +%= 1
        }
        true
    }

    /// Single-proxy hardware-accelerated `f32` dot product delegating to `AlAccel.dotF32` (dual-accumulator `FMLA.4S`).
    pub static fun dot(_ a: Span<f32>, _ b: Span<f32>, count: usize) -> f32
    spec { effects no_alloc, no_recursion; requires count <= a.count && count <= b.count } {
        AlAccel.dotF32(a, b, count: count)
    }

    /// Vectorized `Simd4<f32>.fma` (`FMLA.4S`) AXPY: `dst[i] = alpha * x[i] + dst[i]` (dual-unrolled, zero alloc).
    pub static fun axpy(alpha: f32, _ x: Span<f32>, dst: inout Span<f32>, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > x.count || count > dst.count { return false }
        let vA = Simd4<f32>.splat(alpha)
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            vA.fma(Simd4<f32>.load(x, at: i), Simd4<f32>.load(dst, at: i)).store(&dst, at: i)
            vA.fma(Simd4<f32>.load(x, at: i +% 4), Simd4<f32>.load(dst, at: i +% 4)).store(&dst, at: i +% 4)
            i +%= 8
        }
        while i +% 4 <= count limit 2 {
            vA.fma(Simd4<f32>.load(x, at: i), Simd4<f32>.load(dst, at: i)).store(&dst, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            dst[i] = Math.fma32(alpha, x[i], dst[i])
            i +%= 1
        }
        true
    }

    /// Residual connection in place via 8-wide dual-unrolled NEON `Simd4<f32>.add` (`FADD.4S`): `dst[i] += addend[i]`.
    pub static fun addResidual(dst: inout Span<f32>, _ addend: Span<f32>, count: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > dst.count || count > addend.count { return false }
        var i: usize = 0
        while i +% 8 <= count limit 131_072 {
            Simd4<f32>.load(dst, at: i).add(Simd4<f32>.load(addend, at: i)).store(&dst, at: i)
            Simd4<f32>.load(dst, at: i +% 4).add(Simd4<f32>.load(addend, at: i +% 4)).store(&dst, at: i +% 4)
            i +%= 8
        }
        while i +% 4 <= count limit 2 {
            Simd4<f32>.load(dst, at: i).add(Simd4<f32>.load(addend, at: i)).store(&dst, at: i)
            i +%= 4
        }
        while i < count limit 4 {
            dst[i] = dst[i] + addend[i]
            i +%= 1
        }
        true
    }

    /// Bounds-checked dense `f32` matrix-vector multiply `out[r] = dot(W[rowOff + r*cols .. +cols], x[0..cols])`.
    /// Dispatches each row through single-proxy `AlAccel.dotF32` (`@target(neon|avx2|wasm_simd|scalar)`).
    pub static fun matVecF32(_ weights: Span<f32>, wOffset: usize, _ x: Span<f32>, rows: usize, cols: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if cols > x.count || rows > out.count || rows > 1_048_576 || cols > 1_048_576 { return false }
        let total: usize = rows *% cols
        if wOffset > weights.count || weights.count -% wOffset < total { return false }
        for r in 0..rows {
            let rStart: usize = wOffset +% r *% cols
            out[r] = AlAccel.dotF32(weights[rStart..(rStart +% cols)], x, count: cols)
        }
        true
    }

    /// Quantized `Q8_0` matrix-vector multiply: `rows` rows, each containing `blocksPerRow` `Q8_0` blocks (`34` B/block).
    pub static fun matVecQ8Zero(_ weightsQ8: Span<u8>, wByteOffset: usize, _ x: Span<f32>, rows: usize, blocksPerRow: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        let cols: usize = blocksPerRow *% 32
        let rowBytes: usize = blocksPerRow *% 34
        if rows > out.count || cols > x.count || rows > 1_048_576 || blocksPerRow > 32_768 { return false }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weightsQ8.count || weightsQ8.count -% wByteOffset < totalBytes { return false }
        for r in 0..rows {
            let rStart: usize = wByteOffset +% r *% rowBytes
            out[r] = BlockDequant.dotQ8ZeroF32(weightsQ8[rStart..(rStart +% rowBytes)], x, blocks: blocksPerRow)
        }
        true
    }

    /// Quantized `Q4_0` matrix-vector multiply: `rows` rows, each containing `blocksPerRow` `Q4_0` blocks (`18` B/block).
    pub static fun matVecQ4Zero(_ weightsQ4: Span<u8>, wByteOffset: usize, _ x: Span<f32>, rows: usize, blocksPerRow: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        let cols: usize = blocksPerRow *% 32
        let rowBytes: usize = blocksPerRow *% 18
        if rows > out.count || cols > x.count || rows > 1_048_576 || blocksPerRow > 32_768 { return false }
        let totalBytes: usize = rows *% rowBytes
        if wByteOffset > weightsQ4.count || weightsQ4.count -% wByteOffset < totalBytes { return false }
        for r in 0..rows {
            let rStart: usize = wByteOffset +% r *% rowBytes
            out[r] = BlockDequant.dotQ4ZeroF32(weightsQ4[rStart..(rStart +% rowBytes)], x, blocks: blocksPerRow)
        }
        true
    }

    /// Bounds-checked token embedding lookup: copies row `tokenId` of `table[vocabSize, hiddenSize]` into `out`.
    pub static fun embeddingLookupF32(_ table: Span<f32>, vocabSize: usize, hiddenSize: usize, tokenId: usize, out: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        if tokenId >= vocabSize || hiddenSize > out.count || vocabSize > 1_048_576 || hiddenSize > 65_536 { return false }
        let off: usize = tokenId *% hiddenSize
        if off > table.count || table.count -% off < hiddenSize { return false }
        var i: usize = 0
        while i +% 4 <= hiddenSize limit 16_384 {
            Simd4<f32>.load(table, at: off +% i).store(&out, at: i)
            i +%= 4
        }
        while i < hiddenSize limit 4 {
            out[i] = table[off +% i]
            i +%= 1
        }
        true
    }
}

test "NnOps NEON Simd4 RMSNorm, LayerNorm, Softmax, SwiGLU, GeGLU, addResidual, MatVecF32 & embeddingLookupF32" {
    var x10 = Span<f32>(stack: 10)
    var w10 = Span<f32>(stack: 10)
    var o10 = Span<f32>(stack: 10)
    for i in 0..10 { x10[i] = ((i +% 1) as f32) * 0.5
        w10[i] = 1.0 }
    expect(NnOps.rmsNorm(x10, w10, count: 10, eps: 0.0, unitOffset: false, &o10))
    var normSq: f32 = 0.0
    for i in 0..10 { normSq += o10[i] * o10[i] }
    expect(FloatMath.abs(normSq - 10.0) < 0.001)
    var wZero = Span<f32>(stack: 10)
    var gemmaOut = Span<f32>(stack: 10)
    expect(NnOps.rmsNorm(x10, wZero, count: 10, eps: 0.0, unitOffset: true, &gemmaOut))
    expect(FloatMath.abs(gemmaOut[0] - o10[0]) < 0.00001 && FloatMath.abs(gemmaOut[9] - o10[9]) < 0.00001)
    var gamma = Span<f32>(stack: 10)
    var beta = Span<f32>(stack: 10)
    var lnOut = Span<f32>(stack: 10)
    for i in 0..10 { gamma[i] = 1.0
        beta[i] = 0.0 }
    expect(NnOps.layerNorm(x10, gamma, beta, count: 10, eps: 0.00001, &lnOut))
    var lnMean: f32 = 0.0
    var lnVar: f32 = 0.0
    for i in 0..10 { lnMean += lnOut[i]
        lnVar += lnOut[i] * lnOut[i] }
    expect(FloatMath.abs(lnMean) < 0.001 && FloatMath.abs(lnVar / 10.0 - 1.0) < 0.001)

    var sm = Span<f32>(stack: 9)
    for i in 0..9 { sm[i] = (i as f32) * 0.5 }
    expect(NnOps.softmaxInPlace(&sm, count: 9))
    var smSum: f32 = 0.0
    for i in 0..9 { smSum += sm[i] }
    expect(FloatMath.abs(smSum - 1.0) < 0.0001 && sm[8] > sm[7] && sm[1] > sm[0])
    var banned = Span<f32>(stack: 4)
    for i in 0..4 { banned[i] = -1.0 / 0.0 }
    expect(!NnOps.softmaxInPlace(&banned, count: 4))
    var gate = Span<f32>(stack: 6)
    var up = Span<f32>(stack: 6)
    var actOut = Span<f32>(stack: 6)
    for i in 0..6 { gate[i] = (i as f32) * 0.5
        up[i] = 3.0 }
    expect(NnOps.swiglu(gate, up, count: 6, &actOut) && FloatMath.abs(actOut[0]) < 0.0001 && actOut[4] > 5.2 && actOut[4] < 5.4)
    expect(NnOps.geglu(gate, up, count: 6, &actOut) && FloatMath.abs(actOut[0]) < 0.0001 && actOut[4] > 5.8 && actOut[4] < 6.0)
    expect(NnOps.addResidual(&actOut, up, count: 6) && FloatMath.abs(actOut[0] - 3.0) < 0.0001)
    var mat = Span<f32>(stack: 8)
    for i in 0..8 { mat[i] = (i +% 1) as f32 }
    var vec = Span<f32>(stack: 4)
    for i in 0..4 { vec[i] = 1.0 }
    var mvOut = Span<f32>(stack: 2)
    expect(NnOps.matVecF32(mat, wOffset: 0, vec, rows: 2, cols: 4, &mvOut) && mvOut[0] == 10.0 && mvOut[1] == 26.0)
    var embOut = Span<f32>(stack: 4)
    expect(NnOps.embeddingLookupF32(mat, vocabSize: 2, hiddenSize: 4, tokenId: 1, &embOut) && embOut[0] == 5.0 && embOut[3] == 8.0)
    expect(!NnOps.embeddingLookupF32(mat, vocabSize: 2, hiddenSize: 4, tokenId: 2, &embOut))
}
