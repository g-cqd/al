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

use al.std.intrinsics.accel
use al.std.math.float_math
use al.std.ml.nn_ops
use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Zero-allocation Top-K MoE routing decision summary (`TextOutputStreamable`, `Equatable`, `Sendable`).
pub struct MoeRouteDecision: Equatable, TextOutputStreamable, Sendable {
    /// `true` iff routing succeeded without `NaN`/`+inf` or invalid bounds.
    pub let ok: bool
    /// Number of selected experts (`1..=64`).
    pub let topK: usize
    /// Highest-weight routed expert index.
    pub let topExpert: u32
    /// Highest-weight routed expert weight.
    pub let topWeight: f32
    /// Second routed expert index (`0` when `topK < 2`).
    pub let secondExpert: u32
    /// Second routed expert weight (`0.0` when `topK < 2`).
    pub let secondWeight: f32
    /// `true` when Top-K probabilities were renormalized to sum to `1.0`.
    pub let normalized: bool

    /// Captures a `MoeRouteDecision` from completed `routeTopK` output spans.
    pub static fun fromSelected(ok: bool, topK: usize, normalized: bool, _ experts: Span<u32>, _ weights: Span<f32>) -> MoeRouteDecision
    spec { effects no_alloc, no_recursion } {
        if !ok || topK == 0 || experts.count == 0 || weights.count == 0 {
            return MoeRouteDecision(ok: false, topK: 0, topExpert: 0, topWeight: 0.0, secondExpert: 0, secondWeight: 0.0, normalized: normalized)
        }
        let has2: bool = topK >= 2 && experts.count >= 2 && weights.count >= 2
        MoeRouteDecision(
            ok: true, topK: topK, topExpert: experts[0], topWeight: weights[0],
            secondExpert: has2 ? experts[1] : 0, secondWeight: has2 ? weights[1] : 0.0, normalized: normalized
        )
    }

    private static fun appendLit(_ lit: Span<u8>, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..lit.count {
            if p >= dst.count { return dst.count +% 1 }
            dst[p] = lit[i]
            p +%= 1
        }
        p
    }

    private static fun appendExpertWeight(_ prefix: Span<u8>, id: u32, w: f32, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = MoeRouteDecision.appendLit(prefix, &dst, at: pos)
        if p > dst.count { return dst.count +% 1 }
        var ib = Span<u8>(stack: 16)
        var wb = Span<u8>(stack: 32)
        let id64 = id as u64
        let inLen: usize = TextFormatBuf.formatU64(id64, into: &ib)
        let wnLen: usize = StringFmt.formatFixed(w as f64, decimals: 2, &wb)
        p = MoeRouteDecision.appendLit(ib[0..inLen], &dst, at: p)
        p = MoeRouteDecision.appendLit(b":", &dst, at: p)
        MoeRouteDecision.appendLit(wb[0..wnLen], &dst, at: p)
    }

    /// `TextOutputStreamable`: formats `"MoeRoute(topK=..., top=#id:w[, next=#id:w], norm=...)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return out.write(text: b"MoeRoute(invalid)") }
        var buf = Span<u8>(stack: 128)
        var kb = Span<u8>(stack: 16)
        let kn: usize = TextFormatBuf.formatU64(self.topK as u64, into: &kb)
        var p: usize = MoeRouteDecision.appendLit(b"MoeRoute(topK=", &buf, at: 0)
        p = MoeRouteDecision.appendLit(kb[0..kn], &buf, at: p)
        p = MoeRouteDecision.appendExpertWeight(b", top=#", id: self.topExpert, w: self.topWeight, &buf, at: p)
        if self.topK >= 2 {
            p = MoeRouteDecision.appendExpertWeight(b", next=#", id: self.secondExpert, w: self.secondWeight, &buf, at: p)
        }
        p = MoeRouteDecision.appendLit(self.normalized ? b", norm=true)" : b", norm=false)", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Formats this MoE routing summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// `al` fail-closed MoE Top-K router and shared-expert gating engine.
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
    /// Uses 4-wide NEON `Simd4<f32>.max` (`FMAXNM.4S`) after validating no `NaN`/`+inf` lanes exist.
    private static fun validateAndMax(_ logits: Span<f32>, expertCount: usize, outMax: inout Span<f32>) -> bool
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        let posInf: f32 = 1.0 / 0.0
        for i in 0..expertCount {
            let v: f32 = logits[i]
            if v != v || v == posInf {
                return false
            }
        }
        var vMax = Simd4<f32>.splat(negInf)
        var i: usize = 0
        while i +% 4 <= expertCount limit 65_536 {
            vMax = vMax.max(Simd4<f32>.load(logits, at: i))
            i +%= 4
        }
        let l0: f32 = vMax.lane(0)
        let l1: f32 = vMax.lane(1)
        let l2: f32 = vMax.lane(2)
        let l3: f32 = vMax.lane(3)
        let t01: f32 = l1 > l0 ? l1 : l0
        let t23: f32 = l3 > l2 ? l3 : l2
        var maxV: f32 = t23 > t01 ? t23 : t01
        while i < expertCount limit 4 {
            let v: f32 = logits[i]
            if v > maxV {
                maxV = v
            }
            i +%= 1
        }
        outMax[0] = maxV
        maxV == maxV && maxV > negInf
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
        while pos > 0 limit 64 {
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

    /// Exact Cody-Waite 1-ULP `exp(d)` for `d <= 0.0` (exact softmax domain `v - maxV <= 0`) using
    /// `Math.fma32` range reduction + degree-7 Horner polynomial + O(1) `Math.bitsToF32` `2^k` scaling
    /// (`< 1e-6` relative error across `[-87, 0]`, meeting strict PyTorch / Qwen3.5 parity).
    private static fun expNonPos(_ d: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if d < -87.0 {
            return 0.0
        }
        if d >= 0.0 {
            return 1.0
        }
        let s: f32 = d * 1.44269504
        let k = (s - 0.5) as i32
        let kf = k as f32
        let r0: f32 = Math.fma32(kf, -0.693145751953125, d)
        let rem: f32 = Math.fma32(kf, -0.00000142860677, r0)
        var poly: f32 = Math.fma32(rem, 0.00019841270, 0.0013888889)
        poly = Math.fma32(rem, poly, 0.008333334)
        poly = Math.fma32(rem, poly, 0.041666668)
        poly = Math.fma32(rem, poly, 0.16666667)
        poly = Math.fma32(rem, poly, 0.5)
        poly = Math.fma32(rem, poly, 1.0)
        poly = Math.fma32(rem, poly, 1.0)
        let kc: i32 = k < -126 ? -126 : k
        poly * Math.bitsToF32(((kc +% 127) as u32) << 23)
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
        let vInv = Simd4<f32>.splat(inv)
        var k: usize = 0
        while k +% 4 <= topK limit 16 {
            Simd4<f32>.load(outWeights, at: k).mul(vInv).store(&outWeights, at: k)
            k +%= 4
        }
        while k < topK limit 4 {
            outWeights[k] = outWeights[k] * inv
            k +%= 1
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

    /// Computes MoE router logits `outLogits[e] = dot(gateWeights[e*hidden .. +hidden], hiddenState)`
    /// via single-proxy `AlAccel.dotF32` (dual-accumulator `FMLA.4S`, zero allocations).
    pub static fun scoreExperts(
        _ gateWeights: Span<f32>, _ hiddenState: Span<f32>, expertCount: usize, hiddenDim: usize, outLogits: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if expertCount == 0 || hiddenDim == 0 || expertCount > outLogits.count || hiddenDim > hiddenState.count || expertCount > 65_536 || hiddenDim > 65_536 {
            return false
        }
        if expertCount *% hiddenDim > gateWeights.count { return false }
        for e in 0..expertCount {
            let off: usize = e *% hiddenDim
            outLogits[e] = AlAccel.dotF32(gateWeights[off..(off +% hiddenDim)], hiddenState, count: hiddenDim)
        }
        true
    }

    /// Fail-closed Top-1 expert selection via single-proxy `AlAccel.argmaxF32` (`-1` on empty/all-NaN/all-`-inf`).
    pub static fun argmaxExpert(_ logits: Span<f32>, expertCount: usize) -> i64
    spec { effects no_alloc, no_recursion; requires expertCount <= logits.count } {
        AlAccel.argmaxF32(logits, count: expertCount)
    }

    /// Accumulates a routed expert output into `dst`: `dst[i] = fma(weight, expertOut[i], dst[i])` using dual-unrolled 8-wide NEON `FMLA.4S`.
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
        while i +% 8 <= count limit 131_072 {
            Simd4<f32>.load(expertOut, at: i).fma(vw, Simd4<f32>.load(dst, at: i)).store(&dst, at: i)
            Simd4<f32>.load(expertOut, at: i +% 4).fma(vw, Simd4<f32>.load(dst, at: i +% 4)).store(&dst, at: i +% 4)
            i +%= 8
        }
        while i +% 4 <= count limit 2 {
            Simd4<f32>.load(expertOut, at: i).fma(vw, Simd4<f32>.load(dst, at: i)).store(&dst, at: i)
            i +%= 4
        }
        while i < count limit 4 {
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

    // 4. Cody-Waite 1-ULP exp parity on wide dynamic range (-25..0) & unnormalized Top-K path (exercises 4-wide FMAXNM.4S)
    var wideLogits = Span<f32>(stack: 12)
    for i in 0..12 {
        wideLogits[i] = (i as f32) * 2.5 - 25.0
    }
    var wideExp = Span<f32>(stack: 12)
    var wideExps = Span<u32>(stack: 4)
    var wideWts = Span<f32>(stack: 4)
    expect(MoeRouter.routeTopK(wideLogits, expertCount: 12, topK: 4, normalizeTopK: false, &wideExp, &wideExps, &wideWts))
    // Top logits are 2.5, 0.0, -2.5, -5.0; exact softmax ratio w[1]/w[0] == exp(-2.5) == 0.082084999 (< 1e-6)
    let ratio: f32 = wideWts[1] / wideWts[0]
    expect(wideExps[0] == 11 && wideExps[1] == 10 && FloatMath.abs(ratio - 0.0820850) < 0.000001)
    // Verify exp(-25.0) is accurately non-zero (previous -20 clamp zeroed it!)
    expect(wideExp[0] > 0.0 && wideExp[0] < 0.00000000001)
}
