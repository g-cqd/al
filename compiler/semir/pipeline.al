/// `al` Unified `SemIR` Driver Pipeline.
///
/// Orchestrates EVERY formally proven `bootstrap/semir/` pass in one `al` entrypoint
/// invoked directly by `al_pure` (`check`, `verify`, `audit`, `doc`):
///   1. `SemAstLower` + `SemAstAudit` (AST `secret`/`untrusted` IFC + CSR call-graph builder)
///   2. `SemIfcCheck` (4-bit safety qualifier lattice) + `SemOwnCheck` (linear/local/async ownership)
///   3. `SemEffectCheck` (Kahn-SCC transitive `no_alloc`/`no_recursion`/`unsafe`/`io<Cap>`/`constant_time`)
///   4. `SemVerifyPass` (sound `storeUnknown`-initialized Tier-0 `AbstractBV` + Tier-1 `Pentagon` + DMP flags)
///   5. `SemCtDmpAudit` (Apple Silicon M1/M2 DMP `< (1 << 52)` + Blade CT secret load/store audit)
///   6. `SemLratChecker` (O(|P|) linear-time LRAT UNSAT proof verification)
///   7. `SemHash` (128-bit declaration signature + body digest) + `SemLlvmEmit` / `SemC11Emit`
proven mod compiler.semir.pipeline

use compiler.abi.wire
use compiler.ast.arena
use compiler.lexer.token
use compiler.semir.audit_ast
use compiler.semir.check_effects
use compiler.semir.check_ifc
use compiler.semir.check_ownership
use compiler.semir.emit_c11
use compiler.semir.emit_ct_audit
use compiler.semir.emit_llvm
use compiler.semir.hash
use compiler.semir.inst
use compiler.semir.types
use compiler.semir.verify_lrat
use compiler.semir.verify_pass
use compiler.semir.verify_pentagon
use compiler.semir.verify_tnum

/// `al` unified `SemIR` checking, verification, incremental hashing, capability audit, and emission pipeline.
pub struct SemPipeline {
    /// Verifies a built-in UNSAT tautology through `SemLratChecker` (O(|P|) linear-time LRAT TCB self-check).
    pub static fun verifyLratSelfCheck() -> bool {
        var cnf = Span<u32>(stack: 16)
        var offsets = Span<u32>(stack: 8)
        for i in 0..8 {
            offsets[i] = 0xFFFF_FFFF
        }
        cnf[0] = 2
        cnf[1] = 0
        offsets[1] = 0
        cnf[2] = 3
        cnf[3] = 0
        offsets[2] = 2
        var proof = Span<u32>(stack: 8)
        proof[0] = 3
        proof[1] = 0
        proof[2] = 1
        proof[3] = 2
        proof[4] = 0
        SemLratChecker.verifyLratProof(&cnf, origCnfLength: 4, &offsets, proof, proofLength: 5, numVariables: 2)
    }

    pub static fun extractTypeQual(_ ast: Span<u32>, typeNode: u32) -> u8 {
        SemAstAudit.extractTypeQual(ast, typeNode: typeNode)
    }
    pub static fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        SemAstAudit.hashIdentTok(src, tokens, tokIdx: tokIdx)
    }
    pub static fun recordTaint(tbl: inout Span<u32>, h: u32, m: u8) {
        SemAstAudit.recordTaint(&tbl, h: h, m: m)
    }

    pub static fun auditBlockIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        tbl: inout Span<u32>, retQual: u8, blk: u32, depth: u32
    ) -> usize {
        SemAstAudit.auditBlockIfc(src, tokens, ast, extra, &tbl, retQual: retQual, blk: blk, depth: depth)
    }

    /// Runs `SemIfcCheck`, `SemOwnCheck`, `SemVerifyPass` (sound `storeUnknown` init), `SemCtDmpAudit`,
    /// 128-bit `SemHash` digest, and proof-guided `SemLlvmEmit` + `SemC11Emit` on lowered `SemIR` `words`.
    pub static fun runOnWords(
        words: inout Span<u64>,
        nInst: usize,
        retQual: u8,
        nameHash: u64,
        statsOut: inout Span<u32>
    ) -> usize {
        if nInst == 0 || nInst > 128 {
            return 0
        }
        var ifcDiag = Span<u32>(stack: 4)
        let ifcErr: u32 = SemIfcCheck.checkFunction(words, instCount: nInst, retQual: retQual, &ifcDiag)

        var ownState = Span<u8>(stack: 128)
        var ownDiag = Span<u32>(stack: 4)
        let ownErr: u32 = SemOwnCheck.checkFunction(words, instCount: nInst, &ownState, &ownDiag)

        var absBuf = Span<u64>(stack: 512)
        var penLt = Span<u64>(stack: 64)
        var penLe = Span<u64>(stack: 64)
        for s in 0..nInst {
            SemTnum.storeUnknown(&absBuf, at: s)
        }
        SemPentagon.clear(&penLt, &penLe)
        let promoted: u32 = SemVerifyPass.runPass(&words, instCount: nInst, &absBuf, penLt, penLe)

        var dCodes = Span<u32>(stack: 16)
        var dInsts = Span<u32>(stack: 16)
        let ctErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: nInst, &dCodes, &dInsts)

        var paramTys = Span<u32>(stack: 1)
        var sigDig = Span<u64>(stack: 2)
        var bodyDig = Span<u64>(stack: 2)
        SemHash.hashSignature(nameHash: nameHash, returnType: SemType.typeU64(), paramTys, paramCount: 0, effectMask: 0, &sigDig)
        SemHash.hashBody(sigDig, words, startInst: 0, instCount: nInst, &bodyDig)

        var irOut = Span<u64>(stack: 512)
        var irCnt = Span<u32>(stack: 1)
        irCnt[0] = 0
        let llvmChecks: usize = SemLlvmEmit.emitFunction(words, instCount: nInst, &irOut, &irCnt)

        var c11Out = Span<u8>(stack: 1024)
        var c11Cur = Span<u32>(stack: 1)
        c11Cur[0] = 0
        let _c11Checks: usize = SemC11Emit.emitFunction(words, instCount: nInst, &c11Out, &c11Cur)

        let totalErrs: usize = (ifcErr != 0 ? 1 : 0) +% (ownErr != 0 ? 1 : 0) +% ctErrs
        if statsOut.count >= 5 {
            statsOut[0] +%= (totalErrs as u32)
            statsOut[1] +%= promoted
            statsOut[2] +%= (llvmChecks as u32)
            statsOut[3] +%= c11Cur[0]
            statsOut[4] = statsOut[4] ^ ((bodyDig[0] & 0xFFFF_FFFF) as u32)
        }
        totalErrs
    }

    /// Builds a CSR call graph across `fnNodes[0..fnCount]` and runs transitive Kahn-SCC `SemEffectCheck`.
    /// When `diagOut.count >= 2`, writes `(errCode, offendingFnIndex)` into `diagOut[0..2]`.
    pub static fun auditModuleCallGraphEffectsDiag(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize, diagOut: inout Span<u32>
    ) -> u32 {
        if fnCount == 0 || fnCount > 64 {
            return 0
        }
        var fnHashes = Span<u32>(stack: 64)
        var fnOwners = Span<u32>(stack: 64)
        var declEff = Span<u64>(stack: 64)
        var dirEff = Span<u64>(stack: 64)
        for i in 0..fnCount {
            let fnNode: u32 = fnNodes[i]
            let fAux: u32 = AstArena.nodeAux(ast, fnNode)
            fnHashes[i] = SemAstAudit.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, fnNode))
            let ot: u32 = i < fnOwnerToks.count ? fnOwnerToks[i] : 0xFFFF_FFFF
            fnOwners[i] = ot != 0xFFFF_FFFF ? SemAstAudit.hashIdentTok(src, tokens, tokIdx: ot) : 0
            declEff[i] = ((fAux & 256) != 0 ? SemEffectCheck.effNoAlloc() : 0)
            | ((fAux & Wire.funNoRecursionFlag()) != 0 ? SemEffectCheck.effNoRecursion() : 0)
            dirEff[i] = SemAstAudit.bodyDirectEffectMask(src, tokens, ast, bodyNode: AstArena.nodeB(ast, fnNode))
        }
        var rowPtr = Span<u32>(stack: 65)
        var colIdx = Span<u32>(stack: 256)
        var cur: usize = 0
        rowPtr[0] = 0
        for i in 0..fnCount {
            cur = SemAstAudit.scanBodyCalls(src, tokens, ast, bodyNode: AstArena.nodeB(ast, fnNodes[i]), fnHashes, fnOwners, fnCount: fnCount, callerIdx: i, &colIdx, edgeCursor: cur)
            rowPtr[i +% 1] = cur as u32
        }
        var actual = Span<u64>(stack: 64)
        var indeg = Span<u32>(stack: 64)
        var visited = Span<u8>(stack: 64)
        var topoOrder = Span<u32>(stack: 64)
        SemEffectCheck.checkModuleEffects(
            fnCount: fnCount, rowPtr, colIdx, declEff, dirEff,
            &actual, &indeg, &visited, &topoOrder, &diagOut
        )
    }

    /// Builds a CSR call graph across `fnNodes[0..fnCount]` and runs transitive Kahn-SCC `SemEffectCheck`.
    pub static fun auditModuleCallGraphEffects(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ fnNodes: Span<u32>, _ fnOwnerToks: Span<u32>, fnCount: usize
    ) -> u32 {
        var diag = Span<u32>(stack: 4)
        SemPipeline.auditModuleCallGraphEffectsDiag(src, tokens, ast, fnNodes, fnOwnerToks, fnCount: fnCount, &diag)
    }

    /// Audits module-level transitive effects (`no_alloc`, `no_recursion`, `unsafe`, `io<Cap>`, `constant_time`).
    pub static fun auditModuleEffects(
        fnCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ declared: Span<u64>,
        _ direct: Span<u64>
    ) -> u32 {
        if fnCount == 0 || fnCount > 64 {
            return 0
        }
        var actual = Span<u64>(stack: 64)
        var indeg = Span<u32>(stack: 64)
        var visited = Span<u8>(stack: 64)
        var topoOrder = Span<u32>(stack: 64)
        var diag = Span<u32>(stack: 4)
        SemEffectCheck.checkModuleEffects(
            fnCount: fnCount, rowPtr, colIdx, declared, direct,
            &actual, &indeg, &visited, &topoOrder, &diag
        )
    }

    /// Scans `src` for capability-sensitive tokens (`native`, `UnsafeRawBuffer` or its old spelling `RawBuf`, `HeapBuf`,
    /// `pub` decls) for `al_pure audit`/`doc`.
    /// `UnsafeRawBuffer`, or `RawBuf` (accepted as its old spelling, so it must be counted too).
    static fun isRawBufferToken(_ src: Span<u8>, _ t: u64) -> bool {
        AstArena.tokenIsWord(src, t, 0x667542776152, len: 6)
            || AstArena.tokenIsLongWord(src, t, 0x6152656661736E55, 0x72656666754277, len: 15)
    }

    pub static fun auditSourceCapabilities(_ src: Span<u8>, _ tokens: Span<u64>, outCounts: inout Span<u32>) {
        let n: usize = tokens.count
        for i in 0..n {
            let t: u64 = tokens[i]
            let k: u8 = tokenKind(t)
            if k == 0 {
                break
            }
            if AstArena.tokenIsWord(src, t, 0x65766974616E, len: 6) && outCounts.count >= 1 {
                outCounts[0] +%= 1
            } else if SemPipeline.isRawBufferToken(src, t) && outCounts.count >= 2 {
                outCounts[1] +%= 1
            } else if (AstArena.tokenIsWord(src, t, 0x66754270616548, len: 7) || AstArena.tokenIsWord(src, t, 0x657461636F6C6C61, len: 8)) && outCounts.count >= 3 {
                outCounts[2] +%= 1
            } else if k == 3 && outCounts.count >= 4 {
                outCounts[3] +%= 1
            }
        }
    }
}

test "SemPipeline runs IFC, ownership, effects, 4-tier verify, LRAT, hash & LLVM/C11 emit" {
    var words = Span<u64>(stack: 32)
    var cnt = Span<u32>(stack: 1)
    cnt[0] = 0
    let c0: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 10, arg1: 0)
    let c1: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 20, arg1: 0)
    let sum: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: c0, arg1: c1)
    let _ret: u32 = SemInstBuf.append(&words, &cnt, op: SemOp.opRet(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: sum, arg1: 0)
    var stats = Span<u32>(stack: 8)
    let errs: usize = SemPipeline.runOnWords(&words, nInst: 4, retQual: 0, nameHash: 42, &stats)
    var rowPtr = Span<u32>(stack: 3)
    rowPtr[0] = 0
    rowPtr[1] = 1
    rowPtr[2] = 1
    var colIdx = Span<u32>(stack: 2)
    colIdx[0] = 1
    var decl = Span<u64>(stack: 2)
    decl[0] = 1
    decl[1] = 0
    var dir = Span<u64>(stack: 2)
    dir[0] = 0
    dir[1] = 16
    let effErr: u32 = SemPipeline.auditModuleEffects(fnCount: 2, rowPtr, colIdx, decl, dir)
    expect(SemPipeline.verifyLratSelfCheck())
    expect(errs == 0)
    expect(stats[1] >= 1)
    expect(stats[2] == 0)
    expect(stats[3] > 0)
    expect(effErr == 1)
}
