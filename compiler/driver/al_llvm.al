/// 100% `al` Zero-Text `LLVMBuild*` Backend, In-Process ORC LLJIT & Raw `/usr/bin/ld` Linker.
mod compiler.driver.al_llvm

use compiler.driver.al_capi_fnmap
use compiler.driver.al_capi_ops
use compiler.driver.al_capi_rt
use compiler.driver.al_capi_rt_core
use compiler.driver.al_emit_llvm
use compiler.driver.al_fs
use compiler.driver.al_link_args
use compiler.driver.al_llvm_link
use compiler.driver.al_llvm_opt
use compiler.driver.al_paths
use compiler.driver.al_pkg

extern "C" {
    fun dlopen(_ path: Str, _ mode: i32) -> Str
    fun dlsym(_ handle: Str, _ symbol: Str) -> Str
    fun dlclose(_ handle: Str) -> i32
    fun getenv(_ name: Str) -> Str
    fun posix_spawn(_ pidOut: Str, _ path: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str) -> i32
    fun waitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32
    fun unlink(_ path: Str) -> i32
}

/// `al` zero-text LLVM 23 backend: direct `LLVMBuild*`, ORC LLJIT, `.o` codegen & `ld_prime`.
pub struct DriverLlvm {
    private static fun tryOpenValidLlvm(_ path: Str) -> Str {
        let flags: i32 = Target.os == .linux ? 257 : 9
        let h: Str = dlopen(path, flags)
        let hAddr: u64 = h
        if hAddr == 0 { return h }
        let sym: Str = dlsym(h, "LLVMContextCreate")
        let symAddr: u64 = sym
        if symAddr != 0 { return h }
        let _c: i32 = dlclose(h)
        let z: u64 = 0
        let nullS: Str = z
        nullS
    }
    private static fun openLibLlvmLinux() -> Str {
        let l0: Str = DriverLlvm.tryOpenValidLlvm("/usr/lib/llvm-20/lib/libLLVM-20.so")
        if l0 as u64 != 0 { return l0 }
        let l1: Str = DriverLlvm.tryOpenValidLlvm("/usr/lib/llvm-20/lib/libLLVM.so")
        if l1 as u64 != 0 { return l1 }
        let l2: Str = DriverLlvm.tryOpenValidLlvm("/usr/lib/llvm-19/lib/libLLVM.so")
        if l2 as u64 != 0 { return l2 }
        let l3: Str = DriverLlvm.tryOpenValidLlvm("/usr/lib/llvm-18/lib/libLLVM-18.so")
        if l3 as u64 != 0 { return l3 }
        let l4: Str = DriverLlvm.tryOpenValidLlvm("/usr/lib/llvm-18/lib/libLLVM.so")
        if l4 as u64 != 0 { return l4 }
        DriverLlvm.tryOpenValidLlvm("libLLVM.so")
    }

    private static fun openLibLlvmDarwin() -> Str {
        let h0: Str = DriverLlvm.tryOpenValidLlvm("/opt/homebrew/opt/llvm@23/lib/libLLVM.dylib")
        if h0 as u64 != 0 { return h0 }
        let h1: Str = DriverLlvm.tryOpenValidLlvm("/opt/homebrew/opt/llvm/lib/libLLVM.dylib")
        if h1 as u64 != 0 { return h1 }
        let h2: Str = DriverLlvm.tryOpenValidLlvm("/usr/local/opt/llvm/lib/libLLVM.dylib")
        if h2 as u64 != 0 { return h2 }
        DriverLlvm.tryOpenValidLlvm("libLLVM.dylib")
    }

    /// Lazily loads `libLLVM.dylib` (macOS) or `libLLVM.so` (Linux) from env, relocatable prefix, Homebrew, or system paths.
    /// Verifies `LLVMContextCreate` is exported so non-LLVM libraries cannot crash downstream `dlsym` calls.
    pub static fun openLibLlvm() -> Str {
        let envLib: Str = getenv("AL_LLVM_LIB")
        if (envLib as u64) != 0 && (envLib as *u8)[0] != 0 {
            return DriverLlvm.tryOpenValidLlvm(envLib)
        }
        var exeDir = Span<u8>(stack: 1024)
        let dLen: usize = DriverPaths.resolveExeDir(&exeDir)
        if dLen > 0 && dLen +% 32 < exeDir.count {
            let rel: Str = Target.os == .linux ? "/../lib/libLLVM.so" : "/../lib/libLLVM.dylib"
            let _end: usize = DriverFS.copyStr(rel, &exeDir, at: dLen)
            let r0: Str = DriverLlvm.tryOpenValidLlvm(exeDir.ptr)
            if r0 as u64 != 0 {
                return r0
            }
        }
        Target.os == .linux ? DriverLlvm.openLibLlvmLinux() : DriverLlvm.openLibLlvmDarwin()
    }

    /// Initializes LLVM AArch64 target info, codegen, MC, asm printer, and asm parser (call once on main thread).
    pub static fun initAArch64(_ lib: Str) {
        let _i0: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64TargetInfo")) }
        let _i1: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64Target")) }
        let _i2: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64TargetMC")) }
        let _i3: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64AsmPrinter")) }
        let _i4: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64AsmParser")) }
    }

    /// Initializes target backend (`0` = host arch, `1` = x86_64/x86, `2` = wasm32, `subTgt` `4` = i686, `5..6` = riscv64/RVV).
    pub static fun initTargetSpec(_ lib: Str, targetCode: u32, subTgt: u32) {
        if subTgt == 5 || subTgt == 6 { DriverLlvmLink.initRiscv(lib)
            return }
        if targetCode == 1 || subTgt == 4 || (targetCode == 0 && subTgt == 0 && Target.arch == .x86_64) { DriverLlvmLink.initX86OrWasm(lib, isX86: true)
            return }
        if targetCode == 2 { DriverLlvmLink.initX86OrWasm(lib, isX86: false)
            return }
        DriverLlvm.initAArch64(lib)
    }

    /// Initializes target backend (`0` = host arch, `1` = x86_64/AVX2, `2` = wasm32/SIMD128).
    pub static fun initTarget(_ lib: Str, targetCode: u32) { DriverLlvm.initTargetSpec(lib, targetCode: targetCode, subTgt: 0) }
    /// Maps optimization level (`0..3`) to the LLVM New Pass Manager pipeline string.
    pub static fun optPassForLevel(_ optLevel: u32) -> Str { DriverLlvmOpt.optPassForLevel(optLevel) }

    private static fun verifyModule(_ api: Span<u64>, modVal: u64) -> bool {
        var vMsg = Span<u64>(stack: 2)
        if (unsafe { UnsafeRawBuffer.call3(api[62] as Str, modVal, 2, vMsg.rawPtr as u64) } & 0xFFFF_FFFF) == 0 { return true }
        DriverFS.printStr("al llvm: LLVMVerifyModule failed:\n")
        if vMsg[0] != 0 { DriverFS.printStr(vMsg[0] as Str)
            DriverFS.printStr("\n")
            let _dm: u64 = unsafe { UnsafeRawBuffer.call1(api[63] as Str, vMsg[0]) } }
        false
    }
    private static fun resolveSubTgt(optLevel: u32) -> u32 { (((optLevel >> 5) & 3) != 0 || ((optLevel >> 24) & 7) != 0) ? ((optLevel >> 24) & 7) : (((optLevel >> 30) & 3) == 3 ? 1 : 0) }
    /// Creates a reusable `(tm, triple, dl)` tuple for compiling multiple units on one worker thread.
    pub static fun createWorkerBackend(_ lib: Str, optLevel: u32, outCtx: inout Span<u64>) -> bool {
        let tgtCode: u32 = (optLevel >> 5) & 3
        let subTgt: u32 = DriverLlvm.resolveSubTgt(optLevel: optLevel)
        let applePlat: u32 = (optLevel >> 30) & 3
        let level: u32 = optLevel & 7
        let triple: u64 = DriverLlvmLink.tripleForSpec(tgtCode: tgtCode, subTgt: subTgt, applePlat: applePlat)
        var tgtSlot = Span<u64>(stack: 2)
        var errSlot = Span<u64>(stack: 2)
        let trc: u64 = unsafe { UnsafeRawBuffer.call3(dlsym(lib, "LLVMGetTargetFromTriple"), triple, tgtSlot.rawPtr as u64, errSlot.rawPtr as u64) }
        if (trc & 0xFFFF_FFFF) != 0 {
            return false
        }
        let tm: u64 = DriverLlvm.createTargetMachine(lib, tgt: tgtSlot[0], triple: triple, tgtCode: tgtCode, subTgt: subTgt, level: level)
        let td: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMCreateTargetDataLayout"), tm) }
        outCtx[0] = tm
        outCtx[1] = triple
        outCtx[2] = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMCopyStringRepOfTargetData"), td) }
        outCtx[3] = (dlsym(lib, "LLVMSetTarget")) as u64
        outCtx[4] = (dlsym(lib, "LLVMSetDataLayout")) as u64
        outCtx[5] = (dlsym(lib, "LLVMTargetMachineEmitToFile")) as u64
        true
    }

    /// Disposes reusable worker backend `(tm, dl)`.
    pub static fun disposeWorkerBackend(_ lib: Str, _ wCtx: Span<u64>) {
        if wCtx[2] != 0 { let _d1: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeMessage"), wCtx[2]) } }
        if wCtx[0] != 0 { let _d0: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeTargetMachine"), wCtx[0]) } }
    }

    private static fun disposeBackendIf(_ lib: Str, hasBe: bool, _ wCtx: Span<u64>) { if hasBe { DriverLlvm.disposeWorkerBackend(lib, wCtx) } }

    /// Stamps target triple and `DataLayout` onto `modVal` before IR construction so LLVM emits ABI-aligned (`align 8`) loads/stores.
    pub static fun applyModuleTargetData(_ wCtx: Span<u64>, modVal: u64) {
        if wCtx.count >= 5 {
            if wCtx[1] != 0 && wCtx[3] != 0 { let _st: u64 = unsafe { UnsafeRawBuffer.call2(wCtx[3] as Str, modVal, wCtx[1]) } }
            if wCtx[2] != 0 && wCtx[4] != 0 { let _sd: u64 = unsafe { UnsafeRawBuffer.call2(wCtx[4] as Str, modVal, wCtx[2]) } }
        }
    }

    /// Optimizes and emits `modVal` reusing an existing worker `(tm, triple, dl)`; writes `.bc` when bit 27 (`--emit-bc`) is set.
    pub static fun emitModToObjWithBackend(_ lib: Str, _ wCtx: Span<u64>, modVal: u64, optLevel: u32, _ outObj: Str) -> i32 {
        var errSlot = Span<u64>(stack: 2)
        DriverLlvm.applyModuleTargetData(wCtx, modVal: modVal)
        if !DriverLlvmOpt.runOptPasses(lib, modVal: modVal, tmVal: wCtx[0], optLevel: optLevel, DriverLlvmOpt.optPassForSpec(optLevel)) {
            return 23
        }
        if (optLevel & 0x0800_0000) != 0 { return DriverLlvmLink.writeBitcodeToFile(lib, modVal: modVal, optLevel: optLevel, outObj) }
        let erc: u64 = unsafe { UnsafeRawBuffer.call5(wCtx[5] as Str, wCtx[0], modVal, outObj as u64, 1, errSlot.rawPtr as u64) }
        (erc & 0xFFFF_FFFF) != 0 ? 24 : 0
    }

    /// Builds a verified in-memory `LLVMModuleRef` for files `[fStart..fEnd)` reusing a pre-loaded `api` table & `wCtx` DataLayout.
    pub static fun buildShardModuleWithApi(
        _ api: Span<u64>, _ wCtx: Span<u64>, ctx: u64, _ cfg: Span<u32>, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>
    ) -> u64 {
        let modVal: u64 = unsafe { UnsafeRawBuffer.call2(api[0] as Str, "al_bin" as u64, ctx) }
        DriverLlvm.applyModuleTargetData(wCtx, modVal: modVal)
        var ct = Span<u64>(stack: 60)
        DriverCapiRt.initModule(api, ctx: ctx, modVal: modVal, shardMode: cfg[3] | ((cfg[5] & 252) << 2), &ct)
        var fnMap = Span<u64>.allocate(count: 32_768)
        ct[31] = fnMap.rawPtr as u64
        let fStart = cfg[1] as usize
        let fEnd = cfg[2] as usize
        let renameMain: bool = (cfg[5] & 2) != 0
        DriverCapiFnMap.declareShardFiles(api, ct, cfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta)
        var vregs = Span<u64>.allocate(count: 8192)
        var bbs = Span<u64>.allocate(count: 2048)
        var cpool = Span<u32>.allocate(count: 16_384)
        var phis = Span<u64>.allocate(count: 1024)
        for idx in fStart..fEnd {
            let fi = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff = srcMeta[fi *% 2] as usize
            let sLen = srcMeta[fi *% 2 +% 1] as usize
            let tO = fileMeta[mBase] as usize
            let tC = fileMeta[mBase +% 1] as usize
            let bO = binMeta[idx *% 2] as usize
            let bW = binMeta[idx *% 2 +% 1] as usize
            DriverCapiOps.emitFileBodies(api, &ct, srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], binPool[bO..(bO +% bW)], renameMain: renameMain, &vregs, &bbs, &cpool, &phis)
        }
        vregs.deallocate()
        bbs.deallocate()
        cpool.deallocate()
        phis.deallocate()
        fnMap.deallocate()
        if cfg[4] > 0 && cfg[3] != 2 { DriverCapiRt.emitTestMain(api, ct, totalTests: cfg[4], (cfg[5] & 1) != 0 ? "__al_jit_entry" : "main") }
        let _db: u64 = unsafe { UnsafeRawBuffer.call1(api[2] as Str, ct[19]) }
        if ct[22] != 0 { return 0 }
        if cfg[6] == 0 { DriverLlvmOpt.pruneDeadModuleFns(api, modVal: modVal) }
        DriverLlvm.verifyModule(api, modVal: modVal) ? modVal : 0
    }

    /// Builds a verified in-memory `LLVMModuleRef` for files `[fStart..fEnd)` with target `DataLayout` stamped pre-IR.
    pub static fun buildShardModule(
        _ lib: Str, _ wCtx: Span<u64>, ctx: u64, _ cfg: Span<u32>, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>
    ) -> u64 {
        var api = Span<u64>(stack: 122)
        if !DriverCapiRt.loadApi(lib, &api) {
            DriverFS.printStr("al llvm: C-API symbol load failed\n")
            return 0
        }
        DriverLlvm.buildShardModuleWithApi(api, wCtx, ctx: ctx, cfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta)
    }

    private static fun resolveHostCpuPtr(hostCpu: u64) -> u64 {
        let fallbackCpu: Str = Target.os == .linux ? "generic" : "apple-m1"
        let isVirtMac: bool = Target.os == .macOS && Target.arch == .arm64 && DriverFS.strEquals(hostCpu as Str, "generic")
        (hostCpu == 0 || (hostCpu as *u8)[0] == 0 || isVirtMac) ? fallbackCpu as u64 : hostCpu
    }

    private static fun createHostTargetMachine(_ lib: Str, tgt: u64, triple: u64, cgOpt: u64, reloc: u64) -> u64 {
        let hcFn: Str = dlsym(lib, "LLVMGetHostCPUName")
        let hfFn: Str = dlsym(lib, "LLVMGetHostCPUFeatures")
        let hostCpu: u64 = (hcFn as u64) != 0 ? unsafe { UnsafeRawBuffer.call0(hcFn) } : 0
        let hostFeat: u64 = (hfFn as u64) != 0 ? unsafe { UnsafeRawBuffer.call0(hfFn) } : 0
        let cpuPtr: u64 = DriverLlvm.resolveHostCpuPtr(hostCpu: hostCpu)
        let featPtr: u64 = hostFeat != 0 ? hostFeat : "" as u64
        let tm: u64 = unsafe { UnsafeRawBuffer.call7(dlsym(lib, "LLVMCreateTargetMachine"), tgt, triple, cpuPtr, featPtr, cgOpt, reloc, 0) }
        let disp: Str = dlsym(lib, "LLVMDisposeMessage")
        if hostCpu != 0 { let _dc: u64 = unsafe { UnsafeRawBuffer.call1(disp, hostCpu) } }
        if hostFeat != 0 { let _df: u64 = unsafe { UnsafeRawBuffer.call1(disp, hostFeat) } }
        tm
    }

    private static fun createTargetMachine(_ lib: Str, tgt: u64, triple: u64, tgtCode: u32, subTgt: u32, level: u32) -> u64 {
        let cgOpt = (level <= 3 ? level : 2) as u64
        let reloc: u64 = (tgtCode == 2 && subTgt == 0) ? 0 : 2
        if tgtCode != 0 || subTgt != 0 {
            return unsafe { UnsafeRawBuffer.call7(
                    dlsym(lib, "LLVMCreateTargetMachine"), tgt, triple,
                    (DriverLlvmLink.cpuForSpec(tgtCode: tgtCode, subTgt: subTgt)) as u64,
                    (DriverLlvmLink.featuresForSpec(tgtCode: tgtCode, subTgt: subTgt)) as u64,
                    cgOpt, reloc, 0
                ) }
        }
        DriverLlvm.createHostTargetMachine(lib, tgt: tgt, triple: triple, cgOpt: cgOpt, reloc: reloc)
    }

    /// Optimizes `modVal` at `optLevel` (`optSpec = (targetCode << 5) | optLevel`) and emits `outObj`.
    pub static fun emitModToObj(_ lib: Str, modVal: u64, optLevel: u32, _ outObj: Str) -> i32 {
        var wCtx = Span<u64>(stack: 6)
        if !DriverLlvm.createWorkerBackend(lib, optLevel: optLevel, &wCtx) {
            DriverFS.printStr("al llvm: target lookup failed\n")
            return 22
        }
        let rc: i32 = DriverLlvm.emitModToObjWithBackend(lib, wCtx, modVal: modVal, optLevel: optLevel, outObj)
        DriverLlvm.disposeWorkerBackend(lib, wCtx)
        rc
    }

    private static fun runModOrcJit(_ lib: Str, ctx: u64, preTsc: u64, modVal: u64, optLevel: u32, _ entryName: Str, _ fileMeta: Span<u32>) -> i32 {
        var jitSlot = Span<u64>(stack: 2)
        if unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMOrcCreateLLJIT"), jitSlot.rawPtr as u64, 0) } != 0 { DriverFS.printStr("al jit: LLVMOrcCreateLLJIT failed\n")
            return 25 }
        let jit: u64 = jitSlot[0]
        let getDlFn: Str = dlsym(lib, "LLVMOrcLLJITGetDataLayoutStr")
        let setDlFn: Str = dlsym(lib, "LLVMSetDataLayout")
        if getDlFn as u64 != 0 && setDlFn as u64 != 0 {
            let jitDl: u64 = unsafe { UnsafeRawBuffer.call1(getDlFn, jit) }
            if jitDl != 0 { let _sdl: u64 = unsafe { UnsafeRawBuffer.call2(setDlFn, modVal, jitDl) } }
        }
        let jd: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcLLJITGetMainJITDylib"), jit) }
        let tsc: u64 = preTsc != 0 ? preTsc : unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcCreateNewThreadSafeContextFromLLVMContext"), ctx) }
        let tsm: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMOrcCreateNewThreadSafeModule"), modVal, tsc) }
        if unsafe { UnsafeRawBuffer.call3(dlsym(lib, "LLVMOrcLLJITAddLLVMIRModule"), jit, jd, tsm) } != 0 {
            DriverFS.printStr("al jit: AddLLVMIRModule failed\n")
            let _dj0: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcDisposeLLJIT"), jit) }
            return 26
        }
        let gp: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcLLJITGetGlobalPrefix"), jit) } & 0xFF
        var genSlot = Span<u64>(stack: 2)
        if unsafe { UnsafeRawBuffer.call4(dlsym(lib, "LLVMOrcCreateDynamicLibrarySearchGeneratorForProcess"), genSlot.rawPtr as u64, gp, 0, 0) } == 0 {
            let _ag: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMOrcJITDylibAddGenerator"), jd, genSlot[0]) }
        }
        var mainAddr = Span<u64>(stack: 2)
        if unsafe { UnsafeRawBuffer.call3(dlsym(lib, "LLVMOrcLLJITLookup"), jit, mainAddr.rawPtr as u64, entryName as u64) } != 0 {
            DriverFS.printStr("al jit: Lookup failed for ")
            DriverFS.printStr(entryName)
            DriverFS.printStr("\n")
            let _dj1: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcDisposeLLJIT"), jit) }
            return 27
        }
        var statAddr = Span<u64>(stack: 2)
        let checkLeaks: bool = (optLevel & 2_097_152) != 0
        if checkLeaks { let _sl: u64 = unsafe { UnsafeRawBuffer.call3(dlsym(lib, "LLVMOrcLLJITLookup"), jit, statAddr.rawPtr as u64, "__al_bench_alloc_stat" as u64) } }
        let ret: i32 = DriverLlvm.invokeJitEntry(fnAddr: mainAddr[0], statFnAddr: statAddr[0], optLevel: optLevel, checkLeaks: checkLeaks, isUserMain: DriverFS.strEquals(entryName, "__al_jit_user_main"), fileMeta)
        let _dj: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcDisposeLLJIT"), jit) }
        ret
    }
    private static fun invokeJitEntry(fnAddr: u64, statFnAddr: u64, optLevel: u32, checkLeaks: bool, isUserMain: bool, _ fileMeta: Span<u32>) -> i32 {
        let timeoutSecs: u32 = fileMeta.count > 32_795 ? ((fileMeta[32_795] >> 16) & 0xFFFF) : 0
        if isUserMain && timeoutSecs == 0 && !checkLeaks && fileMeta.count >= 32_800 && fileMeta[32_797] != 0 {
            let rArgv: u64 = (fileMeta[32_798] as u64) | ((fileMeta[32_799] as u64) << 32)
            return (unsafe { UnsafeRawBuffer.call2(fnAddr as Str, fileMeta[32_797] as u64, rArgv) } & 0xFFFF_FFFF) as i32
        }
        DriverPkgCli.runJitEntryWithTimeout(fnAddr: fnAddr, statFnAddr: statFnAddr, timeoutSecs: timeoutSecs, checkLeaks: checkLeaks)
    }

    /// Links multiple Mach-O or ELF object files with platform link flags.
    pub static fun linkMachOMultiWithFlags(_ objPtrs: Span<u64>, objCount: usize, _ outExe: Str, linkFlags: u32) -> i32 { DriverLlvmLink.linkMachOMultiWithFlags(objPtrs, objCount: objCount, outExe, linkFlags: linkFlags) }
    /// Links multiple Mach-O or ELF object files using default flags.
    pub static fun linkMachOMulti(_ objPtrs: Span<u64>, objCount: usize, _ outExe: Str) -> i32 { DriverLlvmLink.linkMachOMulti(objPtrs, objCount: objCount, outExe) }

    private static fun writeTempObjPath(_ outPath: Str, objBuf: inout Span<u8>) {
        let n: usize = DriverFS.strLength(outPath)
        var p: usize = 0
        for i in 0..n { if p +% 4 < objBuf.count { objBuf[p] = (outPath as *u8)[i]
            p +%= 1 } }
        if p +% 3 <= objBuf.count { objBuf[p] = 46
            objBuf[p +% 1] = 111
            objBuf[p +% 2] = 0 }
    }

    private static fun allocMonolithicCtx(_ lib: Str, isJit: bool, outPreTsc: inout Span<u64>) -> u64 {
        let fromCtxSym: Str = dlsym(lib, "LLVMOrcCreateNewThreadSafeContextFromLLVMContext")
        if isJit && fromCtxSym as u64 == 0 {
            let tsc: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMOrcCreateNewThreadSafeContext")) }
            outPreTsc[0] = tsc
            return unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcThreadSafeContextGetContext"), tsc) }
        }
        outPreTsc[0] = 0
        unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMContextCreate")) }
    }

    private static fun disposeMonolithicCtx(_ lib: Str, ctx: u64, preTsc: u64) {
        if preTsc != 0 { let _dts: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcDisposeThreadSafeContext"), preTsc) } }
        else { let _dc0: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) } }
    }

    private static fun runMonoJit(
        _ lib: Str, ctx: u64, preTsc: u64, modVal: u64, optLevel: u32, kind: u32, totalTests: u32, _ fileMeta: Span<u32>
    ) -> i32 {
        if kind == 2 && totalTests == 0 {
            let _dmd: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeModule"), modVal) }
            DriverLlvm.disposeMonolithicCtx(lib, ctx: ctx, preTsc: preTsc)
            DriverFS.printStr("al test: 0/0\n")
            return 0
        }
        DriverLlvm.runModOrcJit(lib, ctx: ctx, preTsc: preTsc, modVal: modVal, optLevel: optLevel, kind == 3 ? "__al_jit_user_main" : "__al_jit_entry", fileMeta)
    }

    private static fun hasExtArchBit(rawTgt: u32, subTgt: u32) -> bool { subTgt >= 5 || (rawTgt == 0 && (subTgt == 1 || subTgt == 2)) }
    private static fun packMonoFlags(kind: u32, optLevel: u32, isJit: bool, sanRun: bool) -> u32 {
        let jitBits: u32 = isJit ? ((kind == 2 ? 1 : 0) | (kind == 3 ? 2 : 0)) : ((sanRun && kind == 2) ? 2 : 0)
        let rawTgt: u32 = (optLevel >> 5) & 3
        let subTgt: u32 = DriverLlvm.resolveSubTgt(optLevel: optLevel)
        let modTgt: u32 = subTgt >= 4 ? 3 : rawTgt
        let tgtBits: u32 = modTgt << 2
        let optBits: u32 = ((optLevel & 256) != 0 ? 16 : 0) | ((optLevel & 1024) != 0 ? 32 : 0) | (DriverLlvmOpt.isSanitizeUbsan(optLevel) ? 64 : 0) | (DriverLlvm.hasExtArchBit(rawTgt: rawTgt, subTgt: subTgt) ? 128 : 0)
        jitBits | tgtBits | optBits
    }

    private static fun initMonoCfg(kind: u32, optLevel: u32, fileCount: usize, totalTests: u32, isJit: bool, sanRun: bool, cfg: inout Span<u32>) {
        cfg[0] = fileCount as u32
        cfg[2] = fileCount as u32
        cfg[4] = totalTests
        cfg[5] = DriverLlvm.packMonoFlags(kind: kind, optLevel: optLevel, isJit: isJit, sanRun: sanRun)
        cfg[6] = kind == 4 ? 1 : 0
    }
    private static fun openMonoLibAndTarget(optLevel: u32, wCtx: inout Span<u64>, outHasBe: inout Span<u32>) -> Str {
        let lib: Str = DriverLlvm.openLibLlvm()
        if lib as u64 == 0 { DriverFS.printStr("al llvm: cannot dlopen libLLVM\n")
            return lib }
        let tgtCode: u32 = (optLevel >> 5) & 3
        if tgtCode != 3 {
            DriverLlvm.initTargetSpec(lib, targetCode: tgtCode, subTgt: DriverLlvm.resolveSubTgt(optLevel: optLevel))
            if DriverLlvm.createWorkerBackend(lib, optLevel: optLevel, &wCtx) { outHasBe[0] = 1 }
        }
        lib
    }
    /// Monolithic zero-text backend (`kind`: `0` = `.o`, `1` = `.o` + link, `2` = ORC JIT tests, `3` = ORC JIT `run main`, `4` = `emit-llvm`).
    pub static fun executeMonolithic(
        kind: u32, optLevel: u32, _ outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>, totalTests: u32
    ) -> i32 {
        var wCtx = Span<u64>(stack: 6)
        var hasBeBox = Span<u32>(stack: 1)
        let lib: Str = DriverLlvm.openMonoLibAndTarget(optLevel: optLevel, &wCtx, &hasBeBox)
        if lib as u64 == 0 { return 20 }
        let hasBe: bool = hasBeBox[0] != 0
        let sanMode: u32 = DriverLlvmOpt.sanitizerMode(optLevel)
        let sanRun: bool = (kind == 2 || kind == 3) && (sanMode == 1 || sanMode == 2 || DriverLinkArgs.hasExtra(fileMeta))
        let isJit: bool = (kind == 2 || kind == 3) && !sanRun
        var tscSlot = Span<u64>(stack: 2)
        let ctx: u64 = DriverLlvm.allocMonolithicCtx(lib, isJit: isJit, &tscSlot)
        var cfg = Span<u32>(stack: 8)
        DriverLlvm.initMonoCfg(kind: kind, optLevel: optLevel, fileCount: fileCount, totalTests: totalTests, isJit: isJit, sanRun: sanRun, &cfg)
        let modVal: u64 = DriverLlvm.buildShardModule(lib, wCtx, ctx: ctx, cfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta)
        if modVal == 0 { DriverLlvm.disposeBackendIf(lib, hasBe: hasBe, wCtx)
            DriverLlvm.disposeMonolithicCtx(lib, ctx: ctx, preTsc: tscSlot[0])
            return 21 }
        if kind == 4 { DriverLlvm.disposeBackendIf(lib, hasBe: hasBe, wCtx)
            return DriverEmitLlvm.finishEmitAndDispose(lib, ctx: ctx, modVal: modVal, optLevel: optLevel, outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta) }
        if isJit { DriverLlvm.disposeBackendIf(lib, hasBe: hasBe, wCtx)
            return DriverLlvm.runMonoJit(lib, ctx: ctx, preTsc: tscSlot[0], modVal: modVal, optLevel: optLevel, kind: kind, totalTests: totalTests, fileMeta) }
        let rc: i32 = DriverLlvm.finishMonoAot(lib, wCtx, hasBe: hasBe, ctx: ctx, modVal: modVal, kind: kind, optLevel: optLevel, sanMode: sanMode, sanRun: sanRun, outPath, fileMeta)
        DriverLlvm.disposeBackendIf(lib, hasBe: hasBe, wCtx)
        rc
    }

    private static fun applyPgoIfSet(_ lib: Str, modVal: u64, optLevel: u32, _ fileMeta: Span<u32>) {
        if (optLevel & 196_608) == 0 { return }
        let pgoAddr: u64 = fileMeta.count >= 32_794 ? ((fileMeta[32_792] as u64) | ((fileMeta[32_793] as u64) << 32)) : 0
        DriverLlvmOpt.applyPgoConfig(lib, modVal: modVal, optLevel: optLevel, pgoAddr != 0 ? (pgoAddr as Str) : "")
    }

    private static fun monoLinkFlags(optLevel: u32, sanMode: u32, _ fileMeta: Span<u32>) -> u32 {
        let isWasm: bool = ((optLevel >> 5) & 3) == 2 && ((optLevel >> 24) & 7) == 0
        let sanFlag: u32 = sanMode == 1 ? 16 : (sanMode == 2 ? 32 : 0)
        (fileMeta.count > 32_777 ? fileMeta[32_777] : 0) | ((optLevel & 65_536) != 0 ? 2 : 0) | sanFlag | (isWasm ? 64 : 0)
    }

    private static fun finishMonoAot(
        _ lib: Str, _ wCtx: Span<u64>, hasBe: bool, ctx: u64, modVal: u64, kind: u32, optLevel: u32, sanMode: u32, sanRun: bool, _ outPath: Str, _ fileMeta: Span<u32>
    ) -> i32 {
        var objBuf = Span<u8>(stack: 512)
        var exeBuf = Span<u8>(stack: 512)
        let effExe: Str = sanRun ? DriverLlvmLink.makeTempSanExePath(&exeBuf) : outPath
        var targetObj: Str = effExe
        if kind == 1 || sanRun {
            DriverLlvm.writeTempObjPath(effExe, &objBuf)
            targetObj = objBuf.ptr
        }
        DriverLlvm.applyPgoIfSet(lib, modVal: modVal, optLevel: optLevel, fileMeta)
        let orc: i32 = hasBe ? DriverLlvm.emitModToObjWithBackend(lib, wCtx, modVal: modVal, optLevel: optLevel, targetObj) : 22
        let _dmd: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeModule"), modVal) }
        let _dctx: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
        if orc != 0 || kind == 0 { return orc }
        let linkFlags: u32 = DriverLlvm.monoLinkFlags(optLevel: optLevel, sanMode: sanMode, fileMeta)
        DriverLlvmLink.finishSingleObjLinkEx(targetObj, effExe, linkFlags: linkFlags, sanRun: sanRun, extraLinkPtr: DriverLinkArgs.extraPtrFromMeta(fileMeta))
    }

    /// Sets or clears `AL_TEST_FILTER` from `--filter <pat>` (`outPath` when `kind == 2`, `t732`).
    /// Note: `AL_TEST_STRICT_TARGETS=1` is preserved automatically across both ORC JIT and spawned AOT `--sanitize=all` child runs (`t747`).
    private static fun applyTestFilterEnv(kind: u32, _ outPath: Str) {
        if kind != 2 { return }
        let isDef: bool = DriverFS.strEquals(outPath, "out.ll") || DriverFS.strLength(outPath) == 0
        let raw: u64 = Target.os == .macOS ? (0 -% 2) : 0
        let rtld: Str = raw
        if isDef {
            let unFn: Str = dlsym(rtld, "unsetenv")
            let uAddr: u64 = unFn
            if uAddr != 0 { let _u: u64 = unsafe { UnsafeRawBuffer.call1(unFn, "AL_TEST_FILTER" as u64) } }
            return
        }
        let seFn: Str = dlsym(rtld, "setenv")
        let sAddr: u64 = seFn
        if sAddr != 0 { let _s: u64 = unsafe { UnsafeRawBuffer.call3(seFn, "AL_TEST_FILTER" as u64, outPath as u64, 1) } }
    }

    /// Runs monolithic backend (or dual-pass ASan+TSan when `optLevel` encodes `--sanitize=all` on `kind == 2`).
    pub static fun executeMonolithicOrDualSan(
        kind: u32, optLevel: u32, _ outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>, totalTests: u32
    ) -> i32 {
        DriverLlvm.applyTestFilterEnv(kind: kind, outPath)
        let sanMode: u32 = DriverLlvmOpt.sanitizerMode(optLevel)
        if sanMode != 0 && (optLevel & 16_384) != 0 {
            DriverFS.printStr("error[E0013]: --cert-ct cannot be combined with --sanitize (sanitizer shadow checks violate constant-time guarantees)\n")
            return 2
        }
        if sanMode == 3 && kind != 2 {
            DriverFS.printStr("error[E0012]: --sanitize=all (ASan+TSan) is mutually exclusive in a single binary; use --sanitize=asan,ubsan or --sanitize=tsan, or run 'al test --sanitize=all'\n")
            return 2
        }
        if sanMode == 3 {
            let rc1: i32 = DriverLlvm.executeMonolithic(kind: 2, optLevel: optLevel & 0xFFFF_EFFF, outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: totalTests)
            return rc1 != 0 ? rc1 : DriverLlvm.executeMonolithic(kind: 2, optLevel: optLevel & 0xFFFF_FDFF, outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: totalTests)
        }
        DriverLlvm.executeMonolithic(kind: kind, optLevel: optLevel, outPath, fileCount: fileCount, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta, totalTests: totalTests)
    }
}
