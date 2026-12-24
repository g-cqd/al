/// Pure C11 Header & Python 3 `ctypes` FFI Binding Generator (`proven mod`).
///
/// Scans `@export("C")` / `@export("sym")` declarations (or top-level `pub fun`s excluding `main`
/// when no `@export` attribute is present) and emits ready-to-use `.h` C11 headers and `.py`
/// Python `ctypes` bindings with `al_span_*` struct definitions.
proven mod compiler.emit.bindgen_emit

use compiler.emit.bindgen_lex

/// Stateless C11 header & Python `ctypes` code generator.
pub struct BindgenEmit {
    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) {
        if pos[0] < out.count {
            out[pos[0]] = b
            pos[0] +%= 1
        }
    }

    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        for i in 0..s.count {
            BindgenEmit.pushByte(s[i], &out, &pos)
        }
    }

    private static fun pushSlice(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        for i < hi && i < s.count limit 16_384 {
            BindgenEmit.pushByte(s[i], &out, &pos)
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

    private static fun eqWord(_ s: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool {
        hi -% lo == pat.count && BindgenEmit.matchAt(s, at: lo, hi: hi, pat)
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

    private static fun trimEnd(_ s: Span<u8>, lo: usize, hi0: usize) -> usize {
        var hi: usize = hi0
        for hi > lo && (s[hi -% 1] == ' ' || s[hi -% 1] == '\t' || s[hi -% 1] == '\r' || s[hi -% 1] == '\n') limit 256 {
            hi -%= 1
        }
        hi
    }

    private static fun scanIdentEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize {
        var i: usize = pos0
        for i < hi && BindgenEmit.isIdentByte(s[i]) limit 128 {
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

    private static fun unsignedTypeCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        if BindgenEmit.eqWord(s, lo: lo, hi: hi, b"u8") {
            return 1
        }
        if BindgenEmit.eqWord(s, lo: lo, hi: hi, b"u16") {
            return 3
        }
        if BindgenEmit.eqWord(s, lo: lo, hi: hi, b"u32") {
            return 5
        }
        BindgenEmit.eqWord(s, lo: lo, hi: hi, b"u64") ? 7 : (BindgenEmit.eqWord(s, lo: lo, hi: hi, b"usize") ? 9 : 0)
    }

    private static fun signedTypeCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        if BindgenEmit.eqWord(s, lo: lo, hi: hi, b"i8") {
            return 2
        }
        if BindgenEmit.eqWord(s, lo: lo, hi: hi, b"i16") {
            return 4
        }
        if BindgenEmit.eqWord(s, lo: lo, hi: hi, b"i32") {
            return 6
        }
        BindgenEmit.eqWord(s, lo: lo, hi: hi, b"i64") ? 8 : (BindgenEmit.eqWord(s, lo: lo, hi: hi, b"isize") ? 10 : 0)
    }

    private static fun scalarTypeCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        let len: usize = hi -% lo
        if len < 2 || len > 5 {
            return 0
        }
        let b0: u8 = s[lo]
        if b0 == 'u' {
            return BindgenEmit.unsignedTypeCode(s, lo: lo, hi: hi)
        }
        if b0 == 'i' {
            return BindgenEmit.signedTypeCode(s, lo: lo, hi: hi)
        }
        if b0 == 'f' {
            return BindgenEmit.eqWord(s, lo: lo, hi: hi, b"f32") ? 11 : (BindgenEmit.eqWord(s, lo: lo, hi: hi, b"f64") ? 12 : 0)
        }
        BindgenEmit.eqWord(s, lo: lo, hi: hi, b"bool") ? 13 : (BindgenEmit.eqWord(s, lo: lo, hi: hi, b"Str") ? 14 : 0)
    }

    private static fun emitCScalarLo(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        switch code {
            case 1 { BindgenEmit.pushBytes(b"uint8_t", &out, &pos) }
            case 2 { BindgenEmit.pushBytes(b"int8_t", &out, &pos) }
            case 3 { BindgenEmit.pushBytes(b"uint16_t", &out, &pos) }
            case 4 { BindgenEmit.pushBytes(b"int16_t", &out, &pos) }
            case 5 { BindgenEmit.pushBytes(b"uint32_t", &out, &pos) }
            case 6 { BindgenEmit.pushBytes(b"int32_t", &out, &pos) }
            default { BindgenEmit.pushBytes(b"uint64_t", &out, &pos) }
        }
    }

    private static fun emitCScalarType(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let code: u32 = BindgenEmit.scalarTypeCode(s, lo: lo, hi: hi)
        if code >= 1 && code <= 7 {
            BindgenEmit.emitCScalarLo(code, &out, &pos)
            return
        }
        switch code {
            case 8 { BindgenEmit.pushBytes(b"int64_t", &out, &pos) }
            case 9 { BindgenEmit.pushBytes(b"size_t", &out, &pos) }
            case 10 { BindgenEmit.pushBytes(b"ptrdiff_t", &out, &pos) }
            case 11 { BindgenEmit.pushBytes(b"float", &out, &pos) }
            case 12 { BindgenEmit.pushBytes(b"double", &out, &pos) }
            case 13 { BindgenEmit.pushBytes(b"bool", &out, &pos) }
            case 14 { BindgenEmit.pushBytes(b"const char *", &out, &pos) }
            default { BindgenEmit.pushBytes(b"void *", &out, &pos) }
        }
    }

    private static fun emitCType(_ s: Span<u8>, lo0: usize, hi0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var lo: usize = BindgenEmit.skipWs(s, pos0: lo0, hi: hi0)
        let hi: usize = BindgenEmit.trimEnd(s, lo: lo, hi0: hi0)
        if hi <= lo {
            BindgenEmit.pushBytes(b"void", &out, &pos)
            return
        }
        if BindgenEmit.matchAt(s, at: lo, hi: hi, b"inout ") {
            lo = BindgenEmit.skipWs(s, pos0: lo +% 6, hi: hi)
            BindgenEmit.emitCType(s, lo0: lo, hi0: hi, &out, &pos)
            BindgenEmit.pushBytes(b" *", &out, &pos)
            return
        }
        if s[lo] == '*' {
            BindgenEmit.emitCScalarType(s, lo: lo +% 1, hi: hi, &out, &pos)
            BindgenEmit.pushBytes(b" *", &out, &pos)
            return
        }
        if BindgenEmit.matchAt(s, at: lo, hi: hi, b"Span<") && s[hi -% 1] == '>' {
            BindgenEmit.pushBytes(b"al_span_", &out, &pos)
            BindgenEmit.pushSlice(s, lo: lo +% 5, hi: hi -% 1, &out, &pos)
            return
        }
        BindgenEmit.emitCScalarType(s, lo: lo, hi: hi, &out, &pos)
    }

    private static fun emitPyScalarLo(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        switch code {
            case 1 { BindgenEmit.pushBytes(b"ctypes.c_uint8", &out, &pos) }
            case 2 { BindgenEmit.pushBytes(b"ctypes.c_int8", &out, &pos) }
            case 3 { BindgenEmit.pushBytes(b"ctypes.c_uint16", &out, &pos) }
            case 4 { BindgenEmit.pushBytes(b"ctypes.c_int16", &out, &pos) }
            case 5 { BindgenEmit.pushBytes(b"ctypes.c_uint32", &out, &pos) }
            case 6 { BindgenEmit.pushBytes(b"ctypes.c_int32", &out, &pos) }
            default { BindgenEmit.pushBytes(b"ctypes.c_uint64", &out, &pos) }
        }
    }

    private static fun emitPyScalarType(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let code: u32 = BindgenEmit.scalarTypeCode(s, lo: lo, hi: hi)
        if code >= 1 && code <= 7 {
            BindgenEmit.emitPyScalarLo(code, &out, &pos)
            return
        }
        switch code {
            case 8 { BindgenEmit.pushBytes(b"ctypes.c_int64", &out, &pos) }
            case 9 { BindgenEmit.pushBytes(b"ctypes.c_size_t", &out, &pos) }
            case 10 { BindgenEmit.pushBytes(b"ctypes.c_ssize_t", &out, &pos) }
            case 11 { BindgenEmit.pushBytes(b"ctypes.c_float", &out, &pos) }
            case 12 { BindgenEmit.pushBytes(b"ctypes.c_double", &out, &pos) }
            case 13 { BindgenEmit.pushBytes(b"ctypes.c_bool", &out, &pos) }
            case 14 { BindgenEmit.pushBytes(b"ctypes.c_char_p", &out, &pos) }
            default { BindgenEmit.pushBytes(b"ctypes.c_void_p", &out, &pos) }
        }
    }

    private static fun emitPyType(_ s: Span<u8>, lo0: usize, hi0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var lo: usize = BindgenEmit.skipWs(s, pos0: lo0, hi: hi0)
        let hi: usize = BindgenEmit.trimEnd(s, lo: lo, hi0: hi0)
        if hi <= lo {
            BindgenEmit.pushBytes(b"None", &out, &pos)
            return
        }
        if BindgenEmit.matchAt(s, at: lo, hi: hi, b"inout ") {
            lo = BindgenEmit.skipWs(s, pos0: lo +% 6, hi: hi)
            BindgenEmit.pushBytes(b"ctypes.POINTER(", &out, &pos)
            BindgenEmit.emitPyType(s, lo0: lo, hi0: hi, &out, &pos)
            BindgenEmit.pushByte(')', &out, &pos)
            return
        }
        if s[lo] == '*' {
            BindgenEmit.pushBytes(b"ctypes.POINTER(", &out, &pos)
            BindgenEmit.emitPyScalarType(s, lo: lo +% 1, hi: hi, &out, &pos)
            BindgenEmit.pushByte(')', &out, &pos)
            return
        }
        if BindgenEmit.matchAt(s, at: lo, hi: hi, b"Span<") && s[hi -% 1] == '>' {
            BindgenEmit.pushBytes(b"AlSpan_", &out, &pos)
            BindgenEmit.pushSlice(s, lo: lo +% 5, hi: hi -% 1, &out, &pos)
            return
        }
        BindgenEmit.emitPyScalarType(s, lo: lo, hi: hi, &out, &pos)
    }

    private static fun emitOneParam(_ s: Span<u8>, lo: usize, hi: usize, isPy: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        let p0: usize = BindgenEmit.skipWs(s, pos0: lo, hi: hi)
        let colon: usize = BindgenEmit.findByte(s, from: p0, hi: hi, ch: ':')
        if colon >= hi { return }
        let eqPos: usize = BindgenEmit.findByte(s, from: colon +% 1, hi: hi, ch: '=')
        let typeHi: usize = eqPos < hi ? eqPos : hi
        let w1e: usize = BindgenEmit.scanIdentEnd(s, pos0: p0, hi: colon)
        let w2s: usize = BindgenEmit.skipWs(s, pos0: w1e, hi: colon)
        let w2e: usize = BindgenEmit.scanIdentEnd(s, pos0: w2s, hi: colon)
        let nameLo: usize = w2e > w2s ? w2s : p0
        let nameHi: usize = w2e > w2s ? w2e : w1e
        if isPy {
            BindgenEmit.emitPyType(s, lo0: colon +% 1, hi0: typeHi, &out, &pos)
        } else {
            BindgenEmit.emitCType(s, lo0: colon +% 1, hi0: typeHi, &out, &pos)
            BindgenEmit.pushByte(' ', &out, &pos)
            BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            if BindgenLex.isCKeyword(s, lo: nameLo, hi: nameHi) { BindgenEmit.pushByte('_', &out, &pos) }
        }
    }

    private static fun delimDelta(_ b: u8) -> i32 {
        if b == '<' || b == '(' || b == '[' {
            return 1
        }
        (b == '>' || b == ')' || b == ']') ? -1 : 0
    }

    private static fun emitParamList(_ s: Span<u8>, lo: usize, hi: usize, isPy: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        var cur: usize = lo
        var i: usize = lo
        var depth: i32 = 0
        var first = true
        for i < hi limit 4096 {
            let d: i32 = BindgenEmit.delimDelta(s[i])
            if d != 0 {
                depth = (depth +% d) < 0 ? 0 : (depth +% d)
            } else if s[i] == ',' && depth == 0 {
                if !first {
                    BindgenEmit.pushBytes(b", ", &out, &pos)
                }
                BindgenEmit.emitOneParam(s, lo: cur, hi: i, isPy: isPy, &out, &pos)
                first = false
                cur = i +% 1
            }
            i +%= 1
        }
        if BindgenEmit.skipWs(s, pos0: cur, hi: hi) < hi {
            if !first {
                BindgenEmit.pushBytes(b", ", &out, &pos)
            }
            BindgenEmit.emitOneParam(s, lo: cur, hi: hi, isPy: isPy, &out, &pos)
        } else if first && !isPy {
            BindgenEmit.pushBytes(b"void", &out, &pos)
        }
    }

    private static fun findRetRange(_ s: Span<u8>, rp: usize, outR: inout Span<usize>) {
        let p: usize = BindgenEmit.skipWs(s, pos0: rp +% 1, hi: s.count)
        if !BindgenEmit.matchAt(s, at: p, hi: s.count, b"->") {
            outR[0] = 0
            outR[1] = 0
            return
        }
        let rLo: usize = BindgenEmit.skipWs(s, pos0: p +% 2, hi: s.count)
        var rHi: usize = rLo
        for rHi < s.count && s[rHi] != '{' && s[rHi] != '\n' limit 256 {
            if BindgenEmit.matchAt(s, at: rHi, hi: s.count, b"spec") || BindgenEmit.matchAt(s, at: rHi, hi: s.count, b"throws") {
                break
            }
            rHi +%= 1
        }
        outR[0] = rLo
        outR[1] = BindgenEmit.trimEnd(s, lo: rLo, hi0: rHi)
    }

    private static fun emitOneBinding(
        _ s: Span<u8>, symLo: usize, symHi: usize, lp: usize, rp: usize, isPy: bool,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var rRng = Span<usize>(stack: 2)
        BindgenEmit.findRetRange(s, rp: rp, &rRng)
        if isPy {
            BindgenEmit.pushBytes(b"    lib.", &out, &pos)
            BindgenEmit.pushSlice(s, lo: symLo, hi: symHi, &out, &pos)
            BindgenEmit.pushBytes(b".argtypes = [", &out, &pos)
            BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, isPy: true, &out, &pos)
            BindgenEmit.pushBytes(b"]\n    lib.", &out, &pos)
            BindgenEmit.pushSlice(s, lo: symLo, hi: symHi, &out, &pos)
            BindgenEmit.pushBytes(b".restype = ", &out, &pos)
            BindgenEmit.emitPyType(s, lo0: rRng[0], hi0: rRng[1], &out, &pos)
            BindgenEmit.pushByte('\n', &out, &pos)
        } else {
            BindgenEmit.emitCType(s, lo0: rRng[0], hi0: rRng[1], &out, &pos)
            BindgenEmit.pushByte(' ', &out, &pos)
            BindgenEmit.pushSlice(s, lo: symLo, hi: symHi, &out, &pos)
            BindgenEmit.pushByte('(', &out, &pos)
            BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, isPy: false, &out, &pos)
            BindgenEmit.pushBytes(b");\n", &out, &pos)
        }
    }

    private static fun hasAnyExport(_ s: Span<u8>) -> bool {
        if s.count < 10 { return false }
        var i: usize = 0
        for i + 8 < s.count limit 262_144 {
            let skipped: usize = BindgenLex.skipComment(s, at: i)
            if skipped > i {
                i = skipped +% 1
                continue
            }
            if s[i] == '@' && BindgenEmit.matchAt(s, at: i, hi: s.count, b"@export(") { return true }
            i +%= 1
        }
        false
    }

    private static fun tryEmitExportAt(_ s: Span<u8>, atPos: usize, isPy: bool, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let q0: usize = BindgenEmit.findByte(s, from: atPos +% 8, hi: s.count, ch: '"')
        let q1: usize = q0 +% 1 < s.count ? BindgenEmit.findByte(s, from: q0 +% 1, hi: s.count, ch: '"') : s.count
        let rpA: usize = BindgenEmit.findByte(s, from: q1, hi: s.count, ch: ')')
        var p: usize = BindgenEmit.skipWs(s, pos0: rpA +% 1, hi: s.count)
        if BindgenEmit.matchAt(s, at: p, hi: s.count, b"pub ") { p = BindgenEmit.skipWs(s, pos0: p +% 4, hi: s.count) }
        if BindgenEmit.matchAt(s, at: p, hi: s.count, b"static ") { p = BindgenEmit.skipWs(s, pos0: p +% 7, hi: s.count) }
        if !BindgenEmit.matchAt(s, at: p, hi: s.count, b"fun ") { return atPos }
        let fnLo: usize = BindgenEmit.skipWs(s, pos0: p +% 4, hi: s.count)
        let fnHi: usize = BindgenEmit.scanIdentEnd(s, pos0: fnLo, hi: s.count)
        let lp: usize = BindgenEmit.findByte(s, from: fnHi, hi: s.count, ch: '(')
        let rp: usize = lp < s.count ? BindgenEmit.findMatchingParen(s, openIdx: lp, hi: s.count) : s.count
        let isC: bool = q1 -% (q0 +% 1) == 1 && s[q0 +% 1] == 'C'
        let symLo: usize = isC ? fnLo : (q0 +% 1)
        let symHi: usize = isC ? fnHi : q1
        if rp >= s.count || !BindgenLex.isValidCSym(s, lo: symLo, hi: symHi) { return atPos }
        BindgenEmit.emitOneBinding(s, symLo: symLo, symHi: symHi, lp: lp, rp: rp, isPy: isPy, &out, &pos)
        rp
    }

    private static fun tryEmitTopPubAt(_ s: Span<u8>, atPos: usize, isPy: bool, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let fnLo: usize = BindgenEmit.skipWs(s, pos0: atPos +% 8, hi: s.count)
        let fnHi: usize = BindgenEmit.scanIdentEnd(s, pos0: fnLo, hi: s.count)
        let lp: usize = BindgenEmit.findByte(s, from: fnHi, hi: s.count, ch: '(')
        let rp: usize = lp < s.count ? BindgenEmit.findMatchingParen(s, openIdx: lp, hi: s.count) : s.count
        if BindgenEmit.eqWord(s, lo: fnLo, hi: fnHi, b"main") || rp >= s.count {
            return atPos
        }
        BindgenEmit.emitOneBinding(s, symLo: fnLo, symHi: fnHi, lp: lp, rp: rp, isPy: isPy, &out, &pos)
        rp
    }

    private static fun stepDeclAt(
        _ s: Span<u8>, at i: usize, onlyExport: bool, braceDepth: u32, isPy: bool,
        out: inout Span<u8>, pos: inout Span<usize>, emitted: inout Span<u32>
    ) -> usize {
        if onlyExport && s[i] == '@' && BindgenEmit.matchAt(s, at: i, hi: s.count, b"@export(") {
            let nextI: usize = BindgenEmit.tryEmitExportAt(s, atPos: i, isPy: isPy, &out, &pos)
            if nextI > i {
                emitted[0] +%= 1
                return nextI
            }
        }
        if !onlyExport && braceDepth == 0 && BindgenEmit.matchAt(s, at: i, hi: s.count, b"pub fun ") {
            let nextI: usize = BindgenEmit.tryEmitTopPubAt(s, atPos: i, isPy: isPy, &out, &pos)
            if nextI > i {
                emitted[0] +%= 1
                return nextI
            }
        }
        i
    }

    private static fun scanAndEmitDecls(_ s: Span<u8>, isPy: bool, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        let onlyExport: bool = BindgenEmit.hasAnyExport(s)
        var emitted = Span<u32>(stack: 1)
        var braceDepth: u32 = 0
        var i: usize = 0
        for i < s.count limit 262_144 {
            let skipped: usize = BindgenLex.skipComment(s, at: i)
            if skipped > i {
                i = skipped +% 1
                continue
            }
            if s[i] == '{' {
                braceDepth +%= 1
            } else if s[i] == '}' && braceDepth > 0 {
                braceDepth -%= 1
            }
            i = BindgenEmit.stepDeclAt(s, at: i, onlyExport: onlyExport, braceDepth: braceDepth, isPy: isPy, &out, &pos, &emitted) +% 1
        }
        emitted[0]
    }

    /// Emits a complete C11 `.h` header for exported functions in `src`; returns count of bound functions.
    pub static fun emitCHeader(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        BindgenEmit.pushBytes(b"/* Auto-generated by al bindgen --c-header */\n#ifndef AL_BINDGEN_H\n#define AL_BINDGEN_H\n#include <stdbool.h>\n#include <stddef.h>\n#include <stdint.h>\n\n", &out, &pos)
        BindgenEmit.pushBytes(b"typedef struct { uint8_t *ptr; size_t count; } al_span_u8;\ntypedef struct { int8_t *ptr; size_t count; } al_span_i8;\ntypedef struct { uint16_t *ptr; size_t count; } al_span_u16;\ntypedef struct { int16_t *ptr; size_t count; } al_span_i16;\ntypedef struct { uint32_t *ptr; size_t count; } al_span_u32;\ntypedef struct { int32_t *ptr; size_t count; } al_span_i32;\ntypedef struct { uint64_t *ptr; size_t count; } al_span_u64;\ntypedef struct { int64_t *ptr; size_t count; } al_span_i64;\ntypedef struct { size_t *ptr; size_t count; } al_span_usize;\ntypedef struct { ptrdiff_t *ptr; size_t count; } al_span_isize;\ntypedef struct { float *ptr; size_t count; } al_span_f32;\ntypedef struct { double *ptr; size_t count; } al_span_f64;\ntypedef struct { bool *ptr; size_t count; } al_span_bool;\n\n#ifdef __cplusplus\nextern \"C\" {\n#endif\n\n", &out, &pos)
        let n: u32 = BindgenEmit.scanAndEmitDecls(src, isPy: false, &out, &pos)
        BindgenEmit.pushBytes(b"\n#ifdef __cplusplus\n}\n#endif\n#endif /* AL_BINDGEN_H */\n", &out, &pos)
        n
    }

    /// Emits a complete Python 3 `ctypes` wrapper module for exported functions in `src`; returns bound count.
    pub static fun emitPythonCtypes(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        BindgenEmit.pushBytes(b"# Auto-generated by al bindgen --python\nimport ctypes\n\nclass AlSpan_u8(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_uint8)), (\"count\", ctypes.c_size_t)]\n\nclass AlSpan_u32(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_uint32)), (\"count\", ctypes.c_size_t)]\n\nclass AlSpan_u64(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_uint64)), (\"count\", ctypes.c_size_t)]\n\nclass AlSpan_f32(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_float)), (\"count\", ctypes.c_size_t)]\n\nclass AlSpan_f64(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_double)), (\"count\", ctypes.c_size_t)]\n\ndef load(lib_path: str) -> ctypes.CDLL:\n    lib = ctypes.CDLL(lib_path)\n", &out, &pos)
        let n: u32 = BindgenEmit.scanAndEmitDecls(src, isPy: true, &out, &pos)
        BindgenEmit.pushBytes(b"    return lib\n", &out, &pos)
        n
    }
}

test "BindgenEmit emits valid C11 headers and Python ctypes bindings from @export functions" {
    let src: Span<u8> = b"mod ml_api\n@export(\"al_dot_f32\")\npub fun dotF32(_ a: *f32, _ b: *f32, n: usize) -> f32 { 0.0 }\n@export(\"C\")\npub fun al_add(_ x: i64, _ y: i64) -> i64 { x +% y }\n"
    var hOut = Span<u8>(stack: 4096)
    var hPos = Span<usize>(stack: 1)
    let hn: u32 = BindgenEmit.emitCHeader(src, &hOut, &hPos)
    expect(hn == 2 && hPos[0] > 200)

    var pOut = Span<u8>(stack: 4096)
    var pPos = Span<usize>(stack: 1)
    let pn: u32 = BindgenEmit.emitPythonCtypes(src, &pOut, &pPos)
    expect(pn == 2 && pPos[0] > 300)
}
