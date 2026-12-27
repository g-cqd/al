/// Post-lowering facade helpers (`lowerTypedInitWithOwner`, `lowerComputedSetOnPath`, `lowerStructLiteralInit`)
/// layered cleanly ABOVE `LlvmExprLower` (`bootstrap/emit/llvm_expr_init.al`).
proven mod compiler.emit.llvm_expr_init

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_emit
use compiler.emit.llvm_expr_emit2
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p3
use compiler.emit.llvm_expr_p5
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_call
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_synth_tok
use compiler.emit.string_decode
use compiler.sema.symbols

pub struct LlvmExprInit {
    /// Lowers `base.path.name = v` / `op=` where `name` is a computed property of `base.path`'s type.
    pub static fun lowerComputedSetOnPath(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> bool {
        let recvN: u32 = AstArena.nodeA(ast, lhs)
        let mtok: u32 = AstArena.nodeToken(ast, lhs)
        let prefix: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: recvN, depth: 0)
        let getKey: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: prefix, nameToken: mtok, isStatic: false)
        let getSym: u32 = prefix != 0 ? LlvmComputedOps.getterSymbol(syms, symbolCount: bst[25], key: getKey) : 0xFFFF_FFFF
        if getSym == 0xFFFF_FFFF {
            return false
        }
        let setKey: u64 = LlvmComputedOps.setterKey(src, tokens, ownerPrefix: prefix, nameToken: mtok)
        let setSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], setKey)
        if setSym == 0xFFFF_FFFF {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.readOnlyPropertyAssign(), tok: mtok)
            return true
        }
        var callMeta = Span<u32>(stack: 9)
        callMeta[8] = 0
        let ptr: LlvmVal = LlvmExprLower.lowerReceiverVal(src, tokens, ast, extra, syms, lvars, symbolIndex: setSym, recvN: recvN, &callMeta, &ir, &bst, &cpool)
        let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmComputedOps.emitGetter(&ir, &bst, &cpool, syms, sym: getSym, key: getKey, recv: ptr), v)
        LlvmComputedOps.emitSetter(&ir, &bst, &cpool, syms, setSym: setSym, setKey: setKey, ptr: ptr, v: nv)
        LlvmExprP3.writeBackMutFieldReceiver(src, tokens, ast, syms, lvars, recvN: recvN, tmpReg: callMeta[8], &ir, &bst)
        true
    }

    private static fun lowerStructLiteralInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        let isArr: bool = ik == AstKind.structLiteral
        let isBool: bool = ik == AstKind.boolLiteral
        var tokOut = Span<u32>(stack: 2)
        var symIdx: u32 = 0xFFFF_FFFF
        if isBool {
            symIdx = SemaTable.lookup(syms, symbolCount: bst[25], LlvmSynthTok.initLiteralCtorHashByKind(src, tokens, ownerToken: ownerToken, litKind: 2))
            tokOut[0] = LlvmSynthTok.initLiteralSynthTokByKind(litKind: 2)
        } else {
            symIdx = LlvmSynthTok.lookupLiteralCtor(src, tokens, syms, symCount: bst[25], ownerToken: ownerToken, isArray: isArr, &tokOut)
        }
        if symIdx == 0xFFFF_FFFF {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let paramTy: LlvmTy = isArr ? LlvmTy.fromSema(SemaTable.symbolParameterType(syms, symIdx, 0)) : (isBool ? LlvmTy.i1 : LlvmTy.i64)
        let spanTy: LlvmTy = LlvmExprP1.isSpanType(paramTy.id) ? paramTy : LlvmTy.spanU64
        let argVal: LlvmVal = isArr
        ? LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: spanTy, &ir, &bst, &cpool)
        : LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, initializeN, &ir, &bst, &cpool), to: paramTy)
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = argVal.reg
        at[0] = argVal.ty.id
        let cRetId: u32 = SemaTable.compactObjTyByPrefix(syms, symCount: bst[25], ownerPrefHash: SemaTable.ownerPrefixHash(src, tokens, ownerToken: ownerToken))
        LlvmObjOps.unpackCompactToObj(&ir, &bst, LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: ownerToken, nameToken: tokOut[0], ar, at, argc: 1, returnType: LlvmTy.fromIdentifier(cRetId)))
    }

    private static fun tryLowerStructSpecialInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let dv: LlvmVal = LlvmExprP4.lowerDotStructConstInit(src, tokens, ast, syms, initializeN: initializeN, ownerToken: ownerToken, &ir, &bst, &cpool)
        if dv.ty.id == 13 {
            return dv
        }
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        if LlvmExprP4.isIntOrNegIntLiteral(ast, initializeN) || ik == AstKind.structLiteral || ik == AstKind.boolLiteral {
            return LlvmExprInit.lowerStructLiteralInit(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ownerToken: ownerToken, &ir, &bst, &cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    private static fun lowerTypedStringInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ti: u32 = AstArena.nodeToken(ast, initializeN)
        if (ti as usize) < tokens.count && StringDecode.hasInterpolation(src, tokens[ti as usize]) {
            let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, initializeN, &ir, &bst, &cpool)
            if ty.id == 13 && bst.count >= 22 && LlvmStrOps.isSubstringToken(src, tokens, tok: bst[21]) {
                return LlvmStrOps.spanToSubstring(sp: sp, &ir, &bst, &cpool)
            }
            return sp
        }
        LlvmStrOps.tryEmitTypedStringLitOrDefault(src, tokens, ast, syms, litNode: initializeN, tyId: ty.id, &ir, &bst, &cpool)
    }

    pub static fun evalSpanLiteralList(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let off = AstArena.nodeA(ast, initializeN) as usize
        let cnt = AstArena.nodeB(ast, initializeN) as usize
        let sp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: ty, count: cnt as u64)
        for i in 0..cnt {
            if off +% i >= extra.count {
                continue
            }
            LlvmBuilder.storeSpanUnchecked(&ir, &bst, sp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, i as u64), LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, extra[off +% i], &ir, &bst, &cpool))
        }
        sp
    }

    private static fun lowerTypedStringOrTernary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        if ik == AstKind.stringLiteral && (ty.id == 7 || ty.id == 13) {
            return LlvmExprInit.lowerTypedStringInit(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, &ir, &bst, &cpool)
        }
        if ik == 37 && (LlvmExprP1.isSpanType(ty.id) || ty.id == 13) {
            return LlvmExprLower.lowerTernaryTypedSpan(src, tokens, ast, extra, syms, lvars, node: initializeN, tyId: ty.id, &ir, &bst, &cpool)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    /// Lowers a ternary or untyped `[...]` literal with contextual `tyId` (`Span<T>` or `Array`/`Dictionary`).
    pub static fun lowerTernaryStructLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, branchN: u32, tyId: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if LlvmExprP1.isSpanType(tyId) {
            return LlvmExprInit.evalSpanLiteralList(src, tokens, ast, extra, syms, lvars, initializeN: branchN, ty: LlvmTy.fromIdentifier(tyId), &ir, &bst, &cpool)
        }
        tyId == 13
            ? LlvmExprInit.lowerCollectionLiteral(src, tokens, ast, extra, syms, lvars, litNode: branchN, &ir, &bst, &cpool)
            : LlvmExprInit.evalSpanLiteralList(src, tokens, ast, extra, syms, lvars, initializeN: branchN, ty: LlvmTy.spanU64, &ir, &bst, &cpool)
    }

    /// Lowers `[a, ...b, c]` into an `Array<T>` (`%al_obj`) or `[k: v, ...]` into a `Dictionary<K, V>` (`%al_obj`).
    pub static fun lowerCollectionLiteral(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, litNode: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let isDict: bool = (AstArena.nodeAux(ast, litNode) & 0x8000) != 0
        let off = AstArena.nodeA(ast, litNode) as usize
        let cnt = AstArena.nodeB(ast, litNode) as usize
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
        if isDict {
            LlvmBuilder.store(&ir, &bst, LlvmCollections.emitDictEmpty(&ir, &bst, &cpool), into: slot, ty: LlvmTy.userObject)
            var i: usize = 0
            while i +% 1 < cnt limit 256 {
                if off +% i +% 1 >= extra.count {
                    break
                }
                let kv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, extra[off +% i] & 0x7FFF_FFFF, &ir, &bst, &cpool)
                let vv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, extra[off +% i +% 1] & 0x7FFF_FFFF, &ir, &bst, &cpool)
                LlvmCollections.emitDictSet(slotPtr: slot, k: kv, v: vv, &ir, &bst, &cpool)
                i +%= 2
            }
            return LlvmBuilder.load(&ir, &bst, slot, LlvmTy.userObject)
        }
        LlvmBuilder.store(&ir, &bst, LlvmCollections.emitArrayEmpty(&ir, &bst, &cpool), into: slot, ty: LlvmTy.userObject)
        for i in 0..cnt {
            if off +% i >= extra.count {
                break
            }
            let rawE: u32 = extra[off +% i]
            let elemN: u32 = rawE & 0x7FFF_FFFF
            let ev: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, elemN, &ir, &bst, &cpool)
            if (rawE & 0x8000_0000) != 0 {
                let spPref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: elemN, depth: 0)
                LlvmCollections.emitAppendSpread(syms, arrSlot: slot, srcVal: ev, srcPref: spPref, &ir, &bst, &cpool)
            } else {
                LlvmCollections.emitArrayAppend(slotPtr: slot, elem: ev, &ir, &bst, &cpool)
            }
        }
        LlvmBuilder.load(&ir, &bst, slot, LlvmTy.userObject)
    }

    pub static fun lowerTypedInitialize(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let stv: LlvmVal = LlvmExprInit.lowerTypedStringOrTernary(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, &ir, &bst, &cpool)
        if stv.ty.id != 0 {
            return stv
        }
        let ik: u32 = AstArena.nodeKind(ast, initializeN)
        if ik == AstKind.call && AstArena.nodeA(ast, initializeN) == 0 && LlvmExprP1.isSpanType(ty.id) {
            var sm = Span<u32>(stack: 3)
            let sv: LlvmVal = LlvmExprEmit2.checkDotSpanCtor(src, tokens, ast, extra, initializeN: initializeN, ty: ty, &sm, &ir, &bst)
            return sm[0] == 0 ? sv : LlvmExprEmit2.finishDotSpanHeap(ty: ty, isMapped: sm[1] != 0, cntRaw: LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, sm[2], &ir, &bst, &cpool), &ir, &bst, &cpool)
        }
        if ik == AstKind.structLiteral {
            return LlvmExprP1.isSpanType(ty.id)
            ? LlvmExprInit.evalSpanLiteralList(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, &ir, &bst, &cpool)
            : LlvmExprInit.lowerCollectionLiteral(src, tokens, ast, extra, syms, lvars, litNode: initializeN, &ir, &bst, &cpool)
        }
        let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, initializeN, &ir, &bst, &cpool)
        (ty.id == 13 && v.ty.id != 13) ? LlvmExprEmit.wrapOptionalSome(v: v, &ir, &bst) : v
    }

    /// Lowers `initializeN` while temporarily setting expected owner `bst[21] = ownerToken`.
    private static fun lowerWithExpectedOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if ownerToken == 0xFFFF_FFFF || bst.count < 22 {
            return LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, &ir, &bst, &cpool)
        }
        let prevExp: u32 = bst[21]
        bst[21] = ownerToken
        let outV: LlvmVal = LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, &ir, &bst, &cpool)
        bst[21] = prevExp
        outV
    }

    private static fun tryLowerInterpInit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if AstArena.nodeKind(ast, initializeN) != AstKind.stringLiteral {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let ti: u32 = AstArena.nodeToken(ast, initializeN)
        if (ti as usize) >= tokens.count || !StringDecode.hasInterpolation(src, tokens[ti as usize]) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, initializeN, &ir, &bst, &cpool)
        if ty.id == 13 && LlvmStrOps.isSubstringToken(src, tokens, tok: ownerToken) {
            return LlvmStrOps.spanToSubstring(sp: sp, &ir, &bst, &cpool)
        }
        ty.id == 6 ? LlvmBuilder.spanPointer(&ir, &bst, sp) : sp
    }

    /// Lowers a typed binding initializer with optional owner-type hint (`ownerToken`).
    pub static fun lowerTypedInitWithOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, initializeN: u32, ty: LlvmTy, ownerToken: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let iv: LlvmVal = LlvmExprInit.tryLowerInterpInit(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, ownerToken: ownerToken, &ir, &bst, &cpool)
        if iv.ty.id != 0 {
            return iv
        }
        if ty.id == 19 {
            let fv: LlvmVal = LlvmExprP4.lowerF64LiteralInit(ast, initializeN: initializeN, &ir, &bst)
            if fv.ty.id == 19 {
                return fv
            }
        }
        if ty.id == 13 && ownerToken != 0xFFFF_FFFF {
            let sv: LlvmVal = LlvmExprInit.tryLowerStructSpecialInit(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ownerToken: ownerToken, &ir, &bst, &cpool)
            if sv.ty.id == 13 {
                return sv
            }
        }
        LlvmExprInit.lowerWithExpectedOwner(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: ty, ownerToken: ownerToken, &ir, &bst, &cpool)
    }
}

test "LlvmExprInit lowerTypedInitialize lowers integer literal with expected type" {
    let src: Span<u8> = b"42"
    var toks = Span<u64>(stack: 8)
    toks[0] = (0 as u64) | ((2 as u64) << 32) | ((3 as u64) << 56)
    var ast = Span<u32>(stack: 16)
    var extra = Span<u32>(stack: 8)
    var syms = Span<u64>(stack: 8)
    var lvars = Span<u64>(stack: 8)
    var st = Span<u32>(stack: 8)
    AstArena.initializeState(&st)
    let litN: u32 = AstArena.alloc(&ast, &st, kind: AstKind.intLiteral, aux: 0, tok: 0, a: 0, b: 0)
    var ir = Span<u64>(stack: 64)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 16)
    LlvmBuilder.initialize(&bst)
    let v: LlvmVal = LlvmExprInit.lowerTypedInitialize(src, toks, ast, extra, syms, lvars, initializeN: litN, ty: LlvmTy.i64, &ir, &bst, &cpool)
    expect(v.ty.id == LlvmTy.i64.id && (v.reg & 0x3FFF) == 42)
}
