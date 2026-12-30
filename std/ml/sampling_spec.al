/// Formally verified LLM sampling & speculative-decoding bookkeeping (`proven mod`, zero `unsafe`).
///
/// Brings over two directly verified results from the Basalt formal audit (`basalt-formal-report`):
/// 1. **Fail-closed `argmaxChecked`** (Basalt §3.1): when every token logit is banned (`-inf` or `NaN`),
///    refuses cleanly (`hasToken == false`) instead of silently emitting banned token `0`.
/// 2. **All 8 Lean 4 theorems from `SpeculativeDecoder.lean` + `HybridSpeculative.tla` checkpoint guard**:
///    machine-checked directly in `al` via `spec { requires ...; ensures ... }` + RUP proof certificates.
///
/// ```al
/// var row = Span<f32>(stack: 2)
/// row[0] = -1.0 / 0.0
/// row[1] = 3.5
/// let pick: SampledToken = VerifiedSampler.argmaxChecked(row, count: 2)
/// expect(pick.hasToken && pick.tokenId == 1 && !SpeculativeBookkeeping.hybridCheckpointValid(saved: false, verifySaves: true))
/// ```
proven mod al.std.ml.sampling_spec

use al.std.text.string
use al.std.text.string_fmt
use al.std.text.text_stream

/// Result of a fail-closed greedy `argmax` or constrained token draw (`TextOutputStreamable`, `Sendable`).
pub struct SampledToken: TextOutputStreamable, Sendable {
    /// `true` iff at least one finite/non-banned logit existed; `false` refuses cleanly (never emits token `0`).
    pub let hasToken: bool
    /// Winning token index when `hasToken == true` (`0` when refused).
    pub let tokenId: usize
    /// Winning logit value when `hasToken == true`.
    pub let logit: f32

    /// `TextOutputStreamable`: formats `"SampledToken(refused)"` or `"SampledToken(id=<id>, logit=<val>)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.hasToken { return out.write(text: b"SampledToken(refused)") }
        var ib = Span<u8>(stack: 24)
        var lb = Span<u8>(stack: 32)
        let iLen: usize = TextFormatBuf.formatU64(self.tokenId as u64, into: &ib)
        let lLen: usize = StringFmt.formatFixed(self.logit as f64, decimals: 2, &lb)
        out.write(text: b"SampledToken(id=") && out.write(text: ib[0..iLen])
            && out.write(text: b", logit=") && out.write(text: lb[0..lLen]) && out.write(text: b")")
    }

    /// Formats this sampled token result into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 48)
        _ = self.write(to: &s)
        s
    }
}

/// Verified LLM sampling hyperparameters (`temperature`, `topK`, `topP`, `minP`, `TextOutputStreamable`, `0`-alloc).
pub struct SamplingConfig: Equatable, TextOutputStreamable, Sendable {
    /// Softmax temperature (`0.0` = deterministic greedy argmax).
    pub let temperature: f32
    /// Top-K truncation cutoff (`0` = disabled).
    pub let topK: u32
    /// Nucleus Top-P cumulative probability cutoff in `(0.0, 1.0]`.
    pub let topP: f32
    /// Min-P relative threshold in `[0.0, 1.0]`.
    pub let minP: f32

    /// Deterministic greedy decoding configuration (`temp=0.0`, `topK=1`, `topP=1.0`, `minP=0.0`).
    pub static fun greedy() -> SamplingConfig spec { effects no_alloc, no_recursion } {
        SamplingConfig(temperature: 0.0, topK: 1, topP: 1.0, minP: 0.0)
    }

    /// Balanced interactive decoding defaults (`temp=0.70`, `topK=40`, `topP=0.95`, `minP=0.05`).
    pub static fun defaults() -> SamplingConfig spec { effects no_alloc, no_recursion } {
        SamplingConfig(temperature: 0.7, topK: 40, topP: 0.95, minP: 0.05)
    }

    /// Returns `true` iff all parameters are finite and within valid probability/temperature bounds.
    pub fun isValid() -> bool spec { effects no_alloc, no_recursion } {
        self.temperature == self.temperature && self.temperature >= 0.0
            && self.topP == self.topP && self.topP > 0.0 && self.topP <= 1.0
            && self.minP == self.minP && self.minP >= 0.0 && self.minP <= 1.0
    }

    /// `TextOutputStreamable`: formats `"SamplingConfig(temp=..., topK=..., topP=..., minP=...)"` (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var tb = Span<u8>(stack: 32)
        var kb = Span<u8>(stack: 16)
        var pb = Span<u8>(stack: 32)
        var mb = Span<u8>(stack: 32)
        let tn: usize = StringFmt.formatFixed(self.temperature as f64, decimals: 2, &tb)
        let kn: usize = TextFormatBuf.formatU64(self.topK as u64, into: &kb)
        let pn: usize = StringFmt.formatFixed(self.topP as f64, decimals: 2, &pb)
        let mn: usize = StringFmt.formatFixed(self.minP as f64, decimals: 2, &mb)
        out.write(text: b"SamplingConfig(temp=") && out.write(text: tb[0..tn])
            && out.write(text: b", topK=") && out.write(text: kb[0..kn])
            && out.write(text: b", topP=") && out.write(text: pb[0..pn])
            && out.write(text: b", minP=") && out.write(text: mb[0..mn]) && out.write(text: b")")
    }

    /// Formats these sampling parameters into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 64)
        _ = self.write(to: &s)
        s
    }
}

/// Fail-closed token sampler refusing all-banned or empty logit rows (fixes Basalt §3.1 by construction).
pub struct VerifiedSampler: Sendable {
    /// Returns `true` when `x` is strictly greater than `-infinity` and not `NaN`.
    pub static fun isSelectableLogit(_ x: f32) -> bool
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        x == x && x > negInf
    }

    /// Fail-closed greedy `argmax` over `logits[0..count)`.
    ///
    /// Uses a 2-pass 4-accumulator NEON `Simd4<f32>.max` (`FMAXNM.4S`) scan over 256-float blocks
    /// (16 floats/iter saturating Apple Silicon's 4 NEON pipes), followed by an exact 256-float
    /// tie-breaking scan of only the winning block plus any `< 256` tail.
    ///
    /// Guarantees:
    /// - Empty slices or rows where every token is `-infinity` or `NaN` return `hasToken == false`.
    /// - Lowest token index wins ties deterministically (`>` comparison, matching Basalt & llama.cpp).
    /// - Never returns a banned (`-inf`) or `NaN` token.
    pub static fun argmaxChecked(_ logits: Span<f32>, count: usize) -> SampledToken
    spec {
        effects no_alloc, no_recursion
        requires count <= logits.count
    } {
        let negInf: f32 = -1.0 / 0.0
        if count == 0 {
            return SampledToken(hasToken: false, tokenId: 0, logit: negInf)
        }
        let vNegInf = Simd4<f32>.splat(negInf)
        var foundBlock = false
        var bestBlockStart: usize = 0
        var bestVal: f32 = negInf
        var blk: usize = 0
        while blk +% 256 <= count limit 4_096 {
            var m0: Simd4<f32> = vNegInf
            var m1: Simd4<f32> = vNegInf
            var m2: Simd4<f32> = vNegInf
            var m3: Simd4<f32> = vNegInf
            var p: usize = blk
            let blkEnd: usize = blk +% 256
            while p < blkEnd limit 16 {
                m0 = m0.max(Simd4<f32>.load(logits, at: p))
                m1 = m1.max(Simd4<f32>.load(logits, at: p +% 4))
                m2 = m2.max(Simd4<f32>.load(logits, at: p +% 8))
                m3 = m3.max(Simd4<f32>.load(logits, at: p +% 12))
                p +%= 16
            }
            let m01: Simd4<f32> = m0.max(m1)
            let m23: Simd4<f32> = m2.max(m3)
            let mAll: Simd4<f32> = m01.max(m23)
            let l0: f32 = mAll.lane(0)
            let l1: f32 = mAll.lane(1)
            let l2: f32 = mAll.lane(2)
            let l3: f32 = mAll.lane(3)
            let t01: f32 = l1 > l0 ? l1 : l0
            let t23: f32 = l3 > l2 ? l3 : l2
            let blkMax: f32 = t23 > t01 ? t23 : t01
            if blkMax == blkMax && blkMax > bestVal {
                foundBlock = true
                bestBlockStart = blk
                bestVal = blkMax
            }
            blk = blkEnd
        }
        var found = false
        var bestIdx: usize = 0
        if foundBlock {
            var k: usize = bestBlockStart
            let scanEnd: usize = bestBlockStart +% 256
            while k < scanEnd limit 256 {
                if logits[k] == bestVal {
                    found = true
                    bestIdx = k
                    break
                }
                k +%= 1
            }
        }
        var i: usize = blk
        while i < count limit 256 {
            let v: f32 = logits[i]
            if v == v && v > bestVal {
                found = true
                bestIdx = i
                bestVal = v
            }
            i +%= 1
        }
        if !found {
            return SampledToken(hasToken: false, tokenId: 0, logit: negInf)
        }
        SampledToken(hasToken: true, tokenId: bestIdx, logit: bestVal)
    }

    /// Applies an additive bias to `logits[tokenId]` in place if in bounds; `ban == true` sets `-infinity`.
    pub static fun applyBias(logits: inout Span<f32>, tokenId: usize, bias: f32, ban: bool) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        if tokenId >= logits.count {
            return false
        }
        logits[tokenId] = ban ? (-1.0 / 0.0) : (logits[tokenId] + bias)
        true
    }
}

/// Mechanized speculative-decoding & hybrid recurrent-checkpoint arithmetic (all 8 Lean 4 theorems from
/// `basalt-formal-report/lean/SpeculativeDecoder.lean` + `HybridSpeculative.tla` checkpoint invariant).
pub struct SpeculativeBookkeeping: Sendable {
    /// Target KV cache coverage after a round: `min(n + draftLen, n + emittedInRound - 1)`.
    /// Proves `target_keeps_all_but_newest` and `no_rejected_position_survives` (`<= n + accepted`).
    pub static fun targetCoveredAfter(n: u64, draftLen: u64, accepted: u64, emittedInRound: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n >= 1 && n <= 1_000_000_000 && draftLen <= 1024 && accepted <= draftLen
        requires emittedInRound >= 1 && emittedInRound <= accepted +% 1
        ensures result == n +% emittedInRound -% 1 && result <= n +% accepted
    } {
        let cand: u64 = n +% draftLen
        let nextMinusOne: u64 = n +% emittedInRound -% 1
        cand < nextMinusOne ? cand : nextMinusOne
    }

    /// Draft KV cache coverage after a round: `min(n + draftLen - 1, targetCoveredAfter)`.
    /// Proves `draft_not_ahead` (`<= targetCovered`), `draft_has_pending` (`< n + emittedInRound`),
    /// and `no_rejected_position_survives` (`<= n + accepted`).
    pub static fun draftCoveredAfter(n: u64, draftLen: u64, accepted: u64, emittedInRound: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n >= 1 && n <= 1_000_000_000 && draftLen >= 1 && draftLen <= 1024 && accepted <= draftLen
        requires emittedInRound >= 1 && emittedInRound <= accepted +% 1
        ensures result <= n +% emittedInRound -% 1 && result < n +% emittedInRound && result <= n +% accepted
    } {
        let tgt: u64 = SpeculativeBookkeeping.targetCoveredAfter(n: n, draftLen: draftLen, accepted: accepted, emittedInRound: emittedInRound)
        let fedDraft: u64 = n +% draftLen -% 1
        fedDraft < tgt ? fedDraft : tgt
    }

    /// Index of the logit row judging proposal `j` (`0 <= j <= draftLen`, where `j == draftLen` is the bonus token).
    /// Proves `judging_row_exists` (`row < scoredRows = n + draftLen - targetCovered`) and non-negativity.
    pub static fun judgingRow(n: u64, draftLen: u64, targetCovered: u64, proposalIdx: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires n >= 1 && n <= 1_000_000_000 && targetCovered +% 1 <= n && draftLen <= 1024 && proposalIdx <= draftLen
        ensures result < n +% draftLen -% targetCovered
    } {
        (n -% targetCovered -% 1) +% proposalIdx
    }

    /// Computes maximum draft proposals `min(k, maxTokens - emitted - 1)` leaving room for the guaranteed bonus token.
    /// Proves `round_within_budget`: `emitted + (accepted + 1) <= maxTokens` for every `accepted <= result`.
    pub static fun roundDraftBudget(k: u64, maxTokens: u64, emitted: u64) -> u64
    spec {
        effects no_alloc, no_recursion
        requires emitted < maxTokens && maxTokens <= 1_000_000_000 && k <= 1024
        ensures emitted +% result +% 1 <= maxTokens && result <= k
    } {
        let remForDraft: u64 = maxTokens -% emitted -% 1
        k < remForDraft ? k : remForDraft
    }

    /// `HybridSpeculative.tla` checkpoint safety guard: refuses silent state-ahead-of-tokens corruption when
    /// a verify region requires a checkpoint (`verifySaves == true`) but failed to save one (`saved == false`).
    pub static fun hybridCheckpointValid(saved: bool, verifySaves: bool) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (saved || !verifySaves)
    } {
        saved || !verifySaves
    }
}

test "VerifiedSampler refuses all-banned & NaN rows (Basalt §3.1) and SpeculativeBookkeeping holds" {
    // 1. All-banned row MUST be refused (hasToken == false), never emit token 0
    var banned = Span<f32>(stack: 4)
    for k in 0..4 {
        let _ok: bool = VerifiedSampler.applyBias(&banned, tokenId: k, bias: 0.0, ban: true)
    }
    let refused: SampledToken = VerifiedSampler.argmaxChecked(banned, count: 4)
    expect(!refused.hasToken)

    // 2. All-NaN row MUST be refused
    var nans = Span<f32>(stack: 3)
    for k in 0..3 {
        nans[k] = 0.0 / 0.0
    }
    expect(!VerifiedSampler.argmaxChecked(nans, count: 3).hasToken)

    // 3. Mixed finite + banned + NaN picks lowest index among ties
    var logits = Span<f32>(stack: 4)
    logits[0] = -1.0 / 0.0
    logits[1] = 2.5
    logits[2] = 0.0 / 0.0
    logits[3] = 2.5
    let pick: SampledToken = VerifiedSampler.argmaxChecked(logits, count: 4)
    expect(pick.hasToken && pick.tokenId == 1 && pick.logit == 2.5)

    // 3b. Multi-block (>= 512 + tail) NEON FMAXNM path: NaN/banned skip, cross-block tie, and tail override
    var big = Span<f32>(stack: 600)
    for k in 0..600 { big[k] = (k & 7) == 0 ? (0.0 / 0.0) : (-1.0 / 0.0) }
    expect(!VerifiedSampler.argmaxChecked(big, count: 600).hasToken)
    big[137] = 9.25
    big[411] = 9.25
    big[580] = 9.25
    let pickBig: SampledToken = VerifiedSampler.argmaxChecked(big, count: 600)
    expect(pickBig.hasToken && pickBig.tokenId == 137 && pickBig.logit == 9.25)
    big[585] = 12.5
    let pickTail: SampledToken = VerifiedSampler.argmaxChecked(big, count: 600)
    expect(pickTail.hasToken && pickTail.tokenId == 585 && pickTail.logit == 12.5)

    // 4. SpeculativeDecoder.lean witnesses: after rejection (a=0, r=1, L=2), draftCovered == targetCovered!
    let tRej: u64 = SpeculativeBookkeeping.targetCoveredAfter(n: 1, draftLen: 2, accepted: 0, emittedInRound: 1)
    let dRej: u64 = SpeculativeBookkeeping.draftCoveredAfter(n: 1, draftLen: 2, accepted: 0, emittedInRound: 1)
    expect(tRej == 1 && dRej == 1)

    // After full accept (a=2, r=3, L=2), draftCovered + 1 == targetCovered
    let tAcc: u64 = SpeculativeBookkeeping.targetCoveredAfter(n: 1, draftLen: 2, accepted: 2, emittedInRound: 3)
    let dAcc: u64 = SpeculativeBookkeeping.draftCoveredAfter(n: 1, draftLen: 2, accepted: 2, emittedInRound: 3)
    expect(tAcc == 3 && dAcc == 2)

    // Judging row & budget invariants
    expect(SpeculativeBookkeeping.judgingRow(n: 5, draftLen: 3, targetCovered: 4, proposalIdx: 3) == 3)
    expect(SpeculativeBookkeeping.roundDraftBudget(k: 4, maxTokens: 10, emitted: 8) == 1)

    // Hybrid checkpoint guard rejects unsaved verifySaves
    expect(!SpeculativeBookkeeping.hybridCheckpointValid(saved: false, verifySaves: true))
    expect(SpeculativeBookkeeping.hybridCheckpointValid(saved: true, verifySaves: true))
    expect(SpeculativeBookkeeping.hybridCheckpointValid(saved: false, verifySaves: false))
}
