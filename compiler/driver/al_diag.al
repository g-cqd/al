/// `al` Compiler Diagnostic Driver (`--message-format=human|short|json|xcode`, `--color=auto|always|never`).
///
/// Renders structured `E`/`W` coded diagnostics with `file:line:col`, source snippets, underline carets,
/// `help:` fix-it hints, multi-error recovery across functions/types/files, and optional ANSI color.
/// Runs ONLY on failure paths (zero hot-path overhead on clean builds).
mod compiler.driver.al_diag

use compiler.ast.arena
use compiler.driver.al1_driver
use compiler.driver.al_fs
use compiler.lint.diag_codes
use compiler.lint.diag_fmt
use compiler.parser.cursor
use compiler.verify.actor_proto_check
use compiler.verify.checker_diag
use compiler.verify.const_check
use compiler.verify.invariant_verify
use compiler.verify.ownership_linear
use compiler.verify.ownership_stmts
use compiler.verify.protocol_axioms
use compiler.verify.sendable_check
use compiler.verify.spec_verify

native fun getenv(_ name: Str) -> Str
native fun isatty(_ fd: i32) -> i32

/// Failure-only diagnostic locator, multi-error collector, and coded formatter for the `al` CLI driver.
pub struct DriverDiag {
    private static fun hasPrefix(_ s: Str, _ pre: Str, preLen: usize) -> bool {
        let sl: usize = DriverFS.strLength(s)
        guard sl >= preLen else { return false }
        let sp = s as *u8
        let pp = pre as *u8
        for i in 0..preLen { if sp[i] != pp[i] { return false } }
        true
    }

    private static fun parseFormatValue(_ v: Str) -> u32 {
        if DriverFS.strEquals(v, "short") { return DiagFmt.fmtShort() }
        if DriverFS.strEquals(v, "json") { return DiagFmt.fmtJson() }
        if DriverFS.strEquals(v, "xcode") { return DiagFmt.fmtXcode() }
        DiagFmt.fmtHuman()
    }

    private static fun parseColorValue(_ v: Str) -> u32 {
        DriverFS.strEquals(v, "always") ? 1 : (DriverFS.strEquals(v, "never") ? 2 : 0)
    }

    /// Computes dynamic source-slab capacity (`AL_SRC_POOL_MB` env clamped `4..1024` MiB, else `4` MiB single-file / `64` MiB graph).
    pub static fun resolveSrcPoolCap(cArgc: i32, isAuto: bool) -> usize {
        let ev: Str = getenv("AL_SRC_POOL_MB")
        if (ev as u64) != 0 && (ev as *u8)[0] >= 48 && (ev as *u8)[0] <= 57 {
            var mb: usize = 0
            for i in 0..4 {
                let c: u8 = (ev as *u8)[i]
                if c < 48 || c > 57 { break }
                mb = mb *% 10 +% ((c -% 48) as usize)
            }
            if mb >= 4 && mb <= 1024 { return mb *% 1_048_576 }
        }
        (!isAuto && cArgc <= 4) ? 4_194_304 : 67_108_864
    }

    /// Returns `true` for two-token diagnostic flags (`--message-format <v>`, `--color <v>`).
    pub static fun isDiagValueFlag(_ arg: Str) -> bool { DriverFS.strEquals(arg, "--message-format") || DriverFS.strEquals(arg, "--color") }

    /// Returns `true` for inline `=` diagnostic flags (`--message-format=...`, `--color=...`).
    pub static fun isDiagInlineFlag(_ arg: Str) -> bool { DriverDiag.hasPrefix(arg, "--message-format=", preLen: 17) || DriverDiag.hasPrefix(arg, "--color=", preLen: 8) }

    /// Scans CLI `(argc, argv)` and packs `diagFlags = fmtMode | (colorMode << 2)`.
    pub static fun parseFlags(argc: i32, _ argv: Str) -> u32 {
        let argvPtr = argv as *u64
        var fmtMode: u32 = DiagFmt.fmtHuman()
        var colorMode: u32 = 0
        var i: i32 = 2
        for i < argc limit 2048 {
            let a = argvPtr[i as usize] as Str
            if DriverFS.strEquals(a, "--message-format") && i +% 1 < argc {
                fmtMode = DriverDiag.parseFormatValue(argvPtr[(i +% 1) as usize] as Str)
                i +%= 2
                continue
            }
            if DriverFS.strEquals(a, "--color") && i +% 1 < argc {
                colorMode = DriverDiag.parseColorValue(argvPtr[(i +% 1) as usize] as Str)
                i +%= 2
                continue
            }
            if DriverDiag.hasPrefix(a, "--message-format=", preLen: 17) {
                fmtMode = DriverDiag.parseFormatValue(((a as u64) +% 17) as Str)
            } else if DriverDiag.hasPrefix(a, "--color=", preLen: 8) {
                colorMode = DriverDiag.parseColorValue(((a as u64) +% 8) as Str)
            }
            i +%= 1
        }
        (fmtMode & 3) | ((colorMode & 3) << 2)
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
        let pStr = ((pathPool.rawPtr as u64) +% (pOff as u64)) as Str
        let pLen: usize = DriverFS.strLength(pStr)
        let hi: usize = pOff +% pLen <= pathPool.count ? (pOff +% pLen) : pathPool.count
        pathPool[pOff..hi]
    }

    /// Reconstructs `srcPool` with its exact dynamic slab capacity recorded in `fileMeta[32_791]` (`SH-C4`).
    pub static fun srcPoolOf(_ ctx: Span<u64>, _ fileMeta: Span<u32>) -> Span<u8> {
        let cap: usize = (fileMeta.count > 32_791 && fileMeta[32_791] != 0) ? (fileMeta[32_791] as usize) : 67_108_864
        unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[4] as Str, cap) }
    }

    /// Formats and writes a single diagnostic to stdout (shared with `DriverDiag` helpers).
    pub static fun emitCoded(
        diagFlags: u32, level: u32, _ code: Span<u8>, _ msg: Span<u8>, _ help: Span<u8>,
        _ path: Span<u8>, _ src: Span<u8>, spanInfo: u64
    ) {
        var out = Span<u8>.allocate(count: 8192)
        defer { out.deallocate() }
        let n: usize = DiagFmt.renderCoded(
            level: level, code, msg, help, path, src,
            byteOff: (spanInfo >> 32) as usize, spanLen: (spanInfo & 0xFFFF_FFFF) as usize,
            formatMode: diagFlags & 3, useColor: DriverDiag.resolveUseColor(diagFlags: diagFlags), &out
        )
        if n > 0 && n <= out.count { let _w: bool = DriverFS.writeAll(1, out[0..n], byteCount: n) }
    }

    private static fun emitKind(diagFlags: u32, kind: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, tokIdx: u32) {
        let ti = tokIdx as usize
        let hasT: bool = ti < toks.count && tokenKind(toks[ti]) != 0
        let off: u64 = hasT ? (tokenOffset(toks[ti]) as u64) : 0
        let len: u64 = hasT ? (tokenLength(toks[ti]) as u64) : 1
        DriverDiag.emitCoded(
            diagFlags: diagFlags, level: DiagFmt.sevError(),
            DiagCodes.errorCode(kind), DiagCodes.errorMessage(kind), DiagCodes.errorHelp(kind),
            path, src, spanInfo: (off << 32) | (len & 0xFFFF_FFFF)
        )
    }

    /// Emits a standalone pre-pipeline error (e.g. unreadable input or failed derive expansion), honoring `--message-format=json`.
    pub static fun emitPrePipelineError(diagFlags: u32, _ code: Span<u8>, _ msg: Span<u8>, _ pathStr: Str) {
        if (diagFlags & 3) != DiagFmt.fmtJson() { return }
        let pSl: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(pathStr, DriverFS.strLength(pathStr)) }
        DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError(), code, msg, b"check input path, imports, and @derive/Codable annotations", pSl, b"", spanInfo: 1)
    }

    /// Emits a rich `file:line:col` diagnostic for a parse error stored in `fileMeta[32_782..32_784]`.
    pub static fun emitParseError(diagFlags: u32, _ ctx: Span<u64>) {
        let fileCount = ctx[0] as usize
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 4096) }
        let pathPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[2] as Str, 524_288) }
        let pathOffs: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[3] as Str, 4096) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 8192) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, ctx[12] as usize) }
        let failPlus1: u32 = fileMeta[32_782]
        if failPlus1 == 0 || ((failPlus1 -% 1) as usize) >= fileCount { return }
        let failIdx = (failPlus1 -% 1) as usize
        let fi = order[failIdx] as usize
        let sOff = srcMeta[fi *% 2] as usize
        let sLen = srcMeta[fi *% 2 +% 1] as usize
        let fSrc: Span<u8> = srcPool[sOff..(sOff +% sLen)]
        let pathSl: Span<u8> = DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi)
        let mBase: usize = failIdx *% 8
        let tO = fileMeta[mBase] as usize
        let tC = fileMeta[mBase +% 1] as usize
        let tokIdx: usize = fileMeta[32_783] > 0 ? ((fileMeta[32_783] -% 1) as usize) : 0
        var byteOff = sLen as u64
        var spanLen: u64 = 1
        var kind: u32 = 15
        if tokIdx < tC && tO +% tokIdx < tokPool.count && tokenKind(tokPool[tO +% tokIdx]) != 0 {
            let tok: u64 = tokPool[tO +% tokIdx]
            byteOff = tokenOffset(tok) as u64
            spanLen = tokenLength(tok) as u64
            kind = (AstArena.tokenMatches(fSrc, tok, b"mut") || AstArena.tokenMatches(fSrc, tok, b"move")) ? 3 : 2
        }
        DriverDiag.emitCoded(
            diagFlags: diagFlags, level: DiagFmt.sevError(),
            DiagCodes.errorCode(kind), DiagCodes.errorMessage(kind), DiagCodes.errorHelp(kind),
            pathSl, fSrc, spanInfo: (byteOff << 32) | (spanLen & 0xFFFF_FFFF)
        )
    }

    private static fun diagInvalidTokens(diagFlags: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>) -> u32 {
        var cnt: u32 = 0
        for ti in 0..toks.count {
            let tk: u8 = tokenKind(toks[ti])
            if tk == 0 || cnt >= 4 { break }
            if tk == 86 {
                DriverDiag.emitKind(diagFlags: diagFlags, kind: 1, path, src, toks, tokIdx: ti as u32)
                cnt +%= 1
            }
        }
        cnt
    }

    private static fun diagOneFn(
        diagFlags: u32, _ path: Span<u8>, _ ctx: Span<u64>, fIdx: usize, ownerTok: u32, fnNode: u32
    ) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 4096) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 8192) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, ctx[12] as usize) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, ctx[13] as usize) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, ctx[14] as usize) }
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[10] as Str, ctx[15] as usize) }
        let symCnt = ctx[11] as u32
        let fi = order[fIdx] as usize
        let mBase: usize = fIdx *% 8
        let src: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
        let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
        let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
        let ext: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
        let fnTok: u32 = AstArena.nodeToken(ast, fnNode)
        var emitted: u32 = 0
        if !ConstCheck.isValidConstant(src, toks, ast, ext, syms, symCount: symCnt, moduleRoot: fileMeta[mBase +% 6], ownerToken: ownerTok, functionNode: fnNode) {
            DriverDiag.emitKind(diagFlags: diagFlags, kind: 4, path, src, toks, tokIdx: fnTok)
            emitted +%= 1
        }
        if OwnershipStmts.checkFunction(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode, ownerToken: ownerTok) > 0 {
            DriverDiag.emitKind(diagFlags: diagFlags, kind: 5, path, src, toks, tokIdx: fnTok)
            emitted +%= 1
        }
        if OwnershipLinear.checkLocalReturnEscape(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode) > 0 {
            DriverDiag.emitKind(diagFlags: diagFlags, kind: 6, path, src, toks, tokIdx: fnTok)
            emitted +%= 1
        }
        if SendableCheck.checkFunction(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode) > 0 {
            DriverDiag.emitKind(diagFlags: diagFlags, kind: 7, path, src, toks, tokIdx: fnTok)
            emitted +%= 1
        }
        if (diagFlags & 16) != 0 {
            var sRep = Span<u32>(stack: 8)
            if SpecVerifier.verifyFunctionSpecWithRoot(src, toks, ast, ext, moduleRoot: fileMeta[mBase +% 6], functionNode: fnNode, &sRep) > 0 {
                DriverDiag.emitKind(diagFlags: diagFlags, kind: 10, path, src, toks, tokIdx: fnTok)
                emitted +%= 1
            }
        }
        var cOut = Span<u32>(stack: 10)
        let cCnt: usize = CheckerDiag.collectFunctionErrTokens(src, toks, ast, ext, syms, symbolCount: symCnt, fIdx: fIdx as u32, functionNode: fnNode, &cOut)
        for ci in 0..cCnt { DriverDiag.emitKind(diagFlags: diagFlags, kind: 0, path, src, toks, tokIdx: cOut[ci +% 1]) }
        emitted +% (cCnt as u32)
    }

    private static fun diagActorMember(
        diagFlags: u32, _ path: Span<u8>, _ ctx: Span<u64>, fIdx: usize, member: u32
    ) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 4096) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 8192) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, ctx[12] as usize) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, ctx[13] as usize) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, ctx[14] as usize) }
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[10] as Str, ctx[15] as usize) }
        let fi = order[fIdx] as usize
        let mBase: usize = fIdx *% 8
        let src: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
        let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
        let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
        let ext: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
        let mk: u32 = AstArena.nodeKind(ast, member)
        let bad: u32 = mk == AstKind.funDeclaration()
            ? ActorProtoCheck.checkActorMethod(src, toks, ast, ext, syms, symbolCount: ctx[11] as u32, functionNode: member)
            : (mk == AstKind.fieldDeclaration() ? ActorProtoCheck.checkActorField(src, toks, ast, syms, symbolCount: ctx[11] as u32, fieldNode: member) : 0)
        if bad > 0 {
            DriverDiag.emitKind(diagFlags: diagFlags, kind: 7, path, src, toks, tokIdx: AstArena.nodeToken(ast, member))
            return 1
        }
        0
    }

    private static fun diagContainer(diagFlags: u32, _ path: Span<u8>, _ ctx: Span<u64>, fIdx: usize, node: u32) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 4096) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 8192) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, ctx[12] as usize) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, ctx[13] as usize) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, ctx[14] as usize) }
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[10] as Str, ctx[15] as usize) }
        let symCnt = ctx[11] as u32
        let fi = order[fIdx] as usize
        let mBase: usize = fIdx *% 8
        let src: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
        let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
        let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
        let ext: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
        var emitted: u32 = 0
        let sk: u32 = AstArena.nodeKind(ast, node)
        let cTok: u32 = AstArena.nodeToken(ast, node)
        let hdrErr: u32 = (sk == AstKind.structDeclaration()
            ? OwnershipLinear.checkStructLinearFields(src, toks, ast, ext, syms, symbolCount: symCnt, structNode: node)
            : OwnershipLinear.checkEnumLocalPayloads(src, toks, ast, ext, syms, symbolCount: symCnt, enumNode: node))
            +% ActorProtoCheck.checkStructOrEnumProtocols(src, toks, ast, ext, syms, symbolCount: symCnt, containerNode: node)
        if hdrErr > 0 {
            DriverDiag.emitKind(diagFlags: diagFlags, kind: 8, path, src, toks, tokIdx: cTok)
            emitted +%= 1
        }
        let mOff = AstArena.nodeA(ast, node) as usize
        let mCnt = AstArena.nodeB(ast, node) as usize
        let isActor: bool = sk == AstKind.structDeclaration() && cTok > 0 && ((cTok -% 1) as usize) < toks.count && AstArena.tokenMatches(src, toks[(cTok -% 1) as usize], b"actor")
        for j in 0..mCnt {
            if mOff +% j >= ext.count || emitted >= 8 { break }
            let m: u32 = ext[mOff +% j]
            if isActor { emitted +%= DriverDiag.diagActorMember(diagFlags: diagFlags, path, ctx, fIdx: fIdx, member: m) }
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration() { emitted +%= DriverDiag.diagOneFn(diagFlags: diagFlags, path, ctx, fIdx: fIdx, ownerTok: cTok, fnNode: m) }
        }
        emitted
    }

    private static fun diagModuleDecls(diagFlags: u32, _ path: Span<u8>, _ ctx: Span<u64>, fIdx: usize, modRoot: u32) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 4096) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 8192) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, ctx[12] as usize) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, ctx[13] as usize) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, ctx[14] as usize) }
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[10] as Str, ctx[15] as usize) }
        let symCnt = ctx[11] as u32
        let fi = order[fIdx] as usize
        let mBase: usize = fIdx *% 8
        let src: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
        let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
        let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
        let ext: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
        var emitted: u32 = 0
        let dOff = AstArena.nodeA(ast, modRoot) as usize
        let dCnt = AstArena.nodeB(ast, modRoot) as usize
        for i in 0..dCnt {
            if dOff +% i >= ext.count || emitted >= 12 { break }
            let d: u32 = ext[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                emitted +%= DriverDiag.diagOneFn(diagFlags: diagFlags, path, ctx, fIdx: fIdx, ownerTok: 0xFFFF_FFFF, fnNode: d)
            } else if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
                emitted +%= DriverDiag.diagContainer(diagFlags: diagFlags, path, ctx, fIdx: fIdx, node: d)
            } else if dk == AstKind.testDeclaration() {
                let te: u32 = OwnershipStmts.checkTest(src, toks, ast, ext, syms, symbolCount: symCnt, testNode: d)
                    +% SendableCheck.checkTest(src, toks, ast, ext, syms, symbolCount: symCnt, testNode: d)
                if te > 0 {
                    DriverDiag.emitKind(diagFlags: diagFlags, kind: 9, path, src, toks, tokIdx: AstArena.nodeToken(ast, d))
                    emitted +%= 1
                }
            }
        }
        if emitted < 12 {
            emitted +%= DriverDiag.diagModuleInvariantsAndAxioms(diagFlags: diagFlags, path, ctx, fIdx: fIdx, modRoot: modRoot)
        }
        emitted
    }

    private static fun diagModuleInvariantsAndAxioms(
        diagFlags: u32, _ path: Span<u8>, _ ctx: Span<u64>, fIdx: usize, modRoot: u32
    ) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 4096) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 8192) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, ctx[12] as usize) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, ctx[13] as usize) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, ctx[14] as usize) }
        let fi = order[fIdx] as usize
        let mBase: usize = fIdx *% 8
        let src: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
        let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
        let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
        let ext: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
        var emitted: u32 = 0
        var vRep = Span<u32>(stack: 8)
        if InvariantVerifier.verifyModuleInvariants(src, toks, ast, ext, moduleRoot: modRoot, &vRep) > 0 {
            DriverDiag.emitKind(diagFlags: diagFlags, kind: 11, path, src, toks, tokIdx: AstArena.nodeToken(ast, modRoot))
            emitted +%= 1
        }
        if (diagFlags & 16) != 0 && ProtocolAxiomVerifier.verifyModuleAxioms(src, toks, ast, ext, moduleRoot: modRoot, &vRep) > 0 {
            DriverDiag.emitKind(diagFlags: diagFlags, kind: 12, path, src, toks, tokIdx: AstArena.nodeToken(ast, modRoot))
            emitted +%= 1
        }
        emitted
    }

    private static fun diagFileCheckOrVerify(diagFlags: u32, isVerify: bool, _ ctx: Span<u64>, fIdx: usize) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 4096) }
        let pathPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[2] as Str, 524_288) }
        let pathOffs: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[3] as Str, 4096) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 32_800) }
        let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 8192) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, ctx[12] as usize) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, ctx[13] as usize) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, ctx[14] as usize) }
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[10] as Str, ctx[15] as usize) }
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
        let errs: u32 = isVerify ? al1_verify_module(src, toks, ast, ext, syms, symCnt, modRoot, &rep) : al1_check_module(src, toks, ast, ext, syms, symCnt, modRoot, &rep)
        if errs == 0 { return 0 }
        let path: Span<u8> = DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi)
        let cnt: u32 = DriverDiag.diagInvalidTokens(diagFlags: diagFlags, path, src, toks)
            +% DriverDiag.diagModuleDecls(diagFlags: diagFlags | (isVerify ? 16 : 0), path, ctx, fIdx: fIdx, modRoot: modRoot)
        if cnt > 0 { return cnt }
        DriverDiag.emitKind(diagFlags: diagFlags, kind: isVerify ? 14 : 0, path, src, toks, tokIdx: rep[9] != 0 ? rep[8] : AstArena.nodeToken(ast, modRoot))
        1
    }

    /// Emits coded `file:line:col` diagnostics for all failing modules after `al check`, `al verify`, or `al build`.
    pub static fun emitCheckVerifyErrors(diagFlags: u32, isVerify: bool, _ ctx: Span<u64>) {
        let fileCount = ctx[0] as usize
        var totalEmitted: u32 = 0
        for idx in 0..fileCount {
            if totalEmitted >= 20 { break }
            totalEmitted +%= DriverDiag.diagFileCheckOrVerify(diagFlags: diagFlags, isVerify: isVerify, ctx, fIdx: idx)
        }
        if totalEmitted == 0 && isVerify && fileCount > 0 {
            let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 4096) }
            let pathPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[2] as Str, 524_288) }
            let pathOffs: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[3] as Str, 4096) }
            let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 32_800) }
            let srcPool: Span<u8> = DriverDiag.srcPoolOf(ctx, fileMeta)
            let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 8192) }
            let fi0 = order[fileCount -% 1] as usize
            let sOff0 = srcMeta[fi0 *% 2] as usize
            DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevError(), DiagCodes.errorCode(13), DiagCodes.errorMessage(13), DiagCodes.errorHelp(13), DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi0), srcPool[sOff0..(sOff0 +% (srcMeta[fi0 *% 2 +% 1] as usize))], spanInfo: 1)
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

    /// Prints the standard `al check` / `al verify` summary unless in JSON mode.
    pub static fun printCheckSummary(diagFlags: u32, t0: u64, isVerify: bool, fileCount: usize, _ rep: Span<u32>) {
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
        if isVerify {
            DriverFS.printStr(", ")
            DriverFS.printU32(rep[3])
            DriverFS.printStr(" RUP-certified proofs")
        }
        DriverFS.printStr(", ")
        DriverFS.printU32(rep[2])
        DriverFS.printStr(" errors (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
    }

    /// Emits a coded lint diagnostic with fix-it hint for a file with non-zero violation `mask`.
    pub static fun emitLintViolation(diagFlags: u32, mask: u32, _ ruleMsg: Span<u8>, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>) {
        var cc = Span<u32>(stack: 1)
        let sp: u64 = (mask & 16) != 0 ? DiagCodes.locateComplexFunSpanAndCc(src, toks, &cc) : DriverDiag.locateLintSpan(src, toks, mask: mask)
        var mb = Span<u8>(stack: 64)
        let mn: usize = ((mask & 16) != 0 && cc[0] > 12) ? DiagCodes.formatComplexMsg(cc: cc[0], &mb) : 0
        let start: usize = (ruleMsg.count > 0 && ruleMsg[0] == 32) ? 1 : 0
        DriverDiag.emitCoded(diagFlags: diagFlags, level: DiagFmt.sevWarning(), DiagCodes.lintCode(mask), mn > 0 ? mb[0..mn] : ruleMsg[start..ruleMsg.count], DiagCodes.lintHelp(mask), path, src, spanInfo: sp != 0 ? sp : 1)
    }
}
