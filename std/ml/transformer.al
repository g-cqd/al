/// Verified Hugging Face Transformer Decoder Block, Grouped-Query Attention (GQA), KV Cache & Autoregressive Forward Pass
/// (`proven mod`, zero `unsafe`, zero heap allocation inside hot forward loops).
///
/// Implements the exact Pre-Norm architecture shared by Llama, Qwen2/Qwen3, Mistral, Gemma, and SmolLM2:
/// `RMSNorm -> Q/K/V Projections -> NeoX RoPE(Q, K, pos) -> KV Cache Write -> Causal GQA -> O Projection + Residual -> RMSNorm -> SwiGLU/GeGLU MLP + Residual`.
///
/// ```al
/// let kv = KvCacheLayout(numLayers: 2, maxSeqLen: 16, numKvHeads: 4, headDim: 64)
/// expect(kv.totalElements == 8192 && kv.slotOffset(layer: 1, pos: 0, kvHead: 0) == 4096)
/// ```
proven mod al.std.ml.transformer

use al.std.intrinsics.accel
use al.std.math.float_math
use al.std.ml.dequant
use al.std.ml.hf_config
use al.std.ml.nn_ops
use al.std.ml.rope
use al.std.ml.sampling_spec

/// Layout descriptor for a layer-major `[numLayers, maxSeqLen, numKvHeads, headDim]` KV cache.
pub struct KvCacheLayout: Sendable {
    /// Number of transformer layers owning KV slots.
    pub let numLayers: usize
    /// Maximum sequence length (`capacity`).
    pub let maxSeqLen: usize
    /// Number of key/value heads per layer (`num_key_value_heads`).
    pub let numKvHeads: usize
    /// Width of one attention head (`head_dim`).
    pub let headDim: usize

    /// Total `f32` elements required for ONE cache plane (either K or V).
    pub var totalElements: usize spec { effects no_alloc, no_recursion } {
        self.numLayers *% self.maxSeqLen *% self.numKvHeads *% self.headDim
    }

    /// Flat element offset for `(layer, pos, kvHead)` inside a K or V cache plane.
    pub fun slotOffset(layer: usize, pos: usize, kvHead: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires layer < self.numLayers && pos < self.maxSeqLen && kvHead < self.numKvHeads
    } {
        let posStride: usize = self.numKvHeads *% self.headDim
        let layerStride: usize = self.maxSeqLen *% posStride
        layer *% layerStride +% pos *% posStride +% kvHead *% self.headDim
    }
}

/// Flat single-arena activation scratch layout (`[norm, q, k, v, attn, gate, up, scores]`) for zero-alloc forward passes.
pub struct HfScratchLayout: Sendable {
    /// Offset of normalized hidden state (`hiddenSize`).
    pub let normOff: usize
    /// Offset of query projection (`qDim = numHeads * headDim`).
    pub let qOff: usize
    /// Offset of key projection (`kvDim = numKvHeads * headDim`).
    pub let kOff: usize
    /// Offset of value projection (`kvDim`).
    pub let vOff: usize
    /// Offset of GQA attention output (`qDim`).
    pub let attnOff: usize
    /// Offset of MLP gate projection (`intermediateSize`).
    pub let gateOff: usize
    /// Offset of MLP up projection (`intermediateSize`).
    pub let upOff: usize
    /// Offset of per-head attention scores (`maxSeqLen`).
    pub let scoresOff: usize
    /// Total `f32` scratch elements required.
    pub let totalElements: usize

    /// Computes exact non-overlapping scratch offsets for `(cfg, maxSeqLen)`.
    pub static fun forConfig(_ cfg: HfModelConfig, maxSeqLen: usize) -> HfScratchLayout
    spec { effects no_alloc, no_recursion } {
        let h: usize = cfg.hiddenSize
        let qDim: usize = cfg.numHeads *% cfg.headDim
        let kvDim: usize = cfg.numKvHeads *% cfg.headDim
        let m: usize = cfg.intermediateSize
        let oQ: usize = h
        let oK: usize = oQ +% qDim
        let oV: usize = oK +% kvDim
        let oAttn: usize = oV +% kvDim
        let oGate: usize = oAttn +% qDim
        let oUp: usize = oGate +% m
        let oScores: usize = oUp +% m
        let tot: usize = oScores +% maxSeqLen
        HfScratchLayout(
            normOff: 0, qOff: oQ, kOff: oK, vOff: oV, attnOff: oAttn,
            gateOff: oGate, upOff: oUp, scoresOff: oScores, totalElements: tot
        )
    }
}

/// Weight offsets (in `f32` elements) for one Hugging Face decoder layer inside a flat parameter buffer.
pub struct HfLayerOffsets: Sendable {
    /// `model.layers.L.input_layernorm.weight` (`[hiddenSize]`).
    pub let inputNorm: usize
    /// `model.layers.L.self_attn.q_proj.weight` (`[numHeads * headDim, hiddenSize]`).
    pub let qProj: usize
    /// `model.layers.L.self_attn.k_proj.weight` (`[numKvHeads * headDim, hiddenSize]`).
    pub let kProj: usize
    /// `model.layers.L.self_attn.v_proj.weight` (`[numKvHeads * headDim, hiddenSize]`).
    pub let vProj: usize
    /// `model.layers.L.self_attn.o_proj.weight` (`[hiddenSize, numHeads * headDim]`).
    pub let oProj: usize
    /// `model.layers.L.post_attention_layernorm.weight` (`[hiddenSize]`).
    pub let postNorm: usize
    /// `model.layers.L.mlp.gate_proj.weight` (`[intermediateSize, hiddenSize]`).
    pub let gateProj: usize
    /// `model.layers.L.mlp.up_proj.weight` (`[intermediateSize, hiddenSize]`).
    pub let upProj: usize
    /// `model.layers.L.mlp.down_proj.weight` (`[hiddenSize, intermediateSize]`).
    pub let downProj: usize

    /// Total `f32` elements consumed by one tightly packed decoder layer.
    pub static fun layerWeightCount(_ cfg: HfModelConfig) -> usize
    spec { effects no_alloc, no_recursion } {
        let h: usize = cfg.hiddenSize
        let qDim: usize = cfg.numHeads *% cfg.headDim
        let kvDim: usize = cfg.numKvHeads *% cfg.headDim
        let m: usize = cfg.intermediateSize
        h +% qDim *% h +% kvDim *% h +% kvDim *% h +% h *% qDim +% h +% m *% h +% m *% h +% h *% m
    }

    /// Computes tightly packed layer offsets for layer `layerIdx` given model `cfg` starting at `baseOffset`.
    pub static fun packed(_ cfg: HfModelConfig, baseOffset: usize, layerIdx: usize) -> HfLayerOffsets
    spec { effects no_alloc, no_recursion } {
        let h: usize = cfg.hiddenSize
        let qDim: usize = cfg.numHeads *% cfg.headDim
        let kvDim: usize = cfg.numKvHeads *% cfg.headDim
        let m: usize = cfg.intermediateSize
        let b: usize = baseOffset +% layerIdx *% HfLayerOffsets.layerWeightCount(cfg)
        let oQ: usize = b +% h
        let oK: usize = oQ +% qDim *% h
        let oV: usize = oK +% kvDim *% h
        let oO: usize = oV +% kvDim *% h
        let oPN: usize = oO +% h *% qDim
        let oGate: usize = oPN +% h
        let oUp: usize = oGate +% m *% h
        let oDown: usize = oUp +% m *% h
        HfLayerOffsets(
            inputNorm: b, qProj: oQ, kProj: oK, vProj: oV, oProj: oO,
            postNorm: oPN, gateProj: oGate, upProj: oUp, downProj: oDown
        )
    }
}

/// `al` Hugging Face Transformer decoder engine (Llama / Qwen2 / Qwen3 / Mistral / Gemma / SmolLM2).
pub struct HfTransformer: Sendable {
    private static fun writeKvSlot(
        _ kvLayout: KvCacheLayout, layer: usize, pos: usize, _ kVec: Span<f32>, _ vVec: Span<f32>,
        kCache: inout Span<f32>, vCache: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let hd: usize = kvLayout.headDim
        let kvDim: usize = kvLayout.numKvHeads *% hd
        if layer >= kvLayout.numLayers || pos >= kvLayout.maxSeqLen || kvDim > kVec.count || kvDim > vVec.count {
            return false
        }
        for kvh in 0..kvLayout.numKvHeads {
            let dstOff: usize = kvLayout.slotOffset(layer: layer, pos: pos, kvHead: kvh)
            let srcOff: usize = kvh *% hd
            if dstOff +% hd > kCache.count || dstOff +% hd > vCache.count {
                return false
            }
            var d: usize = 0
            while d +% 8 <= hd limit 512 {
                Simd4<f32>.load(kVec, at: srcOff +% d).store(&kCache, at: dstOff +% d)
                Simd4<f32>.load(kVec, at: srcOff +% d +% 4).store(&kCache, at: dstOff +% d +% 4)
                Simd4<f32>.load(vVec, at: srcOff +% d).store(&vCache, at: dstOff +% d)
                Simd4<f32>.load(vVec, at: srcOff +% d +% 4).store(&vCache, at: dstOff +% d +% 4)
                d +%= 8
            }
            if d +% 4 <= hd {
                Simd4<f32>.load(kVec, at: srcOff +% d).store(&kCache, at: dstOff +% d)
                Simd4<f32>.load(vVec, at: srcOff +% d).store(&vCache, at: dstOff +% d)
                d +%= 4
            }
            while d < hd limit 4 {
                kCache[dstOff +% d] = kVec[srcOff +% d]
                vCache[dstOff +% d] = vVec[srcOff +% d]
                d +%= 1
            }
        }
        true
    }

    private static fun computeHeadScores(
        _ kvLayout: KvCacheLayout, layer: usize, pos: usize, qHead: usize, kvHead: usize, scale: f32,
        _ qVec: Span<f32>, _ kCache: Span<f32>, scores: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let hd: usize = kvLayout.headDim
        let qOff: usize = qHead *% hd
        let seqLen: usize = pos +% 1
        if seqLen > scores.count || qOff +% hd > qVec.count {
            return false
        }
        let qSlice: Span<f32> = qVec[qOff..(qOff +% hd)]
        for t in 0..seqLen {
            let kOff: usize = kvLayout.slotOffset(layer: layer, pos: t, kvHead: kvHead)
            let kSlice: Span<f32> = kCache[kOff..(kOff +% hd)]
            scores[t] = AlAccel.dotF32(qSlice, kSlice, count: hd) * scale
        }
        NnOps.softmaxInPlace(&scores, count: seqLen)
    }

    private static fun accumulateHeadValues(
        _ kvLayout: KvCacheLayout, layer: usize, pos: usize, qHead: usize, kvHead: usize,
        _ scores: Span<f32>, _ vCache: Span<f32>, attnOut: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let hd: usize = kvLayout.headDim
        let qOff: usize = qHead *% hd
        let seqLen: usize = pos +% 1
        if seqLen > scores.count || qOff +% hd > attnOut.count {
            return false
        }
        let vZero = Simd4<f32>.splat(0.0)
        var z: usize = 0
        while z +% 4 <= hd limit 1024 {
            vZero.store(&attnOut, at: qOff +% z)
            z +%= 4
        }
        while z < hd limit 4 {
            attnOut[qOff +% z] = 0.0
            z +%= 1
        }
        for t in 0..seqLen {
            let w: f32 = scores[t]
            let vw = Simd4<f32>.splat(w)
            let vOff: usize = kvLayout.slotOffset(layer: layer, pos: t, kvHead: kvHead)
            var d: usize = 0
            while d +% 8 <= hd limit 512 {
                let c0 = Simd4<f32>.load(attnOut, at: qOff +% d)
                let c1 = Simd4<f32>.load(attnOut, at: qOff +% d +% 4)
                Simd4<f32>.load(vCache, at: vOff +% d).fma(vw, c0).store(&attnOut, at: qOff +% d)
                Simd4<f32>.load(vCache, at: vOff +% d +% 4).fma(vw, c1).store(&attnOut, at: qOff +% d +% 4)
                d +%= 8
            }
            if d +% 4 <= hd {
                let c0 = Simd4<f32>.load(attnOut, at: qOff +% d)
                Simd4<f32>.load(vCache, at: vOff +% d).fma(vw, c0).store(&attnOut, at: qOff +% d)
                d +%= 4
            }
            while d < hd limit 4 {
                attnOut[qOff +% d] = Math.fma32(w, vCache[vOff +% d], attnOut[qOff +% d])
                d +%= 1
            }
        }
        true
    }

    /// Executes one causal Grouped-Query Attention (GQA/MQA/MHA) decode step at sequence position `pos`.
    /// Writes rotated `kVec` and `vVec` into `kCache`/`vCache` at `(layer, pos)` before attending over `0..=pos`.
    pub static fun gqaAttentionStep(
        _ cfg: HfModelConfig, _ kvLayout: KvCacheLayout, layer: usize, pos: usize,
        _ qVec: Span<f32>, _ kVec: Span<f32>, _ vVec: Span<f32>,
        kCache: inout Span<f32>, vCache: inout Span<f32>,
        scores: inout Span<f32>, attnOut: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        if !cfg.ok || cfg.numKvHeads == 0 || (cfg.numHeads % cfg.numKvHeads) != 0 {
            return false
        }
        if !HfTransformer.writeKvSlot(kvLayout, layer: layer, pos: pos, kVec, vVec, &kCache, &vCache) {
            return false
        }
        let groupSize: usize = cfg.numHeads / cfg.numKvHeads
        let invSqrtD: f32 = 1.0 / Math.sqrt32(cfg.headDim as f32)
        for qh in 0..cfg.numHeads {
            let kvh: usize = qh / groupSize
            if !HfTransformer.computeHeadScores(kvLayout, layer: layer, pos: pos, qHead: qh, kvHead: kvh, scale: invSqrtD, qVec, kCache, &scores) {
                return false
            }
            if !HfTransformer.accumulateHeadValues(kvLayout, layer: layer, pos: pos, qHead: qh, kvHead: kvh, scores, vCache, &attnOut) {
                return false
            }
        }
        true
    }

    private static fun projectQKV(
        _ cfg: HfModelConfig, _ weights: Span<f32>, _ lo: HfLayerOffsets,
        pos: usize, _ invFreq: Span<f32>, _ normBuf: Span<f32>,
        scratch: inout Span<f32>, _ sc: HfScratchLayout
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let h: usize = cfg.hiddenSize
        let qDim: usize = cfg.numHeads *% cfg.headDim
        let kvDim: usize = cfg.numKvHeads *% cfg.headDim
        var qBuf: Span<f32> = scratch[sc.qOff..(sc.qOff +% qDim)]
        var kBuf: Span<f32> = scratch[sc.kOff..(sc.kOff +% kvDim)]
        var vBuf: Span<f32> = scratch[sc.vOff..(sc.vOff +% kvDim)]
        let ok: bool = NnOps.matVecF32(weights, wOffset: lo.qProj, normBuf, rows: qDim, cols: h, &qBuf)
            && NnOps.matVecF32(weights, wOffset: lo.kProj, normBuf, rows: kvDim, cols: h, &kBuf)
            && NnOps.matVecF32(weights, wOffset: lo.vProj, normBuf, rows: kvDim, cols: h, &vBuf)
        ok && RotaryEmbedding.applyNeoX(&qBuf, numHeads: cfg.numHeads, headDim: cfg.headDim, pos: pos, invFreq)
            && RotaryEmbedding.applyNeoX(&kBuf, numHeads: cfg.numKvHeads, headDim: cfg.headDim, pos: pos, invFreq)
    }

    private static fun attentionSublayer(
        _ cfg: HfModelConfig, _ weights: Span<f32>, _ lo: HfLayerOffsets, _ kvLayout: KvCacheLayout,
        layer: usize, pos: usize, rmsEps: f32, _ invFreq: Span<f32>,
        x: inout Span<f32>, kCache: inout Span<f32>, vCache: inout Span<f32>, scratch: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let sc: HfScratchLayout = HfScratchLayout.forConfig(cfg, maxSeqLen: kvLayout.maxSeqLen)
        let h: usize = cfg.hiddenSize
        let qDim: usize = cfg.numHeads *% cfg.headDim
        let kvDim: usize = cfg.numKvHeads *% cfg.headDim
        var normBuf: Span<f32> = scratch[sc.normOff..(sc.normOff +% h)]
        let inW: Span<f32> = weights[lo.inputNorm..(lo.inputNorm +% h)]
        if !NnOps.rmsNorm(x, inW, count: h, eps: rmsEps, unitOffset: cfg.family == 5, &normBuf) { return false }
        if !HfTransformer.projectQKV(cfg, weights, lo, pos: pos, invFreq, normBuf, &scratch, sc) { return false }
        if cfg.numKvHeads == 0 || (cfg.numHeads % cfg.numKvHeads) != 0 { return false }
        let qBuf: Span<f32> = scratch[sc.qOff..(sc.qOff +% qDim)]
        let kBuf: Span<f32> = scratch[sc.kOff..(sc.kOff +% kvDim)]
        let vBuf: Span<f32> = scratch[sc.vOff..(sc.vOff +% kvDim)]
        var attnBuf: Span<f32> = scratch[sc.attnOff..(sc.attnOff +% qDim)]
        var scores: Span<f32> = scratch[sc.scoresOff..(sc.scoresOff +% kvLayout.maxSeqLen)]
        if !HfTransformer.writeKvSlot(kvLayout, layer: layer, pos: pos, kBuf, vBuf, &kCache, &vCache) { return false }
        let groupSize: usize = cfg.numHeads / cfg.numKvHeads
        let invSqrtD: f32 = 1.0 / Math.sqrt32(cfg.headDim as f32)
        for qh in 0..cfg.numHeads {
            let kvh: usize = qh / groupSize
            if !HfTransformer.computeHeadScores(kvLayout, layer: layer, pos: pos, qHead: qh, kvHead: kvh, scale: invSqrtD, qBuf, kCache, &scores) {
                return false
            }
            if !HfTransformer.accumulateHeadValues(kvLayout, layer: layer, pos: pos, qHead: qh, kvHead: kvh, scores, vCache, &attnBuf) {
                return false
            }
        }
        NnOps.matVecF32(weights, wOffset: lo.oProj, attnBuf, rows: h, cols: qDim, &normBuf)
            && NnOps.addResidual(&x, normBuf, count: h)
    }

    private static fun mlpSublayer(
        _ cfg: HfModelConfig, _ weights: Span<f32>, _ lo: HfLayerOffsets, _ sc: HfScratchLayout, rmsEps: f32,
        x: inout Span<f32>, scratch: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let h: usize = cfg.hiddenSize
        let m: usize = cfg.intermediateSize
        let isGemma: bool = cfg.family == 5
        var normBuf: Span<f32> = scratch[sc.normOff..(sc.normOff +% h)]
        var gateBuf: Span<f32> = scratch[sc.gateOff..(sc.gateOff +% m)]
        var upBuf: Span<f32> = scratch[sc.upOff..(sc.upOff +% m)]
        var downBuf: Span<f32> = scratch[sc.attnOff..(sc.attnOff +% h)]
        let pnW: Span<f32> = weights[lo.postNorm..(lo.postNorm +% h)]
        let projOk: bool = NnOps.rmsNorm(x, pnW, count: h, eps: rmsEps, unitOffset: isGemma, &normBuf)
            && NnOps.matVecF32(weights, wOffset: lo.gateProj, normBuf, rows: m, cols: h, &gateBuf)
            && NnOps.matVecF32(weights, wOffset: lo.upProj, normBuf, rows: m, cols: h, &upBuf)
        let actOk: bool = projOk && (isGemma ? NnOps.geglu(gateBuf, upBuf, count: m, &gateBuf) : NnOps.swiglu(gateBuf, upBuf, count: m, &gateBuf))
        actOk && NnOps.matVecF32(weights, wOffset: lo.downProj, gateBuf, rows: h, cols: m, &downBuf) && NnOps.addResidual(&x, downBuf, count: h)
    }

    /// Executes one full Pre-Norm Hugging Face Transformer decoder block in place on `x[0..cfg.hiddenSize)`.
    pub static fun decoderBlockForward(
        _ cfg: HfModelConfig, _ weights: Span<f32>, _ lo: HfLayerOffsets, _ kvLayout: KvCacheLayout,
        layer: usize, pos: usize, rmsEps: f32, _ invFreq: Span<f32>,
        x: inout Span<f32>, kCache: inout Span<f32>, vCache: inout Span<f32>, scratch: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let sc: HfScratchLayout = HfScratchLayout.forConfig(cfg, maxSeqLen: kvLayout.maxSeqLen)
        let h: usize = cfg.hiddenSize
        if !cfg.ok || scratch.count < sc.totalElements || lo.inputNorm +% h > weights.count || lo.postNorm +% h > weights.count {
            return false
        }
        if !HfTransformer.attentionSublayer(cfg, weights, lo, kvLayout, layer: layer, pos: pos, rmsEps: rmsEps, invFreq, &x, &kCache, &vCache, &scratch) {
            return false
        }
        HfTransformer.mlpSublayer(cfg, weights, lo, sc, rmsEps: rmsEps, &x, &scratch)
    }

    /// Runs a full multi-layer Hugging Face Transformer forward pass for `tokenId` at `pos`, writing `logitsOut[0..vocabSize)`.
    /// Weight layout: `[embed_tokens (V*H), layers (L * layerWeightCount), final_norm (H), optional lm_head (V*H)]`.
    pub static fun forwardToken(
        _ cfg: HfModelConfig, _ weights: Span<f32>, _ kvLayout: KvCacheLayout,
        tokenId: usize, pos: usize, rmsEps: f32, _ invFreq: Span<f32>,
        kCache: inout Span<f32>, vCache: inout Span<f32>,
        xBuf: inout Span<f32>, scratch: inout Span<f32>, logitsOut: inout Span<f32>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let sc: HfScratchLayout = HfScratchLayout.forConfig(cfg, maxSeqLen: kvLayout.maxSeqLen)
        let h: usize = cfg.hiddenSize
        let embCount: usize = cfg.vocabSize *% h
        if !cfg.ok || scratch.count < sc.totalElements || !NnOps.embeddingLookupF32(weights, vocabSize: cfg.vocabSize, hiddenSize: h, tokenId: tokenId, &xBuf) {
            return false
        }
        for l in 0..cfg.numLayers {
            let lo: HfLayerOffsets = HfLayerOffsets.packed(cfg, baseOffset: embCount, layerIdx: l)
            if !HfTransformer.decoderBlockForward(cfg, weights, lo, kvLayout, layer: l, pos: pos, rmsEps: rmsEps, invFreq, &xBuf, &kCache, &vCache, &scratch) {
                return false
            }
        }
        let fnOff: usize = embCount +% cfg.numLayers *% HfLayerOffsets.layerWeightCount(cfg)
        if fnOff +% h > weights.count {
            return false
        }
        var normBuf: Span<f32> = scratch[sc.normOff..(sc.normOff +% h)]
        let fnW: Span<f32> = weights[fnOff..(fnOff +% h)]
        if !NnOps.rmsNorm(xBuf, fnW, count: h, eps: rmsEps, unitOffset: cfg.family == 5, &normBuf) {
            return false
        }
        let lmHeadOff: usize = cfg.tieWordEmbeddings ? 0 : (fnOff +% h)
        NnOps.matVecF32(weights, wOffset: lmHeadOff, normBuf, rows: cfg.vocabSize, cols: h, &logitsOut)
    }
}

test "HfTransformer executes 2-layer GQA (4Q/2KV) autoregressive forward pass with RoPE, KV cache & SwiGLU" {
    let cfgJson: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":8,\"num_hidden_layers\":2,\"num_attention_heads\":4,\"num_key_value_heads\":2,\"intermediate_size\":16,\"vocab_size\":6,\"max_position_embeddings\":16,\"tie_word_embeddings\":true}"
    let cfg: HfModelConfig = HfConfigParser.parseConfigJson(cfgJson)
    expect(cfg.ok && cfg.numHeads == 4 && cfg.numKvHeads == 2 && cfg.headDim == 2)

    let embSize: usize = cfg.vocabSize *% cfg.hiddenSize
    let layerSz: usize = HfLayerOffsets.layerWeightCount(cfg)
    let totalW: usize = embSize +% cfg.numLayers *% layerSz +% cfg.hiddenSize
    var weights = Span<f32>(heap: totalW)
    for v in 0..cfg.vocabSize {
        for d in 0..cfg.hiddenSize {
            weights[v *% cfg.hiddenSize +% d] = ((v +% 1) as f32) * 0.25 + ((d +% 1) as f32) * 0.05
        }
    }
    for l in 0..cfg.numLayers {
        let lo: HfLayerOffsets = HfLayerOffsets.packed(cfg, baseOffset: embSize, layerIdx: l)
        for d in 0..cfg.hiddenSize {
            weights[lo.inputNorm +% d] = 1.0
            weights[lo.postNorm +% d] = 1.0
        }
        for i in 0..64 {
            weights[lo.qProj +% i] = 0.1
            weights[lo.oProj +% i] = 0.1
        }
        for i in 0..32 {
            weights[lo.kProj +% i] = 0.1
            weights[lo.vProj +% i] = 0.1
        }
        for i in 0..128 {
            weights[lo.gateProj +% i] = 0.05
            weights[lo.upProj +% i] = 0.05
            weights[lo.downProj +% i] = 0.05
        }
    }
    let fnOff: usize = embSize +% cfg.numLayers *% layerSz
    for d in 0..cfg.hiddenSize {
        weights[fnOff +% d] = 1.0
    }

    let kvLayout = KvCacheLayout(numLayers: 2, maxSeqLen: 16, numKvHeads: 2, headDim: 2)
    let scLayout: HfScratchLayout = HfScratchLayout.forConfig(cfg, maxSeqLen: 16)
    var kCache = Span<f32>(heap: kvLayout.totalElements)
    var vCache = Span<f32>(heap: kvLayout.totalElements)
    var scratch = Span<f32>(heap: scLayout.totalElements)
    var invFreq = Span<f32>(stack: 4)
    expect(RotaryEmbedding.fillInverseFrequencies(headDim: 2, theta: 10000.0, scaling: RopeScalingConfig.none(), &invFreq))

    var xBuf = Span<f32>(stack: 8)
    var logits = Span<f32>(stack: 6)

    // Autoregressive 3-step generation: prefill token 1 -> decode pos 1 -> decode pos 2
    var curTok: usize = 1
    for step in 0..3 {
        let ok: bool = HfTransformer.forwardToken(
            cfg, weights, kvLayout, tokenId: curTok, pos: step, rmsEps: 0.00001, invFreq,
            &kCache, &vCache, &xBuf, &scratch, &logits
        )
        expect(ok)
        let sampled: SampledToken = VerifiedSampler.argmaxChecked(logits, count: cfg.vocabSize)
        expect(sampled.hasToken && sampled.tokenId < cfg.vocabSize && FloatMath.isFinite(sampled.logit))
        curTok = sampled.tokenId
    }
    expect(kCache[kvLayout.slotOffset(layer: 0, pos: 0, kvHead: 0)] != 0.0)
    expect(vCache[kvLayout.slotOffset(layer: 1, pos: 2, kvHead: 1)] != 0.0)
}
