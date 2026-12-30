/// Wave 125 (`t1270` / `VRF-T10`) Proof-Gated LLVM Flag Emission Verification Suite (`proven`).
///
/// Verifies end-to-end that `ProofToken` gates LLVM `nuw`/`nsw`/`inbounds`/`exact` emission in
/// `LlvmExprEmit` and `LlvmBinEmit`, blocks forged/uncertified tokens fail-closed, preserves
/// the `constant_time` / DMP firewall, and keeps `LlvmOp.gep` length-aux intact (`0` leaks).
proven mod compiler.tests.t_w125_proof_token_llvm_gating

use compiler.emit.llvm_bin
use compiler.emit.llvm_builder
use compiler.emit.llvm_expr_emit
use compiler.emit.llvm_ir_ty
use compiler.verify.proof_token

private fun mintValidLratToken(mask: u32) -> u64 {
    var cnf: Span<u32> = [2, 0, 3, 0, 0, 0, 0, 0]
    var offs: Span<u32> = [0, 0, 2, 0, 0, 0, 0, 0]
    let validProof: Span<u32> = [3, 0, 1, 2, 0]
    let tok: ProofToken = ProofToken.mintFromLrat(
        desiredMask: mask, isSecretOrCt: false, isSpeculativelyHoisted: false,
        &cnf, origCnfLen: 4, &offs, validProof, proofLen: 5, numVars: 2
    )
    tok.pack()
}

suite "Wave 125 t1270 VRF-T10 — ProofToken Gating of LLVM nuw/nsw/inbounds/exact" {
    test "1. Forged, zero, uncertified, and mismatched-bit ProofTokens are blocked fail-closed" {
        let nuw: u32 = ProofToken.flagNuw
        let nsw: u32 = ProofToken.flagNsw
        let inb: u32 = ProofToken.flagInbounds
        let ex: u32 = ProofToken.flagExact
        expect(!ProofToken.canEmitFlag(token: 0, flag: nuw, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: 0xFFFF_FFFF_FFFF_FFFF, flag: nuw, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: 0x0000_A1F0_C37E_9B2D << 16 | 15, flag: nuw, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: ProofToken.packProvenToken(factMask: 15, certified: false, isSecretOrCt: false), flag: nuw, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: ProofToken.packProvenToken(factMask: 15, certified: true, isSecretOrCt: true), flag: nuw, inConstantTime: false))

        // Valid nuw-only LRAT token permits nuw, but MUST reject nsw/inbounds/exact & combined nuw|nsw!
        let nuwOnly: u64 = mintValidLratToken(mask: nuw)
        expect(ProofToken.canEmitFlag(token: nuwOnly, flag: nuw, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: nuwOnly, flag: nsw, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: nuwOnly, flag: inb, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: nuwOnly, flag: ex, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: nuwOnly, flag: nuw | nsw, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: nuwOnly, flag: 0, inConstantTime: false))
        expect(!ProofToken.canEmitFlag(token: nuwOnly, flag: 16, inConstantTime: false))
    }

    test "2. Valid certified ProofToken permits matching public flags and is strictly BLOCKED in constant_time" {
        let allFlags: u32 = ProofToken.flagNuw | ProofToken.flagNsw | ProofToken.flagInbounds | ProofToken.flagExact
        let fullTok: u64 = mintValidLratToken(mask: allFlags)
        expect(ProofToken.canEmitFlag(token: fullTok, flag: ProofToken.flagNuw, inConstantTime: false))
        expect(ProofToken.canEmitFlag(token: fullTok, flag: ProofToken.flagNsw, inConstantTime: false))
        expect(ProofToken.canEmitFlag(token: fullTok, flag: ProofToken.flagInbounds, inConstantTime: false))
        expect(ProofToken.canEmitFlag(token: fullTok, flag: ProofToken.flagExact, inConstantTime: false))
        expect(ProofToken.gateAuxFlag(token: fullTok, desiredAux: 3, inConstantTime: false) == 3)

        // CT/DMP firewall: even a fully certified LRAT ProofToken MUST return false / 0 inside constant_time!
        expect(!ProofToken.canEmitFlag(token: fullTok, flag: ProofToken.flagNuw, inConstantTime: true))
        expect(!ProofToken.canEmitFlag(token: fullTok, flag: ProofToken.flagNsw, inConstantTime: true))
        expect(!ProofToken.canEmitFlag(token: fullTok, flag: ProofToken.flagInbounds, inConstantTime: true))
        expect(!ProofToken.canEmitFlag(token: fullTok, flag: ProofToken.flagExact, inConstantTime: true))
        expect(ProofToken.gateAuxFlag(token: fullTok, desiredAux: 1, inConstantTime: true) == 0)
        expect(ProofToken.gateAuxFlag(token: fullTok, desiredAux: 3, inConstantTime: true) == 0)
    }

    test "3. LlvmExprEmit.emitProofGatedBinop respects ProofToken & bst[81] constant_time state" {
        var ir = Span<u64>(stack: 64)
        var bst = Span<u32>(stack: 96)
        LlvmBuilder.initialize(&bst)
        let lhs = LlvmVal(reg: 1, ty: LlvmTy.i64)
        let rhs = LlvmVal(reg: 2, ty: LlvmTy.i64)
        let okTok: u64 = mintValidLratToken(mask: ProofToken.flagNuw | ProofToken.flagNsw)

        // Case A: forged token -> aux == 0 (safe wrapping add)
        let idx0 = bst[0] as usize
        _ = LlvmExprEmit.emitProofGatedBinop(LlvmOp.add, lhs, rhs, proofToken: 0x1234_5678, desiredFlag: 3, &ir, &bst)
        expect(ir[idx0 *% 2 +% 1] == 0)

        // Case B: valid certified token on public fn (bst[81] == 0) -> aux == 3 (nuw|nsw)
        let idx1 = bst[0] as usize
        _ = LlvmExprEmit.emitProofGatedBinop(LlvmOp.add, lhs, rhs, proofToken: okTok, desiredFlag: 3, &ir, &bst)
        expect(ir[idx1 *% 2 +% 1] == 3)

        // Case C: valid certified token inside constant_time fn (bst[81] != 0) -> aux == 0 (CT firewall!)
        bst[81] = 1
        let idx2 = bst[0] as usize
        _ = LlvmExprEmit.emitProofGatedBinop(LlvmOp.add, lhs, rhs, proofToken: okTok, desiredFlag: 3, &ir, &bst)
        expect(ir[idx2 *% 2 +% 1] == 0)
    }

    test "4. LlvmBinEmit.gateIrStreamWithProofToken strips unproved/CT flags & preserves GEP length aux" {
        var ir = Span<u64>(stack: 32)
        var bst = Span<u32>(stack: 96)
        LlvmBuilder.initialize(&bst)
        // Emit: 0: add nuw(1), 1: mul nsw(2), 2: lshr exact(8), 3: gep with spLen aux=77
        LlvmBuilder.push(&ir, &bst, LlvmOp.add, LlvmTy.i64, dst: 10, lhs: 1, rhs: 2, aux: 1)
        LlvmBuilder.push(&ir, &bst, LlvmOp.mul, LlvmTy.i64, dst: 11, lhs: 1, rhs: 2, aux: 2)
        LlvmBuilder.push(&ir, &bst, LlvmOp.lshr, LlvmTy.i64, dst: 12, lhs: 1, rhs: 2, aux: 8)
        LlvmBuilder.push(&ir, &bst, LlvmOp.gep, LlvmTy.i64, dst: 13, lhs: 1, rhs: 2, aux: 77)

        // With nuw-only token (public): inst 0 keeps aux=1, inst 1 & 2 stripped to 0, inst 3 (GEP) preserves 77!
        let nuwTok: u64 = mintValidLratToken(mask: ProofToken.flagNuw)
        let s1: u32 = LlvmBinEmit.gateIrStreamWithProofToken(&ir, instCount: 4, token: nuwTok, inConstantTime: false)
        expect(s1 == 2 && ir[1] == 1 && ir[3] == 0 && ir[5] == 0 && ir[7] == 77)

        // Inside constant_time: even the certified nuw flag on inst 0 MUST be stripped; GEP aux=77 still intact!
        let s2: u32 = LlvmBinEmit.gateIrStreamWithProofToken(&ir, instCount: 4, token: nuwTok, inConstantTime: true)
        expect(s2 == 1 && ir[1] == 0 && ir[7] == 77)
    }
}
