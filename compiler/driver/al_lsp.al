/// `al` LSP 3.17 JSON-RPC Stdio Server (`al lsp 2.0`, BSOTA-27 `t817`).
///
/// Powered by the unified `DiagBag` IR: real single-file parse, `driverCheckModule` (including
/// `E0419`/`E0420` target gating & `E0102` ownership), `H_iface`/`H_body` early-cutoff live
/// `SpecVerifier` + `WitnessReport` counterexamples on `didChange`/`didSave`, `DriverLintDir`
/// lint rules, and `textDocument/codeAction` `MachineApplicable` quick-fixes.
mod compiler.driver.al_lsp
use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.checker.target_prop
use compiler.driver.al1_driver
use compiler.driver.al_fs
use compiler.driver.al_lint_dir
use compiler.driver.al_lsp_ext
use compiler.driver.al_lsp_util
use compiler.lexer.lexer
use compiler.lint.diag_bag
use compiler.lint.diag_codes
use compiler.lint.diag_fmt
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_target
use compiler.verify.checker_diag
use compiler.verify.ownership_stmts
use compiler.verify.spec_verify
use compiler.verify.witness_report
extern "C" fun read(_ fd: i32, _ buf: Str, _ count: usize) -> i64
/// Stdio JSON-RPC 2.0 language server dispatcher (`al lsp 2.0`).
pub struct DriverLsp {
    private static fun readExactStdin(buf: inout Span<u8>, count: usize) -> bool {
        var got: usize = 0
        while got < count && got < buf.count limit count +% 1 {
            let sl: Span<u8> = buf[got..count]
            let nu = read(0, sl.ptr, sl.count) as u64
            if nu == 0 || nu >= 0x8000_0000_0000_0000 { return false }
            got +%= (nu as usize)
        }
        got == count
    }
    private static fun readContentLength() -> usize {
        var line = Span<u8>(stack: 512)
        var contentLen: usize = 0
        for _hdr in 0..64 {
            var n: usize = 0
            while n < 511 limit 512 {
                var ch = Span<u8>(stack: 1)
                if (read(0, ch.ptr, 1) as u64) != 1 { return 0 }
                if ch[0] == '\n' { break }
                if ch[0] != '\r' { line[n] = ch[0]
                    n +%= 1 }
            }
            if n == 0 { return contentLen }
            if DriverLspUtil.starts(line, at: 0, to: n, "Content-Length:", len: 15) {
                var i: usize = DriverLspUtil.trimL(line, from: 15, to: n)
                var v: usize = 0
                while i < n && line[i] >= '0' && line[i] <= '9' limit 24 { v = v *% 10 +% ((line[i] -% '0') as usize)
                    i +%= 1 }
                contentLen = v
            }
        }
        contentLen
    }
    private static fun pushTokDiag(
        sevCode: u64, fid: u32, _ src: Span<u8>, spanInfo: u64, _ msg: Span<u8>, _ help: Span<u8>,
        records: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>
    ) -> u32 {
        var loc = Span<usize>(stack: 4)
        DiagFmt.locateLineCol(src, byteOff: (spanInfo >> 32) as usize, &loc)
        DiagBag.push(severity: (sevCode >> 32) as u32, codeNum: (sevCode & 0xFFFF_FFFF) as u32, fileId: fid, line: loc[0] as u32, col: loc[1] as u32, spanLen: (spanInfo & 0xFFFF_FFFF) as u32, msg, help, &records, &text, &meta)
    }
    private static fun pushParseDiag(
        fid: u32, _ src: Span<u8>, _ toks: Span<u64>, tn: usize, errTokPlus1: u32,
        records: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>
    ) {
        var ti: usize = errTokPlus1 > 0 ? ((errTokPlus1 -% 1) as usize) : 0
        if ti >= 2 && ti < tn && AstArena.tokenMatches(src, toks[ti -% 2], b"mut") { ti = ti -% 2 }
        var off: usize = src.count
        var len: usize = 1
        var isLegacy = false
        var isMut = false
        if ti < tn && tokenKind(toks[ti]) != 0 {
            off = tokenOffset(toks[ti])
            len = tokenLength(toks[ti])
            isMut = AstArena.tokenMatches(src, toks[ti], b"mut")
            isLegacy = isMut || AstArena.tokenMatches(src, toks[ti], b"move")
        }
        let kind: u32 = isLegacy ? 3 : 2
        let sp: u64 = ((off as u64) << 32) | ((len as u64) & 0xFFFF_FFFF)
        let rIdx: u32 = DriverLsp.pushTokDiag(sevCode: kind as u64, fid: fid, src, spanInfo: sp, DiagCodes.errorMessage(kind), DiagCodes.errorHelp(kind), &records, &text, &meta)
        if isLegacy && rIdx != 0xFFFF_FFFF {
            var loc = Span<usize>(stack: 4)
            DiagFmt.locateLineCol(src, byteOff: off, &loc)
            DiagBag.attachFix(recIdx: rIdx, fixLine: loc[0] as u32, fixCol: loc[1] as u32, fixLen: len as u32, isMut ? b"var" : b"consume", &records, &text, &meta)
        }
    }

    private static fun checkFnIntoBag(
        metaPack: u64, _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>, _ syms: Span<u64>,
        fnPack: u64, records: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>
    ) {
        let fid = (metaPack & 0xFFFF) as u32
        let runVerify: bool = ((metaPack >> 16) & 1) != 0
        let symCnt = (metaPack >> 32) as u32
        let modRoot = (fnPack >> 32) as u32
        let fnNode = (fnPack & 0xFFFF_FFFF) as u32
        let fnTok = AstArena.nodeToken(ast, fnNode) as usize
        let fSp: u64 = fnTok < toks.count ? (((tokenOffset(toks[fnTok]) as u64) << 32) | ((tokenLength(toks[fnTok]) as u64) & 0xFFFF_FFFF)) : 1
        if OwnershipStmts.checkFunction(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode, ownerToken: 0xFFFF_FFFF) > 0 {
            let _r0: u32 = DriverLsp.pushTokDiag(sevCode: 102, fid: fid, src, spanInfo: fSp, DiagCodes.errorMessage(5), DiagCodes.errorHelp(5), &records, &text, &meta)
        }
        if runVerify {
            var sRep = Span<u32>(stack: 8)
            if SpecVerifier.verifyFunctionSpecWithRoot(src, toks, ast, ext, moduleRoot: modRoot, functionNode: fnNode, &sRep) > 0 {
                let r1: u32 = DriverLsp.pushTokDiag(sevCode: 201, fid: fid, src, spanInfo: fSp, DiagCodes.errorMessage(10), DiagCodes.errorHelp(10), &records, &text, &meta)
                var wBuf = Span<u8>(stack: 1024)
                let wLen: usize = WitnessReport.formatFnWitnessCompact(src, toks, ast, ext, fnNode: fnNode, &wBuf)
                if wLen > 0 && wLen <= wBuf.count { DiagBag.attachWitness(recIdx: r1, wBuf[0..wLen], &records, &text, &meta) }
            }
        }
        var cOut = Span<u32>(stack: 64)
        let cCnt: usize = CheckerDiag.collectFunctionErrTokens(src, toks, ast, ext, syms, symbolCount: symCnt, fIdx: 0, functionNode: fnNode, &cOut)
        for ci in 0..cCnt {
            let ct = cOut[ci +% 1] as usize
            if ct < toks.count {
                let sp: u64 = ((tokenOffset(toks[ct]) as u64) << 32) | ((tokenLength(toks[ct]) as u64) & 0xFFFF_FFFF)
                let _r2: u32 = DriverLsp.pushTokDiag(sevCode: 100, fid: fid, src, spanInfo: sp, DiagCodes.errorMessage(0), DiagCodes.errorHelp(0), &records, &text, &meta)
            }
        }
    }

    private static fun findKwSpan(_ src: Span<u8>, _ toks: Span<u64>, _ kw: Span<u8>) -> u64 {
        for i in 0..toks.count {
            if tokenKind(toks[i]) == 0 { break }
            if AstArena.tokenMatches(src, toks[i], kw) { return ((tokenOffset(toks[i]) as u64) << 32) | ((tokenLength(toks[i]) as u64) & 0xFFFF_FFFF) }
        }
        1
    }

    private static fun locateLintSpanLsp(_ src: Span<u8>, _ toks: Span<u64>, mask: u32) -> u64 {
        if (mask & 2) != 0 { return DriverLsp.findKwSpan(src, toks, b"total") }
        if (mask & 16) != 0 { return DiagCodes.locateComplexFunSpan(src, toks) }
        if (mask & 2048) != 0 { return DriverLsp.findKwSpan(src, toks, b"fun") }
        1
    }

    private static fun pushLintIntoBag(
        fid: u32, _ src: Span<u8>, _ toks: Span<u64>, records: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>
    ) {
        let rawMask: u64 = DriverLintDir.lintModuleHonoringDirectives(src, toks, maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false)
        let mask = rawMask as u32
        if mask == 0 { return }
        let sp: u64 = DriverLsp.locateLintSpanLsp(src, toks, mask: mask)
        var ruleBuf = Span<u8>(stack: 128)
        let rLen: usize = DriverLintDir.formatLintMask(mask, &ruleBuf)
        let codeSl: Span<u8> = DiagCodes.lintCode(mask)
        var codeN: u32 = 0
        for k in 1..codeSl.count { if codeSl[k] >= 48 && codeSl[k] <= 57 { codeN = codeN *% 10 +% ((codeSl[k] -% 48) as u32) } }
        let sevCode: u64 = ((DiagBag.sevWarning as u64) << 32) | ((DiagBag.warnCodeBase +% codeN) as u64)
        let rIdx: u32 = DriverLsp.pushTokDiag(sevCode: sevCode, fid: fid, src, spanInfo: sp != 0 ? sp : 1, rLen > 1 ? ruleBuf[1..rLen] : b"[lint]", DiagCodes.lintHelp(mask), &records, &text, &meta)
        if (mask & 2048) != 0 && rIdx != 0xFFFF_FFFF {
            var loc = Span<usize>(stack: 4)
            DiagFmt.locateLineCol(src, byteOff: (sp >> 32) as usize, &loc)
            DiagBag.attachFix(recIdx: rIdx, fixLine: loc[0] as u32, fixCol: loc[1] as u32, fixLen: 3, b"var", &records, &text, &meta)
        }
    }

    private static fun analyzeParsedModule(
        fid: u32, runVerify: bool, _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>, root: u32,
        records: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>
    ) {
        var syms = Span<u64>(heap: 16_384)
        var symSt = Span<u32>(stack: 4)
        let symCnt: u32 = SemaTable.indexModule(src, toks, ast, ext, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        var rep = Span<u32>(stack: 12)
        rep[10] = TargetProp.encodeCtxMask(TargetProp.allMask())
        let errs: u32 = runVerify ? driverVerifyModule(src, toks, ast, ext, syms, symCnt, root, &rep) : driverCheckModule(src, toks, ast, ext, syms, symCnt, root, &rep)
        if errs > 0 && (rep[9] == SymbolsTarget.diagArchOsMismatch || rep[9] == SymbolsTarget.diagPtrWidthMismatch) {
            let ti = rep[8] as usize
            let sp: u64 = ti < toks.count ? (((tokenOffset(toks[ti]) as u64) << 32) | ((tokenLength(toks[ti]) as u64) & 0xFFFF_FFFF)) : 1
            let _rt: u32 = DriverLsp.pushTokDiag(sevCode: rep[9] as u64, fid: fid, src, spanInfo: sp, SymbolsTarget.diagMessageText(rep[9]), SymbolsTarget.diagHelpText(rep[9]), &records, &text, &meta)
        } else if errs > 0 {
            let dOff = AstArena.nodeA(ast, root) as usize
            let dCnt = AstArena.nodeB(ast, root) as usize
            let mPack: u64 = ((symCnt as u64) << 32) | ((runVerify ? 1 : 0) << 16) | (fid as u64)
            for i in 0..dCnt {
                if dOff +% i >= ext.count { break }
                let d: u32 = ext[dOff +% i]
                if AstArena.nodeKind(ast, d) == AstKind.funDeclaration {
                    DriverLsp.checkFnIntoBag(metaPack: mPack, src, toks, ast, ext, syms, fnPack: ((root as u64) << 32) | (d as u64), &records, &text, &meta)
                }
            }
        }
        DriverLsp.pushLintIntoBag(fid: fid, src, toks, &records, &text, &meta)
    }

    private static fun hasUnbalancedDelims(_ toks: Span<u64>) -> bool {
        var b: i32 = 0
        var p: i32 = 0
        for i in 0..toks.count {
            let k: u8 = tokenKind(toks[i])
            b +%= (k == 33 ? 1 : (k == 34 ? (0 -% 1) : 0))
            p +%= (k == 35 ? 1 : (k == 36 ? (0 -% 1) : 0))
            if b < 0 || p < 0 { return true }
        }
        b != 0 || p != 0
    }
    /// Analyzes `src` into `DiagBag` (parse + `driverCheckModule` + `E0419`/`E0420` + `driverVerifyModule` + `WitnessReport` + `DriverLintDir`).
    pub static fun analyzeSourceToBag(
        _ uri: Span<u8>, _ src: Span<u8>, runVerify: bool,
        records: inout Span<u32>, fileMeta: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>
    ) -> u32 {
        DiagBag.reset(&meta)
        let fid: u32 = DiagBag.addFile(uri, &fileMeta, &text, &meta)
        var toks = Span<u64>(heap: 65_536)
        var scratch = Span<u8>(heap: 16_384)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        if tn == 0 { return 0 }
        var ast = Span<u32>(heap: 131_072)
        var ext = Span<u32>(heap: 131_072)
        var st = Span<u32>(stack: 16)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &st)
        if root == 0 || st[3] != 0 || DriverLsp.hasUnbalancedDelims(toks[0..tn]) {
            DriverLsp.pushParseDiag(fid: fid, src, toks[0..tn], tn: tn, errTokPlus1: st[3], &records, &text, &meta)
            return meta[0]
        }
        DriverLsp.analyzeParsedModule(fid: fid, runVerify: runVerify, src, toks[0..tn], ast, ext, root: root, &records, &text, &meta)
        meta[0]
    }

    /// Runs `analyzeSourceToBag` on `src` and renders a complete SARIF 2.1.0 JSON document into `out`.
    pub static fun renderSourceSarif(_ path: Span<u8>, _ src: Span<u8>, isVerify: bool, out: inout Span<u8>) -> usize {
        var records = Span<u32>(heap: 2560)
        var fileMeta = Span<u32>(stack: 8)
        var text = Span<u8>(heap: 32_768)
        var meta = Span<u32>(stack: 4)
        let _cnt: u32 = DriverLsp.analyzeSourceToBag(path, src, runVerify: isVerify, &records, &fileMeta, &text, &meta)
        DiagBag.renderSarif(records, fileMeta, text, meta, &out)
    }

    private static fun publishBagDiagnostics(
        _ uriBuf: Span<u8>, _ docBuf: Span<u8>, _ lens: Span<usize>,
        records: inout Span<u32>, fMeta: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>, cache: inout Span<u64>
    ) {
        let uri: Span<u8> = uriBuf[0..lens[1]]
        let cnt: u32 = DriverLsp.analyzeSourceToBag(uri, docBuf[0..lens[0]], runVerify: true, &records, &fMeta, &text, &meta)
        cache[3] = cnt == 0 ? 1 : 0
        var out = Span<u8>(heap: 65_536)
        let n: usize = DiagBag.renderLspDiagnostics(uri, records, text, meta, &out)
        DriverLspUtil.sendJson(out, len: n)
    }

    private static fun handleDidOpenOrChange(
        _ buf: Span<u8>, len: usize, isDidChange: bool, docBuf: inout Span<u8>, uriBuf: inout Span<u8>,
        lens: inout Span<usize>, cache: inout Span<u64>,
        records: inout Span<u32>, fMeta: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>
    ) {
        var uSpan = Span<usize>(stack: 2)
        var tSpan = Span<usize>(stack: 2)
        if !DriverLspUtil.findJsonStringVal(buf, len: len, "\"uri\"", klen: 5, &uSpan) { return }
        if !DriverLspUtil.findJsonStringVal(buf, len: len, "\"text\"", klen: 6, &tSpan) { return }
        lens[1] = DriverLspUtil.unescapeJsonText(buf, lo: uSpan[0], hi: uSpan[1], &uriBuf)
        lens[0] = DriverLspUtil.unescapeJsonText(buf, lo: tSpan[0], hi: tSpan[1], &docBuf)
        var hashes = Span<u64>(stack: 2)
        DriverLspExt.hashModuleIfaceAndBody(docBuf[0..lens[0]], &hashes)
        let cutoff: u32 = DriverLspExt.classifyEditCutoff(uriHash: DriverLspExt.fnvHashRange(uriBuf, lo: 0, hi: lens[1]), hIface: hashes[0], hBody: hashes[1], &cache)
        if isDidChange && cutoff == 2 && cache[3] == 1 {
            DiagBag.reset(&meta)
            var out = Span<u8>(stack: 4096)
            let n: usize = DiagBag.renderLspDiagnostics(uriBuf[0..lens[1]], records, text, meta, &out)
            DriverLspUtil.sendJson(out, len: n)
            return
        }
        DriverLsp.publishBagDiagnostics(uriBuf, docBuf, lens, &records, &fMeta, &text, &meta, &cache)
    }

    private static fun handleDocumentSymbol(id: u32, _ doc: Span<u8>, docLen: usize) {
        var out = Span<u8>(heap: 65_536)
        var pos = Span<usize>(stack: 1)
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":[", &out, &pos)
        var cur: usize = 0
        var lineNo: u32 = 0
        var count: u32 = 0
        var nameR = Span<usize>(stack: 2)
        while cur < docLen && count < 512 limit 16_384 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = DriverLspUtil.trimL(doc, from: cur, to: eol)
            let kind: u32 = DriverLspUtil.parseDeclOnLine(doc, lo: lo, hi: eol, isSymbolKind: true, &nameR)
            if kind != 0 {
                if count > 0 { DriverLspUtil.putBytes(",", &out, &pos) }
                DriverLspUtil.putBytes("{\"name\":\"", &out, &pos)
                DriverLspUtil.putRangeJson(doc, lo: nameR[0], hi: nameR[1], &out, &pos)
                DriverLspUtil.putBytes("\",\"kind\":", &out, &pos)
                DriverLspUtil.putU32(kind, &out, &pos)
                DriverLspUtil.putBytes(",\"range\":{\"start\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":0},\"end\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":", &out, &pos)
                DriverLspUtil.putU32(DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: eol), &out, &pos)
                DriverLspUtil.putBytes("}},\"selectionRange\":{\"start\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":", &out, &pos)
                DriverLspUtil.putU32(DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: nameR[0]), &out, &pos)
                DriverLspUtil.putBytes("},\"end\":{\"line\":", &out, &pos)
                DriverLspUtil.putU32(lineNo, &out, &pos)
                DriverLspUtil.putBytes(",\"character\":", &out, &pos)
                DriverLspUtil.putU32(DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: nameR[1]), &out, &pos)
                DriverLspUtil.putBytes("}}}", &out, &pos)
                count +%= 1
            }
            cur = eol < docLen ? (eol +% 1) : docLen
            lineNo +%= 1
        }
        DriverLspUtil.putBytes("]}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    private static fun emitHoverMatch(id: u32, _ doc: Span<u8>, lo: usize, eol: usize, prevDocLo: usize, prevDocHi: usize) {
        var out = Span<u8>(heap: 65_536)
        var pos = Span<usize>(stack: 1)
        let sigHi: usize = (eol > lo && eol -% lo > 8192) ? (lo +% 8192) : eol
        let docHi: usize = (prevDocHi > prevDocLo && prevDocHi -% prevDocLo > 8192) ? (prevDocLo +% 8192) : prevDocHi
        DriverLspUtil.putBytes("{\"jsonrpc\":\"2.0\",\"id\":", &out, &pos)
        DriverLspUtil.putU32(id, &out, &pos)
        DriverLspUtil.putBytes(",\"result\":{\"contents\":{\"kind\":\"markdown\",\"value\":\"```al\\n", &out, &pos)
        DriverLspUtil.putRangeJson(doc, lo: lo, hi: sigHi, &out, &pos)
        DriverLspUtil.putBytes("\\n```", &out, &pos)
        if docHi > prevDocLo { DriverLspUtil.putBytes("\\n\\n", &out, &pos)
            DriverLspUtil.putRangeJson(doc, lo: prevDocLo, hi: docHi, &out, &pos) }
        DriverLspUtil.putBytes("\"}}}", &out, &pos)
        DriverLspUtil.sendJson(out, len: pos[0])
    }

    private static fun handleHover(id: u32, _ req: Span<u8>, reqLen: usize, _ doc: Span<u8>, docLen: usize) {
        var wSpan = Span<usize>(stack: 2)
        if !DriverLspUtil.findWordAtPos(doc, docLen: docLen, targetLine: DriverLspUtil.extractJsonU32(req, len: reqLen, "\"line\"", klen: 6), targetChar: DriverLspUtil.extractJsonU32(req, len: reqLen, "\"character\"", klen: 11), &wSpan) {
            DriverLspUtil.sendIdReply(id: id, "{\"contents\":{\"kind\":\"markdown\",\"value\":\"**al lsp**: verified al module\"}}")
            return
        }
        var cur: usize = 0
        var prevDocLo: usize = 0
        var prevDocHi: usize = 0
        var nameR = Span<usize>(stack: 2)
        while cur < docLen limit 16_384 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = DriverLspUtil.trimL(doc, from: cur, to: eol)
            if DriverLspUtil.starts(doc, at: lo, to: eol, "///", len: 3) {
                prevDocLo = DriverLspUtil.trimL(doc, from: lo +% 3, to: eol)
                prevDocHi = eol
            } else if DriverLspUtil.parseDeclOnLine(doc, lo: lo, hi: eol, isSymbolKind: true, &nameR) != 0 && DriverLspUtil.spanEq(doc, lo1: wSpan[0], hi1: wSpan[1], doc, lo2: nameR[0], hi2: nameR[1]) {
                DriverLsp.emitHoverMatch(id: id, doc, lo: lo, eol: eol, prevDocLo: prevDocLo, prevDocHi: prevDocHi)
                return
            } else { prevDocLo = 0
                prevDocHi = 0 }
            cur = eol < docLen ? (eol +% 1) : docLen
        }
        if DriverLspExt.lookupImportedSymbol(id: id, isHover: true, doc, docLen: docLen, wLo: wSpan[0], wHi: wSpan[1]) { return }
        DriverLspUtil.sendIdReply(id: id, "{\"contents\":{\"kind\":\"markdown\",\"value\":\"**al lsp**: verified al module\"}}")
    }

    private static fun handleDefinition(id: u32, _ req: Span<u8>, reqLen: usize, _ doc: Span<u8>, docLen: usize, _ uriBuf: Span<u8>, uriLen: usize) {
        var wSpan = Span<usize>(stack: 2)
        if !DriverLspUtil.findWordAtPos(doc, docLen: docLen, targetLine: DriverLspUtil.extractJsonU32(req, len: reqLen, "\"line\"", klen: 6), targetChar: DriverLspUtil.extractJsonU32(req, len: reqLen, "\"character\"", klen: 11), &wSpan) {
            DriverLspExt.sendDefinitionResult(id: id, uriBuf, uriLen: uriLen, found: false, defLine: 0, defStartCh: 0, defEndCh: 0)
            return
        }
        var cur: usize = 0
        var ln: u32 = 0
        var nameR = Span<usize>(stack: 2)
        while cur < docLen limit 16_384 {
            let eol: usize = DriverLspUtil.lineEnd(doc, from: cur, to: docLen)
            let lo: usize = DriverLspUtil.trimL(doc, from: cur, to: eol)
            if DriverLspUtil.parseDeclOnLine(doc, lo: lo, hi: eol, isSymbolKind: true, &nameR) != 0 && DriverLspUtil.spanEq(doc, lo1: wSpan[0], hi1: wSpan[1], doc, lo2: nameR[0], hi2: nameR[1]) {
                DriverLspExt.sendDefinitionResult(id: id, uriBuf, uriLen: uriLen, found: true, defLine: ln, defStartCh: DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: nameR[0]), defEndCh: DriverLspUtil.byteOffsetToUtf16Col(doc, lineStart: cur, bytePos: nameR[1]))
                return
            }
            cur = eol < docLen ? (eol +% 1) : docLen
            ln +%= 1
        }
        if DriverLspExt.lookupImportedSymbol(id: id, isHover: false, doc, docLen: docLen, wLo: wSpan[0], wHi: wSpan[1]) { return }
        DriverLspExt.sendDefinitionResult(id: id, uriBuf, uriLen: uriLen, found: false, defLine: 0, defStartCh: 0, defEndCh: 0)
    }

    private static fun dispatchLsp20(
        id: u32, _ body: Span<u8>, len: usize, _ docBuf: Span<u8>, _ uriBuf: Span<u8>, _ lens: Span<usize>,
        _ records: Span<u32>, _ text: Span<u8>, _ meta: Span<u32>
    ) -> bool {
        if DriverLsp.isMethod(body, len: len, "textDocument/codeAction", mLen: 23) {
            var out = Span<u8>(heap: 65_536)
            let n: usize = DiagBag.renderLspCodeActions(reqId: id, uriBuf[0..lens[1]], records, text, meta, &out)
            DriverLspUtil.sendJson(out, len: n)
            return true
        }
        if DriverLsp.isMethod(body, len: len, "textDocument/completion", mLen: 23) {
            var ws = Span<usize>(stack: 2)
            let ok: bool = DriverLspUtil.findWordAtPos(docBuf, docLen: lens[0], targetLine: DriverLspUtil.extractJsonU32(body, len: len, "\"line\"", klen: 6), targetChar: DriverLspUtil.extractJsonU32(body, len: len, "\"character\"", klen: 11), &ws)
            DriverLspExt.handleCompletion(id: id, docBuf, docLen: lens[0], pLo: ok ? ws[0] : 0, pHi: ok ? ws[1] : 0)
            return true
        }
        if DriverLsp.isMethod(body, len: len, "textDocument/rename", mLen: 19) {
            var ws = Span<usize>(stack: 2)
            var ns = Span<usize>(stack: 2)
            if DriverLspUtil.findWordAtPos(docBuf, docLen: lens[0], targetLine: DriverLspUtil.extractJsonU32(body, len: len, "\"line\"", klen: 6), targetChar: DriverLspUtil.extractJsonU32(body, len: len, "\"character\"", klen: 11), &ws) && DriverLspUtil.findJsonStringVal(body, len: len, "\"newName\"", klen: 9, &ns) {
                DriverLspExt.handleRename(id: id, docBuf, docLen: lens[0], uriBuf, uriLen: lens[1], wLo: ws[0], wHi: ws[1], body, newLo: ns[0], newHi: ns[1])
            } else { DriverLspUtil.sendIdReply(id: id, "null") }
            return true
        }
        if DriverLsp.isMethod(body, len: len, "textDocument/codeLens", mLen: 21) { DriverLspExt.handleCodeLens(id: id, docBuf, docLen: lens[0])
            return true }
        false
    }

    private static fun dispatchRequest(
        id: u32, _ body: Span<u8>, len: usize, _ docBuf: Span<u8>, _ uriBuf: Span<u8>, _ lens: Span<usize>,
        _ records: Span<u32>, _ text: Span<u8>, _ meta: Span<u32>
    ) {
        if DriverLsp.dispatchLsp20(id: id, body, len: len, docBuf, uriBuf, lens, records, text, meta) { return }
        if DriverLsp.isMethod(body, len: len, "textDocument/hover", mLen: 18) { DriverLsp.handleHover(id: id, body, reqLen: len, docBuf, docLen: lens[0]) }
        else if DriverLsp.isMethod(body, len: len, "textDocument/definition", mLen: 23) { DriverLsp.handleDefinition(id: id, body, reqLen: len, docBuf, docLen: lens[0], uriBuf, uriLen: lens[1]) }
        else if DriverLsp.isMethod(body, len: len, "textDocument/formatting", mLen: 23) { DriverLspExt.handleFormatting(id: id, docBuf, docLen: lens[0]) }
        else if DriverLsp.isMethod(body, len: len, "textDocument/documentSymbol", mLen: 27) { DriverLsp.handleDocumentSymbol(id: id, docBuf, docLen: lens[0]) }
        else if id != 0 { DriverLspUtil.sendIdReply(id: id, "null") }
    }

    private static fun isMethod(_ body: Span<u8>, len: usize, _ mName: Str, mLen: usize) -> bool {
        var r = Span<usize>(stack: 2)
        guard DriverLspUtil.findJsonStringVal(body, len: len, "\"method\"", klen: 8, &r) else { return false }
        guard r[1] > r[0] && (r[1] -% r[0]) == mLen && r[1] <= body.count else { return false }
        for i in 0..mLen { if body[r[0] +% i] != (mName as *u8)[i] { return false } }
        true
    }

    private static fun handleMsg(
        _ body: Span<u8>, len: usize, docBuf: inout Span<u8>, uriBuf: inout Span<u8>,
        lens: inout Span<usize>, cache: inout Span<u64>,
        records: inout Span<u32>, fMeta: inout Span<u32>, text: inout Span<u8>, meta: inout Span<u32>
    ) -> bool {
        let id: u32 = DriverLspUtil.extractJsonU32(body, len: len, "\"id\"", klen: 4)
        if DriverLsp.isMethod(body, len: len, "initialize", mLen: 10) {
            DriverLspUtil.sendIdReply(id: id, "{\"capabilities\":{\"positionEncoding\":\"utf-16\",\"textDocumentSync\":{\"openClose\":true,\"change\":1,\"save\":{\"includeText\":false}},\"hoverProvider\":true,\"definitionProvider\":true,\"codeActionProvider\":true,\"completionProvider\":{\"triggerCharacters\":[\".\",\":\"]},\"renameProvider\":true,\"codeLensProvider\":{\"resolveProvider\":false},\"documentFormattingProvider\":true,\"documentSymbolProvider\":true},\"serverInfo\":{\"name\":\"al lsp\",\"version\":\"2.0\"}}")
            return true
        }
        if DriverLsp.isMethod(body, len: len, "shutdown", mLen: 8) { DriverLspUtil.sendIdReply(id: id, "null")
            return true }
        if DriverLsp.isMethod(body, len: len, "exit", mLen: 4) { return false }
        let isOpen: bool = DriverLsp.isMethod(body, len: len, "textDocument/didOpen", mLen: 20)
        let isChg: bool = !isOpen && DriverLsp.isMethod(body, len: len, "textDocument/didChange", mLen: 22)
        if isOpen || isChg {
            DriverLsp.handleDidOpenOrChange(body, len: len, isDidChange: isChg, &docBuf, &uriBuf, &lens, &cache, &records, &fMeta, &text, &meta)
            return true
        }
        if DriverLsp.isMethod(body, len: len, "textDocument/didSave", mLen: 20) {
            DriverLsp.publishBagDiagnostics(uriBuf, docBuf, lens, &records, &fMeta, &text, &meta, &cache)
            return true
        }
        DriverLsp.dispatchRequest(id: id, body, len: len, docBuf, uriBuf, lens, records, text, meta)
        true
    }

    /// Runs the `al` LSP 3.17 JSON-RPC stdio server loop (`al lsp 2.0`).
    pub static fun run() -> i32 {
        var body = Span<u8>(heap: 1_048_576)
        var docBuf = Span<u8>(heap: 262_144)
        var uriBuf = Span<u8>(stack: 2048)
        var lens = Span<usize>(stack: 2)
        var cache = Span<u64>(stack: 6)
        var records = Span<u32>(heap: 2560)
        var fMeta = Span<u32>(stack: 8)
        var text = Span<u8>(heap: 32_768)
        var meta = Span<u32>(stack: 4)
        for _msg in 0..400_000 {
            let n: usize = DriverLsp.readContentLength()
            if n == 0 || n > body.count || !DriverLsp.readExactStdin(&body, count: n) { return 0 }
            if !DriverLsp.handleMsg(body, len: n, &docBuf, &uriBuf, &lens, &cache, &records, &fMeta, &text, &meta) { return 0 }
        }
        0
    }
}

test "DriverLsp 2.0 produces line-accurate DiagBag diagnostics, witness, quickfix, and H_iface/H_body cutoff" {
    var records = Span<u32>(stack: 320)
    var fMeta = Span<u32>(stack: 8)
    var text = Span<u8>(heap: 4096)
    var meta = Span<u32>(stack: 4)
    let badSrc: Span<u8> = b"proven mod m\npub fun f(_ a: i64) -> i64 spec {\n    requires a >= 0 && a <= 10\n    ensures result >= 0\n} { a - 20 }\n"
    let cnt: u32 = DriverLsp.analyzeSourceToBag(b"file:///m.al", badSrc, runVerify: true, &records, &fMeta, &text, &meta)
    expect(cnt >= 1 && records[1] == 201 && records[3] == 2 && records[17] > 0)
    var cache = Span<u64>(stack: 6)
    let uriH: u64 = DriverLspExt.fnvHashRange(b"file:///t.al", lo: 0, hi: 12)
    var hA = Span<u64>(stack: 2)
    var hB = Span<u64>(stack: 2)
    DriverLspExt.hashModuleIfaceAndBody(b"mod t\npub fun f(_ x: i32) -> i32 { x +% 1 }\n", &hA)
    DriverLspExt.hashModuleIfaceAndBody(b"\n// comment\nmod t\n\npub fun f(_ x: i32) -> i32 { x +% 1 }\n", &hB)
    expect(DriverLspExt.classifyEditCutoff(uriHash: uriH, hIface: hA[0], hBody: hA[1], &cache) == 0)
    expect(DriverLspExt.classifyEditCutoff(uriHash: uriH, hIface: hB[0], hBody: hB[1], &cache) == 2 && cache[4] == 1)
}
