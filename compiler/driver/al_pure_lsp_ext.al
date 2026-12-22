/// LSP 3.17 Extended Handlers (`al lsp 1.3`): cross-file `use` definition/hover, `completion`, `rename`, `codeLens`, `formatting`.
mod compiler.driver.al_pure_lsp_ext

use compiler.driver.al_pure_fs
use compiler.lint.formatter
use compiler.lint.style_linter

pub struct PureLspExt {
    pub static fun putBytes(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = PureFS.copyStr(s, &out, at: pos[0])
        if next > 0 { pos[0] = next -% 1 }
    }

    pub static fun putRangeJson(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = lo
        for i < hi && i < src.count && pos[0] +% 2 < out.count limit 65_536 {
            let b: u8 = src[i]
            if b == '"' || b == '\\' {
                out[pos[0]] = '\\'
                out[pos[0] +% 1] = b
                pos[0] = pos[0] +% 2
            } else if b == '\n' {
                out[pos[0]] = '\\'
                out[pos[0] +% 1] = 'n'
                pos[0] = pos[0] +% 2
            } else if b == '\t' {
                out[pos[0]] = '\\'
                out[pos[0] +% 1] = 't'
                pos[0] = pos[0] +% 2
            } else if b != '\r' {
                out[pos[0]] = b
                pos[0] = pos[0] +% 1
            }
            i = i +% 1
        }
    }

    pub static fun putU32(_ val: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var tmp = Span<u8>(stack: 12)
        var n: usize = 0
        var v: u32 = val
        if v == 0 {
            tmp[0] = '0'
            n = 1
        } else {
            for v > 0 && n < 12 limit 12 {
                tmp[n] = ('0' as u8) +% ((v % 10) as u8)
                v = v / 10
                n = n +% 1
            }
        }
        var k: usize = n
        for k > 0 && pos[0] < out.count limit 12 {
            k = k -% 1
            out[pos[0]] = tmp[k]
            pos[0] = pos[0] +% 1
        }
    }

    pub static fun sendJson(_ body: Span<u8>, len: usize) {
        var hdr = Span<u8>(stack: 48)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureLspExt.putBytes("Content-Length: ", &hdr, &pos)
        PureLspExt.putU32(len as u32, &hdr, &pos)
        PureLspExt.putBytes("\r\n\r\n", &hdr, &pos)
        let _wh: bool = PureFS.writeAll(1, hdr, byteCount: pos[0])
        let _wb: bool = PureFS.writeAll(1, body, byteCount: len)
    }

    private static fun isIdent(_ b: u8) -> bool {
        (b >= 'A' && b <= 'Z') || (b >= 'a' && b <= 'z') || (b >= '0' && b <= '9') || b == '_'
    }

    private static fun trimL(_ s: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && (s[i] == ' ' || s[i] == '\t') limit 256 { i = i +% 1 }
        i
    }

    private static fun lineEnd(_ s: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && s[i] != '\n' limit 4096 { i = i +% 1 }
        i
    }

    private static fun starts(_ s: Span<u8>, at lo: usize, to hi: usize, _ pat: Str, len: usize) -> bool {
        if lo +% len > hi || lo +% len > s.count { return false }
        for i in 0..len {
            if s[lo +% i] != unsafe { UnsafeRawBuffer.stringByte(pat, at: i as u64) } { return false }
        }
        true
    }

    private static fun spanEq(_ a: Span<u8>, lo1: usize, hi1: usize, _ b: Span<u8>, lo2: usize, hi2: usize) -> bool {
        if hi1 -% lo1 != hi2 -% lo2 { return false }
        let n: usize = hi1 -% lo1
        for i in 0..n {
            if a[lo1 +% i] != b[lo2 +% i] { return false }
        }
        true
    }

    private static fun hasPrefix(_ word: Span<u8>, wLo: usize, wHi: usize, _ pfx: Span<u8>, pLo: usize, pHi: usize) -> bool {
        let pn: usize = pHi -% pLo
        if pn == 0 { return true }
        if wHi -% wLo < pn { return false }
        for i in 0..pn {
            if word[wLo +% i] != pfx[pLo +% i] { return false }
        }
        true
    }

    private static fun parseDeclName(_ doc: Span<u8>, lo: usize, hi: usize, nameR: inout Span<usize>) -> u32 {
        var c: usize = lo
        if PureLspExt.starts(doc, at: c, to: hi, "pub ", len: 4) { c = c +% 4 }
        else if PureLspExt.starts(doc, at: c, to: hi, "private ", len: 8) { c = c +% 8 }
        if PureLspExt.starts(doc, at: c, to: hi, "static ", len: 7) { c = c +% 7 }
        if PureLspExt.starts(doc, at: c, to: hi, "mutating ", len: 9) { c = c +% 9 }
        var kind: u32 = 0
        if PureLspExt.starts(doc, at: c, to: hi, "struct ", len: 7) {
            c = c +% 7
            kind = 23
        } else if PureLspExt.starts(doc, at: c, to: hi, "enum ", len: 5) {
            c = c +% 5
            kind = 13
        } else if PureLspExt.starts(doc, at: c, to: hi, "protocol ", len: 9) {
            c = c +% 9
            kind = 8
        } else if PureLspExt.starts(doc, at: c, to: hi, "fun ", len: 4) {
            c = c +% 4
            kind = 3
        } else {
            return 0
        }
        c = PureLspExt.trimL(doc, from: c, to: hi)
        var e: usize = c
        for e < hi && PureLspExt.isIdent(doc[e]) limit 128 { e = e +% 1 }
        if e == c { return 0 }
        nameR[0] = c
        nameR[1] = e
        kind
    }

    /// Converts a `use <mod.path>` slice into a relative `.al` path (e.g. `al.std.io.path` -> `std/io/path.al`).
    pub static fun resolveUseRelPath(_ doc: Span<u8>, lo: usize, hi: usize, pathBuf: inout Span<u8>) -> usize {
        var i: usize = lo
        if PureLspExt.starts(doc, at: i, to: hi, "al.std.", len: 7) { i = i +% 3 }
        var p: usize = 0
        for i < hi && p +% 8 < pathBuf.count limit 256 {
            let b: u8 = doc[i]
            if b == ' ' || b == '\t' || b == '\r' || b == '/' { break }
            pathBuf[p] = b == '.' ? ('/' as u8) : b
            p = p +% 1
            i = i +% 1
        }
        if p == 0 { return 0 }
        pathBuf[p] = '.'
        pathBuf[p +% 1] = 'a'
        pathBuf[p +% 2] = 'l'
        pathBuf[p +% 3] = 0
        p +% 3
    }

    private static fun searchFileForDecl(
        _ fbuf: Span<u8>, fLen: usize, _ doc: Span<u8>, wLo: usize, wHi: usize,
        outMeta: inout Span<usize>
    ) -> bool {
        var cur: usize = 0
        var ln: usize = 0
        var pDocLo: usize = 0
        var pDocHi: usize = 0
        var nameR = Span<usize>(stack: 2)
        for cur < fLen limit 4096 {
            let eol: usize = PureLspExt.lineEnd(fbuf, from: cur, to: fLen)
            let lo: usize = PureLspExt.trimL(fbuf, from: cur, to: eol)
            if PureLspExt.starts(fbuf, at: lo, to: eol, "///", len: 3) {
                pDocLo = PureLspExt.trimL(fbuf, from: lo +% 3, to: eol)
                pDocHi = eol
            } else if PureLspExt.parseDeclName(fbuf, lo: lo, hi: eol, &nameR) != 0
                && PureLspExt.spanEq(doc, lo1: wLo, hi1: wHi, fbuf, lo2: nameR[0], hi2: nameR[1])
            {
                outMeta[0] = ln
                outMeta[1] = nameR[0] -% cur
                outMeta[2] = nameR[1] -% cur
                outMeta[3] = lo
                outMeta[4] = eol
                outMeta[5] = pDocLo
                outMeta[6] = pDocHi
                return true
            } else {
                pDocLo = 0
                pDocHi = 0
            }
            cur = eol < fLen ? (eol +% 1) : fLen
            ln = ln +% 1
        }
        false
    }

    private static fun emitImportedReply(
        id: u32, isHover: bool, _ pathBuf: Span<u8>, pathLen: usize, _ fbuf: Span<u8>, _ meta: Span<usize>
    ) {
        var out = Span<u8>(stack: 2048)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        if isHover {
            PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
            PureLspExt.putU32(id, &out, &pos)
            PureLspExt.putBytes(",\"result\":{\"contents\":{\"kind\":\"markdown\",\"value\":\"```al\\n", &out, &pos)
            PureLspExt.putRangeJson(fbuf, lo: meta[3], hi: meta[4], &out, &pos)
            PureLspExt.putBytes("\\n```\\n*from `", &out, &pos)
            PureLspExt.putRangeJson(pathBuf, lo: 0, hi: pathLen, &out, &pos)
            PureLspExt.putBytes("`*", &out, &pos)
            if meta[6] > meta[5] {
                PureLspExt.putBytes("\\n\\n", &out, &pos)
                PureLspExt.putRangeJson(fbuf, lo: meta[5], hi: meta[6], &out, &pos)
            }
            PureLspExt.putBytes("\"}}}", &out, &pos)
            PureLspExt.sendJson(out, len: pos[0])
            return
        }
        var uriOut = Span<u8>(stack: 512)
        var uPos = Span<usize>(stack: 1)
        uPos[0] = 0
        PureLspExt.putBytes("file://", &uriOut, &uPos)
        PureLspExt.putRangeJson(pathBuf, lo: 0, hi: pathLen, &uriOut, &uPos)
        PureLspExt.sendDefinitionResult(id: id, uriOut, uriLen: uPos[0], found: true, defLine: meta[0] as u32, defStartCh: meta[1] as u32, defEndCh: meta[2] as u32)
    }

    /// Cross-file `use` resolver for `textDocument/definition` & `textDocument/hover` (`al lsp 1.3`).
    pub static fun lookupImportedSymbol(
        id: u32, isHover: bool, _ doc: Span<u8>, docLen: usize, wLo: usize, wHi: usize
    ) -> bool {
        var cur: usize = 0
        var pathBuf = Span<u8>(stack: 256)
        var fbuf = Span<u8>(heap: 65_536)
        var meta = Span<usize>(stack: 8)
        for cur < docLen limit 512 {
            let eol: usize = PureLspExt.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = PureLspExt.trimL(doc, from: cur, to: eol)
            if PureLspExt.starts(doc, at: lo, to: eol, "use ", len: 4) {
                let mLo: usize = PureLspExt.trimL(doc, from: lo +% 4, to: eol)
                let pLen: usize = PureLspExt.resolveUseRelPath(doc, lo: mLo, hi: eol, &pathBuf)
                if pLen > 0 {
                    let fLen: usize = PureFS.readFileInto(pathBuf.ptr, &fbuf, at: 0)
                    if fLen != 0xFFFF_FFFF && PureLspExt.searchFileForDecl(fbuf, fLen: fLen, doc, wLo: wLo, wHi: wHi, &meta) {
                        PureLspExt.emitImportedReply(id: id, isHover: isHover, pathBuf, pathLen: pLen, fbuf, meta)
                        return true
                    }
                }
            }
            cur = eol < docLen ? (eol +% 1) : docLen
        }
        false
    }

    /// Handles `textDocument/definition`: jumps to declaration line & column for identifier at `(line, character)`.
    pub static fun sendDefinitionResult(
        id: u32, _ uriBuf: Span<u8>, uriLen: usize, found: bool, defLine: u32, defStartCh: u32, defEndCh: u32
    ) {
        var out = Span<u8>(stack: 1024)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        PureLspExt.putU32(id, &out, &pos)
        if !found {
            PureLspExt.putBytes(",\"result\":null}", &out, &pos)
            PureLspExt.sendJson(out, len: pos[0])
            return
        }
        PureLspExt.putBytes(",\"result\":{\"uri\":\"", &out, &pos)
        PureLspExt.putRangeJson(uriBuf, lo: 0, hi: uriLen, &out, &pos)
        PureLspExt.putBytes("\",\"range\":{\"start\":{\"line\":", &out, &pos)
        PureLspExt.putU32(defLine, &out, &pos)
        PureLspExt.putBytes(",\"character\":", &out, &pos)
        PureLspExt.putU32(defStartCh, &out, &pos)
        PureLspExt.putBytes("},\"end\":{\"line\":", &out, &pos)
        PureLspExt.putU32(defLine, &out, &pos)
        PureLspExt.putBytes(",\"character\":", &out, &pos)
        PureLspExt.putU32(defEndCh, &out, &pos)
        PureLspExt.putBytes("}}}}", &out, &pos)
        PureLspExt.sendJson(out, len: pos[0])
    }

    /// Handles `textDocument/formatting`: formats the active document via `AlFormatter` and emits a full-doc `TextEdit`.
    pub static fun handleFormatting(id: u32, _ doc: Span<u8>, docLen: usize) {
        if docLen == 0 {
            var empty = Span<u8>(stack: 64)
            var pos = Span<usize>(stack: 1)
            pos[0] = 0
            PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &empty, &pos)
            PureLspExt.putU32(id, &empty, &pos)
            PureLspExt.putBytes(",\"result\":[]}", &empty, &pos)
            PureLspExt.sendJson(empty, len: pos[0])
            return
        }
        var cfg = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(&cfg)
        var fmt = Span<u8>(heap: 131_072)
        let nFmt: usize = AlFormatter.formatSource(doc[0..docLen], &fmt, cfg)
        var out = Span<u8>(heap: 262_144)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        PureLspExt.putU32(id, &out, &pos)
        PureLspExt.putBytes(",\"result\":[{\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":999999,\"character\":0}},\"newText\":\"", &out, &pos)
        PureLspExt.putRangeJson(fmt, lo: 0, hi: nFmt, &out, &pos)
        PureLspExt.putBytes("\"}]}", &out, &pos)
        PureLspExt.sendJson(out, len: pos[0])
    }

    private static fun emitCompItem(
        _ label: Span<u8>, lo: usize, hi: usize, kind: u32, addComma: bool, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if addComma { PureLspExt.putBytes(",", &out, &pos) }
        PureLspExt.putBytes("{\"label\":\"", &out, &pos)
        PureLspExt.putRangeJson(label, lo: lo, hi: hi, &out, &pos)
        PureLspExt.putBytes("\",\"kind\":", &out, &pos)
        PureLspExt.putU32(kind, &out, &pos)
        PureLspExt.putBytes("}", &out, &pos)
    }

    /// Handles `textDocument/completion`: returns matching in-document declarations + core `al` keywords (`al lsp 1.3`).
    pub static fun handleCompletion(id: u32, _ doc: Span<u8>, docLen: usize, pLo: usize, pHi: usize) {
        var out = Span<u8>(stack: 8192)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        PureLspExt.putU32(id, &out, &pos)
        PureLspExt.putBytes(",\"result\":[", &out, &pos)
        var cur: usize = 0
        var cnt: usize = 0
        var nameR = Span<usize>(stack: 2)
        for cur < docLen && cnt < 48 limit 2048 {
            let eol: usize = PureLspExt.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = PureLspExt.trimL(doc, from: cur, to: eol)
            let k: u32 = PureLspExt.parseDeclName(doc, lo: lo, hi: eol, &nameR)
            if k != 0 && PureLspExt.hasPrefix(doc, wLo: nameR[0], wHi: nameR[1], doc, pLo: pLo, pHi: pHi) {
                PureLspExt.emitCompItem(doc, lo: nameR[0], hi: nameR[1], kind: k, addComma: cnt > 0, &out, &pos)
                cnt = cnt +% 1
            }
            cur = eol < docLen ? (eol +% 1) : docLen
        }
        var kws = Span<u8>(stack: 128)
        let kwLen: usize = PureFS.copyStr("proven struct enum protocol fun spec requires ensures invariant effects Span Array Dictionary expect", &kws, at: 0) -% 1
        var ki: usize = 0
        for ki < kwLen && cnt < 64 limit 32 {
            var ke: usize = ki
            for ke < kwLen && kws[ke] != ' ' limit 32 { ke = ke +% 1 }
            if ke > ki && PureLspExt.hasPrefix(kws, wLo: ki, wHi: ke, doc, pLo: pLo, pHi: pHi) {
                PureLspExt.emitCompItem(kws, lo: ki, hi: ke, kind: 14, addComma: cnt > 0, &out, &pos)
                cnt = cnt +% 1
            }
            ki = ke +% 1
        }
        PureLspExt.putBytes("]}", &out, &pos)
        PureLspExt.sendJson(out, len: pos[0])
    }

    /// Handles `textDocument/rename`: renames all whole-word identifier occurrences in `doc` (`al lsp 1.3`).
    pub static fun handleRename(
        id: u32, _ doc: Span<u8>, docLen: usize, _ uriBuf: Span<u8>, uriLen: usize,
        wLo: usize, wHi: usize, _ req: Span<u8>, newLo: usize, newHi: usize
    ) {
        var out = Span<u8>(heap: 65_536)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        PureLspExt.putU32(id, &out, &pos)
        PureLspExt.putBytes(",\"result\":{\"changes\":{\"", &out, &pos)
        PureLspExt.putRangeJson(uriBuf, lo: 0, hi: uriLen, &out, &pos)
        PureLspExt.putBytes("\":[", &out, &pos)
        let wLen: usize = wHi -% wLo
        var cur: usize = 0
        var ln: u32 = 0
        var edits: usize = 0
        for cur < docLen && edits < 256 limit 4096 {
            let eol: usize = PureLspExt.lineEnd(doc, from: cur, to: docLen)
            var i: usize = cur
            for i +% wLen <= eol && edits < 256 limit 1024 {
                let leftOk: bool = i == cur || !PureLspExt.isIdent(doc[i -% 1])
                let rightOk: bool = i +% wLen == eol || !PureLspExt.isIdent(doc[i +% wLen])
                if leftOk && rightOk && PureLspExt.spanEq(doc, lo1: i, hi1: i +% wLen, doc, lo2: wLo, hi2: wHi) {
                    if edits > 0 { PureLspExt.putBytes(",", &out, &pos) }
                    PureLspExt.putBytes("{\"range\":{\"start\":{\"line\":", &out, &pos)
                    PureLspExt.putU32(ln, &out, &pos)
                    PureLspExt.putBytes(",\"character\":", &out, &pos)
                    PureLspExt.putU32((i -% cur) as u32, &out, &pos)
                    PureLspExt.putBytes("},\"end\":{\"line\":", &out, &pos)
                    PureLspExt.putU32(ln, &out, &pos)
                    PureLspExt.putBytes(",\"character\":", &out, &pos)
                    PureLspExt.putU32((i +% wLen -% cur) as u32, &out, &pos)
                    PureLspExt.putBytes("}},\"newText\":\"", &out, &pos)
                    PureLspExt.putRangeJson(req, lo: newLo, hi: newHi, &out, &pos)
                    PureLspExt.putBytes("\"}", &out, &pos)
                    edits = edits +% 1
                    i = i +% wLen
                } else { i = i +% 1 }
            }
            cur = eol < docLen ? (eol +% 1) : docLen
            ln = ln +% 1
        }
        PureLspExt.putBytes("]}}}", &out, &pos)
        PureLspExt.sendJson(out, len: pos[0])
    }

    private static fun emitLens(ln: u32, _ title: Str, _ cmd: Str, addComma: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if addComma { PureLspExt.putBytes(",", &out, &pos) }
        PureLspExt.putBytes("{\"range\":{\"start\":{\"line\":", &out, &pos)
        PureLspExt.putU32(ln, &out, &pos)
        PureLspExt.putBytes(",\"character\":0},\"end\":{\"line\":", &out, &pos)
        PureLspExt.putU32(ln, &out, &pos)
        PureLspExt.putBytes(",\"character\":1}},\"command\":{\"title\":\"", &out, &pos)
        PureLspExt.putBytes(title, &out, &pos)
        PureLspExt.putBytes("\",\"command\":\"", &out, &pos)
        PureLspExt.putBytes(cmd, &out, &pos)
        PureLspExt.putBytes("\"}}", &out, &pos)
    }

    /// Handles `textDocument/codeLens`: emits proof & test CodeLens badges (`al lsp 1.3`).
    pub static fun handleCodeLens(id: u32, _ doc: Span<u8>, docLen: usize) {
        var out = Span<u8>(stack: 8192)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureLspExt.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        PureLspExt.putU32(id, &out, &pos)
        PureLspExt.putBytes(",\"result\":[", &out, &pos)
        var cur: usize = 0
        var ln: u32 = 0
        var cnt: usize = 0
        for cur < docLen && cnt < 32 limit 2048 {
            let eol: usize = PureLspExt.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = PureLspExt.trimL(doc, from: cur, to: eol)
            if PureLspExt.starts(doc, at: lo, to: eol, "proven mod ", len: 11) {
                PureLspExt.emitLens(ln: ln, "Verify proven mod (al verify)", "al.verify", addComma: cnt > 0, &out, &pos)
                cnt = cnt +% 1
            } else if PureLspExt.starts(doc, at: lo, to: eol, "spec {", len: 6) {
                PureLspExt.emitLens(ln: ln, "RUP spec contract", "al.verify", addComma: cnt > 0, &out, &pos)
                cnt = cnt +% 1
            } else if PureLspExt.starts(doc, at: lo, to: eol, "test \"", len: 6) {
                PureLspExt.emitLens(ln: ln, "Run test (al test)", "al.test", addComma: cnt > 0, &out, &pos)
                cnt = cnt +% 1
            }
            cur = eol < docLen ? (eol +% 1) : docLen
            ln = ln +% 1
        }
        PureLspExt.putBytes("]}", &out, &pos)
        PureLspExt.sendJson(out, len: pos[0])
    }
}

test "PureLspExt JSON encoding and cross-file use-path resolver work accurately" {
    var out = Span<u8>(stack: 128)
    var pos = Span<usize>(stack: 1)
    pos[0] = 0
    PureLspExt.putBytes("id=", &out, &pos)
    PureLspExt.putU32(420, &out, &pos)
    expect(pos[0] == 6 && out[3] == 52 && out[4] == 50 && out[5] == 48)
    let raw: Span<u8> = b"a\"b\nc"
    pos[0] = 0
    PureLspExt.putRangeJson(raw, lo: 0, hi: raw.count, &out, &pos)
    expect(pos[0] == 7 && out[1] == 92 && out[2] == 34 && out[4] == 92 && out[5] == 110)
    let imp: Span<u8> = b"al.std.io.path"
    var pbuf = Span<u8>(stack: 64)
    let pn: usize = PureLspExt.resolveUseRelPath(imp, lo: 0, hi: imp.count, &pbuf)
    expect(pn == 14 && pbuf[0] == 115 && pbuf[3] == 47 && pbuf[11] == 46 && pbuf[12] == 97 && pbuf[13] == 108)
}
