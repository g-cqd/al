/// `al` LSP 3.17 JSON-RPC Stdio Server (`al lsp 1.3`).
///
/// Implements the stdio framing loop, document synchronization (`didOpen`/`didChange`),
/// live syntax and `al-style` diagnostics, `documentSymbol`, `hover`, `definition`, and
/// delegates `completion`, `rename`, `codeLens`, `formatting`, and cross-file `use` lookup
/// to `DriverLspExt` and `DriverLspUtil`.
mod compiler.driver.al_lsp

use compiler.ast.parse_mod
use compiler.driver.al_fs
use compiler.driver.al_lsp_ext
use compiler.driver.al_lsp_util
use compiler.driver.al_project
use compiler.lexer.lexer
use compiler.lint.style_linter

native fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64

/// Stdio JSON-RPC 2.0 language server dispatcher.
pub struct DriverLsp {
    private static fun readExactStdin(buf: inout Span<u8>, count: usize) -> bool {
        var got: usize = 0
        for got < count && got < buf.count limit count +% 1 {
            let sl: Span<u8> = buf[got..count]
            let nr: i64 = read(0, sl.ptr, sl.count)
            let nu = nr as u64
            if nu == 0 || nu >= 0x8000_0000_0000_0000 {
                return false
            }
            got +%= (nu as usize)
        }
        got == count
    }

    private static fun readContentLength() -> usize {
        var line = Span<u8>(stack: 128)
        var contentLen: usize = 0
        for _hdr in 0..16 {
            var n: usize = 0
            for n < 127 limit 128 {
                var ch = Span<u8>(stack: 1)
                if (read(0, ch.ptr, 1) as u64) != 1 {
                    return 0
                }
                if ch[0] == '\n' {
                    break
                }
                if ch[0] != '\r' {
                    line[n] = ch[0]
                    n +%= 1
                }
            }
            if n == 0 {
                return contentLen
            }
            if DriverLspUtil.starts(line, at: 0, to: n, "Content-Length:", len: 15) {
                var i: usize = DriverLspUtil.trimL(line, from: 15, to: n)
                var v: usize = 0
                for i < n && line[i] >= '0' && line[i] <= '9' limit 16 {
                    v = v *% 10 +% ((line[i] -% '0') as usize)
                    i +%= 1
                }
                contentLen = v
            }
        }
        contentLen
    }

    private static fun hasBalancedDelims(_ toks: Span<u64>, tn: usize) -> bool {
        var depth: i32 = 0
        for i in 0..tn {
            let k = ((toks[i] >> 56) & 0xFF) as u8
            if k == 86 {
                return false
            }
            if k == 33 || k == 35 || k == 37 {
                depth +%= 1
            } else if k == 34 || k == 36 || k == 38 {
                depth -%= 1
                if depth < 0 {
                    return false
                }
            }
        }
        depth == 0
    }

    private static fun hasSyntaxError(_ src: Span<u8>) -> bool {
        var toks = Span<u64>(heap: 16_384)
        var scratch = Span<u8>(heap: 4096)
        var ast = Span<u32>(heap: 32_768)
        var extra = Span<u32>(heap: 32_768)
        var st = Span<u32>(stack: 16)
        let tn: usize = al_lex_tokenize(src, &toks, &scratch)
        if tn == 0 || !DriverLsp.hasBalancedDelims(toks, tn: tn) {
            return true
        }
        let root: u32 = AstModParser.parseModule(src, toks, &ast, &extra, &st)
        root == 0 || st[3] != 0
    }

    private static fun emitDiagEntry(
        ln: u32, sev: u32, _ msg: Str, code: u32, addComma: bool, out: inout Span<u8>, pos: inout Span<usize>
    ) {
        if addComma {
            DriverLspUtil.putBytes(",", &out, &pos)
        }
        DriverLspUtil.putBytes("{\"range\":{\"start\":{\"line\":", &out, &pos)
        DriverLspUtil.putU32(ln, &out, &pos)
        DriverLspUtil.putBytes(",\"character\":0},\"end\":{\"line\":", &out, &pos)
        DriverLspUtil.putU32(ln, &out, &pos)
        DriverLspUtil.putBytes(",\"character\":1}},\"severity\":", &out, &pos)
        DriverLspUtil.putU32(sev, &out, &pos)
        DriverLspUtil.putBytes(",\"source\":\"al lsp\",\"message\":\"", &out, &pos)
        DriverLspUtil.putBytes(msg, &out, &pos)
        if code != 0 {
            DriverLspUtil.putU32(code, &out, &pos)
        }
        DriverLspUtil.putBytes("\"}", &out, &pos)
    }

    private static fun handleDidOpenOrChange(
        _ buf: Span<u8>, len: usize, docBuf: inout Span<u8>, docLen: inout Span<usize>,
        uriBuf: inout Span<u8>, uriLen: inout Span<usize>
    ) {
        var uSpan = Span<usize>(stack: 2)
        var tSpan = Span<usize>(stack: 2)
        if !DriverLspUtil.findJsonStringVal(buf, len: len, "\"uri\"", klen: 5, &uSpan) {
            return
        }
        if !DriverLspUtil.findJsonStringVal(buf, len: len, "\"text\"", klen: 6, &tSpan) {
            return
        }
        let uCnt: usize = uSpan[1] -% uSpan[0]
        let uLim: usize = uCnt <= uriBuf.count ? uCnt : uriBuf.count
        for k in 0..uLim {
            uriBuf[k] = buf[uSpan[0] +% k]
        }
        uriLen[0] = uLim
        let uLen: usize = DriverLspUtil.unescapeJsonText(buf, lo: tSpan[0], hi: tSpan[1], &docBuf)
        docLen[0] = uLen
        let src: Span<u8> = docBuf[0..uLen]
        let parseErr: bool = DriverLsp.hasSyntaxError(src)
        var cfg = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(&cfg)
        DriverProject.loadNearestStyleToml(&cfg)
        var dLines = Span<u32>(stack: 32)
        var dCodes = Span<u32>(stack: 32)
        let nDiag: usize = AlStyleLinter.lintSource(src, cfg, &dLines, &dCodes)
        var out = Span<u8>(stack: 4096)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":\"", &out, &pos)
        DriverLspUtil.putRangeJson(buf, lo: uSpan[0], hi: uSpan[1], &out, &pos)
        DriverLspUtil.putBytes("\",\"diagnostics\":[", &out, &pos)
        var emitted: usize = 0
        if parseErr {
            DriverLsp.emitDiagEntry(ln: 0, sev: 1, "syntax/parse error", code: 0, addComma: false, &out, &pos)
            emitted = 1
        }
        let lim: usize = nDiag <= 16 ? nDiag : 16
        for k in 0..lim {
            let ln: u32 = dLines[k] > 0 ? (dLines[k] -% 1) : 0
            DriverLsp.emitDiagEntry(ln: ln, sev: 2, "al-style rule ", code: dCodes[k], addComma: emitted > 0, &out, &pos)
            emitted +%= 1
        }
        DriverLspUtil.putBytes("]}}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    private static fun handleDocumentSymbol(id: u32, _ doc: Span<u8>, docLen: usize) {
        var out = Span<u8>(heap: 16_384)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":[", &out, &pos)
        var cur: usize = 0
        var lineNo: u32 = 0
        var count: u32 = 0
        var nameR = Span<usize>(stack: 2)
        for cur < docLen && count < 128 limit 4096 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = DriverLspUtil.trimL(doc, from: cur, to: eol)
            let kind: u32 = DriverLspUtil.parseDeclOnLine(doc, lo: lo, hi: eol, isSymbolKind: true, &nameR)
            if kind != 0 {
                if count > 0 {
                    DriverLspUtil.putBytes(",", &out, &pos)
                }
                DriverLspUtil.putBytes("{\"name\":\"", &out, &pos)
                DriverLspUtil.putRangeJson(doc, lo: nameR[0], hi: nameR[1], &out, &pos)
                DriverLspUtil.putBytes("\",\"kind\":", &out, &pos)
                DriverLspUtil.putU32(kind, &out, &pos)
                DriverLspUtil.putBytes(",\"range\":{\"start\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":0},\"end\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":1}},\"selectionRange\":{\"start\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":0},\"end\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":1}}}", &out, &pos)
                count +%= 1
            }
            cur = eol < docLen ? (eol +% 1) : docLen
            lineNo +%= 1
        }
        DriverLspUtil.putBytes("]}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    private static fun emitHoverMatch(
        id: u32, _ doc: Span<u8>, lo: usize, eol: usize, prevDocLo: usize, prevDocHi: usize
    ) {
        var out = Span<u8>(stack: 2048)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":{\"contents\":{\"kind\":\"markdown\",\"value\":\"```al\\n", &out, &pos)
        DriverLspUtil.putRangeJson(doc, lo: lo, hi: eol, &out, &pos)
        DriverLspUtil.putBytes("\\n```", &out, &pos)
        if prevDocHi > prevDocLo {
            DriverLspUtil.putBytes("\\n\\n", &out, &pos)
            DriverLspUtil.putRangeJson(doc, lo: prevDocLo, hi: prevDocHi, &out, &pos)
        }
        DriverLspUtil.putBytes("\"}}}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    private static fun handleHover(id: u32, _ req: Span<u8>, reqLen: usize, _ doc: Span<u8>, docLen: usize) {
        let line: u32 = DriverLspUtil.extractJsonU32(req, len: reqLen, "\"line\"", klen: 6)
        let ch: u32 = DriverLspUtil.extractJsonU32(req, len: reqLen, "\"character\"", klen: 11)
        var wSpan = Span<usize>(stack: 2)
        if !DriverLspUtil.findWordAtPos(doc, docLen: docLen, targetLine: line, targetChar: ch, &wSpan) {
            DriverLspUtil.sendIdReply(id: id, "{\"contents\":{\"kind\":\"markdown\",\"value\":\"**al lsp**: verified al module\"}}")
            return
        }
        var cur: usize = 0
        var prevDocLo: usize = 0
        var prevDocHi: usize = 0
        var nameR = Span<usize>(stack: 2)
        for cur < docLen limit 4096 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = DriverLspUtil.trimL(doc, from: cur, to: eol)
            if DriverLspUtil.starts(doc, at: lo, to: eol, "///", len: 3) {
                prevDocLo = DriverLspUtil.trimL(doc, from: lo +% 3, to: eol)
                prevDocHi = eol
            } else if DriverLspUtil.parseDeclOnLine(doc, lo: lo, hi: eol, isSymbolKind: true, &nameR) != 0
                && DriverLspUtil.spanEq(doc, lo1: wSpan[0], hi1: wSpan[1], doc, lo2: nameR[0], hi2: nameR[1])
            {
                DriverLsp.emitHoverMatch(id: id, doc, lo: lo, eol: eol, prevDocLo: prevDocLo, prevDocHi: prevDocHi)
                return
            } else {
                prevDocLo = 0
                prevDocHi = 0
            }
            cur = eol < docLen ? (eol +% 1) : docLen
        }
        if DriverLspExt.lookupImportedSymbol(id: id, isHover: true, doc, docLen: docLen, wLo: wSpan[0], wHi: wSpan[1]) {
            return
        }
        DriverLspUtil.sendIdReply(id: id, "{\"contents\":{\"kind\":\"markdown\",\"value\":\"**al lsp**: verified al module\"}}")
    }

    private static fun handleDefinition(
        id: u32, _ req: Span<u8>, reqLen: usize, _ doc: Span<u8>, docLen: usize, _ uriBuf: Span<u8>, uriLen: usize
    ) {
        let line: u32 = DriverLspUtil.extractJsonU32(req, len: reqLen, "\"line\"", klen: 6)
        let ch: u32 = DriverLspUtil.extractJsonU32(req, len: reqLen, "\"character\"", klen: 11)
        var wSpan = Span<usize>(stack: 2)
        if !DriverLspUtil.findWordAtPos(doc, docLen: docLen, targetLine: line, targetChar: ch, &wSpan) {
            DriverLspExt.sendDefinitionResult(id: id, uriBuf, uriLen: uriLen, found: false, defLine: 0, defStartCh: 0, defEndCh: 0)
            return
        }
        var cur: usize = 0
        var ln: u32 = 0
        var nameR = Span<usize>(stack: 2)
        for cur < docLen limit 4096 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = DriverLspUtil.trimL(doc, from: cur, to: eol)
            if DriverLspUtil.parseDeclOnLine(doc, lo: lo, hi: eol, isSymbolKind: true, &nameR) != 0
                && DriverLspUtil.spanEq(doc, lo1: wSpan[0], hi1: wSpan[1], doc, lo2: nameR[0], hi2: nameR[1])
            {
                DriverLspExt.sendDefinitionResult(id: id, uriBuf, uriLen: uriLen, found: true, defLine: ln, defStartCh: (nameR[0] -% cur) as u32, defEndCh: (nameR[1] -% cur) as u32)
                return
            }
            cur = eol < docLen ? (eol +% 1) : docLen
            ln +%= 1
        }
        if DriverLspExt.lookupImportedSymbol(id: id, isHover: false, doc, docLen: docLen, wLo: wSpan[0], wHi: wSpan[1]) {
            return
        }
        DriverLspExt.sendDefinitionResult(id: id, uriBuf, uriLen: uriLen, found: false, defLine: 0, defStartCh: 0, defEndCh: 0)
    }

    private static fun dispatchLsp13(
        id: u32, _ body: Span<u8>, len: usize, _ docBuf: Span<u8>, docLen: usize, _ uriBuf: Span<u8>, uriLen: usize
    ) -> bool {
        if DriverLspUtil.findSubstr(body, len: len, "textDocument/completion", plen: 23) != 0xFFFF_FFFF {
            let ln: u32 = DriverLspUtil.extractJsonU32(body, len: len, "\"line\"", klen: 6)
            let ch: u32 = DriverLspUtil.extractJsonU32(body, len: len, "\"character\"", klen: 11)
            var ws = Span<usize>(stack: 2)
            let ok: bool = DriverLspUtil.findWordAtPos(docBuf, docLen: docLen, targetLine: ln, targetChar: ch, &ws)
            DriverLspExt.handleCompletion(id: id, docBuf, docLen: docLen, pLo: ok ? ws[0] : 0, pHi: ok ? ws[1] : 0)
            return true
        }
        if DriverLspUtil.findSubstr(body, len: len, "textDocument/rename", plen: 19) != 0xFFFF_FFFF {
            let ln: u32 = DriverLspUtil.extractJsonU32(body, len: len, "\"line\"", klen: 6)
            let ch: u32 = DriverLspUtil.extractJsonU32(body, len: len, "\"character\"", klen: 11)
            var ws = Span<usize>(stack: 2)
            var ns = Span<usize>(stack: 2)
            if DriverLspUtil.findWordAtPos(docBuf, docLen: docLen, targetLine: ln, targetChar: ch, &ws)
                && DriverLspUtil.findJsonStringVal(body, len: len, "\"newName\"", klen: 9, &ns)
            {
                DriverLspExt.handleRename(id: id, docBuf, docLen: docLen, uriBuf, uriLen: uriLen, wLo: ws[0], wHi: ws[1], body, newLo: ns[0], newHi: ns[1])
            } else {
                DriverLspUtil.sendIdReply(id: id, "null")
            }
            return true
        }
        if DriverLspUtil.findSubstr(body, len: len, "textDocument/codeLens", plen: 21) != 0xFFFF_FFFF {
            DriverLspExt.handleCodeLens(id: id, docBuf, docLen: docLen)
            return true
        }
        false
    }

    private static fun dispatchRequest(
        id: u32, _ body: Span<u8>, len: usize, _ docBuf: Span<u8>, docLen: usize, _ uriBuf: Span<u8>, uriLen: usize
    ) {
        if DriverLsp.dispatchLsp13(id: id, body, len: len, docBuf, docLen: docLen, uriBuf, uriLen: uriLen) {
            return
        }
        if DriverLspUtil.findSubstr(body, len: len, "textDocument/hover", plen: 18) != 0xFFFF_FFFF {
            DriverLsp.handleHover(id: id, body, reqLen: len, docBuf, docLen: docLen)
        } else if DriverLspUtil.findSubstr(body, len: len, "textDocument/definition", plen: 23) != 0xFFFF_FFFF {
            DriverLsp.handleDefinition(id: id, body, reqLen: len, docBuf, docLen: docLen, uriBuf, uriLen: uriLen)
        } else if DriverLspUtil.findSubstr(body, len: len, "textDocument/formatting", plen: 23) != 0xFFFF_FFFF {
            DriverLspExt.handleFormatting(id: id, docBuf, docLen: docLen)
        } else if DriverLspUtil.findSubstr(body, len: len, "documentSymbol", plen: 14) != 0xFFFF_FFFF {
            DriverLsp.handleDocumentSymbol(id: id, docBuf, docLen: docLen)
        } else if id != 0 {
            DriverLspUtil.sendIdReply(id: id, "null")
        }
    }

    private static fun isMethod(_ body: Span<u8>, len: usize, _ mName: Str, mLen: usize) -> bool {
        var r = Span<usize>(stack: 2)
        guard DriverLspUtil.findJsonStringVal(body, len: len, "\"method\"", klen: 8, &r) else { return false }
        let lo: usize = r[0]
        let hi: usize = r[1]
        guard hi > lo && (hi -% lo) == mLen && hi <= body.count else { return false }
        let mp = mName as *u8
        for i in 0..mLen {
            if body[lo +% i] != mp[i] {
                return false
            }
        }
        true
    }

    private static fun handleMsg(
        _ body: Span<u8>, len: usize, docBuf: inout Span<u8>, docLen: inout Span<usize>,
        uriBuf: inout Span<u8>, uriLen: inout Span<usize>
    ) -> bool {
        let id: u32 = DriverLspUtil.extractJsonU32(body, len: len, "\"id\"", klen: 4)
        if DriverLsp.isMethod(body, len: len, "initialize", mLen: 10) {
            DriverLspUtil.sendIdReply(id: id, "{\"capabilities\":{\"textDocumentSync\":1,\"hoverProvider\":true,\"definitionProvider\":true,\"completionProvider\":{\"triggerCharacters\":[\".\",\":\"]},\"renameProvider\":true,\"codeLensProvider\":{\"resolveProvider\":false},\"documentFormattingProvider\":true,\"documentSymbolProvider\":true},\"serverInfo\":{\"name\":\"al lsp\",\"version\":\"1.3\"}}")
            return true
        }
        if DriverLsp.isMethod(body, len: len, "shutdown", mLen: 8) {
            DriverLspUtil.sendIdReply(id: id, "null")
            return true
        }
        if DriverLsp.isMethod(body, len: len, "exit", mLen: 4) {
            return false
        }
        if DriverLsp.isMethod(body, len: len, "textDocument/didOpen", mLen: 20)
            || DriverLsp.isMethod(body, len: len, "textDocument/didChange", mLen: 22)
        {
            DriverLsp.handleDidOpenOrChange(body, len: len, &docBuf, &docLen, &uriBuf, &uriLen)
            return true
        }
        DriverLsp.dispatchRequest(id: id, body, len: len, docBuf, docLen: docLen[0], uriBuf, uriLen: uriLen[0])
        true
    }

    /// Runs the `al` LSP 3.17 JSON-RPC stdio server loop.
    pub static fun run() -> i32 {
        var body = Span<u8>(heap: 262_144)
        var docBuf = Span<u8>(heap: 65_536)
        var docLen = Span<usize>(stack: 1)
        var uriBuf = Span<u8>(stack: 512)
        var uriLen = Span<usize>(stack: 1)
        for _msg in 0..100_000 {
            let n: usize = DriverLsp.readContentLength()
            if n == 0 || n > body.count || !DriverLsp.readExactStdin(&body, count: n) {
                return 0
            }
            if !DriverLsp.handleMsg(body, len: n, &docBuf, &docLen, &uriBuf, &uriLen) {
                return 0
            }
        }
        0
    }
}
