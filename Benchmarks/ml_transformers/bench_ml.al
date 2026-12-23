/// Head-to-head ML & Hugging Face Transformer benchmark in pure `al` (`proven mod`).
///
/// Measures the exact 4 ML workloads against bespoke C (`clang -O3 -mcpu=native`) and
/// Swift 6.4 (`swiftc -O`, Basalt pendant), printing elapsed nanoseconds and parity checksums.
proven mod benchmarks.ml_transformers.bench_ml

use al.std.bench.clock
use al.std.io.stdio
use al.std.ml.dequant
use al.std.ml.gated_deltanet
use al.std.ml.hf_config
use al.std.ml.k_quant
use al.std.ml.kv_quant
use al.std.ml.moe_router
use al.std.ml.nn_ops
use al.std.ml.radix_prefix
use al.std.ml.rope
use al.std.ml.samplers_ext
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

fun benchQ4KMatVec() {
    let rows: usize = 256
    let bpr: usize = 4
    let cols: usize = bpr *% 256
    let totalBlocks: usize = rows *% bpr
    var w = Span<u8>(heap: totalBlocks *% 144)
    for b in 0..totalBlocks {
        let off: usize = b *% 144
        w[off] = 0x00
        w[off +% 1] = 0x34
        w[off +% 2] = 0x00
        w[off +% 3] = 0x30
        for s in 0..12 {
            w[off +% 4 +% s] = ((b +% s *% 5) & 0x3F) as u8
        }
        for j in 0..128 {
            w[off +% 16 +% j] = ((b *% 17 +% j *% 9) & 0xFF) as u8
        }
    }
    var x = Span<f32>(heap: cols)
    for i in 0..cols {
        x[i] = (((i % 13) as i32) - 6) as f32 * 0.125
    }
    var out = Span<f32>(heap: rows)
    let _warm: bool = KQuant.matVecQ4K(w, wByteOffset: 0, x, rows: rows, blocksPerRow: bpr, &out)
    let iters: usize = 200
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        x[it & 255] = x[it & 255] + 0.0001
        let _ok: bool = KQuant.matVecQ4K(w, wByteOffset: 0, x, rows: rows, blocksPerRow: bpr, &out)
        acc += out[0] + out[rows -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("q4_k_matvec", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchMlx4MatVec() {
    let rows: usize = 256
    let gpr: usize = 16
    let cols: usize = gpr *% 64
    let totalGroups: usize = rows *% gpr
    var packed = Span<u8>(heap: totalGroups *% 32)
    var scales = Span<u8>(heap: totalGroups *% 2)
    var biases = Span<u8>(heap: totalGroups *% 2)
    for g in 0..totalGroups {
        scales[g *% 2] = 0x00
        scales[g *% 2 +% 1] = 0x34
        biases[g *% 2] = 0x00
        biases[g *% 2 +% 1] = 0xB8
        for j in 0..32 {
            packed[g *% 32 +% j] = ((g *% 19 +% j *% 7) & 0xFF) as u8
        }
    }
    var x = Span<f32>(heap: cols)
    for i in 0..cols {
        x[i] = (((i % 11) as i32) - 5) as f32 * 0.125
    }
    var out = Span<f32>(heap: rows)
    let _warm: bool = KQuant.matVecMlx4G64(packed, scales, biases, x, rows: rows, groupsPerRow: gpr, &out)
    let iters: usize = 200
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        x[it & 255] = x[it & 255] + 0.0001
        let _ok: bool = KQuant.matVecMlx4G64(packed, scales, biases, x, rows: rows, groupsPerRow: gpr, &out)
        acc += out[0] + out[rows -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("mlx4_g64_matvec", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchKivi4RoundTripDot() {
    let blocks: usize = 256
    let elems: usize = blocks *% 32
    var src = Span<f32>(heap: elems)
    var q = Span<f32>(heap: elems)
    for i in 0..elems {
        src[i] = 40.0 + (((i % 16) as f32) - 7.5) * 0.1
        q[i] = (((i % 7) as i32) - 3) as f32 * 0.25
    }
    var kv = Span<u8>(heap: blocks *% 20)
    let _wq: bool = KiviKvCodec.quantizeKivi4(src, blocks: blocks, &kv)
    let _wd: f32 = KiviKvCodec.dotKivi4F32(kv, q, blocks: blocks)
    let iters: usize = 500
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        q[it & 255] = q[it & 255] + 0.0001
        acc += KiviKvCodec.dotKivi4F32(kv, q, blocks: blocks)
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("kivi4_kv_dot", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchDryPenalty() {
    let vocab: usize = 4096
    let histLen: usize = 512
    var logits = Span<f32>(heap: vocab)
    var history = Span<u32>(heap: histLen)
    var zScratch = Span<u32>(heap: histLen)
    var breakers = Span<u32>(stack: 2)
    breakers[0] = 10
    breakers[1] = 13
    for i in 0..vocab {
        logits[i] = 2.0
    }
    for i in 0..histLen {
        history[i] = ((i % 24) +% 20) as u32
    }
    let _w: bool = SamplersExt.applyDryPenalty(&logits, vocabSize: vocab, history, histLen: histLen, window: 512, multiplier: 0.8, base: 1.75, allowedLength: 2, breakers, breakerCount: 2, &zScratch)
    let iters: usize = 2000
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        logits[20] = 2.0 + ((it & 3) as f32) * 0.01
        let _ok: bool = SamplersExt.applyDryPenalty(&logits, vocabSize: vocab, history, histLen: histLen, window: 512, multiplier: 0.8, base: 1.75, allowedLength: 2, breakers, breakerCount: 2, &zScratch)
        acc += logits[20] + logits[24]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("dry_z_penalty", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchMoeRouter() {
    let experts: usize = 128
    let topK: usize = 8
    var logits = Span<f32>(heap: experts)
    var expBuf = Span<f32>(heap: experts)
    var outExps = Span<u32>(stack: 8)
    var outWts = Span<f32>(stack: 8)
    for i in 0..experts {
        logits[i] = (((i *% 17) % 31) as f32 - 15.0) * 0.25
    }
    let _w: bool = MoeRouter.routeTopK(logits, expertCount: experts, topK: topK, normalizeTopK: true, &expBuf, &outExps, &outWts)
    let iters: usize = 4000
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    var idSum: i64 = 0
    for it in 0..iters {
        logits[it & 127] = logits[it & 127] + 0.001
        let _ok: bool = MoeRouter.routeTopK(logits, expertCount: experts, topK: topK, normalizeTopK: true, &expBuf, &outExps, &outWts)
        acc += outWts[0] + outWts[7]
        idSum += outExps[0] as i64
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("moe_route_128_top8", ns: dt, iters: iters as u64, checkInt: idSum + ((acc * 100.0) as i64))
}

fun benchGatedDeltaNet() {
    let geom = DeltaNetGeometry(keyHeadCount: 4, keyHeadDim: 32, valueHeadCount: 8, valueHeadDim: 32, convWidth: 4)
    let ch: usize = geom.convChannels()
    var projMixed = Span<f32>(heap: ch)
    var convTaps = Span<f32>(heap: 4 *% ch)
    var history = Span<f32>(heap: 3 *% ch)
    var mixed = Span<f32>(heap: ch)
    var deltaState = Span<f32>(heap: geom.stateElements())
    var rawOut = Span<f32>(heap: geom.valueWidth())
    var gate = Span<f32>(heap: geom.valueWidth())
    var gain = Span<f32>(stack: 32)
    var out = Span<f32>(heap: geom.valueWidth())
    var beta = Span<f32>(stack: 8)
    var alpha = Span<f32>(stack: 8)
    var bias = Span<f32>(stack: 8)
    var decay = Span<f32>(stack: 8)
    for i in 0..ch {
        projMixed[i] = (((i % 11) as i32) - 5) as f32 * 0.15
    }
    for i in 0..(4 *% ch) {
        convTaps[i] = 0.25
    }
    for i in 0..geom.valueWidth() {
        gate[i] = 0.75
    }
    for i in 0..32 {
        gain[i] = 1.0
    }
    for h in 0..8 {
        beta[h] = 0.4
        alpha[h] = -0.3
        bias[h] = 0.1
        decay[h] = -0.5
    }
    let _w1: bool = GatedDeltaNet.causalConvSiluStep(geom, projMixed, convTaps, &history, &mixed)
    let _w2: bool = GatedDeltaNet.l2NormalizeQK(geom, eps: 0.00001, &mixed)
    let _w3: bool = GatedDeltaNet.updateDeltaState(geom, mixed, beta, alpha, bias, decay, &deltaState, &rawOut)
    let _w4: bool = GatedDeltaNet.gatedRmsNormOutput(geom, rawOut, gate, gain, eps: 0.00001, &out)

    let iters: usize = 500
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        projMixed[it & 255] = projMixed[it & 255] + 0.001
        let _ok1: bool = GatedDeltaNet.causalConvSiluStep(geom, projMixed, convTaps, &history, &mixed)
        let _ok2: bool = GatedDeltaNet.l2NormalizeQK(geom, eps: 0.00001, &mixed)
        let _ok3: bool = GatedDeltaNet.updateDeltaState(geom, mixed, beta, alpha, bias, decay, &deltaState, &rawOut)
        let _ok4: bool = GatedDeltaNet.gatedRmsNormOutput(geom, rawOut, gate, gain, eps: 0.00001, &out)
        acc += out[0] + out[geom.valueWidth() -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("gated_deltanet_step", ns: dt, iters: iters as u64, checkInt: (acc * 100.0) as i64)
}

fun benchRadixPrefixMatch() {
    let cap: usize = 1024
    var nTok = Span<u32>(heap: cap)
    var nSlot = Span<u32>(heap: cap)
    var nPar = Span<u32>(heap: cap)
    var nFc = Span<u32>(heap: cap)
    var nNs = Span<u32>(heap: cap)
    var nTick = Span<u64>(heap: cap)
    var nAct = Span<u8>(heap: cap)
    var meta = Span<u64>(stack: 2)
    let _r: bool = RadixPrefixCache.reset(&nPar, &nFc, &nNs, &nAct, &meta)
    let pLen: usize = 256
    var prompt = Span<u32>(heap: pLen)
    var slots = Span<u32>(heap: pLen)
    for i in 0..pLen {
        prompt[i] = (1000 +% i) as u32
        slots[i] = i as u32
    }
    let _ins: usize = RadixPrefixCache.insertPrefix(prompt, slots, len: pLen, &nTok, &nSlot, &nPar, &nFc, &nNs, &nTick, &nAct, &meta)
    var outSlots = Span<u32>(heap: pLen)
    let iters: usize = 4000
    let t0: u64 = BenchClock.nowNanoseconds()
    var sumM: i64 = 0
    for _it in 0..iters {
        let m: PrefixMatchResult = RadixPrefixCache.matchPrefix(prompt, promptLen: pLen, nTok, nSlot, nFc, nNs, nAct, &nTick, &meta, &outSlots)
        sumM += (m.matchedTokens as i64) + (outSlots[pLen -% 1] as i64)
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("radix_prefix_256", ns: dt, iters: iters as u64, checkInt: sumM)
}

pub fun main() -> i32 {
    benchQ4Dot()
    benchQ8MatVec()
    benchSmolLm2Block()
    benchHfTransformerDecode()
    benchQ4KMatVec()
    benchMlx4MatVec()
    benchKivi4RoundTripDot()
    benchDryPenalty()
    benchMoeRouter()
    benchGatedDeltaNet()
    benchRadixPrefixMatch()
    0
}
