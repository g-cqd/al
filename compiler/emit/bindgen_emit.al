/// Pure C11 Header & Python 3 `ctypes` FFI Binding Generator (`proven mod`).
///
/// Scans `@export("C")` / `@export("sym")` declarations (or top-level `pub fun`s excluding `main`
/// when no `@export` attribute is present) and emits multi-header-safe C11 `.h` headers (with
/// `#pragma once`, per-module `#ifndef AL_BINDGEN_<MOD>_H`, shared `#ifndef AL_BINDGEN_SPANS_H`,
/// portable `AL_COUNTED_BY(n)`, and zero-copy `Span<T>`/`inout Span<T>`/`OutputRawSpan` signatures)
/// plus matching Python 3 `ctypes` bindings.
proven mod compiler.emit.bindgen_emit

use compiler.emit.bindgen_lex
use compiler.emit.synth_core

/// Stateless C11 header & Python `ctypes` code generator.
pub struct BindgenEmit {
    private static fun pushByte(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushByte(b, &out, &pos) }
    private static fun pushBytes(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushBytes(s, &out, &pos) }
    private static fun pushSlice(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushSlice(s, lo: lo, hi: hi, &out, &pos) }
    private static fun matchAt(_ s: Span<u8>, at idx: usize, hi: usize, _ pat: Span<u8>) -> bool { SynthCore.matchAt(s, at: idx, hi: hi, pat) }
    private static fun eqWord(_ s: Span<u8>, lo: usize, hi: usize, _ pat: Span<u8>) -> bool { SynthCore.eqWord(s, lo: lo, hi: hi, pat) }
    private static fun skipWs(_ s: Span<u8>, pos0: usize, hi: usize) -> usize { SynthCore.skipWs(s, pos0: pos0, hi: hi) }
    private static fun trimEnd(_ s: Span<u8>, lo: usize, hi0: usize) -> usize { SynthCore.trimEndAllWs(s, lo: lo, hi0: hi0) }
    private static fun scanIdentEnd(_ s: Span<u8>, pos0: usize, hi: usize) -> usize { SynthCore.scanIdentEnd(s, pos0: pos0, hi: hi) }
    private static fun findByte(_ s: Span<u8>, from: usize, hi: usize, ch: u8) -> usize { SynthCore.findByte(s, from: from, hi: hi, ch: ch) }
    private static fun findMatchingParen(_ s: Span<u8>, openIdx: usize, hi: usize) -> usize { SynthCore.findMatchingDelim(s, openIdx: openIdx, hi: hi, openCh: '(', closeCh: ')') }

    private static fun emitCScalarByCode(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        switch code {
            case 1 { BindgenEmit.pushBytes(b"uint8_t", &out, &pos) }
            case 2 { BindgenEmit.pushBytes(b"int8_t", &out, &pos) }
            case 3 { BindgenEmit.pushBytes(b"uint16_t", &out, &pos) }
            case 4 { BindgenEmit.pushBytes(b"int16_t", &out, &pos) }
            case 5 { BindgenEmit.pushBytes(b"uint32_t", &out, &pos) }
            case 6 { BindgenEmit.pushBytes(b"int32_t", &out, &pos) }
            case 7 { BindgenEmit.pushBytes(b"uint64_t", &out, &pos) }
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

    private static fun emitCScalarType(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        BindgenEmit.emitCScalarByCode(BindgenLex.scalarCode(s, lo: lo, hi: hi), &out, &pos)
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

    private static fun emitPyScalarByCode(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        switch code {
            case 1 { BindgenEmit.pushBytes(b"ctypes.c_uint8", &out, &pos) }
            case 2 { BindgenEmit.pushBytes(b"ctypes.c_int8", &out, &pos) }
            case 3 { BindgenEmit.pushBytes(b"ctypes.c_uint16", &out, &pos) }
            case 4 { BindgenEmit.pushBytes(b"ctypes.c_int16", &out, &pos) }
            case 5 { BindgenEmit.pushBytes(b"ctypes.c_uint32", &out, &pos) }
            case 6 { BindgenEmit.pushBytes(b"ctypes.c_int32", &out, &pos) }
            case 7 { BindgenEmit.pushBytes(b"ctypes.c_uint64", &out, &pos) }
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

    private static fun emitPyScalarType(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        BindgenEmit.emitPyScalarByCode(BindgenLex.scalarCode(s, lo: lo, hi: hi), &out, &pos)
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

    private static fun pushCParamName(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        BindgenEmit.pushSlice(s, lo: lo, hi: hi, &out, &pos)
        if BindgenLex.isCKeyword(s, lo: lo, hi: hi) { BindgenEmit.pushByte('_', &out, &pos) }
    }

    private static fun emitZeroCopyParam(
        _ s: Span<u8>, nameLo: usize, nameHi: usize, zKind: u32, elemCode: u32, isPy: bool,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if isPy {
            BindgenEmit.pushBytes(b"ctypes.POINTER(", &out, &pos)
            BindgenEmit.emitPyScalarByCode(elemCode, &out, &pos)
            BindgenEmit.pushBytes(zKind == 1 ? b"), ctypes.c_size_t" : b"), ctypes.c_size_t, ctypes.POINTER(ctypes.c_size_t)", &out, &pos)
            return
        }
        if zKind == 1 {
            BindgenEmit.pushBytes(b"const ", &out, &pos)
            BindgenEmit.emitCScalarByCode(elemCode, &out, &pos)
            BindgenEmit.pushBytes(b" * AL_COUNTED_BY(", &out, &pos)
            BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(b"_len) ", &out, &pos)
            BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(b", size_t ", &out, &pos)
            BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(b"_len", &out, &pos)
            return
        }
        BindgenEmit.emitCScalarByCode(elemCode, &out, &pos)
        BindgenEmit.pushBytes(b" * AL_COUNTED_BY(", &out, &pos)
        BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(b"_cap) ", &out, &pos)
        BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(b", size_t ", &out, &pos)
        BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(b"_cap, size_t *", &out, &pos)
        BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(b"_out_len", &out, &pos)
    }

    private static fun emitOneParam(_ s: Span<u8>, lo: usize, hi: usize, isPy: bool, isExported: bool, out: inout Span<u8>, pos: inout Span<usize>) {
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
        if isExported {
            var meta = Span<usize>(stack: 3)
            let zKind: u32 = BindgenLex.classifyZeroCopyParam(s, lo0: colon +% 1, hi0: typeHi, &meta)
            if zKind != 0 {
                BindgenEmit.emitZeroCopyParam(s, nameLo: nameLo, nameHi: nameHi, zKind: zKind, elemCode: meta[2] as u32, isPy: isPy, &out, &pos)
                return
            }
        }
        if isPy {
            BindgenEmit.emitPyType(s, lo0: colon +% 1, hi0: typeHi, &out, &pos)
        } else {
            BindgenEmit.emitCType(s, lo0: colon +% 1, hi0: typeHi, &out, &pos)
            BindgenEmit.pushByte(' ', &out, &pos)
            BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
        }
    }

    private static fun delimDelta(_ b: u8) -> i32 {
        if b == '<' || b == '(' || b == '[' { return 1 }
        (b == '>' || b == ')' || b == ']') ? -1 : 0
    }

    private static fun emitParamList(_ s: Span<u8>, lo: usize, hi: usize, isPy: bool, isExported: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        var cur: usize = lo
        var i: usize = lo
        var depth: i32 = 0
        var first = true
        for i < hi limit 4096 {
            let d: i32 = BindgenEmit.delimDelta(s[i])
            if d != 0 {
                depth = (depth +% d) < 0 ? 0 : (depth +% d)
            } else if s[i] == ',' && depth == 0 {
                if !first { BindgenEmit.pushBytes(b", ", &out, &pos) }
                BindgenEmit.emitOneParam(s, lo: cur, hi: i, isPy: isPy, isExported: isExported, &out, &pos)
                first = false
                cur = i +% 1
            }
            i +%= 1
        }
        if BindgenEmit.skipWs(s, pos0: cur, hi: hi) < hi {
            if !first { BindgenEmit.pushBytes(b", ", &out, &pos) }
            BindgenEmit.emitOneParam(s, lo: cur, hi: hi, isPy: isPy, isExported: isExported, &out, &pos)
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
            if BindgenEmit.matchAt(s, at: rHi, hi: s.count, b"spec") || BindgenEmit.matchAt(s, at: rHi, hi: s.count, b"throws") { break }
            rHi +%= 1
        }
        outR[0] = rLo
        outR[1] = BindgenEmit.trimEnd(s, lo: rLo, hi0: rHi)
    }

    private static fun emitOneBinding(
        _ s: Span<u8>, symLo: usize, symHi: usize, lp: usize, rp: usize, isPy: bool, isExported: bool,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        var rRng = Span<usize>(stack: 2)
        BindgenEmit.findRetRange(s, rp: rp, &rRng)
        if isPy {
            BindgenEmit.pushBytes(b"    lib.", &out, &pos)
            BindgenEmit.pushSlice(s, lo: symLo, hi: symHi, &out, &pos)
            BindgenEmit.pushBytes(b".argtypes = [", &out, &pos)
            BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, isPy: true, isExported: isExported, &out, &pos)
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
            BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, isPy: false, isExported: isExported, &out, &pos)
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
        BindgenEmit.emitOneBinding(s, symLo: symLo, symHi: symHi, lp: lp, rp: rp, isPy: isPy, isExported: true, &out, &pos)
        rp
    }

    private static fun tryEmitTopPubAt(_ s: Span<u8>, atPos: usize, isPy: bool, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let fnLo: usize = BindgenEmit.skipWs(s, pos0: atPos +% 8, hi: s.count)
        let fnHi: usize = BindgenEmit.scanIdentEnd(s, pos0: fnLo, hi: s.count)
        let lp: usize = BindgenEmit.findByte(s, from: fnHi, hi: s.count, ch: '(')
        let rp: usize = lp < s.count ? BindgenEmit.findMatchingParen(s, openIdx: lp, hi: s.count) : s.count
        if BindgenEmit.eqWord(s, lo: fnLo, hi: fnHi, b"main") || rp >= s.count { return atPos }
        BindgenEmit.emitOneBinding(s, symLo: fnLo, symHi: fnHi, lp: lp, rp: rp, isPy: isPy, isExported: false, &out, &pos)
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
            if s[i] == '{' { braceDepth +%= 1 }
            else if s[i] == '}' && braceDepth > 0 { braceDepth -%= 1 }
            i = BindgenEmit.stepDeclAt(s, at: i, onlyExport: onlyExport, braceDepth: braceDepth, isPy: isPy, &out, &pos, &emitted) +% 1
        }
        emitted[0]
    }

    /// Emits a complete multi-header-safe C11 `.h` header for exported functions in `src`; returns bound count.
    pub static fun emitCHeader(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        var modGuard = Span<u8>(stack: 160)
        var mgPos = Span<usize>(stack: 1)
        BindgenLex.emitModuleGuardIdent(src, &modGuard, &mgPos)
        BindgenEmit.pushBytes(b"/* Auto-generated by al bindgen --c-header */\n#pragma once\n#ifndef AL_BINDGEN_", &out, &pos)
        BindgenEmit.pushSlice(modGuard, lo: 0, hi: mgPos[0], &out, &pos)
        BindgenEmit.pushBytes(b"_H\n#define AL_BINDGEN_", &out, &pos)
        BindgenEmit.pushSlice(modGuard, lo: 0, hi: mgPos[0], &out, &pos)
        BindgenEmit.pushBytes(b"_H\n#include <stdbool.h>\n#include <stddef.h>\n#include <stdint.h>\n\n#ifndef AL_BINDGEN_SPANS_H\n#define AL_BINDGEN_SPANS_H\n#if defined(__has_include) && defined(__has_feature)\n#  if __has_include(<ptrcheck.h>) && __has_feature(bounds_safety)\n#    include <ptrcheck.h>\n#    define AL_COUNTED_BY(n) __counted_by(n)\n#  endif\n#endif\n#ifndef AL_COUNTED_BY\n#  define AL_COUNTED_BY(n)\n#endif\n", &out, &pos)
        BindgenEmit.pushBytes(b"typedef struct { uint8_t *ptr; size_t count; } al_span_u8;\ntypedef struct { int8_t *ptr; size_t count; } al_span_i8;\ntypedef struct { uint16_t *ptr; size_t count; } al_span_u16;\ntypedef struct { int16_t *ptr; size_t count; } al_span_i16;\ntypedef struct { uint32_t *ptr; size_t count; } al_span_u32;\ntypedef struct { int32_t *ptr; size_t count; } al_span_i32;\ntypedef struct { uint64_t *ptr; size_t count; } al_span_u64;\ntypedef struct { int64_t *ptr; size_t count; } al_span_i64;\ntypedef struct { size_t *ptr; size_t count; } al_span_usize;\ntypedef struct { ptrdiff_t *ptr; size_t count; } al_span_isize;\ntypedef struct { float *ptr; size_t count; } al_span_f32;\ntypedef struct { double *ptr; size_t count; } al_span_f64;\ntypedef struct { bool *ptr; size_t count; } al_span_bool;\n#endif /* AL_BINDGEN_SPANS_H */\n\n#ifdef __cplusplus\nextern \"C\" {\n#endif\n\n", &out, &pos)
        let n: u32 = BindgenEmit.scanAndEmitDecls(src, isPy: false, &out, &pos)
        BindgenEmit.pushBytes(b"\n#ifdef __cplusplus\n}\n#endif\n#endif /* AL_BINDGEN_", &out, &pos)
        BindgenEmit.pushSlice(modGuard, lo: 0, hi: mgPos[0], &out, &pos)
        BindgenEmit.pushBytes(b"_H */\n", &out, &pos)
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

test "BindgenEmit emits multi-header-safe C11 headers, zero-copy Span/OutputRawSpan decls, and Python ctypes" {
    let srcA: Span<u8> = b"proven mod generals.audio\n@export(\"al_dot_f32\")\npub fun dotF32(_ a: Span<f32>, _ b: Span<f32>) -> f32 { 0.0 }\n@export(\"al_scale_f32\")\npub fun scaleF32(_ src: Span<f32>, _ dst: inout Span<f32>, scale: f32) -> usize { 0 }\n"
    let srcB: Span<u8> = b"mod generals.physics\n@export(\"al_pack\")\npub fun pack(_ v: u32, _ out: inout OutputRawSpan) -> bool { true }\n"
    var hA = Span<u8>(stack: 4096)
    var pA = Span<usize>(stack: 1)
    let nA: u32 = BindgenEmit.emitCHeader(srcA, &hA, &pA)
    var hB = Span<u8>(stack: 4096)
    var pB = Span<usize>(stack: 1)
    let nB: u32 = BindgenEmit.emitCHeader(srcB, &hB, &pB)
    expect(nA == 2 && nB == 1 && pA[0] > 300 && pB[0] > 300)
    expect(BindgenLex.containsBytes(hA, len: pA[0], b"#pragma once"))
    expect(BindgenLex.containsBytes(hA, len: pA[0], b"AL_BINDGEN_GENERALS_AUDIO_H"))
    expect(BindgenLex.containsBytes(hB, len: pB[0], b"AL_BINDGEN_GENERALS_PHYSICS_H"))
    expect(BindgenLex.containsBytes(hA, len: pA[0], b"AL_BINDGEN_SPANS_H"))
    expect(BindgenLex.containsBytes(hA, len: pA[0], b"const float * AL_COUNTED_BY(a_len) a, size_t a_len"))
    expect(BindgenLex.containsBytes(hA, len: pA[0], b"float * AL_COUNTED_BY(dst_cap) dst, size_t dst_cap, size_t *dst_out_len"))
    expect(BindgenLex.containsBytes(hB, len: pB[0], b"uint8_t * AL_COUNTED_BY(out_cap) out, size_t out_cap, size_t *out_out_len"))
    var pyOut = Span<u8>(stack: 4096)
    var pyPos = Span<usize>(stack: 1)
    expect(BindgenEmit.emitPythonCtypes(srcA, &pyOut, &pyPos) == 2 && pyPos[0] > 300)
}
