/// Head-to-head ML & Hugging Face Transformer benchmark in pure `al` (`proven mod`).
///
/// Measures the exact 4 ML workloads against bespoke C (`clang -O3 -mcpu=native`) and
/// Swift 6.4 (`swiftc -O`, Basalt pendant), printing elapsed nanoseconds and parity checksums.
proven mod benchmarks.ml_transformers.bench_ml

use al.std.bench.clock
use al.std.io.stdio
use al.std.ml.dequant
use al.std.ml.hf_config
use al.std.ml.nn_ops
use al.std.ml.rope
use al.std.ml.sampling_spec
use al.std.ml.transformer

fun appendU64(_ val: u64, buf: inout Span<u8>, pos: inout Span<usize>) {
    var digits = Span<u8>(stack: 24)
    var n: usize = 0
    var v: u64 = val
    if v == 0 {
        digits[0] = 48
        n = 1
    } else {
        for v > 0 limit 24 {
            digits[n] = (48 +% (v % 10)) as u8
            v = v / 10
            n +%= 1
        }
    }
    var p: usize = pos[0]
    for i in 0..n {
        if p < buf.count {
            buf[p] = digits[n -% 1 -% i]
            p +%= 1
        }
    }
    pos[0] = p
}

fun printMetric(_ name: Str, ns: u64, iters: u64, checkInt: i64) {
    Console.printCString(name)
    var buf = Span<u8>(stack: 96)
    var pos = Span<usize>(stack: 1)
    buf[0] = 32
    pos[0] = 1
    appendU64(ns, &buf, &pos)
    buf[pos[0]] = 32
    pos[0] = pos[0] +% 1
    appendU64(iters, &buf, &pos)
    buf[pos[0]] = 32
    pos[0] = pos[0] +% 1
    var absV = checkInt as u64
    if checkInt < 0 {
        buf[pos[0]] = 45
        pos[0] = pos[0] +% 1
        absV = (0 -% checkInt) as u64
    }
    appendU64(absV, &buf, &pos)
    buf[pos[0]] = 10
    pos[0] = pos[0] +% 1
    let _w: bool = Console.writeStdout(buf, len: pos[0])
}

fun benchQ4Dot() {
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
    let _warm: f32 = BlockDequant.dotQ4ZeroF32(w, x, blocks: blocks)
    let iters: usize = 1000
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        x[it & 1023] = x[it & 1023] + 0.0001
        acc += BlockDequant.dotQ4ZeroF32(w, x, blocks: blocks)
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("q4_0_dot", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchQ8MatVec() {
    let rows: usize = 256
    let bpr: usize = 32
    let cols: usize = bpr *% 32
    let totalBlocks: usize = rows *% bpr
    var w = Span<u8>(heap: totalBlocks *% 34)
    for b in 0..totalBlocks {
        let off: usize = b *% 34
        w[off] = 0x00
        w[off +% 1] = 0x30
        for j in 0..32 {
            w[off +% 2 +% j] = ((b *% 31 +% j *% 11) & 0xFF) as u8
        }
    }
    var x = Span<f32>(heap: cols)
    for i in 0..cols {
        x[i] = (((i % 13) as i32) - 6) as f32 * 0.125
    }
    var out = Span<f32>(heap: rows)
    let _warm: bool = NnOps.matVecQ8Zero(w, wByteOffset: 0, x, rows: rows, blocksPerRow: bpr, &out)
    let iters: usize = 200
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for _it in 0..iters {
        let _ok: bool = NnOps.matVecQ8Zero(w, wByteOffset: 0, x, rows: rows, blocksPerRow: bpr, &out)
        acc += out[0] + out[rows -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("q8_0_matvec", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchSmolLm2Block() {
    let hidden: usize = 576
    let inter: usize = 1536
    var x = Span<f32>(heap: hidden)
    var w = Span<f32>(heap: hidden)
    var normOut = Span<f32>(heap: hidden)
    for i in 0..hidden {
        x[i] = (((i % 19) as i32) - 9) as f32 * 0.1
        w[i] = 1.0
    }
    var gate = Span<f32>(heap: inter)
    var up = Span<f32>(heap: inter)
    var act = Span<f32>(heap: inter)
    for i in 0..inter {
        gate[i] = (((i % 11) as i32) - 5) as f32 * 0.2
        up[i] = (((i % 7) as i32) - 3) as f32 * 0.25
    }
    var invFreq = Span<f32>(stack: 32)
    let _rf: bool = RotaryEmbedding.fillInverseFrequencies(headDim: 64, theta: 10000.0, scaling: RopeScalingConfig.none(), &invFreq)
    let _w1: bool = NnOps.rmsNorm(x, w, count: hidden, eps: 0.00001, unitOffset: false, &normOut)
    let _w2: bool = RotaryEmbedding.applyNeoX(&normOut, numHeads: 9, headDim: 64, pos: 1, invFreq)
    let _w3: bool = NnOps.swiglu(gate, up, count: inter, &act)

    let iters: usize = 2000
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        let _ok1: bool = NnOps.rmsNorm(x, w, count: hidden, eps: 0.00001, unitOffset: false, &normOut)
        let _ok2: bool = RotaryEmbedding.applyNeoX(&normOut, numHeads: 9, headDim: 64, pos: it & 31, invFreq)
        let _ok3: bool = NnOps.swiglu(gate, up, count: inter, &act)
        acc += normOut[0] + act[0] + act[inter -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("smollm2_norm_rope_swiglu", ns: dt, iters: iters as u64, checkInt: (acc * 100.0) as i64)
}

fun initTransformerWeights(_ cfg: HfModelConfig, weights: inout Span<f32>) {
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
        let qn: usize = cfg.numHeads *% cfg.headDim *% cfg.hiddenSize
        let kvn: usize = cfg.numKvHeads *% cfg.headDim *% cfg.hiddenSize
        let mn: usize = cfg.intermediateSize *% cfg.hiddenSize
        for i in 0..qn {
            let v: f32 = (((i % 9) as i32) - 4) as f32 * 0.02
            weights[lo.qProj +% i] = v
            weights[lo.oProj +% i] = v
        }
        for i in 0..kvn {
            let v: f32 = (((i % 9) as i32) - 4) as f32 * 0.02
            weights[lo.kProj +% i] = v
            weights[lo.vProj +% i] = v
        }
        for i in 0..mn {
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

fun benchHfTransformerDecode() {
    let cfgJson: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":64,\"num_hidden_layers\":2,\"num_attention_heads\":4,\"num_key_value_heads\":2,\"intermediate_size\":128,\"vocab_size\":64,\"max_position_embeddings\":64,\"tie_word_embeddings\":true}"
    let cfg: HfModelConfig = HfConfigParser.parseConfigJson(cfgJson)
    let totalW: usize = cfg.vocabSize *% cfg.hiddenSize +% cfg.numLayers *% HfLayerOffsets.layerWeightCount(cfg) +% cfg.hiddenSize
    var weights = Span<f32>(heap: totalW)
    initTransformerWeights(cfg, &weights)

    let kvLayout = KvCacheLayout(numLayers: 2, maxSeqLen: 64, numKvHeads: 2, headDim: 16)
    let scLayout: HfScratchLayout = HfScratchLayout.forConfig(cfg, maxSeqLen: 64)
    var kCache = Span<f32>(heap: kvLayout.totalElements())
    var vCache = Span<f32>(heap: kvLayout.totalElements())
    var scratch = Span<f32>(heap: scLayout.totalElements)
    var invFreq = Span<f32>(stack: 16)
    let _rf: bool = RotaryEmbedding.fillInverseFrequencies(headDim: 16, theta: 10000.0, scaling: RopeScalingConfig.none(), &invFreq)
    var xBuf = Span<f32>(stack: 64)
    var logits = Span<f32>(stack: 64)

    let _w: bool = HfTransformer.forwardToken(cfg, weights, kvLayout, tokenId: 1, pos: 0, rmsEps: 0.00001, invFreq, &kCache, &vCache, &xBuf, &scratch, &logits)
    let seqs: usize = 20
    let stepsPerSeq: usize = 32
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    var tokSum: i64 = 0
    for _s in 0..seqs {
        var curTok: usize = 1
        for step in 0..stepsPerSeq {
            let _ok: bool = HfTransformer.forwardToken(cfg, weights, kvLayout, tokenId: curTok, pos: step, rmsEps: 0.00001, invFreq, &kCache, &vCache, &xBuf, &scratch, &logits)
            let pick: SampledToken = VerifiedSampler.argmaxChecked(logits, count: cfg.vocabSize)
            acc += logits[0]
            curTok = pick.hasToken ? pick.tokenId : 0
            tokSum += curTok as i64
        }
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("hf_transformer_decode", ns: dt, iters: (seqs *% stepsPerSeq) as u64, checkInt: tokSum + ((acc * 100.0) as i64))
}

pub fun main() -> i32 {
    benchQ4Dot()
    benchQ8MatVec()
    benchSmolLm2Block()
    benchHfTransformerDecode()
    0
}
