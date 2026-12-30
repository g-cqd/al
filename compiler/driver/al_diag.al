/// `al` Compiler Diagnostic Driver (`--message-format=human|short|json|sarif|xcode`, `--color=auto|always|never`).
///
/// Renders structured `E`/`W` coded diagnostics with `file:line:col`, source snippets, underline carets,
/// `help:` fix-it hints, `E0419`/`E0420` target-gating diagnostics, JSON-embedded `witness` payloads,
/// real SARIF 2.1.0 envelopes via `DiagBag.renderSarif`, multi-error recovery, and optional ANSI color.
mod compiler.driver.al_diag

use compiler.ast.arena
use compiler.checker.target_prop
use compiler.driver.al1_driver
use compiler.driver.al_fs
use compiler.lint.diag_bag
use compiler.lint.diag_codes
use compiler.lint.diag_fmt
use compiler.parser.cursor
use compiler.sema.symbols_target
use compiler.verify.actor_proto_check
use compiler.verify.checker_diag
use compiler.verify.const_check
use compiler.verify.invariant_verify
use compiler.verify.ownership_linear
use compiler.verify.ownership_stmts
use compiler.verify.protocol_axioms
use compiler.verify.sendable_check
use compiler.verify.spec_verify
use compiler.verify.witness_report

extern "C" {
    fun getenv(_ name: Str) -> Str
    fun isatty(_ fd: i32) -> i32
    fun dup(_ fd: i32) -> i32
    fun dup2(_ oldfd: i32, _ newfd: i32) -> i32
    fun open(_ path: Str, _ oflag: i32, _ mode: i32) -> i32
    fun close(_ fd: i32) -> i32
}

/// Failure-only diagnostic locator, multi-error collector, and coded/SARIF formatter for the `al` CLI driver.
pub struct DriverDiag {
    private static fun hasPrefix(_ s: Str, _ pre: Str, preLen: usize) -> bool {
        let sl: usize = DriverFS.strLength(s)
        guard sl >= preLen else { return false }
        for i in 0..preLen { if (s as *u8)[i] != (pre as *u8)[i] { return false } }
        true
    }
    private static fun parseFormatValue(_ v: Str) -> u32 {
        if DriverFS.strEquals(v, "short") { return DiagFmt.fmtShort() }
        if DriverFS.strEquals(v, "json") { return DiagFmt.fmtJson() }
        if DriverFS.strEquals(v, "sarif") { return DiagFmt.fmtJson() | 64 }
        DriverFS.strEquals(v, "xcode") ? DiagFmt.fmtXcode() : DiagFmt.fmtHuman()
    }
    private static fun parseColorValue(_ v: Str) -> u32 { DriverFS.strEquals(v, "always") ? 1 : (DriverFS.strEquals(v, "never") ? 2 : 0) }
    private static fun parseCodeNum(_ code: Span<u8>) -> u32 {
        var n: u32 = 0
        for i in 1..code.count { if code[i] >= 48 && code[i] <= 57 { n = n *% 10 +% ((code[i] -% 48) as u32) } }
        (code.count > 0 && code[0] == 87) ? (DiagBag.warnCodeBase +% n) : n
    }

    /// Computes dynamic source-slab capacity (`AL_SRC_POOL_MB` env clamped `4..4096` MiB, else `4` MiB single-file / `64` MiB graph).
    pub static fun resolveSrcPoolCap(cArgc: i32, isAuto: bool) -> usize {
        let ev: Str = getenv("AL_SRC_POOL_MB")
        if (ev as u64) != 0 && (ev as *u8)[0] >= 48 && (ev as *u8)[0] <= 57 {
            var mb: usize = 0
            for i in 0..4 {
                let c: u8 = (ev as *u8)[i]
                if c < 48 || c > 57 { break }
                mb = mb *% 10 +% ((c -% 48) as usize)
            }
            if mb >= 4 && mb <= 4096 { return mb *% 1_048_576 }
        }
        (!isAuto && cArgc <= 4) ? 4_194_304 : 67_108_864
    }
    /// Maximum coded diagnostics emitted per failing run (`80`, 4× raised).
    pub static fun maxDiagnosticsPerRun() -> u32 { 80 }
    /// Returns `true` for two-token diagnostic flags (`--message-format <v>`, `--color <v>`).
    pub static fun isDiagValueFlag(_ arg: Str) -> bool { DriverFS.strEquals(arg, "--message-format") || DriverFS.strEquals(arg, "--color") }
    /// Returns `true` for inline `=` diagnostic flags (`--message-format=...`, `--color=...`), `--stats`, or `--strict-specs`.
    pub static fun isDiagInlineFlag(_ arg: Str) -> bool { DriverDiag.hasPrefix(arg, "--message-format=", preLen: 17) || DriverDiag.hasPrefix(arg, "--color=", preLen: 8) || DriverFS.strEquals(arg, "--stats") || DriverFS.strEquals(arg, "--strict-specs") }

    private static fun parseFlagsLoop(argc: i32, _ argvPtr: *u64) -> u32 {
        var fmtMode: u32 = DiagFmt.fmtHuman()
        var colorMode: u32 = 0
        var extraBits: u32 = 0
        var i: i32 = 2
        while i < argc limit 8192 {
            let a = argvPtr[i as usize] as Str
            if DriverFS.strEquals(a, "--message-format") && i +% 1 < argc { fmtMode = DriverDiag.parseFormatValue(argvPtr[(i +% 1) as usize] as Str)
                i +%= 2 }
            else if DriverFS.strEquals(a, "--color") && i +% 1 < argc { colorMode = DriverDiag.parseColorValue(argvPtr[(i +% 1) as usize] as Str)
                i +%= 2 }
            else { if DriverDiag.hasPrefix(a, "--message-format=", preLen: 17) { fmtMode = DriverDiag.parseFormatValue(((a as u64) +% 17) as Str) }
                else if DriverDiag.hasPrefix(a, "--color=", preLen: 8) { colorMode = DriverDiag.parseColorValue(((a as u64) +% 8) as Str) }
                else if DriverFS.strEquals(a, "--stats") { extraBits |= 128 }
                else if DriverFS.strEquals(a, "--strict-specs") { extraBits |= 256 }
                i +%= 1 }
        }
        (fmtMode & 67) | ((colorMode & 3) << 2) | extraBits
    }

    private static fun muteStderr() {
        let nullFd: i32 = open("/dev/null", 1, 0)
        if nullFd >= 0 { let _d: i32 = dup2(nullFd, 2)
            let _c: i32 = close(nullFd) }
    }

    /// Scans CLI `(argc, argv)` and packs `diagFlags = fmtMode | (colorMode << 2)` (bit `64` = SARIF 2.1.0).
    /// When `--message-format=json|sarif` is active, silences legacy raw stderr prints so stdout stays 100% pure JSON.
    pub static fun parseFlags(argc: i32, _ argv: Str) -> u32 {
        let flags: u32 = DriverDiag.parseFlagsLoop(argc: argc, argv as *u64)
        if (flags & 3) == DiagFmt.fmtJson() { DriverDiag.muteStderr() }
        flags
    }

    private static fun resolveUseColor(diagFlags: u32) -> bool {
        if (diagFlags & 3) != DiagFmt.fmtHuman() { return false }
        let colorMode: u32 = (diagFlags >> 2) & 3
        if colorMode == 1 { return true }
        if colorMode == 2 { return false }
        let noColor: Str = getenv("NO_COLOR")
        if (noColor as u64) != 0 && (noColor as *u8)[0] != 0 { return false }
        let forceColor: Str = getenv("CLICOLOR_FORCE")
        if (forceColor as u64) != 0 && (forceColor as *u8)[0] != 0 && (forceColor as *u8)[0] != 48 { return true }
        isatty(1) != 0
    }

    /// Returns the path slice of file `fi` from `(pathPool, pathOffs)`.
    pub static fun pathSliceAt(_ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) -> Span<u8> {
        let pOff = pathOffs[fi] as usize
        let pLen: usize = DriverFS.strLength(((pathPool.rawPtr as u64) +% (pOff as u64)) as Str)
        let hi: usize = pOff +% pLen <= pathPool.count ? (pOff +% pLen) : pathPool.count
        pathPool[pOff..hi]
    }

    /// Reconstructs `srcPool` with its exact dynamic slab capacity recorded in `fileMeta[32_791]` (`SH-C4`).
    pub static fun srcPoolOf(_ ctx: Span<u64>, _ fileMeta: Span<u32>) -> Span<u8> {
        let cap: usize = (fileMeta.count > 32_791 && fileMeta[32_791] != 0) ? (fileMeta[32_791] as usize) : 67_108_864
        unsafe { Span(ctx[4] as *u8, count: cap) }
    }

    private static fun tokSpanInfo(_ toks: Span<u64>, tokIdx: u32) -> u64 {
        let ti = tokIdx as usize
        let hasT: bool = ti < toks.count && tokenKind(toks[ti]) != 0
        ((hasT ? (tokenOffset(toks[ti]) as u64) : 0) << 32) | ((hasT ? (tokenLength(toks[ti]) as u64) : 1) & 0xFFFF_FFFF)
    }

    private static fun emitSingleSarif(level: u32, _ code: Span<u8>, _ msg: Span<u8>, _ help: Span<u8>, _ path: Span<u8>, _ src: Span<u8>, spanInfo: u64) {
        var loc = Span<usize>(stack: 4)
        DiagFmt.locateLineCol(src, byteOff: (spanInfo >> 32) as usize, &loc)
        var records = Span<u32>(stack: 20)
        var fMeta = Span<u32>(stack: 4)
        var text = Span<u8>.allocate(count: 8192)
        var out = Span<u8>.allocate(count: 16_384)
        defer { text.deallocate() }
        defer { out.deallocate() }
        var meta = Span<u32>(stack: 4)
        DiagBag.reset(&meta)
        let fid: u32 = DiagBag.addFile(path, &fMeta, &text, &meta)
        let sev: u32 = level == DiagFmt.sevError ? DiagBag.sevError : (level == DiagFmt.sevWarning ? DiagBag.sevWarning : DiagBag.sevNote)
        let _r: u32 = DiagBag.push(severity: sev, codeNum: DriverDiag.parseCodeNum(code), fileId: fid, line: loc[0] as u32, col: loc[1] as u32, spanLen: (spanInfo & 0xFFFF_FFFF) as u32, msg, help, &records, &text, &meta)
        let n: usize = DiagBag.renderSarif(records, fMeta, text, meta, &out)
        if n > 0 && n <= out.count { let _w: bool = DriverFS.writeAll(1, out[0..n], byteCount: n) }
    }

    /// Formats and writes a single diagnostic to stdout (human, short, JSON, SARIF 2.1.0, or Xcode).
    pub static fun emitCoded(diagFlags: u32, level: u32, _ code: Span<u8>, _ msg: Span<u8>, _ help: Span<u8>, _ path: Span<u8>, _ src: Span<u8>, spanInfo: u64) {
        if (diagFlags & 64) != 0 { DriverDiag.emitSingleSarif(level: level, code, msg, help, path, src, spanInfo: spanInfo)
            return }
        var out = Span<u8>.allocate(count: 32_768)
        defer { out.deallocate() }
        let n: usize = DiagFmt.renderCoded(level: level, code, msg, help, path, src, byteOff: (spanInfo >> 32) as usize, spanLen: (spanInfo & 0xFFFF_FFFF) as usize, formatMode: diagFlags & 3, useColor: DriverDiag.resolveUseColor(diagFlags: diagFlags), &out)
        if n > 0 && n <= out.count { let _w: bool = DriverFS.writeAll(1, out[0..n], byteCount: n) }
    }
    private static fun emitKind(diagFlags: u32, kind: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, tokIdx: u32) { DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, DiagCodes.errorCode(kind), DiagCodes.errorMessage(kind), DiagCodes.errorHelp(kind), path, src, spanInfo: DriverDiag.tokSpanInfo(toks, tokIdx: tokIdx)) }
    private static fun emitTargetMismatch(diagFlags: u32, code: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, tokIdx: u32) { DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, SymbolsTarget.diagCodeText(code), SymbolsTarget.diagMessageText(code), SymbolsTarget.diagHelpText(code), path, src, spanInfo: DriverDiag.tokSpanInfo(toks, tokIdx: tokIdx)) }
    private static fun stdImportHelpHi(_ src: Span<u8>, _ t: u64) -> Span<u8> {
        if AstArena.tokenMatches(src, t, b"String") { return b"add 'use al.std.text.string' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"Substring") { return b"add 'use al.std.text.substring' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"GlobMatcher") { return b"add 'use al.std.text.glob' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"Array") { return b"add 'use al.std.collections.array' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"Dictionary") { return b"add 'use al.std.collections.dictionary' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"Set") { return b"add 'use al.std.collections.set' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"Command") || AstArena.tokenMatches(src, t, b"Pipeline") { return b"add 'use al.std.process.command' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"Process") { return b"add 'use al.std.process.process' at the top of the file" }
        AstArena.tokenMatches(src, t, b"CSPRNG") ? b"add 'use al.std.crypto.csprng' at the top of the file" : b"check spelling or add the missing 'use ...' import"
    }
    private static fun stdImportHelp(_ src: Span<u8>, _ toks: Span<u64>, tokIdx: u32) -> Span<u8> {
        if (tokIdx as usize) >= toks.count { return b"check spelling or add the missing 'use ...' import" }
        let t: u64 = toks[tokIdx as usize]
        if AstArena.tokenMatches(src, t, b"IO") || AstArena.tokenMatches(src, t, b"FDStream") { return b"add 'use al.std.io.stdio' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"File") { return b"add 'use al.std.io.file' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"Dir") || AstArena.tokenMatches(src, t, b"FS") { return b"add 'use al.std.io.dir' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"Path") { return b"add 'use al.std.io.path' at the top of the file" }
        if AstArena.tokenMatches(src, t, b"StagedFile") { return b"add 'use al.std.io.atomic_file' at the top of the file" }
        DriverDiag.stdImportHelpHi(src, t)
    }
    private static fun emitBeginnerSubcode(diagFlags: u32, sub: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, tokIdx: u32, sp: u64) -> bool {
        if sub == 106 { DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, b"E0101", b"cannot interpolate non-string/non-numeric struct in string literal", b"interpolate its fields (e.g. \\(p.x)) or format to String/Span<u8> first", path, src, spanInfo: sp)
            return true }
        if sub == 107 { DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, b"E0102", b"expected '&' for 'inout' parameter", b"prefix the mutable argument with '&' (e.g. f(&x))", path, src, spanInfo: sp)
            return true }
        if sub == 301 { DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, b"E0301", b"undefined symbol or unimported module", DriverDiag.stdImportHelp(src, toks, tokIdx: tokIdx), path, src, spanInfo: sp)
            return true }
        false
    }
    private static fun emitExactSubcode(diagFlags: u32, sub: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, tokIdx: u32) -> bool {
        if sub == SymbolsTarget.diagArchOsMismatch || sub == SymbolsTarget.diagPtrWidthMismatch { DriverDiag.emitTargetMismatch(diagFlags: diagFlags, code: sub, path, src, toks, tokIdx: tokIdx)
            return true }
        let sp: u64 = DriverDiag.tokSpanInfo(toks, tokIdx: tokIdx)
        if sub == 101 { DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, b"E0101", b"type mismatch: incompatible operand, initializer, or return type", b"check operand/return types or convert explicitly before returning or computing", path, src, spanInfo: sp)
            return true }
        if sub == 1 { DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, b"E0103", b"effects no_alloc violation: heap allocation forbidden in 'effects no_alloc' function", b"use Span<T>(stack: N) or remove 'no_alloc' from spec { effects ... }", path, src, spanInfo: sp)
            return true }
        if sub == 2 || sub == 3 || sub == 4 { DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, b"E0104", sub == 2 ? b"effects no_recursion violation: recursion forbidden in 'effects no_recursion' function" : b"effects io.* / unsafe / @budget violation: undeclared effect capability or budget exceeded", b"declare required effects in spec { effects ... } or remove the forbidden call", path, src, spanInfo: sp)
            return true }
        if sub == 105 { DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, b"E0105", b"effects constant_time violation: secret-dependent branch, division, or forbidden op in constant_time scope", b"replace secret-dependent branches/divisions with branchless bitwise select/masks", path, src, spanInfo: sp)
            return true }
        DriverDiag.emitBeginnerSubcode(diagFlags: diagFlags, sub: sub, path, src, toks, tokIdx: tokIdx, sp: sp)
    }
    private static fun emitSpecErrorWithWitness(diagFlags: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>, fnNode: u32, tokIdx: u32) {
        if (diagFlags & 3) != DiagFmt.fmtJson() { DriverDiag.emitKind(diagFlags: diagFlags, kind: 10, path, src, toks, tokIdx: tokIdx)
            return }
        var wBuf = Span<u8>(stack: 1024)
        let wLen: usize = WitnessReport.formatFnWitnessCompact(src, toks, ast, ext, fnNode: fnNode, &wBuf)
        let sp: u64 = DriverDiag.tokSpanInfo(toks, tokIdx: tokIdx)
        var loc = Span<usize>(stack: 4)
        DiagFmt.locateLineCol(src, byteOff: (sp >> 32) as usize, &loc)
        var records = Span<u32>(stack: 20)
        var fMeta = Span<u32>(stack: 4)
        var text = Span<u8>.allocate(count: 4096)
        var out = Span<u8>.allocate(count: 16_384)
        defer { text.deallocate() }
        defer { out.deallocate() }
        var meta = Span<u32>(stack: 4)
        DiagBag.reset(&meta)
        let fid: u32 = DiagBag.addFile(path, &fMeta, &text, &meta)
        let rIdx: u32 = DiagBag.push(severity: DiagBag.sevError, codeNum: 201, fileId: fid, line: loc[0] as u32, col: loc[1] as u32, spanLen: (sp & 0xFFFF_FFFF) as u32, DiagCodes.errorMessage(10), DiagCodes.errorHelp(10), &records, &text, &meta)
        if wLen > 0 && wLen <= wBuf.count { DiagBag.attachWitness(recIdx: rIdx, wBuf[0..wLen], &records, &text, &meta) }
        let n: usize = (diagFlags & 64) != 0 ? DiagBag.renderSarif(records, fMeta, text, meta, &out) : DiagBag.renderNdjson(records, fMeta, text, meta, &out)
        if n > 0 && n <= out.count { let _w: bool = DriverFS.writeAll(1, out[0..n], byteCount: n) }
    }

    /// Emits a standalone pre-pipeline error (e.g. unreadable input or failed derive expansion), honoring `--message-format=json|sarif`.
    pub static fun emitPrePipelineError(diagFlags: u32, _ code: Span<u8>, _ msg: Span<u8>, _ pathStr: Str) {
        if (diagFlags & 3) != DiagFmt.fmtJson() { return }
        let pSl: Span<u8> = unsafe { Span(pathStr as *u8, count: DriverFS.strLength(pathStr)) }
        DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, code, msg, b"check input path, imports, and @derive/Codable annotations", pSl, b"", spanInfo: 1)
    }

    /// Emits a rich `file:line:col` diagnostic for a parse error stored in `fileMeta[32_782..32_784]`.
    pub static fun emitParseError(diagFlags: u32, _ ctx: Span<u64>) {
        let fileCount = ctx[0] as usize
        let order: Span<u32> = unsafe { Span(ctx[1] as *u32, count: 4096) }
        let pathPool: Span<u8> = unsafe { Span(ctx[2] as *u8, count: 524_288) }
        let pathOffs: Span<u32> = unsafe { Span(ctx[3] as *u32, count: 4096) }
        let fileMeta: Span<u32> = unsafe { Span(ctx[9] as *u32, count: 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { Span(ctx[5] as *u32, count: 8192) }
        let tokPool: Span<u64> = unsafe { Span(ctx[6] as *u64, count: ctx[12] as usize) }
        let failPlus1: u32 = fileMeta[32_782]
        if failPlus1 == 0 || ((failPlus1 -% 1) as usize) >= fileCount { return }
        let failIdx = (failPlus1 -% 1) as usize
        let fi = order[failIdx] as usize
        let fSrc: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
        let tO = fileMeta[failIdx *% 8] as usize
        let tC = fileMeta[failIdx *% 8 +% 1] as usize
        let tokIdx: usize = fileMeta[32_783] > 0 ? ((fileMeta[32_783] -% 1) as usize) : 0
        var byteOff = fSrc.count as u64
        var spanLen: u64 = 1
        var kind: u32 = 15
        if tokIdx < tC && tO +% tokIdx < tokPool.count && tokenKind(tokPool[tO +% tokIdx]) != 0 {
            let tok: u64 = tokPool[tO +% tokIdx]
            byteOff = tokenOffset(tok) as u64
            spanLen = tokenLength(tok) as u64
            kind = (AstArena.tokenMatches(fSrc, tok, b"mut") || AstArena.tokenMatches(fSrc, tok, b"move")) ? 3 : 2
        }
        DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, DiagCodes.errorCode(kind), DiagCodes.errorMessage(kind), DiagCodes.errorHelp(kind), DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi), fSrc, spanInfo: (byteOff << 32) | (spanLen & 0xFFFF_FFFF))
    }

    private static fun diagInvalidTokens(diagFlags: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>) -> u32 {
        var cnt: u32 = 0
        for ti in 0..toks.count {
            let tk: u8 = tokenKind(toks[ti])
            if tk == 0 || cnt >= 32 { break }
            if tk == 86 { DriverDiag.emitKind(diagFlags: diagFlags, kind: 1, path, src, toks, tokIdx: ti as u32)
                cnt +%= 1 }
        }
        cnt
    }

    private static fun diagOneFn(diagFlags: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>, _ syms: Span<u64>, symCnt: u32, fIdx: usize, modRoot: u32, ownerTok: u32, fnNode: u32) -> u32 {
        let fnTok: u32 = AstArena.nodeToken(ast, fnNode)
        var emitted: u32 = 0
        if !ConstCheck.isValidConstant(src, toks, ast, ext, syms, symCount: symCnt, moduleRoot: modRoot, ownerToken: ownerTok, functionNode: fnNode) { DriverDiag.emitKind(diagFlags: diagFlags, kind: 4, path, src, toks, tokIdx: fnTok)
            emitted +%= 1 }
        if OwnershipStmts.checkFunction(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode, ownerToken: ownerTok) > 0 { DriverDiag.emitKind(diagFlags: diagFlags, kind: 5, path, src, toks, tokIdx: fnTok)
            emitted +%= 1 }
        if OwnershipLinear.checkLocalReturnEscape(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode) > 0 { DriverDiag.emitKind(diagFlags: diagFlags, kind: 6, path, src, toks, tokIdx: fnTok)
            emitted +%= 1 }
        if SendableCheck.checkFunction(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode) > 0 { DriverDiag.emitKind(diagFlags: diagFlags, kind: 7, path, src, toks, tokIdx: fnTok)
            emitted +%= 1 }
        if (diagFlags & 16) != 0 {
            var sRep = Span<u32>(stack: 8)
            if SpecVerifier.verifyFunctionSpecWithRoot(src, toks, ast, ext, moduleRoot: modRoot, functionNode: fnNode, &sRep) > 0 { DriverDiag.emitSpecErrorWithWitness(diagFlags: diagFlags, path, src, toks, ast, ext, fnNode: fnNode, tokIdx: fnTok)
                emitted +%= 1 }
        }
        var cOut = Span<u32>(stack: 10)
        let cCnt: usize = CheckerDiag.collectFunctionErrTokens(src, toks, ast, ext, syms, symbolCount: symCnt, fIdx: fIdx as u32, functionNode: fnNode, &cOut)
        for ci in 0..cCnt { DriverDiag.emitKind(diagFlags: diagFlags, kind: 0, path, src, toks, tokIdx: cOut[ci +% 1]) }
        emitted +% (cCnt as u32)
    }
    private static fun diagActorMember(diagFlags: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>, _ syms: Span<u64>, symCnt: u32, member: u32) -> u32 {
        let mk: u32 = AstArena.nodeKind(ast, member)
        let bad: u32 = mk == AstKind.funDeclaration ? ActorProtoCheck.checkActorMethod(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: member) : (mk == AstKind.fieldDeclaration ? ActorProtoCheck.checkActorField(src, toks, ast, syms, symbolCount: symCnt, fieldNode: member) : 0)
        if bad > 0 { DriverDiag.emitKind(diagFlags: diagFlags, kind: 7, path, src, toks, tokIdx: AstArena.nodeToken(ast, member))
            return 1 }
        0
    }
    private static fun diagContainer(diagFlags: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>, _ syms: Span<u64>, symCnt: u32, fIdx: usize, modRoot: u32, node: u32) -> u32 {
        var emitted: u32 = 0
        let sk: u32 = AstArena.nodeKind(ast, node)
        let cTok: u32 = AstArena.nodeToken(ast, node)
        let hdrErr: u32 = (sk == AstKind.structDeclaration ? OwnershipLinear.checkStructLinearFields(src, toks, ast, ext, syms, symbolCount: symCnt, structNode: node) : OwnershipLinear.checkEnumLocalPayloads(src, toks, ast, ext, syms, symbolCount: symCnt, enumNode: node)) +% ActorProtoCheck.checkStructOrEnumProtocols(src, toks, ast, ext, syms, symbolCount: symCnt, containerNode: node)
        if hdrErr > 0 { DriverDiag.emitKind(diagFlags: diagFlags, kind: 8, path, src, toks, tokIdx: cTok)
            emitted +%= 1 }
        let mOff = AstArena.nodeA(ast, node) as usize
        let mCnt = AstArena.nodeB(ast, node) as usize
        let isActor: bool = sk == AstKind.structDeclaration && cTok > 0 && ((cTok -% 1) as usize) < toks.count && AstArena.tokenMatches(src, toks[(cTok -% 1) as usize], b"actor")
        for j in 0..mCnt {
            if mOff +% j >= ext.count || emitted >= 32 { break }
            let m: u32 = ext[mOff +% j]
            if isActor { emitted +%= DriverDiag.diagActorMember(diagFlags: diagFlags, path, src, toks, ast, ext, syms, symCnt: symCnt, member: m) }
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration { emitted +%= DriverDiag.diagOneFn(diagFlags: diagFlags, path, src, toks, ast, ext, syms, symCnt: symCnt, fIdx: fIdx, modRoot: modRoot, ownerTok: cTok, fnNode: m) }
        }
        emitted
    }
    private static fun diagModuleInvariants(diagFlags: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>, modRoot: u32, vRep: inout Span<u32>) -> u32 {
        var emitted: u32 = 0
        if InvariantVerifier.verifyModuleInvariants(src, toks, ast, ext, moduleRoot: modRoot, &vRep) > 0 { DriverDiag.emitKind(diagFlags: diagFlags, kind: 11, path, src, toks, tokIdx: AstArena.nodeToken(ast, modRoot))
            emitted +%= 1 }
        if (diagFlags & 16) != 0 && ProtocolAxiomVerifier.verifyModuleAxioms(src, toks, ast, ext, moduleRoot: modRoot, &vRep) > 0 { DriverDiag.emitKind(diagFlags: diagFlags, kind: 12, path, src, toks, tokIdx: AstArena.nodeToken(ast, modRoot))
            emitted +%= 1 }
        emitted
    }
    private static fun diagModuleDecls(diagFlags: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>, _ syms: Span<u64>, symCnt: u32, fIdx: usize, modRoot: u32) -> u32 {
        var emitted: u32 = 0
        let dOff = AstArena.nodeA(ast, modRoot) as usize
        let dCnt = AstArena.nodeB(ast, modRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= ext.count || emitted >= 48 { break }
            let d: u32 = ext[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration { emitted +%= DriverDiag.diagOneFn(diagFlags: diagFlags, path, src, toks, ast, ext, syms, symCnt: symCnt, fIdx: fIdx, modRoot: modRoot, ownerTok: 0xFFFF_FFFF, fnNode: d) }
            else if dk == AstKind.structDeclaration || dk == AstKind.enumDeclaration { emitted +%= DriverDiag.diagContainer(diagFlags: diagFlags, path, src, toks, ast, ext, syms, symCnt: symCnt, fIdx: fIdx, modRoot: modRoot, node: d) }
            else if dk == AstKind.testDeclaration && OwnershipStmts.checkTest(src, toks, ast, ext, syms, symbolCount: symCnt, testNode: d) +% SendableCheck.checkTest(src, toks, ast, ext, syms, symbolCount: symCnt, testNode: d) > 0 {
                DriverDiag.emitKind(diagFlags: diagFlags, kind: 9, path, src, toks, tokIdx: AstArena.nodeToken(ast, d))
                emitted +%= 1
            }
        }
        var vRep = Span<u32>(stack: 8)
        if emitted < 48 { emitted +%= DriverDiag.diagModuleInvariants(diagFlags: diagFlags, path, src, toks, ast, ext, modRoot: modRoot, &vRep) }
        emitted
    }

    private static fun resolveTargetMaskFromMeta(optFlags: u32, cliCtxMask: u32) -> u32 {
        if cliCtxMask != 0 { return cliCtxMask }
        let tf: u32 = (optFlags >> 5) & 3
        if tf != 0 { return tf == 1 ? 0x1007 : 0x1000 }
        TargetProp.encodeCtxMask(TargetProp.allMask())
    }

    private static fun diagFileCheckOrVerify(diagFlags: u32, isVerify: bool, _ ctx: Span<u64>, fIdx: usize) -> u32 {
        let order: Span<u32> = unsafe { Span(ctx[1] as *u32, count: 4096) }
        let pathPool: Span<u8> = unsafe { Span(ctx[2] as *u8, count: 524_288) }
        let pathOffs: Span<u32> = unsafe { Span(ctx[3] as *u32, count: 4096) }
        let fileMeta: Span<u32> = unsafe { Span(ctx[9] as *u32, count: 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { Span(ctx[5] as *u32, count: 8192) }
        let tokPool: Span<u64> = unsafe { Span(ctx[6] as *u64, count: ctx[12] as usize) }
        let astPool: Span<u32> = unsafe { Span(ctx[7] as *u32, count: ctx[13] as usize) }
        let extPool: Span<u32> = unsafe { Span(ctx[8] as *u32, count: ctx[14] as usize) }
        let syms: Span<u64> = unsafe { Span(ctx[10] as *u64, count: ctx[15] as usize) }
        let symCnt = ctx[11] as u32
        let fi = order[fIdx] as usize
        let mBase: usize = fIdx *% 8
        let src: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
        let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
        let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
        let ext: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
        let modRoot: u32 = fileMeta[mBase +% 6]
        var rep = Span<u32>(stack: 12)
        rep[7] = fIdx as u32
        rep[10] = DriverDiag.resolveTargetMaskFromMeta(optFlags: fileMeta[32_776], cliCtxMask: fileMeta[32_794]) | ((diagFlags & 256) != 0 ? 0x0010_0000 : 0)
        let errs: u32 = isVerify ? driverVerifyModule(src, toks, ast, ext, syms, symCnt, modRoot, &rep) : driverCheckModule(src, toks, ast, ext, syms, symCnt, modRoot, &rep)
        if errs == 0 { return 0 }
        let path: Span<u8> = DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi)
        if DriverDiag.emitExactSubcode(diagFlags: diagFlags, sub: rep[9], path, src, toks, tokIdx: rep[8]) { return 1 }
        let cnt: u32 = DriverDiag.diagInvalidTokens(diagFlags: diagFlags, path, src, toks)
            +% DriverDiag.diagModuleDecls(diagFlags: diagFlags | (isVerify ? 16 : 0), path, src, toks, ast, ext, syms, symCnt: symCnt, fIdx: fIdx, modRoot: modRoot)
        if cnt > 0 { return cnt }
        DriverDiag.emitKind(diagFlags: diagFlags, kind: isVerify ? 14 : 0, path, src, toks, tokIdx: rep[9] != 0 ? rep[8] : AstArena.nodeToken(ast, modRoot))
        1
    }

    /// Emits coded `file:line:col` diagnostics for all failing modules after `al check`, `al verify`, or `al build`.
    pub static fun emitCheckVerifyErrors(diagFlags: u32, isVerify: bool, _ ctx: Span<u64>) {
        let savedErr: i32 = (diagFlags & 3) == DiagFmt.fmtJson() ? -1 : dup(2)
        if savedErr >= 0 { DriverDiag.muteStderr() }
        let fileCount = ctx[0] as usize
        var totalEmitted: u32 = 0
        for idx in 0..fileCount {
            if totalEmitted >= 80 { break }
            totalEmitted +%= DriverDiag.diagFileCheckOrVerify(diagFlags: diagFlags, isVerify: isVerify, ctx, fIdx: idx)
        }
        if savedErr >= 0 { let _r: i32 = dup2(savedErr, 2)
            let _c2: i32 = close(savedErr) }
        if totalEmitted == 0 && isVerify && fileCount > 0 {
            let order: Span<u32> = unsafe { Span(ctx[1] as *u32, count: 4096) }
            let pathPool: Span<u8> = unsafe { Span(ctx[2] as *u8, count: 524_288) }
            let pathOffs: Span<u32> = unsafe { Span(ctx[3] as *u32, count: 4096) }
            let fileMeta: Span<u32> = unsafe { Span(ctx[9] as *u32, count: 32_800) }
            let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
            let srcMeta: Span<u32> = unsafe { Span(ctx[5] as *u32, count: 8192) }
            let fi0 = order[fileCount -% 1] as usize
            let sOff0 = srcMeta[fi0 *% 2] as usize
            DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError, DiagCodes.errorCode(13), DiagCodes.errorMessage(13), DiagCodes.errorHelp(13), DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi0), srcPool[sOff0..(sOff0 +% (srcMeta[fi0 *% 2 +% 1] as usize))], spanInfo: 1)
        }
    }

    private static fun locateLintSpan(_ src: Span<u8>, _ toks: Span<u64>, mask: u32) -> u64 {
        if (mask & 1) != 0 { return ((DiagCodes.locateLine501Offset(src) as u64) << 32) | 1 }
        if (mask & 16) != 0 {
            let fnSp: u64 = DiagCodes.locateComplexFunSpan(src, toks)
            if fnSp != 0 { return fnSp }
        }
        for i in 0..toks.count {
            let t: u64 = toks[i]
            if tokenKind(t) == 0 { break }
            if ((mask & 64) != 0 && AstArena.tokenMatches(src, t, b"as")) || ((mask & 128) != 0 && AstArena.tokenMatches(src, t, b"derive")) || ((mask & 2) != 0 && AstArena.tokenMatches(src, t, b"total")) {
                return ((tokenOffset(t) as u64) << 32) | ((tokenLength(t) as u64) & 0xFFFF_FFFF)
            }
        }
        1
    }

    /// Emits `al verify --stats` tier breakdown (`T0..T3`, separating TCB self-check from user RUP proofs).
    pub static fun printVerifyStats(_ rep: Span<u32>) {
        DriverFS.printStr("  verify-stats: T0(type+effects)=")
        DriverFS.printU32(rep[0])
        DriverFS.printStr(" funs/")
        DriverFS.printU32(rep[1])
        DriverFS.printStr(" calls | T1(bounds)=")
        DriverFS.printU32(rep[4])
        DriverFS.printStr(" | T2(RUP-certified)=")
        DriverFS.printU32(rep[3])
        DriverFS.printStr(rep[2] == 0 ? " | T3(TCB)=ok\n" : " | T3(TCB)=checked\n")
    }

    /// Prints the standard `al check` / `al verify` summary unless in JSON/SARIF mode (emits empty SARIF 2.1.0 when `rep[2] == 0`).
    pub static fun printCheckSummary(diagFlags: u32, t0: u64, isVerify: bool, fileCount: usize, _ rep: Span<u32>) {
        if (diagFlags & 64) != 0 && rep[2] == 0 {
            let emptySarif: Span<u8> = b"{\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"al\"}},\"results\":[]}]}\n"
            let _w: bool = DriverFS.writeAll(1, emptySarif, byteCount: emptySarif.count)
            return
        }
        if (diagFlags & 3) == DiagFmt.fmtJson() { return }
        DriverFS.printStr(isVerify ? "al verify: " : "al check: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(rep[0])
        DriverFS.printStr(" funs, ")
        DriverFS.printU32(rep[1])
        DriverFS.printStr(" calls, ")
        DriverFS.printU32(rep[4])
        DriverFS.printStr(" range-checks")
        if isVerify { DriverFS.printStr(", ")
            DriverFS.printU32(rep[3])
            DriverFS.printStr(" RUP-certified proofs") }
        DriverFS.printStr(", ")
        DriverFS.printU32(rep[2])
        DriverFS.printStr(" errors (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        if isVerify && (diagFlags & 128) != 0 { DriverDiag.printVerifyStats(rep) }
    }

    /// Emits a coded lint diagnostic with fix-it hint for a file with non-zero violation `mask`.
    pub static fun emitLintViolation(diagFlags: u32, mask: u32, _ ruleMsg: Span<u8>, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>) {
        var cc = Span<u32>(stack: 1)
        let sp: u64 = (mask & 16) != 0 ? DiagCodes.locateComplexFunSpanAndCc(src, toks, &cc) : DriverDiag.locateLintSpan(src, toks, mask: mask)
        var mb = Span<u8>(stack: 256)
        let mn: usize = ((mask & 16) != 0 && cc[0] > 12) ? DiagCodes.formatComplexMsg(cc: cc[0], &mb) : 0
        let start: usize = (ruleMsg.count > 0 && ruleMsg[0] == 32) ? 1 : 0
        DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevWarning, DiagCodes.lintCode(mask), mn > 0 ? mb[0..mn] : ruleMsg[start..ruleMsg.count], DiagCodes.lintHelp(mask), path, src, spanInfo: sp != 0 ? sp : 1)
    }
}
test "DriverDiag resolves pool caps and flags cleanly" {
    expect(DriverDiag.maxDiagnosticsPerRun() == 80 && DriverDiag.resolveSrcPoolCap(cArgc: 3, isAuto: false) >= 4_194_304)
    expect(DriverDiag.isDiagValueFlag("--message-format") && DriverDiag.isDiagInlineFlag("--message-format=sarif") && DriverDiag.isDiagInlineFlag("--stats") && DriverDiag.isDiagInlineFlag("--strict-specs"))
}
