/// Pure `@export("C")` / `@export("symbol_name")` FFI Export Synthesizer (`proven mod`).
///
/// Strips `@export("...")` attributes prior to parsing and synthesizes unmangled top-level C-ABI
/// forwarding wrappers for struct `pub static fun` methods or custom C symbol names, preserving
/// `spec { requires ... }` clauses so `LlvmSpecGuard.emitRequiresGuards` enforces FFI preconditions
/// at runtime entry with zero `unsafe` boilerplate.
proven mod compiler.emit.ffi_export_synth

/// Stateless `@export("C")` / `@export("name")` source transform.
pub struct FfiExportSynth {
    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..s.count {
            FfiExportSynth.pushByte(s[i], &out, &pos)
        }
    }

    private static fun pushSlice(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        for i < hi && i < s.count limit 65_536 {
            FfiExportSynth.pushByte(s[i], &out, &pos)
            i +%= 1
        }
    }

    private static fun matchAt(_ s: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool {
        if idx +% pat.count > hi || idx +% pat.count > s.count {
            return false
        }
        for j in 0..pat.count {
            if s[idx +% j] != pat[j] {
                return false
            }
        }
        true
    }

    private static fun isIdentByte(_ b: u8) -> bool {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    private static fun skipWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && (s[i] == ' ' || s[i] == '\t' || s[i] == '\r' || s[i] == '\n') limit 4096 {
            i +%= 1
        }
        i
    }

    private static fun scanIdentEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && FfiExportSynth.isIdentByte(s[i]) limit 128 {
            i +%= 1
        }
        i
    }

    private static fun findByte(_ s: Span<u8>, from: usize, hi: usize, ch: u8) -> usize {
        var i: usize = from
        for i < hi limit 16_384 {
            if s[i] == ch {
                return i
            }
            i +%= 1
        }
        hi
    }

    private static fun findMatchingParen(_ s: Span<u8>, openIdx: usize, hi: usize) -> usize {
        var d: u32 = 0
        var i: usize = openIdx
        for i < hi limit 4096 {
            if s[i] == '(' {
                d +%= 1
            } else if s[i] == ')' {
                d -%= 1
                if d == 0 {
                    return i
                }
            }
            i +%= 1
        }
        hi
    }

    private static fun isExportAtLineStart(_ src: Span<u8>, at i: usize, base: usize, end: usize) -> bool {
        if src[i] != '@' || !FfiExportSynth.matchAt(src, at: i, hi: end, b"@export(") {
            return false
        }
        var k: usize = i
        for k > base limit 256 {
            k -%= 1
            let c: u8 = src[k]
            if c == '\n' {
                return true
            }
            if c != ' ' && c != '\t' {
                return false
            }
        }
        true
    }

    /// Fast O(n) pre-scan returning `true` iff `src[off..off+len]` contains a line-leading `@export(`.
    pub static fun containsExportAttr(_ src: Span<u8>, off: usize, len: usize) -> bool {
        if len < 10 || off > src.count || len > src.count -% off {
            return false
        }
        let end: usize = off +% len
        let lim: usize = end -% 7
        for i in off..lim {
            if FfiExportSynth.isExportAtLineStart(src, at: i, base: off, end: end) {
                return true
            }
        }
        false
    }

    private static fun sliceEq(_ s: Span<u8>, aLo: usize, aHi: usize, bLo: usize, bHi: usize) -> bool {
        if aHi -% aLo != bHi -% bLo {
            return false
        }
        for i in 0..(aHi -% aLo) {
            if s[aLo +% i] != s[bLo +% i] {
                return false
            }
        }
        true
    }

    private static fun emitOneCallArg(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let p0: usize = FfiExportSynth.skipWs(src, pos0: lo, hi: hi)
        let colon: usize = FfiExportSynth.findByte(src, from: p0, hi: hi, ch: ':')
        if colon >= hi {
            return
        }
        let w1e: usize = FfiExportSynth.scanIdentEnd(src, pos0: p0, hi: colon)
        let w2s: usize = FfiExportSynth.skipWs(src, pos0: w1e, hi: colon)
        let w2e: usize = FfiExportSynth.scanIdentEnd(src, pos0: w2s, hi: colon)
        let isAnon: bool = w1e -% p0 == 1 && src[p0] == '_'
        let nameLo: usize = w2e > w2s ? w2s : p0
        let nameHi: usize = w2e > w2s ? w2e : w1e
        let tyS: usize = FfiExportSynth.skipWs(src, pos0: colon +% 1, hi: hi)
        let isInout: bool = FfiExportSynth.matchAt(src, at: tyS, hi: hi, b"inout ")
        if !isAnon && !isInout {
            FfiExportSynth.pushSlice(src, lo: p0, hi: w1e, &out, &pos)
            FfiExportSynth.pushBytes(b": ", &out, &pos)
        }
        if isInout {
            FfiExportSynth.pushByte('&', &out, &pos)
        }
        FfiExportSynth.pushSlice(src, lo: nameLo, hi: nameHi, &out, &pos)
    }

    private static fun delimDelta(_ b: u8) -> i32 {
        if b == '<' || b == '(' || b == '[' {
            return 1
        }
        (b == '>' || b == ')' || b == ']') ? -1 : 0
    }

    private static fun emitForwardCallArgs(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var cur: usize = lo
        var i: usize = lo
        var depth: i32 = 0
        var first = true
        for i < hi limit 4096 {
            let d: i32 = FfiExportSynth.delimDelta(src[i])
            if d != 0 {
                depth = (depth +% d) < 0 ? 0 : (depth +% d)
            } else if src[i] == ',' && depth == 0 {
                if !first {
                    FfiExportSynth.pushBytes(b", ", &out, &pos)
                }
                FfiExportSynth.emitOneCallArg(src, lo: cur, hi: i, &out, &pos)
                first = false
                cur = i +% 1
            }
            i +%= 1
        }
        if FfiExportSynth.skipWs(src, pos0: cur, hi: hi) < hi {
            if !first {
                FfiExportSynth.pushBytes(b", ", &out, &pos)
            }
            FfiExportSynth.emitOneCallArg(src, lo: cur, hi: hi, &out, &pos)
        }
    }

    private static fun emitExportWrapper(
        _ src: Span<u8>, _ info: Span<usize>, ownerLo: usize, ownerHi: usize,
        wrapOut: inout Span<u8>, wrapPos: inout Span<usize>
    ) {
        FfiExportSynth.pushBytes(b"\npub fun ", &wrapOut, &wrapPos)
        FfiExportSynth.pushSlice(src, lo: info[0], hi: info[1], &wrapOut, &wrapPos)
        FfiExportSynth.pushSlice(src, lo: info[4], hi: info[6], &wrapOut, &wrapPos)
        FfiExportSynth.pushBytes(b"{\n    ", &wrapOut, &wrapPos)
        if ownerHi > ownerLo {
            FfiExportSynth.pushSlice(src, lo: ownerLo, hi: ownerHi, &wrapOut, &wrapPos)
            FfiExportSynth.pushByte('.', &wrapOut, &wrapPos)
        }
        FfiExportSynth.pushSlice(src, lo: info[2], hi: info[3], &wrapOut, &wrapPos)
        FfiExportSynth.pushByte('(', &wrapOut, &wrapPos)
        FfiExportSynth.emitForwardCallArgs(src, lo: info[4] +% 1, hi: info[5], &wrapOut, &wrapPos)
        FfiExportSynth.pushBytes(b")\n}\n", &wrapOut, &wrapPos)
    }

    private static fun skipPubStatic(_ src: Span<u8>, pos0: usize) -> usize {
        var p: usize = FfiExportSynth.skipWs(src, pos0: pos0, hi: src.count)
        if FfiExportSynth.matchAt(src, at: p, hi: src.count, b"pub ") {
            p = FfiExportSynth.skipWs(src, pos0: p +% 4, hi: src.count)
        }
        if FfiExportSynth.matchAt(src, at: p, hi: src.count, b"static ") {
            p = FfiExportSynth.skipWs(src, pos0: p +% 7, hi: src.count)
        }
        p
    }

    private static fun skipBracedBlock(_ src: Span<u8>, openBrace: usize) -> usize {
        var depth: u32 = 1
        var i: usize = openBrace +% 1
        for i < src.count && depth > 0 limit 4096 {
            if src[i] == '{' {
                depth +%= 1
            } else if src[i] == '}' {
                depth -%= 1
            }
            i +%= 1
        }
        i
    }

    private static fun findBodyBrace(_ src: Span<u8>, from: usize) -> usize {
        let b: usize = FfiExportSynth.findByte(src, from: from, hi: src.count, ch: '{')
        if b >= src.count {
            return src.count
        }
        var k: usize = b
        for k > from && (src[k -% 1] == ' ' || src[k -% 1] == '\t' || src[k -% 1] == '\r' || src[k -% 1] == '\n') limit 64 {
            k -%= 1
        }
        if k >= 4 && FfiExportSynth.matchAt(src, at: k -% 4, hi: k, b"spec") {
            let afterSpec: usize = FfiExportSynth.skipBracedBlock(src, openBrace: b)
            return FfiExportSynth.findByte(src, from: afterSpec, hi: src.count, ch: '{')
        }
        b
    }

    private static fun parseExportHeader(
        _ src: Span<u8>, atPos: usize, ownerLo: usize, ownerHi: usize,
        wrapOut: inout Span<u8>, wrapPos: inout Span<usize>
    ) -> usize {
        let q0: usize = FfiExportSynth.findByte(src, from: atPos +% 8, hi: src.count, ch: '"')
        let q1: usize = q0 +% 1 < src.count ? FfiExportSynth.findByte(src, from: q0 +% 1, hi: src.count, ch: '"') : src.count
        let rpAttr: usize = FfiExportSynth.findByte(src, from: q1, hi: src.count, ch: ')')
        let afterAttr: usize = rpAttr < src.count ? (rpAttr +% 1) : src.count
        let p: usize = FfiExportSynth.skipPubStatic(src, pos0: afterAttr)
        if !FfiExportSynth.matchAt(src, at: p, hi: src.count, b"fun ") {
            return afterAttr
        }
        var info = Span<usize>(stack: 7)
        info[2] = FfiExportSynth.skipWs(src, pos0: p +% 4, hi: src.count)
        info[3] = FfiExportSynth.scanIdentEnd(src, pos0: info[2], hi: src.count)
        info[4] = FfiExportSynth.findByte(src, from: info[3], hi: src.count, ch: '(')
        info[5] = info[4] < src.count ? FfiExportSynth.findMatchingParen(src, openIdx: info[4], hi: src.count) : src.count
        info[6] = FfiExportSynth.findBodyBrace(src, from: info[5] +% 1)
        let isCDefault: bool = q1 -% (q0 +% 1) == 1 && src[q0 +% 1] == 'C'
        info[0] = isCDefault ? info[2] : (q0 +% 1)
        info[1] = isCDefault ? info[3] : q1
        let needWrap: bool = ownerHi > ownerLo || !FfiExportSynth.sliceEq(src, aLo: info[0], aHi: info[1], bLo: info[2], bHi: info[3])
        if needWrap && info[5] < src.count && info[6] < src.count {
            FfiExportSynth.emitExportWrapper(src, info, ownerLo: ownerLo, ownerHi: ownerHi, &wrapOut, &wrapPos)
        }
        afterAttr
    }

    private static fun updateStructOwner(
        _ src: Span<u8>, at i: usize, braceDepth: u32, owner: inout Span<usize>
    ) {
        if braceDepth == 0 && FfiExportSynth.matchAt(src, at: i, hi: src.count, b"struct ") {
            let ns: usize = FfiExportSynth.skipWs(src, pos0: i +% 7, hi: src.count)
            let ne: usize = FfiExportSynth.scanIdentEnd(src, pos0: ns, hi: src.count)
            if ne > ns {
                owner[0] = ns
                owner[1] = ne
            }
        }
    }

    /// Strips `@export("...")` from `src` and appends unmangled C-ABI wrappers into `out`.
    pub static fun expandSource(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        if !FfiExportSynth.containsExportAttr(src, off: 0, len: src.count) {
            return 0
        }
        var pos = Span<usize>(stack: 1)
        var wrapBuf = Span<u8>(heap: 32_768)
        var wrapPos = Span<usize>(stack: 1)
        var owner = Span<usize>(stack: 2)
        var braceDepth: u32 = 0
        var i: usize = 0
        for i < src.count limit 262_144 {
            FfiExportSynth.updateStructOwner(src, at: i, braceDepth: braceDepth, &owner)
            if src[i] == '{' {
                braceDepth +%= 1
            } else if src[i] == '}' && braceDepth > 0 {
                braceDepth -%= 1
                if braceDepth == 0 {
                    owner[0] = 0
                    owner[1] = 0
                }
            }
            if FfiExportSynth.isExportAtLineStart(src, at: i, base: 0, end: src.count) {
                let oLo: usize = braceDepth > 0 ? owner[0] : 0
                let oHi: usize = braceDepth > 0 ? owner[1] : 0
                i = FfiExportSynth.parseExportHeader(src, atPos: i, ownerLo: oLo, ownerHi: oHi, &wrapBuf, &wrapPos)
                continue
            }
            FfiExportSynth.pushByte(src[i], &out, &pos)
            i +%= 1
        }
        if wrapPos[0] > 0 {
            FfiExportSynth.pushSlice(wrapBuf, lo: 0, hi: wrapPos[0], &out, &pos)
        }
        wrapBuf.deallocate()
        pos[0]
    }
}

test "FfiExportSynth strips @export and synthesizes C-ABI wrapper for struct static fun" {
    let src: Span<u8> = b"mod m\npub struct Kernels {\n    @export(\"al_add_c\")\n    pub static fun add(_ a: i64, b: i64) -> i64 { a +% b }\n}\n"
    expect(FfiExportSynth.containsExportAttr(src, off: 0, len: src.count))
    var out = Span<u8>(stack: 2048)
    let n: usize = FfiExportSynth.expandSource(src, &out)
    expect(n > src.count)
    expect(!FfiExportSynth.containsExportAttr(out, off: 0, len: n))
}
