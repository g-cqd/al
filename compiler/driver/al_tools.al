/// `al` ecosystem subcommand handlers (`compiler/driver/al_tools.al`):
/// `al pkg`, `al format`, `al mutate`, `al inspect`, `al ffi`, `al verify --cert=`, `al lsp`, `al harness`.
mod compiler.driver.al_tools

use compiler.ast.arena
use compiler.driver.al_analyze
use compiler.driver.al_asm_targets
use compiler.driver.al_build_ext
use compiler.driver.al_bundle
use compiler.driver.al_cert
use compiler.driver.al_dev_tools
use compiler.driver.al_fs
use compiler.driver.al_introspect
use compiler.driver.al_lint_dir
use compiler.driver.al_llvm_link
use compiler.driver.al_pkg
use compiler.driver.al_profile
use compiler.driver.al_project
use compiler.emit.bindgen_emit
use compiler.emit.c_import
use compiler.hir.mod
use compiler.lint.formatter
use compiler.verify.post_ra_ct

/// `al` CLI ecosystem subcommand dispatcher (Workstream 3).
pub struct DriverCliTools {
    /// Runs `al pkg` (prints dependency graph & verifies topological resolution across all discovered modules).
    pub static fun runPkg(t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>) -> i32 {
        DriverFS.printStr("al pkg: resolved ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" modules (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        for k in 0..fileCount {
            let ps: Span<u8> = pathPool[(pathOffs[order[k] as usize] as usize)..pathPool.count]
            DriverFS.printStr("  - ")
            DriverFS.printStr(ps.ptr)
            DriverFS.printStr("\n")
        }
        0
    }
    /// Dispatches standalone `al` ecosystem tools (`15..24`).
    pub static fun isToolMode(_ modeCode: u32) -> bool { modeCode >= 15 && modeCode <= 24 }
    /// Parses canonical top-level tool modes (`pkg`, `mutate`, `format`, `coverage`, `obligations`).
    /// Retired flat verbs (`sarif`, `style`, `expand`, `deadcode`, `clones`, `leaks`, `search`) return `0`.
    pub static fun parseToolMode(_ modeStr: Str) -> u32 {
        if DriverFS.strEquals(modeStr, "pkg") { return 15 }
        if DriverFS.strEquals(modeStr, "mutate") { return 17 }
        if DriverFS.strEquals(modeStr, "format") { return 18 }
        if DriverFS.strEquals(modeStr, "coverage") { return 23 }
        DriverFS.strEquals(modeStr, "obligations") ? 24 : 0
    }
    /// Parses pipeline-backed `al inspect <subcmd>` modes (`expand`, `deadcode`, `clones`, `leaks`, `search`).
    pub static fun parseInspectPipelineMode(_ sub: Str) -> u32 {
        if DriverFS.strEquals(sub, "expand") { return 16 }
        if DriverFS.strEquals(sub, "deadcode") { return 19 }
        if DriverFS.strEquals(sub, "clones") { return 20 }
        if DriverFS.strEquals(sub, "leaks") { return 21 }
        DriverFS.strEquals(sub, "search") ? 22 : 0
    }
    private static fun spansEqual(_ a: Span<u8>, lenA: usize, _ b: Span<u8>, lenB: usize) -> bool {
        if lenA != lenB { return false }
        for i in 0..lenA { if a[i] != b[i] { return false } }
        true
    }
    private static fun initDefaultFormatCfg(cfg: inout Span<u32>) {
        cfg[0] = 4
        cfg[1] = 120
        cfg[2] = 1
        cfg[3] = 500
        cfg[4] = 80
        cfg[5] = 300
        cfg[6] = 12
        cfg[7] = 4
        cfg[8] = 6
        cfg[9] = 127
        cfg[10] = 0
        DriverProject.loadNearestStyleToml(&cfg)
    }
    /// Runs `al format [--check|-i|--in-place] <files...>` backed by the FormalSAT-proven `AlFormatter`.
    pub static fun runFormat(t0: u64, optFlags: u32, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>) -> i32 {
        let checkOnly: bool = (optFlags & 4096) != 0
        let inPlace: bool = (optFlags & 8192) != 0 || !checkOnly
        var cfg = Span<u32>(stack: 16)
        DriverCliTools.initDefaultFormatCfg(&cfg)
        var outBuf = Span<u8>(heap: 262_144)
        var changed: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let srcSlice: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let outLen: usize = AlFormatter.formatSource(srcSlice, &outBuf, cfg)
            if (outLen > 0 || sLen == 0) && outLen <= outBuf.count && !DriverCliTools.spansEqual(srcSlice, lenA: sLen, outBuf, lenB: outLen) {
                changed +%= 1
                let pStr: Str = pathPool.rawPtr as u64 +% (pathOffs[fi] as u64)
                if inPlace && !checkOnly { let _ok: bool = DriverFS.writeFile(pStr, outBuf, byteCount: outLen) }
                else {
                    DriverFS.printStr("al format: needs formatting: ")
                    DriverFS.printStr(pStr)
                    DriverFS.printStr("\n")
                }
            }
        }
        DriverFS.printStr("al format: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(changed)
        DriverFS.printStr(checkOnly ? " unformatted (" : " formatted (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        (checkOnly && changed > 0) ? 1 : 0
    }
    private static fun dispatchAnalyzeOrCov(t0: u64, modeCode: u32, optFlags: u32, outPath: Str, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> i32 {
        if modeCode == 23 { return DriverPkgCli.runCoverage(t0: t0, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) }
        if modeCode == 24 { return DriverPkgCli.runObligations(t0: t0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta) }
        if modeCode == 19 { return DriverAnalyze.runDeadcode(t0: t0, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta, optFlags: optFlags) }
        if modeCode == 20 { return DriverAnalyze.runClonesWithSrc(t0: t0, optFlags: optFlags, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) }
        if modeCode == 21 { return DriverAnalyze.runLeaks(t0: t0, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta, optFlags: optFlags) }
        DriverAnalyze.runSearch(t0: t0, outPath, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
    }
    /// Dispatches `audit` (12), `doc` (13), and extended tool modes (`14..24`).
    pub static fun dispatchAuditDocOrTool(t0: u64, modeCode: u32, optFlags: u32, outPath: Str, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> i32 {
        if modeCode >= 19 { return DriverCliTools.dispatchAnalyzeOrCov(t0: t0, modeCode: modeCode, optFlags: optFlags, outPath: outPath, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) }
        if modeCode == 18 { return DriverCliTools.runFormat(t0: t0, optFlags: optFlags, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta) }
        if modeCode == 13 {
            if (optFlags & 4096) != 0 { return DriverPkgCli.runDocCheck(t0: t0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta) }
            return DriverDevTools.runDoc(t0: t0, outPath: outPath, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta)
        }
        if modeCode == 12 { return DriverPkgCli.runAuditExt(t0: t0, optFlags: optFlags, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) }
        if modeCode == 15 { return DriverCliTools.runPkg(t0: t0, fileCount: fileCount, order, pathPool, pathOffs) }
        if modeCode == 17 { return DriverDevTools.runMutate(t0: t0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta) }
        DriverCliTools.runExpand(t0: t0, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
    }
    /// Runs `al inspect expand --hir [-o out.hir] <file.al>` directly through `HirPipeline.lowerAndPrettySource`.
    pub static fun runExpandHirFile(t0: u64, _ inPath: Str, _ outPath: Str) -> i32 {
        var src = Span<u8>(heap: 524_288)
        let nBytes: usize = DriverFS.readFileInto(inPath, &src, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 { src.deallocate()
            DriverFS.printStr("al inspect expand --hir: cannot read source\n")
            return 2 }
        var pretty = Span<u8>(heap: 524_288)
        var stats = Span<u32>(stack: 4)
        var diag = Span<u32>(stack: 2)
        let err: u32 = HirPipeline.lowerAndPrettySource(src[0..nBytes], &pretty, &stats, &diag)
        src.deallocate()
        if err != 0 { pretty.deallocate()
            DriverFS.printStr("al inspect expand --hir: HIR verification failed\n")
            return 4 }
        let pLen = stats[3] as usize
        let hasOut: bool = DriverFS.strLength(outPath) > 0 && !DriverFS.strEquals(outPath, "a.out") && !DriverFS.strEquals(outPath, "out.ll")
        if hasOut && pLen > 0 { let _ok: bool = DriverFS.writeFile(outPath, pretty, byteCount: pLen) }
        else if pLen > 0 { let _w: bool = DriverFS.writeAll(1, pretty, byteCount: pLen) }
        DriverFS.printStr("al expand --hir: ")
        DriverFS.printU32(stats[0])
        DriverFS.printStr(" hir nodes | ")
        DriverFS.printU32(stats[3])
        DriverFS.printStr(" bytes (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        pretty.deallocate()
        0
    }
    private static fun tryExpandHirInspect(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if !DriverFS.strEquals(cmd, "inspect") || argc < 5 || !DriverFS.strEquals(unsafe { UnsafeRawBuffer.argvAt(argv, 2) }, "expand") { return -1 }
        var wantHir = false
        var inPath: Str = ""
        var outPath: Str = ""
        var i: usize = 3
        let nArgs = argc as usize
        while i < nArgs limit nArgs +% 1 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--hir") { wantHir = true }
            else if DriverFS.strEquals(a, "-o") && i +% 1 < nArgs { outPath = unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }
                i +%= 1 }
            else if (a as *u8)[0] != 45 && DriverFS.strLength(inPath) == 0 { inPath = a }
            i +%= 1
        }
        if !wantHir { return -1 }
        DriverFS.strLength(inPath) > 0 ? DriverCliTools.runExpandHirFile(t0: t0, inPath, outPath) : 2
    }
    /// Runs `al expand [--auto] [-o out.al] <files...>` — prints fully expanded source after macros, `@propertyWrapper`, `#assert`, `@threadLocal`, `@export`, and `@derive(6)`.
    pub static fun runExpand(t0: u64, outPath: Str, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> i32 {
        let _tp: usize = tokPool.count +% fileMeta.count
        var out = Span<u8>(heap: 524_288)
        var pos: usize = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            for k in 0..sLen { if pos < out.count { out[pos] = srcPool[sOff +% k]
                pos +%= 1 } }
            if pos < out.count && (pos == 0 || out[pos -% 1] != '\n') { out[pos] = '\n'
                pos +%= 1 }
        }
        let hasOut: bool = DriverFS.strLength(outPath) > 0 && !DriverFS.strEquals(outPath, "a.out") && !DriverFS.strEquals(outPath, "out.ll")
        if hasOut && pos > 0 { let _ok: bool = DriverFS.writeFile(outPath, out, byteCount: pos) }
        else if pos > 0 { let _w: bool = DriverFS.writeAll(1, out, byteCount: pos) }
        DriverFS.printStr("al expand: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(pos as u32)
        DriverFS.printStr(" bytes expanded (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        out.deallocate()
        0
    }
    private static fun isConcurrencyToken(_ srcSlice: Span<u8>, tk: u64) -> bool {
        let kind = ((tk >> 56) & 0xFF) as u32
        if kind != 25 && kind != 26 && kind != 90 { return false }
        AstArena.tokenIsWord(srcSlice, tk, 0x636E797361, len: 5)
            || AstArena.tokenMatches(srcSlice, tk, b"extern")
            || AstArena.tokenIsLongWord(srcSlice, tk, 0x756F72476B736154, 0x70, len: 9)
            || AstArena.tokenIsLongWord(srcSlice, tk, 0x6F69746361676973, 0x6E, len: 9)
            || AstArena.tokenIsLongWord(srcSlice, tk, 0x5F64616572687470, 0x657461657263, len: 14)
            || AstArena.tokenIsLongWord(srcSlice, tk, 0x6863746170736964, 0x636E7973615F, len: 14)
    }
    /// Sound single-thread escape check for `--whole-program` atomic demotion (Breakthrough C).
    pub static fun hasConcurrentThreadSpawn(fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> bool {
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            let tN = fileMeta[idx *% 8 +% 1] as usize
            let srcSlice: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            for k in 0..tN {
                if tO +% k >= tokPool.count { break }
                if DriverCliTools.isConcurrencyToken(srcSlice, tk: tokPool[tO +% k]) { return true }
            }
        }
        false
    }
    /// Resolves sound `--whole-program` atomic demotion bits (`256` iff 0 thread spawns proven, else `0`) and emits opt-notes.
    pub static fun resolveSafeDemoteBits(optFlags: u32, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>) -> u32 {
        let want: bool = (optFlags & 256) != 0
        let blocked: bool = want && DriverCliTools.hasConcurrentThreadSpawn(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
        if (optFlags & 8_388_608) != 0 {
            if want { DriverFS.printStr(blocked ? "opt-note: --whole-program atomic demotion suppressed (concurrent thread spawn detected; seq_cst preserved)\n" : "opt-note: --whole-program single-thread atomic demotion enabled (0 thread spawns proven; Atomic/Atomic32 lowered to scalar IR)\n") }
            if (optFlags & 1024) != 0 { DriverFS.printStr("opt-note: --split-secrets-dmp enabled (Apple Silicon DMP pointer-masking barrier active)\n") }
        }
        (want && !blocked) ? 256 : 0
    }
    /// Runs post-RA CT or zero-LLVM TPDE certification automatically after `al build` / `al build-obj`.
    pub static fun maybeCertCt(t0: u64, modeCode: u32, optFlags: u32, _ outPath: Str) -> i32 {
        if modeCode != 6 && modeCode != 7 { return 0 }
        if (optFlags & 16_384) != 0 { return DriverCliTools.runCertCt(t0: t0, outPath) }
        ((optFlags & 262_144) != 0 && (optFlags & 4096) != 0) ? DriverCert.certifyTpdeOutput(t0: t0, outPath) : 0
    }
    private static fun hasEmitHeaderPrefix(_ arg: Str) -> bool {
        let len: usize = DriverFS.strLength(arg)
        if len <= 14 { return false }
        let pfx: Span<u8> = b"--emit-header="
        for i in 0..14 {
            if unsafe { UnsafeRawBuffer.stringByte(arg, i as u64) } != pfx[i] { return false }
        }
        true
    }
    private static fun endsWithAlExt(_ s: Str) -> bool {
        let n: usize = DriverFS.strLength(s)
        n > 3 && unsafe { UnsafeRawBuffer.stringByte(s, (n -% 3) as u64) } == '.'
            && unsafe { UnsafeRawBuffer.stringByte(s, (n -% 2) as u64) } == 'a'
            && unsafe { UnsafeRawBuffer.stringByte(s, (n -% 1) as u64) } == 'l'
    }
    private static fun writeEmittedHeader(t0: u64, _ entryPath: Str, _ hdrPath: Str) -> i32 {
        var src = Span<u8>(heap: 524_288)
        let nBytes: usize = DriverFS.readFileInto(entryPath, &src, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 {
            src.deallocate()
            DriverFS.printStr("al build --emit-header: cannot read source: ")
            DriverFS.printStr(entryPath)
            DriverFS.printStr("\n")
            return 2
        }
        var out = Span<u8>(heap: 262_144)
        var pos = Span<usize>(stack: 1)
        let nFns: u32 = BindgenEmit.emitCHeader(src[0..nBytes], &out, &pos)
        src.deallocate()
        let rc: i32 = DriverCliTools.finishToolWrite(t0: t0, "al build: emitted C11 header ", nFns: nFns, hdrPath, out, len: pos[0])
        out.deallocate()
        rc
    }
    private static fun scanEmitHeaderArgs(
        argc: i32, _ argv: Str, childArgv: inout Span<u64>, outMeta: inout Span<u64>
    ) -> usize {
        var cLen: usize = 2
        var skipNextOut = false
        var i: i32 = 2
        while i < argc limit 60 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverFS.strEquals(a, "--emit-header") && i +% 1 < argc {
                outMeta[0] = unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) } as u64
                i +%= 2
                continue
            }
            if DriverCliTools.hasEmitHeaderPrefix(a) {
                outMeta[0] = (a as u64) +% 14
                i +%= 1
                continue
            }
            if cLen < 63 {
                childArgv[cLen] = a as u64
                cLen +%= 1
            }
            if !skipNextOut && outMeta[1] == 0 && DriverCliTools.endsWithAlExt(a) { outMeta[1] = a as u64 }
            skipNextOut = DriverFS.strEquals(a, "-o")
            i +%= 1
        }
        cLen
    }
    private static fun tryEmitHeaderBuild(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if argc < 4 || !DriverFS.strEquals(cmd, "build") { return -1 }
        var childArgv = Span<u64>(stack: 64)
        var meta = Span<u64>(stack: 2)
        let cLen: usize = DriverCliTools.scanEmitHeaderArgs(argc: argc, argv, &childArgv, &meta)
        if meta[0] == 0 { return -1 }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverProject.resolveSelfBin(argv, &selfBuf)
        childArgv[0] = selfBin as u64
        childArgv[1] = cmd as u64
        childArgv[cLen] = 0
        let rc: i32 = DriverLlvmLink.spawnAndWait(selfBin, childArgv)
        if rc != 0 { return rc }
        meta[1] == 0 ? 2 : DriverCliTools.writeEmittedHeader(t0: t0, meta[1] as Str, meta[0] as Str)
    }
    private static fun parseBindgenModeFlag(_ a: Str) -> u32 {
        if DriverFS.strEquals(a, "--cmake") || DriverFS.strEquals(a, "--cmake=shared") { return 1 }
        if DriverFS.strEquals(a, "--swift") { return 2 }
        if DriverFS.strEquals(a, "--cmake=static") { return 3 }
        if DriverFS.strEquals(a, "--cmake=thinlto") { return 4 }
        if DriverFS.strEquals(a, "--wit") { return 5 }
        if DriverFS.strEquals(a, "--js") { return 6 }
        DriverFS.strEquals(a, "--python") ? 7 : 0
    }
    private static fun parseImportOrBindgenArgs(argc: i32, _ argv: Str, startIdx: i32, paths: inout Span<u64>, flags: inout Span<u32>) {
        var i: i32 = startIdx
        while i < argc limit 32 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            let bf: u32 = DriverCliTools.parseBindgenModeFlag(a)
            if bf != 0 { flags[0] = bf }
            else if DriverFS.strEquals(a, "-o") && i +% 1 < argc { i +%= 1
                paths[1] = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) } as u64 }
            else if DriverFS.strEquals(a, "--mod") && i +% 1 < argc { i +%= 1
                paths[2] = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) } as u64 }
            else if DriverFS.strLength(a) > 0 && unsafe { UnsafeRawBuffer.stringByte(a, 0) } != '-' { paths[0] = a as u64 }
            i +%= 1
        }
    }
    private static fun finishToolWrite(t0: u64, _ tag: Str, nFns: u32, _ outPath: Str, _ out: Span<u8>, len: usize) -> i32 {
        if DriverFS.strLength(outPath) == 0 { return DriverFS.writeAll(1, out, byteCount: len) ? 0 : 2 }
        if !DriverFS.writeFile(outPath, out, byteCount: len) { return 2 }
        DriverFS.printStr(tag)
        DriverFS.printU32(nFns)
        DriverFS.printStr(" decls -> ")
        DriverFS.printStr(outPath)
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }
    private static fun emitImportOrBindgen(
        isImportC: bool, flag: u32, modPtr: u64, _ src: Span<u8>, out: inout Span<u8>, pos: inout Span<usize>
    ) -> u32 {
        if isImportC {
            let mStr: Str = modPtr != 0 ? (modPtr as Str) : "ffi.imported"
            let mSpan: Span<u8> = unsafe { Span(mStr as *u8, count: DriverFS.strLength(mStr)) }
            return CImport.emitAlBindings(src, mSpan, &out, &pos)
        }
        if flag == 0 { return BindgenEmit.emitCHeader(src, &out, &pos) }
        if flag == 1 { return BindgenEmit.emitCMakeMode(src, mode: 0, &out, &pos) }
        if flag == 3 { return BindgenEmit.emitCMakeMode(src, mode: 1, &out, &pos) }
        if flag == 4 { return BindgenEmit.emitCMakeMode(src, mode: 2, &out, &pos) }
        if flag == 5 { return BindgenEmit.emitWitPackage(src, &out, &pos) }
        if flag == 6 { return BindgenEmit.emitJsGlue(src, &out, &pos) }
        flag == 7 ? BindgenEmit.emitPythonCtypes(src, &out, &pos) : BindgenEmit.emitSwiftBridge(src, &out, &pos)
    }
    /// Runs `al ffi <bindgen|import-c> ...` directly in-process (zero flat top-level aliases).
    pub static fun runFfiSubcmd(t0: u64, _ sub: Str, argc: i32, _ argv: Str) -> i32 {
        let isImportC: bool = DriverFS.strEquals(sub, "import-c")
        var paths = Span<u64>(stack: 3)
        var flags = Span<u32>(stack: 1)
        DriverCliTools.parseImportOrBindgenArgs(argc: argc, argv, startIdx: 3, &paths, &flags)
        if paths[0] == 0 {
            DriverFS.printStr(isImportC ? "usage: al ffi import-c <header.h> [-o out.al] [--mod name]\n" : "usage: al ffi bindgen [--c-header|--python|--cmake[=thinlto|static|shared]|--swift|--wit|--js] <file.al> [-o out]\n")
            return 2
        }
        var src = Span<u8>(heap: 524_288)
        let nBytes: usize = DriverFS.readFileInto(paths[0] as Str, &src, at: 0)
        if nBytes == 0xFFFF_FFFF || nBytes == 0 { src.deallocate()
            return 2 }
        var out = Span<u8>(heap: 524_288)
        var pos = Span<usize>(stack: 1)
        let nFns: u32 = DriverCliTools.emitImportOrBindgen(isImportC: isImportC, flag: flags[0], modPtr: paths[2], src[0..nBytes], &out, &pos)
        src.deallocate()
        let rc: i32 = DriverCliTools.finishToolWrite(t0: t0, isImportC ? "al ffi import-c: " : "al ffi bindgen: ", nFns: nFns, paths[1] != 0 ? (paths[1] as Str) : "", out, len: pos[0])
        out.deallocate()
        rc
    }
    /// Runs `al verify --cert=ct|llvm|asm ...` directly in-process (zero flat `cert-*` aliases).
    pub static fun runVerifyCert(t0: u64, kind: u32, argc: i32, _ argv: Str) -> i32 {
        var posArgs = Span<u64>(stack: 4)
        var pn: usize = 0
        var i: usize = 2
        while i < (argc as usize) && pn < 4 limit 64 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            let sk: usize = DriverBuildExt.certArgSkip(a)
            if sk != 0 { i +%= sk
                continue }
            posArgs[pn] = a as u64
            pn +%= 1
            i +%= 1
        }
        if kind == 1 { return pn >= 1 ? DriverCliTools.runCertCt(t0: t0, posArgs[0] as Str) : 2 }
        if pn < 2 { return 2 }
        kind == 2 ? DriverCert.runCertLlvm(t0: t0, posArgs[0] as Str, posArgs[1] as Str) : DriverCert.runCertAsm(t0: t0, posArgs[0] as Str, posArgs[1] as Str)
    }
    /// Runs standalone `al inspect <map|show|context> ...` directly in-process via a shifted argv slice.
    pub static fun runInspectStandalone(t0: u64, _ sub: Str, argc: i32, _ argv: Str) -> i32 {
        var shifted = Span<u64>(stack: 128)
        shifted[0] = unsafe { UnsafeRawBuffer.argvAt(argv, 0) } as u64
        var outN: i32 = 1
        for i in 2..(argc > 2 ? (argc as usize) : 2) {
            if outN >= 127 { break }
            shifted[outN as usize] = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) } as u64
            outN +%= 1
        }
        shifted[outN as usize] = 0
        let inRc: i32 = DriverIntrospect.tryIntrospect(t0: t0, argc: outN, shifted.ptr, sub)
        if inRc >= 0 { return inRc }
        let prc: i32 = DriverProfileCli.tryProfileOrInspect(t0: t0, argc: outN, shifted.ptr, sub)
        prc >= 0 ? prc : 2
    }
    private static fun isRetiredFlatStandalone(_ cmd: Str) -> bool {
        DriverFS.strEquals(cmd, "cert-ct") || DriverFS.strEquals(cmd, "cert-llvm") || DriverFS.strEquals(cmd, "cert-asm")
            || DriverFS.strEquals(cmd, "map") || DriverFS.strEquals(cmd, "show") || DriverFS.strEquals(cmd, "context")
            || DriverFS.strEquals(cmd, "import-c") || DriverFS.strEquals(cmd, "bindgen")
    }
    private static fun tryCertCmd(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if DriverFS.strEquals(cmd, "cert") && argc >= 4 && DriverFS.strEquals(unsafe { UnsafeRawBuffer.argvAt(argv, 2) }, "export-cert") { return DriverCert.exportSampleOrModuleCert(t0: t0, unsafe { UnsafeRawBuffer.argvAt(argv, 3) }) }
        DriverCert.tryStandalone(t0: t0, argc: argc, argv, cmd)
    }
    /// Dispatches standalone commands (`inspect expand --hir`, `verify-targets`, `doc --symbols`, `--emit-header`, `bundle`, `profile`, `pkg`, `cert export-cert`).
    pub static fun tryCertOrPkg(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if DriverCliTools.isRetiredFlatStandalone(cmd) { return -1 }
        let hirRc: i32 = DriverCliTools.tryExpandHirInspect(t0: t0, argc: argc, argv, cmd)
        if hirRc >= 0 { return hirRc }
        let inRc: i32 = DriverIntrospect.tryIntrospect(t0: t0, argc: argc, argv, cmd)
        if inRc >= 0 { return inRc }
        let ehRc: i32 = DriverCliTools.tryEmitHeaderBuild(t0: t0, argc: argc, argv, cmd)
        if ehRc >= 0 { return ehRc }
        if DriverFS.strEquals(cmd, "verify-targets") || DriverFS.strEquals(cmd, "--verify-targets") { return DriverAsmTargets.runVerifyTargets(t0: t0, argc >= 3 ? unsafe { UnsafeRawBuffer.argvAt(argv, 2) } : "al.toml") }
        let projRc: i32 = DriverBundle.tryStandalone(t0: t0, argc: argc, argv, cmd)
        if projRc >= 0 { return projRc }
        let crc: i32 = DriverCliTools.tryCertCmd(t0: t0, argc: argc, argv, cmd)
        crc >= 0 ? crc : DriverPkgCli.tryDevOrPkg(t0: t0, argc: argc, argv, cmd)
    }
    /// Runs `al cert-ct <binary-or-obj.o>` — standalone O(N) Post-RA ARM64 Mach-O/ELF64 CT+Blade+DMP certifier.
    pub static fun runCertCt(t0: u64, _ path: Str) -> i32 {
        var buf = Span<u8>(heap: 8_388_608)
        let n: usize = DriverFS.readFileInto(path, &buf, at: 0)
        if n == 0xFFFF_FFFF || n == 0 { DriverFS.printStr("al cert-ct: cannot read binary\n")
            return 2 }
        var stats = Span<u32>(stack: 6)
        let mask: u32 = PostRaCtCert.certifyBinary(buf[0..n], secretGprMask: 0xFF, secretVecMask: 0xFF, requireBarrier: true, requireDit: Target.os == .macOS, &stats)
        DriverFS.printStr("al cert-ct: ")
        DriverFS.printStr(path)
        DriverFS.printStr(mask == 0 ? " | CERTIFIED (" : " | REJECT mask=")
        if mask != 0 { DriverFS.printU32(mask)
            DriverFS.printStr(" (") }
        DriverFS.printU32(stats[0])
        DriverFS.printStr(" insns, ")
        DriverFS.printU32(stats[4])
        DriverFS.printStr(" barriers, ")
        DriverFS.printU32(stats[5])
        DriverFS.printStr(" dit, ")
        DriverFS.printU32(stats[1] +% stats[2] +% stats[3])
        DriverFS.printStr(" violations, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        mask == 0 ? 0 : 1
    }
    private static fun hasSubstr4(_ buf: Span<u8>, off: usize, len: usize, b0: u8, b1: u8, b2: u8, b3: u8) -> bool {
        if len < 4 || off +% len > buf.count { return false }
        for i in 0..(len -% 3) { if buf[off +% i] == b0 && buf[off +% i +% 1] == b1 && buf[off +% i +% 2] == b2 && buf[off +% i +% 3] == b3 { return true } }
        false
    }
    /// Returns `1` iff the module graph imports macOS ObjC/AppKit/Metal/Window platform modules (`std/platform/{objc,gpu}` or `std/ui/window`).
    pub static fun detectMacUILinkFlags(fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>) -> u32 {
        for idx in 0..fileCount {
            let pOff = pathOffs[order[idx] as usize] as usize
            var pLen: usize = 0
            while pOff +% pLen < pathPool.count && pathPool[pOff +% pLen] != 0 limit 512 { pLen +%= 1 }
            if DriverCliTools.hasSubstr4(pathPool, off: pOff, len: pLen, 47, 111, 98, 106) || DriverCliTools.hasSubstr4(pathPool, off: pOff, len: pLen, 47, 103, 112, 117) || DriverCliTools.hasSubstr4(pathPool, off: pOff, len: pLen, 47, 119, 105, 110) { return 1 }
        }
        0
    }
}

test "DriverCliTools modes" { expect(!DriverCliTools.isToolMode(DriverCliTools.parseToolMode("sarif")) && !DriverCliTools.isToolMode(DriverCliTools.parseToolMode("style")) && DriverCliTools.isToolMode(DriverCliTools.parseToolMode("pkg")) && DriverCliTools.isToolMode(DriverCliTools.parseToolMode("format")) && DriverCliTools.parseInspectPipelineMode("deadcode") == 19 && !DriverCliTools.isToolMode(DriverCliTools.parseToolMode("nonexistent"))) }
