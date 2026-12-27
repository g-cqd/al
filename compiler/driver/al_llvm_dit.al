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

extern "C" fun dlsym(_ handle: Str, _ symbol: Str) -> Str

/// Sound interprocedural nested-DIT elision pass executed before `default<O2/O3>`.
pub struct DriverLlvmDit {
    private static fun loadSym(_ lib: Str, _ name: Str) -> u64 { (dlsym(lib, name)) as u64 }

    private static fun setAttr(_ ops: Span<u64>, ctx: u64, fnVal: u64, _ name: Str, len: u64, add: bool) {
        let kind: u64 = DriverCapiRtCore.c2(ops[5], name as u64, len) & 0xFFFF_FFFF
        if kind == 0 { return }
        if add { let _a: u64 = DriverCapiRtCore.c3(ops[7], fnVal, 0xFFFF_FFFF, DriverCapiRtCore.c3(ops[6], ctx, kind, 0)) }
        else { let _r: u64 = DriverCapiRtCore.c3(ops[8], fnVal, 0xFFFF_FFFF, kind) }
    }
    private static fun isCallTo(_ ops: Span<u64>, inst: u64, targetFn: u64) -> bool { DriverCapiRtCore.c1(ops[16], inst) != 0 && DriverCapiRtCore.c1(ops[18], inst) == targetFn }
    private static fun isScopedOuterGuard(_ ops: Span<u64>, tok: u64, endFn: u64) -> bool {
        var u: u64 = DriverCapiRtCore.c1(ops[2], tok)
        if u == 0 { return false }
        while u != 0 limit 64 {
            let usr: u64 = DriverCapiRtCore.c1(ops[4], u)
            if !DriverLlvmDit.isCallTo(ops, inst: usr, targetFn: endFn) { return false }
            let nxt: u64 = DriverCapiRtCore.c1(ops[15], usr)
            if nxt == 0 || DriverCapiRtCore.c1(ops[17], nxt) == 0 { return false }
            u = DriverCapiRtCore.c1(ops[3], u)
        }
        true
    }
    private static fun allUsesAreEnd(_ ops: Span<u64>, tok: u64, endFn: u64) -> bool {
        var u: u64 = DriverCapiRtCore.c1(ops[2], tok)
        while u != 0 limit 64 {
            if !DriverLlvmDit.isCallTo(ops, inst: DriverCapiRtCore.c1(ops[4], u), targetFn: endFn) { return false }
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
        while inst != 0 limit 4096 {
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
        while u != 0 limit 256 {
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
        while u != 0 limit 256 {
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
        while fnVal != 0 limit 16_384 {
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
        while u != 0 limit 64 {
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
        while u != 0 limit 512 {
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
        while fnVal != 0 limit 16_384 {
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
        while bb != 0 limit 8192 {
            var inst: u64 = DriverCapiRtCore.c1(ops[14], bb)
            while inst != 0 limit 16_384 {
                var nxt: u64 = DriverCapiRtCore.c1(ops[15], inst)
                if inst != outerTok && DriverLlvmDit.isCallTo(ops, inst: inst, targetFn: beginFn) && DriverLlvmDit.allUsesAreEnd(ops, tok: inst, endFn: endFn) {
                    var u: u64 = DriverCapiRtCore.c1(ops[2], inst)
                    while u != 0 limit 64 {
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
        while bb != 0 limit 8192 {
            var lastEnd: u64 = 0
            var lastTok: u64 = 0
            var inst: u64 = DriverCapiRtCore.c1(ops[14], bb)
            while inst != 0 limit 16_384 {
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
        while bb != 0 limit 8192 {
            var inst: u64 = DriverCapiRtCore.c1(ops[14], bb)
            while inst != 0 limit 16_384 {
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
        while fnVal != 0 limit 16_384 {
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

    private static fun loadFenceOps(_ lib: Str, fops: inout Span<u64>) -> bool {
        fops[0] = DriverLlvmDit.loadSym(lib, "LLVMCountParams")
        fops[1] = DriverLlvmDit.loadSym(lib, "LLVMGetParam")
        fops[2] = DriverLlvmDit.loadSym(lib, "LLVMTypeOf")
        fops[3] = DriverLlvmDit.loadSym(lib, "LLVMGetTypeKind")
        fops[4] = DriverLlvmDit.loadSym(lib, "LLVMGetIntTypeWidth")
        fops[5] = DriverLlvmDit.loadSym(lib, "LLVMInt32TypeInContext")
        fops[6] = DriverLlvmDit.loadSym(lib, "LLVMFunctionType")
        fops[7] = DriverLlvmDit.loadSym(lib, "LLVMConstInlineAsm")
        fops[8] = DriverLlvmDit.loadSym(lib, "LLVMCreateBuilderInContext")
        fops[9] = DriverLlvmDit.loadSym(lib, "LLVMPositionBuilderBefore")
        fops[10] = DriverLlvmDit.loadSym(lib, "LLVMBuildCall2")
        fops[11] = DriverLlvmDit.loadSym(lib, "LLVMBuildZExt")
        fops[12] = DriverLlvmDit.loadSym(lib, "LLVMBuildTrunc")
        fops[13] = DriverLlvmDit.loadSym(lib, "LLVMGetNumOperands")
        fops[14] = DriverLlvmDit.loadSym(lib, "LLVMSetOperand")
        fops[15] = DriverLlvmDit.loadSym(lib, "LLVMGetTarget")
        fops[16] = DriverLlvmDit.loadSym(lib, "LLVMDisposeBuilder")
        fops[17] = DriverLlvmDit.loadSym(lib, "LLVMVoidTypeInContext")
        for i in 0..18 { if fops[i] == 0 { return false } }
        true
    }

    private static fun emitAsmFence(_ fops: Span<u64>, bld: u64, ty: u64, val: u64) -> u64 {
        var ps = Span<u64>(stack: 2)
        ps[0] = ty
        let fnTy: u64 = DriverCapiRtCore.c4(fops[6], ty, ps.rawPtr as u64, 1, 0)
        var ca = Span<u64>(stack: 2)
        ca[0] = val
        DriverCapiRtCore.c6(fops[10], bld, fnTy, DriverCapiRtCore.c5(fops[7], fnTy, "" as u64, "=r,0,~{memory}" as u64, 1, 0), ca.rawPtr as u64, 1, "" as u64)
    }

    private static fun emitReturnSinkFence(_ fops: Span<u64>, ctx: u64, bld: u64, val: u64) {
        let vTy: u64 = DriverCapiRtCore.c1(fops[2], val)
        let tk: u64 = DriverCapiRtCore.c1(fops[3], vTy) & 0xFFFF_FFFF
        var sinkTy: u64 = vTy
        var sinkVal: u64 = val
        if tk == 8 {
            let bw: u64 = DriverCapiRtCore.c1(fops[4], vTy) & 0xFFFF_FFFF
            if bw == 1 { sinkTy = DriverCapiRtCore.c1(fops[5], ctx)
                sinkVal = DriverCapiRtCore.c4(fops[11], bld, val, sinkTy, "" as u64) }
            else if bw != 8 && bw != 16 && bw != 32 && bw != 64 { return }
        } else if tk != 12 { return }
        var ps = Span<u64>(stack: 2)
        ps[0] = sinkTy
        let fnTy: u64 = DriverCapiRtCore.c4(fops[6], DriverCapiRtCore.c1(fops[17], ctx), ps.rawPtr as u64, 1, 0)
        var ca = Span<u64>(stack: 2)
        ca[0] = sinkVal
        let _c: u64 = DriverCapiRtCore.c6(fops[10], bld, fnTy, DriverCapiRtCore.c5(fops[7], fnTy, "" as u64, "r,~{memory}" as u64, 1, 0), ca.rawPtr as u64, 1, "" as u64)
    }

    private static fun buildValueFence(_ fops: Span<u64>, ctx: u64, bld: u64, val: u64, fixOut: inout Span<u64>) -> u64 {
        fixOut[0] = 0
        let vTy: u64 = DriverCapiRtCore.c1(fops[2], val)
        let tk: u64 = DriverCapiRtCore.c1(fops[3], vTy) & 0xFFFF_FFFF
        if tk == 12 { fixOut[0] = DriverLlvmDit.emitAsmFence(fops, bld: bld, ty: vTy, val: val)
            return fixOut[0] }
        if tk != 8 { return 0 }
        let bw: u64 = DriverCapiRtCore.c1(fops[4], vTy) & 0xFFFF_FFFF
        if bw == 1 {
            let i32Ty: u64 = DriverCapiRtCore.c1(fops[5], ctx)
            fixOut[0] = DriverCapiRtCore.c4(fops[11], bld, val, i32Ty, "" as u64)
            return DriverCapiRtCore.c4(fops[12], bld, DriverLlvmDit.emitAsmFence(fops, bld: bld, ty: i32Ty, val: fixOut[0]), vTy, "" as u64)
        }
        if bw != 8 && bw != 16 && bw != 32 && bw != 64 { return 0 }
        fixOut[0] = DriverLlvmDit.emitAsmFence(fops, bld: bld, ty: vTy, val: val)
        fixOut[0]
    }

    /// Restores parameter `p` on any entry-block instruction strictly BEFORE `outerTok` so RAUW never violates SSA dominance (BSOTA-44B F-05).
    private static fun restorePreTokUses(_ ops: Span<u64>, _ fops: Span<u64>, fnVal: u64, outerTok: u64, nf: u64, p: u64) {
        let entryBb: u64 = DriverCapiRtCore.c1(ops[12], fnVal)
        if entryBb == 0 { return }
        var cur: u64 = DriverCapiRtCore.c1(ops[14], entryBb)
        while cur != 0 && cur != outerTok limit 256 {
            let nOps: u64 = DriverCapiRtCore.c1(fops[13], cur) & 0xFFFF_FFFF
            for k in 0..(nOps <= 16 ? nOps : 16) {
                if DriverCapiRtCore.c2(ops[25], cur, k) == nf {
                    let _ro: u64 = DriverCapiRtCore.c3(fops[14], cur, k, p)
                }
            }
            cur = DriverCapiRtCore.c1(ops[15], cur)
        }
    }

    private static fun fenceCtFn(_ ops: Span<u64>, _ fops: Span<u64>, ctx: u64, bld: u64, fnVal: u64, outerTok: u64) {
        var fixOut = Span<u64>(stack: 1)
        let afterTok: u64 = DriverCapiRtCore.c1(ops[15], outerTok)
        if afterTok != 0 {
            let nP: u64 = DriverCapiRtCore.c1(fops[0], fnVal) & 0xFFFF_FFFF
            for pi in 0..(nP <= 16 ? nP : 16) {
                let p: u64 = DriverCapiRtCore.c2(fops[1], fnVal, pi)
                if DriverCapiRtCore.c1(ops[2], p) == 0 { continue }
                let _pb: u64 = DriverCapiRtCore.c2(fops[9], bld, afterTok)
                let nf: u64 = DriverLlvmDit.buildValueFence(fops, ctx: ctx, bld: bld, val: p, &fixOut)
                if nf != 0 && fixOut[0] != 0 {
                    let _ra: u64 = DriverCapiRtCore.c2(ops[26], p, nf)
                    let _so: u64 = DriverCapiRtCore.c3(fops[14], fixOut[0], 0, p)
                    DriverLlvmDit.restorePreTokUses(ops, fops, fnVal: fnVal, outerTok: outerTok, nf: nf, p: p)
                }
            }
        }
        var u: u64 = DriverCapiRtCore.c1(ops[2], outerTok)
        while u != 0 limit 64 {
            let endCall: u64 = DriverCapiRtCore.c1(ops[4], u)
            let retInst: u64 = DriverCapiRtCore.c1(ops[15], endCall)
            if retInst != 0 && (DriverCapiRtCore.c1(fops[13], retInst) & 0xFFFF_FFFF) == 1 {
                let _pb2: u64 = DriverCapiRtCore.c2(fops[9], bld, endCall)
                DriverLlvmDit.emitReturnSinkFence(fops, ctx: ctx, bld: bld, val: DriverCapiRtCore.c2(ops[25], retInst, 0))
            }
            u = DriverCapiRtCore.c1(ops[3], u)
        }
    }

    private static fun insertDitSchedFences(_ lib: Str, _ ops: Span<u64>, ctx: u64, modVal: u64, beginFn: u64, endFn: u64) {
        var fops = Span<u64>(stack: 18)
        if !DriverLlvmDit.loadFenceOps(lib, &fops) { return }
        let tgtRaw: u64 = DriverCapiRtCore.c1(fops[15], modVal)
        if tgtRaw != 0 && (tgtRaw as *u8)[0] == 'w' { return }
        let bld: u64 = DriverCapiRtCore.c1(fops[8], ctx)
        if bld == 0 { return }
        var fnVal: u64 = DriverCapiRtCore.c1(ops[9], modVal)
        while fnVal != 0 limit 16_384 {
            if fnVal != beginFn && fnVal != endFn && (DriverCapiRtCore.c1(ops[11], fnVal) & 0xFFFF_FFFF) == 0 {
                let outerTok: u64 = DriverLlvmDit.findOuterEntryBegin(ops, fnVal: fnVal, beginFn: beginFn)
                if outerTok != 0 && DriverLlvmDit.isScopedOuterGuard(ops, tok: outerTok, endFn: endFn) { DriverLlvmDit.fenceCtFn(ops, fops, ctx: ctx, bld: bld, fnVal: fnVal, outerTok: outerTok) }
            }
            fnVal = DriverCapiRtCore.c1(ops[10], fnVal)
        }
        let _db: u64 = DriverCapiRtCore.c1(fops[16], bld)
    }

    /// Runs interprocedural nested-DIT elision + scheduling fences + `function(sroa),cgscc(inline)` before `default<O2/O3>`.
    pub static fun runDitPrepass(_ lib: Str, modVal: u64, tmVal: u64, optLevel: u32) {
        if optLevel < 2 { return }
        var ops = Span<u64>(stack: 27)
        if !DriverLlvmDit.loadOps(lib, &ops) { return }
        let beginFn: u64 = DriverCapiRtCore.c2(ops[0], modVal, "ConstantTime__beginTimingSafe" as u64)
        let endFn: u64 = DriverCapiRtCore.c2(ops[0], modVal, "ConstantTime__endTimingSafe" as u64)
        if beginFn == 0 || endFn == 0 || DriverCapiRtCore.c1(ops[2], beginFn) == 0 { return }
        let ctx: u64 = DriverCapiRtCore.c1(ops[1], modVal)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "alwaysinline", len: 12, add: false)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "alwaysinline", len: 12, add: false)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "noinline", len: 8, add: true)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "noinline", len: 8, add: true)
        DriverLlvmDit.stripProtectedCalleeDits(ops, modVal: modVal, beginFn: beginFn, endFn: endFn)
        var pinned = Span<u64>(stack: 128)
        let pinCnt: usize = DriverLlvmDit.pinCtBoundaries(ops, ctx: ctx, modVal: modVal, beginFn: beginFn, endFn: endFn, &pinned)
        DriverLlvmDit.runInlineStripRounds(lib, ops, modVal: modVal, tmVal: tmVal, beginFn: beginFn, endFn: endFn)
        DriverLlvmDit.insertDitSchedFences(lib, ops, ctx: ctx, modVal: modVal, beginFn: beginFn, endFn: endFn)
        for i in 0..pinCnt { DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: pinned[i], "noinline", len: 8, add: false) }
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "noinline", len: 8, add: false)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "noinline", len: 8, add: false)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: beginFn, "alwaysinline", len: 12, add: true)
        DriverLlvmDit.setAttr(ops, ctx: ctx, fnVal: endFn, "alwaysinline", len: 12, add: true)
    }
}
