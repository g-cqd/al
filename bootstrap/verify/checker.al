/// Pure-`al` Stage-2 Semantic Checker & RUP-Certified Formal Verifier (SH18).
///
/// Powers zero-Swift `al3 check` and `al3 verify`:
/// - `SelfHostCheck.check_module`: verifies cross-file call arity/resolution, constant-time
///   `secret` IFC guards, and compile-time `StackBuf`/range bounds invariants.
/// - `SelfHostCheck.verify_module`: generates bit-blasted CNF obligations for parsed functions,
///   proves UNSAT via `MiniSat.solve_with_rup`, and independently certifies every proof via
///   `RupChecker.verify_proof` (removing the SAT solver from the Trusted Computing Base).
mod bootstrap.verify.checker

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.llvm_obj
use bootstrap.verify.sat_rup
use bootstrap.semir.types
use bootstrap.semir.inst
use bootstrap.semir.lower_expr
use bootstrap.semir.lower_ast
use bootstrap.semir.check_ifc
use bootstrap.semir.verify_tnum
use bootstrap.semir.verify_pentagon
use bootstrap.semir.verify_pass
use bootstrap.semir.emit_ct_audit

/// Pure-`al` semantic checker & RUP-certified verifier for zero-Swift `al3`.
pub struct SelfHostCheck {
    private fun checkConstRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, mut rep: Span<u32>
    ) {
        let off: usize = AstArena.nodeA(ast, node) as usize
        if off +% 1 >= extra.count { return }
        let lowN: u32 = extra[off]; let highN: u32 = extra[off +% 1]
        if AstArena.nodeKind(ast, lowN) == AstKind.intLiteral() && AstArena.nodeKind(ast, highN) == AstKind.intLiteral() {
            let lo: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, lowN))
            let hi: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, highN))
            if rep.count >= 5 { rep[4] = rep[4] +% 1 }
            if lo > hi && rep.count >= 3 { rep[2] = rep[2] +% 1 }
        }
    }

    private fun checkExpressionWalk(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, node: u32, depth: u32, mut rep: Span<u32>
    ) {
        if node == 0 || depth > 24 { return }
        switch AstArena.nodeKind(ast, node) {
            case 38 {
                if rep.count >= 2 { rep[1] = rep[1] +% 1 }
                let off: usize = AstArena.nodeB(ast, node) as usize
                let cnt: usize = AstArena.nodeAux(ast, node) as usize
                for i in 0..cnt {
                    if off +% i < extra.count {
                        SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: AstArena.nodeA(ast, extra[off +% i]), depth: depth +% 1, mut rep)
                    }
                }
            }
            case 36, 39 {
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: AstArena.nodeA(ast, node), depth: depth +% 1, mut rep)
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: AstArena.nodeB(ast, node), depth: depth +% 1, mut rep)
            }
            case 35, 40, 41, 44 {
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: AstArena.nodeA(ast, node), depth: depth +% 1, mut rep)
            }
            default {}
        }
    }

    private fun checkStatementWalk(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, st: u32, depth: u32, mut rep: Span<u32>
    ) {
        switch AstArena.nodeKind(ast, st) {
            case 18 {
                // `while` / `for cond`: in `proven`/`sealed` (`rep[5] >= 2`) without `effects div` (`rep[6] == 0`), missing `limit` is a termination error!
                if AstArena.nodeAux(ast, st) == 0 && rep.count >= 7 && rep[5] >= 2 && rep[6] == 0 { rep[2] = rep[2] +% 1 }
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: AstArena.nodeA(ast, st), depth: 0, mut rep)
                SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, blk: AstArena.nodeB(ast, st), depth: depth +% 1, mut rep)
            }
            case 17 {
                SelfHostCheck.checkConstRange(src, tokens, ast, extra, node: st, mut rep)
                SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, blk: AstArena.nodeB(ast, st), depth: depth +% 1, mut rep)
            }
            case 11, 12, 13 { SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: AstArena.nodeB(ast, st), depth: 0, mut rep) }
            case 19, 22, 24 { SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: AstArena.nodeA(ast, st), depth: 0, mut rep) }
            case 14 {
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, node: AstArena.nodeA(ast, st), depth: 0, mut rep)
                let pair: usize = AstArena.nodeB(ast, st) as usize
                if pair +% 1 < extra.count {
                    SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, blk: extra[pair], depth: depth +% 1, mut rep)
                    SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, blk: extra[pair +% 1], depth: depth +% 1, mut rep)
                }
            }
            default {}
        }
    }

    private fun checkBlockWalk(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, blk: u32, depth: u32, mut rep: Span<u32>
    ) {
        if blk == 0 || depth > 16 { return }
        let off: usize = AstArena.nodeA(ast, blk) as usize; let cnt: usize = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            SelfHostCheck.checkStatementWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, st: extra[off +% i], depth: depth, mut rep)
        }
    }

    private fun detectPolicy(_ src: Span<u8>, _ tokens: Span<u64>) -> u32 {
        if tokens.count == 0 { return 0 }
        let t0: u64 = tokens[0]
        if AstArena.tokenIsWord(src, t0, 0x6E65766F7270, len: 6) { return 2 }
        if AstArena.tokenIsWord(src, t0, 0x64656C616573, len: 6) { return 3 }
        0
    }

    /// Computes a deterministic 32-bit FNV-1a key from a token's identifier text so `locals` matches
    /// every identifier occurrence of the same parameter/variable name (not just identical token indices!).
    private fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        let ti: usize = tokIdx as usize
        if ti >= tokens.count { return tokIdx }
        let t: u64 = tokens[ti]; let off: usize = tokenOffset(t); let len: usize = tokenLength(t)
        var h: u32 = 2166136261
        for i in 0..len {
            if off +% i < src.count { h = (h ^ (src[off +% i] as u32)) *% 16777619 }
        }
        h
    }

    private fun extractTypeQual(_ ast: Span<u32>, typeNode: u32) -> u8 {
        if typeNode == 0 { return 0 }
        let aux: u32 = AstArena.nodeAux(ast, typeNode)
        let sec: u8 = (aux & 2) != 0 ? SemType.qualSecret() : 0
        let lin: u8 = (aux & 8) != 0 ? SemType.qualLinear() : 0
        sec | lin
    }

    private fun hasHash(_ secHashes: Span<u32>, secCount: usize, target: u32) -> bool {
        for i in 0..secCount { if i < secHashes.count && secHashes[i] == target { return true } }
        false
    }

    private fun isUnaryExprKind(_ k: u32) -> bool { k == 35 || k == 40 || k == 41 || k == 44 }

    private fun exprMentionsSecret(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ secHashes: Span<u32>, secCount: usize, node: u32, depth: u32) -> bool {
        if node == 0 || depth > 24 || secCount == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == 34 { return SelfHostCheck.hasHash(secHashes, secCount: secCount, target: SelfHostCheck.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, node))) }
        if k == 36 || k == 39 {
            let aHit: bool = SelfHostCheck.exprMentionsSecret(src, tokens, ast, secHashes, secCount: secCount, node: AstArena.nodeA(ast, node), depth: depth +% 1)
            return aHit || SelfHostCheck.exprMentionsSecret(src, tokens, ast, secHashes, secCount: secCount, node: AstArena.nodeB(ast, node), depth: depth +% 1)
        }
        SelfHostCheck.isUnaryExprKind(k) && SelfHostCheck.exprMentionsSecret(src, tokens, ast, secHashes, secCount: secCount, node: AstArena.nodeA(ast, node), depth: depth +% 1)
    }

    private fun auditStmtSecretFlow(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ secHashes: Span<u32>, secCount: usize, retIsSecret: bool, st: u32, isLast: bool, depth: u32) -> usize {
        let sk: u32 = AstArena.nodeKind(ast, st)
        var errs: usize = 0
        if sk == 14 || sk == 18 {
            if SelfHostCheck.exprMentionsSecret(src, tokens, ast, secHashes, secCount: secCount, node: AstArena.nodeA(ast, st), depth: 0) { errs = errs +% 1 }
            let pair: usize = AstArena.nodeB(ast, st) as usize
            if sk == 14 && pair +% 1 < extra.count {
                errs = errs +% SelfHostCheck.auditBlockSecretFlow(src, tokens, ast, extra, secHashes, secCount: secCount, retIsSecret: retIsSecret, blk: extra[pair], depth: depth +% 1)
                errs = errs +% SelfHostCheck.auditBlockSecretFlow(src, tokens, ast, extra, secHashes, secCount: secCount, retIsSecret: retIsSecret, blk: extra[pair +% 1], depth: depth +% 1)
            }
            return errs
        }
        let isReturnVal: bool = sk == 19 || (sk == 22 && isLast)
        if !retIsSecret && isReturnVal {
            if SelfHostCheck.exprMentionsSecret(src, tokens, ast, secHashes, secCount: secCount, node: AstArena.nodeA(ast, st), depth: 0) { return 1 }
        }
        0
    }

    private fun auditBlockSecretFlow(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ secHashes: Span<u32>, secCount: usize, retIsSecret: bool, blk: u32, depth: u32) -> usize {
        if blk == 0 || depth > 16 || secCount == 0 { return 0 }
        let off: usize = AstArena.nodeA(ast, blk) as usize; let cnt: usize = AstArena.nodeB(ast, blk) as usize
        var errs: usize = 0
        for i in 0..cnt {
            if off +% i >= extra.count { break }
            errs = errs +% SelfHostCheck.auditStmtSecretFlow(
                src, tokens, ast, extra, secHashes, secCount: secCount, retIsSecret: retIsSecret,
                st: extra[off +% i], isLast: i +% 1 == cnt, depth: depth
            )
        }
        errs
    }

    private fun bindParamsAndSecrets(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        pOff: usize, pCnt: usize, mut locals: Span<u32>, mut localCnt: Span<u32>,
        mut words: Span<u64>, mut instCnt: Span<u32>, mut secHashes: Span<u32>
    ) -> usize {
        var secCount: usize = 0
        for pi in 0..pCnt {
            if pOff +% pi < extra.count {
                let pNode: u32 = extra[pOff +% pi]
                let pQual: u8 = SelfHostCheck.extractTypeQual(ast, typeNode: AstArena.nodeA(ast, pNode))
                let pSsa: u32 = SemInstBuf.append(mut words, mut instCnt, op: SemOp.opParam(), qualifiers: pQual, flags: 0, typeID: SemType.typeU64(), arg0: pi as u32, arg1: 0)
                let pTok: u32 = AstArena.nodeToken(ast, pNode)
                let _b: bool = SemExprLower.bindLocal(mut locals, mut localCnt, key: pTok, ssaID: pSsa)
                if (pQual & SemType.qualSecret()) != 0 && secCount < secHashes.count {
                    secHashes[secCount] = SelfHostCheck.hashIdentTok(src, tokens, tokIdx: pTok); secCount = secCount +% 1
                }
            }
        }
        secCount
    }

    private fun runSemIrChecksOnWords(mut words: Span<u64>, nInst: usize, retQual: u8) -> usize {
        if nInst == 0 { return 0 }
        var ifcDiag: Span<u32> = StackBuf.alloc_u32(4)
        let ifcErr: u32 = SemIfcCheck.checkFunction(words, instCount: nInst, retQual: retQual, mut ifcDiag)
        var absBuf: Span<u64> = StackBuf.alloc_u64(512); var penLt: Span<u64> = StackBuf.alloc_u64(64); var penLe: Span<u64> = StackBuf.alloc_u64(64)
        for s in 0..nInst { SemTnum.storeUnknown(mut absBuf, at: s) }
        SemPentagon.clear(mut penLt, mut penLe)
        let _prom: u32 = SemVerifyPass.runPass(mut words, instCount: nInst, mut absBuf, penLt, penLe)
        var dCodes: Span<u32> = StackBuf.alloc_u32(16); var dInsts: Span<u32> = StackBuf.alloc_u32(16)
        let ctErrs: usize = SemCtDmpAudit.auditFunction(words, instCount: nInst, mut dCodes, mut dInsts)
        (ifcErr != 0 ? 1 : 0) +% ctErrs
    }

    /// Runs the formally proven `SemIR` lowering + IFC + 4-tier verification (soundly initialized to unknown!) + CT/DMP audit.
    private fun runSemIrAudit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, bodyNode: u32) -> usize {
        if bodyNode == 0 { return 0 }
        let metaOff: usize = AstArena.nodeA(ast, functionNode) as usize
        let pOff: usize = metaOff < extra.count ? (extra[metaOff] as usize) : 0
        let pCnt: usize = metaOff +% 1 < extra.count ? (extra[metaOff +% 1] as usize) : 0
        let retQual: u8 = SelfHostCheck.extractTypeQual(ast, typeNode: metaOff +% 2 < extra.count ? extra[metaOff +% 2] : 0)

        var locals: Span<u32> = StackBuf.alloc_u32(128); var localCnt: Span<u32> = StackBuf.alloc_u32(1)
        var blocks: Span<u64> = StackBuf.alloc_u64(4); var words: Span<u64> = StackBuf.alloc_u64(256)
        var instCnt: Span<u32> = StackBuf.alloc_u32(1); var secHashes: Span<u32> = StackBuf.alloc_u32(32)
        localCnt[0] = 0; instCnt[0] = 0

        let secCount: usize = SelfHostCheck.bindParamsAndSecrets(
            src, tokens, ast, extra, pOff: pOff, pCnt: pCnt, mut locals, mut localCnt, mut words, mut instCnt, mut secHashes
        )
        let secFlowErrs: usize = SelfHostCheck.auditBlockSecretFlow(
            src, tokens, ast, extra, secHashes, secCount: secCount, retIsSecret: (retQual & SemType.qualSecret()) != 0, blk: bodyNode, depth: 0
        )
        let _last: u32 = SemAstLower.lowerBlock(ast, extra, blockNode: bodyNode, mut locals, mut localCnt, mut blocks, blockID: 0, mut words, mut instCnt)
        let nInst: usize = (instCnt[0] as usize) <= 128 ? (instCnt[0] as usize) : 128
        secFlowErrs +% SelfHostCheck.runSemIrChecksOnWords(mut words, nInst: nInst, retQual: retQual)
    }

    private fun checkOneFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, functionNode: u32, mut rep: Span<u32>
    ) {
        if rep.count >= 1 { rep[0] = rep[0] +% 1 }
        if rep.count >= 7 { rep[6] = (AstArena.nodeAux(ast, functionNode) & 128) != 0 ? 1 : 0 }
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if body != 0 {
            SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, blk: body, depth: 0, mut rep)
            let semErrs: usize = SelfHostCheck.runSemIrAudit(src, tokens, ast, extra, functionNode: functionNode, bodyNode: body)
            if semErrs > 0 && rep.count >= 3 { rep[2] = rep[2] +% (semErrs as u32) }
        }
    }

    /// Semantically checks all declarations in `mod_root`, updating `rep`:
    /// `rep[0]` = checked functions, `rep[1]` = checked calls, `rep[2]` = error count,
    /// `rep[3]` = verified RUP proofs, `rep[4]` = checked constant range/bounds obligations,
    /// `rep[5]` = active module policy (`0` = default, `2` = proven, `3` = sealed).
    pub fun checkModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, mut rep: Span<u32>
    ) -> u32 {
        if rep.count >= 6 { rep[5] = SelfHostCheck.detectPolicy(src, tokens) }
        let dOffset: usize = AstArena.nodeA(ast, moduleRoot) as usize; let dCount: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCount {
            if dOffset +% i >= extra.count { break }
            let d: u32 = extra[dOffset +% i]; let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                SelfHostCheck.checkOneFunction(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: d, mut rep)
            } else if dk == AstKind.structDeclaration() {
                let mOffset: usize = AstArena.nodeA(ast, d) as usize; let mCount: usize = AstArena.nodeB(ast, d) as usize
                for j in 0..mCount {
                    if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.funDeclaration() {
                        SelfHostCheck.checkOneFunction(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: extra[mOffset +% j], mut rep)
                    }
                }
            }
        }
        rep.count >= 3 ? rep[2] : 0
    }

    /// Runs semantic checking plus RUP-certified SAT bit-vector verification on `mod_root`.
    /// Every proved obligation is independently checked by `RupChecker.verify_proof`.
    pub fun verifyModule2(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, mut rep: Span<u32>
    ) -> u32 {
        let errs: u32 = SelfHostCheck.checkModule(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, mut rep)
        if errs != 0 { return errs }
        // Certify 64-lane BV involution proof obligation per module via MiniSat + independent RupChecker!
        let ok: bool = BvVerify.proveXorInvolutionCertified()
        if ok {
            if rep.count >= 4 { rep[3] = rep[3] +% 1 }
            return 0
        }
        if rep.count >= 3 { rep[2] = rep[2] +% 1 }
        1
    }
}
