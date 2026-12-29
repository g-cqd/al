/// Sound LLVM-IR optimization pass helpers: redundant nested `ConstantTime` DIT scope elimination,
/// LLVM New Pass Manager configuration, and dead-function pruning before verification/codegen.
mod compiler.driver.al_llvm_opt

use compiler.driver.al_capi_rt_core
use compiler.driver.al_cert
use compiler.driver.al_fs
use compiler.driver.al_llvm_dit
use compiler.driver.al_llvm_pco

extern "C" fun dlsym(_ handle: Str, _ symbol: Str) -> Str

pub struct DriverLlvmOpt {
    /// Runs interprocedural nested-DIT elision + `function(sroa),cgscc(inline)` before `default<O2/O3>`.
    /// Returns immediately with zero overhead when the module has no `ConstantTime__beginTimingSafe` callers.
    pub static fun runDitPrepass(_ lib: Str, modVal: u64, tmVal: u64, optLevel: u32) {
        DriverLlvmDit.runDitPrepass(lib, modVal: modVal, tmVal: tmVal, optLevel: optLevel)
    }

    private static fun hasPrefix(_ a: Str, _ p: Str) -> bool {
        for i in 0..32 {
            let pb: u8 = unsafe { UnsafeRawBuffer.stringByte(p, at: i) }
            if pb == 0 { return true }
            if unsafe { UnsafeRawBuffer.stringByte(a, at: i) } != pb { return false }
        }
        false
    }

    /// Returns `true` when `arg` is a two-token CLI flag expecting a following value argument.
    pub static fun isCliValueFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "-o") || DriverFS.strEquals(arg, "--cache") || DriverFS.strEquals(arg, "--target")
            || DriverFS.strEquals(arg, "--query") || DriverFS.strEquals(arg, "--filter") || DriverFS.strEquals(arg, "--timeout")
            || DriverFS.strEquals(arg, "--min-os") || DriverFS.strEquals(arg, "--sanitize")
            || DriverFS.strEquals(arg, "-l") || DriverFS.strEquals(arg, "-L")
    }

    private static fun strOffset(_ arg: Str, by: u64) -> Str {
        let base = arg as u64
        (base +% by) as Str
    }

    /// Returns the suffix pointer after `--target=` (`kind=1`) or `--timeout=` (`kind=2`), or `""` if unmatched.
    pub static fun eqOptValue(_ arg: Str, outKind: inout Span<u32>) -> Str {
        let n: usize = DriverFS.strLength(arg)
        if n > 9 && DriverLlvmOpt.hasPrefix(arg, "--target=") {
            outKind[0] = 1
            return DriverLlvmOpt.strOffset(arg, by: 9)
        }
        if n > 10 && DriverLlvmOpt.hasPrefix(arg, "--timeout=") {
            outKind[0] = 2
            return DriverLlvmOpt.strOffset(arg, by: 10)
        }
        outKind[0] = 0
        ""
    }

    /// Parses `--sanitize` value (`asan`, `address`, `ubsan`, `asan,ubsan`, `fast`, `tsan`, `thread`, `rtsan`, `realtime`, `all`)
    /// into `optFlags` (`512=ASan`, `4096=TSan`, bits 28..29: `1=PGSE-fast`, `2=RTSan`, `3=UBSan`).
    pub static fun parseSanitizeVal(_ val: Str, curFlags: u32) -> u32 {
        let base: u32 = curFlags & 0xCFFB_FFFF
        if DriverFS.strEquals(val, "asan") || DriverFS.strEquals(val, "address") { return base | 512 }
        if DriverFS.strEquals(val, "ubsan") { return (base & 0xFFFF_EDFF) | 0x3000_0000 }
        if DriverFS.strEquals(val, "asan,ubsan") { return base | 512 | 0x3000_0000 }
        if DriverFS.strEquals(val, "fast") { return base | 512 | 0x1000_0000 }
        if DriverFS.strEquals(val, "rtsan") || DriverFS.strEquals(val, "realtime") { return (base & 0xFFFF_EDFF) | 0x2000_0000 }
        if DriverFS.strEquals(val, "tsan") || DriverFS.strEquals(val, "thread") { return base | 4096 }
        if DriverFS.strEquals(val, "all") { return base | 4608 | 0x3000_0000 }
        curFlags
    }

    private static fun parseSanitizeEqFlag(_ arg: Str, curFlags: u32) -> u32 {
        if !DriverLlvmOpt.hasPrefix(arg, "--sanitize=") { return curFlags }
        DriverLlvmOpt.parseSanitizeVal(DriverLlvmOpt.strOffset(arg, by: 11), curFlags: curFlags)
    }

    private static fun isSanitizeEqFlag(_ arg: Str) -> bool {
        if !DriverLlvmOpt.hasPrefix(arg, "--sanitize=") { return false }
        DriverLlvmOpt.parseSanitizeVal(DriverLlvmOpt.strOffset(arg, by: 11), curFlags: 0) != 0
    }

    private static fun parseFpAndCertFlag(_ arg: Str, curFlags: u32) -> u32 {
        if DriverFS.strEquals(arg, "--cert-llvm") { return curFlags | 128 }
        if DriverFS.strEquals(arg, "--cert-tpde") { return (curFlags & 0xFFFF_FFF8) | 262_144 | 4096 }
        if DriverFS.strEquals(arg, "--fp-mode=ftz") { return curFlags | 1_048_576 }
        if DriverFS.strEquals(arg, "--fp-mode=ieee") { return curFlags & 0xFFEF_FFFF }
        if DriverFS.strEquals(arg, "--shared") { return curFlags | 16 }
        if DriverFS.strEquals(arg, "--check-ffi-preconditions") { return curFlags | 8192 }
        DriverLlvmOpt.parseSanitizeEqFlag(arg, curFlags: curFlags)
    }

    private static fun parseOptExtraFlagExt(_ arg: Str, curFlags: u32) -> u32 {
        if DriverFS.strEquals(arg, "--strict-ct") || DriverFS.strEquals(arg, "--doc") {
            return curFlags | 524_288
        }
        if DriverFS.strEquals(arg, "--export-smt") {
            return curFlags | 1_048_576
        }
        if DriverFS.strEquals(arg, "--check-leaks") {
            return curFlags | 2_097_152
        }
        if DriverFS.strEquals(arg, "--debug") || DriverFS.strEquals(arg, "-g") {
            return curFlags | 4_194_304
        }
        if DriverFS.strEquals(arg, "--no-proof-cache") || DriverFS.strEquals(arg, "--all-targets") {
            return curFlags | 8_388_608
        }
        DriverLlvmOpt.parseFpAndCertFlag(arg, curFlags: curFlags)
    }

    /// Extracts `<path>` from `--pgo-gen=<path>` or `--pgo-use=<path>`, or returns `""` if unset.
    pub static fun pgoPathFromArg(_ arg: Str) -> Str {
        let n: usize = DriverFS.strLength(arg)
        if n > 10 && (DriverLlvmOpt.hasPrefix(arg, "--pgo-gen=") || DriverLlvmOpt.hasPrefix(arg, "--pgo-use=")) {
            return DriverLlvmOpt.strOffset(arg, by: 10)
        }
        ""
    }

    /// Maps SOTA & ecosystem pipeline flags into CLI flag bits.
    pub static fun parseOptExtraFlag(_ arg: Str, curFlags: u32) -> u32 {
        if DriverFS.strEquals(arg, "--lto=thin") { return curFlags | 32_768 }
        if DriverFS.strEquals(arg, "--pgo-gen") || DriverLlvmOpt.hasPrefix(arg, "--pgo-gen=") { return (curFlags & 0xFFFD_FFFF) | 65_536 }
        if DriverFS.strEquals(arg, "--pgo-use") || DriverLlvmOpt.hasPrefix(arg, "--pgo-use=") { return (curFlags & 0xFFFE_FFFF) | 131_072 }
        if DriverFS.strEquals(arg, "--fast") { return (curFlags & 0xFFFF_FFF8) | 262_144 }
        DriverLlvmOpt.parseOptExtraFlagExt(arg, curFlags: curFlags)
    }

    private static fun isCertOrDebugFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--debug") || DriverFS.strEquals(arg, "-g")
            || DriverFS.strEquals(arg, "--no-proof-cache") || DriverFS.strEquals(arg, "--all-targets")
            || DriverFS.strEquals(arg, "--doc") || DriverFS.strEquals(arg, "--shared")
            || DriverFS.strEquals(arg, "--cert-llvm") || DriverFS.strEquals(arg, "--cert-tpde")
            || DriverFS.strEquals(arg, "--fp-mode=ftz") || DriverFS.strEquals(arg, "--fp-mode=ieee")
            || DriverFS.strEquals(arg, "--check-ffi-preconditions") || DriverLlvmOpt.isSanitizeEqFlag(arg)
    }

    /// Returns `true` when `arg` is a SOTA or ecosystem CLI flag.
    pub static fun isSotaFlag(_ arg: Str) -> bool {
        DriverFS.strEquals(arg, "--lto=thin") || DriverFS.strEquals(arg, "--pgo-gen")
            || DriverLlvmOpt.hasPrefix(arg, "--pgo-gen=") || DriverFS.strEquals(arg, "--pgo-use")
            || DriverLlvmOpt.hasPrefix(arg, "--pgo-use=") || DriverFS.strEquals(arg, "--fast")
            || DriverFS.strEquals(arg, "--strict-ct") || DriverFS.strEquals(arg, "--export-smt")
            || DriverFS.strEquals(arg, "--check-leaks") || DriverLlvmOpt.isCertOrDebugFlag(arg)
    }

    /// Parses a decimal millisecond timeout string into seconds (`1..3600`, encoded in bits `24..31` of `optFlags`).
    pub static fun parseTimeoutMsFlag(_ val: Str, curFlags: u32) -> u32 {
        let n: usize = DriverFS.strLength(val)
        var ms: u32 = 0
        for i in 0..(n < 9 ? n : 9) {
            let b: u8 = (val as *u8)[i]
            if b < 48 || b > 57 {
                break
            }
            ms = ms *% 10 +% ((b -% 48) as u32)
        }
        let secsRaw: u32 = (ms +% 999) / 1000
        let secs: u32 = secsRaw == 0 ? 1 : (secsRaw > 15 ? 15 : secsRaw)
        (curFlags & 0xF0FF_FFFF) | (secs << 24)
    }

    /// Returns `true` iff `--sanitize=fast` (opt-in stack-local PGSE) is active on `optSpec`.
    pub static fun isSanitizeFast(_ optSpec: u32) -> bool {
        (optSpec & 262_144) == 0 && ((optSpec >> 28) & 3) == 1
    }

    /// Returns `true` iff `--sanitize=rtsan` (LLVM 23 RealtimeSanitizer on `effects no_alloc`) is active.
    pub static fun isSanitizeRtsan(_ optSpec: u32) -> bool {
        (optSpec & 262_144) == 0 && ((optSpec >> 28) & 3) == 2
    }

    /// Returns `true` iff `--sanitize=ubsan`, `--sanitize=asan,ubsan`, or `--sanitize=all` is active.
    pub static fun isSanitizeUbsan(_ optSpec: u32) -> bool {
        (optSpec & 262_144) == 0 && ((optSpec >> 28) & 3) == 3
    }

    /// Returns `1` for ASan (or ASan-fast), `2` for TSan, `3` for both (`--sanitize=all`), or `0` when ASan/TSan are off.
    pub static fun sanitizerMode(_ optSpec: u32) -> u32 {
        if (optSpec & 262_144) != 0 { return 0 }
        ((optSpec & 512) != 0 ? 1 : 0) | ((optSpec & 4096) != 0 ? 2 : 0)
    }

    private static fun optPassForAsanLinux(level: u32, isFastPgse: bool) -> Str {
        if isFastPgse {
            switch level {
                case 0 { return "asan" }
                case 1 { return "asan,default<O1>" }
                case 3 { return "asan,default<O3>" }
                default { return "asan,default<O2>" }
            }
        }
        switch level {
            case 0 { "asan" }
            case 1 { "function(sroa,early-cse),asan,default<O1>" }
            case 3 { "function(sroa,early-cse),asan,default<O3>" }
            default { "function(sroa,early-cse),asan,default<O2>" }
        }
    }

    private static fun optPassForAsanDarwin(level: u32, isFastPgse: bool) -> Str {
        if isFastPgse {
            switch level {
                case 0 { return "asan<use-after-scope>" }
                case 1 { return "asan<use-after-scope>,default<O1>" }
                case 3 { return "asan<use-after-scope>,default<O3>" }
                default { return "asan<use-after-scope>,default<O2>" }
            }
        }
        switch level {
            case 0 { "asan<use-after-scope>" }
            case 1 { "function(sroa,early-cse),asan<use-after-scope>,default<O1>" }
            case 3 { "function(sroa,early-cse),asan<use-after-scope>,default<O3>" }
            default { "function(sroa,early-cse),asan<use-after-scope>,default<O2>" }
        }
    }

    private static fun optPassForSanitizer(level: u32, isTsan: bool, isFastPgse: bool) -> Str {
        if !isTsan {
            return Target.os == .linux
                ? DriverLlvmOpt.optPassForAsanLinux(level: level, isFastPgse: isFastPgse)
                : DriverLlvmOpt.optPassForAsanDarwin(level: level, isFastPgse: isFastPgse)
        }
        switch level {
            case 0 { "tsan-module,function(tsan)" }
            case 1 { "function(sroa,early-cse),tsan-module,function(tsan),default<O1>" }
            case 3 { "function(sroa,early-cse),tsan-module,function(tsan),default<O3>" }
            default { "function(sroa,early-cse),tsan-module,function(tsan),default<O2>" }
        }
    }

    private static fun optPassForRtsan(level: u32) -> Str {
        switch level {
            case 0 { "rtsan" }
            case 1 { "rtsan,default<O1>" }
            case 3 { "rtsan,default<O3>" }
            default { "rtsan,default<O2>" }
        }
    }

    /// Maps optimization level + SOTA pipeline flags (`32768=ThinLTO`, `65536=PGO-gen`, `262144=TPDE-fast`, `512=ASan`, `4096=TSan`, `0x4000_0000=PGSE-fast`, `0x8000_0000=RTSan`) to LLVM PassBuilder string.
    pub static fun optPassForSpec(_ optSpec: u32) -> Str {
        let level: u32 = optSpec & 7
        if (optSpec & 262_144) != 0 { return "" }
        let san: u32 = DriverLlvmOpt.sanitizerMode(optSpec)
        if san == 1 || san == 2 {
            return DriverLlvmOpt.optPassForSanitizer(level: level, isTsan: san == 2, isFastPgse: DriverLlvmOpt.isSanitizeFast(optSpec))
        }
        if DriverLlvmOpt.isSanitizeRtsan(optSpec) { return DriverLlvmOpt.optPassForRtsan(level: level) }
        if (optSpec & 131_072) != 0 {
            return level >= 3 ? "pgo-instr-use,default<O3>" : "pgo-instr-use,default<O2>"
        }
        if (optSpec & 65_536) != 0 {
            return level >= 3 ? "pgo-instr-gen,instrprof,default<O3>" : "pgo-instr-gen,instrprof,default<O2>"
        }
        if (optSpec & 32_768) != 0 {
            return level >= 3 ? "thinlto-pre-link<O3>" : "thinlto-pre-link<O2>"
        }
        DriverLlvmOpt.optPassForLevel(level)
    }

    /// Maps optimization level (`0..3`) to the LLVM New Pass Manager pipeline string.
    pub static fun optPassForLevel(_ optLevel: u32) -> Str {
        switch optLevel {
            case 0 { "" }
            case 1 { "default<O1>" }
            case 3 { "default<O3>" }
            default { "default<O2>" }
        }
    }

    private static fun setPassOpt(_ lib: Str, pbo: u64, _ name: Str) {
        let sym: Str = dlsym(lib, name)
        if sym as u64 != 0 {
            let _r: u64 = unsafe { UnsafeRawBuffer.call2(sym, pbo, 1) }
        }
    }

    /// Enables vectorization, loop unrolling, interleaving, and call-graph profiling at `-O2`/`-O3`.
    pub static fun configurePassBuilder(_ lib: Str, pbo: u64, optLevel: u32) {
        if optLevel < 2 {
            return
        }
        DriverLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetLoopInterleaving")
        DriverLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetLoopVectorization")
        DriverLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetSLPVectorization")
        DriverLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetLoopUnrolling")
        DriverLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetCallGraphProfile")
    }

    private static fun maybeCertOptSnapshot(_ lib: Str, modVal: u64, preIrPtr: u64, t0: u64) -> bool {
        if preIrPtr == 0 {
            return true
        }
        let postIrPtr: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMPrintModuleToString"), modVal) }
        let rc: i32 = postIrPtr != 0
        ? DriverCert.certifyLlvmPassSnapshot(t0: t0, preIrPtr as Str, postIrPtr as Str)
        : 4
        let disp: Str = dlsym(lib, "LLVMDisposeMessage")
        let _d0: u64 = unsafe { UnsafeRawBuffer.call1(disp, preIrPtr) }
        if postIrPtr != 0 {
            let _d1: u64 = unsafe { UnsafeRawBuffer.call1(disp, postIrPtr) }
        }
        rc == 0
    }

    private static fun applyFtzMode(_ lib: Str, modVal: u64) {
        let mkAttr: Str = dlsym(lib, "LLVMCreateStringAttribute")
        let addAttr: Str = dlsym(lib, "LLVMAddAttributeAtIndex")
        let getCtx: Str = dlsym(lib, "LLVMGetModuleContext")
        let firstFn: Str = dlsym(lib, "LLVMGetFirstFunction")
        let nextFn: Str = dlsym(lib, "LLVMGetNextFunction")
        let isDecl: Str = dlsym(lib, "LLVMIsDeclaration")
        if (mkAttr as u64) == 0 || (addAttr as u64) == 0 || (firstFn as u64) == 0 {
            return
        }
        let ctx: u64 = unsafe { UnsafeRawBuffer.call1(getCtx, modVal) }
        let kPtr: u64 = "denormal-fp-math"
        let vPtr: u64 = "preserve-sign"
        let attr: u64 = unsafe { UnsafeRawBuffer.call5(mkAttr, ctx, kPtr, 16, vPtr, 13) }
        var cur: u64 = unsafe { UnsafeRawBuffer.call1(firstFn, modVal) }
        while cur != 0 limit 16_384 {
            if (unsafe { UnsafeRawBuffer.call1(isDecl, cur) } & 0xFFFF_FFFF) == 0 {
                let _a: u64 = unsafe { UnsafeRawBuffer.call3(addAttr, cur, 0xFFFF_FFFF, attr) }
            }
            cur = unsafe { UnsafeRawBuffer.call1(nextFn, cur) }
        }
    }

    private static fun applySanitizerAttr(_ lib: Str, modVal: u64, isTsan: bool) {
        let getKind: Str = dlsym(lib, "LLVMGetEnumAttributeKindForName")
        let mkAttr: Str = dlsym(lib, "LLVMCreateEnumAttribute")
        let addAttr: Str = dlsym(lib, "LLVMAddAttributeAtIndex")
        let getCtx: Str = dlsym(lib, "LLVMGetModuleContext")
        let firstFn: Str = dlsym(lib, "LLVMGetFirstFunction")
        let nextFn: Str = dlsym(lib, "LLVMGetNextFunction")
        let isDecl: Str = dlsym(lib, "LLVMIsDeclaration")
        if (getKind as u64) == 0 || (mkAttr as u64) == 0 || (addAttr as u64) == 0 || (firstFn as u64) == 0 { return }
        let name: Str = isTsan ? "sanitize_thread" : "sanitize_address"
        let nLen: u64 = isTsan ? 15 : 16
        let kindId: u64 = unsafe { UnsafeRawBuffer.call2(getKind, name as u64, nLen) } & 0xFFFF_FFFF
        if kindId == 0 { return }
        let ctx: u64 = unsafe { UnsafeRawBuffer.call1(getCtx, modVal) }
        let attr: u64 = unsafe { UnsafeRawBuffer.call3(mkAttr, ctx, kindId, 0) }
        var cur: u64 = unsafe { UnsafeRawBuffer.call1(firstFn, modVal) }
        while cur != 0 limit 16_384 {
            if (unsafe { UnsafeRawBuffer.call1(isDecl, cur) } & 0xFFFF_FFFF) == 0 {
                let _a: u64 = unsafe { UnsafeRawBuffer.call3(addAttr, cur, 0xFFFF_FFFF, attr) }
            }
            cur = unsafe { UnsafeRawBuffer.call1(nextFn, cur) }
        }
    }

    private static fun runPgsePrepass(_ lib: Str, modVal: u64, tmVal: u64, pbo: u64, optLevel: u32) {
        if !DriverLlvmOpt.isSanitizeFast(optLevel) || DriverLlvmOpt.sanitizerMode(optLevel) != 1 { return }
        let _e0: u64 = unsafe { UnsafeRawBuffer.call4(dlsym(lib, "LLVMRunPasses"), modVal, "function(sroa,instcombine,early-cse)" as u64, tmVal, pbo) }
        if _e0 != 0 {
            let _dm: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeErrorMessage"), unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMGetErrorMessage"), _e0) }) }
            return
        }
        let _pg: u32 = DriverLlvmPco.applyPgseNoSanitize(lib, modVal: modVal)
    }

    private static fun setPgoGenFilenameGlobal(_ lib: Str, modVal: u64, _ pgoPath: Str) {
        let pLen: usize = DriverFS.strLength(pgoPath)
        if pLen == 0 { return }
        let ctx: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMGetModuleContext"), modVal) }
        let i8Ty: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMInt8TypeInContext"), ctx) }
        let arrTy: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMArrayType2"), i8Ty, (pLen +% 1) as u64) }
        let g: u64 = unsafe { UnsafeRawBuffer.call3(dlsym(lib, "LLVMAddGlobal"), modVal, arrTy, "__llvm_profile_filename" as u64) }
        let _lk: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMSetLinkage"), g, 5) }
        let visFn: Str = dlsym(lib, "LLVMSetVisibility")
        if visFn as u64 != 0 { let _vs: u64 = unsafe { UnsafeRawBuffer.call2(visFn, g, 1) } }
        let _gc: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMSetGlobalConstant"), g, 1) }
        let csFn: Str = dlsym(lib, "LLVMConstStringInContext2")
        let initV: u64 = unsafe { UnsafeRawBuffer.call4(csFn as u64 != 0 ? csFn : dlsym(lib, "LLVMConstStringInContext"), ctx, pgoPath as u64, pLen as u64, 0) }
        let _si: u64 = unsafe { UnsafeRawBuffer.call2(dlsym(lib, "LLVMSetInitializer"), g, initV) }
    }

    /// Configures LLVM 23 PGO profile path for `--pgo-gen=<path>` or `--pgo-use=<path>` (zero-op when unset!).
    pub static fun applyPgoConfig(_ lib: Str, modVal: u64, optLevel: u32, _ pgoPath: Str) {
        if (optLevel & 196_608) == 0 { return }
        if (optLevel & 65_536) != 0 {
            DriverLlvmOpt.setPgoGenFilenameGlobal(lib, modVal: modVal, pgoPath)
            return
        }
        let parseCl: Str = dlsym(lib, "LLVMParseCommandLineOptions")
        if parseCl as u64 == 0 { return }
        let usePath: Str = (pgoPath as u64 != 0 && DriverFS.strLength(pgoPath) > 0) ? pgoPath : "default.profdata"
        var flagBuf = Span<u8>(stack: 512)
        let p0: usize = DriverFS.copyStr("-pgo-test-profile-file=", &flagBuf, at: 0) -% 1
        let _p1: usize = DriverFS.copyStr(usePath, &flagBuf, at: p0)
        var clArgs = Span<u64>(stack: 2)
        clArgs[0] = "al" as u64
        clArgs[1] = flagBuf.rawPtr as u64
        let _cl: u64 = unsafe { UnsafeRawBuffer.call3(parseCl, 2, clArgs.rawPtr as u64, "al" as u64) }
    }

    private static fun stripPureAttrsForUbsan(_ lib: Str, modVal: u64) {
        let getKind: Str = dlsym(lib, "LLVMGetEnumAttributeKindForName")
        let rmAttr: Str = dlsym(lib, "LLVMRemoveEnumAttributeAtIndex")
        let firstFn: Str = dlsym(lib, "LLVMGetFirstFunction")
        let nextFn: Str = dlsym(lib, "LLVMGetNextFunction")
        let isDecl: Str = dlsym(lib, "LLVMIsDeclaration")
        if (getKind as u64) == 0 || (rmAttr as u64) == 0 || (firstFn as u64) == 0 { return }
        let memK: u64 = unsafe { UnsafeRawBuffer.call2(getKind, "memory" as u64, 6) } & 0xFFFF_FFFF
        let wrK: u64 = unsafe { UnsafeRawBuffer.call2(getKind, "willreturn" as u64, 10) } & 0xFFFF_FFFF
        var cur: u64 = unsafe { UnsafeRawBuffer.call1(firstFn, modVal) }
        while cur != 0 limit 16_384 {
            if (unsafe { UnsafeRawBuffer.call1(isDecl, cur) } & 0xFFFF_FFFF) == 0 {
                if memK != 0 { let _r0: u64 = unsafe { UnsafeRawBuffer.call3(rmAttr, cur, 0xFFFF_FFFF, memK) } }
                if wrK != 0 { let _r1: u64 = unsafe { UnsafeRawBuffer.call3(rmAttr, cur, 0xFFFF_FFFF, wrK) } }
            }
            cur = unsafe { UnsafeRawBuffer.call1(nextFn, cur) }
        }
    }

    /// Runs the DIT prepass, optional `--sanitize=rtsan` / `--sanitize=fast` PGSE prep, and LLVM New Pass Manager pipeline `passes` on `modVal`.
    pub static fun runOptPasses(_ lib: Str, modVal: u64, tmVal: u64, optLevel: u32, _ passes: Str) -> bool {
        if (optLevel & 1_048_576) != 0 { DriverLlvmOpt.applyFtzMode(lib, modVal: modVal) }
        let san: u32 = DriverLlvmOpt.sanitizerMode(optLevel)
        if san == 1 || san == 2 { DriverLlvmOpt.applySanitizerAttr(lib, modVal: modVal, isTsan: san == 2) }
        if DriverLlvmOpt.isSanitizeUbsan(optLevel) { DriverLlvmOpt.stripPureAttrsForUbsan(lib, modVal: modVal) }
        if DriverLlvmOpt.isSanitizeRtsan(optLevel) {
            DriverLlvmPco.preloadRtsanRuntime()
            let _rt: u32 = DriverLlvmPco.applyRtsanAttrs(lib, modVal: modVal)
        }
        if (passes as *u8)[0] == 0 { return true }
        let level: u32 = optLevel & 7
        let t0: u64 = DriverFS.nowNs()
        let preIrPtr: u64 = (optLevel & 128) != 0 ? unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMPrintModuleToString"), modVal) } : 0
        DriverLlvmOpt.runDitPrepass(lib, modVal: modVal, tmVal: tmVal, optLevel: level)
        let pbo: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMCreatePassBuilderOptions")) }
        DriverLlvmOpt.configurePassBuilder(lib, pbo: pbo, optLevel: level)
        DriverLlvmOpt.runPgsePrepass(lib, modVal: modVal, tmVal: tmVal, pbo: pbo, optLevel: optLevel)
        let err: u64 = unsafe { UnsafeRawBuffer.call4(dlsym(lib, "LLVMRunPasses"), modVal, passes as u64, tmVal, pbo) }
        let _dp: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposePassBuilderOptions"), pbo) }
        if err != 0 {
            if preIrPtr != 0 { let _dp0: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeMessage"), preIrPtr) } }
            let msg: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMGetErrorMessage"), err) }
            DriverFS.printStr("al llvm: LLVMRunPasses failed: ")
            if msg != 0 {
                DriverFS.printStr(msg as Str)
                let _dm: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeErrorMessage"), msg) }
            }
            DriverFS.printStr("\n")
            return false
        }
        DriverLlvmOpt.maybeCertOptSnapshot(lib, modVal: modVal, preIrPtr: preIrPtr, t0: t0)
    }

    /// Strips all unreferenced `internal` runtime helpers and unused external declarations from `modVal`
    /// prior to `LLVMVerifyModule` and optimization passes.
    pub static fun pruneDeadModuleFns(_ api: Span<u64>, modVal: u64) {
        if api.count < 107 || api[104] == 0 {
            return
        }
        for _pass in 0..3 {
            var removed: u32 = 0
            var cur: u64 = DriverCapiRtCore.c1(api[101], modVal)
            while cur != 0 limit 16_384 {
                let nxt: u64 = DriverCapiRtCore.c1(api[102], cur)
                if DriverCapiRtCore.c1(api[103], cur) == 0 {
                    let isDecl: bool = (DriverCapiRtCore.c1(api[106], cur) & 0xFFFF_FFFF) != 0
                    let link = (DriverCapiRtCore.c1(api[105], cur) & 0xFFFF_FFFF) as u32
                    if isDecl || link == 8 {
                        let _df: u64 = DriverCapiRtCore.c1(api[104], cur)
                        removed +%= 1
                    }
                }
                cur = nxt
            }
            if removed == 0 {
                break
            }
        }
    }
}

test "DriverLlvmOpt maps opt levels, --sanitize=fast PGSE, --sanitize=rtsan, and un-elided --sanitize=all" {
    expect(DriverLlvmOpt.optPassForLevel(0) == "" && DriverLlvmOpt.optPassForLevel(2) == "default<O2>")
    let fFast: u32 = DriverLlvmOpt.parseOptExtraFlag("--sanitize=fast", curFlags: 2)
    expect(DriverLlvmOpt.sanitizerMode(fFast) == 1 && DriverLlvmOpt.isSanitizeFast(fFast) && !DriverLlvmOpt.isSanitizeRtsan(fFast))
    expect(DriverFS.strEquals(DriverLlvmOpt.optPassForSpec(fFast), Target.os == .linux ? "asan,default<O2>" : "asan<use-after-scope>,default<O2>"))
    let fRt: u32 = DriverLlvmOpt.parseOptExtraFlag("--sanitize=rtsan", curFlags: 2)
    expect(DriverLlvmOpt.sanitizerMode(fRt) == 0 && DriverLlvmOpt.isSanitizeRtsan(fRt) && !DriverLlvmOpt.isSanitizeFast(fRt))
    expect(DriverFS.strEquals(DriverLlvmOpt.optPassForSpec(fRt), "rtsan,default<O2>"))
    let fAll: u32 = DriverLlvmOpt.parseOptExtraFlag("--sanitize=all", curFlags: 2)
    expect(DriverLlvmOpt.sanitizerMode(fAll) == 3 && !DriverLlvmOpt.isSanitizeFast(fAll) && DriverLlvmOpt.isSanitizeUbsan(fAll))
    let fUb: u32 = DriverLlvmOpt.parseOptExtraFlag("--sanitize=ubsan", curFlags: 2)
    expect(DriverLlvmOpt.sanitizerMode(fUb) == 0 && DriverLlvmOpt.isSanitizeUbsan(fUb) && !DriverLlvmOpt.isSanitizeRtsan(fUb))
    let fPg: u32 = DriverLlvmOpt.parseOptExtraFlag("--pgo-gen=/tmp/a.profraw", curFlags: 2)
    let fPu: u32 = DriverLlvmOpt.parseOptExtraFlag("--pgo-use=/tmp/a.profdata", curFlags: 3)
    expect(DriverFS.strEquals(DriverLlvmOpt.optPassForSpec(fPg), "pgo-instr-gen,instrprof,default<O2>") && DriverFS.strEquals(DriverLlvmOpt.optPassForSpec(fPu), "pgo-instr-use,default<O3>"))
    expect(DriverFS.strEquals(DriverLlvmOpt.pgoPathFromArg("--pgo-use=/tmp/a.profdata"), "/tmp/a.profdata"))
}
