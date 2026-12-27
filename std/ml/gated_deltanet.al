/// Verified Gated DeltaNet Linear-Attention Recurrence (`proven mod`, zero `unsafe`, SIMD-accelerated).
///
/// Ported directly from Basalt's `GatedDeltaNet.swift` (Qwen3.5 / Qwen3-Next hybrid linear-attention blocks):
/// 1. Causal `K`-tap depthwise convolution + SiLU over `[Q, K, V]` channels with rolling history window.
/// 2. Per-head L2 normalization of Q and K (`x / sqrt(sum(x^2) + eps)`), scaling Q by `1 / sqrt(keyDim)`.
/// 3. Gated Delta Rule state update per value head (`S` of shape `[valueHeadDim, keyHeadDim]`):
///    `S <- S * exp(g)`, `d <- (v - S * k) * beta`, `S <- S + d (x) k`, `o <- S * q` (SIMD 4-wide FMA).
/// 4. Gated RMSNorm output: `rmsnorm(o) * gain * silu(z)`.
///
/// ```al
/// let g = DeltaNetGeometry(keyHeadCount: 2, keyHeadDim: 8, valueHeadCount: 2, valueHeadDim: 8, convWidth: 4)
/// expect(g.convChannels() == 48 && g.stateElements() == 128)
/// ```
proven mod al.std.ml.gated_deltanet

use al.std.math.float_math
use al.std.ml.dequant
use al.std.ml.nn_ops

/// Geometry descriptor for one Gated DeltaNet linear-attention layer.
pub struct DeltaNetGeometry: Sendable {
    /// Number of query/key heads (`keyHeadCount`).
    pub let keyHeadCount: usize
    /// Dimension of each query/key head (`keyHeadDim`, multiple of 4 for NEON SIMD).
    pub let keyHeadDim: usize
    /// Number of value heads (`valueHeadCount`, divisible by `keyHeadCount`).
    pub let valueHeadCount: usize
    /// Dimension of each value head (`valueHeadDim`).
    pub let valueHeadDim: usize
    /// Causal convolution kernel width `K` (`>= 2`, typically `4`).
    pub let convWidth: usize

    /// Total width of concatenated keys (`keyHeadCount * keyHeadDim`).
    pub fun keyWidth() -> usize
    spec { effects no_alloc, no_recursion } {
        self.keyHeadCount *% self.keyHeadDim
    }

    /// Total width of concatenated values (`valueHeadCount * valueHeadDim`).
    pub fun valueWidth() -> usize
    spec { effects no_alloc, no_recursion } {
        self.valueHeadCount *% self.valueHeadDim
    }

    /// Total channels entering the causal convolution (`2 * keyWidth + valueWidth`).
    pub fun convChannels() -> usize
    spec { effects no_alloc, no_recursion } {
        2 *% self.keyWidth() +% self.valueWidth()
    }

    /// Total `f32` elements in the recurrent delta matrix state (`valueHeadCount * valueHeadDim * keyHeadDim`).
    pub fun stateElements() -> usize
    spec { effects no_alloc, no_recursion } {
        self.valueHeadCount *% self.valueHeadDim *% self.keyHeadDim
    }
}

/// `al` Gated DeltaNet linear-attention recurrence engine (SIMD inner state loops, zero heap).
pub struct GatedDeltaNet: Sendable {
    /// Causal `K`-tap convolution over `projMixed[0..C)` + `history[(K-1)*C)` followed by `SiLU`, updating `history`.
    pub static fun causalConvSiluStep(
        _ geom: DeltaNetGeometry,
        _ projMixed: Span<f32>,
        _ convTaps: Span<f32>,
        history: inout Span<f32>,
        outMixed: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let ch: usize = geom.convChannels()
        let w: usize = geom.convWidth
        if w < 2 || ch == 0 || ch > projMixed.count || ch > outMixed.count || w *% ch > convTaps.count || (w -% 1) *% ch > history.count {
            return false
        }
        let newestTapOff: usize = (w -% 1) *% ch
        for c in 0..ch {
            var sum: f32 = convTaps[newestTapOff +% c] * projMixed[c]
            for tap in 0..(w -% 1) {
                sum = Math.fma32(convTaps[tap *% ch +% c], history[tap *% ch +% c], sum)
            }
            outMixed[c] = NnOps.silu(sum)
        }
        // Slide history window forward by one token
        for tap in 0..(w -% 2) {
            let dstBase: usize = tap *% ch
            let srcBase: usize = (tap +% 1) *% ch
            for c in 0..ch {
                history[dstBase +% c] = history[srcBase +% c]
            }
        }
        let tailBase: usize = (w -% 2) *% ch
        for c in 0..ch {
            history[tailBase +% c] = projMixed[c]
        }
        true
    }

    /// Per-head L2 normalization of Q and K in `mixed`, scaling Q by `1 / sqrt(keyHeadDim)`.
    pub static fun l2NormalizeQK(_ geom: DeltaNetGeometry, eps: f32, mixed: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        let kd: usize = geom.keyHeadDim
        let kw: usize = geom.keyWidth()
        if kd == 0 || 2 *% kw > mixed.count {
            return false
        }
        let qScale: f32 = 1.0 / FloatMath.sqrt(kd as f32)
        for part in 0..2 {
            let mult: f32 = part == 0 ? qScale : 1.0
            for h in 0..geom.keyHeadCount {
                let base: usize = part *% kw +% h *% kd
                let slice: Span<f32> = mixed[base..(base +% kd)]
                let sumSq: f32 = dotF32(slice, slice, count: kd)
                let inv: f32 = mult / FloatMath.sqrt(sumSq + eps)
                for d in 0..kd {
                    mixed[base +% d] = mixed[base +% d] * inv
                }
            }
        }
        true
    }

    /// Updates one row `state[start .. start + kd)` with `retention`, `key`, `value`, `strength`, `query` using 256-bit `Simd8<f32>`.
    private static fun deltaRuleRow(
        state: inout Span<f32>,
        start: usize,
        kd: usize,
        retention: f32,
        strength: f32,
        valElem: f32,
        _ kSlice: Span<f32>,
        _ qSlice: Span<f32>
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        let vRet8: Simd8<f32> = Simd8<f32>.splat(retention)
        var vProj8: Simd8<f32> = Simd8<f32>.splat(0.0)
        var c: usize = 0
        while c +% 8 <= kd limit 512 {
            let vs: Simd8<f32> = Simd8<f32>.load(state, start +% c) * vRet8
            vs.store(&state, start +% c)
            vProj8 = vs.fma(Simd8<f32>.load(kSlice, c), vProj8)
            c +%= 8
        }
        var projected: f32 = vProj8.reduceAdd()
        while c < kd limit 8 {
            let sv: f32 = state[start +% c] * retention
            state[start +% c] = sv
            projected = Math.fma32(sv, kSlice[c], projected)
            c +%= 1
        }
        let corr: f32 = (valElem - projected) * strength
        let vCorr8: Simd8<f32> = Simd8<f32>.splat(corr)
        var vRead8: Simd8<f32> = Simd8<f32>.splat(0.0)
        c = 0
        while c +% 8 <= kd limit 512 {
            let vk: Simd8<f32> = Simd8<f32>.load(kSlice, c)
            let vq: Simd8<f32> = Simd8<f32>.load(qSlice, c)
            let vsNew: Simd8<f32> = vk.fma(vCorr8, Simd8<f32>.load(state, start +% c))
            vsNew.store(&state, start +% c)
            vRead8 = vsNew.fma(vq, vRead8)
            c +%= 8
        }
        var readOut: f32 = vRead8.reduceAdd()
        while c < kd limit 8 {
            let svNew: f32 = Math.fma32(kSlice[c], corr, state[start +% c])
            state[start +% c] = svNew
            readOut = Math.fma32(svNew, qSlice[c], readOut)
            c +%= 1
        }
        readOut
    }

    private static fun deltaRuleHead(
        _ geom: DeltaNetGeometry, h: usize, kh: usize,
        _ mixed: Span<f32>, retention: f32, strength: f32,
        deltaState: inout Span<f32>, rawOut: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion } {
        let kd: usize = geom.keyHeadDim
        let vd: usize = geom.valueHeadDim
        let kw: usize = geom.keyWidth()
        let qBase: usize = kh *% kd
        let kBase: usize = kw +% kh *% kd
        let vBase: usize = 2 *% kw +% h *% vd
        let qSlice: Span<f32> = mixed[qBase..(qBase +% kd)]
        let kSlice: Span<f32> = mixed[kBase..(kBase +% kd)]
        let stateBase: usize = h *% vd *% kd
        for row in 0..vd {
            rawOut[h *% vd +% row] = GatedDeltaNet.deltaRuleRow(
                &deltaState, start: stateBase +% row *% kd, kd: kd,
                retention: retention, strength: strength, valElem: mixed[vBase +% row], kSlice, qSlice
            )
        }
    }

    private static fun hasDeltaStateBuffers(
        _ geom: DeltaNetGeometry, _ mixed: Span<f32>, _ beta: Span<f32>, _ alpha: Span<f32>,
        _ timeStepBias: Span<f32>, _ decayRate: Span<f32>, _ deltaState: Span<f32>, _ rawOut: Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let vh: usize = geom.valueHeadCount
        geom.keyHeadCount > 0 && vh > 0 && (vh % geom.keyHeadCount) == 0 && geom.convChannels() <= mixed.count
            && vh <= beta.count && vh <= alpha.count && vh <= timeStepBias.count && vh <= decayRate.count
            && geom.stateElements() <= deltaState.count && geom.valueWidth() <= rawOut.count
    }

    /// Executes the Gated Delta Rule recurrence for one token across all value heads, updating `deltaState` in place.
    pub static fun updateDeltaState(
        _ geom: DeltaNetGeometry,
        _ mixed: Span<f32>,
        _ beta: Span<f32>,
        _ alpha: Span<f32>,
        _ timeStepBias: Span<f32>,
        _ decayRate: Span<f32>,
        deltaState: inout Span<f32>,
        rawOut: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !GatedDeltaNet.hasDeltaStateBuffers(geom, mixed, beta, alpha, timeStepBias, decayRate, deltaState, rawOut) {
            return false
        }
        let vh: usize = geom.valueHeadCount
        let groupSize: usize = vh / geom.keyHeadCount
        for h in 0..vh {
            let strength: f32 = 1.0 / (1.0 + NnOps.fastExp(0.0 - beta[h]))
            let biased: f32 = alpha[h] + timeStepBias[h]
            let softplus: f32 = biased > 20.0 ? biased : FloatMath.ln(1.0 + NnOps.fastExp(biased))
            let retention: f32 = NnOps.fastExp(softplus * decayRate[h])
            GatedDeltaNet.deltaRuleHead(geom, h: h, kh: h / groupSize, mixed, retention: retention, strength: strength, &deltaState, &rawOut)
        }
        true
    }

    /// Gated per-head RMSNorm output: `out[i] = rmsnorm(rawOut) * normGain * silu(gate[i])`.
    pub static fun gatedRmsNormOutput(
        _ geom: DeltaNetGeometry,
        _ rawOut: Span<f32>,
        _ gate: Span<f32>,
        _ normGain: Span<f32>,
        eps: f32,
        out: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let vd: usize = geom.valueHeadDim
        let vw: usize = geom.valueWidth()
        if vd == 0 || vw > rawOut.count || vw > gate.count || vd > normGain.count || vw > out.count {
            return false
        }
        for h in 0..geom.valueHeadCount {
            let base: usize = h *% vd
            let slice: Span<f32> = rawOut[base..(base +% vd)]
            let ss: f32 = dotF32(slice, slice, count: vd)
            let inv: f32 = 1.0 / FloatMath.sqrt(ss / (vd as f32) + eps)
            for d in 0..vd {
                out[base +% d] = rawOut[base +% d] * inv * normGain[d] * NnOps.silu(gate[base +% d])
            }
        }
        true
    }
}

test "GatedDeltaNet causal conv + L2 Q/K norm + Delta Rule state recurrence + gated RMSNorm" {
    let geom = DeltaNetGeometry(keyHeadCount: 2, keyHeadDim: 8, valueHeadCount: 2, valueHeadDim: 8, convWidth: 4)
    let ch: usize = geom.convChannels()
    expect(ch == 48 && geom.stateElements() == 128)

    var projMixed = Span<f32>(stack: 48)
    var convTaps = Span<f32>(stack: 192)
    var history = Span<f32>(stack: 144)
    var mixed = Span<f32>(stack: 48)
    for i in 0..48 {
        projMixed[i] = ((i % 7) as f32 - 3.0) * 0.2
    }
    for i in 0..192 {
        convTaps[i] = 0.25
    }
    expect(GatedDeltaNet.causalConvSiluStep(geom, projMixed, convTaps, &history, &mixed))
    expect(GatedDeltaNet.l2NormalizeQK(geom, eps: 0.00001, &mixed))

    // Verify K head 0 is unit-norm after l2NormalizeQK
    let kNormSq: f32 = dotF32(mixed[16..24], mixed[16..24], count: 8)
    expect(FloatMath.abs(kNormSq - 1.0) < 0.001)

    var beta = Span<f32>(stack: 2)
    var alpha = Span<f32>(stack: 2)
    var bias = Span<f32>(stack: 2)
    var decay = Span<f32>(stack: 2)
    beta[0] = 0.5
    beta[1] = 0.5
    alpha[0] = -0.2
    alpha[1] = -0.2
    bias[0] = 0.1
    bias[1] = 0.1
    decay[0] = -0.5
    decay[1] = -0.5

    var state = Span<f32>(stack: 128)
    var rawOut = Span<f32>(stack: 16)
    expect(GatedDeltaNet.updateDeltaState(geom, mixed, beta, alpha, bias, decay, &state, &rawOut))
    expect(state[0] != 0.0 || state[1] != 0.0)

    var gate = Span<f32>(stack: 16)
    var gain = Span<f32>(stack: 8)
    var out = Span<f32>(stack: 16)
    for i in 0..16 {
        gate[i] = 1.0
    }
    for i in 0..8 {
        gain[i] = 1.0
    }
    expect(GatedDeltaNet.gatedRmsNormOutput(geom, rawOut, gate, gain, eps: 0.00001, &out))
    expect(FloatMath.isFinite(out[0]) && FloatMath.isFinite(out[15]))
}
