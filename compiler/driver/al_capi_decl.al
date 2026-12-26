/// 100% `al` Zero-Text Binary `LlvmBuilder` -> Direct `LLVMBuild*` Scalar & Memory Lowering.
///
/// Lowers operands, string globals, trap guards, checked division/GEP, entry allocas,
/// integer ALU/memory ops, and floating-point ops; delegates Pass-A function registration to `DriverCapiFnMap`.
mod compiler.driver.al_capi_decl

use compiler.abi.wire
use compiler.driver.al_capi_fnmap
use compiler.driver.al_capi_names
use compiler.driver.al_capi_objc
use compiler.driver.al_capi_rt
use compiler.driver.al_capi_rt_core
use compiler.driver.al_fs
use compiler.emit.string_decode
use compiler.parser.cursor

/// `al` binary-IR to `LLVMModuleRef` scalar, memory, trap-guard, and float instruction lowerer.
pub struct DriverCapiDecl {
    /// Masks a 64-bit integer constant to the exact bit width of `tyId` so LLVM `APInt` never sees stray high bits.
    pub static fun maskIntConst(_ tyId: u32, _ val: u64) -> u64 {
        switch tyId {
            case 1 { val & 1 }
            case 2 { val & 0xFF }
            case 3 { val & 0xFFFF }
            case 29 { val & 0xFFFF }
            case 4 { val & 0xFFFF_FFFF }
            case 14 { val & 0xFFFF_FFFF }
            default { val }
        }
    }

    /// Resolves an encoded operand (`0xC000` small const, `0x8000` param, or vreg index) to an `LLVMValueRef`.
    pub static fun resolveOp(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, _ vregs: Span<u64>, enc: u32, tyId: u32) -> u64 {
        if (enc & 0xC000) == 0xC000 {
            if tyId == 18 || tyId == 19 {
                return DriverCapiNames.c1(api[25], DriverCapiNames.tyOf(ct, tyId))
            }
            return DriverCapiNames.c3(api[24], DriverCapiNames.tyOf(ct, tyId), DriverCapiDecl.maskIntConst(tyId, (enc & 0x3FFF) as u64), 0)
        }
        if (enc & 0xC000) == 0x8000 {
            return DriverCapiNames.c2(api[5], fnVal, (enc & 0x3FFF) as u64)
        }
        if (enc as usize) < vregs.count && vregs[enc as usize] != 0 {
            return vregs[enc as usize]
        }
        DriverCapiNames.c1(api[25], DriverCapiNames.tyOf(ct, tyId))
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
        if nb == 110 { return 10 }
        if nb == 114 { return 13 }
        if nb == 116 { return 9 }
        nb == 48 ? 0 : nb
    }

    /// Emits a private constant string global from up to 8 little-endian packed bytes.
    pub static fun makePackedStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, packed: u64, n: usize, sid: u32) -> u64 {
        var bytes = Span<u8>(stack: 12)
        for i in 0..n {
            bytes[i] = ((packed >> ((i *% 8) as u64)) & 0xFF) as u8
        }
        bytes[n] = 0
        var gname = Span<u8>(stack: 32)
        DriverCapiDecl.formatStrGlobalName(sid: sid, &gname)
        let g: u64 = DriverCapiNames.c3(api[27], ct[18], DriverCapiNames.c2(api[23], ct[2], (n +% 1) as u64), gname.rawPtr as u64)
        let _l: u64 = DriverCapiNames.c2(api[6], g, 9)
        let _c: u64 = DriverCapiNames.c2(api[29], g, 1)
        let _i: u64 = DriverCapiNames.c2(api[28], g, DriverCapiNames.c4(api[30], ct[17], bytes.rawPtr as u64, n as u64, 0))
        g
    }

    /// Emits a private constant string global decoded from source string token `ti`.
    pub static fun makeStrGlobal(_ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, ti: u32, sid: u32) -> u64 {
        if (ti as usize) >= toks.count {
            return DriverCapiNames.c1(api[25], ct[6])
        }
        let tok: u64 = toks[ti as usize]
        let n: usize = StringDecode.decodedLength(src, tok)
        var unesc = Span<u8>.allocate(count: n +% 1)
        let _w: usize = StringDecode.decodeInto(src, tok, writeBytes: true, &unesc)
        unesc[n] = 0
        var gname = Span<u8>(stack: 32)
        DriverCapiDecl.formatStrGlobalName(sid: sid, &gname)
        let g: u64 = DriverCapiNames.c3(api[27], ct[18], DriverCapiNames.c2(api[23], ct[2], (n +% 1) as u64), gname.rawPtr as u64)
        let _l: u64 = DriverCapiNames.c2(api[6], g, 9)
        let _c: u64 = DriverCapiNames.c2(api[29], g, 1)
        let _i: u64 = DriverCapiNames.c2(api[28], g, DriverCapiNames.c4(api[30], ct[17], unesc.rawPtr as u64, n as u64, 0))
        unesc.deallocate()
        g
    }

    /// Looks up a previously declared `LLVMValueRef` by packed `(ot, nt)` via `DriverCapiFnMap`.
    pub static fun fnMapGet(_ ct: Span<u64>, ot: u32, nt: u32) -> u64 {
        DriverCapiFnMap.fnMapGet(ct, ot: ot, nt: nt)
    }

    /// Declares all functions from one file's binary IR slice via `DriverCapiFnMap`.
    pub static fun declareFileFns(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, _ bin: Span<u64>,
        isShard: bool, renameMain: bool
    ) {
        DriverCapiFnMap.declareFileFns(api, ct, src, toks, bin, isShard: isShard, renameMain: renameMain)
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
        let em: u64 = ""
        let bbOk: u64 = DriverCapiNames.c3(api[4], ct[17], fnVal, "chk_ok" as u64)
        let bbBad: u64 = DriverCapiNames.c3(api[4], ct[17], fnVal, "chk_trap" as u64)
        let brInst: u64 = DriverCapiNames.c4(api[54], b, condOk, bbOk, bbBad)
        if ct.count >= 36 && ct[35] != 0 && api.count >= 110 && api[109] != 0 {
            let _md: u64 = DriverCapiNames.c3(api[109], brInst, ct[34], ct[35])
        }
        let _p1: u64 = DriverCapiNames.c2(api[3], b, bbBad)
        let trapTy: u64 = DriverCapiNames.c4(api[13], ct[0], 0, 0, 0)
        var trapFn: u64 = DriverCapiNames.c2(api[11], ct[18], "llvm.trap" as u64)
        if trapFn == 0 {
            trapFn = DriverCapiNames.c3(api[10], ct[18], "llvm.trap" as u64, trapTy)
        }
        let _tc: u64 = DriverCapiNames.c6(api[57], b, trapTy, trapFn, 0, 0, em)
        let _ur: u64 = DriverCapiNames.c1(api[72], b)
        let _p2: u64 = DriverCapiNames.c2(api[3], b, bbOk)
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
        if DriverCapiNames.c1(api[107], rhsV) == 0 {
            return false
        }
        let sVal: u64 = DriverCapiNames.c1(api[108], rhsV)
        sVal != 0 && ((op != 47 && op != 48) || sVal != 0xFFFF_FFFF_FFFF_FFFF)
    }

    private static fun buildSignedNoOverflowGuard(_ api: Span<u64>, _ ct: Span<u64>, tyId: u32, ty: u64, lhsV: u64, rhsV: u64, nz: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        let neg1Bits: u64 = DriverCapiDecl.maskIntConst(tyId, 0xFFFF_FFFF_FFFF_FFFF)
        let isNeg1: u64 = DriverCapiNames.c5(api[45], b, 32, rhsV, DriverCapiNames.c3(api[24], ty, neg1Bits, tyId == 17 ? 1 : 0), em)
        var minV: u64 = DriverCapiNames.c3(api[24], ty, tyId == 14 ? 0x8000_0000 : 0x8000_0000_0000_0000, 0)
        if tyId == 17 {
            minV = DriverCapiNames.c4(api[43], b, DriverCapiNames.c3(api[24], ty, 1, 0), DriverCapiNames.c3(api[24], ty, 127, 0), em)
        }
        let ovf: u64 = DriverCapiNames.c4(api[40], b, isNeg1, DriverCapiNames.c5(api[45], b, 32, lhsV, minV, em), em)
        DriverCapiNames.c4(api[40], b, nz, DriverCapiNames.c4(api[42], b, ovf, DriverCapiNames.c3(api[24], ct[1], 1, 0), em), em)
    }

    /// Emits a branch-to-`__al_ubsan_trap(kind)` guard when `--sanitize=ubsan` is enabled, or `emitTrapGuard` otherwise.
    pub static fun emitUbsanGuard(_ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, bbs: inout Span<u64>, condOk: u64, kind: u64) {
        if ct.count < 59 || ct[56] == 0 || ct[57] == 0 {
            DriverCapiDecl.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: condOk)
            return
        }
        let b: u64 = ct[19]
        let bbOk: u64 = DriverCapiNames.c3(api[4], ct[17], fnVal, "chk_ok" as u64)
        let bbBad: u64 = DriverCapiNames.c3(api[4], ct[17], fnVal, "ub_trap" as u64)
        let brInst: u64 = DriverCapiNames.c4(api[54], b, condOk, bbOk, bbBad)
        if ct[35] != 0 && api.count >= 110 && api[109] != 0 {
            let _md: u64 = DriverCapiNames.c3(api[109], brInst, ct[34], ct[35])
        }
        let _p1: u64 = DriverCapiNames.c2(api[3], b, bbBad)
        var a = Span<u64>(stack: 1)
        a[0] = DriverCapiNames.c3(api[24], ct[4], kind, 0)
        let _uc: u64 = DriverCapiNames.c6(api[57], b, ct[58], ct[57], a.rawPtr as u64, 1, "" as u64)
        let _ur: u64 = DriverCapiNames.c1(api[72], b)
        let _p2: u64 = DriverCapiNames.c2(api[3], b, bbOk)
        let curLbl: u64 = ct[29]
        if curLbl == 0xFFFF_FFFF { ct[30] = bbOk }
        else if (1024 +% (curLbl as usize)) < bbs.count { bbs[1024 +% (curLbl as usize)] = bbOk }
    }

    private static fun shiftBitWidth(_ tyId: u32) -> u64 {
        tyId == 1 ? 1 : (tyId == 2 ? 8 : (tyId == 3 ? 16 : ((tyId == 4 || tyId == 14) ? 32 : ((tyId == 16 || tyId == 17) ? 128 : 64))))
    }

    private static fun emitUbsanShiftGuard(_ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, bbs: inout Span<u64>, op: u32, tyId: u32, rhsV: u64) {
        if (op != 13 && op != 14 && op != 49) || ct.count < 59 || ct[56] == 0 { return }
        let w: u64 = DriverCapiDecl.shiftBitWidth(tyId)
        if api.count >= 109 && api[107] != 0 && DriverCapiNames.c1(api[107], rhsV) != 0 {
            let sv: u64 = DriverCapiNames.c1(api[108], rhsV)
            if sv < w { return }
        }
        let ty: u64 = DriverCapiNames.tyOf(ct, tyId)
        let ok: u64 = DriverCapiNames.c5(api[45], ct[19], 36, rhsV, DriverCapiNames.c3(api[24], ty, w, 0), "" as u64)
        DriverCapiDecl.emitUbsanGuard(api, &ct, fnVal: fnVal, &bbs, condOk: ok, kind: 1)
    }

    /// Lowers integer division or remainder with zero-divisor and signed `MIN / -1` overflow guards.
    pub static fun lowerGuardedDivRem(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, bbs: inout Span<u64>, op: u32, tyId: u32, lhsV: u64, rhsV: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let ty: u64 = DriverCapiNames.tyOf(ct, tyId)
        let em: u64 = ""
        if !DriverCapiDecl.isSafeConstDivisor(api, op: op, tyId: tyId, rhsV: rhsV) {
            let nz: u64 = DriverCapiNames.c5(api[45], b, 33, rhsV, DriverCapiNames.c3(api[24], ty, 0, 0), em)
            let ok: u64 = (op == 47 || op == 48) ? DriverCapiDecl.buildSignedNoOverflowGuard(api, ct, tyId: tyId, ty: ty, lhsV: lhsV, rhsV: rhsV, nz: nz) : nz
            DriverCapiDecl.emitUbsanGuard(api, &ct, fnVal: fnVal, &bbs, condOk: ok, kind: 2)
        }
        DriverCapiNames.c4(api[op >= 47 ? ((17 +% op) as usize) : ((30 +% op) as usize)], b, lhsV, rhsV, em)
    }

    /// Lowers a single-index GEP with optional runtime bounds trap (`aux != 0`) and high-water coalescing (`ct[44]`).
    pub static fun lowerCheckedGep(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, ty: u64, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        let idxV: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 5)
        let bPlan: u64 = ct.count >= 45 ? ct[44] : 0
        if aux != 0 && bPlan != 1 {
            let lenV: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, aux as u32, 5)
            let chkIdx: u64 = (bPlan & 0x8000_0000) != 0 ? DriverCapiNames.c3(api[24], ct[5], bPlan & 0x7FFF_FFFF, 0) : idxV
            let inBounds: u64 = DriverCapiNames.c5(api[45], b, 36, chkIdx, lenV, em)
            DriverCapiDecl.emitTrapGuard(api, &ct, fnVal: fnVal, &bbs, condOk: inBounds)
        }
        var iv = Span<u64>(stack: 2)
        iv[0] = idxV
        DriverCapiNames.c6(api[50], b, ty, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 6), iv.rawPtr as u64, 1, em)
    }

    /// Lowers cast, select, checked GEP, and extract-value opcodes (`21..25`, `54`).
    pub static fun lowerCastOrSelect(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, safeTy: u32, ty: u64, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        if op == 21 || op == 22 || op == 54 {
            return DriverCapiNames.c4(api[op == 21 ? 46 : (op == 54 ? 67 : 47)], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, aux as u32), ty, em)
        }
        if op == 23 {
            return DriverCapiNames.c5(api[61], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, aux as u32, 1), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, safeTy), em)
        }
        if op == 24 {
            return DriverCapiDecl.lowerCheckedGep(api, &ct, fnVal, vregs, &bbs, ty: ty, lhs: lhs, rhs: rhs, aux: aux)
        }
        op == 25 ? DriverCapiNames.c4(api[51], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, safeTy), aux, em) : 0
    }

    /// Returns natural scalar alignment in bytes for type ID `tid`.
    pub static fun scalarAlign(_ tid: u32) -> u64 {
        (tid == 5 || tid == 6 || tid == 15 || (tid >= 30 && tid <= 39)) ? 8 : ((tid == 4 || tid == 14) ? 4 : ((tid == 3 || tid == 29) ? 2 : 1))
    }

    /// Emits LLVM 23 `@llvm.lifetime.start.p0(ptr %allocaPtr)` at the current builder position (`StackColoring` + ASan `use-after-scope`).
    pub static fun emitLifetimeStart(_ api: Span<u64>, _ ct: Span<u64>, allocaPtr: u64) {
        if allocaPtr == 0 || ct.count < 56 || ct[53] == 0 || ct[54] == 0 {
            return
        }
        var a = Span<u64>(stack: 1)
        a[0] = allocaPtr
        let _ls: u64 = DriverCapiNames.c6(api[57], ct[19], ct[53], ct[54], a.rawPtr as u64, 1, "" as u64)
    }

    /// Emits LLVM 23 `@llvm.lifetime.end.p0(ptr %allocaPtr)` at the current builder position.
    pub static fun emitLifetimeEnd(_ api: Span<u64>, _ ct: Span<u64>, allocaPtr: u64) {
        if allocaPtr == 0 || ct.count < 56 || ct[53] == 0 || ct[55] == 0 {
            return
        }
        var a = Span<u64>(stack: 1)
        a[0] = allocaPtr
        let _le: u64 = DriverCapiNames.c6(api[57], ct[19], ct[53], ct[55], a.rawPtr as u64, 1, "" as u64)
    }

    /// Hoists a static `alloca` (`count == 0`) or fixed-size `arrayAlloca` (`count > 0`) into the function's
    /// `entry:` block so loop-local declarations never leak stack memory or defeat LLVM `mem2reg`/SROA,
    /// and emits `@llvm.lifetime.start.p0(ptr)` at the lexical declaration site for `Span(stack: N)` buffers.
    pub static fun buildEntryAlloca(_ api: Span<u64>, _ ct: Span<u64>, fnVal: u64, ty: u64, count: u64) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        let curBb: u64 = DriverCapiNames.c1(api[98], b)
        let entryBb: u64 = DriverCapiNames.c1(api[99], fnVal)
        let moved: bool = entryBb != 0 && curBb != entryBb
        if moved {
            let firstInst: u64 = DriverCapiNames.c1(api[96], entryBb)
            if firstInst != 0 {
                let _pb: u64 = DriverCapiNames.c2(api[97], b, firstInst)
            }
            else {
                let _pe: u64 = DriverCapiNames.c2(api[3], b, entryBb)
            }
        }
        let al: u64 = count > 0
        ? DriverCapiNames.c4(api[32], b, ty, DriverCapiNames.c3(api[24], ct[5], count, 0), em)
        : DriverCapiNames.c3(api[31], b, ty, em)
        if moved && curBb != 0 {
            let _pr: u64 = DriverCapiNames.c2(api[3], b, curBb)
        }
        if count > 0 {
            DriverCapiDecl.emitLifetimeStart(api, ct, allocaPtr: al)
        }
        al
    }

    /// Lowers integer constant, alloca, load, store, or cast/select instructions.
    pub static fun lowerMemOrCvt(
        _ api: Span<u64>, ct: inout Span<u64>, fnVal: u64, _ vregs: Span<u64>, bbs: inout Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let safeTy: u32 = tyId == 0 ? 5 : tyId
        let ty: u64 = DriverCapiNames.tyOf(ct, safeTy)
        let em: u64 = ""
        if op == 1 {
            return DriverCapiNames.c3(api[24], ty, DriverCapiDecl.maskIntConst(safeTy, aux), 0)
        }
        if op == 2 {
            let al: u64 = DriverCapiDecl.buildEntryAlloca(api, ct, fnVal: fnVal, ty: ty, count: 0)
            let ab: u64 = DriverCapiDecl.scalarAlign(safeTy)
            if ab > 1 {
                let _aa: u64 = DriverCapiNames.c2(api[68], al, ab)
            }
            return al
        }
        if op == 3 {
            let pV: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, 6)
            if ct.count >= 59 && ct[56] != 0 {
                let nn: u64 = DriverCapiNames.c5(api[45], b, 33, pV, DriverCapiNames.c1(api[25], ct[6]), em)
                DriverCapiDecl.emitUbsanGuard(api, &ct, fnVal: fnVal, &bbs, condOk: nn, kind: 3)
            }
            let ldV: u64 = DriverCapiNames.c4(api[33], b, ty, pV, em)
            return DriverCapiRtCore.freezeIfRawLoad(api, ct, pV: pV, loadV: ldV)
        }
        if op == 4 {
            let valV: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, safeTy)
            let pV: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, 6)
            if ct.count >= 59 && ct[56] != 0 {
                let nn: u64 = DriverCapiNames.c5(api[45], b, 33, pV, DriverCapiNames.c1(api[25], ct[6]), em)
                DriverCapiDecl.emitUbsanGuard(api, &ct, fnVal: fnVal, &bbs, condOk: nn, kind: 3)
            }
            let _s: u64 = DriverCapiNames.c3(api[34], b, valV, pV)
            return 0
        }
        DriverCapiDecl.lowerCastOrSelect(api, &ct, fnVal, vregs, &bbs, op: op, safeTy: safeTy, ty: ty, lhs: lhs, rhs: rhs, aux: aux)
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
        let em: u64 = ""
        if (op >= 5 && op <= 14) || (op >= 47 && op <= 49) {
            let lhsV: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId)
            let rhsV: u64 = DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId)
            if DriverCapiDecl.isDivRemOp(op) {
                return DriverCapiDecl.lowerGuardedDivRem(api, &ct, fnVal: fnVal, &bbs, op: op, tyId: tyId, lhsV: lhsV, rhsV: rhsV)
            }
            DriverCapiDecl.emitUbsanShiftGuard(api, &ct, fnVal: fnVal, &bbs, op: op, tyId: tyId, rhsV: rhsV)
            return DriverCapiNames.c4(DriverCapiDecl.aluFnSlot(api, op: op, aux: aux), b, lhsV, rhsV, em)
        }
        if (op >= 15 && op <= 20) || (op >= 50 && op <= 53) {
            return DriverCapiNames.c5(api[45], b, DriverCapiDecl.icmpPred(op), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em)
        }
        DriverCapiDecl.lowerMemOrCvt(api, &ct, fnVal, vregs, &bbs, op: op, tyId: tyId, lhs: lhs, rhs: rhs, aux: aux)
    }

    private static fun coerceOneArg(_ api: Span<u64>, _ ct: Span<u64>, val: u64, tid: u32, pt: u64) -> u64 {
        let em: u64 = ""
        if pt == ct[6] && tid != 6 { return DriverCapiNames.c4(api[49], ct[19], val, ct[6], em) }
        if pt == ct[5] && tid == 6 { return DriverCapiNames.c4(api[48], ct[19], val, ct[5], em) }
        if pt == ct[4] && tid == 5 { return DriverCapiNames.c4(api[47], ct[19], val, ct[4], em) }
        if pt == ct[5] && tid == 4 { return DriverCapiNames.c4(api[46], ct[19], val, ct[5], em) }
        val
    }

    /// Reconciles high-arity (`16..24`) call argument types against `fnTy` when `syms` only packed params `0..15`.
    pub static fun coerceHighCallArgs(
        _ api: Span<u64>, _ ct: Span<u64>, fnTy: u64, _ cpool: Span<u32>, off: usize, lim: usize, args: inout Span<u64>
    ) {
        if lim <= 16 { return }
        let getParams: u64 = DriverCapiRtCore.sym(unsafe { UnsafeRawBuffer.u64ToPointer(Target.os == .linux ? 0 : 0xFFFF_FFFF_FFFF_FFFE) }, "LLVMGetParamTypes")
        if getParams == 0 { return }
        var pTys = Span<u64>(stack: 24)
        let _gp: u64 = DriverCapiNames.c2(getParams, fnTy, pTys.rawPtr as u64)
        for ai in 16..lim { args[ai] = DriverCapiDecl.coerceOneArg(api, ct, val: args[ai], tid: cpool[off +% 4 +% ai *% 2], pt: pTys[ai]) }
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
        if p == 0 { fbuf[0] = 48
            p = 1 }
        fbuf[p] = 0
        DriverCapiNames.c3(api[77], DriverCapiNames.tyOf(ct, tyId), fbuf.rawPtr as u64, p as u64)
    }

    /// Lowers floating-point constants, arithmetic, comparisons, and casts (`55..68`).
    pub static fun lowerFloatOp(
        _ api: Span<u64>, _ ct: Span<u64>, _ src: Span<u8>, _ toks: Span<u64>, fnVal: u64,
        _ vregs: Span<u64>, op: u32, tyId: u32, lhs: u32, rhs: u32, aux: u64
    ) -> u64 {
        let b: u64 = ct[19]
        let em: u64 = ""
        if op == 55 { return DriverCapiDecl.lowerFloatConst(api, ct, src, toks, tyId: tyId, tokIdx: aux as u32) }
        if op >= 56 && op <= 60 { return DriverCapiNames.c4(api[(22 +% op) as usize], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em) }
        if op >= 61 && op <= 66 { return DriverCapiNames.c5(api[83], b, DriverCapiDecl.fcmpPred(op), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, tyId), DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, rhs, tyId), em) }
        if op == 67 {
            let sub = ((aux >> 8) & 7) as usize
            let castFn: u64 = sub == 6 ? api[48] : (sub == 7 ? api[49] : api[84 +% sub])
            return DriverCapiNames.c4(castFn, b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, (aux & 0xFF) as u32), DriverCapiNames.tyOf(ct, tyId), em)
        }
        DriverCapiNames.c4(api[76], b, DriverCapiDecl.resolveOp(api, ct, fnVal, vregs, lhs, (aux & 0xFF) as u32), DriverCapiNames.tyOf(ct, tyId), em)
    }
}
