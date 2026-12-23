/// Verified Hugging Face BPE Tokenizer & Chat Template Formatter (`proven mod`, zero `unsafe`, zero heap).
///
/// Implements the exact lowest-rank greedy BPE merge algorithm used by GPT-2, Llama-3, Qwen2/3, and SmolLM2,
/// deterministic UTF-8 token decoding, and standard Hugging Face chat templates (ChatML, Llama-3, Gemma).
///
/// ```al
/// var buf = Span<u8>(stack: 64)
/// expect(HfBpeTokenizer.formatChatTurn(dialect: 0, b"user", b"hi", &buf) == 30)
/// ```
proven mod al.std.ml.hf_tokenizer

/// Chat template dialect tag matching Hugging Face `tokenizer_config.json` templates.
pub enum HfChatDialect: u32 {
    /// ChatML (`<|im_start|>role\ncontent<|im_end|>\n`, Qwen2/Qwen3/SmolLM2).
    case chatMl = 0
    /// Llama-3 Instruct (`<|start_header_id|>role<|end_header_id|>\n\ncontent<|eot_id|>`).
    case llama3 = 1
    /// Gemma Instruct (`<start_of_turn>role\ncontent<end_of_turn>\n`).
    case gemma = 2
}

/// Pure-`al` greedy lowest-rank BPE encoder, UTF-8 decoder, and HF chat template formatter.
pub struct HfBpeTokenizer: Sendable {
    private static fun pushBytes(_ bytes: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion } {
        if pos.count == 0 || pos[0] > out.count || out.count -% pos[0] < bytes.count {
            return false
        }
        let base: usize = pos[0]
        for i in 0..bytes.count {
            out[base +% i] = bytes[i]
        }
        pos[0] = base +% bytes.count
        true
    }

    private static fun findMergeRank(
        leftTok: u32,
        rightTok: u32,
        _ mergeLeft: Span<u32>,
        _ mergeRight: Span<u32>,
        mergeCount: usize
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        let lim: usize = mergeCount <= mergeLeft.count && mergeCount <= mergeRight.count ? mergeCount : 0
        for r in 0..lim {
            if mergeLeft[r] == leftTok && mergeRight[r] == rightTok {
                return r
            }
        }
        0xFFFF_FFFF
    }

    private static fun findBestPair(
        _ tokens: Span<u32>,
        tokCount: usize,
        _ mergeLeft: Span<u32>,
        _ mergeRight: Span<u32>,
        mergeCount: usize,
        outBest: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        var bestRank: usize = 0xFFFF_FFFF
        var bestPos: usize = 0
        if tokCount < 2 {
            return false
        }
        for i in 0..(tokCount -% 1) {
            let r: usize = HfBpeTokenizer.findMergeRank(tokens[i], tokens[i +% 1], mergeLeft, mergeRight, mergeCount: mergeCount)
            if r < bestRank {
                bestRank = r
                bestPos = i
            }
        }
        if bestRank == 0xFFFF_FFFF {
            return false
        }
        outBest[0] = bestRank
        outBest[1] = bestPos
        true
    }

    private static fun applyMergeInPlace(tokens: inout Span<u32>, tokCount: usize, at pos: usize, mergedId: u32) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tokCount >= 2 && pos +% 1 < tokCount && tokCount <= tokens.count
        ensures result == tokCount -% 1
    } {
        tokens[pos] = mergedId
        var j: usize = pos +% 1
        let newCount: usize = tokCount -% 1
        for j < newCount limit 65_536 {
            tokens[j] = tokens[j +% 1]
            j +%= 1
        }
        newCount
    }

    /// Encodes `inputBytes` using greedy lowest-rank BPE merges starting from byte-level initial IDs (`0..255`).
    /// Each rule `r` in `0..mergeCount` merges `(mergeLeft[r], mergeRight[r]) -> mergeResult[r]` (lower `r` = higher priority).
    /// Returns the final number of tokens written to `outTokens[0..result)` (`0` on capacity error).
    pub static fun encodeBpe(
        _ inputBytes: Span<u8>,
        _ mergeLeft: Span<u32>,
        _ mergeRight: Span<u32>,
        _ mergeResult: Span<u32>,
        mergeCount: usize,
        outTokens: inout Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if inputBytes.count == 0 || inputBytes.count > outTokens.count || inputBytes.count > 65_536 {
            return 0
        }
        if mergeCount > mergeLeft.count || mergeCount > mergeRight.count || mergeCount > mergeResult.count {
            return 0
        }
        var count: usize = inputBytes.count
        for i in 0..count {
            outTokens[i] = inputBytes[i] as u32
        }
        var best = Span<usize>(stack: 2)
        for _step in 0..65_536 {
            if !HfBpeTokenizer.findBestPair(outTokens, tokCount: count, mergeLeft, mergeRight, mergeCount: mergeCount, &best) {
                return count
            }
            let rank: usize = best[0]
            let pos: usize = best[1]
            count = HfBpeTokenizer.applyMergeInPlace(&outTokens, tokCount: count, at: pos, mergedId: mergeResult[rank])
        }
        count
    }

    private static fun appendTokenBytes(
        tid: usize, _ vocabBytes: Span<u8>, _ vocabOffs: Span<u32>, _ vocabLens: Span<u32>,
        outBytes: inout Span<u8>, outPos: inout Span<usize>
    ) -> bool
    spec { effects no_alloc, no_recursion } {
        let p: usize = outPos[0]
        if tid < vocabOffs.count && tid < vocabLens.count && vocabLens[tid] > 0 {
            let off = vocabOffs[tid] as usize
            let len = vocabLens[tid] as usize
            if off > vocabBytes.count || vocabBytes.count -% off < len || p > outBytes.count || outBytes.count -% p < len {
                return false
            }
            for k in 0..len {
                outBytes[p +% k] = vocabBytes[off +% k]
            }
            outPos[0] = p +% len
            return true
        }
        if tid < 256 && p < outBytes.count {
            outBytes[p] = tid as u8
            outPos[0] = p +% 1
            return true
        }
        false
    }

    /// Decodes `tokens[0..tokenCount)` into UTF-8 bytes in `outBytes` using a flat vocabulary byte table.
    /// Token IDs `< 256` with `vocabLens[id] == 0` decode directly as raw byte `id as u8`; higher IDs read
    /// `vocabBytes[vocabOffs[id] .. vocabOffs[id] + vocabLens[id])`. Returns written byte count (`0` on error).
    pub static fun decodeTokens(
        _ tokens: Span<u32>,
        tokenCount: usize,
        _ vocabBytes: Span<u8>,
        _ vocabOffs: Span<u32>,
        _ vocabLens: Span<u32>,
        outBytes: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if tokenCount > tokens.count {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        for i in 0..tokenCount {
            if !HfBpeTokenizer.appendTokenBytes(tid: tokens[i] as usize, vocabBytes, vocabOffs, vocabLens, &outBytes, &pos) {
                return 0
            }
        }
        pos[0]
    }

    private static fun emitFramed(
        _ openTag: Span<u8>, _ role: Span<u8>, _ midTag: Span<u8>, _ content: Span<u8>, _ closeTag: Span<u8>,
        out: inout Span<u8>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        let ok: bool = HfBpeTokenizer.pushBytes(openTag, &out, &pos)
            && HfBpeTokenizer.pushBytes(role, &out, &pos)
            && HfBpeTokenizer.pushBytes(midTag, &out, &pos)
            && HfBpeTokenizer.pushBytes(content, &out, &pos)
            && HfBpeTokenizer.pushBytes(closeTag, &out, &pos)
        ok ? pos[0] : 0
    }

    /// Formats one `(role, content)` turn using the requested Hugging Face chat dialect (`0=ChatML`, `1=Llama3`, `2=Gemma`).
    /// Returns total bytes written into `out` (`0` if `out` is too small).
    pub static fun formatChatTurn(dialect: u32, _ role: Span<u8>, _ content: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if dialect == 1 {
            return HfBpeTokenizer.emitFramed(b"<|start_header_id|>", role, b"<|end_header_id|>\n\n", content, b"<|eot_id|>", &out)
        }
        if dialect == 2 {
            return HfBpeTokenizer.emitFramed(b"<start_of_turn>", role, b"\n", content, b"<end_of_turn>\n", &out)
        }
        HfBpeTokenizer.emitFramed(b"<|im_start|>", role, b"\n", content, b"<|im_end|>\n", &out)
    }
}

test "HfBpeTokenizer greedy lowest-rank BPE encode/decode round-trip and ChatML/Llama3/Gemma framing" {
    // Merge rules: rank 0: ('h','e')->256 ("he"), rank 1: ('l','l')->257 ("ll"), rank 2: (256, 257)->258 ("hell"), rank 3: (258,'o')->259 ("hello")
    var mL = Span<u32>(stack: 4)
    var mR = Span<u32>(stack: 4)
    var mOut = Span<u32>(stack: 4)
    mL[0] = 104
    mR[0] = 101
    mOut[0] = 256
    mL[1] = 108
    mR[1] = 108
    mOut[1] = 257
    mL[2] = 256
    mR[2] = 257
    mOut[2] = 258
    mL[3] = 258
    mR[3] = 111
    mOut[3] = 259

    var toks = Span<u32>(stack: 16)
    let nTok: usize = HfBpeTokenizer.encodeBpe(b"hello!", mL, mR, mOut, mergeCount: 4, &toks)
    // "hello!" compresses to exactly 2 tokens: [259 ("hello"), 33 ('!')]
    expect(nTok == 2 && toks[0] == 259 && toks[1] == 33)

    // Decode back to exact UTF-8 bytes
    let vBytes: Span<u8> = b"hellollhellhello"
    var vOffs = Span<u32>(stack: 260)
    var vLens = Span<u32>(stack: 260)
    vOffs[256] = 0
    vLens[256] = 2
    vOffs[257] = 5
    vLens[257] = 2
    vOffs[258] = 7
    vLens[258] = 4
    vOffs[259] = 11
    vLens[259] = 5

    var decoded = Span<u8>(stack: 16)
    let nDec: usize = HfBpeTokenizer.decodeTokens(toks, tokenCount: nTok, vBytes, vOffs, vLens, &decoded)
    expect(nDec == 6 && decoded[0] == 104 && decoded[4] == 111 && decoded[5] == 33)

    // ChatML framing: "<|im_start|>user\nhi<|im_end|>\n" (30 bytes)
    var chatBuf = Span<u8>(stack: 64)
    let chatLen: usize = HfBpeTokenizer.formatChatTurn(dialect: 0, b"user", b"hi", &chatBuf)
    expect(chatLen == 30 && chatBuf[0] == 60 && chatBuf[12] == 117)

    // Llama-3 framing: "<|start_header_id|>user<|end_header_id|>\n\nhi<|eot_id|>" (54 bytes)
    let l3Len: usize = HfBpeTokenizer.formatChatTurn(dialect: 1, b"user", b"hi", &chatBuf)
    expect(l3Len == 54)
}
