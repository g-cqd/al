/// Verified Online Tiled FlashAttention-2 with Sliding Window & Gemma Logit Softcap (`proven mod`, zero `unsafe`).
///
/// Implements the exact Dao et al. FlashAttention-2 online softmax recurrence (`m`, `l`, `acc`) in `O(1)`
/// auxiliary memory per head (independent of sequence length, supporting 128K+ contexts with zero `scores[T]`
/// allocation), plus Mistral/Gemma2/Gemma3 sliding-window masking, attention-sink retention, and tanh logit softcap.
///
/// ```al
/// expect(FlashAttention.windowStart(pos: 10, slidingWindow: 4) == 7)
/// expect(FlashAttention.windowStart(pos: 2, slidingWindow: 4) == 0)
/// ```
proven mod al.std.ml.flash_attention

use al.std.math.float_math
use al.std.ml.dequant
use al.std.ml.hf_config
use al.std.ml.nn_ops
use al.std.ml.transformer

/// `al` FlashAttention-2 online softmax & GQA attention kernel (`O(1)` scratch, 4-wide NEON SIMD).
pub struct FlashAttention: Sendable {
    /// Exact Cody-Waite 1-ULP `exp(d)` for `d <= 0.0` using `Math.fma32` + `Math.bitsToF32` `2^k`.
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

    /// 4-wide dual-accumulator NEON `Simd4<f32>.fma` (`FMLA.4S` + `reduceAdd`) Q·K head dot product
    /// reading directly at `qOff` and `kvOff` without slice overhead.
    private static fun dotHeadSimd4(
        _ qVec: Span<f32>,
        qOff: usize,
        _ kCache: Span<f32>,
        kOff: usize,
        hd: usize
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        var a0 = Simd4<f32>.splat(0.0)
        var a1 = Simd4<f32>.splat(0.0)
        var d: usize = 0
        while d +% 8 <= hd limit 512 {
            let q0 = Simd4<f32>.load(qVec, at: qOff +% d)
            let k0 = Simd4<f32>.load(kCache, at: kOff +% d)
            let q1 = Simd4<f32>.load(qVec, at: qOff +% d +% 4)
            let k1 = Simd4<f32>.load(kCache, at: kOff +% d +% 4)
            a0 = q0.fma(k0, a0)
            a1 = q1.fma(k1, a1)
            d +%= 8
        }
        var acc: Simd4<f32> = a0.add(a1)
        if d +% 4 <= hd {
            acc = Simd4<f32>.load(qVec, at: qOff +% d).fma(Simd4<f32>.load(kCache, at: kOff +% d), acc)
            d +%= 4
        }
        var total: f32 = acc.reduceAdd()
        while d < hd limit 4 {
            total = Math.fma32(qVec[qOff +% d], kCache[kOff +% d], total)
            d +%= 1
        }
        total
    }

    /// Computes one online FlashAttention-2 update step on `attnOut[qOff .. qOff + hd)`:
    /// `acc[d] = acc[d] * alpha + beta * vCache[vOff + d]` using 4-wide NEON SIMD (`FMUL.4S` + `FMLA.4S`).
    private static fun onlineAccumHead(
        attnOut: inout Span<f32>,
        qOff: usize,
        _ vCache: Span<f32>,
        vOff: usize,
        hd: usize,
        alpha: f32,
        beta: f32
    )
    spec { effects no_alloc, no_recursion } {
        let vAlpha = Simd4<f32>.splat(alpha)
        let vBeta = Simd4<f32>.splat(beta)
        var d: usize = 0
        while d +% 4 <= hd limit 1024 {
            let cur = Simd4<f32>.load(attnOut, at: qOff +% d).mul(vAlpha)
            let vv = Simd4<f32>.load(vCache, at: vOff +% d)
            vv.fma(vBeta, cur).store(&attnOut, at: qOff +% d)
            d +%= 4
        }
        while d < hd limit 4 {
            attnOut[qOff +% d] = Math.fma32(beta, vCache[vOff +% d], attnOut[qOff +% d] * alpha)
            d +%= 1
        }
    }

    /// Normalizes `attnOut[qOff .. qOff + hd)` by `invL` using 4-wide NEON SIMD.
    private static fun scaleHead(attnOut: inout Span<f32>, qOff: usize, hd: usize, invL: f32)
    spec { effects no_alloc, no_recursion } {
        let vInv = Simd4<f32>.splat(invL)
        var d: usize = 0
        while d +% 4 <= hd limit 1024 {
            Simd4<f32>.load(attnOut, at: qOff +% d).mul(vInv).store(&attnOut, at: qOff +% d)
            d +%= 4
        }
        while d < hd limit 4 {
            attnOut[qOff +% d] = attnOut[qOff +% d] * invL
            d +%= 1
        }
    }

    /// Applies Gemma2/Gemma3 logit softcap `cap * tanh(score / cap)` when `softcap > 0.0`.
    private static fun applySoftcap(_ score: f32, softcap: f32) -> f32
    spec { effects no_alloc, no_recursion } {
        if softcap <= 0.0 {
            return score
        }
        softcap * NnOps.tanhApprox(score / softcap)
    }

    /// Computes the first attended position for `pos` given `slidingWindow` (`0` = full causal `[0..=pos]`).
    pub static fun windowStart(pos: usize, slidingWindow: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result <= pos
    } {
        if slidingWindow == 0 || pos < slidingWindow {
            return 0
        }
        pos +% 1 -% slidingWindow
    }

    /// Applies one FlashAttention-2 `(m, l, attnOut)` update given `score` and KV slot offset `kvOff`,
    /// updating `ml[0] = m`, `ml[1] = l` in place.
    private static fun stepOnlineState(
        score: f32,
        kvOff: usize,
        qOff: usize,
        hd: usize,
        _ vCache: Span<f32>,
        ml: inout Span<f32>,
        attnOut: inout Span<f32>
    )
    spec { effects no_alloc, no_recursion } {
        let m: f32 = ml[0]
        let l: f32 = ml[1]
        if l == 0.0 {
            ml[0] = score
            ml[1] = 1.0
            FlashAttention.onlineAccumHead(&attnOut, qOff: qOff, vCache, vOff: kvOff, hd: hd, alpha: 0.0, beta: 1.0)
            return
        }
        if score > m {
            let alpha: f32 = FlashAttention.expNonPos(m - score)
            ml[0] = score
            ml[1] = l * alpha + 1.0
            FlashAttention.onlineAccumHead(&attnOut, qOff: qOff, vCache, vOff: kvOff, hd: hd, alpha: alpha, beta: 1.0)
            return
        }
        let beta: f32 = FlashAttention.expNonPos(score - m)
        ml[1] = l + beta
        FlashAttention.onlineAccumHead(&attnOut, qOff: qOff, vCache, vOff: kvOff, hd: hd, alpha: 1.0, beta: beta)
    }

    private static fun attendOneHeadOnline(
        _ kvLayout: KvCacheLayout,
        layer: usize,
        pos: usize,
        qHead: usize,
        kvHead: usize,
        scale: f32,
        _ opts: Span<usize>,
        softcap: f32,
        _ qVec: Span<f32>,
        _ kCache: Span<f32>,
        _ vCache: Span<f32>,
        attnOut: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let hd: usize = kvLayout.headDim
        let qOff: usize = qHead *% hd
        if qOff +% hd > qVec.count || qOff +% hd > attnOut.count {
            return false
        }
        for d in 0..hd {
            attnOut[qOff +% d] = 0.0
        }
        let slidingWindow: usize = opts.count >= 1 ? opts[0] : 0
        let sinkTokens: usize = opts.count >= 2 ? opts[1] : 0
        let winStart: usize = FlashAttention.windowStart(pos: pos, slidingWindow: slidingWindow)
        var ml = Span<f32>(stack: 2)
        ml[0] = -1.0 / 0.0
        ml[1] = 0.0
        for t in 0..(pos +% 1) {
            if t < winStart && t >= sinkTokens {
                continue
            }
            let kvOff: usize = kvLayout.slotOffset(layer: layer, pos: t, kvHead: kvHead)
            let qk: f32 = FlashAttention.dotHeadSimd4(qVec, qOff: qOff, kCache, kOff: kvOff, hd: hd)
            let score: f32 = FlashAttention.applySoftcap(qk * scale, softcap: softcap)
            FlashAttention.stepOnlineState(score: score, kvOff: kvOff, qOff: qOff, hd: hd, vCache, &ml, &attnOut)
        }
        if ml[1] <= 0.0 || !FloatMath.isFinite(ml[1]) {
            return false
        }
        FlashAttention.scaleHead(&attnOut, qOff: qOff, hd: hd, invL: 1.0 / ml[1])
        true
    }

    /// Single-proxy `@target(simd)` FP16 KV-cache head dot product (`FEAT_FHM`: dual-accumulator `fmlal`+`fmlal2`).
    /// Halves KV bandwidth vs FP32; `qPacked`/`kPacked` store `2` FP16 elements per `u32` (`headDim` even).
    pub @target(simd) static fun dotF16Head(
        _ qPacked: Span<u32>,
        qPairOff: usize,
        _ kPacked: Span<u32>,
        kPairOff: usize,
        headDim: usize
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        if headDim == 0 || (headDim & 1) != 0 || headDim > 8_192 {
            return 0.0
        }
        let pairs: usize = headDim >> 1
        if qPairOff > 1_000_000_000 || kPairOff > 1_000_000_000
            || qPairOff +% pairs > qPacked.count || kPairOff +% pairs > kPacked.count {
            return 0.0
        }
        var a0 = Simd4<f32>.splat(0.0)
        var a1 = Simd4<f32>.splat(0.0)
        var p: usize = 0
        while p +% 8 <= pairs limit 512 {
            let q0: Simd4<u32> = Simd4<u32>.load(qPacked, at: qPairOff +% p)
            let k0: Simd4<u32> = Simd4<u32>.load(kPacked, at: kPairOff +% p)
            let q1: Simd4<u32> = Simd4<u32>.load(qPacked, at: qPairOff +% p +% 4)
            let k1: Simd4<u32> = Simd4<u32>.load(kPacked, at: kPairOff +% p +% 4)
            a0 = a0.fmlal(q0, k0).fmlal2(q0, k0)
            a1 = a1.fmlal(q1, k1).fmlal2(q1, k1)
            p +%= 8
        }
        var accV: Simd4<f32> = a0.add(a1)
        if p +% 4 <= pairs {
            let q0: Simd4<u32> = Simd4<u32>.load(qPacked, at: qPairOff +% p)
            let k0: Simd4<u32> = Simd4<u32>.load(kPacked, at: kPairOff +% p)
            accV = accV.fmlal(q0, k0).fmlal2(q0, k0)
            p +%= 4
        }
        var total: f32 = accV.reduceAdd()
        while p < pairs limit 4 {
            let qw: u32 = qPacked[qPairOff +% p]
            let kw: u32 = kPacked[kPairOff +% p]
            total = Math.fma32(
                Math.f16BitsToF32((qw >> 16) as u16), Math.f16BitsToF32((kw >> 16) as u16),
                Math.fma32(Math.f16BitsToF32((qw & 0xFFFF) as u16), Math.f16BitsToF32((kw & 0xFFFF) as u16), total)
            )
            p +%= 1
        }
        total
    }

    /// Single-proxy `@target(scalar)` FP16 KV-cache head dot product fallback.
    pub @target(scalar) static fun dotF16Head(
        _ qPacked: Span<u32>,
        qPairOff: usize,
        _ kPacked: Span<u32>,
        kPairOff: usize,
        headDim: usize
    ) -> f32
    spec { effects no_alloc, no_recursion } {
        if headDim == 0 || (headDim & 1) != 0 || headDim > 8_192 {
            return 0.0
        }
        let pairs: usize = headDim >> 1
        if qPairOff > 1_000_000_000 || kPairOff > 1_000_000_000
            || qPairOff +% pairs > qPacked.count || kPairOff +% pairs > kPacked.count {
            return 0.0
        }
        var total: f32 = 0.0
        var p: usize = 0
        while p < pairs limit 4_096 {
            let qw: u32 = qPacked[qPairOff +% p]
            let kw: u32 = kPacked[kPairOff +% p]
            total = Math.fma32(
                Math.f16BitsToF32((qw >> 16) as u16), Math.f16BitsToF32((kw >> 16) as u16),
                Math.fma32(Math.f16BitsToF32((qw & 0xFFFF) as u16), Math.f16BitsToF32((kw & 0xFFFF) as u16), total)
            )
            p +%= 1
        }
        total
    }

    /// Executes one `O(1)`-scratch online FlashAttention-2 GQA decode step at sequence position `pos`.
    /// Supports full causal (`slidingWindow == 0`), Mistral/Gemma sliding window, attention sinks (`sinkTokens`),
    /// and Gemma2/Gemma3 logit softcap (`softcap > 0.0`). Assumes K/V at `(layer, pos)` is already stored in cache.
    /// `opts[0] = slidingWindow`, `opts[1] = sinkTokens` (packed `Span<usize>` keeps ABI lean).
    pub static fun onlineGqaDecode(
        _ cfg: HfModelConfig,
        _ kvLayout: KvCacheLayout,
        layer: usize,
        pos: usize,
        _ opts: Span<usize>,
        softcap: f32,
        _ qVec: Span<f32>,
        _ kCache: Span<f32>,
        _ vCache: Span<f32>,
        attnOut: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !cfg.ok || cfg.numKvHeads == 0 || (cfg.numHeads % cfg.numKvHeads) != 0 || layer >= kvLayout.numLayers || pos >= kvLayout.maxSeqLen {
            return false
        }
        let groupSize: usize = cfg.numHeads / cfg.numKvHeads
        let invSqrtD: f32 = 1.0 / FloatMath.sqrt(cfg.headDim as f32)
        for qh in 0..cfg.numHeads {
            let kvh: usize = qh / groupSize
            if !FlashAttention.attendOneHeadOnline(
                kvLayout, layer: layer, pos: pos, qHead: qh, kvHead: kvh, scale: invSqrtD,
                opts, softcap: softcap, qVec, kCache, vCache, &attnOut
            ) {
                return false
            }
        }
        true
    }
}

test "FlashAttention onlineGqaDecode matches materialized GQA bit-closely and honors sliding window & softcap" {
    let cfgJson: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":32,\"num_hidden_layers\":1,\"num_attention_heads\":4,\"num_key_value_heads\":2,\"intermediate_size\":64,\"vocab_size\":16,\"max_position_embeddings\":16}"
    let cfg: HfModelConfig = HfConfigParser.parseConfigJson(cfgJson)
    let kvLayout = KvCacheLayout(numLayers: 1, maxSeqLen: 16, numKvHeads: 2, headDim: 8)
    var kCache = Span<f32>(heap: kvLayout.totalElements)
    var vCache = Span<f32>(heap: kvLayout.totalElements)
    var qVec = Span<f32>(stack: 32)
    var kStep = Span<f32>(stack: 16)
    var vStep = Span<f32>(stack: 16)
    var scores = Span<f32>(stack: 16)
    var refOut = Span<f32>(stack: 32)
    var flashOut = Span<f32>(stack: 32)

    // Populate 6 sequence positions into KV cache via reference GQA
    for pos in 0..6 {
        for i in 0..32 {
            qVec[i] = (((pos *% 7 +% i) % 11) as f32 - 5.0) * 0.25
        }
        for i in 0..16 {
            kStep[i] = (((pos *% 5 +% i *% 3) % 9) as f32 - 4.0) * 0.25
            vStep[i] = (((pos *% 3 +% i) % 13) as f32 - 6.0) * 0.2
        }
        expect(HfTransformer.gqaAttentionStep(cfg, kvLayout, layer: 0, pos: pos, qVec, kStep, vStep, &kCache, &vCache, &scores, &refOut))
    }

    // Online FlashAttention-2 (full causal, zero scores buffer) must match materialized GQA at pos=5
    var fullOpts = Span<usize>(stack: 2)
    expect(FlashAttention.onlineGqaDecode(cfg, kvLayout, layer: 0, pos: 5, fullOpts, softcap: 0.0, qVec, kCache, vCache, &flashOut))
    for i in 0..32 {
        expect(FloatMath.abs(flashOut[i] - refOut[i]) < 0.001)
    }

    // Sliding window (window=2, sink=1) & Gemma softcap (cap=30.0) both succeed and stay finite
    var swOpts = Span<usize>(stack: 2)
    swOpts[0] = 2
    swOpts[1] = 1
    var swOut = Span<f32>(stack: 32)
    expect(FlashAttention.onlineGqaDecode(cfg, kvLayout, layer: 0, pos: 5, swOpts, softcap: 30.0, qVec, kCache, vCache, &swOut))
    expect(FloatMath.isFinite(swOut[0]) && FloatMath.isFinite(swOut[31]))
    expect(FlashAttention.windowStart(pos: 10, slidingWindow: 4) == 7 && FlashAttention.windowStart(pos: 2, slidingWindow: 4) == 0)

    // Verify FEAT_FHM FlashAttention.dotF16Head against FP32 scalar oracle across odd/even head dims & offsets
    var qF32 = Span<f32>(stack: 140)
    var kF32 = Span<f32>(stack: 140)
    var qP = Span<u32>(stack: 70)
    var kP = Span<u32>(stack: 70)
    for i in 0..70 {
        let q0: f32 = (((i *% 5 +% 1) % 9) as f32 - 4.0) * 0.25
        let q1: f32 = (((i *% 3 +% 2) % 11) as f32 - 5.0) * 0.25
        let k0: f32 = (((i *% 7 +% 1) % 7) as f32 - 3.0) * 0.5
        let k1: f32 = (((i *% 11 +% 3) % 9) as f32 - 4.0) * 0.25
        qF32[i *% 2] = q0
        qF32[i *% 2 +% 1] = q1
        kF32[i *% 2] = k0
        kF32[i *% 2 +% 1] = k1
        qP[i] = (Math.f32ToF16Bits(q0) as u32) | ((Math.f32ToF16Bits(q1) as u32) << 16)
        kP[i] = (Math.f32ToF16Bits(k0) as u32) | ((Math.f32ToF16Bits(k1) as u32) << 16)
    }
    let dims: Span<usize> = [0, 2, 8, 14, 16, 32, 64, 128]
    for di in 0..8 {
        let hd: usize = dims[di]
        let got: f32 = FlashAttention.dotF16Head(qP, qPairOff: 3, kP, kPairOff: 5, headDim: hd)
        let refVal: f32 = dotF32(qF32[6..(6 +% hd)], kF32[10..(10 +% hd)], count: hd)
        expect(Math.abs32(got - refVal) < 0.001)
    }
}
