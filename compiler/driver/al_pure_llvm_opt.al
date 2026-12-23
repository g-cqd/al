/// Sound LLVM-IR optimization pass helpers: redundant nested `ConstantTime` DIT scope elimination,
/// LLVM New Pass Manager configuration, and dead-function pruning before verification/codegen.
mod compiler.driver.al_pure_llvm_opt

use compiler.driver.al_pure_capi_rt_core
use compiler.driver.al_pure_cert
use compiler.driver.al_pure_fs

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

pub struct PureLlvmOpt {
    private static fun loadSym(_ lib: Str, _ name: Str) -> u64 {
        (dlsym(lib, name)) as u64
    }

    private static fun setAttr(_ ops: Span<u64>, ctx: u64, fnVal: u64, _ name: Str, len: u64, add: bool) {
        let kind: u64 = PureCapiRtCore.c2(ops[5], name as u64, len) & 0xFFFF_FFFF
        if kind == 0 {
            return
        }
        if add {
            let attr: u64 = PureCapiRtCore.c3(ops[6], ctx, kind, 0)
            let _a: u64 = PureCapiRtCore.c3(ops[7], fnVal, 0xFFFF_FFFF, attr)
        } else {
            let _r: u64 = PureCapiRtCore.c3(ops[8], fnVal, 0xFFFF_FFFF, kind)
        }
    }

    private static fun isCallTo(_ ops: Span<u64>, inst: u64, targetFn: u64) -> bool {
        PureCapiRtCore.c1(ops[16], inst) != 0 && PureCapiRtCore.c1(ops[18], inst) == targetFn
    }

    private static fun isScopedOuterGuard(_ ops: Span<u64>, tok: u64, endFn: u64) -> bool {
        var u: u64 = PureCapiRtCore.c1(ops[2], tok)
        if u == 0 {
            return false
        }
        for u != 0 limit 64 {
            let usr: u64 = PureCapiRtCore.c1(ops[4], u)
            if !PureLlvmOpt.isCallTo(ops, inst: usr, targetFn: endFn) {
                return false
            }
            let nxt: u64 = PureCapiRtCore.c1(ops[15], usr)
            if nxt == 0 || PureCapiRtCore.c1(ops[17], nxt) == 0 {
                return false
            }
            u = PureCapiRtCore.c1(ops[3], u)
        }
        true
    }

    private static fun allUsesAreEnd(_ ops: Span<u64>, tok: u64, endFn: u64) -> bool {
        var u: u64 = PureCapiRtCore.c1(ops[2], tok)
        for u != 0 limit 64 {
            if !PureLlvmOpt.isCallTo(ops, inst: PureCapiRtCore.c1(ops[4], u), targetFn: endFn) {
                return false
            }
            u = PureCapiRtCore.c1(ops[3], u)
        }
        true
    }

    private static fun findOuterEntryBegin(_ ops: Span<u64>, fnVal: u64, beginFn: u64) -> u64 {
        let entryBb: u64 = PureCapiRtCore.c1(ops[12], fnVal)
        if entryBb == 0 {
            return 0
        }
        var inst: u64 = PureCapiRtCore.c1(ops[14], entryBb)
        for inst != 0 limit 4096 {
            if PureLlvmOpt.isCallTo(ops, inst: inst, targetFn: beginFn) {
                return inst
            }
            inst = PureCapiRtCore.c1(ops[15], inst)
        }
        0
    }

    private static fun isCtFn(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) -> bool {
        if fnVal == 0 || fnVal == beginFn || fnVal == endFn {
            return false
        }
        if (PureCapiRtCore.c1(ops[11], fnVal) & 0xFFFF_FFFF) != 0 {
            return false
        }
        let outerTok: u64 = PureLlvmOpt.findOuterEntryBegin(ops, fnVal: fnVal, beginFn: beginFn)
        outerTok != 0 && PureLlvmOpt.isScopedOuterGuard(ops, tok: outerTok, endFn: endFn)
    }

    private static fun hasNonCtCaller(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) -> bool {
        if (PureCapiRtCore.c1(ops[24], fnVal) & 0xFFFF_FFFF) != 8 {
            return true
        }
        var u: u64 = PureCapiRtCore.c1(ops[2], fnVal)
        for u != 0 limit 256 {
            let usr: u64 = PureCapiRtCore.c1(ops[4], u)
            let bb: u64 = usr != 0 ? PureCapiRtCore.c1(ops[22], usr) : 0
            let callerFn: u64 = bb != 0 ? PureCapiRtCore.c1(ops[23], bb) : 0
            if callerFn == 0 || !PureLlvmOpt.isCtFn(ops, fnVal: callerFn, beginFn: beginFn, endFn: endFn) {
                return true
            }
            u = PureCapiRtCore.c1(ops[3], u)
        }
        false
    }

    private static fun pinCtBoundaries(_ ops: Span<u64>, ctx: u64, modVal: u64, beginFn: u64, endFn: u64, pinned: inout Span<u64>) -> usize {
        var count: usize = 0
        var fnVal: u64 = PureCapiRtCore.c1(ops[9], modVal)
        for fnVal != 0 limit 16_384 {
            if PureLlvmOpt.isCtFn(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn) && PureLlvmOpt.hasNonCtCaller(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn) {
                if count < pinned.count {
                    pinned[count] = fnVal
                    count +%= 1
                    PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: fnVal, "alwaysinline", len: 12, add: false)
                    PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: fnVal, "noinline", len: 8, add: true)
                }
            }
            fnVal = PureCapiRtCore.c1(ops[10], fnVal)
        }
        count
    }

    private static fun stripInnerPairsInFn(_ ops: Span<u64>, fnVal: u64, outerTok: u64, beginFn: u64, endFn: u64) {
        var bb: u64 = PureCapiRtCore.c1(ops[12], fnVal)
        for bb != 0 limit 8192 {
            var inst: u64 = PureCapiRtCore.c1(ops[14], bb)
            for inst != 0 limit 16_384 {
                var nxt: u64 = PureCapiRtCore.c1(ops[15], inst)
                if inst != outerTok && PureLlvmOpt.isCallTo(ops, inst: inst, targetFn: beginFn) {
                    if PureLlvmOpt.allUsesAreEnd(ops, tok: inst, endFn: endFn) {
                        var u: u64 = PureCapiRtCore.c1(ops[2], inst)
                        for u != 0 limit 64 {
                            let usr: u64 = PureCapiRtCore.c1(ops[4], u)
                            if usr == nxt {
                                nxt = PureCapiRtCore.c1(ops[15], usr)
                            }
                            let _eu: u64 = PureCapiRtCore.c1(ops[19], usr)
                            u = PureCapiRtCore.c1(ops[2], inst)
                        }
                        let _ei: u64 = PureCapiRtCore.c1(ops[19], inst)
                    }
                }
                inst = nxt
            }
            bb = PureCapiRtCore.c1(ops[13], bb)
        }
    }

    private static fun loadOps(_ lib: Str, ops: inout Span<u64>) -> bool {
        ops[0] = PureLlvmOpt.loadSym(lib, "LLVMGetNamedFunction")
        ops[1] = PureLlvmOpt.loadSym(lib, "LLVMGetModuleContext")
        ops[2] = PureLlvmOpt.loadSym(lib, "LLVMGetFirstUse")
        ops[3] = PureLlvmOpt.loadSym(lib, "LLVMGetNextUse")
        ops[4] = PureLlvmOpt.loadSym(lib, "LLVMGetUser")
        ops[5] = PureLlvmOpt.loadSym(lib, "LLVMGetEnumAttributeKindForName")
        ops[6] = PureLlvmOpt.loadSym(lib, "LLVMCreateEnumAttribute")
        ops[7] = PureLlvmOpt.loadSym(lib, "LLVMAddAttributeAtIndex")
        ops[8] = PureLlvmOpt.loadSym(lib, "LLVMRemoveEnumAttributeAtIndex")
        ops[9] = PureLlvmOpt.loadSym(lib, "LLVMGetFirstFunction")
        ops[10] = PureLlvmOpt.loadSym(lib, "LLVMGetNextFunction")
        ops[11] = PureLlvmOpt.loadSym(lib, "LLVMIsDeclaration")
        ops[12] = PureLlvmOpt.loadSym(lib, "LLVMGetFirstBasicBlock")
        ops[13] = PureLlvmOpt.loadSym(lib, "LLVMGetNextBasicBlock")
        ops[14] = PureLlvmOpt.loadSym(lib, "LLVMGetFirstInstruction")
        ops[15] = PureLlvmOpt.loadSym(lib, "LLVMGetNextInstruction")
        ops[16] = PureLlvmOpt.loadSym(lib, "LLVMIsACallInst")
        ops[17] = PureLlvmOpt.loadSym(lib, "LLVMIsAReturnInst")
        ops[18] = PureLlvmOpt.loadSym(lib, "LLVMGetCalledValue")
        ops[19] = PureLlvmOpt.loadSym(lib, "LLVMInstructionEraseFromParent")
        ops[20] = PureLlvmOpt.loadSym(lib, "LLVMCreatePassBuilderOptions")
        ops[21] = PureLlvmOpt.loadSym(lib, "LLVMRunPasses")
        ops[22] = PureLlvmOpt.loadSym(lib, "LLVMGetInstructionParent")
        ops[23] = PureLlvmOpt.loadSym(lib, "LLVMGetBasicBlockParent")
        ops[24] = PureLlvmOpt.loadSym(lib, "LLVMGetLinkage")
        for i in 0..25 {
            if ops[i] == 0 {
                return false
            }
        }
        true
    }

    private static fun stripModuleDit(_ ops: Span<u64>, modVal: u64, beginFn: u64, endFn: u64) {
        var fnVal: u64 = PureCapiRtCore.c1(ops[9], modVal)
        for fnVal != 0 limit 16_384 {
            if fnVal != beginFn && fnVal != endFn && (PureCapiRtCore.c1(ops[11], fnVal) & 0xFFFF_FFFF) == 0 {
                let outerTok: u64 = PureLlvmOpt.findOuterEntryBegin(ops, fnVal: fnVal, beginFn: beginFn)
                if outerTok != 0 && PureLlvmOpt.isScopedOuterGuard(ops, tok: outerTok, endFn: endFn) {
                    PureLlvmOpt.stripInnerPairsInFn(ops, fnVal: fnVal, outerTok: outerTok, beginFn: beginFn, endFn: endFn)
                }
            }
            fnVal = PureCapiRtCore.c1(ops[10], fnVal)
        }
    }

    private static fun runInlineStripRounds(_ lib: Str, _ ops: Span<u64>, modVal: u64, tmVal: u64, beginFn: u64, endFn: u64) {
        let pbo: u64 = unsafe { UnsafeRawBuffer.call0(ops[20] as Str) }
        for _round in 0..2 {
            let err: u64 = PureCapiRtCore.c4(ops[21], modVal, "function(sroa),cgscc(inline)" as u64, tmVal, pbo)
            if err != 0 {
                let _de: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeErrorMessage"), unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMGetErrorMessage"), err) }) }
                break
            }
            PureLlvmOpt.stripModuleDit(ops, modVal: modVal, beginFn: beginFn, endFn: endFn)
        }
        let _dp: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposePassBuilderOptions"), pbo) }
    }

    /// Runs `function(sroa),cgscc(inline)` + redundant nested DIT elimination before `default<O2/O3>`.
    /// Returns immediately with zero overhead when the module has no `ConstantTime__beginTimingSafe` callers.
    pub static fun runDitPrepass(_ lib: Str, modVal: u64, tmVal: u64, optLevel: u32) {
        if optLevel < 2 {
            return
        }
        var ops = Span<u64>(stack: 25)
        if !PureLlvmOpt.loadOps(lib, &ops) {
            return
        }
        let beginFn: u64 = PureCapiRtCore.c2(ops[0], modVal, "ConstantTime__beginTimingSafe" as u64)
        let endFn: u64 = PureCapiRtCore.c2(ops[0], modVal, "ConstantTime__endTimingSafe" as u64)
        if beginFn == 0 || endFn == 0 || PureCapiRtCore.c1(ops[2], beginFn) == 0 {
            return
        }
        let ctx: u64 = PureCapiRtCore.c1(ops[1], modVal)
        PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: beginFn, "alwaysinline", len: 12, add: false)
        PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: endFn, "alwaysinline", len: 12, add: false)
        PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: beginFn, "noinline", len: 8, add: true)
        PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: endFn, "noinline", len: 8, add: true)
        var pinned = Span<u64>(stack: 128)
        let pinCnt: usize = PureLlvmOpt.pinCtBoundaries(ops, ctx: ctx, modVal: modVal, beginFn: beginFn, endFn: endFn, &pinned)
        PureLlvmOpt.runInlineStripRounds(lib, ops, modVal: modVal, tmVal: tmVal, beginFn: beginFn, endFn: endFn)
        for i in 0..pinCnt {
            PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: pinned[i], "noinline", len: 8, add: false)
        }
        PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: beginFn, "noinline", len: 8, add: false)
        PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: endFn, "noinline", len: 8, add: false)
        PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: beginFn, "alwaysinline", len: 12, add: true)
        PureLlvmOpt.setAttr(ops, ctx: ctx, fnVal: endFn, "alwaysinline", len: 12, add: true)
    }

    private static fun parseFpAndCertFlag(_ arg: Str, curFlags: u32) -> u32 {
        if PureFS.strEquals(arg, "--cert-llvm") {
            return curFlags | 128
        }
        if PureFS.strEquals(arg, "--cert-tpde") {
            return (curFlags & 0xFFFF_FFF8) | 262_144 | 4096
        }
        if PureFS.strEquals(arg, "--fp-mode=ftz") {
            return curFlags | 1_048_576
        }
        if PureFS.strEquals(arg, "--fp-mode=ieee") {
            return curFlags & 0xFFEF_FFFF
        }
        if PureFS.strEquals(arg, "--shared") {
            return curFlags | 16
        }
        PureFS.strEquals(arg, "--check-ffi-preconditions") ? (curFlags | 8192) : curFlags
    }

    private static fun parseSotaFlagExt(_ arg: Str, curFlags: u32) -> u32 {
        if PureFS.strEquals(arg, "--strict-ct") || PureFS.strEquals(arg, "--doc") {
            return curFlags | 524_288
        }
        if PureFS.strEquals(arg, "--export-smt") {
            return curFlags | 1_048_576
        }
        if PureFS.strEquals(arg, "--check-leaks") {
            return curFlags | 2_097_152
        }
        if PureFS.strEquals(arg, "--debug") || PureFS.strEquals(arg, "-g") {
            return curFlags | 4_194_304
        }
        if PureFS.strEquals(arg, "--no-proof-cache") || PureFS.strEquals(arg, "--all-targets") {
            return curFlags | 8_388_608
        }
        PureLlvmOpt.parseFpAndCertFlag(arg, curFlags: curFlags)
    }

    /// Maps SOTA & ecosystem pipeline flags into CLI flag bits.
    pub static fun parseSotaFlag(_ arg: Str, curFlags: u32) -> u32 {
        if PureFS.strEquals(arg, "--lto=thin") {
            return curFlags | 32_768
        }
        if PureFS.strEquals(arg, "--pgo-gen") {
            return curFlags | 65_536
        }
        if PureFS.strEquals(arg, "--pgo-use") {
            return curFlags | 131_072
        }
        if PureFS.strEquals(arg, "--fast") {
            return (curFlags & 0xFFFF_FFF8) | 262_144
        }
        PureLlvmOpt.parseSotaFlagExt(arg, curFlags: curFlags)
    }

    private static fun isCertOrDebugFlag(_ arg: Str) -> bool {
        PureFS.strEquals(arg, "--debug") || PureFS.strEquals(arg, "-g")
            || PureFS.strEquals(arg, "--no-proof-cache") || PureFS.strEquals(arg, "--all-targets")
            || PureFS.strEquals(arg, "--doc") || PureFS.strEquals(arg, "--shared")
            || PureFS.strEquals(arg, "--cert-llvm") || PureFS.strEquals(arg, "--cert-tpde")
            || PureFS.strEquals(arg, "--fp-mode=ftz") || PureFS.strEquals(arg, "--fp-mode=ieee")
            || PureFS.strEquals(arg, "--check-ffi-preconditions")
    }

    /// Returns `true` when `arg` is a SOTA or ecosystem CLI flag.
    pub static fun isSotaFlag(_ arg: Str) -> bool {
        PureFS.strEquals(arg, "--lto=thin") || PureFS.strEquals(arg, "--pgo-gen")
            || PureFS.strEquals(arg, "--pgo-use") || PureFS.strEquals(arg, "--fast")
            || PureFS.strEquals(arg, "--strict-ct") || PureFS.strEquals(arg, "--export-smt")
            || PureFS.strEquals(arg, "--check-leaks") || PureLlvmOpt.isCertOrDebugFlag(arg)
    }

    /// Parses a decimal millisecond timeout string into seconds (`1..3600`, encoded in bits `24..31` of `optFlags`).
    pub static fun parseTimeoutMsFlag(_ val: Str, curFlags: u32) -> u32 {
        let n: usize = PureFS.strLength(val)
        var ms: u32 = 0
        for i in 0..(n < 9 ? n : 9) {
            let b: u8 = (val as *u8)[i]
            if b < 48 || b > 57 {
                break
            }
            ms = ms *% 10 +% ((b -% 48) as u32)
        }
        let secsRaw: u32 = (ms +% 999) / 1000
        let secs: u32 = secsRaw == 0 ? 1 : (secsRaw > 255 ? 255 : secsRaw)
        (curFlags & 0x00FF_FFFF) | (secs << 24)
    }

    /// Maps optimization level + SOTA pipeline flags (`32768=ThinLTO`, `65536=PGO-gen`, `262144=TPDE-fast`) to LLVM PassBuilder string.
    pub static fun optPassForSpec(_ optSpec: u32) -> Str {
        let level: u32 = optSpec & 7
        if (optSpec & 262_144) != 0 {
            return ""
        }
        if (optSpec & 65_536) != 0 {
            return level >= 3 ? "pgo-instr-gen,instrprof,default<O3>" : "pgo-instr-gen,instrprof,default<O2>"
        }
        if (optSpec & 32_768) != 0 {
            return level >= 3 ? "thinlto-pre-link<O3>" : "thinlto-pre-link<O2>"
        }
        PureLlvmOpt.optPassForLevel(level)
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
        PureLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetLoopInterleaving")
        PureLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetLoopVectorization")
        PureLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetSLPVectorization")
        PureLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetLoopUnrolling")
        PureLlvmOpt.setPassOpt(lib, pbo: pbo, "LLVMPassBuilderOptionsSetCallGraphProfile")
    }

    private static fun maybeCertOptSnapshot(_ lib: Str, modVal: u64, preIrPtr: u64, t0: u64) -> bool {
        if preIrPtr == 0 {
            return true
        }
        let postIrPtr: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMPrintModuleToString"), modVal) }
        let rc: i32 = postIrPtr != 0
        ? PureCert.certifyLlvmPassSnapshot(t0: t0, preIrPtr as Str, postIrPtr as Str)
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
        for cur != 0 limit 16_384 {
            if (unsafe { UnsafeRawBuffer.call1(isDecl, cur) } & 0xFFFF_FFFF) == 0 {
                let _a: u64 = unsafe { UnsafeRawBuffer.call3(addAttr, cur, 0xFFFF_FFFF, attr) }
            }
            cur = unsafe { UnsafeRawBuffer.call1(nextFn, cur) }
        }
    }

    /// Runs the DIT prepass and LLVM New Pass Manager pipeline `passes` on `modVal`.
    pub static fun runOptPasses(_ lib: Str, modVal: u64, tmVal: u64, optLevel: u32, _ passes: Str) -> bool {
        if (optLevel & 1_048_576) != 0 {
            PureLlvmOpt.applyFtzMode(lib, modVal: modVal)
        }
        if (passes as *u8)[0] == 0 {
            return true
        }
        let level: u32 = optLevel & 7
        let t0: u64 = PureFS.nowNs()
        let preIrPtr: u64 = (optLevel & 128) != 0 ? unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMPrintModuleToString"), modVal) } : 0
        PureLlvmOpt.runDitPrepass(lib, modVal: modVal, tmVal: tmVal, optLevel: level)
        let pbo: u64 = unsafe { UnsafeRawBuffer.call0(dlsym(lib, "LLVMCreatePassBuilderOptions")) }
        PureLlvmOpt.configurePassBuilder(lib, pbo: pbo, optLevel: level)
        let err: u64 = unsafe { UnsafeRawBuffer.call4(
                dlsym(lib, "LLVMRunPasses"), modVal, passes as u64, tmVal, pbo
            ) }
        let _dp: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposePassBuilderOptions"), pbo) }
        if err != 0 {
            if preIrPtr != 0 {
                let _dp0: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeMessage"), preIrPtr) }
            }
            let msg: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMGetErrorMessage"), err) }
            PureFS.printStr("al-pure-llvm: LLVMRunPasses failed: ")
            if msg != 0 {
                PureFS.printStr(msg as Str)
                let _dm: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeErrorMessage"), msg) }
            }
            PureFS.printStr("\n")
            return false
        }
        PureLlvmOpt.maybeCertOptSnapshot(lib, modVal: modVal, preIrPtr: preIrPtr, t0: t0)
    }

    /// Strips all unreferenced `internal` runtime helpers and unused external declarations from `modVal`
    /// prior to `LLVMVerifyModule` and optimization passes.
    pub static fun pruneDeadModuleFns(_ api: Span<u64>, modVal: u64) {
        if api.count < 107 || api[104] == 0 {
            return
        }
        for _pass in 0..3 {
            var removed: u32 = 0
            var cur: u64 = PureCapiRtCore.c1(api[101], modVal)
            for cur != 0 limit 16_384 {
                let nxt: u64 = PureCapiRtCore.c1(api[102], cur)
                if PureCapiRtCore.c1(api[103], cur) == 0 {
                    let isDecl: bool = (PureCapiRtCore.c1(api[106], cur) & 0xFFFF_FFFF) != 0
                    let link = (PureCapiRtCore.c1(api[105], cur) & 0xFFFF_FFFF) as u32
                    if isDecl || link == 8 {
                        let _df: u64 = PureCapiRtCore.c1(api[104], cur)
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

test "PureLlvmOpt optPassForLevel maps levels 0..3 to expected LLVM pipelines" {
    expect(PureLlvmOpt.optPassForLevel(0) == "")
    expect(PureLlvmOpt.optPassForLevel(1) == "default<O1>")
    expect(PureLlvmOpt.optPassForLevel(2) == "default<O2>")
    expect(PureLlvmOpt.optPassForLevel(3) == "default<O3>")
}
