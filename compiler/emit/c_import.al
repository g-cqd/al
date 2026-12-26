/// Zero-libclang 2-Pass C11 Header Importer (`al import-c`, `proven mod`).
///
/// Pass 1 strips C comments, preprocessor directives, `extern "C" { ... }` wrappers, and Clang
/// bounds/nullability attributes (`AL_COUNTED_BY(...)`, `__attribute__(...)`, `_Nullable`, etc.),
/// collecting POD `struct` definitions and `typedef` aliases. Pass 2 lowers C11 function
/// prototypes into valid `pub extern "C" { fun ... }` `al` bindings.
proven mod compiler.emit.c_import

use compiler.emit.bindgen_lex
use compiler.emit.synth_core

/// Stateless 2-pass C11 header -> `al` `extern "C"` binding generator.
pub struct CImport {
    private static fun pushB(_ b: u8, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushByte(b, &out, &pos) }
    private static fun pushS(_ s: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushBytes(s, &out, &pos) }
    private static fun pushSl(_ s: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) { SynthCore.pushSlice(s, lo: lo, hi: hi, &out, &pos) }
    private static fun eqW(_ s: Span<u8>, lo: usize, hi: usize, _ p: Span<u8>) -> bool { SynthCore.eqWord(s, lo: lo, hi: hi, p) }

    /// Returns `true` iff `s[lo..hi)` equals any `|`-delimited word inside `packed` (e.g. `b"|const|static|"`).
    private static fun wordInPacked(_ s: Span<u8>, lo: usize, hi: usize, _ packed: Span<u8>) -> bool {
        if hi <= lo || hi > s.count { return false }
        let wLen: usize = hi -% lo
        var i: usize = 0
        while i < packed.count limit 512 {
            let bar: usize = SynthCore.findByte(packed, from: i, hi: packed.count, ch: '|')
            if bar -% i == wLen && SynthCore.matchAt(s, at: lo, hi: hi, packed[i..bar]) { return true }
            i = bar < packed.count ? (bar +% 1) : packed.count
        }
        false
    }

    private static fun skipPreprocLine(_ s: Span<u8>, at i0: usize) -> usize {
        var i: usize = i0
        while i < s.count limit 65_536 {
            if s[i] == '\\' && i +% 1 < s.count && s[i +% 1] == '\n' {
                i +%= 2
                continue
            }
            if s[i] == '\n' { return i +% 1 }
            i +%= 1
        }
        s.count
    }

    private static fun skipParenAttr(_ s: Span<u8>, at i0: usize) -> usize {
        let lp: usize = SynthCore.skipWs(s, pos0: i0, hi: s.count)
        if lp >= s.count || s[lp] != '(' { return i0 }
        let rp: usize = SynthCore.findMatchingDelim(s, openIdx: lp, hi: s.count, openCh: '(', closeCh: ')')
        rp < s.count ? (rp +% 1) : s.count
    }

    private static fun matchExternCBrace(_ s: Span<u8>, at i: usize) -> usize {
        if !SynthCore.matchAt(s, at: i, hi: s.count, b"extern") || (i +% 6 < s.count && BindgenLex.isIdentByte(s[i +% 6])) { return 0 }
        let p1: usize = SynthCore.skipWs(s, pos0: i +% 6, hi: s.count)
        if !SynthCore.matchAt(s, at: p1, hi: s.count, b"\"C\"") { return 0 }
        let p2: usize = SynthCore.skipWs(s, pos0: p1 +% 3, hi: s.count)
        (p2 < s.count && s[p2] == '{') ? (p2 +% 1) : 0
    }

    private static fun cleanWordOrBrace(_ src: Span<u8>, at i: usize, st: inout Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let b: u8 = src[i]
        if st[0] == 0 {
            let exEnd: usize = CImport.matchExternCBrace(src, at: i)
            if exEnd > 0 {
                st[1] = 1
                return exEnd
            }
            if b == '}' && st[1] != 0 {
                st[1] = 0
                return i +% 1
            }
        }
        if BindgenLex.isIdentByte(b) {
            let wEnd: usize = SynthCore.scanIdentEnd(src, pos0: i, hi: src.count)
            if CImport.wordInPacked(src, lo: i, hi: wEnd, b"AL_COUNTED_BY|__counted_by|__attribute__|__declspec|_Alignas|__asm__") {
                return CImport.skipParenAttr(src, at: wEnd)
            }
            CImport.pushSl(src, lo: i, hi: wEnd, &out, &pos)
            return wEnd
        }
        if b == '{' { st[0] +%= 1 } else if b == '}' && st[0] > 0 { st[0] -%= 1 }
        CImport.pushB(b, &out, &pos)
        i +% 1
    }

    private static fun cleanStep(_ src: Span<u8>, at i: usize, st: inout Span<u32>, out: inout Span<u8>, pos: inout Span<usize>) -> usize {
        let sk: usize = BindgenLex.skipComment(src, at: i)
        if sk > i {
            CImport.pushB(' ', &out, &pos)
            return sk +% 1
        }
        let b: u8 = src[i]
        if st[2] != 0 && b == '#' { return CImport.skipPreprocLine(src, at: i) }
        if b == '\n' {
            st[2] = 1
            CImport.pushB(' ', &out, &pos)
            return i +% 1
        }
        if b != ' ' && b != '\t' && b != '\r' { st[2] = 0 }
        CImport.cleanWordOrBrace(src, at: i, &st, &out, &pos)
    }

    private static fun preprocess(_ src: Span<u8>, out: inout Span<u8>) -> usize {
        var pos = Span<usize>(stack: 1)
        var st = Span<u32>(stack: 3)
        st[2] = 1
        var i: usize = 0
        while i < src.count limit 524_288 {
            let nextI: usize = CImport.cleanStep(src, at: i, &st, &out, &pos)
            i = nextI > i ? nextI : (i +% 1)
        }
        pos[0]
    }

    private static fun cScalarWordCode(_ s: Span<u8>, lo: usize, hi: usize) -> u32 {
        let tbl: Span<u8> = b"uint8_t|int8_t|uint16_t|int16_t|uint32_t|int32_t|uint64_t|int64_t|size_t|ptrdiff_t|float|double|bool|Str|void|char|short|int|long|uintptr_t|intptr_t|ssize_t|_Bool"
        let aliasMap: Span<u8> = b"2468788="
        if hi <= lo || hi > s.count { return 0 }
        let wLen: usize = hi -% lo
        var i: usize = 0
        var idx: u32 = 1
        while i < tbl.count limit 32 {
            let bar: usize = SynthCore.findByte(tbl, from: i, hi: tbl.count, ch: '|')
            if bar -% i == wLen && SynthCore.matchAt(s, at: lo, hi: hi, tbl[i..bar]) {
                if idx <= 15 { return idx }
                let ch: u8 = aliasMap[(idx -% 16) as usize]
                return (ch -% 48) as u32
            }
            i = bar < tbl.count ? (bar +% 1) : tbl.count
            idx +%= 1
        }
        0
    }

    private static fun isCQualifier(_ s: Span<u8>, lo: usize, hi: usize) -> bool { CImport.wordInPacked(s, lo: lo, hi: hi, b"const|volatile|restrict|__restrict|extern|static|inline|struct|enum|_Nullable|_Nonnull|signed") }

    private static fun isAlReserved(_ s: Span<u8>, lo: usize, hi: usize) -> bool { CImport.wordInPacked(s, lo: lo, hi: hi, b"in|let|var|fun|mod|use|type|struct|enum|match|for|if|else|return|as|self|unsafe|pub|private|inout|switch|case|default|guard") }

    private static fun emitAlScalar(_ code: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        let tbl: Span<u8> = b"u8|i8|u16|i16|u32|i32|u64|i64|usize|isize|f32|f64|bool|Str"
        if code == 0 || code > 14 {
            CImport.pushS(b"*u8", &out, &pos)
            return
        }
        var i: usize = 0
        var idx: u32 = 1
        while i < tbl.count limit 20 {
            let bar: usize = SynthCore.findByte(tbl, from: i, hi: tbl.count, ch: '|')
            if idx == code {
                CImport.pushSl(tbl, lo: i, hi: bar, &out, &pos)
                return
            }
            i = bar < tbl.count ? (bar +% 1) : tbl.count
            idx +%= 1
        }
    }

    private static fun lookupTypedef(_ clean: Span<u8>, lo: usize, hi: usize, _ tdMeta: Span<usize>, tdCount: usize) -> usize {
        for k in 0..tdCount {
            let b: usize = k *% 4
            if SynthCore.sliceEq(clean, aLo: lo, aHi: hi, bLo: tdMeta[b], bHi: tdMeta[b +% 1]) { return k }
        }
        0xFFFF_FFFF
    }

    private static fun mergeScalarBase(sc: u32, res: inout Span<usize>) {
        let isSigned: bool = sc == 2 || sc == 4 || sc == 6 || sc == 8
        let eff: u32 = (res[3] != 0 && isSigned) ? (sc -% 1) : sc
        let keepPrev: bool = res[0] != 0 && sc == 6 && res[0] != 5
        if !keepPrev { res[0] = eff as usize }
    }

    private static fun applyCTypeWord(
        _ clean: Span<u8>, wLo: usize, wHi: usize, _ tdMeta: Span<usize>, tdCount: usize, res: inout Span<usize>
    ) {
        if CImport.eqW(clean, lo: wLo, hi: wHi, b"const") {
            if res[1] == 0 { res[2] = 1 }
            return
        }
        if CImport.eqW(clean, lo: wLo, hi: wHi, b"unsigned") {
            res[3] = 1
            if res[0] == 0 { res[0] = 5 }
            return
        }
        if CImport.isCQualifier(clean, lo: wLo, hi: wHi) { return }
        if CImport.eqW(clean, lo: wLo, hi: wHi, b"char") { res[4] = 1 }
        let sc: u32 = CImport.cScalarWordCode(clean, lo: wLo, hi: wHi)
        if sc != 0 {
            CImport.mergeScalarBase(sc: sc, &res)
            return
        }
        let tdIdx: usize = CImport.lookupTypedef(clean, lo: wLo, hi: wHi, tdMeta, tdCount: tdCount)
        if tdIdx != 0xFFFF_FFFF {
            res[0] = tdMeta[tdIdx *% 4 +% 2]
            res[1] +%= tdMeta[tdIdx *% 4 +% 3]
            if res[0] == 100 { res[5] = tdIdx +% 1 }
        }
    }

    private static fun parseCType(
        _ clean: Span<u8>, lo: usize, hi: usize, _ tdMeta: Span<usize>, tdCount: usize, res: inout Span<usize>
    ) {
        for z in 0..6 { res[z] = 0 }
        var i: usize = lo
        while i < hi limit 256 {
            let b: u8 = clean[i]
            if b == '*' {
                res[1] +%= 1
                i +%= 1
            } else if b == '[' {
                res[1] +%= 1
                let rb: usize = SynthCore.findByte(clean, from: i +% 1, hi: hi, ch: ']')
                i = rb < hi ? (rb +% 1) : hi
            } else if BindgenLex.isIdentByte(b) {
                let wEnd: usize = SynthCore.scanIdentEnd(clean, pos0: i, hi: hi)
                CImport.applyCTypeWord(clean, wLo: i, wHi: wEnd, tdMeta, tdCount: tdCount, &res)
                i = wEnd
            } else {
                i +%= 1
            }
        }
    }

    private static fun emitPtrAlType(_ res: Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) {
        let base = res[0] as u32
        if res[1] == 1 && res[4] != 0 && res[2] != 0 {
            CImport.pushS(b"Str", &out, &pos)
            return
        }
        if res[1] == 1 && base >= 1 && base <= 13 && res[4] == 0 {
            CImport.pushB('*', &out, &pos)
            CImport.emitAlScalar(base, &out, &pos)
            return
        }
        CImport.pushS(b"*u8", &out, &pos)
    }

    private static fun emitMappedAlType(
        _ clean: Span<u8>, _ tdMeta: Span<usize>, _ res: Span<usize>, isReturn: bool,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> bool {
        if res[1] > 0 {
            CImport.emitPtrAlType(res, &out, &pos)
            return true
        }
        let base = res[0] as u32
        if base == 15 || base == 0 {
            if isReturn { return false }
            CImport.pushS(b"*u8", &out, &pos)
            return true
        }
        if base == 100 && res[5] > 0 {
            let ti: usize = (res[5] -% 1) *% 4
            CImport.pushSl(clean, lo: tdMeta[ti], hi: tdMeta[ti +% 1], &out, &pos)
            return true
        }
        CImport.emitAlScalar(base, &out, &pos)
        true
    }

    private static fun isTypeWord(_ clean: Span<u8>, lo: usize, hi: usize, _ tdMeta: Span<usize>, tdCount: usize) -> bool {
        CImport.cScalarWordCode(clean, lo: lo, hi: hi) != 0 || CImport.isCQualifier(clean, lo: lo, hi: hi)
            || CImport.eqW(clean, lo: lo, hi: hi, b"unsigned")
            || CImport.lookupTypedef(clean, lo: lo, hi: hi, tdMeta, tdCount: tdCount) != 0xFFFF_FFFF
    }

    private static fun splitNameAndType(
        _ clean: Span<u8>, lo0: usize, hi0: usize, _ tdMeta: Span<usize>, tdCount: usize, outSp: inout Span<usize>
    ) {
        let lo: usize = SynthCore.skipWs(clean, pos0: lo0, hi: hi0)
        var hi: usize = SynthCore.trimEndAllWs(clean, lo: lo, hi0: hi0)
        var arr: usize = 0
        if hi > lo && clean[hi -% 1] == ']' {
            let lb: usize = SynthCore.findByte(clean, from: lo, hi: hi, ch: '[')
            if lb < hi {
                hi = SynthCore.trimEndAllWs(clean, lo: lo, hi0: lb)
                arr = 1
            }
        }
        var nLo: usize = hi
        while nLo > lo && BindgenLex.isIdentByte(clean[nLo -% 1]) limit 128 { nLo -%= 1 }
        let isName: bool = nLo < hi && nLo > lo && !CImport.isTypeWord(clean, lo: nLo, hi: hi, tdMeta, tdCount: tdCount)
        outSp[0] = lo
        outSp[1] = isName ? nLo : hi
        outSp[2] = isName ? nLo : 0
        outSp[3] = isName ? hi : 0
        outSp[4] = arr
    }

    private static fun emitDeclName(_ clean: Span<u8>, nLo: usize, nHi: usize, _ fallback: Span<u8>, idx: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        if nHi > nLo {
            CImport.pushSl(clean, lo: nLo, hi: nHi, &out, &pos)
            if CImport.isAlReserved(clean, lo: nLo, hi: nHi) { CImport.pushB('_', &out, &pos) }
        } else {
            CImport.pushS(fallback, &out, &pos)
            SynthCore.pushUsize(idx, &out, &pos)
        }
    }

    private static fun emitOneCParam(_ clean: Span<u8>, lo: usize, hi: usize, pIdx: usize, _ tdMeta: Span<usize>, tdCount: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var sp = Span<usize>(stack: 5)
        CImport.splitNameAndType(clean, lo0: lo, hi0: hi, tdMeta, tdCount: tdCount, &sp)
        var tyRes = Span<usize>(stack: 6)
        CImport.parseCType(clean, lo: sp[0], hi: sp[1], tdMeta, tdCount: tdCount, &tyRes)
        if sp[4] != 0 { tyRes[1] +%= 1 }
        CImport.pushS(b"_ ", &out, &pos)
        CImport.emitDeclName(clean, nLo: sp[2], nHi: sp[3], b"arg", idx: pIdx, &out, &pos)
        CImport.pushS(b": ", &out, &pos)
        let _ok: bool = CImport.emitMappedAlType(clean, tdMeta, tyRes, isReturn: false, &out, &pos)
    }

    private static fun emitStructFields(_ clean: Span<u8>, bodyLo: usize, bodyHi: usize, _ tdMeta: Span<usize>, tdCount: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = bodyLo
        var fIdx: usize = 0
        while i < bodyHi limit 64 {
            let semi: usize = SynthCore.findByte(clean, from: i, hi: bodyHi, ch: ';')
            if semi >= bodyHi { break }
            let fLo: usize = SynthCore.skipWs(clean, pos0: i, hi: semi)
            let fHi: usize = SynthCore.trimEndAllWs(clean, lo: fLo, hi0: semi)
            if fHi > fLo {
                var sp = Span<usize>(stack: 5)
                CImport.splitNameAndType(clean, lo0: fLo, hi0: fHi, tdMeta, tdCount: tdCount, &sp)
                var tyRes = Span<usize>(stack: 6)
                CImport.parseCType(clean, lo: sp[0], hi: sp[1], tdMeta, tdCount: tdCount, &tyRes)
                CImport.pushS(b"    pub var ", &out, &pos)
                CImport.emitDeclName(clean, nLo: sp[2], nHi: sp[3], b"field", idx: fIdx, &out, &pos)
                CImport.pushS(b": ", &out, &pos)
                let _ok: bool = CImport.emitMappedAlType(clean, tdMeta, tyRes, isReturn: false, &out, &pos)
                CImport.pushB('\n', &out, &pos)
                fIdx +%= 1
            }
            i = semi +% 1
        }
    }

    private static fun pushTdMeta(tdMeta: inout Span<usize>, tdBox: inout Span<usize>, nLo: usize, nHi: usize, base: usize, ptrs: usize) {
        let b: usize = tdBox[0] *% 4
        tdMeta[b] = nLo
        tdMeta[b +% 1] = nHi
        tdMeta[b +% 2] = base
        tdMeta[b +% 3] = ptrs
        tdBox[0] +%= 1
    }

    private static fun recordStructTypedef(_ clean: Span<u8>, lo: usize, hi: usize, tdMeta: inout Span<usize>, tdBox: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) {
        let lb: usize = SynthCore.findByte(clean, from: lo, hi: hi, ch: '{')
        let rb: usize = lb < hi ? SynthCore.findMatchingDelim(clean, openIdx: lb, hi: hi, openCh: '{', closeCh: '}') : hi
        if rb >= hi || tdBox[0] >= 64 { return }
        let nLo: usize = SynthCore.skipWs(clean, pos0: rb +% 1, hi: hi)
        let nHi: usize = SynthCore.scanIdentEnd(clean, pos0: nLo, hi: hi)
        if !BindgenLex.isValidCSym(clean, lo: nLo, hi: nHi) { return }
        let prevCnt: usize = tdBox[0]
        CImport.pushTdMeta(&tdMeta, &tdBox, nLo: nLo, nHi: nHi, base: 100, ptrs: 0)
        CImport.pushS(b"pub struct ", &out, &pos)
        CImport.pushSl(clean, lo: nLo, hi: nHi, &out, &pos)
        CImport.pushS(b" {\n", &out, &pos)
        CImport.emitStructFields(clean, bodyLo: lb +% 1, bodyHi: rb, tdMeta, tdCount: prevCnt, &out, &pos)
        CImport.pushS(b"}\n\n", &out, &pos)
    }

    private static fun recordSimpleTypedef(_ clean: Span<u8>, lo: usize, hi: usize, tdMeta: inout Span<usize>, tdBox: inout Span<usize>, out: inout Span<u8>, pos: inout Span<usize>) {
        if tdBox[0] >= 64 { return }
        var sp = Span<usize>(stack: 5)
        CImport.splitNameAndType(clean, lo0: lo +% 7, hi0: hi, tdMeta, tdCount: tdBox[0], &sp)
        if sp[3] <= sp[2] || !BindgenLex.isValidCSym(clean, lo: sp[2], hi: sp[3]) { return }
        var tyRes = Span<usize>(stack: 6)
        CImport.parseCType(clean, lo: sp[0], hi: sp[1], tdMeta, tdCount: tdBox[0], &tyRes)
        CImport.pushTdMeta(&tdMeta, &tdBox, nLo: sp[2], nHi: sp[3], base: tyRes[0], ptrs: tyRes[1])
        if tyRes[0] >= 1 && tyRes[0] <= 14 && tyRes[1] <= 1 {
            CImport.pushS(b"pub typealias ", &out, &pos)
            CImport.pushSl(clean, lo: sp[2], hi: sp[3], &out, &pos)
            CImport.pushS(b" = ", &out, &pos)
            let _ok: bool = CImport.emitMappedAlType(clean, tdMeta, tyRes, isReturn: false, &out, &pos)
            CImport.pushB('\n', &out, &pos)
        }
    }

    private static fun findTopStmtEnd(_ clean: Span<u8>, from: usize, len: usize) -> usize {
        var i: usize = from
        var depth: u32 = 0
        while i < len limit 65_536 {
            let c: u8 = clean[i]
            if c == '{' { depth +%= 1 }
            else if c == '}' && depth > 0 { depth -%= 1 }
            else if c == ';' && depth == 0 { return i }
            i +%= 1
        }
        len
    }

    private static fun emitProtoParams(
        _ clean: Span<u8>, pLo: usize, pHi: usize, _ tdMeta: Span<usize>, tdCount: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if pHi <= pLo || CImport.eqW(clean, lo: pLo, hi: pHi, b"void") { return }
        var cur: usize = pLo
        var pIdx: usize = 0
        while cur < pHi limit 32 {
            let cm: usize = SynthCore.findByte(clean, from: cur, hi: pHi, ch: ',')
            if pIdx > 0 { CImport.pushS(b", ", &out, &pos) }
            CImport.emitOneCParam(clean, lo: cur, hi: cm, pIdx: pIdx, tdMeta, tdCount: tdCount, &out, &pos)
            pIdx +%= 1
            cur = cm < pHi ? (cm +% 1) : pHi
        }
    }

    private static fun emitOneProto(
        _ clean: Span<u8>, lo: usize, hi: usize, _ tdMeta: Span<usize>, tdCount: usize,
        out: inout Span<u8>, pos: inout Span<usize>
    ) -> bool {
        let lp: usize = SynthCore.findByte(clean, from: lo, hi: hi, ch: '(')
        let rp: usize = lp < hi ? SynthCore.findMatchingDelim(clean, openIdx: lp, hi: hi, openCh: '(', closeCh: ')') : hi
        if rp >= hi || SynthCore.findByte(clean, from: lo, hi: lp, ch: '{') < lp || BindgenLex.containsBytes(clean[lp..rp], len: rp -% lp, b"...") { return false }
        var fnHi: usize = SynthCore.trimEndAllWs(clean, lo: lo, hi0: lp)
        var fnLo: usize = fnHi
        while fnLo > lo && BindgenLex.isIdentByte(clean[fnLo -% 1]) limit 128 { fnLo -%= 1 }
        if !BindgenLex.isValidCSym(clean, lo: fnLo, hi: fnHi) { return false }
        var retRes = Span<usize>(stack: 6)
        CImport.parseCType(clean, lo: lo, hi: fnLo, tdMeta, tdCount: tdCount, &retRes)
        CImport.pushS(b"    fun ", &out, &pos)
        CImport.pushSl(clean, lo: fnLo, hi: fnHi, &out, &pos)
        CImport.pushB('(', &out, &pos)
        let pLo: usize = SynthCore.skipWs(clean, pos0: lp +% 1, hi: rp)
        CImport.emitProtoParams(clean, pLo: pLo, pHi: SynthCore.trimEndAllWs(clean, lo: pLo, hi0: rp), tdMeta, tdCount: tdCount, &out, &pos)
        CImport.pushB(')', &out, &pos)
        if retRes[1] > 0 || (retRes[0] != 0 && retRes[0] != 15) {
            CImport.pushS(b" -> ", &out, &pos)
            let _ok: bool = CImport.emitMappedAlType(clean, tdMeta, retRes, isReturn: true, &out, &pos)
        }
        CImport.pushB('\n', &out, &pos)
        true
    }

    /// 2-pass C11 header importer: writes valid `al` `mod` + POD structs/typealiases + `pub extern "C" { ... }`
    /// into `out` (updating `pos[0]`) and returns the count of imported C functions.
    pub static fun emitAlBindings(
        _ hdrSrc: Span<u8>, _ modName: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>
    ) -> u32 {
        var clean = Span<u8>(heap: 524_288)
        let cLen: usize = CImport.preprocess(hdrSrc, &clean)
        CImport.pushS(b"/// Auto-generated by `al import-c` (zero-libclang C11 header importer).\nmod ", &out, &pos)
        CImport.pushSl(modName, lo: 0, hi: modName.count, &out, &pos)
        CImport.pushS(b"\n\n", &out, &pos)
        var tdMeta = Span<usize>(stack: 256)
        var tdBox = Span<usize>(stack: 1)
        var i: usize = 0
        while i < cLen limit 4096 {
            let lo: usize = SynthCore.skipWs(clean, pos0: i, hi: cLen)
            if lo >= cLen { break }
            let semi: usize = CImport.findTopStmtEnd(clean, from: lo, len: cLen)
            if SynthCore.matchAt(clean, at: lo, hi: semi, b"typedef ") {
                if SynthCore.findByte(clean, from: lo, hi: semi, ch: '{') < semi {
                    CImport.recordStructTypedef(clean, lo: lo, hi: semi, &tdMeta, &tdBox, &out, &pos)
                } else { CImport.recordSimpleTypedef(clean, lo: lo, hi: semi, &tdMeta, &tdBox, &out, &pos) }
            }
            i = semi < cLen ? (semi +% 1) : cLen
        }
        CImport.pushS(b"pub extern \"C\" {\n", &out, &pos)
        var count: u32 = 0
        i = 0
        while i < cLen limit 4096 {
            let lo: usize = SynthCore.skipWs(clean, pos0: i, hi: cLen)
            if lo >= cLen { break }
            let semi: usize = CImport.findTopStmtEnd(clean, from: lo, len: cLen)
            let isDecl: bool = !SynthCore.matchAt(clean, at: lo, hi: semi, b"typedef ") && !SynthCore.matchAt(clean, at: lo, hi: semi, b"struct ")
            if isDecl && CImport.emitOneProto(clean, lo: lo, hi: semi, tdMeta, tdCount: tdBox[0], &out, &pos) { count +%= 1 }
            i = semi < cLen ? (semi +% 1) : cLen
        }
        CImport.pushS(b"}\n", &out, &pos)
        clean.deallocate()
        count
    }
}

test "CImport parses C11 headers with typedefs, structs, AL_COUNTED_BY, and extern C wrappers" {
    let hdr: Span<u8> = b"#pragma once\n#include <stdint.h>\n#ifdef __cplusplus\nextern \"C\" {\n#endif\ntypedef struct { uint8_t *ptr; size_t count; } al_span_u8;\ntypedef uint32_t AudioId;\nfloat al_dot(const float * AL_COUNTED_BY(n) a, size_t n, const float *b);\nsize_t al_scale(const float *src, float *dst, size_t cap, size_t *out_len);\nint strcmp(const char *a, const char *b);\nvoid reset_all(void);\n#ifdef __cplusplus\n}\n#endif\n"
    var out = Span<u8>(stack: 4096)
    var pos = Span<usize>(stack: 1)
    let n: u32 = CImport.emitAlBindings(hdr, b"demo.ffi", &out, &pos)
    expect(n == 4 && pos[0] > 100)
    expect(BindgenLex.containsBytes(out, len: pos[0], b"pub struct al_span_u8"))
    expect(BindgenLex.containsBytes(out, len: pos[0], b"pub typealias AudioId = u32"))
    expect(BindgenLex.containsBytes(out, len: pos[0], b"pub extern \"C\" {"))
    expect(BindgenLex.containsBytes(out, len: pos[0], b"fun al_dot(_ a: *f32, _ n: usize, _ b: *f32) -> f32"))
    expect(BindgenLex.containsBytes(out, len: pos[0], b"fun strcmp(_ a: Str, _ b: Str) -> i32"))
    expect(BindgenLex.containsBytes(out, len: pos[0], b"fun reset_all()\n"))
}
