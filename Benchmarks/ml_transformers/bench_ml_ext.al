/// Head-to-head benchmark part 2 (`proven mod`) covering the latest Basalt/HF frontier kernels:
/// 12. `flash_attn_online_256` (`O(1)`-memory FlashAttention-2 GQA decode over 256-token KV cache, 4Q/2KV × 64)
/// 13. `turboquant_fwht_rabitq` (orthonormal 4-wide NEON FWHT + 4-bit Extended RaBitQ inner product over 512 vectors × d=128)
/// 14. `speculative_verify_256` (lossless Leviathan/Chen rejection sampling + residual distribution over 256-vocab proposals)
/// 15. `json_grammar_mask_1024` (fail-closed JSON constrained-decoding token mask over 1024-token vocab)
proven mod benchmarks.ml_transformers.bench_ml_ext

use al.std.bench.clock
use al.std.io.stdio
use al.std.ml.constrained_decode
use al.std.ml.flash_attention
use al.std.ml.hf_config
use al.std.ml.speculative
use al.std.ml.transformer
use al.std.ml.turboquant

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

pub fun main() -> i32 {
    benchFlashAttentionOnline()
    benchTurboQuantRabitq()
    benchSpeculativeVerify()
    benchJsonGrammarMask()
    0
}
