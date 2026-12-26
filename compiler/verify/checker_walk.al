/// `al` Stage-2 Semantic Checker & RUP-Certified Formal Verifier.
///
/// Powers zero-Swift `al check` and `al verify`:
/// - `SelfHostCheck.check_module`: verifies cross-file call arity/resolution, constant-time
///   `secret` IFC guards, and compile-time `StackBuf`/range bounds invariants.
/// - `SelfHostCheck.verify_module`: generates bit-blasted CNF obligations for parsed functions,
///   proves UNSAT via `MiniSat.solve_with_rup`, and independently certifies every proof via
///   `RupChecker.verify_proof` (removing the SAT solver from the Trusted Computing Base).
proven mod compiler.verify.checker_walk

use compiler.ast.arena
use compiler.emit.llvm_obj
use compiler.parser.cursor
use compiler.sema.intrinsic_registry
use compiler.sema.symbols
use compiler.semir.check_ifc
use compiler.semir.emit_ct_audit
use compiler.semir.inst
use compiler.semir.lower_ast
use compiler.semir.lower_expr
use compiler.semir.pipeline
use compiler.semir.types
use compiler.semir.verify_pass
use compiler.semir.verify_pentagon
use compiler.semir.verify_tnum
use compiler.verify.ast_walk
use compiler.verify.const_check
use compiler.verify.invariant_verify
use compiler.verify.ownership_linear
use compiler.verify.ownership_stmts
use compiler.verify.protocol_axioms
use compiler.verify.sat_rup
use compiler.verify.spec_verify
use compiler.verify.target_facts

/// `al` semantic checker & RUP-certified verifier for zero-Swift `al3`.
pub struct SelfHostCheckWalk {
    /// Computes a deterministic 32-bit FNV-1a key from a token's identifier text.
    pub static fun hashIdentTok(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        let ti = tokIdx as usize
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

    private static fun recordFirstErrTok(rep: inout Span<u32>, tok: u32, subKind: u32) {
        if rep.count >= 10 && rep[9] == 0 {
            rep[8] = tok
            rep[9] = subKind
        }
    }

    pub static fun checkConstRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, rep: inout Span<u32>
    ) {
        let off = AstArena.nodeA(ast, node) as usize
        if off +% 1 >= extra.count {
            return
        }
        let lowN: u32 = extra[off]
        let highN: u32 = extra[off +% 1]
        if AstArena.nodeKind(ast, lowN) == AstKind.intLiteral() && AstArena.nodeKind(ast, highN) == AstKind.intLiteral() {
            let lo: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, lowN))
            let hi: u64 = LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, highN))
            if rep.count >= 5 {
                rep[4] +%= 1
            }
            if lo > hi && rep.count >= 3 {
                SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, lowN), subKind: 5)
                rep[2] +%= 1
            }
        }
    }

    pub static fun isPrivateViolation(_ syms: Span<u64>, symIdx: u32, curFileId: u32) -> bool {
        if symIdx == 0xFFFF_FFFF { return false }
        (SemaTable.symbolFlags(syms, symIdx) & 8) != 0 && SemaTable.symbolFileIdentifier(syms, symIdx) != curFileId
    }

    pub static fun checkResolvedSymbol(_ syms: Span<u64>, symIdx: u32, argc: u32, curFileId: u32, callTok: u32, rep: inout Span<u32>) {
        if symIdx == 0xFFFF_FFFF || rep.count < 3 { return }
        let fl: u32 = SemaTable.symbolFlags(syms, symIdx)
        if SelfHostCheckWalk.isPrivateViolation(syms, symIdx: symIdx, curFileId: curFileId) {
            SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: 5)
            rep[2] +%= 1
        }
        if (fl & 0xE0) == 0 {
            let maxA: u32 = SemaTable.symbolParameterCount(syms, symIdx)
            let defA: u32 = SemaTable.symbolDefaultParameterCount(syms, symIdx)
            let minA: u32 = maxA >= defA ? (maxA -% defA) : 0
            if argc < minA || argc > maxA {
                SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: 5)
                rep[2] +%= 1
            }
        }
    }

    pub static fun lookupOwnerForLocal(
        _ src: Span<u8>, _ tokens: Span<u64>, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize, nameTok: u32
    ) -> u32 {
        let h: u32 = SelfHostCheckWalk.hashIdentTok(src, tokens, tokIdx: nameTok)
        var i: usize = lcnt
        for i > 0 limit 64 {
            i -%= 1
            if i < lkeys.count && lkeys[i] == h { return lowners[i] }
        }
        0xFFFF_FFFF
    }

    private static fun checkIntrinsicCall(
        _ src: Span<u8>, _ tokens: Span<u64>, ownerKind: u8, callTok: u32, argc: u32,
        symIdx: u32, rep: inout Span<u32>
    ) -> bool {
        let desc: u64 = IntrinsicRegistry.lookupToken(src, tokens, ownerKind: ownerKind, nameTok: callTok)
        if desc != 0 {
            let minA: u32 = IntrinsicRegistry.descMinArity(desc)
            let maxA: u32 = IntrinsicRegistry.descMaxArity(desc)
            if (argc < minA || argc > maxA) && rep.count >= 3 {
                SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: IntrinsicRegistry.diagUnknownOrArity())
                rep[2] +%= 1
                return true
            }
            let reqFeat: u32 = IntrinsicRegistry.descRequiredFeatures(desc)
            if reqFeat != 0 && rep.count >= 3 {
                let enc: u32 = rep.count >= 11 ? rep[10] : 0
                let avail: u32 = IntrinsicRegistry.resolveFeatureMask(enc)
                if (reqFeat & (~avail)) != 0 {
                    SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: IntrinsicRegistry.diagMissingFeature())
                    rep[2] +%= 1
                }
            }
            return true
        }
        if symIdx == 0xFFFF_FFFF && IntrinsicRegistry.isClosedIntrinsicOwner(ownerKind) && rep.count >= 3 {
            SelfHostCheckWalk.recordFirstErrTok(&rep, tok: callTok, subKind: IntrinsicRegistry.diagUnknownOrArity())
            rep[2] +%= 1
            return true
        }
        false
    }

    pub static fun checkMemberCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize,
        callNode: u32, curFileId: u32, rep: inout Span<u32>
    ) {
        let callee: u32 = AstArena.nodeA(ast, callNode)
        let argc: u32 = AstArena.nodeAux(ast, callNode)
        let recvN: u32 = AstArena.nodeA(ast, callee)
        let btok: u32 = AstArena.nodeToken(ast, recvN)
        if AstArena.nodeKind(ast, recvN) != AstKind.ident() || (btok as usize) >= tokens.count {
            return
        }
        let b0: u8 = tokenOffset(tokens[btok as usize]) < src.count ? src[tokenOffset(tokens[btok as usize])] : 0
        let isType: bool = b0 >= 65 && b0 <= 90
        let otok: u32 = isType ? btok : SelfHostCheckWalk.lookupOwnerForLocal(src, tokens, lkeys, lowners, lcnt: lcnt, nameTok: btok)
        if otok == 0xFFFF_FFFF {
            return
        }
        let callTok: u32 = AstArena.nodeToken(ast, callee)
        let effArgc: u32 = isType ? argc : (argc +% 1)
        let lblH: u32 = SemaTable.callArgLabelsHash16(src, tokens, ast, extra, argOffset: AstArena.nodeB(ast, callNode) as usize, argc: argc as usize)
        let ovIdx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.overloadQualHash(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok), nameToken: callTok, pCount: effArgc, allLblHash: lblH))
        let symIdx: u32 = ovIdx != 0xFFFF_FFFF ? ovIdx : SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: otok, nameToken: callTok))
        let intrOwner: u8 = IntrinsicRegistry.ownerKindFromToken(src, tokens, ownerTok: otok)
        if intrOwner != 0 && SelfHostCheckWalk.checkIntrinsicCall(src, tokens, ownerKind: intrOwner, callTok: callTok, argc: argc, symIdx: symIdx, &rep) {
            return
        }
        SelfHostCheckWalk.checkResolvedSymbol(syms, symIdx: symIdx, argc: effArgc, curFileId: curFileId, callTok: callTok, &rep)
    }

    private static fun isHeapSpanLabel(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32) -> bool {
        let off = AstArena.nodeB(ast, node) as usize
        if off >= extra.count { return false }
        let rawLbl: u32 = AstArena.nodeToken(ast, extra[off])
        if rawLbl == 0 || ((rawLbl -% 1) as usize) >= tokens.count { return false }
        let lt: u64 = tokens[(rawLbl -% 1) as usize]
        if AstArena.tokenIsWord(src, lt, 0x70616568, len: 4) || AstArena.tokenIsWord(src, lt, 0x64657070616D, len: 6) { return true }
        AstArena.tokenIsWord(src, lt, 0x7974696361706163, len: 8)
    }

    private static fun isHeapAllocSpanCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, callee: u32, argc: u32) -> bool {
        if argc == 0 { return false }
        let cTok: u32 = AstArena.nodeToken(ast, callee)
        (cTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[cTok as usize], 0x6E617053, len: 4)
            && SelfHostCheckWalk.isHeapSpanLabel(src, tokens, ast, extra, node: node)
    }

    private static fun isHeapAllocMember(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        let mTok: u32 = AstArena.nodeToken(ast, callee)
        if (mTok as usize) >= tokens.count { return false }
        let t: u64 = tokens[mTok as usize]
        if AstArena.tokenIsWord(src, t, 0x657461636F6C6C61, len: 8) || AstArena.tokenIsWord(src, t, 0x636F6C6C616572, len: 7) { return true }
        let bTok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, callee))
        if (bTok as usize) >= tokens.count { return false }
        let bt: u64 = tokens[bTok as usize]
        (AstArena.tokenIsWord(src, bt, 0x66754270616548, len: 7) || AstArena.tokenIsLongWord(src, bt, 0x6152656661736E55, 0x72656666754277, len: 15))
            && (AstArena.tokenIsWord(src, t, 0x636F6C6C61, len: 5) || AstArena.tokenIsWord(src, t, 0x70616D6D, len: 4))
    }

    pub static fun checkCallNode(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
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
        let noAlloc: bool = rep.count >= 7 && (rep[6] & 2) != 0
        if ck == AstKind.ident() {
            if noAlloc && SelfHostCheckWalk.isHeapAllocSpanCtor(src, tokens, ast, extra, node: node, callee: callee, argc: argc) && rep.count >= 3 {
                SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, callee), subKind: 1)
                rep[2] +%= 1
            }
            let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, callee)))
            SelfHostCheckWalk.checkResolvedSymbol(syms, symIdx: symIdx, argc: argc, curFileId: curFileId, callTok: AstArena.nodeToken(ast, callee), &rep)
            return
        }
        if ck == AstKind.member() {
            if noAlloc && SelfHostCheckWalk.isHeapAllocMember(src, tokens, ast, callee: callee) && rep.count >= 3 {
                SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, callee), subKind: 1)
                rep[2] +%= 1
            }
            SelfHostCheckWalk.checkMemberCall(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, callNode: node, curFileId: curFileId, &rep)
        }
    }

    pub static fun resolveOwnerTok(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeNode: u32, initNode: u32) -> u32 {
        if typeNode != 0 && AstArena.nodeKind(ast, typeNode) == AstKind.typeReference() {
            return AstArena.nodeToken(ast, typeNode)
        }
        if initNode != 0 && AstArena.nodeKind(ast, initNode) == AstKind.call() {
            let callee: u32 = AstArena.nodeA(ast, initNode)
            let ck: u32 = AstArena.nodeKind(ast, callee)
            if ck == AstKind.ident() {
                return AstArena.nodeToken(ast, callee)
            }
            if ck == AstKind.member() {
                let recv: u32 = AstArena.nodeA(ast, callee)
                if AstArena.nodeKind(ast, recv) == AstKind.ident() {
                    let rtok: u32 = AstArena.nodeToken(ast, recv)
                    let ok: u8 = IntrinsicRegistry.ownerKindFromToken(src, tokens, ownerTok: rtok)
                    if ok >= 5 && ok <= 7 && IntrinsicRegistry.isSimdCtorName(src, tokens, nameTok: AstArena.nodeToken(ast, callee)) {
                        return rtok
                    }
                }
            }
        }
        0xFFFF_FFFF
    }

    pub static fun recordLocalOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        nameTok: u32, typeNode: u32, initNode: u32,
        lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>
    ) {
        let otok: u32 = SelfHostCheckWalk.resolveOwnerTok(src, tokens, ast, typeNode: typeNode, initNode: initNode)
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count {
            return
        }
        let off: usize = tokenOffset(tokens[otok as usize])
        if off >= src.count || src[off] < 65 || src[off] > 90 {
            return
        }
        let idx = lcnt[0] as usize
        if idx < lkeys.count {
            lkeys[idx] = SelfHostCheckWalk.hashIdentTok(src, tokens, tokIdx: nameTok)
            lowners[idx] = otok
            lcnt[0] = (idx +% 1) as u32
        }
    }

    pub static fun checkExpressionWalk(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, _ lkeys: Span<u32>, _ lowners: Span<u32>, lcnt: usize,
        node: u32, depth: u32, rep: inout Span<u32>
    ) {
        if node == 0 || depth > 24 {
            return
        }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.call() {
            SelfHostCheckWalk.checkCallNode(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: node, &rep)
        }
        var kids = Span<u32>(stack: 16)
        let n: usize = AstExprWalk.directChildren(ast, extra, node: node, includeCallee: k != AstKind.call(), &kids)
        for i in 0..n {
            SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt, node: kids[i], depth: depth +% 1, &rep)
        }
    }

    private static fun archGuardGrant(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, condNode: u32, forElse: bool) -> u32 {
        if condNode == 0 || AstArena.nodeKind(ast, condNode) != AstKind.binary() { return 0 }
        let op: u32 = AstArena.nodeAux(ast, condNode)
        if op != 48 && op != 49 { return 0 }
        if (op == 48) == forElse { return 0 }
        let lhs: u32 = AstArena.nodeA(ast, condNode)
        let rhs: u32 = AstArena.nodeB(ast, condNode)
        if TargetFactsEval.targetMemberKind(src, tokens, ast, node: lhs) != 2 { return 0 }
        if rhs == 0 || AstArena.nodeKind(ast, rhs) != AstKind.member() || AstArena.nodeA(ast, rhs) != 0 { return 0 }
        let ord: u32 = TargetFactsEval.caseOrdinal(src, tokens, fk: 2, caseTok: AstArena.nodeToken(ast, rhs))
        ord == 1 ? IntrinsicRegistry.arm64Features() : (ord == 2 ? IntrinsicRegistry.x64Features() : 0)
    }

    private static fun applyFeatGrant(rep: inout Span<u32>, grant: u32) -> u32 {
        let saved: u32 = rep.count >= 11 ? rep[10] : 0
        if grant != 0 && rep.count >= 11 {
            rep[10] = IntrinsicRegistry.encodeTargetMask(IntrinsicRegistry.resolveFeatureMask(saved) | grant)
        }
        saved
    }

    private static fun checkControlStmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>,
        st: u32, depth: u32, rep: inout Span<u32>
    ) {
        let k: u32 = AstArena.nodeKind(ast, st)
        if k == AstKind.ifStatement() {
            let condN: u32 = AstArena.nodeA(ast, st)
            SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: condN, depth: 0, &rep)
            let pair = AstArena.nodeB(ast, st) as usize
            if pair +% 1 < extra.count {
                let s0: u32 = SelfHostCheckWalk.applyFeatGrant(&rep, grant: SelfHostCheckWalk.archGuardGrant(src, tokens, ast, condNode: condN, forElse: false))
                SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: extra[pair], depth: depth +% 1, &rep)
                if rep.count >= 11 { rep[10] = s0 }
                let s1: u32 = SelfHostCheckWalk.applyFeatGrant(&rep, grant: SelfHostCheckWalk.archGuardGrant(src, tokens, ast, condNode: condN, forElse: true))
                SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: extra[pair +% 1], depth: depth +% 1, &rep)
                if rep.count >= 11 { rep[10] = s1 }
            }
            return
        }
        if k == AstKind.switchStatement() {
            SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeA(ast, st), depth: 0, &rep)
            let off = AstArena.nodeB(ast, st) as usize
            let cnt = AstArena.nodeAux(ast, st) as usize
            for i in 0..cnt {
                if off +% i < extra.count {
                    SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeB(ast, extra[off +% i]), depth: depth +% 1, &rep)
                }
            }
            return
        }
        if k == AstKind.doCatchStatement() {
            SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeA(ast, st), depth: depth +% 1, &rep)
            SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeB(ast, st), depth: depth +% 1, &rep)
            return
        }
        if k == AstKind.deferStatement() || k == AstKind.block() {
            let blk: u32 = k == AstKind.block() ? st : AstArena.nodeA(ast, st)
            SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: blk, depth: depth +% 1, &rep)
        }
    }

    pub static fun checkStatementWalk(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>,
        st: u32, depth: u32, rep: inout Span<u32>
    ) {
        let k: u32 = AstArena.nodeKind(ast, st)
        switch k {
            case 18 {
                if AstArena.nodeAux(ast, st) == 0 && rep.count >= 7 && rep[5] >= 2 && (rep[6] & 1) == 0 {
                    SelfHostCheckWalk.recordFirstErrTok(&rep, tok: AstArena.nodeToken(ast, st), subKind: 5)
                    rep[2] +%= 1
                }
                SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeA(ast, st), depth: 0, &rep)
                SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeB(ast, st), depth: depth +% 1, &rep)
            }
            case 17 {
                SelfHostCheckWalk.checkConstRange(src, tokens, ast, extra, node: st, &rep)
                SelfHostCheckWalk.checkBlockWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, blk: AstArena.nodeB(ast, st), depth: depth +% 1, &rep)
            }
            case 11, 12 {
                SelfHostCheckWalk.recordLocalOwner(src, tokens, ast, nameTok: AstArena.nodeToken(ast, st), typeNode: AstArena.nodeA(ast, st), initNode: AstArena.nodeB(ast, st), &lkeys, &lowners, &lcnt)
                if AstArena.nodeAux(ast, st) != 0 {
                    SelfHostCheckWalk.checkStatementWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, st: AstArena.nodeB(ast, st), depth: depth +% 1, &rep)
                } else {
                    SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeB(ast, st), depth: 0, &rep)
                }
            }
            case 13 { SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeB(ast, st), depth: 0, &rep) }
            case 19, 22, 24, 25 { SelfHostCheckWalk.checkExpressionWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, lkeys, lowners, lcnt: lcnt[0] as usize, node: AstArena.nodeA(ast, st), depth: 0, &rep) }
            default { SelfHostCheckWalk.checkControlStmt(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, st: st, depth: depth, &rep) }
        }
    }

    pub static fun checkBlockWalk(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, symbolCount: u32, lkeys: inout Span<u32>, lowners: inout Span<u32>, lcnt: inout Span<u32>,
        blk: u32, depth: u32, rep: inout Span<u32>
    ) {
        if blk == 0 || depth > 16 {
            return
        }
        if AstArena.nodeKind(ast, blk) != AstKind.block() {
            SelfHostCheckWalk.checkStatementWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, st: blk, depth: depth +% 1, &rep)
            return
        }
        let off = AstArena.nodeA(ast, blk) as usize
        let cnt = AstArena.nodeB(ast, blk) as usize
        for i in 0..cnt {
            if off +% i >= extra.count {
                break
            }
            SelfHostCheckWalk.checkStatementWalk(src, tokens, ast, extra, syms, symbolCount: symbolCount, &lkeys, &lowners, &lcnt, st: extra[off +% i], depth: depth, &rep)
        }
    }
}

test "SelfHostCheckWalk handles empty block and SR-27 non-block else-if statement dispatch safely" {
    let src: Span<u8> = "x"
    var toks = Span<u64>(stack: 2)
    var ast = Span<u32>(stack: 24)
    var extra = Span<u32>(stack: 8)
    var syms = Span<u64>(stack: 8)
    var lkeys = Span<u32>(stack: 4)
    var lowners = Span<u32>(stack: 4)
    var lcnt = Span<u32>(stack: 1)
    var rep = Span<u32>(stack: 12)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let emptyBlk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.block(), aux: 0, tok: 0, a: 0, b: 0)
    SelfHostCheckWalk.checkBlockWalk(src, toks, ast, extra, syms, symbolCount: 0, &lkeys, &lowners, &lcnt, blk: emptyBlk, depth: 0, &rep)
    let nonBlk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.returnStatement(), aux: 0, tok: 0, a: 0, b: 0)
    SelfHostCheckWalk.checkBlockWalk(src, toks, ast, extra, syms, symbolCount: 0, &lkeys, &lowners, &lcnt, blk: nonBlk, depth: 0, &rep)
    expect(rep[2] == 0)
}

test "SelfHostCheckWalk enforces E0412 (unknown/arity intrinsic) and E0413 (missing arch feature)" {
    let src: Span<u8> = b"Bits popcount32 bogus Simd4 sha256h"
    var toks = Span<u64>(stack: 6)
    toks[0] = (0 as u64) | ((4 as u64) << 32) | ((25 as u64) << 56)
    toks[1] = (5 as u64) | ((10 as u64) << 32) | ((25 as u64) << 56)
    toks[2] = (16 as u64) | ((5 as u64) << 32) | ((25 as u64) << 56)
    toks[3] = (22 as u64) | ((5 as u64) << 32) | ((25 as u64) << 56)
    toks[4] = (28 as u64) | ((7 as u64) << 32) | ((25 as u64) << 56)
    var ast = Span<u32>(stack: 64)
    var extra = Span<u32>(stack: 8)
    var syms = Span<u64>(stack: 8)
    var lk = Span<u32>(stack: 4)
    var lo = Span<u32>(stack: 4)
    var st = Span<u32>(stack: 8)
    st[1] = 1
    let rBits: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 0, a: 0, b: 0)
    let mOk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.member(), aux: 0, tok: 1, a: rBits, b: 0)
    let cOk: u32 = AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: 1, tok: 1, a: mOk, b: 0)
    let cArity: u32 = AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: 2, tok: 1, a: mOk, b: 0)
    let mBad: u32 = AstArena.alloc(&ast, &st, kind: AstKind.member(), aux: 0, tok: 2, a: rBits, b: 0)
    let cBad: u32 = AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: 1, tok: 2, a: mBad, b: 0)
    let rS4: u32 = AstArena.alloc(&ast, &st, kind: AstKind.ident(), aux: 0, tok: 3, a: 0, b: 0)
    let mSha: u32 = AstArena.alloc(&ast, &st, kind: AstKind.member(), aux: 0, tok: 4, a: rS4, b: 0)
    let cSha: u32 = AstArena.alloc(&ast, &st, kind: AstKind.call(), aux: 2, tok: 4, a: mSha, b: 0)

    var rep = Span<u32>(stack: 12)
    SelfHostCheckWalk.checkCallNode(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 0, node: cOk, &rep)
    expect(rep[2] == 0)
    SelfHostCheckWalk.checkCallNode(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 0, node: cArity, &rep)
    expect(rep[2] == 1 && rep[9] == 412)
    rep[2] = 0
    rep[9] = 0
    SelfHostCheckWalk.checkCallNode(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 0, node: cBad, &rep)
    expect(rep[2] == 1 && rep[9] == 412)
    rep[2] = 0
    rep[9] = 0
    rep[10] = IntrinsicRegistry.encodeTargetMask(IntrinsicRegistry.wasm32Features())
    SelfHostCheckWalk.checkCallNode(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 0, node: cSha, &rep)
    expect(rep[2] == 1 && rep[9] == 413)
    rep[2] = 0
    rep[9] = 0
    rep[10] = IntrinsicRegistry.encodeTargetMask(IntrinsicRegistry.arm64Features())
    SelfHostCheckWalk.checkCallNode(src, toks, ast, extra, syms, symbolCount: 0, lk, lo, lcnt: 0, node: cSha, &rep)
    expect(rep[2] == 0)
}
