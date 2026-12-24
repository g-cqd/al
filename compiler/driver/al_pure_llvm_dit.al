/// Sound interprocedural & intra-procedural nested `ConstantTime` (`PSTATE.DIT`) elision pass.
///
/// Strips redundant `ConstantTime__beginTimingSafe` / `ConstantTime__endTimingSafe` transitions
/// from:
///   1. Internal (`internal` linkage) `constant_time` helpers whose EVERY use is a direct call
///      from another `constant_time` function (so every live path from outside the CT call graph
///      MUST pass through a boundary CT function that retains its outer `PSTATE.DIT` guard), and
///   2. Inlined nested DIT pairs inside an outer scoped `constant_time` entry function.
mod compiler.driver.al_pure_llvm_dit

use compiler.driver.al_pure_capi_rt_core

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Sound interprocedural nested-DIT elision pass executed before `default<O2/O3>`.
pub struct PureLlvmDit {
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
            if !PureLlvmDit.isCallTo(ops, inst: usr, targetFn: endFn) {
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
            if !PureLlvmDit.isCallTo(ops, inst: PureCapiRtCore.c1(ops[4], u), targetFn: endFn) {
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
            if PureLlvmDit.isCallTo(ops, inst: inst, targetFn: beginFn) {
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
        let outerTok: u64 = PureLlvmDit.findOuterEntryBegin(ops, fnVal: fnVal, beginFn: beginFn)
        outerTok != 0 && PureLlvmDit.isScopedOuterGuard(ops, tok: outerTok, endFn: endFn)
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
            if callerFn == 0 || !PureLlvmDit.isCtFn(ops, fnVal: callerFn, beginFn: beginFn, endFn: endFn) {
                return true
            }
            u = PureCapiRtCore.c1(ops[3], u)
        }
        false
    }

    private static fun hasCtCaller(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) -> bool {
        var u: u64 = PureCapiRtCore.c1(ops[2], fnVal)
        for u != 0 limit 256 {
            let usr: u64 = PureCapiRtCore.c1(ops[4], u)
            let bb: u64 = usr != 0 ? PureCapiRtCore.c1(ops[22], usr) : 0
            let callerFn: u64 = bb != 0 ? PureCapiRtCore.c1(ops[23], bb) : 0
            if callerFn != 0 && callerFn != fnVal && PureLlvmDit.isCtFn(ops, fnVal: callerFn, beginFn: beginFn, endFn: endFn) {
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
            // Only pin ROOT CT boundaries (called from non-CT, with NO CT caller) so dual-called CT helpers
            // (e.g., ChaCha20.xorStreamSimd, Poly1305.macAEAD) inline into ChaCha20Poly1305.seal and shed inner DIT!
            if PureLlvmDit.isCtFn(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
                && PureLlvmDit.hasNonCtCaller(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
                && !PureLlvmDit.hasCtCaller(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
            {
                if count < pinned.count {
                    pinned[count] = fnVal
                    count +%= 1
                    PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: fnVal, "alwaysinline", len: 12, add: false)
                    PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: fnVal, "noinline", len: 8, add: true)
                }
            }
            fnVal = PureCapiRtCore.c1(ops[10], fnVal)
        }
        count
    }

    private static fun eraseDitTok(_ ops: Span<u64>, tok: u64) {
        var u: u64 = PureCapiRtCore.c1(ops[2], tok)
        for u != 0 limit 64 {
            let _eu: u64 = PureCapiRtCore.c1(ops[19], PureCapiRtCore.c1(ops[4], u))
            u = PureCapiRtCore.c1(ops[2], tok)
        }
        let _ei: u64 = PureCapiRtCore.c1(ops[19], tok)
    }

    private static fun inCtSet(_ ctFns: Span<u64>, cnt: usize, fnVal: u64) -> bool {
        for i in 0..cnt {
            if ctFns[i] == fnVal {
                return true
            }
        }
        false
    }

    private static fun allUsesFromCtSet(_ ops: Span<u64>, fnVal: u64, _ ctFns: Span<u64>, ctCnt: usize) -> bool {
        if (PureCapiRtCore.c1(ops[24], fnVal) & 0xFFFF_FFFF) != 8 {
            return false
        }
        var u: u64 = PureCapiRtCore.c1(ops[2], fnVal)
        if u == 0 {
            return false
        }
        for u != 0 limit 512 {
            let usr: u64 = PureCapiRtCore.c1(ops[4], u)
            if !PureLlvmDit.isCallTo(ops, inst: usr, targetFn: fnVal) {
                return false
            }
            let bb: u64 = PureCapiRtCore.c1(ops[22], usr)
            let caller: u64 = bb != 0 ? PureCapiRtCore.c1(ops[23], bb) : 0
            if caller == 0 || caller == fnVal || !PureLlvmDit.inCtSet(ctFns, cnt: ctCnt, fnVal: caller) {
                return false
            }
            u = PureCapiRtCore.c1(ops[3], u)
        }
        u == 0
    }

    private static fun stripProtectedCalleeDits(_ ops: Span<u64>, modVal: u64, beginFn: u64, endFn: u64) {
        var ctFns = Span<u64>(stack: 512)
        var ctCnt: usize = 0
        var fnVal: u64 = PureCapiRtCore.c1(ops[9], modVal)
        for fnVal != 0 limit 16_384 {
            if PureLlvmDit.isCtFn(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn) && ctCnt < ctFns.count {
                ctFns[ctCnt] = fnVal
                ctCnt +%= 1
            }
            fnVal = PureCapiRtCore.c1(ops[10], fnVal)
        }
        var toStrip = Span<u64>(stack: 512)
        var stripCnt: usize = 0
        for i in 0..ctCnt {
            if PureLlvmDit.allUsesFromCtSet(ops, fnVal: ctFns[i], ctFns, ctCnt: ctCnt) {
                toStrip[stripCnt] = ctFns[i]
                stripCnt +%= 1
            }
        }
        for i in 0..stripCnt {
            let tok: u64 = PureLlvmDit.findOuterEntryBegin(ops, fnVal: toStrip[i], beginFn: beginFn)
            if tok != 0 && PureLlvmDit.allUsesAreEnd(ops, tok: tok, endFn: endFn) {
                PureLlvmDit.eraseDitTok(ops, tok: tok)
            }
        }
    }

    private static fun stripInnerPairsInFn(_ ops: Span<u64>, fnVal: u64, outerTok: u64, beginFn: u64, endFn: u64) {
        var bb: u64 = PureCapiRtCore.c1(ops[12], fnVal)
        for bb != 0 limit 8192 {
            var inst: u64 = PureCapiRtCore.c1(ops[14], bb)
            for inst != 0 limit 16_384 {
                var nxt: u64 = PureCapiRtCore.c1(ops[15], inst)
                if inst != outerTok && PureLlvmDit.isCallTo(ops, inst: inst, targetFn: beginFn) && PureLlvmDit.allUsesAreEnd(ops, tok: inst, endFn: endFn) {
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
                inst = nxt
            }
            bb = PureCapiRtCore.c1(ops[13], bb)
        }
    }

    /// Merges adjacent/sequential `endTimingSafe(t1)` ... `beginTimingSafe()` pairs within the same basic block
    /// into one continuous DIT-protected span (replacing all uses of `t2` with `t1` and erasing `end(t1)` + `begin2`).
    private static fun coalesceAdjacentDitInFn(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) {
        var bb: u64 = PureCapiRtCore.c1(ops[12], fnVal)
        for bb != 0 limit 8192 {
            var lastEnd: u64 = 0
            var lastTok: u64 = 0
            var inst: u64 = PureCapiRtCore.c1(ops[14], bb)
            for inst != 0 limit 16_384 {
                var nxt: u64 = PureCapiRtCore.c1(ops[15], inst)
                if PureLlvmDit.isCallTo(ops, inst: inst, targetFn: endFn) {
                    lastEnd = inst
                    lastTok = PureCapiRtCore.c2(ops[25], inst, 0)
                } else if lastEnd != 0 && lastTok != 0 && PureLlvmDit.isCallTo(ops, inst: inst, targetFn: beginFn)
                    && PureLlvmDit.allUsesAreEnd(ops, tok: inst, endFn: endFn)
                {
                    let _ra: u64 = PureCapiRtCore.c2(ops[26], inst, lastTok)
                    let _ee: u64 = PureCapiRtCore.c1(ops[19], lastEnd)
                    let _eb: u64 = PureCapiRtCore.c1(ops[19], inst)
                    lastEnd = 0
                    lastTok = 0
                } else if PureCapiRtCore.c1(ops[16], inst) != 0 {
                    // Any intervening call or inline asm (including `isDITEnabled()` / non-CT FFI) breaks coalescing.
                    lastEnd = 0
                    lastTok = 0
                }
                inst = nxt
            }
            bb = PureCapiRtCore.c1(ops[13], bb)
        }
    }

    private static fun loadOps(_ lib: Str, ops: inout Span<u64>) -> bool {
        ops[0] = PureLlvmDit.loadSym(lib, "LLVMGetNamedFunction")
        ops[1] = PureLlvmDit.loadSym(lib, "LLVMGetModuleContext")
        ops[2] = PureLlvmDit.loadSym(lib, "LLVMGetFirstUse")
        ops[3] = PureLlvmDit.loadSym(lib, "LLVMGetNextUse")
        ops[4] = PureLlvmDit.loadSym(lib, "LLVMGetUser")
        ops[5] = PureLlvmDit.loadSym(lib, "LLVMGetEnumAttributeKindForName")
        ops[6] = PureLlvmDit.loadSym(lib, "LLVMCreateEnumAttribute")
        ops[7] = PureLlvmDit.loadSym(lib, "LLVMAddAttributeAtIndex")
        ops[8] = PureLlvmDit.loadSym(lib, "LLVMRemoveEnumAttributeAtIndex")
        ops[9] = PureLlvmDit.loadSym(lib, "LLVMGetFirstFunction")
        ops[10] = PureLlvmDit.loadSym(lib, "LLVMGetNextFunction")
        ops[11] = PureLlvmDit.loadSym(lib, "LLVMIsDeclaration")
        ops[12] = PureLlvmDit.loadSym(lib, "LLVMGetFirstBasicBlock")
        ops[13] = PureLlvmDit.loadSym(lib, "LLVMGetNextBasicBlock")
        ops[14] = PureLlvmDit.loadSym(lib, "LLVMGetFirstInstruction")
        ops[15] = PureLlvmDit.loadSym(lib, "LLVMGetNextInstruction")
        ops[16] = PureLlvmDit.loadSym(lib, "LLVMIsACallInst")
        ops[17] = PureLlvmDit.loadSym(lib, "LLVMIsAReturnInst")
        ops[18] = PureLlvmDit.loadSym(lib, "LLVMGetCalledValue")
        ops[19] = PureLlvmDit.loadSym(lib, "LLVMInstructionEraseFromParent")
        ops[20] = PureLlvmDit.loadSym(lib, "LLVMCreatePassBuilderOptions")
        ops[21] = PureLlvmDit.loadSym(lib, "LLVMRunPasses")
        ops[22] = PureLlvmDit.loadSym(lib, "LLVMGetInstructionParent")
        ops[23] = PureLlvmDit.loadSym(lib, "LLVMGetBasicBlockParent")
        ops[24] = PureLlvmDit.loadSym(lib, "LLVMGetLinkage")
        ops[25] = PureLlvmDit.loadSym(lib, "LLVMGetOperand")
        ops[26] = PureLlvmDit.loadSym(lib, "LLVMReplaceAllUsesWith")
        for i in 0..27 {
            if ops[i] == 0 {
                return false
            }
        }
        true
    }

    /// Erases empty `beginTimingSafe()` immediately followed by `endTimingSafe(tok)` (0 instructions inside).
    private static fun stripEmptyDitInFn(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) {
        var bb: u64 = PureCapiRtCore.c1(ops[12], fnVal)
        for bb != 0 limit 8192 {
            var inst: u64 = PureCapiRtCore.c1(ops[14], bb)
            for inst != 0 limit 16_384 {
                var nxt: u64 = PureCapiRtCore.c1(ops[15], inst)
                if PureLlvmDit.isCallTo(ops, inst: inst, targetFn: beginFn) && nxt != 0
                    && PureLlvmDit.isCallTo(ops, inst: nxt, targetFn: endFn)
                    && PureCapiRtCore.c2(ops[25], nxt, 0) == inst
                    && PureLlvmDit.allUsesAreEnd(ops, tok: inst, endFn: endFn)
                {
                    let u0: u64 = PureCapiRtCore.c1(ops[2], inst)
                    if u0 != 0 && PureCapiRtCore.c1(ops[3], u0) == 0 {
                        let afterEnd: u64 = PureCapiRtCore.c1(ops[15], nxt)
                        let _ee: u64 = PureCapiRtCore.c1(ops[19], nxt)
                        let _eb: u64 = PureCapiRtCore.c1(ops[19], inst)
                        nxt = afterEnd
                    }
                }
                inst = nxt
            }
            bb = PureCapiRtCore.c1(ops[13], bb)
        }
    }

    private static fun stripModuleDit(_ ops: Span<u64>, modVal: u64, beginFn: u64, endFn: u64) {
        var fnVal: u64 = PureCapiRtCore.c1(ops[9], modVal)
        for fnVal != 0 limit 16_384 {
            if fnVal != beginFn && fnVal != endFn && (PureCapiRtCore.c1(ops[11], fnVal) & 0xFFFF_FFFF) == 0 {
                let outerTok: u64 = PureLlvmDit.findOuterEntryBegin(ops, fnVal: fnVal, beginFn: beginFn)
                if outerTok != 0 && PureLlvmDit.isScopedOuterGuard(ops, tok: outerTok, endFn: endFn) {
                    PureLlvmDit.stripInnerPairsInFn(ops, fnVal: fnVal, outerTok: outerTok, beginFn: beginFn, endFn: endFn)
                }
                PureLlvmDit.coalesceAdjacentDitInFn(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
                PureLlvmDit.stripEmptyDitInFn(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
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
            PureLlvmDit.stripModuleDit(ops, modVal: modVal, beginFn: beginFn, endFn: endFn)
        }
        let _dp: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposePassBuilderOptions"), pbo) }
    }

    /// Runs interprocedural nested-DIT elision + `function(sroa),cgscc(inline)` before `default<O2/O3>`.
    pub static fun runDitPrepass(_ lib: Str, modVal: u64, tmVal: u64, optLevel: u32) {
        if optLevel < 2 {
            return
        }
        var ops = Span<u64>(stack: 27)
        if !PureLlvmDit.loadOps(lib, &ops) {
            return
        }
        let beginFn: u64 = PureCapiRtCore.c2(ops[0], modVal, "ConstantTime__beginTimingSafe" as u64)
        let endFn: u64 = PureCapiRtCore.c2(ops[0], modVal, "ConstantTime__endTimingSafe" as u64)
        if beginFn == 0 || endFn == 0 || PureCapiRtCore.c1(ops[2], beginFn) == 0 {
            return
        }
        let ctx: u64 = PureCapiRtCore.c1(ops[1], modVal)
        PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "alwaysinline", len: 12, add: false)
        PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "alwaysinline", len: 12, add: false)
        PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "noinline", len: 8, add: true)
        PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "noinline", len: 8, add: true)
        PureLlvmDit.stripProtectedCalleeDits(ops, modVal: modVal, beginFn: beginFn, endFn: endFn)
        var pinned = Span<u64>(stack: 128)
        let pinCnt: usize = PureLlvmDit.pinCtBoundaries(ops, ctx: ctx, modVal: modVal, beginFn: beginFn, endFn: endFn, &pinned)
        PureLlvmDit.runInlineStripRounds(lib, ops, modVal: modVal, tmVal: tmVal, beginFn: beginFn, endFn: endFn)
        for i in 0..pinCnt {
            PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: pinned[i], "noinline", len: 8, add: false)
        }
        PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "noinline", len: 8, add: false)
        PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "noinline", len: 8, add: false)
        PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "alwaysinline", len: 12, add: true)
        PureLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "alwaysinline", len: 12, add: true)
    }
}
