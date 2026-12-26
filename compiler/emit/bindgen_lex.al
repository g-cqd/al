/// Pure Lexical, Type-Classification, and C-Symbol Validation Helpers for `BindgenEmit` & `FfiExportSynth` (`proven mod`).
proven mod compiler.emit.bindgen_lex

use compiler.emit.synth_core

/// Stateless comment-skipping, module-guard naming, C-keyword, scalar/span classification, and C-identifier helpers.
pub struct BindgenLex {
    /// Returns `true` iff `b` is an ASCII identifier byte `[A-Za-z0-9_]`.
    pub static fun isIdentByte(_ b: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }

    /// Returns `true` iff `s[lo..hi)` is a valid non-empty C11 identifier `[A-Za-z_][A-Za-z0-9_]*`.
    pub static fun isValidCSym(_ s: Span<u8>, lo: usize, hi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        guard hi > lo && hi <= s.count else { return false }
        let b0: u8 = s[lo]
        guard (b0 >= 'a' && b0 <= 'z') || (b0 >= 'A' && b0 <= 'Z') || b0 == '_' else { return false }
        for i in (lo +% 1)..hi {
            if !BindgenLex.isIdentByte(s[i]) {
                return false
            }
        }
        true
    }

    /// Skips a `//` line comment or `/* ... */` block comment starting at `i`, returning end index.
    pub static fun skipComment(_ s: Span<u8>, at i: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        if i +% 1 < s.count && s[i] == '/' && s[i +% 1] == '/' {
            var k: usize = i +% 2
            for k < s.count && s[k] != '\n' limit 16_384 {
                k +%= 1
            }
            return k
        }
        if i +% 1 < s.count && s[i] == '/' && s[i +% 1] == '*' {
            var k: usize = i +% 2
            for k +% 1 < s.count limit 65_536 {
                if s[k] == '*' && s[k +% 1] == '/' {
                    return k +% 1
                }
                k +%= 1
            }
            return s.count
        }
        i
    }

    private static fun eqWord(_ s: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool
    spec { effects no_alloc, no_recursion } {
        guard hi > lo && hi <= s.count && (hi -% lo) == pat.count else { return false }
        for j in 0..pat.count {
            if s[lo +% j] != pat[j] { return false }
        }
        true
    }

    /// Returns `true` iff `s[lo..hi)` collides with a reserved C11 keyword.
    pub static fun isCKeyword(_ s: Span<u8>, lo: usize, hi: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        BindgenLex.eqWord(s, lo: lo, hi: hi, b"int") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"char")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"void") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"long")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"short") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"float")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"double") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"const")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"default") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"return")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"struct") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"union")
    }

    private static fun unsignedCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if BindgenLex.eqWord(s, lo: lo, hi: hi, b"u8") { return 1 }
        if BindgenLex.eqWord(s, lo: lo, hi: hi, b"u16") { return 3 }
        if BindgenLex.eqWord(s, lo: lo, hi: hi, b"u32") { return 5 }
        BindgenLex.eqWord(s, lo: lo, hi: hi, b"u64") ? 7 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"usize") ? 9 : 0)
    }

    private static fun signedCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        if BindgenLex.eqWord(s, lo: lo, hi: hi, b"i8") { return 2 }
        if BindgenLex.eqWord(s, lo: lo, hi: hi, b"i16") { return 4 }
        if BindgenLex.eqWord(s, lo: lo, hi: hi, b"i32") { return 6 }
        BindgenLex.eqWord(s, lo: lo, hi: hi, b"i64") ? 8 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"isize") ? 10 : 0)
    }

    /// Maps an `al` primitive scalar token (`u8`..`Str`) to code `1..14`, or `0` if non-scalar.
    pub static fun scalarCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32
    spec { effects no_alloc, no_recursion } {
        guard hi > lo && hi <= s.count else { return 0 }
        let len: usize = hi -% lo
        if len < 2 || len > 5 { return 0 }
        let b0: u8 = s[lo]
        if b0 == 'u' { return BindgenLex.unsignedCode(s, lo: lo, hi: hi) }
        if b0 == 'i' { return BindgenLex.signedCode(s, lo: lo, hi: hi) }
        if b0 == 'f' { return BindgenLex.eqWord(s, lo: lo, hi: hi, b"f32") ? 11 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"f64") ? 12 : 0) }
        BindgenLex.eqWord(s, lo: lo, hi: hi, b"bool") ? 13 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"Str") ? 14 : 0)
    }

    /// Returns `true` iff `needle` occurs inside `hay[0..len)`.
    pub static fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool {
        if needle.count == 0 || needle.count > len || len > hay.count { return false }
        let lim: usize = len -% needle.count +% 1
        for i in 0..lim {
            if SynthCore.matchAt(hay, at: i, hi: len, needle) { return true }
        }
        false
    }

    /// Emits decimal `u64.max / stride` into `out` for zero-copy FFI byte-length overflow guards.
    pub static fun pushScalarMaxCount(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        switch BindgenLex.scalarStride(code) {
            case 2 { SynthCore.pushBytes(b"9223372036854775807", &out, &pos) }
            case 4 { SynthCore.pushBytes(b"4611686018427387903", &out, &pos) }
            case 8 { SynthCore.pushBytes(b"2305843009213693951", &out, &pos) }
            default { SynthCore.pushBytes(b"18446744073709551615", &out, &pos) }
        }
    }

    /// Returns natural element byte stride / alignment (`1`, `2`, `4`, or `8`) for scalar code `1..13`.
    pub static fun scalarStride(_ code: u32) -> u64
    spec { effects no_alloc, no_recursion } {
        switch code {
            case 3, 4 { 2 }
            case 5, 6, 11 { 4 }
            case 7, 8, 9, 10, 12 { 8 }
            default { 1 }
        }
    }

    /// Classifies a raw parameter type slice `s[lo0..hi0)` for zero-copy FFI flattening:
    /// `0` = normal, `1` = `Span<T>`, `2` = `inout Span<T>`, `3` = `inout OutputRawSpan`.
    /// Writes `outMeta = [elemLo, elemHi, scalarCode]` for `kind != 0`.
    pub static fun classifyZeroCopyParam(_ s: Span<u8>, lo0: usize, hi0: usize, outMeta: inout Span<usize>) -> u32 {
        var lo: usize = SynthCore.skipWs(s, pos0: lo0, hi: hi0)
        let hi: usize = SynthCore.trimEndAllWs(s, lo: lo, hi0: hi0)
        guard hi > lo && outMeta.count >= 3 else { return 0 }
        var isInout = false
        if SynthCore.matchAt(s, at: lo, hi: hi, b"inout ") {
            isInout = true
            lo = SynthCore.skipWs(s, pos0: lo +% 6, hi: hi)
        }
        if isInout && BindgenLex.eqWord(s, lo: lo, hi: hi, b"OutputRawSpan") {
            outMeta[0] = 0
            outMeta[1] = 0
            outMeta[2] = 1
            return 3
        }
        if SynthCore.matchAt(s, at: lo, hi: hi, b"Span<") && hi >= lo +% 7 && s[hi -% 1] == '>' {
            let eLo: usize = SynthCore.skipWs(s, pos0: lo +% 5, hi: hi -% 1)
            let eHi: usize = SynthCore.trimEndAllWs(s, lo: eLo, hi0: hi -% 1)
            let sc: u32 = BindgenLex.scalarCode(s, lo: eLo, hi: eHi)
            if sc >= 1 && sc <= 13 {
                outMeta[0] = eLo
                outMeta[1] = eHi
                outMeta[2] = sc as usize
                return isInout ? 2 : 1
            }
        }
        0
    }

    private static fun pushHexU32(_ v: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        let hex: Span<u8> = b"0123456789ABCDEF"
        for shift in 0..8 {
            let nib: u32 = (v >> ((7 -% shift) *% 4)) & 15
            SynthCore.pushByte(hex[nib as usize], &out, &pos)
        }
    }

    private static fun emitGuardFallbackHash(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        var h: u32 = 2_166_136_261
        for i in 0..src.count {
            h = (h ^ (src[i] as u32)) *% 16_777_619
        }
        SynthCore.pushBytes(b"MOD_", &out, &pos)
        BindgenLex.pushHexU32(h, &out, &pos)
    }

    private static fun skipWsAndComments(_ src: Span<u8>, pos0: usize) -> usize {
        var i: usize = pos0
        for i < src.count limit 65_536 {
            let b: u8 = src[i]
            if b == ' ' || b == '\t' || b == '\r' || b == '\n' {
                i +%= 1
                continue
            }
            let sk: usize = BindgenLex.skipComment(src, at: i)
            if sk > i {
                i = sk +% 1
                continue
            }
            break
        }
        i
    }

    private static fun skipModPrefix(_ src: Span<u8>, pos0: usize) -> usize {
        var i: usize = BindgenLex.skipWsAndComments(src, pos0: pos0)
        if SynthCore.matchAt(src, at: i, hi: src.count, b"proven ") || SynthCore.matchAt(src, at: i, hi: src.count, b"unsafe ") {
            return BindgenLex.skipWsAndComments(src, pos0: i +% 7)
        }
        SynthCore.matchAt(src, at: i, hi: src.count, b"safe ") ? BindgenLex.skipWsAndComments(src, pos0: i +% 5) : i
    }

    private static fun pushUpperGuardSlice(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        for k in lo..hi {
            let c: u8 = src[k]
            let isAlnum: bool = (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')
            SynthCore.pushByte((c >= 'a' && c <= 'z') ? (c -% 32) : (isAlnum ? c : '_'), &out, &pos)
        }
    }

    /// Emits a unique uppercase C preprocessor guard suffix derived from `src`'s `mod <name>`
    /// declaration (e.g. `generals.audio` -> `GENERALS_AUDIO`), or `MOD_<8HEX>` if unnamed.
    pub static fun emitModuleGuardIdent(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        let i: usize = BindgenLex.skipModPrefix(src, pos0: 0)
        if !SynthCore.matchAt(src, at: i, hi: src.count, b"mod ") {
            BindgenLex.emitGuardFallbackHash(src, &out, &pos)
            return
        }
        let mLo: usize = SynthCore.skipWs(src, pos0: i +% 4, hi: src.count)
        var mHi: usize = mLo
        for mHi < src.count limit 128 {
            let c: u8 = src[mHi]
            if c <= ' ' || c == '/' || c == ';' { break }
            mHi +%= 1
        }
        if mHi <= mLo {
            BindgenLex.emitGuardFallbackHash(src, &out, &pos)
            return
        }
        BindgenLex.pushUpperGuardSlice(src, lo: mLo, hi: mHi, &out, &pos)
    }
}

test "BindgenLex validates C symbols, module guards, and zero-copy Span/OutputRawSpan classification" {
    expect(BindgenLex.isValidCSym(b"al_add_1", lo: 0, hi: 8))
    expect(!BindgenLex.isValidCSym(b"bad-name", lo: 0, hi: 8) && !BindgenLex.isValidCSym(b"123bad", lo: 0, hi: 6))
    expect(BindgenLex.isCKeyword(b"int", lo: 0, hi: 3) && !BindgenLex.isCKeyword(b"len", lo: 0, hi: 3))
    var meta = Span<usize>(stack: 3)
    expect(BindgenLex.classifyZeroCopyParam(b"Span<f32>", lo0: 0, hi0: 9, &meta) == 1 && meta[2] == 11)
    expect(BindgenLex.classifyZeroCopyParam(b"inout Span<u64>", lo0: 0, hi0: 15, &meta) == 2 && meta[2] == 7)
    expect(BindgenLex.classifyZeroCopyParam(b"inout OutputRawSpan", lo0: 0, hi0: 19, &meta) == 3 && meta[2] == 1)
    expect(BindgenLex.classifyZeroCopyParam(b"i64", lo0: 0, hi0: 3, &meta) == 0)
    var g = Span<u8>(stack: 64)
    var gp = Span<usize>(stack: 1)
    BindgenLex.emitModuleGuardIdent(b"// hdr\nproven mod generals.audio_v1\n", &g, &gp)
    expect(gp[0] == 17 && g[0] == 'G' && g[8] == '_' && g[16] == '1')
}
