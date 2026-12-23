/// Verified Structured-Output Masking (JSON Grammar State Machine) & `<think>...</think>` Reasoning Splitter
/// (`proven mod`, zero `unsafe`, zero heap).
///
/// Ported from Basalt's `GrammarConstraint.swift` / `JSONObjectSchema.swift` & `ReasoningSplitter.swift`:
/// 1. **Fail-closed JSON Grammar Token Masker (`ConstrainedDecode`):** uses a single-register 64-bit packed DFA
///    state `(state:3 | depth:6<<3 | mask:32<<9)` + O(1) 128-bit ASCII first-byte bitmap so disallowed tokens
///    are rejected in 2 CPU instructions before `VerifiedSampler.argmaxChecked`.
/// 2. **Streaming `<think>...</think>` Reasoning Splitter (`splitReasoning`):** separates DeepSeek-R1 / Qwen3 /
///    QwQ reasoning traces from final answer text in pure byte-slice scans.
///
/// ```al
/// let sp: ReasoningRanges = ConstrainedDecode.splitReasoning(b"<think>\nplan\n</think>\n42", startsInsideReasoning: false)
/// expect(sp.hasReasoning && sp.reasonEnd -% sp.reasonStart == 4 && sp.contentEnd -% sp.contentStart == 2)
/// ```
proven mod al.std.ml.constrained_decode

/// Lexical state of an incremental JSON constrained-decoding state machine.
pub struct JsonGrammarState: Sendable {
    /// Primary state (`0=expectValue`, `1=inString`, `2=inEscape`, `3=afterValue`, `4=expectKeyOrClose`, `5=expectColon`, `6=done`, `7=invalid`).
    pub let state: u32
    /// Open `{` / `[` nesting depth (`0..32`).
    pub let depth: u32
    /// Bitmask of container kinds at depths `0..31` (`1` = object `{`, `0` = array `[`).
    pub let containerMask: u32

    /// Initial JSON grammar state expecting a root value (`{`, `[`, `"`, number, `true`, `false`, `null`).
    pub static fun initial() -> JsonGrammarState
    spec { effects no_alloc, no_recursion } {
        JsonGrammarState(state: 0, depth: 0, containerMask: 0)
    }

    /// Returns `true` iff the grammar has reached a complete, balanced root JSON value.
    pub fun isComplete() -> bool
    spec { effects no_alloc, no_recursion } {
        self.state == 6 && self.depth == 0
    }

    /// Packs `(state, depth, containerMask)` into a single 64-bit register word.
    pub fun pack() -> u64
    spec { effects no_alloc, no_recursion } {
        (self.state as u64) | ((self.depth as u64) << 3) | ((self.containerMask as u64) << 9)
    }

    /// Unpacks a 64-bit register word back into `JsonGrammarState`.
    pub static fun unpack(_ packed: u64) -> JsonGrammarState
    spec { effects no_alloc, no_recursion } {
        JsonGrammarState(
            state: (packed & 7) as u32,
            depth: ((packed >> 3) & 63) as u32,
            containerMask: ((packed >> 9) & 0xFFFF_FFFF) as u32
        )
    }
}

/// Split byte-range offsets of a `<think>...</think>` reasoning model output.
pub struct ReasoningRanges: Sendable {
    /// `true` iff a `<think>` block was present (or `startsInsideReasoning == true`).
    pub let hasReasoning: bool
    /// Start byte offset of reasoning text inside the input slice.
    pub let reasonStart: usize
    /// Exclusive end byte offset of reasoning text inside the input slice.
    pub let reasonEnd: usize
    /// Start byte offset of final answer content inside the input slice.
    pub let contentStart: usize
    /// Exclusive end byte offset of final answer content inside the input slice.
    pub let contentEnd: usize
}

/// Pure-`al` JSON constrained-decoding token masker & `<think>...</think>` reasoning splitter.
pub struct ConstrainedDecode: Sendable {
    private static fun isWs(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        b == 32 || b == 9 || b == 10 || b == 13
    }

    private static fun isDigitOrSign(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 48 && b <= 57) || b == 45
    }

    private static fun isPrimStart(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        ConstrainedDecode.isDigitOrSign(b) || b == 116 || b == 102 || b == 110
    }

    private static fun isValueCont(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        ConstrainedDecode.isWs(b) || ConstrainedDecode.isDigitOrSign(b) || b == 46 || (b >= 97 && b <= 122)
    }

    private static fun stepPackedInString(packed: u64, dep: u64, msk: u64, b: u8) -> u64
    spec { effects no_alloc, no_recursion } {
        if b == 92 {
            return 2 | (dep << 3) | (msk << 9)
        }
        if b == 34 {
            let inObj: bool = dep > 0 && ((msk >> (dep -% 1)) & 1) == 1
            let ns: u64 = dep == 0 ? 6 : (inObj ? 5 : 3)
            return ns | (dep << 3) | (msk << 9)
        }
        b >= 32 ? packed : 7
    }

    private static fun stepPackedExpectValue(dep: u64, msk: u64, b: u8) -> u64
    spec { effects no_alloc, no_recursion } {
        if b == 123 && dep < 31 {
            return 4 | ((dep +% 1) << 3) | ((msk | (1 << dep)) << 9)
        }
        if b == 91 && dep < 31 {
            return 0 | ((dep +% 1) << 3) | ((msk & (0xFFFF_FFFF ^ (1 << dep))) << 9)
        }
        if b == 34 {
            return 1 | (dep << 3) | (msk << 9)
        }
        if b == 93 && dep > 0 && ((msk >> (dep -% 1)) & 1) == 0 {
            let nd: u64 = dep -% 1
            return (nd == 0 ? 6 : 3) | (nd << 3) | (msk << 9)
        }
        ConstrainedDecode.isPrimStart(b) ? ((dep == 0 ? 6 : 3) | (dep << 3) | (msk << 9)) : 7
    }

    private static fun stepPackedAfterValue(dep: u64, msk: u64, b: u8) -> u64
    spec { effects no_alloc, no_recursion } {
        if ConstrainedDecode.isValueCont(b) {
            return 3 | (dep << 3) | (msk << 9)
        }
        let inObj: bool = dep > 0 && ((msk >> (dep -% 1)) & 1) == 1
        if b == 44 {
            return (inObj ? 4 : 0) | (dep << 3) | (msk << 9)
        }
        if ((inObj && b == 125) || (!inObj && b == 93)) && dep > 0 {
            let nd: u64 = dep -% 1
            return (nd == 0 ? 6 : 3) | (nd << 3) | (msk << 9)
        }
        7
    }

    private static fun stepPackedKeyOrColon(s: u64, dep: u64, msk: u64, b: u8) -> u64
    spec { effects no_alloc, no_recursion } {
        if s == 4 {
            if b == 34 {
                return 1 | (dep << 3) | (msk << 9)
            }
            if b == 125 && dep > 0 {
                let nd: u64 = dep -% 1
                return (nd == 0 ? 6 : 3) | (nd << 3) | (msk << 9)
            }
            return 7
        }
        b == 58 ? (0 | (dep << 3) | (msk << 9)) : 7
    }

    /// Single-register 64-bit packed DFA transition for one UTF-8 byte `b`.
    pub static fun stepPackedByte(_ packed: u64, _ b: u8) -> u64
    spec { effects no_alloc, no_recursion } {
        let s: u64 = packed & 7
        let dep: u64 = (packed >> 3) & 63
        let msk: u64 = packed >> 9
        if s == 1 {
            return ConstrainedDecode.stepPackedInString(packed: packed, dep: dep, msk: msk, b: b)
        }
        if s == 2 {
            return 1 | (dep << 3) | (msk << 9)
        }
        if s == 7 || ConstrainedDecode.isWs(b) {
            return packed
        }
        if s == 4 || s == 5 {
            return ConstrainedDecode.stepPackedKeyOrColon(s: s, dep: dep, msk: msk, b: b)
        }
        if s == 0 {
            return ConstrainedDecode.stepPackedExpectValue(dep: dep, msk: msk, b: b)
        }
        s == 3 ? ConstrainedDecode.stepPackedAfterValue(dep: dep, msk: msk, b: b) : 7
    }

    /// Advances `JsonGrammarState` by a single UTF-8 byte `b`. Returns `state == 7` (`invalid`) on violation.
    pub static fun advanceJsonByte(_ st: JsonGrammarState, _ b: u8) -> JsonGrammarState
    spec { effects no_alloc, no_recursion } {
        JsonGrammarState.unpack(ConstrainedDecode.stepPackedByte(st.pack(), b))
    }

    private static fun walkPackedToken(initPacked: u64, _ vocabBytes: Span<u8>, off: usize, len: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if len == 0 || off > vocabBytes.count || vocabBytes.count -% off < len {
            return false
        }
        var cur: u64 = initPacked
        let endOff: usize = off +% len
        var p: usize = off
        for p < endOff limit 1024 {
            let s: u64 = cur & 7
            let b: u8 = vocabBytes[p]
            if s == 1 && b >= 32 && b != 34 && b != 92 {
                p +%= 1
                continue
            }
            cur = ConstrainedDecode.stepPackedByte(cur, b)
            if (cur & 7) == 7 {
                return false
            }
            p +%= 1
        }
        true
    }

    /// Tests whether appending token bytes `vocabBytes[off .. off + len)` keeps `st` valid (`state != 7`).
    pub static fun tokenAllowed(_ st: JsonGrammarState, _ vocabBytes: Span<u8>, off: usize, len: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        ConstrainedDecode.walkPackedToken(initPacked: st.pack(), vocabBytes, off: off, len: len)
    }

    /// O(1) 128-bit ASCII bitset of first bytes accepted by `st` (rejects invalid tokens in 2 instructions).
    private static fun firstByteBitmap(_ st: JsonGrammarState, outBits: inout Span<u64>)
    spec {
        effects no_alloc, no_recursion
        requires outBits.count >= 2
    } {
        let wsLo: u64 = (1 << 9) | (1 << 10) | (1 << 13) | (1 << 32)
        if st.state == 4 {
            outBits[0] = wsLo | (1 << 34)
            outBits[1] = 1 << 61
            return
        }
        if st.state == 5 {
            outBits[0] = wsLo | (1 << 58)
            outBits[1] = 0
            return
        }
        if st.state == 1 {
            outBits[0] = 0xFFFF_FFFF_0000_0000
            outBits[1] = 0xFFFF_FFFF_FFFF_FFFF
            return
        }
        if st.state == 2 {
            outBits[0] = 0xFFFF_FFFF_FFFF_FFFF
            outBits[1] = 0xFFFF_FFFF_FFFF_FFFF
            return
        }
        if st.state == 6 || st.state == 7 {
            outBits[0] = st.state == 6 ? wsLo : 0
            outBits[1] = 0
            return
        }
        if st.state == 0 {
            outBits[0] = wsLo | (1 << 34) | (1 << 45) | (0x03FF << 48)
            outBits[1] = (1 << 27) | (1 << 29) | (1 << 38) | (1 << 46) | (1 << 52) | (1 << 59)
            return
        }
        outBits[0] = wsLo | (1 << 44) | (1 << 45) | (1 << 46) | (0x03FF << 48)
        outBits[1] = (1 << 29) | (0x03FF_FFFF << 33) | (1 << 61)
    }

    private static fun checkFirstByteBit(b0: u8, loBits: u64, hiBits: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        if b0 < 64 {
            return ((loBits >> (b0 as u64)) & 1) != 0
        }
        b0 < 128 ? (((hiBits >> ((b0 -% 64) as u64)) & 1) != 0) : true
    }

    private static fun isMaskValid(_ st: JsonGrammarState, vocabSize: usize, _ logits: Span<f32>, _ vocabOffs: Span<u32>, _ vocabLens: Span<u32>) -> bool
    spec { effects no_alloc, no_recursion } {
        st.state <= 7 && vocabSize <= logits.count && vocabSize <= vocabOffs.count && vocabSize <= vocabLens.count
    }

    /// Masks disallowed tokens in `logits[0..vocabSize)` to `-infinity` based on `st` & flat vocabulary byte table.
    /// Precomputes an O(1) 128-bit first-byte bitmap so invalid tokens fail in 2 CPU instructions on byte 0.
    /// Returns the number of tokens left unmasked (`0` triggers fail-closed refusal in `VerifiedSampler.argmaxChecked`).
    pub static fun maskLogitsForJson(
        _ st: JsonGrammarState,
        logits: inout Span<f32>,
        vocabSize: usize,
        _ vocabBytes: Span<u8>,
        _ vocabOffs: Span<u32>,
        _ vocabLens: Span<u32>
    ) -> usize
    spec { effects no_alloc, no_recursion } {
        if !ConstrainedDecode.isMaskValid(st, vocabSize: vocabSize, logits, vocabOffs, vocabLens) {
            return 0
        }
        var bits = Span<u64>(stack: 2)
        ConstrainedDecode.firstByteBitmap(st, &bits)
        let loBits: u64 = bits[0]
        let hiBits: u64 = bits[1]
        let initPacked: u64 = st.pack()
        let vLen: usize = vocabBytes.count
        let negInf: f32 = -1.0 / 0.0
        var allowed: usize = 0
        for tid in 0..vocabSize {
            let off = vocabOffs[tid] as usize
            let len = vocabLens[tid] as usize
            if len == 0 || off >= vLen {
                logits[tid] = negInf
                continue
            }
            let b0: u8 = vocabBytes[off]
            let b0Ok: bool = b0 < 64 ? (((loBits >> (b0 as u64)) & 1) != 0) : (b0 < 128 ? (((hiBits >> ((b0 -% 64) as u64)) & 1) != 0) : true)
            if b0Ok && ConstrainedDecode.walkPackedToken(initPacked: initPacked, vocabBytes, off: off, len: len) {
                allowed +%= 1
            } else {
                logits[tid] = negInf
            }
        }
        allowed
    }

    private static fun findTag(_ buf: Span<u8>, from: usize, _ tag: Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if tag.count == 0 || buf.count < tag.count || from > buf.count -% tag.count {
            return buf.count
        }
        let lim: usize = buf.count -% tag.count +% 1
        var i: usize = from
        for i < lim limit 65_536 {
            var matched = true
            for k in 0..tag.count {
                if buf[i +% k] != tag[k] {
                    matched = false
                    break
                }
            }
            if matched {
                return i
            }
            i +%= 1
        }
        buf.count
    }

    private static fun skipLeadingNewlines(_ buf: Span<u8>, from: usize, hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var i: usize = from
        for i < hi && buf[i] == 10 limit 64 {
            i +%= 1
        }
        i
    }

    private static fun trimTrailingNewlines(_ buf: Span<u8>, lo: usize, hi: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        var j: usize = hi
        for j > lo && buf[j -% 1] == 10 limit 64 {
            j -%= 1
        }
        j
    }

    /// Splits a `<think>...</think>` reasoning model completion (DeepSeek-R1 / Qwen3 / QwQ) into exact
    /// `(reasonStart..reasonEnd)` and `(contentStart..contentEnd)` byte ranges, trimming boundary newlines.
    pub static fun splitReasoning(_ text: Span<u8>, startsInsideReasoning: bool) -> ReasoningRanges
    spec { effects no_alloc, no_recursion } {
        let n: usize = text.count
        var start: usize = 0
        for start < n && ConstrainedDecode.isWs(text[start]) limit 4096 {
            start +%= 1
        }
        let openTag: Span<u8> = b"<think>"
        let closeTag: Span<u8> = b"</think>"
        var rStart: usize = 0
        if !startsInsideReasoning {
            let openPos: usize = ConstrainedDecode.findTag(text, from: start, openTag)
            if openPos != start {
                return ReasoningRanges(hasReasoning: false, reasonStart: 0, reasonEnd: 0, contentStart: 0, contentEnd: n)
            }
            rStart = openPos +% openTag.count
        }
        let closePos: usize = ConstrainedDecode.findTag(text, from: rStart, closeTag)
        let rawEnd: usize = closePos < n ? closePos : n
        let trimmedStart: usize = ConstrainedDecode.skipLeadingNewlines(text, from: rStart, hi: rawEnd)
        let trimmedEnd: usize = ConstrainedDecode.trimTrailingNewlines(text, lo: trimmedStart, hi: rawEnd)
        if closePos >= n {
            return ReasoningRanges(hasReasoning: true, reasonStart: trimmedStart, reasonEnd: trimmedEnd, contentStart: n, contentEnd: n)
        }
        let cStart: usize = ConstrainedDecode.skipLeadingNewlines(text, from: closePos +% closeTag.count, hi: n)
        ReasoningRanges(hasReasoning: true, reasonStart: trimmedStart, reasonEnd: trimmedEnd, contentStart: cStart, contentEnd: n)
    }
}

test "ConstrainedDecode JSON grammar token masker & DeepSeek/Qwen3 <think> reasoning splitter" {
    let vBytes: Span<u8> = b"{\"a\":42}INVALID"
    var vOffs = Span<u32>(stack: 4)
    var vLens = Span<u32>(stack: 4)
    vOffs[0] = 0
    vLens[0] = 1
    vOffs[1] = 1
    vLens[1] = 4
    vOffs[2] = 5
    vLens[2] = 3
    vOffs[3] = 8
    vLens[3] = 7

    var logits = Span<f32>(stack: 4)
    logits[0] = 1.0
    logits[1] = 2.0
    logits[2] = 3.0
    logits[3] = 9.0
    var st: JsonGrammarState = JsonGrammarState.initial()
    let allowed0: usize = ConstrainedDecode.maskLogitsForJson(st, &logits, vocabSize: 4, vBytes, vOffs, vLens)
    expect(allowed0 == 1 && logits[0] == 1.0 && !(logits[3] > (-1.0 / 0.0)))

    st = ConstrainedDecode.advanceJsonByte(st, 123)
    for k in 1..8 {
        st = ConstrainedDecode.advanceJsonByte(st, vBytes[k])
    }
    expect(st.isComplete())

    let msg: Span<u8> = b"<think>\nstep1\n</think>\n42"
    let sp: ReasoningRanges = ConstrainedDecode.splitReasoning(msg, startsInsideReasoning: false)
    expect(sp.hasReasoning && sp.reasonStart == 8 && sp.reasonEnd == 13 && sp.contentStart == 23 && sp.contentEnd == 25)

    let plain: Span<u8> = b"Hello <think> literal"
    let spPlain: ReasoningRanges = ConstrainedDecode.splitReasoning(plain, startsInsideReasoning: false)
    expect(!spPlain.hasReasoning && spPlain.contentStart == 0 && spPlain.contentEnd == plain.count)
}
