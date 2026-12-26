/// Proof-Carrying LLVM-IR Flags (`t650` / W1: `nuw`/`nsw`/`exact`/`inbounds`),
/// Real-Time Sanitizer (`--sanitize=rtsan`), and Proof-Guided Sanitizer Elision
/// (`--sanitize=fast`, stack-local-only `!nosanitize`, `t619`).
mod compiler.driver.al_llvm_pco

use compiler.ast.arena
use compiler.driver.al_capi_names
use compiler.driver.al_capi_rt_core
use compiler.driver.al_fs
use compiler.parser.cursor

/// Pure proof-flag analyzer & LLVM-C pass helpers for `DriverCapiOps` and `DriverLlvmOpt`.
pub struct DriverLlvmPco {
    private static fun symGlobal(_ name: Str) -> u64 {
        let macDef: Str = unsafe { UnsafeRawBuffer.u64ToPointer(0xFFFF_FFFF_FFFF_FFFE) }
        let p1: u64 = DriverCapiRtCore.sym(macDef, name)
        p1 != 0 ? p1 : DriverCapiRtCore.sym(unsafe { UnsafeRawBuffer.u64ToPointer(0) }, name)
    }

    private static fun symLib(_ lib: Str, _ name: Str) -> u64 {
        DriverCapiRtCore.sym(lib, name)
    }

    /// Resolves `[LLVMSetIsInBounds, LLVMSetNUW, LLVMSetNSW, LLVMSetExact]` once per function/file.
    pub static fun loadPcoFns(outFns: inout Span<u64>) {
        if outFns.count < 4 { return }
        outFns[0] = DriverLlvmPco.symGlobal("LLVMSetIsInBounds")
        outFns[1] = DriverLlvmPco.symGlobal("LLVMSetNUW")
        outFns[2] = DriverLlvmPco.symGlobal("LLVMSetNSW")
        outFns[3] = DriverLlvmPco.symGlobal("LLVMSetExact")
    }

    /// Marks a checked GEP (e.g. `op == 46` span slice) as `inbounds` via `LLVMSetIsInBounds`.
    pub static fun markCheckedGepInBounds(gepV: u64) {
        if gepV == 0 { return }
        let fnP: u64 = DriverLlvmPco.symGlobal("LLVMSetIsInBounds")
        if fnP != 0 { let _r: u64 = DriverCapiNames.c2(fnP, gepV, 1) }
    }

    /// Applies RUP-proof-gated `inbounds`/`nuw`/`nsw`/`exact` flags (`pf` bits `1|2|4|8`) to `instV`.
    pub static fun applyProofFlags(_ pcoFns: Span<u64>, instV: u64, pf: u32) {
        if instV == 0 || pf == 0 || pcoFns.count < 4 { return }
        if (pf & 1) != 0 && pcoFns[0] != 0 { let _r0: u64 = DriverCapiNames.c2(pcoFns[0], instV, 1) }
        if (pf & 2) != 0 && pcoFns[1] != 0 { let _r1: u64 = DriverCapiNames.c2(pcoFns[1], instV, 1) }
        if (pf & 4) != 0 && pcoFns[2] != 0 { let _r2: u64 = DriverCapiNames.c2(pcoFns[2], instV, 1) }
        if (pf & 8) != 0 && pcoFns[3] != 0 { let _r3: u64 = DriverCapiNames.c2(pcoFns[3], instV, 1) }
    }

    /// Marks `gepV` as `inbounds` when backed by a checked guard (e.g. `op == 46` span slice).
    pub static fun markInBounds(_ pcoFns: Span<u64>, gepV: u64) {
        if gepV != 0 && pcoFns.count >= 1 && pcoFns[0] != 0 {
            let _r: u64 = DriverCapiNames.c2(pcoFns[0], gepV, 1)
        }
    }

    private static fun isSmallNonNegConst(tyId: u32, val: u64) -> bool {
        if tyId == 5 || tyId == 15 { return val <= 0x7FFF_FFFF }
        if tyId == 4 || tyId == 14 { return val <= 0x7FFF }
        (tyId == 3 || tyId == 29) ? (val <= 0x7F) : false
    }

    private static fun isNarrowZext(dstTy: u32, srcTy: u32) -> bool {
        let isW64: bool = dstTy == 5 || dstTy == 15
        let isW32: bool = dstTy == 4 || dstTy == 14
        if isW64 { return srcTy == 1 || srcTy == 2 || srcTy == 3 || srcTy == 4 || srcTy == 14 || srcTy == 29 }
        isW32 && (srcTy == 1 || srcTy == 2 || srcTy == 3)
    }

    private static fun isSmallOperand(_ vKind: Span<u32>, enc: u32, tyId: u32) -> bool {
        if (enc & 0xC000) == 0xC000 {
            return DriverLlvmPco.isSmallNonNegConst(tyId: tyId, val: (enc & 0x3FFF) as u64)
        }
        (enc & 0xC000) == 0 && (enc as usize) < vKind.count && (vKind[enc as usize] & 1) != 0
    }

    private static fun constValOf(_ vKind: Span<u32>, _ vVal: Span<u64>, enc: u32, outOk: inout Span<u32>) -> u64 {
        if (enc & 0xC000) == 0xC000 {
            outOk[0] = 1
            return (enc & 0x3FFF) as u64
        }
        if (enc & 0xC000) == 0 && (enc as usize) < vKind.count && (vKind[enc as usize] & 2) != 0 {
            outOk[0] = 1
            return vVal[enc as usize]
        }
        outOk[0] = 0
        0
    }

    private static fun recordCondBranchGuard(
        dst: u32, lhs: u32, rhs: u32, _ cmpOp: Span<u32>, _ cmpL: Span<u32>, _ cmpR: Span<u32>,
        predCnt: inout Span<u32>, guardOp: inout Span<u32>, guardLhs: inout Span<u32>, guardRhs: inout Span<u32>
    ) {
        if (dst as usize) < predCnt.count { predCnt[dst as usize] +%= 1 }
        if (rhs as usize) < predCnt.count { predCnt[rhs as usize] +%= 1 }
        if (dst as usize) < guardOp.count && (lhs as usize) < cmpOp.count && cmpOp[lhs as usize] != 0 {
            guardOp[dst as usize] = cmpOp[lhs as usize]
            guardLhs[dst as usize] = cmpL[lhs as usize]
            guardRhs[dst as usize] = cmpR[lhs as usize]
        }
    }

    private static fun collectLabelGuards(
        _ bin: Span<u64>, instCnt: usize,
        predCnt: inout Span<u32>, guardOp: inout Span<u32>, guardLhs: inout Span<u32>, guardRhs: inout Span<u32>
    ) {
        var cmpOp = Span<u32>(stack: 1024)
        var cmpL = Span<u32>(stack: 1024)
        var cmpR = Span<u32>(stack: 1024)
        for k in 0..instCnt {
            let iw: u64 = bin[k *% 2]
            let op = (iw & 0xFF) as u32
            let dst = ((iw >> 16) & 0xFFFF) as u32
            let lhs = ((iw >> 32) & 0xFFFF) as u32
            let rhs = ((iw >> 48) & 0xFFFF) as u32
            if (op == 17 || op == 18 || op == 50) && (dst as usize) < cmpOp.count {
                cmpOp[dst as usize] = op
                cmpL[dst as usize] = lhs
                cmpR[dst as usize] = rhs
            } else if op == 28 && (dst as usize) < predCnt.count {
                predCnt[dst as usize] +%= 1
            } else if op == 29 {
                DriverLlvmPco.recordCondBranchGuard(dst: dst, lhs: lhs, rhs: rhs, cmpOp, cmpL, cmpR, &predCnt, &guardOp, &guardLhs, &guardRhs)
            }
        }
    }

    private static fun proveAddFlags(
        tyId: u32, lhs: u32, rhs: u32, aux: u64,
        _ vKind: Span<u32>, _ vVal: Span<u64>, gOp: u32, gL: u32
    ) -> u32 {
        var pf: u32 = (aux == 1 ? 2 : 0) | (aux == 2 ? 4 : 0)
        if DriverLlvmPco.isSmallOperand(vKind, enc: lhs, tyId: tyId) && DriverLlvmPco.isSmallOperand(vKind, enc: rhs, tyId: tyId) { pf |= 6 }
        var ok = Span<u32>(stack: 1)
        let rv: u64 = DriverLlvmPco.constValOf(vKind, vVal, enc: rhs, &ok)
        if ok[0] != 0 && rv == 1 && lhs == gL { pf |= (gOp == 17 ? 2 : (gOp == 50 ? 4 : 0)) }
        pf
    }

    private static fun proveAddSubFlags(
        op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64,
        _ vKind: Span<u32>, _ vVal: Span<u64>, gOp: u32, gL: u32, gR: u32
    ) -> u32 {
        if op == 5 { return DriverLlvmPco.proveAddFlags(tyId: tyId, lhs: lhs, rhs: rhs, aux: aux, vKind, vVal, gOp: gOp, gL: gL) }
        var pf: u32 = (gL == rhs && gR == lhs && (gOp == 17 || gOp == 18)) ? 2 : 0
        if DriverLlvmPco.isSmallOperand(vKind, enc: lhs, tyId: tyId) && DriverLlvmPco.isSmallOperand(vKind, enc: rhs, tyId: tyId) { pf |= 4 }
        pf
    }

    private static fun proveExactShift(rv: u64, dOp: u32, dArg: u64, hasProof: bool) -> u32 {
        if rv == 0 || rv > 62 { return 0 }
        let shOk: bool = dOp == 13 && dArg == rv && hasProof
        let maskOk: bool = dOp == 10 && (dArg & (((1 as u64) << rv) -% 1)) == 0
        (shOk || maskOk) ? 8 : 0
    }

    private static fun proveExactShiftOrDiv(op: u32, lhs: u32, rv: u64, _ vKind: Span<u32>, _ vDefOp: Span<u32>, _ vDefArg: Span<u64>) -> u32 {
        if (lhs & 0xC000) != 0 || (lhs as usize) >= vDefOp.count { return 0 }
        let dOp: u32 = vDefOp[lhs as usize]
        let dArg: u64 = vDefArg[lhs as usize]
        let hasProof: bool = (vKind[lhs as usize] & ((op == 14 || op == 8) ? 4 : 8)) != 0
        if op == 14 || op == 49 { return DriverLlvmPco.proveExactShift(rv: rv, dOp: dOp, dArg: dArg, hasProof: hasProof) }
        (rv != 0 && dOp == 7 && dArg == rv && hasProof) ? 8 : 0
    }

    private static fun proveMulShiftExactFlags(
        op: u32, tyId: u32, lhs: u32, rhs: u32,
        _ vKind: Span<u32>, _ vVal: Span<u64>, _ vDefOp: Span<u32>, _ vDefArg: Span<u64>
    ) -> u32 {
        if op == 7 {
            let sm: bool = DriverLlvmPco.isSmallOperand(vKind, enc: lhs, tyId: tyId) && DriverLlvmPco.isSmallOperand(vKind, enc: rhs, tyId: tyId)
            return sm ? 6 : 0
        }
        var ok = Span<u32>(stack: 1)
        let rv: u64 = DriverLlvmPco.constValOf(vKind, vVal, enc: rhs, &ok)
        if ok[0] == 0 { return 0 }
        if op == 13 {
            let maxSh: u64 = (tyId == 5 || tyId == 15) ? 31 : 15
            return (rv <= maxSh && DriverLlvmPco.isSmallOperand(vKind, enc: lhs, tyId: tyId)) ? 6 : 0
        }
        DriverLlvmPco.proveExactShiftOrDiv(op: op, lhs: lhs, rv: rv, vKind, vDefOp, vDefArg)
    }

    private static fun recordBinFact(
        op: u32, tyId: u32, di: usize, rhs: u32, pf: u32,
        vKind: inout Span<u32>, _ vVal: Span<u64>, vDefOp: inout Span<u32>, vDefArg: inout Span<u64>
    ) {
        var ok = Span<u32>(stack: 1)
        let c: u64 = DriverLlvmPco.constValOf(vKind, vVal, enc: rhs, &ok)
        if ok[0] == 0 { return }
        vDefOp[di] = op
        vDefArg[di] = c
        if op == 10 {
            if DriverLlvmPco.isSmallNonNegConst(tyId: tyId, val: c) { vKind[di] = 1 }
        } else {
            vKind[di] = ((pf & 2) != 0 ? 4 : 0) | ((pf & 4) != 0 ? 8 : 0)
        }
    }

    private static fun recordVregFacts(
        op: u32, tyId: u32, dst: u32, rhs: u32, aux: u64, pf: u32,
        vKind: inout Span<u32>, vVal: inout Span<u64>, vDefOp: inout Span<u32>, vDefArg: inout Span<u64>
    ) {
        let di = dst as usize
        if dst == 0 || di >= vKind.count { return }
        if op == 1 {
            vVal[di] = aux
            vKind[di] = 2 | (DriverLlvmPco.isSmallNonNegConst(tyId: tyId, val: aux) ? 1 : 0)
        } else if op == 21 && DriverLlvmPco.isNarrowZext(dstTy: tyId, srcTy: aux as u32) {
            vKind[di] = 1
        } else if op == 10 || op == 7 || op == 13 {
            DriverLlvmPco.recordBinFact(op: op, tyId: tyId, di: di, rhs: rhs, pf: pf, &vKind, vVal, &vDefOp, &vDefArg)
        }
    }

    private static fun isMulShiftDivOp(_ op: u32) -> bool { op == 7 || op == 8 || op == 13 || op == 14 || op == 47 || op == 49 }

    private static fun computeInstProofFlag(
        op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64, k: usize, _ bPlan: Span<u32>,
        _ vKind: Span<u32>, _ vVal: Span<u64>, _ vDefOp: Span<u32>, _ vDefArg: Span<u64>, _ gState: Span<u32>
    ) -> u32 {
        if op == 24 { return (aux != 0 || (k < bPlan.count && bPlan[k] == 1)) ? 1 : 0 }
        if op == 5 || op == 6 { return DriverLlvmPco.proveAddSubFlags(op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux, vKind, vVal, gOp: gState[0], gL: gState[1], gR: gState[2]) }
        DriverLlvmPco.isMulShiftDivOp(op) ? DriverLlvmPco.proveMulShiftExactFlags(op: op, tyId: tyId, lhs: lhs, rhs: rhs, vKind, vVal, vDefOp, vDefArg) : 0
    }

    /// Pure O(N) RUP-proof-gated flag analyzer over a binary IR stream (`1=inbounds`, `2=nuw`, `4=nsw`, `8=exact`).
    /// Never sets UB flags on unchecked parameters or arbitrary wrapping arithmetic.
    pub static fun analyzeProofFlags(
        _ bin: Span<u64>, instCnt: usize, _ bPlan: Span<u32>, proofOut: inout Span<u32>
    ) {
        let lim: usize = instCnt < proofOut.count ? instCnt : proofOut.count
        for k in 0..lim { proofOut[k] = 0 }
        if lim == 0 || lim *% 2 > bin.count { return }
        var predCnt = Span<u32>(stack: 1024)
        var guardOp = Span<u32>(stack: 1024)
        var guardLhs = Span<u32>(stack: 1024)
        var guardRhs = Span<u32>(stack: 1024)
        DriverLlvmPco.collectLabelGuards(bin, instCnt: lim, &predCnt, &guardOp, &guardLhs, &guardRhs)
        var vKind = Span<u32>(stack: 1024)
        var vVal = Span<u64>(stack: 1024)
        var vDefOp = Span<u32>(stack: 1024)
        var vDefArg = Span<u64>(stack: 1024)
        var gState = Span<u32>(stack: 3)
        for k in 0..lim {
            let iw: u64 = bin[k *% 2]
            let aux: u64 = bin[k *% 2 +% 1]
            let op = (iw & 0xFF) as u32
            let dst = ((iw >> 16) & 0xFFFF) as u32
            if op == 30 {
                let single: bool = (dst as usize) < predCnt.count && predCnt[dst as usize] == 1
                gState[0] = single ? guardOp[dst as usize] : 0
                gState[1] = single ? guardLhs[dst as usize] : 0
                gState[2] = single ? guardRhs[dst as usize] : 0
                continue
            }
            let tyId = ((iw >> 8) & 0xFF) as u32
            let lhs = ((iw >> 32) & 0xFFFF) as u32
            let rhs = ((iw >> 48) & 0xFFFF) as u32
            let pf: u32 = DriverLlvmPco.computeInstProofFlag(op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux, k: k, bPlan, vKind, vVal, vDefOp, vDefArg, gState)
            proofOut[k] = pf
            DriverLlvmPco.recordVregFacts(op: op, tyId: tyId, dst: dst, rhs: rhs, aux: aux, pf: pf, &vKind, &vVal, &vDefOp, &vDefArg)
        }
    }

    private static fun stepNoAllocInSpec(_ src: Span<u8>, tk: u64, kind: u8, st: inout Span<i32>) -> i32 {
        if kind == 33 {
            st[2] +%= 1
            return 0
        }
        if kind == 34 {
            st[2] -%= 1
            return st[2] <= 0 ? -1 : 0
        }
        (st[2] > 0 && AstArena.tokenMatches(src, tk, b"no_alloc")) ? 1 : 0
    }

    private static fun stepNoAllocSpec(_ src: Span<u8>, tk: u64, st: inout Span<i32>) -> i32 {
        let kind: u8 = tokenKind(tk)
        if kind == 35 {
            st[0] +%= 1
            return 0
        }
        if kind == 36 {
            if st[0] > 0 { st[0] -%= 1 }
            return 0
        }
        if st[1] != 0 { return DriverLlvmPco.stepNoAllocInSpec(src, tk: tk, kind: kind, &st) }
        if st[0] != 0 { return 0 }
        if kind == 33 { return -1 }
        if AstArena.tokenMatches(src, tk, b"spec") { st[1] = 1 }
        0
    }

    /// Scans `toks` from `nameTok` through the function's `spec { ... }` header; returns `true` iff `effects ... no_alloc` is declared.
    pub static fun hasNoAllocSpec(_ src: Span<u8>, _ toks: Span<u64>, nameTok: u32) -> bool {
        if (nameTok as usize) >= toks.count { return false }
        var st = Span<i32>(stack: 3)
        var i: usize = (nameTok as usize) +% 1
        for _step in 0..96 {
            if i >= toks.count { return false }
            let r: i32 = DriverLlvmPco.stepNoAllocSpec(src, tk: toks[i], &st)
            if r != 0 { return r > 0 }
            i +%= 1
        }
        false
    }

    /// Tags `fnVal` with LLVM string attribute `"al-no-alloc"="1"` when `nameTok` declares `effects no_alloc` (for `--sanitize=rtsan`).
    pub static fun markNoAllocFn(_ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, nameTok: u32, fnVal: u64) {
        if fnVal == 0 || ct.count < 18 || ct[17] == 0 || !DriverLlvmPco.hasNoAllocSpec(src, toks, nameTok: nameTok) { return }
        let mkAttr: u64 = DriverLlvmPco.symGlobal("LLVMCreateStringAttribute")
        let addAttr: u64 = DriverLlvmPco.symGlobal("LLVMAddAttributeAtIndex")
        if mkAttr == 0 || addAttr == 0 { return }
        let attr: u64 = DriverCapiNames.c5(mkAttr, ct[17], "al-no-alloc" as u64, 11, "1" as u64, 1)
        if attr != 0 { let _a: u64 = DriverCapiNames.c3(addAttr, fnVal, 0xFFFF_FFFF, attr) }
    }

    /// Preloads `libclang_rt.rtsan_osx_dynamic.dylib` globally when `--sanitize=rtsan` runs under ORC JIT (`al test`).
    pub static fun preloadRtsanRuntime() {
        let dlOpenFn: u64 = DriverLlvmPco.symGlobal("dlopen")
        if dlOpenFn == 0 { return }
        let p0: Str = "/opt/homebrew/opt/llvm/lib/clang/23/lib/darwin/libclang_rt.rtsan_osx_dynamic.dylib"
        if DriverCapiNames.c2(dlOpenFn, p0 as u64, 10) != 0 { return }
        let p1: Str = "/Library/Developer/CommandLineTools/usr/lib/clang/21/lib/darwin/libclang_rt.rtsan_osx_dynamic.dylib"
        let _h1: u64 = DriverCapiNames.c2(dlOpenFn, p1 as u64, 10)
    }

    /// Attaches LLVM 23 `sanitize_realtime` enum attribute to every defined function marked `"al-no-alloc"` in `modVal`.
    pub static fun applyRtsanAttrs(_ lib: Str, modVal: u64) -> u32 {
        let getKind: u64 = DriverLlvmPco.symLib(lib, "LLVMGetEnumAttributeKindForName")
        let mkAttr: u64 = DriverLlvmPco.symLib(lib, "LLVMCreateEnumAttribute")
        let getStrAttr: u64 = DriverLlvmPco.symLib(lib, "LLVMGetStringAttributeAtIndex")
        let addAttr: u64 = DriverLlvmPco.symLib(lib, "LLVMAddAttributeAtIndex")
        let getCtx: u64 = DriverLlvmPco.symLib(lib, "LLVMGetModuleContext")
        let firstFn: u64 = DriverLlvmPco.symLib(lib, "LLVMGetFirstFunction")
        let nextFn: u64 = DriverLlvmPco.symLib(lib, "LLVMGetNextFunction")
        let isDecl: u64 = DriverLlvmPco.symLib(lib, "LLVMIsDeclaration")
        if getKind == 0 || mkAttr == 0 || getStrAttr == 0 || addAttr == 0 { return 0 }
        let kindId: u64 = DriverCapiNames.c2(getKind, "sanitize_realtime" as u64, 17) & 0xFFFF_FFFF
        if kindId == 0 { return 0 }
        let ctx: u64 = DriverCapiNames.c1(getCtx, modVal)
        let attr: u64 = DriverCapiNames.c3(mkAttr, ctx, kindId, 0)
        var tagged: u32 = 0
        var cur: u64 = DriverCapiNames.c1(firstFn, modVal)
        for cur != 0 limit 16_384 {
            if (DriverCapiNames.c1(isDecl, cur) & 0xFFFF_FFFF) == 0 {
                if DriverCapiNames.c4(getStrAttr, cur, 0xFFFF_FFFF, "al-no-alloc" as u64, 11) != 0 {
                    let _a: u64 = DriverCapiNames.c3(addAttr, cur, 0xFFFF_FFFF, attr)
                    tagged +%= 1
                }
            }
            cur = DriverCapiNames.c1(nextFn, cur)
        }
        tagged
    }

    private static fun isSafeIntrinsicCall(callInst: u64, _ syms: Span<u64>) -> bool {
        let nOps: u64 = DriverCapiNames.c1(syms[4], callInst) & 0xFFFF_FFFF
        if nOps == 0 || syms[8] == 0 { return false }
        let callee: u64 = DriverCapiNames.c2(syms[5], callInst, nOps -% 1)
        if callee == 0 { return false }
        var lenBox = Span<u64>(stack: 1)
        let np: u64 = DriverCapiNames.c2(syms[8], callee, lenBox.rawPtr as u64)
        let n = lenBox[0] as usize
        if np == 0 || n < 12 { return false }
        let s: Span<u8> = unsafe { UnsafeRawBuffer.makeSpan<u8>(np as Str, n) }
        s[0] == 'l' && ((s[5] == 'l' && s[6] == 'i') || (s[5] == 'm' && s[6] == 'e'))
    }

    private static fun oneAllocaUserSafe(ptrVal: u64, user: u64, _ syms: Span<u64>, depth: u32) -> bool {
        if user == 0 || DriverCapiNames.c1(syms[3], user) == 0 { return false }
        let opc: u64 = DriverCapiNames.c1(syms[6], user) & 0xFFFF_FFFF
        if opc == 27 { return true }
        if opc == 28 { return DriverCapiNames.c2(syms[5], user, 1) == ptrVal && DriverCapiNames.c2(syms[5], user, 0) != ptrVal }
        if opc == 29 { return (DriverCapiNames.c1(syms[7], user) & 0xFFFF_FFFF) != 0 && DriverLlvmPco.allocaUseSafe(ptrVal: user, syms, depth: depth +% 1) }
        opc == 45 && DriverLlvmPco.isSafeIntrinsicCall(callInst: user, syms)
    }

    private static fun allocaUseSafe(ptrVal: u64, _ syms: Span<u64>, depth: u32) -> bool {
        if depth > 4 { return false }
        var u: u64 = DriverCapiNames.c1(syms[0], ptrVal)
        for u != 0 limit 256 {
            if !DriverLlvmPco.oneAllocaUserSafe(ptrVal: ptrVal, user: DriverCapiNames.c1(syms[2], u), syms, depth: depth) { return false }
            u = DriverCapiNames.c1(syms[1], u)
        }
        true
    }

    private static fun stampNoSanitizeUses(ptrVal: u64, _ syms: Span<u64>, mdKind: u64, mdNode: u64, depth: u32) -> u32 {
        if depth > 4 { return 0 }
        var stamped: u32 = 0
        var u: u64 = DriverCapiNames.c1(syms[0], ptrVal)
        for u != 0 limit 256 {
            let user: u64 = DriverCapiNames.c1(syms[2], u)
            let opc: u64 = DriverCapiNames.c1(syms[6], user) & 0xFFFF_FFFF
            if opc == 27 || opc == 28 || opc == 45 {
                let _m: u64 = DriverCapiNames.c3(syms[9], user, mdKind, mdNode)
                stamped +%= 1
            } else if opc == 29 {
                stamped +%= DriverLlvmPco.stampNoSanitizeUses(ptrVal: user, syms, mdKind: mdKind, mdNode: mdNode, depth: depth +% 1)
            }
            u = DriverCapiNames.c1(syms[1], u)
        }
        stamped
    }

    private static fun loadPgseSyms(_ lib: Str, syms: inout Span<u64>) -> bool {
        syms[0] = DriverLlvmPco.symLib(lib, "LLVMGetFirstUse")
        syms[1] = DriverLlvmPco.symLib(lib, "LLVMGetNextUse")
        syms[2] = DriverLlvmPco.symLib(lib, "LLVMGetUser")
        syms[3] = DriverLlvmPco.symLib(lib, "LLVMIsAInstruction")
        syms[4] = DriverLlvmPco.symLib(lib, "LLVMGetNumOperands")
        syms[5] = DriverLlvmPco.symLib(lib, "LLVMGetOperand")
        syms[6] = DriverLlvmPco.symLib(lib, "LLVMGetInstructionOpcode")
        syms[7] = DriverLlvmPco.symLib(lib, "LLVMIsInBounds")
        syms[8] = DriverLlvmPco.symLib(lib, "LLVMGetValueName2")
        syms[9] = DriverLlvmPco.symLib(lib, "LLVMSetMetadata")
        syms[10] = DriverLlvmPco.symLib(lib, "LLVMGetFirstBasicBlock")
        syms[11] = DriverLlvmPco.symLib(lib, "LLVMGetFirstInstruction")
        syms[12] = DriverLlvmPco.symLib(lib, "LLVMGetNextInstruction")
        syms[0] != 0 && syms[6] != 0 && syms[7] != 0 && syms[9] != 0 && syms[10] != 0
    }

    private static fun stampSafeFnAllocas(_ lib: Str, fnV: u64, _ syms: Span<u64>, mdKind: u64, emptyMd: u64) -> u32 {
        let bb: u64 = DriverCapiNames.c1(syms[10], fnV)
        var ins: u64 = bb != 0 ? DriverCapiNames.c1(syms[11], bb) : 0
        var stamped: u32 = 0
        for ins != 0 limit 2048 {
            let opc: u64 = DriverCapiNames.c1(syms[6], ins) & 0xFFFF_FFFF
            if opc == 26 && DriverLlvmPco.allocaUseSafe(ptrVal: ins, syms, depth: 0) {
                stamped +%= DriverLlvmPco.stampNoSanitizeUses(ptrVal: ins, syms, mdKind: mdKind, mdNode: emptyMd, depth: 0)
            }
            ins = DriverCapiNames.c1(syms[12], ins)
        }
        stamped
    }

    /// `--sanitize=fast` PGSE: stamps `!nosanitize !{}` ONLY on `load`/`store` instructions backed by
    /// provably non-escaping local stack `alloca`s via `inbounds` GEPs (NEVER on heap/param/field/escaped Spans).
    pub static fun applyPgseNoSanitize(_ lib: Str, modVal: u64) -> u32 {
        var syms = Span<u64>(stack: 14)
        if !DriverLlvmPco.loadPgseSyms(lib, &syms) { return 0 }
        let mkMdNode: u64 = DriverLlvmPco.symLib(lib, "LLVMMDNodeInContext")
        if mkMdNode == 0 { return 0 }
        let ctx: u64 = DriverCapiNames.c1(DriverLlvmPco.symLib(lib, "LLVMGetModuleContext"), modVal)
        let mdKind: u64 = DriverCapiNames.c3(DriverLlvmPco.symLib(lib, "LLVMGetMDKindIDInContext"), ctx, "nosanitize" as u64, 10) & 0xFFFF_FFFF
        let emptyMd: u64 = DriverCapiNames.c3(mkMdNode, ctx, 0, 0)
        if emptyMd == 0 { return 0 }
        let isDecl: u64 = DriverLlvmPco.symLib(lib, "LLVMIsDeclaration")
        let nextFn: u64 = DriverLlvmPco.symLib(lib, "LLVMGetNextFunction")
        var total: u32 = 0
        var fnV: u64 = DriverCapiNames.c1(DriverLlvmPco.symLib(lib, "LLVMGetFirstFunction"), modVal)
        for fnV != 0 limit 16_384 {
            if (DriverCapiNames.c1(isDecl, fnV) & 0xFFFF_FFFF) == 0 {
                total +%= DriverLlvmPco.stampSafeFnAllocas(lib, fnV: fnV, syms, mdKind: mdKind, emptyMd: emptyMd)
            }
            fnV = DriverCapiNames.c1(nextFn, fnV)
        }
        total
    }
}

test "DriverLlvmPco proves nuw/nsw/exact/inbounds soundly and withholds UB flags on unchecked params" {
    var bin = Span<u64>(stack: 32)
    var bPlan = Span<u32>(stack: 16)
    var proof = Span<u32>(stack: 16)
    // k=0: zext %1 = zext i32 %p0 to i64 (op=21, ty=5, dst=1, lhs=0x8000, aux=4)
    bin[0] = 21 | (5 << 8) | (1 << 16) | (0x8000 << 32)
    bin[1] = 4
    // k=1: zext %2 = zext i32 %p1 to i64
    bin[2] = 21 | (5 << 8) | (2 << 16) | (0x8001 << 32)
    bin[3] = 4
    // k=2: add %3 = add i64 %1, %2 (both narrow zext -> proven nuw|nsw = 6)
    bin[4] = 5 | (5 << 8) | (3 << 16) | (1 << 32) | (2 << 48)
    bin[5] = 0
    // k=3: add %4 = add i64 %p0, %p1 (unchecked params -> MUST be 0!)
    bin[6] = 5 | (5 << 8) | (4 << 16) | (0x8000 << 32) | (0x8001 << 48)
    bin[7] = 0
    // k=4: shl %5 = shl i64 %1, 3 (narrow zext << 3 -> nuw|nsw = 6)
    bin[8] = 13 | (5 << 8) | (5 << 16) | (1 << 32) | ((0xC000 | 3) << 48)
    bin[9] = 0
    // k=5: lshr %6 = lshr i64 %5, 3 (matches proven nuw shl by 3 -> exact = 8)
    bin[10] = 14 | (5 << 8) | (6 << 16) | (5 << 32) | ((0xC000 | 3) << 48)
    bin[11] = 0
    // k=6: GEP with bPlan[6]=1 (proven inbounds -> 1)
    bin[12] = 24 | (5 << 8) | (7 << 16) | (0x8000 << 32) | (1 << 48)
    bin[13] = 0
    bPlan[6] = 1
    // k=7: unchecked raw GEP (aux=0, bPlan=0 -> MUST be 0!)
    bin[14] = 24 | (5 << 8) | (8 << 16) | (0x8000 << 32) | (1 << 48)
    bin[15] = 0
    DriverLlvmPco.analyzeProofFlags(bin, instCnt: 8, bPlan, &proof)
    expect(proof[2] == 6 && proof[3] == 0 && proof[4] == 6 && proof[5] == 8 && proof[6] == 1 && proof[7] == 0)
}
