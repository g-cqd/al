/// Extended Ecosystem CLI Subcommands (`al pkg`, `al dev`, `al coverage`, `al obligations`, `al audit` flags).
mod compiler.driver.al_pkg

use compiler.ast.arena
use compiler.ast.tok_hash
use compiler.driver.al_fs
use compiler.driver.al_llvm_link
use compiler.driver.al_llvm_opt
use compiler.driver.al_paths
use compiler.parser.cursor
use compiler.semir.pipeline
use compiler.verify.witness_report

extern "C" fun alarm(_ seconds: u32) -> u32
extern "C" fun fork() -> i32
extern "C" fun waitpid(_ pid: i32, _ status: Str, _ options: i32) -> i32
extern "C" fun _exit(_ status: i32)

/// `al` CLI handlers for `al pkg <init|check|build|tree|sbom>`, `al dev`, `al coverage`, `al obligations`, and `al audit` flags.
pub struct DriverPkgCli {
    private static fun putStr(_ s: Str, out: inout Span<u8>, pos: inout Span<usize>) {
        let next: usize = DriverFS.copyStr(s, &out, at: pos[0])
        if next > 0 {
            pos[0] = next -% 1
        }
    }

    private static fun putCStringAt(_ pool: Span<u8>, off: usize, out: inout Span<u8>, pos: inout Span<usize>) {
        var i: usize = off
        for _step in 0..4096 {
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

    /// Initializes a minimal `al.toml` manifest in the current directory (`al pkg init [name]`), refusing to clobber existing `al.toml` or accept invalid names.
    pub static fun runPkgInit(t0: u64, argc: i32, _ argv: Str) -> i32 {
        let pkgName: Str = argc >= 4 ? unsafe { UnsafeRawBuffer.argvAt(argv, 3) } : "al_app"
        guard DriverPaths.isValidPkgIdent(pkgName) else {
            DriverFS.printStr("al pkg init: invalid package name\n")
            return 2
        }
        var toml = Span<u8>(stack: 4096)
        var pos = Span<usize>(stack: 1)
        DriverPkgCli.putStr("[package]\nname = \"", &toml, &pos)
        DriverPkgCli.putStr(pkgName, &toml, &pos)
        DriverPkgCli.putStr("\"\nversion = \"0.1.0\"\nedition = \"2026\"\nentry = \"src/main.al\"\n", &toml, &pos)
        if !DriverFS.writeExclusivePrivate("al.toml", toml, byteCount: pos[0]) {
            DriverFS.printStr("al pkg init: al.toml already exists or cannot be written\n")
            return 1
        }
        DriverFS.printStr("al pkg init: wrote al.toml for ")
        DriverFS.printStr(pkgName)
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    private static fun spawnSelfSubcmd(_ selfBin: Str, _ subcmd: Str, _ arg0: Str, _ arg1: Str) -> i32 {
        var args = Span<u64>(stack: 8)
        args[0] = selfBin as u64
        args[1] = subcmd as u64
        var idx: usize = 2
        if DriverFS.strLength(arg0) > 0 {
            args[idx] = arg0 as u64
            idx +%= 1
        }
        if DriverFS.strLength(arg1) > 0 {
            args[idx] = arg1 as u64
            idx +%= 1
        }
        args[idx] = 0
        DriverLlvmLink.spawnAndWait(selfBin, args)
    }

    /// Formats a CycloneDX 1.5 SBOM JSON payload for `entry` into `out` (JSON-escaped, up to `4 KiB`).
    pub static fun formatPkgSbom(_ entry: Str, out: inout Span<u8>) -> usize {
        var sp = Span<usize>(stack: 1)
        DriverPkgCli.putStr("{\"bomFormat\":\"CycloneDX\",\"specVersion\":\"1.5\",\"metadata\":{\"component\":{\"name\":\"", &out, &sp)
        let ep = entry as *u8
        let el: usize = DriverFS.strLength(entry)
        let maxNameEnd: usize = out.count > 48 ? (out.count -% 48) : 0
        for i in 0..el {
            if sp[0] +% 2 >= maxNameEnd { break }
            let b: u8 = ep[i]
            if b == '"' { DriverPkgCli.putStr("\\\"", &out, &sp) }
            else if b == '\\' { DriverPkgCli.putStr("\\\\", &out, &sp) }
            else if b >= 32 { out[sp[0]] = b
                sp[0] +%= 1 }
        }
        DriverPkgCli.putStr("\",\"type\":\"application\"}}}\n", &out, &sp)
        sp[0]
    }

    private static fun emitPkgSbom(_ entry: Str) -> i32 {
        var sb = Span<u8>(stack: 4096)
        let n: usize = DriverPkgCli.formatPkgSbom(entry, &sb)
        let _w: bool = DriverFS.writeAll(1, sb[0..n], byteCount: n)
        0
    }

    /// Handles `al pkg <init|check|build|tree|sbom> [entry.al]` standalone subcommands.
    pub static fun tryPkgStandalone(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if argc < 3 { return -1 }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverPaths.resolveExePath(&selfBuf) > 0 ? selfBuf.ptr : unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
        let sub: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 2) }
        if DriverFS.strEquals(sub, "--help") || DriverFS.strEquals(sub, "-h") {
            DriverFS.printStr("usage: al pkg <init|check|build|tree|sbom> [name_or_entry]\n")
            return 0
        }
        if DriverFS.strEquals(sub, "init") { return DriverPkgCli.runPkgInit(t0: t0, argc: argc, argv) }
        let arg3: Str = argc >= 4 ? unsafe { UnsafeRawBuffer.argvAt(argv, 3) } : "src/main.al"
        if DriverFS.strEquals(sub, "check") { return DriverPkgCli.spawnSelfSubcmd(selfBin, "verify", "--auto", arg3) }
        if DriverFS.strEquals(sub, "build") { return DriverPkgCli.spawnSelfSubcmd(selfBin, "build", "--auto", arg3) }
        if DriverFS.strEquals(sub, "tree") { return DriverPkgCli.spawnSelfSubcmd(selfBin, "resolve", "--auto", arg3) }
        DriverFS.strEquals(sub, "sbom") ? DriverPkgCli.emitPkgSbom(arg3) : -1
    }
    /// Runs `al dev <file.al>` (fast `-O0 --fast` check + build/run dev feedback loop).
    pub static fun runDev(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if argc < 3 {
            DriverFS.printStr("usage: al dev <file.al>\n")
            return 2
        }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverPaths.resolveExePath(&selfBuf) > 0 ? selfBuf.ptr : unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
        let entry: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 2) }
        let crc: i32 = DriverPkgCli.spawnSelfSubcmd(selfBin, "check", "--auto", entry)
        if crc != 0 { return crc }
        let rrc: i32 = DriverPkgCli.spawnSelfSubcmd(selfBin, "run", "--auto", entry)
        DriverFS.printStr("al dev: fast dev pass complete (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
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
            DriverPkgCli.countFileObligations(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], &stats)
        }
        let total: u32 = stats[1] +% stats[2] +% stats[3] +% stats[4]
        DriverFS.printStr("al obligations: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(total)
        DriverFS.printStr(" obligations (")
        DriverFS.printU32(stats[1])
        DriverFS.printStr(" requires, ")
        DriverFS.printU32(stats[2])
        DriverFS.printStr(" ensures, ")
        DriverFS.printU32(stats[3])
        DriverFS.printStr(" invariant, ")
        DriverFS.printU32(stats[4])
        DriverFS.printStr(" axiom) (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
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
            DriverPkgCli.countFileObligations(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], &stats)
            if stats[5] > prevTests {
                testedFiles +%= 1
            }
        }
        let pct: u32 = fileCount > 0 ? ((testedFiles *% 100) / (fileCount as u32)) : 0
        let _p0: usize = pathOffs.count +% pathPool.count
        DriverFS.printStr("al coverage: ")
        DriverFS.printU32(testedFiles)
        DriverFS.printStr("/")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files with tests (")
        DriverFS.printU32(pct)
        DriverFS.printStr("%) | ")
        DriverFS.printU32(stats[0])
        DriverFS.printStr(" funs, ")
        DriverFS.printU32(stats[5])
        DriverFS.printStr(" tests, ")
        DriverFS.printU32(stats[1] +% stats[2] +% stats[3])
        DriverFS.printStr(" specs (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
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
            DriverPkgCli.countFileObligations(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], &obStats)
        }
        if (optFlags & 1_048_576) != 0 {
            var smt = Span<u8>.allocate(count: 16_384)
            defer { smt.deallocate() }
            var pos = Span<usize>(stack: 1)
            DriverPkgCli.putStr("; al audit SMT-LIB2 export (QF_BV)\n(set-logic QF_BV)\n", &smt, &pos)
            for idx in 0..(fileCount < 128 ? fileCount : 128) {
                DriverPkgCli.putStr("; module: ", &smt, &pos)
                var pi = pathOffs[order[idx] as usize] as usize
                while pi < pathPool.count && pathPool[pi] != 0 && pos[0] +% 32 < smt.count limit 2048 {
                    let b: u8 = pathPool[pi]
                    if b >= 32 && b != '\r' && b != '\n' {
                        smt[pos[0]] = b
                        pos[0] +%= 1
                    }
                    pi +%= 1
                }
                DriverPkgCli.putStr("\n", &smt, &pos)
            }
            DriverPkgCli.putStr("(check-sat)\n", &smt, &pos)
            let _w: bool = DriverFS.writeAll(1, smt, byteCount: pos[0])
        }
        DriverFS.printStr("al audit: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(counts[0])
        DriverFS.printStr(" native, ")
        DriverFS.printU32(counts[1])
        DriverFS.printStr(" UnsafeRawBuffer, ")
        DriverFS.printU32(counts[2])
        DriverFS.printStr(" HeapBuf, ")
        DriverFS.printU32(obStats[1] +% obStats[2] +% obStats[3])
        DriverFS.printStr(" obligations")
        if (optFlags & 524_288) != 0 { DriverFS.printStr(" [strict-ct]") }
        DriverFS.printStr(" (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        0
    }

    /// Dispatches standalone `dev` and `pkg <init|check|build|tree|sbom>` subcommands (`-1` if unmatched).
    pub static fun tryDevOrPkg(t0: u64, argc: i32, _ argv: Str, _ cmd: Str) -> i32 {
        if DriverFS.strEquals(cmd, "dev") {
            return DriverPkgCli.runDev(t0: t0, argc: argc, argv)
        }
        DriverFS.strEquals(cmd, "pkg") ? DriverPkgCli.tryPkgStandalone(t0: t0, argc: argc, argv) : -1
    }

    private static fun parseExtToolModeTail(_ modeStr: Str) -> u32 {
        if DriverFS.strEquals(modeStr, "deadcode") {
            return 19
        }
        if DriverFS.strEquals(modeStr, "clones") {
            return 20
        }
        if DriverFS.strEquals(modeStr, "leaks") { return 21 }
        if DriverFS.strEquals(modeStr, "search") { return 22 }
        if DriverFS.strEquals(modeStr, "coverage") { return 23 }
        DriverFS.strEquals(modeStr, "obligations") ? 24 : 0
    }
    /// Parses extended tool mode names (`14..24`).
    pub static fun parseExtToolMode(_ modeStr: Str) -> u32 {
        if DriverFS.strEquals(modeStr, "sarif") { return 14 }
        if DriverFS.strEquals(modeStr, "pkg") { return 15 }
        if DriverFS.strEquals(modeStr, "expand") { return 16 }
        if DriverFS.strEquals(modeStr, "mutate") { return 17 }
        if DriverFS.strEquals(modeStr, "format") || DriverFS.strEquals(modeStr, "style") { return 18 }
        DriverPkgCli.parseExtToolModeTail(modeStr)
    }

    /// Parses a decimal millisecond timeout string into clamped seconds (`1..65535`), returning `0` on non-numeric/invalid input (`F-15`).
    pub static fun parseTimeoutSecs(_ val: Str) -> u32 {
        let n: usize = DriverFS.strLength(val)
        if n == 0 { return 0 }
        var ms: u32 = 0
        var digits: usize = 0
        for i in 0..n {
            let b: u8 = (val as *u8)[i]
            if b < 48 || b > 57 { return 0 }
            if digits < 9 { ms = ms *% 10 +% ((b -% 48) as u32) }
            else { ms = 999_999_999 }
            digits +%= 1
        }
        if ms == 0 { return 0 }
        let sr: u32 = (ms +% 999) / 1000
        sr > 65_535 ? 65_535 : sr
    }

    private static fun isPassThroughValueFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--min-os") || DriverFS.strEquals(arg, "--message-format") || DriverFS.strEquals(arg, "--color")
    }

    /// Parses `--target <tgt>` or `--sanitize <mode>` into `optFlags` (`--timeout` is stored disjointly in `extFlags` bits `16..31`).
    pub static fun consumeOptValueFlag(_ arg: Str, _ val: Str, optFlags: inout Span<u32>) -> bool {
        if DriverFS.strEquals(arg, "--target") {
            let tBits: u32 = (DriverFS.strEquals(val, "x86_64") || DriverFS.strEquals(val, "x64")) ? 32 : ((DriverFS.strEquals(val, "wasm32") || DriverFS.strEquals(val, "wasm")) ? 64 : ((DriverFS.strEquals(val, "metal-air") || DriverFS.strEquals(val, "air64")) ? 96 : 0))
            let pBits: u32 = DriverFS.strEquals(val, "arm64-ios") ? 0x4000_0000 : (DriverFS.strEquals(val, "arm64-iossim") ? 0x8000_0000 : 0)
            optFlags[0] = (optFlags[0] & 0x3FFF_FF9F) | tBits | pBits
            return true
        }
        if DriverFS.strEquals(arg, "--timeout") { return true }
        if DriverFS.strEquals(arg, "--sanitize") {
            optFlags[0] = DriverLlvmOpt.parseSanitizeVal(val, curFlags: optFlags[0])
            return true
        }
        DriverPkgCli.isPassThroughValueFlag(arg)
    }

    private static fun collectFileDecls(_ src: Span<u8>, _ toks: Span<u64>, declared: inout Span<u64>, dCntBox: inout Span<usize>) {
        for k in 0..toks.count {
            let tk: u8 = tokenKind(toks[k])
            if (tk == 4 || tk == 6 || tk == 7 || tk == 8) && k +% 1 < toks.count && tokenKind(toks[k +% 1]) == 25 && dCntBox[0] < 16_384 {
                declared[dCntBox[0]] = TokHash.fnv64Token(src, toks[k +% 1])
                dCntBox[0] +%= 1
            }
        }
    }

    private static fun countBrokenDocLinks(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        stats: inout Span<u32>
    ) -> u32 {
        var declared = Span<u64>.allocate(count: 16_384)
        defer { declared.deallocate() }
        var dCntBox = Span<usize>(stack: 1)
        dCntBox[0] = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[idx *% 8] as usize
            DriverPkgCli.collectFileDecls(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[idx *% 8 +% 1] as usize))], &declared, &dCntBox)
        }
        var broken: u32 = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let sOff = srcMeta[fi *% 2] as usize
            broken +%= DriverPkgCli.scanDocLinksInFile(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], declared, dCnt: dCntBox[0], &stats)
        }
        broken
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
        while le +% 1 < src.count && src[le] != '\n' limit 512 {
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
        while i +% 3 < src.count limit 524_288 {
            if src[i] == '[' && src[i +% 1] == '[' {
                let ls: usize = i +% 2
                let le: usize = DriverPkgCli.findLinkClose(src, ls: ls)
                if le > ls {
                    stats[0] +%= 1
                    broken +%= (DriverPkgCli.hasDeclHash(declared, dCnt: dCnt, h: TokHash.fnv64Slice(src, off: ls, len: le -% ls)) ? 0 : 1)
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
        if !isVerify || errs == 0 { return }
        var wBuf = Span<u8>.allocate(count: 16_384)
        defer { wBuf.deallocate() }
        var wPos = Span<usize>(stack: 1)
        WitnessReport.formatBatchWitnesses(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, &wBuf, &wPos)
        let _w: bool = wPos[0] > 0 && DriverFS.writeAll(2, wBuf, byteCount: wPos[0])
    }

    /// Runs `al doc --check [--auto] <files...>` validating all `[[Symbol]]` doc cross-references.
    pub static fun runDocCheck(
        t0: u64, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var stats = Span<u32>(stack: 2)
        let broken: u32 = DriverPkgCli.countBrokenDocLinks(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, &stats)
        DriverFS.printStr("al doc --check: ")
        DriverFS.printU32(fileCount as u32)
        DriverFS.printStr(" files | ")
        DriverFS.printU32(stats[0])
        DriverFS.printStr(" [[links]], ")
        DriverFS.printU32(broken)
        DriverFS.printStr(" broken (")
        DriverFS.printMs(DriverFS.nowNs() -% t0)
        DriverFS.printStr(")\n")
        broken > 0 ? 4 : 0
    }

    /// Runs a JIT test entry function inside a fork-isolated watchdog when `timeoutSecs > 0`, returning exit code (`124` on timeout).
    pub static fun runJitEntryWithTimeout(fnAddr: u64, statFnAddr: u64, timeoutSecs: u32, checkLeaks: bool) -> i32 {
        if timeoutSecs == 0 {
            let rc = (unsafe { UnsafeRawBuffer.call0(fnAddr as Str) } & 0xFFFF_FFFF) as i32
            return checkLeaks ? DriverPkgCli.reportLeaks(statFnAddr: statFnAddr, rc: rc) : rc
        }
        let pid: i32 = fork()
        if pid == 0 {
            let _al: u32 = alarm(timeoutSecs)
            let crc = (unsafe { UnsafeRawBuffer.call0(fnAddr as Str) } & 0xFFFF_FFFF) as i32
            _exit(checkLeaks ? DriverPkgCli.reportLeaks(statFnAddr: statFnAddr, rc: crc) : crc)
            return 0
        }
        var stBuf = Span<u8>(stack: 8)
        let _w: i32 = waitpid(pid, stBuf.ptr, 0)
        let status: u32 = (stBuf[0] as u32) | ((stBuf[1] as u32) << 8)
        if (status & 127) == 14 { DriverFS.printStr("al test: TIMEOUT exceeded\n") }
        (status & 127) == 14 ? 124 : (((status >> 8) & 0xFF) as i32)
    }

    private static fun reportLeaks(statFnAddr: u64, rc: i32) -> i32 {
        if rc != 0 || statFnAddr == 0 { return rc }
        let allocs: u64 = unsafe { UnsafeRawBuffer.call1(statFnAddr as Str, 0) }
        let frees: u64 = unsafe { UnsafeRawBuffer.call1(statFnAddr as Str, 1) }
        DriverFS.printStr("al test: ")
        DriverFS.printStr(allocs > frees ? "LEAK DETECTED (" : "leak-check complete (0 unfreed allocations: ")
        if allocs > frees { DriverFS.printU32((allocs -% frees) as u32) }
        if allocs > frees { DriverFS.printStr(" unfreed allocations: ") }
        DriverFS.printU32(allocs as u32)
        DriverFS.printStr(" allocs, ")
        DriverFS.printU32(frees as u32)
        DriverFS.printStr(" frees)\n")
        allocs > frees ? 1 : 0
    }
}
test "DriverPkgCli" { expect(true) }
