/// 100% Pure-`al` Zero-Text Binary `LlvmBuilder` -> Direct `LLVMBuild*` Scalar & Memory Lowering (SH24).
///
/// Lowers operands, string globals, trap guards, checked division/GEP, entry allocas,
/// integer ALU/memory ops, and floating-point ops; delegates Pass-A function registration to `PureCapiFnMap`.
mod compiler.driver.al_pure_capi_decl

use compiler.abi.wire
use compiler.driver.al_pure_capi_fnmap
use compiler.driver.al_pure_capi_names
use compiler.driver.al_pure_capi_objc
use compiler.driver.al_pure_capi_rt
use compiler.driver.al_pure_fs
use compiler.emit.string_decode
use compiler.parser.cursor

/// Pure-`al` binary-IR to `LLVMModuleRef` scalar, memory, trap-guard, and float instruction lowerer.
pub struct PureCapiDecl {
    /// Resolves an encoded operand (`0xC000` small const, `0x8000` param, or vreg index) to an `LLVMValueRef`.
    pub static fun resolveOp(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, enc: u32, tyId: u32) -> u64 {
        if (enc & 0xC000) == 0xC000 {
            if tyId == 18 || tyId == 19 {
                return PureCapiNames.c1(api[25], PureCapiNames.tyOf(ct, tyId))
            }
            return PureCapiNames.c3(api[24], PureCapiNames.tyOf(ct, tyId), (enc & 0x3FFF) as u64, 0)
        }
        if (enc & 0xC000) == 0x8000 {
            return PureCapiNames.c2(api[5], fnVal, (enc & 0x3FFF) as u64)
        }
        if (enc as usize) < vregs.count && vregs[enc as usize] != 0 {
            return vregs[enc as usize]
        }
        PureCapiNames.c1(api[25], PureCapiNames.tyOf(ct, tyId))
    }

    /// Formats `.str.<sid>\0` into `out`.
    pub static fun formatStrGlobalName(sid: u32, out: inout Span<u8>) {
        out[0] = 46
        out[1] = 115
        out[2] = 116
        out[3] = 114
        out[4] = 46
        var rev = Span<u8>(stack: 16)
        var v: u32 = sid
        var n: usize = 0
        if v == 0 {
            rev[0] = 48
            n = 1
        }
        for v > 0 && n < 12 limit 12 {
            let q: u32 = v / 10
            rev[n] = (48 +% (v -% q *% 10)) as u8
            v = q
            n +%= 1
        }
        for i in 0..n {
            out[5 +% i] = rev[n -% 1 -% i]
        }
        out[5 +% n] = 0
    }

    /// Byte denoted by the escape `\<nb>` in a string literal (`\n \r \t \0`; any other escaped byte stands for itself).
    pub static fun decodeEscape(_ nb: u8) -> u8 {
        if nb == 110 {
            return 10
        }
        if nb == 114 {
            return 13
        }
        if nb == 116 {
            return 9
        }
        if nb == 48 {
            return 0
        }
        nb
    }

    /// Emits a private constant string global from up to 8 little-endian packed bytes.
    pub static fun makePackedStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, packed: u64, n: usize, sid: u32) -> u64 {
        var bytes = Span<u8>(stack: 12)
        for i in 0..n {
            bytes[i] = ((packed >> ((i *% 8) as u64)) & 0xFF) as u8
        }
        bytes[n] = 0
        var gname = Span<u8>(stack: 32)
        PureCapiDecl.formatStrGlobalName(sid: sid, &gname)
        let g: u64 = PureCapiNames.c3(api[27], ct[18], PureCapiNames.c2(api[23], ct[2], (n +% 1) as u64), unsafe { UnsafeRawBuffer.pointerToU64(gname.ptr) })
        let _l: u64 = PureCapiNames.c2(api[6], g, 9)
        let _c: u64 = PureCapiNames.c2(api[29], g, 1)
        let _i: u64 = PureCapiNames.c2(api[28], g, PureCapiNames.c4(api[30], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(bytes.ptr) }, n as u64, 0))
        g
    }

    /// Emits a private constant string global decoded from source string token `ti`.
    pub static fun makeStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, ti: u32, sid: u32) -> u64 {
        if (ti as usize) >= toks.count {
            return PureCapiNames.c1(api[25], ct[6])
        }
        let tok: u64 = toks[ti as usize]
        let n: usize = StringDecode.decodedLength(src, tok)
        var unesc = Span<u8>.allocate(count: n +% 1)
        let _w: usize = StringDecode.decodeInto(src, tok, writeBytes: true, &unesc)
        unesc[n] = 0
        var gname = Span<u8>(stack: 32)
        PureCapiDecl.formatStrGlobalName(sid: sid, &gname)
        let g: u64 = PureCapiNames.c3(api[27], ct[18], PureCapiNames.c2(api[23], ct[2], (n +% 1) as u64), unsafe { UnsafeRawBuffer.pointerToU64(gname.ptr) })
        let _l: u64 = PureCapiNames.c2(api[6], g, 9)
        let _c: u64 = PureCapiNames.c2(api[29], g, 1)
        let _i: u64 = PureCapiNames.c2(api[28], g, PureCapiNames.c4(api[30], ct[17], unsafe { UnsafeRawBuffer.pointerToU64(unesc.ptr) }, n as u64, 0))
        unesc.deallocate()
        g
    }

    /// Looks up a previously declared `LLVMValueRef` by packed `(ot, nt)` via `PureCapiFnMap`.
    pub static fun fnMapGet(_ ct: Span<u64>, ot: u32, nt: u32) -> u64 {
        PureCapiFnMap.fnMapGet(ct, ot: ot, nt: nt)
    }

    /// Declares all functions from one file's binary IR slice via `PureCapiFnMap`.
    pub static fun declareFileFns(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        isShard: bool, renameMain: bool
    ) {
        PureCapiFnMap.declareFileFns(api, ct, src, toks, bin, isShard: isShard, renameMain: renameMain)
    }

    /// Maps binary-IR integer comparison opcode to its `LLVMIntPredicate` value.
    pub static fun icmpPred(_ op: u32) -> u64 {
        switch op {
            case 15 { 32 }
            case 16 { 33 }
            case 17 { 36 }
            case 18 { 37 }
            case 19 { 34 }
            case 20 { 35 }
            case 50 { 40 }
            case 51 { 41 }
            case 52 { 38 }
            default { 39 }
        }
    }

    /// Emits a branch-to-`llvm.trap` guard on `condOk` and updates the active exit BasicBlock for PHI tracking.
    pub static fun emitTrapGuard(_ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, bbs: inout Span<u64>, condOk: u64) {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let bbOk: u64 = PureCapiNames.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("chk_ok") })
        let bbBad: u64 = PureCapiNames.c3(api[4], ct[17], fnVal, unsafe { UnsafeRawBuffer.pointerToU64("chk_trap") })
        let brInst: u64 = PureCapiNames.c4(api[54], b, condOk, bbOk, bbBad)
        if ct.count >= 36 && ct[35] != 0 && api.count >= 110 && api[109] != 0 {
            let _md: u64 = PureCapiNames.c3(api[109], brInst, ct[34], ct[35])
        }
        let _p1: u64 = PureCapiNames.c2(api[3], b, bbBad)
        let trapTy: u64 = PureCapiNames.c4(api[13], ct[0], 0, 0, 0)
        var trapFn: u64 = PureCapiNames.c2(api[11], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") })
        if trapFn == 0 {
            trapFn = PureCapiNames.c3(api[10], ct[18], unsafe { UnsafeRawBuffer.pointerToU64("llvm.trap") }, trapTy)
        }
        let _tc: u64 = PureCapiNames.c6(api[57], b, trapTy, trapFn, 0, 0, em)
        let _ur: u64 = PureCapiNames.c1(api[72], b)
        let _p2: u64 = PureCapiNames.c2(api[3], b, bbOk)
        // Update current logical label's exit BasicBlock (`bbs[1024 + lbl]`) so subsequent PHI nodes use `bbOk`
        // while keeping `bbs[lbl]` as the original entry block for branches targeting `lbl`.
        let curLbl: u64 = ct[29]
        if curLbl == 0xFFFF_FFFF {
            ct[30] = bbOk
        }
        else if (1024 +% (curLbl as usize)) < bbs.count {
            bbs[1024 +% (curLbl as usize)] = bbOk
        }
    }

    private static fun isSafeConstDivisor(_ api: Span<u64>, op: u32, tyId: u32, rhsV: u64) -> bool {
        if tyId == 16 || tyId == 17 || api.count < 109 || api[107] == 0 {
            return false
        }
        if PureCapiNames.c1(api[107], rhsV) == 0 {
            return false
        }
        let sVal: u64 = PureCapiNames.c1(api[108], rhsV)
        sVal != 0 && ((op != 47 && op != 48) || sVal != 0xFFFF_FFFF_FFFF_FFFF)
    }

    private static fun buildSignedNoOverflowGuard(_ api: Span<u64>, _ ct: Span<u64>, tyId: u32, ty: u64, lhsV: u64, rhsV: u64, nz: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let isNeg1: u64 = PureCapiNames.c5(api[45], b, 32, rhsV, PureCapiNames.c3(api[24], ty, 0xFFFF_FFFF_FFFF_FFFF, 1), em)
        var minV: u64 = PureCapiNames.c3(api[24], ty, tyId == 14 ? 0x8000_0000 : 0x8000_0000_0000_0000, 0)
        if tyId == 17 {
            minV = PureCapiNames.c4(api[43], b, PureCapiNames.c3(api[24], ty, 1, 0), PureCapiNames.c3(api[24], ty, 127, 0), em)
        }
        let ovf: u64 = PureCapiNames.c4(api[40], b, isNeg1, PureCapiNames.c5(api[45], b, 32, lhsV, minV, em), em)
        PureCapiNames.c4(api[40], b, nz, PureCapiNames.c4(api[42], b, ovf, PureCapiNames.c3(api[24], ct[1], 1, 0), em), em)
    }

    /// Lowers integer division or remainder with zero-divisor and signed `MIN / -1` overflow guards.
    pub static fun lowerGuardedDivRem(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, bbs: inout Span<u64>, op: u32, tyId: u32, lhsV: u64, rhsV: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let ty: u64 = PureCapiNames.tyOf(ct, tyId)
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if !PureCapiDecl.isSafeConstDivisor(api, op: op, tyId: tyId, rhsV: rhsV) {
            let nz: u64 = PureCapiNames.c5(api[45], b, 33, rhsV, PureCapiNames.c3(api[24], ty, 0, 0), em)
            let ok: u64 = (op == 47 || op == 48) ? PureCapiDecl.buildSignedNoOverflowGuard(api, ct, tyId: tyId, ty: ty, lhsV: lhsV, rhsV: rhsV, nz: nz) : nz
            PureCapiDecl.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: ok)
        }
        PureCapiNames.c4(api[op >= 47 ? ((17 +% op) as usize) : ((30 +% op) as usize)], b, lhsV, rhsV, em)
    }

    /// Lowers a single-index GEP with optional runtime bounds trap (`aux != 0`) and high-water coalescing (`ct[44]`).
    pub static fun lowerCheckedGep(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, ty: u64, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let idxV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 5)
        let bPlan: u64 = ct.count >= 45 ? ct[44] : 0
        if aux != 0 && bPlan != 1 {
            let lenV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, aux as u32, 5)
            let chkIdx: u64 = (bPlan & 0x8000_0000) != 0 ? PureCapiNames.c3(api[24], ct[5], bPlan & 0x7FFF_FFFF, 0) : idxV
            let inBounds: u64 = PureCapiNames.c5(api[45], b, 36, chkIdx, lenV, em)
            PureCapiDecl.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: inBounds)
        }
        var iv = Span<u64>(stack: 2)
        iv[0] = idxV
        PureCapiNames.c6(api[50], b, ty, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 6), unsafe { UnsafeRawBuffer.pointerToU64(iv.ptr) }, 1, em)
    }

    /// Lowers cast, select, checked GEP, and extract-value opcodes (`21..25`, `54`).
    pub static fun lowerCastOrSelect(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, safeTy: u32, ty: u64, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 21 || op == 22 || op == 54 {
            return PureCapiNames.c4(api[op == 21 ? 46 : (op == 54 ? 67 : 47)], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, aux as u32), ty, em)
        }
        if op == 23 {
            return PureCapiNames.c5(api[61], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, aux as u32, 1), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, safeTy), em)
        }
        if op == 24 {
            return PureCapiDecl.lowerCheckedGep(api, &ct, fnVal, vregs, &bbs, ty: ty, lhs: lhs, rhs: rhs, aux: aux)
        }
        op == 25 ? PureCapiNames.c4(api[51], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), aux, em) : 0
    }

    /// Returns natural scalar alignment in bytes for type ID `tid`.
    pub static fun scalarAlign(_ tid: u32) -> u64 {
        (tid == 5 || tid == 6 || tid == 15 || (tid >= 30 && tid <= 39)) ? 8 : ((tid == 4 || tid == 14) ? 4 : ((tid == 3 || tid == 29) ? 2 : 1))
    }

    /// Hoists a static `alloca` (`count == 0`) or fixed-size `arrayAlloca` (`count > 0`) into the function's
    /// `entry:` block so loop-local declarations never leak stack memory or defeat LLVM `mem2reg`/SROA.
    pub static fun buildEntryAlloca(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, ty: u64, count: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        let curBb: u64 = PureCapiNames.c1(api[98], b)
        let entryBb: u64 = PureCapiNames.c1(api[99], fnVal)
        let moved: bool = entryBb != 0 && curBb != entryBb
        if moved {
            let firstInst: u64 = PureCapiNames.c1(api[96], entryBb)
            if firstInst != 0 {
                let _pb: u64 = PureCapiNames.c2(api[97], b, firstInst)
            }
            else {
                let _pe: u64 = PureCapiNames.c2(api[3], b, entryBb)
            }
        }
        let al: u64 = count > 0
        ? PureCapiNames.c4(api[32], b, ty, PureCapiNames.c3(api[24], ct[5], count, 0), em)
        : PureCapiNames.c3(api[31], b, ty, em)
        if moved && curBb != 0 {
            let _pr: u64 = PureCapiNames.c2(api[3], b, curBb)
        }
        al
    }

    /// Lowers integer constant, alloca, load, store, or cast/select instructions.
    pub static fun lowerMemOrCvt(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let safeTy: u32 = tyId == 0 ? 5 : tyId
        let ty: u64 = PureCapiNames.tyOf(ct, safeTy)
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 1 {
            return PureCapiNames.c3(api[24], ty, aux, 0)
        }
        if op == 2 {
            let al: u64 = PureCapiDecl.buildEntryAlloca(api, ct, fnVal: fnVal, ty: ty, count: 0)
            let ab: u64 = PureCapiDecl.scalarAlign(safeTy)
            if ab > 1 {
                let _aa: u64 = PureCapiNames.c2(api[68], al, ab)
            }
            return al
        }
        if op == 3 {
            return PureCapiNames.c4(api[33], b, ty, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 6), em)
        }
        if op == 4 {
            let _s: u64 = PureCapiNames.c3(api[34], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 6))
            return 0
        }
        PureCapiDecl.lowerCastOrSelect(api, &ct, fnVal, vregs, &bbs, op: op, safeTy: safeTy, ty: ty, lhs: lhs, rhs: rhs, aux: aux)
    }

    /// Returns `true` iff `op` is a guarded integer division or remainder opcode.
    pub static fun isDivRemOp(_ op: u32) -> bool {
        op == 8 || op == 9 || op == 47 || op == 48
    }

    private static fun aluFnSlot(_ api: Span<u64>, op: u32, aux: u64) -> u64 {
        if op == 5 && aux == 1 && api.count >= 116 && api[115] != 0 {
            return api[115]
        }
        if op == 5 && aux == 2 && api.count >= 120 && api[119] != 0 {
            return api[119]
        }
        api[op >= 47 ? ((17 +% op) as usize) : ((30 +% op) as usize)]
    }

    /// Lowers integer ALU, comparison, memory, or conversion instructions.
    pub static fun lowerAluOrMem(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if (op >= 5 && op <= 14) || (op >= 47 && op <= 49) {
            let lhsV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId)
            let rhsV: u64 = PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId)
            if PureCapiDecl.isDivRemOp(op) {
                return PureCapiDecl.lowerGuardedDivRem(api, &ct, fnVal: fnVal, &bbs, op: op, tyId: tyId, lhsV: lhsV, rhsV: rhsV)
            }
            return PureCapiNames.c4(PureCapiDecl.aluFnSlot(api, op: op, aux: aux), b, lhsV, rhsV, em)
        }
        if (op >= 15 && op <= 20) || (op >= 50 && op <= 53) {
            return PureCapiNames.c5(api[45], b, PureCapiDecl.icmpPred(op), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        PureCapiDecl.lowerMemOrCvt(api, &ct, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
    }

    /// Maps binary-IR float comparison opcode (`61..66`) to its `LLVMRealPredicate` value.
    pub static fun fcmpPred(_ op: u32) -> u64 {
        switch op {
            case 61 { 1 }
            case 62 { 14 }
            case 63 { 4 }
            case 64 { 5 }
            case 65 { 2 }
            default { 3 }
        }
    }

    /// Lowers a floating-point literal token (`tokIdx`) via `LLVMConstRealOfStringAndSize`.
    pub static fun lowerFloatConst(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, tyId: u32, tokIdx: u32) -> u64 {
        var fbuf = Span<u8>(stack: 64)
        var p: usize = 0
        if (tokIdx as usize) < toks.count {
            let tok: u64 = toks[tokIdx as usize]
            let off: usize = tokenOffset(tok)
            let n: usize = tokenLength(tok)
            for i in 0..n {
                if off +% i < src.count && p +% 1 < fbuf.count && src[off +% i] != 95 {
                    fbuf[p] = src[off +% i]
                    p +%= 1
                }
            }
        }
        if p == 0 {
            fbuf[0] = 48
            p = 1
        }
        fbuf[p] = 0
        PureCapiNames.c3(api[77], PureCapiNames.tyOf(ct, tyId), unsafe { UnsafeRawBuffer.pointerToU64(fbuf.ptr) }, p as u64)
    }

    /// Lowers floating-point constants, arithmetic, comparisons, and casts (`55..68`).
    pub static fun lowerFloatOp(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64,
        _ vregs: Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = unsafe { UnsafeRawBuffer.pointerToU64("") }
        if op == 55 {
            return PureCapiDecl.lowerFloatConst(api, ct, src, toks, tyId: tyId, tokIdx: aux as u32)
        }
        if op >= 56 && op <= 60 {
            return PureCapiNames.c4(api[(22 +% op) as usize], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        if op >= 61 && op <= 66 {
            return PureCapiNames.c5(api[83], b, PureCapiDecl.fcmpPred(op), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), PureCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        if op == 67 {
            let sub = ((aux >> 8) & 7) as usize
            return PureCapiNames.c4(api[84 +% sub], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, (aux & 0xFF) as u32), PureCapiNames.tyOf(ct, tyId), em)
        }
        PureCapiNames.c4(api[76], b, PureCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, (aux & 0xFF) as u32), PureCapiNames.tyOf(ct, tyId), em)
    }
}
