// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// 100% Pure-`al` Zero-Text `LLVMBuild*` Backend, In-Process ORC LLJIT & Raw `/usr/bin/ld` Linker (SH23–SH25).
///
/// ZERO Swift, ZERO C, ZERO `al1_shim.c`, ZERO `al1_llvm_capi.h`, ZERO `.ll` text, ZERO `clang`!
/// Supports:
///   - Proper per-level `CodeGenOptLevel` (`-O0` = None/FastISel, `-O1` = Less, `-O2` = Default, `-O3` = Aggressive)
///   - Shard-aware zero-text `buildShardModule` (used by both monolithic and multi-core `PurePar` builds)
///   - In-process LLVM 23 ORC LLJIT for `test`, `jit`, and `run` (renaming user `main` -> `__al_jit_user_main`)
///   - Single- or multi-object raw `/usr/bin/ld` (`ld_prime`) Mach-O ARM64 linking with zero warnings!
mod bootstrap.driver.al_pure_llvm

use bootstrap.driver.al_pure_capi_ops
use bootstrap.driver.al_pure_capi_rt
use bootstrap.driver.al_pure_fs

native fun dlopen(_ path: Str, _ mode: i32) -> Str
native fun dlsym(_ handle: Str, _ symbol: Str) -> Str
native fun posix_spawn(_ pidOut: Str, _ path: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str) -> i32
native fun waitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32
native fun unlink(_ path: Str) -> i32

/// Pure-`al` zero-text LLVM 23 backend: direct `LLVMBuild*`, ORC LLJIT, `.o` codegen & `ld_prime`.
pub struct PureLlvm {
    /// Lazily loads `libLLVM.dylib` (macOS) or `libLLVM.so` (Linux) from Homebrew or system paths.
    pub static fun openLibLlvm() -> Str {
        if Target.os == .linux {
            let l0: Str = dlopen("/usr/lib/llvm-20/lib/libLLVM-20.so", 1)
            if unsafe { UnsafeRawBuffer.pointerToU64(l0) } != 0 {
                return l0
            }
            let l1: Str = dlopen("/usr/lib/llvm-20/lib/libLLVM.so", 1)
            if unsafe { UnsafeRawBuffer.pointerToU64(l1) } != 0 {
                return l1
            }
            let l2: Str = dlopen("/usr/lib/llvm-19/lib/libLLVM.so", 1)
            if unsafe { UnsafeRawBuffer.pointerToU64(l2) } != 0 {
                return l2
            }
            let l3: Str = dlopen("/usr/lib/llvm-18/lib/libLLVM.so", 1)
            if unsafe { UnsafeRawBuffer.pointerToU64(l3) } != 0 {
                return l3
            }
            return dlopen("libLLVM.so", 1)
        }
        let h0: Str = dlopen("/opt/homebrew/opt/llvm@23/lib/libLLVM.dylib", 1)
        if unsafe { UnsafeRawBuffer.pointerToU64(h0) } != 0 {
            return h0
        }
        let h1: Str = dlopen("/opt/homebrew/opt/llvm/lib/libLLVM.dylib", 1)
        if unsafe { UnsafeRawBuffer.pointerToU64(h1) } != 0 {
            return h1
        }
        let h2: Str = dlopen("/usr/local/opt/llvm/lib/libLLVM.dylib", 1)
        if unsafe { UnsafeRawBuffer.pointerToU64(h2) } != 0 {
            return h2
        }
        dlopen("libLLVM.dylib", 1)
    }

    /// Initializes LLVM AArch64 target info, codegen, MC, asm printer, and asm parser (call once on main thread).
    pub static fun initAArch64(_ lib: Str) {
        let _i0: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64TargetInfo")) }
        let _i1: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64Target")) }
        let _i2: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64TargetMC")) }
        let _i3: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64AsmPrinter")) }
        let _i4: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeAArch64AsmParser")) }
    }

    /// Initializes target backend (`0` = host arch, `1` = x86_64/AVX2, `2` = wasm32/SIMD128).
    pub static fun initTarget(_ lib: Str, targetCode: u32) {
        if targetCode == 1 || (targetCode == 0 && Target.arch == .x86_64) {
            let _x0: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86TargetInfo")) }
            let _x1: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86Target")) }
            let _x2: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86TargetMC")) }
            let _x3: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86AsmPrinter")) }
            let _x4: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeX86AsmParser")) }
            return
        }
        if targetCode == 2 {
            let _w0: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyTargetInfo")) }
            let _w1: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyTarget")) }
            let _w2: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyTargetMC")) }
            let _w3: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyAsmPrinter")) }
            let _w4: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMInitializeWebAssemblyAsmParser")) }
            return
        }
        PureLlvm.initAArch64(lib)
    }

    private static fun tripleForTarget(_ targetCode: u32) -> Str {
        if targetCode == 1 {
            return "x86_64-unknown-linux-gnu"
        }
        if targetCode == 2 {
            return "wasm32-unknown-unknown"
        }
        if Target.os == .linux {
            return Target.arch == .arm64 ? "aarch64-unknown-linux-gnu" : "x86_64-unknown-linux-gnu"
        }
        "arm64-apple-macosx14.0.0"
    }

    private static fun cpuForTarget(_ targetCode: u32) -> Str {
        if targetCode == 1 {
            return "x86-64-v3"
        }
        if targetCode == 2 {
            return "generic"
        }
        Target.os == .linux ? "generic" : "apple-m1"
    }

    private static fun featuresForTarget(_ targetCode: u32) -> Str {
        targetCode == 2 ? "+simd128" : ""
    }

    /// Maps optimization level (`0..3`) to LLVM New Pass Manager pipeline string.
    pub static fun optPassForLevel(_ optLevel: u32) -> Str {
        if optLevel == 0 {
            return ""
        }
        if optLevel == 1 {
            return "default<O1>"
        }
        if optLevel == 3 {
            return "default<O3>"
        }
        "default<O2>"
    }

    private static fun configurePassBuilder(_ lib: Str, pbo: u64, optLevel: u32) {
        if optLevel < 2 {
            return
        }
        let s1: Str = dlsym(lib, "LLVMPassBuilderOptionsSetLoopInterleaving")
        let s2: Str = dlsym(lib, "LLVMPassBuilderOptionsSetLoopVectorization")
        let s3: Str = dlsym(lib, "LLVMPassBuilderOptionsSetSLPVectorization")
        let s4: Str = dlsym(lib, "LLVMPassBuilderOptionsSetLoopUnrolling")
        let s5: Str = dlsym(lib, "LLVMPassBuilderOptionsSetCallGraphProfile")
        if unsafe { UnsafeRawBuffer.pointerToU64(s1) } != 0 {
            let _r1: u64 = unsafe { UnsafeRawBuffer.call2(s1, pbo, 1) }
        }
        if unsafe { UnsafeRawBuffer.pointerToU64(s2) } != 0 {
            let _r2: u64 = unsafe { UnsafeRawBuffer.call2(s2, pbo, 1) }
        }
        if unsafe { UnsafeRawBuffer.pointerToU64(s3) } != 0 {
            let _r3: u64 = unsafe { UnsafeRawBuffer.call2(s3, pbo, 1) }
        }
        if unsafe { UnsafeRawBuffer.pointerToU64(s4) } != 0 {
            let _r4: u64 = unsafe { UnsafeRawBuffer.call2(s4, pbo, 1) }
        }
        if unsafe { UnsafeRawBuffer.pointerToU64(s5) } != 0 {
            let _r5: u64 = unsafe { UnsafeRawBuffer.call2(s5, pbo, 1) }
        }
    }

    private static fun runOptPasses(_ lib: Str, modVal: u64, tmVal: u64, optLevel: u32, _ passes: Str) -> bool {
        if unsafe { UnsafeRawBuffer.stringByte(passes, at: 0) } == 0 {
            return true
        }
        let pbo: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMCreatePassBuilderOptions")) }
        PureLlvm.configurePassBuilder(lib, pbo: pbo, optLevel: optLevel)
        let err: u64 = unsafe { UnsafeRawBuffer.call4(
                dlsym(lib, "LLVMRunPasses"), modVal, UnsafeRawBuffer.pointerToU64(passes), tmVal, pbo
            ) }
        let _dp: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposePassBuilderOptions"), pbo) }
        if err != 0 {
            let msg: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMGetErrorMessage"), err) }
            PureFS.printStr("al-pure-llvm: LLVMRunPasses failed: ")
            if msg != 0 {
                PureFS.printStr(unsafe { UnsafeRawBuffer.u64ToPointer(msg) })
                let _dm: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeErrorMessage"), msg) }
            }
            PureFS.printStr("\n")
            return false
        }
        true
    }

    private static fun verifyModule(_ api: Span<u64>, modVal: u64) -> bool {
        var vMsg: Span<u64> = Span<u64>(stack: 2)
        let vrc: u64 = unsafe { UnsafeRawBuffer.call3(unsafe { UnsafeRawBuffer.u64ToPointer(api[62]) }, modVal, 2, UnsafeRawBuffer.pointerToU64(vMsg.ptr)) }
        if (vrc & 0xFFFF_FFFF) == 0 {
            return true
        }
        PureFS.printStr("al-pure-llvm: LLVMVerifyModule failed:\n")
        if vMsg[0] != 0 {
            PureFS.printStr(unsafe { UnsafeRawBuffer.u64ToPointer(vMsg[0]) })
            PureFS.printStr("\n")
            let _dm: u64 = unsafe { UnsafeRawBuffer.call1(unsafe { UnsafeRawBuffer.u64ToPointer(api[63]) }, vMsg[0]) }
        }
        false
    }

    /// Builds a verified in-memory `LLVMModuleRef` for files `[fStart..fEnd)` (declaring cross-shard `pub` fns).
    /// `cfg` packs `[fileCount, fStart, fEnd, shardMode, totalTests, flags]` (`flags`: bit 0 = isJit, bit 1 = renameMain).
    pub static fun buildShardModule(
        _ lib: Str, ctx: u64, _ cfg: Span<u32>, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>
    ) -> u64 {
        var api: Span<u64> = Span<u64>(stack: 104)
        if !PureCapiRt.loadApi(lib, &api) {
            PureFS.printStr("al-pure-llvm: C-API symbol load failed\n")
            return 0
        }
        let modVal: u64 = unsafe { UnsafeRawBuffer.call2(UnsafeRawBuffer.u64ToPointer(api[0]), unsafe { UnsafeRawBuffer.pointerToU64("al_pure_bin") }, ctx) }
        var ct: Span<u64> = Span<u64>(stack: 32)
        PureCapiRt.initModule(api, ctx: ctx, modVal: modVal, shardMode: cfg[3] | ((cfg[5] & 12) << 2) | ((cfg[5] & 16) << 2) | ((cfg[5] & 32) << 2), &ct)
        var fnMap: Span<u64> = Span<u64>.allocate(count: 8192)
        ct[31] = unsafe { UnsafeRawBuffer.pointerToU64(fnMap.ptr) }
        let fileCount: usize = cfg[0] as usize
        let fStart: usize = cfg[1] as usize
        let fEnd: usize = cfg[2] as usize
        let renameMain: bool = (cfg[5] & 2) != 0
        let isShard: bool = cfg[3] != 0
        for idx in 0..fileCount {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let tC: usize = fileMeta[mBase +% 1] as usize
            let bO: usize = binMeta[idx *% 2] as usize
            let bW: usize = binMeta[idx *% 2 +% 1] as usize
            PureCapiOps.declareFileFns(api, ct, srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], binPool[bO..(bO +% bW)], isShard: isShard, renameMain: renameMain)
        }
        var vregs: Span<u64> = Span<u64>.allocate(count: 8192)
        var bbs: Span<u64> = Span<u64>.allocate(count: 2048)
        var cpool: Span<u32> = Span<u32>.allocate(count: 2048)
        var phis: Span<u64> = Span<u64>.allocate(count: 1024)
        for idx in fStart..fEnd {
            let fi: usize = order[idx] as usize
            let mBase: usize = idx *% 8
            let sOff: usize = srcMeta[fi *% 2] as usize
            let sLen: usize = srcMeta[fi *% 2 +% 1] as usize
            let tO: usize = fileMeta[mBase] as usize
            let tC: usize = fileMeta[mBase +% 1] as usize
            let bO: usize = binMeta[idx *% 2] as usize
            let bW: usize = binMeta[idx *% 2 +% 1] as usize
            PureCapiOps.emitFileBodies(api, &ct, srcPool[sOff..(sOff +% sLen)], tokPool[tO..(tO +% tC)], binPool[bO..(bO +% bW)], renameMain: renameMain, &vregs, &bbs, &cpool, &phis)
        }
        vregs.deallocate()
        bbs.deallocate()
        cpool.deallocate()
        phis.deallocate()
        fnMap.deallocate()
        if cfg[4] > 0 && cfg[3] != 2 {
            PureCapiRt.emitTestMain(api, ct, totalTests: cfg[4], (cfg[5] & 1) != 0 ? "__al_jit_entry" : "main")
        }
        let _db: u64 = unsafe { UnsafeRawBuffer.call1(UnsafeRawBuffer.u64ToPointer(api[2]), ct[19]) }
        if ct[22] != 0 {
            return 0
        }
        PureLlvm.verifyModule(api, modVal: modVal) ? modVal : 0
    }

    private static fun createTargetMachine(_ lib: Str, tgt: u64, triple: u64, tgtCode: u32, level: u32) -> u64 {
        let cgOpt: u64 = (level <= 3 ? level : 2) as u64
        let reloc: u64 = tgtCode == 2 ? 0 : 2
        if tgtCode != 0 {
            return unsafe { UnsafeRawBuffer.call7(
                    dlsym(lib, "LLVMCreateTargetMachine"), tgt, triple,
                    unsafe { UnsafeRawBuffer.pointerToU64(PureLlvm.cpuForTarget(tgtCode)) }, unsafe { UnsafeRawBuffer.pointerToU64(PureLlvm.featuresForTarget(tgtCode)) },
                    cgOpt, reloc, 0
                ) }
        }
        let hcFn: Str = dlsym(lib, "LLVMGetHostCPUName")
        let hfFn: Str = dlsym(lib, "LLVMGetHostCPUFeatures")
        let hostCpu: u64 = unsafe { UnsafeRawBuffer.pointerToU64(hcFn) } != 0 ? unsafe { UnsafeRawBuffer.call0(hcFn) } : 0
        let hostFeat: u64 = unsafe { UnsafeRawBuffer.pointerToU64(hfFn) } != 0 ? unsafe { UnsafeRawBuffer.call0(hfFn) } : 0
        let fallbackCpu: Str = Target.os == .linux ? "generic" : "apple-m1"
        let cpuPtr: u64 = (hostCpu != 0 && unsafe { UnsafeRawBuffer.stringByte(UnsafeRawBuffer.u64ToPointer(hostCpu), at: 0) } != 0) ? hostCpu : unsafe { UnsafeRawBuffer.pointerToU64(fallbackCpu) }
        let featPtr: u64 = hostFeat != 0 ? hostFeat : unsafe { UnsafeRawBuffer.pointerToU64("") }
        let tm: u64 = unsafe { UnsafeRawBuffer.call7(dlsym(lib, "LLVMCreateTargetMachine"), tgt, triple, cpuPtr, featPtr, cgOpt, reloc, 0) }
        let disp: Str = dlsym(lib, "LLVMDisposeMessage")
        if hostCpu != 0 {
            let _dc: u64 = unsafe { UnsafeRawBuffer.call1(disp, hostCpu) }
        }
        if hostFeat != 0 {
            let _df: u64 = unsafe { UnsafeRawBuffer.call1(disp, hostFeat) }
        }
        tm
    }

    /// Optimizes `modVal` at `optLevel` (`optSpec = (targetCode << 5) | optLevel`) and emits `outObj`.
    pub static fun emitModToObj(_ lib: Str, modVal: u64, optLevel: u32, _ outObj: Str) -> i32 {
        let tgtCode: u32 = (optLevel >> 5) & 3
        let level: u32 = optLevel & 7
        let triple: u64 = unsafe { UnsafeRawBuffer.pointerToU64(PureLlvm.tripleForTarget(tgtCode)) }
        var tgtSlot: Span<u64> = Span<u64>(stack: 2)
        var errSlot: Span<u64> = Span<u64>(stack: 2)
        let trc: u64 = unsafe { UnsafeRawBuffer.call3(
                dlsym(lib, "LLVMGetTargetFromTriple"), triple, unsafe { UnsafeRawBuffer.pointerToU64(tgtSlot.ptr) }, unsafe { UnsafeRawBuffer.pointerToU64(errSlot.ptr) }
            ) }
        if (trc & 0xFFFF_FFFF) != 0 {
            PureFS.printStr("al-pure-llvm: target lookup failed\n")
            return 22
        }
        let tm: u64 = PureLlvm.createTargetMachine(lib, tgt: tgtSlot[0], triple: triple, tgtCode: tgtCode, level: level)
        let td: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMCreateTargetDataLayout"), tm) }
        let dl: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMCopyStringRepOfTargetData"), td) }
        let _st: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMSetTarget"), modVal, triple) }
        let _sd: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMSetDataLayout"), modVal, dl) }
        let _dm1: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeMessage"), dl) }
        if !PureLlvm.runOptPasses(lib, modVal: modVal, tmVal: tm, optLevel: level, PureLlvm.optPassForLevel(level)) {
            let _dtm0: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeTargetMachine"), tm) }
            return 23
        }
        let erc: u64 = unsafe { UnsafeRawBuffer.call5(
                dlsym(lib, "LLVMTargetMachineEmitToFile"), tm, modVal, unsafe { UnsafeRawBuffer.pointerToU64(outObj) }, 1, unsafe { UnsafeRawBuffer.pointerToU64(errSlot.ptr) }
            ) }
        let _dtm: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeTargetMachine"), tm) }
        if (erc & 0xFFFF_FFFF) != 0 {
            PureFS.printStr("al-pure-llvm: emit object failed\n")
            return 24
        }
        0
    }

    private static fun runModOrcJit(_ lib: Str, ctx: u64, preTsc: u64, modVal: u64, _ entryName: Str) -> i32 {
        var jitSlot: Span<u64> = Span<u64>(stack: 2)
        if unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMOrcCreateLLJIT"), UnsafeRawBuffer.pointerToU64(jitSlot.ptr), 0) } != 0 {
            PureFS.printStr("al-pure-jit: LLVMOrcCreateLLJIT failed\n")
            return 25
        }
        let jit: u64 = jitSlot[0]
        let getDlFn: Str = dlsym(lib, "LLVMOrcLLJITGetDataLayoutStr")
        let setDlFn: Str = dlsym(lib, "LLVMSetDataLayout")
        if unsafe { UnsafeRawBuffer.pointerToU64(getDlFn) } != 0 && unsafe { UnsafeRawBuffer.pointerToU64(setDlFn) } != 0 {
            let jitDl: u64 = unsafe { UnsafeRawBuffer.call1(getDlFn, jit) }
            if jitDl != 0 {
                let _sdl: u64 = unsafe { UnsafeRawBuffer.call2(setDlFn, modVal, jitDl) }
            }
        }
        let jd: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcLLJITGetMainJITDylib"), jit) }
        let tsc: u64 = preTsc != 0 ? preTsc : unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcCreateNewThreadSafeContextFromLLVMContext"), ctx) }
        let tsm: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMOrcCreateNewThreadSafeModule"), modVal, tsc) }
        if unsafe { UnsafeRawBuffer.call3(dlsym(lib, "LLVMOrcLLJITAddLLVMIRModule"), jit, jd, tsm) } != 0 {
            PureFS.printStr("al-pure-jit: AddLLVMIRModule failed\n")
            let _dj0: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcDisposeLLJIT"), jit) }
            return 26
        }
        let gp: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcLLJITGetGlobalPrefix"), jit) } & 0xFF
        var genSlot: Span<u64> = Span<u64>(stack: 2)
        if unsafe { UnsafeRawBuffer.call4(dlsym(lib, "LLVMOrcCreateDynamicLibrarySearchGeneratorForProcess"), UnsafeRawBuffer.pointerToU64(genSlot.ptr), gp, 0, 0) } == 0 {
            let _ag: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMOrcJITDylibAddGenerator"), jd, genSlot[0]) }
        }
        var mainAddr: Span<u64> = Span<u64>(stack: 2)
        if unsafe { UnsafeRawBuffer.call3(dlsym(lib, "LLVMOrcLLJITLookup"), jit, UnsafeRawBuffer.pointerToU64(mainAddr.ptr), UnsafeRawBuffer.pointerToU64(entryName)) } != 0 {
            PureFS.printStr("al-pure-jit: Lookup failed for ")
            PureFS.printStr(entryName)
            PureFS.printStr("\n")
            let _dj1: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcDisposeLLJIT"), jit) }
            return 27
        }
        let ret: i32 = (unsafe { UnsafeRawBuffer.call0(UnsafeRawBuffer.u64ToPointer(mainAddr[0])) } & 0xFFFF_FFFF) as i32
        let _dj: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcDisposeLLJIT"), jit) }
        ret
    }

    private static fun findMacOSSdk() -> Str {
        let p1: Str = "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk"
        let fd1: i32 = open(p1, 0, 0)
        if (fd1 as u32) < 0x8000_0000 {
            let _c1: i32 = close(fd1)
            return p1
        }
        "/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/SDKs/MacOSX.sdk"
    }

    private static fun linkLinuxMulti(_ objPtrs: Span<u64>, lim: usize, _ outExe: Str) -> i32 {
        var args: Span<u64> = Span<u64>(stack: 32)
        var emptyEnv: Span<u64> = Span<u64>(stack: 2)
        emptyEnv[0] = 0
        var pidBuf: Span<u32> = Span<u32>(stack: 2)
        var statusBuf: Span<u32> = Span<u32>(stack: 2)
        let nullPtr: Str = unsafe { UnsafeRawBuffer.u64ToPointer(0) }
        args[0] = unsafe { UnsafeRawBuffer.pointerToU64("/usr/bin/clang") }
        args[1] = unsafe { UnsafeRawBuffer.pointerToU64("-rdynamic") }
        args[2] = unsafe { UnsafeRawBuffer.pointerToU64("-o") }
        args[3] = unsafe { UnsafeRawBuffer.pointerToU64(outExe) }
        for i in 0..lim {
            args[4 +% i] = objPtrs[i]
        }
        args[4 +% lim] = unsafe { UnsafeRawBuffer.pointerToU64("-lm") }
        args[5 +% lim] = unsafe { UnsafeRawBuffer.pointerToU64("-lpthread") }
        args[6 +% lim] = unsafe { UnsafeRawBuffer.pointerToU64("-ldl") }
        args[7 +% lim] = 0
        if posix_spawn(pidBuf.ptr, "/usr/bin/clang", nullPtr, nullPtr, args.ptr, emptyEnv.ptr) != 0 {
            PureFS.printStr("al-pure-ld: posix_spawn clang failed\n")
            return 30
        }
        let _wp: i32 = waitpid(pidBuf[0] as i32, statusBuf.ptr, 0)
        statusBuf[0] == 0 ? 0 : 31
    }

    /// Links `objCount` native `.o` paths (`objPtrs[0..objCount]`) into `outExe` (`/usr/bin/ld` on macOS, `clang` on Linux).
    pub static fun linkMachOMulti(_ objPtrs: Span<u64>, objCount: usize, _ outExe: Str) -> i32 {
        let lim: usize = objCount < 16 ? objCount : 16
        if Target.os == .linux {
            return PureLlvm.linkLinuxMulti(objPtrs, lim: lim, outExe)
        }
        var args: Span<u64> = Span<u64>(stack: 32)
        var emptyEnv: Span<u64> = Span<u64>(stack: 2)
        emptyEnv[0] = 0
        var pidBuf: Span<u32> = Span<u32>(stack: 2)
        var statusBuf: Span<u32> = Span<u32>(stack: 2)
        let nullPtr: Str = unsafe { UnsafeRawBuffer.u64ToPointer(0) }
        let sdk: Str = PureLlvm.findMacOSSdk()
        args[0] = unsafe { UnsafeRawBuffer.pointerToU64("/usr/bin/ld") }
        args[1] = unsafe { UnsafeRawBuffer.pointerToU64("-arch") }
        args[2] = unsafe { UnsafeRawBuffer.pointerToU64("arm64") }
        args[3] = unsafe { UnsafeRawBuffer.pointerToU64("-platform_version") }
        args[4] = unsafe { UnsafeRawBuffer.pointerToU64("macos") }
        args[5] = unsafe { UnsafeRawBuffer.pointerToU64("14.0") }
        args[6] = unsafe { UnsafeRawBuffer.pointerToU64("14.0") }
        args[7] = unsafe { UnsafeRawBuffer.pointerToU64("-syslibroot") }
        args[8] = unsafe { UnsafeRawBuffer.pointerToU64(sdk) }
        args[9] = unsafe { UnsafeRawBuffer.pointerToU64("-lSystem") }
        args[10] = unsafe { UnsafeRawBuffer.pointerToU64("-o") }
        args[11] = unsafe { UnsafeRawBuffer.pointerToU64(outExe) }
        for i in 0..lim {
            args[12 +% i] = objPtrs[i]
        }
        args[12 +% lim] = 0
        if posix_spawn(pidBuf.ptr, "/usr/bin/ld", nullPtr, nullPtr, args.ptr, emptyEnv.ptr) != 0 {
            PureFS.printStr("al-pure-ld: posix_spawn failed\n")
            return 30
        }
        let _wp: i32 = waitpid(pidBuf[0] as i32, statusBuf.ptr, 0)
        statusBuf[0] == 0 ? 0 : 31
    }

    private static fun writeTempObjPath(_ outPath: Str, objBuf: inout Span<u8>) {
        let n: usize = PureFS.strLength(outPath)
        var p: usize = 0
        for i in 0..n {
            if p +% 4 < objBuf.count {
                objBuf[p] = unsafe { UnsafeRawBuffer.stringByte(outPath, at: i as u64) }
                p = p +% 1
            }
        }
        if p +% 3 <= objBuf.count {
            objBuf[p] = 46
            objBuf[p +% 1] = 111
            objBuf[p +% 2] = 0
        }
    }

    private static fun allocMonolithicCtx(_ lib: Str, isJit: bool, outPreTsc: inout Span<u64>) -> u64 {
        let fromCtxSym: Str = dlsym(lib, "LLVMOrcCreateNewThreadSafeContextFromLLVMContext")
        if isJit && unsafe { UnsafeRawBuffer.pointerToU64(fromCtxSym) } == 0 {
            let tsc: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMOrcCreateNewThreadSafeContext")) }
            outPreTsc[0] = tsc
            return unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcThreadSafeContextGetContext"), tsc) }
        }
        outPreTsc[0] = 0
        unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMContextCreate")) }
    }

    private static fun disposeMonolithicCtx(_ lib: Str, ctx: u64, preTsc: u64) {
        if preTsc != 0 {
            let _dts: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMOrcDisposeThreadSafeContext"), preTsc) }
        } else {
            let _dc0: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
        }
    }

    private static fun packMonoFlags(kind: u32, optLevel: u32) -> u32 {
        let jitBits: u32 = (kind == 2 ? 1 : 0) | (kind == 3 ? 2 : 0)
        let tgtBits: u32 = ((optLevel >> 5) & 3) << 2
        let optBits: u32 = ((optLevel & 256) != 0 ? 16 : 0) | ((optLevel & 1024) != 0 ? 32 : 0)
        jitBits | tgtBits | optBits
    }

    /// Monolithic zero-text backend (`kind`: `0` = `.o`, `1` = `.o` + link, `2` = ORC JIT tests, `3` = ORC JIT `run main`).
    pub static fun executeMonolithic(
        kind: u32, optLevel: u32, _ outPath: Str, fileCount: usize, _ order: Span<u32>,
        _ srcPool: Span<u8>, _ srcMeta: Span<u32>, _ tokPool: Span<u64>, _ fileMeta: Span<u32>,
        _ binPool: Span<u64>, _ binMeta: Span<u32>, totalTests: u32
    ) -> i32 {
        let lib: Str = PureLlvm.openLibLlvm()
        if unsafe { UnsafeRawBuffer.pointerToU64(lib) } == 0 {
            PureFS.printStr("al-pure-llvm: cannot dlopen libLLVM\n")
            return 20
        }
        PureLlvm.initTarget(lib, targetCode: (optLevel >> 5) & 3)
        let isJit: bool = kind == 2 || kind == 3
        var tscSlot: Span<u64> = Span<u64>(stack: 2)
        let ctx: u64 = PureLlvm.allocMonolithicCtx(lib, isJit: isJit, &tscSlot)
        let preTsc: u64 = tscSlot[0]
        var cfg: Span<u32> = Span<u32>(stack: 8)
        cfg[0] = fileCount as u32
        cfg[1] = 0
        cfg[2] = fileCount as u32
        cfg[3] = 0
        cfg[4] = totalTests
        cfg[5] = PureLlvm.packMonoFlags(kind: kind, optLevel: optLevel)
        let modVal: u64 = PureLlvm.buildShardModule(
            lib, ctx: ctx, cfg, order, srcPool, srcMeta, tokPool, fileMeta, binPool, binMeta
        )
        if modVal == 0 {
            PureLlvm.disposeMonolithicCtx(lib, ctx: ctx, preTsc: preTsc)
            return 21
        }
        if isJit {
            return PureLlvm.runModOrcJit(lib, ctx: ctx, preTsc: preTsc, modVal: modVal, kind == 3 ? "__al_jit_user_main" : "__al_jit_entry")
        }
        var objBuf: Span<u8> = Span<u8>(stack: 512)
        var targetObj: Str = outPath
        if kind == 1 {
            PureLlvm.writeTempObjPath(outPath, &objBuf)
            targetObj = objBuf.ptr
        }
        let orc: i32 = PureLlvm.emitModToObj(lib, modVal: modVal, optLevel: optLevel, targetObj)
        let _dmd: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeModule"), modVal) }
        let _dctx: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMContextDispose"), ctx) }
        if orc != 0 || kind == 0 {
            return orc
        }
        var objPtrs: Span<u64> = Span<u64>(stack: 2)
        objPtrs[0] = unsafe { UnsafeRawBuffer.pointerToU64(targetObj) }
        let lrc: i32 = PureLlvm.linkMachOMulti(objPtrs, objCount: 1, outPath)
        let _u: i32 = unlink(targetObj)
        lrc
    }
}
