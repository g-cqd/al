/// `al` integration tests for SemIR (strict C11 Wheeler DDC emission and CT/DMP audit).
proven mod compiler.semir.emit_tests

use compiler.semir.emit_c11
use compiler.semir.emit_ct_audit
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_pass

test "SemIR proof-guided C11 emitter elides traps when proven and emits traps when unproven" {
    var words = Span<u64>(stack: 64)
    var cnt = Span<u32>(stack: 1)
    let c10: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 10, arg1: 0)
    let c20: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 20, arg1: 0)
    let sum: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: c10, arg1: c20)
    let _ret: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: sum, arg1: 0)

    // Before SemVerifyPass: unproven opAddChecked MUST emit a runtime trap in C11.
    var c11Before = Span<u8>(stack: 256)
    var c11BeforeCur = Span<u32>(stack: 1)
    let checksBeforeC11: usize = SemC11Emit.emitFunction(words, instCount: cnt[0] as usize, &c11Before, &c11BeforeCur)

    // Run 4-tier SemVerifyPass: proves 10 + 20 cannot overflow and promotes flagOverflowProven.
    var absBuf = Span<u64>(stack: 64)
    var penLt = Span<u64>(stack: 64)
    var penLe = Span<u64>(stack: 64)
    let promoted: usize = SemVerifyPass.runPass(&words, instCount: cnt[0] as usize, &absBuf, &penLt, &penLe)

    // After SemVerifyPass: 0 runtime traps in C11, and emitted C11 shrinks.
    var c11After = Span<u8>(stack: 256)
    var c11AfterCur = Span<u32>(stack: 1)
    let checksAfterC11: usize = SemC11Emit.emitFunction(words, instCount: cnt[0] as usize, &c11After, &c11AfterCur)

    expect(checksBeforeC11 == 1)
    expect(promoted >= 1)
    expect(checksAfterC11 == 0)
    expect(c11AfterCur[0] < c11BeforeCur[0])
}

test "SemIR CT & Apple Silicon M1/M2 DMP auditor rejects unmasked secret load and >52-bit secret store" {
    var words = Span<u64>(stack: 64)
    var cnt = Span<u32>(stack: 1)
    let secQ: u8 = SemType.qualSecret
    let lenV: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: 16, arg1: 0)
    let secIdx: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: secQ, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let badLoad: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opLoadSpan, qualifiers: secQ, flags: 0, typeID: SemType.typeU64, arg0: lenV, arg1: secIdx)
    let badStore: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opStoreSpan, qualifiers: secQ, flags: 0, typeID: SemType.typeU64, arg0: lenV, arg1: secIdx)

    var dCodes = Span<u32>(stack: 8)
    var dInsts = Span<u32>(stack: 8)
    let badErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: cnt[0] as usize, &dCodes, &dInsts)

    // Promote Blade CT mask on badLoad + DMP-safe flag on badStore -> audit must now report 0 violations.
    let _m1: bool = SemInstBuf.markFlags(&words, id: badLoad, addFlags: SemOp.flagCtMasked)
    let _m2: bool = SemInstBuf.markFlags(&words, id: badStore, addFlags: SemOp.flagDmpSafe)
    let goodErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: cnt[0] as usize, &dCodes, &dInsts)

    expect(badErrs == 2)
    expect(dCodes[0] == SemCtDmpAudit.diagUnmaskedSecretLoad)
    expect(dCodes[1] == SemCtDmpAudit.diagUnsafeDmpSecretStore)
    expect(goodErrs == 0)
}

test "SemIR RT-Fix: secret-indexed opStoreSpan caught, unproven opStoreSpan traps, C11 putVreg has no mod-1000 collision" {
    var words = Span<u64>(stack: 64)
    var cnt = Span<u32>(stack: 1)
    let secQ: u8 = SemType.qualSecret
    let secIdx: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: secQ, flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0)
    let pubVal: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeU8, arg0: 7, arg1: 0)
    let badSecStore: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opStoreSpan, qualifiers: 0, flags: 0, typeID: SemType.typeU8, arg0: secIdx, arg1: pubVal)
    let _subUnp: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opSubChecked, qualifiers: 0, flags: 0, typeID: SemType.typeU64, arg0: secIdx, arg1: pubVal)

    var dCodes = Span<u32>(stack: 8)
    var dInsts = Span<u32>(stack: 8)
    let secStoreErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: cnt[0] as usize, &dCodes, &dInsts)

    var c11A = Span<u8>(stack: 32)
    var c11ACur = Span<u32>(stack: 1)
    SemC11Emit.putVreg(&c11A, &c11ACur, 1000)

    var c11Fn = Span<u8>(stack: 256)
    var c11FnCur = Span<u32>(stack: 1)
    let c11Checks: usize = SemC11Emit.emitFunction(words, instCount: cnt[0] as usize, &c11Fn, &c11FnCur)

    expect(secStoreErrs == 1)
    expect(dCodes[0] == SemCtDmpAudit.diagUnmaskedSecretLoad)
    expect(badSecStore == 2)
    expect(c11Checks == 2)
    expect(c11ACur[0] == 5)
    expect(c11A[0] == 118)
    expect(c11A[1] == 49)
    expect(c11A[4] == 48)
    expect(c11FnCur[0] > 0)
}

test "AX-1 R7 & RT-AX-1A HIGH-2: SemCtDmpAudit rejects proof-opt flag on secret inst, secret operand, OR CT fn" {
    var words = Span<u64>(stack: 16)
    var cnt = Span<u32>(stack: 1)
    var dCodes = Span<u32>(stack: 8)
    var dInsts = Span<u32>(stack: 8)
    cnt[0] = 0
    let secP: u32 = SemInstBuf.append(
        &words, &cnt, op: SemOp.opParam, qualifiers: SemType.qualSecret,
        flags: 0, typeID: SemType.typeU64, arg0: 0, arg1: 0
    )
    let pubC: u32 = SemInstBuf.append(
        &words, &cnt, op: SemOp.opConst, qualifiers: 0,
        flags: 0, typeID: SemType.typeU64, arg0: 1, arg1: 0
    )
    // v2: secret-qualified inst with forged flagNuw
    let _v2: u32 = SemInstBuf.append(
        &words, &cnt, op: SemOp.opAddChecked, qualifiers: SemType.qualSecret,
        flags: SemOp.flagNuw, typeID: SemType.typeU64, arg0: pubC, arg1: pubC
    )
    // v3: public-qualified inst taking SECRET operand secP (no flag on v3 itself)
    let v3: u32 = SemInstBuf.append(
        &words, &cnt, op: SemOp.opAddChecked, qualifiers: 0,
        flags: 0, typeID: SemType.typeU64, arg0: secP, arg1: pubC
    )
    // v4: 2-hop transitively secret inst with forged flagNuw.
    let _v4: u32 = SemInstBuf.append(
        &words, &cnt, op: SemOp.opAddChecked, qualifiers: 0,
        flags: SemOp.flagNuw, typeID: SemType.typeU64, arg0: v3, arg1: pubC
    )
    // v5: pure public inst with flagDisjoint (valid in non-CT fn, rejected in CT fn)
    let _v5: u32 = SemInstBuf.append(
        &words, &cnt, op: SemOp.opOr, qualifiers: 0,
        flags: SemOp.flagDisjoint, typeID: SemType.typeU64, arg0: pubC, arg1: pubC
    )
    let secErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: 6, &dCodes, &dInsts)
    let ctErrs: usize = SemCtDmpAudit.auditFunctionWithCt(words, instCount: 6, isConstantTimeFn: true, &dCodes, &dInsts)
    expect(secErrs == 2)
    expect(ctErrs == 3)
    expect(dCodes[0] == SemCtDmpAudit.diagSecretProofOpt)
    expect(dCodes[1] == SemCtDmpAudit.diagSecretProofOpt)
    expect(dCodes[2] == SemCtDmpAudit.diagSecretProofOpt)
}
