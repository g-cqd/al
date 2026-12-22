/// 100% Pure-`al` Self-Hosted Compiler Executable (`al_pure`) (SH22–SH26).
/// ZERO Swift, ZERO C, ZERO `.ll` text, ZERO `clang`!
/// Modes: resolve|lint|check|verify|audit|doc|test|jit|run|build|build-obj|emit-llvm|emit-c|bench
mod compiler.driver.al_pure_cli_aux

use compiler.checker.check
use compiler.driver.al1_driver
use compiler.driver.al_pure_fs
use compiler.driver.al_pure_lint_dir
use compiler.driver.al_pure_llvm
use compiler.driver.al_pure_llvm_link
use compiler.driver.al_pure_llvm_opt
use compiler.driver.al_pure_par
use compiler.driver.al_pure_tools
use compiler.lint.linter
use compiler.semir.pipeline

/// Pure-`al` CLI orchestrator driving the 35-module self-hosted compiler without any C shim.
pub struct PureCliAux {
    /// Dispatches `al bench-suite <self|cmd|http> ...` by building `build/al-bench` if missing and running it.
    pub static fun dispatchBenchSuite(argc: i32, _ argv: Str) -> i32 {
        let alBin: Str = unsafe { UnsafeRawBuffer.argvAt(argv, 0) }
        var bArgv = Span<u64>(stack: 8)
        bArgv[0] = unsafe { UnsafeRawBuffer.pointerToU64(alBin) }
        bArgv[1] = unsafe { UnsafeRawBuffer.pointerToU64("build") }
        bArgv[2] = unsafe { UnsafeRawBuffer.pointerToU64("--auto") }
        bArgv[3] = unsafe { UnsafeRawBuffer.pointerToU64("-O3") }
        bArgv[4] = unsafe { UnsafeRawBuffer.pointerToU64("-o") }
        bArgv[5] = unsafe { UnsafeRawBuffer.pointerToU64("build/al-bench") }
        bArgv[6] = unsafe { UnsafeRawBuffer.pointerToU64("std/bench/cli.al") }
        bArgv[7] = 0
        if PureLlvmLink.spawnAndWait(alBin, bArgv) != 0 {
            return 2
        }
        var rArgv = Span<u64>(stack: 64)
        rArgv[0] = unsafe { UnsafeRawBuffer.pointerToU64("build/al-bench") }
        var o: usize = 1
        var i: i32 = 2
        while i < argc && o < 62 limit 64 {
            let a: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            rArgv[o] = unsafe { UnsafeRawBuffer.pointerToU64(a) }
            o +%= 1
            i +%= 1
        }
        rArgv[o] = 0
        PureLlvmLink.spawnAndWait("build/al-bench", rArgv)
    }

    pub static fun emitOptNotes(_ optFlags: u32) {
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

    pub static fun useParallelShards(modeCode: u32, fileCount: usize, optFlags: u32) -> bool {
        modeCode == 7 && fileCount >= 16 && (optFlags & 8) == 0 && (optFlags & 256) == 0 && (optFlags & 491_520) == 0
    }

    pub static fun isOptLevelFlag(_ arg: Str) -> bool {
        PureFS.strEquals(arg, "-O0") || PureFS.strEquals(arg, "-O1")
            || PureFS.strEquals(arg, "-O2") || PureFS.strEquals(arg, "-O3")
    }

    pub static fun isFeatureFlag(_ arg: Str) -> bool {
        PureFS.strEquals(arg, "--whole-program") || PureFS.strEquals(arg, "--opt-notes")
            || PureFS.strEquals(arg, "--split-secrets-dmp") || PureFS.strEquals(arg, "--certify-rup")
            || PureFS.strEquals(arg, "--check") || PureFS.strEquals(arg, "-i")
            || PureFS.strEquals(arg, "--in-place") || PureFS.strEquals(arg, "--cert-ct")
            || PureLlvmOpt.isSotaFlag(arg)
    }

    pub static fun isFlag(_ arg: Str) -> bool {
        PureFS.strEquals(arg, "--auto") || PureFS.strEquals(arg, "--single-thread")
            || PureFS.strEquals(arg, "--allow-legacy-naming")
            || PureCliAux.isOptLevelFlag(arg) || PureCliAux.isFeatureFlag(arg)
    }

    pub static fun recordOverloadAliasesInMap(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>,
        ownerTok: u32, fnNode: u32, start: u32, len: u32, fnMap: inout Span<u64>
    ) {
        let mOff = AstArena.nodeA(ast, fnNode) as usize
        if mOff +% 1 >= ext.count {
            return
        }
        let pOff = ext[mOff] as usize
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
                PureCliAux.putFnMapEntry(key: aKey, start: start, len: len, &fnMap)
            }
            k +%= 1
        }
    }

    pub static fun putFnMapEntry(key: u64, start: u32, len: u32, fnMap: inout Span<u64>) {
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

    pub static fun recordMethodName(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>,
        _ syms: Span<u64>, symCnt: u32, ownerTok: u32, fnNode: u32,
        fnMap: inout Span<u64>, fnBuf: inout Span<u8>, fnCur: inout Span<u32>
    ) {
        let fnTok: u32 = AstArena.nodeToken(ast, fnNode)
        let mOff = AstArena.nodeA(ast, fnNode) as usize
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
        PureCliAux.putFnMapEntry(key: key, start: start, len: len, &fnMap)
        if ovTag != 0 {
            PureCliAux.recordOverloadAliasesInMap(
                src, toks, ast, ext, ownerTok: ownerTok, fnNode: fnNode, start: start, len: len, &fnMap
            )
        }
    }

    pub static fun indexOneFileMethodNames(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>,
        _ syms: Span<u64>, symCnt: u32, modRoot: u32,
        fnMap: inout Span<u64>, fnBuf: inout Span<u8>, fnCur: inout Span<u32>
    ) {
        let dOff = AstArena.nodeA(ast, modRoot) as usize
        let dCnt = AstArena.nodeB(ast, modRoot) as usize
        for di in 0..dCnt {
            if dOff +% di >= ext.count {
                break
            }
            let d: u32 = ext[dOff +% di]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration() {
                let oTok: u32 = AstArena.nodeToken(ast, d)
                let mOff = AstArena.nodeA(ast, d) as usize
                let mCnt = AstArena.nodeB(ast, d) as usize
                for mi in 0..mCnt {
                    if mOff +% mi < ext.count && AstArena.nodeKind(ast, ext[mOff +% mi]) == AstKind.funDeclaration() {
                        PureCliAux.recordMethodName(src, toks, ast, ext, syms, symCnt: symCnt, ownerTok: oTok, fnNode: ext[mOff +% mi], &fnMap, &fnBuf, &fnCur)
                    }
                }
            }
        }
    }

    pub static fun indexTextMethodNames(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        _ syms: Span<u64>, fnMap: inout Span<u64>, fnBuf: inout Span<u8>, fnCur: inout Span<u32>
    ) {
        let symCnt: u32 = fileMeta[8199]
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let aO = fileMeta[mBase +% 2] as usize
            let eO = fileMeta[mBase +% 4] as usize
            PureCliAux.indexOneFileMethodNames(
                srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% (fileMeta[mBase +% 1] as usize))],
                astPool[aO..(aO +% (fileMeta[mBase +% 3] as usize))], extPool[eO..(eO +% (fileMeta[mBase +% 5] as usize))],
                syms, symCnt: symCnt, modRoot: fileMeta[mBase +% 6], &fnMap, &fnBuf, &fnCur
            )
        }
    }

    pub static fun setupTextFnMap(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>,
        _ syms: Span<u64>, fnMap: inout Span<u64>, fnBuf: inout Span<u8>, bcur: inout Span<u32>
    ) {
        var fnCur = Span<u32>(stack: 2)
        PureCliAux.indexTextMethodNames(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, &fnMap, &fnBuf, &fnCur)
        let mAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(fnMap.ptr) }
        let bAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(fnBuf.ptr) }
        bcur[12] = (mAddr & 0xFFFF_FFFF) as u32
        bcur[13] = (mAddr >> 32) as u32
        bcur[14] = (bAddr & 0xFFFF_FFFF) as u32
        bcur[15] = (bAddr >> 32) as u32
    }

    pub static fun finishEmitText(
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

    pub static fun runEmitText(
        t0: u64, isC11: bool, outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ astPool: Span<u32>,
        _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>
    ) -> i32 {
        var pout = Span<u8>.allocate(count: isC11 ? 2_097_152 : 16)
        var bout = Span<u8>.allocate(count: 16_777_216)
        var fnMap = Span<u64>.allocate(count: isC11 ? 8 : 8192)
        var fnBuf = Span<u8>.allocate(count: isC11 ? 8 : 65_536)
        var pcur = Span<u32>(stack: 32)
        var bcur = Span<u32>(stack: 32)
        let optFlags: u32 = fileMeta[8200]
        let symCnt: u32 = fileMeta[8199]
        bcur[10] = (((optFlags & 96) >> 5) & 3) | ((optFlags & 7) == 0 ? 256 : 0) | ((optFlags & 256) != 0 ? 512 : 0) | ((optFlags & 1024) != 0 ? 1024 : 0)
        PureCliAux.emitOptNotes(optFlags)
        if !isC11 {
            PureCliAux.setupTextFnMap(fileCount: fileCount, order, srcPool, srcMeta, tokPool, astPool, extPool, fileMeta, syms, &fnMap, &fnBuf, &bcur)
        }
        if isC11 {
            al_emit_c11_prelude(&pout, &pcur)
        }
        for idx in 0..fileCount {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            let aO = fileMeta[mBase +% 2] as usize
            let aC = fileMeta[mBase +% 3] as usize
            let eO = fileMeta[mBase +% 4] as usize
            let eC = fileMeta[mBase +% 5] as usize
            if isC11 {
                al1_emit_both(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], fileMeta[mBase +% 6], &pout, &pcur, &bout, &bcur)
            }
            else {
                bcur[11] = idx as u32
                let _em: usize = al1_emit_llvm(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], &bout, &bcur)
            }
        }
        let rc: i32 = PureCliAux.finishEmitText(t0: t0, isC11: isC11, outPath: outPath, fileCount: fileCount, pout, pcur, bout, bcur)
        fnMap.deallocate()
        fnBuf.deallocate()
        pout.deallocate()
        bout.deallocate()
        rc
    }

    pub static fun parseExecMode(_ modeStr: Str) -> u32 {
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
        if PureFS.strEquals(modeStr, "doc") {
            return 13
        }
        PureCliTools.parseToolMode(modeStr)
    }
    pub static fun parseMode(_ modeStr: Str) -> u32 {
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
        PureCliAux.parseExecMode(modeStr)
    }
    /// Maps feature flags (`--single-thread`, `--whole-program`, `--cert-ct`, etc.) into the CLI flag bitmask.
    pub static fun parseFeatureFlag(_ arg: Str, curFlags: u32) -> u32 {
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
        if PureFS.strEquals(arg, "--check") {
            return curFlags | 4096
        }
        if PureFS.strEquals(arg, "-i") || PureFS.strEquals(arg, "--in-place") {
            return curFlags | 8192
        }
        if PureFS.strEquals(arg, "--cert-ct") {
            return curFlags | 16_384
        }
        PureLlvmOpt.parseSotaFlag(arg, curFlags: curFlags)
    }

    pub static fun parseOptFlag(_ arg: Str, curFlags: u32) -> u32 {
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
        PureCliAux.parseFeatureFlag(arg, curFlags: curFlags)
    }
    pub static fun parseTargetFlag(_ val: Str, curFlags: u32) -> u32 {
        let base: u32 = curFlags & 0xFFFF_FF9F
        if PureFS.strEquals(val, "x86_64") || PureFS.strEquals(val, "x64") {
            return base | 32
        }
        if PureFS.strEquals(val, "wasm32") || PureFS.strEquals(val, "wasm") {
            return base | 64
        }
        base
    }
    pub static fun kindForMode(_ modeCode: u32) -> u32 {
        modeCode == 6 ? 0 : (modeCode == 7 ? 1 : (modeCode == 8 ? 2 : 3))
    }

    pub static fun isAutoDefault(_ modeCode: u32) -> u64 {
        modeCode == 1 || modeCode == 2 || modeCode == 3 || modeCode == 4 || modeCode == 5 ? 1 : 0
    }

    pub static fun parseCliArgs(argc: i32, _ argv: Str, modeCode: u32, parsed: inout Span<u64>) {
        var isAuto: u64 = PureCliAux.isAutoDefault(modeCode)
        var optFlags: u32 = 2
        var outAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64("out.ll") }
        var cacheAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        var entryAddr: u64 = unsafe { UnsafeRawBuffer.pointerToU64(unsafe { UnsafeRawBuffer.argvAt(argv, 2) }) }
        var i: usize = 2
        let nArgs = argc as usize
        for i < nArgs limit 1024 {
            let arg: Str = unsafe { UnsafeRawBuffer.argvAt(argv, i as u64) }
            if PureFS.strEquals(arg, "--auto") {
                isAuto = 1
                i +%= 1
            }
            else if PureCliAux.isFlag(arg) {
                optFlags = PureCliAux.parseOptFlag(arg, curFlags: optFlags)
                i +%= 1
            }
            else if (PureFS.strEquals(arg, "-o") || PureFS.strEquals(arg, "--query") || PureFS.strEquals(arg, "--filter")) && i +% 1 < nArgs {
                outAddr = unsafe { UnsafeRawBuffer.pointerToU64(unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }) }
                i +%= 2
            }
            else if PureFS.strEquals(arg, "--cache") && i +% 1 < nArgs {
                cacheAddr = unsafe { UnsafeRawBuffer.pointerToU64(unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }) }
                i +%= 2
            }
            else if PureFS.strEquals(arg, "--target") && i +% 1 < nArgs {
                optFlags = PureCliAux.parseTargetFlag(unsafe { UnsafeRawBuffer.argvAt(argv, (i +% 1) as u64) }, curFlags: optFlags)
                i +%= 2
            }
            else {
                entryAddr = unsafe { UnsafeRawBuffer.pointerToU64(arg) }
                i +%= 1
            }
        }
        parsed[0] = isAuto
        parsed[1] = optFlags as u64
        parsed[2] = outAddr
        parsed[3] = cacheAddr
        parsed[4] = entryAddr
    }

    /// Runs the 100% pure-`al` compiler CLI driver.

    pub static fun runBench(
        fileCount: usize, _ order: Span<u32>, _ srcPool: Span<u8>, _ srcMeta: Span<u32>,
        _ tokPool: Span<u64>, _ astPool: Span<u32>, _ extPool: Span<u32>, _ fileMeta: Span<u32>, _ syms: Span<u64>
    ) -> i32 {
        var binPool = Span<u64>.allocate(count: 4_194_304)
        var bcur = Span<u32>(stack: 32)
        let symCnt: u32 = fileMeta[8199]
        var totalBytes: u64 = 0
        for idx in 0..fileCount {
            totalBytes = totalBytes +% (srcMeta[(order[idx] as usize) *% 2 +% 1] as u64)
        }
        let t0: u64 = PureFS.nowNs()
        var wordsSink: u64 = 0
        for _iter in 0..100 {
            var bUsed: usize = 0
            for idx in 0..fileCount {
                let fi = order[idx] as usize
                let mBase: usize = idx *% 8
                let sOff = srcMeta[fi *% 2] as usize
                let sLen = srcMeta[fi *% 2 +% 1] as usize
                let tO = fileMeta[mBase] as usize
                let tC = fileMeta[mBase +% 1] as usize
                let aO = fileMeta[mBase +% 2] as usize
                let aC = fileMeta[mBase +% 3] as usize
                let eO = fileMeta[mBase +% 4] as usize
                let eC = fileMeta[mBase +% 5] as usize
                bcur[0] = 0
                var bSlice: Span<u64> = binPool[bUsed..binPool.count]
                bUsed = bUsed +% al1_emit_llvm_bin(srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], astPool[aO..(aO +% aC)], extPool[eO..(eO +% eC)], syms, symCnt, fileMeta[mBase +% 6], &bSlice, &bcur)
            }
            wordsSink +%= (bUsed as u64)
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
}

test "PureCliAux flag classifiers and parallel-shard policy behave accurately" {
    expect(PureCliAux.isOptLevelFlag("-O0") && PureCliAux.isOptLevelFlag("-O3") && !PureCliAux.isOptLevelFlag("-O9"))
    expect(PureCliAux.isFeatureFlag("--whole-program") && PureCliAux.isFeatureFlag("--cert-ct"))
    expect(PureCliAux.isFlag("-O2") && PureCliAux.isFlag("--auto") && !PureCliAux.isFlag("file.al"))
    expect(!PureCliAux.useParallelShards(modeCode: 5, fileCount: 1, optFlags: 0))
}
