/// Verified Hugging Face `config.json` & Safetensors JSON tensor-table parser (`proven mod`, zero `unsafe`).
///
/// Directly parses Hugging Face Transformers `config.json` (Llama, Qwen2/Qwen3, Mistral, Gemma/2/3, Phi3, GPT-2,
/// plus multimodal `text_config` wrappers) and Safetensors JSON headers via `al.std.encoding.json`.
/// Follows Basalt's fail-closed rule: missing/invalid geometry or non-divisible GQA head counts are rejected
/// instead of silently defaulted.
///
/// ```al
/// let smol: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":576,\"num_hidden_layers\":30,\"num_attention_heads\":9,\"num_key_value_heads\":3,\"vocab_size\":49152}"
/// let cfg: HfModelConfig = HfConfigParser.parseConfigJson(smol)
/// expect(cfg.ok && cfg.family == 1 && cfg.headDim == 64 && cfg.numKvHeads == 3)
/// ```
proven mod al.std.ml.hf_config

use al.std.core.tape
use al.std.encoding.json.json
use al.std.encoding.json.query
use al.std.ml.gguf_safetensors
use al.std.text.string
use al.std.text.text_stream

/// Parsed & validated Hugging Face Transformer architecture configuration (`TextOutputStreamable`, `Sendable`).
pub struct HfModelConfig: TextOutputStreamable, Sendable {
    /// `true` iff JSON parsed and all architectural invariants hold (`hiddenSize > 0`, `nHeads % nKvHeads == 0`, etc.).
    pub let ok: bool
    /// Model family tag (`1=llama`, `2=qwen2`, `3=qwen3`, `4=mistral`, `5=gemma`, `6=phi3`, `7=gpt2`).
    pub let family: u32
    /// Model hidden dimension (`hidden_size`).
    pub let hiddenSize: usize
    /// Number of transformer decoder layers (`num_hidden_layers`).
    pub let numLayers: usize
    /// Number of query attention heads (`num_attention_heads`).
    pub let numHeads: usize
    /// Number of key/value heads (`num_key_value_heads`, defaults to `numHeads`).
    pub let numKvHeads: usize
    /// Per-head dimension (`head_dim` or `hiddenSize / numHeads`).
    pub let headDim: usize
    /// SwiGLU/MLP intermediate width (`intermediate_size`).
    pub let intermediateSize: usize
    /// Vocabulary size (`vocab_size`).
    pub let vocabSize: usize
    /// Maximum context window (`max_position_embeddings`).
    pub let maxPositionEmbeddings: usize
    /// `true` when `lm_head.weight` shares weights with `model.embed_tokens.weight`.
    pub let tieWordEmbeddings: bool
    /// Optional MLX quantization bits (`0` if unquantized).
    pub let quantBits: u32
    /// Optional MLX quantization group size (`0` if unquantized).
    pub let quantGroupSize: u32
    /// Error code (`0` ok, `1` bad JSON, `2` unknown model_type, `3` missing required field, `4` invalid GQA/geometry).
    pub let errCode: u32

    private static fun familyName(_ fam: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch fam {
            case 1 { b"llama" }
            case 2 { b"qwen2" }
            case 3 { b"qwen3" }
            case 4 { b"mistral" }
            case 5 { b"gemma" }
            case 6 { b"phi3" }
            case 7 { b"gpt2" }
            default { b"unknown" }
        }
    }

    private static fun appendLit(_ lit: Span<u8>, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = pos
        for i in 0..lit.count {
            if p >= dst.count { return dst.count +% 1 }
            dst[p] = lit[i]
            p +%= 1
        }
        p
    }

    private static fun appendLabeledU64(_ label: Span<u8>, _ val: u64, dst: inout Span<u8>, at pos: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var p: usize = HfModelConfig.appendLit(label, &dst, at: pos)
        if p > dst.count { return dst.count +% 1 }
        var nb = Span<u8>(stack: 24)
        let n: usize = TextFormatBuf.formatU64(val, into: &nb)
        HfModelConfig.appendLit(nb[0..n], &dst, at: p)
    }

    /// `TextOutputStreamable`: formats architecture summary (`0` allocs on `TextSpanSink`).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        var buf = Span<u8>(stack: 128)
        if !self.ok {
            var p: usize = HfModelConfig.appendLabeledU64(b"HfModelConfig(err=", self.errCode as u64, &buf, at: 0)
            p = HfModelConfig.appendLit(b")", &buf, at: p)
            return p <= buf.count && out.write(text: buf[0..p])
        }
        var p: usize = HfModelConfig.appendLit(b"HfModelConfig(", &buf, at: 0)
        p = HfModelConfig.appendLit(HfModelConfig.familyName(self.family), &buf, at: p)
        p = HfModelConfig.appendLabeledU64(b" L=", self.numLayers as u64, &buf, at: p)
        p = HfModelConfig.appendLabeledU64(b" H=", self.hiddenSize as u64, &buf, at: p)
        p = HfModelConfig.appendLabeledU64(b" heads=", self.numHeads as u64, &buf, at: p)
        p = HfModelConfig.appendLabeledU64(b"/", self.numKvHeads as u64, &buf, at: p)
        p = HfModelConfig.appendLabeledU64(b" headDim=", self.headDim as u64, &buf, at: p)
        p = HfModelConfig.appendLabeledU64(b" vocab=", self.vocabSize as u64, &buf, at: p)
        p = HfModelConfig.appendLit(b")", &buf, at: p)
        p <= buf.count && out.write(text: buf[0..p])
    }

    /// Formats this Hugging Face config summary into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// Parsed & alignment-verified Safetensors tensor entry looked up by Hugging Face tensor name (`TextOutputStreamable`, `Sendable`).
pub struct HfSafetensorsEntry: TextOutputStreamable, Sendable {
    /// `true` iff tensor name was found, dtype recognized, and offset/alignment verified against `fileBytes`.
    pub let ok: bool
    /// Element `TensorDType` tag (`0=F32`, `1=F16`, `2=BF16`, `3=F8_E4M3`, `4=F8_E5M2`, `5=I32`, `6=I8`, `7=U8`).
    pub let dtype: u32
    /// Tensor rank (`1..=4`).
    pub let rank: u32
    /// Outermost dimension (`shape[0]`).
    pub let dim0: u64
    /// Second dimension (`shape[1]`, `1` when rank < 2).
    pub let dim1: u64
    /// Absolute byte offset in the `.safetensors` file (`dataOffset + start`).
    pub let fileOffset: u64
    /// Exact payload byte length (`end - start`).
    pub let byteCount: u64

    /// `TextOutputStreamable`: formats tensor dtype, shape, offset, and byte length (`0` allocs).
    pub fun write(to out: inout some TextOutputStream) -> bool
    spec { effects no_alloc, no_recursion } {
        if !self.ok { return out.write(text: b"HfSafetensorsEntry(invalid)") }
        var bT = Span<u8>(stack: 16)
        var b0 = Span<u8>(stack: 24)
        var b1 = Span<u8>(stack: 24)
        var bO = Span<u8>(stack: 24)
        var bB = Span<u8>(stack: 24)
        let nT: usize = TextFormatBuf.formatU64(self.dtype as u64, into: &bT)
        let n0: usize = TextFormatBuf.formatU64(self.dim0, into: &b0)
        let n1: usize = TextFormatBuf.formatU64(self.dim1, into: &b1)
        let nO: usize = TextFormatBuf.formatU64(self.fileOffset, into: &bO)
        let nB: usize = TextFormatBuf.formatU64(self.byteCount, into: &bB)
        out.write(text: b"HfSafetensorsEntry(dtype=") && out.write(text: bT[0..nT])
            && out.write(text: b" shape=[") && out.write(text: b0[0..n0]) && out.write(text: b",") && out.write(text: b1[0..n1])
            && out.write(text: b"] off=") && out.write(text: bO[0..nO])
            && out.write(text: b" bytes=") && out.write(text: bB[0..nB]) && out.write(text: b")")
    }

    /// Formats this Safetensors entry into an owned `String`.
    pub fun toString() -> String {
        var s = String(capacity: 96)
        _ = self.write(to: &s)
        s
    }
}

/// `al` Hugging Face `config.json` & Safetensors header metadata parser.
pub struct HfConfigParser: Sendable {
    private static fun failConfig(_ code: u32) -> HfModelConfig
    spec { effects no_alloc, no_recursion } {
        HfModelConfig(
            ok: false, family: 0, hiddenSize: 0, numLayers: 0, numHeads: 0, numKvHeads: 0, headDim: 0,
            intermediateSize: 0, vocabSize: 0, maxPositionEmbeddings: 0, tieWordEmbeddings: false,
            quantBits: 0, quantGroupSize: 0, errCode: code
        )
    }

    private static fun failEntry() -> HfSafetensorsEntry
    spec { effects no_alloc, no_recursion } {
        HfSafetensorsEntry(ok: false, dtype: 0, rank: 0, dim0: 0, dim1: 0, fileOffset: 0, byteCount: 0)
    }

    private static fun slotMatches(_ buf: Span<u8>, _ slot: u64, _ lit: Span<u8>) -> bool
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

    private static fun classifyModelType(_ buf: Span<u8>, _ slot: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if HfConfigParser.slotMatches(buf, slot, b"llama") {
            return 1
        }
        if HfConfigParser.slotMatches(buf, slot, b"qwen2") {
            return 2
        }
        if HfConfigParser.slotMatches(buf, slot, b"qwen3") {
            return 3
        }
        if HfConfigParser.slotMatches(buf, slot, b"mistral") {
            return 4
        }
        if HfConfigParser.slotMatches(buf, slot, b"gemma") || HfConfigParser.slotMatches(buf, slot, b"gemma2") || HfConfigParser.slotMatches(buf, slot, b"gemma3") {
            return 5
        }
        if HfConfigParser.slotMatches(buf, slot, b"phi3") {
            return 6
        }
        HfConfigParser.slotMatches(buf, slot, b"gpt2") ? 7 : 0
    }

    private static fun classifySafetensorsDtype(_ buf: Span<u8>, _ slot: u64) -> u32
    spec { effects no_alloc, no_recursion } {
        if HfConfigParser.slotMatches(buf, slot, b"F32") {
            return 0
        }
        if HfConfigParser.slotMatches(buf, slot, b"F16") {
            return 1
        }
        if HfConfigParser.slotMatches(buf, slot, b"BF16") {
            return 2
        }
        if HfConfigParser.slotMatches(buf, slot, b"F8_E4M3") {
            return 3
        }
        if HfConfigParser.slotMatches(buf, slot, b"F8_E5M2") {
            return 4
        }
        if HfConfigParser.slotMatches(buf, slot, b"I32") {
            return 5
        }
        if HfConfigParser.slotMatches(buf, slot, b"I8") {
            return 6
        }
        HfConfigParser.slotMatches(buf, slot, b"U8") ? 7 : 99
    }

    private static fun readPosInt(_ buf: Span<u8>, _ tape: Span<u64>, obj: usize, key: Span<u8>, fallback: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let idx: usize = JSONTape.member(buf, tape, object: obj, key: key)
        if idx == JSONQuery.none || JSONTape.kind(tape, index: idx) != JSONKind.number {
            return fallback
        }
        if JSONQuery.integerStatus(buf, tape, index: idx) != 0 {
            return fallback
        }
        let v: i64 = JSONQuery.integerValue(buf, tape, index: idx)
        v > 0 ? (v as usize) : fallback
    }

    private static fun readBoolOr(_ buf: Span<u8>, _ tape: Span<u64>, obj: usize, key: Span<u8>, fallback: bool) -> bool
    spec { effects no_alloc, no_recursion } {
        let idx: usize = JSONTape.member(buf, tape, object: obj, key: key)
        if idx == JSONQuery.none {
            return fallback
        }
        let k: u8 = JSONTape.kind(tape, index: idx)
        k == JSONKind.boolTrue ? true : (k == JSONKind.boolFalse ? false : fallback)
    }

    private static fun readQuantPair(_ buf: Span<u8>, _ tape: Span<u64>, root: usize, outBits: inout Span<u32>) {
        outBits[0] = 0
        outBits[1] = 0
        let qObj: usize = JSONTape.member(buf, tape, object: root, key: b"quantization")
        if qObj == JSONQuery.none || JSONTape.kind(tape, index: qObj) != JSONKind.object {
            return
        }
        outBits[0] = HfConfigParser.readPosInt(buf, tape, obj: qObj, key: b"bits", fallback: 0) as u32
        outBits[1] = HfConfigParser.readPosInt(buf, tape, obj: qObj, key: b"group_size", fallback: 0) as u32
    }

    private static fun resolveHeadDim(_ buf: Span<u8>, _ tape: Span<u64>, cfgObj: usize, hidden: usize, heads: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let explicitHd: usize = HfConfigParser.readPosInt(buf, tape, obj: cfgObj, key: b"head_dim", fallback: 0)
        if explicitHd > 0 {
            return (explicitHd % 2) == 0 ? explicitHd : 0
        }
        if (hidden % heads) != 0 {
            return 0
        }
        let hd: usize = hidden / heads
        (hd > 0 && (hd % 2) == 0) ? hd : 0
    }

    private static fun buildValidatedConfig(
        _ buf: Span<u8>, _ tape: Span<u64>, cfgObj: usize, fam: u32
    ) -> HfModelConfig
    spec { effects no_alloc, no_recursion } {
        let hidden: usize = HfConfigParser.readPosInt(buf, tape, obj: cfgObj, key: b"hidden_size", fallback: 0)
        let layers: usize = HfConfigParser.readPosInt(buf, tape, obj: cfgObj, key: b"num_hidden_layers", fallback: 0)
        let heads: usize = HfConfigParser.readPosInt(buf, tape, obj: cfgObj, key: b"num_attention_heads", fallback: 0)
        let vocab: usize = HfConfigParser.readPosInt(buf, tape, obj: cfgObj, key: b"vocab_size", fallback: 0)
        if hidden == 0 || layers == 0 || heads == 0 || vocab == 0 {
            return HfConfigParser.failConfig(3)
        }
        let kvHeads: usize = HfConfigParser.readPosInt(buf, tape, obj: cfgObj, key: b"num_key_value_heads", fallback: heads)
        let headDim: usize = HfConfigParser.resolveHeadDim(buf, tape, cfgObj: cfgObj, hidden: hidden, heads: heads)
        if kvHeads == 0 || kvHeads > heads || (heads % kvHeads) != 0 || headDim == 0 {
            return HfConfigParser.failConfig(4)
        }
        let inter: usize = HfConfigParser.readPosInt(buf, tape, obj: cfgObj, key: b"intermediate_size", fallback: hidden *% 4)
        let maxPos: usize = HfConfigParser.readPosInt(buf, tape, obj: cfgObj, key: b"max_position_embeddings", fallback: 2048)
        let tieInner: bool = HfConfigParser.readBoolOr(buf, tape, obj: cfgObj, key: b"tie_word_embeddings", fallback: false)
        let tie: bool = HfConfigParser.readBoolOr(buf, tape, obj: 0, key: b"tie_word_embeddings", fallback: tieInner)
        var qPair = Span<u32>(stack: 2)
        HfConfigParser.readQuantPair(buf, tape, root: 0, &qPair)
        HfModelConfig(
            ok: true, family: fam, hiddenSize: hidden, numLayers: layers, numHeads: heads,
            numKvHeads: kvHeads, headDim: headDim, intermediateSize: inter, vocabSize: vocab,
            maxPositionEmbeddings: maxPos, tieWordEmbeddings: tie, quantBits: qPair[0],
            quantGroupSize: qPair[1], errCode: 0
        )
    }

    /// Parses and validates a Hugging Face `config.json` document (`text_config` multimodal wrapper supported).
    pub static fun parseConfigJson(_ jsonBytes: Span<u8>) -> HfModelConfig
    spec { effects no_alloc, no_recursion } {
        if jsonBytes.count < 2 || jsonBytes.count > 65_536 {
            return HfConfigParser.failConfig(1)
        }
        var tape = Span<u64>(stack: 1024)
        var stack = Span<u32>(stack: 64)
        let pr: u64 = JSONTape.parse(jsonBytes, &tape, &stack, maxDepth: 32)
        if (pr >> 32) != JSONStatus.ok || JSONTape.kind(tape, index: 0) != JSONKind.object {
            return HfConfigParser.failConfig(1)
        }
        let tc: usize = JSONTape.member(jsonBytes, tape, object: 0, key: b"text_config")
        let cfgObj: usize = (tc != JSONQuery.none && JSONTape.kind(tape, index: tc) == JSONKind.object) ? tc : 0
        let mtIdx: usize = JSONTape.member(jsonBytes, tape, object: cfgObj, key: b"model_type")
        if mtIdx == JSONQuery.none || JSONTape.kind(tape, index: mtIdx) != JSONKind.string {
            return HfConfigParser.failConfig(2)
        }
        let fam: u32 = HfConfigParser.classifyModelType(jsonBytes, tape[mtIdx])
        fam == 0 ? HfConfigParser.failConfig(2) : HfConfigParser.buildValidatedConfig(jsonBytes, tape, cfgObj: cfgObj, fam: fam)
    }

    private static fun parseDims(_ buf: Span<u8>, _ tape: Span<u64>, shapeArr: usize, outDims: inout Span<u64>) -> u32
    spec { effects no_alloc, no_recursion } {
        let count = TapeSlot.aux(tape[shapeArr]) as usize
        if count == 0 || count > 4 {
            return 0
        }
        outDims[0] = 1
        outDims[1] = 1
        for i in 0..count {
            let el: usize = JSONQuery.element(tape, array: shapeArr, index: i)
            if el == JSONQuery.none || JSONQuery.integerStatus(buf, tape, index: el) != 0 {
                return 0
            }
            let v: i64 = JSONQuery.integerValue(buf, tape, index: el)
            if v <= 0 {
                return 0
            }
            if i < 2 {
                outDims[i] = v as u64
            }
        }
        count as u32
    }

    private static fun parseOffsetPair(_ buf: Span<u8>, _ tape: Span<u64>, offArr: usize, outPair: inout Span<u64>) -> bool
    spec { effects no_alloc, no_recursion } {
        let sEl: usize = JSONQuery.element(tape, array: offArr, index: 0)
        let eEl: usize = JSONQuery.element(tape, array: offArr, index: 1)
        if sEl == JSONQuery.none || eEl == JSONQuery.none {
            return false
        }
        if JSONQuery.integerStatus(buf, tape, index: sEl) != 0 || JSONQuery.integerStatus(buf, tape, index: eEl) != 0 {
            return false
        }
        let sVal: i64 = JSONQuery.integerValue(buf, tape, index: sEl)
        let eVal: i64 = JSONQuery.integerValue(buf, tape, index: eEl)
        if sVal < 0 || eVal < sVal {
            return false
        }
        outPair[0] = sVal as u64
        outPair[1] = eVal as u64
        true
    }

    private static fun decodeSafetensorsObj(
        _ headerJson: Span<u8>, _ tape: Span<u64>, ent: usize, dataOffset: u64, fileBytes: u64
    ) -> HfSafetensorsEntry
    spec { effects no_alloc, no_recursion } {
        let dtIdx: usize = JSONTape.member(headerJson, tape, object: ent, key: b"dtype")
        let shIdx: usize = JSONTape.member(headerJson, tape, object: ent, key: b"shape")
        let offIdx: usize = JSONTape.member(headerJson, tape, object: ent, key: b"data_offsets")
        if dtIdx == JSONQuery.none || shIdx == JSONQuery.none || offIdx == JSONQuery.none {
            return HfConfigParser.failEntry()
        }
        if JSONTape.kind(tape, index: dtIdx) != JSONKind.string || JSONTape.kind(tape, index: shIdx) != JSONKind.array || JSONTape.kind(tape, index: offIdx) != JSONKind.array {
            return HfConfigParser.failEntry()
        }
        let dt: u32 = HfConfigParser.classifySafetensorsDtype(headerJson, tape[dtIdx])
        var dims = Span<u64>(stack: 2)
        var pair = Span<u64>(stack: 2)
        let rank: u32 = HfConfigParser.parseDims(headerJson, tape, shapeArr: shIdx, &dims)
        if dt == 99 || rank == 0 || !HfConfigParser.parseOffsetPair(headerJson, tape, offArr: offIdx, &pair) {
            return HfConfigParser.failEntry()
        }
        let span: VerifiedTensorSpan = WeightFormatValidator.validateSafetensorsTensorSpan(
            dataOffset: dataOffset, startOffset: pair[0], endOffset: pair[1], dtype: dt, fileBytes: fileBytes
        )
        if !span.ok {
            return HfConfigParser.failEntry()
        }
        HfSafetensorsEntry(
            ok: true, dtype: dt, rank: rank, dim0: dims[0], dim1: dims[1],
            fileOffset: span.fileOffset, byteCount: span.byteCount
        )
    }

    /// Looks up Hugging Face tensor `tensorName` inside a Safetensors JSON header and verifies its alignment & bounds.
    pub static fun lookupSafetensorsTensor(
        _ headerJson: Span<u8>,
        dataOffset: u64,
        fileBytes: u64,
        tensorName: Span<u8>
    ) -> HfSafetensorsEntry
    spec { effects no_alloc, no_recursion } {
        if headerJson.count < 2 || headerJson.count > 65_536 {
            return HfConfigParser.failEntry()
        }
        var tape = Span<u64>(stack: 1024)
        var stack = Span<u32>(stack: 64)
        let pr: u64 = JSONTape.parse(headerJson, &tape, &stack, maxDepth: 32)
        if (pr >> 32) != JSONStatus.ok || JSONTape.kind(tape, index: 0) != JSONKind.object {
            return HfConfigParser.failEntry()
        }
        let ent: usize = JSONTape.member(headerJson, tape, object: 0, key: tensorName)
        if ent == JSONQuery.none || JSONTape.kind(tape, index: ent) != JSONKind.object {
            return HfConfigParser.failEntry()
        }
        HfConfigParser.decodeSafetensorsObj(headerJson, tape, ent: ent, dataOffset: dataOffset, fileBytes: fileBytes)
    }
}

test "HfConfigParser parses SmolLM2/Llama & Qwen3 config.json, rejects bad GQA & resolves Safetensors tensors" {
    // 1. Real SmolLM2-135M Hugging Face config.json
    let smol: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":576,\"num_hidden_layers\":30,\"num_attention_heads\":9,\"num_key_value_heads\":3,\"intermediate_size\":1536,\"vocab_size\":49152,\"max_position_embeddings\":8192,\"tie_word_embeddings\":true}"
    let c: HfModelConfig = HfConfigParser.parseConfigJson(smol)
    expect(c.ok && c.family == 1 && c.hiddenSize == 576 && c.numLayers == 30)
    expect(c.numHeads == 9 && c.numKvHeads == 3 && c.headDim == 64 && c.intermediateSize == 1536)
    expect(c.vocabSize == 49152 && c.maxPositionEmbeddings == 8192 && c.tieWordEmbeddings)

    // 2. Multimodal wrapped text_config + MLX quantization
    let qwen: Span<u8> = b"{\"text_config\":{\"model_type\":\"qwen3\",\"hidden_size\":1024,\"num_hidden_layers\":28,\"num_attention_heads\":16,\"num_key_value_heads\":8,\"head_dim\":128,\"intermediate_size\":3072,\"vocab_size\":151936},\"quantization\":{\"bits\":4,\"group_size\":64}}"
    let q: HfModelConfig = HfConfigParser.parseConfigJson(qwen)
    expect(q.ok && q.family == 3 && q.headDim == 128 && q.quantBits == 4 && q.quantGroupSize == 64)

    // 3. Fail-closed on non-divisible GQA head count (9 heads / 4 kv heads)
    let badGqa: Span<u8> = b"{\"model_type\":\"llama\",\"hidden_size\":576,\"num_hidden_layers\":1,\"num_attention_heads\":9,\"num_key_value_heads\":4,\"vocab_size\":100}"
    let bg: HfModelConfig = HfConfigParser.parseConfigJson(badGqa)
    expect(!bg.ok && bg.errCode == 4)

    // 4. Safetensors JSON tensor entry lookup + Basalt §4.5 alignment enforcement
    let stJson: Span<u8> = b"{\"model.embed_tokens.weight\":{\"dtype\":\"F32\",\"shape\":[4,8],\"data_offsets\":[0,128]},\"bad.f16\":{\"dtype\":\"F16\",\"shape\":[4],\"data_offsets\":[1,9]}}"
    let emb: HfSafetensorsEntry = HfConfigParser.lookupSafetensorsTensor(stJson, dataOffset: 256, fileBytes: 4096, tensorName: b"model.embed_tokens.weight")
    expect(emb.ok && emb.dtype == 0 && emb.rank == 2 && emb.dim0 == 4 && emb.dim1 == 8 && emb.fileOffset == 256 && emb.byteCount == 128)
    let badOdd: HfSafetensorsEntry = HfConfigParser.lookupSafetensorsTensor(stJson, dataOffset: 256, fileBytes: 4096, tensorName: b"bad.f16")
    expect(!badOdd.ok)
}
