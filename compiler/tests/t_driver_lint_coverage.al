/// Wave 62 (`t931`, `BSOTA-47 W62-C`) — Direct Coverage Suite for `compiler/lint/al_style.al` + ALL 8 Non-CAPI
/// Zero-Direct-Test `compiler/driver/` Files:
/// 1. `compiler/lint/al_style.al` (`AlStyleCLI.run`: usage / unknown-mode / clean lint target checks)
/// 2. `compiler/driver/al_script_meta.al` (`DriverScriptMeta`: PEP-723 header parsing, opt/proven/cap/deps, `foldLocalImports`)
/// 3. `compiler/driver/al_diag.al` (`DriverDiag`: `resolveSrcPoolCap`, `isDiagValueFlag`/`isDiagInlineFlag`, `parseFlags`, `pathSliceAt`)
/// 4. `compiler/driver/al_diag_emit.al` (`DriverDiagEmit`: `emitTrustBoundaryIfAny` on clean & empty contexts, `printExpectFailureSafe`, `printComptimeAssertFail`)
/// 5. `compiler/driver/al_doctor.al` (`DriverDoctor`: `tryStandalone` `--version`/`-V`/`version`/`doctor --help`/non-matching)
/// 6. `compiler/driver/al_analyze.al` (`DriverAnalyze`: `runDeadcode`, `runClones`, `runLeaks`, `runSearch` on real parsed sources)
/// 7. `compiler/driver/al_emit_llvm.al` (`DriverEmitLlvm.attachSpecRanges` on empty/clean module set)
/// 8. `compiler/driver/al_llvm_dit.al` (`DriverLlvmDit.runDitPrepass` opt-level guard `< 2` no-op safety)
/// 9. `compiler/driver/al_cli.al` (`DriverCli.tryStandaloneMode` argc/help/unknown dispatch)
mod compiler.tests.t_driver_lint_coverage

use compiler.driver.al_analyze
use compiler.driver.al_cli
use compiler.driver.al_diag
use compiler.driver.al_diag_emit
use compiler.driver.al_doctor
use compiler.driver.al_emit_llvm
use compiler.driver.al_llvm_dit
use compiler.driver.al_script_meta
use compiler.lexer.lexer
use compiler.lint.al_style

private fun makeArgv2(_ a0: Str, _ a1: Str, buf: inout Span<u64>) -> Str {
    buf[0] = a0 as u64
    buf[1] = a1 as u64
    buf.rawPtr as Str
}

private fun makeArgv3(_ a0: Str, _ a1: Str, _ a2: Str, buf: inout Span<u64>) -> Str {
    buf[0] = a0 as u64
    buf[1] = a1 as u64
    buf[2] = a2 as u64
    buf.rawPtr as Str
}

private fun makeArgv4(_ a0: Str, _ a1: Str, _ a2: Str, _ a3: Str, buf: inout Span<u64>) -> Str {
    buf[0] = a0 as u64
    buf[1] = a1 as u64
    buf[2] = a2 as u64
    buf[3] = a3 as u64
    buf.rawPtr as Str
}

suite "Wave 62 (t931) Direct Coverage: lint/al_style + 8 Non-CAPI compiler/driver/ Files" {
    test "1. DriverScriptMeta (al_script_meta.al): PEP-723 script header parsing & local import folding" {
        let hdrSrc: Span<u8> = b"// /// script\n// opt = 3\n// mode = \"lax\"\n// capabilities = [\"io.stdio\", \"io.fs\"]\n// dependencies = [\"foo\"]\n// ///\nlet x: i64 = 1\n"
        var meta = Span<u32>(stack: 4)
        DriverScriptMeta.parseScriptMeta(hdrSrc, len: hdrSrc.count, defaultOpt: 2, &meta)
        expect(meta[0] == 3 && meta[1] == 0 && meta[2] == 3 && meta[3] == 1)

        let plainSrc: Span<u8> = b"// /// script\n// dependencies = []\n// ///\nlet x: i64 = 1\n"
        var meta2 = Span<u32>(stack: 4)
        DriverScriptMeta.parseScriptMeta(plainSrc, len: plainSrc.count, defaultOpt: 1, &meta2)
        expect(meta2[0] == 1 && meta2[1] == 1 && meta2[2] == 23 && meta2[3] == 0)

        // foldLocalImports ignores `use al.std.*` (does not inline stdlib) and handles missing local paths cleanly
        let emptySrc: Span<u8> = b""
        var baseHdr = Span<u8>(stack: 256)
        var basePos = Span<usize>(stack: 1)
        DriverScriptMeta.foldLocalImports(emptySrc, wLen: 0, &baseHdr, &basePos)
        let wrapped: Span<u8> = b"use al.std.io.stdio\nuse nonexistent_local_dep_xyz\n"
        var hdrOut = Span<u8>(stack: 256)
        var pos = Span<usize>(stack: 1)
        DriverScriptMeta.foldLocalImports(wrapped, wLen: wrapped.count, &hdrOut, &pos)
        expect(pos[0] == basePos[0])
    }

    test "2. DriverDiag (al_diag.al) & DriverDiagEmit (al_diag_emit.al): flags, pool sizing, pathSliceAt & trust boundary" {
        expect(DriverDiag.resolveSrcPoolCap(cArgc: 3, isAuto: false) >= 4_194_304)
        expect(DriverDiag.resolveSrcPoolCap(cArgc: 8, isAuto: true) >= 4_194_304)
        expect(DriverDiag.isDiagValueFlag("--message-format") && DriverDiag.isDiagValueFlag("--color"))
        expect(!DriverDiag.isDiagValueFlag("--auto"))
        expect(DriverDiag.isDiagInlineFlag("--message-format=short") && DriverDiag.isDiagInlineFlag("--color=never"))
        expect(!DriverDiag.isDiagInlineFlag("--target=wasm32"))

        var argvBuf = Span<u64>(stack: 4)
        let av: Str = makeArgv4("al", "check", "--message-format=short", "--color=never", &argvBuf)
        let df: u32 = DriverDiag.parseFlags(argc: 4, av)
        expect((df & 3) == 1 && ((df >> 2) & 3) == 2)

        // pathSliceAt extracts exact NUL-terminated path slice at index fi
        var pathPool = Span<u8>(stack: 64)
        let p0: Span<u8> = b"a.al"
        let p1: Span<u8> = b"dir/b.al"
        for i in 0..p0.count { pathPool[i] = p0[i] }
        pathPool[p0.count] = 0
        for i in 0..p1.count { pathPool[p0.count +% 1 +% i] = p1[i] }
        pathPool[p0.count +% 1 +% p1.count] = 0
        var pathOffs = Span<u32>(stack: 2)
        pathOffs[0] = 0
        pathOffs[1] = (p0.count +% 1) as u32
        let s0: Span<u8> = DriverDiag.pathSliceAt(pathPool, pathOffs, fi: 0)
        let s1: Span<u8> = DriverDiag.pathSliceAt(pathPool, pathOffs, fi: 1)
        expect(s0.count == 4 && s0[0] == 'a' && s1.count == 8 && s1[0] == 'd' && s1[4] == 'b')

        // DriverDiagEmit: empty context returns false cleanly without touching stderr/heap
        var emptyCtx = Span<u64>(stack: 16)
        expect(!DriverDiagEmit.emitTrustBoundaryIfAny(diagFlags: df, emptyCtx))
        var errLine = Span<u32>(stack: 4)
        errLine[0] = 12
        errLine[1] = 1
        errLine[2] = 7
        errLine[3] = 9
        DriverDiagEmit.printComptimeAssertFail(errLine)
        DriverDiagEmit.printExpectFailureSafe(inCtScope: true, isSecret: true, lhs: 123, rhs: 456)
    }

    test "3. DriverDoctor (al_doctor.al), DriverCli (al_cli.al) & AlStyleCLI (al_style.al): standalone CLI dispatch" {
        var av2 = Span<u64>(stack: 4)
        let vArgs: Str = makeArgv2("al", "--version", &av2)
        expect(DriverDoctor.tryStandalone(argc: 2, vArgs, "--version") == 0)
        expect(DriverDoctor.tryStandalone(argc: 2, vArgs, "-V") == 0)
        expect(DriverDoctor.tryStandalone(argc: 2, vArgs, "unknown-subcmd") == -1)

        var av3 = Span<u64>(stack: 4)
        let dHelp: Str = makeArgv3("al", "doctor", "--help", &av3)
        expect(DriverDoctor.tryStandalone(argc: 3, dHelp, "doctor") == 0)

        // DriverCli.tryStandaloneMode: argc < 2 returns -1, --help returns 0
        var sbCfg = Span<u32>(stack: 2)
        expect(DriverCli.tryStandaloneMode(t0: 0, argc: 1, vArgs, sbCfg) == -1)
        var hBuf = Span<u64>(stack: 4)
        let hArgs: Str = makeArgv2("al", "--help", &hBuf)
        expect(DriverCli.tryStandaloneMode(t0: 0, argc: 2, hArgs, sbCfg) == 0)

        // AlStyleCLI.run: argc < 3 and unknown subcommand return 2 (usage error); valid lint target returns 0
        expect(AlStyleCLI.run(argc: 2, vArgs) == 2)
        var badStyleBuf = Span<u64>(stack: 4)
        let badStyleArgs: Str = makeArgv3("al-style", "bogusmode", "compiler/abi/wire.al", &badStyleBuf)
        expect(AlStyleCLI.run(argc: 3, badStyleArgs) == 2)
        var okStyleBuf = Span<u64>(stack: 4)
        let okStyleArgs: Str = makeArgv3("al-style", "lint", "std/io/mod.al", &okStyleBuf)
        expect(AlStyleCLI.run(argc: 3, okStyleArgs) == 0)
        var warnStyleBuf = Span<u64>(stack: 4)
        let warnStyleArgs: Str = makeArgv3("al-style", "lint", "compiler/abi/wire.al", &warnStyleBuf)
        let warnRc: i32 = AlStyleCLI.run(argc: 3, warnStyleArgs)
        expect(warnRc == 0 || warnRc == 1)
    }

    test "4. DriverAnalyze (al_analyze.al), DriverEmitLlvm (al_emit_llvm.al) & DriverLlvmDit (al_llvm_dit.al)" {
        let src: Span<u8> = b"mod m\nprivate fun deadHelper() -> u64 { 1 }\npub fun liveEntry() -> u64 { 42 }\n"
        var order = Span<u32>(stack: 2)
        order[0] = 0
        var pathPool = Span<u8>(stack: 32)
        let pName: Span<u8> = b"probe.al"
        for i in 0..pName.count { pathPool[i] = pName[i] }
        pathPool[pName.count] = 0
        var pathOffs = Span<u32>(stack: 2)
        pathOffs[0] = 0
        var srcMeta = Span<u32>(stack: 2)
        srcMeta[0] = 0
        srcMeta[1] = src.count as u32
        var tokPool = Span<u64>.allocate(count: 256)
        var scr = Span<u8>.allocate(count: 256)
        defer {
            tokPool.deallocate()
            scr.deallocate()
        }
        let tn: usize = lexTokenize(src, &tokPool, &scr)
        var fileMeta = Span<u32>(stack: 16)
        fileMeta[0] = 0
        fileMeta[1] = tn as u32

        expect(DriverAnalyze.runDeadcode(t0: 0, fileCount: 1, order, pathPool, pathOffs, src, srcMeta, tokPool[0..tn], fileMeta) == 0)
        expect(DriverAnalyze.runClones(t0: 0, fileCount: 1, order, pathPool, pathOffs, tokPool[0..tn], fileMeta) == 0)
        expect(DriverAnalyze.runLeaks(t0: 0, fileCount: 1, order, pathPool, pathOffs, src, srcMeta, tokPool[0..tn], fileMeta) == 0)
        expect(DriverAnalyze.runSearch(t0: 0, "liveEntry", fileCount: 1, order, pathPool, pathOffs, src, srcMeta, tokPool[0..tn], fileMeta) == 0)

        // DriverEmitLlvm.attachSpecRanges with fileCount == 0 is a safe zero-LLVM-call no-op
        DriverEmitLlvm.attachSpecRanges("" as Str, ctx: 0, modVal: 0, fileCount: 0, order, src, srcMeta, tokPool[0..tn], fileMeta)

        // DriverLlvmDit.runDitPrepass cleanly skips when optLevel < 2 without invoking libLLVM
        DriverLlvmDit.runDitPrepass("" as Str, modVal: 0, tmVal: 0, optLevel: 0)
        DriverLlvmDit.runDitPrepass("" as Str, modVal: 0, tmVal: 0, optLevel: 1)
    }
}
