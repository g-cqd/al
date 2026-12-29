/// Strongly-Typed AST -> `LlvmBuilder` Expression Lowering Helpers (Part 2).
///
/// Handles chained call/struct owner inference, struct binary operators, optional `nil` comparisons,
/// identifier lookup, numeric/noop literal lowering, and 8-byte GEP scalar field fast-paths.
/// Pure synthetic-token and literal-constructor hashing live in `compiler.emit.llvm_synth_tok`.
proven mod compiler.emit.llvm_expr_p2

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_array_mw
use compiler.emit.llvm_async
use compiler.emit.llvm_builder
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_rt_hdr
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_synth_tok
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts
/// Typed AST-to-`LlvmBuilder` expression lowering helpers.
pub struct LlvmExprP2 {
    private static fun chainedSymArityMatches(_ syms: Span<u64>, isym: u32, expTot: u32) -> bool {
        let pCnt: u32 = SemaTable.symbolParameterCount(syms, isym)
        expTot <= pCnt && (expTot +% SemaTable.symbolDefaultParameterCount(syms, isym)) >= pCnt
    }

    /// Resolves the owner type token of a chained receiver call expression (`depth <= 8`).
    pub static fun resolveChainedCallOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        recvN: u32, depth: u32
    ) -> u32 {
        let inner: u32 = AstArena.nodeA(ast, recvN)
        let ik: u32 = AstArena.nodeKind(ast, inner)
        let itok: u32 = AstArena.nodeToken(ast, inner)
        if ik == AstKind.ident && LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: inner, nameToken: itok) {
            let s0: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: itok))
            return (s0 != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, s0) != 0x20) ? 0xFFFF_FFFF : LlvmExprP1.resolveSelfType(src, tokens, bst, tok: itok)
        }
        if ik != AstKind.member || depth >= 8 { return 0xFFFF_FFFF }
        let innerO: u32 = LlvmExprP2.resolveCallOwnerDepth(src, tokens, ast, syms, lvars, bst, callee: inner, depth: depth +% 1)
        if innerO == 0xFFFF_FFFF { return 0xFFFF_FFFF }
        let isym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: innerO, nameToken: itok))
        if isym == 0xFFFF_FFFF || (SemaTable.symbolFlags(syms, isym) & 0x40) != 0 { return 0xFFFF_FFFF }
        let irN: u32 = AstArena.nodeA(ast, inner)
        let expTot: u32 = AstArena.nodeAux(ast, recvN) +% (LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: irN, nameToken: AstArena.nodeToken(ast, irN)) ? 0 : 1)
        LlvmExprP2.chainedSymArityMatches(syms, isym: isym, expTot: expTot)
            ? LlvmExprP2.matchChainedRetOwner(src, tokens, syms, bst, isym: isym, innerO: innerO) : 0xFFFF_FFFF
    }
    /// Resolves the owner token of a member callee expression with bounded recursion depth.
    pub static fun resolveCallOwnerDepth(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32, depth: u32) -> u32 {
        if AstArena.nodeKind(ast, callee) != AstKind.member {
            return 0xFFFF_FFFF
        }
        let recvN: u32 = AstArena.nodeA(ast, callee)
        let effRecvN: u32 = (AstArena.nodeKind(ast, recvN) == AstKind.intLiteral && AstArena.nodeAux(ast, recvN) == 5) ? AstArena.nodeA(ast, recvN) : recvN
        if AstArena.nodeKind(ast, effRecvN) == AstKind.call {
            let co: u32 = LlvmExprP2.resolveChainedCallOwner(src, tokens, ast, syms, lvars, bst, recvN: effRecvN, depth: depth)
            if co != 0xFFFF_FFFF {
                return co
            }
        }
        let btok: u32 = AstArena.nodeToken(ast, effRecvN)
        if LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: effRecvN, nameToken: btok) {
            return LlvmExprP1.resolveSelfType(src, tokens, bst, tok: btok)
        }
        let eo: u32 = LlvmExprP2.resolveEnumCaseRecvOwner(src, tokens, ast, syms, bst, recvN: effRecvN)
        if eo != 0xFFFF_FFFF {
            return eo
        }
        let rawLo: u32 = AstArena.nodeKind(ast, effRecvN) == AstKind.ident ? LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst) : 0xFFFF_FFFF
        let lo: u32 = (rawLo & 0xF000_0000) == 0x7000_0000 ? 0xFFFF_FFFF : rawLo
        if lo != 0xFFFF_FFFF {
            return lo
        }
        let co2: u32 = LlvmExprP2.resolveConstRecvOwner(src, tokens, ast, syms, bst, recvN: effRecvN)
        co2 != 0xFFFF_FFFF ? co2 : LlvmExprP2.resolveFieldRecvOwner(src, tokens, ast, syms, lvars, bst, recvN: effRecvN)
    }
    /// Resolves `Enum.case.method()` or instance/static member call receivers to their owning type token.
    pub static fun resolveCallOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32) -> u32 { LlvmExprP2.resolveCallOwnerDepth(src, tokens, ast, syms, lvars, bst, callee: callee, depth: 0) }
    /// Infers the owning struct token returned by call expression `exprNode` (both `T(...)`, `obj.m()`, and free functions `makePath()`).
    pub static fun inferCallOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, exprNode: u32) -> u32 {
        let callee: u32 = AstArena.nodeA(ast, exprNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let ctok: u32 = AstArena.nodeToken(ast, callee)
        if ck == AstKind.ident {
            if LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: callee, nameToken: ctok) {
                return LlvmExprP1.resolveSelfType(src, tokens, bst, tok: ctok)
            }
            let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: ctok))
            return (fs != 0xFFFF_FFFF && SemaTable.symbolFileIdentifier(syms, fs) == bst[78]) ? SemaTable.symbolConstReturnOwnerToken(syms, fs) : 0xFFFF_FFFF
        }
        let mwTok: u32 = LlvmArrayMw.arrayElemTokForCall(src, tokens, ast, syms, lvars, bst, callee: callee)
        if mwTok != 0xFFFF_FFFF { return mwTok }
        ck == AstKind.member ? LlvmExprP2.resolveChainedCallOwner(src, tokens, ast, syms, lvars, bst, recvN: exprNode, depth: 0) : 0xFFFF_FFFF
    }
    private static fun inferMemberOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, exprNode: u32) -> u32 {
        let co: u32 = LlvmExprP2.resolveConstRecvOwner(src, tokens, ast, syms, bst, recvN: exprNode)
        let eo: u32 = co != 0xFFFF_FFFF ? co : LlvmExprP2.resolveEnumCaseRecvOwner(src, tokens, ast, syms, bst, recvN: exprNode)
        eo != 0xFFFF_FFFF ? eo : LlvmExprP2.resolveFieldRecvOwner(src, tokens, ast, syms, lvars, bst, recvN: exprNode)
    }
    private static fun unwrapTryOrParen(_ ast: Span<u32>, exprNode: u32) -> u32 {
        var cur: u32 = exprNode
        for _ in 0..8 {
            if cur == 0 { break }
            let k: u32 = AstArena.nodeKind(ast, cur)
            let a: u32 = AstArena.nodeAux(ast, cur)
            if k == AstKind.tryExpression || (k == AstKind.unary && (a == 99 || a == 98)) || (k == AstKind.intLiteral && a == 5) { cur = AstArena.nodeA(ast, cur) }
            else { break }
        }
        cur
    }
    private static fun localIdentOwnerTok(_ src: Span<u8>, _ tokens: Span<u64>, tok: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> u32 {
        let lo: u32 = LlvmObjOps.lvarOwner(src, tokens, tok, lvars, bst)
        (lo & 0xF000_0000) == 0x7000_0000 ? 0xFFFF_FFFF : lo
    }
    private static fun isLeafOwnerKind(_ k: u32) -> bool { k == AstKind.ident || k == AstKind.member || k == AstKind.call }
    private static fun inferLeafOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, cur: u32, k: u32) -> u32 {
        if k == AstKind.ident { return LlvmExprP2.localIdentOwnerTok(src, tokens, tok: AstArena.nodeToken(ast, cur), lvars, bst) }
        if k == AstKind.member { return LlvmExprP2.inferMemberOwner(src, tokens, ast, syms, lvars, bst, exprNode: cur) }
        if k == AstKind.call { return LlvmExprP2.inferCallOwner(src, tokens, ast, syms, lvars, bst, exprNode: cur) }
        LlvmArrayMw.arrayElemTokForIndex(src, tokens, ast, syms, lvars, bst, idxNode: cur)
    }
    /// Infers the owning struct token of an arbitrary expression (`ident`, `member`, `call`, `index`, `binary`, or `ternary`).
    pub static fun inferStructOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, exprNode: u32, depth: u32) -> u32 {
        let cur: u32 = LlvmExprP2.unwrapTryOrParen(ast, exprNode: exprNode)
        if cur == 0 || depth > 16 { return 0xFFFF_FFFF }
        let k: u32 = AstArena.nodeKind(ast, cur)
        let lf: u32 = LlvmExprP2.inferLeafOwner(src, tokens, ast, syms, lvars, bst, cur: cur, k: k)
        if lf != 0xFFFF_FFFF || LlvmExprP2.isLeafOwnerKind(k) { return lf }
        let lo: u32 = LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeA(ast, cur), depth: depth +% 1)
        if k == AstKind.binary { return lo != 0xFFFF_FFFF ? lo : LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeB(ast, cur), depth: depth +% 1) }
        if k == AstKind.ternary {
            let pair = AstArena.nodeB(ast, cur) as usize
            let to: u32 = pair < extra.count ? LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair], depth: depth +% 1) : 0xFFFF_FFFF
            return to != 0xFFFF_FFFF ? to : (pair +% 1 < extra.count ? LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair +% 1], depth: depth +% 1) : 0xFFFF_FFFF)
        }
        0xFFFF_FFFF
    }
    /// Resolves the LLVM return type for a struct binary operator symbol `h` (compact `%al_obj1..4` when eligible).
    pub static fun structOpReturnType(_ syms: Span<u64>, symCount: u32, h: u64, opCode: u32) -> LlvmTy {
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symCount, h)
        if symIdx != 0xFFFF_FFFF {
            let rt: LlvmTy = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, symIdx))
            return rt.id == 13 ? LlvmTy.fromIdentifier(SemaTable.symbolCompactReturnTyId(syms, symCount: symCount, symIdx)) : rt
        }
        opCode <= 2 ? LlvmTy.i1 : LlvmTy.userObject
    }
    /// Coerces a scalar operand to `ownerToken` via its `ExpressibleBy*Literal` constructor when available.
    pub static fun coerceStructOperand(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>,
        val: LlvmVal, ownerToken: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if val.ty.id == 13 {
            return val
        }
        var tokOut = Span<u32>(stack: 2)
        var argTy: LlvmTy = LlvmTy.i64
        var symIdx: u32 = 0xFFFF_FFFF
        if val.ty.id == 1 {
            symIdx = SemaTable.lookup(syms, symbolCount: bst[25], LlvmSynthTok.initLiteralCtorHashByKind(src, tokens, ownerToken: ownerToken, litKind: 2))
            if symIdx != 0xFFFF_FFFF {
                tokOut[0] = LlvmSynthTok.initLiteralSynthTokByKind(litKind: 2)
                argTy = LlvmTy.i1
            }
        }
        if symIdx == 0xFFFF_FFFF {
            symIdx = LlvmSynthTok.lookupLiteralCtor(src, tokens, syms, symCount: bst[25], ownerToken: ownerToken, isArray: false, &tokOut)
        }
        if symIdx == 0xFFFF_FFFF {
            return val
        }
        let iv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, val, to: argTy)
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = iv.reg
        at[0] = iv.ty.id
        let cRetId: u32 = SemaTable.compactObjTyByPrefix(syms, symCount: bst[25], ownerPrefHash: SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken))
        LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ownerToken, nameToken: tokOut[0], ar, at, argc: 1, returnType: LlvmTy.fromIdentifier(cRetId)))
    }
    private static fun coerceOpRecv(_ syms: Span<u64>, opH: u64, _ val: LlvmVal, ir: inout Span<u64>, bstMut: inout Span<u32>) -> LlvmVal {
        let s: u32 = SemaTable.lookup(syms, symbolCount: bstMut[25], opH)
        (s != 0xFFFF_FFFF && LlvmTy.fromSema(SemaTable.symbolParameterType(syms, s, 0)).id == 6) ? LlvmObjOps.ensureObjPtr(val, &ir, &bstMut) : val
    }
    private static fun tryLowerStructBinaryByPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        node: u32, l: LlvmVal, r: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let op: u32 = AstArena.nodeAux(ast, node)
        let opCode: u32 = LlvmSynthTok.structBinaryOpCode(op)
        let lhsPref: u64 = opCode != 0 ? LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeA(ast, node), depth: 0) : 0
        let pref: u64 = lhsPref != 0 ? lhsPref : (opCode != 0 ? LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeB(ast, node), depth: 0) : 0)
        if pref != 0 {
            let opH2: u64 = SemaTable.opMethodHashFromPrefix(ownerPrefix: pref, opCode: opCode)
            let podV: LlvmVal = LlvmComputedOps.tryEmitOpportunisticPodEq(syms, ownerPref: pref, opH: opH2, op: op, l: l, r: r, &ir, &bst)
            return podV.ty.id != 0 ? podV : LlvmComputedOps.emitHashedStructOp(&ir, &bst, &cpool, syms, opH: opH2, opCode: opCode, first: (op == 50 || op == 46) ? r : l, second: (op == 50 || op == 46) ? l : r, negate: LlvmExprP1.isNegatedStructOp(op))
        }
        LlvmEmitErr.record(&bst, code: LlvmEmitErr.missingStructOp(), tok: AstArena.nodeToken(ast, node))
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0)
    }
    private static fun tryEmitFastEq(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, otok: u32, op: u32, opH: u64, cl: LlvmVal, cr: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let podEq: LlvmVal = LlvmComputedOps.tryEmitOpportunisticPodEq(syms, ownerPref: SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok), opH: opH, op: op, l: cl, r: cr, &ir, &bst)
        if podEq.ty.id != 0 || (op != 48 && op != 49) || SemaTable.lookup(syms, symbolCount: bst[25], opH) != 0xFFFF_FFFF { return podEq }
        let enS: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: otok))
        (enS != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, enS) == 0x80 && SemaTable.symbolReturnType(syms, enS) == SemaTy.typeUser)
            ? LlvmComputedOps.emitBranchlessPodEq(l: cl, r: cr, wordCount: 5, negate: op == 49, &ir, &bst)
            : LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    /// Lowers a struct operator binary expression (`==`, `!=`, `<`, `<=`, `>`, `>=`, `+`, `-`, `*`, `/`).
    pub static fun lowerStructBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, node: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let op: u32 = AstArena.nodeAux(ast, node)
        let opCode: u32 = LlvmSynthTok.structBinaryOpCode(op)
        var otok: u32 = LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeA(ast, node), depth: 0)
        if otok == 0xFFFF_FFFF { otok = LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeB(ast, node), depth: 0) }
        if opCode == 1 && LlvmStrOps.isSubstringToken(src, tokens, tok: otok) { return LlvmStrOps.emitSubstringPairEq(src, tokens, ast, l: l, r: r, negate: op == 49, &ir, &bst, &cpool) }
        if opCode == 0 || otok == 0xFFFF_FFFF { return LlvmExprP2.tryLowerStructBinaryByPrefix(src, tokens, ast, extra, syms, lvars, node: node, l: l, r: r, &ir, &bst, &cpool) }
        let cl: LlvmVal = LlvmExprP2.coerceStructOperand(src, tokens, syms, val: l, ownerToken: otok, &ir, &bst, &cpool)
        let cr: LlvmVal = LlvmExprP2.coerceStructOperand(src, tokens, syms, val: r, ownerToken: otok, &ir, &bst, &cpool)
        let opH: u64 = SemaTable.opMethodHash(src, tokens, ownerToken: otok, opCode: opCode)
        let fastEq: LlvmVal = LlvmExprP2.tryEmitFastEq(src, tokens, syms, otok: otok, op: op, opH: opH, cl: cl, cr: cr, &ir, &bst)
        if fastEq.ty.id != 0 { return fastEq }
        let retTy: LlvmTy = LlvmExprP2.structOpReturnType(syms, symCount: bst[25], h: opH, opCode: opCode)
        let first: LlvmVal = LlvmExprP2.coerceOpRecv(syms, opH: opH, (op == 50 || op == 46) ? cr : cl, &ir, &bst)
        let second: LlvmVal = (op == 50 || op == 46) ? cl : cr
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = first.reg
        at[0] = first.ty.id
        ar[1] = second.reg
        at[1] = second.ty.id
        let res: LlvmVal = LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: otok, nameToken: 0xFFFF_FF90 +% opCode, ar, at, argc: 2, returnType: retTy))
        if !LlvmExprP1.isNegatedStructOp(op) {
            return res
        }
        LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor, LlvmBuilder.coerce(&ir, &bst, res, to: LlvmTy.i1), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 1))
    }
    /// Returns `true` when `node` is the identifier `nil` or synthetic `nil` (`intLiteral`, `aux == 4`).
    pub static fun isNilIdentNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> bool {
        if node == 0 { return false }
        let k: u32 = AstArena.nodeKind(ast, node)
        if k == AstKind.intLiteral && AstArena.nodeAux(ast, node) == 4 { return true }
        let ti = k == AstKind.ident ? (AstArena.nodeToken(ast, node) as usize) : tokens.count
        ti < tokens.count && AstArena.tokenMatches(src, tokens[ti], b"nil")
    }
    private static fun structOptWordLimit(_ syms: Span<u64>, symCount: u32, pref: u64) -> usize {
        if pref == 0 || symCount == 0 { return 1 }
        let s0: u32 = SemaTable.lookup(syms, symbolCount: symCount, (pref *% 0xCE96_5057_AFF6_957B) ^ 0x2E)
        if s0 == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, s0) != 0x20 || ((s0 as usize) *% 10 +% 5) >= syms.count { return 1 }
        let wc: u64 = syms[(s0 as usize) *% 10 +% 5]
        wc > 1 ? (wc < 3 ? (wc as usize) : 3) : 1
    }
    /// Lowers `opt == nil` and `opt != nil` comparisons (word-0 tag for scalar `T?`, OR of real `1..3` words for `Struct?`/`String?`).
    pub static fun lowerOptionalNilCmp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        node: u32, l: LlvmVal, r: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let op: u32 = AstArena.nodeAux(ast, node)
        if op != 48 && op != 49 { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let lhsNode: u32 = AstArena.nodeA(ast, node)
        let rhsNode: u32 = AstArena.nodeB(ast, node)
        let lNil: bool = LlvmExprP2.isNilIdentNode(src, tokens, ast, node: lhsNode)
        let rNil: bool = LlvmExprP2.isNilIdentNode(src, tokens, ast, node: rhsNode)
        if !lNil && !rNil { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let optSide: LlvmVal = lNil ? r : l
        let optNode: u32 = lNil ? rhsNode : lhsNode
        if op == 49 && bst.count >= 229 { bst[225] = optNode
            bst[226] = optSide.reg
            bst[227] = optSide.ty.id
            bst[228] = 1 }
        let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: optNode, depth: 0)
        let wLim: usize = LlvmExprP2.structOptWordLimit(syms, symCount: bst[25], pref: pref)
        var acc: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, optSide, fieldIndex: 0, fieldType: LlvmTy.i64)
        for k in 1..wLim { acc = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr, acc, LlvmObjOps.objectGet(&ir, &bst, optSide, fieldIndex: k as u32, fieldType: LlvmTy.i64)) }
        LlvmBuilder.icmp(&ir, &bst, op == 48 ? LlvmOp.icmpEquals : LlvmOp.icmpNotEquals, acc, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
    }
    /// Lowers aggregate binary expressions, checking optional `nil` comparisons before struct operators.
    pub static fun lowerAggregateBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, node: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let nilCmp: LlvmVal = LlvmExprP2.lowerOptionalNilCmp(src, tokens, ast, extra, syms, lvars, node: node, l: l, r: r, &ir, &bst)
        if nilCmp.ty.id != 0 {
            return nilCmp
        }
        LlvmExprP2.lowerStructBinary(src, tokens, ast, extra, syms, lvars, node: node, l: l, r: r, &ir, &bst, &cpool)
    }
    /// Resolves a scoped constant or function reference for `(ownerToken, nameToken)`.
    pub static fun lowerScopedConstOrFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32,
        ownerToken: u32, nameToken: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken))
        if symIdx == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        if SemaTable.symbolIsConstant(syms, symIdx) {
            return LlvmExprP1.lowerConstCall(syms, ownerToken: ownerToken, nameToken: nameToken, symIdx: symIdx, &ir, &bst, &cpool)
        }
        if (SemaTable.symbolFlags(syms, symIdx) & 0xE0) == 0 {
            return LlvmBuilder.fnRef(&ir, &bst, ownerToken: ownerToken, nameToken: nameToken)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    /// Lowers an identifier atom (implicit enum, `nil`, local variable, `async let` join, constant, or function ref).
    pub static fun lowerIdent(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>,
        _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tok: u32 = AstArena.nodeToken(ast, node)
        if AstArena.nodeAux(ast, node) == 1 {
            return LlvmExprP1.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: tok, &ir, &bst, &cpool)
        }
        if (tok as usize) < tokens.count && AstArena.tokenMatches(src, tokens[tok as usize], b"nil") {
            return LlvmObjOps.objectZero(&ir, &bst)
        }
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, tok, lvars, bst)
        if (si.reg & 0x20000) != 0 {
            return LlvmAsync.emitJoin(ctxReg: si.reg & 0xFFFF, targetTy: si.ty, &ir, &bst, &cpool)
        }
        if si.reg >= 0x10000 || si.ty.id != 0 {
            let res: LlvmVal = si.reg >= 0x10000 ? LlvmVal(reg: si.reg & 0xFFFF, ty: si.ty) : LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType), si.ty)
            LlvmArrayMw.noteIdentLoad(src, tokens, syms, symCount: symbolCount, lvars, tok: tok, res: res, &bst)
            return res
        }
        let curO: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        if curO != 0xFFFF_FFFF {
            let cv: LlvmVal = LlvmExprP2.lowerScopedConstOrFn(src, tokens, syms, symbolCount: symbolCount, ownerToken: curO, nameToken: tok, &ir, &bst, &cpool)
            if cv.ty.id != 0 {
                return cv
            }
        }
        let mv: LlvmVal = LlvmExprP2.lowerScopedConstOrFn(src, tokens, syms, symbolCount: symbolCount, ownerToken: 0xFFFF_FFFF, nameToken: tok, &ir, &bst, &cpool)
        if mv.ty.id != 0 {
            return mv
        }
        // Reject unbound identifiers instead of silently lowering as `0`.
        LlvmEmitErr.record(&bst, code: LlvmEmitErr.unboundIdent(), tok: tok)
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
    }
    /// Lowers numeric literals, synthetic `nil` (`aux == 4`), and empty no-op closure literals (`aux == 2`).
    pub static fun lowerNumOrNoopLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let laux: u32 = AstArena.nodeAux(ast, node)
        if laux == Wire.unsupportedExpressionAux {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.unsupportedExpr(), tok: AstArena.nodeToken(ast, node))
        }
        if laux == 5 && bst.count >= 229 && bst[228] != 0 && bst[225] == AstArena.nodeA(ast, node) {
            return LlvmVal(reg: bst[226], ty: LlvmTy.fromIdentifier(bst[227]))
        }
        if laux == 4 {
            return LlvmObjOps.objectZero(&ir, &bst)
        }
        if laux == 2 {
            return LlvmBuilder.fnRef(&ir, &bst, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF40)
        }
        if laux == 1 {
            return LlvmBuilder.fconst(&ir, &bst, LlvmTy.f64, tok: AstArena.nodeToken(ast, node))
        }
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, LlvmExprP1.parseInt(src, tokens, AstArena.nodeToken(ast, node)))
    }
    /// Returns `true` when `symbolIndex`'s receiver parameter (slot 0) is passed by pointer.
    pub static fun isMemberReceiverPtr(_ syms: Span<u64>, symbolIndex: u32) -> bool { symbolIndex != 0xFFFF_FFFF && LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symbolIndex, 0)).id == 6 }
    /// Delegates `Atomic<T>` & `Simd4` synthetic token mapping to `LlvmSynthTok`.
    pub static fun synthAtomicMethodToken(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 { LlvmSynthTok.synthAtomicMethodToken(src, tokens, nameToken: nameToken) }
    pub static fun synthSimd4F32Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 { LlvmSynthTok.synthSimd4F32Token(src, tokens, nameToken: nameToken) }
    pub static fun synthSimd4Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 { LlvmSynthTok.synthSimd4Token(src, tokens, nameToken: nameToken) }
    /// Direct 8-byte GEP+load for scalar fields on stack-allocated `%al_obj` locals (avoids 512 B aggregate load).
    pub static fun tryLowerLocalObjScalarField(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32,
        _ lvars: Span<u64>, baseN: u32, btok: u32, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if AstArena.nodeKind(ast, baseN) != AstKind.ident {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let lval: LlvmVal = LlvmExprP1.lvarFind(src, tokens, btok, lvars, bst)
        if lval.ty.id != 13 || (lval.reg & 0xFFFF_0000) != 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst)
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: otok, nameToken: mtok))
        if fs == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, fs) != 0x08 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let fidx: u32 = SemaTable.symbolParameterCount(syms, fs)
        let fty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs))
        if fidx >= 64 || !LlvmObjOps.isSingleWordScalar(fty.id) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: LlvmVal(reg: lval.reg & 0xFFFF, ty: LlvmTy.pointerType), fieldIndex: fidx, fieldType: fty)
    }
    /// Resolves the owner token of a field access expression `base.field` for receiver dispatch.
    pub static fun resolveFieldRecvOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, recvN: u32
    ) -> u32 {
        if AstArena.nodeKind(ast, recvN) != AstKind.member {
            return 0xFFFF_FFFF
        }
        let baseN: u32 = AstArena.nodeA(ast, recvN)
        if AstArena.nodeKind(ast, baseN) != AstKind.ident {
            return 0xFFFF_FFFF
        }
        let lo: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, baseN), lvars, bst)
        if lo == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: lo, nameToken: AstArena.nodeToken(ast, recvN)))
        if fs == 0xFFFF_FFFF || SemaTable.symbolFileIdentifier(syms, fs) != bst[78] {
            return 0xFFFF_FFFF
        }
        let fNode: u32 = SemaTable.symbolNode(syms, fs)
        let ftn: u32 = fNode != 0 ? AstArena.nodeA(ast, fNode) : 0
        ftn != 0 ? AstArena.nodeToken(ast, ftn) : 0xFFFF_FFFF
    }
    /// Resolves the enum owner token of an explicit enum case receiver `Enum.case`.
    pub static fun resolveEnumCaseRecvOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, recvN: u32
    ) -> u32 {
        if AstArena.nodeKind(ast, recvN) != AstKind.member {
            return 0xFFFF_FFFF
        }
        let baseN: u32 = AstArena.nodeA(ast, recvN)
        let rawTok: u32 = AstArena.nodeToken(ast, baseN)
        if !LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: baseN, nameToken: rawTok) {
            return 0xFFFF_FFFF
        }
        let etok: u32 = LlvmExprP1.resolveSelfType(src, tokens, bst, tok: rawTok)
        let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: etok, nameToken: AstArena.nodeToken(ast, recvN)))
        (cs != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, cs) == 0x80) ? etok : 0xFFFF_FFFF
    }
    /// Resolves the owner token of an identifier constant in the current type or module scope.
    pub static fun resolveIdentConstOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ bst: Span<u32>, btok: u32
    ) -> u32 {
        let curO: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        if curO != 0xFFFF_FFFF {
            let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: curO, nameToken: btok))
            if cs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, cs) && SemaTable.symbolFileIdentifier(syms, cs) == bst[78] {
                return SemaTable.symbolConstReturnOwnerToken(syms, cs)
            }
        }
        let ms: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: btok))
        (ms != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, ms) && SemaTable.symbolFileIdentifier(syms, ms) == bst[78]) ? SemaTable.symbolConstReturnOwnerToken(syms, ms) : 0xFFFF_FFFF
    }
    /// Resolves the owner token of a constant receiver (`Type.CONST` or `CONST`).
    pub static fun resolveConstRecvOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ bst: Span<u32>, recvN: u32
    ) -> u32 {
        let rk: u32 = AstArena.nodeKind(ast, recvN)
        if rk == AstKind.member {
            let ib: u32 = AstArena.nodeA(ast, recvN)
            let rawTok: u32 = AstArena.nodeToken(ast, ib)
            if LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: ib, nameToken: rawTok) {
                let itok: u32 = LlvmExprP1.resolveSelfType(src, tokens, bst, tok: rawTok)
                let cs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: itok, nameToken: AstArena.nodeToken(ast, recvN)))
                if cs != 0xFFFF_FFFF && SemaTable.symbolIsConstant(syms, cs) {
                    return SemaTable.symbolReturnOwnerHash(syms, cs) == SemaTable.ownerPrefixHash(src, tokens, ownerToken: itok)
                    ? itok : (SemaTable.symbolFileIdentifier(syms, cs) == bst[78] ? SemaTable.symbolConstReturnOwnerToken(syms, cs) : 0xFFFF_FFFF)
                }
                return LlvmComputedOps.staticGetterRetOwnerTok(src, tokens, syms, bst, ownerToken: itok, nameToken: AstArena.nodeToken(ast, recvN))
            }
        }
        rk == AstKind.ident ? LlvmExprP2.resolveIdentConstOwner(src, tokens, syms, bst, btok: AstArena.nodeToken(ast, recvN)) : 0xFFFF_FFFF
    }
    /// Resolves the chained return-owner token of an inner call expression.
    pub static fun matchChainedRetOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ bst: Span<u32>, isym: u32, innerO: u32
    ) -> u32 {
        let rh: u64 = SemaTable.symbolReturnOwnerHash(syms, isym)
        if rh == 0 {
            return 0xFFFF_FFFF
        }
        if rh == SemaTable.ownerPrefixHash(src, tokens, ownerToken: innerO) {
            return innerO
        }
        let curO: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF
        if curO != 0xFFFF_FFFF && rh == SemaTable.ownerPrefixHash(src, tokens, ownerToken: curO) {
            return curO
        }
        if SemaTable.symbolDefaultParameterCount(syms, isym) == 0 && SemaTable.symbolFileIdentifier(syms, isym) == bst[78] {
            return SemaTable.symbolConstReturnOwnerToken(syms, isym)
        }
        0xFFFF_FFFF
    }
}
