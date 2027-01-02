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
use compiler.emit.wit_component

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
    private static fun pushPackedSlot(_ code: u32, _ tbl: Span<u8>, _ fallback: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = 0
        var idx: u32 = 1
        while code >= 1 && code <= 14 && i < tbl.count limit 20 {
            let bar: usize = BindgenEmit.findByte(tbl, from: i, hi: tbl.count, ch: '|')
            if idx == code { BindgenEmit.pushSlice(tbl, lo: i, hi: bar, &out, &pos)
                return }
            i = bar < tbl.count ? (bar +% 1) : tbl.count
            idx +%= 1
        }
        BindgenEmit.pushBytes(fallback, &out, &pos)
    }
    private static fun emitCScalarOrUser(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let sc: u32 = BindgenLex.scalarCode(s, lo: lo, hi: hi)
        if sc != 0 { BindgenLex.pushCScalar(sc, &out, &pos)
            return }
        if BindgenLex.findDeclaredTypeKind(s, s, lo: lo, hi: hi) != 0 { BindgenEmit.pushSlice(s, lo: lo, hi: hi, &out, &pos)
            return }
        BindgenEmit.pushBytes(b"void *", &out, &pos)
    }
    private static fun emitPyScalarByCode(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) { BindgenEmit.pushPackedSlot(code, b"ctypes.c_uint8|ctypes.c_int8|ctypes.c_uint16|ctypes.c_int16|ctypes.c_uint32|ctypes.c_int32|ctypes.c_uint64|ctypes.c_int64|ctypes.c_size_t|ctypes.c_ssize_t|ctypes.c_float|ctypes.c_double|ctypes.c_bool|ctypes.c_char_p", b"ctypes.c_void_p", &out, &pos) }
    private static fun emitPyScalarType(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) { BindgenEmit.emitPyScalarByCode(BindgenLex.scalarCode(s, lo: lo, hi: hi), &out, &pos) }
    private static fun emitSwiftScalarByCode(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) { BindgenEmit.pushPackedSlot(code, b"UInt8|Int8|UInt16|Int16|UInt32|Int32|UInt64|Int64|Int|Int|Float|Double|Bool|UnsafePointer<CChar>?", b"UnsafeMutableRawPointer?", &out, &pos) }
    private static fun emitSwiftScalarOrUser(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let sc: u32 = BindgenLex.scalarCode(s, lo: lo, hi: hi)
        if sc != 0 { BindgenEmit.emitSwiftScalarByCode(sc, &out, &pos)
            return }
        if BindgenLex.findDeclaredTypeKind(s, s, lo: lo, hi: hi) != 0 { BindgenEmit.pushSlice(s, lo: lo, hi: hi, &out, &pos)
            return }
        BindgenEmit.pushBytes(b"UnsafeMutableRawPointer?", &out, &pos)
    }
    private static fun emitCType(_ s: Span<u8>, lo0: usize, hi0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var lo: usize = BindgenEmit.skipWs(s, pos0: lo0, hi: hi0)
        let hi: usize = BindgenEmit.trimEnd(s, lo: lo, hi0: hi0)
        if hi <= lo { BindgenEmit.pushBytes(b"void", &out, &pos)
            return }
        if BindgenEmit.matchAt(s, at: lo, hi: hi, b"inout ") {
            lo = BindgenEmit.skipWs(s, pos0: lo +% 6, hi: hi)
            BindgenEmit.emitCType(s, lo0: lo, hi0: hi, &out, &pos)
            BindgenEmit.pushBytes(b" *", &out, &pos)
            return }
        if s[lo] == '*' {
            let iLo: usize = BindgenEmit.skipWs(s, pos0: lo +% 1, hi: hi)
            let isc: u32 = BindgenLex.scalarCode(s, lo: iLo, hi: hi)
            if isc != 0 { BindgenLex.pushCScalar(isc, &out, &pos) } else if BindgenLex.findDeclaredTypeKind(s, s, lo: iLo, hi: hi) != 0 { BindgenEmit.pushSlice(s, lo: iLo, hi: hi, &out, &pos) } else { BindgenEmit.pushBytes(b"void", &out, &pos) }
            BindgenEmit.pushBytes(b" *", &out, &pos)
            return }
        if BindgenEmit.isSpanType(s, lo: lo, hi: hi) { BindgenEmit.pushBytes(b"al_span_", &out, &pos)
            BindgenEmit.pushSlice(s, lo: lo +% 5, hi: hi -% 1, &out, &pos)
            return }
        BindgenEmit.emitCScalarOrUser(s, lo: lo, hi: hi, &out, &pos)
    }
    private static fun emitPyType(_ s: Span<u8>, lo0: usize, hi0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var lo: usize = BindgenEmit.skipWs(s, pos0: lo0, hi: hi0)
        let hi: usize = BindgenEmit.trimEnd(s, lo: lo, hi0: hi0)
        if hi <= lo { BindgenEmit.pushBytes(b"None", &out, &pos)
            return }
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
    private static fun isSpanType(_ s: Span<u8>, lo: usize, hi: usize) -> bool { hi > lo +% 5 && BindgenEmit.matchAt(s, at: lo, hi: hi, b"Span<") && s[hi -% 1] == '>' }
    private static fun emitSwiftSpan(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        let eLo: usize = BindgenEmit.skipWs(s, pos0: lo +% 5, hi: hi -% 1)
        let eHi: usize = BindgenEmit.trimEnd(s, lo: eLo, hi0: hi -% 1)
        let sc: u32 = BindgenLex.scalarCode(s, lo: eLo, hi: eHi)
        if sc >= 1 && sc <= 13 { BindgenEmit.pushBytes(b"al_span_", &out, &pos)
            BindgenEmit.pushSlice(s, lo: eLo, hi: eHi, &out, &pos)
            return }
        BindgenEmit.pushBytes(b"UnsafeMutableRawPointer?", &out, &pos)
    }
    private static fun emitSwiftType(_ s: Span<u8>, lo0: usize, hi0: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var lo: usize = BindgenEmit.skipWs(s, pos0: lo0, hi: hi0)
        let hi: usize = BindgenEmit.trimEnd(s, lo: lo, hi0: hi0)
        if hi <= lo { BindgenEmit.pushBytes(b"Void", &out, &pos)
            return }
        if BindgenEmit.matchAt(s, at: lo, hi: hi, b"inout ") {
            lo = BindgenEmit.skipWs(s, pos0: lo +% 6, hi: hi)
            BindgenEmit.pushBytes(b"UnsafeMutablePointer<", &out, &pos)
            BindgenEmit.emitSwiftType(s, lo0: lo, hi0: hi, &out, &pos)
            BindgenEmit.pushBytes(BindgenEmit.isSpanType(s, lo: lo, hi: hi) ? b">" : b">?", &out, &pos)
            return }
        if s[lo] == '*' {
            BindgenEmit.pushBytes(b"UnsafeMutablePointer<", &out, &pos)
            BindgenEmit.emitSwiftScalarOrUser(s, lo: lo +% 1, hi: hi, &out, &pos)
            BindgenEmit.pushBytes(b">?", &out, &pos)
            return }
        if BindgenEmit.isSpanType(s, lo: lo, hi: hi) { BindgenEmit.emitSwiftSpan(s, lo: lo, hi: hi, &out, &pos)
            return }
        BindgenEmit.emitSwiftScalarOrUser(s, lo: lo, hi: hi, &out, &pos)
    }
    private static fun emitSwiftGuard(_ s: Span<u8>, nameLo: usize, nameHi: usize, zKind: u32, isPost: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if isPost {
            if zKind < 2 { return }
            BindgenEmit.pushBytes(b"        precondition(", &out, &pos)
            BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(b"OutLen <= ", &out, &pos)
            BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(b".count, \"al FFI postcondition: output length exceeds capacity\")\n", &out, &pos)
            return
        }
        BindgenEmit.pushBytes(b"        precondition(", &out, &pos)
        BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(b".count == 0 || ", &out, &pos)
        BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(b".baseAddress != nil, \"al FFI precondition: non-empty Span requires non-nil baseAddress\")\n", &out, &pos)
        if zKind >= 2 { BindgenEmit.pushBytes(b"        ", &out, &pos)
            BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(b"OutLen = 0\n", &out, &pos) }
    }
    private static fun emitSwiftParamOrArg(_ s: Span<u8>, nameLo: usize, nameHi: usize, zKind: u32, elemCode: u32, mode: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if mode >= 5 { BindgenEmit.emitSwiftGuard(s, nameLo: nameLo, nameHi: nameHi, zKind: zKind, isPost: mode == 6, &out, &pos)
            return }
        if mode == 3 {
            BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(b".baseAddress, ", &out, &pos)
            BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(zKind == 1 ? b".count" : b".count, &", &out, &pos)
            if zKind >= 2 { BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
                BindgenEmit.pushBytes(b"OutLen", &out, &pos) }
            return
        }
        BindgenEmit.pushBytes(b"_ ", &out, &pos)
        BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(zKind == 1 ? b": UnsafeBufferPointer<" : b": UnsafeMutableBufferPointer<", &out, &pos)
        BindgenEmit.emitSwiftScalarByCode(elemCode, &out, &pos)
        BindgenEmit.pushByte('>', &out, &pos)
        if zKind >= 2 { BindgenEmit.pushBytes(b", ", &out, &pos)
            BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(b"OutLen: inout Int", &out, &pos) }
    }
    private static fun emitZeroCopyParam(_ s: Span<u8>, nameLo: usize, nameHi: usize, zKind: u32, elemCode: u32, mode: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if mode >= 2 { BindgenEmit.emitSwiftParamOrArg(s, nameLo: nameLo, nameHi: nameHi, zKind: zKind, elemCode: elemCode, mode: mode, &out, &pos)
            return }
        if mode == 1 {
            BindgenEmit.pushBytes(b"ctypes.POINTER(", &out, &pos)
            BindgenEmit.emitPyScalarByCode(elemCode, &out, &pos)
            BindgenEmit.pushBytes(zKind == 1 ? b"), ctypes.c_size_t" : b"), ctypes.c_size_t, ctypes.POINTER(ctypes.c_size_t)", &out, &pos)
            return
        }
        if zKind == 1 { BindgenEmit.pushBytes(b"const ", &out, &pos) }
        BindgenLex.pushCScalar(elemCode, &out, &pos)
        BindgenEmit.pushBytes(b" * AL_COUNTED_BY(", &out, &pos)
        BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(zKind == 1 ? b"_len) " : b"_cap) ", &out, &pos)
        BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(b", size_t ", &out, &pos)
        BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
        BindgenEmit.pushBytes(zKind == 1 ? b"_len" : b"_cap, size_t *", &out, &pos)
        if zKind >= 2 { BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(b"_out_len", &out, &pos) }
    }
    private static fun emitScalarParam(_ s: Span<u8>, nameLo: usize, nameHi: usize, tyLo: usize, tyHi: usize, mode: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if mode >= 5 { return }
        let isLin: bool = (mode == 2 || mode == 3) && BindgenLex.findDeclaredTypeKind(s, s, lo: BindgenEmit.skipWs(s, pos0: tyLo, hi: tyHi), hi: BindgenEmit.trimEnd(s, lo: tyLo, hi0: tyHi)) == 2
        if mode == 3 { BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            if isLin { BindgenEmit.pushBytes(b".intoRaw()", &out, &pos) } }
        else if mode == 2 { BindgenEmit.pushBytes(b"_ ", &out, &pos)
            BindgenEmit.pushSlice(s, lo: nameLo, hi: nameHi, &out, &pos)
            BindgenEmit.pushBytes(isLin ? b": consuming " : b": ", &out, &pos)
            BindgenEmit.emitSwiftType(s, lo0: tyLo, hi0: tyHi, &out, &pos) }
        else if mode == 1 { BindgenEmit.emitPyType(s, lo0: tyLo, hi0: tyHi, &out, &pos) }
        else { BindgenEmit.emitCType(s, lo0: tyLo, hi0: tyHi, &out, &pos)
            BindgenEmit.pushByte(' ', &out, &pos)
            BindgenEmit.pushCParamName(s, lo: nameLo, hi: nameHi, &out, &pos) }
    }
    private static fun emitOneParam(_ s: Span<u8>, lo: usize, hi: usize, mode: u32, isExported: bool, out: inout Span<u8>, pos: inout Span<usize>) {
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
            if zKind != 0 { BindgenEmit.emitZeroCopyParam(s, nameLo: nameLo, nameHi: nameHi, zKind: zKind, elemCode: meta[2] as u32, mode: mode, &out, &pos)
                return }
        }
        BindgenEmit.emitScalarParam(s, nameLo: nameLo, nameHi: nameHi, tyLo: colon +% 1, tyHi: typeHi, mode: mode, &out, &pos)
    }
    private static fun delimDelta(_ b: u8) -> i32 { (b == '<' || b == '(' || b == '[') ? 1 : ((b == '>' || b == ')' || b == ']') ? -1 : 0) }
    private static fun emitParamList(_ s: Span<u8>, lo: usize, hi: usize, mode: u32, isExported: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        var cur: usize = lo
        var i: usize = lo
        var depth: i32 = 0
        var first = true
        let sep: Span<u8> = mode < 5 ? b", " : b""
        while i < hi limit 4096 {
            let d: i32 = BindgenEmit.delimDelta(s[i])
            if d != 0 {
                depth = (depth +% d) < 0 ? 0 : (depth +% d)
            } else if s[i] == ',' && depth == 0 {
                if !first { BindgenEmit.pushBytes(sep, &out, &pos) }
                BindgenEmit.emitOneParam(s, lo: cur, hi: i, mode: mode, isExported: isExported, &out, &pos)
                first = false
                cur = i +% 1
            }
            i +%= 1
        }
        if BindgenEmit.skipWs(s, pos0: cur, hi: hi) < hi {
            if !first { BindgenEmit.pushBytes(sep, &out, &pos) }
            BindgenEmit.emitOneParam(s, lo: cur, hi: hi, mode: mode, isExported: isExported, &out, &pos)
        } else if first && mode == 0 {
            BindgenEmit.pushBytes(b"void", &out, &pos)
        }
    }
    private static fun findRetRange(_ s: Span<u8>, rp: usize, outR: inout Span<usize>) {
        var p: usize = BindgenEmit.skipWs(s, pos0: rp +% 1, hi: s.count)
        if BindgenEmit.matchAt(s, at: p, hi: s.count, b"throws") {
            p = BindgenEmit.skipWs(s, pos0: p +% 6, hi: s.count)
            if p < s.count && s[p] == '(' { p = BindgenEmit.skipWs(s, pos0: BindgenEmit.findMatchingParen(s, openIdx: p, hi: s.count) +% 1, hi: s.count) }
        }
        if !BindgenEmit.matchAt(s, at: p, hi: s.count, b"->") { outR[0] = 0
            outR[1] = 0
            return }
        let rLo: usize = BindgenEmit.skipWs(s, pos0: p +% 2, hi: s.count)
        var rHi: usize = rLo
        while rHi < s.count && s[rHi] != '{' && s[rHi] != '\n' limit 256 {
            if BindgenEmit.matchAt(s, at: rHi, hi: s.count, b"spec") || BindgenEmit.matchAt(s, at: rHi, hi: s.count, b"throws") { break }
            rHi +%= 1
        }
        outR[0] = rLo
        outR[1] = BindgenEmit.trimEnd(s, lo: rLo, hi0: rHi)
    }
    private static fun emitSwiftBinding(_ s: Span<u8>, symLo: usize, symHi: usize, lp: usize, rp: usize, _ rRng: Span<usize>, isExported: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        let hasRet: bool = rRng[1] > rRng[0]
        BindgenEmit.pushBytes(b"    @inlinable public static func call_", &out, &pos)
        BindgenEmit.pushSlice(s, lo: symLo, hi: symHi, &out, &pos)
        BindgenEmit.pushByte('(', &out, &pos)
        BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, mode: 2, isExported: isExported, &out, &pos)
        BindgenEmit.pushByte(')', &out, &pos)
        if hasRet {
            BindgenEmit.pushBytes(b" -> ", &out, &pos)
            BindgenEmit.emitSwiftType(s, lo0: rRng[0], hi0: rRng[1], &out, &pos)
        }
        BindgenEmit.pushBytes(b" {\n", &out, &pos)
        BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, mode: 5, isExported: isExported, &out, &pos)
        BindgenEmit.pushBytes(hasRet ? b"        let _alRes = " : b"        ", &out, &pos)
        BindgenEmit.pushSlice(s, lo: symLo, hi: symHi, &out, &pos)
        BindgenEmit.pushByte('(', &out, &pos)
        BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, mode: 3, isExported: isExported, &out, &pos)
        BindgenEmit.pushBytes(b")\n", &out, &pos)
        BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, mode: 6, isExported: isExported, &out, &pos)
        if hasRet && BindgenLex.findDeclaredTypeKind(s, s, lo: rRng[0], hi: rRng[1]) == 2 {
            BindgenEmit.pushBytes(b"        return ", &out, &pos)
            BindgenEmit.pushSlice(s, lo: rRng[0], hi: rRng[1], &out, &pos)
            BindgenEmit.pushBytes(b"(raw: _alRes)\n    }\n", &out, &pos)
            return
        }
        BindgenEmit.pushBytes(hasRet ? b"        return _alRes\n    }\n" : b"    }\n", &out, &pos)
    }

    private static fun emitOneBinding(_ s: Span<u8>, symLo: usize, symHi: usize, lp: usize, rp: usize, mode: u32, isExported: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if mode == 4 { return }
        var rRng = Span<usize>(stack: 2)
        BindgenEmit.findRetRange(s, rp: rp, &rRng)
        if mode == 2 { BindgenEmit.emitSwiftBinding(s, symLo: symLo, symHi: symHi, lp: lp, rp: rp, rRng, isExported: isExported, &out, &pos)
            return }
        if mode == 1 {
            BindgenEmit.pushBytes(b"    lib.", &out, &pos)
            BindgenEmit.pushSlice(s, lo: symLo, hi: symHi, &out, &pos)
            BindgenEmit.pushBytes(b".argtypes = [", &out, &pos)
            BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, mode: 1, isExported: isExported, &out, &pos)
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
            BindgenEmit.emitParamList(s, lo: lp +% 1, hi: rp, mode: 0, isExported: isExported, &out, &pos)
            BindgenEmit.pushBytes(b");\n", &out, &pos)
        }
    }
    private static fun hasAnyExport(_ s: Span<u8>) -> bool {
        if s.count < 10 { return false }
        var i: usize = 0
        while i + 8 < s.count limit 262_144 {
            let skipped: usize = BindgenLex.skipComment(s, at: i)
            if skipped > i { i = skipped +% 1
                continue }
            if s[i] == '@' && BindgenEmit.matchAt(s, at: i, hi: s.count, b"@export(") { return true }
            i +%= 1
        }
        false
    }
    private static fun emitThrowsNotice(mode: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        if mode == 0 || mode == 2 { BindgenEmit.pushBytes(b"/* ERROR(FFI-C8): @export function cannot declare throws(...) */\n", &out, &pos) }
        else if mode == 1 { BindgenEmit.pushBytes(b"    # ERROR(FFI-C8): @export function cannot declare throws(...)\n", &out, &pos) }
    }
    private static fun tryEmitExportAt(_ s: Span<u8>, atPos: usize, mode: u32, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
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
        let isDef: bool = BindgenLex.isDefaultExportAbi(s, lo: q0 +% 1, hi: q1)
        let symLo: usize = isDef ? fnLo : (q0 +% 1)
        let symHi: usize = isDef ? fnHi : q1
        if rp >= s.count || !BindgenLex.isValidCSym(s, lo: symLo, hi: symHi) { return atPos }
        if BindgenLex.signatureHasThrows(s, rp: rp) { BindgenEmit.emitThrowsNotice(mode: mode, &out, &pos)
            return atPos }
        BindgenEmit.emitOneBinding(s, symLo: symLo, symHi: symHi, lp: lp, rp: rp, mode: mode, isExported: true, &out, &pos)
        rp
    }

    private static fun tryEmitTopPubAt(_ s: Span<u8>, atPos: usize, mode: u32, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let fnLo: usize = BindgenEmit.skipWs(s, pos0: atPos +% 8, hi: s.count)
        let fnHi: usize = BindgenEmit.scanIdentEnd(s, pos0: fnLo, hi: s.count)
        let lp: usize = BindgenEmit.findByte(s, from: fnHi, hi: s.count, ch: '(')
        let rp: usize = lp < s.count ? BindgenEmit.findMatchingParen(s, openIdx: lp, hi: s.count) : s.count
        if BindgenEmit.eqWord(s, lo: fnLo, hi: fnHi, b"main") || rp >= s.count { return atPos }
        BindgenEmit.emitOneBinding(s, symLo: fnLo, symHi: fnHi, lp: lp, rp: rp, mode: mode, isExported: false, &out, &pos)
        rp
    }
    private static fun stepDeclAt(_ s: Span<u8>, at i: usize, onlyExport: bool, braceDepth: u32, mode: u32, out: inout Span<u8>, pos: inout Span<usize>, emitted: inout Span<u32>) -> usize {
        if onlyExport && s[i] == '@' && BindgenEmit.matchAt(s, at: i, hi: s.count, b"@export(") {
            let nextI: usize = BindgenEmit.tryEmitExportAt(s, atPos: i, mode: mode, &out, &pos)
            if nextI > i { emitted[0] +%= 1
                return nextI }
        }
        if !onlyExport && braceDepth == 0 && BindgenEmit.matchAt(s, at: i, hi: s.count, b"pub fun ") {
            let nextI: usize = BindgenEmit.tryEmitTopPubAt(s, atPos: i, mode: mode, &out, &pos)
            if nextI > i { emitted[0] +%= 1
                return nextI }
        }
        i
    }
    private static fun scanAndEmitDecls(_ s: Span<u8>, mode: u32, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        let onlyExport: bool = BindgenEmit.hasAnyExport(s)
        var emitted = Span<u32>(stack: 1)
        var braceDepth: u32 = 0
        var i: usize = 0
        while i < s.count limit 262_144 {
            let skipped: usize = BindgenLex.skipComment(s, at: i)
            if skipped > i { i = skipped +% 1
                continue }
            if s[i] == '"' { i = BindgenLex.skipString(s, at: i) +% 1
                continue }
            if s[i] == '{' { braceDepth +%= 1 }
            else if s[i] == '}' && braceDepth > 0 { braceDepth -%= 1 }
            i = BindgenEmit.stepDeclAt(s, at: i, onlyExport: onlyExport, braceDepth: braceDepth, mode: mode, &out, &pos, &emitted) +% 1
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
        BindgenEmit.pushBytes(b"_H\n#include <stdbool.h>\n#include <stddef.h>\n#include <stdint.h>\n\n#ifndef AL_BINDGEN_SPANS_H\n#define AL_BINDGEN_SPANS_H\n#if defined(__has_include) && defined(__has_feature)\n#  if __has_include(<ptrcheck.h>) && __has_feature(bounds_safety)\n#    include <ptrcheck.h>\n#    define AL_COUNTED_BY(n) __counted_by(n)\n#  endif\n#endif\n#ifndef AL_COUNTED_BY\n#  define AL_COUNTED_BY(n)\n#endif\ntypedef struct { uint8_t *ptr; size_t count; } al_span_u8;\ntypedef struct { int8_t *ptr; size_t count; } al_span_i8;\ntypedef struct { uint16_t *ptr; size_t count; } al_span_u16;\ntypedef struct { int16_t *ptr; size_t count; } al_span_i16;\ntypedef struct { uint32_t *ptr; size_t count; } al_span_u32;\ntypedef struct { int32_t *ptr; size_t count; } al_span_i32;\ntypedef struct { uint64_t *ptr; size_t count; } al_span_u64;\ntypedef struct { int64_t *ptr; size_t count; } al_span_i64;\ntypedef struct { size_t *ptr; size_t count; } al_span_usize;\ntypedef struct { ptrdiff_t *ptr; size_t count; } al_span_isize;\ntypedef struct { float *ptr; size_t count; } al_span_f32;\ntypedef struct { double *ptr; size_t count; } al_span_f64;\ntypedef struct { bool *ptr; size_t count; } al_span_bool;\n#endif /* AL_BINDGEN_SPANS_H */\n\n#ifdef __cplusplus\nextern \"C\" {\n#endif\n\n", &out, &pos)
        let _nt: u32 = BindgenLex.emitCTypeDecls(src, &out, &pos)
        let n: u32 = BindgenEmit.scanAndEmitDecls(src, mode: 0, &out, &pos)
        BindgenEmit.pushBytes(b"\n#ifdef __cplusplus\n}\n#endif\n#endif /* AL_BINDGEN_", &out, &pos)
        BindgenEmit.pushSlice(modGuard, lo: 0, hi: mgPos[0], &out, &pos)
        BindgenEmit.pushBytes(b"_H */\n", &out, &pos)
        n
    }
    /// Emits a complete Python 3 `ctypes` wrapper module for exported functions in `src`; returns bound count.
    pub static fun emitPythonCtypes(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        BindgenEmit.pushBytes(b"# Auto-generated by al bindgen --python\nimport ctypes\n\nclass AlSpan_u8(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_uint8)), (\"count\", ctypes.c_size_t)]\n\nclass AlSpan_u32(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_uint32)), (\"count\", ctypes.c_size_t)]\n\nclass AlSpan_u64(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_uint64)), (\"count\", ctypes.c_size_t)]\n\nclass AlSpan_f32(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_float)), (\"count\", ctypes.c_size_t)]\n\nclass AlSpan_f64(ctypes.Structure):\n    _fields_ = [(\"ptr\", ctypes.POINTER(ctypes.c_double)), (\"count\", ctypes.c_size_t)]\n\ndef load(lib_path: str) -> ctypes.CDLL:\n    lib = ctypes.CDLL(lib_path)\n", &out, &pos)
        let n: u32 = BindgenEmit.scanAndEmitDecls(src, mode: 1, &out, &pos)
        BindgenEmit.pushBytes(b"    return lib\n", &out, &pos)
        n
    }
    /// Emits a CMake 3.20+ snippet (`mode`: `0` = `--cmake=shared`, `1` = `--cmake=static`, `2` = `--cmake=thinlto`).
    pub static fun emitCMakeMode(_ src: Span<u8>, mode: u32, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        var modGuard = Span<u8>(stack: 160)
        var mgPos = Span<usize>(stack: 1)
        BindgenLex.emitModuleGuardIdent(src, &modGuard, &mgPos)
        for i in 0..mgPos[0] { if modGuard[i] >= 'A' && modGuard[i] <= 'Z' { modGuard[i] = modGuard[i] +% 32 } }
        BindgenEmit.pushBytes(b"# Auto-generated by al bindgen --cmake\ncmake_minimum_required(VERSION 3.20)\nfind_program(AL_COMPILER NAMES al REQUIRED)\nset(AL_MOD_NAME \"", &out, &pos)
        BindgenEmit.pushSlice(modGuard, lo: 0, hi: mgPos[0], &out, &pos)
        BindgenEmit.pushBytes(b"\")\nif(NOT DEFINED AL_SOURCE_FILE)\n    set(AL_SOURCE_FILE \"${CMAKE_CURRENT_LIST_DIR}/${AL_MOD_NAME}.al\")\nendif()\nset(AL_HEADER \"${CMAKE_CURRENT_BINARY_DIR}/${AL_MOD_NAME}.h\")\n", &out, &pos)
        if mode == 2 {
            BindgenEmit.pushBytes(b"set(AL_BC_FILE \"${CMAKE_CURRENT_BINARY_DIR}/${AL_MOD_NAME}.bc\")\nadd_custom_command(\n    OUTPUT \"${AL_BC_FILE}\" \"${AL_HEADER}\"\n    COMMAND \"${AL_COMPILER}\" build --emit=obj --emit-bc --auto -O3 \"${AL_SOURCE_FILE}\" -o \"${AL_BC_FILE}\"\n    COMMAND \"${AL_COMPILER}\" ffi bindgen --c-header \"${AL_SOURCE_FILE}\" -o \"${AL_HEADER}\"\n    DEPENDS \"${AL_SOURCE_FILE}\"\n    COMMENT \"Building al ThinLTO bitcode ${AL_MOD_NAME}.bc + C11 header\"\n)\nadd_custom_target(al_${AL_MOD_NAME}_build DEPENDS \"${AL_BC_FILE}\" \"${AL_HEADER}\")\nadd_library(al::${AL_MOD_NAME} INTERFACE IMPORTED GLOBAL)\nadd_dependencies(al::${AL_MOD_NAME} al_${AL_MOD_NAME}_build)\nset_target_properties(al::${AL_MOD_NAME} PROPERTIES\n    INTERFACE_INCLUDE_DIRECTORIES \"${CMAKE_CURRENT_BINARY_DIR}\"\n    INTERFACE_COMPILE_OPTIONS \"-flto=thin\"\n    INTERFACE_LINK_OPTIONS \"-flto=thin\"\n    INTERFACE_LINK_LIBRARIES \"${AL_BC_FILE}\"\n)\n", &out, &pos)
        } else if mode == 1 {
            BindgenEmit.pushBytes(b"set(AL_OBJ_FILE \"${CMAKE_CURRENT_BINARY_DIR}/${AL_MOD_NAME}.o\")\nset(AL_STATIC_LIB \"${CMAKE_CURRENT_BINARY_DIR}/lib${AL_MOD_NAME}.a\")\nadd_custom_command(\n    OUTPUT \"${AL_STATIC_LIB}\" \"${AL_HEADER}\"\n    COMMAND \"${AL_COMPILER}\" build --emit=obj --auto -O2 \"${AL_SOURCE_FILE}\" -o \"${AL_OBJ_FILE}\"\n    COMMAND \"${CMAKE_AR}\" rcs \"${AL_STATIC_LIB}\" \"${AL_OBJ_FILE}\"\n    COMMAND \"${AL_COMPILER}\" ffi bindgen --c-header \"${AL_SOURCE_FILE}\" -o \"${AL_HEADER}\"\n    DEPENDS \"${AL_SOURCE_FILE}\"\n    COMMENT \"Building al static archive lib${AL_MOD_NAME}.a + C11 header\"\n)\nadd_custom_target(al_${AL_MOD_NAME}_build DEPENDS \"${AL_STATIC_LIB}\" \"${AL_HEADER}\")\nadd_library(al::${AL_MOD_NAME} STATIC IMPORTED GLOBAL)\nadd_dependencies(al::${AL_MOD_NAME} al_${AL_MOD_NAME}_build)\nset_target_properties(al::${AL_MOD_NAME} PROPERTIES\n    IMPORTED_LOCATION \"${AL_STATIC_LIB}\"\n    INTERFACE_INCLUDE_DIRECTORIES \"${CMAKE_CURRENT_BINARY_DIR}\"\n)\n", &out, &pos)
        } else {
            BindgenEmit.pushBytes(b"set(AL_SHARED_LIB \"${CMAKE_CURRENT_BINARY_DIR}/lib${AL_MOD_NAME}${CMAKE_SHARED_LIBRARY_SUFFIX}\")\nadd_custom_command(\n    OUTPUT \"${AL_SHARED_LIB}\" \"${AL_HEADER}\"\n    COMMAND \"${AL_COMPILER}\" build --auto --shared -O2 --emit-header \"${AL_HEADER}\" \"${AL_SOURCE_FILE}\" -o \"${AL_SHARED_LIB}\"\n    DEPENDS \"${AL_SOURCE_FILE}\"\n    COMMENT \"Building al module ${AL_MOD_NAME} + C11 header\"\n)\nadd_custom_target(al_${AL_MOD_NAME}_build DEPENDS \"${AL_SHARED_LIB}\" \"${AL_HEADER}\")\nadd_library(al::${AL_MOD_NAME} SHARED IMPORTED GLOBAL)\nadd_dependencies(al::${AL_MOD_NAME} al_${AL_MOD_NAME}_build)\nset_target_properties(al::${AL_MOD_NAME} PROPERTIES\n    IMPORTED_LOCATION \"${AL_SHARED_LIB}\"\n    INTERFACE_INCLUDE_DIRECTORIES \"${CMAKE_CURRENT_BINARY_DIR}\"\n)\n", &out, &pos)
        }
        BindgenEmit.scanAndEmitDecls(src, mode: 4, &out, &pos)
    }

    /// Emits default shared CMake 3.20+ integration snippet (`--cmake` / `--cmake=shared`); returns exported count.
    pub static fun emitCMakeSnippet(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 { BindgenEmit.emitCMakeMode(src, mode: 0, &out, &pos) }
    /// Emits the shared, deduplicated `AlRuntime.swift` (`AlSecretBytes` zeroizing container) once per Swift target.
    pub static fun emitSwiftRuntime(out: inout Span<u8>, pos: inout Span<usize>) {
        BindgenEmit.pushBytes(b"// Auto-generated shared AlRuntime.swift (emit once per Swift target — AL-SEC-37)\nimport Foundation\n#if canImport(Darwin)\nimport Darwin\n#endif\n\n/// Zeroizing secret byte container (`memset_s` on Darwin, volatile byte wipe fallback elsewhere).\npublic final class AlSecretBytes: @unchecked Sendable {\n    private let storage: UnsafeMutableBufferPointer<UInt8>\n    public var count: Int { storage.count }\n    public init(count: Int) {\n        precondition(count >= 0, \"al FFI: negative secret buffer count\")\n        let ptr = count > 0 ? UnsafeMutablePointer<UInt8>.allocate(capacity: count) : nil\n        if let p = ptr { p.initialize(repeating: 0, count: count) }\n        self.storage = UnsafeMutableBufferPointer(start: ptr, count: count)\n    }\n    public init(copying bytes: UnsafeBufferPointer<UInt8>) {\n        let n = bytes.count\n        let ptr = n > 0 ? UnsafeMutablePointer<UInt8>.allocate(capacity: n) : nil\n        if let p = ptr, let src = bytes.baseAddress { p.initialize(from: src, count: n) }\n        self.storage = UnsafeMutableBufferPointer(start: ptr, count: n)\n    }\n    public func withUnsafeBufferPointer<R>(_ body: (UnsafeBufferPointer<UInt8>) throws -> R) rethrows -> R { try body(UnsafeBufferPointer(storage)) }\n    public func withUnsafeMutableBufferPointer<R>(_ body: (UnsafeMutableBufferPointer<UInt8>) throws -> R) rethrows -> R { try body(storage) }\n    deinit {\n        if let p = storage.baseAddress, storage.count > 0 {\n            #if canImport(Darwin)\n            _ = memset_s(p, storage.count, 0, storage.count)\n            #else\n            for i in 0..<storage.count { p.advanced(by: i).pointee = 0 }\n            #endif\n            p.deallocate()\n        }\n    }\n}\n", &out, &pos)
    }
    /// Emits a Proof-Carrying Swift 6 bridge (`~Copyable` for `linear struct`, deduplicated `AlSecretBytes` when `includeRuntime == false`).
    pub static fun emitSwiftBridgeWithOptions(_ src: Span<u8>, includeRuntime: bool, out: inout Span<u8>, pos: inout Span<usize>) -> u32 {
        var modGuard = Span<u8>(stack: 160)
        var mgPos = Span<usize>(stack: 1)
        BindgenLex.emitModuleGuardIdent(src, &modGuard, &mgPos)
        BindgenEmit.pushBytes(b"// Auto-generated by al bindgen --swift (AL-SEC-37 proof-carrying Swift 6 shim)\n// Import the paired C11 header via a bridging header or modulemap.\nimport Foundation\n", &out, &pos)
        if includeRuntime { BindgenEmit.pushBytes(b"#if !AL_SHARED_RUNTIME\n", &out, &pos)
            BindgenEmit.emitSwiftRuntime(&out, &pos)
            BindgenEmit.pushBytes(b"#endif // !AL_SHARED_RUNTIME\n\n", &out, &pos) }
        else { BindgenEmit.pushBytes(b"// Shared `AlSecretBytes` provided by AlRuntime.swift.\n\n", &out, &pos) }
        let _na: u32 = BindgenLex.emitSwiftLinearDecl(src, aliasesOnly: true, &out, &pos)
        BindgenEmit.pushBytes(b"public enum AlBridge_", &out, &pos)
        BindgenEmit.pushSlice(modGuard, lo: 0, hi: mgPos[0], &out, &pos)
        BindgenEmit.pushBytes(b" {\n", &out, &pos)
        let _nl: u32 = BindgenLex.emitSwiftLinearWrappers(src, &out, &pos)
        let n: u32 = BindgenEmit.scanAndEmitDecls(src, mode: 2, &out, &pos)
        BindgenEmit.pushBytes(b"}\n", &out, &pos)
        n
    }
    /// Emits a standalone Proof-Carrying Swift 6 bridge (with `#if !AL_SHARED_RUNTIME`-guarded `AlSecretBytes`); returns bound count.
    pub static fun emitSwiftBridge(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 { BindgenEmit.emitSwiftBridgeWithOptions(src, includeRuntime: true, &out, &pos) }
    pub static fun emitWitPackage(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 { WitComponentEmit.emitWitPackage(src, &out, &pos) }
    pub static fun emitJsGlue(_ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) -> u32 { WitComponentEmit.emitJsGlue(src, &out, &pos) }
}
test "BindgenEmit emits C11 headers, Python ctypes, CMake target, and AL-SEC-37 Swift 6 proof-carrying bridges" {
    let srcA: Span<u8> = b"proven mod generals.audio\n@export(\"al_dot_f32\")\npub fun dotF32(_ a: Span<f32>, _ b: Span<f32>) -> f32 { 0.0 }\n@export(\"al_scale_f32\")\npub fun scaleF32(_ src: Span<f32>, _ dst: inout Span<f32>, scale: f32) -> usize { 0 }\n"
    let srcB: Span<u8> = b"mod generals.physics\n@export(\"al_pack\")\npub fun pack(_ v: u32, _ out: inout OutputRawSpan) -> bool { true }\n"
    var hA = Span<u8>(stack: 4096)
    var pA = Span<usize>(stack: 1)
    let nA: u32 = BindgenEmit.emitCHeader(srcA, &hA, &pA)
    var hB = Span<u8>(stack: 4096)
    var pB = Span<usize>(stack: 1)
    expect(nA == 2 && BindgenEmit.emitCHeader(srcB, &hB, &pB) == 1 && BindgenLex.containsBytes(hA, len: pA[0], b"#pragma once") && BindgenLex.containsBytes(hA, len: pA[0], b"AL_BINDGEN_GENERALS_AUDIO_H"))
    expect(BindgenLex.containsBytes(hB, len: pB[0], b"AL_BINDGEN_GENERALS_PHYSICS_H") && BindgenLex.containsBytes(hA, len: pA[0], b"AL_BINDGEN_SPANS_H") && BindgenLex.containsBytes(hA, len: pA[0], b"const float * AL_COUNTED_BY(a_len) a, size_t a_len"))
    expect(BindgenLex.containsBytes(hA, len: pA[0], b"float * AL_COUNTED_BY(dst_cap) dst, size_t dst_cap, size_t *dst_out_len") && BindgenLex.containsBytes(hB, len: pB[0], b"uint8_t * AL_COUNTED_BY(out_cap) out, size_t out_cap, size_t *out_out_len"))
    var pyOut = Span<u8>(stack: 4096)
    var pyPos = Span<usize>(stack: 1)
    expect(BindgenEmit.emitPythonCtypes(srcA, &pyOut, &pyPos) == 2 && pyPos[0] > 300)
    var cmOut = Span<u8>(stack: 4096)
    var cmPos = Span<usize>(stack: 1)
    expect(BindgenEmit.emitCMakeSnippet(srcA, &cmOut, &cmPos) == 2 && BindgenLex.containsBytes(cmOut, len: cmPos[0], b"add_library(al::${AL_MOD_NAME} SHARED IMPORTED GLOBAL)"))
    var swOut = Span<u8>(stack: 8192)
    var swPos = Span<usize>(stack: 1)
    expect(BindgenEmit.emitSwiftBridge(srcA, &swOut, &swPos) == 2 && BindgenLex.containsBytes(swOut, len: swPos[0], b"UnsafeBufferPointer<Float>") && BindgenLex.containsBytes(swOut, len: swPos[0], b"AlSecretBytes") && BindgenLex.containsBytes(swOut, len: swPos[0], b"memset_s") && BindgenLex.containsBytes(swOut, len: swPos[0], b"precondition(dstOutLen <= dst.count"))
}
