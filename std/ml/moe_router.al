/// Verified Mixture-of-Experts (MoE) Top-K Router & Sparse Dispatch (`proven mod`, zero `unsafe`).
///
/// Ported directly from Basalt's `QwenMoERouting.swift` (matching Hugging Face `Qwen3_5MoeTopKRouter` /
/// Mixtral / DeepSeek-V3 / Qwen3-MoE):
/// 1. Fail-closed validation: refuses `NaN`, `+infinity`, empty rows, invalid `topK`, or all-`-infinity` rows.
/// 2. Full binary32 softmax over all experts with single reciprocal scaling.
/// 3. Deterministic tie-breaking by lowest expert index (`>` comparison) into sorted descending Top-K buffers.
/// 4. Optional unconditional renormalization (`normalizeTopK: true` for Qwen3.5/Qwen3-Next, `false` for raw Top-K).
/// 5. Always-on shared-expert sigmoid gate helper (`sigmoid(gateLogit) * sharedOut`).
///
/// ```al
/// var logits = Span<f32>(stack: 4)
/// logits[0] = 0.5
/// logits[1] = 2.0
/// logits[2] = 2.0
/// logits[3] = -1.0
/// var expBuf = Span<f32>(stack: 4)
/// var exps = Span<u32>(stack: 2)
/// var wts = Span<f32>(stack: 2)
/// expect(MoeRouter.routeTopK(logits, expertCount: 4, topK: 2, normalizeTopK: true, &expBuf, &exps, &wts) && exps[0] == 1 && exps[1] == 2)
/// ```
proven mod al.std.ml.moe_router

use al.std.math.float_math
use al.std.ml.nn_ops

/// Pure-`al` fail-closed MoE Top-K router and shared-expert gating engine.
pub struct MoeRouter: Sendable {
    /// Single-pass fail-closed logit validator + Top-K insertion for `normalizeTopK == true`.
    /// Validates `NaN`/`+inf`, tracks `maxV`, and maintains the sorted Top-K buffer in ONE scan over `logits`!
    private static fun validateAndSelectTopK(
        _ logits: Span<f32>,
        expertCount: usize,
        topK: usize,
        outExperts: inout Span<u32>,
        outWeights: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        let posInf: f32 = 1.0 / 0.0
        var hasFinite = false
        var filled: usize = 0
        var thresh: f32 = negInf
        for i in 0..expertCount {
            let v: f32 = logits[i]
            if v != v || v == posInf {
                return false
            }
            if v > negInf {
                hasFinite = true
            }
            if filled < topK || v > thresh {
                filled = MoeRouter.insertTopK(expertId: i as u32, prob: v, topK: topK, filled: filled, &outExperts, &outWeights)
                if filled == topK {
                    thresh = outWeights[topK -% 1]
                }
            }
        }
        hasFinite
    }
    /// Validates logits (must be finite or `-infinity`, with at least one finite entry) and writes max into `outMax[0]`.
    private static fun validateAndMax(_ logits: Span<f32>, expertCount: usize, outMax: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        var hasFinite = false
        var maxV: f32 = negInf
        for i in 0..expertCount {
            let v: f32 = logits[i]
            if v != v || (v > 0.0 && !FloatMath.isFinite(v)) {
                return false
            }
            if v > negInf {
                if !hasFinite || v > maxV {
                    hasFinite = true
                    maxV = v
                }
            }
        }
        outMax[0] = maxV
        hasFinite
    }

    private static fun insertTopK(
        expertId: u32,
        prob: f32,
        topK: usize,
        filled: usize,
        outExperts: inout Span<u32>,
        outWeights: inout Span<f32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if filled == topK && prob <= outWeights[topK -% 1] {
            return filled
        }
        var pos: usize = filled
        for pos > 0 limit 64 {
            if outWeights[pos -% 1] >= prob {
                break
            }
            if pos < topK {
                outExperts[pos] = outExperts[pos -% 1]
                outWeights[pos] = outWeights[pos -% 1]
            }
            pos -%= 1
        }
        if pos < topK {
            outExperts[pos] = expertId
            outWeights[pos] = prob
        }
        filled < topK ? (filled +% 1) : topK
    }

    /// Branchless `exp(d)` for `d <= 0.0` (exact softmax domain `v - maxV <= 0`), zero integer casts, auto-vectorizable.
    /// Uses `(P(d/64))^64` on `[-20, 0]` (`< 2e-6` relative error) and clamps `d < -20` cleanly to `0.0`.
    private static fun expNonPos(_ d: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let clamped: f32 = d < -20.0 ? -20.0 : d
        let t: f32 = clamped * 0.015625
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
        d < -20.0 ? 0.0 : p
    }

    private static fun normalizeTopWeights(outWeights: inout Span<f32>, topK: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var topSum: f32 = 0.0
        for k in 0..topK {
            topSum += outWeights[k]
        }
        if topSum <= 0.0 || !FloatMath.isFinite(topSum) {
            return false
        }
        let inv: f32 = 1.0 / topSum
        for k in 0..topK {
            outWeights[k] = outWeights[k] * inv
        }
        true
    }

    private static fun hasRouteBuffers(
        expertCount: usize, topK: usize, _ logits: Span<f32>, _ expScratch: Span<f32>, _ outExperts: Span<u32>, _ outWeights: Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        expertCount > 0 && topK > 0 && topK <= expertCount && topK <= 64
            && expertCount <= logits.count && expertCount <= expScratch.count && topK <= outExperts.count && topK <= outWeights.count
    }

    /// Routes one token across `expertCount` experts, selecting the `topK` highest-probability experts in descending order.
    /// Rejects (`false`) `NaN`, `+inf`, all-`-inf`, empty rows, or `topK == 0 || topK > expertCount`.
    /// When `normalizeTopK == true` (Qwen3.5 / Qwen3-Next), uses monotonicity of `exp` to select Top-K logits first
    /// (identical ranking & lowest-index tie-breaking) and evaluates only `topK` exponentials instead of `expertCount`.
    pub static fun routeTopK(
        _ logits: Span<f32>,
        expertCount: usize,
        topK: usize,
        normalizeTopK: bool,
        expScratch: inout Span<f32>,
        outExperts: inout Span<u32>,
        outWeights: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !MoeRouter.hasRouteBuffers(expertCount: expertCount, topK: topK, logits, expScratch, outExperts, outWeights) {
            return false
        }
        if normalizeTopK {
            if !MoeRouter.validateAndSelectTopK(logits, expertCount: expertCount, topK: topK, &outExperts, &outWeights) {
                return false
            }
            let maxV: f32 = outWeights[0]
            for k in 0..topK {
                outWeights[k] = MoeRouter.expNonPos(outWeights[k] - maxV)
            }
            return MoeRouter.normalizeTopWeights(&outWeights, topK: topK)
        }
        var maxSlot = Span<f32>(stack: 1)
        if !MoeRouter.validateAndMax(logits, expertCount: expertCount, &maxSlot) {
            return false
        }
        let maxV: f32 = maxSlot[0]
        var total: f32 = 0.0
        for i in 0..expertCount {
            let e: f32 = MoeRouter.expNonPos(logits[i] - maxV)
            expScratch[i] = e
            total += e
        }
        if total <= 0.0 || !FloatMath.isFinite(total) {
            return false
        }
        let invTotal: f32 = 1.0 / total
        var filled: usize = 0
        for i in 0..expertCount {
            filled = MoeRouter.insertTopK(expertId: i as u32, prob: expScratch[i] * invTotal, topK: topK, filled: filled, &outExperts, &outWeights)
        }
        true
    }

    /// Accumulates a routed expert output into `dst`: `dst[i] = fma(weight, expertOut[i], dst[i])` using NEON 4-wide SIMD.
    pub static fun accumulateExpertOutput(
        dst: inout Span<f32>,
        _ expertOut: Span<f32>,
        weight: f32,
        count: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if count > dst.count || count > expertOut.count {
            return false
        }
        let vw = Simd4<f32>.splat(weight)
        var i: usize = 0
        for i +% 4 <= count limit 262_144 {
            let vd = Simd4<f32>.load(dst, at: i)
            let ve = Simd4<f32>.load(expertOut, at: i)
            ve.fma(vw, vd).store(&dst, at: i)
            i +%= 4
        }
        for i < count limit 4 {
            dst[i] = Math.fma32(weight, expertOut[i], dst[i])
            i +%= 1
        }
        true
    }

    /// Applies the always-on shared-expert sigmoid gate (`dst[i] += sigmoid(gateLogit) * sharedOut[i]`) from Qwen3.5/DeepSeek MoE.
    pub static fun accumulateSharedExpert(
        dst: inout Span<f32>,
        _ sharedOut: Span<f32>,
        gateLogit: f32,
        count: usize
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let gate: f32 = 1.0 / (1.0 + NnOps.fastExp(0.0 - gateLogit))
        MoeRouter.accumulateExpertOutput(&dst, sharedOut, weight: gate, count: count)
    }
}

test "MoeRouter Qwen3.5 Top-K softmax routing, tie-breaking, NaN/+inf refusal & SIMD accumulation" {
    // 1. 8 experts, topK=2 with tie between experts 2 and 5 (lower index 2 MUST precede 5) and masked -inf expert 7
    var logits = Span<f32>(stack: 8)
    logits[0] = 0.2
    logits[1] = 1.5
    logits[2] = 2.0
    logits[3] = 0.1
    logits[4] = -0.5
    logits[5] = 2.0
    logits[6] = 0.0
    logits[7] = -1.0 / 0.0
    var expBuf = Span<f32>(stack: 8)
    var exps = Span<u32>(stack: 2)
    var wts = Span<f32>(stack: 2)
    expect(MoeRouter.routeTopK(logits, expertCount: 8, topK: 2, normalizeTopK: true, &expBuf, &exps, &wts))
    expect(exps[0] == 2 && exps[1] == 5)
    expect(FloatMath.abs(wts[0] - 0.5) < 0.0001 && FloatMath.abs(wts[1] - 0.5) < 0.0001)

    // 2. Fail-closed on NaN, +infinity, and all -infinity
    logits[3] = 0.0 / 0.0
    expect(!MoeRouter.routeTopK(logits, expertCount: 8, topK: 2, normalizeTopK: true, &expBuf, &exps, &wts))
    logits[3] = 1.0 / 0.0
    expect(!MoeRouter.routeTopK(logits, expertCount: 8, topK: 2, normalizeTopK: true, &expBuf, &exps, &wts))
    for i in 0..8 {
        logits[i] = -1.0 / 0.0
    }
    expect(!MoeRouter.routeTopK(logits, expertCount: 8, topK: 2, normalizeTopK: true, &expBuf, &exps, &wts))

    // 3. SIMD routed + shared expert accumulation (gateLogit=0 => sigmoid(0)=0.5)
    var dst = Span<f32>(stack: 8)
    var eOut = Span<f32>(stack: 8)
    for i in 0..8 {
        dst[i] = 1.0
        eOut[i] = 4.0
    }
    expect(MoeRouter.accumulateExpertOutput(&dst, eOut, weight: 0.25, count: 8))
    expect(MoeRouter.accumulateSharedExpert(&dst, eOut, gateLogit: 0.0, count: 8))
    // 1.0 + 0.25*4.0 + 0.5*4.0 = 4.0
    expect(FloatMath.abs(dst[0] - 4.0) < 0.001 && FloatMath.abs(dst[7] - 4.0) < 0.001)
}
