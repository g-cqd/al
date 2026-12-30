/// Verified Production LLM Sampling Suite: Repetition/Frequency/Presence, O(window) Z-Algorithm DRY Penalty,
/// Top-K, Min-P, Top-P (Nucleus), and Fail-Closed Temperature Categorical Sampling (`proven mod`, zero `unsafe`).
///
/// Ported from Basalt's `DRYPenalty.swift` (fuzzed across 800,000 contexts in `basalt-formal-report`) and
/// `TokenSampling.swift`, strictly preserving the fail-closed invariant: an all-banned (`-inf`/`NaN`) logit row
/// is always refused (`hasToken == false`), never silently mapped to token `0`.
///
/// ```al
/// var row = Span<f32>(stack: 4)
/// row[0] = 0.1
/// row[1] = 4.0
/// row[2] = 3.5
/// row[3] = -2.0
/// expect(SamplersExt.applyTopK(&row, vocabSize: 4, k: 2) && !VerifiedSampler.isSelectableLogit(row[0]))
/// ```
proven mod al.std.ml.samplers_ext

use al.std.math.float_math
use al.std.ml.nn_ops
use al.std.ml.sampling_spec

/// `al` fail-closed LLM sampling transforms and DRY penalty engine.
pub struct SamplersExt: Sendable {
    private static fun tallyHistory(_ history: Span<u32>, histLen: usize, vocabSize: usize, counts: inout Span<u32>)
    spec { effects no_alloc, no_recursion } {
        for i in 0..vocabSize {
            counts[i] = 0
        }
        for i in 0..histLen {
            let tid = history[i] as usize
            if tid < vocabSize {
                counts[tid] = counts[tid] +% 1
            }
        }
    }

    /// Applies multiplicative `repeatPenalty` (`> 1.0` discourages repeats) and additive `freqPenalty` / `presPenalty`
    /// over `history[0..histLen)` in place on `logits[0..vocabSize)`. Preserves `-inf` bans verbatim.
    pub static fun applyRepetitionPenalties(
        logits: inout Span<f32>,
        vocabSize: usize,
        _ history: Span<u32>,
        histLen: usize,
        repeatPenalty: f32,
        freqPenalty: f32,
        presPenalty: f32,
        countsScratch: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if vocabSize > logits.count || vocabSize > countsScratch.count || histLen > history.count {
            return false
        }
        SamplersExt.tallyHistory(history, histLen: histLen, vocabSize: vocabSize, &countsScratch)
        let negInf: f32 = -1.0 / 0.0
        for i in 0..vocabSize {
            let c: u32 = countsScratch[i]
            var v: f32 = logits[i]
            if c == 0 || !(v == v && v > negInf) {
                continue
            }
            if repeatPenalty > 0.0 && repeatPenalty != 1.0 {
                v = v > 0.0 ? (v / repeatPenalty) : (v * repeatPenalty)
            }
            logits[i] = Math.fma32(0.0 - freqPenalty, c as f32, v - presPenalty)
        }
        true
    }

    private static fun isBreakerToken(_ tok: u32, _ breakers: Span<u32>, breakerCount: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let lim: usize = breakerCount <= breakers.count ? breakerCount : 0
        for i in 0..lim {
            if breakers[i] == tok {
                return true
            }
        }
        false
    }

    private static fun computeRepeatLimit(_ history: Span<u32>, start: usize, count: usize, _ breakers: Span<u32>, breakerCount: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var lim: usize = 0
        while lim < count limit 65_536 {
            let tok: u32 = history[start +% count -% 1 -% lim]
            if SamplersExt.isBreakerToken(tok, breakers, breakerCount: breakerCount) {
                return lim
            }
            lim +%= 1
        }
        lim
    }

    /// Fast integer exponentiation `base^exp` for DRY penalty (`exp` >= 32 fallback, O(log exp) multiplies).
    private static fun powIntF32(_ base: f32, exp: usize) -> f32
    spec { effects no_alloc, no_recursion } {
        var r: f32 = 1.0
        var b: f32 = base
        var e: usize = exp
        while e > 0 limit 32 {
            if (e & 1) != 0 {
                r *= b
            }
            b *= b
            e = e >> 1
        }
        r
    }

    /// Precomputes `multiplier * base^p` for `p in 0..32` into `powLut` (covers `exp` up to 31 in O(1), zero `pow()`).
    private static fun fillDryPowLut(multiplier: f32, base: f32, powLut: inout Span<f32>)
    spec {
        effects no_alloc, no_recursion
        requires powLut.count >= 32
    } {
        powLut[0] = multiplier
        for p in 1..32 {
            powLut[p] = powLut[p -% 1] * base
        }
    }

    private static fun penalizeDryToken(
        logits: inout Span<f32>, vocabSize: usize, nextTok: u32, dist: usize,
        multiplier: f32, base: f32, _ powLut: Span<f32>, _ breakers: Span<u32>, breakerCount: usize
    )
    spec { effects no_alloc, no_recursion } {
        let tid = nextTok as usize
        if tid >= vocabSize || SamplersExt.isBreakerToken(nextTok, breakers, breakerCount: breakerCount) {
            return
        }
        let v: f32 = logits[tid]
        let negInf: f32 = -1.0 / 0.0
        if v == v && v > negInf {
            let pen: f32 = dist < 32 ? powLut[dist] : (multiplier * SamplersExt.powIntF32(base, exp: dist))
            logits[tid] = v - pen
        }
    }

    /// Fused single-pass O(`window`) reversed Z-algorithm + DRY logit penalty application.
    /// Avoids a second scan over `zScratch` and keeps `base^0..base^31` in a stack LUT.
    private static fun runReversedZAndApplyDry(
        logits: inout Span<f32>,
        vocabSize: usize,
        _ history: Span<u32>,
        start: usize,
        count: usize,
        repLim: usize,
        multiplier: f32,
        base: f32,
        allowedLength: usize,
        _ breakers: Span<u32>,
        breakerCount: usize,
        zOut: inout Span<u32>
    )
    spec { effects no_alloc, no_recursion } {
        var powLut = Span<f32>(stack: 32)
        SamplersExt.fillDryPowLut(multiplier: multiplier, base: base, &powLut)
        let last: usize = start +% count -% 1
        var left: usize = 0
        var right: usize = 0
        zOut[0] = 0
        let lastTok: u32 = history[last]
        for k in 1..count {
            var z: usize = 0
            if k <= right {
                let mirror = zOut[k -% left] as usize
                let rem: usize = right -% k +% 1
                z = mirror < rem ? mirror : rem
            }
            if z > 0 || (repLim > 0 && history[last -% k] == lastTok) {
                while z < repLim && k +% z < count limit 65_536 {
                    if history[last -% z] != history[last -% k -% z] {
                        break
                    }
                    z +%= 1
                }
            }
            zOut[k] = z as u32
            if k +% z > right +% 1 {
                left = k
                right = k +% z -% 1
            }
            if z >= allowedLength {
                SamplersExt.penalizeDryToken(&logits, vocabSize: vocabSize, nextTok: history[start +% count -% k], dist: z -% allowedLength, multiplier: multiplier, base: base, powLut, breakers, breakerCount: breakerCount)
            }
        }
    }

    /// O(`window`) reversed-context Z-algorithm DRY ("Don't Repeat Yourself") penalty matching Basalt `DRYPenalty.swift`.
    /// Penalizes any token `t` extending a suffix match of length `L >= allowedLength` by `multiplier * base^(L - allowedLength)`.
    /// Single-token sequence breakers end suffix matches and are never themselves penalized.
    pub static fun applyDryPenalty(
        logits: inout Span<f32>,
        vocabSize: usize,
        _ history: Span<u32>,
        histLen: usize,
        window: usize,
        multiplier: f32,
        base: f32,
        allowedLength: usize,
        _ breakers: Span<u32>,
        breakerCount: usize,
        zScratch: inout Span<u32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if vocabSize > logits.count || histLen > history.count {
            return false
        }
        if multiplier == 0.0 || !FloatMath.isFinite(multiplier) || base < 1.0 || !FloatMath.isFinite(base) || window == 0 {
            return true
        }
        let count: usize = histLen < window ? histLen : window
        if count <= allowedLength || count > zScratch.count {
            return count <= allowedLength
        }
        let start: usize = histLen -% count
        let repLim: usize = SamplersExt.computeRepeatLimit(history, start: start, count: count, breakers, breakerCount: breakerCount)
        if repLim < allowedLength {
            return true
        }
        SamplersExt.runReversedZAndApplyDry(&logits, vocabSize: vocabSize, history, start: start, count: count, repLim: repLim, multiplier: multiplier, base: base, allowedLength: allowedLength, breakers, breakerCount: breakerCount, &zScratch)
        true
    }

    /// Min-P truncation: converts finite logits to softmax probabilities in `probsScratch`, bans any token with
    /// `prob < minP * maxProb` to `-inf` in `logits` (always preserves at least the top token if any is finite).
    pub static fun applyMinP(
        logits: inout Span<f32>,
        vocabSize: usize,
        minP: f32,
        probsScratch: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if vocabSize == 0 || vocabSize > logits.count || vocabSize > probsScratch.count {
            return false
        }
        if minP <= 0.0 {
            return true
        }
        var ci: usize = 0
        while ci +% 4 <= vocabSize limit 262_144 {
            Simd4<f32>.load(logits, at: ci).store(&probsScratch, at: ci)
            ci +%= 4
        }
        while ci < vocabSize limit 4 {
            probsScratch[ci] = logits[ci]
            ci +%= 1
        }
        if !NnOps.softmaxInPlace(&probsScratch, count: vocabSize) {
            return false
        }
        var vMax = Simd4<f32>.splat(0.0)
        var mi: usize = 0
        while mi +% 4 <= vocabSize limit 262_144 {
            vMax = vMax.max(Simd4<f32>.load(probsScratch, at: mi))
            mi +%= 4
        }
        let m01: f32 = vMax.lane(0) >= vMax.lane(1) ? vMax.lane(0) : vMax.lane(1)
        let m23: f32 = vMax.lane(2) >= vMax.lane(3) ? vMax.lane(2) : vMax.lane(3)
        var maxP: f32 = m01 >= m23 ? m01 : m23
        while mi < vocabSize limit 4 {
            if probsScratch[mi] > maxP {
                maxP = probsScratch[mi]
            }
            mi +%= 1
        }
        let threshold: f32 = minP * maxP
        let negInf: f32 = -1.0 / 0.0
        for i in 0..vocabSize {
            if probsScratch[i] < threshold {
                logits[i] = negInf
            }
        }
        true
    }

    private static fun scanBlock4Highest(_ logits: Span<f32>, at base: usize, best0: f32, prevBound: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        var best: f32 = best0
        for j in 0..4 {
            let v: f32 = logits[base +% j]
            if v == v && v > best && v < prevBound { best = v }
        }
        best
    }

    private static fun findNextHighest(_ logits: Span<f32>, vocabSize: usize, prevBound: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        var best: f32 = negInf
        var i: usize = 0
        while i +% 4 <= vocabSize limit 262_144 {
            let v4 = Simd4<f32>.load(logits, at: i)
            let m01: f32 = v4.lane(0) >= v4.lane(1) ? v4.lane(0) : v4.lane(1)
            let m23: f32 = v4.lane(2) >= v4.lane(3) ? v4.lane(2) : v4.lane(3)
            let blkMax: f32 = m01 >= m23 ? m01 : m23
            if blkMax > best || !(blkMax == blkMax) {
                best = SamplersExt.scanBlock4Highest(logits, at: i, best0: best, prevBound: prevBound)
            }
            i +%= 4
        }
        while i < vocabSize limit 4 {
            let v: f32 = logits[i]
            if v == v && v > best && v < prevBound { best = v }
            i +%= 1
        }
        best
    }

    /// Top-K truncation: keeps the `k` highest finite logits and bans all others to `-inf`.
    pub static fun applyTopK(logits: inout Span<f32>, vocabSize: usize, k: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if vocabSize == 0 || vocabSize > logits.count {
            return false
        }
        if k == 0 || k >= vocabSize {
            return true
        }
        let negInf: f32 = -1.0 / 0.0
        var kth: f32 = negInf
        var prevBound: f32 = 1.0 / 0.0
        for _step in 0..k {
            let best: f32 = SamplersExt.findNextHighest(logits, vocabSize: vocabSize, prevBound: prevBound)
            if best == negInf {
                break
            }
            kth = best
            prevBound = best
        }
        if kth == negInf {
            return false
        }
        for i in 0..vocabSize {
            let v: f32 = logits[i]
            if !(v == v && v >= kth) {
                logits[i] = negInf
            }
        }
        true
    }

    private static fun drawFromProbs(_ logits: Span<f32>, _ probs: Span<f32>, vocabSize: usize, target: f32) -> SampledToken
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        var cdf: f32 = 0.0
        var lastValid: usize = 0
        var hasValid = false
        for i in 0..vocabSize {
            let p: f32 = probs[i]
            if p > 0.0 {
                lastValid = i
                hasValid = true
                cdf += p
                if cdf >= target {
                    return SampledToken(hasToken: true, tokenId: i, logit: logits[i])
                }
            }
        }
        hasValid ? SampledToken(hasToken: true, tokenId: lastValid, logit: logits[lastValid]) : SampledToken(hasToken: false, tokenId: 0, logit: negInf)
    }

    /// Fail-closed temperature categorical sampler: scales finite logits by `1 / temperature`, applies softmax,
    /// and draws via `uniformUnit` (`0.0 <= u < 1.0`). Refuses all-banned/NaN rows (`hasToken == false`).
    pub static fun sampleTemperature(
        _ logits: Span<f32>,
        vocabSize: usize,
        temperature: f32,
        uniformUnit: f32,
        probsScratch: inout Span<f32>
    ) -> SampledToken
    spec { effects no_alloc, no_recursion } {
        let negInf: f32 = -1.0 / 0.0
        if vocabSize == 0 || vocabSize > logits.count || vocabSize > probsScratch.count {
            return SampledToken(hasToken: false, tokenId: 0, logit: negInf)
        }
        if temperature <= 0.0 {
            return VerifiedSampler.argmaxChecked(logits, count: vocabSize)
        }
        let invT: f32 = 1.0 / temperature
        let vInvT = Simd4<f32>.splat(invT)
        let vNegInf = Simd4<f32>.splat(negInf)
        var i: usize = 0
        while i +% 4 <= vocabSize limit 262_144 {
            // FMAXNM(NaN, -inf) == -inf; finite x * invT stays finite; (-inf) * invT == -inf.
            let sanitized = Simd4<f32>.load(logits, at: i).max(vNegInf)
            sanitized.mul(vInvT).store(&probsScratch, at: i)
            i +%= 4
        }
        while i < vocabSize limit 4 {
            let v: f32 = logits[i]
            probsScratch[i] = (v == v && v > negInf) ? (v * invT) : negInf
            i +%= 1
        }
        if !NnOps.softmaxInPlace(&probsScratch, count: vocabSize) {
            return SampledToken(hasToken: false, tokenId: 0, logit: negInf)
        }
        let target: f32 = FloatMath.clamp(uniformUnit, lower: 0.0, upper: 0.999999)
        SamplersExt.drawFromProbs(logits, probsScratch, vocabSize: vocabSize, target: target)
    }
}

test "SamplersExt DRY Z-algorithm, repetition penalties, Top-K, Min-P and fail-closed temperature sampling" {
    // 1. DRY penalty on repeated phrase [1, 2, 3, 4, 1, 2, 3] => token 4 extends length-3 match
    var logits = Span<f32>(stack: 8)
    for i in 0..8 {
        logits[i] = 2.0
    }
    var hist = Span<u32>(stack: 7)
    hist[0] = 1
    hist[1] = 2
    hist[2] = 3
    hist[3] = 4
    hist[4] = 1
    hist[5] = 2
    hist[6] = 3
    var breakers = Span<u32>(stack: 1)
    breakers[0] = 7
    var zBuf = Span<u32>(stack: 16)
    expect(SamplersExt.applyDryPenalty(&logits, vocabSize: 8, hist, histLen: 7, window: 16, multiplier: 0.8, base: 1.75, allowedLength: 2, breakers, breakerCount: 1, &zBuf))
    // Match length = 3, allowed = 2 => penalty = 0.8 * 1.75^1 = 1.4 => logit[4] = 2.0 - 1.4 = 0.6
    expect(FloatMath.abs(logits[4] - 0.6) < 0.01 && logits[5] == 2.0)

    // 2. Repetition/frequency/presence penalty
    var cnts = Span<u32>(stack: 8)
    expect(SamplersExt.applyRepetitionPenalties(&logits, vocabSize: 8, hist, histLen: 7, repeatPenalty: 1.25, freqPenalty: 0.1, presPenalty: 0.2, &cnts))
    expect(logits[1] < logits[5])

    // 3. Top-K & Min-P & fail-closed temperature draw
    var row = Span<f32>(stack: 4)
    row[0] = 0.1
    row[1] = 4.0
    row[2] = 3.5
    row[3] = -2.0
    expect(SamplersExt.applyTopK(&row, vocabSize: 4, k: 2))
    expect(!VerifiedSampler.isSelectableLogit(row[0]) && !VerifiedSampler.isSelectableLogit(row[3]))
    var probs = Span<f32>(stack: 4)
    expect(SamplersExt.applyMinP(&row, vocabSize: 4, minP: 0.1, &probs))
    let draw: SampledToken = SamplersExt.sampleTemperature(row, vocabSize: 4, temperature: 0.8, uniformUnit: 0.1, &probs)
    expect(draw.hasToken && (draw.tokenId == 1 || draw.tokenId == 2))

    // 4. All-banned row STILL refuses cleanly under temperature sampling (Basalt §3.1)
    var allBan = Span<f32>(stack: 3)
    allBan[0] = -1.0 / 0.0
    allBan[1] = -1.0 / 0.0
    allBan[2] = 0.0 / 0.0
    expect(!SamplersExt.sampleTemperature(allBan, vocabSize: 3, temperature: 1.0, uniformUnit: 0.5, &probs).hasToken)
}
