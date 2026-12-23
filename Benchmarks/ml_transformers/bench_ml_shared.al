/// Exported C-ABI shared library (`al build --shared -O3`) proving zero-overhead Python `ctypes` interop
/// with `proven mod` `std/ml/*` kernels (directly answering Rattle criticism #2).
proven mod benchmarks.ml_transformers.bench_ml_shared

use al.std.ml.dequant
use al.std.ml.hf_config
use al.std.ml.nn_ops
use al.std.ml.rope
use al.std.ml.sampling_spec
use al.std.ml.transformer

/// Runs `iters` iterations of `Q4_0` dot product (`2048` blocks = `65,536` weights) and returns scaled checksum.
pub fun alBenchQ4Dot(_ iters: i64) -> i64 {
    let blocks: usize = 2048
    let elems: usize = blocks *% 32
    var w = Span<u8>(heap: blocks *% 18)
    for b in 0..blocks {
        let off: usize = b *% 18
        w[off] = 0x00
        w[off +% 1] = (b & 1) == 0 ? 0x34 : 0x38
        for j in 0..16 {
            w[off +% 2 +% j] = ((b *% 13 +% j *% 7) & 0xFF) as u8
        }
    }
    var x = Span<f32>(heap: elems)
    for i in 0..elems {
        x[i] = (((i % 17) as i32) - 8) as f32 * 0.125
    }
    let n: usize = iters > 0 ? (iters as usize) : 1
    var acc: f32 = 0.0
    for it in 0..n {
        x[it & 1023] = x[it & 1023] + 0.0001
        acc += BlockDequant.dotQ4ZeroF32(w, x, blocks: blocks)
    }
    (acc * 10.0) as i64
}

fun initSharedWeights(_ cfg: HfModelConfig, weights: inout Span<f32>) {
    let embSize: usize = cfg.vocabSize *% cfg.hiddenSize
    let layerSz: usize = HfLayerOffsets.layerWeightCount(cfg)
    for v in 0..cfg.vocabSize {
        for d in 0..cfg.hiddenSize {
            weights[v *% cfg.hiddenSize +% d] = ((v +% 1) as f32) * 0.02 + ((d +% 1) as f32) * 0.005
        }
    }
    for l in 0..cfg.numLayers {
        let lo: HfLayerOffsets = HfLayerOffsets.packed(cfg, baseOffset: embSize, layerIdx: l)
        for d in 0..cfg.hiddenSize {
            weights[lo.inputNorm +% d] = 1.0
            weights[lo.postNorm +% d] = 1.0
        }
        for i in 0..4096 {
            let v: f32 = (((i % 9) as i32) - 4) as f32 * 0.02
            weights[lo.qProj +% i] = v
            weights[lo.oProj +% i] = v
        }
        for i in 0..2048 {
            let v: f32 = (((i % 9) as i32) - 4) as f32 * 0.02
            weights[lo.kProj +% i] = v
            weights[lo.vProj +% i] = v
        }
        for i in 0..8192 {
            let v: f32 = (((i % 7) as i32) - 3) as f32 * 0.015
            weights[lo.gateProj +% i] = v
            weights[lo.upProj +% i] = v
            weights[lo.downProj +% i] = v
        }
    }
    let fnOff: usize = embSize +% cfg.numLayers *% layerSz
    for d in 0..cfg.hiddenSize {
        weights[fnOff +% d] = 1.0
    }
}

/// Runs `seqs` × `32`-step autoregressive 2-layer Hugging Face GQA Transformer decode and returns parity checksum.
pub fun alBenchHfTransformer(_ seqs: i64) -> i64 {
    let cfgJson: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":64,\"num_hidden_layers\":2,\"num_attention_heads\":4,\"num_key_value_heads\":2,\"intermediate_size\":128,\"vocab_size\":64,\"max_position_embeddings\":64,\"tie_word_embeddings\":true}"
    let cfg: HfModelConfig = HfConfigParser.parseConfigJson(cfgJson)
    let totalW: usize = cfg.vocabSize *% cfg.hiddenSize +% cfg.numLayers *% HfLayerOffsets.layerWeightCount(cfg) +% cfg.hiddenSize
    var weights = Span<f32>(heap: totalW)
    initSharedWeights(cfg, &weights)
    let kvLayout = KvCacheLayout(numLayers: 2, maxSeqLen: 64, numKvHeads: 2, headDim: 16)
    let scLayout: HfScratchLayout = HfScratchLayout.forConfig(cfg, maxSeqLen: 64)
    var kCache = Span<f32>(heap: kvLayout.totalElements())
    var vCache = Span<f32>(heap: kvLayout.totalElements())
    var scratch = Span<f32>(heap: scLayout.totalElements)
    var invFreq = Span<f32>(stack: 16)
    let _rf: bool = RotaryEmbedding.fillInverseFrequencies(headDim: 16, theta: 10000.0, scaling: RopeScalingConfig.none(), &invFreq)
    var xBuf = Span<f32>(stack: 64)
    var logits = Span<f32>(stack: 64)

    let nSeqs: usize = seqs > 0 ? (seqs as usize) : 1
    var acc: f32 = 0.0
    var tokSum: i64 = 0
    for _s in 0..nSeqs {
        var curTok: usize = 1
        for step in 0..32 {
            let _ok: bool = HfTransformer.forwardToken(cfg, weights, kvLayout, tokenId: curTok, pos: step, rmsEps: 0.00001, invFreq, &kCache, &vCache, &xBuf, &scratch, &logits)
            let pick: SampledToken = VerifiedSampler.argmaxChecked(logits, count: cfg.vocabSize)
            acc += logits[0]
            curTok = pick.hasToken ? pick.tokenId : 0
            tokSum += curTok as i64
        }
    }
    tokSum + ((acc * 100.0) as i64)
}
