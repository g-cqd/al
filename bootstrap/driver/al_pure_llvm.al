/// 100% Pure-`al` Zero-Text `LLVMBuild*` Backend, In-Process ORC LLJIT & Raw `/usr/bin/ld` Linker (SH23/SH24).
///
/// ZERO Swift, ZERO C, ZERO `al1_shim.c`, ZERO `al1_llvm_capi.h`, ZERO `.ll` text, ZERO `clang`!
/// Lazily `dlopen`s `libLLVM.dylib`, constructs verified LLVM IR directly in memory via `PureCapiRt`
/// + `PureCapiOps`, runs New Pass Manager (`default<O3>` / `default<O2>` / `-O0`), emits native ARM64
/// Mach-O `.o` via `LLVMTargetMachineEmitToFile` + links via `posix_spawn("/usr/bin/ld")`, OR executes
/// `test` / `jit` directly in-process via LLVM 23 ORC LLJIT!
mod bootstrap.driver.al_pure_llvm

use bootstrap.driver.al_pure_fs
use bootstrap.driver.al_pure_capi_rt
use bootstrap.driver.al_pure_capi_ops

native fun dlopen(_ path: Str, _ mode: i32) -> Str
native fun dlsym(_ handle: Str, _ symbol: Str) -> Str
native fun posix_spawn(_ pidOut: Str, _ path: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str) -> i32
native fun waitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32
native fun unlink(_ path: Str) -> i32

/// Pure-`al` zero-text LLVM 23 backend: direct `LLVMBuild*`, ORC LLJIT, `.o` codegen & `ld_prime`.
pub struct PureLlvm {
    private fun openLibLlvm() -> Str {
        let h1: Str = dlopen("/opt/homebrew/opt/llvm/lib/libLLVM.dylib", 1)
        if RawBuf.ptr_to_u64(h1) != 0 { return h1 }
        let h2: Str = dlopen("/usr/local/opt/llvm/lib/libLLVM.dylib", 1)
        if RawBuf.ptr_to_u64(h2) != 0 { return h2 }
        dlopen("libLLVM.dylib", 1)
    }

    private fun initAArch64(_ lib: Str) {
        let _i0: u64 = RawBuf.call0(dlsym(lib, "LLVMInitializeAArch64TargetInfo"))
        let _i1: u64 = RawBuf.call0(dlsym(lib, "LLVMInitializeAArch64Target"))
        let _i2: u64 = RawBuf.call0(dlsym(lib, "LLVMInitializeAArch64TargetMC"))
        let _i3: u64 = RawBuf.call0(dlsym(lib, "LLVMInitializeAArch64AsmPrinter"))
        let _i4: u64 = RawBuf.call0(dlsym(lib, "LLVMInitializeAArch64AsmParser"))
    }

    private fun runOptPasses(_ lib: Str, modVal: u64, tmVal: u64, _ passes: Str) -> bool {
        if RawBuf.str_byte(passes, at: 0) == 0 { return true }
        let pbo: u64 = RawBuf.call0(dlsym(lib, "LLVMCreatePassBuilderOptions"))
        let err: u64 = RawBuf.call4(
            dlsym(lib, "LLVMRunPasses"), modVal, RawBuf.ptr_to_u64(passes), tmVal, pbo
        )
        let _dp: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposePassBuilderOptions"), pbo)
        if err != 0 {
            let msg: u64 = RawBuf.call1(dlsym(lib, "LLVMGetErrorMessage"), err)
            PureFS.printStr("al-pure-llvm: LLVMRunPasses failed: ")
            if msg != 0 {
                PureFS.printStr(RawBuf.u64_to_ptr(msg))
                let _dm: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposeErrorMessage"), msg)
            }
            PureFS.printStr("\n")
            return false
        }
        true
    }

    /// Builds a verified in-memory `LLVMModuleRef` directly from binary IR pools (ZERO `.ll` text!).
    private fun buildBinModule(
        _ lib: Str, ctx: u64, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>, totalTests: u32, isJit: bool
    ) -> u64 {
        var api: Span<u64> = StackBuf.alloc_u64(64)
        if !PureCapiRt.loadApi(lib, mut api) { PureFS.printStr("al-pure-llvm: C-API symbol load failed\n"); return 0 }
        let modVal: u64 = RawBuf.call2(RawBuf.u64_to_ptr(api[0]), RawBuf.ptr_to_u64("al_pure_bin"), ctx)
        var ct: Span<u64> = StackBuf.alloc_u64(24)
        PureCapiRt.initModule(api, ctx: ctx, modVal: modVal, mut ct)
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize; let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize; let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize; let tC: usize = fileMeta[mBase +% 1] as usize
            let bO: usize = binMeta[idx *% 2] as usize; let bW: usize = binMeta[idx *% 2 +% 1] as usize
            PureCapiOps.declareFileFns(api, ct, srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], binPool[bO..(bO +% bW)])
        }
        var vregs: Span<u64> = HeapBuf.alloc_u64(8192)
        var bbs: Span<u64> = HeapBuf.alloc_u64(2048)
        var cpool: Span<u32> = HeapBuf.alloc_u32(2048)
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize; let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize; let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize; let tC: usize = fileMeta[mBase +% 1] as usize
            let bO: usize = binMeta[idx *% 2] as usize; let bW: usize = binMeta[idx *% 2 +% 1] as usize
            PureCapiOps.emitFileBodies(api, ct, srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], binPool[bO..(bO +% bW)], mut vregs, mut bbs, mut cpool)
        }
        HeapBuf.free(vregs); HeapBuf.free(bbs); HeapBuf.free(cpool)
        if totalTests > 0 {
            PureCapiRt.emitTestMain(api, ct, totalTests: totalTests, isJit ? "__al_jit_entry" : "main")
        }
        let _db: u64 = RawBuf.call1(RawBuf.u64_to_ptr(api[2]), ct[19])
        var vMsg: Span<u64> = StackBuf.alloc_u64(2)
        let vrc: u64 = RawBuf.call3(RawBuf.u64_to_ptr(api[62]), modVal, 2, RawBuf.ptr_to_u64(vMsg.ptr))
        if (vrc & 0xFFFF_FFFF) != 0 {
            PureFS.printStr("al-pure-llvm: LLVMVerifyModule failed:\n")
            if vMsg[0] != 0 {
                PureFS.printStr(RawBuf.u64_to_ptr(vMsg[0])); PureFS.printStr("\n")
                let _dm: u64 = RawBuf.call1(RawBuf.u64_to_ptr(api[63]), vMsg[0])
            }
            return 0
        }
        modVal
    }

    private fun emitModToObj(_ lib: Str, modVal: u64, _ optPasses: Str, _ outObj: Str) -> i32 {
        let triple: u64 = RawBuf.ptr_to_u64("arm64-apple-macosx14.0.0")
        var tgtSlot: Span<u64> = StackBuf.alloc_u64(2); var errSlot: Span<u64> = StackBuf.alloc_u64(2)
        let trc: u64 = RawBuf.call3(
            dlsym(lib, "LLVMGetTargetFromTriple"), triple, RawBuf.ptr_to_u64(tgtSlot.ptr), RawBuf.ptr_to_u64(errSlot.ptr)
        )
        if (trc & 0xFFFF_FFFF) != 0 { PureFS.printStr("al-pure-llvm: target lookup failed\n"); return 22 }
        let tm: u64 = RawBuf.call7(
            dlsym(lib, "LLVMCreateTargetMachine"), tgtSlot[0], triple, RawBuf.ptr_to_u64("generic"), RawBuf.ptr_to_u64(""), 3, 2, 0
        )
        let td: u64 = RawBuf.call1(dlsym(lib, "LLVMCreateTargetDataLayout"), tm)
        let dl: u64 = RawBuf.call1(dlsym(lib, "LLVMCopyStringRepOfTargetData"), td)
        let _st: u64 = RawBuf.call2(dlsym(lib, "LLVMSetTarget"), modVal, triple)
        let _sd: u64 = RawBuf.call2(dlsym(lib, "LLVMSetDataLayout"), modVal, dl)
        let _dm1: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposeMessage"), dl)
        if !PureLlvm.runOptPasses(lib, modVal: modVal, tmVal: tm, optPasses) {
            let _dtm0: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposeTargetMachine"), tm)
            return 23
        }
        let erc: u64 = RawBuf.call5(
            dlsym(lib, "LLVMTargetMachineEmitToFile"), tm, modVal, RawBuf.ptr_to_u64(outObj), 1, RawBuf.ptr_to_u64(errSlot.ptr)
        )
        let _dtm: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposeTargetMachine"), tm)
        if (erc & 0xFFFF_FFFF) != 0 { PureFS.printStr("al-pure-llvm: emit object failed\n"); return 24 }
        0
    }

    private fun runModOrcJit(_ lib: Str, ctx: u64, modVal: u64, hasTests: bool) -> i32 {
        var jitSlot: Span<u64> = StackBuf.alloc_u64(2)
        if RawBuf.call2(dlsym(lib, "LLVMOrcCreateLLJIT"), RawBuf.ptr_to_u64(jitSlot.ptr), 0) != 0 {
            PureFS.printStr("al-pure-jit: LLVMOrcCreateLLJIT failed\n"); return 25
        }
        let jit: u64 = jitSlot[0]
        let jd: u64 = RawBuf.call1(dlsym(lib, "LLVMOrcLLJITGetMainJITDylib"), jit)
        let tsc: u64 = RawBuf.call1(dlsym(lib, "LLVMOrcCreateNewThreadSafeContextFromLLVMContext"), ctx)
        let tsm: u64 = RawBuf.call2(dlsym(lib, "LLVMOrcCreateNewThreadSafeModule"), modVal, tsc)
        if RawBuf.call3(dlsym(lib, "LLVMOrcLLJITAddLLVMIRModule"), jit, jd, tsm) != 0 {
            PureFS.printStr("al-pure-jit: AddLLVMIRModule failed\n")
            let _dj0: u64 = RawBuf.call1(dlsym(lib, "LLVMOrcDisposeLLJIT"), jit)
            return 26
        }
        let gp: u64 = RawBuf.call1(dlsym(lib, "LLVMOrcLLJITGetGlobalPrefix"), jit) & 0xFF
        var genSlot: Span<u64> = StackBuf.alloc_u64(2)
        if RawBuf.call4(dlsym(lib, "LLVMOrcCreateDynamicLibrarySearchGeneratorForProcess"), RawBuf.ptr_to_u64(genSlot.ptr), gp, 0, 0) == 0 {
            let _ag: u64 = RawBuf.call2(dlsym(lib, "LLVMOrcJITDylibAddGenerator"), jd, genSlot[0])
        }
        let entry: Str = hasTests ? "__al_jit_entry" : "main"
        var mainAddr: Span<u64> = StackBuf.alloc_u64(2)
        if RawBuf.call3(dlsym(lib, "LLVMOrcLLJITLookup"), jit, RawBuf.ptr_to_u64(mainAddr.ptr), RawBuf.ptr_to_u64(entry)) != 0 {
            PureFS.printStr("al-pure-jit: Lookup failed\n")
            let _dj1: u64 = RawBuf.call1(dlsym(lib, "LLVMOrcDisposeLLJIT"), jit)
            return 27
        }
        let ret: i32 = (RawBuf.call0(RawBuf.u64_to_ptr(mainAddr[0])) & 0xFFFF_FFFF) as i32
        let _dj: u64 = RawBuf.call1(dlsym(lib, "LLVMOrcDisposeLLJIT"), jit)
        ret
    }

    private fun findMacOSSdk() -> Str {
        let p1: Str = "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk"
        let fd1: i32 = open(p1, 0, 0)
        if (fd1 as u32) < 0x8000_0000 { let _c1: i32 = close(fd1); return p1 }
        "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    }

    /// Links a native ARM64 Mach-O `.o` file into a standalone executable via raw `/usr/bin/ld` (`ld_prime`).
    pub fun linkMachO(_ objPath: Str, _ outExe: Str) -> i32 {
        let sdk: Str = PureLlvm.findMacOSSdk()
        var args: Span<u64> = StackBuf.alloc_u64(16)
        args[0] = RawBuf.ptr_to_u64("/usr/bin/ld"); args[1] = RawBuf.ptr_to_u64("-arch"); args[2] = RawBuf.ptr_to_u64("arm64")
        args[3] = RawBuf.ptr_to_u64("-platform_version"); args[4] = RawBuf.ptr_to_u64("macos")
        args[5] = RawBuf.ptr_to_u64("14.0"); args[6] = RawBuf.ptr_to_u64("14.0")
        args[7] = RawBuf.ptr_to_u64("-syslibroot"); args[8] = RawBuf.ptr_to_u64(sdk)
        args[9] = RawBuf.ptr_to_u64("-lSystem"); args[10] = RawBuf.ptr_to_u64("-o")
        args[11] = RawBuf.ptr_to_u64(outExe); args[12] = RawBuf.ptr_to_u64(objPath); args[13] = 0
        var emptyEnv: Span<u64> = StackBuf.alloc_u64(2); emptyEnv[0] = 0
        var pidBuf: Span<u32> = StackBuf.alloc_u32(2); var statusBuf: Span<u32> = StackBuf.alloc_u32(2)
        let nullPtr: Str = RawBuf.u64_to_ptr(0)
        if posix_spawn(pidBuf.ptr, "/usr/bin/ld", nullPtr, nullPtr, args.ptr, emptyEnv.ptr) != 0 {
            PureFS.printStr("al-pure-ld: posix_spawn failed\n"); return 30
        }
        let _wp: i32 = waitpid(pidBuf[0] as i32, statusBuf.ptr, 0)
        statusBuf[0] == 0 ? 0 : 31
    }

    /// Compiles binary IR pools directly via zero-text `LLVMBuild*`:
    /// `kind == 0`: emit `.o`; `kind == 1`: emit `.o` + link Mach-O executable; `kind == 2`: run ORC LLJIT!
    pub fun executeBinBackend(
        kind: u32, _ optPasses: Str, _ outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>, totalTests: u32
    ) -> i32 {
        let lib: Str = PureLlvm.openLibLlvm()
        if RawBuf.ptr_to_u64(lib) == 0 { PureFS.printStr("al-pure-llvm: cannot dlopen libLLVM.dylib\n"); return 20 }
        PureLlvm.initAArch64(lib)
        let ctx: u64 = RawBuf.call0(dlsym(lib, "LLVMContextCreate"))
        let modVal: u64 = PureLlvm.buildBinModule(
            lib, ctx: ctx, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: totalTests, isJit: kind == 2
        )
        if modVal == 0 { let _dc0: u64 = RawBuf.call1(dlsym(lib, "LLVMContextDispose"), ctx); return 21 }
        if kind == 2 { return PureLlvm.runModOrcJit(lib, ctx: ctx, modVal: modVal, hasTests: totalTests > 0) }
        var objBuf: Span<u8> = StackBuf.alloc(512)
        var targetObj: Str = outPath
        if kind == 1 {
            let n: usize = PureFS.strLength(outPath); var p: usize = 0
            for i in 0..n { if p +% 4 < objBuf.count { objBuf[p] = RawBuf.str_byte(outPath, at: i as u64); p = p +% 1 } }
            if p +% 3 <= objBuf.count { objBuf[p] = 46; objBuf[p +% 1] = 111; objBuf[p +% 2] = 0 }
            targetObj = objBuf.ptr
        }
        let orc: i32 = PureLlvm.emitModToObj(lib, modVal: modVal, optPasses, targetObj)
        let _dmd: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposeModule"), modVal)
        let _dctx: u64 = RawBuf.call1(dlsym(lib, "LLVMContextDispose"), ctx)
        if orc != 0 || kind == 0 { return orc }
        let lrc: i32 = PureLlvm.linkMachO(targetObj, outPath)
        let _u: i32 = unlink(targetObj)
        lrc
    }
}
