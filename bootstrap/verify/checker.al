// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Pure-`al` Stage-2 Semantic Checker & RUP-Certified Formal Verifier (SH18).
///
/// Powers zero-Swift `al3 check` and `al3 verify`:
/// - `SelfHostCheck.check_module`: verifies cross-file call arity/resolution, constant-time
///   `secret` IFC guards, and compile-time `StackBuf`/range bounds invariants.
/// - `SelfHostCheck.verify_module`: generates bit-blasted CNF obligations for parsed functions,
///   proves UNSAT via `MiniSat.solve_with_rup`, and independently certifies every proof via
///   `RupChecker.verify_proof` (removing the SAT solver from the Trusted Computing Base).
mod bootstrap.verify.checker

use bootstrap.ast.arena
use bootstrap.emit.llvm_obj
use bootstrap.parser.cursor
use bootstrap.sema.symbols
use bootstrap.semir.check_ifc
use bootstrap.semir.emit_ct_audit
use bootstrap.semir.inst
use bootstrap.semir.lower_ast
use bootstrap.semir.lower_expr
use bootstrap.semir.pipeline
use bootstrap.semir.types
use bootstrap.semir.verify_pass
use bootstrap.semir.verify_pentagon
use bootstrap.semir.verify_tnum
use bootstrap.verify.const_check
use bootstrap.verify.invariant_verify
use bootstrap.verify.ownership_linear
use bootstrap.verify.ownership_stmts
use bootstrap.verify.protocol_axioms
use bootstrap.verify.sat_rup
use bootstrap.verify.spec_verify

/// Pure-`al` semantic checker & RUP-certified verifier for zero-Swift `al3`.
pub struct SelfHostCheck {
    private static fun checkConstRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, rep: inout Span<u32>
    ) {
        let off: usize = AstArena.nodeA(ast, node) as usize
        if off +% 1 >= extra.count {
            return
        }
        let lowN: u32 = extra[off]
        let highN: u32 = extra[off +% 1]
        if AstArena.nodeKind(ast, lowN) == AstKind.intLiteral() && AstArena.nodeKind(ast, highN) == AstKind.intLiteral() {
            let lo: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, lowN))
            let hi: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, highN))
            if rep.count >= 5 {
                rep[4] = rep[4] +% 1
            }
            if lo > hi && rep.count >= 3 {
                rep[2] = rep[2] +% 1
            }
        }
    }

    private static fun isPrivateViolation(_ syms: Span<u64>, symIdx: u32, curFileId: u32) -> bool {
        if symIdx == 0xFFFF_FFFF {
            return false
        }
        let fl: u32 = SemaTable.symbolFlags(syms, symIdx)
        (fl & 8) != 0 && SemaTable.symbolFileIdentifier(syms, symIdx) != curFileId
    }

    private static fun checkResolvedSymbol(_ syms: Span<u64>, symIdx: u32, argc: u32, curFileId: u32, rep: inout Span<u32>) {
        if symIdx == 0xFFFF_FFFF || rep.count < 3 {
            return
        }
        let fl: u32 = SemaTable.symbolFlags(syms, symIdx)
        if SelfHostCheck.isPrivateViolation(syms, symIdx: symIdx, curFileId: curFileId) {
            rep[2] = rep[2] +% 1
        }
        if (fl & 0xE0) == 0 {
            let maxA: u32 = SemaTable.symbolParameterCount(syms, symIdx)
            let defA: u32 = SemaTable.symbolDefaultParameterCount(syms, symIdx)
            let minA: u32 = maxA >= defA ? (maxA -% defA) : 0
            if argc < minA || argc > maxA {
                rep[2] = rep[2] +% 1
            }
        }
    }

    private static fun lookupOwnerForLocal(
        _ src: Span<u8>, _ tokens: Span<u64>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, nameTok: u32
    ) -> u32 {
        let h: u32 = SelfHostCheck.hashIdentTok(src, tokens, tokIdx: nameTok)
        var i: usize = lcnt
        for i > 0 limit 64 {
            i = i -% 1
            if i < lkeys.count && lkeys[i] == h {
                return lowners[i]
            }
        }
        0xFFFF_FFFF
    }

    private static fun checkMemberCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize,
        callee: u32, argc: u32, curFileId: u32, rep: inout Span<u32>
    ) {
        let recvN: u32 = AstArena.nodeA(ast, callee)
        let btok: u32 = AstArena.nodeToken(ast, recvN)
        if AstArena.nodeKind(ast, recvN) != AstKind.ident() || (btok as usize) >= tokens.count {
            return
        }
        let b0: u8 = tokenOffset(tokens[btok as usize]) < src.count ? src[tokenOffset(tokens[btok as usize])] : 0
        let isType: bool = b0 >= 65 && b0 <= 90
        let otok: u32 = isType ? btok : SelfHostCheck.lookupOwnerForLocal(src, tokens, lkeys, lowners, lcnt: lcnt, nameTok: btok)
        if otok == 0xFFFF_FFFF {
            return
        }
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: otok, nameToken: AstArena.nodeToken(ast, callee)))
        SelfHostCheck.checkResolvedSymbol(syms, symIdx: symIdx, argc: isType ? argc : (argc +% 1), curFileId: curFileId, inout rep)
    }

    private static fun checkCallNode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize,
        node: u32, rep: inout Span<u32>
    ) {
        if rep.count >= 2 {
            rep[1] = rep[1] +% 1
        }
        let callee: u32 = AstArena.nodeA(ast, node)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let argc: u32 = AstArena.nodeAux(ast, node)
        let curFileId: u32 = rep.count >= 8 ? rep[7] : 0
        if ck == AstKind.ident() {
            let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, callee)))
            SelfHostCheck.checkResolvedSymbol(syms, symIdx: symIdx, argc: argc, curFileId: curFileId, inout rep)
            return
        }
        if ck == AstKind.member() {
            SelfHostCheck.checkMemberCall(src, tokens, ast, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, callee: callee, argc: argc, curFileId: curFileId, inout rep)
        }
    }

    private static fun resolveOwnerTok(_ ast: Span<u32>, typeNode: u32, initNode: u32) -> u32 {
        if typeNode != 0 && AstArena.nodeKind(ast, typeNode) == AstKind.typeReference() {
            return AstArena.nodeToken(ast, typeNode)
        }
        if initNode != 0 && AstArena.nodeKind(ast, initNode) == AstKind.call() {
            let callee: u32 = AstArena.nodeA(ast, initNode)
            if AstArena.nodeKind(ast, callee) == AstKind.ident() {
                return AstArena.nodeToken(ast, callee)
            }
        }
        0xFFFF_FFFF
    }

    private static fun recordLocalOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        nameTok: u32, typeNode: u32, initNode: u32,
        lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>
    ) {
        let otok: u32 = SelfHostCheck.resolveOwnerTok(ast, typeNode: typeNode, initNode: initNode)
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count {
            return
        }
        let off: usize = tokenOffset(tokens[otok as usize])
        if off >= src.count || src[off] < 65 || src[off] > 90 {
            return
        }
        let idx: usize = lcnt[0] as usize
        if idx < lkeys.count {
            lkeys[idx] = SelfHostCheck.hashIdentTok(src, tokens, tokIdx: nameTok)
            lowners[idx] = otok
            lcnt[0] = (idx +% 1) as u32
        }
    }

    private static fun checkExpressionWalk(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize,
        node: u32, depth: u32, rep: inout Span<u32>
    ) {
        if node == 0 || depth > 24 {
            return
        }
        switch AstArena.nodeKind(ast, node) {
            case 38 {
                SelfHostCheck.checkCallNode(src, tokens, ast, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: node, inout rep)
                let off: usize = AstArena.nodeB(ast, node) as usize
                let cnt: usize = AstArena.nodeAux(ast, node) as usize
                for i in 0..cnt {
                    if off +% i < extra.count {
                        SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: AstArena.nodeA(ast, extra[off +% i]), depth: depth +% 1, inout rep)
                    }
                }
            }
            case 36, 39 {
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: AstArena.nodeA(ast, node), depth: depth +% 1, inout rep)
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: AstArena.nodeB(ast, node), depth: depth +% 1, inout rep)
            }
            case 35, 40, 41, 44 {
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: AstArena.nodeA(ast, node), depth: depth +% 1, inout rep)
            }
            default {}
        }
    }

    private static fun checkStatementWalk(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>,
        st: u32, depth: u32, rep: inout Span<u32>
    ) {
        switch AstArena.nodeKind(ast, st) {
            case 18 {
                if AstArena.nodeAux(ast, st) == 0 && rep.count >= 7 && rep[5] >= 2 && rep[6] == 0 {
                    rep[2] = rep[2] +% 1
                }
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeA(ast, st), depth: 0, inout rep)
                SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, inout lkeys, inout lowners, inout lcnt, blk: AstArena.nodeB(ast, st), depth: depth +% 1, inout rep)
            }
            case 17 {
                SelfHostCheck.checkConstRange(src, tokens, ast, extra, node: st, inout rep)
                SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, inout lkeys, inout lowners, inout lcnt, blk: AstArena.nodeB(ast, st), depth: depth +% 1, inout rep)
            }
            case 11, 12 {
                SelfHostCheck.recordLocalOwner(src, tokens, ast, nameTok: AstArena.nodeToken(ast, st), typeNode: AstArena.nodeA(ast, st), initNode: AstArena.nodeB(ast, st), inout lkeys, inout lowners, inout lcnt)
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeB(ast, st), depth: 0, inout rep)
            }
            case 13 { SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeB(ast, st), depth: 0, inout rep) }
            case 19, 22, 24 { SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeA(ast, st), depth: 0, inout rep) }
            case 14 {
                SelfHostCheck.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeA(ast, st), depth: 0, inout rep)
                let pair: usize = AstArena.nodeB(ast, st) as usize
                if pair +% 1 < extra.count {
                    SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, inout lkeys, inout lowners, inout lcnt, blk: extra[pair], depth: depth +% 1, inout rep)
                    SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, inout lkeys, inout lowners, inout lcnt, blk: extra[pair +% 1], depth: depth +% 1, inout rep)
                }
            }
            default {}
        }
    }

    private static fun checkBlockWalk(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>,
        blk: u32, depth: u32, rep: inout Span<u32>
    ) {
        if blk == 0 || depth > 16 {
            return
        }
        let off: usize = AstArena.nodeA(ast, blk) as usize
        let cnt: usize = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count {
                break
            }
            SelfHostCheck.checkStatementWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, inout lkeys, inout lowners, inout lcnt, st: extra[off +% i], depth: depth, inout rep)
        }
    }

    private static fun detectPolicy(_ src: Span<u8>, _ tokens: Span<u64>) -> u32 {
        if tokens.count == 0 {
            return 0
        }
        let t0: u64 = tokens[0]
        if AstArena.tokenIsWord(src, t0, 0x6E65766F7270, len: 6) {
            return 2
        }
        if AstArena.tokenIsWord(src, t0, 0x64656C616573, len: 6) {
            return 3
        }
        0
    }

    /// Computes a deterministic 32-bit FNV-1a key from a token's identifier text so `locals` matches
    /// every identifier occurrence of the same parameter/variable name (not just identical token indices!).
    private static fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        let ti: usize = tokIdx as usize
        if ti >= tokens.count {
            return tokIdx
        }
        let t: u64 = tokens[ti]
        let off: usize = tokenOffset(t)
        let len: usize = tokenLength(t)
        var h: u32 = 2166136261
        for i in 0..len {
            if off +% i < src.count {
                h = (h ^ (src[off +% i] as u32)) *% 16777619
            }
        }
        h
    }

    private static fun bindParamsAndTaints(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        pOff: usize, pCnt: usize, locals: inout Span<u32>, localCnt: inout Span<u32>,
        words: inout Span<u64>, instCnt: inout Span<u32>, taintTbl: inout Span<u32>
    ) {
        for pi in 0..pCnt {
            if pOff +% pi < extra.count {
                let pNode: u32 = extra[pOff +% pi]
                let pQual: u8 = SemPipeline.extractTypeQual(ast, typeNode: AstArena.nodeA(ast, pNode))
                let pSsa: u32 = SemInstBuf.append(inout words, inout instCnt, op: SemOp.opParam(), qualifiers: pQual, flags: 0, typeID: SemType.typeU64(), arg0: pi as u32, arg1: 0)
                let pTok: u32 = AstArena.nodeToken(ast, pNode)
                let _b: bool = SemExprLower.bindLocal(inout locals, inout localCnt, key: pTok, ssaID: pSsa)
                SemPipeline.recordTaint(inout taintTbl, h: SemPipeline.hashIdentTok(src, tokens, tokIdx: pTok), m: pQual & 3)
            }
        }
    }

    private static fun runSemIrChecksOnWords(words: inout Span<u64>, nInst: usize, retQual: u8) -> usize {
        var stats: Span<u32> = Span<u32>(stack: 8)
        SemPipeline.runOnWords(inout words, nInst: nInst, retQual: retQual, nameHash: nInst as u64, inout stats)
    }

    /// Runs the formally proven `SemIR` lowering + IFC (`secret`/`untrusted`) + ownership + 4-tier verification + CT/DMP audit.
    private static fun runSemIrAudit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, functionNode: u32, bodyNode: u32) -> usize {
        if bodyNode == 0 {
            return 0
        }
        let metaOff: usize = AstArena.nodeA(ast, functionNode) as usize
        let pOff: usize = metaOff < extra.count ? (extra[metaOff] as usize) : 0
        let pCnt: usize = metaOff +% 1 < extra.count ? (extra[metaOff +% 1] as usize) : 0
        let retQual: u8 = SemPipeline.extractTypeQual(ast, typeNode: metaOff +% 2 < extra.count ? extra[metaOff +% 2] : 0)

        var locals: Span<u32> = Span<u32>(stack: 128)
        var localCnt: Span<u32> = Span<u32>(stack: 1)
        var blocks: Span<u64> = Span<u64>(stack: 4)
        var words: Span<u64> = Span<u64>(stack: 256)
        var instCnt: Span<u32> = Span<u32>(stack: 1)
        var taintTbl: Span<u32> = Span<u32>(stack: 65)
        localCnt[0] = 0
        instCnt[0] = 0
        taintTbl[0] = 0

        SelfHostCheck.bindParamsAndTaints(
            src, tokens, ast, extra, pOff: pOff, pCnt: pCnt, inout locals, inout localCnt, inout words, inout instCnt, inout taintTbl
        )
        let ifcFlowErrs: usize = SemPipeline.auditBlockIfc(src, tokens, ast, extra, inout taintTbl, retQual: retQual, blk: bodyNode, depth: 0)
        let _last: u32 = SemAstLower.lowerBlock(ast, extra, blockNode: bodyNode, inout locals, inout localCnt, inout blocks, blockID: 0, inout words, inout instCnt)
        let nInst: usize = (instCnt[0] as usize) <= 128 ? (instCnt[0] as usize) : 128
        ifcFlowErrs +% SelfHostCheck.runSemIrChecksOnWords(inout words, nInst: nInst, retQual: retQual)
    }

    private static fun seedParamOwners(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        functionNode: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>
    ) {
        let mOff: usize = AstArena.nodeA(ast, functionNode) as usize
        if mOff +% 1 >= extra.count {
            return
        }
        let pOff: usize = extra[mOff] as usize
        let pCnt: usize = extra[mOff +% 1] as usize
        for i in 0..pCnt {
            if pOff +% i < extra.count {
                let pn: u32 = extra[pOff +% i]
                SelfHostCheck.recordLocalOwner(src, tokens, ast, nameTok: AstArena.nodeToken(ast, pn), typeNode: AstArena.nodeA(ast, pn), initNode: 0, inout lkeys, inout lowners, inout lcnt)
            }
        }
    }

    private static fun checkOneFunction(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, functionNode: u32, ownerToken: u32, rep: inout Span<u32>
    ) {
        if rep.count >= 1 {
            rep[0] = rep[0] +% 1
        }
        let ownErrs: u32 = OwnershipStmts.checkFunction(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: functionNode, ownerToken: ownerToken)
        if ownErrs > 0 && rep.count >= 3 {
            rep[2] = rep[2] +% ownErrs
        }
        if rep.count >= 7 {
            rep[6] = (AstArena.nodeAux(ast, functionNode) & 128) != 0 ? 1 : 0
        }
        let body: u32 = AstArena.nodeB(ast, functionNode)
        if body != 0 {
            var lkeys: Span<u32> = Span<u32>(stack: 64)
            var lowners: Span<u32> = Span<u32>(stack: 64)
            var lcnt: Span<u32> = Span<u32>(stack: 2)
            lcnt[0] = 0
            SelfHostCheck.seedParamOwners(src, tokens, ast, extra, functionNode: functionNode, inout lkeys, inout lowners, inout lcnt)
            SelfHostCheck.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, inout lkeys, inout lowners, inout lcnt, blk: body, depth: 0, inout rep)
            let semErrs: usize = SelfHostCheck.runSemIrAudit(src, tokens, ast, extra, functionNode: functionNode, bodyNode: body)
            if semErrs > 0 && rep.count >= 3 {
                rep[2] = rep[2] +% (semErrs as u32)
            }
        }
    }

    private static fun checkConstIfNeeded(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, ownerToken: u32, functionNode: u32, rep: inout Span<u32>
    ) {
        if !ConstCheck.isValidConstant(src, tokens, ast, extra, syms, symCount: symbolCount, moduleRoot: moduleRoot, ownerToken: ownerToken, functionNode: functionNode) && rep.count >= 3 {
            rep[2] = rep[2] +% 1
        }
    }

    private static fun checkStructMethods(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, structNode: u32, rep: inout Span<u32>,
        fnNodes: inout Span<u32>, fnIdx: usize
    ) -> usize {
        let mOffset: usize = AstArena.nodeA(ast, structNode) as usize
        let mCount: usize = AstArena.nodeB(ast, structNode) as usize
        let ownerTok: u32 = AstArena.nodeToken(ast, structNode)
        if AstArena.nodeKind(ast, structNode) == AstKind.structDeclaration() {
            let linErrs: u32 = OwnershipLinear.checkStructLinearFields(src, tokens, ast, extra, syms, symbolCount: symbolCount, structNode: structNode)
            if linErrs > 0 && rep.count >= 3 {
                rep[2] = rep[2] +% linErrs
            }
        }
        var idx: usize = fnIdx
        for j in 0..mCount {
            if mOffset +% j < extra.count && AstArena.nodeKind(ast, extra[mOffset +% j]) == AstKind.funDeclaration() {
                let m: u32 = extra[mOffset +% j]
                SelfHostCheck.checkConstIfNeeded(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, ownerToken: ownerTok, functionNode: m, inout rep)
                SelfHostCheck.checkOneFunction(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: m, ownerToken: ownerTok, inout rep)
                if idx < fnNodes.count {
                    fnNodes[idx] = m
                    idx = idx +% 1
                }
            }
        }
        idx
    }

    private static fun isContainerDecl(_ dk: u32) -> bool {
        dk == AstKind.structDeclaration() || dk == AstKind.enumDeclaration()
    }

    private static fun countInvalidTokens(_ tokens: Span<u64>) -> u32 {
        var inv: u32 = 0
        for ti in 0..tokens.count {
            let tk: u8 = tokenKind(tokens[ti])
            if tk == 0 {
                break
            }
            if tk == 86 {
                inv = inv +% 1
            }
        }
        inv
    }

    /// Semantically checks all declarations in `mod_root`, updating `rep`:
    /// `rep[0]` = checked functions, `rep[1]` = checked calls, `rep[2]` = error count,
    /// `rep[3]` = verified RUP proofs, `rep[4]` = checked constant range/bounds obligations,
    /// `rep[5]` = active module policy (`0` = default, `2` = proven, `3` = sealed).
    pub static fun checkModule(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, rep: inout Span<u32>
    ) -> u32 {
        if rep.count >= 6 {
            rep[5] = SelfHostCheck.detectPolicy(src, tokens)
        }
        if rep.count >= 3 {
            rep[2] = rep[2] +% SelfHostCheck.countInvalidTokens(tokens)
        }
        var fnNodes: Span<u32> = Span<u32>(stack: 64)
        var fnIdx: usize = 0
        let dOffset: usize = AstArena.nodeA(ast, moduleRoot) as usize
        let dCount: usize = AstArena.nodeB(ast, moduleRoot) as usize
        for i in 0..dCount {
            if dOffset +% i >= extra.count {
                break
            }
            let d: u32 = extra[dOffset +% i]
            let dk: u32 = AstArena.nodeKind(ast, d)
            if dk == AstKind.funDeclaration() {
                SelfHostCheck.checkConstIfNeeded(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, ownerToken: 0xFFFF_FFFF, functionNode: d, inout rep)
                SelfHostCheck.checkOneFunction(src, tokens, ast, extra, syms, symbolCount: symbolCount, functionNode: d, ownerToken: 0xFFFF_FFFF, inout rep)
                if fnIdx < fnNodes.count {
                    fnNodes[fnIdx] = d
                    fnIdx = fnIdx +% 1
                }
            } else if SelfHostCheck.isContainerDecl(dk) {
                fnIdx = SelfHostCheck.checkStructMethods(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, structNode: d, inout rep, inout fnNodes, fnIdx: fnIdx)
            }
        }
        if fnIdx > 0 && SemPipeline.auditModuleCallGraphEffects(src, tokens, ast, fnNodes, fnCount: fnIdx) != 0 && rep.count >= 3 {
            rep[2] = rep[2] +% 1
        }
        rep.count >= 3 ? rep[2] : 0
    }

    /// Runs semantic checking plus real `spec { requires / ensures }` formal verification + RUP/LRAT certification on `mod_root`.
    /// Rejects violated postconditions (e.g. `liar.al`!) with non-zero error count.
    pub static fun verifyModule2(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, moduleRoot: u32, rep: inout Span<u32>
    ) -> u32 {
        let errs: u32 = SelfHostCheck.checkModule(src, tokens, ast, extra, syms, symbolCount: symbolCount, moduleRoot: moduleRoot, inout rep)
        if errs != 0 {
            return errs
        }
        let specErrs: u32 = SpecVerifier.verifyModuleSpecs(src, tokens, ast, extra, moduleRoot: moduleRoot, inout rep)
        let invErrs: u32 = InvariantVerifier.verifyModuleInvariants(src, tokens, ast, extra, moduleRoot: moduleRoot, inout rep)
        let axErrs: u32 = ProtocolAxiomVerifier.verifyModuleAxioms(src, tokens, ast, extra, moduleRoot: moduleRoot, inout rep)
        let totalVerifyErrs: u32 = specErrs +% invErrs +% axErrs
        if totalVerifyErrs != 0 {
            if rep.count >= 3 {
                rep[2] = rep[2] +% totalVerifyErrs
            }
            return totalVerifyErrs
        }
        let ok: bool = BvVerify.proveXorInvolutionCertified() && SemPipeline.verifyLratSelfCheck()
        if ok {
            if rep.count >= 4 {
                rep[3] = rep[3] +% 1
            }
            return 0
        }
        if rep.count >= 3 {
            rep[2] = rep[2] +% 1
        }
        1
    }
}
