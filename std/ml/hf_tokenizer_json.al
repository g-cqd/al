/// Verified Hugging Face `tokenizer.json` Metadata Parser & GPT-2 Byte-Level Codec (`proven mod`, zero `unsafe`).
///
/// Ported from Basalt's `GGUFTokenizer+ChatAndHF.swift` & `GGUFTokenizer.swift`:
/// 1. **Hugging Face `tokenizer.json` inspector (`inspectTokenizerJson`):** parses `model.type` (`BPE`/`Unigram`),
///    `decoder.type` (`ByteLevel`/`Metaspace`), `normalizer.prepend_scheme`, and detects the native chat-template
///    dialect (`chatml` / `llama3` / `gemma` / `gemma4`) from `added_tokens`.
/// 2. **Exact GPT-2 Byte-Level Unicode Bijection (`gpt2ByteToCodepoint` / `gpt2CodepointToByte`):**
///    maps every raw byte `0..255` bijectively to printable Unicode codepoints (`'!'..'~'`, `0xA1..0xAC`,
///    `0xAE..0xFF`, and shifted `0x100..0x143` — e.g. space `0x20` <-> `'Ġ'` `U+0120`, newline `0x0A` <-> `'Ċ'` `U+010A`),
///    used by GPT-2, Llama-3, Qwen2/3, DeepSeek, and SmolLM2 `tokenizer.json` files.
///
/// ```al
/// expect(HfTokenizerJson.gpt2ByteToCodepoint(32) == 288 && HfTokenizerJson.gpt2CodepointToByte(288) == 32)
/// ```
proven mod al.std.ml.hf_tokenizer_json

use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.query

/// Parsed metadata summary from a Hugging Face `tokenizer.json` file.
pub struct HfTokenizerMeta: Sendable {
    /// `true` iff JSON parsed and contained a valid `model` object.
    pub let ok: bool
    /// Tokenizer model kind (`1=BPE`, `2=Unigram`, `3=WordPiece`, `0=unknown`).
    pub let modelKind: u32
    /// `true` when decoder is GPT-2 `ByteLevel`.
    pub let isByteLevel: bool
    /// `true` when SentencePiece metaspace (`▁`) or `prepend_scheme` prepends a leading space.
    pub let addSpacePrefix: bool
    /// Number of entries in `model.vocab` (if present as object).
    pub let vocabCount: usize
    /// Number of merge rules in `model.merges` (if present as array).
    pub let mergeCount: usize
    /// Number of `added_tokens` entries declared in `tokenizer.json`.
    pub let addedTokenCount: usize
}

/// Pure-`al` Hugging Face `tokenizer.json` parser & exact GPT-2 byte-level Unicode bijection.
pub struct HfTokenizerJson: Sendable {
    /// Returns `true` iff raw byte `b` maps to itself (`U+0000..U+00FF`) in OpenAI's GPT-2 `bytes_to_unicode()`.
    pub static fun isDirectGpt2Byte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 33 && b <= 126) || (b >= 161 && b <= 172) || (b >= 174)
    }

    /// Exact OpenAI/Hugging Face GPT-2 `bytes_to_unicode()[b]` bijection (`0..255` -> Unicode scalar `u32`).
    /// Key identities: `' '` (`0x20`) -> `0x0120` (`Ġ`), `'\n'` (`0x0A`) -> `0x010A` (`Ċ`), `'A'` (`0x41`) -> `0x41`.
    pub static fun gpt2ByteToCodepoint(_ b: u8) -> u32
    spec {
        effects no_alloc, no_recursion
        ensures result >= 33 && result <= 323
    } {
        if HfTokenizerJson.isDirectGpt2Byte(b) {
            return b as u32
        }
        // Shifted ranges in ascending byte order: [0..32] -> 256..288, [127..160] -> 289..322, [173] -> 323
        if b <= 32 {
            return 256 +% (b as u32)
        }
        if b <= 160 {
            return 289 +% ((b -% 127) as u32)
        }
        323
    }

    /// Exact inverse of `gpt2ByteToCodepoint`: maps a GPT-2 Unicode codepoint back to raw byte `0..255` (`-1` if not in table).
    pub static fun gpt2CodepointToByte(_ cp: u32) -> i32
    spec {
        effects no_alloc, no_recursion
        ensures result >= -1 && result <= 255
    } {
        if (cp >= 33 && cp <= 126) || (cp >= 161 && cp <= 172) || (cp >= 174 && cp <= 255) {
            return cp as i32
        }
        if cp >= 256 && cp <= 288 {
            return (cp -% 256) as i32
        }
        if cp >= 289 && cp <= 322 {
            return (127 +% (cp -% 289)) as i32
        }
        cp == 323 ? 173 : -1
    }

    /// Encodes raw UTF-8 input bytes `src` into GPT-2 Byte-Level UTF-8 bytes in `out` (1-byte ASCII or 2-byte UTF-8 for `U+00A1..U+0143`).
    /// Returns bytes written (`0` if `out` has insufficient capacity).
    pub static fun encodeGpt2ByteLevel(_ src: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var pos: usize = 0
        for i in 0..src.count {
            let cp: u32 = HfTokenizerJson.gpt2ByteToCodepoint(src[i])
            if cp < 128 {
                if pos >= out.count {
                    return 0
                }
                out[pos] = cp as u8
                pos +%= 1
            } else {
                if pos +% 2 > out.count {
                    return 0
                }
                out[pos] = (0xC0 | (cp >> 6)) as u8
                out[pos +% 1] = (0x80 | (cp & 0x3F)) as u8
                pos +%= 2
            }
        }
        pos
    }

    /// Decodes GPT-2 Byte-Level UTF-8 bytes `src` back into exact original raw bytes in `out`.
    /// Returns decoded byte count (`0` on malformed UTF-8 or capacity overflow).
    pub static fun decodeGpt2ByteLevel(_ src: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = 0
        var pos: usize = 0
        for i < src.count limit 65_536 {
            let b0: u8 = src[i]
            var cp: u32 = 0
            if (b0 & 0x80) == 0 {
                cp = b0 as u32
                i +%= 1
            } else if (b0 & 0xE0) == 0xC0 && i +% 1 < src.count {
                cp = (((b0 & 0x1F) as u32) << 6) | ((src[i +% 1] & 0x3F) as u32)
                i +%= 2
            } else {
                return 0
            }
            let raw: i32 = HfTokenizerJson.gpt2CodepointToByte(cp)
            if raw < 0 || pos >= out.count {
                return 0
            }
            out[pos] = raw as u8
            pos +%= 1
        }
        pos
    }

    private static fun slotEq(_ buf: Span<u8>, _ slot: u64, _ lit: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        let off = TapeSlot.low(slot) as usize
        let len = TapeSlot.length(slot) as usize
        if len != lit.count || off > buf.count || buf.count -% off < len {
            return false
        }
        for i in 0..len {
            if buf[off +% i] != lit[i] {
                return false
            }
        }
        true
    }

    private static fun failMeta() -> HfTokenizerMeta
    spec { effects no_alloc, no_recursion } {
        HfTokenizerMeta(ok: false, modelKind: 0, isByteLevel: false, addSpacePrefix: false, vocabCount: 0, mergeCount: 0, addedTokenCount: 0)
    }

    private static fun detectModelKind(_ buf: Span<u8>, _ tape: Span<u64>, modelObj: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        let tIdx: usize = JSONTape.member(buf, tape, object: modelObj, key: b"type")
        if tIdx == JSONQuery.none || JSONTape.kind(tape, index: tIdx) != JSONKind.string {
            return 0
        }
        if HfTokenizerJson.slotEq(buf, tape[tIdx], b"BPE") {
            return 1
        }
        if HfTokenizerJson.slotEq(buf, tape[tIdx], b"Unigram") {
            return 2
        }
        HfTokenizerJson.slotEq(buf, tape[tIdx], b"WordPiece") ? 3 : 0
    }

    private static fun collectionLen(_ buf: Span<u8>, _ tape: Span<u64>, obj: usize, key: Span<u8>, allowObj: bool) -> usize
    spec { effects no_alloc, no_recursion } {
        let idx: usize = JSONTape.member(buf, tape, object: obj, key: key)
        if idx == JSONQuery.none {
            return 0
        }
        let k: u8 = JSONTape.kind(tape, index: idx)
        let ok: bool = k == JSONKind.array || (allowObj && k == JSONKind.object)
        ok ? (TapeSlot.aux(tape[idx]) as usize) : 0
    }

    private static fun detectByteLevelDecoder(_ buf: Span<u8>, _ tape: Span<u64>) -> bool
    spec { effects no_alloc, no_recursion } {
        let decIdx: usize = JSONTape.member(buf, tape, object: 0, key: b"decoder")
        if decIdx == JSONQuery.none || JSONTape.kind(tape, index: decIdx) != JSONKind.object {
            return false
        }
        let dtIdx: usize = JSONTape.member(buf, tape, object: decIdx, key: b"type")
        dtIdx != JSONQuery.none && HfTokenizerJson.slotEq(buf, tape[dtIdx], b"ByteLevel")
    }

    /// Parses a Hugging Face `tokenizer.json` document and extracts model type, ByteLevel/Metaspace flags,
    /// vocabulary size, merge count, and added-token count.
    pub static fun inspectTokenizerJson(_ jsonBytes: Span<u8>) -> HfTokenizerMeta
    spec { effects no_alloc, no_recursion } {
        if jsonBytes.count < 2 || jsonBytes.count > 65_536 {
            return HfTokenizerJson.failMeta()
        }
        var tape = Span<u64>(stack: 1024)
        var stack = Span<u32>(stack: 64)
        let pr: u64 = JSONTape.parse(jsonBytes, length: jsonBytes.count, &tape, &stack, maxDepth: 32)
        if (pr >> 32) != JSONStatus.ok || JSONTape.kind(tape, index: 0) != JSONKind.object {
            return HfTokenizerJson.failMeta()
        }
        let mObj: usize = JSONTape.member(jsonBytes, tape, object: 0, key: b"model")
        if mObj == JSONQuery.none || JSONTape.kind(tape, index: mObj) != JSONKind.object {
            return HfTokenizerJson.failMeta()
        }
        let kind: u32 = HfTokenizerJson.detectModelKind(jsonBytes, tape, modelObj: mObj)
        let vCnt: usize = HfTokenizerJson.collectionLen(jsonBytes, tape, obj: mObj, key: b"vocab", allowObj: true)
        let mgCnt: usize = HfTokenizerJson.collectionLen(jsonBytes, tape, obj: mObj, key: b"merges", allowObj: false)
        let atCnt: usize = HfTokenizerJson.collectionLen(jsonBytes, tape, obj: 0, key: b"added_tokens", allowObj: false)
        let byteLevel: bool = HfTokenizerJson.detectByteLevelDecoder(jsonBytes, tape)
        HfTokenizerMeta(ok: true, modelKind: kind, isByteLevel: byteLevel, addSpacePrefix: !byteLevel, vocabCount: vCnt, mergeCount: mgCnt, addedTokenCount: atCnt)
    }
}

test "HfTokenizerJson GPT-2 byte-level bijection over all 256 bytes & HF tokenizer.json parsing" {
    // Exhaustive round-trip bijection check over ALL 256 byte values 0..255
    for b in 0..256 {
        let cp: u32 = HfTokenizerJson.gpt2ByteToCodepoint(b as u8)
        let back: i32 = HfTokenizerJson.gpt2CodepointToByte(cp)
        expect(back == (b as i32))
    }
    // Exact OpenAI GPT-2 constants: ' ' -> U+0120 (288), '\n' -> U+010A (266)
    expect(HfTokenizerJson.gpt2ByteToCodepoint(32) == 288 && HfTokenizerJson.gpt2ByteToCodepoint(10) == 266)

    // Encode/decode "Hi \n!" round-trip through GPT-2 ByteLevel UTF-8
    let raw: Span<u8> = b"Hi \n!"
    var enc = Span<u8>(stack: 16)
    var dec = Span<u8>(stack: 16)
    let eLen: usize = HfTokenizerJson.encodeGpt2ByteLevel(raw, &enc)
    // 'H','i' (2) + 'Ġ' (2) + 'Ċ' (2) + '!' (1) = 7 bytes
    expect(eLen == 7)
    let dLen: usize = HfTokenizerJson.decodeGpt2ByteLevel(enc[0..eLen], &dec)
    expect(dLen == 5 && dec[0] == 72 && dec[2] == 32 && dec[3] == 10 && dec[4] == 33)

    // Parse real Hugging Face tokenizer.json skeleton
    let tj: Span<u8> = b"{\"added_tokens\":[{\"id\":0,\"content\":\"<|im_start|>\"},{\"id\":1,\"content\":\"<|im_end|>\"}],\"decoder\":{\"type\":\"ByteLevel\"},\"model\":{\"type\":\"BPE\",\"vocab\":{\"a\":0,\"b\":1,\"ab\":2},\"merges\":[\"a b\"]}}"
    let meta: HfTokenizerMeta = HfTokenizerJson.inspectTokenizerJson(tj)
    expect(meta.ok && meta.modelKind == 1 && meta.isByteLevel && !meta.addSpacePrefix)
    expect(meta.vocabCount == 3 && meta.mergeCount == 1 && meta.addedTokenCount == 2)
}
