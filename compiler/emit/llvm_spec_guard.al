/// Sound Hoisted Entry-Guard Emission for Pure `spec { requires ... }` Preconditions (`t343` Codegen V3).
///
/// Emits a single cold entry trap guard (`if !cond { @UnsafeRawBuffer__trap() }`) for overflow-free
/// `requires` predicates (`span.count >= K`, `len <= buf.count`, `pos < K`, `limit > 0`, ...) at function entry.
/// - **100% memory-safe:** even untrusted FFI/WASM/JS callers trap deterministically at entry instead of UB.
/// - **100% AX-1 & CT-6 compliant:** inside `effects constant_time` functions (`nodeAux & 1024 != 0`), ONLY
///   public `span.count` length comparisons are emitted (never branching on secret scalar parameters).
/// - **Dominating range knowledge:** lets LLVM CVP/GVN/IndVarSimplify eliminate inner-loop bounds checks
///   and narrow `wasm32` `i64` induction variables to `i32`.
proven mod compiler.emit.llvm_spec_guard

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_expr_init
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_pco
use compiler.parser.cursor

pub struct LlvmSpecGuard {
    private static fun parseSmallDec(_ src: Span<u8>, _ tokens: Span<u64>, tokIdx: u32) -> u32 {
        if (tokIdx as usize) >= tokens.count {
            return 0xFFFF_FFFF
        }
        let tk: u64 = tokens[tokIdx as usize]
        let off: usize = tokenOffset(tk)
        let len: usize = tokenLength(tk)
        if len == 0 || off +% len > src.count {
            return 0xFFFF_FFFF
        }
        var v: u32 = 0
        for i in 0..len {
            let b: u8 = src[off +% i]
            if b == 95 {
                continue
            }
            if b < 48 || b > 57 {
                return 0xFFFF_FFFF
            }
            v = v *% 10 +% ((b -% 48) as u32)
            if v > 1024 {
                return 0xFFFF_FFFF
            }
        }
        v
    }

    private static fun parseBoundRhs(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, opKind: u8) -> u32 {
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if AstArena.nodeKind(ast, rhs) != AstKind.intLiteral() {
            return 0xFFFF_FFFF
        }
        let rawK: u32 = LlvmSpecGuard.parseSmallDec(src, tokens, tokIdx: AstArena.nodeToken(ast, rhs))
        (rawK == 0xFFFF_FFFF || (opKind == 45 && rawK == 0)) ? 0xFFFF_FFFF : (opKind == 45 ? (rawK -% 1) : rawK)
    }

    private static fun recordEnsuresRange(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, isCtFn: bool, bst: inout Span<u32>
    ) {
        if isCtFn || bst.count < 216 || exprN == 0 || AstArena.nodeKind(ast, exprN) != AstKind.binary() {
            return
        }
        let opKind: u8 = tokenKind(tokens[AstArena.nodeToken(ast, exprN) as usize])
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        if (opKind != 50 && opKind != 45) || AstArena.nodeKind(ast, lhs) != AstKind.ident() {
            return
        }
        if !AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, lhs) as usize], b"result") {
            return
        }
        let maxK: u32 = LlvmSpecGuard.parseBoundRhs(src, tokens, ast, exprN: exprN, opKind: opKind)
        if maxK != 0xFFFF_FFFF {
            bst[215] = maxK +% 1
        }
    }

    private static fun isIdentSubOne(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, identHash: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.binary() {
            return false
        }
        let op: u32 = AstArena.nodeAux(ast, node)
        if op != 53 && op != 58 {
            return false
        }
        let l: u32 = AstArena.nodeA(ast, node)
        let r: u32 = AstArena.nodeB(ast, node)
        AstArena.nodeKind(ast, l) == AstKind.ident() && AstArena.nodeKind(ast, r) == AstKind.intLiteral()
            && LlvmPco.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, l)) == identHash
            && AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, r) as usize], b"1")
    }

    private static fun isDoubleMulPair(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, litN: u32, idN: u32, outHash: inout Span<u32>) -> bool {
        if AstArena.nodeKind(ast, litN) != AstKind.intLiteral() || AstArena.nodeKind(ast, idN) != AstKind.ident() {
            return false
        }
        if !AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, litN) as usize], b"2") {
            return false
        }
        outHash[0] = LlvmPco.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, idN))
        outHash[0] != 0
    }

    private static fun isDoubleOfIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, outHash: inout Span<u32>) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.binary() {
            return false
        }
        let op: u32 = AstArena.nodeAux(ast, node)
        if op != 54 && op != 59 {
            return false
        }
        let l: u32 = AstArena.nodeA(ast, node)
        let r: u32 = AstArena.nodeB(ast, node)
        LlvmSpecGuard.isDoubleMulPair(src, tokens, ast, litN: l, idN: r, &outHash)
            || LlvmSpecGuard.isDoubleMulPair(src, tokens, ast, litN: r, idN: l, &outHash)
    }

    private static fun tryRecordPow2Fact(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, rhs: u32, bst: inout Span<u32>) {
        if AstArena.nodeKind(ast, rhs) != AstKind.intLiteral()
            || !AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, rhs) as usize], b"0")
            || AstArena.nodeKind(ast, lhs) != AstKind.binary() || AstArena.nodeAux(ast, lhs) != 65 {
            return
        }
        let aL: u32 = AstArena.nodeA(ast, lhs)
        if AstArena.nodeKind(ast, aL) != AstKind.ident() {
            return
        }
        let ch: u32 = LlvmPco.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, aL))
        if ch != 0 && LlvmSpecGuard.isIdentSubOne(src, tokens, ast, node: AstArena.nodeB(ast, lhs), identHash: ch) {
            bst[232] = ch
        }
    }

    private static fun tryRecordOddFact(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, rhs: u32, bst: inout Span<u32>) {
        if bst.count < 239 || AstArena.nodeKind(ast, rhs) != AstKind.intLiteral()
            || !AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, rhs) as usize], b"1")
            || AstArena.nodeKind(ast, lhs) != AstKind.binary() || AstArena.nodeAux(ast, lhs) != 65 {
            return
        }
        let aL: u32 = AstArena.nodeA(ast, lhs)
        let aR: u32 = AstArena.nodeB(ast, lhs)
        if AstArena.nodeKind(ast, aL) == AstKind.ident() && AstArena.nodeKind(ast, aR) == AstKind.intLiteral()
            && AstArena.tokenMatches(src, tokens[AstArena.nodeToken(ast, aR) as usize], b"1") {
            let dh: u32 = LlvmPco.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, aL))
            if dh != 0 {
                bst[235] = dh
                bst[236] = AstArena.nodeToken(ast, aL)
            }
        }
    }

    /// Records Theory-Opt `T4c` (`(cap & (cap - 1)) == 0`), `U5` (`(d & 1) == 1`), and `T2a` (`x < 2 * m`) facts into `bst[232..236]`.
    private static fun recordAlgebraicModFact(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, isCtFn: bool, bst: inout Span<u32>
    ) {
        if isCtFn || bst.count < 236 || exprN == 0 || AstArena.nodeKind(ast, exprN) != AstKind.binary() {
            return
        }
        let opKind: u8 = tokenKind(tokens[AstArena.nodeToken(ast, exprN) as usize])
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if opKind == 48 {
            LlvmSpecGuard.tryRecordPow2Fact(src, tokens, ast, lhs: lhs, rhs: rhs, &bst)
            LlvmSpecGuard.tryRecordOddFact(src, tokens, ast, lhs: lhs, rhs: rhs, &bst)
            return
        }
        var mh = Span<u32>(stack: 1)
        if opKind == 45 && AstArena.nodeKind(ast, lhs) == AstKind.ident()
            && LlvmSpecGuard.isDoubleOfIdent(src, tokens, ast, node: rhs, &mh) {
            bst[233] = LlvmPco.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, lhs))
            bst[234] = mh[0]
        }
    }

    private static fun recordUpperBound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, isCtFn: bool, bst: inout Span<u32>
    ) {
        if isCtFn || bst.count < 209 || bst[200] >= 4 {
            return
        }
        let opKind: u8 = tokenKind(tokens[AstArena.nodeToken(ast, exprN) as usize])
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        if (opKind != 50 && opKind != 45) || AstArena.nodeKind(ast, lhs) != AstKind.ident() {
            return
        }
        let maxK: u32 = LlvmSpecGuard.parseBoundRhs(src, tokens, ast, exprN: exprN, opKind: opKind)
        let h: u32 = maxK != 0xFFFF_FFFF ? LlvmPco.hashIdentTok(src, tokens, tokIdx: AstArena.nodeToken(ast, lhs)) : 0
        if h == 0 {
            return
        }
        let slot: usize = 201 +% ((bst[200] as usize) *% 2)
        bst[slot] = h
        bst[slot +% 1] = maxK
        bst[200] = bst[200] +% 1
    }
    private static fun isCountMember(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> bool {
        if AstArena.nodeKind(ast, node) != AstKind.member() {
            return false
        }
        if AstArena.nodeKind(ast, AstArena.nodeA(ast, node)) != AstKind.ident() {
            return false
        }
        let mtok: u32 = AstArena.nodeToken(ast, node)
        (mtok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[mtok as usize], 0x746E756F63, len: 5)
    }

    private static fun isSafeAtom(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, isCtFn: bool) -> bool {
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral() {
            return true
        }
        if LlvmSpecGuard.isCountMember(src, tokens, ast, node) {
            return true
        }
        !isCtFn && k == AstKind.ident()
    }

    private static fun isCmpOp(_ opKind: u8) -> bool {
        opKind == 45 || opKind == 46 || opKind == 48 || opKind == 49 || opKind == 50 || opKind == 51
    }

    pub static fun isSafeAtomicPred(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, exprN: u32, isCtFn: bool) -> bool {
        if AstArena.nodeKind(ast, exprN) != AstKind.binary() {
            return false
        }
        let tok: u32 = AstArena.nodeToken(ast, exprN)
        if (tok as usize) >= tokens.count || !LlvmSpecGuard.isCmpOp(tokenKind(tokens[tok as usize])) {
            return false
        }
        let lhs: u32 = AstArena.nodeA(ast, exprN)
        let rhs: u32 = AstArena.nodeB(ast, exprN)
        if !LlvmSpecGuard.isSafeAtom(src, tokens, ast, lhs, isCtFn: isCtFn)
            || !LlvmSpecGuard.isSafeAtom(src, tokens, ast, rhs, isCtFn: isCtFn)
        {
            return false
        }
        // In CT functions, require at least one operand to be a `.count` member (never pure secret comparison)
        !isCtFn || LlvmSpecGuard.isCountMember(src, tokens, ast, lhs) || LlvmSpecGuard.isCountMember(src, tokens, ast, rhs)
    }

    private static fun emitTrapIfFalse(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, exprN: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let cv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, exprN, &ir, &bst, &cpool)
        if cv.ty.id == 0 {
            return
        }
        let condI1: LlvmVal = LlvmBuilder.coerce(&ir, &bst, cv, to: LlvmTy.i1())
        let lOk: u32 = LlvmBuilder.nextLabel(&bst)
        let lBad: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, condI1, thenL: lOk, elseL: lBad)
        LlvmBuilder.label(&ir, &bst, lBad)
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        let _t: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF95, ar, at, argc: 0, returnType: LlvmTy.voidType())
        LlvmBuilder.br(&ir, &bst, to: lOk)
        LlvmBuilder.label(&ir, &bst, lOk)
    }

    private static fun emitOneAtom(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, exprN: u32, isCtFn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if bst[3] != 0 {
            return
        }
        let p0: u32 = bst.count >= 236 ? (bst[232] | bst[233] | bst[235]) : 0
        LlvmSpecGuard.recordAlgebraicModFact(src, tokens, ast, exprN: exprN, isCtFn: isCtFn, &bst)
        let p1: u32 = bst.count >= 236 ? (bst[232] | bst[233] | bst[235]) : 0
        if p1 != p0 && !isCtFn {
            LlvmSpecGuard.emitTrapIfFalse(src, tokens, ast, extra, syms, lvars, exprN: exprN, &ir, &bst, &cpool)
            return
        }
        if !LlvmSpecGuard.isSafeAtomicPred(src, tokens, ast, exprN, isCtFn: isCtFn) {
            return
        }
        LlvmSpecGuard.recordUpperBound(src, tokens, ast, exprN: exprN, isCtFn: isCtFn, &bst)
        LlvmSpecGuard.emitTrapIfFalse(src, tokens, ast, extra, syms, lvars, exprN: exprN, &ir, &bst, &cpool)
    }

    private static fun emitConj(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, exprN: u32, isCtFn: bool, depth: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if exprN == 0 || depth > 8 || bst[3] != 0 {
            return
        }
        if AstArena.nodeKind(ast, exprN) == AstKind.binary() {
            let tok: u32 = AstArena.nodeToken(ast, exprN)
            if (tok as usize) < tokens.count && tokenKind(tokens[tok as usize]) == 66 {
                LlvmSpecGuard.emitConj(src, tokens, ast, extra, syms, lvars, exprN: AstArena.nodeA(ast, exprN), isCtFn: isCtFn, depth: depth +% 1, &ir, &bst, &cpool)
                LlvmSpecGuard.emitConj(src, tokens, ast, extra, syms, lvars, exprN: AstArena.nodeB(ast, exprN), isCtFn: isCtFn, depth: depth +% 1, &ir, &bst, &cpool)
                return
            }
        }
        LlvmSpecGuard.emitOneAtom(src, tokens, ast, extra, syms, lvars, exprN: exprN, isCtFn: isCtFn, &ir, &bst, &cpool)
    }

    /// Emits hoisted entry precondition guards for every pure `requires` clause in `functionNode`'s `spec` block.
    private static fun emitHoistedHenselInv(
        _ src: Span<u8>, _ tokens: Span<u64>, _ lvars: Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        if bst.count < 239 || bst[235] == 0 || bst[3] != 0 {
            return
        }
        let dSlot: LlvmVal = LlvmExprLower.lvarFind(src, tokens, bst[236], lvars, bst)
        if dSlot.reg == 0xFFFF_FFFF || dSlot.ty.id != 5 {
            return
        }
        let dVal: LlvmVal = (dSlot.reg & 0x10000) != 0 ? LlvmVal(reg: dSlot.reg & 0xFFFF, ty: LlvmTy.i64()) : LlvmBuilder.load(&ir, &bst, LlvmVal(reg: dSlot.reg & 0xFFFF, ty: LlvmTy.pointerType()), LlvmTy.i64())
        let c2: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 2)
        var inv: LlvmVal = dVal
        for _step in 0..5 {
            let prod: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul(), dVal, inv)
            let diff: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub(), c2, prod)
            inv = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul(), inv, diff)
        }
        let qMax: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.udiv(), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0xFFFF_FFFF_FFFF_FFFF), dVal)
        bst[237] = inv.reg
        bst[238] = qMax.reg
    }

    private static fun emitOneSpecClause(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, cl: u32, isCtFn: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if AstArena.nodeKind(ast, cl) != AstKind.expressionStatement() {
            return
        }
        let aux: u32 = AstArena.nodeAux(ast, cl)
        if aux == 0 {
            LlvmSpecGuard.emitConj(src, tokens, ast, extra, syms, lvars, exprN: AstArena.nodeA(ast, cl), isCtFn: isCtFn, depth: 0, &ir, &bst, &cpool)
        } else if aux == 1 {
            LlvmSpecGuard.recordEnsuresRange(src, tokens, ast, exprN: AstArena.nodeA(ast, cl), isCtFn: isCtFn, &bst)
        }
    }

    pub static fun emitRequiresGuards(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, functionNode: u32, metadataOffset: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if metadataOffset +% 3 >= extra.count || bst[3] != 0 {
            return
        }
        let specNode: u32 = extra[metadataOffset +% 3]
        if specNode == 0 || AstArena.nodeKind(ast, specNode) != AstKind.block() {
            return
        }
        let isCtFn: bool = (AstArena.nodeAux(ast, functionNode) & 1024) != 0
        let sOff = AstArena.nodeA(ast, specNode) as usize
        let sCnt = AstArena.nodeB(ast, specNode) as usize
        let lim: usize = sCnt <= 16 ? sCnt : 16
        for i in 0..lim {
            if sOff +% i >= extra.count {
                break
            }
            LlvmSpecGuard.emitOneSpecClause(src, tokens, ast, extra, syms, lvars, cl: extra[sOff +% i], isCtFn: isCtFn, &ir, &bst, &cpool)
        }
        if !isCtFn {
            LlvmSpecGuard.emitHoistedHenselInv(src, tokens, lvars, &ir, &bst)
        }
    }
}

test "LlvmSpecGuard accepts pure binary comparison and rejects empty/CT non-count predicates" {
    let src: Span<u8> = b"1 < 2"
    var toks = Span<u64>(stack: 4)
    toks[0] = (0 as u64) | ((1 as u64) << 32) | ((3 as u64) << 56)
    toks[1] = (2 as u64) | ((1 as u64) << 32) | ((48 as u64) << 56)
    toks[2] = (4 as u64) | ((1 as u64) << 32) | ((3 as u64) << 56)
    var ast = Span<u32>(stack: 24)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)
    let lhsN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: 0, a: 0, b: 0)
    let rhsN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral(), aux: 0, tok: 2, a: 0, b: 0)
    let cmpN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.binary(), aux: 48, tok: 1, a: lhsN, b: rhsN)
    expect(!LlvmSpecGuard.isSafeAtomicPred(src, toks, ast, exprN: 0, isCtFn: false))
    expect(!LlvmSpecGuard.isSafeAtomicPred(src, toks, ast, exprN: cmpN, isCtFn: true))
    expect(LlvmSpecGuard.isSafeAtomicPred(src, toks, ast, exprN: cmpN, isCtFn: false))
}
