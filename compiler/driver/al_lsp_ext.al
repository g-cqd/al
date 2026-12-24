/// LSP 3.17 Extended Handlers (`al lsp 1.3`): cross-file `use` definition/hover, `completion`, `rename`, `codeLens`, `formatting`.
mod compiler.driver.al_lsp_ext

use compiler.driver.al_fs
use compiler.driver.al_lsp_util
use compiler.lint.formatter
use compiler.lint.style_config
use compiler.lint.style_linter

/// Extended LSP 3.17 request handlers backed by `DriverLspUtil`.
pub struct DriverLspExt {
    /// Delegates byte append to `DriverLspUtil.putBytes`.
    pub static fun putBytes(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverLspUtil.putBytes(s, &out, &pos)
    }

    /// Delegates JSON-escaped slice append to `DriverLspUtil.putRangeJson`.
    pub static fun putRangeJson(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverLspUtil.putRangeJson(src, lo: lo, hi: hi, &out, &pos)
    }

    /// Delegates decimal integer append to `DriverLspUtil.putU32`.
    pub static fun putU32(_ val: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        DriverLspUtil.putU32(val, &out, &pos)
    }

    /// Delegates JSON-RPC framed output to `DriverLspUtil.sendJson`.
    pub static fun sendJson(_ body: Span<u8>, len: usize) {
        DriverLspUtil.sendJson(body, len: len)
    }

    /// Delegates `use` path resolution to `DriverLspUtil.resolveUseRelPath`.
    pub static fun resolveUseRelPath(_ doc: Span<u8>, lo: usize, hi: usize, pathBuf: inout Span<u8>) -> usize {
        DriverLspUtil.resolveUseRelPath(doc, lo: lo, hi: hi, &pathBuf)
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
            let eol: usize = DriverLspUtil.lineEnd(fbuf, from: cur, to: fLen)
            let lo: usize = DriverLspUtil.trimL(fbuf, from: cur, to: eol)
            if DriverLspUtil.starts(fbuf, at: lo, to: eol, "///", len: 3) {
                pDocLo = DriverLspUtil.trimL(fbuf, from: lo +% 3, to: eol)
                pDocHi = eol
            } else if DriverLspUtil.parseDeclOnLine(fbuf, lo: lo, hi: eol, isSymbolKind: false, &nameR) != 0
                && DriverLspUtil.spanEq(doc, lo1: wLo, hi1: wHi, fbuf, lo2: nameR[0], hi2: nameR[1])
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
            ln +%= 1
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
            DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
            DriverLspUtil.putU32(id, &out, &pos)
            DriverLspUtil.putBytes(",\"result\":{\"contents\":{\"kind\":\"markdown\",\"value\":\"```al\\n", &out, &pos)
            DriverLspUtil.putRangeJson(fbuf, lo: meta[3], hi: meta[4], &out, &pos)
            DriverLspUtil.putBytes("\\n```\\n*from `", &out, &pos)
            DriverLspUtil.putRangeJson(pathBuf, lo: 0, hi: pathLen, &out, &pos)
            DriverLspUtil.putBytes("`*", &out, &pos)
            if meta[6] > meta[5] {
                DriverLspUtil.putBytes("\\n\\n", &out, &pos)
                DriverLspUtil.putRangeJson(fbuf, lo: meta[5], hi: meta[6], &out, &pos)
            }
            DriverLspUtil.putBytes("\"}}}", &out, &pos)
            DriverLspUtil.sendJson(out, len: pos[0])
            return
        }
        var uriOut = Span<u8>(stack: 512)
        var uPos = Span<usize>(stack: 1)
        uPos[0] = 0
        DriverLspUtil.putBytes("file://", &uriOut, &uPos)
        DriverLspUtil.putRangeJson(pathBuf, lo: 0, hi: pathLen, &uriOut, &uPos)
        DriverLspExt.sendDefinitionResult(id: id, uriOut, uriLen: uPos[0], found: true, defLine: meta[0] as u32, defStartCh: meta[1] as u32, defEndCh: meta[2] as u32)
    }

    /// Cross-file `use` resolver for `textDocument/definition` and `textDocument/hover`.
    pub static fun lookupImportedSymbol(
        id: u32, isHover: bool, _ doc: Span<u8>, docLen: usize, wLo: usize, wHi: usize
    ) -> bool {
        var cur: usize = 0
        var pathBuf = Span<u8>(stack: 256)
        var fbuf = Span<u8>(heap: 65_536)
        var meta = Span<usize>(stack: 8)
        for cur < docLen limit 512 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = DriverLspUtil.trimL(doc, from: cur, to: eol)
            if DriverLspUtil.starts(doc, at: lo, to: eol, "use ", len: 4) {
                let mLo: usize = DriverLspUtil.trimL(doc, from: lo +% 4, to: eol)
                let pLen: usize = DriverLspUtil.resolveUseRelPath(doc, lo: mLo, hi: eol, &pathBuf)
                if pLen > 0 {
                    let fLen: usize = DriverFS.readFileInto(pathBuf.ptr, &fbuf, at: 0)
                    if fLen != 0xFFFF_FFFF && DriverLspExt.searchFileForDecl(fbuf, fLen: fLen, doc, wLo: wLo, wHi: wHi, &meta) {
                        DriverLspExt.emitImportedReply(id: id, isHover: isHover, pathBuf, pathLen: pLen, fbuf, meta)
                        return true
                    }
                }
            }
            cur = eol < docLen ? (eol +% 1) : docLen
        }
        false
    }

    /// Emits a `textDocument/definition` response (`Location` or `null`).
    pub static fun sendDefinitionResult(
        id: u32, _ uriBuf: Span<u8>, uriLen: usize, found: bool, defLine: u32, defStartCh: u32, defEndCh: u32
    ) {
        var out = Span<u8>(stack: 1024)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        if !found {
            DriverLspUtil.putBytes(",\"result\":null}", &out, &pos)
            DriverLspUtil.sendJson(out, len: pos[0])
            return
        }
        DriverLspUtil.putBytes(",\"result\":{\"uri\":\"", &out, &pos)
        DriverLspUtil.putRangeJson(uriBuf, lo: 0, hi: uriLen, &out, &pos)
        DriverLspUtil.putBytes("\",\"range\":{\"start\":{\"line\":", &out, &pos)
        DriverLspUtil.putU32(defLine, &out, &pos)
        DriverLspUtil.putBytes(",\"character\":", &out, &pos)
        DriverLspUtil.putU32(defStartCh, &out, &pos)
        DriverLspUtil.putBytes("},\"end\":{\"line\":", &out, &pos)
        DriverLspUtil.putU32(defLine, &out, &pos)
        DriverLspUtil.putBytes(",\"character\":", &out, &pos)
        DriverLspUtil.putU32(defEndCh, &out, &pos)
        DriverLspUtil.putBytes("}}}}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    /// Handles `textDocument/formatting` by running `AlFormatter` and returning a full-document `TextEdit`.
    pub static fun handleFormatting(id: u32, _ doc: Span<u8>, docLen: usize) {
        if docLen == 0 {
            DriverLspUtil.sendIdReply(id: id, "[]")
            return
        }
        var cfg = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(&cfg)
        var tomlBuf = Span<u8>(stack: 8192)
        let tn: usize = DriverFS.readFileInto("al.toml", &tomlBuf, at: 0)
        if tn != 0xFFFF_FFFF && tn > 0 && tn <= tomlBuf.count {
            AlStyleConfig.parseToml(tomlBuf[0..tn], &cfg)
        }
        var fmt = Span<u8>(heap: 131_072)
        let nFmt: usize = AlFormatter.formatSource(doc[0..docLen], &fmt, cfg)
        var out = Span<u8>(heap: 262_144)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":[{\"range\":{\"start\":{\"line\":0,\"character\":0},\"end\":{\"line\":999999,\"character\":0}},\"newText\":\"", &out, &pos)
        DriverLspUtil.putRangeJson(fmt, lo: 0, hi: nFmt, &out, &pos)
        DriverLspUtil.putBytes("\"}]}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    private static fun emitCompItem(
        _ label: Span<u8>, lo: usize, hi: usize, kind: u32, addComma: bool, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if addComma {
            DriverLspUtil.putBytes(",", &out, &pos)
        }
        DriverLspUtil.putBytes("{\"label\":\"", &out, &pos)
        DriverLspUtil.putRangeJson(label, lo: lo, hi: hi, &out, &pos)
        DriverLspUtil.putBytes("\",\"kind\":", &out, &pos)
        DriverLspUtil.putU32(kind, &out, &pos)
        DriverLspUtil.putBytes("}", &out, &pos)
    }

    /// Handles `textDocument/completion`: returns matching in-document declarations and core `al` keywords.
    pub static fun handleCompletion(id: u32, _ doc: Span<u8>, docLen: usize, pLo: usize, pHi: usize) {
        var out = Span<u8>(stack: 8192)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":[", &out, &pos)
        var cur: usize = 0
        var cnt: usize = 0
        var nameR = Span<usize>(stack: 2)
        for cur < docLen && cnt < 48 limit 2048 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = DriverLspUtil.trimL(doc, from: cur, to: eol)
            let k: u32 = DriverLspUtil.parseDeclOnLine(doc, lo: lo, hi: eol, isSymbolKind: false, &nameR)
            if k != 0 && DriverLspUtil.hasPrefix(doc, wLo: nameR[0], wHi: nameR[1], doc, pLo: pLo, pHi: pHi) {
                DriverLspExt.emitCompItem(doc, lo: nameR[0], hi: nameR[1], kind: k, addComma: cnt > 0, &out, &pos)
                cnt +%= 1
            }
            cur = eol < docLen ? (eol +% 1) : docLen
        }
        var kws = Span<u8>(stack: 128)
        let kwLen: usize = DriverFS.copyStr("proven struct enum protocol fun spec requires ensures invariant effects Span Array Dictionary expect", &kws, at: 0) -% 1
        var ki: usize = 0
        for ki < kwLen && cnt < 64 limit 32 {
            var ke: usize = ki
            for ke < kwLen && kws[ke] != ' ' limit 32 {
                ke +%= 1
            }
            if ke > ki && DriverLspUtil.hasPrefix(kws, wLo: ki, wHi: ke, doc, pLo: pLo, pHi: pHi) {
                DriverLspExt.emitCompItem(kws, lo: ki, hi: ke, kind: 14, addComma: cnt > 0, &out, &pos)
                cnt +%= 1
            }
            ki = ke +% 1
        }
        DriverLspUtil.putBytes("]}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    private static fun emitRenameEdit(
        ln: u32, startCh: u32, endCh: u32, _ req: Span<u8>, newLo: usize, newHi: usize,
        addComma: bool, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if addComma {
            DriverLspUtil.putBytes(",", &out, &pos)
        }
        DriverLspUtil.putBytes("{\"range\":{\"start\":{\"line\":", &out, &pos)
        DriverLspUtil.putU32(ln, &out, &pos)
        DriverLspUtil.putBytes(",\"character\":", &out, &pos)
        DriverLspUtil.putU32(startCh, &out, &pos)
        DriverLspUtil.putBytes("},\"end\":{\"line\":", &out, &pos)
        DriverLspUtil.putU32(ln, &out, &pos)
        DriverLspUtil.putBytes(",\"character\":", &out, &pos)
        DriverLspUtil.putU32(endCh, &out, &pos)
        DriverLspUtil.putBytes("}},\"newText\":\"", &out, &pos)
        DriverLspUtil.putRangeJson(req, lo: newLo, hi: newHi, &out, &pos)
        DriverLspUtil.putBytes("\"}", &out, &pos)
    }

    /// Handles `textDocument/rename`: emits whole-word `TextEdit` replacements across `doc`.
    pub static fun handleRename(
        id: u32, _ doc: Span<u8>, docLen: usize, _ uriBuf: Span<u8>, uriLen: usize,
        wLo: usize, wHi: usize, _ req: Span<u8>, newLo: usize, newHi: usize
    ) {
        var out = Span<u8>(heap: 65_536)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":{\"changes\":{\"", &out, &pos)
        DriverLspUtil.putRangeJson(uriBuf, lo: 0, hi: uriLen, &out, &pos)
        DriverLspUtil.putBytes("\":[", &out, &pos)
        let wLen: usize = wHi -% wLo
        var cur: usize = 0
        var ln: u32 = 0
        var edits: usize = 0
        for cur < docLen && edits < 256 limit 4096 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            var i: usize = cur
            for i +% wLen <= eol && edits < 256 limit 1024 {
                let leftOk: bool = i == cur || !DriverLspUtil.isIdent(doc[i -% 1])
                let rightOk: bool = i +% wLen == eol || !DriverLspUtil.isIdent(doc[i +% wLen])
                if leftOk && rightOk && DriverLspUtil.spanEq(doc, lo1: i, hi1: i +% wLen, doc, lo2: wLo, hi2: wHi) {
                    DriverLspExt.emitRenameEdit(ln: ln, startCh: (i -% cur) as u32, endCh: (i +% wLen -% cur) as u32, req, newLo: newLo, newHi: newHi, addComma: edits > 0, &out, &pos)
                    edits +%= 1
                    i +%= wLen
                } else {
                    i +%= 1
                }
            }
            cur = eol < docLen ? (eol +% 1) : docLen
            ln +%= 1
        }
        DriverLspUtil.putBytes("]}}}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    private static fun emitLens(ln: u32, _ title: Str, _ cmd: Str, addComma: bool, out: inout Span<u8>, pos: inout Span<usize>) {
        if addComma {
            DriverLspUtil.putBytes(",", &out, &pos)
        }
        DriverLspUtil.putBytes("{\"range\":{\"start\":{\"line\":", &out, &pos)
        DriverLspUtil.putU32(ln, &out, &pos)
        DriverLspUtil.putBytes(",\"character\":0},\"end\":{\"line\":", &out, &pos)
        DriverLspUtil.putU32(ln, &out, &pos)
        DriverLspUtil.putBytes(",\"character\":1}},\"command\":{\"title\":\"", &out, &pos)
        DriverLspUtil.putBytes(title, &out, &pos)
        DriverLspUtil.putBytes("\",\"command\":\"", &out, &pos)
        DriverLspUtil.putBytes(cmd, &out, &pos)
        DriverLspUtil.putBytes("\"}}", &out, &pos)
    }

    /// Handles `textDocument/codeLens`: emits proof and test CodeLens actions for `proven mod`, `spec`, and `test`.
    pub static fun handleCodeLens(id: u32, _ doc: Span<u8>, docLen: usize) {
        var out = Span<u8>(stack: 8192)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":[", &out, &pos)
        var cur: usize = 0
        var ln: u32 = 0
        var cnt: usize = 0
        for cur < docLen && cnt < 32 limit 2048 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = DriverLspUtil.trimL(doc, from: cur, to: eol)
            if DriverLspUtil.starts(doc, at: lo, to: eol, "proven mod ", len: 11) {
                DriverLspExt.emitLens(ln: ln, "Verify proven mod (al verify)", "al.verify", addComma: cnt > 0, &out, &pos)
                cnt +%= 1
            } else if DriverLspUtil.starts(doc, at: lo, to: eol, "spec {", len: 6) {
                DriverLspExt.emitLens(ln: ln, "RUP spec contract", "al.verify", addComma: cnt > 0, &out, &pos)
                cnt +%= 1
            } else if DriverLspUtil.starts(doc, at: lo, to: eol, "test \"", len: 6) {
                DriverLspExt.emitLens(ln: ln, "Run test (al test)", "al.test", addComma: cnt > 0, &out, &pos)
                cnt +%= 1
            }
            cur = eol < docLen ? (eol +% 1) : docLen
            ln +%= 1
        }
        DriverLspUtil.putBytes("]}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }
}

test "DriverLspExt JSON encoding and cross-file use-path resolver work accurately" {
    var out = Span<u8>(stack: 128)
    var pos = Span<usize>(stack: 1)
    pos[0] = 0
    DriverLspExt.putBytes("id=", &out, &pos)
    DriverLspExt.putU32(420, &out, &pos)
    expect(pos[0] == 6 && out[3] == 52 && out[4] == 50 && out[5] == 48)
    let raw: Span<u8> = b"a\"b\nc"
    pos[0] = 0
    DriverLspExt.putRangeJson(raw, lo: 0, hi: raw.count, &out, &pos)
    expect(pos[0] == 7 && out[1] == 92 && out[2] == 34 && out[4] == 92 && out[5] == 110)
    let imp: Span<u8> = b"al.std.io.path"
    var pbuf = Span<u8>(stack: 64)
    let pn: usize = DriverLspExt.resolveUseRelPath(imp, lo: 0, hi: imp.count, &pbuf)
    expect(pn == 14 && pbuf[0] == 115 && pbuf[3] == 47 && pbuf[11] == 46 && pbuf[12] == 97 && pbuf[13] == 108)
}
