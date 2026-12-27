/// Pure Lexical, Type-Classification, and C-Symbol Validation Helpers for `BindgenEmit` & `FfiExportSynth` (`proven mod`).
proven mod compiler.emit.bindgen_lex

use compiler.emit.synth_core

/// Stateless comment-skipping, module-guard naming, C-keyword, scalar/span classification, and C-identifier helpers.
pub struct BindgenLex {
    /// Returns `true` iff `b` is an ASCII identifier byte `[A-Za-z0-9_]`.
    pub static fun isIdentByte(_ b: u8) -> bool spec { effects no_alloc, no_recursion } { (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_' }
    /// Returns `true` iff `s[lo..hi)` is a valid non-empty C11 identifier `[A-Za-z_][A-Za-z0-9_]*`.
    pub static fun isValidCSym(_ s: Span<u8>, lo: usize, hi: usize) -> bool spec { effects no_alloc, no_recursion } {
        guard hi > lo && hi <= s.count else { return false }
        let b0: u8 = s[lo]
        guard (b0 >= 'a' && b0 <= 'z') || (b0 >= 'A' && b0 <= 'Z') || b0 == '_' else { return false }
        for i in (lo +% 1)..hi { if !BindgenLex.isIdentByte(s[i]) { return false } }
        true
    }
    /// Skips a `//` line comment or `/* ... */` block comment starting at `i`, returning end index.
    pub static fun skipComment(_ s: Span<u8>, at i: usize) -> usize spec { effects no_alloc, no_recursion } {
        if i +% 1 < s.count && s[i] == '/' && s[i +% 1] == '/' {
            var k: usize = i +% 2
            while k < s.count && s[k] != '\n' limit 16_384 { k +%= 1 }
            return k
        }
        if i +% 1 < s.count && s[i] == '/' && s[i +% 1] == '*' {
            var k: usize = i +% 2
            while k +% 1 < s.count limit 65_536 {
                if s[k] == '*' && s[k +% 1] == '/' { return k +% 1 }
                k +%= 1
            }
            return s.count
        }
        i
    }
    private static fun eqWord(_ s: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool spec { effects no_alloc, no_recursion } {
        guard hi > lo && hi <= s.count && (hi -% lo) == pat.count else { return false }
        for j in 0..pat.count { if s[lo +% j] != pat[j] { return false } }
        true
    }
    /// Returns `true` iff `s[lo..hi)` is a default export ABI tag (`"C"` or `"wit"`), not a custom C symbol rename.
    pub static fun isDefaultExportAbi(_ s: Span<u8>, lo: usize, hi: usize) -> bool spec { effects no_alloc, no_recursion } { BindgenLex.eqWord(s, lo: lo, hi: hi, b"C") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"wit") }
    /// Skips a double-quoted string literal starting at `i` (handling `\"`/`\\`), returning closing quote index.
    pub static fun skipString(_ s: Span<u8>, at i: usize) -> usize spec { effects no_alloc, no_recursion } {
        if i >= s.count || s[i] != '"' { return i }
        var k: usize = i +% 1
        while k < s.count limit 65_536 {
            if s[k] == '\\' && k +% 1 < s.count { k +%= 2
                continue }
            if s[k] == '"' { return k }
            k +%= 1
        }
        s.count
    }
    /// Returns `true` iff a function signature after `)` at `rp` declares `throws` before `{` / `spec`.
    pub static fun signatureHasThrows(_ s: Span<u8>, rp: usize) -> bool spec { effects no_alloc, no_recursion } {
        var i: usize = rp +% 1
        while i < s.count && s[i] != '{' limit 512 {
            if BindgenLex.isWordBoundary(s, at: i) && SynthCore.matchAt(s, at: i, hi: s.count, b"spec") && (i +% 4 >= s.count || !BindgenLex.isIdentByte(s[i +% 4])) { break }
            if BindgenLex.isWordBoundary(s, at: i) && SynthCore.matchAt(s, at: i, hi: s.count, b"throws") && (i +% 6 >= s.count || !BindgenLex.isIdentByte(s[i +% 6])) { return true }
            i +%= 1
        }
        false
    }
    /// Returns `true` iff `s[lo..hi)` collides with a reserved C11 keyword.
    pub static fun isCKeyword(_ s: Span<u8>, lo: usize, hi: usize) -> bool spec { effects no_alloc, no_recursion } {
        BindgenLex.eqWord(s, lo: lo, hi: hi, b"int") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"char") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"void") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"long")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"short") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"float") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"double") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"const")
            || BindgenLex.eqWord(s, lo: lo, hi: hi, b"default") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"return") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"struct") || BindgenLex.eqWord(s, lo: lo, hi: hi, b"union")
    }
    private static fun unsignedCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32 spec { effects no_alloc, no_recursion } { BindgenLex.eqWord(s, lo: lo, hi: hi, b"u8") ? 1 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"u16") ? 3 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"u32") ? 5 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"u64") ? 7 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"usize") ? 9 : 0)))) }
    private static fun signedCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32 spec { effects no_alloc, no_recursion } { BindgenLex.eqWord(s, lo: lo, hi: hi, b"i8") ? 2 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"i16") ? 4 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"i32") ? 6 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"i64") ? 8 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"isize") ? 10 : 0)))) }
    /// Maps an `al` primitive scalar token (`u8`..`Str`) to code `1..14`, or `0` if non-scalar.
    pub static fun scalarCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32 spec { effects no_alloc, no_recursion } {
        guard hi > lo && hi <= s.count && (hi -% lo) >= 2 && (hi -% lo) <= 5 else { return 0 }
        let b0: u8 = s[lo]
        if b0 == 'u' { return BindgenLex.unsignedCode(s, lo: lo, hi: hi) }
        if b0 == 'i' { return BindgenLex.signedCode(s, lo: lo, hi: hi) }
        if b0 == 'f' { return BindgenLex.eqWord(s, lo: lo, hi: hi, b"f32") ? 11 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"f64") ? 12 : 0) }
        BindgenLex.eqWord(s, lo: lo, hi: hi, b"bool") ? 13 : (BindgenLex.eqWord(s, lo: lo, hi: hi, b"Str") ? 14 : 0)
    }
    /// Returns `true` iff `needle` occurs inside `hay[0..len)`.
    pub static fun containsBytes(_ hay: Span<u8>, len: usize, _ needle: Span<u8>) -> bool {
        if needle.count == 0 || needle.count > len || len > hay.count { return false }
        for i in 0..(len -% needle.count +% 1) { if SynthCore.matchAt(hay, at: i, hi: len, needle) { return true } }
        false
    }
    /// Emits decimal `u64.max / stride` into `out` for zero-copy FFI byte-length overflow guards.
    pub static fun pushScalarMaxCount(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        let s: u64 = BindgenLex.scalarStride(code)
        SynthCore.pushBytes(s == 2 ? b"9223372036854775807" : (s == 4 ? b"4611686018427387903" : (s == 8 ? b"2305843009213693951" : b"18446744073709551615")), &out, &pos)
    }
    /// Returns natural element byte stride / alignment (`1`, `2`, `4`, or `8`) for scalar code `1..13`.
    pub static fun scalarStride(_ code: u32) -> u64 spec { effects no_alloc, no_recursion } { (code == 3 || code == 4) ? 2 : ((code == 5 || code == 6 || code == 11) ? 4 : ((code == 7 || code == 8 || code == 9 || code == 10 || code == 12) ? 8 : 1)) }
    /// Classifies a raw parameter type slice `s[lo0..hi0)` for zero-copy FFI flattening:
    /// `0` = normal, `1` = `Span<T>`, `2` = `inout Span<T>`, `3` = `inout OutputRawSpan`.
    pub static fun classifyZeroCopyParam(_ s: Span<u8>, lo0: usize, hi0: usize, outMeta: inout Span<usize>) -> u32 {
        var lo: usize = SynthCore.skipWs(s, pos0: lo0, hi: hi0)
        let hi: usize = SynthCore.trimEndAllWs(s, lo: lo, hi0: hi0)
        guard hi > lo && outMeta.count >= 3 else { return 0 }
        var isInout = false
        if SynthCore.matchAt(s, at: lo, hi: hi, b"inout ") { isInout = true
            lo = SynthCore.skipWs(s, pos0: lo +% 6, hi: hi) }
        if isInout && BindgenLex.eqWord(s, lo: lo, hi: hi, b"OutputRawSpan") { outMeta[0] = 0
            outMeta[1] = 0
            outMeta[2] = 1
            return 3 }
        if SynthCore.matchAt(s, at: lo, hi: hi, b"Span<") && hi >= lo +% 7 && s[hi -% 1] == '>' {
            let eLo: usize = SynthCore.skipWs(s, pos0: lo +% 5, hi: hi -% 1)
            let eHi: usize = SynthCore.trimEndAllWs(s, lo: eLo, hi0: hi -% 1)
            let sc: u32 = BindgenLex.scalarCode(s, lo: eLo, hi: eHi)
            if sc >= 1 && sc <= 13 { outMeta[0] = eLo
                outMeta[1] = eHi
                outMeta[2] = sc as usize
                return isInout ? 2 : 1 }
        }
        0
    }
    private static fun emitGuardFallbackHash(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        var h: u32 = 2_166_136_261
        for i in 0..src.count { h = (h ^ (src[i] as u32)) *% 16_777_619 }
        SynthCore.pushBytes(b"MOD_", &out, &pos)
        let hex: Span<u8> = b"0123456789ABCDEF"
        for shift in 0..8 { SynthCore.pushByte(hex[((h >> ((7 -% shift) *% 4)) & 15) as usize], &out, &pos) }
    }
    private static fun skipWsAndComments(_ src: Span<u8>, pos0: usize) -> usize {
        var i: usize = pos0
        while i < src.count limit 65_536 {
            let b: u8 = src[i]
            if b == ' ' || b == '\t' || b == '\r' || b == '\n' { i +%= 1
                continue }
            let sk: usize = BindgenLex.skipComment(src, at: i)
            if sk > i { i = sk +% 1
                continue }
            break
        }
        i
    }
    private static fun skipModPrefix(_ src: Span<u8>, pos0: usize) -> usize {
        let i: usize = BindgenLex.skipWsAndComments(src, pos0: pos0)
        if SynthCore.matchAt(src, at: i, hi: src.count, b"proven ") || SynthCore.matchAt(src, at: i, hi: src.count, b"unsafe ") { return BindgenLex.skipWsAndComments(src, pos0: i +% 7) }
        SynthCore.matchAt(src, at: i, hi: src.count, b"safe ") ? BindgenLex.skipWsAndComments(src, pos0: i +% 5) : i
    }
    private static fun upperGuardByte(_ c: u8) -> u8 { (c >= 'a' && c <= 'z') ? (c -% 32) : (((c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9')) ? c : '_') }
    /// Emits a unique uppercase C preprocessor guard suffix derived from `src`'s `mod <name>` declaration, or `MOD_<8HEX>`.
    pub static fun emitModuleGuardIdent(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        let i: usize = BindgenLex.skipModPrefix(src, pos0: 0)
        if !SynthCore.matchAt(src, at: i, hi: src.count, b"mod ") { BindgenLex.emitGuardFallbackHash(src, &out, &pos)
            return }
        let mLo: usize = SynthCore.skipWs(src, pos0: i +% 4, hi: src.count)
        var mHi: usize = mLo
        while mHi < src.count && src[mHi] > ' ' && src[mHi] != '/' && src[mHi] != ';' limit 128 { mHi +%= 1 }
        if mHi <= mLo { BindgenLex.emitGuardFallbackHash(src, &out, &pos)
            return }
        for k in mLo..mHi { SynthCore.pushByte(BindgenLex.upperGuardByte(src[k]), &out, &pos) }
    }
    /// Parses a `--cmake` mode flag (`0` = shared, `1` = static, `2` = thinlto).
    pub static fun parseCMakeMode(_ flag: Span<u8>) -> u32 spec { effects no_alloc, no_recursion } {
        if BindgenLex.eqWord(flag, lo: 0, hi: flag.count, b"--cmake=thinlto") || BindgenLex.eqWord(flag, lo: 0, hi: flag.count, b"thinlto") { return 2 }
        (BindgenLex.eqWord(flag, lo: 0, hi: flag.count, b"--cmake=static") || BindgenLex.eqWord(flag, lo: 0, hi: flag.count, b"static")) ? 1 : 0
    }
    private static fun pushDecU64(_ vIn: u64, out: inout Span<u8>, pos: inout Span<usize>) {
        var v: u64 = vIn
        var tmp = Span<u8>(stack: 24)
        var n: usize = 0
        if v == 0 { tmp[0] = '0'
            n = 1 } else { while v > 0 && n < 24 limit 24 { tmp[n] = '0' +% ((v % 10) as u8)
            v = v / 10
            n +%= 1 } }
        var k: usize = n
        while k > 0 limit 24 { k -%= 1
            SynthCore.pushByte(tmp[k], &out, &pos) }
    }
    /// Emits C11 scalar type for code `1..14`, or `void *`.
    pub static fun pushCScalar(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        let tbl: Span<u8> = b"uint8_t|int8_t|uint16_t|int16_t|uint32_t|int32_t|uint64_t|int64_t|size_t|ptrdiff_t|float|double|bool|const char *"
        var i: usize = 0
        var idx: u32 = 1
        while code >= 1 && code <= 14 && i < tbl.count limit 20 {
            let bar: usize = SynthCore.findByte(tbl, from: i, hi: tbl.count, ch: '|')
            if idx == code { SynthCore.pushSlice(tbl, lo: i, hi: bar, &out, &pos)
                return }
            i = bar < tbl.count ? (bar +% 1) : tbl.count
            idx +%= 1
        }
        SynthCore.pushBytes(b"void *", &out, &pos)
    }
    private static fun matchIdentSlice(_ a: Span<u8>, aLo: usize, aHi: usize, _ b: Span<u8>, bLo: usize, bHi: usize) -> bool {
        let n: usize = aHi -% aLo
        if n == 0 || n != (bHi -% bLo) || aHi > a.count || bHi > b.count { return false }
        for j in 0..n { if a[aLo +% j] != b[bLo +% j] { return false } }
        true
    }
    private static fun parseEnumRawCode(_ src: Span<u8>, afterName: usize) -> u32 {
        let p: usize = SynthCore.skipWs(src, pos0: afterName, hi: src.count)
        if p >= src.count || src[p] != ':' { return 0 }
        let tLo: usize = SynthCore.skipWs(src, pos0: p +% 1, hi: src.count)
        let sc: u32 = BindgenLex.scalarCode(src, lo: tLo, hi: SynthCore.scanIdentEnd(src, pos0: tLo, hi: src.count))
        (sc >= 1 && sc <= 8) ? sc : 0
    }
    private static fun isWordBoundary(_ s: Span<u8>, at i: usize) -> bool { i == 0 || !BindgenLex.isIdentByte(s[i -% 1]) }
    private static fun matchTypeDeclAt(_ src: Span<u8>, at i: usize, _ nameSrc: Span<u8>, lo: usize, hi: usize) -> u32 {
        let isLin: bool = SynthCore.matchAt(src, at: i, hi: src.count, b"linear struct ")
        let isSt: bool = !isLin && SynthCore.matchAt(src, at: i, hi: src.count, b"struct ")
        let isEn: bool = !isLin && !isSt && SynthCore.matchAt(src, at: i, hi: src.count, b"enum ")
        if !isLin && !isSt && !isEn { return 0 }
        let nLo: usize = SynthCore.skipWs(src, pos0: i +% (isLin ? 14 : (isSt ? 7 : 5)), hi: src.count)
        let nHi: usize = SynthCore.scanIdentEnd(src, pos0: nLo, hi: src.count)
        if !BindgenLex.matchIdentSlice(src, aLo: nLo, aHi: nHi, nameSrc, bLo: lo, bHi: hi) { return 0 }
        isEn ? (10 +% BindgenLex.parseEnumRawCode(src, afterName: nHi)) : (isLin ? 2 : 1)
    }
    /// Looks up same-file top-level type `nameSrc[lo..hi)` in `src` (`0`=none, `1`=struct, `2`=linear struct, `10..18`=enum).
    pub static fun findDeclaredTypeKind(_ src: Span<u8>, _ nameSrc: Span<u8>, lo: usize, hi: usize) -> u32 {
        if hi <= lo || hi > nameSrc.count { return 0 }
        var depth: u32 = 0
        var i: usize = 0
        while i < src.count limit 262_144 {
            let sk: usize = BindgenLex.skipComment(src, at: i)
            if sk > i { i = sk +% 1
                continue }
            if src[i] == '"' { i = BindgenLex.skipString(src, at: i) +% 1
                continue }
            if src[i] == '{' { depth +%= 1 } else if src[i] == '}' && depth > 0 { depth -%= 1 }
            else if depth == 0 && BindgenLex.isWordBoundary(src, at: i) {
                let k: u32 = BindgenLex.matchTypeDeclAt(src, at: i, nameSrc, lo: lo, hi: hi)
                if k != 0 { return k }
            }
            i +%= 1
        }
        0
    }

    private static fun parseSmallDec(_ s: Span<u8>, lo: usize, hi: usize, ok: inout Span<u32>) -> i64 {
        ok[0] = 0
        var i: usize = SynthCore.skipWs(s, pos0: lo, hi: hi)
        let neg: bool = i < hi && s[i] == '-'
        if neg { i +%= 1 }
        var acc: i64 = 0
        while i < hi && ((s[i] >= '0' && s[i] <= '9') || s[i] == '_') limit 24 {
            if s[i] != '_' { acc = (acc *% 10) +% ((s[i] -% '0') as i64)
                ok[0] = 1 }
            i +%= 1
        }
        ok[0] != 0 ? (neg ? (0 -% acc) : acc) : 0
    }
    private static fun emitOneEnumCase(_ s: Span<u8>, nameLo: usize, nameHi: usize, cLo: usize, cHi: usize, nextVal: inout Span<u64>, isFirst: bool, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        if !isFirst { SynthCore.pushBytes(b",\n", &out, &pos) }
        SynthCore.pushBytes(b"    ", &out, &pos)
        SynthCore.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
        SynthCore.pushByte('_', &out, &pos)
        SynthCore.pushSlice(s, lo: cLo, hi: cHi, &out, &pos)
        SynthCore.pushBytes(b" = ", &out, &pos)
        let eq: usize = SynthCore.skipWs(s, pos0: cHi, hi: s.count)
        if eq < s.count && s[eq] == '=' {
            let vLo: usize = SynthCore.skipWs(s, pos0: eq +% 1, hi: s.count)
            var vHi: usize = vLo
            while vHi < s.count && s[vHi] != '\n' && s[vHi] != ';' && s[vHi] != ',' && s[vHi] != '}' && s[vHi] != '/' limit 40 { vHi +%= 1 }
            let trimmed: usize = SynthCore.trimEndAllWs(s, lo: vLo, hi0: vHi)
            SynthCore.pushSlice(s, lo: vLo, hi: trimmed, &out, &pos)
            var ok = Span<u32>(stack: 1)
            let pv: i64 = BindgenLex.parseSmallDec(s, lo: vLo, hi: trimmed, &ok)
            nextVal[0] = ok[0] != 0 ? ((pv +% 1) as u64) : (nextVal[0] +% 1)
            return vHi
        }
        let curV = nextVal[0] as i64
        if curV < 0 { SynthCore.pushByte('-', &out, &pos)
            BindgenLex.pushDecU64((0 -% curV) as u64, &out, &pos) }
        else { BindgenLex.pushDecU64(nextVal[0], &out, &pos) }
        nextVal[0] +%= 1
        cHi
    }
    private static fun emitCEnumDecl(_ s: Span<u8>, nameLo: usize, nameHi: usize, rawCode: u32, lb: usize, rb: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"typedef ", &out, &pos)
        BindgenLex.pushCScalar(rawCode, &out, &pos)
        SynthCore.pushByte(' ', &out, &pos)
        SynthCore.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
        SynthCore.pushBytes(b";\nenum {\n", &out, &pos)
        var nextVal = Span<u64>(stack: 1)
        var first = true
        var i: usize = lb +% 1
        while i < rb limit 4096 {
            let sk: usize = BindgenLex.skipComment(s, at: i)
            if sk > i { i = sk +% 1
                continue }
            if BindgenLex.isWordBoundary(s, at: i) && SynthCore.matchAt(s, at: i, hi: rb, b"case ") {
                let cLo: usize = SynthCore.skipWs(s, pos0: i +% 5, hi: rb)
                let cHi: usize = SynthCore.scanIdentEnd(s, pos0: cLo, hi: rb)
                if cHi > cLo { i = BindgenLex.emitOneEnumCase(s, nameLo: nameLo, nameHi: nameHi, cLo: cLo, cHi: cHi, &nextVal, isFirst: first, &out, &pos)
                    first = false
                    continue }
            }
            i +%= 1
        }
        if first { SynthCore.pushBytes(b"    ", &out, &pos)
            SynthCore.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            SynthCore.pushBytes(b"__empty = 0", &out, &pos) }
        SynthCore.pushBytes(b"\n};\n\n", &out, &pos)
    }
    private static fun findFieldEnd(_ s: Span<u8>, from: usize, rb: usize) -> usize {
        var p: usize = from
        while p < rb && s[p] != '\n' && s[p] != ';' && s[p] != '=' && s[p] != '{' && s[p] != '/' limit 128 { p +%= 1 }
        p
    }
    private static fun fieldScalarLayout(_ src: Span<u8>, tLo: usize, tHi: usize) -> u64 {
        let sc: u32 = BindgenLex.scalarCode(src, lo: tLo, hi: tHi)
        if (sc >= 1 && sc <= 8) || (sc >= 11 && sc <= 13) { return BindgenLex.scalarStride(sc) }
        let dk: u32 = BindgenLex.findDeclaredTypeKind(src, src, lo: tLo, hi: tHi)
        dk > 10 ? BindgenLex.scalarStride(dk -% 10) : 0
    }
    private static fun isStaticBefore(_ src: Span<u8>, at i: usize, lb: usize) -> bool {
        var k: usize = i
        while k > lb && (src[k -% 1] == ' ' || src[k -% 1] == '\t') limit 32 { k -%= 1 }
        k >= lb +% 6 && SynthCore.matchAt(src, at: k -% 6, hi: k, b"static") && (k -% 6 == lb || !BindgenLex.isIdentByte(src[k -% 7]))
    }
    private static fun emitPtrFieldType(_ src: Span<u8>, tLo: usize, tHi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let iLo: usize = SynthCore.skipWs(src, pos0: tLo +% 1, hi: tHi)
        let isc: u32 = BindgenLex.scalarCode(src, lo: iLo, hi: tHi)
        if isc != 0 { BindgenLex.pushCScalar(isc, &out, &pos) } else if BindgenLex.findDeclaredTypeKind(src, src, lo: iLo, hi: tHi) != 0 { SynthCore.pushSlice(src, lo: iLo, hi: tHi, &out, &pos) } else { SynthCore.pushBytes(b"void", &out, &pos) }
        SynthCore.pushBytes(b" *", &out, &pos)
    }
    private static fun emitCFieldType(_ src: Span<u8>, tLo: usize, tHi: usize, sc: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if sc != 0 { BindgenLex.pushCScalar(sc, &out, &pos) }
        else if tLo < tHi && src[tLo] == '*' { BindgenLex.emitPtrFieldType(src, tLo: tLo, tHi: tHi, &out, &pos) }
        else if tHi > tLo +% 6 && SynthCore.matchAt(src, at: tLo, hi: tHi, b"Span<") && src[tHi -% 1] == '>' { BindgenLex.pushLin(src, nLo: tLo +% 5, nHi: tHi -% 1, b"al_span_", &out, &pos) }
        else { SynthCore.pushSlice(src, lo: tLo, hi: tHi, &out, &pos) }
    }
    private static fun isSupportedFieldType(_ src: Span<u8>, tLo: usize, tHi: usize, sc: u32) -> bool { sc != 0 || (tLo < tHi && src[tLo] == '*') || (tHi > tLo +% 6 && SynthCore.matchAt(src, at: tLo, hi: tHi, b"Span<") && src[tHi -% 1] == '>') || BindgenLex.findDeclaredTypeKind(src, src, lo: tLo, hi: tHi) != 0 }
    private static fun recordAndEmitField(_ src: Span<u8>, fLo: usize, fHi: usize, tLo: usize, tHi: usize, isPacked: bool, dryRun: bool, st: inout Span<u64>, out: inout Span<u8>, pos: inout Span<usize>) {
        let sc: u32 = BindgenLex.scalarCode(src, lo: tLo, hi: tHi)
        if !BindgenLex.isSupportedFieldType(src, tLo: tLo, tHi: tHi, sc: sc) { return }
        let fSz: u64 = BindgenLex.fieldScalarLayout(src, tLo: tLo, tHi: tHi)
        st[0] +%= 1
        if fSz == 0 { st[3] = 0 } else { let al: u64 = isPacked ? 1 : fSz
            st[1] = ((st[1] +% al -% 1) & (0 -% al)) +% fSz
            if al > st[2] { st[2] = al } }
        if dryRun { return }
        SynthCore.pushBytes(b"    ", &out, &pos)
        BindgenLex.emitCFieldType(src, tLo: tLo, tHi: tHi, sc: sc, &out, &pos)
        BindgenLex.pushLin(src, nLo: fLo, nHi: fHi, b" ", &out, &pos)
        if BindgenLex.isCKeyword(src, lo: fLo, hi: fHi) { SynthCore.pushByte('_', &out, &pos) }
        SynthCore.pushBytes(b";\n", &out, &pos)
    }
    private static fun tryFieldAt(_ src: Span<u8>, at i: usize, lb: usize, rb: usize, isPacked: bool, dryRun: bool, st: inout Span<u64>, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        if !BindgenLex.isWordBoundary(src, at: i) || (!SynthCore.matchAt(src, at: i, hi: rb, b"let ") && !SynthCore.matchAt(src, at: i, hi: rb, b"var ")) || BindgenLex.isStaticBefore(src, at: i, lb: lb) { return i }
        let fLo: usize = SynthCore.skipWs(src, pos0: i +% 4, hi: rb)
        let fHi: usize = SynthCore.scanIdentEnd(src, pos0: fLo, hi: rb)
        let col: usize = SynthCore.skipWs(src, pos0: fHi, hi: rb)
        if fHi <= fLo || col >= rb || src[col] != ':' { return i }
        let tLo: usize = SynthCore.skipWs(src, pos0: col +% 1, hi: rb)
        let endP: usize = BindgenLex.findFieldEnd(src, from: tLo, rb: rb)
        if endP <= rb && (endP == rb || src[endP] != '{') { BindgenLex.recordAndEmitField(src, fLo: fLo, fHi: fHi, tLo: tLo, tHi: SynthCore.trimEndAllWs(src, lo: tLo, hi0: endP), isPacked: isPacked, dryRun: dryRun, &st, &out, &pos)
            return endP }
        i
    }
    private static fun emitStructFields(_ src: Span<u8>, lb: usize, rb: usize, isPacked: bool, dryRun: bool, st: inout Span<u64>, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lb +% 1
        var depth: u32 = 0
        while i < rb limit 8192 {
            let sk: usize = BindgenLex.skipComment(src, at: i)
            if sk > i { i = sk +% 1
                continue }
            if src[i] == '"' { i = BindgenLex.skipString(src, at: i) +% 1
                continue }
            if src[i] == '{' { depth +%= 1 } else if src[i] == '}' && depth > 0 { depth -%= 1 }
            else if depth == 0 { i = BindgenLex.tryFieldAt(src, at: i, lb: lb, rb: rb, isPacked: isPacked, dryRun: dryRun, &st, &out, &pos) }
            i +%= 1
        }
    }
    private static fun markTypeSeen(_ src: Span<u8>, nLo: usize, nHi: usize, seen: inout Span<u64>, seenCnt: inout Span<usize>) -> bool {
        var h: u64 = 14_695_981_039_346_656_037
        for k in nLo..nHi { h = (h ^ (src[k] as u64)) *% 1_099_511_628_211 }
        if h == 0 { h = 1 }
        for s in 0..seenCnt[0] { if seen[s] == h { return false } }
        if seenCnt[0] < seen.count { seen[seenCnt[0]] = h
            seenCnt[0] +%= 1 }
        true
    }
    private static fun emitStaticAssert(_ src: Span<u8>, nLo: usize, nHi: usize, isPacked: bool, _ st: Span<u64>, out: inout Span<u8>, pos: inout Span<usize>) {
        SynthCore.pushBytes(b"_Static_assert(sizeof(", &out, &pos)
        SynthCore.pushSlice(src, lo: nLo, hi: nHi, &out, &pos)
        SynthCore.pushBytes(b") == ", &out, &pos)
        BindgenLex.pushDecU64(isPacked ? st[1] : ((st[1] +% st[2] -% 1) & (0 -% st[2])), &out, &pos)
        SynthCore.pushBytes(isPacked ? b", \"al @packed layout mismatch\");\n" : b", \"al @repr(C) layout mismatch\");\n", &out, &pos)
    }
    private static fun emitCStructDecl(_ src: Span<u8>, nameLo: usize, nameHi: usize, attrMask: u32, lb: usize, rb: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        let isPacked: bool = (attrMask & 2) != 0
        var st = Span<u64>(stack: 4)
        st[2] = 1
        st[3] = 1
        BindgenLex.emitStructFields(src, lb: lb, rb: rb, isPacked: isPacked, dryRun: true, &st, &out, &pos)
        if st[0] == 0 { return false }
        BindgenLex.pushLin(src, nLo: nameLo, nHi: nameHi, isPacked ? b"typedef struct __attribute__((packed)) " : b"typedef struct ", &out, &pos)
        SynthCore.pushBytes(b" {\n", &out, &pos)
        st[0] = 0
        st[1] = 0
        st[2] = 1
        st[3] = 1
        BindgenLex.emitStructFields(src, lb: lb, rb: rb, isPacked: isPacked, dryRun: false, &st, &out, &pos)
        BindgenLex.pushLin(src, nLo: nameLo, nHi: nameHi, b"} ", &out, &pos)
        SynthCore.pushBytes(b";\n", &out, &pos)
        if attrMask != 0 && st[3] != 0 && st[1] > 0 { BindgenLex.emitStaticAssert(src, nLo: nameLo, nHi: nameHi, isPacked: isPacked, st, &out, &pos) }
        SynthCore.pushByte('\n', &out, &pos)
        true
    }
    private static fun emitStructOrEnum(_ src: Span<u8>, isEn: bool, nLo: usize, nHi: usize, attrMask: u32, lb: usize, rb: usize, out: inout Span<u8>, pos: inout Span<usize>) -> bool {
        if !isEn { return BindgenLex.emitCStructDecl(src, nameLo: nLo, nameHi: nHi, attrMask: attrMask, lb: lb, rb: rb, &out, &pos) }
        let rc: u32 = BindgenLex.parseEnumRawCode(src, afterName: nHi)
        if rc == 0 { return false }
        BindgenLex.emitCEnumDecl(src, nameLo: nLo, nameHi: nHi, rawCode: rc, lb: lb, rb: rb, &out, &pos)
        true
    }
    private static fun tryEmitTypeDeclAt(_ src: Span<u8>, at i: usize, attrMask: u32, seen: inout Span<u64>, seenCnt: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>, emitted: inout Span<u32>) -> usize {
        if !BindgenLex.isWordBoundary(src, at: i) || (!SynthCore.matchAt(src, at: i, hi: src.count, b"struct ") && !SynthCore.matchAt(src, at: i, hi: src.count, b"enum ")) { return i }
        let isEn: bool = src[i] == 'e'
        let nLo: usize = SynthCore.skipWs(src, pos0: i +% (isEn ? 5 : 7), hi: src.count)
        let nHi: usize = SynthCore.scanIdentEnd(src, pos0: nLo, hi: src.count)
        let lb: usize = SynthCore.findByte(src, from: nHi, hi: src.count, ch: '{')
        let rb: usize = lb < src.count ? SynthCore.findMatchingDelim(src, openIdx: lb, hi: src.count, openCh: '{', closeCh: '}') : src.count
        if nHi <= nLo || rb >= src.count { return i }
        if BindgenLex.markTypeSeen(src, nLo: nLo, nHi: nHi, &seen, &seenCnt) && BindgenLex.emitStructOrEnum(src, isEn: isEn, nLo: nLo, nHi: nHi, attrMask: attrMask, lb: lb, rb: rb, &out, &pos) { emitted[0] +%= 1 }
        rb
    }
    /// Emits deduplicated C11 `typedef struct` (with `_Static_assert` for `@repr(C)`/`@packed`) and raw-value `enum` decls from `src`.
    pub static fun emitCTypeDecls(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        var emitted = Span<u32>(stack: 1)
        var seen = Span<u64>(stack: 64)
        var seenCnt = Span<usize>(stack: 1)
        var attrMask: u32 = 0
        var depth: u32 = 0
        var i: usize = 0
        while i < src.count limit 262_144 {
            let sk: usize = BindgenLex.skipComment(src, at: i)
            if sk > i { i = sk +% 1
                continue }
            if src[i] == '"' { i = BindgenLex.skipString(src, at: i) +% 1
                continue }
            if src[i] == '{' { depth +%= 1
                attrMask = 0 } else if src[i] == '}' && depth > 0 { depth -%= 1 }
            else if depth == 0 && src[i] == '@' {
                if SynthCore.matchAt(src, at: i, hi: src.count, b"@repr(C)") { attrMask |= 1 }
                else if SynthCore.matchAt(src, at: i, hi: src.count, b"@packed") { attrMask |= 2 }
            } else if depth == 0 {
                let nx: usize = BindgenLex.tryEmitTypeDeclAt(src, at: i, attrMask: attrMask, &seen, &seenCnt, &out, &pos, &emitted)
                if nx > i { attrMask = 0
                    i = nx +% 1
                    continue }
            }
            i +%= 1
        }
        emitted[0]
    }
    private static fun pushLin(_ src: Span<u8>, nLo: usize, nHi: usize, _ pre: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushBytes(pre, &out, &pos)
        SynthCore.pushSlice(src, lo: nLo, hi: nHi, &out, &pos) }
    private static fun pushOneLinearSwift(_ src: Span<u8>, nLo: usize, nHi: usize, aliasesOnly: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if aliasesOnly { BindgenLex.pushLin(src, nLo: nLo, nHi: nHi, b"public typealias AlC_", &out, &pos)
            BindgenLex.pushLin(src, nLo: nLo, nHi: nHi, b" = ", &out, &pos)
            SynthCore.pushByte('\n', &out, &pos)
            return }
        BindgenLex.pushLin(src, nLo: nLo, nHi: nHi, b"    public struct ", &out, &pos)
        BindgenLex.pushLin(src, nLo: nLo, nHi: nHi, b": ~Copyable {\n        public var raw: AlC_", &out, &pos)
        BindgenLex.pushLin(src, nLo: nLo, nHi: nHi, b"\n        public init(raw: AlC_", &out, &pos)
        BindgenLex.pushLin(src, nLo: nLo, nHi: nHi, b") { self.raw = raw }\n        public consuming func intoRaw() -> AlC_", &out, &pos)
        SynthCore.pushBytes(b" { raw }\n    }\n", &out, &pos)
    }
    /// Emits top-level `public typealias AlC_<Name> = <Name>` (`aliasesOnly: true`) or nested `~Copyable` wrappers (`aliasesOnly: false`).
    pub static fun emitSwiftLinearDecl(_ src: Span<u8>, aliasesOnly: bool, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        var emitted: u32 = 0
        var depth: u32 = 0
        var i: usize = 0
        while i < src.count limit 262_144 {
            let sk: usize = BindgenLex.skipComment(src, at: i)
            if sk > i { i = sk +% 1
                continue }
            if src[i] == '{' { depth +%= 1 } else if src[i] == '}' && depth > 0 { depth -%= 1 }
            else if depth == 0 && BindgenLex.isWordBoundary(src, at: i) && SynthCore.matchAt(src, at: i, hi: src.count, b"linear struct ") {
                let nLo: usize = SynthCore.skipWs(src, pos0: i +% 14, hi: src.count)
                let nHi: usize = SynthCore.scanIdentEnd(src, pos0: nLo, hi: src.count)
                if nHi > nLo { BindgenLex.pushOneLinearSwift(src, nLo: nLo, nHi: nHi, aliasesOnly: aliasesOnly, &out, &pos)
                    emitted +%= 1 }
            }
            i +%= 1
        }
        emitted
    }
    /// Emits Swift 6 `public struct <Name>: ~Copyable` ownership wrappers for every top-level `linear struct` in `src`.
    pub static fun emitSwiftLinearWrappers(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 { BindgenLex.emitSwiftLinearDecl(src, aliasesOnly: false, &out, &pos) }
}
test "BindgenLex validates C symbols, module guards, and zero-copy Span/OutputRawSpan classification" {
    expect(BindgenLex.isValidCSym(b"al_add_1", lo: 0, hi: 8) && !BindgenLex.isValidCSym(b"bad-name", lo: 0, hi: 8) && !BindgenLex.isValidCSym(b"123bad", lo: 0, hi: 6))
    expect(BindgenLex.isCKeyword(b"int", lo: 0, hi: 3) && !BindgenLex.isCKeyword(b"len", lo: 0, hi: 3))
    var meta = Span<usize>(stack: 3)
    expect(BindgenLex.classifyZeroCopyParam(b"Span<f32>", lo0: 0, hi0: 9, &meta) == 1 && meta[2] == 11)
    expect(BindgenLex.classifyZeroCopyParam(b"inout Span<u64>", lo0: 0, hi0: 15, &meta) == 2 && meta[2] == 7)
    expect(BindgenLex.classifyZeroCopyParam(b"inout OutputRawSpan", lo0: 0, hi0: 19, &meta) == 3 && BindgenLex.classifyZeroCopyParam(b"i64", lo0: 0, hi0: 3, &meta) == 0)
    var g = Span<u8>(stack: 64)
    var gp = Span<usize>(stack: 1)
    BindgenLex.emitModuleGuardIdent(b"// hdr\nproven mod generals.audio_v1\n", &g, &gp)
    expect(gp[0] == 17 && g[0] == 'G' && g[8] == '_' && g[16] == '1' && BindgenLex.parseCMakeMode(b"--cmake=thinlto") == 2 && BindgenLex.parseCMakeMode(b"--cmake=static") == 1)
}
