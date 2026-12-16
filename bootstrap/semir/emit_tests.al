/// Pure-`al` integration tests for SH-5 (`SemIR` -> binary LLVM IR, strict C11 Wheeler DDC, and CT/DMP audit).
proven mod bootstrap.semir.emit_tests

use bootstrap.semir.types
use bootstrap.semir.inst
use bootstrap.semir.verify_pass
use bootstrap.semir.emit_ct_audit
use bootstrap.semir.emit_llvm
use bootstrap.semir.emit_c11

test "SH-5 proof-guided LLVM & C11 emitters elide traps when proven and emit traps when unproven" {
    var words: Span<u64> = Span<u64>(stack: 64)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    let c10: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 10, arg1: 0)
    let c20: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 20, arg1: 0)
    let sum: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: c10, arg1: c20)
    let _ret: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opRet(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: sum, arg1: 0)

    // Before SemVerifyPass: unproven opAddChecked MUST emit a runtime trap in both LLVM & C11!
    var irBefore: Span<u64> = Span<u64>(stack: 128)
    var irBeforeCnt: Span<u32> = Span<u32>(stack: 1)
    let checksBeforeLlvm: usize = SemLlvmEmit.emitFunction(words, instCount: cnt[0] as usize, mut irBefore, mut irBeforeCnt)
    var c11Before: Span<u8> = Span<u8>(stack: 256)
    var c11BeforeCur: Span<u32> = Span<u32>(stack: 1)
    let checksBeforeC11: usize = SemC11Emit.emitFunction(words, instCount: cnt[0] as usize, mut c11Before, mut c11BeforeCur)

    // Run 4-tier SemVerifyPass: proves 10 + 20 cannot overflow and promotes flagOverflowProven!
    var absBuf: Span<u64> = Span<u64>(stack: 64)
    var penLt: Span<u64> = Span<u64>(stack: 64)
    var penLe: Span<u64> = Span<u64>(stack: 64)
    let promoted: usize = SemVerifyPass.runPass(mut words, instCount: cnt[0] as usize, mut absBuf, mut penLt, mut penLe)

    // After SemVerifyPass: 0 runtime traps in both LLVM & C11, and binary IR shrinks!
    var irAfter: Span<u64> = Span<u64>(stack: 128)
    var irAfterCnt: Span<u32> = Span<u32>(stack: 1)
    let checksAfterLlvm: usize = SemLlvmEmit.emitFunction(words, instCount: cnt[0] as usize, mut irAfter, mut irAfterCnt)
    var c11After: Span<u8> = Span<u8>(stack: 256)
    var c11AfterCur: Span<u32> = Span<u32>(stack: 1)
    let checksAfterC11: usize = SemC11Emit.emitFunction(words, instCount: cnt[0] as usize, mut c11After, mut c11AfterCur)

    checksBeforeLlvm == 1 && checksBeforeC11 == 1 && promoted >= 1
        && checksAfterLlvm == 0 && checksAfterC11 == 0
        && irAfterCnt[0] < irBeforeCnt[0] && c11AfterCur[0] < c11BeforeCur[0]
}

test "SH-5 CT & Apple Silicon M1/M2 DMP auditor rejects unmasked secret load and >52-bit secret store" {
    var words: Span<u64> = Span<u64>(stack: 64)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    let secQ: u8 = SemType.qualSecret()
    let lenV: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 16, arg1: 0)
    let secIdx: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opParam(), qualifiers: secQ, flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0)
    let badLoad: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opLoadSpan(), qualifiers: secQ, flags: 0, typeID: SemType.typeU64(), arg0: lenV, arg1: secIdx)
    let badStore: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opStoreSpan(), qualifiers: secQ, flags: 0, typeID: SemType.typeU64(), arg0: lenV, arg1: secIdx)

    var dCodes: Span<u32> = Span<u32>(stack: 8)
    var dInsts: Span<u32> = Span<u32>(stack: 8)
    let badErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: cnt[0] as usize, mut dCodes, mut dInsts)

    // Promote Blade CT mask on badLoad + DMP-safe flag on badStore -> audit must now report 0 violations!
    let _m1: bool = SemInstBuf.markFlags(mut words, id: badLoad, addFlags: SemOp.flagCtMasked())
    let _m2: bool = SemInstBuf.markFlags(mut words, id: badStore, addFlags: SemOp.flagDmpSafe())
    let goodErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: cnt[0] as usize, mut dCodes, mut dInsts)

    badErrs == 2 && dCodes[0] == SemCtDmpAudit.diagUnmaskedSecretLoad()
        && dCodes[1] == SemCtDmpAudit.diagUnsafeDmpSecretStore() && goodErrs == 0
}

test "SH-5 RT-Fix: secret-indexed opStoreSpan caught, unproven opStoreSpan traps, C11 putVreg has no mod-1000 collision" {
    var words: Span<u64> = Span<u64>(stack: 64)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    let secQ: u8 = SemType.qualSecret()
    let secIdx: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opParam(), qualifiers: secQ, flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0)
    let pubVal: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: 7, arg1: 0)
    let badSecStore: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opStoreSpan(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: secIdx, arg1: pubVal)
    let _subUnp: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opSubChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: secIdx, arg1: pubVal)

    var dCodes: Span<u32> = Span<u32>(stack: 8)
    var dInsts: Span<u32> = Span<u32>(stack: 8)
    let secStoreErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: cnt[0] as usize, mut dCodes, mut dInsts)

    var irOut: Span<u64> = Span<u64>(stack: 128)
    var irCnt: Span<u32> = Span<u32>(stack: 1)
    let llvmChecks: usize = SemLlvmEmit.emitFunction(words, instCount: cnt[0] as usize, mut irOut, mut irCnt)

    var c11A: Span<u8> = Span<u8>(stack: 32)
    var c11ACur: Span<u32> = Span<u32>(stack: 1)
    SemC11Emit.putVreg(mut c11A, mut c11ACur, 1000)

    var c11Fn: Span<u8> = Span<u8>(stack: 256)
    var c11FnCur: Span<u32> = Span<u32>(stack: 1)
    let c11Checks: usize = SemC11Emit.emitFunction(words, instCount: cnt[0] as usize, mut c11Fn, mut c11FnCur)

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
        mut words, mut cnt, op: SemOp.opParam(), qualifiers: SemType.qualSecret(),
        flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0
    )
    let pubC: u32 = SemInstBuf.append(
        mut words, mut cnt, op: SemOp.opConst(), qualifiers: 0,
        flags: 0, typeID: SemType.typeU64(), arg0: 1, arg1: 0
    )
    // v2: secret-qualified inst with forged flagNuw
    let _v2: u32 = SemInstBuf.append(
        mut words, mut cnt, op: SemOp.opAddChecked(), qualifiers: SemType.qualSecret(),
        flags: SemOp.flagNuw(), typeID: SemType.typeU64(), arg0: pubC, arg1: pubC
    )
    // v3: public-qualified inst taking SECRET operand secP (no flag on v3 itself)
    let v3: u32 = SemInstBuf.append(
        mut words, mut cnt, op: SemOp.opAddChecked(), qualifiers: 0,
        flags: 0, typeID: SemType.typeU64(), arg0: secP, arg1: pubC
    )
    // v4: 2-hop transitively secret inst with forged flagNuw!
    let _v4: u32 = SemInstBuf.append(
        mut words, mut cnt, op: SemOp.opAddChecked(), qualifiers: 0,
        flags: SemOp.flagNuw(), typeID: SemType.typeU64(), arg0: v3, arg1: pubC
    )
    // v5: pure public inst with flagDisjoint (valid in non-CT fn, rejected in CT fn!)
    let _v5: u32 = SemInstBuf.append(
        mut words, mut cnt, op: SemOp.opOr(), qualifiers: 0,
        flags: SemOp.flagDisjoint(), typeID: SemType.typeU64(), arg0: pubC, arg1: pubC
    )
    let secErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: 6, mut dCodes, mut dInsts)
    let ctErrs: usize = SemCtDmpAudit.auditFunctionWithCt(words, instCount: 6, isConstantTimeFn: true, mut dCodes, mut dInsts)
    secErrs == 2 && ctErrs == 3
        && dCodes[0] == SemCtDmpAudit.diagSecretProofOpt()
        && dCodes[1] == SemCtDmpAudit.diagSecretProofOpt()
        && dCodes[2] == SemCtDmpAudit.diagSecretProofOpt()
}
