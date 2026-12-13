/// 100% Pure-`al` Self-Hosted Compiler Executable (`al_pure`) (SH22).
///
/// ZERO Swift, ZERO C11 driver, ZERO `al1_shim.c`, ZERO `clang`!
/// Implements `main(argc, argv)` directly in `al`, supporting:
///   - `al_pure resolve <entry.al>`
///   - `al_pure check [--auto] <files...>`
///   - `al_pure verify [--auto] <files...>`
///   - `al_pure emit-llvm [--auto] -o <out.ll> <files...>`
///   - `al_pure emit-c [--auto] -o <out.c> <files...>`
mod bootstrap.driver.al_pure_cli

use bootstrap.driver.al1_driver
use bootstrap.driver.al_pure_fs
use bootstrap.driver.al_pure_llvm

/// Pure-`al` CLI orchestrator driving the 28-module self-hosted compiler without any C shim.
pub struct PureCli {
    private fun loadExplicitFiles(
        argc: i32, _ argv: Str, firstArg: usize,
        mut pathPool: Span<u8>, mut pathOffs: Span<u32>,
        mut srcPool: Span<u8>, mut srcMeta: Span<u32>, mut order: Span<u32>
    ) -> usize {
        var count: usize = 0; var pOff: usize = 0; var sOff: usize = 0
        var i: usize = firstArg; let nArgs: usize = argc as usize
        for i < nArgs limit 128 {
            let arg: Str = RawBuf.argv_at(argv, i as u64)
            if PureFS.strEquals(arg, "-o") { i = i +% 2; continue }
            if PureFS.strEquals(arg, "--auto") || PureFS.strEquals(arg, "-O0") || PureFS.strEquals(arg, "-O2") || PureFS.strEquals(arg, "-O3") {
                i = i +% 1; continue
            }
            if count < pathOffs.count {
                pathOffs[count] = pOff as u32
                pOff = PureFS.copyStr(arg, mut pathPool, at: pOff)
                let slen: usize = PureFS.readFileInto(arg, mut srcPool, at: sOff)
                if slen == 0xFFFF_FFFF {
                    PureFS.printStr("al-pure: cannot read: "); PureFS.printStr(arg); PureFS.printStr("\n")
                    return 0
                }
                srcMeta[count *% 2] = sOff as u32; srcMeta[count *% 2 +% 1] = slen as u32
                order[count] = count as u32
                sOff = sOff +% slen; count = count +% 1
            }
            i = i +% 1
        }
        count
    }

    private fun parseAllFiles(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        mut tokPool: Span<u64>, mut astPool: Span<u32>, mut extPool: Span<u32>,
        mut fileMeta: Span<u32>, mut syms: Span<u64>, mut symSt: Span<u32>
    ) -> bool {
        var scratch: Span<u8> = HeapBuf.alloc(32)
        var st: Span<u32> = StackBuf.alloc_u32(8)
        var tUsed: usize = 0; var aUsed: usize = 0; var eUsed: usize = 0
        symSt[0] = 0; symSt[1] = 0
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let sOff: usize = srcMeta[fi *% 2] as usize; let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tCap: usize = (sLen / 2) +% 1024; let aCap: usize = tCap *% 4; let eCap: usize = tCap *% 2
            let mBase: usize = idx *% 8
            fileMeta[mBase] = tUsed as u32; fileMeta[mBase +% 1] = tCap as u32
            fileMeta[mBase +% 2] = aUsed as u32; fileMeta[mBase +% 3] = aCap as u32
            fileMeta[mBase +% 4] = eUsed as u32; fileMeta[mBase +% 5] = eCap as u32
            let srcS: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            var tokS: Span<u64> = tokPool[tUsed..(tUsed +% tCap)]
            var astS: Span<u32> = astPool[aUsed..(aUsed +% aCap)]
            var extS: Span<u32> = extPool[eUsed..(eUsed +% eCap)]
            fileMeta[mBase +% 6] = al1_parse_and_index(srcS, idx as u32, mut tokS, mut scratch, mut astS, mut extS, mut st, mut syms, mut symSt)
            if st[3] != 0 {
                PureFS.printStr("al-pure: parse error in file #"); PureFS.printU32(idx as u32); PureFS.printStr("\n")
                HeapBuf.free(scratch)
                return false
            }
            tUsed = tUsed +% tCap; aUsed = aUsed +% aCap; eUsed = eUsed +% eCap
        }
        HeapBuf.free(scratch)
        true
    }

    private fun runCheckOrVerify(
        isVerify: bool, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        _ syms: Span<u64>, symCnt: u32
    ) -> i32 {
        var rep: Span<u32> = StackBuf.alloc_u32(8)
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize; let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize; let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize; let tC: usize = fileMeta[mBase +% 1] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize; let aC: usize = fileMeta[mBase +% 3] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize; let eC: usize = fileMeta[mBase +% 5] as usize
            let srcS: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let tokS: Span<u64> = tokPool[tO..(tO +% tC)]
            let astS: Span<u32> = astPool[aO..(aO +% aC)]
            let extS: Span<u32> = extPool[eO..(eO +% eC)]
            if isVerify {
                let _v: u32 = al1_verify_module(srcS, tokS, astS, extS, syms, symCnt, fileMeta[mBase +% 6], mut rep)
            } else {
                let _c: u32 = al1_check_module(srcS, tokS, astS, extS, syms, symCnt, fileMeta[mBase +% 6], mut rep)
            }
        }
        PureFS.printStr(isVerify ? "al-pure-verify: " : "al-pure-check: ")
        PureFS.printU32(fileCount as u32); PureFS.printStr(" files | ")
        PureFS.printU32(rep[0]); PureFS.printStr(" funs, ")
        PureFS.printU32(rep[1]); PureFS.printStr(" calls, ")
        PureFS.printU32(rep[4]); PureFS.printStr(" range-checks")
        if isVerify { PureFS.printStr(", "); PureFS.printU32(rep[3]); PureFS.printStr(" RUP-certified proofs") }
        PureFS.printStr(", "); PureFS.printU32(rep[2]); PureFS.printStr(" errors\n")
        rep[2] == 0 ? 0 : 4
    }

    private fun runZeroTextBackend(
        modeCode: u32, outPath: Str, optPasses: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>,
        _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>
    ) -> i32 {
        var binPool: Span<u64> = HeapBuf.alloc_u64(524_288)
        var binMeta: Span<u32> = StackBuf.alloc_u32(256)
        var bcur: Span<u32> = StackBuf.alloc_u32(32)
        bcur[7] = modeCode == 8 ? 1 : 0
        let symCnt: u32 = fileMeta[1023]
        var bUsed: usize = 0
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize; let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize; let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize; let tC: usize = fileMeta[mBase +% 1] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize; let aC: usize = fileMeta[mBase +% 3] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize; let eC: usize = fileMeta[mBase +% 5] as usize
            bcur[0] = 0
            var bSlice: Span<u64> = binPool[bUsed..binPool.count]
            let wCnt: usize = al1_emit_llvm_bin(
                srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)],
                extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], mut bSlice, mut bcur
            )
            binMeta[idx *% 2] = bUsed as u32; binMeta[idx *% 2 +% 1] = wCnt as u32
            bUsed = bUsed +% wCnt
        }
        let kind: u32 = modeCode == 6 ? 0 : (modeCode == 7 ? 1 : 2)
        let rc: i32 = PureLlvm.executeBinBackend(
            kind: kind, optPasses, outPath, fileCount: fileCount, order,
            srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: bcur[3]
        )
        if rc == 0 && modeCode == 6 {
            PureFS.printStr("al-pure-build-obj (ZERO Swift, ZERO C, ZERO .ll text, ZERO clang): ")
            PureFS.printU32(fileCount as u32); PureFS.printStr(" files -> "); PureFS.printStr(outPath); PureFS.printStr("\n")
        } else if rc == 0 && modeCode == 7 {
            PureFS.printStr("al-pure-build (ZERO Swift, ZERO C, ZERO .ll text, ZERO clang, direct LLVMBuild* + ld_prime): ")
            PureFS.printU32(fileCount as u32); PureFS.printStr(" files -> "); PureFS.printStr(outPath); PureFS.printStr("\n")
        }
        HeapBuf.free(binPool)
        rc
    }

    private fun runEmitLlvmText(
        outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>,
        _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>
    ) -> i32 {
        var bout: Span<u8> = HeapBuf.alloc(4_194_304)
        var bcur: Span<u32> = StackBuf.alloc_u32(32)
        let symCnt: u32 = fileMeta[1023]
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize; let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize; let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize; let tC: usize = fileMeta[mBase +% 1] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize; let aC: usize = fileMeta[mBase +% 3] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize; let eC: usize = fileMeta[mBase +% 5] as usize
            let _em: usize = al1_emit_llvm(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], mut bout, mut bcur)
        }
        let ok: bool = PureFS.writeFile(outPath, bout, byteCount: bcur[0] as usize)
        PureFS.printStr("al-pure: compiled "); PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files -> "); PureFS.printStr(outPath)
        PureFS.printStr(" ("); PureFS.printU32(bcur[0]); PureFS.printStr(" B LLVM-IR, ")
        PureFS.printU32(symCnt); PureFS.printStr(" symbols)\n")
        HeapBuf.free(bout)
        ok ? 0 : 4
    }

    private fun runEmitC(
        outPath: Str, fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>
    ) -> i32 {
        var pout: Span<u8> = HeapBuf.alloc(524_288)
        var bout: Span<u8> = HeapBuf.alloc(2_097_152)
        var pcur: Span<u32> = StackBuf.alloc_u32(32)
        var bcur: Span<u32> = StackBuf.alloc_u32(32)
        al_emit_c11_prelude(mut pout, mut pcur)
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize; let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize; let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize; let tC: usize = fileMeta[mBase +% 1] as usize
            let aO: usize = fileMeta[mBase +% 2] as usize; let aC: usize = fileMeta[mBase +% 3] as usize
            let eO: usize = fileMeta[mBase +% 4] as usize; let eC: usize = fileMeta[mBase +% 5] as usize
            let srcS: Span<u8> = srcPool[sOff..(sOff +% sLen)]
            let tokS: Span<u64> = tokPool[tO..(tO +% tC)]
            let astS: Span<u32> = astPool[aO..(aO +% aC)]
            let extS: Span<u32> = extPool[eO..(eO +% eC)]
            al1_emit_both(srcS, tokS, astS, extS, fileMeta[mBase +% 6], mut pout, mut pcur, mut bout, mut bcur)
        }
        let ok: bool = PureFS.writeFilePair(outPath, pout, countA: pcur[0] as usize, bout, countB: bcur[0] as usize)
        PureFS.printStr("al-pure: compiled "); PureFS.printU32(fileCount as u32)
        PureFS.printStr(" files -> "); PureFS.printStr(outPath)
        PureFS.printStr(" ("); PureFS.printU32(pcur[0] +% bcur[0]); PureFS.printStr(" B C11)\n")
        HeapBuf.free(pout); HeapBuf.free(bout)
        ok ? 0 : 4
    }

    private fun runPipeline(
        modeCode: u32, outPath: Str, optPasses: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>
    ) -> i32 {
        var tokPool: Span<u64> = HeapBuf.alloc_u64(327_680)
        var astPool: Span<u32> = HeapBuf.alloc_u32(1_310_720)
        var extPool: Span<u32> = HeapBuf.alloc_u32(655_360)
        var fileMeta: Span<u32> = StackBuf.alloc_u32(1024)
        var syms: Span<u64> = HeapBuf.alloc_u64(16_384)
        var symSt: Span<u32> = StackBuf.alloc_u32(4)
        let ok: bool = PureCli.parseAllFiles(
            fileCount: fileCount, order, srcPool, srcMeta,
            mut tokPool, mut astPool, mut extPool, mut fileMeta, mut syms, mut symSt
        )
        fileMeta[1023] = symSt[0]
        var rc: i32 = 3
        if ok {
            if modeCode == 2 || modeCode == 3 {
                rc = PureCli.runCheckOrVerify(isVerify: modeCode == 3, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, symCnt: symSt[0])
            } else if modeCode == 4 {
                rc = PureCli.runEmitLlvmText(outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms)
            } else if modeCode == 6 || modeCode == 7 || modeCode == 8 {
                rc = PureCli.runZeroTextBackend(modeCode: modeCode, outPath: outPath, optPasses: optPasses, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms)
            } else if modeCode == 5 {
                rc = PureCli.runEmitC(outPath: outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta)
            }
        }
        HeapBuf.free(tokPool); HeapBuf.free(astPool); HeapBuf.free(extPool); HeapBuf.free(syms)
        rc
    }

    private fun parseMode(_ modeStr: Str) -> u32 {
        if PureFS.strEquals(modeStr, "resolve") { return 1 }
        if PureFS.strEquals(modeStr, "check") { return 2 }
        if PureFS.strEquals(modeStr, "verify") { return 3 }
        if PureFS.strEquals(modeStr, "emit-llvm") { return 4 }
        if PureFS.strEquals(modeStr, "emit-c") { return 5 }
        if PureFS.strEquals(modeStr, "build-obj") { return 6 }
        if PureFS.strEquals(modeStr, "build") { return 7 }
        if PureFS.strEquals(modeStr, "test") || PureFS.strEquals(modeStr, "jit") { return 8 }
        0
    }

    private fun isOptFlag(_ arg: Str) -> bool {
        PureFS.strEquals(arg, "-O0") || PureFS.strEquals(arg, "-O2") || PureFS.strEquals(arg, "-O3")
    }

    private fun optPassFor(_ arg: Str) -> Str {
        if PureFS.strEquals(arg, "-O0") { return "" }
        if PureFS.strEquals(arg, "-O3") { return "default<O3>" }
        "default<O2>"
    }

    /// Runs the 100% pure-`al` compiler CLI driver.
    pub fun run(argc: i32, _ argv: Str) -> i32 {
        if argc < 3 {
            PureFS.printStr("usage: al_pure <resolve|check|verify|emit-llvm|emit-c|build-obj|build|test|jit> [--auto] [-O0|-O2|-O3] [-o out] <files...>\n")
            return 1
        }
        let modeCode: u32 = PureCli.parseMode(RawBuf.argv_at(argv, 1))
        if modeCode == 0 { PureFS.printStr("al-pure: unknown mode\n"); return 1 }
        var isAuto: bool = modeCode == 1
        var outPath: Str = "out.ll"
        var optPasses: Str = "default<O2>"
        var entryPath: Str = RawBuf.argv_at(argv, 2)
        var i: usize = 2
        let nArgs: usize = argc as usize
        for i < nArgs limit 128 {
            let arg: Str = RawBuf.argv_at(argv, i as u64)
            if PureFS.strEquals(arg, "--auto") { isAuto = true; i = i +% 1 }
            else if PureCli.isOptFlag(arg) { optPasses = PureCli.optPassFor(arg); i = i +% 1 }
            else if PureFS.strEquals(arg, "-o") && i +% 1 < nArgs { outPath = RawBuf.argv_at(argv, (i +% 1) as u64); i = i +% 2 }
            else { entryPath = arg; i = i +% 1 }
        }
        var pathPool: Span<u8> = HeapBuf.alloc(16_384)
        var pathOffs: Span<u32> = StackBuf.alloc_u32(128)
        var srcPool: Span<u8> = HeapBuf.alloc(2_097_152)
        var srcMeta: Span<u32> = StackBuf.alloc_u32(256)
        var order: Span<u32> = StackBuf.alloc_u32(128)
        let nFiles: usize = isAuto
            ? PureFS.discoverGraph(entryPath, mut pathPool, mut pathOffs, mut srcPool, mut srcMeta, mut order)
            : PureCli.loadExplicitFiles(argc: argc, argv, firstArg: 2, mut pathPool, mut pathOffs, mut srcPool, mut srcMeta, mut order)
        if nFiles == 0 { HeapBuf.free(pathPool); HeapBuf.free(srcPool); return 5 }
        var rc: i32 = 0
        if modeCode == 1 {
            for k in 0..nFiles {
                let pOff: usize = pathOffs[order[k] as usize] as usize
                let ps: Span<u8> = pathPool[pOff..pathPool.count]
                PureFS.printStr(ps.ptr); PureFS.printStr("\n")
            }
        } else {
            rc = PureCli.runPipeline(modeCode: modeCode, outPath: outPath, optPasses: optPasses, fileCount: nFiles, order, srcPool, srcMeta)
        }
        HeapBuf.free(pathPool); HeapBuf.free(srcPool)
        rc
    }
}

/// 100% pure-`al` native OS entry point (`main(argc, argv)` — ZERO C driver, ZERO Swift!).
pub fun main(_ argc: i32, _ argv: Str) -> i32 {
    PureCli.run(argc: argc, argv)
}
