/// Post-Evaluation Call, Argument, and Dispatch Leaf Emitters (Part 2) (`proven`).
///
/// Handles `Span` constructors, contextual call-argument/assignment owner tracking, call metadata
/// setup and mutating write-backs, indirect function-pointer setup, and default-argument fill.
/// Control-flow diamonds (`ternary`, `??`, `&&`/`||`) and literal atoms live in `compiler.emit.llvm_cf_emit`.
proven mod compiler.emit.llvm_expr_emit2

use compiler.ast.arena
use compiler.emit.llvm_array_mw
use compiler.emit.llvm_builder
use compiler.emit.llvm_cf_emit
use compiler.emit.llvm_collections
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p2
use compiler.emit.llvm_expr_p3
use compiler.emit.llvm_expr_p4
use compiler.emit.llvm_expr_p5
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_pco
use compiler.emit.llvm_pco_monoid
use compiler.emit.llvm_simd_ops
use compiler.emit.llvm_raii
use compiler.emit.llvm_str_ops
use compiler.emit.llvm_str_ops2
use compiler.emit.llvm_text_opt
use compiler.emit.llvm_wide128
use compiler.emit.string_decode
use compiler.sema.symbols
/// Call-argument, write-back, and constructor dispatch helpers for `LlvmExprLower`.
pub struct LlvmExprEmit2 {
    /// Checks contextual `Span<T>` `.(stack:/heap:/capacity:/mapped:)` calls.
    /// Returns a stack span directly (`outMeta[0] = 0`) or `[1, isMapped, argExpr]` when heap/mapped count needs lowering.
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
        let isMapped: bool = (lblTok as usize) < tokens.count && AstArena.tokenMatches(src, tokens[lblTok as usize], b"mapped")
        if !isHeap && !isMapped {
            outMeta[0] = 0
            if AstArena.nodeKind(ast, argExpr) != AstKind.intLiteral {
                LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonConstStackSpan(), tok: AstArena.nodeToken(ast, argExpr))
                return LlvmBuilder.stackSpan(&ir, &bst, spanType: ty, count: 0)
            }
            return LlvmBuilder.stackSpan(&ir, &bst, spanType: ty, count: LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, argExpr)))
        }
        outMeta[0] = 1
        outMeta[1] = isMapped ? 1 : 0
        outMeta[2] = argExpr
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    /// Emits heap or mapped `Span<T>` allocation call for a pre-lowered element count `cntRaw`.
    pub static fun finishDotSpanHeap(
        ty: LlvmTy, isMapped: bool, cntRaw: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let argVal: LlvmVal = LlvmBuilder.coerce(&ir, &bst, cntRaw, to: LlvmTy.i64)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = argVal.reg
        at[0] = LlvmTy.i64.id
        LlvmRaii.noteSpanAlloc(isMapped: isMapped, styId: ty.id, &bst)
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmExprP3.synthHeapToken(isMapped: isMapped, styId: ty.id), ar, at, argc: 1, returnType: ty)
    }
    /// Delegates call-argument expected-owner push to `LlvmComputedOps`.
    pub static fun pushCallArgOwner(_ syms: Span<u64>, symIdx: u32, argIdx: usize, saved: inout Span<u32>, bst: inout Span<u32>) { LlvmComputedOps.pushCallArgOwner(syms, symIdx: symIdx, argIdx: argIdx, &saved, &bst) }
    /// Pushes assignment LHS variable owner token into `bst[21]` for contextual leading-dot sugar (including `arr[i] = val` on `Array<Struct>`).
    pub static fun pushAssignOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, lhs: u32, bst: inout Span<u32>) -> u32 {
        let prev: u32 = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        if bst.count < 22 { return prev }
        if AstArena.nodeKind(ast, lhs) == AstKind.ident {
            let ot: u32 = LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, lhs), lvars, bst)
            if ot != 0xFFFF_FFFF { bst[21] = ot }
            return prev
        }
        LlvmArrayMw.pushIndexAssignOwner(src, tokens, ast, lvars, lhs: lhs, &bst)
        prev
    }
    /// Checks `Span(...)` constructor; sets `outMeta` to `[0]` (stack), `[1, isMapped, cntExpr]` (heap/mapped), or `[2, ptrExpr, cntExpr]`.
    pub static fun checkSpanCtor(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, node: u32, outMeta: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let argOff = AstArena.nodeB(ast, node) as usize
        let aw: u32 = argOff < extra.count ? extra[argOff] : 0
        if AstArena.nodeAux(ast, node) == 2 && argOff +% 1 < extra.count {
            outMeta[0] = 2
            outMeta[1] = AstArena.nodeA(ast, aw)
            outMeta[2] = AstArena.nodeA(ast, extra[argOff +% 1])
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let rawLbl: u32 = AstArena.nodeToken(ast, aw)
        let lblTok: u32 = rawLbl > 0 ? (rawLbl -% 1) : 0xFFFF_FFFF
        let isHeap: bool = LlvmExprP5.isHeapSpanLabel(src, tokens, ast, labelTok: lblTok, argExpr: AstArena.nodeA(ast, aw))
        let isMapped: bool = (lblTok as usize) < tokens.count && AstArena.tokenMatches(src, tokens[lblTok as usize], b"mapped")
        if !isHeap && !isMapped { outMeta[0] = 0
            return LlvmObjRender.lowerSpanCtor(src, tokens, ast, extra, node, &ir, &bst) }
        outMeta[0] = 1
        outMeta[1] = isMapped ? 1 : 0
        outMeta[2] = AstArena.nodeA(ast, aw)
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    /// Emits inline `Span(ptr, count:)` / `Span<T>(ptr, count:)` from pre-evaluated `(ptrRaw, cntRaw)` via `MK_SPAN`.
    pub static fun emitSpanFromPtr(_ src: Span<u8>, _ tokens: Span<u64>, etok: u32, ptrRaw: LlvmVal, cntRaw: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        LlvmExprP4.emitMakeSpan(&ir, &bst, ptrVal: LlvmExprP4.coerceRawBufPtr(ptrRaw, &ir, &bst, &cpool), countVal: cntRaw, spanTy: LlvmExprP4.resolveSpanPtrType(src, tokens, etok: etok, ptrTy: ptrRaw.ty))
    }
    /// Emits `unsafe { ptr[lo..hi] }` / `ptr[lo..=hi]` with range-order & overflow trap guard and typed inline `MK_SPAN`.
    pub static fun finishPtrSlice(
        isInclusive: bool, ptrV: LlvmVal, lowV: LlvmVal, rawHigh: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let lo: LlvmVal = LlvmBuilder.coerce(&ir, &bst, lowV, to: LlvmTy.i64)
        let hi: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawHigh, to: LlvmTy.i64)
        var ok: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUle, lo, hi)
        var hiEnd: LlvmVal = hi
        if isInclusive {
            let maxV: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0xFFFF_FFFF_FFFF_FFFF)
            ok = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, ok, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpUlt, hi, maxV))
            hiEnd = LlvmBuilder.binop(&ir, &bst, LlvmOp.add, hi, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1))
        }
        let lOk: u32 = LlvmBuilder.nextLabel(&bst)
        let lBad: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, ok, thenL: lOk, elseL: lBad)
        LlvmBuilder.label(&ir, &bst, lBad)
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        let _t: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF95, ar, at, argc: 0, returnType: LlvmTy.voidType)
        LlvmBuilder.br(&ir, &bst, to: lOk)
        LlvmBuilder.label(&ir, &bst, lOk)
        let newLen: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.sub, hiEnd, lo)
        let basePtr: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, ptrV, lo)
        LlvmExprP4.emitMakeSpan(&ir, &bst, ptrVal: basePtr, countVal: newLen, spanTy: LlvmExprP4.ptrToSpanTy(ptrV.ty))
    }
    /// Initializes `callMeta` for `lowerCall` and stores `retId` in `cm[16]`.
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
    private static fun noteThrownErrorType(_ syms: Span<u64>, symIdx: u32, bst: inout Span<u32>) {
        if symIdx == 0xFFFF_FFFF || bst.count < 184 || bst[30] == 0 {
            return
        }
        let fnKey: u64 = SemaTable.symbolKey(syms, symIdx)
        if fnKey == 0 {
            return
        }
        let thSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.paramEnumPrefixKey(fnKey, 15))
        if thSym == 0xFFFF_FFFF {
            return
        }
        bst[181] = SemaTable.symbolReturnType(syms, thSym) == SemaTy.typeUser ? 1 : 0
        bst[182] = SemaTable.symbolFileIdentifier(syms, thSym) == bst[78] ? SemaTable.symbolOwnerToken(syms, thSym) : 0xFFFF_FFFF
    }
    /// Performs mut-field receiver and argument write-backs after `callDirect` and disarms RAII on consuming calls.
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
    /// Prepares an indirect function-pointer call; returns `true` when `callee` is a local function pointer (`outInfo = [fnReg, retId]`).
    pub static fun prepareIndirectCall(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>,
        _ tgt: Span<u32>, rtk: u32, node: u32,
        cm: inout Span<u32>, outInfo: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> bool {
        let callee: u32 = AstArena.nodeA(ast, node)
        if tgt[1] != 0xFFFF_FFFF || rtk != 0 || tgt[0] != 0xFFFF_FFFF || AstArena.nodeKind(ast, callee) != AstKind.ident {
            return false
        }
        let nt: u32 = AstArena.nodeToken(ast, callee)
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, nt, lvars, bst)
        if si.ty.id != 6 {
            return false
        }
        let fnReg: u32 = si.reg < 0x10000 ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType), LlvmTy.pointerType).reg : (si.reg & 0xFFFF)
        let fMeta: u32 = LlvmObjOps.lvarOwner(src, tokens, nt, lvars, bst)
        outInfo[0] = fnReg
        outInfo[1] = (fMeta != 0xFFFF_FFFF && (fMeta & 0x8000_0000) != 0) ? (fMeta & 0xFFFF) : 5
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
    /// Emits a non-short-circuit binary operator from pre-evaluated `(lRaw, rRaw)`.
    private static fun tryEmitNoWrapAdd(l: LlvmVal, r: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if l.ty.id >= 2 && l.ty.id <= 5 && r.ty.id >= 2 && r.ty.id <= 5 {
            return LlvmBuilder.binopNuw(&ir, &bst, l, r)
        }
        (LlvmTy.isSigned(l.ty) && LlvmTy.isSigned(r.ty) && l.ty.id != 17 && r.ty.id != 17) ? LlvmBuilder.binopNsw(&ir, &bst, l, r) : LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    private static fun tryEmitPtrArith(op: u32, l: LlvmVal, r: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if !LlvmTy.isAnyPtr(l.ty) || LlvmTy.intBits(r.ty) == 0 || (op != 52 && op != 53 && op != 57 && op != 58) {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let idx: LlvmVal = LlvmBuilder.coerce(&ir, &bst, r, to: LlvmTy.i64)
        let off: LlvmVal = (op == 53 || op == 58) ? LlvmBuilder.binop(&ir, &bst, LlvmOp.sub, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), idx) : idx
        LlvmBuilder.ptrElementPointer(&ir, &bst, l, off)
    }
    private static fun tryEmitPcoBinOp(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, op: u32, node: u32, l: LlvmVal, r: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let ptrV: LlvmVal = LlvmExprEmit2.tryEmitPtrArith(op: op, l: l, r: r, &ir, &bst)
        if ptrV.ty.id != 0 { return ptrV }
        let nirEq: LlvmVal = LlvmComputedOps.tryEmitNominalIrEq(op: op, l: l, r: r, &ir, &bst)
        if nirEq.ty.id != 0 { return nirEq }
        let isCt: bool = bst.count >= 82 && bst[81] != 0
        let egV: LlvmVal = LlvmPco.tryFoldEgraphIdentity(src, tokens, ast, op: op, node: node, l: l, r: r, isCtFn: isCt, &ir, &bst)
        if egV.ty.id != 0 { return egV }
        if op == 52 && !isCt { return LlvmExprEmit2.tryEmitNoWrapAdd(l: l, r: r, &ir, &bst) }
        if op == 55 { return LlvmPco.tryEmitNarrowBarrett(src, tokens, ast, node: node, l: l, &ir, &bst) }
        op == 56 ? LlvmPcoMonoid.tryEmitTheoryMod(src, tokens, ast, node: node, l: l, r: r, isCtFn: isCt, &ir, &bst) : LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    pub static fun finishBinaryOp(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, node: u32, lRaw: LlvmVal, rRaw: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let op: u32 = AstArena.nodeAux(ast, node)
        let lhsN: u32 = AstArena.nodeA(ast, node)
        let rhsN: u32 = AstArena.nodeB(ast, node)
        let rWid: LlvmVal = LlvmExprP1.widenShiftLitRhs(ast, op: op, lhsN: lhsN, rRaw: rRaw, &ir, &bst)
        let l: LlvmVal = LlvmExprP1.promoteF64Lit(src, tokens, ast, peerTyId: rWid.ty.id, node: lhsN, val: lRaw, &ir, &bst)
        let r: LlvmVal = LlvmExprP1.promoteF64Lit(src, tokens, ast, peerTyId: l.ty.id, node: rhsN, val: rWid, &ir, &bst)
        if op == 48 || op == 49 {
            let teq: LlvmVal = LlvmStrOps2.tryEmitTextEq(src, tokens, ast, extra, syms, lvars, node: node, l: l, r: r, &ir, &bst, &cpool)
            if teq.ty.id != 0 { return teq }
        }
        if op == 52 {
            let cat: LlvmVal = LlvmStrOps2.tryEmitStringConcat(ast, lhsNode: lhsN, rhsNode: rhsN, l: l, r: r, &ir, &bst, &cpool)
            if cat.ty.id != 0 { return cat }
        }
        if l.ty.id == 13 || r.ty.id == 13 { return LlvmExprP2.lowerAggregateBinary(src, tokens, ast, extra, syms, lvars, node: node, l: l, r: r, &ir, &bst, &cpool) }
        if op >= 60 && op <= 62 { return LlvmWide128.tryEmitSatOp(op: op, l: l, r: r, &ir, &bst, &cpool) }
        let pcoV: LlvmVal = LlvmExprEmit2.tryEmitPcoBinOp(src, tokens, ast, op: op, node: node, l: l, r: r, &ir, &bst)
        if pcoV.ty.id != 0 { return pcoV }
        let lop = LlvmOp.fromTokenOpcode(op)
        LlvmOp.isCmp(lop) ? LlvmBuilder.icmp(&ir, &bst, lop, l, r) : LlvmBuilder.binop(&ir, &bst, lop, l, r)
    }
    /// Delegates `LlvmCfEmit` literal, control-flow diamond, and tuple packing emitters.
    pub static fun emitStringSpanLit(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, initializeN: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal { LlvmCfEmit.emitStringSpanLit(src, tokens, ast, initializeN: initializeN, &ir, &bst) }
    pub static fun emitStringConstAtom(_ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal { LlvmCfEmit.emitStringConstAtom(ast, node: node, &ir, &bst) }
    pub static fun emitCharConstAtom(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal { LlvmCfEmit.emitCharConstAtom(src, tokens, ast, node: node, &ir, &bst) }
    pub static fun beginTernary(c: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, outLabels: inout Span<u32>) -> u32 { LlvmCfEmit.beginTernary(c, &ir, &bst, &outLabels) }
    pub static fun endTernary(t: LlvmVal, predT: u32, eRaw: LlvmVal, _ labels: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal { LlvmTextOpt.endTernaryTyped(t: t, predT: predT, eRaw: eRaw, labels, &ir, &bst) }
    pub static fun beginNilCoalesce(lhs: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, outMeta: inout Span<u32>) -> LlvmVal { LlvmTextOpt.beginNilCoalesceTyped(lhs: lhs, &ir, &bst, &outMeta) }
    pub static fun endNilCoalesce(someRaw: LlvmVal, rhsRaw: LlvmVal, _ meta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal { LlvmTextOpt.endNilCoalesceTyped(someRaw: someRaw, rhsRaw: rhsRaw, meta, &ir, &bst) }
    pub static fun beginShortCircuit(rawL: LlvmVal, isAnd: bool, ir: inout Span<u64>, bst: inout Span<u32>, outMeta: inout Span<u32>) { LlvmCfEmit.beginShortCircuit(rawL, isAnd: isAnd, &ir, &bst, &outMeta) }
    pub static fun endShortCircuit(rawR: LlvmVal, isAnd: bool, _ meta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal { LlvmCfEmit.endShortCircuit(rawR, isAnd: isAnd, meta, &ir, &bst) }
    pub static fun emitTupleObj(_ rawR: Span<u32>, _ rawT: Span<u32>, lim: usize, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal { LlvmCfEmit.emitTupleObj(rawR, rawT, lim: lim, &ir, &bst) }
    private static fun checkSpecialCallArgKind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, argNode: u32, expId: u32
    ) -> u32 {
        let ak: u32 = AstArena.nodeKind(ast, argNode)
        if ak == AstKind.stringLiteral && expId == 7 {
            let ti: u32 = AstArena.nodeToken(ast, argNode)
            return ((ti as usize) < tokens.count && !StringDecode.hasInterpolation(src, tokens[ti as usize])) ? 7 : 0
        }
        if ak == 37 && LlvmTextOpt.isTernaryAggregateTy(expId) { return expId }
        if ak == AstKind.structLiteral && LlvmExprP1.isSpanType(expId) { return expId }
        (ak == AstKind.call && AstArena.nodeA(ast, argNode) == 0 && LlvmExprP1.isSpanType(expId)) ? expId : 0
    }
    private static fun tryLowerSpanIdxMutArg(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>,
        argNode: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let bn: u32 = AstArena.nodeA(ast, argNode)
        let ixn: u32 = AstArena.nodeB(ast, argNode)
        if AstArena.nodeKind(ast, bn) != AstKind.ident { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, bn), lvars, bst)
        if !LlvmTy.isSpan(si.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let sp: LlvmVal = si.reg < 0x10000 ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType), si.ty) : LlvmVal(reg: si.reg & 0xFFFF, ty: si.ty)
        let ik: u32 = AstArena.nodeKind(ast, ixn)
        var iv = LlvmVal(reg: 0, ty: LlvmTy.voidType)
        if ik == AstKind.intLiteral { iv = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, LlvmObjOps.parseInt(src, tokens, AstArena.nodeToken(ast, ixn))) }
        else if ik == AstKind.ident {
            let lv: LlvmVal = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, ixn), lvars, bst)
            if lv.ty.id != 0 { iv = lv.reg < 0x10000 ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: lv.reg, ty: LlvmTy.pointerType), lv.ty) : LlvmVal(reg: lv.reg & 0xFFFF, ty: lv.ty) }
        }
        iv.ty.id != 0 ? LlvmBuilder.spanElementPointer(&ir, &bst, sp, iv) : LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    /// Checks `lowerCallArg` pre-evaluation fast paths (scoped enum, mut field, mut ptr, `&span[i]`, span init).
    pub static fun preCheckCallArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, callMeta: inout Span<u32>, argWrap: u32, outKind: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let argNode: u32 = AstArena.nodeA(ast, argWrap)
        let isMutArg: bool = (AstArena.nodeAux(ast, argWrap) & 1) != 0
        let symIdx: u32 = callMeta[0]
        let rtk: u32 = callMeta[1]
        let mtok: u32 = callMeta[2]
        let argIdx = callMeta[3] as usize
        let scopedEnum: LlvmVal = LlvmExprP4.tryLowerScopedEnumArg(src, tokens, ast, syms, symIdx: symIdx, argIdx: argIdx, argNode: argNode, &ir, &bst)
        if scopedEnum.ty.id != 0 { outKind[0] = 1
            return scopedEnum }
        let exp: LlvmTy = LlvmExprP4.expectedArgumentType(src, tokens, syms, symbolIndex: symIdx, rtKind: rtk, mtok: mtok, argumentIndex: argIdx, fallbackIdentifier: 5)
        if exp.id == 6 {
            if isMutArg && AstArena.nodeKind(ast, argNode) == AstKind.index {
                let spPtr: LlvmVal = LlvmExprEmit2.tryLowerSpanIdxMutArg(src, tokens, ast, lvars, argNode: argNode, &ir, &bst)
                if spPtr.ty.id == 6 { outKind[0] = 1
                    return spPtr }
            }
            let isNative: bool = rtk != 0 || (symIdx != 0xFFFF_FFFF && (SemaTable.symbolFlags(syms, symIdx) & 2) != 0)
            let mp: LlvmVal = LlvmExprP4.tryLowerMutCallArg(src, tokens, ast, syms, lvars, argNode: argNode, isMutArg: isMutArg, isNative: isNative, &callMeta, &ir, &bst)
            if mp.ty.id == 6 { outKind[0] = 1
                return mp }
        }
        let spKind: u32 = LlvmExprEmit2.checkSpecialCallArgKind(src, tokens, ast, argNode: argNode, expId: exp.id)
        if spKind != 0 { outKind[0] = 2
            outKind[1] = spKind
            return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        LlvmExprEmit2.tryPreLowerTextOrFloat(src, tokens, ast, syms, lvars, callMeta, argNode: argNode, expId: exp.id, &outKind, &ir, &bst)
    }
    private static fun tryPreLowerTextOrFloat(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ callMeta: Span<u32>, argNode: u32, expId: u32, outKind: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if expId == 7 {
            let tv: LlvmVal = LlvmTextOpt.tryLowerTextArgToSpan(src, tokens, ast, syms, lvars, argNode: argNode, &ir, &bst)
            if tv.ty.id == 7 { outKind[0] = 1
                return tv }
        }
        if expId == 5 || expId == 15 {
            let fv: LlvmVal = LlvmTextOpt.tryLowerGenericFloatArg(src, tokens, ast, lvars, callMeta, argNode: argNode, expId: expId, &ir, &bst)
            if fv.ty.id != 0 { outKind[0] = 1
                return fv }
        }
        outKind[0] = 0
        outKind[1] = expId
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    /// Resolves `RawBuf` generic call metadata (`outInfo = [gk, ec]`).
    pub static fun checkRawBufGeneric(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, rtk: u32, nameToken: u32, node: u32, outInfo: inout Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        outInfo[0] = 0
        if (rtk != 1 && rtk != 11) || AstArena.nodeToken(ast, node) == 0 { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let gk: u32 = LlvmExprP4.rawBufGenericKind(src, tokens, nameToken: nameToken)
        if gk == 0 { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let ec: u32 = LlvmExprP4.rawBufElemCode(src, tokens, etok: AstArena.nodeToken(ast, node))
        if ec == 99 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.unsupportedRawOrAtomic(), tok: AstArena.nodeToken(ast, node))
            outInfo[0] = 1
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
        }
        if gk == 4 { outInfo[0] = 1
            return LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, LlvmExprP4.rawBufElemBytes(ec)) }
        outInfo[0] = 2
        outInfo[1] = gk
        outInfo[2] = ec
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
    /// Resolves `Atomic<T>` method metadata on `recvN` (`0` = not atomic, `1` = error, `2` = ready).
    pub static fun checkAtomicDispatch(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, ownerToken: u32, nameToken: u32, recvN: u32, outInfo: inout Span<u32>, bst: inout Span<u32>) -> u32 {
        if !LlvmExprP3.isAtomicOwner(src, tokens, ownerToken: ownerToken) { return 0 }
        let astTok: u32 = LlvmExprP2.synthAtomicMethodToken(src, tokens, nameToken: nameToken)
        if astTok == 0 { return 0 }
        if AstArena.nodeKind(ast, recvN) != AstKind.ident {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.unsupportedRawOrAtomic(), tok: AstArena.nodeToken(ast, recvN))
            return 1
        }
        outInfo[0] = astTok
        outInfo[1] = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst).reg & 0xFFFF
        outInfo[2] = LlvmObjOps.lvarIsAtomic32(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst) ? 1 : 0
        2
    }
    /// Computes SIMD instance method synthetic token (`0` if not a SIMD method).
    pub static fun simdMethodSynthTok(_ src: Span<u8>, _ tokens: Span<u64>, tyId: u32, nameToken: u32) -> u32 {
        if tyId == 20 { return LlvmExprP3.synthSimd16Token(src, tokens, nameToken: nameToken) }
        if tyId == 21 { return LlvmExprP2.synthSimd4Token(src, tokens, nameToken: nameToken) }
        if tyId == 40 { return LlvmExprP2.synthSimd4F32Token(src, tokens, nameToken: nameToken) }
        if tyId == 22 { return LlvmExprP3.synthSimd2Token(src, tokens, nameToken: nameToken) }
        if tyId == 51 && (nameToken as usize) < tokens.count { return LlvmExprP5.synthSimd8Method(src, tokens[nameToken as usize]) }
        tyId >= 50 ? LlvmSimdOps.synthSimdHiMethod(src, tokens, tyId: tyId, nameToken: nameToken) : 0
    }
    /// Returns `true` when `node` is a `Simd4<f32>` or `Simd2<f64>` static call (`make`/`splat`/`load`/`loadF16`).
    pub static fun isSimd4F32StaticCall(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, rtk: u32, node: u32) -> bool {
        if rtk != 8 && rtk != 9 { return false }
        let etok = AstArena.nodeToken(ast, node) as usize
        etok < tokens.count && (rtk == 8 ? AstArena.tokenMatches(src, tokens[etok], b"f32") : AstArena.tokenMatches(src, tokens[etok], b"f64"))
    }

    /// Fills parameter slot `pi` with a default value or missing-argument fallback when applicable.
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
        if hasArg { return false }
        let zv: LlvmVal = LlvmExprP4.emitMissingArgFallback(syms, symIdx: symIdx, pi: pi, &ir, &bst)
        ar[pi] = zv.reg
        at[pi] = zv.ty.id
        true
    }

    /// Resolves a struct's mutable `yield mut` addressor `Owner.subscript(&self, idx) -> *T` (`0xFFFF_FFFF` if absent).
    pub static fun lookupYieldAddrSym(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, baseN: u32, _ bst: Span<u32>, outInfo: inout Span<u32>, outKey: inout Span<u64>) -> u32 {
        if AstArena.nodeKind(ast, baseN) != AstKind.ident { return 0xFFFF_FFFF }
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, baseN), lvars, bst)
        if si.ty.id != 13 { return 0xFFFF_FFFF }
        let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: baseN, depth: 0)
        if pref == 0 { return 0xFFFF_FFFF }
        let key: u64 = LlvmCollections.hashSuffix(pref, b"subscript")
        let sym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], key)
        let retSema: u32 = sym != 0xFFFF_FFFF ? SemaTable.symbolReturnType(syms, sym) : 0
        if retSema != 11 && (retSema < 30 || retSema > 39) { return 0xFFFF_FFFF }
        outInfo[0] = si.reg & 0xFFFF
        outInfo[1] = retSema
        outKey[0] = key
        sym
    }
    /// Calls `Owner.subscript(&base, idx) -> *T`, returning the projected element pointer (zero copy, zero alloc).
    pub static fun callYieldAddr(_ syms: Span<u64>, sym: u32, addrKey: u64, basePtrReg: u32, idx: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        let iv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, idx, to: LlvmTy.fromSema(SemaTable.symbolParameterType(syms, sym, 1)))
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = basePtrReg
        ar[1] = iv.reg
        at[0] = LlvmTy.pointerType.id
        at[1] = iv.ty.id
        LlvmCollections.callHash(addrKey, ar, at, argc: 2, retTy: LlvmTy.fromSema(SemaTable.symbolReturnType(syms, sym)), &ir, &bst, &cpool)
    }
    /// Recovers the projected element `LlvmTy` for an addressor `sym` returning `*T`.
    pub static fun yieldElemTy(_ syms: Span<u64>, sym: u32) -> LlvmTy {
        let retSema: u32 = SemaTable.symbolReturnType(syms, sym)
        retSema == 11 ? LlvmTy(id: 13) : LlvmTy.ptrElement(LlvmTy.fromSema(retSema))
    }
    /// Emits `yield mut self.field` field-word pointer GEP (`&self.field`) directly inside an addressor body.
    pub static fun emitYieldFieldPtr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, placeN: u32, returnType: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, placeN))
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst), nameToken: AstArena.nodeToken(ast, placeN)))
        let fidx: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolParameterCount(syms, fs) : 0
        let ep: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, LlvmVal(reg: LlvmExprP1.lvarFind(src, tokens, btok, lvars, bst).reg & 0xFFFF, ty: LlvmTy(id: 32)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, fidx as u64))
        LlvmVal(reg: ep.reg, ty: returnType)
    }
    /// Stores or compound-updates `box[i].field` through an addressor-projected struct pointer `elemPtr`.
    pub static fun yieldMemberStore(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, lhsNode: u32, elemPtr: LlvmVal, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) {
        let basePref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: AstArena.nodeA(ast, AstArena.nodeA(ast, lhsNode)), depth: 0)
        let getSym: u32 = basePref != 0 ? SemaTable.lookup(syms, symbolCount: bst[25], LlvmCollections.hashSuffix(basePref, b"subscript_get")) : 0xFFFF_FFFF
        let elemPref: u64 = getSym != 0xFFFF_FFFF ? (((SemaTable.symbolNameToken(syms, getSym) as u64) << 32) | (SemaTable.symbolNode(syms, getSym) as u64)) : 0
        let fs: u32 = elemPref != 0 ? SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHashFromPrefix(elemPref, src, tokens, nameToken: AstArena.nodeToken(ast, lhsNode))) : 0xFFFF_FFFF
        let fidx: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolParameterCount(syms, fs) : 0
        let fty: LlvmTy = fs != 0xFFFF_FFFF ? LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs)) : LlvmTy.i64
        let rhsV: LlvmVal = LlvmBuilder.coerce(&ir, &bst, v, to: fty)
        let nv: LlvmVal = ak == 47 ? rhsV : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: elemPtr, fieldIndex: fidx, fieldType: fty), rhsV)
        LlvmObjOps.objectPtrSetField(&ir, &bst, ptrV: elemPtr, fieldIndex: fidx, nv)
    }
}
