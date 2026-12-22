/// Strongly-Typed AST -> `LlvmBuilder` Expression Lowering (Zero String Concatenation!) (SH12).
///
/// Lowers expressions (`int`/`hex`/`bool`, unary, binary, short-circuit `&&`/`||`, ternary,
/// `StackBuf.alloc*`, `Span<T>` indexing & `.count`, `as` casts, and `SemaTable`-typed direct/struct calls)
/// strictly into nominal `LlvmVal`/`LlvmTy`/`LlvmOp` records via `LlvmBuilder`.
mod compiler.emit.llvm_expr_p2

use compiler.emit.llvm_expr_p1

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_async
use compiler.emit.llvm_builder
use compiler.emit.llvm_computed
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_rt_hdr
use compiler.emit.llvm_str_ops
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Typed AST-to-`LlvmBuilder` expression lowering engine (zero strings!).
pub struct LlvmExprP2 {
    pub static fun resolveChainedCallOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>,
        recvN: u32, depth: u32
    ) -> u32 {
        let inner: u32 = AstArena.nodeA(ast, recvN)
        let ik: u32 = AstArena.nodeKind(ast, inner)
        let itok: u32 = AstArena.nodeToken(ast, inner)
        if ik == AstKind.ident() && LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: inner, nameToken: itok) {
            let s0: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: itok))
            if s0 != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, s0) != 0x20 {
                return 0xFFFF_FFFF
            }
            return LlvmExprP1.resolveSelfType(src, tokens, bst, tok: itok)
        }
        if ik != AstKind.member() || depth >= 8 {
            return 0xFFFF_FFFF
        }
        let innerO: u32 = LlvmExprP2.resolveCallOwnerDepth(src, tokens, ast, syms, lvars, bst, callee: inner, depth: depth +% 1)
        if innerO == 0xFFFF_FFFF {
            return 0xFFFF_FFFF
        }
        let isym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: innerO, nameToken: itok))
        if isym != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, isym) & 0x40) != 0 {
            return 0xFFFF_FFFF
        }
        isym != 0xFFFF_FFFF ? LlvmExprP1.matchChainedRetOwner(src, tokens, syms, bst, isym: isym, innerO: innerO) : 0xFFFF_FFFF
    }

    pub static fun resolveCallOwnerDepth(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32, depth: u32) -> u32 {
        if AstArena.nodeKind(ast, callee) != AstKind.member() {
            return 0xFFFF_FFFF
        }
        let recvN: u32 = AstArena.nodeA(ast, callee)
        if AstArena.nodeKind(ast, recvN) == AstKind.call() {
            let co: u32 = LlvmExprP2.resolveChainedCallOwner(src, tokens, ast, syms, lvars, bst, recvN: recvN, depth: depth)
            if co != 0xFFFF_FFFF {
                return co
            }
        }
        let btok: u32 = AstArena.nodeToken(ast, recvN)
        if LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: recvN, nameToken: btok) {
            return LlvmExprP1.resolveSelfType(src, tokens, bst, tok: btok)
        }
        let eo: u32 = LlvmExprP1.resolveEnumCaseRecvOwner(src, tokens, ast, syms, bst, recvN: recvN)
        if eo != 0xFFFF_FFFF {
            return eo
        }
        let lo: u32 = AstArena.nodeKind(ast, recvN) == AstKind.ident() ? LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst) : 0xFFFF_FFFF
        if lo != 0xFFFF_FFFF {
            return lo
        }
        let co2: u32 = LlvmExprP1.resolveConstRecvOwner(src, tokens, ast, syms, bst, recvN: recvN)
        co2 != 0xFFFF_FFFF ? co2 : LlvmExprP1.resolveFieldRecvOwner(src, tokens, ast, syms, lvars, bst, recvN: recvN)
    }

    /// Resolves `Enum.case.method()` receivers: `Enum.case` is an enum-case symbol (`flags == 0x80`) owned by `Enum`.
    pub static fun resolveCallOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32) -> u32 {
        LlvmExprP2.resolveCallOwnerDepth(src, tokens, ast, syms, lvars, bst, callee: callee, depth: 0)
    }

    pub static fun inferCallOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, exprNode: u32) -> u32 {
        let callee: u32 = AstArena.nodeA(ast, exprNode)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        let ctok: u32 = AstArena.nodeToken(ast, callee)
        if ck == AstKind.ident() && LlvmExprP1.isUpperIdentifier(src, tokens, ast, callee: callee, nameToken: ctok) {
            return ctok
        }
        ck == AstKind.member() ? LlvmExprP2.resolveCallOwner(src, tokens, ast, syms, lvars, bst, callee: callee) : 0xFFFF_FFFF
    }

    pub static fun inferStructOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, exprNode: u32, depth: u32) -> u32 {
        if exprNode == 0 || depth > 16 {
            return 0xFFFF_FFFF
        }
        let k: u32 = AstArena.nodeKind(ast, exprNode)
        if k == AstKind.ident() {
            return LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, exprNode), lvars, bst)
        }
        if k == AstKind.call() {
            return LlvmExprP2.inferCallOwner(src, tokens, ast, syms, lvars, bst, exprNode: exprNode)
        }
        if k == AstKind.binary() {
            let lo: u32 = LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeA(ast, exprNode), depth: depth +% 1)
            return lo != 0xFFFF_FFFF ? lo : LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeB(ast, exprNode), depth: depth +% 1)
        }
        if k == AstKind.ternary() {
            let pair = AstArena.nodeB(ast, exprNode) as usize
            let to: u32 = pair < extra.count ? LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair], depth: depth +% 1) : 0xFFFF_FFFF
            return to != 0xFFFF_FFFF ? to : (pair +% 1 < extra.count ? LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: extra[pair +% 1], depth: depth +% 1) : 0xFFFF_FFFF)
        }
        0xFFFF_FFFF
    }

    pub static fun structOpReturnType(_ syms: Span<u64>, symCount: u32, h: u64, opCode: u32) -> LlvmTy {
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symCount, h)
        if symIdx != 0xFFFF_FFFF {
            return LlvmTy.fromSema(SemaTable.symbolReturnType(syms, symIdx))
        }
        opCode <= 2 ? LlvmTy.i1() : LlvmTy.userObject()
    }

    pub static fun hashSuffixBytes(_ h: u64, _ s: Str, len: usize) -> u64 {
        var acc: u64 = h
        for i in 0..len {
            acc = (acc ^ (unsafe { UnsafeRawBuffer.stringByte(s, i) } as u64)) *% 1_099_511_628_211
        }
        acc
    }

    pub static fun literalCtorHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, isArray: bool) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol {
                if oo +% i < src.count {
                    h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211
                }
            }
            h = (h ^ 0x2E) *% 1_099_511_628_211
        }
        if isArray {
            return LlvmExprP2.hashSuffixBytes(h, "fromArrayLiteral", len: 16)
        }
        LlvmExprP2.hashSuffixBytes(h, "fromIntegerLiteral", len: 18)
    }

    pub static fun initLiteralSynthTokByKind(litKind: u32) -> u32 {
        var h: u64 = 14_695_981_039_346_656_037 ^ 1
        let s: Str = litKind == 1 ? "arrayLiteral" : (litKind == 2 ? "booleanLiteral" : "integerLiteral")
        let n: usize = litKind == 1 ? 12 : 14
        for i in 0..n {
            h = (h ^ (unsafe { UnsafeRawBuffer.stringByte(s, i) } as u64)) *% 1_099_511_628_211
        }
        0xFFFF_E000 | ((((h ^ (h >> 32)) ^ (h >> 16)) & 0x0FFF) as u32)
    }

    pub static fun initLiteralSynthTok(isArray: bool) -> u32 {
        LlvmExprP2.initLiteralSynthTokByKind(litKind: isArray ? 1 : 0)
    }

    pub static fun initLiteralCtorHashByKind(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, litKind: u32) -> u64 {
        var h: u64 = 14_695_981_039_346_656_037
        if ownerToken != 0xFFFF_FFFF && (ownerToken as usize) < tokens.count {
            let ot: u64 = tokens[ownerToken as usize]
            let oo: usize = tokenOffset(ot)
            let ol: usize = tokenLength(ot)
            for i in 0..ol {
                if oo +% i < src.count {
                    h = (h ^ (src[oo +% i] as u64)) *% 1_099_511_628_211
                }
            }
            h = (h ^ 0x2E) *% 1_099_511_628_211
        }
        if litKind == 1 { return LlvmExprP2.hashSuffixBytes(h, "init#1:arrayLiteral", len: 19) }
        if litKind == 2 { return LlvmExprP2.hashSuffixBytes(h, "init#1:booleanLiteral", len: 21) }
        LlvmExprP2.hashSuffixBytes(h, "init#1:integerLiteral", len: 21)
    }

    pub static fun initLiteralCtorHash(_ src: Span<u8>, _ tokens: Span<u64>, ownerToken: u32, isArray: bool) -> u64 {
        LlvmExprP2.initLiteralCtorHashByKind(src, tokens, ownerToken: ownerToken, litKind: isArray ? 1 : 0)
    }

    pub static fun lookupLiteralCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerToken: u32, isArray: bool, outTok: inout Span<u32>) -> u32 {
        let sInit: u32 = SemaTable.lookup(syms, symbolCount: symCount, LlvmExprP2.initLiteralCtorHash(src, tokens, ownerToken: ownerToken, isArray: isArray))
        if sInit != 0xFFFF_FFFF {
            outTok[0] = LlvmExprP2.initLiteralSynthTok(isArray: isArray)
            return sInit
        }
        outTok[0] = isArray ? 0xFFFF_FF98 : 0xFFFF_FF97
        SemaTable.lookup(syms, symbolCount: symCount, LlvmExprP2.literalCtorHash(src, tokens, ownerToken: ownerToken, isArray: isArray))
    }

    pub static fun coerceStructOperand(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>,
        val: LlvmVal, ownerToken: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if val.ty.id == 13 { return val }
        var tokOut = Span<u32>(stack: 2)
        var argTy = LlvmTy.i64()
        var symIdx: u32 = 0xFFFF_FFFF
        if val.ty.id == 1 {
            symIdx = SemaTable.lookup(syms, symbolCount: bst[25], LlvmExprP2.initLiteralCtorHashByKind(src, tokens, ownerToken: ownerToken, litKind: 2))
            if symIdx != 0xFFFF_FFFF {
                tokOut[0] = LlvmExprP2.initLiteralSynthTokByKind(litKind: 2)
                argTy = LlvmTy.i1()
            }
        }
        if symIdx == 0xFFFF_FFFF {
            symIdx = LlvmExprP2.lookupLiteralCtor(src, tokens, syms, symCount: bst[25], ownerToken: ownerToken, isArray: false, &tokOut)
        }
        if symIdx == 0xFFFF_FFFF { return val }
        let iv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, val, to: argTy)
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = iv.reg
        at[0] = iv.ty.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ownerToken, nameToken: tokOut[0], ar, at, argc: 1, returnType: LlvmTy.userObject())
    }

    pub static fun structBinaryOpCode(_ tokOp: u32) -> u32 {
        switch tokOp {
            case 48 { 1 } // ==
            case 49 { 1 } // != (negate ==)
            case 45 { 2 } // <
            case 50 { 2 } // <= (negate swapped <)
            case 46 { 2 } // >  (swapped <)
            case 51 { 2 } // >= (negate <)
            case 52 { 3 } // +
            case 53 { 4 } // -
            case 54 { 5 } // *
            case 55 { 6 } // /
            default { 0 }
        }
    }

    private static fun coerceOpRecv(_ syms: Span<u64>, _ bst: Span<u32>, opH: u64, _ val: LlvmVal, ir: inout Span<u64>, bstMut: inout Span<u32>) -> LlvmVal {
        let s: u32 = SemaTable.lookup(syms, symbolCount: bst[25], opH)
        (s != 0xFFFF_FFFF && LlvmTy.fromSema(SemaTable.symbolParameterType(syms, s, 0)).id == 6) ? LlvmObjOps.ensureObjPtr(val, &ir, &bstMut) : val
    }

    pub static fun lowerStructBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, node: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let op: u32 = AstArena.nodeAux(ast, node)
        let opCode: u32 = LlvmExprP2.structBinaryOpCode(op)
        var otok: u32 = LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeA(ast, node), depth: 0)
        if otok == 0xFFFF_FFFF {
            otok = LlvmExprP2.inferStructOwner(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeB(ast, node), depth: 0)
        }
        if opCode == 1 && LlvmStrOps.isSubstringToken(src, tokens, tok: otok) {
            return LlvmStrOps.emitSubstringPairEq(src, tokens, ast, l: l, r: r, negate: op == 49, &ir, &bst, &cpool)
        }
        if opCode == 0 || otok == 0xFFFF_FFFF {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 0)
        }
        let cl: LlvmVal = LlvmExprP2.coerceStructOperand(src, tokens, syms, val: l, ownerToken: otok, &ir, &bst, &cpool)
        let cr: LlvmVal = LlvmExprP2.coerceStructOperand(src, tokens, syms, val: r, ownerToken: otok, &ir, &bst, &cpool)
        let opH: u64 = SemaTable.opMethodHash(src, tokens, ownerToken: otok, opCode: opCode)
        let retTy: LlvmTy = LlvmExprP2.structOpReturnType(syms, symCount: bst[25], h: opH, opCode: opCode)
        let first: LlvmVal = LlvmExprP2.coerceOpRecv(syms, bst, opH: opH, (op == 50 || op == 46) ? cr : cl, &ir, &bst)
        let second: LlvmVal = (op == 50 || op == 46) ? cl : cr
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = first.reg
        at[0] = first.ty.id
        ar[1] = second.reg
        at[1] = second.ty.id
        let res: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: otok, nameToken: 0xFFFF_FF90 +% opCode, ar, at, argc: 2, returnType: retTy)
        if !LlvmExprP1.isNegatedStructOp(op) {
            return res
        }
        let bres: LlvmVal = LlvmBuilder.coerce(&ir, &bst, res, to: LlvmTy.i1())
        LlvmBuilder.binop(&ir, &bst, LlvmOp.bitXor(), bres, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 1))
    }

    pub static fun isNilIdentNode(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32) -> bool {
        if node == 0 || AstArena.nodeKind(ast, node) != AstKind.ident() {
            return false
        }
        let ti = AstArena.nodeToken(ast, node) as usize
        ti < tokens.count && AstArena.tokenIsWord(src, tokens[ti], 0x6C696E, len: 3)
    }

    pub static fun lowerOptionalNilCmp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        op: u32, lhsNode: u32, rhsNode: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if op != 48 && op != 49 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let lNil: bool = LlvmExprP2.isNilIdentNode(src, tokens, ast, node: lhsNode)
        let rNil: bool = LlvmExprP2.isNilIdentNode(src, tokens, ast, node: rhsNode)
        if !lNil && !rNil {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let optSide: LlvmVal = lNil ? r : l
        let tag: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, optSide, fieldIndex: 0, fieldType: LlvmTy.i64())
        let cmpOp: LlvmOp = op == 48 ? LlvmOp.icmpEquals() : LlvmOp.icmpNotEquals()
        LlvmBuilder.icmp(&ir, &bst, cmpOp, tag, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0))
    }

    pub static fun lowerAggregateBinary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, node: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let nilCmp: LlvmVal = LlvmExprP2.lowerOptionalNilCmp(
            src, tokens, ast, op: AstArena.nodeAux(ast, node), lhsNode: AstArena.nodeA(ast, node), rhsNode: AstArena.nodeB(ast, node), l: l, r: r, &ir, &bst
        )
        if nilCmp.ty.id != 0 {
            return nilCmp
        }
        LlvmExprP2.lowerStructBinary(src, tokens, ast, extra, syms, lvars, node: node, l: l, r: r, &ir, &bst, &cpool)
    }

    pub static fun lowerScopedConstOrFn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symbolCount: u32,
        ownerToken: u32, nameToken: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let symIdx: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: ownerToken, nameToken: nameToken))
        if symIdx == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        if SemaTable.symbolIsConstant(syms, symIdx) {
            return LlvmExprP1.lowerConstCall(syms, ownerToken: ownerToken, nameToken: nameToken, symIdx: symIdx, &ir, &bst, &cpool)
        }
        if (SemaTable.symbolFlags(syms, symIdx) & 0xE0) == 0 {
            return LlvmBuilder.fnRef(&ir, &bst, ownerToken: ownerToken, nameToken: nameToken)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    pub static fun lowerIdent(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32, _ lvars: Span<u64>,
        _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tok: u32 = AstArena.nodeToken(ast, node)
        if AstArena.nodeAux(ast, node) == 1 {
            return LlvmExprP1.lowerImplicitEnum(src, tokens, syms, symbolCount: symbolCount, etok: tok, &ir, &bst, &cpool)
        }
        if (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x6C696E, len: 3) {
            return LlvmObjOps.objectZero(&ir, &bst)
        }
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, tok, lvars, bst)
        if (si.reg & 0x20000) != 0 {
            return LlvmAsync.emitJoin(ctxReg: si.reg & 0xFFFF, targetTy: si.ty, &ir, &bst, &cpool)
        }
        if si.reg >= 0x10000 {
            return LlvmVal(reg: si.reg & 0xFFFF, ty: si.ty)
        }
        if si.ty.id != 0 {
            return LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType()), si.ty)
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
        // An identifier bound to nothing (no local, constant or function) is rejected, never lowered as `0`.
        if bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
    }

    pub static fun lowerNumOrNoopLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let laux: u32 = AstArena.nodeAux(ast, node)
        if laux == Wire.unsupportedExpressionAux() && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
        if laux == 2 {
            return LlvmBuilder.fnRef(&ir, &bst, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF40)
        }
        if laux == 1 {
            return LlvmBuilder.fconst(&ir, &bst, LlvmTy.f64(), tok: AstArena.nodeToken(ast, node))
        }
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), LlvmExprP1.parseInt(src, tokens, AstArena.nodeToken(ast, node)))
    }

    pub static fun isMemberReceiverPtr(_ syms: Span<u64>, symbolIndex: u32) -> bool {
        symbolIndex != 0xFFFF_FFFF && LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symbolIndex, 0)).id == 6
    }

    pub static fun synthAtomicMethodToken(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, tok, 0x64616F6C, len: 4) {
            return 0xFFFF_FF50
        }
        if AstArena.tokenIsWord(src, tok, 0x65726F7473, len: 5) {
            return 0xFFFF_FF51
        }
        if AstArena.tokenIsWord(src, tok, 0x6464416863746566, len: 8) {
            return 0xFFFF_FF52
        }
        if AstArena.tokenIsLongWord(src, tok, 0x6275536863746566, 0x7463617274, len: 13) {
            return 0xFFFF_FF53
        }
        AstArena.tokenIsLongWord(src, tok, 0x45657261706D6F63, 0x65676E61686378, len: 15) ? 0xFFFF_FF54 : 0
    }

    pub static fun synthSimd4ShaToken(_ src: Span<u8>, _ tok: u64) -> u32 {
        if AstArena.tokenIsWord(src, tok, 0x68363532616873, len: 7) { return 0xFFFF_FFD5 }
        if AstArena.tokenIsWord(src, tok, 0x3268363532616873, len: 8) { return 0xFFFF_FFD6 }
        if AstArena.tokenIsLongWord(src, tok, 0x7573363532616873, 0x30, len: 9) { return 0xFFFF_FFD7 }
        if AstArena.tokenIsLongWord(src, tok, 0x7573363532616873, 0x31, len: 9) { return 0xFFFF_FFD8 }
        if AstArena.tokenIsWord(src, tok, 0x65726F7473, len: 5) { return 0xFFFF_FFD9 }
        if AstArena.tokenIsWord(src, tok, 0x656E616C, len: 4) { return 0xFFFF_FF10 }
        if AstArena.tokenIsWord(src, tok, 0x6E696D, len: 3) { return 0xFFFF_FF11 }
        if AstArena.tokenIsWord(src, tok, 0x78616D, len: 3) { return 0xFFFF_FF12 }
        if AstArena.tokenIsLongWord(src, tok, 0x615F656375646572, 0x6464, len: 10) { return 0xFFFF_FF13 }
        if AstArena.tokenIsWord(src, tok, 0x627573, len: 3) { return 0xFFFF_FF14 }
        AstArena.tokenIsWord(src, tok, 0x6C756D, len: 3) ? 0xFFFF_FF15 : 0
    }

    pub static fun synthSimd4F32Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count { return 0 }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, tok, 0x616D66, len: 3) { return 0xFFFF_FF23 }
        if AstArena.tokenIsWord(src, tok, 0x65726F7473, len: 5) { return 0xFFFF_FF24 }
        if AstArena.tokenIsWord(src, tok, 0x656E616C, len: 4) { return 0xFFFF_FF25 }
        if AstArena.tokenIsLongWord(src, tok, 0x615F656375646572, 0x6464, len: 10) { return 0xFFFF_FF26 }
        if AstArena.tokenIsWord(src, tok, 0x646461, len: 3) { return 0xFFFF_FF27 }
        if AstArena.tokenIsWord(src, tok, 0x627573, len: 3) { return 0xFFFF_FF28 }
        AstArena.tokenIsWord(src, tok, 0x6C756D, len: 3) ? 0xFFFF_FF29 : 0
    }

    pub static fun synthSimd4Token(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count {
            return 0
        }
        let tok: u64 = tokens[nameToken as usize]
        if AstArena.tokenIsWord(src, tok, 0x646461, len: 3) {
            return 0xFFFF_FFD0
        }
        if AstArena.tokenIsWord(src, tok, 0x726F78, len: 3) {
            return 0xFFFF_FFD1
        }
        if AstArena.tokenIsWord(src, tok, 0x7061777362, len: 5) {
            return 0xFFFF_FFD2
        }
        if AstArena.tokenIsWord(src, tok, 0x6C746F72, len: 4) {
            return 0xFFFF_FFD3
        }
        if AstArena.tokenIsLongWord(src, tok, 0x6C5F657461746F72, 0x73656E61, len: 12) {
            return 0xFFFF_FFD4
        }
        LlvmExprP2.synthSimd4ShaToken(src, tok)
    }

    /// Direct 8-byte GEP+load for scalar fields on stack-allocated `%al_obj` locals (avoids 512B `%al_obj` load).
    pub static fun tryLowerLocalObjScalarField(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, symbolCount: u32,
        _ lvars: Span<u64>, baseN: u32, btok: u32, mtok: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if AstArena.nodeKind(ast, baseN) != AstKind.ident() { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let lval: LlvmVal = LlvmExprP1.lvarFind(src, tokens, btok, lvars, bst)
        if lval.ty.id != 13 || (lval.reg & 0xFFFF_0000) != 0 { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst)
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: symbolCount, SemaTable.qualHash(src, tokens, ownerToken: otok, nameToken: mtok))
        if fs == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, fs) != 0x08 { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let fidx: u32 = SemaTable.symbolParameterCount(syms, fs)
        let fty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs))
        if fidx >= 64 || !LlvmObjOps.isSingleWordScalar(fty.id) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: LlvmVal(reg: lval.reg & 0xFFFF, ty: LlvmTy.pointerType()), fieldIndex: fidx, fieldType: fty)
    }
}
