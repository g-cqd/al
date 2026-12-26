/// `al` Self-Hosted Compiler Executable.
mod compiler.driver.al_cli

use compiler.checker.check
use compiler.driver.al1_driver
use compiler.driver.al_cli_aux
use compiler.driver.al_derive
use compiler.driver.al_dev_tools
use compiler.driver.al_diag
use compiler.driver.al_diag_emit
use compiler.driver.al_discover
use compiler.driver.al_fe_par
use compiler.driver.al_fs
use compiler.driver.al_lint_dir
use compiler.driver.al_llvm
use compiler.driver.al_par
use compiler.driver.al_paths
use compiler.driver.al_pkg
use compiler.driver.al_sandbox
use compiler.driver.al_script
use compiler.driver.al_seal
use compiler.driver.al_tools
use compiler.lint.diag_fmt
use compiler.lint.linter
use compiler.semir.pipeline
use compiler.tpde.driver
use compiler.verify.cross_caps
use compiler.verify.trust_boundary

/// `al` CLI orchestrator driving the self-hosted compiler.
pub struct DriverCli {
    private static fun isValueFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "-o") || DriverFS.strEquals(arg, "--cache") || DriverFS.strEquals(arg, "--target")
            || DriverFS.strEquals(arg, "--query") || DriverFS.strEquals(arg, "--filter") || DriverFS.strEquals(arg, "--timeout")
            || DriverFS.strEquals(arg, "--min-os") || DriverFS.strEquals(arg, "--sanitize") || DriverFS.strEquals(arg, "--partition")
            || DriverFS.strEquals(arg, "-j") || DriverFS.strEquals(arg, "--jobs") || DriverDiag.isDiagValueFlag(arg)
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
        let nArgs = argc as usize
        for i < nArgs limit 4160 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if DriverCli.isValueFlag(arg) { i +%= 2
                continue }
            if DriverCliAux.isFlag(arg) { i +%= 1
                continue }
            if count >= pathOffs.count { DriverFS.printStr("al: too many input files (max 4096)\n")
                return 0 }
            pathOffs[count] = pOff as u32
            pOff = DriverFS.copyStr(arg, &pathPool, at: pOff)
            let slen: usize = DriverFS.readFileInto(arg, &srcPool, at: sOff)
            if slen == 0xFFFF_FFFF { DriverFS.printStr("al: cannot read: ")
                DriverFS.printStr(arg)
                DriverFS.printStr("\n")
                return 0 }
            srcMeta[count *% 2] = sOff as u32
            srcMeta[count *% 2 +% 1] = slen as u32
            order[count] = count as u32
            sOff +%= slen
            count +%= 1
            i +%= 1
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
        if !DriverFePar.parseAllParallel(fileCount: fileCount, order, srcPool, srcMeta, &tokPool, &astPool, &extPool, &fileMeta) { return false }
        DriverCli.indexAllParsed(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, &syms, &symSt)
        true
    }

    private static fun runLint(
        t0: u64, fileCount: usize, _ order: Span<u32>, _ pathPool: Span<u8>, _ pathOffs: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>
    ) -> i32 {
        var totalViol: u32 = 0
        let ruleMask: u64 = 8191
        var outMasks = Span<u64>.allocate(count: fileCount +% 1)
        var wStats = Span<u64>(stack: 64)
        var tmpl = Span<u64>(stack: 18)
        tmpl[0] = 1
        tmpl[3] = fileCount as u64
        tmpl[4] = 2
        tmpl[6] = order.rawPtr as u64
        tmpl[7] = srcPool.rawPtr as u64
        tmpl[8] = srcMeta.rawPtr as u64
        tmpl[9] = tokPool.rawPtr as u64
        tmpl[12] = fileMeta.rawPtr as u64
        tmpl[14] = outMasks.rawPtr as u64
        tmpl[16] = wStats.rawPtr as u64
        tmpl[17] = ruleMask
        DriverFePar.dispatch(tmpl, itemCount: fileCount)
        let diagFlags: u32 = fileMeta[32_784]
        let isJson: bool = (diagFlags & 3) == DiagFmt.fmtJson()
        for idx in 0..fileCount {
            let mask: u64 = outMasks[idx]
            if mask != 0 {
                totalViol +%= 1
                let fi = order[idx] as usize
                let pOff = pathOffs[fi] as usize
                let ps: Span<u8> = pathPool[pOff..pathPool.count]
                let sOff = srcMeta[fi *% 2] as usize
                let sLen = srcMeta[fi *% 2 +% 1] as usize
                let mBase: usize = idx *% 8
                var ruleBuf = Span<u8>(stack: 192)
                let rLen: usize = DriverLintDir.formatLintMask(mask as u32, &ruleBuf)
                let pLen: usize = DriverFS.strLength(ps.ptr)
                DriverDiag.emitLintViolation(diagFlags: diagFlags, mask: mask as u32, ruleBuf[0..rLen], pathPool[pOff..(pOff +% pLen)], srcPool[sOff..(sOff +% sLen)], tokPool[(fileMeta[mBase] as usize)..((fileMeta[mBase] as usize) +% (fileMeta[mBase +% 7] as usize))])
                if !isJson {
                    DriverFS.printStr("al lint: violation mask=")
                    DriverFS.printU32(mask as u32)
                    DriverFS.printStr(ruleBuf.ptr)
                    DriverFS.printStr(" in ")
                    DriverFS.printStr(ps.ptr)
                    DriverFS.printStr("\n")
                }
            }
        }
        outMasks.deallocate()
        if !isJson {
            DriverFS.printStr("al lint: ")
            DriverFS.printU32(fileCount as u32)
            DriverFS.printStr(" files | ")
            DriverFS.printU32(totalViol)
            DriverFS.printStr(" violations (")
            DriverFS.printMs(DriverFS.nowNs() -% t0)
            DriverFS.printStr(")\n")
        }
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
        tmpl[6] = order.rawPtr as u64
        tmpl[7] = srcPool.rawPtr as u64
        tmpl[8] = srcMeta.rawPtr as u64
        tmpl[9] = tokPool.rawPtr as u64
        tmpl[10] = astPool.rawPtr as u64
        tmpl[11] = extPool.rawPtr as u64
        tmpl[12] = fileMeta.rawPtr as u64
        tmpl[13] = syms.rawPtr as u64
        tmpl[16] = wStats.rawPtr as u64
        tmpl[17] = rep.count >= 11 ? (rep[10] as u64) : 0
        DriverFePar.dispatch(tmpl, itemCount: fileCount)
        for w in 0..8 {
            let wb: usize = w *% 8
            for j in 0..5 { rep[j] = rep[j] +% (wStats[wb +% j] as u32) }
        }
    }

    private static fun checkErrorCount(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>,
        _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>, symCnt: u32
    ) -> u32 {
        var rep = Span<u32>(stack: 12)
        rep[10] = DriverCliAux.resolveCheckTargetMask(optFlags: fileMeta[32_776], cliCtxMask: fileMeta[32_794])
        DriverCli.dispatchCheckOrVerify(subMode: 0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, symCnt: symCnt, &rep)
        if rep[2] != 0 {
            let diagCtx: Span<u64> = unsafe { Span(((fileMeta[32_786] as u64) | ((fileMeta[32_787] as u64) << 32)) as *u64, count: 16) }
            DriverDiag.emitCheckVerifyErrors(diagFlags: fileMeta[32_784], isVerify: false, diagCtx)
            if (fileMeta[32_784] & 3) != DiagFmt.fmtJson() { DriverFS.printStr("al check: ")
                DriverFS.printU32(rep[2])
                DriverFS.printStr(" errors; nothing was compiled\n") }
        }
        rep[2]
    }

    private static fun runCheckOrVerify(
        t0: u64, isVerify: bool, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        _ syms: Span<u64>, symCnt: u32
    ) -> i32 {
        var rep = Span<u32>(stack: 12)
        rep[10] = DriverCliAux.resolveCheckTargetMask(optFlags: fileMeta[32_776], cliCtxMask: fileMeta[32_794])
        DriverCli.dispatchCheckOrVerify(subMode: isVerify ? 1 : 0, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, symCnt: symCnt, &rep)
        if isVerify {
            rep[2] +%= CrossCaps.checkCrossModuleIoCaps(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta)
            rep[2] +%= TrustBoundary.checkProvenImports(fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
            if (fileMeta[32_784] & 3) != DiagFmt.fmtJson() { DriverPkgCli.maybeEmitVerifyWitnesses(isVerify: true, errs: rep[2], fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta) }
        }
        if rep[2] != 0 {
            let diagCtx: Span<u64> = unsafe { Span(((fileMeta[32_786] as u64) | ((fileMeta[32_787] as u64) << 32)) as *u64, count: 16) }
            if !isVerify || !DriverDiagEmit.emitTrustBoundaryIfAny(diagFlags: fileMeta[32_784], diagCtx) { DriverDiag.emitCheckVerifyErrors(diagFlags: fileMeta[32_784], isVerify: isVerify, diagCtx) }
        }
        DriverDiag.printCheckSummary(diagFlags: fileMeta[32_784], t0: t0, isVerify: isVerify, fileCount: fileCount, rep)
        rep[2] == 0 ? 0 : 4
    }

    private static fun totalSourceBytes(fileCount: usize, _ order: Span<u32>, _ srcMeta: Span<u32>) -> usize {
        var total: usize = 0
        for idx in 0..fileCount { total +%= (srcMeta[(order[idx] as usize) *% 2 +% 1] as usize) }
        total
    }
    private static fun cappedPoolSize(need: usize, lo: usize, hi: usize) -> usize { need < lo ? lo : (need > hi ? hi : need) }

    private static fun emitBinSequential(
        _ cfg: Span<u32>, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>,
        binPool: inout Span<u64>, binMeta: inout Span<u32>, bcur: inout Span<u32>
    ) -> u32 {
        var bUsed: usize = 0
        let modeCode: u32 = cfg[0]
        let optFlags: u32 = cfg[1]
        let fileCount = cfg[2] as usize
        let symCnt: u32 = fileMeta[32_775]
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let tO = fileMeta[mBase] as usize
            let aO = fileMeta[mBase +% 2] as usize
            let eO = fileMeta[mBase +% 4] as usize
            bcur[0] = 0
            bcur[7] = (modeCode == 8 && ((optFlags & 2048) == 0 || idx +% 1 == fileCount)) ? 1 : 0
            bcur[9] = (idx as u32) *% 1024
            bcur[11] = idx as u32
            bcur[12] = (idx as u32) *% 64
            var bSlice: Span<u64> = binPool[bUsed..binPool.count]
            let wCnt: usize = driverEmitLlvmBin(srcPool[sOff..(sOff +% (srcMeta[fi *% 2 +% 1] as usize))], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))], astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))], syms, symCnt, fileMeta[mBase +% 6], &bSlice, &bcur)
            binMeta[idx *% 2] = bUsed as u32
            binMeta[idx *% 2 +% 1] = wCnt as u32
            bUsed +%= wCnt
        }
        bcur[8]
    }

    private static fun runZeroTextBackend(
        t0: u64, modeCode: u32, optFlags: u32, outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>,
        _ extPool: Span<u32>, fileMeta: inout Span<u32>
    ) -> i32 {
        let srcBytes: usize = DriverCli.totalSourceBytes(fileCount: fileCount, order, srcMeta)
        let binCap: usize = DriverCli.cappedPoolSize(need: srcBytes *% 3 +% (fileCount *% 4096) +% 65_536, lo: 131_072, hi: 33_554_432)
        var binPool = Span<u64>.allocate(count: binCap)
        var binMeta = Span<u32>.allocate(count: (fileCount +% 1) *% 2)
        defer { binPool.deallocate() }
        defer { binMeta.deallocate() }
        var bcur = Span<u32>(stack: 40)
        let targetMeta: u32 = (((optFlags & 96) >> 5) & 3) | ((optFlags & 7) == 0 ? 256 : 0) | ((optFlags & 256) != 0 ? 512 : 0) | ((optFlags & 1024) != 0 ? 1024 : 0) | ((((optFlags & 96) >> 5) & 3) != 0 ? (((optFlags >> 24) & 7) << 12) : 0)
        bcur[10] = targetMeta
        let syms: Span<u64> = unsafe { Span(((fileMeta[32_772] as u64) | ((fileMeta[32_773] as u64) << 32)) as *u64, count: SemaMeta.symTableCap(fileCount: fileCount)) }
        let cacheDir: Str = (fileMeta[32_770] as u64) | ((fileMeta[32_771] as u64) << 32)
        var seqCfg = Span<u32>(stack: 3)
        seqCfg[0] = modeCode
        seqCfg[1] = optFlags
        seqCfg[2] = fileCount as u32
        let rejCnt: u32 = (modeCode != 8 && fileCount >= 8)
            ? DriverFePar.emitBinParallel(fileCount: fileCount, cfgBits: ((fileMeta[32_775] as u64) << 32) | (targetMeta as u64), order, srcPool, srcMeta, tokPool, astPool, extPool, &fileMeta, syms, &binPool, &binMeta)
            : DriverCli.emitBinSequential(seqCfg, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, &binPool, &binMeta, &bcur)
        if rejCnt != 0 { DriverDiagEmit.emitRejection(fileMeta, bcur)
            return 22 }
        let tpdeRc: i32 = DriverTpde.tryFastSingleFile(t0: t0, modeCode: modeCode, optFlags: optFlags, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta)
        if tpdeRc >= 0 { return tpdeRc }
        let optLevel: u32 = optFlags & 7
        let demoteBits: u32 = DriverCliTools.resolveSafeDemoteBits(optFlags: optFlags, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta)
        var cacheStats = Span<u32>(stack: 4)
        cacheStats[2] = bcur[3]
        let passSpec: u32 = optLevel | (optFlags & 96) | demoteBits | (optFlags & 1024) | (optFlags & 0xFF3F_F280)
        var rc: i32 = DriverCliAux.useParallelShards(modeCode: modeCode, fileCount: fileCount, optFlags: optFlags)
            ? DriverPar.buildParallel(optLevel: passSpec, outPath, cacheDir, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, &cacheStats)
            : DriverLlvm.executeMonolithicOrDualSan(kind: DriverCliAux.kindForMode(modeCode), optLevel: passSpec, outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: bcur[3])
        if rc == 0 {
            DriverSeal.printBuildBanner(t0, modeCode: modeCode, fileCount: fileCount, outPath, optLevel: optLevel, optFlags: optFlags, cacheStats)
            rc = DriverCliTools.maybeCertCt(t0: t0, modeCode: modeCode, optFlags: optFlags, outPath)
        }
        rc
    }

    private static fun runPipeline(
        t0: u64, modeCode: u32, optFlags: u32, outPath: Str, cacheDir: Str, fileCount: usize, _ order: Span<u32>,
        _ pathPool: Span<u8>, _ pathOffs: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ preMeta: Span<u64>
    ) -> i32 {
        let srcBytes: usize = DriverCli.totalSourceBytes(fileCount: fileCount, order, srcMeta)
        let tokCap: usize = DriverCli.cappedPoolSize(need: (srcBytes / 2) +% (fileCount *% 1024) +% 8192, lo: 16_384, hi: 8_388_608)
        let astCap: usize = DriverCli.cappedPoolSize(need: tokCap *% 4, lo: 65_536, hi: 33_554_432)
        let extCap: usize = DriverCli.cappedPoolSize(need: tokCap *% 2, lo: 32_768, hi: 16_777_216)
        var tokPool = Span<u64>.allocate(count: tokCap)
        var astPool = Span<u32>.allocate(count: astCap)
        var extPool = Span<u32>.allocate(count: extCap)
        var fileMeta = Span<u32>.allocate(count: 32_800)
        var syms = Span<u64>.allocate(count: SemaMeta.symTableCap(fileCount: fileCount))
        var symSt = Span<u32>(stack: 4)
        let ok: bool = DriverCli.parseAllFiles(fileCount: fileCount, order, srcPool, srcMeta, &tokPool, &astPool, &extPool, &fileMeta, &syms, &symSt)
        let cAddr: u64 = cacheDir
        let symsAddr: u64 = syms.rawPtr
        fileMeta[32_770] = (cAddr & 0xFFFF_FFFF) as u32
        fileMeta[32_771] = (cAddr >> 32) as u32
        fileMeta[32_772] = (symsAddr & 0xFFFF_FFFF) as u32
        fileMeta[32_773] = (symsAddr >> 32) as u32
        fileMeta[32_775] = symSt[0]
        fileMeta[32_776] = optFlags
        fileMeta[32_777] = DriverCliTools.detectMacUILinkFlags(fileCount: fileCount, order, pathPool, pathOffs) | ((optFlags >> 2) & 4) | (((modeCode == 6) as u32) << 3)
        fileMeta[32_778] = (preMeta[1] & 0xFFFF_FFFF) as u32
        fileMeta[32_779] = (preMeta[1] >> 32) as u32
        fileMeta[32_780] = (preMeta[0] & 0xFFFF_FFFF) as u32
        fileMeta[32_781] = (preMeta[0] >> 32) as u32
        fileMeta[32_784] = preMeta[2] as u32
        fileMeta[32_791] = srcPool.count as u32
        fileMeta[32_792] = (preMeta[3] & 0xFFFF_FFFF) as u32
        fileMeta[32_793] = (preMeta[3] >> 32) as u32
        fileMeta[32_794] = preMeta[4] as u32
        var diagCtx = Span<u64>(stack: 16)
        diagCtx[0] = fileCount as u64
        diagCtx[1] = order.rawPtr as u64
        diagCtx[2] = pathPool.rawPtr as u64
        diagCtx[3] = pathOffs.rawPtr as u64
        diagCtx[4] = srcPool.rawPtr as u64
        diagCtx[5] = srcMeta.rawPtr as u64
        diagCtx[6] = tokPool.rawPtr as u64
        diagCtx[7] = astPool.rawPtr as u64
        diagCtx[8] = extPool.rawPtr as u64
        diagCtx[9] = fileMeta.rawPtr as u64
        diagCtx[10] = syms.rawPtr as u64
        diagCtx[11] = symSt[0] as u64
        diagCtx[12] = tokCap as u64
        diagCtx[13] = astCap as u64
        diagCtx[14] = extCap as u64
        diagCtx[15] = syms.count as u64
        let dcAddr = diagCtx.rawPtr as u64
        fileMeta[32_786] = (dcAddr & 0xFFFF_FFFF) as u32
        fileMeta[32_787] = (dcAddr >> 32) as u32
        var rc: i32 = 3
        if !ok { DriverDiag.emitParseError(diagFlags: fileMeta[32_784], diagCtx) }
        else if modeCode == 10 { rc = DriverCli.runLint(t0: t0, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) }
        else if modeCode == 2 || modeCode == 3 { rc = DriverCli.runCheckOrVerify(t0: t0, isVerify: modeCode == 3, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, symCnt: symSt[0]) }
        else if DriverCli.isCodegenMode(modeCode) && DriverCli.checkErrorCount(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, symCnt: symSt[0]) != 0 { rc = 4 }
        else if modeCode == 4 || modeCode == 5 { rc = DriverCliAux.runEmitText(t0: t0, isC11: modeCode == 5, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms) }
        else if modeCode == 11 { rc = DriverCliAux.runBench(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms) }
        else if modeCode >= 12 { rc = DriverCliTools.dispatchAuditDocOrTool(t0: t0, modeCode: modeCode, optFlags: optFlags, outPath: outPath, fileCount: fileCount, order, pathPool, pathOffs, srcPool, srcMeta, tokPool, fileMeta) }
        else { rc = DriverCli.runZeroTextBackend(t0: t0, modeCode: modeCode, optFlags: optFlags, outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, &fileMeta) }
        tokPool.deallocate()
        astPool.deallocate()
        extPool.deallocate()
        fileMeta.deallocate()
        syms.deallocate()
        rc
    }

    private static fun resolveSelfBin(_ argv: Str, buf: inout Span<u8>) -> Str { DriverPaths.resolveExePath(&buf) > 0 ? buf.ptr : unsafe { UnsafeRawBuffer.argvAt(argv, 0) } }

    /// Handles standalone subcommands (`bench-suite`, `lsp`, `repl`, `-e`, direct `.al`, `cert-ct`) that do not run the source pipeline.
    pub static fun tryStandaloneMode(t0: u64, argc: i32, _ argv: Str) -> i32 {
        if argc < 2 { return -1 }
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverCli.resolveSelfBin(argv, &selfBuf)
        let cmd: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 1) }
        if DriverFS.strEquals(cmd, "--help") || DriverFS.strEquals(cmd, "-h") { DriverFS.printStr("usage: al <new|init|clean|build|run|test|verify|check|lint|format|bundle|release|doctor|--version|resolve|audit|doc|bindgen|profile|map|show|context|guide|sarif|pkg|pipeline|ci|expand|mutate|emit-llvm|emit-c|build-obj|bench|bench-suite|repl|-e> [--auto] [--message-format=human|short|json|xcode] [--color=auto|always|never] [-O0..-O3] [-o out] <files...>\n")
            return 0 }
        if DriverFS.strEquals(cmd, "bench-suite") { return DriverCliAux.dispatchBenchSuite(argc: argc, argv) }
        let devRc: i32 = DriverDevTools.tryRunDevCmd(t0: t0, argc: argc, argv, cmd)
        if devRc >= 0 { return devRc }
        if DriverFS.strEquals(cmd, "repl") { return DriverScript.runRepl(selfBin) }
        if argc >= 3 && DriverFS.strEquals(cmd, "-e") { return DriverScript.runEval(selfBin, unsafe { UnsafeRawBuffer.argvAt(argv, 2) }) }
        if DriverScript.isAlFilePath(cmd) { return DriverScript.runDirectScript(selfBin, cmd) }
        DriverCliTools.tryCertOrPkg(t0: t0, argc: argc, argv, cmd)
    }

    private static fun loadModeInputs(
        modeCode: u32, isAuto: bool, firstPath: Str, argc: i32, _ argv: Str,
        pathPool: inout Span<u8>, pathOffs: inout Span<u32>,
        srcPool: inout Span<u8>, srcMeta: inout Span<u32>, order: inout Span<u32>
    ) -> usize {
        if isAuto { return DriverFS.discoverGraph(firstPath, &pathPool, &pathOffs, &srcPool, &srcMeta, &order) }
        if modeCode == 10 { return DriverDiscover.loadLintFiles(argc: argc, argv, firstArg: 2, &pathPool, &pathOffs, &srcPool, &srcMeta, &order) }
        DriverCli.loadExplicitFiles(argc: argc, argv, firstArg: 2, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
    }

    private static fun runWithMode(t0: u64, cArgc: i32, _ cArgv: Str, modeCode: u32, _ sbCfg: Span<u32>) -> i32 {
        var parsed = Span<u64>(stack: 8)
        DriverCliAux.parseCliArgs(argc: cArgc, cArgv, modeCode: modeCode, &parsed)
        let sbRc: i32 = DriverSandbox.applyForCli(sbMode: sbCfg[0], allowLoopback: sbCfg[1] != 0, modeCode: modeCode, parsed[2] as Str, parsed[3] as Str, parsed[4] as Str)
        if sbRc != 0 { return sbRc }
        let optFlagsAll: u32 = (parsed[1] as u32) | (parsed[0] != 0 ? 2048 : 0)
        var selfBuf = Span<u8>(stack: 4096)
        let selfBin: Str = DriverCli.resolveSelfBin(cArgv, &selfBuf)
        let mrc: i32 = modeCode == 8 ? DriverCliAux.trySpecialTestMode(selfBin, argc: cArgc, cArgv) : -1
        if mrc >= 0 { return mrc }
        if DriverSeal.tryFastHit(t0: t0, modeCode: modeCode, selfBin, parsed[2] as Str, parsed[3] as Str, optFlags: optFlagsAll) { return 0 }
        var preThread = Span<u64>(stack: 1)
        var preBuf = Span<u64>(stack: 128)
        DriverPar.beginLlvmPreload(modeCode: DriverTpde.preloadModeFor(modeCode: modeCode, optFlags: optFlagsAll), &preThread, &preBuf)
        var pathPool = Span<u8>.allocate(count: 1_048_576)
        var pathOffs = Span<u32>.allocate(count: 4096)
        var srcPool = Span<u8>.allocate(count: DriverDiscover.resolveSrcCap(modeCode: modeCode, cArgc: cArgc, cArgv, isAuto: parsed[0] != 0))
        var srcMeta = Span<u32>.allocate(count: 8192)
        var order = Span<u32>.allocate(count: 4096)
        let nFiles: usize = DriverCli.loadModeInputs(modeCode: modeCode, isAuto: parsed[0] != 0, firstPath: parsed[4] as Str, argc: cArgc, cArgv, &pathPool, &pathOffs, &srcPool, &srcMeta, &order)
        let diagFlags: u32 = DriverDiag.parseFlags(argc: cArgc, cArgv)
        var rc: i32 = 0
        if nFiles == 0 {
            let _jp0: u64 = DriverPar.finishLlvmPreload(&preThread, preBuf)
            DriverDiag.emitPrePipelineError(diagFlags: diagFlags, b"E0001", b"failed to read source file or resolve module graph", parsed[4] as Str)
            rc = 5
        } else if modeCode == 1 { rc = DriverSeal.printResolvedPaths(fileCount: nFiles, order, pathPool, pathOffs) }
        else if !DriverDerive.expandEligibleFiles(modeCode: (modeCode == 8 && ((parsed[1] as u32) & 524_288) != 0) ? 108 : modeCode, fileCount: nFiles, order, &srcPool, &srcMeta) {
            let _jp2: u64 = DriverPar.finishLlvmPreload(&preThread, preBuf)
            DriverDiag.emitPrePipelineError(diagFlags: diagFlags, b"E0106", b"derive, Codable, or macro expansion failed", parsed[4] as Str)
            rc = 4
        } else {
            var preMeta = Span<u64>(stack: 5)
            preMeta[0] = preThread.rawPtr as u64
            preMeta[1] = preBuf.rawPtr as u64
            preMeta[2] = diagFlags as u64
            preMeta[3] = parsed[5]
            preMeta[4] = parsed[6]
            rc = DriverCli.runPipeline(t0: t0, modeCode: modeCode, optFlags: optFlagsAll, outPath: parsed[2] as Str, cacheDir: parsed[3] as Str, fileCount: nFiles, order, pathPool, pathOffs, srcPool, srcMeta, preMeta)
            let _jp1: u64 = DriverPar.finishLlvmPreload(&preThread, preBuf)
            DriverSeal.maybeWriteSeal(rc: rc, modeCode: modeCode, selfBin, parsed[2] as Str, parsed[3] as Str, optFlags: optFlagsAll, fileCount: nFiles, order, pathPool, pathOffs)
        }
        pathPool.deallocate()
        pathOffs.deallocate()
        srcPool.deallocate()
        srcMeta.deallocate()
        order.deallocate()
        rc
    }

    pub static fun run(argc: i32, _ argv: Str) -> i32 {
        let t0: u64 = DriverFS.nowNs()
        var cleanArgv = Span<u64>.allocate(count: 4160)
        defer { cleanArgv.deallocate() }
        var sbCfg = Span<u32>(stack: 4)
        let cArgc: i32 = DriverDiscover.prepareCleanArgv(argc: argc, argv, &cleanArgv, &sbCfg)
        if sbCfg[2] != 0 { DriverFS.printStr(sbCfg[2] == 2 ? "al: too many CLI arguments (max 4096 positional files)\n" : "al: invalid --sandbox mode (expected strict|auto|off|loopback)\n")
            return 2 }
        let standaloneRc: i32 = DriverCli.tryStandaloneMode(t0: t0, argc: cArgc, cleanArgv.ptr)
        if standaloneRc >= 0 { return standaloneRc }
        if cArgc < 3 { DriverFS.printStr("usage: al <new|init|clean|build|run|test|verify|check|lint|format|bundle|release|doctor|--version|resolve|audit|doc|bindgen|profile|map|show|context|guide|sarif|pkg|pipeline|ci|expand|mutate|emit-llvm|emit-c|build-obj|bench|bench-suite|repl|-e> [--auto] [--sandbox=strict|auto|off|loopback] [-O0..-O3] [-o out] <files...>\n")
            return 1 }
        let modeCode: u32 = DriverCliAux.parseMode(unsafe { UnsafeRawBuffer.argvAt(cleanArgv.ptr, 1) })
        if modeCode == 0 { DriverFS.printStr("al: unknown mode\n") }
        modeCode == 0 ? 1 : DriverCli.runWithMode(t0: t0, cArgc: cArgc, cleanArgv.ptr, modeCode: modeCode, sbCfg)
    }
}
pub fun main(_ argc: i32, _ argv: Str) -> i32 { DriverCli.run(argc: argc, argv) }
