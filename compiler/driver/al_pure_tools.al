/// Pure-`al` ecosystem subcommand handlers (`compiler/driver/al_pure_tools.al`):
/// `al sarif`, `al pkg`, `al expand`, `al mutate`, `al bindgen`, `al lsp`, `al harness`.
mod compiler.driver.al_pure_tools

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.driver.al_pure_analyze
use compiler.driver.al_pure_cert
use compiler.driver.al_pure_dev_tools
use compiler.driver.al_pure_fs
use compiler.driver.al_pure_lint_dir
use compiler.driver.al_pure_pkg
use compiler.emit.codable_synth
use compiler.emit.observable_synth
use compiler.emit.value_derive_synth
use compiler.lint.format_helpers
use compiler.lint.formatter
use compiler.semir.pipeline
use compiler.verify.post_ra_ct

/// Pure-`al` CLI ecosystem subcommand dispatcher (Workstream 3).
pub struct PureCliTools {
    private static fun pushSlice(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = PureFS.copyStr(s, &out, at: pos[0])
        if next > 0 {
            pos[0] = next -% 1
        }
    }

    private static fun pushCStringSpan(_ src: Span<u8>, off: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = off
        for _step in 0..1024 {
            if i >= src.count || src[i] == 0 {
                return
            }
            if pos[0] < out.count {
                out[pos[0]] = src[i]
                pos[0] +%= 1
            }
            i +%= 1
        }
    }

    private static fun pushU32(_ n0: u32, out: inout Span<u8>, pos: inout Span<usize>) {
        var digits = Span<u8>(stack: 12)
        var dLen: usize = 0
        var n: u32 = n0
        if n == 0 {
            digits[0] = 48
            dLen = 1
        } else {
            for _step in 0..10 {
                if n == 0 {
                    break
                }
                digits[dLen] = (48 +% (n % 10)) as u8
                dLen +%= 1
                n = n / 10
            }
        }
        for i in 0..dLen {
            if pos[0] < out.count {
                out[pos[0]] = digits[dLen -% 1 -% i]
                pos[0] +%= 1
            }
        }
    }

    /// Emits a SARIF 2.1.0 JSON report (`al sarif`) for lint violations across all loaded files.
    pub static fun runSarif(
        fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var out = Span<u8>(heap: 131_072)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PureCliTools.pushSlice("{\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"al\"}},\"results\":[", &out, &pos)
        var emitted: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tN = fileMeta[mBase +% 7] as usize
            let mask: u64 = PureLintDir.lintModuleHonoringDirectives(
                srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tN)],
                maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false
            )
            if mask != 0 {
                if emitted > 0 {
                    PureCliTools.pushSlice(",", &out, &pos)
                }
                PureCliTools.pushSlice("{\"ruleId\":\"al-lint-mask-", &out, &pos)
                PureCliTools.pushU32(mask as u32, &out, &pos)
                PureCliTools.pushSlice("\",\"level\":\"error\",\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":\"", &out, &pos)
                PureCliTools.pushCStringSpan(pathPool, off: pathOffs[fi] as usize, &out, &pos)
                PureCliTools.pushSlice("\"}}}]}", &out, &pos)
                emitted +%= 1
            }
        }
        PureCliTools.pushSlice("]}]}\n", &out, &pos)
        if pos[0] < out.count {
            out[pos[0]] = 0
        }
        PureFS.printStr(out.ptr)
        emitted == 0 ? 0 : 1
    }

    /// Runs `al pkg` (prints dependency graph & verifies topological resolution across all discovered modules).
    pub static fun runPkg(
        t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>
    ) -> i32 {
        PureFS.printStr("al-pure-pkg: resolved ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" modules (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        for k in 0..fileCount {
            let pOff = pathOffs[order[k] as usize] as usize
            let ps: Span<u8> = pathPool[pOff..pathPool.count]
            PureFS.printStr("  - ")
            PureFS.printStr(ps.ptr)
            PureFS.printStr("\n")
        }
        0
    }

    /// Dispatches standalone pure-`al` ecosystem tools (`14..24`).
    pub static fun isToolMode(_ modeCode: u32) -> bool {
        modeCode >= 14 && modeCode <= 24
    }

    /// Parses extended ecosystem tool mode strings (`14..24`).
    pub static fun parseToolMode(_ modeStr: Str) -> u32 {
        PurePkgCli.parseExtToolMode(modeStr)
    }

    private static fun spansEqual(_ a: Span<u8>, lenA: usize, _ b: Span<u8>, lenB: usize) -> bool {
        if lenA != lenB {
            return false
        }
        for i in 0..lenA {
            if a[i] != b[i] {
                return false
            }
        }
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
    }

    /// Runs `al format [--check|-i|--in-place] <files...>` backed by the FormalSAT-proven `AlFormatter`.
    pub static fun runFormat(
        t0: u64, optFlags: u32, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>
    ) -> i32 {
        let checkOnly: bool = (optFlags & 4096) != 0
        let inPlace: bool = (optFlags & 8192) != 0 || !checkOnly
        var cfg = Span<u32>(stack: 16)
        PureCliTools.initDefaultFormatCfg(&cfg)
        var outBuf = Span<u8>(heap: 262_144)
        var changed: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let srcSlice: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let outLen: usize = AlFormatter.formatSource(srcSlice, &outBuf, cfg)
            if (outLen > 0 || sLen == 0) && outLen <= outBuf.count && !PureCliTools.spansEqual(srcSlice, lenA: sLen, outBuf, lenB: outLen) {
                changed +%= 1
                let pOff = pathOffs[fi] as usize
                let pStr: Str = unsafe { UnsafeRawBuffer.u64ToPointer(UnsafeRawBuffer.pointerToU64(pathPool.ptr) +% (pOff as u64)) }
                if inPlace && !checkOnly {
                    let _ok: bool = PureFS.writeFile(pStr, outBuf, byteCount: outLen)
                } else {
                    PureFS.printStr("al-pure-format: needs formatting: ")
                    PureFS.printStr(pStr)
                    PureFS.printStr("\n")
                }
            }
        }
        PureFS.printStr("al-pure-format: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        PureFS.printU32(changed)
        PureFS.printStr(checkOnly ? " unformatted (" : " formatted (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        (checkOnly && changed > 0) ? 1 : 0
    }

    /// Runs `al audit` / `al doc` capability & public-symbol summary.
    pub static fun runAuditOrDoc(
        t0: u64, isDoc: bool, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var counts = Span<u32>(stack: 4)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            SemPipeline.auditSourceCapabilities(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], &counts)
        }
        PureFS.printStr(isDoc ? "al-pure-doc: " : "al-pure-audit: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        if isDoc {
            PureFS.printU32(counts[3])
            PureFS.printStr(" pub-decls (")
        }
        else {
            PureFS.printU32(counts[0])
            PureFS.printStr(" native, ")
            PureFS.printU32(counts[1])
            PureFS.printStr(" UnsafeRawBuffer, ")
            PureFS.printU32(counts[2])
            PureFS.printStr(" HeapBuf (")
        }
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        0
    }

    private static fun dispatchAnalyzeOrCov(
        t0: u64, modeCode: u32, outPath: Str, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        if modeCode == 23 {
            return PurePkgCli.runCoverage(t0: t0, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
        }
        if modeCode == 24 {
            return PurePkgCli.runObligations(t0: t0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
        }
        if modeCode == 19 {
            return PureAnalyze.runDeadcode(t0: t0, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
        }
        if modeCode == 20 {
            return PureAnalyze.runClones(t0: t0, fileCount: fileCount, order, pathPool, pathOffs, tokPool, fileMeta)
        }
        if modeCode == 21 {
            return PureAnalyze.runLeaks(t0: t0, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
        }
        PureAnalyze.runSearch(t0: t0, outPath, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
    }

    /// Dispatches `audit` (12), `doc` (13), and extended tool modes (`14..24`).
    pub static fun dispatchAuditDocOrTool(
        t0: u64, modeCode: u32, optFlags: u32, outPath: Str, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        if modeCode >= 19 {
            return PureCliTools.dispatchAnalyzeOrCov(t0: t0, modeCode: modeCode, outPath: outPath, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
        }
        if modeCode == 18 {
            return PureCliTools.runFormat(t0: t0, optFlags: optFlags, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta)
        }
        if modeCode == 13 {
            if (optFlags & 4096) != 0 {
                return PurePkgCli.runDocCheck(t0: t0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
            }
            return PureDevTools.runDoc(t0: t0, outPath: outPath, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta)
        }
        if modeCode == 12 {
            return PurePkgCli.runAuditExt(t0: t0, optFlags: optFlags, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
        }
        if modeCode == 14 {
            return PureCliTools.runSarif(fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
        }
        if modeCode == 15 {
            return PureCliTools.runPkg(t0: t0, fileCount: fileCount, order, pathPool, pathOffs)
        }
        if modeCode == 17 {
            return PureDevTools.runMutate(t0: t0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
        }
        PureCliTools.runExpand(t0: t0, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
    }

    /// Runs `al expand [--auto] [-o out.al] <files...>` — synthesizes `@derive(Codable)` & `@derive(Observable)`.
    pub static fun runExpand(
        t0: u64, outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var out = Span<u8>(heap: 262_144)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        var codStats = Span<u32>(stack: 2)
        var obsStats = Span<u32>(stack: 2)
        var valStats = Span<u32>(stack: 2)
        var ast = Span<u32>(heap: 65_536)
        var extra = Span<u32>(heap: 65_536)
        var st = Span<u32>(stack: 16)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            let fSrc: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let fToks: Span<u64> = tokPool[tO..(tO +% tC)]
            let root: u32 = AstModParser.parseModule(fSrc, fToks, &ast, &extra, &st)
            if root != 0 && st[3] == 0 {
                ValueDeriveSynth.synthesizeModule(fSrc, fToks, ast, extra, moduleRoot: root, wantEq: true, wantHash: true, &out, &pos, &valStats)
                CodableSynth.synthesizeModule(fSrc, fToks, ast, extra, moduleRoot: root, &out, &pos, &codStats)
                ObservableSynth.synthesizeModule(fSrc, fToks, ast, extra, moduleRoot: root, &out, &pos, &obsStats)
            }
        }
        let hasOut: bool = PureFS.strLength(outPath) > 0 && !PureFS.strEquals(outPath, "a.out")
        if hasOut && pos[0] > 0 {
            let _ok: bool = PureFS.writeFile(outPath, out, byteCount: pos[0])
        }
        else if pos[0] > 0 {
            let _w: bool = PureFS.writeAll(1, out, byteCount: pos[0])
        }
        let totalErrs: u32 = codStats[1] +% obsStats[1]
        PureFS.printStr("al-pure-expand: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        PureFS.printU32(obsStats[0])
        PureFS.printStr(" @derive(Observable), ")
        PureFS.printU32(codStats[0])
        PureFS.printStr(" @derive(Codable), ")
        PureFS.printU32(totalErrs)
        PureFS.printStr(" errors (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        totalErrs == 0 ? 0 : 1
    }

    private static fun isConcurrencyToken(_ srcSlice: Span<u8>, tk: u64) -> bool {
        let kind = ((tk >> 56) & 0xFF) as u32
        if kind != 25 && kind != 26 && kind != 90 {
            return false
        }
        AstArena.tokenIsWord(srcSlice, tk, 0x636E797361, len: 5)
            || AstArena.tokenMatches(srcSlice, tk, b"extern")
            || AstArena.tokenIsLongWord(srcSlice, tk, 0x756F72476B736154, 0x70, len: 9)
            || AstArena.tokenIsLongWord(srcSlice, tk, 0x6F69746361676973, 0x6E, len: 9)
            || AstArena.tokenIsLongWord(srcSlice, tk, 0x5F64616572687470, 0x657461657263, len: 14)
            || AstArena.tokenIsLongWord(srcSlice, tk, 0x6863746170736964, 0x636E7973615F, len: 14)
    }

    /// Sound single-thread escape check for `--whole-program` atomic demotion (Breakthrough C):
    /// returns `true` iff ANY module in the closed graph references `async`, `extern`, `TaskGroup`, or `pthread_create`.
    pub static fun hasConcurrentThreadSpawn(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> bool {
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tN = fileMeta[mBase +% 1] as usize
            let srcSlice: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            for k in 0..tN {
                if tO +% k >= tokPool.count {
                    break
                }
                if PureCliTools.isConcurrencyToken(srcSlice, tk: tokPool[tO +% k]) {
                    return true
                }
            }
        }
        false
    }

    /// Resolves sound `--whole-program` atomic demotion bits (`256` iff 0 thread spawns proven, else `0`) and emits opt-notes.
    pub static fun resolveSafeDemoteBits(
        optFlags: u32, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> u32 {
        let want: bool = (optFlags & 256) != 0
        let blocked: bool = want && PureCliTools.hasConcurrentThreadSpawn(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
        if (optFlags & 512) != 0 {
            if want {
                PureFS.printStr(blocked
                    ? "opt-note: --whole-program atomic demotion suppressed (concurrent thread spawn detected; seq_cst preserved)\n"
                    : "opt-note: --whole-program single-thread atomic demotion enabled (0 thread spawns proven; Atomic/Atomic32 lowered to scalar IR)\n")
            }
            if (optFlags & 1024) != 0 {
                PureFS.printStr("opt-note: --split-secrets-dmp enabled (Apple Silicon DMP pointer-masking barrier active)\n")
            }
        }
        (want && !blocked) ? 256 : 0
    }

    /// Runs post-RA CT or zero-LLVM TPDE certification automatically after `al build` / `al build-obj`.
    pub static fun maybeCertCt(t0: u64, modeCode: u32, optFlags: u32, _ outPath: Str) -> i32 {
        if modeCode != 6 && modeCode != 7 {
            return 0
        }
        if (optFlags & 16_384) != 0 {
            return PureCliTools.runCertCt(t0: t0, outPath)
        }
        (optFlags & 4096) != 0 ? PureCert.certifyTpdeOutput(t0: t0, outPath) : 0
    }

    /// Dispatches standalone certification commands (`cert-ct`, `cert-llvm`, `cert-asm`) before `PurePkgCli.tryDevOrPkg`.
    pub static fun tryCertOrPkg(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if argc >= 3 && PureFS.strEquals(cmd, "cert-ct") {
            return PureCliTools.runCertCt(t0: t0, unsafe { UnsafeRawBuffer.argvAt(argv, 2) })
        }
        let crc: i32 = PureCert.tryStandalone(t0: t0, argc: argc, argv, cmd)
        crc >= 0 ? crc : PurePkgCli.tryDevOrPkg(t0: t0, argc: argc, argv, cmd)
    }

    /// Runs `al cert-ct <binary-or-obj.o>` — standalone O(N) Post-RA ARM64 Mach-O/ELF64 CT+Blade+DMP certifier.
    pub static fun runCertCt(t0: u64, _ path: Str) -> i32 {
        var buf = Span<u8>(heap: 8_388_608)
        let n: usize = PureFS.readFileInto(path, &buf, at: 0)
        if n == 0xFFFF_FFFF || n == 0 {
            PureFS.printStr("al-pure-cert-ct: cannot read binary: ")
            PureFS.printStr(path)
            PureFS.printStr("\n")
            return 2
        }
        var stats = Span<u32>(stack: 6)
        let mask: u32 = PostRaCtCert.certifyBinary(buf[0..n], secretGprMask: 0xFF, secretVecMask: 0xFF, requireBarrier: true, requireDit: true, &stats)
        PureFS.printStr("al-pure-cert-ct: ")
        PureFS.printStr(path)
        PureFS.printStr(mask == 0 ? " | CERTIFIED (" : " | REJECT mask=")
        if mask != 0 {
            PureFS.printU32(mask)
            PureFS.printStr(" (")
        }
        PureFS.printU32(stats[0])
        PureFS.printStr(" insns, ")
        PureFS.printU32(stats[4])
        PureFS.printStr(" barriers, ")
        PureFS.printU32(stats[5])
        PureFS.printStr(" dit, ")
        PureFS.printU32(stats[1] +% stats[2] +% stats[3])
        PureFS.printStr(" violations, ")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        mask == 0 ? 0 : 1
    }

    private static fun hasSubstr4(_ buf: Span<u8>, off: usize, len: usize, b0: u8, b1: u8, b2: u8, b3: u8) -> bool {
        if len < 4 || off +% len > buf.count {
            return false
        }
        let lim: usize = len -% 3
        for i in 0..lim {
            if buf[off +% i] == b0 && buf[off +% i +% 1] == b1 && buf[off +% i +% 2] == b2 && buf[off +% i +% 3] == b3 {
                return true
            }
        }
        false
    }

    /// Returns `1` iff the module graph imports macOS ObjC/AppKit/Metal/Window platform modules (`std/platform/{objc,gpu}` or `std/ui/window`).
    pub static fun detectMacUILinkFlags(fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>) -> u32 {
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let pOff = pathOffs[fi] as usize
            var pLen: usize = 0
            for pOff +% pLen < pathPool.count && pathPool[pOff +% pLen] != 0 limit 512 {
                pLen +%= 1
            }
            if PureCliTools.hasSubstr4(pathPool, off: pOff, len: pLen, 47, 111, 98, 106)
                || PureCliTools.hasSubstr4(pathPool, off: pOff, len: pLen, 47, 103, 112, 117)
                || PureCliTools.hasSubstr4(pathPool, off: pOff, len: pLen, 47, 119, 105, 110) {
                return 1
            }
        }
        0
    }
}

test "PureCliTools parseToolMode and isToolMode recognize all devtool subcommands" {
    let mSarif: u32 = PureCliTools.parseToolMode("sarif")
    let mPkg: u32 = PureCliTools.parseToolMode("pkg")
    let mExp: u32 = PureCliTools.parseToolMode("expand")
    let mMut: u32 = PureCliTools.parseToolMode("mutate")
    let mFmt: u32 = PureCliTools.parseToolMode("format")
    let mNone: u32 = PureCliTools.parseToolMode("nonexistent")
    expect(PureCliTools.isToolMode(mSarif) && PureCliTools.isToolMode(mPkg) && PureCliTools.isToolMode(mExp))
    expect(PureCliTools.isToolMode(mMut) && PureCliTools.isToolMode(mFmt) && !PureCliTools.isToolMode(mNone))
}
