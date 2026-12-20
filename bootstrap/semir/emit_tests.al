/// Pure-`al` integration tests for SH-5 (`SemIR` -> binary LLVM IR, strict C11 Wheeler DDC, and CT/DMP audit).
proven mod bootstrap.semir.emit_tests

use bootstrap.semir.emit_c11
use bootstrap.semir.emit_ct_audit
use bootstrap.semir.emit_llvm
use bootstrap.semir.emit_llvm_text
use bootstrap.semir.inst
use bootstrap.semir.types
use bootstrap.semir.verify_pass

test "SH-5 proof-guided LLVM & C11 emitters elide traps when proven and emit traps when unproven" {
    var words: Span<u64> = Span<u64>(stack: 64)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    let c10: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 10, arg1: 0)
    let c20: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 20, arg1: 0)
    let sum: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: c10, arg1: c20)
    let _ret: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opRet(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: sum, arg1: 0)

    // Before SemVerifyPass: unproven opAddChecked MUST emit a runtime trap in both LLVM & C11!
    var irBefore: Span<u64> = Span<u64>(stack: 128)
    var irBeforeCnt: Span<u32> = Span<u32>(stack: 1)
    let checksBeforeLlvm: usize = SemLlvmEmit.emitFunction(words, instCount: cnt[0] as usize, inout irBefore, inout irBeforeCnt)
    var c11Before: Span<u8> = Span<u8>(stack: 256)
    var c11BeforeCur: Span<u32> = Span<u32>(stack: 1)
    let checksBeforeC11: usize = SemC11Emit.emitFunction(words, instCount: cnt[0] as usize, inout c11Before, inout c11BeforeCur)

    // Run 4-tier SemVerifyPass: proves 10 + 20 cannot overflow and promotes flagOverflowProven!
    var absBuf: Span<u64> = Span<u64>(stack: 64)
    var penLt: Span<u64> = Span<u64>(stack: 64)
    var penLe: Span<u64> = Span<u64>(stack: 64)
    let promoted: usize = SemVerifyPass.runPass(inout words, instCount: cnt[0] as usize, inout absBuf, inout penLt, inout penLe)

    // After SemVerifyPass: 0 runtime traps in both LLVM & C11, and binary IR shrinks!
    var irAfter: Span<u64> = Span<u64>(stack: 128)
    var irAfterCnt: Span<u32> = Span<u32>(stack: 1)
    let checksAfterLlvm: usize = SemLlvmEmit.emitFunction(words, instCount: cnt[0] as usize, inout irAfter, inout irAfterCnt)
    var c11After: Span<u8> = Span<u8>(stack: 256)
    var c11AfterCur: Span<u32> = Span<u32>(stack: 1)
    let checksAfterC11: usize = SemC11Emit.emitFunction(words, instCount: cnt[0] as usize, inout c11After, inout c11AfterCur)

    checksBeforeLlvm == 1 && checksBeforeC11 == 1 && promoted >= 1
        && checksAfterLlvm == 0 && checksAfterC11 == 0
        && irAfterCnt[0] < irBeforeCnt[0] && c11AfterCur[0] < c11BeforeCur[0]
}

test "SH-5 CT & Apple Silicon M1/M2 DMP auditor rejects unmasked secret load and >52-bit secret store" {
    var words: Span<u64> = Span<u64>(stack: 64)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    let secQ: u8 = SemType.qualSecret()
    let lenV: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 16, arg1: 0)
    let secIdx: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opParam(), qualifiers: secQ, flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0)
    let badLoad: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opLoadSpan(), qualifiers: secQ, flags: 0, typeID: SemType.typeU64(), arg0: lenV, arg1: secIdx)
    let badStore: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opStoreSpan(), qualifiers: secQ, flags: 0, typeID: SemType.typeU64(), arg0: lenV, arg1: secIdx)

    var dCodes: Span<u32> = Span<u32>(stack: 8)
    var dInsts: Span<u32> = Span<u32>(stack: 8)
    let badErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: cnt[0] as usize, inout dCodes, inout dInsts)

    // Promote Blade CT mask on badLoad + DMP-safe flag on badStore -> audit must now report 0 violations!
    let _m1: bool = SemInstBuf.markFlags(inout words, id: badLoad, addFlags: SemOp.flagCtMasked())
    let _m2: bool = SemInstBuf.markFlags(inout words, id: badStore, addFlags: SemOp.flagDmpSafe())
    let goodErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: cnt[0] as usize, inout dCodes, inout dInsts)

    badErrs == 2 && dCodes[0] == SemCtDmpAudit.diagUnmaskedSecretLoad()
        && dCodes[1] == SemCtDmpAudit.diagUnsafeDmpSecretStore() && goodErrs == 0
}

test "SH-5 RT-Fix: secret-indexed opStoreSpan caught, unproven opStoreSpan traps, C11 putVreg has no mod-1000 collision" {
    var words: Span<u64> = Span<u64>(stack: 64)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    let secQ: u8 = SemType.qualSecret()
    let secIdx: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opParam(), qualifiers: secQ, flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0)
    let pubVal: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: 7, arg1: 0)
    let badSecStore: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opStoreSpan(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: secIdx, arg1: pubVal)
    let _subUnp: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opSubChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: secIdx, arg1: pubVal)

    var dCodes: Span<u32> = Span<u32>(stack: 8)
    var dInsts: Span<u32> = Span<u32>(stack: 8)
    let secStoreErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: cnt[0] as usize, inout dCodes, inout dInsts)

    var irOut: Span<u64> = Span<u64>(stack: 128)
    var irCnt: Span<u32> = Span<u32>(stack: 1)
    let llvmChecks: usize = SemLlvmEmit.emitFunction(words, instCount: cnt[0] as usize, inout irOut, inout irCnt)

    var c11A: Span<u8> = Span<u8>(stack: 32)
    var c11ACur: Span<u32> = Span<u32>(stack: 1)
    SemC11Emit.putVreg(inout c11A, inout c11ACur, 1000)

    var c11Fn: Span<u8> = Span<u8>(stack: 256)
    var c11FnCur: Span<u32> = Span<u32>(stack: 1)
    let c11Checks: usize = SemC11Emit.emitFunction(words, instCount: cnt[0] as usize, inout c11Fn, inout c11FnCur)

    secStoreErrs == 1 && dCodes[0] == SemCtDmpAudit.diagUnmaskedSecretLoad()
        && badSecStore == 2 && llvmChecks == 2 && c11Checks == 2
        && c11ACur[0] == 5 && c11A[0] == 118 && c11A[1] == 49 && c11A[4] == 48 && c11FnCur[0] > 0
}

test "AX-1 R7 & RT-AX-1A HIGH-2: SemCtDmpAudit rejects proof-opt flag on secret inst, secret operand, OR CT fn" {
    var words: Span<u64> = Span<u64>(stack: 16)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    var dCodes: Span<u32> = Span<u32>(stack: 8)
    var dInsts: Span<u32> = Span<u32>(stack: 8)
    cnt[0] = 0
    let secP: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opParam(), qualifiers: SemType.qualSecret(),
        flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let pubC: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0,
        flags: 0, typeID: SemType.typeU64(), arg0: 1, arg1: 0
    )
    // v2: secret-qualified inst with forged flagNuw
    let _v2: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: SemType.qualSecret(),
        flags: SemOp.flagNuw(), typeID: SemType.typeU64(), arg0: pubC, arg1: pubC
    )
    // v3: public-qualified inst taking SECRET operand secP (no flag on v3 itself)
    let v3: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0,
        flags: 0, typeID: SemType.typeU64(), arg0: secP, arg1: pubC
    )
    // v4: 2-hop transitively secret inst with forged flagNuw!
    let _v4: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0,
        flags: SemOp.flagNuw(), typeID: SemType.typeU64(), arg0: v3, arg1: pubC
    )
    // v5: pure public inst with flagDisjoint (valid in non-CT fn, rejected in CT fn!)
    let _v5: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opOr(), qualifiers: 0,
        flags: SemOp.flagDisjoint(), typeID: SemType.typeU64(), arg0: pubC, arg1: pubC
    )
    let secErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: 6, inout dCodes, inout dInsts)
    let ctErrs: usize = SemCtDmpAudit.auditFunctionWithCt(words, instCount: 6, isConstantTimeFn: true, inout dCodes, inout dInsts)
    secErrs == 2 && ctErrs == 3
        && dCodes[0] == SemCtDmpAudit.diagSecretProofOpt()
        && dCodes[1] == SemCtDmpAudit.diagSecretProofOpt()
        && dCodes[2] == SemCtDmpAudit.diagSecretProofOpt()
}

test "AX-1 Part B: SemLlvmEmit lowers nuw/nsw/disjoint/exact/nneg/inbounds, elides udiv trap, and strips flags on proofs=off & CT" {
    var words: Span<u64> = Span<u64>(stack: 64)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    cnt[0] = 0
    let c4: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU32(), arg0: 4, arg1: 0)
    let c8: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU32(), arg0: 8, arg1: 0)
    let c2: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU32(), arg0: 2, arg1: 0)
    // v3: add (4 + 8) -> nuw + nsw
    let _v3: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU32(), arg0: c4, arg1: c8)
    // v4: or (4 | 8) -> disjoint (bits 2 and 3 don't overlap!)
    let _v4: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opOr(), qualifiers: 0, flags: 0, typeID: SemType.typeU32(), arg0: c4, arg1: c8)
    // v5: lshr (8 >> 2) -> exact (low 2 bits of 8 are zero!)
    let _v5: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opLshr(), qualifiers: 0, flags: 0, typeID: SemType.typeU32(), arg0: c8, arg1: c2)
    // v6: udiv (8 / 4) -> flagNonZero (0 traps!)
    let _v6: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opUdiv(), qualifiers: 0, flags: 0, typeID: SemType.typeU32(), arg0: c8, arg1: c4)
    // v7: zext (4: u32 -> u64) -> nneg
    let _v7: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opZext(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: c4, arg1: 0)
    // v8: loadSpan(len=c8, idx=c4) -> bounds proven (4 < 8) -> gep inbounds!
    let _v8: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opLoadSpan(), qualifiers: 0, flags: 0, typeID: SemType.typeU32(), arg0: c8, arg1: c4)

    var slots: Span<u64> = Span<u64>(stack: 64)
    var penLt: Span<u64> = Span<u64>(stack: 64)
    var penLe: Span<u64> = Span<u64>(stack: 64)
    let _p: u32 = SemVerifyPass.runPass(inout words, instCount: 9, inout slots, penLt, penLe)

    // 1. proofsEnabled = true, isConstantTimeFn = false -> 0 traps, all 6 AX-1 flags emitted!
    var irOpt: Span<u64> = Span<u64>(stack: 128)
    var irOptCnt: Span<u32> = Span<u32>(stack: 1)
    irOptCnt[0] = 0
    let checksOpt: usize = SemLlvmEmit.emitFunctionWithOptions(words, instCount: 9, proofsEnabled: true, isConstantTimeFn: false, inout irOpt, inout irOptCnt)

    // 2. proofsEnabled = false (differential oracle) -> 3 traps (add, udiv, loadSpan) and ZERO irFlags!
    var irOff: Span<u64> = Span<u64>(stack: 256)
    var irOffCnt: Span<u32> = Span<u32>(stack: 1)
    irOffCnt[0] = 0
    let checksOff: usize = SemLlvmEmit.emitFunctionWithOptions(words, instCount: 9, proofsEnabled: false, isConstantTimeFn: false, inout irOff, inout irOffCnt)

    // 3. isConstantTimeFn = true -> ZERO AX-1 opt flags even when proofsEnabled = true!
    var irCt: Span<u64> = Span<u64>(stack: 128)
    var irCtCnt: Span<u32> = Span<u32>(stack: 1)
    irCtCnt[0] = 0
    let _checksCt: usize = SemLlvmEmit.emitFunctionWithOptions(words, instCount: 9, proofsEnabled: true, isConstantTimeFn: true, inout irCt, inout irCtCnt)

    var anyOffFlag: u16 = 0
    for k in 0..(irOffCnt[0] as usize) {
        anyOffFlag = anyOffFlag | SemLlvmEmit.readFlags(irOff, at: k)
    }
    var anyCtFlag: u16 = 0
    for k in 0..(irCtCnt[0] as usize) {
        anyCtFlag = anyCtFlag | SemLlvmEmit.readFlags(irCt, at: k)
    }

    // Verify exact flags on slots 3..8 (c4=0, c8=1, c2=2, add=3, or=4, lshr=5, udiv=6, zext=7, gep=8, load=9)
    let fAdd: u16 = SemLlvmEmit.readFlags(irOpt, at: 3)
    let fOr: u16 = SemLlvmEmit.readFlags(irOpt, at: 4)
    let fLshr: u16 = SemLlvmEmit.readFlags(irOpt, at: 5)
    let fUdiv: u16 = SemLlvmEmit.readFlags(irOpt, at: 6)
    let fZext: u16 = SemLlvmEmit.readFlags(irOpt, at: 7)
    let fGep: u16 = SemLlvmEmit.readFlags(irOpt, at: 8)

    // Verify SemLlvmText formats "add nuw nsw" (11 bytes) and legal !range "!{i8 1, i8 0}" (wrap hi=255 -> 0!)
    var txt: Span<u8> = Span<u8>(stack: 64)
    var tCur: Span<u32> = Span<u32>(stack: 1)
    tCur[0] = 0
    SemLlvmText.formatOpWithFlags(irOpt, at: 3, inout txt, inout tCur)
    let addStrOk: bool = tCur[0] == 11 && txt[0] == 97 && txt[4] == 110 && txt[5] == 117 && txt[8] == 110 && txt[9] == 115

    var rTxt: Span<u8> = Span<u8>(stack: 64)
    var rCur: Span<u32> = Span<u32>(stack: 1)
    rCur[0] = 0
    let rangeOk: bool = SemLlvmText.formatRangeMetadata(lo: 1, hi: 255, bitWidth: 8, inout rTxt, inout rCur)
    // "!{i8 1, i8 0}" = 13 bytes, last 3 bytes: ' ', '0', '}'
    let rangeStrOk: bool = rangeOk && rCur[0] == 13 && rTxt[0] == 33 && rTxt[1] == 123 && rTxt[11] == 48 && rTxt[12] == 125
    // Full-domain [0, 255] on i8 MUST be rejected by formatRangeMetadata!
    let fullRejected: bool = !SemLlvmText.formatRangeMetadata(lo: 0, hi: 255, bitWidth: 8, inout rTxt, inout rCur)

    checksOpt == 0 && checksOff == 3 && anyOffFlag == 0 && anyCtFlag == 0
        && fAdd == (SemLlvmOp.irFlagNuw() | SemLlvmOp.irFlagNsw())
        && fOr == SemLlvmOp.irFlagDisjoint()
        && fLshr == SemLlvmOp.irFlagExact()
        && SemLlvmEmit.readOp(irOpt, at: 6) == SemLlvmOp.udiv() && fUdiv == 0
        && fZext == SemLlvmOp.irFlagNneg()
        && fGep == SemLlvmOp.irFlagInbounds()
        && addStrOk && rangeStrOk && fullRejected
}
