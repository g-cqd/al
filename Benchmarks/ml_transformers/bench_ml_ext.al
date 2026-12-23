/// Head-to-head benchmark part 2 (`proven mod`) covering the latest Basalt/HF frontier kernels:
/// 12. `flash_attn_online_256` (`O(1)`-memory FlashAttention-2 GQA decode over 256-token KV cache, 4Q/2KV × 64)
/// 13. `turboquant_fwht_rabitq` (orthonormal 4-wide NEON FWHT + 4-bit Extended RaBitQ inner product over 512 vectors × d=128)
/// 14. `speculative_verify_256` (lossless Leviathan/Chen rejection sampling + residual distribution over 256-vocab proposals)
/// 15. `json_grammar_mask_1024` (fail-closed JSON constrained-decoding token mask over 1024-token vocab)
proven mod benchmarks.ml_transformers.bench_ml_ext

use al.std.bench.clock
use al.std.io.stdio
use al.std.ml.constrained_decode
use al.std.ml.dequant
use al.std.ml.embeddings
use al.std.ml.flash_attention
use al.std.ml.hf_config
use al.std.ml.iquant
use al.std.ml.quant_transformer
use al.std.ml.rope
use al.std.ml.sampling_spec
use al.std.ml.sparse24
use al.std.ml.speculative
use al.std.ml.training_ops
use al.std.ml.transformer
use al.std.ml.turboquant
use al.std.ml.vision_patch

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

fun benchFlashAttentionOnline() {
    let cfgJson: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":256,\"num_hidden_layers\":1,\"num_attention_heads\":4,\"num_key_value_heads\":2,\"intermediate_size\":512,\"vocab_size\":64,\"max_position_embeddings\":256}"
    let cfg: HfModelConfig = HfConfigParser.parseConfigJson(cfgJson)
    let kvLayout = KvCacheLayout(numLayers: 1, maxSeqLen: 256, numKvHeads: 2, headDim: 64)
    var kCache = Span<f32>(heap: kvLayout.totalElements())
    var vCache = Span<f32>(heap: kvLayout.totalElements())
    for i in 0..kvLayout.totalElements() {
        kCache[i] = (((i *% 7) % 13) as f32 - 6.0) * 0.1
        vCache[i] = (((i *% 5 +% 3) % 11) as f32 - 5.0) * 0.1
    }
    var qVec = Span<f32>(heap: 256)
    for i in 0..256 {
        qVec[i] = (((i *% 11) % 9) as f32 - 4.0) * 0.15
    }
    var attnOut = Span<f32>(heap: 256)
    var opts = Span<usize>(stack: 2)
    let _w: bool = FlashAttention.onlineGqaDecode(cfg, kvLayout, layer: 0, pos: 255, opts, softcap: 0.0, qVec, kCache, vCache, &attnOut)

    let iters: usize = 300
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        qVec[it & 255] = qVec[it & 255] + 0.001
        let _ok: bool = FlashAttention.onlineGqaDecode(cfg, kvLayout, layer: 0, pos: 255, opts, softcap: 0.0, qVec, kCache, vCache, &attnOut)
        acc += attnOut[0] + attnOut[255]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("flash_attn_online_256", ns: dt, iters: iters as u64, checkInt: (acc * 100.0) as i64)
}

fun benchTurboQuantRabitq() {
    let dim: usize = 128
    let nVecs: usize = 512
    var signs = Span<f32>(stack: 128)
    var cents = Span<f32>(stack: 16)
    let _fs: bool = TurboQuant.fillRademacherSigns(dim: dim, seed: 0x5455_5242_4F51_5541, &signs)
    let _fc: bool = TurboQuant.fillCodebook4(dim: dim, &cents)

    var allCodes = Span<u8>(heap: nVecs *% 64)
    var scales = Span<f32>(heap: nVecs)
    var tmpX = Span<f32>(stack: 128)
    var rotScratch = Span<f32>(stack: 128)
    for v in 0..nVecs {
        for d in 0..dim {
            tmpX[d] = (((v *% 13 +% d *% 7) % 17) as f32 - 8.0) * 0.125
        }
        var cSlice: Span<u8> = allCodes[(v *% 64)..((v +% 1) *% 64)]
        let hdr: TurboQuantHeader = TurboQuant.quantizeRenorm4(tmpX, signs, cents, dim: dim, &rotScratch, &cSlice)
        scales[v] = hdr.renormScale
    }
    var q = Span<f32>(stack: 128)
    var rotQ = Span<f32>(stack: 128)
    for d in 0..dim {
        q[d] = (((d *% 5 +% 1) % 11) as f32 - 5.0) * 0.2
    }
    let _wr: bool = TurboQuant.rotateOrthogonal(q, signs, dim: dim, &rotQ)

    let iters: usize = 400
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        q[it & 127] = q[it & 127] + 0.001
        let _ok: bool = TurboQuant.rotateOrthogonal(q, signs, dim: dim, &rotQ)
        for v in 0..nVecs {
            let hdr = TurboQuantHeader(norm: 1.0, renormScale: scales[v], dim: dim)
            acc += TurboQuant.innerProductRenorm4(rotQ, allCodes[(v *% 64)..((v +% 1) *% 64)], cents, hdr: hdr)
        }
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("turboquant_fwht_rabitq", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchSpeculativeVerify() {
    let vocab: usize = 256
    var draft = Span<f32>(heap: vocab)
    var target = Span<f32>(heap: vocab)
    var res = Span<f32>(heap: vocab)
    let invV: f32 = 1.0 / (vocab as f32)
    for i in 0..vocab {
        draft[i] = i == 0 ? 0.5 : (0.5 / ((vocab -% 1) as f32))
        target[i] = i == 1 ? 0.5 : (0.5 / ((vocab -% 1) as f32))
    }
    let _w: SpeculativeDecision = SpeculativeEngine.verifyProposal(proposedToken: 0, draft, target, vocabSize: vocab, coinAccept: 0.9, coinResample: 0.4, &res)
    let iters: usize = 4000
    let t0: u64 = BenchClock.nowNanoseconds()
    var tokSum: i64 = 0
    for it in 0..iters {
        let coin: f32 = ((it & 7) as f32) * 0.12
        let d: SpeculativeDecision = SpeculativeEngine.verifyProposal(proposedToken: 0, draft, target, vocabSize: vocab, coinAccept: coin, coinResample: 0.35 + invV, &res)
        tokSum += d.tokenId as i64
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("speculative_verify_256", ns: dt, iters: iters as u64, checkInt: tokSum)
}

fun benchJsonGrammarMask() {
    let vocab: usize = 1024
    // Repeating 4-token vocabulary patterns: "{", "\"k\":", "42}", "BAD"
    let pat: Span<u8> = b"{\"k\":42}BAD"
    var vOffs = Span<u32>(heap: vocab)
    var vLens = Span<u32>(heap: vocab)
    var logits = Span<f32>(heap: vocab)
    for i in 0..vocab {
        let m: usize = i & 3
        vOffs[i] = m == 0 ? 0 : (m == 1 ? 1 : (m == 2 ? 5 : 8))
        vLens[i] = m == 0 ? 1 : (m == 1 ? 4 : (m == 2 ? 3 : 3))
        logits[i] = 1.0
    }
    let st: JsonGrammarState = ConstrainedDecode.advanceJsonByte(JsonGrammarState.initial(), 123)
    let _w: usize = ConstrainedDecode.maskLogitsForJson(st, &logits, vocabSize: vocab, pat, vOffs, vLens)
    let iters: usize = 1000
    let t0: u64 = BenchClock.nowNanoseconds()
    var sumAllowed: i64 = 0
    for _it in 0..iters {
        sumAllowed += ConstrainedDecode.maskLogitsForJson(st, &logits, vocabSize: vocab, pat, vOffs, vLens) as i64
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("json_grammar_mask_1024", ns: dt, iters: iters as u64, checkInt: sumAllowed)
}

fun benchEmbeddingsTopK() {
    let docCount: usize = 512
    let dim: usize = 128
    let topK: usize = 8
    var corpus = Span<f32>(heap: docCount *% dim)
    for d in 0..docCount {
        for j in 0..dim {
            corpus[d *% dim +% j] = (((d *% 11 +% j *% 7) % 19) as f32 - 9.0) * 0.1
        }
    }
    var query = Span<f32>(heap: dim)
    for j in 0..dim {
        query[j] = (((j *% 5 +% 3) % 13) as f32 - 6.0) * 0.15
    }
    var ids = Span<u32>(stack: 8)
    var scs = Span<f32>(stack: 8)
    let _w: bool = Embeddings.topKNormalized(query, corpus, docCount: docCount, dim: dim, topK: topK, &ids, &scs)
    let iters: usize = 400
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    var idSum: i64 = 0
    for it in 0..iters {
        query[it & 127] = query[it & 127] + 0.001
        let _ok: bool = Embeddings.topKNormalized(query, corpus, docCount: docCount, dim: dim, topK: topK, &ids, &scs)
        acc += scs[0] + scs[7]
        idSum += ids[0] as i64
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("embed_topk_512x128", ns: dt, iters: iters as u64, checkInt: idSum + ((acc * 10.0) as i64))
}

fun benchSparse24Gemv() {
    let rows: usize = 256
    let cols: usize = 1024
    var dense = Span<f32>(heap: rows *% cols)
    for i in 0..(rows *% cols) {
        dense[i] = (((i *% 13) % 17) as f32 - 8.0) * 0.125
    }
    var vals = Span<f32>(heap: rows *% (cols / 2))
    var meta = Span<u8>(heap: rows *% Sparse24.metaBytesPerRow(cols: cols))
    let _pk: bool = Sparse24.packF32(dense, rows: rows, cols: cols, &vals, &meta)
    var x = Span<f32>(heap: cols)
    for j in 0..cols {
        x[j] = (((j *% 7) % 11) as f32 - 5.0) * 0.1
    }
    var out = Span<f32>(heap: rows)
    let _w: bool = Sparse24.gemvF32(vals, meta, x, rows: rows, cols: cols, &out)
    let iters: usize = 300
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        x[it & 255] = x[it & 255] + 0.001
        let _ok: bool = Sparse24.gemvF32(vals, meta, x, rows: rows, cols: cols, &out)
        acc += out[0] + out[rows -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("sparse24_gemv_256x1024", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchVitPatchAndAttn() {
    // 16x16 RGB image, patchSize=4 => 4x4=16 patches, patchDim=48 -> bidirectional attn over 16 patches × headDim 64
    let seqLen: usize = 16
    let hd: usize = 64
    var img = Span<f32>(heap: 16 *% 16 *% 3)
    for i in 0..(16 *% 16 *% 3) {
        img[i] = (((i *% 5) % 13) as f32 - 6.0) * 0.1
    }
    var patches = Span<f32>(heap: 16 *% 48)
    var q = Span<f32>(heap: seqLen *% hd)
    var k = Span<f32>(heap: seqLen *% hd)
    var v = Span<f32>(heap: seqLen *% hd)
    for i in 0..(seqLen *% hd) {
        q[i] = (((i *% 7) % 11) as f32 - 5.0) * 0.15
        k[i] = (((i *% 5 +% 1) % 11) as f32 - 5.0) * 0.15
        v[i] = (((i *% 3 +% 2) % 9) as f32 - 4.0) * 0.15
    }
    var scores = Span<f32>(stack: 16)
    var out = Span<f32>(heap: seqLen *% hd)
    let _w1: bool = VisionPatch.patchifyRgbHwc(img, height: 16, width: 16, patchSize: 4, &patches)
    let _w2: bool = VisionPatch.bidirectionalAttentionHead(q, k, v, seqLen: seqLen, headDim: hd, &scores, &out)
    let iters: usize = 500
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        q[it & 255] = q[it & 255] + 0.001
        let _ok1: bool = VisionPatch.patchifyRgbHwc(img, height: 16, width: 16, patchSize: 4, &patches)
        let _ok2: bool = VisionPatch.bidirectionalAttentionHead(q, k, v, seqLen: seqLen, headDim: hd, &scores, &out)
        acc += patches[0] + out[0] + out[seqLen *% hd -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("vit_patch_bidir_attn", ns: dt, iters: iters as u64, checkInt: (acc * 100.0) as i64)
}

fun benchIq4XsMatVec() {
    let rows: usize = 256
    let bpr: usize = 4
    let cols: usize = bpr *% 256
    let totalBlocks: usize = rows *% bpr
    var w = Span<u8>(heap: totalBlocks *% 136)
    for b in 0..totalBlocks {
        let off: usize = b *% 136
        w[off] = 0x00
        w[off +% 1] = 0x34
        w[off +% 2] = 0xAA
        w[off +% 3] = 0xAA
        for s in 0..4 {
            w[off +% 4 +% s] = ((b +% s *% 3) & 0xFF) as u8
        }
        for j in 0..128 {
            w[off +% 8 +% j] = ((b *% 19 +% j *% 7) & 0xFF) as u8
        }
    }
    var x = Span<f32>(heap: cols)
    for i in 0..cols {
        x[i] = (((i % 13) as i32) - 6) as f32 * 0.125
    }
    var out = Span<f32>(heap: rows)
    let _w: bool = IQuant.matVecIq4Xs(w, wByteOffset: 0, x, rows: rows, blocksPerRow: bpr, &out)
    let iters: usize = 200
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        x[it & 255] = x[it & 255] + 0.0001
        let _ok: bool = IQuant.matVecIq4Xs(w, wByteOffset: 0, x, rows: rows, blocksPerRow: bpr, &out)
        acc += out[0] + out[rows -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("iq4_xs_matvec", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

fun benchQuantTransformerDecode() {
    let cfgJson: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":64,\"num_hidden_layers\":2,\"num_attention_heads\":4,\"num_key_value_heads\":2,\"intermediate_size\":128,\"vocab_size\":64,\"max_position_embeddings\":64,\"tie_word_embeddings\":true}"
    let cfg: HfModelConfig = HfConfigParser.parseConfigJson(cfgJson)
    var embed = Span<f32>(heap: cfg.vocabSize *% cfg.hiddenSize)
    for v in 0..cfg.vocabSize {
        for d in 0..cfg.hiddenSize {
            embed[v *% cfg.hiddenSize +% d] = ((v +% 1) as f32) * 0.02 + ((d +% 1) as f32) * 0.005
        }
    }
    var norms = Span<f32>(heap: (2 *% cfg.numLayers +% 1) *% cfg.hiddenSize)
    for i in 0..norms.count {
        norms[i] = 1.0
    }
    let totalQBytes: usize = cfg.numLayers *% QuantLayerOffsets.layerQuantBytes(cfg, scheme: 10)
    var qWeights = Span<u8>(heap: totalQBytes)
    let nBlks: usize = totalQBytes / 18
    for b in 0..nBlks {
        qWeights[b *% 18] = 0x00
        qWeights[b *% 18 +% 1] = 0x24
        for j in 0..16 {
            qWeights[b *% 18 +% 2 +% j] = ((b *% 13 +% j *% 7) & 0xFF) as u8
        }
    }
    let kvLayout = KvCacheLayout(numLayers: 2, maxSeqLen: 64, numKvHeads: 2, headDim: 16)
    let scLayout: HfScratchLayout = HfScratchLayout.forConfig(cfg, maxSeqLen: 64)
    var kCache = Span<f32>(heap: kvLayout.totalElements())
    var vCache = Span<f32>(heap: kvLayout.totalElements())
    var scratch = Span<f32>(heap: scLayout.totalElements)
    var invFreq = Span<f32>(stack: 16)
    let _rf: bool = RotaryEmbedding.fillInverseFrequencies(headDim: 16, theta: 10000.0, scaling: RopeScalingConfig.none(), &invFreq)
    var xBuf = Span<f32>(stack: 64)
    var logits = Span<f32>(stack: 64)
    let _w: bool = QuantTransformer.forwardTokenQuantized(cfg, embed, norms, qWeights, kvLayout, step: QuantStepArgs(scheme: 10, tokenId: 1, pos: 0), invFreq, &kCache, &vCache, &xBuf, &scratch, &logits)

    let seqs: usize = 20
    let stepsPerSeq: usize = 32
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    var tokSum: i64 = 0
    for _s in 0..seqs {
        var curTok: usize = 1
        for step in 0..stepsPerSeq {
            let _ok: bool = QuantTransformer.forwardTokenQuantized(cfg, embed, norms, qWeights, kvLayout, step: QuantStepArgs(scheme: 10, tokenId: curTok, pos: step), invFreq, &kCache, &vCache, &xBuf, &scratch, &logits)
            let pick: SampledToken = VerifiedSampler.argmaxChecked(logits, count: cfg.vocabSize)
            acc += logits[0]
            curTok = pick.hasToken ? pick.tokenId : 0
            tokSum += curTok as i64
        }
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("quant_q4_transformer_tok", ns: dt, iters: (seqs *% stepsPerSeq) as u64, checkInt: tokSum + ((acc * 100.0) as i64))
}

fun benchLoraAdamWStep() {
    let dIn: usize = 256
    let rank: usize = 16
    let dOut: usize = 256
    var x = Span<f32>(heap: dIn)
    var matA = Span<f32>(heap: rank *% dIn)
    var matB = Span<f32>(heap: dOut *% rank)
    var dA = Span<f32>(heap: rank *% dIn)
    var dB = Span<f32>(heap: dOut *% rank)
    var mA = Span<f32>(heap: rank *% dIn)
    var vA = Span<f32>(heap: rank *% dIn)
    var h = Span<f32>(stack: 16)
    var dH = Span<f32>(stack: 16)
    var y = Span<f32>(heap: dOut)
    var dY = Span<f32>(heap: dOut)
    for i in 0..dIn {
        x[i] = (((i % 13) as i32) - 6) as f32 * 0.1
    }
    for i in 0..(rank *% dIn) {
        matA[i] = (((i % 7) as i32) - 3) as f32 * 0.02
    }
    for i in 0..(dOut *% rank) {
        matB[i] = (((i % 9) as i32) - 4) as f32 * 0.02
    }
    let cfg = AdamWConfig(lr: 0.001, beta1: 0.9, beta2: 0.999, eps: 0.00000001, weightDecay: 0.01, bc1: 0.1, bc2: 0.001)
    let _w1: bool = TrainingOps.loraForwardAdd(x, matA, matB, dIn: dIn, rank: rank, dOut: dOut, scale: 1.0, &h, &y)
    let _w2: f32 = TrainingOps.crossEntropyLossAndGrad(y, vocabSize: dOut, targetId: 7, &dY)
    let _w3: bool = TrainingOps.loraBackwardAccum(x, h, matB, dY, dIn: dIn, rank: rank, dOut: dOut, scale: 1.0, &dH, &dA, &dB)
    let _w4: bool = TrainingOps.adamWStep(&matA, dA, &mA, &vA, count: rank *% dIn, cfg: cfg)

    let iters: usize = 300
    let t0: u64 = BenchClock.nowNanoseconds()
    var lossSum: f32 = 0.0
    for it in 0..iters {
        for i in 0..dOut {
            y[i] = 0.0
        }
        for i in 0..(rank *% dIn) {
            dA[i] = 0.0
            dB[i] = 0.0
        }
        let _ok1: bool = TrainingOps.loraForwardAdd(x, matA, matB, dIn: dIn, rank: rank, dOut: dOut, scale: 1.0, &h, &y)
        lossSum += TrainingOps.crossEntropyLossAndGrad(y, vocabSize: dOut, targetId: it & 63, &dY)
        let _ok2: bool = TrainingOps.loraBackwardAccum(x, h, matB, dY, dIn: dIn, rank: rank, dOut: dOut, scale: 1.0, &dH, &dA, &dB)
        let _ok3: bool = TrainingOps.adamWStep(&matA, dA, &mA, &vA, count: rank *% dIn, cfg: cfg)
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("lora_r16_adamw_step", ns: dt, iters: iters as u64, checkInt: (lossSum * 10.0) as i64)
}

fun benchQ8Q8SdotMatVec() {
    let rows: usize = 256
    let bpr: usize = 32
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
    var xQ8 = Span<u8>(heap: bpr *% 34)
    for b in 0..bpr {
        let off: usize = b *% 34
        xQ8[off] = 0x00
        xQ8[off +% 1] = 0x34
        for j in 0..32 {
            xQ8[off +% 2 +% j] = (((b *% 7 +% j *% 3) % 15) as i32 - 7) as u8
        }
    }
    var out = Span<f32>(heap: rows)
    let _w: bool = BlockDequant.matVecQ8ZeroSdot(w, wByteOffset: 0, xQ8, rows: rows, blocksPerRow: bpr, &out)
    let iters: usize = 400
    let t0: u64 = BenchClock.nowNanoseconds()
    var acc: f32 = 0.0
    for it in 0..iters {
        xQ8[2 +% (it & 31)] = ((it & 15) as i32 - 7) as u8
        let _ok: bool = BlockDequant.matVecQ8ZeroSdot(w, wByteOffset: 0, xQ8, rows: rows, blocksPerRow: bpr, &out)
        acc += out[0] + out[rows -% 1]
    }
    let dt: u64 = BenchClock.nowNanoseconds() -% t0
    printMetric("q8_q8_sdot_matvec", ns: dt, iters: iters as u64, checkInt: (acc * 10.0) as i64)
}

pub fun main() -> i32 {
    benchFlashAttentionOnline()
    benchTurboQuantRabitq()
    benchSpeculativeVerify()
    benchJsonGrammarMask()
    benchEmbeddingsTopK()
    benchSparse24Gemv()
    benchVitPatchAndAttn()
    benchIq4XsMatVec()
    benchQuantTransformerDecode()
    benchLoraAdamWStep()
    benchQ8Q8SdotMatVec()
    0
}
