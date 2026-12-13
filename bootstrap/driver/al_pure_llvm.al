/// 100% Pure-`al` In-Process LLVM 23 Backend & Raw `/usr/bin/ld` (`ld_prime`) Linker (SH23).
///
/// ZERO Swift, ZERO C, ZERO `al1_shim.c`, ZERO `clang`, ZERO `llc`/`opt`!
/// Lazily `dlopen`s `libLLVM.dylib` via `native fun`, parses LLVM IR in-process, runs the
/// New Pass Manager (`default<O3>` / `default<O2>` / `default<O0>`), emits a native ARM64
/// Mach-O `.o` via `LLVMTargetMachineEmitToFile`, and links via `posix_spawn("/usr/bin/ld")`.
mod bootstrap.driver.al_pure_llvm

use bootstrap.driver.al_pure_fs

native fun dlopen(_ path: Str, _ mode: i32) -> Str
native fun dlsym(_ handle: Str, _ symbol: Str) -> Str
native fun posix_spawn(_ pidOut: Str, _ path: Str, _ fileActs: Str, _ attrp: Str, _ argv: Str, _ envp: Str) -> i32
native fun waitpid(_ pid: i32, _ statusOut: Str, _ options: i32) -> i32
native fun unlink(_ path: Str) -> i32

/// Pure-`al` in-process LLVM 23 codegen + raw `ld_prime` Mach-O executable linker.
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
    }

    private fun runOptPasses(_ lib: Str, modVal: u64, tmVal: u64, _ passes: Str) -> bool {
        if RawBuf.str_byte(passes, at: 0) == 0 { return true }
        let pbo: u64 = RawBuf.call0(dlsym(lib, "LLVMCreatePassBuilderOptions"))
        let err: u64 = RawBuf.call4(
            dlsym(lib, "LLVMRunPasses"),
            modVal, RawBuf.ptr_to_u64(passes), tmVal, pbo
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

    /// Compiles an in-memory LLVM IR buffer directly to a native ARM64 Mach-O `.o` object file.
    pub fun emitObject(_ irBuf: Span<u8>, irLen: usize, _ optPasses: Str, _ outObj: Str) -> i32 {
        let lib: Str = PureLlvm.openLibLlvm()
        if RawBuf.ptr_to_u64(lib) == 0 { PureFS.printStr("al-pure-llvm: cannot dlopen libLLVM.dylib\n"); return 20 }
        PureLlvm.initAArch64(lib)
        let ctx: u64 = RawBuf.call0(dlsym(lib, "LLVMContextCreate"))
        let mb: u64 = RawBuf.call3(
            dlsym(lib, "LLVMCreateMemoryBufferWithMemoryRangeCopy"),
            RawBuf.ptr_to_u64(irBuf.ptr), irLen as u64, RawBuf.ptr_to_u64("al_pure_mod")
        )
        var modSlot: Span<u64> = StackBuf.alloc_u64(2)
        var errSlot: Span<u64> = StackBuf.alloc_u64(2)
        let prc: u64 = RawBuf.call4(
            dlsym(lib, "LLVMParseIRInContext"),
            ctx, mb, RawBuf.ptr_to_u64(modSlot.ptr), RawBuf.ptr_to_u64(errSlot.ptr)
        )
        if (prc & 0xFFFF_FFFF) != 0 {
            PureFS.printStr("al-pure-llvm: LLVMParseIRInContext failed\n")
            if errSlot[0] != 0 { PureFS.printStr(RawBuf.u64_to_ptr(errSlot[0])); PureFS.printStr("\n") }
            let _dc0: u64 = RawBuf.call1(dlsym(lib, "LLVMContextDispose"), ctx)
            return 21
        }
        let modVal: u64 = modSlot[0]
        let triple: u64 = RawBuf.ptr_to_u64("arm64-apple-macosx14.0.0")
        var tgtSlot: Span<u64> = StackBuf.alloc_u64(2)
        let trc: u64 = RawBuf.call3(
            dlsym(lib, "LLVMGetTargetFromTriple"),
            triple, RawBuf.ptr_to_u64(tgtSlot.ptr), RawBuf.ptr_to_u64(errSlot.ptr)
        )
        if (trc & 0xFFFF_FFFF) != 0 { PureFS.printStr("al-pure-llvm: target lookup failed\n"); return 22 }
        let tm: u64 = RawBuf.call7(
            dlsym(lib, "LLVMCreateTargetMachine"),
            tgtSlot[0], triple, RawBuf.ptr_to_u64("generic"), RawBuf.ptr_to_u64(""), 3, 2, 0
        )
        let td: u64 = RawBuf.call1(dlsym(lib, "LLVMCreateTargetDataLayout"), tm)
        let dl: u64 = RawBuf.call1(dlsym(lib, "LLVMCopyStringRepOfTargetData"), td)
        let _st: u64 = RawBuf.call2(dlsym(lib, "LLVMSetTarget"), modVal, triple)
        let _sd: u64 = RawBuf.call2(dlsym(lib, "LLVMSetDataLayout"), modVal, dl)
        let _dm1: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposeMessage"), dl)
        if !PureLlvm.runOptPasses(lib, modVal: modVal, tmVal: tm, optPasses) { return 23 }
        errSlot[0] = 0
        let erc: u64 = RawBuf.call5(
            dlsym(lib, "LLVMTargetMachineEmitToFile"),
            tm, modVal, RawBuf.ptr_to_u64(outObj), 1, RawBuf.ptr_to_u64(errSlot.ptr)
        )
        let _dtm: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposeTargetMachine"), tm)
        let _dmd: u64 = RawBuf.call1(dlsym(lib, "LLVMDisposeModule"), modVal)
        let _dctx: u64 = RawBuf.call1(dlsym(lib, "LLVMContextDispose"), ctx)
        if (erc & 0xFFFF_FFFF) != 0 {
            PureFS.printStr("al-pure-llvm: emit object failed\n")
            return 24
        }
        0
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
        args[0] = RawBuf.ptr_to_u64("/usr/bin/ld")
        args[1] = RawBuf.ptr_to_u64("-arch")
        args[2] = RawBuf.ptr_to_u64("arm64")
        args[3] = RawBuf.ptr_to_u64("-platform_version")
        args[4] = RawBuf.ptr_to_u64("macos")
        args[5] = RawBuf.ptr_to_u64("14.0")
        args[6] = RawBuf.ptr_to_u64("14.0")
        args[7] = RawBuf.ptr_to_u64("-syslibroot")
        args[8] = RawBuf.ptr_to_u64(sdk)
        args[9] = RawBuf.ptr_to_u64("-lSystem")
        args[10] = RawBuf.ptr_to_u64("-o")
        args[11] = RawBuf.ptr_to_u64(outExe)
        args[12] = RawBuf.ptr_to_u64(objPath)
        args[13] = 0
        var emptyEnv: Span<u64> = StackBuf.alloc_u64(2)
        emptyEnv[0] = 0
        var pidBuf: Span<u32> = StackBuf.alloc_u32(2)
        var statusBuf: Span<u32> = StackBuf.alloc_u32(2)
        let nullPtr: Str = RawBuf.u64_to_ptr(0)
        let sp: i32 = posix_spawn(pidBuf.ptr, "/usr/bin/ld", nullPtr, nullPtr, args.ptr, emptyEnv.ptr)
        if sp != 0 { PureFS.printStr("al-pure-ld: posix_spawn failed\n"); return 30 }
        let _wp: i32 = waitpid(pidBuf[0] as i32, statusBuf.ptr, 0)
        statusBuf[0] == 0 ? 0 : 31
    }

    /// Emits `outExe.o` in-process via `libLLVM.dylib`, links `outExe` via raw `/usr/bin/ld`, and removes `.o`.
    pub fun buildNative(_ irBuf: Span<u8>, irLen: usize, _ optPasses: Str, _ outExe: Str) -> i32 {
        var objBuf: Span<u8> = StackBuf.alloc(512)
        let n: usize = PureFS.strLength(outExe)
        var p: usize = 0
        for i in 0..n {
            if p +% 4 < objBuf.count { objBuf[p] = RawBuf.str_byte(outExe, at: i as u64); p = p +% 1 }
        }
        if p +% 3 <= objBuf.count { objBuf[p] = 46; objBuf[p +% 1] = 111; objBuf[p +% 2] = 0 }
        let orc: i32 = PureLlvm.emitObject(irBuf, irLen: irLen, optPasses, objBuf.ptr)
        if orc != 0 { return orc }
        let lrc: i32 = PureLlvm.linkMachO(objBuf.ptr, outExe)
        let _u: i32 = unlink(objBuf.ptr)
        lrc
    }
}
