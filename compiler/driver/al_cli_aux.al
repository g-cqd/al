/// 100% `al` Self-Hosted Compiler Executable.
/// ZERO Swift, ZERO C, ZERO `.ll` text, ZERO `clang`!
/// Canonical Modes: resolve|lint|check|verify|audit|doc|test|run|build|bench|pkg|mutate|format|coverage|obligations
mod compiler.driver.al_cli_aux

use compiler.driver.al1_driver
use compiler.driver.al_asm_targets
use compiler.driver.al_build_ext
use compiler.driver.al_diag
use compiler.driver.al_diag_emit
use compiler.driver.al_discover
use compiler.driver.al_fs
use compiler.driver.al_introspect
use compiler.driver.al_lint_dir
use compiler.driver.al_link_args
use compiler.driver.al_llvm
use compiler.driver.al_llvm_link
use compiler.driver.al_llvm_opt
use compiler.driver.al_par
use compiler.driver.al_paths
use compiler.driver.al_pkg
use compiler.driver.al_project
use compiler.driver.al_quality
use compiler.driver.al_runner
use compiler.driver.al_tools
use compiler.lint.linter
use compiler.semir.pipeline

/// `al` CLI orchestrator driving the self-hosted compiler without any C shim.
pub struct DriverCliAux {
    pub static fun emitOptNotes(_ optFlags: u32) {
        if (optFlags & 8_388_608) == 0 { return }
        if (optFlags & 256) != 0 { DriverFS.printStr("opt-note: --whole-program single-thread atomic demotion enabled (Atomic/Atomic32 lowered to non-atomic scalar IR)\n") }
        if (optFlags & 1024) != 0 { DriverFS.printStr("opt-note: --split-secrets-dmp enabled (Apple Silicon DMP pointer-masking barrier active)\n") }
    }

    pub static fun useParallelShards(modeCode: u32, fileCount: usize, optFlags: u32) -> bool {
        let isParMode: bool = modeCode == 7 || (modeCode == 6 && (optFlags & 96) == 0 && (optFlags & 16_384) == 0 && (optFlags & 0x0800_0000) == 0)
        isParMode && fileCount >= 16 && (optFlags & 8) == 0 && (optFlags & 256) == 0 && (optFlags & 229_376) == 0 && DriverLlvmOpt.sanitizerMode(optFlags) == 0 && !DriverLlvmOpt.isSanitizeUbsan(optFlags)
    }
    pub static fun isOptLevelFlag(_ arg: Str) -> bool { DriverFS.strEquals(arg, "-O0") || DriverFS.strEquals(arg, "-O1") || DriverFS.strEquals(arg, "-O2") || DriverFS.strEquals(arg, "-O3") }
    pub static fun isFeatureFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--whole-program") || DriverFS.strEquals(arg, "--opt-notes")
            || DriverFS.strEquals(arg, "--split-secrets-dmp") || DriverFS.strEquals(arg, "--certify-rup")
            || DriverCliAux.isCheckOrStrict(arg) || DriverFS.strEquals(arg, "-i")
            || DriverFS.strEquals(arg, "--in-place") || DriverFS.strEquals(arg, "--cert-ct")
            || DriverFS.strEquals(arg, "--emit-bc") || DriverBuildExt.isExtFlag(arg) || DriverLlvmOpt.isSotaFlag(arg) || DriverQuality.isQualityFlag(arg)
    }
    private static fun isEqOpt(_ arg: Str) -> bool {
        var k = Span<u32>(stack: 1)
        let _v: Str = DriverLlvmOpt.eqOptValue(arg, &k)
        k[0] != 0
    }
    pub static fun isFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--auto") || DriverFS.strEquals(arg, "--single-thread") || DriverFS.strEquals(arg, "--list")
            || DriverFS.strEquals(arg, "--json") || DriverRunner.isRunnerInlineFlag(arg) || DriverCliAux.isOptLevelFlag(arg)
            || DriverCliAux.isFeatureFlag(arg) || DriverDiag.isDiagInlineFlag(arg) || DriverCliAux.isEqOpt(arg) || DriverLinkArgs.isInlineFlag(arg)
    }
    pub static fun finishEmitText(
        t0: u64, outPath: Str, fileCount: usize, _ pout: Span<u8>, _ pcur: Span<u32>, _ bout: Span<u8>, _ bcur: Span<u32>
    ) -> i32 {
        let ok: bool = DriverFS.writeFilePair(outPath, pout, countA: pcur[0] as usize, bout, countB: bcur[0] as usize)
        DriverFS.printStr("al: compiled ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files -> ")
        DriverFS.printStr(outPath)
        DriverFS.printStr(" (")
        DriverFS.printU32(pcur[0] +% bcur[0])
        DriverFS.printStr(" B C11, ")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        ok ? 0 : 4
    }
    pub static fun runEmitText(
        t0: u64, outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>,
        _ extPool: Span<u32>, _ fileMeta: Span<u32>
    ) -> i32 {
        var pout = Span<u8>.allocate(count: 2_097_152)
        var bout = Span<u8>.allocate(count: 16_777_216)
        var pcur = Span<u32>(stack: 32)
        var bcur = Span<u32>.allocate(count: 4096)
        defer { bcur.deallocate() }
        let optFlags: u32 = fileMeta[32_776]
        let tgtB: u32 = ((optFlags & 96) >> 5) & 3
        bcur[10] = tgtB | ((optFlags & 7) == 0 ? 256 : 0) | ((optFlags & 256) != 0 ? 512 : 0) | ((optFlags & 1024) != 0 ? 1024 : 0) | (tgtB != 0 ? (((optFlags >> 24) & 7) << 12) : 0)
        DriverCliAux.emitOptNotes(optFlags)
        emitC11Prelude(&pout, &pcur)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[mBase] as usize
            let aO = fileMeta[mBase +% 2] as usize
            let eO = fileMeta[mBase +% 4] as usize
            let sSl: Span<u8> = srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))]
            let tSl: Span<u64> = tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))]
            let aSl: Span<u32> = astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))]
            let eSl: Span<u32> = extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))]
            driverEmitBoth(sSl, tSl, aSl, eSl, fileMeta[mBase +% 6], &pout, &pcur, &bout, &bcur)
        }
        let rc: i32 = DriverCliAux.finishEmitText(t0: t0, outPath: outPath, fileCount: fileCount, pout, pcur, bout, bcur)
        pout.deallocate()
        bout.deallocate()
        rc
    }
    pub static fun parseExecMode(_ modeStr: Str) -> u32 {
        if DriverFS.strEquals(modeStr, "build") { return 7 }
        if DriverFS.strEquals(modeStr, "test") { return 8 }
        if DriverFS.strEquals(modeStr, "run") { return 9 }
        if DriverFS.strEquals(modeStr, "lint") { return 10 }
        if DriverFS.strEquals(modeStr, "bench") { return 11 }
        if DriverFS.strEquals(modeStr, "audit") { return 12 }
        if DriverFS.strEquals(modeStr, "doc") { return 13 }
        if DriverFS.strEquals(modeStr, "quality") { return 25 }
        DriverFS.strEquals(modeStr, "mutate-scan") ? 26 : DriverCliTools.parseToolMode(modeStr)
    }
    pub static fun parseMode(_ modeStr: Str) -> u32 {
        if DriverFS.strEquals(modeStr, "resolve") { return 1 }
        if DriverFS.strEquals(modeStr, "check") { return 2 }
        if DriverFS.strEquals(modeStr, "verify") { return 3 }
        DriverCliAux.parseExecMode(modeStr)
    }

    private static fun isCheckOrStrict(_ arg: Str) -> bool { DriverFS.strEquals(arg, "--check") || DriverFS.strEquals(arg, "--strict") }
    /// Maps feature flags (`--single-thread`, `--whole-program`, `--cert-ct`, `--emit-bc`, `--strict`, etc.) into the CLI flag bitmask.
    pub static fun parseFeatureFlag(_ arg: Str, curFlags: u32) -> u32 {
        if DriverFS.strEquals(arg, "--single-thread") { return curFlags | 8 }
        if DriverFS.strEquals(arg, "--certify-rup") { return curFlags | 128 }
        if DriverFS.strEquals(arg, "--whole-program") { return curFlags | 256 }
        if DriverFS.strEquals(arg, "--opt-notes") { return curFlags | 8_388_608 }
        if DriverFS.strEquals(arg, "--split-secrets-dmp") { return curFlags | 1024 }
        if DriverCliAux.isCheckOrStrict(arg) { return curFlags | 4096 }
        if DriverFS.strEquals(arg, "-i") || DriverFS.strEquals(arg, "--in-place") { return curFlags | 8192 }
        if DriverFS.strEquals(arg, "--cert-ct") { return curFlags | 16_384 }
        if DriverFS.strEquals(arg, "--emit-bc") || DriverFS.strEquals(arg, "--emit=bc") { return curFlags | 0x0800_0000 }
        DriverQuality.parseQualityFlag(arg, curFlags: DriverLlvmOpt.parseOptExtraFlag(arg, curFlags: curFlags))
    }
    pub static fun parseOptFlag(_ arg: Str, curFlags: u32) -> u32 {
        if DriverFS.strEquals(arg, "-O0") { return (curFlags & 0xFFFF_FFF8) | 0 }
        if DriverFS.strEquals(arg, "-O1") { return (curFlags & 0xFFFF_FFF8) | 1 }
        if DriverFS.strEquals(arg, "-O2") { return (curFlags & 0xFFFF_FFF8) | 2 }
        if DriverFS.strEquals(arg, "-O3") { return (curFlags & 0xFFFF_FFF8) | 3 }
        DriverCliAux.parseFeatureFlag(arg, curFlags: curFlags)
    }
    private static fun isArm64TargetName(_ val: Str) -> bool { DriverFS.strEquals(val, "arm64") || DriverFS.strEquals(val, "arm64-linux") }
    private static fun isRetiredTargetAlias(_ val: Str) -> bool {
        DriverFS.strEquals(val, "x64") || DriverFS.strEquals(val, "x64-avx512") || DriverFS.strEquals(val, "aarch64")
            || DriverFS.strEquals(val, "air64") || DriverFS.strEquals(val, "wasm") || DriverFS.strEquals(val, "wasm-component")
    }
    /// Encodes `--target <val>` into `optFlags` using canonical target names only (zero short aliases).
    pub static fun parseTargetFlag(_ val: Str, curFlags: u32) -> u32 {
        let base: u32 = curFlags & 0x38FF_FF9F
        if DriverCliAux.isRetiredTargetAlias(val) { return base }
        let x86Bits: u32 = DriverLlvmLink.parseX86TargetBits(val)
        if x86Bits != 0 { return base | x86Bits }
        if DriverFS.strEquals(val, "riscv64") { return base | 64 | (5 << 24) }
        if DriverFS.strEquals(val, "riscv64-rvv") { return base | 64 | (6 << 24) }
        if DriverFS.strEquals(val, "all") { return base | 64 | (7 << 24) }
        if DriverBuildExt.isAnyWasmTarget(val) { return base | 64 }
        if DriverFS.strEquals(val, "metal-air") { return base | 96 }
        if DriverCliAux.isArm64TargetName(val) { return base | 0xC000_0000 }
        if DriverFS.strEquals(val, "arm64-maccatalyst") { return base | 0x4000_0000 | (3 << 24) }
        DriverFS.strEquals(val, "arm64-ios") ? (base | 0x4000_0000) : (DriverFS.strEquals(val, "arm64-iossim") ? (base | 0x8000_0000) : base)
    }
    /// Maps CLI `optFlags` target bits into the encoded `IntrinsicRegistry` `rep[10]` feature mask (`0x1000 | avail`, or `0` for host default).
    pub static fun targetMaskForOptFlags(_ optFlags: u32) -> u32 { ((optFlags >> 5) & 3) == 1 ? 0x1007 : (((optFlags >> 5) & 3) >= 2 ? 0x1000 : 0) }
    pub static fun resolveCheckTargetMask(optFlags: u32, cliCtxMask: u32) -> u32 { DriverProject.resolveCheckTargetMask(optFlags: optFlags, cliCtxMask: cliCtxMask) }
    pub static fun kindForMode(_ modeCode: u32) -> u32 { modeCode == 4 ? 4 : (modeCode == 6 ? 0 : (modeCode == 7 ? 1 : (modeCode == 8 ? 2 : 3))) }
    pub static fun isAutoDefault(_ modeCode: u32) -> u64 { modeCode >= 1 && modeCode <= 5 ? 1 : 0 }
    private static fun parseOptOrEqFlag(_ arg: Str, optBox: inout Span<u32>, parsed: inout Span<u64>) -> bool {
        var kind = Span<u32>(stack: 1)
        let val: Str = DriverLlvmOpt.eqOptValue(arg, &kind)
        if kind[0] == 1 { optBox[0] = DriverCliAux.parseTargetFlag(val, curFlags: optBox[0])
            parsed[7] = DriverBuildExt.applyTargetExtFlag(val, curExt: parsed[7])
            parsed[6] = DriverProject.parseTargetCsvStr(val) as u64
            return true }
        if kind[0] != 0 { return DriverBuildExt.consumeTimeoutPair("--timeout", secs: DriverPkgCli.parseTimeoutSecs(val), &parsed) }
        if !DriverCliAux.isFlag(arg) { return false }
        optBox[0] = DriverCliAux.parseOptFlag(arg, curFlags: optBox[0])
        parsed[7] = DriverBuildExt.parseExtFlag(arg, curExt: parsed[7])
        true
    }
    /// Dispatches `al test --list` (`t745`), `--strict-targets` (`t751`), `--concurrency=pct` (`t620`), `--batch` (`t622`), or parallel `al test <dir>` (`t751`).
    pub static fun trySpecialTestMode(_ selfBin: Str, argc: i32, _ argv: Str) -> i32 {
        let lrc: i32 = DriverDiscover.tryRunTestList(argc: argc, argv)
        if lrc >= 0 { return lrc }
        DriverRunner.applyStrictTargetsEnv(argc: argc, argv)
        if DriverAsmTargets.hasPctFlag(argc: argc, argv) { return DriverAsmTargets.runPctTest(selfBin, argc: argc, argv) }
        if DriverCliAux.hasBatchFlag(argc: argc, argv) { return DriverCliAux.runBatchTest(selfBin, argc: argc, argv) }
        DriverRunner.tryRunParallelSuites(selfBin, argc: argc, argv)
    }

    /// Returns `true` when `--batch` appears in `argv[2..argc)`.
    pub static fun hasBatchFlag(argc: i32, _ argv: Str) -> bool {
        let argvPtr = argv as *u64
        for i in 2..(argc as usize) { if DriverFS.strEquals(argvPtr[i] as Str, "--batch") { return true } }
        false
    }

    /// Splits `argv[2..argc)` into `flags` (up to `flags.count`) and positional `files` (up to `files.count`).
    pub static fun splitBatchArgs(argc: i32, _ argvPtr: *u64, flags: inout Span<u64>, files: inout Span<u64>, meta: inout Span<u32>) {
        var i: usize = 2
        let nArgs = argc as usize
        while i < nArgs limit nArgs +% 1 {
            let arg = argvPtr[i] as Str
            if DriverFS.strEquals(arg, "--batch") { i +%= 1 }
            else if (DriverLlvmOpt.isCliValueFlag(arg) || DriverDiag.isDiagValueFlag(arg) || DriverLinkArgs.isValueFlag(arg)) && i +% 1 < nArgs {
                let fc = meta[0] as usize
                if fc +% 2 <= flags.count { flags[fc] = argvPtr[i]
                    flags[fc +% 1] = argvPtr[i +% 1]
                    meta[0] +%= 2 }
                i +%= 2
            } else {
                if DriverFS.strEquals(arg, "--auto") { meta[2] = 1 }
                if (arg as *u8)[0] == 45 {
                    if (meta[0] as usize) < flags.count { flags[meta[0] as usize] = argvPtr[i]
                        meta[0] +%= 1 }
                } else if (meta[1] as usize) < files.count {
                    files[meta[1] as usize] = argvPtr[i]
                    meta[1] +%= 1
                }
                i +%= 1
            }
        }
    }

    /// Multi-file batched test runner (`al test --batch <f1.al> <f2.al> ...`, `SH-C6`) with automatic per-file fallback on failure/crash.
    pub static fun runBatchTest(_ selfBin: Str, argc: i32, _ argv: Str) -> i32 {
        var flags = Span<u64>(stack: 128)
        var files = Span<u64>(stack: 512)
        var meta = Span<u32>(stack: 4)
        DriverCliAux.splitBatchArgs(argc: argc, argv as *u64, &flags, &files, &meta)
        let nFlags = meta[0] as usize
        let nFiles = meta[1] as usize
        if nFiles == 0 { DriverFS.printStr("al test --batch: no test files specified\n")
            return 1 }
        var cArgv = Span<u64>(stack: 648)
        cArgv[0] = selfBin as u64
        cArgv[1] = "test" as u64
        for fi in 0..nFlags { cArgv[2 +% fi] = flags[fi] }
        if nFiles >= 2 && meta[2] == 0 {
            for k in 0..nFiles { cArgv[2 +% nFlags +% k] = files[k] }
            cArgv[2 +% nFlags +% nFiles] = 0
            if DriverLlvmLink.spawnAndWait(selfBin, cArgv) == 0 {
                DriverFS.printStr("al test --batch: ")
                DriverFS.printU32(nFiles as u32)
                DriverFS.printStr("/")
                DriverFS.printU32(nFiles as u32)
                DriverFS.printStr(" files passed (batched)\n")
                return 0
            }
            DriverFS.printStr("al test --batch: batch failed; falling back to per-file isolation...\n")
        }
        DriverAsmTargets.runBatchFallback(selfBin, nFlags: nFlags, files, nFiles: nFiles, &cArgv)
    }

    private static fun isOptPair(_ arg: Str, _ val: Str, optBox: inout Span<u32>, parsed: inout Span<u64>) -> bool {
        DriverBuildExt.consumeTimeoutPair(arg, secs: DriverPkgCli.parseTimeoutSecs(val), &parsed) || DriverBuildExt.consumeEmitPair(arg, val, &optBox) || DriverRunner.isRunnerValueFlag(arg) || DriverPkgCli.consumeOptValueFlag(arg, val, &optBox) || DriverLinkArgs.isValueFlag(arg)
    }

    private static fun stepCliArg(
        _ argvPtr: *u64, i: usize, nArgs: usize, optBox: inout Span<u32>, parsed: inout Span<u64>, counts: inout Span<u32>
    ) -> usize {
        let arg = argvPtr[i] as Str
        if DriverFS.strEquals(arg, "--auto") { parsed[0] = 1
            counts[1] = 1
            return 1 }
        let pgoP: Str = DriverLlvmOpt.pgoPathFromArg(arg)
        if (pgoP as *u8)[0] != 0 { parsed[5] = pgoP as u64 }
        if DriverCliAux.parseOptOrEqFlag(arg, &optBox, &parsed) { return 1 }
        if i +% 1 < nArgs {
            if DriverFS.strEquals(arg, "-o") || DriverFS.strEquals(arg, "--query") || DriverFS.strEquals(arg, "--filter") { parsed[2] = argvPtr[i +% 1]
                return 2 }
            if DriverFS.strEquals(arg, "--cache") { parsed[3] = argvPtr[i +% 1]
                return 2 }
            if DriverFS.strEquals(arg, "--target") { let tVal = argvPtr[i +% 1] as Str
                optBox[0] = DriverCliAux.parseTargetFlag(tVal, curFlags: optBox[0])
                parsed[7] = DriverBuildExt.applyTargetExtFlag(tVal, curExt: parsed[7])
                parsed[6] = DriverProject.parseTargetCsvStr(tVal) as u64
                return 2 }
            if DriverCliAux.isOptPair(arg, argvPtr[i +% 1] as Str, &optBox, &parsed) { return 2 }
        }
        parsed[4] = arg as u64
        counts[0] +%= 1
        1
    }

    /// Computes cleanArgv buffer capacity for `argc` (dynamic up to `16_777_216`).
    pub static fun cleanArgvCap(argc: i32) -> usize { (argc > 0 && (argc as usize) <= 16_777_216) ? ((argc as usize) +% 4) : 16 }

    /// Computes `(fileCap, pathCap)` for CLI inputs without artificial 4096 positional file caps (`t874`).
    pub static fun inputPoolCaps(cArgc: i32, outCaps: inout Span<usize>) {
        let fCap: usize = cArgc > 4096 ? ((cArgc as usize) +% 16) : 4096
        outCaps[0] = fCap
        outCaps[1] = fCap > 4096 ? (fCap *% 256) : 1_048_576
    }

    /// Resolves derive/macro expansion mode for `modeCode` & parsed flags.
    pub static fun deriveModeFor(modeCode: u32, optFlags: u32) -> u32 { (modeCode == 8 && (optFlags & 524_288) != 0) ? 108 : modeCode }

    /// Packs `[preThread, preBuf, diagFlags, query, filter, extFlags, runArgc, runArgv]` into `preMeta[0..8]`.
    pub static fun packPreMeta(
        _ preThread: Span<u64>, _ preBuf: Span<u64>, diagFlags: u32, _ parsed: Span<u64>,
        runArgc: u32, runArgvPtr: u64, preMeta: inout Span<u64>
    ) {
        preMeta[0] = preThread.rawPtr as u64
        preMeta[1] = preBuf.rawPtr as u64
        preMeta[2] = diagFlags as u64
        preMeta[3] = parsed[5]
        preMeta[4] = parsed[6]
        preMeta[5] = parsed[7]
        preMeta[6] = runArgc as u64
        preMeta[7] = runArgvPtr
    }

    /// Extracts program args after `--` for `al run`, writing `[firstFile, arg1, ..., 0]` into `outArgv` and count into `outCount[0]`.
    pub static fun buildRunArgv(argc: i32, _ argv: Str, _ firstFile: Str, outArgv: inout Span<u64>, outCount: inout Span<u32>) {
        let nArgs = argc as usize
        let argvPtr = argv as *u64
        var dashPos: usize = nArgs
        for i in 2..nArgs {
            if DriverFS.strEquals(argvPtr[i] as Str, "--") {
                dashPos = i
                break
            }
        }
        outArgv[0] = firstFile as u64
        var k: usize = 1
        if dashPos < nArgs {
            var j: usize = dashPos +% 1
            while j < nArgs && k +% 1 < outArgv.count limit nArgs +% 1 {
                outArgv[k] = argvPtr[j]
                k +%= 1
                j +%= 1
            }
        }
        outArgv[k] = 0
        outCount[0] = k as u32
    }

    pub static fun parseCliArgs(argc: i32, _ argv: Str, modeCode: u32, parsed: inout Span<u64>) {
        let argvPtr = argv as *u64
        var optBox = Span<u32>(stack: 1)
        optBox[0] = 2
        var counts = Span<u32>(stack: 2)
        parsed[0] = DriverCliAux.isAutoDefault(modeCode)
        parsed[2] = "out.ll" as u64
        parsed[3] = "" as u64
        parsed[4] = argc > 2 ? argvPtr[2] : 0
        parsed[5] = 0
        parsed[6] = 0
        parsed[7] = 0
        var i: usize = 2
        let nArgs = argc as usize
        while i < nArgs limit nArgs +% 1 {
            if modeCode == 9 && DriverFS.strEquals(argvPtr[i] as Str, "--") { break }
            i +%= DriverCliAux.stepCliArg(argvPtr, i: i, nArgs: nArgs, &optBox, &parsed, &counts)
        }
        if counts[0] > 1 && counts[1] == 0 { parsed[0] = 0 }
        parsed[1] = optBox[0] as u64
    }

    /// Prints clean categorized help covering the primary daily-driver CLI verbs and key flags.
    pub static fun printGroupedHelp() {
        DriverFS.printStr("al — Self-Hosted, Formally Verified Systems Language\n\nBuild & Run:\n  init/new <name> [--lib|--ui|--cli|--wasm|--ffi|--swift]  Scaffold a verified starter project\n  build [--auto] [-O0..-O3] [--emit=llvm|c|obj|bc] [-l <lib>] [-L <dir>] [-framework <Name>] [--target <t>]\n  bundle <--static-lib|--shared-lib|--xcframework|--wasm|--app>  Package native/WASM/macOS artifacts\n  run [--auto] [-l <lib>] [-L <dir>] [-framework <Name>] <file.al>  Run a program (-e 'expr' or repl)\n  dev --hot [--once] <file.al> | ctl swap <lib>  Live seam hot-reload & signed schema-migrating swap\n  test [--auto] [-j N] [--sanitize=all] [-l <lib>] [-L <dir>] [-framework <Name>]  Run tests\n\nVerify & Quality:\n  check [--auto] [--target all] <files...>       Type, ownership, effect & target check\n  verify [--auto] [--cert=ct|llvm|asm] <files>   Formal RUP proof verification & CT/IR/ASM certification\n  lint <dirs|files...>                           Static style & complexity linter (0 violations)\n  format [--check] <files...>                    Canonical source formatter\n  fix [--migrate-props|--suggest-specs|--dry-run] Apply safe MachineApplicable fixes\n\nWorkflow, FFI & Tooling:\n  doc [--verify|--check|--symbols] <files...>    Generate or verify documentation & doctests\n  pipeline <name> [--dry-run --json|--affected]  Run declarative al.toml DAG pipelines\n  ffi <bindgen|import-c> [--c-header|--cmake=thinlto|--swift|--wit|--js|--python]  FFI & WIT bindings\n  inspect <map|show|context|search|expand|deadcode|clones|leaks>  Codebase & symbol analysis\n  doctor [--json] | version [--json]             Check toolchain/al.toml [link] or print version\n  lsp                                            LSP 3.17 language server (v2.0)\n  guide <agent|ffi|overview|prove|caps|list>     Built-in quick-reference guides\n\nLinking & Common Flags:\n  al.toml: [link] / [link.macos] / [link.linux] (libs, lib_dirs, frameworks) + CLI -l/-L/-framework\n  --message-format=human|short|json|sarif|xcode  --color=auto|always|never  --sandbox=strict|auto|off\n")
    }

    private static fun isInspectStandalone(_ s: Str) -> bool {
        DriverFS.strEquals(s, "map") || DriverFS.strEquals(s, "show") || DriverFS.strEquals(s, "context")
    }

    private static fun tryVerifyCertDispatch(t0: u64, argc: i32, _ argv: Str) -> i32 {
        let ck: u32 = DriverBuildExt.parseVerifyCertKind(argc: argc, argv)
        if ck == 0 { return -1 }
        if ck == 99 { DriverFS.printStr("al verify: invalid --cert value (expected ct|llvm|asm)\n")
            return 2 }
        DriverCliTools.runVerifyCert(t0: t0, kind: ck, argc: argc, argv)
    }

    private static fun isHelpArg(argc: i32, _ argv: Str) -> bool { argc >= 3 && (DriverFS.strEquals(unsafe { UnsafeRawBuffer.argvAt(argv, 2) }, "--help") || DriverFS.strEquals(unsafe { UnsafeRawBuffer.argvAt(argv, 2) }, "-h")) }

    private static fun dispatchInspectOrFfi(t0: u64, argc: i32, _ argv: Str, isInspect: bool) -> i32 {
        if argc < 3 || DriverCliAux.isHelpArg(argc: argc, argv) {
            DriverFS.printStr(isInspect ? "usage: al inspect <map|show|context|search|expand|deadcode|clones|leaks> [args...]\n" : "usage: al ffi <bindgen|import-c> [flags...] <file>\n")
            return argc < 3 ? 2 : 0
        }
        let sub: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 2) }
        if !isInspect {
            if !DriverFS.strEquals(sub, "bindgen") && !DriverFS.strEquals(sub, "import-c") {
                DriverFS.printStr("al ffi: unknown subcommand (expected bindgen|import-c)\n")
                return 2
            }
            return DriverCliTools.runFfiSubcmd(t0: t0, sub, argc: argc, argv)
        }
        if DriverCliAux.isInspectStandalone(sub) { return DriverCliTools.runInspectStandalone(t0: t0, sub, argc: argc, argv) }
        if DriverCliTools.parseInspectPipelineMode(sub) != 0 { return -1 }
        DriverFS.printStr("al inspect: unknown subcommand\n")
        2
    }

    private static fun joinPathBuf(_ dir: Str, _ leaf: Str, out: inout Span<u8>) -> Str {
        let p0: usize = DriverFS.copyStr(dir, &out, at: 0)
        let p1: usize = DriverFS.copyStr("/", &out, at: p0 > 0 ? (p0 -% 1) : 0)
        let _p2: usize = DriverFS.copyStr(leaf, &out, at: p1 > 0 ? (p1 -% 1) : 0)
        out.ptr
    }

    private static fun writeNewTemplateFiles(_ name: Str, kind: u32) -> bool {
        let _d0: i32 = mkdir(name, 493)
        var pBuf = Span<u8>(stack: 256)
        let _d1: i32 = mkdir(DriverCliAux.joinPathBuf(name, "src", &pBuf), 493)
        var tBuf = Span<u8>(stack: 512)
        let q0: usize = DriverFS.copyStr("[package]\nname = \"", &tBuf, at: 0)
        let q1: usize = DriverFS.copyStr(name, &tBuf, at: q0 > 0 ? (q0 -% 1) : 0)
        let q2: usize = DriverFS.copyStr("\"\nversion = \"0.1.0\"\nedition = \"2026\"\nentry = \"src/lib.al\"\n", &tBuf, at: q1 > 0 ? (q1 -% 1) : 0)
        let ok1: bool = DriverFS.writeFile(DriverCliAux.joinPathBuf(name, "al.toml", &pBuf), tBuf, byteCount: q2 > 0 ? (q2 -% 1) : 0)
        let libSrc: Span<u8> = b"/// Exported C/WASM/Swift starter module (`proven mod`).\nproven mod lib\n\n/// Adds two 32-bit integers with wrapping arithmetic (zero-BigInt WASM32 & C11 ABI).\n@export(\"C\")\npub fun al_add(_ a: i32, _ b: i32) -> i32\nspec { effects no_alloc, no_recursion } {\n    a +% b\n}\n\ntest \"al_add returns exact sum\" {\n    expect(al_add(20, 22) == 42)\n}\n"
        let ok2: bool = DriverFS.writeFile(DriverCliAux.joinPathBuf(name, "src/lib.al", &pBuf), libSrc, byteCount: libSrc.count)
        let extraPath: Str = DriverCliAux.joinPathBuf(name, kind == 1 ? "CMakeLists.txt" : (kind == 2 ? "run.mjs" : "Package.swift"), &pBuf)
        let extraBody: Span<u8> = kind == 1
            ? b"cmake_minimum_required(VERSION 3.20)\nproject(al_ffi_demo C)\n# Generate ThinLTO target + C11 header:\n#   al ffi bindgen --cmake=thinlto src/lib.al -o al_lib.cmake\n#   al ffi bindgen --c-header src/lib.al -o al_lib.h\n"
            : (kind == 2
                ? b"// Run in Node.js, Deno, or Bun after: al build --emit=obj --auto --target wasm32 -O2 src/lib.al -o lib.o && wasm-ld --no-entry --export-all --allow-undefined lib.o -o lib.wasm\nimport { readFileSync } from \"node:fs\";\nconst { instance } = await WebAssembly.instantiate(readFileSync(\"lib.wasm\"));\nconsole.log(\"al_add(20, 22) =\", instance.exports.al_add(20, 22));\n"
                : b"// swift-tools-version: 6.0\n// Generate Swift 6 bridge: al ffi bindgen --swift src/lib.al -o Sources/AlBridge.swift\nimport PackageDescription\nlet package = Package(name: \"AlSwiftStarter\", products: [.library(name: \"AlSwiftStarter\", targets: [\"AlSwiftStarter\"])], targets: [.target(name: \"AlSwiftStarter\")])\n")
        ok1 && ok2 && DriverFS.writeFile(extraPath, extraBody, byteCount: extraBody.count)
    }

    private static fun parseNewTemplateFlag(_ a: Str) -> u32 { DriverFS.strEquals(a, "--ffi") ? 1 : (DriverFS.strEquals(a, "--wasm") ? 2 : (DriverFS.strEquals(a, "--swift") ? 3 : 0)) }
    private static fun tryNewTemplate(t0: u64, argc: i32, _ argv: Str) -> i32 {
        var kind: u32 = 0
        var pkgName: Str = ""
        for i in 2..(argc > 2 ? (argc as usize) : 2) {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            let fk: u32 = DriverCliAux.parseNewTemplateFlag(a)
            if fk != 0 { kind = fk } else if (a as *u8)[0] != 45 { pkgName = a }
        }
        if kind == 0 { return -1 }
        if DriverFS.strLength(pkgName) == 0 || !DriverPaths.isValidPkgIdent(pkgName) { DriverFS.printStr("usage: al new --ffi|--wasm|--swift <valid_name>\n")
            return 2 }
        if !DriverCliAux.writeNewTemplateFiles(pkgName, kind: kind) { DriverFS.printStr("al new: failed to write template files\n")
            return 1 }
        DriverFS.printStr("al new: created ")
        DriverFS.printStr(pkgName)
        DriverFS.printStr(kind == 1 ? " (--ffi C11/ThinLTO) (" : (kind == 2 ? " (--wasm WASM32) (" : " (--swift Swift 6) ("))
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    /// Dispatches `al fix`, `al guide agent|ffi`, `al new --ffi|--wasm|--swift`, `al inspect`, `al ffi`, and `al verify --cert=...`.
    pub static fun tryGroupedOrAgentCmd(t0: u64, _ selfBin: Str, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        let _sb = selfBin as u64
        if DriverFS.strEquals(cmd, "verify") { return DriverCliAux.tryVerifyCertDispatch(t0: t0, argc: argc, argv) }
        if DriverFS.strEquals(cmd, "fix") { return DriverLintDir.runFix(argc: argc, argv) }
        if DriverFS.strEquals(cmd, "guide") { return DriverIntrospect.tryGuideAgentOrFfi(argc: argc, argv) }
        if DriverFS.strEquals(cmd, "new") { return DriverCliAux.tryNewTemplate(t0: t0, argc: argc, argv) }
        if DriverFS.strEquals(cmd, "inspect") { return DriverCliAux.dispatchInspectOrFfi(t0: t0, argc: argc, argv, isInspect: true) }
        DriverFS.strEquals(cmd, "ffi") ? DriverCliAux.dispatchInspectOrFfi(t0: t0, argc: argc, argv, isInspect: false) : -1
    }

    pub static fun runBench(fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>) -> i32 {
        var binPool = Span<u64>.allocate(count: 4_194_304)
        var bcur = Span<u32>(stack: 32)
        let symCnt: u32 = fileMeta[32_775]
        var totalBytes: u64 = 0
        for idx in 0..fileCount { totalBytes +%= (srcMeta[(order[idx] as usize) *% 2 +% 1] as u64) }
        let t0: u64 = DriverFS.nowNs()
        var wordsSink: u64 = 0
        for _iter in 0..100 {
            var bUsed: usize = 0
            for idx in 0..fileCount {
                let fi = order[idx] as usize
                let mBase: usize = idx *% 8
                let sOff = srcMeta[fi *% 2] as usize
                let tO = fileMeta[mBase] as usize
                let aO = fileMeta[mBase +% 2] as usize
                let eO = fileMeta[mBase +% 4] as usize
                bcur[0] = 0
                var bSlice: Span<u64> = binPool[bUsed..binPool.count]
                bUsed +%= driverEmitLlvmBin(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))], syms, symCnt, fileMeta[mBase +% 6], &bSlice, &bcur)
            }
            wordsSink +%= (bUsed as u64)
        }
        let dtNs: u64 = DriverFS.nowNs() -% t0
        DriverFS.printStr("al bench (100x zero-text bin-IR): ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files (")
        DriverFS.printU32(totalBytes as u32)
        DriverFS.printStr(" B) | ")
        DriverFS.printMs(dtNs / 100)
        DriverFS.printStr("/pass [sink=")
        DriverFS.printU32(wordsSink as u32)
        DriverFS.printStr("]\n")
        binPool.deallocate()
        0
    }
}
test "DriverCliAux flags" { expect(DriverCliAux.isOptLevelFlag("-O0") && DriverCliAux.isOptLevelFlag("-O3") && !DriverCliAux.isOptLevelFlag("-O9") && DriverCliAux.isFeatureFlag("--whole-program") && DriverCliAux.isFeatureFlag("--emit-bc") && DriverCliAux.parseOptFlag("--emit-bc", curFlags: 2) == 0x0800_0002 && DriverCliAux.isFlag("--emit-bc") && !DriverCliAux.useParallelShards(modeCode: 6, fileCount: 32, optFlags: 0x0800_0002)) }