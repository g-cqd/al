/// Sound interprocedural & intra-procedural nested `ConstantTime` (`PSTATE.DIT`) elision pass.
///
/// Strips redundant `ConstantTime__beginTimingSafe` / `ConstantTime__endTimingSafe` transitions
/// from:
///   1. Internal (`internal` linkage) `constant_time` helpers whose EVERY use is a direct call
///      from another `constant_time` function (so every live path from outside the CT call graph
///      MUST pass through a boundary CT function that retains its outer `PSTATE.DIT` guard), and
///   2. Inlined nested DIT pairs inside an outer scoped `constant_time` entry function.
mod compiler.driver.al_llvm_dit

use compiler.driver.al_capi_rt_core

native fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Sound interprocedural nested-DIT elision pass executed before `default<O2/O3>`.
pub struct DriverLlvmDit {
    private static fun loadSym(_ lib: Str, _ name: Str) -> u64 {
        (dlsym(lib, name)) as u64
    }

    private static fun setAttr(_ ops: Span<u64>, ctx: u64, fnVal: u64, _ name: Str, len: u64, add: bool) {
        let kind: u64 = DriverCapiRtCore.c2(ops[5], name as u64, len) & 0xFFFF_FFFF
        if kind == 0 {
            return
        }
        if add {
            let attr: u64 = DriverCapiRtCore.c3(ops[6], ctx, kind, 0)
            let _a: u64 = DriverCapiRtCore.c3(ops[7], fnVal, 0xFFFF_FFFF, attr)
        } else {
            let _r: u64 = DriverCapiRtCore.c3(ops[8], fnVal, 0xFFFF_FFFF, kind)
        }
    }

    private static fun isCallTo(_ ops: Span<u64>, inst: u64, targetFn: u64) -> bool {
        DriverCapiRtCore.c1(ops[16], inst) != 0 && DriverCapiRtCore.c1(ops[18], inst) == targetFn
    }

    private static fun isScopedOuterGuard(_ ops: Span<u64>, tok: u64, endFn: u64) -> bool {
        var u: u64 = DriverCapiRtCore.c1(ops[2], tok)
        if u == 0 {
            return false
        }
        for u != 0 limit 64 {
            let usr: u64 = DriverCapiRtCore.c1(ops[4], u)
            if !DriverLlvmDit.isCallTo(ops, inst: usr, targetFn: endFn) {
                return false
            }
            let nxt: u64 = DriverCapiRtCore.c1(ops[15], usr)
            if nxt == 0 || DriverCapiRtCore.c1(ops[17], nxt) == 0 {
                return false
            }
            u = DriverCapiRtCore.c1(ops[3], u)
        }
        true
    }

    private static fun allUsesAreEnd(_ ops: Span<u64>, tok: u64, endFn: u64) -> bool {
        var u: u64 = DriverCapiRtCore.c1(ops[2], tok)
        for u != 0 limit 64 {
            if !DriverLlvmDit.isCallTo(ops, inst: DriverCapiRtCore.c1(ops[4], u), targetFn: endFn) {
                return false
            }
            u = DriverCapiRtCore.c1(ops[3], u)
        }
        true
    }

    private static fun findOuterEntryBegin(_ ops: Span<u64>, fnVal: u64, beginFn: u64) -> u64 {
        let entryBb: u64 = DriverCapiRtCore.c1(ops[12], fnVal)
        if entryBb == 0 {
            return 0
        }
        var inst: u64 = DriverCapiRtCore.c1(ops[14], entryBb)
        for inst != 0 limit 4096 {
            if DriverLlvmDit.isCallTo(ops, inst: inst, targetFn: beginFn) {
                return inst
            }
            inst = DriverCapiRtCore.c1(ops[15], inst)
        }
        0
    }

    private static fun isCtFn(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) -> bool {
        if fnVal == 0 || fnVal == beginFn || fnVal == endFn {
            return false
        }
        if (DriverCapiRtCore.c1(ops[11], fnVal) & 0xFFFF_FFFF) != 0 {
            return false
        }
        let outerTok: u64 = DriverLlvmDit.findOuterEntryBegin(ops, fnVal: fnVal, beginFn: beginFn)
        outerTok != 0 && DriverLlvmDit.isScopedOuterGuard(ops, tok: outerTok, endFn: endFn)
    }

    private static fun hasNonCtCaller(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) -> bool {
        if (DriverCapiRtCore.c1(ops[24], fnVal) & 0xFFFF_FFFF) != 8 {
            return true
        }
        var u: u64 = DriverCapiRtCore.c1(ops[2], fnVal)
        for u != 0 limit 256 {
            let usr: u64 = DriverCapiRtCore.c1(ops[4], u)
            let bb: u64 = usr != 0 ? DriverCapiRtCore.c1(ops[22], usr) : 0
            let callerFn: u64 = bb != 0 ? DriverCapiRtCore.c1(ops[23], bb) : 0
            if callerFn == 0 || !DriverLlvmDit.isCtFn(ops, fnVal: callerFn, beginFn: beginFn, endFn: endFn) {
                return true
            }
            u = DriverCapiRtCore.c1(ops[3], u)
        }
        false
    }

    private static fun hasCtCaller(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) -> bool {
        var u: u64 = DriverCapiRtCore.c1(ops[2], fnVal)
        for u != 0 limit 256 {
            let usr: u64 = DriverCapiRtCore.c1(ops[4], u)
            let bb: u64 = usr != 0 ? DriverCapiRtCore.c1(ops[22], usr) : 0
            let callerFn: u64 = bb != 0 ? DriverCapiRtCore.c1(ops[23], bb) : 0
            if callerFn != 0 && callerFn != fnVal && DriverLlvmDit.isCtFn(ops, fnVal: callerFn, beginFn: beginFn, endFn: endFn) {
                return true
            }
            u = DriverCapiRtCore.c1(ops[3], u)
        }
        false
    }

    private static fun pinCtBoundaries(_ ops: Span<u64>, ctx: u64, modVal: u64, beginFn: u64, endFn: u64, pinned: inout Span<u64>) -> usize {
        var count: usize = 0
        var fnVal: u64 = DriverCapiRtCore.c1(ops[9], modVal)
        for fnVal != 0 limit 16_384 {
            // Only pin ROOT CT boundaries (called from non-CT, with NO CT caller) so dual-called CT helpers
            // (e.g., ChaCha20.xorStreamSimd, Poly1305.macAEAD) inline into ChaCha20Poly1305.seal and shed inner DIT!
            if DriverLlvmDit.isCtFn(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
                && DriverLlvmDit.hasNonCtCaller(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
                && !DriverLlvmDit.hasCtCaller(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
            {
                if count < pinned.count {
                    pinned[count] = fnVal
                    count +%= 1
                    DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: fnVal, "alwaysinline", len: 12, add: false)
                    DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: fnVal, "noinline", len: 8, add: true)
                }
            }
            fnVal = DriverCapiRtCore.c1(ops[10], fnVal)
        }
        count
    }

    private static fun eraseDitTok(_ ops: Span<u64>, tok: u64) {
        var u: u64 = DriverCapiRtCore.c1(ops[2], tok)
        for u != 0 limit 64 {
            let _eu: u64 = DriverCapiRtCore.c1(ops[19], DriverCapiRtCore.c1(ops[4], u))
            u = DriverCapiRtCore.c1(ops[2], tok)
        }
        let _ei: u64 = DriverCapiRtCore.c1(ops[19], tok)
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
        if (DriverCapiRtCore.c1(ops[24], fnVal) & 0xFFFF_FFFF) != 8 {
            return false
        }
        var u: u64 = DriverCapiRtCore.c1(ops[2], fnVal)
        if u == 0 {
            return false
        }
        for u != 0 limit 512 {
            let usr: u64 = DriverCapiRtCore.c1(ops[4], u)
            if !DriverLlvmDit.isCallTo(ops, inst: usr, targetFn: fnVal) {
                return false
            }
            let bb: u64 = DriverCapiRtCore.c1(ops[22], usr)
            let caller: u64 = bb != 0 ? DriverCapiRtCore.c1(ops[23], bb) : 0
            if caller == 0 || caller == fnVal || !DriverLlvmDit.inCtSet(ctFns, cnt: ctCnt, fnVal: caller) {
                return false
            }
            u = DriverCapiRtCore.c1(ops[3], u)
        }
        u == 0
    }

    private static fun stripProtectedCalleeDits(_ ops: Span<u64>, modVal: u64, beginFn: u64, endFn: u64) {
        var ctFns = Span<u64>(stack: 512)
        var ctCnt: usize = 0
        var fnVal: u64 = DriverCapiRtCore.c1(ops[9], modVal)
        for fnVal != 0 limit 16_384 {
            if DriverLlvmDit.isCtFn(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn) && ctCnt < ctFns.count {
                ctFns[ctCnt] = fnVal
                ctCnt +%= 1
            }
            fnVal = DriverCapiRtCore.c1(ops[10], fnVal)
        }
        var toStrip = Span<u64>(stack: 512)
        var stripCnt: usize = 0
        for i in 0..ctCnt {
            if DriverLlvmDit.allUsesFromCtSet(ops, fnVal: ctFns[i], ctFns, ctCnt: ctCnt) {
                toStrip[stripCnt] = ctFns[i]
                stripCnt +%= 1
            }
        }
        for i in 0..stripCnt {
            let tok: u64 = DriverLlvmDit.findOuterEntryBegin(ops, fnVal: toStrip[i], beginFn: beginFn)
            if tok != 0 && DriverLlvmDit.allUsesAreEnd(ops, tok: tok, endFn: endFn) {
                DriverLlvmDit.eraseDitTok(ops, tok: tok)
            }
        }
    }

    private static fun stripInnerPairsInFn(_ ops: Span<u64>, fnVal: u64, outerTok: u64, beginFn: u64, endFn: u64) {
        var bb: u64 = DriverCapiRtCore.c1(ops[12], fnVal)
        for bb != 0 limit 8192 {
            var inst: u64 = DriverCapiRtCore.c1(ops[14], bb)
            for inst != 0 limit 16_384 {
                var nxt: u64 = DriverCapiRtCore.c1(ops[15], inst)
                if inst != outerTok && DriverLlvmDit.isCallTo(ops, inst: inst, targetFn: beginFn) && DriverLlvmDit.allUsesAreEnd(ops, tok: inst, endFn: endFn) {
                    var u: u64 = DriverCapiRtCore.c1(ops[2], inst)
                    for u != 0 limit 64 {
                        let usr: u64 = DriverCapiRtCore.c1(ops[4], u)
                        if usr == nxt {
                            nxt = DriverCapiRtCore.c1(ops[15], usr)
                        }
                        let _eu: u64 = DriverCapiRtCore.c1(ops[19], usr)
                        u = DriverCapiRtCore.c1(ops[2], inst)
                    }
                    let _ei: u64 = DriverCapiRtCore.c1(ops[19], inst)
                }
                inst = nxt
            }
            bb = DriverCapiRtCore.c1(ops[13], bb)
        }
    }

    /// Merges adjacent/sequential `endTimingSafe(t1)` ... `beginTimingSafe()` pairs within the same basic block
    /// into one continuous DIT-protected span (replacing all uses of `t2` with `t1` and erasing `end(t1)` + `begin2`).
    private static fun coalesceAdjacentDitInFn(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) {
        var bb: u64 = DriverCapiRtCore.c1(ops[12], fnVal)
        for bb != 0 limit 8192 {
            var lastEnd: u64 = 0
            var lastTok: u64 = 0
            var inst: u64 = DriverCapiRtCore.c1(ops[14], bb)
            for inst != 0 limit 16_384 {
                var nxt: u64 = DriverCapiRtCore.c1(ops[15], inst)
                if DriverLlvmDit.isCallTo(ops, inst: inst, targetFn: endFn) {
                    lastEnd = inst
                    lastTok = DriverCapiRtCore.c2(ops[25], inst, 0)
                } else if lastEnd != 0 && lastTok != 0 && DriverLlvmDit.isCallTo(ops, inst: inst, targetFn: beginFn)
                    && DriverLlvmDit.allUsesAreEnd(ops, tok: inst, endFn: endFn)
                {
                    let _ra: u64 = DriverCapiRtCore.c2(ops[26], inst, lastTok)
                    let _ee: u64 = DriverCapiRtCore.c1(ops[19], lastEnd)
                    let _eb: u64 = DriverCapiRtCore.c1(ops[19], inst)
                    lastEnd = 0
                    lastTok = 0
                } else if DriverCapiRtCore.c1(ops[16], inst) != 0 {
                    // Any intervening call or inline asm (including `isDITEnabled()` / non-CT FFI) breaks coalescing.
                    lastEnd = 0
                    lastTok = 0
                }
                inst = nxt
            }
            bb = DriverCapiRtCore.c1(ops[13], bb)
        }
    }

    private static fun loadOps(_ lib: Str, ops: inout Span<u64>) -> bool {
        ops[0] = DriverLlvmDit.loadSym(lib, "LLVMGetNamedFunction")
        ops[1] = DriverLlvmDit.loadSym(lib, "LLVMGetModuleContext")
        ops[2] = DriverLlvmDit.loadSym(lib, "LLVMGetFirstUse")
        ops[3] = DriverLlvmDit.loadSym(lib, "LLVMGetNextUse")
        ops[4] = DriverLlvmDit.loadSym(lib, "LLVMGetUser")
        ops[5] = DriverLlvmDit.loadSym(lib, "LLVMGetEnumAttributeKindForName")
        ops[6] = DriverLlvmDit.loadSym(lib, "LLVMCreateEnumAttribute")
        ops[7] = DriverLlvmDit.loadSym(lib, "LLVMAddAttributeAtIndex")
        ops[8] = DriverLlvmDit.loadSym(lib, "LLVMRemoveEnumAttributeAtIndex")
        ops[9] = DriverLlvmDit.loadSym(lib, "LLVMGetFirstFunction")
        ops[10] = DriverLlvmDit.loadSym(lib, "LLVMGetNextFunction")
        ops[11] = DriverLlvmDit.loadSym(lib, "LLVMIsDeclaration")
        ops[12] = DriverLlvmDit.loadSym(lib, "LLVMGetFirstBasicBlock")
        ops[13] = DriverLlvmDit.loadSym(lib, "LLVMGetNextBasicBlock")
        ops[14] = DriverLlvmDit.loadSym(lib, "LLVMGetFirstInstruction")
        ops[15] = DriverLlvmDit.loadSym(lib, "LLVMGetNextInstruction")
        ops[16] = DriverLlvmDit.loadSym(lib, "LLVMIsACallInst")
        ops[17] = DriverLlvmDit.loadSym(lib, "LLVMIsAReturnInst")
        ops[18] = DriverLlvmDit.loadSym(lib, "LLVMGetCalledValue")
        ops[19] = DriverLlvmDit.loadSym(lib, "LLVMInstructionEraseFromParent")
        ops[20] = DriverLlvmDit.loadSym(lib, "LLVMCreatePassBuilderOptions")
        ops[21] = DriverLlvmDit.loadSym(lib, "LLVMRunPasses")
        ops[22] = DriverLlvmDit.loadSym(lib, "LLVMGetInstructionParent")
        ops[23] = DriverLlvmDit.loadSym(lib, "LLVMGetBasicBlockParent")
        ops[24] = DriverLlvmDit.loadSym(lib, "LLVMGetLinkage")
        ops[25] = DriverLlvmDit.loadSym(lib, "LLVMGetOperand")
        ops[26] = DriverLlvmDit.loadSym(lib, "LLVMReplaceAllUsesWith")
        for i in 0..27 {
            if ops[i] == 0 {
                return false
            }
        }
        true
    }

    /// Erases empty `beginTimingSafe()` immediately followed by `endTimingSafe(tok)` (0 instructions inside).
    private static fun stripEmptyDitInFn(_ ops: Span<u64>, fnVal: u64, beginFn: u64, endFn: u64) {
        var bb: u64 = DriverCapiRtCore.c1(ops[12], fnVal)
        for bb != 0 limit 8192 {
            var inst: u64 = DriverCapiRtCore.c1(ops[14], bb)
            for inst != 0 limit 16_384 {
                var nxt: u64 = DriverCapiRtCore.c1(ops[15], inst)
                if DriverLlvmDit.isCallTo(ops, inst: inst, targetFn: beginFn) && nxt != 0
                    && DriverLlvmDit.isCallTo(ops, inst: nxt, targetFn: endFn)
                    && DriverCapiRtCore.c2(ops[25], nxt, 0) == inst
                    && DriverLlvmDit.allUsesAreEnd(ops, tok: inst, endFn: endFn)
                {
                    let u0: u64 = DriverCapiRtCore.c1(ops[2], inst)
                    if u0 != 0 && DriverCapiRtCore.c1(ops[3], u0) == 0 {
                        let afterEnd: u64 = DriverCapiRtCore.c1(ops[15], nxt)
                        let _ee: u64 = DriverCapiRtCore.c1(ops[19], nxt)
                        let _eb: u64 = DriverCapiRtCore.c1(ops[19], inst)
                        nxt = afterEnd
                    }
                }
                inst = nxt
            }
            bb = DriverCapiRtCore.c1(ops[13], bb)
        }
    }

    private static fun stripModuleDit(_ ops: Span<u64>, modVal: u64, beginFn: u64, endFn: u64) {
        var fnVal: u64 = DriverCapiRtCore.c1(ops[9], modVal)
        for fnVal != 0 limit 16_384 {
            if fnVal != beginFn && fnVal != endFn && (DriverCapiRtCore.c1(ops[11], fnVal) & 0xFFFF_FFFF) == 0 {
                let outerTok: u64 = DriverLlvmDit.findOuterEntryBegin(ops, fnVal: fnVal, beginFn: beginFn)
                if outerTok != 0 && DriverLlvmDit.isScopedOuterGuard(ops, tok: outerTok, endFn: endFn) {
                    DriverLlvmDit.stripInnerPairsInFn(ops, fnVal: fnVal, outerTok: outerTok, beginFn: beginFn, endFn: endFn)
                }
                DriverLlvmDit.coalesceAdjacentDitInFn(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
                DriverLlvmDit.stripEmptyDitInFn(ops, fnVal: fnVal, beginFn: beginFn, endFn: endFn)
            }
            fnVal = DriverCapiRtCore.c1(ops[10], fnVal)
        }
    }

    private static fun runInlineStripRounds(_ lib: Str, _ ops: Span<u64>, modVal: u64, tmVal: u64, beginFn: u64, endFn: u64) {
        let pbo: u64 = unsafe { UnsafeRawBuffer.call0(ops[20] as Str) }
        for _round in 0..2 {
            let err: u64 = DriverCapiRtCore.c4(ops[21], modVal, "function(sroa),cgscc(inline)" as u64, tmVal, pbo)
            if err != 0 {
                let _de: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposeErrorMessage"), unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMGetErrorMessage"), err) }) }
                break
            }
            DriverLlvmDit.stripModuleDit(ops, modVal: modVal, beginFn: beginFn, endFn: endFn)
        }
        let _dp: u64 = unsafe { UnsafeRawBuffer.call1(dlsym(lib, "LLVMDisposePassBuilderOptions"), pbo) }
    }

    /// Runs interprocedural nested-DIT elision + `function(sroa),cgscc(inline)` before `default<O2/O3>`.
    pub static fun runDitPrepass(_ lib: Str, modVal: u64, tmVal: u64, optLevel: u32) {
        if optLevel < 2 {
            return
        }
        var ops = Span<u64>(stack: 27)
        if !DriverLlvmDit.loadOps(lib, &ops) {
            return
        }
        let beginFn: u64 = DriverCapiRtCore.c2(ops[0], modVal, "ConstantTime__beginTimingSafe" as u64)
        let endFn: u64 = DriverCapiRtCore.c2(ops[0], modVal, "ConstantTime__endTimingSafe" as u64)
        if beginFn == 0 || endFn == 0 || DriverCapiRtCore.c1(ops[2], beginFn) == 0 {
            return
        }
        let ctx: u64 = DriverCapiRtCore.c1(ops[1], modVal)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "alwaysinline", len: 12, add: false)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "alwaysinline", len: 12, add: false)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "noinline", len: 8, add: true)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "noinline", len: 8, add: true)
        DriverLlvmDit.stripProtectedCalleeDits(ops, modVal: modVal, beginFn: beginFn, endFn: endFn)
        var pinned = Span<u64>(stack: 128)
        let pinCnt: usize = DriverLlvmDit.pinCtBoundaries(ops, ctx: ctx, modVal: modVal, beginFn: beginFn, endFn: endFn, &pinned)
        DriverLlvmDit.runInlineStripRounds(lib, ops, modVal: modVal, tmVal: tmVal, beginFn: beginFn, endFn: endFn)
        for i in 0..pinCnt {
            DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: pinned[i], "noinline", len: 8, add: false)
        }
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "noinline", len: 8, add: false)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "noinline", len: 8, add: false)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "alwaysinline", len: 12, add: true)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "alwaysinline", len: 12, add: true)
    }
}
