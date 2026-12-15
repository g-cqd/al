/// Formally verified pure-`al` test suite for `SH-4` 4-tier `SemIR` verifier (`proven`).
proven mod bootstrap.semir.verify_tests

use bootstrap.semir.types
use bootstrap.semir.inst
use bootstrap.semir.verify_tnum
use bootstrap.semir.verify_pentagon
use bootstrap.semir.verify_lrat
use bootstrap.semir.verify_pass

/// Verifies CGO 2022 `tnumAdd`/`tnumSub` alignment preservation, `tnumMeet` empty detection, and narrowing.
pub fun testTnumDomain() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var slots: Span<u64> = StackBuf.alloc_u64(32)
    // Slot 0: 16-byte aligned unknown in [16, 256] -> value = 0, mask = 0x1F0 (low 4 bits known 0!)
    SemTnum.store(mut slots, at: 0, lo: 16, hi: 256, value: 0, mask: 0x1F0)
    // Slot 1: constant 16
    SemTnum.storeConst(mut slots, at: 1, 16)
    // Slot 2 = slot0 + slot1 -> low 4 bits MUST still be known 0 (`(val | mask) & 15 == 0`) & no overflow!
    SemTnum.tnumAdd(mut slots, dst: 2, a: 0, b: 1)
    let addAligned: bool = ((slots[10] | slots[11]) & 15) == 0 && slots[8] == 32 && slots[9] == 272
    let addSafe: bool = SemTnum.mustBeAddNoOverflow(slots, a: 0, b: 1)

    // Slot 3 = slot2 - slot1 -> still 16-byte aligned and guaranteed no underflow!
    SemTnum.tnumSub(mut slots, dst: 3, a: 2, b: 1)
    let subAligned: bool = ((slots[14] | slots[15]) & 15) == 0 && SemTnum.mustBeSubNoUnderflow(slots, a: 2, b: 1)

    // Disjoint meet: [0, 10] with even bits vs odd constant 5 -> empty!
    SemTnum.store(mut slots, at: 4, lo: 0, hi: 10, value: 0, mask: 0xE)
    SemTnum.storeConst(mut slots, at: 5, 5)
    SemTnum.tnumMeet(mut slots, dst: 6, a: 4, b: 5)
    let meetEmpty: bool = SemTnum.isEmpty(lo: slots[24], hi: slots[25], value: slots[26], mask: slots[27])
    let bw: u8 = SemTnum.effectiveBitWidth(lo: 0, hi: 200)
    addAligned && addSafe && subAligned && meetEmpty && bw == 8
}

/// Verifies Tier-1 Pentagon transitive reachability (`i <= j < k <= n ==> i < n`) and non-implication soundness.
pub fun testPentagonGraph() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var ltRows: Span<u64> = StackBuf.alloc_u64(64)
    var leRows: Span<u64> = StackBuf.alloc_u64(64)
    SemPentagon.clear(mut ltRows, mut leRows)

    // Chain: 0 <= 1, 1 < 2, 2 <= 3
    SemPentagon.addLe(mut leRows, a: 0, b: 1)
    SemPentagon.addLt(mut ltRows, mut leRows, a: 1, b: 2)
    SemPentagon.addLe(mut leRows, a: 2, b: 3)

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
    var cnf: Span<u32> = StackBuf.alloc_u32(32)
    var offsets: Span<u32> = StackBuf.alloc_u32(16)
    for k in 0..16 { offsets[k] = 0xFFFF_FFFF }
    cnf[0] = 2
    cnf[1] = 0
    offsets[1] = 0
    cnf[2] = 3
    cnf[3] = 0
    offsets[2] = 2

    // Valid LRAT proof: step cid=3, empty clause [], hints [1, 2, 0] -> [3, 0, 1, 2, 0]
    var validProof: Span<u32> = StackBuf.alloc_u32(8)
    validProof[0] = 3
    validProof[1] = 0
    validProof[2] = 1
    validProof[3] = 2
    validProof[4] = 0
    let accepted: bool = SemLratChecker.verifyLratProof(
        mut cnf, origCnfLength: 4, mut offsets, validProof, proofLength: 5, numVariables: 2
    )

    // Forged proof with only hint [1] (does NOT conflict!) -> MUST be rejected!
    var badProof: Span<u32> = StackBuf.alloc_u32(8)
    badProof[0] = 3
    badProof[1] = 0
    badProof[2] = 1
    badProof[3] = 0
    let rejected: bool = !SemLratChecker.verifyLratProof(
        mut cnf, origCnfLength: 4, mut offsets, badProof, proofLength: 4, numVariables: 2
    )
    accepted && rejected
}

/// Verifies `SemVerifyPass` promotes `flagOverflowProven`, `flagBoundsProven`, and `flagDmpSafe` on `SemInstBuf`.
pub fun testVerifyPassPromotion() -> bool
spec {
    effects no_alloc, no_recursion
} {
    var words: Span<u64> = StackBuf.alloc_u64(32)
    var cnt: Span<u32> = StackBuf.alloc_u32(2)
    var slots: Span<u64> = StackBuf.alloc_u64(64)
    var ltRows: Span<u64> = StackBuf.alloc_u64(64)
    var leRows: Span<u64> = StackBuf.alloc_u64(64)
    SemPentagon.clear(mut ltRows, mut leRows)
    cnt[0] = 0

    // v0 = const 100, v1 = const 200, v2 = v0 + v1 (checked -> flagOverflowProven!)
    let v0: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 100, arg1: 0)
    let v1: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 200, arg1: 0)
    let v2: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v0, arg1: v1)
    // v3 = param spanLen (unknown), v4 = param idx (unknown, but Pentagon knows v4 < v3!), v5 = loadSpan(v3, v4) -> flagBoundsProven!
    let v3: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeUsize(), arg0: 0, arg1: 0)
    let v4: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeUsize(), arg0: 1, arg1: 0)
    SemTnum.storeUnknown(mut slots, at: v3 as usize)
    SemTnum.storeUnknown(mut slots, at: v4 as usize)
    SemPentagon.addLt(mut ltRows, mut leRows, a: v4 as usize, b: v3 as usize)
    let v5: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opLoadSpan(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: v3, arg1: v4)
    // v6 = secret storeField of v2 (value 300 < 1<<52) -> flagDmpSafe!
    let v6: u32 = SemInstBuf.append(
        mut words, mut cnt, op: SemOp.opStoreField(), qualifiers: SemType.qualSecret(), flags: 0,
        typeID: SemType.typeU64(), arg0: 0, arg1: v2
    )

    let promoted: u32 = SemVerifyPass.runPass(mut words, instCount: 7, mut slots, ltRows, leRows)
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
    var words: Span<u64> = StackBuf.alloc_u64(32)
    var cnt: Span<u32> = StackBuf.alloc_u32(1)
    let p0: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 0, arg1: 0)
    let p1: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opParam(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 1, arg1: 0)
    let addP: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: p0, arg1: p1)
    var slots: Span<u64> = StackBuf.alloc_u64(32)
    var ltRows: Span<u64> = StackBuf.alloc_u64(64)
    var leRows: Span<u64> = StackBuf.alloc_u64(64)
    SemPentagon.clear(mut ltRows, mut leRows)
    let promoted: u32 = SemVerifyPass.runPass(mut words, instCount: cnt[0] as usize, mut slots, ltRows, leRows)
    let addFlags: u16 = SemInstBuf.unpackFlags(SemInstBuf.readWord0(words, id: addP))
    promoted == 0 && (addFlags & SemOp.flagOverflowProven()) == 0
}
