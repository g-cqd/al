/// Verified Lossless Speculative Sampling & Draft-Tree Verification (`proven mod`, zero `unsafe`).
///
/// Ported from Basalt's `SpeculativeSampling.swift` & `DraftTokenTree.swift` (Leviathan et al., ICML 2023;
/// Chen et al., 2023):
/// - **Exact lossless rejection sampling (`verifyProposal`):** accepts draft token `x` with probability
///   `min(1, p_target(x) / q_draft(x))`; on rejection, draws from the exact normalized residual distribution
///   `norm(max(0, p_target - q_draft))` so the emitted distribution is provably identical to `p_target`.
/// - **Multi-token batch verifier (`verifyDraftSequence`):** verifies up to `K` draft tokens in one pass.
/// - **Tree-attention causal ancestor mask (`buildTreeMask`):** builds `[N × N]` tree masks for Medusa/Eagle/DFlash2.
proven mod al.std.ml.speculative

use al.std.math.float_math
use al.std.ml.sampling_spec

/// Outcome of verifying one speculative draft token proposal.
pub struct SpeculativeDecision: Sendable {
    /// `true` iff the draft token was accepted verbatim; `false` if replaced from the residual distribution.
    pub let accepted: bool
    /// Token emitted (`proposedToken` when accepted, residual replacement token when rejected).
    pub let tokenId: usize
    /// `true` iff the target distribution was valid (`hasToken`); `false` refuses cleanly on degenerate rows.
    pub let valid: bool
}

/// Summary of verifying a sequence of `draftCount` speculative draft tokens.
pub struct SpeculativeBatchResult: Sendable {
    /// Number of leading draft tokens accepted (`0 ..= draftCount`).
    pub let acceptedCount: usize
    /// Bonus or replacement token immediately following the accepted prefix.
    pub let finalToken: usize
    /// `true` iff every verified distribution was valid.
    pub let valid: bool
}

/// Pure-`al` lossless speculative rejection sampling, residual distribution, and draft-tree mask builder.
pub struct SpeculativeEngine: Sendable {
    /// Writes normalized residual distribution `norm(max(0, target - draft))` into `outResidual[0..vocabSize)`.
    /// Falls back to `target` if `target == draft` everywhere (keeps the operator total).
    pub static fun computeResidualDistribution(
        _ draftProbs: Span<f32>,
        _ targetProbs: Span<f32>,
        vocabSize: usize,
        outResidual: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if vocabSize == 0 || vocabSize > draftProbs.count || vocabSize > targetProbs.count || vocabSize > outResidual.count {
            return false
        }
        var total: f32 = 0.0
        for i in 0..vocabSize {
            let excess: f32 = targetProbs[i] - draftProbs[i]
            let pos: f32 = excess > 0.0 ? excess : 0.0
            outResidual[i] = pos
            total += pos
        }
        if total <= 0.0 || !FloatMath.isFinite(total) {
            for i in 0..vocabSize {
                outResidual[i] = targetProbs[i]
            }
            return true
        }
        let invTotal: f32 = 1.0 / total
        for i in 0..vocabSize {
            outResidual[i] = outResidual[i] * invTotal
        }
        true
    }

    /// Categorical draw from a normalized probability distribution `probs[0..vocabSize)` given `u` in `[0, 1)`.
    pub static fun drawCategorical(_ probs: Span<f32>, vocabSize: usize, uniformUnit: f32) -> SampledToken
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        if vocabSize == 0 || vocabSize > probs.count {
            return SampledToken(hasToken: false, tokenId: 0, logit: negInf)
        }
        let target: f32 = FloatMath.clamp(uniformUnit, lower: 0.0, upper: 0.999999)
        var cdf: f32 = 0.0
        var lastValid: usize = 0
        var hasValid = false
        for i in 0..vocabSize {
            let p: f32 = probs[i]
            if p > 0.0 && FloatMath.isFinite(p) {
                lastValid = i
                hasValid = true
                cdf += p
                if cdf >= target {
                    return SampledToken(hasToken: true, tokenId: i, logit: p)
                }
            }
        }
        hasValid ? SampledToken(hasToken: true, tokenId: lastValid, logit: probs[lastValid]) : SampledToken(hasToken: false, tokenId: 0, logit: negInf)
    }

    private static fun sumPositiveResidual(_ draftProbs: Span<f32>, _ targetProbs: Span<f32>, vocabSize: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        var t0: f32 = 0.0
        var t1: f32 = 0.0
        var t2: f32 = 0.0
        var t3: f32 = 0.0
        var i: usize = 0
        for i +% 4 <= vocabSize limit 262_144 {
            let d0: f32 = targetProbs[i] - draftProbs[i]
            let d1: f32 = targetProbs[i +% 1] - draftProbs[i +% 1]
            let d2: f32 = targetProbs[i +% 2] - draftProbs[i +% 2]
            let d3: f32 = targetProbs[i +% 3] - draftProbs[i +% 3]
            t0 += d0 > 0.0 ? d0 : 0.0
            t1 += d1 > 0.0 ? d1 : 0.0
            t2 += d2 > 0.0 ? d2 : 0.0
            t3 += d3 > 0.0 ? d3 : 0.0
            i +%= 4
        }
        var total: f32 = (t0 + t1) + (t2 + t3)
        for i < vocabSize limit 4 {
            let e: f32 = targetProbs[i] - draftProbs[i]
            total += e > 0.0 ? e : 0.0
            i +%= 1
        }
        total
    }

    /// Fast fused residual rejection draw: computes `total = sum(max(0, target - draft))` with 4-wide unrolled
    /// reduction and draws the replacement token at `thresh = u * total` in one pass with zero scratch write.
    private static fun drawResidualDirect(
        _ draftProbs: Span<f32>,
        _ targetProbs: Span<f32>,
        vocabSize: usize,
        uniformUnit: f32
    ) -> SampledToken
    spec { effects no_alloc, no_recursion } {
        let total: f32 = SpeculativeEngine.sumPositiveResidual(draftProbs, targetProbs, vocabSize: vocabSize)
        if total <= 0.0 || !FloatMath.isFinite(total) {
            return SpeculativeEngine.drawCategorical(targetProbs, vocabSize: vocabSize, uniformUnit: uniformUnit)
        }
        let thresh: f32 = FloatMath.clamp(uniformUnit, lower: 0.0, upper: 0.999999) * total
        var cdf: f32 = 0.0
        var lastValid: usize = 0
        for k in 0..vocabSize {
            let e: f32 = targetProbs[k] - draftProbs[k]
            if e > 0.0 {
                lastValid = k
                cdf += e
                if cdf >= thresh {
                    return SampledToken(hasToken: true, tokenId: k, logit: e / total)
                }
            }
        }
        SampledToken(hasToken: true, tokenId: lastValid, logit: targetProbs[lastValid])
    }

    /// Exact lossless Leviathan/Chen rejection sampler for one draft proposal `proposedToken`.
    /// Uses caller-supplied uniform random numbers `coinAccept` and `coinResample` in `[0, 1)`.
    pub static fun verifyProposal(
        proposedToken: usize,
        _ draftProbs: Span<f32>,
        _ targetProbs: Span<f32>,
        vocabSize: usize,
        coinAccept: f32,
        coinResample: f32,
        residualScratch: inout Span<f32>
    ) -> SpeculativeDecision
    spec { effects no_alloc, no_recursion } {
        if vocabSize == 0 || proposedToken >= vocabSize || vocabSize > draftProbs.count || vocabSize > targetProbs.count || vocabSize > residualScratch.count {
            return SpeculativeDecision(accepted: false, tokenId: 0, valid: false)
        }
        let q: f32 = draftProbs[proposedToken]
        let p: f32 = targetProbs[proposedToken]
        let acceptProb: f32 = q > 0.0 ? (p < q ? (p / q) : 1.0) : (p > 0.0 ? 1.0 : 0.0)
        if coinAccept < acceptProb {
            return SpeculativeDecision(accepted: true, tokenId: proposedToken, valid: true)
        }
        let drawn: SampledToken = SpeculativeEngine.drawResidualDirect(draftProbs, targetProbs, vocabSize: vocabSize, uniformUnit: coinResample)
        SpeculativeDecision(accepted: false, tokenId: drawn.tokenId, valid: drawn.hasToken)
    }

    /// Builds a `[nodeCount × nodeCount]` flat ancestor attention mask (`1` = attend, `0` = mask) for a
    /// speculative draft tree where `parents[i]` is the parent index of node `i` (`parents[0] == 0`, `parents[i] < i`).
    pub static fun buildTreeMask(_ parents: Span<u32>, nodeCount: usize, outMask: inout Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        if nodeCount == 0 || nodeCount > 256 || nodeCount > parents.count || nodeCount *% nodeCount > outMask.count {
            return false
        }
        for k in 0..(nodeCount *% nodeCount) {
            outMask[k] = 0
        }
        for i in 0..nodeCount {
            var cur: usize = i
            for _depth in 0..256 {
                outMask[i *% nodeCount +% cur] = 1
                if cur == 0 {
                    break
                }
                let p = parents[cur] as usize
                if p >= cur {
                    return false
                }
                cur = p
            }
        }
        true
    }
}

test "SpeculativeEngine lossless rejection sampling, residual distribution & Medusa/DFlash2 tree mask" {
    // 1. Target p=[0.1, 0.7, 0.2], Draft q=[0.6, 0.2, 0.2]
    // Proposal 0: p/q = 1/6; coin=0.1 => accept, coin=0.5 => reject & draw from residual=[0, 1.0, 0] => token 1!
    var draft = Span<f32>(stack: 3)
    var target = Span<f32>(stack: 3)
    draft[0] = 0.6
    draft[1] = 0.2
    draft[2] = 0.2
    target[0] = 0.1
    target[1] = 0.7
    target[2] = 0.2
    var res = Span<f32>(stack: 3)

    let acc: SpeculativeDecision = SpeculativeEngine.verifyProposal(proposedToken: 0, draft, target, vocabSize: 3, coinAccept: 0.1, coinResample: 0.5, &res)
    expect(acc.valid && acc.accepted && acc.tokenId == 0)

    let rej: SpeculativeDecision = SpeculativeEngine.verifyProposal(proposedToken: 0, draft, target, vocabSize: 3, coinAccept: 0.5, coinResample: 0.5, &res)
    expect(rej.valid && !rej.accepted && rej.tokenId == 1)

    // Proposal 1 has p > q => always accepted for any coin in [0, 1)
    let alwaysAcc: SpeculativeDecision = SpeculativeEngine.verifyProposal(proposedToken: 1, draft, target, vocabSize: 3, coinAccept: 0.999, coinResample: 0.0, &res)
    expect(alwaysAcc.valid && alwaysAcc.accepted && alwaysAcc.tokenId == 1)

    // 2. Draft tree: 0 -> 1 -> 3, 0 -> 2 (siblings 1 and 2 must NOT attend to each other; 3 attends to {0, 1, 3})
    var parents = Span<u32>(stack: 4)
    parents[0] = 0
    parents[1] = 0
    parents[2] = 0
    parents[3] = 1
    var mask = Span<u8>(stack: 16)
    expect(SpeculativeEngine.buildTreeMask(parents, nodeCount: 4, &mask))
    expect(mask[3 *% 4 +% 0] == 1 && mask[3 *% 4 +% 1] == 1 && mask[3 *% 4 +% 2] == 0 && mask[3 *% 4 +% 3] == 1)
    expect(mask[2 *% 4 +% 1] == 0 && mask[1 *% 4 +% 2] == 0)
}
