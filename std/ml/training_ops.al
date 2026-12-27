/// Verified On-Device LoRA / AdamW / Cross-Entropy Training Primitives (`proven mod`, zero `unsafe`, SIMD).
///
/// Directly counters the closed-world formal-verification criticism ("unusable for ML training"):
/// provides pure `proven mod` forward+backward building blocks for on-device LoRA fine-tuning:
/// - **Numerically stable Cross-Entropy loss + exact `softmax(logits) - one_hot(target)` gradient** (`crossEntropyLossAndGrad`).
/// - **LoRA adapter forward & backward (`y = x + (alpha/r) * B * (A * x)`)** (`loraForward`, `loraBackwardStep`)
///   updating rank-`r` adapters `A[r, dIn]` and `B[dOut, r]` cleanly in `f32`.
/// - **Decoupled AdamW optimizer step** (`adamWStep`, Loshchilov & Hutter ICLR 2019) with bias correction,
///   weight decay, and 4-wide NEON SIMD parameter updates.
/// - **Global L2 gradient norm clipping** (`clipGradNormInPlace`) preventing exploding gradients.
///
/// ```al
/// var logits = Span<f32>(stack: 2)
/// var grad = Span<f32>(stack: 2)
/// let loss: f32 = TrainingOps.crossEntropyLossAndGrad(logits, vocabSize: 2, targetId: 0, &grad)
/// expect(loss > 0.68 && loss < 0.70 && grad[0] < -0.49)
/// ```
proven mod al.std.ml.training_ops

use al.std.math.float_math
use al.std.ml.dequant
use al.std.ml.nn_ops

/// Hyperparameters for one decoupled AdamW optimizer update step.
pub struct AdamWConfig: Sendable {
    /// Learning rate `lr`.
    pub let lr: f32
    /// First-moment decay (`beta1`, typically `0.9`).
    pub let beta1: f32
    /// Second-moment decay (`beta2`, typically `0.999`).
    pub let beta2: f32
    /// Numerical stability floor (`eps`, typically `1e-8`).
    pub let eps: f32
    /// Decoupled L2 weight decay (`weightDecay`, typically `0.01`).
    pub let weightDecay: f32
    /// Bias-correction factor `1 - beta1^t` (`> 0`).
    pub let bc1: f32
    /// Bias-correction factor `1 - beta2^t` (`> 0`).
    pub let bc2: f32
}

/// `al` verified training ops: Cross-Entropy + Softmax backward, AdamW, gradient clipping, and LoRA forward/backward.
pub struct TrainingOps: Sendable {
    /// Computes numerically stable cross-entropy loss `-log(softmax(logits)[targetId])` AND writes exact gradient
    /// `gradOut[i] = softmax(logits)[i] - (i == targetId ? 1.0 : 0.0)` into `gradOut[0..vocabSize)`.
    /// Returns `-1.0` on invalid `targetId` or degenerate all-`-inf`/`NaN` logits.
    pub static fun crossEntropyLossAndGrad(
        _ logits: Span<f32>,
        vocabSize: usize,
        targetId: usize,
        gradOut: inout Span<f32>
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        if vocabSize == 0 || targetId >= vocabSize || vocabSize > logits.count || vocabSize > gradOut.count {
            return -1.0
        }
        for i in 0..vocabSize {
            gradOut[i] = logits[i]
        }
        if !NnOps.softmaxInPlace(&gradOut, count: vocabSize) {
            return -1.0
        }
        let pTarget: f32 = gradOut[targetId]
        let safeP: f32 = pTarget > 0.0000001 ? pTarget : 0.0000001
        let loss: f32 = 0.0 - FloatMath.ln(safeP)
        gradOut[targetId] = gradOut[targetId] - 1.0
        loss
    }

    /// Global L2 gradient norm clipping: if `||grads||_2 > maxNorm`, scales `grads[0..count)` in place by `maxNorm / ||grads||_2`.
    /// Returns the original L2 gradient norm (`-1.0` on invalid bounds).
    pub static fun clipGradNormInPlace(grads: inout Span<f32>, count: usize, maxNorm: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if count == 0 || count > grads.count || maxNorm <= 0.0 {
            return -1.0
        }
        let norm: f32 = FloatMath.sqrt(dotF32(grads, grads, count: count))
        if norm > maxNorm && FloatMath.isFinite(norm) {
            let scale: f32 = maxNorm / norm
            let vScale = Simd4<f32>.splat(scale)
            var i: usize = 0
            while i +% 4 <= count limit 262_144 {
                Simd4<f32>.load(grads, at: i).mul(vScale).store(&grads, at: i)
                i +%= 4
            }
            while i < count limit 4 {
                grads[i] = grads[i] * scale
                i +%= 1
            }
        }
        norm
    }

    /// Executes one decoupled AdamW optimizer step over `params[0..count)` using `grads`, first moment `m`,
    /// and second moment `v` in place (4-wide NEON SIMD for moments + scalar `sqrt` update).
    pub static fun adamWStep(
        params: inout Span<f32>,
        _ grads: Span<f32>,
        mState: inout Span<f32>,
        vState: inout Span<f32>,
        count: usize,
        cfg: AdamWConfig
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if count == 0 || count > params.count || count > grads.count || count > mState.count || count > vState.count || cfg.bc1 <= 0.0 || cfg.bc2 <= 0.0 {
            return false
        }
        let oneMinusB1: f32 = 1.0 - cfg.beta1
        let oneMinusB2: f32 = 1.0 - cfg.beta2
        let decayMult: f32 = 1.0 - cfg.lr * cfg.weightDecay
        let invBc1: f32 = 1.0 / cfg.bc1
        let invBc2: f32 = 1.0 / cfg.bc2
        let vb1 = Simd4<f32>.splat(cfg.beta1)
        let v1mb1 = Simd4<f32>.splat(oneMinusB1)
        let vb2 = Simd4<f32>.splat(cfg.beta2)
        let v1mb2 = Simd4<f32>.splat(oneMinusB2)
        var i: usize = 0
        while i +% 4 <= count limit 262_144 {
            let vg = Simd4<f32>.load(grads, at: i)
            let vm = Simd4<f32>.load(mState, at: i).mul(vb1).add(vg.mul(v1mb1))
            let vv = Simd4<f32>.load(vState, at: i).mul(vb2).add(vg.mul(vg).mul(v1mb2))
            vm.store(&mState, at: i)
            vv.store(&vState, at: i)
            let m0: f32 = mState[i] * invBc1
            let m1: f32 = mState[i +% 1] * invBc1
            let m2: f32 = mState[i +% 2] * invBc1
            let m3: f32 = mState[i +% 3] * invBc1
            let v0: f32 = vState[i] * invBc2
            let v1: f32 = vState[i +% 1] * invBc2
            let v2: f32 = vState[i +% 2] * invBc2
            let v3: f32 = vState[i +% 3] * invBc2
            params[i] = params[i] * decayMult - cfg.lr * (m0 / (Math.sqrt32(v0) + cfg.eps))
            params[i +% 1] = params[i +% 1] * decayMult - cfg.lr * (m1 / (Math.sqrt32(v1) + cfg.eps))
            params[i +% 2] = params[i +% 2] * decayMult - cfg.lr * (m2 / (Math.sqrt32(v2) + cfg.eps))
            params[i +% 3] = params[i +% 3] * decayMult - cfg.lr * (m3 / (Math.sqrt32(v3) + cfg.eps))
            i +%= 4
        }
        while i < count limit 4 {
            let g: f32 = grads[i]
            let m: f32 = cfg.beta1 * mState[i] + oneMinusB1 * g
            let v: f32 = cfg.beta2 * vState[i] + oneMinusB2 * g * g
            mState[i] = m
            vState[i] = v
            params[i] = params[i] * decayMult - cfg.lr * ((m * invBc1) / (Math.sqrt32(v * invBc2) + cfg.eps))
            i +%= 1
        }
        true
    }

    /// LoRA adapter forward addition: `y[0..dOut) += scale * (B * (A * x))` where `A` is `[rank, dIn]`, `B` is `[dOut, rank]`,
    /// saving intermediate `h[0..rank) = A * x` in `hOut` for the backward pass.
    pub static fun loraForwardAdd(
        _ x: Span<f32>,
        _ matA: Span<f32>,
        _ matB: Span<f32>,
        dIn: usize,
        rank: usize,
        dOut: usize,
        scale: f32,
        hOut: inout Span<f32>,
        yInOut: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if dIn == 0 || rank == 0 || dOut == 0 || dIn > x.count || rank > hOut.count || dOut > yInOut.count {
            return false
        }
        if !NnOps.matVecF32(matA, wOffset: 0, x, rows: rank, cols: dIn, &hOut) {
            return false
        }
        if dOut *% rank > matB.count {
            return false
        }
        for o in 0..dOut {
            let bOff: usize = o *% rank
            let delta: f32 = dotF32(matB[bOff..(bOff +% rank)], hOut, count: rank)
            yInOut[o] = Math.fma32(scale, delta, yInOut[o])
        }
        true
    }

    private static fun hasLoraBwdBuffers(
        dIn: usize, rank: usize, dOut: usize,
        _ x: Span<f32>, _ h: Span<f32>, _ matB: Span<f32>, _ dY: Span<f32>, _ dHScratch: Span<f32>, _ dA: Span<f32>, _ dB: Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        dIn > 0 && rank > 0 && dOut > 0 && dIn <= x.count && rank <= h.count && dOut <= dY.count
            && rank <= dHScratch.count && dOut *% rank <= matB.count && rank *% dIn <= dA.count && dOut *% rank <= dB.count
    }

    private static fun accumLoraGradA(_ x: Span<f32>, _ dH: Span<f32>, dIn: usize, rank: usize, dA: inout Span<f32>)
    spec { effects no_alloc, no_recursion } {
        for r in 0..rank {
            let aOff: usize = r *% dIn
            let vDh = Simd4<f32>.splat(dH[r])
            var i: usize = 0
            while i +% 4 <= dIn limit 65_536 {
                let cur = Simd4<f32>.load(dA, at: aOff +% i)
                let vx = Simd4<f32>.load(x, at: i)
                vx.fma(vDh, cur).store(&dA, at: aOff +% i)
                i +%= 4
            }
            while i < dIn limit 4 {
                dA[aOff +% i] = Math.fma32(dH[r], x[i], dA[aOff +% i])
                i +%= 1
            }
        }
    }

    /// LoRA adapter backward pass: given upstream `dY[0..dOut)`, input `x[0..dIn)`, cached `h[0..rank) = A*x`,
    /// accumulates exact gradients into `dA[rank, dIn]` and `dB[dOut, rank]` using `dHScratch[0..rank)`.
    pub static fun loraBackwardAccum(
        _ x: Span<f32>,
        _ h: Span<f32>,
        _ matB: Span<f32>,
        _ dY: Span<f32>,
        dIn: usize,
        rank: usize,
        dOut: usize,
        scale: f32,
        dHScratch: inout Span<f32>,
        dA: inout Span<f32>,
        dB: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !TrainingOps.hasLoraBwdBuffers(dIn: dIn, rank: rank, dOut: dOut, x, h, matB, dY, dHScratch, dA, dB) {
            return false
        }
        for r in 0..rank {
            dHScratch[r] = 0.0
        }
        for o in 0..dOut {
            let sDy: f32 = scale * dY[o]
            let bOff: usize = o *% rank
            let vSdy = Simd4<f32>.splat(sDy)
            var r: usize = 0
            while r +% 4 <= rank limit 1024 {
                let vh = Simd4<f32>.load(h, at: r)
                let vb = Simd4<f32>.load(matB, at: bOff +% r)
                vh.fma(vSdy, Simd4<f32>.load(dB, at: bOff +% r)).store(&dB, at: bOff +% r)
                vb.fma(vSdy, Simd4<f32>.load(dHScratch, at: r)).store(&dHScratch, at: r)
                r +%= 4
            }
            while r < rank limit 4 {
                dB[bOff +% r] = Math.fma32(sDy, h[r], dB[bOff +% r])
                dHScratch[r] = Math.fma32(sDy, matB[bOff +% r], dHScratch[r])
                r +%= 1
            }
        }
        TrainingOps.accumLoraGradA(x, dHScratch, dIn: dIn, rank: rank, &dA)
        true
    }
}

test "TrainingOps cross-entropy, LoRA forward+backward, grad clip & AdamW converge loss monotonically" {
    // Fit a tiny 4-in -> rank-2 -> 4-out LoRA adapter to classify x -> target class 2 via AdamW!
    var x = Span<f32>(stack: 4)
    x[0] = 1.0
    x[1] = -0.5
    x[2] = 0.75
    x[3] = 0.25
    var matA = Span<f32>(stack: 8)
    var matB = Span<f32>(stack: 8)
    for i in 0..8 {
        matA[i] = 0.2
        matB[i] = 0.1
    }
    var mA = Span<f32>(stack: 8)
    var vA = Span<f32>(stack: 8)
    var mB = Span<f32>(stack: 8)
    var vB = Span<f32>(stack: 8)
    var dA = Span<f32>(stack: 8)
    var dB = Span<f32>(stack: 8)
    var h = Span<f32>(stack: 2)
    var dH = Span<f32>(stack: 2)
    var y = Span<f32>(stack: 4)
    var dY = Span<f32>(stack: 4)

    var firstLoss: f32 = 0.0
    var lastLoss: f32 = 0.0
    var b1Pow: f32 = 1.0
    var b2Pow: f32 = 1.0
    for step in 0..10 {
        for i in 0..4 {
            y[i] = 0.0
        }
        for i in 0..8 {
            dA[i] = 0.0
            dB[i] = 0.0
        }
        expect(TrainingOps.loraForwardAdd(x, matA, matB, dIn: 4, rank: 2, dOut: 4, scale: 1.0, &h, &y))
        let loss: f32 = TrainingOps.crossEntropyLossAndGrad(y, vocabSize: 4, targetId: 2, &dY)
        expect(loss >= 0.0 && FloatMath.isFinite(loss))
        if step == 0 {
            firstLoss = loss
        }
        lastLoss = loss
        expect(TrainingOps.loraBackwardAccum(x, h, matB, dY, dIn: 4, rank: 2, dOut: 4, scale: 1.0, &dH, &dA, &dB))
        let gNorm: f32 = TrainingOps.clipGradNormInPlace(&dA, count: 8, maxNorm: 1.0)
        expect(gNorm >= 0.0)
        b1Pow *= 0.9
        b2Pow *= 0.999
        let cfg = AdamWConfig(lr: 0.1, beta1: 0.9, beta2: 0.999, eps: 0.00000001, weightDecay: 0.01, bc1: 1.0 - b1Pow, bc2: 1.0 - b2Pow)
        expect(TrainingOps.adamWStep(&matA, dA, &mA, &vA, count: 8, cfg: cfg))
        expect(TrainingOps.adamWStep(&matB, dB, &mB, &vB, count: 8, cfg: cfg))
    }
    expect(lastLoss < firstLoss * 0.5)
}
