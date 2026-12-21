// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// 100% Pure-`al` Self-Hosted Compiler Executable (`al_pure`) (SH22–SH26).
/// ZERO Swift, ZERO C, ZERO `.ll` text, ZERO `clang`!
/// Modes: resolve|lint|check|verify|audit|doc|test|jit|run|build|build-obj|emit-llvm|emit-c|bench
mod bootstrap.driver.al_pure_cli

use bootstrap.checker.check
use bootstrap.driver.al1_driver
use bootstrap.driver.al_pure_fs
use bootstrap.driver.al_pure_lint_dir
use bootstrap.driver.al_pure_llvm
use bootstrap.driver.al_pure_par
use bootstrap.lint.linter
use bootstrap.semir.pipeline

/// Pure-`al` CLI orchestrator driving the 35-module self-hosted compiler without any C shim.
pub struct PureCli {
    private static fun emitOptNotes(_ optFlags: u32) {
        if (optFlags & 512) == 0 {
            return
        }
        if (optFlags & 256) != 0 {
            PureFS.printStr("opt-note: --whole-program single-thread atomic demotion enabled (Atomic/Atomic32 lowered to non-atomic scalar IR)\n")
        }
        if (optFlags & 1024) != 0 {
            PureFS.printStr("opt-note: --split-secrets-dmp enabled (Apple Silicon DMP pointer-masking barrier active)\n")
        }
    }

    private static fun useParallelShards(modeCode: u32, fileCount: usize, optFlags: u32) -> bool {
        modeCode == 7 && fileCount >= 16 && (optFlags & 8) == 0 && (optFlags & 256) == 0
    }

    private static fun isOptLevelFlag(_ arg: Str) -> bool {
        PureFS.strEquals(arg, "-O0") || PureFS.strEquals(arg, "-O1")
            || PureFS.strEquals(arg, "-O2") || PureFS.strEquals(arg, "-O3")
    }

    private static fun isFeatureFlag(_ arg: Str) -> bool {
        PureFS.strEquals(arg, "--whole-program") || PureFS.strEquals(arg, "--opt-notes")
            || PureFS.strEquals(arg, "--split-secrets-dmp") || PureFS.strEquals(arg, "--certify-rup")
    }

    private static fun isFlag(_ arg: Str) -> bool {
        PureFS.strEquals(arg, "--auto") || PureFS.strEquals(arg, "--single-thread")
            || PureFS.strEquals(arg, "--allow-legacy-naming")
            || PureCli.isOptLevelFlag(arg) || PureCli.isFeatureFlag(arg)
    }

    private static fun loadExplicitFiles(
        argc: i32, _ argv: Str, firstArg: usize,
        pathPool: inout Span<u8>, pathOffs: inout Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, order: inout Span<u32>
    ) -> usize {
        var count: usize = 0
        var pOff: usize = 0
        var sOff: usize = 0
        var i: usize = firstArg
        let nArgs: usize = argc as usize
        for i < nArgs limit 128 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(arg, "-o") || PureFS.strEquals(arg, "--cache") || PureFS.strEquals(arg, "--target") {
                i = i +% 2
                continue
            }
            if PureCli.isFlag(arg) {
                i = i +% 1
                continue
            }
            if count < pathOffs.count {
                pathOffs[count] = pOff as u32
                pOff = PureFS.copyStr(arg, &pathPool, at: pOff)
                let slen: usize = PureFS.readFileInto(arg, &srcPool, at: sOff)
                if slen == 0xFFFF_FFFF {
                    PureFS.printStr("al-pure: cannot read: ")
                    PureFS.printStr(arg)
                    PureFS.printStr("\n")
                    return 0
                }
                srcMeta[count *% 2] = sOff as u32
                srcMeta[count *% 2 +% 1] = slen as u32
                order[count] = count as u32
                sOff = sOff +% slen
                count = count +% 1
            }
            i = i +% 1
        }
        count
    }

    private static fun parseAllFiles(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        tokPool: inout Span<u64>, astPool: inout Span<u32>, extPool: inout Span<u32>,
        fileMeta: inout Span<u32>, syms: inout Span<u64>, symSt: inout Span<u32>
    ) -> bool {
        var scratch: Span<u8> = Span<u8>.allocate(count: 32)
        var st: Span<u32> = Span<u32>(stack: 8)
        var tUsed: usize = 0
        var aUsed: usize = 0
        var eUsed: usize = 0
        symSt[0] = 0
        symSt[1] = 0
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tCap: usize = (sLen / 2) +% 1024
            let aCap: usize = tCap *% 4
            let eCap: usize = tCap *% 2
            let mBase: usize = idx *% 8
            fileMeta[mBase] = tUsed as u32
            fileMeta[mBase +% 1] = tCap as u32
            fileMeta[mBase +% 2] = aUsed as u32
            fileMeta[mBase +% 3] = aCap as u32
            fileMeta[mBase +% 4] = eUsed as u32
            fileMeta[mBase +% 5] = eCap as u32
            var tokS: Span<u64> = tokPool[tUsed..(tUsed +% tCap)]
            var astS: Span<u32> = astPool[aUsed..(aUsed +% aCap)]
            var extS: Span<u32> = extPool[eUsed..(eUsed +% eCap)]
            fileMeta[mBase +% 6] = Al1Driver.parseOnly(srcPool[sOff..(sOff +% sLen)], fileIdentifier: idx as u32, &tokS, &scratch, &astS, &extS, &st, &syms, &symSt)
            fileMeta[mBase +% 7] = st[0]
            if st[3] != 0 {
                PureFS.printStr("al-pure: parse error in file #")
                PureFS.printU32(idx as u32)
                PureFS.printStr("\n")
                scratch.deallocate()
                return false
            }
            tUsed = tUsed +% tCap
            aUsed = aUsed +% aCap
            eUsed = eUsed +% eCap
        }
        scratch.deallocate()
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize
            let _sc: u32 = SemaTable.indexModule(
                srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))],
                astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))],
                moduleRoot: fileMeta[mBase +% 6], fileIdentifier: idx as u32, &syms, &symSt
            )
        }
        let sc: u32 = symSt[0]
        for pass in 0..3 {
            for idx in 0..fileCount {
                let fi: usize = order[idx] as usize
                let mBase: usize = idx *% 8
                let sOff: usize = srcMeta[fi *% 2] as usize
                let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
                let tO: usize = fileMeta[mBase] as usize
                let aO: usize = fileMeta[mBase +% 2] as usize
                let eO: usize = fileMeta[mBase +% 4] as usize
                SemaTable.refreshStructLayouts(
                    srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))],
                    astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))],
                    moduleRoot: fileMeta[mBase +% 6], symCount: sc, markCycles: pass == 2, &syms
                )
            }
        }
        true
    }

    private static fun runLint(
        t0: u64, optFlags: u32, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var totalViol: u32 = 0
        let ruleMask: u64 = (optFlags & 16) != 0 ? 31 : 63
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let tN: usize = fileMeta[mBase +% 7] as usize
            let mask: u64 = PureLintDir.lintModuleHonoringDirectives(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tN)], maxFileLines: 350, maxFnLines: 80, maxComplexity: 12, checkTotal: false) & ruleMask
            if mask != 0 {
                totalViol = totalViol +% 1
                let pOff: usize = pathOffs[fi] as usize
                let ps: Span<u8> = pathPool[pOff..pathPool.count]
                PureFS.printStr("al-pure-lint: violation mask=")
                PureFS.printU32(mask as u32)
                PureFS.printStr(" in ")
                PureFS.printStr(ps.ptr)
                PureFS.printStr("\n")
            }
        }
        PureFS.printStr("al-pure-lint: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        PureFS.printU32(totalViol)
        PureFS.printStr(" violations (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        totalViol == 0 ? 0 : 4
    }

    private static fun runAuditOrDoc(
        t0: u64, isDoc: bool, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var counts: Span<u32> = Span<u32>(stack: 4)
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let tC: usize = fileMeta[mBase +% 1] as usize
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

    /// Checks every file (ownership, calls, constants, effects) before code generation; prints and returns the error
    /// count, so `build` / `run` / `test` / `emit-*` never lower a program `check` rejects.
    private static fun isCodegenMode(_ modeCode: u32) -> bool { modeCode >= 4 && modeCode <= 9 }

    private static fun checkErrorCount(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>,
        _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>, symCnt: u32
    ) -> u32 {
        var rep: Span<u32> = Span<u32>(stack: 8)
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize
            rep[7] = idx as u32
            let _c: u32 = al1_check_module(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% fileMeta[mBase +% 1] as usize)], astPool[aO..(aO +% fileMeta[mBase +% 3] as usize)], extPool[eO..(eO +% fileMeta[mBase +% 5] as usize)], syms, symCnt, fileMeta[mBase +% 6], &rep)
        }
        if rep[2] != 0 {
            PureFS.printStr("al-pure-check: ")
            PureFS.printU32(rep[2])
            PureFS.printStr(" errors; nothing was compiled\n")
        }
        rep[2]
    }

    private static fun runCheckOrVerify(
        t0: u64, isVerify: bool, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        _ syms: Span<u64>, symCnt: u32
    ) -> i32 {
        var rep: Span<u32> = Span<u32>(stack: 8)
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let tC: usize = fileMeta[mBase +% 1] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize
            let aC: usize = fileMeta[mBase +% 3] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize
            let eC: usize = fileMeta[mBase +% 5] as usize
            if rep.count >= 8 {
                rep[7] = idx as u32
            }
            if isVerify {
                let _v: u32 = al1_verify_module(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], &rep)
            }
            else {
                let _c: u32 = al1_check_module(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], &rep)
            }
        }
        PureFS.printStr(isVerify ? "al-pure-verify: " : "al-pure-check: ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files | ")
        PureFS.printU32(rep[0])
        PureFS.printStr(" funs, ")
        PureFS.printU32(rep[1])
        PureFS.printStr(" calls, ")
        PureFS.printU32(rep[4])
        PureFS.printStr(" range-checks")
        if isVerify {
            PureFS.printStr(", ")
            PureFS.printU32(rep[3])
            PureFS.printStr(" RUP-certified proofs")
        }
        PureFS.printStr(", ")
        PureFS.printU32(rep[2])
        PureFS.printStr(" errors (")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        rep[2] == 0 ? 0 : 4
    }

    private static fun printBuildBanner(modeCode: u32, fileCount: usize, _ outPath: Str, optLevel: u32, _ cacheStats: Span<u32>, t0: u64) {
        if modeCode != 6 && modeCode != 7 {
            return
        }
        PureFS.printStr(modeCode == 6 ? "al-pure-build-obj (ZERO Swift/C/text/clang): " : "al-pure-build (ZERO Swift/C/text/clang, parallel LLVMBuild* + ld_prime): ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files -> ")
        PureFS.printStr(outPath)
        PureFS.printStr(" (-O")
        PureFS.printU32(optLevel)
        if cacheStats[1] > 0 {
            PureFS.printStr(", cached ")
            PureFS.printU32(cacheStats[0])
            PureFS.printStr("/")
            PureFS.printU32(cacheStats[1])
            PureFS.printStr(" shards")
        }
        PureFS.printStr(", ")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
    }

    private static fun totalSourceBytes(fileCount: usize, _ order: Span<u32>, _ srcMeta: Span<u32>) -> usize {
        var total: usize = 0
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            total = total +% (srcMeta[fi *% 2 +% 1] as usize)
        }
        total
    }

    private static fun cappedPoolSize(need: usize, lo: usize, hi: usize) -> usize {
        need < lo ? lo : (need > hi ? hi : need)
    }

    private static fun runZeroTextBackend(
        t0: u64, modeCode: u32, optFlags: u32, outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>,
        _ extPool: Span<u32>, _ fileMeta: Span<u32>
    ) -> i32 {
        let srcBytes: usize = PureCli.totalSourceBytes(fileCount: fileCount, order, srcMeta)
        let binCap: usize = PureCli.cappedPoolSize(need: srcBytes *% 3 +% 65_536, lo: 131_072, hi: 4_194_304)
        var binPool: Span<u64> = Span<u64>.allocate(count: binCap)
        var binMeta: Span<u32> = Span<u32>(stack: 1024)
        var bcur: Span<u32> = Span<u32>(stack: 32)
        bcur[7] = modeCode == 8 ? 1 : 0
        bcur[10] = (((optFlags & 96) >> 5) & 3) | ((optFlags & 7) == 0 ? 256 : 0)
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer((fileMeta[4100] as u64) | ((fileMeta[4101] as u64) << 32)) }, 40_960) }
        let cacheDir: Str = unsafe { UnsafeRawBuffer.u64ToPointer((fileMeta[4098] as u64) | ((fileMeta[4099] as u64) << 32)) }
        let symCnt: u32 = fileMeta[4103]
        var bUsed: usize = 0
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let tC: usize = fileMeta[mBase +% 1] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize
            let aC: usize = fileMeta[mBase +% 3] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize
            let eC: usize = fileMeta[mBase +% 5] as usize
            bcur[0] = 0
            bcur[7] = (modeCode == 8 && idx +% 1 == fileCount) ? 1 : 0
            bcur[11] = idx as u32
            var bSlice: Span<u64> = binPool[bUsed..binPool.count]
            let wCnt: usize = al1_emit_llvm_bin(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], &bSlice, &bcur)
            binMeta[idx *% 2] = bUsed as u32
            binMeta[idx *% 2 +% 1] = wCnt as u32
            bUsed = bUsed +% wCnt
        }
        if bcur[8] != 0 {
            PureFS.printStr("al-pure-emit: unsupported construct rejected (non-constant stack Span or >32 struct fields)\n")
            binPool.deallocate()
            return 22
        }
        let optLevel: u32 = optFlags & 7
        let targetBits: u32 = optFlags & 96
        let demoteBits: u32 = optFlags & 256
        let dmpBits: u32 = optFlags & 1024
        PureCli.emitOptNotes(optFlags)
        var cacheStats: Span<u32> = Span<u32>(stack: 4)
        cacheStats[2] = bcur[3]
        var rc: i32 = 0
        if PureCli.useParallelShards(modeCode: modeCode, fileCount: fileCount, optFlags: optFlags) {
            rc = PurePar.buildParallel(optLevel: optLevel, outPath, cacheDir, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, &cacheStats)
        } else {
            rc = PureLlvm.executeMonolithic(kind: PureCli.kindForMode(modeCode), optLevel: optLevel | targetBits | demoteBits | dmpBits, outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: bcur[3])
        }
        if rc == 0 {
            PureCli.printBuildBanner(modeCode: modeCode, fileCount: fileCount, outPath, optLevel: optLevel, cacheStats, t0: t0)
        }
        binPool.deallocate()
        rc
    }

    private static fun runBench(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>
    ) -> i32 {
        var binPool: Span<u64> = Span<u64>.allocate(count: 4_194_304)
        var bcur: Span<u32> = Span<u32>(stack: 32)
        let symCnt: u32 = fileMeta[4103]
        var totalBytes: u64 = 0
        for idx in 0..fileCount {
            totalBytes = totalBytes +% (srcMeta[(order[idx] as usize) *% 2 +% 1] as u64)
        }
        let t0: u64 = PureFS.nowNs()
        var wordsSink: u64 = 0
        for _iter in 0..100 {
            var bUsed: usize = 0
            for idx in 0..fileCount {
                let fi: usize = order[idx] as usize
                let mBase: usize = idx *% 8
                let sOff: usize = srcMeta[fi *% 2] as usize
                let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
                let tO: usize = fileMeta[mBase] as usize
                let tC: usize = fileMeta[mBase +% 1] as usize
                let aO: usize = fileMeta[mBase +% 2] as usize
                let aC: usize = fileMeta[mBase +% 3] as usize
                let eO: usize = fileMeta[mBase +% 4] as usize
                let eC: usize = fileMeta[mBase +% 5] as usize
                bcur[0] = 0
                var bSlice: Span<u64> = binPool[bUsed..binPool.count]
                bUsed = bUsed +% al1_emit_llvm_bin(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], &bSlice, &bcur)
            }
            wordsSink = wordsSink +% (bUsed as u64)
        }
        let dtNs: u64 = PureFS.nowNs() -% t0
        PureFS.printStr("al-pure-bench (100x zero-text bin-IR): ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files (")
        PureFS.printU32(totalBytes as u32)
        PureFS.printStr(" B) | ")
        PureFS.printMs(dtNs / 100)
        PureFS.printStr("/pass [sink=")
        PureFS.printU32(wordsSink as u32)
        PureFS.printStr("]\n")
        binPool.deallocate()
        0
    }

    private static fun recordOverloadAliasesInMap(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>,
        ownerTok: u32, fnNode: u32, start: u32, len: u32, fnMap: inout Span<u64>
    ) {
        let mOff: usize = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 1 >= ext.count {
            return
        }
        let pOff: usize = ext[mOff] as usize
        let pCnt: u32 = ext[mOff +% 1]
        let pref: u64 = SemaTable.ownerPrefixHash(src, toks, ownerToken: ownerTok)
        let fnTok: u32 = AstArena.nodeToken(ast, fnNode)
        var k: u32 = 1
        for k <= 4 limit 4 {
            if k < pCnt {
                let subP: u32 = pCnt -% k
                let subLblH: u32 = SemaTable.paramLabelsHash16(src, toks, ast, ext, pOffset: pOff, pCount: subP as usize)
                let ah: u64 = SemaTable.overloadQualHash(src, toks, ownerPrefix: pref, nameToken: fnTok, pCount: subP, allLblHash: subLblH)
                let aKey: u64 = (ah & 0xFFFF_FFFF_FFFF) | 0x0001_0000_0000_0000
                PureCli.putFnMapEntry(key: aKey, start: start, len: len, &fnMap)
            }
            k = k +% 1
        }
    }

    private static fun putFnMapEntry(key: u64, start: u32, len: u32, fnMap: inout Span<u64>) {
        var probe: usize = (key as usize) & 4095
        for _ in 0..4096 {
            let slot: usize = probe *% 2
            if fnMap[slot] == 0 || fnMap[slot] == key {
                fnMap[slot] = key
                fnMap[slot +% 1] = ((start as u64) << 16) | ((len & 0xFFFF) as u64)
                return
            }
            probe = (probe +% 1) & 4095
        }
    }

    private static fun recordMethodName(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>,
        _ syms: Span<u64>, symCnt: u32, ownerTok: u32, fnNode: u32,
        fnMap: inout Span<u64>, fnBuf: inout Span<u8>, fnCur: inout Span<u32>
    ) {
        let fnTok: u32 = AstArena.nodeToken(ast, fnNode)
        let mOff: usize = AstArena.nodeA(ast, fnNode) as usize
        let pOff: usize = mOff +% 1 < ext.count ? (ext[mOff] as usize) : 0
        let pCnt: usize = mOff +% 1 < ext.count ? (ext[mOff +% 1] as usize) : 0
        let ovTag: u32 = SemaTable.methodOverloadTagForDecl(src, toks, ast, ext, syms, symCount: symCnt, ownerToken: ownerTok, functionNode: fnNode, pOffset: pOff, pCount: pCnt)
        let start: u32 = fnCur[0]
        C11Buf.putToken(src, toks, ownerTok, &fnBuf, &fnCur)
        C11Buf.putW(&fnBuf, &fnCur, 0x5F5F, len: 2)
        C11Buf.putToken(src, toks, fnTok, &fnBuf, &fnCur)
        if ovTag != 0 {
            C11Buf.putW(&fnBuf, &fnCur, 0x766F5F, len: 3)
            for i in 0..3 {
                let nib: u32 = (ovTag >> ((8 -% (i *% 4)) as u32)) & 0xF
                C11Buf.putB(&fnBuf, &fnCur, (nib < 10 ? (48 +% nib) : (87 +% nib)) as u8)
            }
        }
        let len: u32 = fnCur[0] -% start
        let rawH: u64 = ovTag != 0
        ? SemaTable.overloadQualHash(
            src, toks, ownerPrefix: SemaTable.ownerPrefixHash(src, toks, ownerToken: ownerTok),
            nameToken: fnTok, pCount: pCnt as u32,
            allLblHash: SemaTable.paramLabelsHash16(src, toks, ast, ext, pOffset: pOff, pCount: pCnt)
        )
        : SemaTable.qualHash(src, toks, ownerToken: ownerTok, nameToken: fnTok)
        let key: u64 = (rawH & 0xFFFF_FFFF_FFFF) | 0x0001_0000_0000_0000
        PureCli.putFnMapEntry(key: key, start: start, len: len, &fnMap)
        if ovTag != 0 {
            PureCli.recordOverloadAliasesInMap(
                src, toks, ast, ext, ownerTok: ownerTok, fnNode: fnNode, start: start, len: len, &fnMap
            )
        }
    }

    private static fun indexOneFileMethodNames(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>,
        _ syms: Span<u64>, symCnt: u32, modRoot: u32,
        fnMap: inout Span<u64>, fnBuf: inout Span<u8>, fnCur: inout Span<u32>
    ) {
        let dOff: usize = AstArena.nodeA(ast, modRoot) as usize
        let dCnt: usize = AstArena.nodeB(ast, modRoot) as usize
        for di in 0..dCnt {
            if dOff +% di >= ext.count {
                break
            }
            let d: u32 = ext[dOff +% di]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
                let oTok: u32 = AstArena.nodeToken(ast, d)
                let mOff: usize = AstArena.nodeA(ast, d) as usize
                let mCnt: usize = AstArena.nodeB(ast, d) as usize
                for mi in 0..mCnt {
                    if mOff +% mi < ext.count && AstArena.nodeKind(ast, ext[mOff +% mi]) == AstKind.funDeclaration() {
                        PureCli.recordMethodName(src, toks, ast, ext, syms, symCnt: symCnt, ownerTok: oTok, fnNode: ext[mOff +% mi], &fnMap, &fnBuf, &fnCur)
                    }
                }
            }
        }
    }

    private static fun indexTextMethodNames(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        _ syms: Span<u64>, fnMap: inout Span<u64>, fnBuf: inout Span<u8>, fnCur: inout Span<u32>
    ) {
        let symCnt: u32 = fileMeta[4103]
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize
            PureCli.indexOneFileMethodNames(
                srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))],
                astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))],
                syms, symCnt: symCnt, modRoot: fileMeta[mBase +% 6], &fnMap, &fnBuf, &fnCur
            )
        }
    }

    private static fun setupTextFnMap(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        _ syms: Span<u64>, fnMap: inout Span<u64>, fnBuf: inout Span<u8>, bcur: inout Span<u32>
    ) {
        var fnCur: Span<u32> = Span<u32>(stack: 2)
        PureCli.indexTextMethodNames(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, &fnMap, &fnBuf, &fnCur)
        let mAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(fnMap.ptr) }
        let bAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(fnBuf.ptr) }
        bcur[12] = (mAddr & 0xFFFF_FFFF) as u32
        bcur[13] = (mAddr >> 32) as u32
        bcur[14] = (bAddr & 0xFFFF_FFFF) as u32
        bcur[15] = (bAddr >> 32) as u32
    }

    private static fun finishEmitText(
        t0: u64, isC11: bool, outPath: Str, fileCount: usize,
        _ pout: Span<u8>, _ pcur: Span<u32>, _ bout: Span<u8>, _ bcur: Span<u32>
    ) -> i32 {
        if !isC11 && bcur[8] != 0 {
            PureFS.printStr("al-pure-emit: unsupported construct rejected (non-constant stack Span or >32 struct fields)\n")
            return 22
        }
        let ok: bool = isC11 ? PureFS.writeFilePair(outPath, pout, countA: pcur[0] as usize, bout, countB: bcur[0] as usize) : PureFS.writeFile(outPath, bout, byteCount: bcur[0] as usize)
        PureFS.printStr("al-pure: compiled ")
        PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files -> ")
        PureFS.printStr(outPath)
        PureFS.printStr(" (")
        PureFS.printU32(isC11 ? (pcur[0] +% bcur[0]) : bcur[0])
        PureFS.printStr(isC11 ? " B C11, " : " B LLVM-IR, ")
        PureFS.printMs(PureFS.nowNs() -% t0)
        PureFS.printStr(")\n")
        ok ? 0 : 4
    }

    private static fun runEmitText(
        t0: u64, isC11: bool, outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>,
        _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>
    ) -> i32 {
        var pout: Span<u8> = Span<u8>.allocate(count: isC11 ? 2_097_152 : 16)
        var bout: Span<u8> = Span<u8>.allocate(count: 16_777_216)
        var fnMap: Span<u64> = Span<u64>.allocate(count: isC11 ? 8 : 8192)
        var fnBuf: Span<u8> = Span<u8>.allocate(count: isC11 ? 8 : 65_536)
        var pcur: Span<u32> = Span<u32>(stack: 32)
        var bcur: Span<u32> = Span<u32>(stack: 32)
        let optFlags: u32 = fileMeta[4104]
        let symCnt: u32 = fileMeta[4103]
        bcur[10] = (((optFlags & 96) >> 5) & 3) | ((optFlags & 7) == 0 ? 256 : 0) | ((optFlags & 256) != 0 ? 512 : 0) | ((optFlags & 1024) != 0 ? 1024 : 0)
        PureCli.emitOptNotes(optFlags)
        if !isC11 {
            PureCli.setupTextFnMap(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, &fnMap, &fnBuf, &bcur)
        }
        if isC11 {
            al_emit_c11_prelude(&pout, &pcur)
        }
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let tC: usize = fileMeta[mBase +% 1] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize
            let aC: usize = fileMeta[mBase +% 3] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize
            let eC: usize = fileMeta[mBase +% 5] as usize
            if isC11 {
                al1_emit_both(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], fileMeta[mBase +% 6], &pout, &pcur, &bout, &bcur)
            }
            else {
                bcur[11] = idx as u32
                let _em: usize = al1_emit_llvm(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], &bout, &bcur)
            }
        }
        let rc: i32 = PureCli.finishEmitText(t0: t0, isC11: isC11, outPath: outPath, fileCount: fileCount, pout, pcur, bout, bcur)
        fnMap.deallocate()
        fnBuf.deallocate()
        pout.deallocate()
        bout.deallocate()
        rc
    }

    private static fun runPipeline(
        t0: u64, modeCode: u32, optFlags: u32, outPath: Str, cacheDir: Str, fileCount: usize, _ order: Span<u32>,
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>
    ) -> i32 {
        let srcBytes: usize = PureCli.totalSourceBytes(fileCount: fileCount, order, srcMeta)
        let tokCap: usize = PureCli.cappedPoolSize(need: (srcBytes / 2) +% (fileCount *% 1024) +% 8192, lo: 16_384, hi: 2_097_152)
        let astCap: usize = PureCli.cappedPoolSize(need: tokCap *% 4, lo: 65_536, hi: 8_388_608)
        let extCap: usize = PureCli.cappedPoolSize(need: tokCap *% 2, lo: 32_768, hi: 4_194_304)
        var tokPool: Span<u64> = Span<u64>.allocate(count: tokCap)
        var astPool: Span<u32> = Span<u32>.allocate(count: astCap)
        var extPool: Span<u32> = Span<u32>.allocate(count: extCap)
        var fileMeta: Span<u32> = Span<u32>.allocate(count: 4128)
        var syms: Span<u64> = Span<u64>.allocate(count: 40_960)
        var symSt: Span<u32> = Span<u32>(stack: 4)
        let ok: bool = PureCli.parseAllFiles(fileCount: fileCount, order, srcPool, srcMeta, &tokPool, &astPool, &extPool, &fileMeta, &syms, &symSt)
        let cAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(cacheDir) }
        let symsAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(syms.ptr) }
        fileMeta[4098] = (cAddr & 0xFFFF_FFFF) as u32
        fileMeta[4099] = (cAddr >> 32) as u32
        fileMeta[4100] = (symsAddr & 0xFFFF_FFFF) as u32
        fileMeta[4101] = (symsAddr >> 32) as u32
        fileMeta[4103] = symSt[0]
        fileMeta[4104] = optFlags
        var rc: i32 = 3
        if ok {
            if modeCode == 10 {
                rc = PureCli.runLint(t0: t0, optFlags: optFlags, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta)
            }
            else if modeCode == 2 || modeCode == 3 {
                rc = PureCli.runCheckOrVerify(t0: t0, isVerify: modeCode == 3, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, symCnt: symSt[0])
            }
            else if PureCli.isCodegenMode(modeCode) && PureCli.checkErrorCount(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, symCnt: symSt[0]) != 0 {
                rc = 4
            }
            else if modeCode == 4 || modeCode == 5 {
                rc = PureCli.runEmitText(t0: t0, isC11: modeCode == 5, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms)
            }
            else if modeCode == 11 {
                rc = PureCli.runBench(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms)
            }
            else if modeCode == 12 || modeCode == 13 {
                rc = PureCli.runAuditOrDoc(t0: t0, isDoc: modeCode == 13, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
            }
            else {
                rc = PureCli.runZeroTextBackend(t0: t0, modeCode: modeCode, optFlags: optFlags, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta)
            }
        }
        tokPool.deallocate()
        astPool.deallocate()
        extPool.deallocate()
        fileMeta.deallocate()
        syms.deallocate()
        rc
    }

    private static fun parseExecMode(_ modeStr: Str) -> u32 {
        if PureFS.strEquals(modeStr, "build-obj") {
            return 6
        }
        if PureFS.strEquals(modeStr, "build") {
            return 7
        }
        if PureFS.strEquals(modeStr, "test") || PureFS.strEquals(modeStr, "jit") {
            return 8
        }
        if PureFS.strEquals(modeStr, "run") {
            return 9
        }
        if PureFS.strEquals(modeStr, "lint") {
            return 10
        }
        if PureFS.strEquals(modeStr, "bench") {
            return 11
        }
        if PureFS.strEquals(modeStr, "audit") {
            return 12
        }
        PureFS.strEquals(modeStr, "doc") ? 13 : 0
    }
    private static fun parseMode(_ modeStr: Str) -> u32 {
        if PureFS.strEquals(modeStr, "resolve") {
            return 1
        }
        if PureFS.strEquals(modeStr, "check") {
            return 2
        }
        if PureFS.strEquals(modeStr, "verify") {
            return 3
        }
        if PureFS.strEquals(modeStr, "emit-llvm") {
            return 4
        }
        if PureFS.strEquals(modeStr, "emit-c") {
            return 5
        }
        PureCli.parseExecMode(modeStr)
    }
    private static fun parseFeatureFlag(_ arg: Str, curFlags: u32) -> u32 {
        if PureFS.strEquals(arg, "--single-thread") {
            return curFlags | 8
        }
        if PureFS.strEquals(arg, "--allow-legacy-naming") {
            return curFlags | 16
        }
        if PureFS.strEquals(arg, "--certify-rup") {
            return curFlags | 128
        }
        if PureFS.strEquals(arg, "--whole-program") {
            return curFlags | 256
        }
        if PureFS.strEquals(arg, "--opt-notes") {
            return curFlags | 512
        }
        if PureFS.strEquals(arg, "--split-secrets-dmp") {
            return curFlags | 1024
        }
        curFlags
    }

    private static fun parseOptFlag(_ arg: Str, curFlags: u32) -> u32 {
        if PureFS.strEquals(arg, "-O0") {
            return (curFlags & 0xFFFF_FFF8) | 0
        }
        if PureFS.strEquals(arg, "-O1") {
            return (curFlags & 0xFFFF_FFF8) | 1
        }
        if PureFS.strEquals(arg, "-O2") {
            return (curFlags & 0xFFFF_FFF8) | 2
        }
        if PureFS.strEquals(arg, "-O3") {
            return (curFlags & 0xFFFF_FFF8) | 3
        }
        PureCli.parseFeatureFlag(arg, curFlags: curFlags)
    }
    private static fun parseTargetFlag(_ val: Str, curFlags: u32) -> u32 {
        let base: u32 = curFlags & 31
        if PureFS.strEquals(val, "x86_64") || PureFS.strEquals(val, "x64") {
            return base | 32
        }
        if PureFS.strEquals(val, "wasm32") || PureFS.strEquals(val, "wasm") {
            return base | 64
        }
        base
    }
    private static fun kindForMode(_ modeCode: u32) -> u32 {
        modeCode == 6 ? 0 : (modeCode == 7 ? 1 : (modeCode == 8 ? 2 : 3))
    }

    private static fun isAutoDefault(_ modeCode: u32) -> u64 {
        modeCode == 1 || modeCode == 2 || modeCode == 3 || modeCode == 4 || modeCode == 5 ? 1 : 0
    }

    private static fun parseCliArgs(argc: i32, _ argv: Str, modeCode: u32, parsed: inout Span<u64>) {
        var isAuto: u64 = PureCli.isAutoDefault(modeCode)
        var optFlags: u32 = 2
        var outAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64("out.ll") }
        var cacheAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var entryAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(unsafe { UnsafeRawBuffer.argvAt(argv, 2) }) }
        var i: usize = 2
        let nArgs: usize = argc as usize
        for i < nArgs limit 128 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(arg, "--auto") {
                isAuto = 1
                i = i +% 1
            }
            else if PureCli.isFlag(arg) {
                optFlags = PureCli.parseOptFlag(arg, curFlags: optFlags)
                i = i +% 1
            }
            else if PureFS.strEquals(arg, "-o") && i +% 1 < nArgs {
                outAddr = unsafe { UnsafeRawBuffer.pointerToU64(unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }) }
                i = i +% 2
            }
            else if PureFS.strEquals(arg, "--cache") && i +% 1 < nArgs {
                cacheAddr = unsafe { UnsafeRawBuffer.pointerToU64(unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }) }
                i = i +% 2
            }
            else if PureFS.strEquals(arg, "--target") && i +% 1 < nArgs {
                optFlags = PureCli.parseTargetFlag(unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }, curFlags: optFlags)
                i = i +% 2
            }
            else {
                entryAddr = unsafe { UnsafeRawBuffer.pointerToU64(arg) }
                i = i +% 1
            }
        }
        parsed[0] = isAuto
        parsed[1] = optFlags as u64
        parsed[2] = outAddr
        parsed[3] = cacheAddr
        parsed[4] = entryAddr
    }

    /// Runs the 100% pure-`al` compiler CLI driver.
    pub static fun run(argc: i32, _ argv: Str) -> i32 {
        let t0: u64 = PureFS.nowNs()
        if argc < 3 {
            PureFS.printStr("usage: al_pure <resolve|lint|check|verify|audit|doc|test|jit|run|build|build-obj|emit-llvm|emit-c|bench> [--auto] [-O0..-O3] [-o out] <files...>\n")
            return 1
        }
        let modeCode: u32 = PureCli.parseMode(unsafe { UnsafeRawBuffer.argvAt(argv, 1) })
        if modeCode == 0 {
            PureFS.printStr("al-pure: unknown mode\n")
            return 1
        }
        var parsed: Span<u64> = Span<u64>(stack: 8)
        PureCli.parseCliArgs(argc: argc, argv, modeCode: modeCode, &parsed)
        var pathPool: Span<u8> = Span<u8>.allocate(count: 65_536)
        var pathOffs: Span<u32> = Span<u32>(stack: 512)
        var srcPool: Span<u8> = Span<u8>.allocate(count: 8_388_608)
        var srcMeta: Span<u32> = Span<u32>(stack: 1024)
        var order: Span<u32> = Span<u32>(stack: 512)
        let nFiles: usize = parsed[0] != 0
        ? PureFS.discoverGraph(unsafe { UnsafeRawBuffer.u64ToPointer(parsed[4]) }, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        : PureCli.loadExplicitFiles(argc: argc, argv, firstArg: 2, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        if nFiles == 0 {
            pathPool.deallocate()
            srcPool.deallocate()
            return 5
        }
        var rc: i32 = 0
        if modeCode == 1 {
            for k in 0..nFiles {
                let pOff: usize = pathOffs[order[k] as usize] as usize
                let ps: Span<u8> = pathPool[pOff..pathPool.count]
                PureFS.printStr(ps.ptr)
                PureFS.printStr("\n")
            }
        } else {
            rc = PureCli.runPipeline(t0: t0, modeCode: modeCode, optFlags: parsed[1] as u32, outPath: unsafe { UnsafeRawBuffer.u64ToPointer(parsed[2]) }, cacheDir: unsafe { UnsafeRawBuffer.u64ToPointer(parsed[3]) }, fileCount: nFiles, order, pathPool, pathOffs, srcPool, srcMeta)
        }
        pathPool.deallocate()
        srcPool.deallocate()
        rc
    }
}

/// 100% pure-`al` native OS entry point (`main(argc, argv)` — ZERO C driver, ZERO Swift!).
pub fun main(_ argc: i32, _ argv: Str) -> i32 { PureCli.run(argc: argc, argv) }
