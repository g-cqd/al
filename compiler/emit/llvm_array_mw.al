/// Native Multi-Word Value-Struct `Array<Struct>` Lowering (`proven mod`, `t1010`).
///
/// Stores `W`-word (`1..64`) non-linear value structs (`Point`, `SpanEdit`, `Rect4`, ...) contiguously
/// inside `Array<T>`'s single `dataPtr` buffer (`W * 8` bytes/element, `elementCapacity` in 8-byte words,
/// `elementCount` = exact logical element count) using `Array.reserveCapacity(&arr, (count + 1) * W)` for
/// exponential growth and `Array.release()` for zero-leak cleanup.
proven mod compiler.emit.llvm_array_mw

use compiler.abi.wire
use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.sema.symbols_meta

/// Contiguous multi-word value-struct `Array<Struct>` emitter & type-owner helpers.
pub struct LlvmArrayMw {
    private static fun extractArrayElemTok(_ src: Span<u8>, _ tokens: Span<u64>, ownerTok: u32) -> usize {
        let ot = ownerTok as usize
        if ownerTok == 0xFFFF_FFFF || ot +% 2 >= tokens.count { return tokens.count }
        let t0: u64 = tokens[ot]
        if tokenKind(t0) == 37 && tokenKind(tokens[ot +% 2]) == 38 { return ot +% 1 }
        if AstArena.tokenIsWord(src, t0, 0x7961727241, len: 5) && tokenKind(tokens[ot +% 1]) == 45 { return ot +% 2 }
        tokens.count
    }

    /// Resolves `Array<Struct>` / `[Struct]` non-linear value-struct element metadata: `outInfo = [elemTok, wordWidth, elemSym]`.
    pub static fun arrayStructElemInfo(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, ownerTok: u32, outInfo: inout Span<u32>) -> bool {
        let eIdx: usize = LlvmArrayMw.extractArrayElemTok(src, tokens, ownerTok: ownerTok)
        if eIdx >= tokens.count { return false }
        let ss: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: eIdx as u32))
        if ss == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, ss) != 0x20 || SemaTable.symbolIsLinearType(syms, ss) { return false }
        let w: u32 = SemaTable.symbolStructWordWidth(syms, ss)
        if w == 0 || w > 64 { return false }
        outInfo[0] = eIdx as u32
        outInfo[1] = w
        outInfo[2] = ss
        true
    }

    /// Records `(res.reg, wordWidth)` into `bst[219..220]` when a direct call returns a non-linear value struct.
    pub static fun noteCallReturn(_ syms: Span<u64>, symIndex: u32, res: LlvmVal, bst: inout Span<u32>) {
        if res.ty.id != 13 || symIndex == 0xFFFF_FFFF || bst.count < 221 { return }
        let pref: u64 = SemaTable.symbolReturnOwnerHash(syms, symIndex)
        if pref == 0 { return }
        let ss: u32 = SemaMeta.lookupStructByPrefix(syms, symCount: bst[25], ownerPrefHash: pref)
        if ss == 0xFFFF_FFFF || SemaTable.symbolFlags(syms, ss) != 0x20 || SemaTable.symbolIsLinearType(syms, ss) { return }
        let w: u32 = SemaTable.symbolStructWordWidth(syms, ss)
        if w >= 1 && w <= 64 {
            bst[219] = res.reg
            bst[220] = w
        }
    }

    /// Returns cached call-return struct word width (`1..64`) for `reg` (`0` if not cached).
    pub static fun cachedCallWords(_ bst: Span<u32>, reg: u32) -> u32 {
        (bst.count >= 221 && bst[219] == reg && bst[220] >= 1 && bst[220] <= 64) ? bst[220] : 0
    }

    /// Returns the element struct token for `arr[i]` (`0xFFFF_FFFF` if not `Array<Struct>`).
    pub static fun arrayElemTokForIndex(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, idxNode: u32) -> u32 {
        if idxNode == 0 || AstArena.nodeKind(ast, idxNode) != AstKind.index { return 0xFFFF_FFFF }
        let bn: u32 = AstArena.nodeA(ast, idxNode)
        if AstArena.nodeKind(ast, bn) != AstKind.ident { return 0xFFFF_FFFF }
        var mw = Span<u32>(stack: 3)
        let ot: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, bn), lvars, bst)
        LlvmArrayMw.arrayStructElemInfo(src, tokens, syms, symCount: bst[25], ownerTok: ot, &mw) ? mw[0] : 0xFFFF_FFFF
    }

    /// Returns the element struct token for `arr.get(i)` / `arr.popOr(fb)` (`0xFFFF_FFFF` if not `Array<Struct>`).
    pub static fun arrayElemTokForCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32) -> u32 {
        if AstArena.nodeKind(ast, callee) != AstKind.member { return 0xFFFF_FFFF }
        let mt = AstArena.nodeToken(ast, callee) as usize
        if mt >= tokens.count || (!AstArena.tokenMatches(src, tokens[mt], b"get") && !AstArena.tokenMatches(src, tokens[mt], b"popOr")) { return 0xFFFF_FFFF }
        let rn: u32 = AstArena.nodeA(ast, callee)
        if AstArena.nodeKind(ast, rn) != AstKind.ident { return 0xFFFF_FFFF }
        var mw = Span<u32>(stack: 3)
        let ot: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, rn), lvars, bst)
        LlvmArrayMw.arrayStructElemInfo(src, tokens, syms, symCount: bst[25], ownerTok: ot, &mw) ? mw[0] : 0xFFFF_FFFF
    }

    /// Records `(reg, elemTok, elemWords)` into `bst[216..218]` when loading an `Array<Struct>` local for `for x in arr`.
    pub static fun noteIdentLoad(_ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32, _ lvars: Span<u64>, tok: u32, res: LlvmVal, bst: inout Span<u32>) {
        if res.ty.id != 13 || bst.count < 219 { return }
        var mw = Span<u32>(stack: 3)
        if LlvmArrayMw.arrayStructElemInfo(src, tokens, syms, symCount: symCount, ownerTok: LlvmObjOps.lvarOwner(src, tokens, tok, lvars, bst), &mw) {
            bst[216] = res.reg
            bst[217] = mw[0]
            bst[218] = mw[1]
        }
    }

    /// Sets `bst[21]` to the element struct token when assigning `arr[i] = val` on an `Array<Struct>`.
    pub static fun pushIndexAssignOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, lhs: u32, bst: inout Span<u32>) {
        if bst.count < 22 || AstArena.nodeKind(ast, lhs) != AstKind.index { return }
        let bn: u32 = AstArena.nodeA(ast, lhs)
        if AstArena.nodeKind(ast, bn) != AstKind.ident { return }
        let eIdx: usize = LlvmArrayMw.extractArrayElemTok(src, tokens, ownerTok: LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, bn), lvars, bst))
        if eIdx < tokens.count { bst[21] = eIdx as u32 }
    }

    private static fun emitTrapIf(cond: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let lTrap: u32 = LlvmBuilder.nextLabel(&bst)
        let lOk: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, cond, thenL: lTrap, elseL: lOk)
        LlvmBuilder.label(&ir, &bst, lTrap)
        var ea = Span<u32>(stack: 1)
        let _t: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF95, ea, ea, argc: 0, returnType: LlvmTy.voidType)
        LlvmBuilder.br(&ir, &bst, to: lOk)
        LlvmBuilder.label(&ir, &bst, lOk)
    }

    private static fun elemPtrU64(dataPtr64: LlvmVal, elemIdx: LlvmVal, words: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let pReg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast, LlvmTy(id: 32), dst: pReg, lhs: dataPtr64.reg, rhs: 0, aux: (LlvmTy.i64.id as u64) | (7 << 8))
        let wordOff: LlvmVal = words > 1 ? LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, elemIdx, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, words as u64)) : elemIdx
        LlvmBuilder.ptrElementPointer(&ir, &bst, LlvmVal(reg: pReg, ty: LlvmTy(id: 32)), wordOff)
    }

    private static fun checkedElemPtr(arrPtr: LlvmVal, idx: LlvmVal, words: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let dataPtr64: LlvmVal = LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: arrPtr, fieldIndex: 0, fieldType: LlvmTy.i64)
        let cnt64: LlvmVal = LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: arrPtr, fieldIndex: 1, fieldType: LlvmTy.i64)
        let idx64: LlvmVal = LlvmBuilder.coerce(&ir, &bst, idx, to: LlvmTy.i64)
        let oob: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUge, idx64, cnt64), LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, dataPtr64, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)))
        LlvmArrayMw.emitTrapIf(oob, &ir, &bst, &cpool)
        LlvmArrayMw.elemPtrU64(dataPtr64, elemIdx: idx64, words: words, &ir, &bst)
    }

    /// Emits bounds-checked multi-word struct load `arr[idx]` (`W` `i64` words from `dataPtr[idx * W .. +W]`).
    pub static fun emitGet(arrPtr: LlvmVal, idx: LlvmVal, words: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let ep: LlvmVal = LlvmArrayMw.checkedElemPtr(arrPtr: arrPtr, idx: idx, words: words, &ir, &bst, &cpool)
        var obj: LlvmVal = LlvmObjOps.objectZero(&ir, &bst)
        for k in 0..(words as usize) {
            obj = LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: k as u32, LlvmBuilder.loadSpan(&ir, &bst, ep, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, k as u64)))
        }
        obj
    }

    /// Emits bounds-checked multi-word struct store `arr[idx] = val` (`W` `i64` words into `dataPtr[idx * W .. +W]`).
    pub static fun emitSet(arrPtr: LlvmVal, idx: LlvmVal, val: LlvmVal, words: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let ep: LlvmVal = LlvmArrayMw.checkedElemPtr(arrPtr: arrPtr, idx: idx, words: words, &ir, &bst, &cpool)
        let objVal: LlvmVal = (val.ty.id >= 45 && val.ty.id <= 48) ? LlvmObjOps.unpackCompactToObj(&ir, &bst, val) : val
        for k in 0..(words as usize) {
            LlvmBuilder.storeSpan(&ir, &bst, ep, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, k as u64), LlvmObjOps.objectGet(&ir, &bst, objVal, fieldIndex: k as u32, fieldType: LlvmTy.i64))
        }
    }

    /// Emits multi-word struct `arr.append(val)` using `Array.reserveCapacity(&arr, (count + 1) * W)` (single buffer, 0 leaks).
    pub static fun emitAppend(arrPtr: LlvmVal, val: LlvmVal, words: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let cnt64: LlvmVal = LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: arrPtr, fieldIndex: 1, fieldType: LlvmTy.i64)
        let nextCnt: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add, cnt64, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1))
        let needW: LlvmVal = words > 1 ? LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, nextCnt, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, words as u64)) : nextCnt
        if words > 1 {
            let curW: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.mul, cnt64, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, words as u64))
            LlvmObjOps.objectPtrSetField(&ir, &bst, ptrV: arrPtr, fieldIndex: 1, curW)
        }
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = arrPtr.reg
        at[0] = LlvmTy.pointerType.id
        ar[1] = needW.reg
        at[1] = LlvmTy.i64.id
        let key: u64 = 0xF2E8_CFE6_198F_BD54
        let ok: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: Wire.calleeTag | ((key & Wire.calleeKeyMask) as u32), nameToken: ((key >> 16) & 0xFFFF_FFFF) as u32, ar, at, argc: 2, returnType: LlvmTy.i1)
        let dataPtr64: LlvmVal = LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: arrPtr, fieldIndex: 0, fieldType: LlvmTy.i64)
        let bad: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, ok, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1, 0)), LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, dataPtr64, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)))
        LlvmArrayMw.emitTrapIf(bad, &ir, &bst, &cpool)
        let ep: LlvmVal = LlvmArrayMw.elemPtrU64(dataPtr64, elemIdx: cnt64, words: words, &ir, &bst)
        let objVal: LlvmVal = (val.ty.id >= 45 && val.ty.id <= 48) ? LlvmObjOps.unpackCompactToObj(&ir, &bst, val) : val
        for k in 0..(words as usize) {
            LlvmBuilder.storeSpan(&ir, &bst, ep, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, k as u64), LlvmObjOps.objectGet(&ir, &bst, objVal, fieldIndex: k as u32, fieldType: LlvmTy.i64))
        }
        LlvmObjOps.objectPtrSetField(&ir, &bst, ptrV: arrPtr, fieldIndex: 1, nextCnt)
    }

    private static fun emitPopOr(arrPtr: LlvmVal, fb: LlvmVal, words: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let cnt64: LlvmVal = LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: arrPtr, fieldIndex: 1, fieldType: LlvmTy.i64)
        let isEmpty: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpEquals, cnt64, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
        let lEmpty: u32 = LlvmBuilder.nextLabel(&bst)
        let lPop: u32 = LlvmBuilder.nextLabel(&bst)
        let lEnd: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, isEmpty, thenL: lEmpty, elseL: lPop)
        LlvmBuilder.label(&ir, &bst, lEmpty)
        let predEmpty: u32 = bst.count >= 30 ? bst[29] : lEmpty
        LlvmBuilder.br(&ir, &bst, to: lEnd)
        LlvmBuilder.label(&ir, &bst, lPop)
        let newCnt: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub, cnt64, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1))
        let elem: LlvmVal = LlvmArrayMw.emitGet(arrPtr: arrPtr, idx: newCnt, words: words, &ir, &bst, &cpool)
        LlvmObjOps.objectPtrSetField(&ir, &bst, ptrV: arrPtr, fieldIndex: 1, newCnt)
        let predPop: u32 = bst.count >= 30 ? bst[29] : lPop
        LlvmBuilder.br(&ir, &bst, to: lEnd)
        LlvmBuilder.label(&ir, &bst, lEnd)
        LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.userObject, valueA: fb, labelA: predEmpty, valueB: elem, labelB: predPop)
    }

    private static fun methodKind(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, argc: usize) -> u32 {
        if (nameToken as usize) >= tokens.count { return 0 }
        let nt: u64 = tokens[nameToken as usize]
        if argc == 1 && AstArena.tokenMatches(src, nt, b"append") { return 1 }
        if argc == 1 && AstArena.tokenMatches(src, nt, b"get") { return 2 }
        if argc == 2 && AstArena.tokenMatches(src, nt, b"set") { return 3 }
        (argc == 1 && AstArena.tokenMatches(src, nt, b"popOr")) ? 4 : 0
    }

    /// Checks whether `recv.method(...)` targets a multi-word `Array<Struct>` method (`1=append, 2=get, 3=set, 4=popOr`).
    pub static fun checkCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        nameToken: u32, recvN: u32, argc: usize, outInfo: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> u32 {
        let kind: u32 = AstArena.nodeKind(ast, recvN) == AstKind.ident ? LlvmArrayMw.methodKind(src, tokens, nameToken: nameToken, argc: argc) : 0
        if kind == 0 { return 0 }
        let rtok: u32 = AstArena.nodeToken(ast, recvN)
        let lv: LlvmVal = LlvmObjOps.lvarFind(src, tokens, rtok, lvars, bst)
        if lv.ty.id != 13 && lv.ty.id != 6 { return 0 }
        var mw = Span<u32>(stack: 3)
        if !LlvmArrayMw.arrayStructElemInfo(src, tokens, syms, symCount: bst[25], ownerTok: LlvmObjOps.lvarOwner(src, tokens, rtok, lvars, bst), &mw) { return 0 }
        let ptrV: LlvmVal = (lv.ty.id == 6 || (lv.reg & 0xFFFF_0000) == 0) ? LlvmVal(reg: lv.reg & 0xFFFF, ty: LlvmTy.pointerType) : LlvmObjOps.ensureObjPtr(LlvmVal(reg: lv.reg & 0xFFFF, ty: LlvmTy.userObject), &ir, &bst)
        outInfo[0] = ptrV.reg
        outInfo[1] = mw[1]
        outInfo[2] = mw[0]
        kind
    }

    /// Emits multi-word `Array<Struct>` `.append`/`get`/`set`/`popOr` from pre-evaluated args `(ar, at)`.
    pub static fun emitMethod(
        kind: u32, ptrReg: u32, words: u32, _ ar: Span<u32>, _ at: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let arrPtr = LlvmVal(reg: ptrReg, ty: LlvmTy.pointerType)
        if kind == 1 && argc >= 1 { LlvmArrayMw.emitAppend(arrPtr: arrPtr, val: LlvmVal(reg: ar[0], ty: LlvmTy.fromIdentifier(at[0])), words: words, &ir, &bst, &cpool)
            return LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType) }
        if kind == 2 && argc >= 1 {
            let r: LlvmVal = LlvmArrayMw.emitGet(arrPtr: arrPtr, idx: LlvmVal(reg: ar[0], ty: LlvmTy.fromIdentifier(at[0])), words: words, &ir, &bst, &cpool)
            if bst.count >= 221 { bst[219] = r.reg
                bst[220] = words }
            return r
        }
        if kind == 3 && argc >= 2 { LlvmArrayMw.emitSet(arrPtr: arrPtr, idx: LlvmVal(reg: ar[0], ty: LlvmTy.fromIdentifier(at[0])), val: LlvmVal(reg: ar[1], ty: LlvmTy.fromIdentifier(at[1])), words: words, &ir, &bst, &cpool)
            return LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType) }
        if kind == 4 && argc >= 1 {
            let r: LlvmVal = LlvmArrayMw.emitPopOr(arrPtr: arrPtr, fb: LlvmVal(reg: ar[0], ty: LlvmTy.fromIdentifier(at[0])), words: words, &ir, &bst, &cpool)
            if bst.count >= 221 { bst[219] = r.reg
                bst[220] = words }
            return r
        }
        LlvmVal(reg: 0xFFFF_FFFF, ty: LlvmTy.voidType)
    }
}

test "LlvmArrayMw emits multi-word struct get/set/append IR cleanly" {
    var ir = Span<u64>(stack: 256)
    var bst = Span<u32>(stack: 64)
    var cp = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let arrP = LlvmVal(reg: 0x8000, ty: LlvmTy.pointerType)
    let idxV: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
    let g: LlvmVal = LlvmArrayMw.emitGet(arrPtr: arrP, idx: idxV, words: 3, &ir, &bst, &cp)
    expect(g.ty.id == LlvmTy.userObject.id && bst[0] > 8)
    LlvmArrayMw.emitAppend(arrPtr: arrP, val: g, words: 3, &ir, &bst, &cp)
    expect(bst[0] > 20)
}
