/// Pure Zero-POSIX Unified Frontend Single-Source-of-Truth (`DriverFrontend`, `BSOTA-46 W61-1`, `t920`/`t971`).
///
/// Shared identically by CLI `al` (`DriverDerive`), `DriverTpde.compileModuleToWasm`, and the in-browser
/// WebAssembly compiler (`al_playground_wasm.al`) — ZERO POSIX imports, 100% `wasm32`-clean, C11-seed-safe:
/// 1. Complete 15-synthesizer pre-AST expansion (`expandEligibleInPool` / `expandAll`) + trailing `$0` closure sugar.
/// 2. Canonical 14-rule `al lint` (`ruleMask = 16383`, `W0001`–`W0214`) with dynamic >2 KiB token sizing.
/// 3. Single-module `checkVerifyReport` with exact `E0101`/`E0102`/`E0301`/`E0201` codes & `DiagFmt` snippets.
/// 4. Zero-LLVM `compileSingleToWasm` (`expandAll` -> `lex` -> `parse` -> `sema` -> `LlvmBinEmit` -> `TpdeWasm32Enc`).
proven mod compiler.driver.al_frontend

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.driver.al_derive
use compiler.emit.llvm_bin
use compiler.hir.hir_arena
use compiler.hir.hir_lower
use compiler.hir.hir_pretty
use compiler.hir.hir_types
use compiler.lexer.lexer
use compiler.lexer.token
use compiler.lint.diag_codes
use compiler.lint.diag_fmt
use compiler.lint.formatter
use compiler.lint.linter
use compiler.sema.symbols
use compiler.tpde.wasm32
use compiler.verify.checker

/// Pure zero-POSIX compiler frontend shared by CLI `DriverDerive`, `DriverTpde`, and `PlaygroundWasm`.
pub struct DriverFrontend {
    /// Canonical active default lint rule mask (`14` rules: `W0001`–`W0214`).
    pub static var defaultLintMask: u64 spec { effects no_alloc, no_recursion } { 16383 }

    private static fun putB(_ b: u8, pos: inout Span<usize>, out: inout Span<u8>) spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if pos[0] < out.count { out[pos[0]] = b
            pos[0] +%= 1 }
    }
    private static fun putS(_ s: Span<u8>, pos: inout Span<usize>, out: inout Span<u8>) spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        for i in 0..s.count { DriverFrontend.putB(s[i], &pos, &out) }
    }
    private static fun putU64(_ v0: u64, pos: inout Span<usize>, out: inout Span<u8>) spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        if v0 == 0 { DriverFrontend.putB('0', &pos, &out)
            return }
        var buf = Span<u8>(stack: 24)
        var n: usize = 0
        var v: u64 = v0
        while v != 0 limit 24 { buf[n] = '0' +% ((v % 10) as u8)
            n +%= 1
            v = v / 10 }
        while n > 0 limit 24 { n -%= 1
            DriverFrontend.putB(buf[n], &pos, &out) }
    }

    private static fun isIdentByte(_ b: u8) -> bool spec { effects no_alloc, no_recursion } {
        (b >= 'a' && b <= 'z') || (b >= 'A' && b <= 'Z') || (b >= '0' && b <= '9') || b == '_'
    }
    private static fun blockHasDollarArg(_ src: Span<u8>, from bracePos: usize, outEnd: inout Span<usize>) -> bool
    spec { effects no_alloc, no_recursion; requires outEnd.count >= 1 } {
        var depth: u32 = 0
        var hasDollar = false
        var i: usize = bracePos
        while i < src.count limit 65_536 {
            let b: u8 = src[i]
            if b == '{' { depth +%= 1 }
            else if b == '}' {
                if depth <= 1 { outEnd[0] = i
                    return hasDollar }
                depth -%= 1
            } else if b == '$' && i +% 1 < src.count && src[i +% 1] >= '0' && src[i +% 1] <= '9' { hasDollar = true }
            i +%= 1
        }
        false
    }
    private static fun prevNonWsIsEmptyParen(_ out: Span<u8>, len: usize) -> bool spec { effects no_alloc, no_recursion } {
        var k: usize = len
        while k > 0 limit 64 {
            k -%= 1
            let c: u8 = out[k]
            if c != ' ' && c != '\t' { return c == '(' }
        }
        false
    }
    private static fun skipWsHoriz(_ src: Span<u8>, from i0: usize) -> usize spec { effects no_alloc, no_recursion } {
        var j: usize = i0
        while j < src.count && (src[j] == ' ' || src[j] == '\t') limit 256 { j +%= 1 }
        j
    }

    private static fun copyQuotedLit(_ src: Span<u8>, from i0: usize, pos: inout Span<usize>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion; requires pos.count >= 1 } {
        var i: usize = i0
        DriverFrontend.putB(src[i], &pos, &out)
        i +%= 1
        while i < src.count limit 65_536 {
            let c: u8 = src[i]
            DriverFrontend.putB(c, &pos, &out)
            i +%= 1
            if c == '\\' && i < src.count { DriverFrontend.putB(src[i], &pos, &out)
                i +%= 1 }
            else if c == '"' { break }
        }
        i
    }

    /// Rewrites trailing shorthand closures `callee(args) { ... $0 ... }` into `callee(args, { ... $0 ... })`
    /// so `ExprSugarSynth` expands them identically to inline closures (`F-11`).
    private static fun rewriteTrailingClosures(_ src: Span<u8>, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        var hasDollar = false
        for i in 0..src.count { if src[i] == '$' { hasDollar = true
            break } }
        if !hasDollar { return 0 }
        var pos = Span<usize>(stack: 1)
        var bEnd = Span<usize>(stack: 1)
        var changed = false
        var i: usize = 0
        while i < src.count limit 262_144 {
            let b: u8 = src[i]
            if b == '"' { i = DriverFrontend.copyQuotedLit(src, from: i, &pos, &out)
                continue }
            if b == ')' {
                let nb: usize = DriverFrontend.skipWsHoriz(src, from: i +% 1)
                if nb < src.count && src[nb] == '{' && DriverFrontend.blockHasDollarArg(src, from: nb, &bEnd) {
                    if !DriverFrontend.prevNonWsIsEmptyParen(out, len: pos[0]) { DriverFrontend.putS(b", ", &pos, &out) }
                    for k in nb..(bEnd[0] +% 1) { DriverFrontend.putB(src[k], &pos, &out) }
                    DriverFrontend.putB(')', &pos, &out)
                    changed = true
                    i = bEnd[0] +% 1
                    continue
                }
            }
            DriverFrontend.putB(b, &pos, &out)
            i +%= 1
        }
        changed ? pos[0] : 0
    }

    private static fun copyOut(_ src: Span<u8>, off: usize, len: usize, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } {
        if len == 0 || off +% len > src.count || len > out.count { return 0 }
        for i in 0..len { out[i] = src[off +% i] }
        len
    }

    /// Runs the COMPLETE 15-synthesizer pre-AST expansion chain (`DriverDerive.expandEligibleInPool`) on a single module `rawSrc` into `out` (`0` = unchanged or error).
    pub static fun expandAll(_ rawSrc: Span<u8>, out: inout Span<u8>) -> usize {
        if rawSrc.count == 0 { return 0 }
        var trBuf = Span<u8>.allocate(count: rawSrc.count +% 256)
        defer { trBuf.deallocate() }
        let trLen: usize = DriverFrontend.rewriteTrailingClosures(rawSrc, &trBuf)
        let effSrc: Span<u8> = trLen > 0 ? trBuf[0..trLen] : rawSrc
        if DriverDerive.scanFileFlags(modeCode: 6, effSrc, off: 0, len: effSrc.count) == 0 {
            return DriverFrontend.copyOut(effSrc, off: 0, len: trLen, &out)
        }
        var pool = Span<u8>.allocate(count: effSrc.count *% 8 +% 131_072)
        defer { pool.deallocate() }
        for i in 0..effSrc.count { pool[i] = effSrc[i] }
        var meta = Span<u32>(stack: 4)
        meta[1] = effSrc.count as u32
        var order = Span<u32>(stack: 2)
        var errOut = Span<u32>(stack: 4)
        let ok: bool = DriverDerive.expandEligibleInPool(modeCode: 6, fileCount: 1, order, &pool, &meta, &errOut)
        if ok && meta[0] != 0 {
            let n: usize = DriverFrontend.copyOut(pool, off: meta[0] as usize, len: meta[1] as usize, &out)
            if n > 0 { return n }
        }
        DriverFrontend.copyOut(effSrc, off: 0, len: trLen, &out)
    }

    private static fun lintRuleName(_ bit: u32) -> Span<u8> spec { effects no_alloc, no_recursion } {
        switch bit {
            case 1 { b"file_length" } case 2 { b"redundant_total" } case 4 { b"parameter_count" }
            case 8 { b"function_body_length" } case 16 { b"cyclomatic_complexity" } case 32 { b"naming_convention" }
            case 64 { b"redundant_type_cast" } case 128 { b"redundant_protocol_derive" } case 256 { b"redundant_inline_dit" }
            case 512 { b"compiler_seed_unsafe" } case 1024 { b"inline_budget_explosion" } case 2048 { b"prefer_computed_property" }
            case 4096 { b"write_only_private_field" } default { b"insecure_prng_in_crypto_context" }
        }
    }

    private static fun formatLintMask(_ mask: u64, out: inout Span<u8>) -> u32 {
        var pos = Span<usize>(stack: 1)
        if mask == 0 {
            DriverFrontend.putS(b"al lint: 0 violations (all 14 rules pass)\n", &pos, &out)
            return (pos[0] as u32) & 0xFFFF
        }
        DriverFrontend.putS(b"al lint: violations [", &pos, &out)
        var cnt: u32 = 0
        for sh in 0..14 {
            let bit: u32 = 1 << (sh as u32)
            if (mask & (bit as u64)) == 0 { continue }
            if cnt > 0 { DriverFrontend.putS(b", ", &pos, &out) }
            DriverFrontend.putS(DiagCodes.lintCode(bit), &pos, &out)
            DriverFrontend.putB(':', &pos, &out)
            DriverFrontend.putS(DriverFrontend.lintRuleName(bit), &pos, &out)
            cnt +%= 1
        }
        DriverFrontend.putS(b"] (mask=", &pos, &out)
        DriverFrontend.putU64(mask, &pos, &out)
        DriverFrontend.putS(b")\n= help: ", &pos, &out)
        DriverFrontend.putS(DiagCodes.lintHelp(mask as u32), &pos, &out)
        DriverFrontend.putB('\n', &pos, &out)
        ((cnt & 0xFFFF) << 16) | ((pos[0] as u32) & 0xFFFF)
    }

    /// Formats canonical 14-rule (`ruleMask = 16383`, `W0001`–`W0214`) lint summary into `out` and returns `(violationCount << 16) | outBytes`.
    pub static fun lintAndFormatSummary(_ src: Span<u8>, out: inout Span<u8>) -> u32 {
        var scr = Span<u8>(stack: 32)
        if src.count <= 2048 {
            var toks = Span<u64>(stack: 2048)
            let tn: usize = lexTokenize(src, &toks, &scr)
            return DriverFrontend.formatLintMask(SelfHostLinter.lintModule(src, toks[0..tn]) & DriverFrontend.defaultLintMask, &out)
        }
        var hToks = Span<u64>.allocate(count: src.count +% 256)
        defer { hToks.deallocate() }
        let tn: usize = lexTokenize(src, &hToks, &scr)
        DriverFrontend.formatLintMask(SelfHostLinter.lintModule(src, hToks[0..tn]) & DriverFrontend.defaultLintMask, &out)
    }

    private static fun subcodeKind(_ sub: u32) -> u32 spec { effects no_alloc, no_recursion } {
        if sub == 101 || sub == 106 { return 4 }
        if sub == 107 { return 5 }
        if sub == 1 { return 6 }
        if sub >= 2 && sub <= 4 { return 7 }
        sub == 105 ? 8 : 10
    }

    private static fun renderVerifyFailure(_ src: Span<u8>, _ toks: Span<u64>, _ rep: Span<u32>, pos: inout Span<usize>, out: inout Span<u8>) {
        let sub: u32 = rep[9]
        let tIdx = rep[8] as usize
        let kind: u32 = DriverFrontend.subcodeKind(sub)
        let code: Span<u8> = sub == 301 ? b"E0301" : DiagCodes.errorCode(kind)
        let msg: Span<u8> = sub == 301 ? b"undefined symbol or unimported module" : DiagCodes.errorMessage(kind)
        let help: Span<u8> = sub == 301 ? b"check spelling or add the missing 'use ...' import" : DiagCodes.errorHelp(kind)
        let byteOff: usize = tIdx < toks.count ? tokenOffset(toks[tIdx]) : 0
        let spanLen: usize = (tIdx < toks.count && tokenLength(toks[tIdx]) > 0) ? tokenLength(toks[tIdx]) : 1
        var tmp = Span<u8>(stack: 1024)
        let n: usize = DiagFmt.renderCoded(level: DiagFmt.sevError, code, msg, help, b"main.al", src, byteOff: byteOff, spanLen: spanLen, formatMode: DiagFmt.fmtHuman(), useColor: false, &tmp)
        if n > 0 && n <= tmp.count { DriverFrontend.putS(tmp[0..n], &pos, &out) }
    }

    private static fun formatVerifyStats(errs: u32, _ rep: Span<u32>, lintCount: u32, pos: inout Span<usize>, out: inout Span<u8>) spec { effects no_alloc, no_recursion; requires rep.count >= 5 && pos.count >= 1 } {
        DriverFrontend.putS(errs == 0 ? b"al verify: PASS | " : b"al verify: FAIL | ", &pos, &out)
        DriverFrontend.putU64(rep[0] as u64, &pos, &out)
        DriverFrontend.putS(b" funs, ", &pos, &out)
        DriverFrontend.putU64(rep[1] as u64, &pos, &out)
        DriverFrontend.putS(b" calls, ", &pos, &out)
        DriverFrontend.putU64(rep[4] as u64, &pos, &out)
        DriverFrontend.putS(b" range-checks, ", &pos, &out)
        DriverFrontend.putU64(rep[3] as u64, &pos, &out)
        DriverFrontend.putS(b" RUP-certified proofs, ", &pos, &out)
        DriverFrontend.putU64(errs as u64, &pos, &out)
        DriverFrontend.putS(b" errors, ", &pos, &out)
        DriverFrontend.putU64(lintCount as u64, &pos, &out)
        DriverFrontend.putS(b" lint warnings\n", &pos, &out)
    }

    private static fun preIndexStdioIfImported(_ src: Span<u8>, syms: inout Span<u64>, symSt: inout Span<u32>) {
        let needle: Span<u8> = b"al.std.io.stdio"
        var has = false
        if src.count >= needle.count {
            var i: usize = 0
            while i +% needle.count <= src.count limit 65_536 {
                var m = true
                for k in 0..needle.count { if src[i +% k] != needle[k] { m = false
                    break } }
                if m { has = true
                    break }
                i +%= 1
            }
        }
        if !has { return }
        let ioSrc: Span<u8> = b"proven mod al.std.io.stdio\npub struct IO {\n    pub static fun println(_ s: Str) {}\n    pub static fun print(_ s: Str) {}\n}\n"
        var ioToks = Span<u64>(stack: 128)
        var ioScr = Span<u8>(stack: 32)
        let itn: usize = lexTokenize(ioSrc, &ioToks, &ioScr)
        var ioAst = Span<u32>(stack: 256)
        var ioExt = Span<u32>(stack: 128)
        var ioSt = Span<u32>(stack: 12)
        let ioRoot: u32 = AstModParser.parseModule(ioSrc, ioToks[0..itn], &ioAst, &ioExt, &ioSt)
        if ioSt[3] == 0 {
            SemaTable.preRegisterModuleTypes(ioSrc, ioToks[0..itn], ioAst, ioExt, moduleRoot: ioRoot, fileIdentifier: 1, &syms, &symSt)
            let _sc: u32 = SemaTable.indexModule(ioSrc, ioToks[0..itn], ioAst, ioExt, moduleRoot: ioRoot, fileIdentifier: 1, &syms, &symSt)
        }
    }

    private static fun checkVerifyWithBufs(_ rawSrc: Span<u8>, _ src: Span<u8>, toks: inout Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, out: inout Span<u8>, work: inout Span<u64>) -> u32 {
        var pos = Span<usize>(stack: 1)
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        if st[3] != 0 {
            let errTok = (st[3] -% 1) as usize
            var pBuf = Span<u8>(stack: 1024)
            let pn: usize = DiagFmt.renderCoded(level: DiagFmt.sevError, DiagCodes.errorCode(2), DiagCodes.errorMessage(2), DiagCodes.errorHelp(2), b"main.al", src, byteOff: errTok < tn ? tokenOffset(toks[errTok]) : src.count, spanLen: (errTok < tn && tokenLength(toks[errTok]) > 0) ? tokenLength(toks[errTok]) : 1, formatMode: DiagFmt.fmtHuman(), useColor: false, &pBuf)
            if pn > 0 && pn <= pBuf.count { DriverFrontend.putS(pBuf[0..pn], &pos, &out) }
            return (1 << 16) | ((pos[0] as u32) & 0xFFFF)
        }
        for i in 0..work.count { work[i] = 0 }
        var symSt = Span<u32>(stack: 4)
        DriverFrontend.preIndexStdioIfImported(src, &work, &symSt)
        SemaTable.preRegisterModuleTypes(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &work, &symSt)
        let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &work, &symSt)
        var rep = Span<u32>(stack: 12)
        let errs: u32 = SelfHostCheck.verifyModule2(src, toks[0..tn], ast, extra, work, symbolCount: sc, moduleRoot: root, &rep)
        var lBuf = Span<u8>(stack: 1024)
        let lPack: u32 = DriverFrontend.lintAndFormatSummary(rawSrc, &lBuf)
        DriverFrontend.formatVerifyStats(errs: errs, rep, lintCount: lPack >> 16, &pos, &out)
        if errs != 0 { DriverFrontend.renderVerifyFailure(src, toks[0..tn], rep, &pos, &out) }
        let lLen = (lPack & 0xFFFF) as usize
        if lLen > 0 && lLen <= lBuf.count { DriverFrontend.putS(lBuf[0..lLen], &pos, &out) }
        ((errs & 0xFFFF) << 16) | ((pos[0] as u32) & 0xFFFF)
    }

    /// Runs the full canonical frontend (`expandAll` -> `lex` -> `parse` -> `sema` -> `verifyModule2` + 14-rule `lint`)
    /// with dynamic >2 KiB token/AST allocation and structured `DiagCodes`/`DiagFmt` diagnostics.
    pub static fun checkVerifyReport(_ rawSrc: Span<u8>, out: inout Span<u8>, work: inout Span<u64>) -> u32 {
        var expBuf = Span<u8>.allocate(count: rawSrc.count *% 4 +% 65_536)
        defer { expBuf.deallocate() }
        let eLen: usize = DriverFrontend.expandAll(rawSrc, &expBuf)
        let src: Span<u8> = eLen > 0 ? expBuf[0..eLen] : rawSrc
        if src.count <= 2048 {
            var toks = Span<u64>(stack: 2048)
            var ast = Span<u32>(stack: 4096)
            var extra = Span<u32>(stack: 2048)
            return DriverFrontend.checkVerifyWithBufs(rawSrc, src, &toks, &ast, &extra, &out, &work)
        }
        let tokCap: usize = src.count +% 256
        var toks = Span<u64>.allocate(count: tokCap)
        defer { toks.deallocate() }
        var ast = Span<u32>.allocate(count: tokCap *% 4)
        defer { ast.deallocate() }
        var extra = Span<u32>.allocate(count: tokCap *% 2)
        defer { extra.deallocate() }
        DriverFrontend.checkVerifyWithBufs(rawSrc, src, &toks, &ast, &extra, &out, &work)
    }

    /// Formats `src` via canonical `AlFormatter` using `defaultLintMask` (`16383`).
    pub static fun formatCanonical(_ src: Span<u8>, out: inout Span<u8>) -> u32 {
        var cfg = Span<u32>(stack: 16)
        cfg[0] = 4
        cfg[1] = 120
        cfg[2] = 1
        cfg[3] = 500
        cfg[4] = 80
        cfg[5] = 300
        cfg[6] = 12
        cfg[7] = 4
        cfg[8] = 6
        cfg[9] = DriverFrontend.defaultLintMask as u32
        AlFormatter.formatSource(src, &out, cfg) as u32
    }

    private static fun compileWasmWithBufs(_ src: Span<u8>, toks: inout Span<u64>, ast: inout Span<u32>, extra: inout Span<u32>, outWasm: inout Span<u8>, work: inout Span<u64>) -> usize {
        var scr = Span<u8>(stack: 32)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var st = Span<u32>(stack: 12)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &extra, &st)
        if st[3] != 0 { return 0 }
        var syms: Span<u64> = work[0..4096]
        var bin: Span<u64> = work[4096..work.count]
        for i in 0..4096 { syms[i] = 0 }
        var symSt = Span<u32>(stack: 4)
        SemaTable.preRegisterModuleTypes(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        let sc: u32 = SemaTable.indexModule(src, toks[0..tn], ast, extra, moduleRoot: root, fileIdentifier: 0, &syms, &symSt)
        var bcur = Span<u32>(stack: 16)
        bcur[7] = 1
        let wCnt: usize = LlvmBinEmit.emitModuleBinary(src, toks[0..tn], ast, extra, syms, symbolCount: sc, moduleRoot: root, &bin, &bcur)
        wCnt > 0 ? TpdeWasm32Enc.emitBinStream(src, toks[0..tn], bin, wCnt: wCnt, &outWasm) : 0
    }

    /// Compiles a single `al` module directly to a standalone WebAssembly 1.0 `.wasm` binary with ZERO LLVM & ZERO POSIX!
    pub static fun compileSingleToWasm(_ rawSrc: Span<u8>, outWasm: inout Span<u8>, work: inout Span<u64>) -> usize {
        if work.count < 12_288 { return 0 }
        var expBuf = Span<u8>.allocate(count: rawSrc.count *% 4 +% 65_536)
        defer { expBuf.deallocate() }
        let eLen: usize = DriverFrontend.expandAll(rawSrc, &expBuf)
        let src: Span<u8> = eLen > 0 ? expBuf[0..eLen] : rawSrc
        if src.count <= 2048 {
            var toks = Span<u64>(stack: 2048)
            var ast = Span<u32>(stack: 4096)
            var extra = Span<u32>(stack: 2048)
            return DriverFrontend.compileWasmWithBufs(src, &toks, &ast, &extra, &outWasm, &work)
        }
        let tokCap: usize = src.count +% 256
        var toks = Span<u64>.allocate(count: tokCap)
        defer { toks.deallocate() }
        var ast = Span<u32>.allocate(count: tokCap *% 4)
        defer { ast.deallocate() }
        var extra = Span<u32>.allocate(count: tokCap *% 2)
        defer { extra.deallocate() }
        DriverFrontend.compileWasmWithBufs(src, &toks, &ast, &extra, &outWasm, &work)
    }

    private static fun lowerVerifyPrintHir(
        _ src: Span<u8>,
        toks: inout Span<u64>, ast: inout Span<u32>, astExtra: inout Span<u32>,
        hirNodes: inout Span<u32>, hirExtra: inout Span<u32>,
        typeTable: inout Span<u64>, defs: inout Span<u32>,
        out: inout Span<u8>
    ) -> usize {
        var scr = Span<u8>(stack: 8)
        let tn: usize = lexTokenize(src, &toks, &scr)
        var astSt = Span<u32>(stack: 12)
        let modAst: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &astExtra, &astSt)
        if astSt[3] != 0 { return 0 }
        var hirSt = Span<u32>(stack: 4)
        var typeCnt = Span<u32>(stack: 1)
        var defCnt = Span<u32>(stack: 1)
        let _rootHir: u32 = AstToHir.lowerModule(src, toks[0..tn], ast, astExtra, modNode: modAst, &hirNodes, &hirExtra, &hirSt, &typeTable, &typeCnt, &defs, &defCnt)
        var diag = Span<u32>(stack: 2)
        let err: u32 = HirVerifier.verifyArena(hirNodes, hirExtra, hirSt, typeCount: typeCnt[0], srcLen: src.count, &diag)
        err == HirVerifier.diagOk ? HirPretty.printArena(hirNodes, hirSt, src, &out) : 0
    }

    /// Lowers `rawSrc` (`lexTokenize` -> `AstModParser` -> `AstToHir.lowerModule` -> `HirVerifier.verifyArena` -> `HirPretty.printArena`)
    /// into deterministic verified typed HIR text (`0` on parse/HIR verification error, zero POSIX, zero leaks!).
    pub static fun expandHirPretty(_ rawSrc: Span<u8>, out: inout Span<u8>) -> usize {
        if rawSrc.count == 0 || out.count == 0 { return 0 }
        if rawSrc.count <= 2048 {
            var toks = Span<u64>(stack: 1024)
            var ast = Span<u32>(stack: 2048)
            var astExtra = Span<u32>(stack: 1024)
            var hirNodes = Span<u32>(stack: 4096)
            var hirExtra = Span<u32>(stack: 1024)
            var typeTable = Span<u64>(stack: 128)
            var defs = Span<u32>(stack: 512)
            return DriverFrontend.lowerVerifyPrintHir(rawSrc, &toks, &ast, &astExtra, &hirNodes, &hirExtra, &typeTable, &defs, &out)
        }
        let tokCap: usize = rawSrc.count +% 256
        var toks = Span<u64>.allocate(count: tokCap)
        defer { toks.deallocate() }
        var ast = Span<u32>.allocate(count: tokCap *% 4)
        defer { ast.deallocate() }
        var astExtra = Span<u32>.allocate(count: tokCap)
        defer { astExtra.deallocate() }
        var hirNodes = Span<u32>.allocate(count: tokCap *% 8)
        defer { hirNodes.deallocate() }
        var hirExtra = Span<u32>.allocate(count: tokCap)
        defer { hirExtra.deallocate() }
        var typeTable = Span<u64>.allocate(count: 1024)
        defer { typeTable.deallocate() }
        var defs = Span<u32>.allocate(count: tokCap *% 4)
        defer { defs.deallocate() }
        DriverFrontend.lowerVerifyPrintHir(rawSrc, &toks, &ast, &astExtra, &hirNodes, &hirExtra, &typeTable, &defs, &out)
    }
}
