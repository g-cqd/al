/// `al` Compiler Diagnostic Driver (`--message-format=human|short|json|xcode`, `--color=auto|always|never`).
///
/// Renders parse, semantic check, formal verification, and lint diagnostics with `file:line:col`,
/// source line snippets, underline carets, and optional ANSI colors via `DiagFmt`.
/// All diagnostic pinpointing runs ONLY on failure paths (zero hot-path overhead on clean builds).
mod compiler.driver.al_diag

use compiler.ast.arena
use compiler.driver.al1_driver
use compiler.driver.al_fs
use compiler.lint.diag_fmt
use compiler.parser.cursor
use compiler.verify.actor_proto_check
use compiler.verify.const_check
use compiler.verify.ownership_linear
use compiler.verify.ownership_stmts
use compiler.verify.sendable_check
use compiler.verify.spec_verify

native fun getenv(_ name: Str) -> Str
native fun isatty(_ fd: i32) -> i32

/// Failure-only diagnostic locator and formatter for the `al` CLI driver.
pub struct DriverDiag {
    private static fun hasPrefix(_ s: Str, _ pre: Str, preLen: usize) -> bool {
        let sl: usize = DriverFS.strLength(s)
        if sl < preLen {
            return false
        }
        for i in 0..preLen {
            if (s as *u8)[i] != (pre as *u8)[i] {
                return false
            }
        }
        true
    }

    private static fun parseFormatValue(_ v: Str) -> u32 {
        if DriverFS.strEquals(v, "short") { return DiagFmt.fmtShort() }
        if DriverFS.strEquals(v, "json") { return DiagFmt.fmtJson() }
        if DriverFS.strEquals(v, "xcode") { return DiagFmt.fmtXcode() }
        DiagFmt.fmtHuman()
    }

    private static fun parseColorValue(_ v: Str) -> u32 {
        if DriverFS.strEquals(v, "always") { return 1 }
        if DriverFS.strEquals(v, "never") { return 2 }
        0
    }

    /// Returns `true` for two-token diagnostic flags (`--message-format <v>`, `--color <v>`).
    pub static fun isDiagValueFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--message-format") || DriverFS.strEquals(arg, "--color")
    }

    /// Returns `true` for inline `=` diagnostic flags (`--message-format=...`, `--color=...`).
    pub static fun isDiagInlineFlag(_ arg: Str) -> bool {
        DriverDiag.hasPrefix(arg, "--message-format=", preLen: 17)
            || DriverDiag.hasPrefix(arg, "--color=", preLen: 8)
    }

    /// Scans CLI `(argc, argv)` and packs `diagFlags = fmtMode | (colorMode << 2)`.
    pub static fun parseFlags(argc: i32, _ argv: Str) -> u32 {
        var fmtMode: u32 = DiagFmt.fmtHuman()
        var colorMode: u32 = 0
        var i: i32 = 2
        for i < argc limit 2048 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, at: i as u64) }
            if DriverFS.strEquals(a, "--message-format") && i +% 1 < argc {
                fmtMode = DriverDiag.parseFormatValue(unsafe { UnsafeRawBuffer.argvAt(argv, at: (i +% 1) as u64) })
                i +%= 2
                continue
            }
            if DriverFS.strEquals(a, "--color") && i +% 1 < argc {
                colorMode = DriverDiag.parseColorValue(unsafe { UnsafeRawBuffer.argvAt(argv, at: (i +% 1) as u64) })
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
        if (diagFlags & 3) != DiagFmt.fmtHuman() {
            return false
        }
        let colorMode: u32 = (diagFlags >> 2) & 3
        if colorMode == 1 { return true }
        if colorMode == 2 { return false }
        let noColor: Str = getenv("NO_COLOR")
        if (noColor as u64) != 0 && (noColor as *u8)[0] != 0 {
            return false
        }
        let forceColor: Str = getenv("CLICOLOR_FORCE")
        if (forceColor as u64) != 0 && (forceColor as *u8)[0] != 0 && (forceColor as *u8)[0] != 48 {
            return true
        }
        isatty(1) != 0
    }

    private static fun pathSliceAt(_ pathPool: Span<u8>, _ pathOffs: Span<u32>, fi: usize) -> Span<u8> {
        let pOff = pathOffs[fi] as usize
        let pStr = ((pathPool.rawPtr as u64) +% (pOff as u64)) as Str
        let pLen: usize = DriverFS.strLength(pStr)
        let hi: usize = pOff +% pLen <= pathPool.count ? (pOff +% pLen) : pathPool.count
        pathPool[pOff..hi]
    }

    /// Formats and writes a single diagnostic to stdout (`spanInfo = (byteOff << 32) | spanLen`).
    pub static fun emitPacked(
        diagFlags: u32, level: u32, _ msg: Span<u8>, _ path: Span<u8>, _ src: Span<u8>, spanInfo: u64
    ) {
        let byteOff = (spanInfo >> 32) as usize
        let spanLen = (spanInfo & 0xFFFF_FFFF) as usize
        var out = Span<u8>(stack: 2048)
        let n: usize = DiagFmt.render(
            level: level, msg, path, src, byteOff: byteOff, spanLen: spanLen,
            formatMode: diagFlags & 3, useColor: DriverDiag.resolveUseColor(diagFlags: diagFlags), &out
        )
        if n > 0 && n <= out.count {
            let _w: bool = DriverFS.writeAll(1, out[0..n], byteCount: n)
        }
    }

    private static fun emitTokDiag(
        diagFlags: u32, _ msg: Span<u8>, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>, tokIdx: u32
    ) {
        let ti = tokIdx as usize
        var off: u64 = 0
        var len: u64 = 1
        if ti < toks.count && tokenKind(toks[ti]) != 0 {
            off = tokenOffset(toks[ti]) as u64
            len = tokenLength(toks[ti]) as u64
        }
        DriverDiag.emitPacked(diagFlags: diagFlags, level: DiagFmt.sevError(), msg, path, src, spanInfo: (off << 32) | (len & 0xFFFF_FFFF))
    }

    private static fun parseErrorMessage(_ src: Span<u8>, tok: u64) -> Span<u8> {
        if AstArena.tokenMatches(src, tok, b"mut") || AstArena.tokenMatches(src, tok, b"move") {
            return b"parse error: retired parameter modifier (use 'inout T' or 'consuming T')"
        }
        b"parse error: unexpected token"
    }

    /// Emits a rich `file:line:col` diagnostic for a parse error stored in `fileMeta[8206..8208]`.
    pub static fun emitParseError(diagFlags: u32, _ ctx: Span<u64>) {
        let fileCount = ctx[0] as usize
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 1024) }
        let pathPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[2] as Str, 131_072) }
        let pathOffs: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[3] as Str, 1024) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[4] as Str, 12_582_912) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 2048) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, 8_388_608) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 8224) }
        let failPlus1: u32 = fileMeta[8206]
        if failPlus1 == 0 || ((failPlus1 -% 1) as usize) >= fileCount {
            return
        }
        let failIdx = (failPlus1 -% 1) as usize
        let fi = order[failIdx] as usize
        let sOff = srcMeta[fi *% 2] as usize
        let sLen = srcMeta[fi *% 2 +% 1] as usize
        let fSrc: Span<u8> = srcPool[sOff..(sOff +% sLen)]
        let pathSl: Span<u8> = DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi)
        let mBase: usize = failIdx *% 8
        let tO = fileMeta[mBase] as usize
        let tC = fileMeta[mBase +% 1] as usize
        let tokIdx: usize = fileMeta[8207] > 0 ? ((fileMeta[8207] -% 1) as usize) : 0
        var byteOff = sLen as u64
        var spanLen: u64 = 1
        var msg: Span<u8> = b"parse error: unexpected end of file"
        if tokIdx < tC && tO +% tokIdx < tokPool.count && tokenKind(tokPool[tO +% tokIdx]) != 0 {
            let tok: u64 = tokPool[tO +% tokIdx]
            byteOff = tokenOffset(tok) as u64
            spanLen = tokenLength(tok) as u64
            msg = DriverDiag.parseErrorMessage(fSrc, tok: tok)
        }
        DriverDiag.emitPacked(diagFlags: diagFlags, level: DiagFmt.sevError(), msg, pathSl, fSrc, spanInfo: (byteOff << 32) | (spanLen & 0xFFFF_FFFF))
    }

    private static fun diagInvalidToken(diagFlags: u32, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>) -> bool {
        for ti in 0..toks.count {
            let tk: u8 = tokenKind(toks[ti])
            if tk == 0 {
                break
            }
            if tk == 86 {
                DriverDiag.emitTokDiag(diagFlags: diagFlags, b"invalid lexical token", path, src, toks, tokIdx: ti as u32)
                return true
            }
        }
        false
    }

    private static fun diagOneFn(
        diagFlags: u32, _ path: Span<u8>, _ ctx: Span<u64>, fIdx: usize, ownerTok: u32, fnNode: u32
    ) -> bool {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 1024) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[4] as Str, 12_582_912) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 2048) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, 8_388_608) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, 33_554_432) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, 16_777_216) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 8224) }
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[10] as Str, ctx[0] > 128 ? 163_840 : 40_960) }
        let symCnt = ctx[11] as u32
        let fi = order[fIdx] as usize
        let mBase: usize = fIdx *% 8
        let src: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
        let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
        let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
        let ext: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
        let fnTok: u32 = AstArena.nodeToken(ast, fnNode)
        if !ConstCheck.isValidConstant(src, toks, ast, ext, syms, symCount: symCnt, moduleRoot: fileMeta[mBase +% 6], ownerToken: ownerTok, functionNode: fnNode) {
            DriverDiag.emitTokDiag(diagFlags: diagFlags, b"invalid compile-time constant expression", path, src, toks, tokIdx: fnTok)
            return true
        }
        if OwnershipStmts.checkFunction(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode, ownerToken: ownerTok) > 0 {
            DriverDiag.emitTokDiag(diagFlags: diagFlags, b"ownership, linear-type, or immutability violation", path, src, toks, tokIdx: fnTok)
            return true
        }
        if OwnershipLinear.checkLocalReturnEscape(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode) > 0 {
            DriverDiag.emitTokDiag(diagFlags: diagFlags, b"non-escaping local value escapes function boundary", path, src, toks, tokIdx: fnTok)
            return true
        }
        if SendableCheck.checkFunction(src, toks, ast, ext, syms, symbolCount: symCnt, functionNode: fnNode) > 0 {
            DriverDiag.emitTokDiag(diagFlags: diagFlags, b"non-Sendable value crosses concurrency boundary", path, src, toks, tokIdx: fnTok)
            return true
        }
        if (diagFlags & 16) != 0 {
            var sRep = Span<u32>(stack: 8)
            if SpecVerifier.verifyFunctionSpecWithRoot(src, toks, ast, ext, moduleRoot: fileMeta[mBase +% 6], functionNode: fnNode, &sRep) > 0 {
                DriverDiag.emitTokDiag(diagFlags: diagFlags, b"spec contract or static safety obligation failed", path, src, toks, tokIdx: fnTok)
                return true
            }
        }
        false
    }

    private static fun diagContainer(diagFlags: u32, _ path: Span<u8>, _ ctx: Span<u64>, fIdx: usize, node: u32) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 1024) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[4] as Str, 12_582_912) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 2048) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, 8_388_608) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, 33_554_432) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, 16_777_216) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 8224) }
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[10] as Str, ctx[0] > 128 ? 163_840 : 40_960) }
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
            DriverDiag.emitTokDiag(diagFlags: diagFlags, b"invalid type ownership, Sendable, or protocol conformance", path, src, toks, tokIdx: cTok)
            emitted +%= 1
        }
        let mOff = AstArena.nodeA(ast, node) as usize
        let mCnt = AstArena.nodeB(ast, node) as usize
        for j in 0..mCnt {
            if mOff +% j >= ext.count || emitted >= 4 {
                break
            }
            let m: u32 = ext[mOff +% j]
            if AstArena.nodeKind(ast, m) == AstKind.funDeclaration()
                && DriverDiag.diagOneFn(diagFlags: diagFlags, path, ctx, fIdx: fIdx, ownerTok: cTok, fnNode: m)
            {
                emitted +%= 1
            }
        }
        emitted
    }

    private static fun diagModuleDecls(
        diagFlags: u32, _ path: Span<u8>, _ ctx: Span<u64>, fIdx: usize, modRoot: u32
    ) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 1024) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[4] as Str, 12_582_912) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 2048) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, 8_388_608) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, 33_554_432) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, 16_777_216) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 8224) }
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[10] as Str, ctx[0] > 128 ? 163_840 : 40_960) }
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
            if dOff +% i >= ext.count || emitted >= 6 {
                break
            }
            let d: u32 = ext[dOff +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() && DriverDiag.diagOneFn(diagFlags: diagFlags, path, ctx, fIdx: fIdx, ownerTok: 0xFFFF_FFFF, fnNode: d) {
                emitted +%= 1
            } else if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
                emitted +%= DriverDiag.diagContainer(diagFlags: diagFlags, path, ctx, fIdx: fIdx, node: d)
            } else if dk == AstKind.testDeclaration() {
                let te: u32 = OwnershipStmts.checkTest(src, toks, ast, ext, syms, symbolCount: symCnt, testNode: d)
                    +% SendableCheck.checkTest(src, toks, ast, ext, syms, symbolCount: symCnt, testNode: d)
                if te > 0 {
                    DriverDiag.emitTokDiag(diagFlags: diagFlags, b"ownership or Sendable violation in test block", path, src, toks, tokIdx: AstArena.nodeToken(ast, d))
                    emitted +%= 1
                }
            }
        }
        emitted
    }

    private static fun diagFileCheckOrVerify(diagFlags: u32, isVerify: bool, _ ctx: Span<u64>, fIdx: usize) -> u32 {
        let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 1024) }
        let pathPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[2] as Str, 131_072) }
        let pathOffs: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[3] as Str, 1024) }
        let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[4] as Str, 12_582_912) }
        let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 2048) }
        let tokPool: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[6] as Str, 8_388_608) }
        let astPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[7] as Str, 33_554_432) }
        let extPool: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[8] as Str, 16_777_216) }
        let fileMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[9] as Str, 8224) }
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(ctx[10] as Str, ctx[0] > 128 ? 163_840 : 40_960) }
        let symCnt = ctx[11] as u32
        let fi = order[fIdx] as usize
        let mBase: usize = fIdx *% 8
        let src: Span<u8> = srcPool[(srcMeta[fi *% 2] as usize)..((srcMeta[fi *% 2] as usize) +% (srcMeta[fi *% 2 +% 1] as usize))]
        let toks: Span<u64> = tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 1] as usize))]
        let ast: Span<u32> = astPool[(fileMeta[mBase +% 2] as usize)..((fileMeta[mBase +% 2] as usize) +% (fileMeta[mBase +% 3] as usize))]
        let ext: Span<u32> = extPool[(fileMeta[mBase +% 4] as usize)..((fileMeta[mBase +% 4] as usize) +% (fileMeta[mBase +% 5] as usize))]
        let modRoot: u32 = fileMeta[mBase +% 6]
        var rep = Span<u32>(stack: 8)
        rep[7] = fIdx as u32
        let errs: u32 = isVerify ? al1_verify_module(src, toks, ast, ext, syms, symCnt, modRoot, &rep) : al1_check_module(src, toks, ast, ext, syms, symCnt, modRoot, &rep)
        if errs == 0 {
            return 0
        }
        let path: Span<u8> = DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi)
        if DriverDiag.diagInvalidToken(diagFlags: diagFlags, path, src, toks) {
            return 1
        }
        let effFlags: u32 = diagFlags | (isVerify ? 16 : 0)
        let emitted: u32 = DriverDiag.diagModuleDecls(diagFlags: effFlags, path, ctx, fIdx: fIdx, modRoot: modRoot)
        if emitted > 0 {
            return emitted
        }
        let msg: Span<u8> = isVerify
            ? b"verification failed (spec contract, invariant, axiom, effect, or capability check)"
            : b"semantic check failed (type, call, effect, or constant-time check)"
        DriverDiag.emitTokDiag(diagFlags: diagFlags, msg, path, src, toks, tokIdx: AstArena.nodeToken(ast, modRoot))
        1
    }

    /// Emits `file:line:col` diagnostics for all failing modules after `al check`, `al verify`, or `al build`.
    pub static fun emitCheckVerifyErrors(diagFlags: u32, isVerify: bool, _ ctx: Span<u64>) {
        let fileCount = ctx[0] as usize
        var totalEmitted: u32 = 0
        for idx in 0..fileCount {
            if totalEmitted >= 16 {
                break
            }
            totalEmitted +%= DriverDiag.diagFileCheckOrVerify(diagFlags: diagFlags, isVerify: isVerify, ctx, fIdx: idx)
        }
        if totalEmitted == 0 && isVerify && fileCount > 0 {
            let order: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[1] as Str, 1024) }
            let pathPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[2] as Str, 131_072) }
            let pathOffs: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[3] as Str, 1024) }
            let srcPool: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(ctx[4] as Str, 12_582_912) }
            let srcMeta: Span<u32> = unsafe { UnsafeRawBuffer.makeSpan<u32>(ctx[5] as Str, 2048) }
            let fi0 = order[fileCount -% 1] as usize
            let sOff0 = srcMeta[fi0 *% 2] as usize
            let sLen0 = srcMeta[fi0 *% 2 +% 1] as usize
            let path0: Span<u8> = DriverDiag.pathSliceAt(pathPool, pathOffs, fi: fi0)
            DriverDiag.emitPacked(
                diagFlags: diagFlags, level: DiagFmt.sevError(),
                b"cross-module capability or proven-module trust boundary violation",
                path0, srcPool[sOff0..(sOff0 +% sLen0)], spanInfo: 1
            )
        }
    }

    private static fun locateLine501Offset(_ src: Span<u8>) -> usize {
        var ln: usize = 1
        for i in 0..src.count {
            if src[i] == 10 {
                ln +%= 1
                if ln == 501 {
                    return i +% 1 < src.count ? (i +% 1) : i
                }
            }
        }
        0
    }

    private static fun locateLintSpan(_ src: Span<u8>, _ toks: Span<u64>, mask: u32) -> u64 {
        if (mask & 1) != 0 {
            return ((DriverDiag.locateLine501Offset(src) as u64) << 32) | 1
        }
        for i in 0..toks.count {
            let t: u64 = toks[i]
            if tokenKind(t) == 0 {
                break
            }
            if ((mask & 64) != 0 && AstArena.tokenMatches(src, t, b"as"))
                || ((mask & 128) != 0 && AstArena.tokenMatches(src, t, b"derive"))
                || ((mask & 2) != 0 && AstArena.tokenMatches(src, t, b"total"))
            {
                return ((tokenOffset(t) as u64) << 32) | ((tokenLength(t) as u64) & 0xFFFF_FFFF)
            }
        }
        1
    }

    /// Prints the standard `al lint` / `al check` / `al verify` summary unless in JSON mode.
    pub static fun printCheckSummary(
        diagFlags: u32, t0: u64, isVerify: bool, fileCount: usize, _ rep: Span<u32>
    ) {
        if (diagFlags & 3) == DiagFmt.fmtJson() {
            return
        }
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

    /// Emits a formatted lint diagnostic for a file with non-zero violation `mask`.
    pub static fun emitLintViolation(
        diagFlags: u32, mask: u32, _ ruleMsg: Span<u8>, _ path: Span<u8>, _ src: Span<u8>, _ toks: Span<u64>
    ) {
        let sp: u64 = DriverDiag.locateLintSpan(src, toks, mask: mask)
        let start: usize = (ruleMsg.count > 0 && ruleMsg[0] == 32) ? 1 : 0
        DriverDiag.emitPacked(diagFlags: diagFlags, level: DiagFmt.sevWarning(), ruleMsg[start..ruleMsg.count], path, src, spanInfo: sp)
    }
}
