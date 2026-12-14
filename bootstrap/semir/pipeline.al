/// Pure-`al` Unified `SemIR` Driver Pipeline (`SH-7` / `t207`).
///
/// Orchestrates EVERY formally proven `bootstrap/semir/` pass in one pure-`al` entrypoint
/// invoked directly by `al_pure` (`check`, `verify`, `audit`, `doc`):
///   1. `SemAstLower` + AST-level `secret`/`untrusted` IFC flow propagation (local copies, branches, returns)
///   2. `SemIfcCheck` (4-bit safety qualifier lattice) + `SemOwnCheck` (linear/local/async ownership)
///   3. `SemEffectCheck` (Kahn-SCC transitive `no_alloc`/`no_recursion`/`unsafe`/`io<Cap>`/`constant_time`)
///   4. `SemVerifyPass` (sound `storeUnknown`-initialized Tier-0 `AbstractBV` + Tier-1 `Pentagon` + DMP flags)
///   5. `SemCtDmpAudit` (Apple Silicon M1/M2 DMP `< (1 << 52)` + Blade CT secret load/store audit)
///   6. `SemLratChecker` (O(|P|) linear-time LRAT UNSAT proof verification)
///   7. `SemHash` (128-bit declaration signature + body digest) + `SemLlvmEmit` / `SemC11Emit`
mod bootstrap.semir.pipeline

use bootstrap.lexer.token
use bootstrap.ast.arena
use bootstrap.semir.types
use bootstrap.semir.inst
use bootstrap.semir.hash
use bootstrap.semir.check_ifc
use bootstrap.semir.check_ownership
use bootstrap.semir.check_effects
use bootstrap.semir.verify_tnum
use bootstrap.semir.verify_pentagon
use bootstrap.semir.verify_lrat
use bootstrap.semir.verify_pass
use bootstrap.semir.emit_ct_audit
use bootstrap.semir.emit_llvm
use bootstrap.semir.emit_c11

/// Pure-`al` unified `SemIR` checking, verification, incremental hashing, capability audit, and emission pipeline.
pub struct SemPipeline {
    /// Verifies a built-in UNSAT tautology through `SemLratChecker` (O(|P|) linear-time LRAT TCB self-check).
    pub fun verifyLratSelfCheck() -> bool {
        var cnf: Span<u32> = StackBuf.alloc_u32(16)
        var offsets: Span<u32> = StackBuf.alloc_u32(8)
        for i in 0..8 { offsets[i] = 0xFFFF_FFFF }
        cnf[0] = 2; cnf[1] = 0; offsets[1] = 0
        cnf[2] = 3; cnf[3] = 0; offsets[2] = 2
        var proof: Span<u32> = StackBuf.alloc_u32(8)
        proof[0] = 3; proof[1] = 0; proof[2] = 1; proof[3] = 2; proof[4] = 0
        SemLratChecker.verifyLratProof(mut cnf, origCnfLength: 4, mut offsets, proof, proofLength: 5, numVariables: 2)
    }

    /// Extracts `(secret | untrusted | linear)` qualifier bits from a parsed `typeReference` AST node.
    pub fun extractTypeQual(_ ast: Span<u32>, typeNode: u32) -> u8 {
        if typeNode == 0 { return 0 }
        let aux: u32 = AstArena.nodeAux(ast, typeNode)
        let sec: u8 = (aux & 2) != 0 ? SemType.qualSecret() : 0
        let unt: u8 = (aux & 4) != 0 ? SemType.qualUntrusted() : 0
        let lin: u8 = (aux & 8) != 0 ? SemType.qualLinear() : 0
        sec | unt | lin
    }

    pub fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        let i: usize = tokIdx as usize
        if i >= tokens.count { return 0 }
        (AstArena.tokenHash(src, tokens[i]) & 0xFFFF_FFFF) as u32
    }

    private fun lookupTaint(_ tbl: Span<u32>, target: u32) -> u8 {
        if tbl.count == 0 { return 0 }
        let cnt: usize = tbl[0] as usize
        var found: u8 = 0
        for i in 0..cnt {
            let b: usize = 1 +% (i *% 2)
            if b +% 1 < tbl.count && tbl[b] == target { found = (tbl[b +% 1] & 0xFF) as u8 }
        }
        found
    }

    /// Records `(hash, taintMask)` into packed table `tbl` (`tbl[0]=cnt`, `[1+2*i]=hash`, `[2+2*i]=mask`).
    pub fun recordTaint(mut tbl: Span<u32>, h: u32, m: u8) {
        if m == 0 || tbl.count < 3 { return }
        let n: usize = tbl[0] as usize
        for i in 0..n {
            let b: usize = 1 +% (i *% 2)
            if b +% 1 < tbl.count && tbl[b] == h { tbl[b +% 1] = tbl[b +% 1] | (m as u32); return }
        }
        let b: usize = 1 +% (n *% 2)
        if b +% 1 < tbl.count { tbl[b] = h; tbl[b +% 1] = m as u32; tbl[0] = (n +% 1) as u32 }
    }

    private fun isUnaryKind(_ k: u32) -> bool { k == 35 || k == 40 || k == 41 || k == 44 }

    private fun ternaryTaint(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ tbl: Span<u32>, node: u32, depth: u32
    ) -> u8 {
        let cT: u8 = SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, node), depth: depth +% 1)
        let p: usize = AstArena.nodeB(ast, node) as usize
        var armsT: u8 = 0
        if p +% 1 < extra.count {
            armsT = SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: extra[p], depth: depth +% 1)
            armsT = armsT | SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: extra[p +% 1], depth: depth +% 1)
        }
        cT | armsT | ((cT & 1) != 0 ? 4 : 0)
    }

    private fun exprTaint(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ tbl: Span<u32>, node: u32, depth: u32
    ) -> u8 {
        if node == 0 || depth > 24 || tbl.count == 0 || tbl[0] == 0 { return 0 }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == 34 { return SemPipeline.lookupTaint(tbl, target: SemPipeline.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, node))) }
        if k == 37 { return SemPipeline.ternaryTaint(src, tokens, ast, extra, tbl, node: node, depth: depth) }
        if k == 36 || k == 39 {
            let aT: u8 = SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, node), depth: depth +% 1)
            let bT: u8 = SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeB(ast, node), depth: depth +% 1)
            return aT | bT | ((k == 39 && (bT & 1) != 0) ? 4 : 0)
        }
        SemPipeline.isUnaryKind(k) ? SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, node), depth: depth +% 1) : 0
    }

    private fun taintMismatchErrs(valTaint: u8, allowedQual: u8) -> usize {
        let sErr: usize = ((valTaint & 1) != 0 && (allowedQual & 1) == 0) ? 1 : 0
        let uErr: usize = ((valTaint & 2) != 0 && (allowedQual & 2) == 0) ? 1 : 0
        let scErr: usize = (valTaint & 4) != 0 ? 1 : 0
        sErr +% uErr +% scErr
    }

    private fun auditBindIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, mut tbl: Span<u32>, st: u32
    ) -> usize {
        let vt: u8 = SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeB(ast, st), depth: 0)
        let dq: u8 = SemPipeline.extractTypeQual(ast, typeNode: AstArena.nodeA(ast, st))
        let h: u32 = SemPipeline.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, st))
        SemPipeline.recordTaint(mut tbl, h: h, m: (vt | dq) & 3)
        SemPipeline.taintMismatchErrs(valTaint: vt, allowedQual: dq)
    }

    private fun auditLoopIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mut tbl: Span<u32>, retQual: u8, st: u32, sk: u32, depth: u32
    ) -> usize {
        var errs: usize = 0
        if sk == 17 {
            let rOff: usize = AstArena.nodeA(ast, st) as usize
            if rOff +% 1 < extra.count && (SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: extra[rOff +% 1], depth: 0) & 5) != 0 { errs = errs +% 1 }
        } else if sk == 18 && (SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0) & 5) != 0 {
            errs = errs +% 1
        }
        errs +% SemPipeline.auditBlockIfc(src, tokens, ast, extra, mut tbl, retQual: retQual, blk: AstArena.nodeB(ast, st), depth: depth +% 1)
    }

    private fun auditSwitchIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mut tbl: Span<u32>, retQual: u8, st: u32, depth: u32
    ) -> usize {
        var errs: usize = (SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0) & 5) != 0 ? 1 : 0
        let aOff: usize = AstArena.nodeB(ast, st) as usize; let aCnt: usize = AstArena.nodeAux(ast, st) as usize
        for j in 0..aCnt {
            if aOff +% j < extra.count {
                errs = errs +% SemPipeline.auditBlockIfc(src, tokens, ast, extra, mut tbl, retQual: retQual, blk: AstArena.nodeB(ast, extra[aOff +% j]), depth: depth +% 1)
            }
        }
        errs
    }

    private fun auditControlIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mut tbl: Span<u32>, retQual: u8, st: u32, sk: u32, depth: u32
    ) -> usize {
        if sk == 15 { return SemPipeline.auditSwitchIfc(src, tokens, ast, extra, mut tbl, retQual: retQual, st: st, depth: depth) }
        if sk != 14 { return SemPipeline.auditLoopIfc(src, tokens, ast, extra, mut tbl, retQual: retQual, st: st, sk: sk, depth: depth) }
        var errs: usize = (SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0) & 5) != 0 ? 1 : 0
        let pair: usize = AstArena.nodeB(ast, st) as usize
        if pair +% 1 < extra.count {
            errs = errs +% SemPipeline.auditBlockIfc(src, tokens, ast, extra, mut tbl, retQual: retQual, blk: extra[pair], depth: depth +% 1)
            errs = errs +% SemPipeline.auditBlockIfc(src, tokens, ast, extra, mut tbl, retQual: retQual, blk: extra[pair +% 1], depth: depth +% 1)
        }
        errs
    }

    private fun isControlStmt(_ sk: u32) -> bool { sk == 14 || sk == 15 || sk == 17 || sk == 18 || sk == 47 }

    private fun auditStmtIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mut tbl: Span<u32>, retQual: u8, st: u32, isLast: bool, depth: u32
    ) -> usize {
        let sk: u32 = AstArena.nodeKind(ast, st)
        if sk == 11 || sk == 12 { return SemPipeline.auditBindIfc(src, tokens, ast, extra, mut tbl, st: st) }
        if sk == 13 {
            let vt: u8 = SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeB(ast, st), depth: 0)
            let lt: u8 = SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0)
            return SemPipeline.taintMismatchErrs(valTaint: vt, allowedQual: lt)
        }
        if SemPipeline.isControlStmt(sk) {
            return SemPipeline.auditControlIfc(src, tokens, ast, extra, mut tbl, retQual: retQual, st: st, sk: sk, depth: depth)
        }
        if sk == 19 || sk == 22 {
            let et: u8 = SemPipeline.exprTaint(src, tokens, ast, extra, tbl, node: AstArena.nodeA(ast, st), depth: 0)
            if sk == 19 || isLast { return SemPipeline.taintMismatchErrs(valTaint: et, allowedQual: retQual) }
            return (et & 4) != 0 ? 1 : 0
        }
        0
    }

    /// Audits `secret` & `untrusted` information flow across a parsed AST block (local bindings, assignments, branches, returns).
    pub fun auditBlockIfc(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mut tbl: Span<u32>, retQual: u8, blk: u32, depth: u32
    ) -> usize {
        if blk == 0 || depth > 16 || tbl.count == 0 { return 0 }
        let off: usize = AstArena.nodeA(ast, blk) as usize; let n: usize = AstArena.nodeB(ast, blk) as usize
        var errs: usize = 0
        for i in 0..n {
            if off +% i >= extra.count { break }
            errs = errs +% SemPipeline.auditStmtIfc(src, tokens, ast, extra, mut tbl, retQual: retQual, st: extra[off +% i], isLast: i +% 1 == n, depth: depth)
        }
        errs
    }

    /// Runs `SemIfcCheck`, `SemOwnCheck`, `SemVerifyPass` (sound `storeUnknown` init), `SemCtDmpAudit`,
    /// 128-bit `SemHash` digest, and proof-guided `SemLlvmEmit` + `SemC11Emit` on lowered `SemIR` `words`.
    pub fun runOnWords(
        mut words: Span<u64>,
        nInst: usize,
        retQual: u8,
        nameHash: u64,
        mut statsOut: Span<u32>
    ) -> usize {
        if nInst == 0 || nInst > 128 { return 0 }
        var ifcDiag: Span<u32> = StackBuf.alloc_u32(4)
        let ifcErr: u32 = SemIfcCheck.checkFunction(words, instCount: nInst, retQual: retQual, mut ifcDiag)

        var ownState: Span<u8> = StackBuf.alloc(128)
        var ownDiag: Span<u32> = StackBuf.alloc_u32(4)
        let ownErr: u32 = SemOwnCheck.checkFunction(words, instCount: nInst, mut ownState, mut ownDiag)

        var absBuf: Span<u64> = StackBuf.alloc_u64(512)
        var penLt: Span<u64> = StackBuf.alloc_u64(64)
        var penLe: Span<u64> = StackBuf.alloc_u64(64)
        for s in 0..nInst { SemTnum.storeUnknown(mut absBuf, at: s) }
        SemPentagon.clear(mut penLt, mut penLe)
        let promoted: u32 = SemVerifyPass.runPass(mut words, instCount: nInst, mut absBuf, penLt, penLe)

        var dCodes: Span<u32> = StackBuf.alloc_u32(16)
        var dInsts: Span<u32> = StackBuf.alloc_u32(16)
        let ctErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: nInst, mut dCodes, mut dInsts)

        var paramTys: Span<u32> = StackBuf.alloc_u32(1)
        var sigDig: Span<u64> = StackBuf.alloc_u64(2)
        var bodyDig: Span<u64> = StackBuf.alloc_u64(2)
        SemHash.hashSignature(nameHash: nameHash, returnType: SemType.typeU64(), paramTys, paramCount: 0, effectMask: 0, mut sigDig)
        SemHash.hashBody(sigDig, words, startInst: 0, instCount: nInst, mut bodyDig)

        var irOut: Span<u64> = StackBuf.alloc_u64(512)
        var irCnt: Span<u32> = StackBuf.alloc_u32(1)
        irCnt[0] = 0
        let llvmChecks: usize = SemLlvmEmit.emitFunction(words, instCount: nInst, mut irOut, mut irCnt)

        var c11Out: Span<u8> = StackBuf.alloc(1024)
        var c11Cur: Span<u32> = StackBuf.alloc_u32(1)
        c11Cur[0] = 0
        let _c11Checks: usize = SemC11Emit.emitFunction(words, instCount: nInst, mut c11Out, mut c11Cur)

        let totalErrs: usize = (ifcErr != 0 ? 1 : 0) +% (ownErr != 0 ? 1 : 0) +% ctErrs
        if statsOut.count >= 5 {
            statsOut[0] = statsOut[0] +% (totalErrs as u32)
            statsOut[1] = statsOut[1] +% promoted
            statsOut[2] = statsOut[2] +% (llvmChecks as u32)
            statsOut[3] = statsOut[3] +% c11Cur[0]
            statsOut[4] = statsOut[4] ^ ((bodyDig[0] & 0xFFFF_FFFF) as u32)
        }
        totalErrs
    }

    /// Detects whether a function body token range contains a `HeapBuf` allocation (`effAlloc = 16`).
    pub fun bodyDirectEffectMask(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, bodyNode: u32) -> u64 {
        if bodyNode == 0 { return 0 }
        let startTok: usize = AstArena.nodeToken(ast, bodyNode) as usize
        if startTok >= tokens.count { return 0 }
        var depth: u32 = 0; var sawOpen: bool = false
        for i in startTok..tokens.count {
            let t: u64 = tokens[i]; let k: u8 = tokenKind(t)
            if k == 0 { break }
            if k == 33 { depth = depth +% 1; sawOpen = true }
            else if k == 34 {
                if depth <= 1 { break }
                depth = depth -% 1
            } else if sawOpen && AstArena.tokenIsWord(src, t, 0x66754270616548, len: 7) {
                return SemEffectCheck.effAlloc()
            }
        }
        0
    }

    /// Audits module-level transitive effects (`no_alloc`, `no_recursion`, `unsafe`, `io<Cap>`, `constant_time`)
    /// across `fnCount` functions using Kahn-SCC `SemEffectCheck.checkModuleEffects`.
    pub fun auditModuleEffects(
        fnCount: usize,
        _ rowPtr: Span<u32>,
        _ colIdx: Span<u32>,
        _ declared: Span<u64>,
        _ direct: Span<u64>
    ) -> u32 {
        if fnCount == 0 || fnCount > 64 { return 0 }
        var actual: Span<u64> = StackBuf.alloc_u64(64)
        var indeg: Span<u32> = StackBuf.alloc_u32(64)
        var visited: Span<u8> = StackBuf.alloc(64)
        var topoOrder: Span<u32> = StackBuf.alloc_u32(64)
        var diag: Span<u32> = StackBuf.alloc_u32(4)
        SemEffectCheck.checkModuleEffects(
            fnCount: fnCount, rowPtr, colIdx, declared, direct,
            mut actual, mut indeg, mut visited, mut topoOrder, mut diag
        )
    }

    /// Scans `src` for capability-sensitive tokens (`native`, `RawBuf`, `HeapBuf`, `pub` decls) for `al_pure audit`/`doc`.
    pub fun auditSourceCapabilities(_ src: Span<u8>, _ tokens: Span<u64>, mut outCounts: Span<u32>) {
        let n: usize = tokens.count
        for i in 0..n {
            let t: u64 = tokens[i]
            let k: u8 = tokenKind(t)
            if k == 0 { break }
            if AstArena.tokenIsWord(src, t, 0x65766974616E, len: 6) && outCounts.count >= 1 {
                outCounts[0] = outCounts[0] +% 1
            } else if AstArena.tokenIsWord(src, t, 0x667542776152, len: 6) && outCounts.count >= 2 {
                outCounts[1] = outCounts[1] +% 1
            } else if AstArena.tokenIsWord(src, t, 0x66754270616548, len: 7) && outCounts.count >= 3 {
                outCounts[2] = outCounts[2] +% 1
            } else if k == 3 && outCounts.count >= 4 {
                outCounts[3] = outCounts[3] +% 1
            }
        }
    }
}

test "SemPipeline runs IFC, ownership, effects, 4-tier verify, LRAT, hash & LLVM/C11 emit" {
    var words: Span<u64> = StackBuf.alloc_u64(32)
    var cnt: Span<u32> = StackBuf.alloc_u32(1)
    cnt[0] = 0
    let c0: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 10, arg1: 0)
    let c1: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opConst(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: 20, arg1: 0)
    let sum: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opAddChecked(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: c0, arg1: c1)
    let _ret: u32 = SemInstBuf.append(mut words, mut cnt, op: SemOp.opRet(), qualifiers: 0, flags: 0, typeID: SemType.typeU64(), arg0: sum, arg1: 0)
    var stats: Span<u32> = StackBuf.alloc_u32(8)
    let errs: usize = SemPipeline.runOnWords(mut words, nInst: 4, retQual: 0, nameHash: 42, mut stats)
    var rowPtr: Span<u32> = StackBuf.alloc_u32(3); rowPtr[0] = 0; rowPtr[1] = 1; rowPtr[2] = 1
    var colIdx: Span<u32> = StackBuf.alloc_u32(2); colIdx[0] = 1
    var decl: Span<u64> = StackBuf.alloc_u64(2); decl[0] = 1; decl[1] = 0
    var dir: Span<u64> = StackBuf.alloc_u64(2); dir[0] = 0; dir[1] = 16
    let effErr: u32 = SemPipeline.auditModuleEffects(fnCount: 2, rowPtr, colIdx, decl, dir)
    SemPipeline.verifyLratSelfCheck() && errs == 0 && stats[1] >= 1 && stats[2] == 0 && stats[3] > 0 && effErr == 1
}
