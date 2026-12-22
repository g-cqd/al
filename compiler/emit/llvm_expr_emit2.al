/// Post-evaluation call/control/operator leaf emitters (Part 2) for [[LlvmExprLower]] (`<= 350` lines).
proven mod compiler.emit.llvm_expr_emit2

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p3
use compiler.emit.llvm_expr_p4
use compiler.emit.llvm_expr_p5
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_raii
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_str_ops2
use compiler.emit.llvm_wide128
use compiler.emit.string_decode
use compiler.sema.symbols

pub struct LlvmExprEmit2 {
    /// Checks contextual `Span<T>` `.(stack:/heap:/capacity:/mapped:)` calls: returns stack span directly
    /// (`outMeta[0] = 0`) or `[1, isMapped, argExpr]` when heap/mapped count needs expression lowering.
    pub static fun checkDotSpanCtor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        initializeN: u32, ty: LlvmTy, outMeta: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let argOff = AstArena.nodeB(ast, initializeN) as usize
        let aw: u32 = argOff < extra.count ? extra[argOff] : 0
        let rawLbl: u32 = AstArena.nodeToken(ast, aw)
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        let argExpr: u32 = AstArena.nodeA(ast, aw)
        let isHeap: bool = LlvmExprP5.isHeapSpanLabel(src, tokens, ast, labelTok: lblTok, argExpr: argExpr)
        let isMapped: bool = (lblTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[lblTok as usize], 0x64657070616D, len: 6)
        if !isHeap && !isMapped {
            outMeta[0] = 0
            if AstArena.nodeKind(ast, argExpr) != AstKind.intLiteral() {
                if bst.count >= 32 { bst[31] = bst[31] +% 1 }
                return LlvmBuilder.stackSpan(&ir, &bst, spanType: ty, count: 0)
            }
            return LlvmBuilder.stackSpan(&ir, &bst, spanType: ty, count: LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argExpr)))
        }
        outMeta[0] = 1
        outMeta[1] = isMapped ? 1 : 0
        outMeta[2] = argExpr
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Emits heap/mapped `Span<T>` allocation call for a pre-lowered element count `cntRaw` with target `ty`.
    pub static fun finishDotSpanHeap(
        ty: LlvmTy, isMapped: bool, cntRaw: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let argVal: LlvmVal = LlvmBuilder.coerce(&ir, &bst, cntRaw, to: LlvmTy.i64())
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = argVal.reg
        at[0] = LlvmTy.i64().id
        LlvmRaii.noteSpanAlloc(isMapped: isMapped, styId: ty.id, &bst)
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmExprP3.synthHeapToken(isMapped: isMapped, styId: ty.id), ar, at, argc: 1, returnType: ty)
    }

    /// Pushes parameter owner token into `bst[21]` (when in same file) for call-arg leading-dot sugar (`readN(.fast())`, `readN(.(n: 1))`).
    pub static fun pushCallArgOwner(
        _ syms: Span<u64>, symIdx: u32, argIdx: usize, bst: inout Span<u32>
    ) -> u32 {
        let prev: u32 = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        if bst.count < 22 || symIdx == 0xFFFF_FFFF {
            return prev
        }
        let fnKey: u64 = SemaTable.symbolKey(syms, symIdx)
        if fnKey == 0 {
            return prev
        }
        let epSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.paramEnumPrefixKey(fnKey, argIdx))
        if epSym != 0xFFFF_FFFF && SemaTable.symbolFileIdentifier(syms, epSym) == bst[78] {
            let ot: u32 = SemaTable.symbolOwnerToken(syms, epSym)
            if ot != 0xFFFF_FFFF {
                bst[21] = ot
            }
        }
        prev
    }

    /// Pushes assignment LHS variable owner token into `bst[21]` for `p = .(x: 3, y: 4)` / `p = .zero`.
    pub static fun pushAssignOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>,
        lhs: u32, bst: inout Span<u32>
    ) -> u32 {
        let prev: u32 = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        if bst.count < 22 || AstArena.nodeKind(ast, lhs) != AstKind.ident() {
            return prev
        }
        let ot: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, lhs), lvars, bst)
        if ot != 0xFFFF_FFFF {
            bst[21] = ot
        }
        prev
    }

    /// Checks `Span(...)` constructor; sets `outMeta = [0]` if stack-span handled, `[1, isMapped, argExpr]` if heap/mapped.
    pub static fun checkSpanCtor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        node: u32, outMeta: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let argOff = AstArena.nodeB(ast, node) as usize
        let aw: u32 = argOff < extra.count ? extra[argOff] : 0
        let rawLbl: u32 = AstArena.nodeToken(ast, aw)
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        let isHeap: bool = LlvmExprP5.isHeapSpanLabel(src, tokens, ast, labelTok: lblTok, argExpr: AstArena.nodeA(ast, aw))
        let isMapped: bool = (lblTok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[lblTok as usize], 0x64657070616D, len: 6)
        if !isHeap && !isMapped {
            outMeta[0] = 0
            return LlvmObjRender.lowerSpanCtor(src, tokens, ast, extra, node, &ir, &bst)
        }
        outMeta[0] = 1
        outMeta[1] = isMapped ? 1 : 0
        outMeta[2] = AstArena.nodeA(ast, aw)
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Initializes `callMeta` for `lowerCall` and stores `retId` in `cm[16]` (returning `retId`).
    pub static fun initCallMeta(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>,
        _ tgt: Span<u32>, rtk: u32, nameToken: u32, node: u32, cm: inout Span<u32>
    ) -> u32 {
        cm[9] = 0
        cm[0] = tgt[1]
        cm[1] = rtk
        cm[2] = nameToken
        cm[3] = tgt[0]
        cm[4] = 0
        cm[5] = node
        cm[8] = 0
        let retId: u32 = LlvmExprP5.resolveReturnId(src, tokens, syms, symbolIndex: tgt[1], rtk: rtk, nameToken: nameToken)
        cm[16] = retId
        retId
    }

    /// Performs mut-field receiver & argument write-backs after `callDirect` in `lowerCall`,
    /// and disarms RAII if the call consumed the receiver (`release()`, `releaseZeroized()`, etc.).
    private static fun noteThrownErrorType(_ syms: Span<u64>, symIdx: u32, bst: inout Span<u32>) {
        if symIdx == 0xFFFF_FFFF || bst.count < 184 || bst[30] == 0 { return }
        let fnKey: u64 = SemaTable.symbolKey(syms, symIdx)
        if fnKey == 0 { return }
        let thSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.paramEnumPrefixKey(fnKey, 15))
        if thSym == 0xFFFF_FFFF { return }
        bst[181] = SemaTable.symbolReturnType(syms, thSym) == SemaTy.typeUser() ? 1 : 0
        bst[182] = SemaTable.symbolFileIdentifier(syms, thSym) == bst[78] ? SemaTable.symbolOwnerToken(syms, thSym) : 0xFFFF_FFFF
    }

    pub static fun finishCallWriteBacks(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>,
        _ lvars: Span<u64>, callee: u32, _ cm: Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        LlvmExprEmit2.noteThrownErrorType(syms, symIdx: cm[0], &bst)
        if cm[4] != 0 && cm[0] != 0xFFFF_FFFF && SemaTable.symbolConsumesReceiver(syms, cm[0]) {
            LlvmRaii.disarmExpr(src, tokens, ast, exprNode: AstArena.nodeA(ast, callee), &ir, &bst)
        }
        LlvmExprP3.writeBackMutFieldReceiver(src, tokens, ast, syms, lvars, recvN: AstArena.nodeA(ast, callee), tmpReg: cm[8], &ir, &bst)
        LlvmExprP5.writeBackMutFieldArgs(src, tokens, ast, syms, lvars, cm, &ir, &bst)
    }

    /// Prepares an indirect function-pointer call; returns `true` iff `callee` is a local fn-ptr (`outInfo = [fnReg, retId]`).
    pub static fun prepareIndirectCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>,
        _ tgt: Span<u32>, rtk: u32, node: u32,
        cm: inout Span<u32>, outInfo: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let callee: u32 = AstArena.nodeA(ast, node)
        if tgt[1] != 0xFFFF_FFFF || rtk != 0 || tgt[0] != 0xFFFF_FFFF || AstArena.nodeKind(ast, callee) != AstKind.ident() {
            return false
        }
        let nt: u32 = AstArena.nodeToken(ast, callee)
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, nt, lvars, bst)
        if si.ty.id != 6 {
            return false
        }
        let fnReg: u32 = si.reg < 0x10000 ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType()), LlvmTy.pointerType()).reg : (si.reg & 0xFFFF)
        let fMeta: u32 = LlvmObjOps.lvarOwner(src, tokens, nt, lvars, bst)
        outInfo[0] = fnReg
        outInfo[1] = (fMeta & 0x8000_0000) != 0 ? (fMeta & 0xFFFF) : 0
        cm[0] = 0xFFFF_FFFF
        cm[1] = 0
        cm[2] = nt
        cm[3] = 0xFFFF_FFFF
        cm[4] = 0
        cm[5] = node
        true
    }

    /// Resolves `init` constructor token (`storedTok` or synthetic) for `lowerStructCtor`.
    pub static fun resolveInitTok(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, initSym: u32, node: u32, nArgs: usize
    ) -> u32 {
        let storedTok: u32 = SemaTable.symbolNameToken(syms, initSym)
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        let rawLbl: u32 = (argc > 0 && argOff < extra.count) ? AstArena.nodeToken(ast, extra[argOff]) : 0
        let firstLbl: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        storedTok != 0 ? storedTok : SemaTable.initSynthToken(src, tokens, pCount: nArgs as u32, firstLabelTok: firstLbl)
    }

    /// Emits `lowerBinary` non-short-circuit binary operator from pre-evaluated `(lRaw, rRaw)`.
    pub static fun finishBinaryOp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, node: u32, lRaw: LlvmVal, rRaw: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let op: u32 = AstArena.nodeAux(ast, node)
        let l: LlvmVal = LlvmExprP1.promoteF64Lit(src, tokens, ast, peerTyId: rRaw.ty.id, node: AstArena.nodeA(ast, node), val: lRaw, &ir, &bst)
        let r: LlvmVal = LlvmExprP1.promoteF64Lit(src, tokens, ast, peerTyId: lRaw.ty.id, node: AstArena.nodeB(ast, node), val: rRaw, &ir, &bst)
        if op == 48 || op == 49 {
            let seq: LlvmVal = LlvmStrOps.tryEmitStringEq(src, tokens, ast, lhsNode: AstArena.nodeA(ast, node), rhsNode: AstArena.nodeB(ast, node), l: l, r: r, negate: op == 49, &ir, &bst, &cpool)
            if seq.ty.id != 0 { return seq }
        }
        if op == 52 {
            let cat: LlvmVal = LlvmStrOps2.tryEmitStringConcat(ast, lhsNode: AstArena.nodeA(ast, node), rhsNode: AstArena.nodeB(ast, node), l: l, r: r, &ir, &bst, &cpool)
            if cat.ty.id != 0 { return cat }
        }
        if l.ty.id == 13 || r.ty.id == 13 {
            return LlvmExprP2.lowerAggregateBinary(src, tokens, ast, extra, syms, lvars, node: node, l: l, r: r, &ir, &bst, &cpool)
        }
        if op >= 60 && op <= 62 {
            return LlvmWide128.tryEmitSatOp(op: op, l: l, r: r, &ir, &bst, &cpool)
        }
        let lop = LlvmOp.fromTokenOpcode(op)
        LlvmOp.isCmp(lop) ? LlvmBuilder.icmp(&ir, &bst, lop, l, r) : LlvmBuilder.binop(&ir, &bst, lop, l, r)
    }

    /// Emits `stringSpanConst` for `let s: Span<u8> = "..."`.
    pub static fun emitStringSpanLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, initializeN: u32,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let sid: u32 = bst.count >= 27 ? bst[26] : 0
        if bst.count >= 27 { bst[26] = sid +% 1 }
        let ti: u32 = AstArena.nodeToken(ast, initializeN)
        LlvmObjOps.stringSpanConst(&ir, &bst, stringToken: ti, stringIdentifier: sid, count: LlvmExprP4.decodedStringLength(src, tokens, ti: ti))
    }

    /// Emits `lowerStringConst` for string literal atom.
    pub static fun emitStringConstAtom(_ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let sid: u32 = bst.count >= 27 ? bst[26] : 0
        if bst.count >= 27 { bst[26] = sid +% 1 }
        LlvmBuilder.stringConst(&ir, &bst, stringToken: AstArena.nodeToken(ast, node), stringIdentifier: sid)
    }

    /// Emits `lowerTernary` labels and condition branch; writes `[elseL, endL]` into `outLabels`.
    pub static fun beginTernary(c: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, outLabels: inout Span<u32>) -> u32 {
        let thenL: u32 = LlvmBuilder.nextLabel(&bst)
        let elseL: u32 = LlvmBuilder.nextLabel(&bst)
        let endL: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, c, thenL: thenL, elseL: elseL)
        LlvmBuilder.label(&ir, &bst, thenL)
        outLabels[0] = elseL
        outLabels[1] = endL
        thenL
    }

    /// Emits `lowerTernary` else-coercion and `phi2`.
    pub static fun endTernary(t: LlvmVal, predT: u32, eRaw: LlvmVal, _ labels: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let e: LlvmVal = LlvmBuilder.coerce(&ir, &bst, eRaw, to: t.ty)
        let predE: u32 = bst.count >= 30 ? bst[29] : labels[0]
        LlvmBuilder.br(&ir, &bst, to: labels[1])
        LlvmBuilder.label(&ir, &bst, labels[1])
        LlvmBuilder.phi2(&ir, &bst, ty: t.ty, valueA: t, labelA: predT, valueB: e, labelB: predE)
    }

    /// Emits `emitNilCoalesce` header (`lhs` tag check + `some` branch); writes `[lNone, lEnd, predSome]` into `outMeta`.
    pub static fun beginNilCoalesce(lhs: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, outMeta: inout Span<u32>) -> LlvmVal {
        let tag: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, lhs, fieldIndex: 0, fieldType: LlvmTy.i64())
        let isSome: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals(), tag, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0))
        let lSome: u32 = LlvmBuilder.nextLabel(&bst)
        let lNone: u32 = LlvmBuilder.nextLabel(&bst)
        let lEnd: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, isSome, thenL: lSome, elseL: lNone)
        LlvmBuilder.label(&ir, &bst, lSome)
        let someRaw: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, lhs, fieldIndex: 1, fieldType: LlvmTy.i64())
        outMeta[0] = lNone
        outMeta[1] = lEnd
        outMeta[2] = bst.count >= 30 ? bst[29] : lSome
        LlvmBuilder.br(&ir, &bst, to: lEnd)
        LlvmBuilder.label(&ir, &bst, lNone)
        someRaw
    }

    /// Finishes `emitNilCoalesce` `none` branch and `phi2`.
    pub static fun endNilCoalesce(someRaw: LlvmVal, rhsRaw: LlvmVal, _ meta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let rhs64: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rhsRaw, to: LlvmTy.i64())
        let predNone: u32 = bst.count >= 30 ? bst[29] : meta[0]
        LlvmBuilder.br(&ir, &bst, to: meta[1])
        LlvmBuilder.label(&ir, &bst, meta[1])
        LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.i64(), valueA: someRaw, labelA: meta[2], valueB: rhs64, labelB: predNone)
    }

    /// Emits `lowerShortCircuit` left-hand check & branch; writes `[predL, lRight, lEnd]` into `outMeta`.
    pub static fun beginShortCircuit(rawL: LlvmVal, isAnd: bool, ir: inout Span<u64>, bst: inout Span<u32>, outMeta: inout Span<u32>) {
        if rawL.ty.id != 1 && bst.count >= 32 { bst[31] = bst[31] +% 1 }
        let lv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawL, to: LlvmTy.i1())
        outMeta[0] = bst.count >= 30 ? bst[29] : 0xFFFF_FFFF
        outMeta[1] = LlvmBuilder.nextLabel(&bst)
        outMeta[2] = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, lv, thenL: isAnd ? outMeta[1] : outMeta[2], elseL: isAnd ? outMeta[2] : outMeta[1])
        LlvmBuilder.label(&ir, &bst, outMeta[1])
    }

    /// Finishes `lowerShortCircuit` right-hand coerce & `phi2`.
    pub static fun endShortCircuit(rawR: LlvmVal, isAnd: bool, _ meta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if rawR.ty.id != 1 && bst.count >= 32 { bst[31] = bst[31] +% 1 }
        let rv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawR, to: LlvmTy.i1())
        let predR: u32 = bst.count >= 30 ? bst[29] : meta[1]
        LlvmBuilder.br(&ir, &bst, to: meta[2])
        LlvmBuilder.label(&ir, &bst, meta[2])
        LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.i1(), valueA: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), isAnd ? 0 : 1), labelA: meta[0], valueB: rv, labelB: predR)
    }

    /// Packs a pre-evaluated tuple element array `(rawR, rawT, lim)` into a `userObject` aggregate.
    pub static fun emitTupleObj(_ rawR: Span<u32>, _ rawT: Span<u32>, lim: usize, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        var obj: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
        for i in 0..lim {
            let ev = LlvmVal(reg: rawR[i], ty: LlvmTy.fromIdentifier(rawT[i]))
            obj = LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: i as u32, LlvmBuilder.coerce(&ir, &bst, ev, to: LlvmTy.i64()))
        }
        obj
    }

    /// Extracts string-literal / dot-span fast-path check for `preCheckCallArg`.
    private static fun checkSpecialCallArgKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, argNode: u32, expId: u32
    ) -> u32 {
        let ak: u32 = AstArena.nodeKind(ast, argNode)
        if ak == AstKind.stringLiteral() && expId == 7 {
            let ti: u32 = AstArena.nodeToken(ast, argNode)
            return ((ti as usize) < tokens.count && !StringDecode.hasInterpolation(src, tokens[ti as usize])) ? 7 : 0
        }
        if ak == 37 && expId == 7 { return 7 }
        if ak == AstKind.structLiteral() && LlvmExprP1.isSpanType(expId) { return expId }
        (ak == AstKind.call() && AstArena.nodeA(ast, argNode) == 0 && LlvmExprP1.isSpanType(expId)) ? expId : 0
    }

    /// Checks `lowerCallArg` pre-evaluation fast paths (scoped enum, mut field, mut ptr).
    /// Sets `outKind[0] = 1` if handled (returns value), `2` if string-span init (needs lowerTypedInitialize), `0` if regular eval needed (`outKind[1] = exp.id`).
    pub static fun preCheckCallArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        callMeta: inout Span<u32>, argWrap: u32, outKind: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let argNode: u32 = AstArena.nodeA(ast, argWrap)
        let isMutArg: bool = (AstArena.nodeAux(ast, argWrap) & 1) != 0
        let symIdx: u32 = callMeta[0]
        let rtk: u32 = callMeta[1]
        let mtok: u32 = callMeta[2]
        let argIdx = callMeta[3] as usize
        let scopedEnum: LlvmVal = LlvmExprP4.tryLowerScopedEnumArg(src, tokens, ast, syms, symIdx: symIdx, argIdx: argIdx, argNode: argNode, &ir, &bst)
        if scopedEnum.ty.id != 0 {
            outKind[0] = 1
            return scopedEnum
        }
        let exp: LlvmTy = LlvmExprP4.expectedArgumentType(src, tokens, syms, symbolIndex: symIdx, rtKind: rtk, mtok: mtok, argumentIndex: argIdx, fallbackIdentifier: 5)
        if exp.id == 6 && isMutArg && AstArena.nodeKind(ast, argNode) == AstKind.member() {
            outKind[0] = 1
            return LlvmExprP4.lowerMutFieldArg(src, tokens, ast, syms, lvars, argNode: argNode, &callMeta, &ir, &bst)
        }
        if exp.id == 6 {
            let mp: LlvmVal = LlvmExprP4.tryLowerMutPtrArg(src, tokens, ast, lvars, argNode: argNode, isMutArg: isMutArg, &bst)
            if mp.ty.id == 6 {
                outKind[0] = 1
                return mp
            }
        }
        let spKind: u32 = LlvmExprEmit2.checkSpecialCallArgKind(src, tokens, ast, argNode: argNode, expId: exp.id)
        if spKind != 0 {
            outKind[0] = 2
            outKind[1] = spKind
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        outKind[0] = 0
        outKind[1] = exp.id
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Resolves `RawBuf` generic call metadata (`outInfo = [gk, ec]`). Returns `1` if handled immediately (`sizeof` or error), `2` if needs arg eval, `0` if not RawBuf generic.
    pub static fun checkRawBufGeneric(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>,
        rtk: u32, nameToken: u32, node: u32, outInfo: inout Span<u32>,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        outInfo[0] = 0
        if (rtk != 1 && rtk != 11) || AstArena.nodeToken(ast, node) == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let gk: u32 = LlvmExprP4.rawBufGenericKind(src, tokens, nameToken: nameToken)
        if gk == 0 {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        let ec: u32 = LlvmExprP4.rawBufElemCode(src, tokens, etok: AstArena.nodeToken(ast, node))
        if ec == 99 {
            if bst.count >= 32 { bst[31] = bst[31] +% 1 }
            outInfo[0] = 1
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 0)
        }
        if gk == 4 {
            outInfo[0] = 1
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), LlvmExprP4.rawBufElemBytes(ec))
        }
        outInfo[0] = 2
        outInfo[1] = gk
        outInfo[2] = ec
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    /// Resolves `Atomic<T>` method metadata on `recvN`; returns `0` if not Atomic, `1` if error (non-ident), `2` if ready (`outInfo = [astTok, ptrReg, isA32]`).
    pub static fun checkAtomicDispatch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>,
        ownerToken: u32, nameToken: u32, recvN: u32, outInfo: inout Span<u32>, bst: inout Span<u32>
    ) -> u32 {
        if !LlvmExprP3.isAtomicOwner(src, tokens, ownerToken: ownerToken) {
            return 0
        }
        let astTok: u32 = LlvmExprP2.synthAtomicMethodToken(src, tokens, nameToken: nameToken)
        if astTok == 0 {
            return 0
        }
        if AstArena.nodeKind(ast, recvN) != AstKind.ident() {
            if bst.count >= 32 { bst[31] = bst[31] +% 1 }
            return 1
        }
        outInfo[0] = astTok
        outInfo[1] = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF
        outInfo[2] = LlvmObjOps.lvarIsAtomic32(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst) ? 1 : 0
        2
    }

    /// Lowers a single-quoted character literal (`'a'`, `'\n'`, `'\\'`) to `i8`.
    pub static fun emitCharConstAtom(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let ti: u32 = AstArena.nodeToken(ast, node)
        let byteV: u64 = (ti as usize) < tokens.count ? StringDecode.decodeCharLiteral(src, tokens[ti as usize]) : 0
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i8(), byteV)
    }

    /// Computes SIMD instance method synthetic token (`0` if not a SIMD method).
    pub static fun simdMethodSynthTok(_ src: Span<u8>, _ tokens: Span<u64>, tyId: u32, nameToken: u32) -> u32 {
        if tyId == 20 { return LlvmExprP3.synthSimd16Token(src, tokens, nameToken: nameToken) }
        if tyId == 21 { return LlvmExprP2.synthSimd4Token(src, tokens, nameToken: nameToken) }
        if tyId == 40 { return LlvmExprP2.synthSimd4F32Token(src, tokens, nameToken: nameToken) }
        if tyId == 22 { return LlvmExprP3.synthSimd2Token(src, tokens, nameToken: nameToken) }
        0
    }

    /// Returns `true` when `node` is a `Simd4<f32>.{make,splat,load}(...)` static call.
    pub static fun isSimd4F32StaticCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, rtk: u32, node: u32) -> bool {
        if rtk != 8 { return false }
        let etok: u32 = AstArena.nodeToken(ast, node)
        (etok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[etok as usize], 0x323366, len: 3)
    }

    /// Checks whether `callArg` at slot `pi` should be filled by a default or missing-arg fallback (`returns 1` if filled, `0` if caller must evaluate `extra[argOff + ai]`).
    pub static fun tryFillDefaultOrMissing(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>,
        _ cm: Span<u32>, _ idxPack: Span<usize>,
        ar: inout Span<u32>, at: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> bool {
        let node: u32 = cm[5]
        let argOff = AstArena.nodeB(ast, node) as usize
        let argc = AstArena.nodeAux(ast, node) as usize
        let symIdx: u32 = cm[0]
        let ntMask: u32 = SemaTable.symbolNonTrailingDefaultMask(syms, symIdx)
        let pi: usize = idxPack[0]
        let ai: usize = idxPack[1]
        let defCur: usize = idxPack[2]
        let hasArg: bool = ai < argc && argOff +% ai < extra.count
        let rawLbl: u32 = hasArg ? AstArena.nodeToken(ast, extra[argOff +% ai]) : 0
        let argH: u32 = rawLbl > 0 ? SemaTable.paramLabelHash16(src, tokens, lblTok: rawLbl -% 1) : 0
        if LlvmExprP4.shouldFillDefaultArg(syms, symCount: bst[25], symIdx: symIdx, pi: pi, minP: cm[7] as usize, fullP: cm[6] as usize, ntMask: ntMask, defCur: defCur, hasArg: hasArg, argH: argH, remGiven: argc -% ai) {
            let dv: LlvmVal = LlvmExprP5.emitDefaultArgVal(syms, symIdx, pi: pi, defSlot: ntMask != 0 ? defCur : (pi -% (cm[7] as usize)), &ir, &bst, &cpool)
            ar[pi] = dv.reg
            at[pi] = dv.ty.id
            return true
        }
        if hasArg {
            return false
        }
        let zv: LlvmVal = LlvmExprP4.emitMissingArgFallback(syms, symIdx: symIdx, pi: pi, &ir, &bst)
        ar[pi] = zv.reg
        at[pi] = zv.ty.id
        true
    }
}
