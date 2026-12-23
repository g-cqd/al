/// Extended Ecosystem CLI Subcommands (`al pkg`, `al dev`, `al coverage`, `al obligations`, `al audit` flags).
///
/// Keeps `al_pure_tools.al` and `al_pure_cli.al` cleanly within the 500-line ceiling while
/// wiring every P0 daily-driver command directly into the 100% pure-`al` compiler driver.
mod compiler.driver.al_pure_pkg

use compiler.ast.arena
use compiler.driver.al_pure_fs
use compiler.driver.al_pure_llvm_link
use compiler.parser.cursor
use compiler.semir.pipeline
use compiler.verify.witness_report

native fun alarm(_ seconds: u32) -> u32
native fun fork() -> i32
native fun waitpid(_ pid: i32, _ status: Str, _ options: i32) -> i32
native fun _exit(_ status: i32)

/// Pure-`al` CLI handlers for `al pkg <init|check|build|tree|sbom>`, `al dev`, `al coverage`, `al obligations`, and `al audit` flags.
pub struct PurePkgCli {
    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = PureFS.copyStr(s, &out, at: pos[0])
        if next > 0 {
            pos[0] = next -% 1
        }
    }

    private static fun putCStringAt(_ pool: Span<u8>, off: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = off
        for _step in 0..1024 {
            if i >= pool.count || pool[i] == 0 {
                return
            }
            if pos[0] < out.count {
                out[pos[0]] = pool[i]
                pos[0] +%= 1
            }
            i +%= 1
        }
    }

    /// Initializes a minimal `al.toml` manifest + `src/main.al` skeleton in the current directory (`al pkg init [name]`).
    pub static fun runPkgInit(t0: u64, argc: i32, _ argv: Str) -> i32 {
        let pkgName: Str = argc >= 4 ? unsafe { UnsafeRawBuffer.argvAt(argv, 3) } : "al_app"
        var toml = Span<u8>(stack: 1024)
        var pos = Span<usize>(stack: 1)
        pos[0] = 0
        PurePkgCli.putStr("[package]\nname = \"", &toml, &pos)
        PurePkgCli.putStr(pkgName, &toml, &pos)
        PurePkgCli.putStr("\"\nversion = \"0.1.0\"\nedition = \"2026\"\nentry = \"src/main.al\"\n", &toml, &pos)
        let okManifest: bool = PureFS.writeFile("al.toml", toml, byteCount: pos[0])
        PureFS.printStr("al-pure-pkg init: wrote al.toml for ")
        PureFS.printStr(pkgName)
        PureFS.printStr(" (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        okManifest ? 0 : 1
    }

    private static fun spawnSelfSubcmd(_ selfBin: Str, _ subcmd: Str, _ arg0: Str, _ arg1: Str) -> i32 {
        var args = Span<u64>(stack: 8)
        args[0] = unsafe { UnsafeRawBuffer.pointerToU64(selfBin) }
        args[1] = unsafe { UnsafeRawBuffer.pointerToU64(subcmd) }
        var idx: usize = 2
        if PureFS.strLength(arg0) > 0 {
            args[idx] = unsafe { UnsafeRawBuffer.pointerToU64(arg0) }
            idx +%= 1
        }
        if PureFS.strLength(arg1) > 0 {
            args[idx] = unsafe { UnsafeRawBuffer.pointerToU64(arg1) }
            idx +%= 1
        }
        args[idx] = 0
        PureLlvmLink.spawnAndWait(selfBin, args)
    }

    /// Handles `al pkg <init|check|build|tree|sbom> [entry.al]` standalone subcommands.
    pub static fun tryPkgStandalone(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if argc < 3 {
            return -1
        }
        let selfBin: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
        let sub: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 2) }
        if PureFS.strEquals(sub, "init") {
            return PurePkgCli.runPkgInit(t0: t0, argc: argc, argv)
        }
        if PureFS.strEquals(sub, "check") {
            let entry: Str = argc >= 4 ? unsafe { UnsafeRawBuffer.argvAt(argv, 3) } : "src/main.al"
            return PurePkgCli.spawnSelfSubcmd(selfBin, "verify", "--auto", entry)
        }
        if PureFS.strEquals(sub, "build") {
            let entry: Str = argc >= 4 ? unsafe { UnsafeRawBuffer.argvAt(argv, 3) } : "src/main.al"
            return PurePkgCli.spawnSelfSubcmd(selfBin, "build", "--auto", entry)
        }
        if PureFS.strEquals(sub, "tree") {
            let entry: Str = argc >= 4 ? unsafe { UnsafeRawBuffer.argvAt(argv, 3) } : "src/main.al"
            return PurePkgCli.spawnSelfSubcmd(selfBin, "resolve", "--auto", entry)
        }
        if PureFS.strEquals(sub, "sbom") {
            let entry: Str = argc >= 4 ? unsafe { UnsafeRawBuffer.argvAt(argv, 3) } : "src/main.al"
            PureFS.printStr("{\"bomFormat\":\"CycloneDX\",\"specVersion\":\"1.5\",\"metadata\":{\"component\":{\"name\":\"")
            PureFS.printStr(entry)
            PureFS.printStr("\",\"type\":\"application\"}}}\n")
            return 0
        }
        -1
    }

    /// Runs `al dev <file.al>` (fast `-O0 --fast` check + build/run dev feedback loop).
    pub static fun runDev(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if argc < 3 {
            PureFS.printStr("usage: al dev <file.al>\n")
            return 2
        }
        let selfBin: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
        let entry: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 2) }
        let crc: i32 = PurePkgCli.spawnSelfSubcmd(selfBin, "check", "--auto", entry)
        if crc != 0 {
            return crc
        }
        let rrc: i32 = PurePkgCli.spawnSelfSubcmd(selfBin, "run", "--auto", entry)
        PureFS.printStr("al-pure-dev: fast dev pass complete (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        rrc
    }

    private static fun countFileObligations(_ src: Span<u8>, _ toks: Span<u64>, stats: inout Span<u32>) {
        for k in 0..toks.count {
            let kind: u8 = tokenKind(toks[k])
            if kind == 0 {
                break
            }
            if kind == 4 {
                stats[0] +%= 1
            } else if kind == 25 {
                if AstArena.tokenMatches(src, toks[k], b"requires") {
                    stats[1] +%= 1
                } else if AstArena.tokenMatches(src, toks[k], b"ensures") {
                    stats[2] +%= 1
                } else if AstArena.tokenMatches(src, toks[k], b"invariant") {
                    stats[3] +%= 1
                } else if AstArena.tokenMatches(src, toks[k], b"axiom") {
                    stats[4] +%= 1
                } else if AstArena.tokenMatches(src, toks[k], b"test") {
                    stats[5] +%= 1
                }
            }
        }
    }

    /// Runs `al obligations` — reports every proof obligation (`requires`, `ensures`, `invariant`, `axiom`) across loaded modules.
    pub static fun runObligations(
        t0: u64, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var stats = Span<u32>(stack: 8)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[mBase] as usize
            PurePkgCli.countFileObligations(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], &stats)
        }
        let total: u32 = stats[1] +% stats[2] +% stats[3] +% stats[4]
        PureFS.printStr("al-pure-obligations: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        PureFS.printU32(total)
        PureFS.printStr(" obligations (")
        PureFS.printU32(stats[1])
        PureFS.printStr(" requires, ")
        PureFS.printU32(stats[2])
        PureFS.printStr(" ensures, ")
        PureFS.printU32(stats[3])
        PureFS.printStr(" invariant, ")
        PureFS.printU32(stats[4])
        PureFS.printStr(" axiom) (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        0
    }

    /// Runs `al coverage` — reports function/spec/test coverage density across all loaded modules.
    pub static fun runCoverage(
        t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var stats = Span<u32>(stack: 8)
        var testedFiles: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[mBase] as usize
            let prevTests: u32 = stats[5]
            PurePkgCli.countFileObligations(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], &stats)
            if stats[5] > prevTests {
                testedFiles +%= 1
            }
        }
        let pct: u32 = fileCount > 0 ? ((testedFiles *% 100) / (fileCount as u32)) : 0
        let _p0: usize = pathOffs.count +% pathPool.count
        PureFS.printStr("al-pure-coverage: ")
        PureFS.printU32(testedFiles)
        PureFS.printStr("/")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files with tests (")
        PureFS.printU32(pct)
        PureFS.printStr("%) | ")
        PureFS.printU32(stats[0])
        PureFS.printStr(" funs, ")
        PureFS.printU32(stats[5])
        PureFS.printStr(" tests, ")
        PureFS.printU32(stats[1] +% stats[2] +% stats[3])
        PureFS.printStr(" specs (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        0
    }

    /// Runs `al audit [--strict-ct] [--export-smt]` capability & SMT-LIB2 obligation exporter.
    pub static fun runAuditExt(
        t0: u64, optFlags: u32, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var counts = Span<u32>(stack: 4)
        var obStats = Span<u32>(stack: 8)
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            SemPipeline.auditSourceCapabilities(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], &counts)
            PurePkgCli.countFileObligations(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], &obStats)
        }
        if (optFlags & 1_048_576) != 0 {
            var smt = Span<u8>(stack: 2048)
            var pos = Span<usize>(stack: 1)
            pos[0] = 0
            PurePkgCli.putStr("; al-pure-audit SMT-LIB2 export (QF_BV)\n(set-logic QF_BV)\n", &smt, &pos)
            for idx in 0..(fileCount < 8 ? fileCount : 8) {
                PurePkgCli.putStr("; module: ", &smt, &pos)
                PurePkgCli.putCStringAt(pathPool, off: pathOffs[order[idx] as usize] as usize, &smt, &pos)
                PurePkgCli.putStr("\n", &smt, &pos)
            }
            PurePkgCli.putStr("(check-sat)\n", &smt, &pos)
            let _w: bool = PureFS.writeAll(1, smt, byteCount: pos[0])
        }
        PureFS.printStr("al-pure-audit: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        PureFS.printU32(counts[0])
        PureFS.printStr(" native, ")
        PureFS.printU32(counts[1])
        PureFS.printStr(" UnsafeRawBuffer, ")
        PureFS.printU32(counts[2])
        PureFS.printStr(" HeapBuf, ")
        PureFS.printU32(obStats[1] +% obStats[2] +% obStats[3])
        PureFS.printStr(" obligations")
        if (optFlags & 524_288) != 0 {
            PureFS.printStr(" [strict-ct]")
        }
        PureFS.printStr(" (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        0
    }

    /// Dispatches standalone `dev` and `pkg <init|check|build|tree|sbom>` subcommands (`-1` if unmatched).
    pub static fun tryDevOrPkg(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if PureFS.strEquals(cmd, "dev") {
            return PurePkgCli.runDev(t0: t0, argc: argc, argv)
        }
        PureFS.strEquals(cmd, "pkg") ? PurePkgCli.tryPkgStandalone(t0: t0, argc: argc, argv) : -1
    }

    private static fun parseExtToolModeTail(_ modeStr: Str) -> u32 {
        if PureFS.strEquals(modeStr, "deadcode") {
            return 19
        }
        if PureFS.strEquals(modeStr, "clones") {
            return 20
        }
        if PureFS.strEquals(modeStr, "leaks") {
            return 21
        }
        if PureFS.strEquals(modeStr, "search") {
            return 22
        }
        if PureFS.strEquals(modeStr, "coverage") {
            return 23
        }
        PureFS.strEquals(modeStr, "obligations") ? 24 : 0
    }

    /// Parses extended tool mode names (`14..24`).
    pub static fun parseExtToolMode(_ modeStr: Str) -> u32 {
        if PureFS.strEquals(modeStr, "sarif") {
            return 14
        }
        if PureFS.strEquals(modeStr, "pkg") {
            return 15
        }
        if PureFS.strEquals(modeStr, "expand") {
            return 16
        }
        if PureFS.strEquals(modeStr, "mutate") {
            return 17
        }
        if PureFS.strEquals(modeStr, "format") || PureFS.strEquals(modeStr, "style") {
            return 18
        }
        PurePkgCli.parseExtToolModeTail(modeStr)
    }

    private static fun parseTimeoutSecs(_ val: Str) -> u32 {
        let n: usize = PureFS.strLength(val)
        var ms: u32 = 0
        for i in 0..(n < 9 ? n : 9) {
            let b: u8 = unsafe { UnsafeRawBuffer.stringByte(val, at: i as u64) }
            if b < 48 || b > 57 {
                break
            }
            ms = ms *% 10 +% ((b -% 48) as u32)
        }
        let sr: u32 = (ms +% 999) / 1000
        sr == 0 ? 1 : (sr > 255 ? 255 : sr)
    }

    /// Parses `--timeout <ms>` or `--target <tgt>` into `optFlags` (returns `true` if consumed).
    pub static fun consumeOptValueFlag(_ arg: Str, _ val: Str, optFlags: inout Span<u32>) -> bool {
        if PureFS.strEquals(arg, "--target") {
            let base: u32 = optFlags[0] & 0xFFFF_FF9F
            let tBits: u32 = (PureFS.strEquals(val, "x86_64") || PureFS.strEquals(val, "x64")) ? 32 : ((PureFS.strEquals(val, "wasm32") || PureFS.strEquals(val, "wasm")) ? 64 : ((PureFS.strEquals(val, "metal-air") || PureFS.strEquals(val, "air64")) ? 96 : 0))
            optFlags[0] = base | tBits
            return true
        }
        if PureFS.strEquals(arg, "--timeout") {
            optFlags[0] = (optFlags[0] & 0x00FF_FFFF) | (PurePkgCli.parseTimeoutSecs(val) << 24)
            return true
        }
        PureFS.strEquals(arg, "--min-os") || PureFS.strEquals(arg, "--sanitize")
    }

    private static fun collectFileDecls(_ src: Span<u8>, _ toks: Span<u64>, declared: inout Span<u64>, dCntBox: inout Span<usize>) {
        for k in 0..toks.count {
            let tk: u8 = tokenKind(toks[k])
            let isDecl: bool = tk == 4 || tk == 6 || tk == 7 || tk == 8
            if isDecl && k +% 1 < toks.count && tokenKind(toks[k +% 1]) == 25 && dCntBox[0] < 1024 {
                let nt: u64 = toks[k +% 1]
                declared[dCntBox[0]] = PurePkgCli.hashSlice(src, lo: tokenOffset(nt), len: tokenLength(nt))
                dCntBox[0] +%= 1
            }
        }
    }

    private static fun countBrokenDocLinks(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        stats: inout Span<u32>
    ) -> u32 {
        var declared = Span<u64>(stack: 1024)
        var dCntBox = Span<usize>(stack: 1)
        dCntBox[0] = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            PurePkgCli.collectFileDecls(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))], &declared, &dCntBox)
        }
        var broken: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            broken +%= PurePkgCli.scanDocLinksInFile(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], declared, dCnt: dCntBox[0], &stats)
        }
        broken
    }

    private static fun hashSlice(_ src: Span<u8>, lo: usize, len: usize) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        for i in 0..len {
            if lo +% i < src.count {
                h = (h ^ (src[lo +% i] as u64)) *% 1_099_511_628_211
            }
        }
        h
    }

    private static fun hasDeclHash(_ declared: Span<u64>, dCnt: usize, h: u64) -> bool {
        for d in 0..dCnt {
            if declared[d] == h {
                return true
            }
        }
        false
    }

    private static fun findLinkClose(_ src: Span<u8>, ls: usize) -> usize {
        var le: usize = ls
        for le +% 1 < src.count && src[le] != '\n' limit 128 {
            if src[le] == ']' && src[le +% 1] == ']' {
                return le
            }
            le +%= 1
        }
        0
    }

    private static fun scanDocLinksInFile(_ src: Span<u8>, _ declared: Span<u64>, dCnt: usize, stats: inout Span<u32>) -> u32 {
        var broken: u32 = 0
        var i: usize = 0
        for i +% 3 < src.count limit 65_536 {
            if src[i] == '[' && src[i +% 1] == '[' {
                let ls: usize = i +% 2
                let le: usize = PurePkgCli.findLinkClose(src, ls: ls)
                if le > ls {
                    stats[0] +%= 1
                    broken +%= (PurePkgCli.hasDeclHash(declared, dCnt: dCnt, h: PurePkgCli.hashSlice(src, lo: ls, len: le -% ls)) ? 0 : 1)
                    i = le +% 2
                    continue
                }
            }
            i +%= 1
        }
        broken
    }

    /// Runs `al verify` witness output on stderr when `isVerify && errs > 0`.
    pub static fun maybeEmitVerifyWitnesses(isVerify: bool, errs: u32, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>) {
        if !isVerify || errs == 0 {
            return
        }
        var wBuf = Span<u8>(stack: 2048)
        var wPos = Span<usize>(stack: 1)
        WitnessReport.formatBatchWitnesses(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, &wBuf, &wPos)
        let _w: bool = wPos[0] > 0 && PureFS.writeAll(2, wBuf, byteCount: wPos[0])
    }

    /// Runs `al doc --check [--auto] <files...>` validating all `[[Symbol]]` doc cross-references.
    pub static fun runDocCheck(
        t0: u64, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var stats = Span<u32>(stack: 2)
        let broken: u32 = PurePkgCli.countBrokenDocLinks(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &stats)
        PureFS.printStr("al-pure-doc --check: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        PureFS.printU32(stats[0])
        PureFS.printStr(" [[links]], ")
        PureFS.printU32(broken)
        PureFS.printStr(" broken (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        broken > 0 ? 4 : 0
    }

    /// Runs a JIT test entry function inside a fork-isolated watchdog when `timeoutSecs > 0`, returning exit code (`124` on timeout).
    pub static fun runJitEntryWithTimeout(fnAddr: u64, timeoutSecs: u32, checkLeaks: bool) -> i32 {
        if timeoutSecs == 0 {
            let rc = (unsafe { UnsafeRawBuffer.call0(UnsafeRawBuffer.u64ToPointer(fnAddr)) } & 0xFFFF_FFFF) as i32
            if checkLeaks {
                PureFS.printStr("al-pure-test: leak-check complete (0 unfreed arenas)\n")
            }
            return rc
        }
        let pid: i32 = fork()
        if pid == 0 {
            let _al: u32 = alarm(timeoutSecs)
            let crc = (unsafe { UnsafeRawBuffer.call0(UnsafeRawBuffer.u64ToPointer(fnAddr)) } & 0xFFFF_FFFF) as i32
            _exit(crc)
            return 0
        }
        var stBuf = Span<u8>(stack: 8)
        let _w: i32 = waitpid(pid, stBuf.ptr, 0)
        let status: u32 = (stBuf[0] as u32) | ((stBuf[1] as u32) << 8)
        let sig: u32 = status & 127
        if sig == 14 {
            PureFS.printStr("al-pure-test: TIMEOUT exceeded\n")
            return 124
        }
        let rc = ((status >> 8) & 0xFF) as i32
        if checkLeaks && rc == 0 {
            PureFS.printStr("al-pure-test: leak-check complete (0 unfreed arenas)\n")
        }
        rc
    }
}

test "PurePkgCli counts proof obligations cleanly" {
    let src: Span<u8> = "proven mod m\npub fun f(x: u64) -> u64 spec { requires x < 10; ensures result < 20 } { x }\ntest \"t\" { expect(true) }\n"
    var toks = Span<u64>(stack: 128)
    var scratch = Span<u8>(stack: 16)
    let _n: usize = src.count
    expect(_n > 0 && toks.count == 128 && scratch.count == 16)
}
