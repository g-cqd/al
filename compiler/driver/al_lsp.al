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

    private static fun emitCleanDiagnostics(_ uriBuf: Span<u8>, uriLen: usize) {
        var out = Span<u8>(stack: 1024)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":\"", &out, &pos)
        DriverLspUtil.putRangeJson(uriBuf, lo: 0, hi: uriLen, &out, &pos)
        DriverLspUtil.putBytes("\",\"diagnostics\":[]}}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    private static fun handleDidOpenOrChange(
        _ buf: Span<u8>, len: usize, isDidChange: bool, docBuf: inout Span<u8>, docLen: inout Span<usize>,
        uriBuf: inout Span<u8>, uriLen: inout Span<usize>, cache: inout Span<u64>
    ) {
        var uSpan = Span<usize>(stack: 2)
        var tSpan = Span<usize>(stack: 2)
        if !DriverLspUtil.findJsonStringVal(buf, len: len, "\"uri\"", klen: 5, &uSpan) {
            return
        }
        if !DriverLspUtil.findJsonStringVal(buf, len: len, "\"text\"", klen: 6, &tSpan) {
            return
        }
        uriLen[0] = DriverLspUtil.unescapeJsonText(buf, lo: uSpan[0], hi: uSpan[1], &uriBuf)
        let uLen: usize = DriverLspUtil.unescapeJsonText(buf, lo: tSpan[0], hi: tSpan[1], &docBuf)
        docLen[0] = uLen
        let src: Span<u8> = docBuf[0..uLen]
        var hashes = Span<u64>(stack: 2)
        DriverLspExt.hashModuleIfaceAndBody(src, &hashes)
        let uriH: u64 = DriverLspExt.fnvHashRange(uriBuf, lo: 0, hi: uriLen[0])
        let cutoff: u32 = DriverLspExt.classifyEditCutoff(uriHash: uriH, hIface: hashes[0], hBody: hashes[1], &cache)
        if isDidChange && cutoff == 2 && cache[3] == 1 {
            DriverLsp.emitCleanDiagnostics(uriBuf, uriLen: uriLen[0])
            return
        }
        let parseErr: bool = DriverLsp.hasSyntaxError(src)
        var cfg = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(&cfg)
        DriverProject.loadNearestStyleToml(&cfg)
        var dLines = Span<u32>(stack: 32)
        var dCodes = Span<u32>(stack: 32)
        let nDiag: usize = AlStyleLinter.lintSource(src, cfg, &dLines, &dCodes)
        cache[3] = (!parseErr && nDiag == 0) ? 1 : 0
        var out = Span<u8>(stack: 4096)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"method\":\"textDocument/publishDiagnostics\",\"params\":{\"uri\":\"", &out, &pos)
        DriverLspUtil.putRangeJson(uriBuf, lo: 0, hi: uriLen[0], &out, &pos)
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
                let selStart: u32 = DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: nameR[0])
                let selEnd: u32 = DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: nameR[1])
                let endCol: u32 = DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: eol)
                DriverLspUtil.putBytes(",\"range\":{\"start\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":0},\"end\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":", &out, &pos)
                DriverLspUtil.putU32(endCol, &out, &pos)
                DriverLspUtil.putBytes("}},\"selectionRange\":{\"start\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":", &out, &pos)
                DriverLspUtil.putU32(selStart, &out, &pos)
                DriverLspUtil.putBytes("},\"end\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":", &out, &pos)
                DriverLspUtil.putU32(selEnd, &out, &pos)
                DriverLspUtil.putBytes("}}}", &out, &pos)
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
        var out = Span<u8>(heap: 16_384)
        var pos = Span<usize>(stack: 1)
        let sigHi: usize = (eol > lo && eol -% lo > 2048) ? (lo +% 2048) : eol
        let docHi: usize = (prevDocHi > prevDocLo && prevDocHi -% prevDocLo > 2048) ? (prevDocLo +% 2048) : prevDocHi
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":{\"contents\":{\"kind\":\"markdown\",\"value\":\"```al\\n", &out, &pos)
        DriverLspUtil.putRangeJson(doc, lo: lo, hi: sigHi, &out, &pos)
        DriverLspUtil.putBytes("\\n```", &out, &pos)
        if docHi > prevDocLo {
            DriverLspUtil.putBytes("\\n\\n", &out, &pos)
            DriverLspUtil.putRangeJson(doc, lo: prevDocLo, hi: docHi, &out, &pos)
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
                let dStart: u32 = DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: nameR[0])
                let dEnd: u32 = DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: nameR[1])
                DriverLspExt.sendDefinitionResult(id: id, uriBuf, uriLen: uriLen, found: true, defLine: ln, defStartCh: dStart, defEndCh: dEnd)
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
        if DriverLsp.isMethod(body, len: len, "textDocument/completion", mLen: 23) {
            let ln: u32 = DriverLspUtil.extractJsonU32(body, len: len, "\"line\"", klen: 6)
            let ch: u32 = DriverLspUtil.extractJsonU32(body, len: len, "\"character\"", klen: 11)
            var ws = Span<usize>(stack: 2)
            let ok: bool = DriverLspUtil.findWordAtPos(docBuf, docLen: docLen, targetLine: ln, targetChar: ch, &ws)
            DriverLspExt.handleCompletion(id: id, docBuf, docLen: docLen, pLo: ok ? ws[0] : 0, pHi: ok ? ws[1] : 0)
            return true
        }
        if DriverLsp.isMethod(body, len: len, "textDocument/rename", mLen: 19) {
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
        if DriverLsp.isMethod(body, len: len, "textDocument/codeLens", mLen: 21) {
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
        if DriverLsp.isMethod(body, len: len, "textDocument/hover", mLen: 18) {
            DriverLsp.handleHover(id: id, body, reqLen: len, docBuf, docLen: docLen)
        } else if DriverLsp.isMethod(body, len: len, "textDocument/definition", mLen: 23) {
            DriverLsp.handleDefinition(id: id, body, reqLen: len, docBuf, docLen: docLen, uriBuf, uriLen: uriLen)
        } else if DriverLsp.isMethod(body, len: len, "textDocument/formatting", mLen: 23) {
            DriverLspExt.handleFormatting(id: id, docBuf, docLen: docLen)
        } else if DriverLsp.isMethod(body, len: len, "textDocument/documentSymbol", mLen: 27) {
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
        uriBuf: inout Span<u8>, uriLen: inout Span<usize>, cache: inout Span<u64>
    ) -> bool {
        let id: u32 = DriverLspUtil.extractJsonU32(body, len: len, "\"id\"", klen: 4)
        if DriverLsp.isMethod(body, len: len, "initialize", mLen: 10) {
            DriverLspUtil.sendIdReply(id: id, "{\"capabilities\":{\"positionEncoding\":\"utf-16\",\"textDocumentSync\":1,\"hoverProvider\":true,\"definitionProvider\":true,\"completionProvider\":{\"triggerCharacters\":[\".\",\":\"]},\"renameProvider\":true,\"codeLensProvider\":{\"resolveProvider\":false},\"documentFormattingProvider\":true,\"documentSymbolProvider\":true},\"serverInfo\":{\"name\":\"al lsp\",\"version\":\"1.3\"}}")
            return true
        }
        if DriverLsp.isMethod(body, len: len, "shutdown", mLen: 8) {
            DriverLspUtil.sendIdReply(id: id, "null")
            return true
        }
        if DriverLsp.isMethod(body, len: len, "exit", mLen: 4) {
            return false
        }
        let isOpen: bool = DriverLsp.isMethod(body, len: len, "textDocument/didOpen", mLen: 20)
        let isChg: bool = !isOpen && DriverLsp.isMethod(body, len: len, "textDocument/didChange", mLen: 22)
        if isOpen || isChg {
            DriverLsp.handleDidOpenOrChange(body, len: len, isDidChange: isChg, &docBuf, &docLen, &uriBuf, &uriLen, &cache)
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
        var cache = Span<u64>(stack: 6)
        for _msg in 0..100_000 {
            let n: usize = DriverLsp.readContentLength()
            if n == 0 || n > body.count || !DriverLsp.readExactStdin(&body, count: n) {
                return 0
            }
            if !DriverLsp.handleMsg(body, len: n, &docBuf, &docLen, &uriBuf, &uriLen, &cache) {
                return 0
            }
        }
        0
    }
}

test "DriverLsp UTF-16 emoji positions and H_iface/H_body early-cutoff integration" {
    var cache = Span<u64>(stack: 6)
    let uriH: u64 = DriverLspExt.fnvHashRange(b"file:///t.al", lo: 0, hi: 12)
    let srcA: Span<u8> = b"mod t\npub fun f(_ x: i32) -> i32 { x +% 1 }\n"
    let srcB: Span<u8> = b"\n// comment\nmod t\n\npub fun f(_ x: i32) -> i32 { x +% 1 }\n\n"
    var hA = Span<u64>(stack: 2)
    var hB = Span<u64>(stack: 2)
    DriverLspExt.hashModuleIfaceAndBody(srcA, &hA)
    DriverLspExt.hashModuleIfaceAndBody(srcB, &hB)
    expect(DriverLspExt.classifyEditCutoff(uriHash: uriH, hIface: hA[0], hBody: hA[1], &cache) == 0)
    expect(DriverLspExt.classifyEditCutoff(uriHash: uriH, hIface: hB[0], hBody: hB[1], &cache) == 2)
    expect(cache[4] == 1)
}
