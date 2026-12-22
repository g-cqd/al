/// 100% Pure-`al` Self-Hosted Compiler Executable (`al_pure`, ZERO Swift/C/clang).
mod compiler.driver.al_pure_cli

use compiler.checker.check
use compiler.driver.al1_driver
use compiler.driver.al_pure_cli_aux
use compiler.driver.al_pure_derive
use compiler.driver.al_pure_dev_tools
use compiler.driver.al_pure_fe_par
use compiler.driver.al_pure_fs
use compiler.driver.al_pure_lint_dir
use compiler.driver.al_pure_llvm
use compiler.driver.al_pure_par
use compiler.driver.al_pure_script
use compiler.driver.al_pure_tools
use compiler.lint.linter
use compiler.semir.pipeline

/// Pure-`al` CLI orchestrator driving the 35-module self-hosted compiler without any C shim.
pub struct PureCli {
    private static fun loadExplicitFiles(
        argc: i32, _ argv: Str, firstArg: usize,
        pathPool: inout Span<u8>, pathOffs: inout Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, order: inout Span<u32>
    ) -> usize {
        var count: usize = 0
        var pOff: usize = 0
        var sOff: usize = 0
        var i: usize = firstArg
        let nArgs = argc as usize
        for i < nArgs limit 1024 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(arg, "-o") || PureFS.strEquals(arg, "--cache") || PureFS.strEquals(arg, "--target") {
                i = i +% 2
                continue
            }
            if PureCliAux.isFlag(arg) {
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

    private static fun indexAllParsed(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>,
        _ fileMeta: Span<u32>, syms: inout Span<u64>, symSt: inout Span<u32>
    ) {
        symSt[0] = 0
        symSt[1] = 0
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let aO = fileMeta[mBase +% 2] as usize
            let eO = fileMeta[mBase +% 4] as usize
            SemaTable.preRegisterModuleTypes(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))], moduleRoot: fileMeta[mBase +% 6], fileIdentifier: idx as u32, &syms, &symSt)
        }
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let aO = fileMeta[mBase +% 2] as usize
            let eO = fileMeta[mBase +% 4] as usize
            let _sc: u32 = SemaTable.indexModule(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))], moduleRoot: fileMeta[mBase +% 6], fileIdentifier: idx as u32, &syms, &symSt)
        }
        let sc: u32 = symSt[0]
        for pass in 0..3 {
            for idx in 0..fileCount {
                let fi = order[idx] as usize
                let mBase: usize = idx *% 8
                let sOff = srcMeta[fi *% 2] as usize
                let sLen = srcMeta[fi *% 2 +% 1] as usize
                let tO = fileMeta[mBase] as usize
                let aO = fileMeta[mBase +% 2] as usize
                let eO = fileMeta[mBase +% 4] as usize
                SemaTable.refreshStructLayouts(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))], moduleRoot: fileMeta[mBase +% 6], symCount: sc, markCycles: pass == 2, &syms)
            }
        }
    }

    private static fun parseAllFiles(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        tokPool: inout Span<u64>, astPool: inout Span<u32>, extPool: inout Span<u32>,
        fileMeta: inout Span<u32>, syms: inout Span<u64>, symSt: inout Span<u32>
    ) -> bool {
        if !PureFePar.parseAllParallel(fileCount: fileCount, order, srcPool, srcMeta, &tokPool, &astPool, &extPool, &fileMeta) {
            return false
        }
        PureCli.indexAllParsed(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, &syms, &symSt)
        true
    }

    private static fun runLint(
        t0: u64, optFlags: u32, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var totalViol: u32 = 0
        let ruleMask: u64 = (optFlags & 16) != 0 ? 95 : 127
        var outMasks = Span<u64>(stack: 1024)
        var wStats = Span<u64>(stack: 64)
        var tmpl = Span<u64>(stack: 18)
        tmpl[0] = 1
        tmpl[3] = fileCount as u64
        tmpl[4] = 2
        tmpl[6] = unsafe { UnsafeRawBuffer.pointerToU64(order.ptr) }
        tmpl[7] = unsafe { UnsafeRawBuffer.pointerToU64(srcPool.ptr) }
        tmpl[8] = unsafe { UnsafeRawBuffer.pointerToU64(srcMeta.ptr) }
        tmpl[9] = unsafe { UnsafeRawBuffer.pointerToU64(tokPool.ptr) }
        tmpl[12] = unsafe { UnsafeRawBuffer.pointerToU64(fileMeta.ptr) }
        tmpl[14] = unsafe { UnsafeRawBuffer.pointerToU64(outMasks.ptr) }
        tmpl[16] = unsafe { UnsafeRawBuffer.pointerToU64(wStats.ptr) }
        tmpl[17] = ruleMask
        PureFePar.dispatch(tmpl, itemCount: fileCount)
        for idx in 0..fileCount {
            let mask: u64 = outMasks[idx]
            if mask != 0 {
                totalViol = totalViol +% 1
                let fi = order[idx] as usize
                let pOff = pathOffs[fi] as usize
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

    private static fun isCodegenMode(_ modeCode: u32) -> bool { modeCode >= 4 && modeCode <= 9 }

    private static fun dispatchCheckOrVerify(
        subMode: u32, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        _ syms: Span<u64>, symCnt: u32, rep: inout Span<u32>
    ) {
        var wStats = Span<u64>(stack: 64)
        var tmpl = Span<u64>(stack: 18)
        tmpl[0] = 1
        tmpl[3] = fileCount as u64
        tmpl[4] = subMode as u64
        tmpl[5] = symCnt as u64
        tmpl[6] = unsafe { UnsafeRawBuffer.pointerToU64(order.ptr) }
        tmpl[7] = unsafe { UnsafeRawBuffer.pointerToU64(srcPool.ptr) }
        tmpl[8] = unsafe { UnsafeRawBuffer.pointerToU64(srcMeta.ptr) }
        tmpl[9] = unsafe { UnsafeRawBuffer.pointerToU64(tokPool.ptr) }
        tmpl[10] = unsafe { UnsafeRawBuffer.pointerToU64(astPool.ptr) }
        tmpl[11] = unsafe { UnsafeRawBuffer.pointerToU64(extPool.ptr) }
        tmpl[12] = unsafe { UnsafeRawBuffer.pointerToU64(fileMeta.ptr) }
        tmpl[13] = unsafe { UnsafeRawBuffer.pointerToU64(syms.ptr) }
        tmpl[16] = unsafe { UnsafeRawBuffer.pointerToU64(wStats.ptr) }
        PureFePar.dispatch(tmpl, itemCount: fileCount)
        for w in 0..8 {
            let wb: usize = w *% 8
            for j in 0..5 { rep[j] = rep[j] +% (wStats[wb +% j] as u32) }
        }
    }

    private static fun checkErrorCount(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>,
        _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>, symCnt: u32
    ) -> u32 {
        var rep = Span<u32>(stack: 8)
        PureCli.dispatchCheckOrVerify(subMode: 0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, symCnt: symCnt, &rep)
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
        var rep = Span<u32>(stack: 8)
        PureCli.dispatchCheckOrVerify(subMode: isVerify ? 1 : 0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, symCnt: symCnt, &rep)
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
            let fi = order[idx] as usize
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
        let binCap: usize = PureCli.cappedPoolSize(need: srcBytes *% 3 +% (fileCount *% 4096) +% 65_536, lo: 131_072, hi: 16_777_216)
        var binPool = Span<u64>.allocate(count: binCap)
        var binMeta = Span<u32>(stack: 2048)
        var bcur = Span<u32>(stack: 32)
        let targetMeta: u32 = (((optFlags & 96) >> 5) & 3) | ((optFlags & 7) == 0 ? 256 : 0)
        bcur[10] = targetMeta
        let syms: Span<u64> = unsafe { UnsafeRawBuffer.makeSpan<u64>(unsafe { UnsafeRawBuffer.u64ToPointer((fileMeta[8196] as u64) | ((fileMeta[8197] as u64) << 32)) }, fileCount > 256 ? 131_072 : 40_960) }
        let cacheDir: Str = unsafe { UnsafeRawBuffer.u64ToPointer((fileMeta[8194] as u64) | ((fileMeta[8195] as u64) << 32)) }
        let symCnt: u32 = fileMeta[8199]
        var rejCnt: u32 = 0
        if modeCode != 8 && fileCount >= 8 {
            rejCnt = PureFePar.emitBinParallel(fileCount: fileCount, cfgBits: ((symCnt as u64) << 32) | (targetMeta as u64), order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, &binPool, &binMeta)
        } else {
            var bUsed: usize = 0
            for idx in 0..fileCount {
                let fi = order[idx] as usize
                let mBase: usize = idx *% 8
                let sOff = srcMeta[fi *% 2] as usize
                let sLen = srcMeta[fi *% 2 +% 1] as usize
                let tO = fileMeta[mBase] as usize
                let aO = fileMeta[mBase +% 2] as usize
                let eO = fileMeta[mBase +% 4] as usize
                bcur[0] = 0
                bcur[7] = (modeCode == 8 && ((optFlags & 2048) == 0 || idx +% 1 == fileCount)) ? 1 : 0
                bcur[11] = idx as u32
                bcur[12] = (idx as u32) *% 64
                var bSlice: Span<u64> = binPool[bUsed..binPool.count]
                let wCnt: usize = al1_emit_llvm_bin(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))], syms, symCnt, fileMeta[mBase +% 6], &bSlice, &bcur)
                binMeta[idx *% 2] = bUsed as u32
                binMeta[idx *% 2 +% 1] = wCnt as u32
                bUsed = bUsed +% wCnt
            }
            rejCnt = bcur[8]
        }
        if rejCnt != 0 {
            PureFS.printStr("al-pure-emit: unsupported construct rejected (non-constant stack Span or >64 struct words)\n")
            binPool.deallocate()
            return 22
        }
        let optLevel: u32 = optFlags & 7
        let targetBits: u32 = optFlags & 96
        let demoteBits: u32 = PureCliTools.resolveSafeDemoteBits(optFlags: optFlags, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
        let dmpBits: u32 = optFlags & 1024
        var cacheStats = Span<u32>(stack: 4)
        cacheStats[2] = bcur[3]
        var rc: i32 = 0
        if PureCliAux.useParallelShards(modeCode: modeCode, fileCount: fileCount, optFlags: optFlags) {
            rc = PurePar.buildParallel(optLevel: optLevel | targetBits | demoteBits | dmpBits, outPath, cacheDir, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, &cacheStats)
        } else {
            rc = PureLlvm.executeMonolithic(kind: PureCliAux.kindForMode(modeCode), optLevel: optLevel | targetBits | demoteBits | dmpBits, outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: bcur[3])
        }
        if rc == 0 {
            PureCli.printBuildBanner(modeCode: modeCode, fileCount: fileCount, outPath, optLevel: optLevel, cacheStats, t0: t0)
            rc = PureCliTools.maybeCertCt(t0: t0, modeCode: modeCode, optFlags: optFlags, outPath)
        }
        binPool.deallocate()
        rc
    }

    private static fun hasSubstr4(_ buf: Span<u8>, off: usize, len: usize, b0: u8, b1: u8, b2: u8, b3: u8) -> bool {
        if len < 4 || off +% len > buf.count { return false }
        let lim: usize = len -% 3
        for i in 0..lim {
            if buf[off +% i] == b0 && buf[off +% i +% 1] == b1 && buf[off +% i +% 2] == b2 && buf[off +% i +% 3] == b3 {
                return true
            }
        }
        false
    }

    /// Returns `1` iff the module graph imports macOS ObjC/AppKit/Metal/Window platform modules (`std/platform/{objc,gpu}` or `std/ui/window`).
    private static fun detectMacUILinkFlags(fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>) -> u32 {
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let pOff = pathOffs[fi] as usize
            var pLen: usize = 0
            for pOff +% pLen < pathPool.count && pathPool[pOff +% pLen] != 0 limit 512 {
                pLen = pLen +% 1
            }
            // Match `m/objc`, `m/gpu/`, or `i/wind` (avoiding false positives like `al_pure_capi_objc.al`!).
            if PureCli.hasSubstr4(pathPool, off: pOff, len: pLen, 47, 111, 98, 106)
                || PureCli.hasSubstr4(pathPool, off: pOff, len: pLen, 47, 103, 112, 117)
                || PureCli.hasSubstr4(pathPool, off: pOff, len: pLen, 47, 119, 105, 110) {
                return 1
            }
        }
        0
    }

    private static fun runPipeline(
        t0: u64, modeCode: u32, optFlags: u32, outPath: Str, cacheDir: Str, fileCount: usize, _ order: Span<u32>,
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ preMeta: Span<u64>
    ) -> i32 {
        let srcBytes: usize = PureCli.totalSourceBytes(fileCount: fileCount, order, srcMeta)
        let tokCap: usize = PureCli.cappedPoolSize(need: (srcBytes / 2) +% (fileCount *% 1024) +% 8192, lo: 16_384, hi: 8_388_608)
        let astCap: usize = PureCli.cappedPoolSize(need: tokCap *% 4, lo: 65_536, hi: 33_554_432)
        let extCap: usize = PureCli.cappedPoolSize(need: tokCap *% 2, lo: 32_768, hi: 16_777_216)
        var tokPool = Span<u64>.allocate(count: tokCap)
        var astPool = Span<u32>.allocate(count: astCap)
        var extPool = Span<u32>.allocate(count: extCap)
        var fileMeta = Span<u32>.allocate(count: 8224)
        var syms = Span<u64>.allocate(count: fileCount > 256 ? 131_072 : 40_960)
        var symSt = Span<u32>(stack: 4)
        let ok: bool = PureCli.parseAllFiles(fileCount: fileCount, order, srcPool, srcMeta, &tokPool, &astPool, &extPool, &fileMeta, &syms, &symSt)
        let cAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(cacheDir) }
        let symsAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(syms.ptr) }
        fileMeta[8194] = (cAddr & 0xFFFF_FFFF) as u32
        fileMeta[8195] = (cAddr >> 32) as u32
        fileMeta[8196] = (symsAddr & 0xFFFF_FFFF) as u32
        fileMeta[8197] = (symsAddr >> 32) as u32
        fileMeta[8199] = symSt[0]
        fileMeta[8200] = optFlags
        fileMeta[8201] = PureCli.detectMacUILinkFlags(fileCount: fileCount, order, pathPool, pathOffs)
        fileMeta[8202] = (preMeta[1] & 0xFFFF_FFFF) as u32
        fileMeta[8203] = (preMeta[1] >> 32) as u32
        fileMeta[8204] = (preMeta[0] & 0xFFFF_FFFF) as u32
        fileMeta[8205] = (preMeta[0] >> 32) as u32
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
                rc = PureCliAux.runEmitText(t0: t0, isC11: modeCode == 5, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms)
            }
            else if modeCode == 11 {
                rc = PureCliAux.runBench(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms)
            }
            else if modeCode >= 12 {
                rc = PureCliTools.dispatchAuditDocOrTool(
                    t0: t0, modeCode: modeCode, optFlags: optFlags, outPath: outPath, fileCount: fileCount, order, pathPool, pathOffs,
                    srcPool, srcMeta, tokPool, fileMeta
                )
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

    /// Handles standalone subcommands (`bench-suite`, `lsp`, `cert-ct`) that do not run the source pipeline.
    /// Returns `-1` when not matched, else the command exit code (`>= 0`).
    pub static fun tryStandaloneMode(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if argc < 2 { return -1 }
        let selfBin: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
        let cmd: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 1) }
        if PureFS.strEquals(cmd, "bench-suite") { return PureCliAux.dispatchBenchSuite(argc: argc, argv) }
        if PureFS.strEquals(cmd, "lsp") { return PureDevTools.runLsp() }
        if PureFS.strEquals(cmd, "repl") { return PureScript.runRepl(selfBin) }
        if argc >= 3 && PureFS.strEquals(cmd, "-e") { return PureScript.runEval(selfBin, unsafe { UnsafeRawBuffer.argvAt(argv, 2) }) }
        if PureScript.isAlFilePath(cmd) { return PureScript.runDirectScript(selfBin, cmd) }
        if argc >= 3 && PureFS.strEquals(cmd, "cert-ct") {
            return PureCliTools.runCertCt(t0: t0, unsafe { UnsafeRawBuffer.argvAt(argv, 2) })
        }
        -1
    }

    pub static fun run(argc: i32, _ argv: Str) -> i32 {
        let t0: u64 = PureFS.nowNs()
        let standaloneRc: i32 = PureCli.tryStandaloneMode(t0: t0, argc: argc, argv)
        if standaloneRc >= 0 { return standaloneRc }
        if argc < 3 {
            PureFS.printStr("usage: al_pure <resolve|lint|check|verify|audit|doc|sarif|pkg|expand|mutate|test|jit|run|build|build-obj|emit-llvm|emit-c|bench|bench-suite> [--auto] [-O0..-O3] [-o out] <files...>\n")
            return 1
        }
        let modeCode: u32 = PureCliAux.parseMode(unsafe { UnsafeRawBuffer.argvAt(argv, 1) })
        if modeCode == 0 {
            PureFS.printStr("al-pure: unknown mode\n")
            return 1
        }
        var parsed = Span<u64>(stack: 8)
        PureCliAux.parseCliArgs(argc: argc, argv, modeCode: modeCode, &parsed)
        var preThread = Span<u64>(stack: 1)
        var preBuf = Span<u64>(stack: 124)
        PurePar.beginLlvmPreload(modeCode: modeCode, &preThread, &preBuf)
        var pathPool = Span<u8>.allocate(count: 131_072)
        var pathOffs = Span<u32>(stack: 1024)
        var srcPool = Span<u8>.allocate(count: 12_582_912)
        var srcMeta = Span<u32>(stack: 2048)
        var order = Span<u32>(stack: 1024)
        let nFiles: usize = parsed[0] != 0
        ? PureFS.discoverGraph(unsafe { UnsafeRawBuffer.u64ToPointer(parsed[4]) }, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        : PureCli.loadExplicitFiles(argc: argc, argv, firstArg: 2, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        if nFiles == 0 {
            let _jp0: u64 = PurePar.finishLlvmPreload(&preThread, preBuf)
            pathPool.deallocate()
            srcPool.deallocate()
            return 5
        }
        var rc: i32 = 0
        if modeCode == 1 {
            for k in 0..nFiles {
                let pOff = pathOffs[order[k] as usize] as usize
                PureFS.printStr(pathPool[pOff..pathPool.count].ptr)
                PureFS.printStr("\n")
            }
        } else if !PureDerive.expandEligibleFiles(modeCode: modeCode, fileCount: nFiles, order, &srcPool, &srcMeta) {
            let _jp2: u64 = PurePar.finishLlvmPreload(&preThread, preBuf)
            rc = 4
        } else {
            var preMeta = Span<u64>(stack: 2)
            preMeta[0] = unsafe { UnsafeRawBuffer.pointerToU64(preThread.ptr) }
            preMeta[1] = unsafe { UnsafeRawBuffer.pointerToU64(preBuf.ptr) }
            rc = PureCli.runPipeline(t0: t0, modeCode: modeCode, optFlags: (parsed[1] as u32) | (parsed[0] != 0 ? 2048 : 0), outPath: unsafe { UnsafeRawBuffer.u64ToPointer(parsed[2]) }, cacheDir: unsafe { UnsafeRawBuffer.u64ToPointer(parsed[3]) }, fileCount: nFiles, order, pathPool, pathOffs, srcPool, srcMeta, preMeta)
            let _jp1: u64 = PurePar.finishLlvmPreload(&preThread, preBuf)
        }
        pathPool.deallocate()
        srcPool.deallocate()
        rc
    }
}

/// 100% pure-`al` native OS entry point (`main(argc, argv)` — ZERO C driver, ZERO Swift!).
pub fun main(_ argc: i32, _ argv: Str) -> i32 { PureCli.run(argc: argc, argv) }
