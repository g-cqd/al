/// Wave 64 (`t950`, `BSOTA-47 W64-G`) — Alive2-Style SMT Bitvector Translation Validation Fortress (`proven mod`).
///
/// Proves BOTH positive refinement proofs AND fail-closed adversarial mutant rejections directly against the
/// verified SAT/RUP TCB (`TcbSatCore`, `TcbRupCore`) and the unified `SemIR v2` pipeline (`AegraphOpt`,
/// `SemVerifyPass`, `SemIrVerifier`, `SemToLlvm`, `SemC11Emit`):
///
/// 1. **Positive Refinement Proofs:**
///    - All 14 `AegraphOpt` algebraic rewrite rules certified end-to-end via `AegraphOpt.certifyAllRules()`
///      (Tseitin CNF + `TcbRupCore` RUP UNSAT + 64-bit BV proofs) plus `TcbSatCore.proveXorInvolutionCertified()`.
///    - `SemVerifyPass` PCO overflow elision (`flagOverflowProven | flagProofProvenance`) verified sound on
///      bounded `a + b` (`0 <= a, b <= 1000`), lowering to `add nsw`/`nuw` in `SemToLlvm` and check-free add in `SemC11Emit`.
///    - `SemVerifyPass` + `AegraphOpt` + `SemToLlvm` `constant_time` firewall: `isConstantTime == true` NEVER
///      receives `flagOverflowProven`/`nsw` promotion OR `AegraphOpt` algebraic folding.
///
/// 2. **Negative Unsound Mutant Rejections (Fail-Closed):**
///    - Forged `flagOverflowProven` WITHOUT `flagProofProvenance` is REJECTED by `SemIrVerifier.verifyFunction`,
///      refused `nsw`/`nuw` by `SemToLlvm`, and forced to checked `al_ck_sadd`/`al_ck_uadd` by `SemC11Emit`.
///    - Unsound algebraic mutant rewrites (`x & y == x | y` and `x ^ 1 == x`, encoded via Tseitin CNF) MUST
///      return SAT counterexample (`TcbSatCore.solveWithRUP == 1`, NEVER false UNSAT!).
///    - Forged RUP proof claiming UNSAT for an invalid algebraic identity MUST be rejected by `TcbRupCore.verifyRUPProof`!
proven mod compiler.tests.t_bsota47_tv_smt_refinement

use compiler.semir.aegraph_opt
use compiler.semir.emit_c11
use compiler.semir.emit_llvm
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_ir
use compiler.semir.verify_pass
use compiler.tcb.rup_core
use compiler.tcb.sat_core
use compiler.tcb.verdict

private fun bufContains(_ buf: Span<u8>, len: usize, _ needle: Span<u8>) -> bool
spec { effects no_alloc, no_recursion } {
    if needle.count == 0 || needle.count > len || len > buf.count { return false }
    let lim: usize = len -% needle.count +% 1
    for i in 0..lim {
        var ok = true
        for j in 0..needle.count { if buf[i +% j] != needle[j] { ok = false } }
        if ok { return true }
    }
    false
}

private fun pushClause2(cnf: inout Span<u32>, n: inout Span<u32>, a: u32, b: u32)
spec { effects no_alloc, no_recursion } {
    let p = n[0] as usize
    if p +% 3 <= cnf.count {
        cnf[p] = a
        cnf[p +% 1] = b
        cnf[p +% 2] = 0
        n[0] = (p +% 3) as u32
    }
}

private fun pushClause3(cnf: inout Span<u32>, n: inout Span<u32>, a: u32, b: u32, c: u32)
spec { effects no_alloc, no_recursion } {
    let p = n[0] as usize
    if p +% 4 <= cnf.count {
        cnf[p] = a
        cnf[p +% 1] = b
        cnf[p +% 2] = c
        cnf[p +% 3] = 0
        n[0] = (p +% 4) as u32
    }
}

private fun encAnd(cnf: inout Span<u32>, n: inout Span<u32>, a: u32, b: u32, dst: u32)
spec { effects no_alloc, no_recursion } {
    let pa: u32 = a << 1
    let na: u32 = pa | 1
    let pb: u32 = b << 1
    let nb: u32 = pb | 1
    let po: u32 = dst << 1
    let no: u32 = po | 1
    pushClause2(&cnf, &n, no, pa)
    pushClause2(&cnf, &n, no, pb)
    pushClause3(&cnf, &n, po, na, nb)
}

private fun encOr(cnf: inout Span<u32>, n: inout Span<u32>, a: u32, b: u32, dst: u32)
spec { effects no_alloc, no_recursion } {
    let pa: u32 = a << 1
    let na: u32 = pa | 1
    let pb: u32 = b << 1
    let nb: u32 = pb | 1
    let po: u32 = dst << 1
    let no: u32 = po | 1
    pushClause2(&cnf, &n, po, na)
    pushClause2(&cnf, &n, po, nb)
    pushClause3(&cnf, &n, no, pa, pb)
}

suite "Wave 64 (t950) Alive2-Style SMT Bitvector Translation Validation Fortress" {
    test "1. Positive TV: all 18 AegraphOpt rules & 64-bit XOR involution RUP-certified by TCB" {
        expect(AegraphOpt.certifyAllRules())
        for rid in 1..(AegraphOpt.ruleCount() +% 1) {
            expect(AegraphOpt.verifyRewriteRuleSmt(ruleId: rid))
        }
        expect(!AegraphOpt.verifyRewriteRuleSmt(ruleId: 0))
        expect(!AegraphOpt.verifyRewriteRuleSmt(ruleId: 99))
        expect(TcbSatCore.proveXorInvolutionCertified())
    }

    test "2. Positive TV: proven bounded a+b earns provenance nsw/nuw in LLVM & check-free add in C11; CT firewall blocks both" {
        // Function: v0 = const 400 (i64), v1 = const 600 (i64), v2 = opAddChecked(v0, v1), v3 = opRet(v2)
        var words = Span<u64>(stack: 16)
        var cnt = Span<u32>(stack: 1)
        var blocks = Span<u64>(stack: 2)
        var edgeArgs = Span<u32>(stack: 2)
        var proofProv = Span<u32>(stack: 8)
        var diag = Span<u32>(stack: 2)

        let v0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 400)
        let v1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 600)
        let v2: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: v0, arg1: v1)
        let _v3: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: v2, arg1: 0)
        blocks[0] = SemInstBuf.packBlock(startInst: 0, instCount: cnt[0])

        var slots = Span<u64>(stack: 32)
        var lt = Span<u64>(stack: 64)
        var le = Span<u64>(stack: 64)
        let promoted: u32 = SemVerifyPass.runPass(&words, instCount: cnt[0] as usize, &slots, lt, le)
        let f2: u16 = SemInstBuf.unpackFlags(words[(v2 as usize) << 1])
        expect(promoted >= 1 && (f2 & SemOp.flagOverflowProven) != 0 && (f2 & SemOp.flagProofProvenance) != 0)
        proofProv[v2 as usize] = 1

        // SemIrVerifier accepts authentic provenance!
        expect(SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 1, edgeArgs, proofProv, &diag) == 0)

        // SemToLlvm emits `add nsw` for proven non-CT add
        var llBuf = Span<u8>(stack: 1024)
        var llCur = Span<u32>(stack: 1)
        var counts = Span<u32>(stack: 3)
        counts[0] = cnt[0]
        counts[1] = 1
        counts[2] = 0
        let llProven: usize = SemToLlvm.emitCfgBody(words, blocks, edgeArgs, counts, isConstantTime: false, &llBuf, &llCur)
        expect(llProven >= 1 && bufContains(llBuf, len: llCur[0] as usize, b"add nsw"))

        // SemC11Emit emits check-free add (0 checked calls!)
        var cBuf = Span<u8>(stack: 1024)
        var cCur = Span<u32>(stack: 1)
        let cChecked: usize = SemC11Emit.emitCfgBody(words, blocks, edgeArgs, counts, &cBuf, &cCur)
        expect(cChecked == 0 && !bufContains(cBuf, len: cCur[0] as usize, b"al_ck_sadd"))

        // CT Firewall: `isConstantTime == true` NEVER promotes overflow flags, NEVER folds via AegraphOpt, NEVER emits nsw!
        var ctWords = Span<u64>(stack: 16)
        var ctCnt = Span<u32>(stack: 1)
        let c0: u32 = SemInstBuf.append(&ctWords, &ctCnt, op: SemOp.opConst, qualifiers: SemType.qualSecret, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 400)
        let c1: u32 = SemInstBuf.append(&ctWords, &ctCnt, op: SemOp.opConst, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
        let c2: u32 = SemInstBuf.append(&ctWords, &ctCnt, op: SemOp.opAddChecked, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: c0, arg1: c1)
        let _c3: u32 = SemInstBuf.append(&ctWords, &ctCnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: c2, arg1: 0)
        let ctProm: u32 = SemVerifyPass.runPassWithCt(&ctWords, instCount: ctCnt[0] as usize, isConstantTimeFn: true, &slots, lt, le)
        let ctF2: u16 = SemInstBuf.unpackFlags(ctWords[(c2 as usize) << 1])
        expect(ctProm >= 1 && (ctF2 & SemOp.flagProofOptMask) == 0)
        expect(AegraphOpt.optimizeFlat(&ctWords, nInst: ctCnt[0] as usize, isConstantTimeFn: true) == 0)
        llCur[0] = 0
        let ctLlProven: usize = SemToLlvm.emitCfgBody(words, blocks, edgeArgs, counts, isConstantTime: true, &llBuf, &llCur)
        expect(ctLlProven == 0 && !bufContains(llBuf, len: llCur[0] as usize, b"add nsw"))
    }

    test "3. Negative TV Mutant: forged flagOverflowProven without flagProofProvenance fails closed in Verifier, LLVM & C11" {
        var words = Span<u64>(stack: 16)
        var cnt = Span<u32>(stack: 1)
        var blocks = Span<u64>(stack: 2)
        var edgeArgs = Span<u32>(stack: 2)
        var proofProv = Span<u32>(stack: 8)
        var diag = Span<u32>(stack: 2)

        let p0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 0, arg1: 0)
        let p1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opParam, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: 1, arg1: 0)
        // FORGED: sets flagOverflowProven WITHOUT flagProofProvenance (and proofProv[2] == 0)!
        let addForged: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked, qualifiers: 0, flags: SemOp.flagOverflowProven | SemOp.flagNsw, typeID: SemType.typeI64, arg0: p0, arg1: p1)
        let _ret: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet, qualifiers: 0, flags: 0, typeID: SemType.typeI64, arg0: addForged, arg1: 0)
        blocks[0] = SemInstBuf.packBlock(startInst: 0, instCount: cnt[0])

        // 1. SemIrVerifier MUST reject forged flagOverflowProven with diagUnprovenFlag!
        let vErr: u32 = SemIrVerifier.verifyFunction(words, nInst: cnt[0] as usize, blocks, blockCount: 1, edgeArgs, proofProv, &diag)
        expect(vErr != 0 && diag[1] == addForged)

        // 2. Even if forced into backends, SemToLlvm MUST refuse `add nsw`!
        var llBuf = Span<u8>(stack: 1024)
        var llCur = Span<u32>(stack: 1)
        var counts = Span<u32>(stack: 3)
        counts[0] = cnt[0]
        counts[1] = 1
        counts[2] = 0
        let llProv: usize = SemToLlvm.emitCfgBody(words, blocks, edgeArgs, counts, isConstantTime: false, &llBuf, &llCur)
        expect(llProv == 0 && !bufContains(llBuf, len: llCur[0] as usize, b"add nsw"))

        // 3. SemC11Emit MUST refuse check elision and emit checked `al_ck_sadd`!
        var cBuf = Span<u8>(stack: 1024)
        var cCur = Span<u32>(stack: 1)
        let cChecked: usize = SemC11Emit.emitCfgBody(words, blocks, edgeArgs, counts, &cBuf, &cCur)
        expect(cChecked >= 1 && bufContains(cBuf, len: cCur[0] as usize, b"al_ck_sadd"))
    }

    test "4. Negative SMT/RUP Mutant: invalid rewrites return SAT counterexamples and forged RUP proofs are rejected" {
        // Mutant A: claim `(a & b) == (a | b)` -> negate as `(a & b) ^ (a | b) == 1` -> MUST be SAT (refuted = 1)!
        var cnfA = Span<u32>(stack: 128)
        var cnA = Span<u32>(stack: 2)
        encAnd(&cnfA, &cnA, a: 1, b: 2, dst: 3)
        encOr(&cnfA, &cnA, a: 1, b: 2, dst: 4)
        TcbSatCore.encXor(&cnfA, &cnA, a: 3, b: 4, dst: 5)
        let pA = cnA[0] as usize
        cnfA[pA] = 10
        cnfA[pA +% 1] = 0
        cnA[0] = (pA +% 2) as u32
        var proofA = Span<u32>(stack: 128)
        var plenA = Span<u32>(stack: 2)
        let resA: u32 = TcbSatCore.solveWithRUP(cnfA, cnfLength: cnA[0] as usize, numberVariables: 5, &proofA, &plenA)
        expect(resA == TcbVerdict.refuted)

        // Mutant B: claim `(x ^ 1) == x` (unsound mutant of `x + 1 == x` at bit 0) -> negate `(x ^ 1) ^ x == 1` -> MUST be SAT (refuted = 1)!
        var cnfB = Span<u32>(stack: 128)
        var cnB = Span<u32>(stack: 2)
        // Force var 2 = 1 (literal 4), var 3 = x ^ 1, var 4 = var 3 ^ x, assert var 4 == 1 (literal 8)
        cnfB[0] = 4
        cnfB[1] = 0
        cnB[0] = 2
        TcbSatCore.encXor(&cnfB, &cnB, a: 1, b: 2, dst: 3)
        TcbSatCore.encXor(&cnfB, &cnB, a: 3, b: 1, dst: 4)
        let pB = cnB[0] as usize
        cnfB[pB] = 8
        cnfB[pB +% 1] = 0
        cnB[0] = (pB +% 2) as u32
        var proofB = Span<u32>(stack: 128)
        var plenB = Span<u32>(stack: 2)
        let resB: u32 = TcbSatCore.solveWithRUP(cnfB, cnfLength: cnB[0] as usize, numberVariables: 4, &proofB, &plenB)
        expect(resB == TcbVerdict.refuted)

        // Mutant C: forged RUP proof claiming empty clause `0` on satisfiable Mutant A CNF MUST be REJECTED by TcbRupCore!
        var forgedProof = Span<u32>(stack: 8)
        forgedProof[0] = 2
        forgedProof[1] = 0
        forgedProof[2] = 0
        expect(!TcbRupCore.verifyRUPProof(&cnfA, origLength: cnA[0] as usize, forgedProof, proofLength: 3, numberVariables: 5))
    }
}
