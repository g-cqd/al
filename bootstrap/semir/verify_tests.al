/// Formally verified pure-`al` test suite for `SH-4` 4-tier `SemIR` verifier (`proven`).
proven mod bootstrap.semir.verify_tests

use bootstrap.semir.inst
use bootstrap.semir.types
use bootstrap.semir.verify_facts
use bootstrap.semir.verify_lrat
use bootstrap.semir.verify_pass
use bootstrap.semir.verify_pentagon
use bootstrap.semir.verify_tnum

/// Verifies CGO 2022 `tnumAdd`/`tnumSub` alignment preservation, `tnumMeet` empty detection, and narrowing.
pub fun testTnumDomain() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var slots: Span<u64> = Span<u64>(stack: 32)
    // Slot 0: 16-byte aligned unknown in [16, 256] -> value = 0, mask = 0x1F0 (low 4 bits known 0!)
    SemTnum.store(inout slots, at: 0, lo: 16, hi: 256, value: 0, mask: 0x1F0)
    // Slot 1: constant 16
    SemTnum.storeConst(inout slots, at: 1, 16)
    // Slot 2 = slot0 + slot1 -> low 4 bits MUST still be known 0 (`(val | mask) & 15 == 0`) & no overflow!
    SemTnum.tnumAdd(inout slots, dst: 2, a: 0, b: 1)
    let addAligned: bool = ((slots[10] | slots[11]) & 15) == 0 && slots[8] == 32 && slots[9] == 272
    let addSafe: bool = SemTnum.mustBeAddNoOverflow(slots, a: 0, b: 1)

    // Slot 3 = slot2 - slot1 -> still 16-byte aligned and guaranteed no underflow!
    SemTnum.tnumSub(inout slots, dst: 3, a: 2, b: 1)
    let subAligned: bool = ((slots[14] | slots[15]) & 15) == 0 && SemTnum.mustBeSubNoUnderflow(slots, a: 2, b: 1)

    // Disjoint meet: [0, 10] with even bits vs odd constant 5 -> empty!
    SemTnum.store(inout slots, at: 4, lo: 0, hi: 10, value: 0, mask: 0xE)
    SemTnum.storeConst(inout slots, at: 5, 5)
    SemTnum.tnumMeet(inout slots, dst: 6, a: 4, b: 5)
    let meetEmpty: bool = SemTnum.isEmpty(lo: slots[24], hi: slots[25], value: slots[26], mask: slots[27])
    let bw: u8 = SemTnum.effectiveBitWidth(lo: 0, hi: 200)
    addAligned && addSafe && subAligned && meetEmpty && bw == 8
}

/// Verifies Tier-1 Pentagon transitive reachability (`i <= j < k <= n ==> i < n`) and non-implication soundness.
pub fun testPentagonGraph() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var ltRows: Span<u64> = Span<u64>(stack: 64)
    var leRows: Span<u64> = Span<u64>(stack: 64)
    SemPentagon.clear(inout ltRows, inout leRows)

    // Chain: 0 <= 1, 1 < 2, 2 <= 3
    SemPentagon.addLe(inout leRows, a: 0, b: 1)
    SemPentagon.addLt(inout ltRows, inout leRows, a: 1, b: 2)
    SemPentagon.addLe(inout leRows, a: 2, b: 3)

    let p03: bool = SemPentagon.provesLt(ltRows, leRows, a: 0, b: 3)
    let p02: bool = SemPentagon.provesLt(ltRows, leRows, a: 0, b: 2)
    let p13: bool = SemPentagon.provesLt(ltRows, leRows, a: 1, b: 3)
    let notRev: bool = !SemPentagon.provesLt(ltRows, leRows, a: 3, b: 0)
    let notSame: bool = !SemPentagon.provesLt(ltRows, leRows, a: 0, b: 1)
    let le01: bool = SemPentagon.provesLe(leRows, a: 0, b: 1)
    p03 && p02 && p13 && notRev && notSame && le01
}

/// Verifies O(|P|) LRAT proof checker accepts valid UNSAT proof and rejects forged/invalid hint proof.
pub fun testLratChecker() -> bool
spec {
    effects no_alloc, no_recursion
} {
    // UNSAT CNF: C1 = (x1) [2, 0], C2 = (~x1) [3, 0]
    var cnf: Span<u32> = Span<u32>(stack: 32)
    var offsets: Span<u32> = Span<u32>(stack: 16)
    for k in 0..16 {
        offsets[k] = 0xFFFF_FFFF
    }
    cnf[0] = 2
    cnf[1] = 0
    offsets[1] = 0
    cnf[2] = 3
    cnf[3] = 0
    offsets[2] = 2

    // Valid LRAT proof: step cid=3, empty clause [], hints [1, 2, 0] -> [3, 0, 1, 2, 0]
    var validProof: Span<u32> = Span<u32>(stack: 8)
    validProof[0] = 3
    validProof[1] = 0
    validProof[2] = 1
    validProof[3] = 2
    validProof[4] = 0
    let accepted: bool = SemLratChecker.verifyLratProof(
        inout cnf, origCnfLength: 4, inout offsets, validProof, proofLength: 5, numVariables: 2
    )

    // Forged proof with only hint [1] (does NOT conflict!) -> MUST be rejected!
    var badProof: Span<u32> = Span<u32>(stack: 8)
    badProof[0] = 3
    badProof[1] = 0
    badProof[2] = 1
    badProof[3] = 0
    let rejected: bool = !SemLratChecker.verifyLratProof(
        inout cnf, origCnfLength: 4, inout offsets, badProof, proofLength: 4, numVariables: 2
    )
    accepted && rejected
}

/// Verifies `SemVerifyPass` promotes `flagOverflowProven`, `flagBoundsProven`, and `flagDmpSafe` on `SemInstBuf`.
pub fun testVerifyPassPromotion() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var words: Span<u64> = Span<u64>(stack: 32)
    var cnt: Span<u32> = Span<u32>(stack: 2)
    var slots: Span<u64> = Span<u64>(stack: 64)
    var ltRows: Span<u64> = Span<u64>(stack: 64)
    var leRows: Span<u64> = Span<u64>(stack: 64)
    SemPentagon.clear(inout ltRows, inout leRows)
    cnt[0] = 0

    // v0 = const 100, v1 = const 200, v2 = v0 + v1 (checked -> flagOverflowProven!)
    let v0: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 100, arg1: 0)
    let v1: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 200, arg1: 0)
    let v2: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v0, arg1: v1)
    // v3 = param spanLen (unknown), v4 = param idx (unknown, but Pentagon knows v4 < v3!), v5 = loadSpan(v3, v4) -> flagBoundsProven!
    let v3: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeUsize(), arg0: 0, arg1: 0)
    let v4: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeUsize(), arg0: 1, arg1: 0)
    SemTnum.storeUnknown(inout slots, at: v3 as usize)
    SemTnum.storeUnknown(inout slots, at: v4 as usize)
    SemPentagon.addLt(inout ltRows, inout leRows, a: v4 as usize, b: v3 as usize)
    let v5: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opLoadSpan(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v3, arg1: v4)
    // v6 = secret storeField of v2 (value 300 < 1<<52) -> flagDmpSafe!
    let v6: u32 = SemInstBuf.append(
        inout words, inout cnt, op: SemOp.opStoreField(), qualifiers: SemType.qualSecret(), flags: 0,
        typeID: SemType.typeU64(), arg0: 0, arg1: v2
    )

    let promoted: u32 = SemVerifyPass.runPass(inout words, instCount: 7, inout slots, ltRows, leRows)
    let f2: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v2))
    let f5: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v5))
    let f6: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v6))
    promoted == 3
        && (f2 & SemOp.flagOverflowProven()) != 0
        && (f5 & SemOp.flagBoundsProven()) != 0
        && (f6 & SemOp.flagDmpSafe()) != 0
}

test "SH-4 Verifier Tier-0: CGO 2022 tnumAdd/tnumSub alignment preservation & empty meet" {
    testTnumDomain()
}

test "SH-4 Verifier Tier-1: Pentagon bit-parallel transitive reachability & soundness" {
    testPentagonGraph()
}

test "SH-4 Verifier Tier-3: O(|P|) LRAT proof checker accepts valid UNSAT & rejects forged proof" {
    testLratChecker()
}

test "SH-4 Verifier Pass: promotes flagOverflowProven, flagBoundsProven & flagDmpSafe on SemInstBuf" {
    testVerifyPassPromotion()
}

test "RT-3 CRITICAL-5: SemVerifyPass NEVER proves overflow-free on unconstrained opParam + opParam" {
    var words: Span<u64> = Span<u64>(stack: 32)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    let p0: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0)
    let p1: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 1, arg1: 0)
    let addP: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: p0, arg1: p1)
    var slots: Span<u64> = Span<u64>(stack: 32)
    var ltRows: Span<u64> = Span<u64>(stack: 64)
    var leRows: Span<u64> = Span<u64>(stack: 64)
    SemPentagon.clear(inout ltRows, inout leRows)
    let promoted: u32 = SemVerifyPass.runPass(inout words, instCount: cnt[0] as usize, inout slots, ltRows, leRows)
    let addFlags: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: addP))
    promoted == 0 && (addFlags & SemOp.flagOverflowProven()) == 0
}

test "AX-1: SemVerifyPass promotes nuw/nsw/disjoint/exact/nonZero/nneg/align16 & LLVM-legal !range" {
    var words: Span<u64> = Span<u64>(stack: 48)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    var slots: Span<u64> = Span<u64>(stack: 96)
    var ltRows: Span<u64> = Span<u64>(stack: 64)
    var leRows: Span<u64> = Span<u64>(stack: 64)
    SemPentagon.clear(inout ltRows, inout leRows)
    cnt[0] = 0

    // v0 = 0x10 (16, aligned 16, exact >> 4, non-zero, non-neg)
    let v0: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 16, arg1: 0)
    // v1 = 0x03 (disjoint from 0x10!), v2 = 4 (shift amount)
    let v1: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 3, arg1: 0)
    let v2: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 4, arg1: 0)
    // v3 = v0 + v1 -> flagOverflowProven | flagNuw | flagNsw
    let v3: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v0, arg1: v1)
    // v4 = v0 | v1 -> flagDisjoint (0x10 & 0x03 == 0!)
    let v4: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opOr(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v0, arg1: v1)
    // v5 = v0 >> 4 -> flagExact (low 4 bits of 16 are 0!)
    let v5: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opLshr(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v0, arg1: v2)
    // v6 = v0 / v1 -> flagNonZero (v1 == 3 != 0!)
    let v6: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opUdiv(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v0, arg1: v1)
    // v7 = zext(v1) -> flagNneg
    let v7: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opZext(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v1, arg1: 0)
    // v8 = loadSpan(spanLen=v3(19), idx=v0(16)) -> flagBoundsProven (NO flagAlign16 without proven base ptr!)
    let v8: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opLoadSpan(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v3, arg1: v0)
    // v9 = unconstrained param -> must NOT get valid !range (full domain rejected!)
    let v9: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0)

    let _p: u32 = SemVerifyPass.runPass(inout words, instCount: cnt[0] as usize, inout slots, ltRows, leRows)
    var ranges: Span<u64> = Span<u64>(stack: 48)
    let rCnt: u32 = SemVerifyPass.extractRangeTable(words, instCount: cnt[0] as usize, slots, isConstantTimeFn: false, inout ranges)

    let f3: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v3))
    let f4: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v4))
    let f5: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v5))
    let f6: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v6))
    let f7: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v7))
    let f8: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v8))

    (f3 & SemOp.flagNuw()) != 0
        && (f3 & SemOp.flagNsw()) != 0
        && (f4 & SemOp.flagDisjoint()) != 0
        && (f5 & SemOp.flagExact()) != 0
        && (f6 & SemOp.flagNonZero()) != 0
        && (f7 & SemOp.flagNneg()) != 0
        && (f8 & SemOp.flagBoundsProven()) != 0
        && (f8 & SemOp.flagAlign16()) == 0
        && rCnt > 0
        && ranges[(v3 as usize) * 3 + 2] == 1
        && ranges[(v3 as usize) * 3] == 19
        && ranges[(v9 as usize) * 3 + 2] == 0
        && !SemProofFacts.isValidLlvmRange(lo: 0, hi: 0xFFFF_FFFF, bitWidth: 32)
        && !SemProofFacts.isValidLlvmRange(lo: 10, hi: 5, bitWidth: 32)
        && SemProofFacts.llvmRangeUpper(hi: 0xFF, bitWidth: 8) == 0
}

test "RT-AX-1A: narrow u8 overflow, zext i8 200, i32.max+1, i32.min-1 & u8>>10 NEVER promoted" {
    var words: Span<u64> = Span<u64>(stack: 48)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    var slots: Span<u64> = Span<u64>(stack: 96)
    var ltRows: Span<u64> = Span<u64>(stack: 64)
    var leRows: Span<u64> = Span<u64>(stack: 64)
    SemPentagon.clear(inout ltRows, inout leRows)
    cnt[0] = 0

    // 1. u8 200 + 100 overflows u8!
    let c200: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: 200, arg1: 0)
    let c100: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: 100, arg1: 0)
    let addU8: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: c200, arg1: c100)
    // 2. zext i8 200 (-56 signed!) to i64 must NOT get flagNneg!
    let zextNeg: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opZext(), qualifiers: 0, flags: 0, typeID: SemType.typeI64(), arg0: c200, arg1: 0)
    // 3. i32 0x7FFF_FFFF + 1 overflows signed i32!
    let i32Max: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeI32(), arg0: 0x7FFF_FFFF, arg1: 0)
    let c1: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeI32(), arg0: 1, arg1: 0)
    let addI32: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeI32(), arg0: i32Max, arg1: c1)
    // 4. i32 0x8000_0000 - 1 underflows signed i32!
    let i32Min: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeI32(), arg0: 0x8000_0000, arg1: 0)
    let subI32: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opSubChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeI32(), arg0: i32Min, arg1: c1)
    // 5. u8 0 >> 10 oversized shift must NOT get flagExact!
    let c0u8: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: 0, arg1: 0)
    let c10u8: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: 10, arg1: 0)
    let shrU8: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opLshr(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: c0u8, arg1: c10u8)

    let promoted: u32 = SemVerifyPass.runPass(inout words, instCount: cnt[0] as usize, inout slots, ltRows, leRows)
    let fAddU8: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: addU8))
    let fZext: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: zextNeg))
    let fAddI32: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: addI32))
    let fSubI32: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: subI32))
    let fShrU8: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: shrU8))
    promoted == 0 && fAddU8 == 0 && fZext == 0 && fAddI32 == 0 && fSubI32 == 0 && fShrU8 == 0
}

test "RT-AX-1A (thread-11): u8 wrap->0 div, u8 200*2 mul, secret-operand !range & opStoreField(fieldIdx>=instCount)" {
    var words: Span<u64> = Span<u64>(stack: 48)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    var slots: Span<u64> = Span<u64>(stack: 96)
    var ltRows: Span<u64> = Span<u64>(stack: 64)
    var leRows: Span<u64> = Span<u64>(stack: 64)
    SemPentagon.clear(inout ltRows, inout leRows)
    cnt[0] = 0

    // 1. u8(200) +% u8(56) == 0 -> opUdiv MUST NOT get flagNonZero!
    let c200: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: 200, arg1: 0)
    let c56: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: 56, arg1: 0)
    let wrapZero: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddWrap(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: c200, arg1: c56)
    let divZero: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opUdiv(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: c200, arg1: wrapZero)
    // 2. u8(200) * u8(2) == 400 overflows u8 -> MUST NOT get flagOverflowProven | flagNuw!
    let c2: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: 2, arg1: 0)
    let mulU8: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opMulChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU8(), arg0: c200, arg1: c2)
    // 3. Secret operand -> public-qual result -> transitive public-qual result: ZERO proof-opt flags & ZERO !range!
    let sec42: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: SemType.qualSecret(), flags: 0, typeID: SemType.typeU64(), arg0: 42, arg1: 0)
    let pub1: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 1, arg1: 0)
    let addSec: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: sec42, arg1: pub1)
    let addTrans: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: addSec, arg1: pub1)
    // 4. opStoreField with fieldIdx = 99 (>= instCount!) storing DMP-safe secret sec42 MUST still get flagDmpSafe!
    let sf: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opStoreField(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 99, arg1: sec42)

    let _p: u32 = SemVerifyPass.runPass(inout words, instCount: cnt[0] as usize, inout slots, ltRows, leRows)
    var ranges: Span<u64> = Span<u64>(stack: 48)
    let _rc: u32 = SemVerifyPass.extractRangeTable(words, instCount: cnt[0] as usize, slots, isConstantTimeFn: false, inout ranges)

    let fDiv: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: divZero))
    let fMul: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: mulU8))
    let fAddSec: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: addSec))
    let fAddTrans: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: addTrans))
    let fSf: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: sf))

    slots[(wrapZero as usize) * 4] == 0
        && slots[(wrapZero as usize) * 4 + 1] == 0
        && fDiv == 0
        && fMul == 0
        && (fAddSec & SemOp.flagProofOptMask()) == 0
        && (fAddTrans & SemOp.flagProofOptMask()) == 0
        && ranges[(addSec as usize) * 3 + 2] == 0
        && ranges[(addTrans as usize) * 3 + 2] == 0
        && (fSf & SemOp.flagDmpSafe()) != 0
}

test "AX-1 R7 CT gate: secret & constant_time ops receive ZERO proof-opt flags & zero !range" {
    var words: Span<u64> = Span<u64>(stack: 32)
    var cnt: Span<u32> = Span<u32>(stack: 1)
    var slots: Span<u64> = Span<u64>(stack: 64)
    var ltRows: Span<u64> = Span<u64>(stack: 64)
    var leRows: Span<u64> = Span<u64>(stack: 64)
    SemPentagon.clear(inout ltRows, inout leRows)
    cnt[0] = 0

    let v0: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: SemType.qualSecret(), flags: 0, typeID: SemType.typeU64(), arg0: 16, arg1: 0)
    let v1: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opConst(), qualifiers: SemType.qualSecret(), flags: 0, typeID: SemType.typeU64(), arg0: 3, arg1: 0)
    let v2: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opAddChecked(), qualifiers: SemType.qualSecret(), flags: 0, typeID: SemType.typeU64(), arg0: v0, arg1: v1)
    let v3: u32 = SemInstBuf.append(inout words, inout cnt, op: SemOp.opOr(), qualifiers: SemType.qualSecret(), flags: 0, typeID: SemType.typeU64(), arg0: v0, arg1: v1)

    let _p: u32 = SemVerifyPass.runPassWithCt(inout words, instCount: 4, isConstantTimeFn: true, inout slots, ltRows, leRows)
    var ranges: Span<u64> = Span<u64>(stack: 16)
    let rCnt: u32 = SemVerifyPass.extractRangeTable(words, instCount: 4, slots, isConstantTimeFn: true, inout ranges)
    let f2: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v2))
    let f3: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: v3))
    (f2 & SemOp.flagProofOptMask()) == 0 && (f3 & SemOp.flagProofOptMask()) == 0 && rCnt == 0
}
