/// Strongly-Typed AST -> `LlvmBuilder` Statement & Assignment Lowering (`bst[24]=ret_ty_id`, `bst[25]=sym_cnt`).
proven mod compiler.emit.llvm_ast_assign

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_computed
use compiler.emit.llvm_expr_init
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_proto
use compiler.emit.llvm_raii
use compiler.emit.llvm_render
use compiler.emit.llvm_str_ops2
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Strongly-typed statement & module lowering engine (zero text generation during lowering!).
pub struct LlvmAstAssign {
    pub static fun lowerFieldAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) {
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, lhs))
        let mtok: u32 = AstArena.nodeToken(ast, lhs)
        let ptrV = LlvmVal(reg: LlvmExprLower.lvarFind(src, tokens, btok, lvars, bst).reg & 0xFFFF, ty: LlvmTy.pointerType())
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst), nameToken: mtok))
        let fidx: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolParameterCount(syms, fs) : 0
        let fwid: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolFieldWordWidth(syms, fs) : 1
        let fty = LlvmTy.fromIdentifier(fs != 0xFFFF_FFFF ? LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs)).id : 5)
        if fidx < 64 && LlvmObjOps.isSingleWordScalar(fty.id) && LlvmObjOps.isSingleWordScalar(v.ty.id) {
            let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: ptrV, fieldIndex: fidx, fieldType: fty), v)
            LlvmObjOps.objectPtrSetField(&ir, &bst, ptrV: ptrV, fieldIndex: fidx, nv)
            return
        }
        let curObj: LlvmVal = LlvmBuilder.load(&ir, &bst, ptrV, LlvmTy.userObject())
        let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectGetRange(&ir, &bst, curObj, fieldIndex: fidx, width: fwid, fieldType: fty), v)
        LlvmBuilder.store(&ir, &bst, LlvmObjOps.objectSetRange(&ir, &bst, curObj, fieldIndex: fidx, width: fwid, nv), into: ptrV, ty: LlvmTy.userObject())
    }

    /// Lowers `x.f = v` (direct field or computed property of a local) and `x.a.f = v` (through nested fields).
    pub static fun lowerMemberAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if AstArena.nodeKind(ast, AstArena.nodeA(ast, lhs)) != AstKind.ident() {
            if !LlvmExprInit.lowerComputedSetOnPath(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool) {
                LlvmExprLower.lowerNestedFieldAssign(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst)
            }
            return
        }
        if LlvmAstAssign.tryLowerComputedSet(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool) {
            return
        }
        LlvmAstAssign.lowerFieldAssign(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst)
    }

    /// Lowers `x.name = v` / `x.name op= v` on a computed property to `Owner__name(&x, v)` (the setter overload).
    /// A get-only property, or a receiver that is not a mutable place, is rejected (fail closed).
    pub static fun tryLowerComputedSet(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> bool {
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, lhs))
        let mtok: u32 = AstArena.nodeToken(ast, lhs)
        let otok: u32 = LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst)
        if otok == 0xFFFF_FFFF {
            return false
        }
        let getKey: u64 = LlvmComputedOps.getterKey(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok), nameToken: mtok, isStatic: false)
        let getSym: u32 = LlvmComputedOps.getterSymbol(syms, symbolCount: bst[25], key: getKey)
        if getSym == 0xFFFF_FFFF {
            return false
        }
        let setKey: u64 = LlvmComputedOps.setterKey(src, tokens, ownerPrefix: SemaTable.ownerPrefixHash(src, tokens, ownerToken: otok), nameToken: mtok)
        let setSym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], setKey)
        let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, btok, lvars, bst)
        let isPlace: bool = si.ty.id == 6 || si.reg < 0x10000
        if setSym == 0xFFFF_FFFF || !isPlace || AstArena.nodeKind(ast, AstArena.nodeA(ast, lhs)) != AstKind.ident() {
            if bst.count >= 32 {
                bst[31] = bst[31] +% 1
            }
            return true
        }
        let ptr = LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType())
        let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmComputedOps.emitGetter(&ir, &bst, &cpool, syms, sym: getSym, key: getKey, recv: ptr), v)
        LlvmComputedOps.emitSetter(&ir, &bst, &cpool, syms, setSym: setSym, setKey: setKey, ptr: ptr, v: nv)
        true
    }

    /// `self` bound to an exclusive (`mutating` / `mut self`) receiver is an SSA pointer to the caller's value.
    pub static fun isPointerReceiver(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, si: LlvmVal) -> bool {
        let tok: u32 = AstArena.nodeToken(ast, lhs)
        si.ty.id == 6 && si.reg >= 0x10000 && AstArena.nodeKind(ast, lhs) == AstKind.ident()
            && (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x666C6573, len: 4)
    }

    /// Lowers `self = v` / `self op= v` through a pointer receiver, storing the value's own type (enum tag or object).
    pub static fun assignThroughReceiver(si: LlvmVal, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) {
        let ptr = LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType())
        if ak == 47 {
            LlvmBuilder.store(&ir, &bst, v, into: ptr, ty: v.ty)
            return
        }
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmBuilder.load(&ir, &bst, ptr, v.ty), v), into: ptr, ty: v.ty)
    }

    private static fun lowerIndexAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let baseN: u32 = AstArena.nodeA(ast, lhs)
        let ix: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeB(ast, lhs), &ir, &bst, &cpool)
        if AstArena.nodeKind(ast, baseN) == AstKind.ident() {
            let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, baseN), lvars, bst)
            if si.ty.id == 13 {
                let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: baseN, depth: 0)
                LlvmCollections.emitSubscriptSet(syms, ownerPref: pref, basePtrReg: si.reg & 0xFFFF, idx: ix, val: v, &ir, &bst, &cpool)
                return
            }
        }
        let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, baseN, &ir, &bst, &cpool)
        if ak == 47 {
            LlvmBuilder.storeSpan(&ir, &bst, sp, ix, v)
            return
        }
        LlvmBuilder.storeSpan(&ir, &bst, sp, ix, LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmBuilder.loadSpan(&ir, &bst, sp, ix), v))
    }

    private static fun lowerDerefAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let pv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, lhs), &ir, &bst, &cpool)
        let pt: LlvmTy = LlvmTy.ptrElement(pv.ty)
        let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmBuilder.load(&ir, &bst, pv, pt), v)
        LlvmBuilder.store(&ir, &bst, nv, into: pv, ty: pt)
    }

    private static fun lowerAssignRhs(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, rhsN: u32, ak: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let prevAo: u32 = LlvmExprEmit2.pushAssignOwner(src, tokens, ast, lvars, lhs: lhs, &bst)
        var v: LlvmVal = LlvmVal(reg: 0, ty: LlvmTy.voidType())
        var lhsTy = LlvmTy.voidType()
        if ak == 47 && AstArena.nodeKind(ast, lhs) == AstKind.ident() {
            let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, lhs), lvars, bst)
            lhsTy = si.ty
            if si.ty.id == 7 || si.ty.id == 13 {
                v = LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: rhsN, ty: si.ty, &ir, &bst, &cpool)
            }
        }
        if v.ty.id == 0 {
            v = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, rhsN, &ir, &bst, &cpool)
        }
        if lhsTy.id != 0 && LlvmTy.isAnyPtr(lhsTy) != LlvmTy.isAnyPtr(v.ty) {
            v = LlvmStrOps2.emitCast(val: v, target: lhsTy, &ir, &bst, &cpool)
        }
        if bst.count >= 22 { bst[21] = prevAo }
        v
    }

    pub static fun lowerAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let lhs: u32 = AstArena.nodeA(ast, node)
        let ak: u32 = AstArena.nodeAux(ast, node)
        let v: LlvmVal = LlvmAstAssign.lowerAssignRhs(src, tokens, ast, extra, syms, lvars, lhs: lhs, rhsN: AstArena.nodeB(ast, node), ak: ak, &ir, &bst, &cpool)
        if AstArena.nodeKind(ast, lhs) == AstKind.unary() && AstArena.nodeAux(ast, lhs) == 54 {
            LlvmAstAssign.lowerDerefAssign(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool)
            return
        }
        if AstArena.nodeKind(ast, lhs) == AstKind.index() {
            LlvmAstAssign.lowerIndexAssign(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool)
            return
        }
        if AstArena.nodeKind(ast, lhs) == AstKind.member() {
            LlvmAstAssign.lowerMemberAssign(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool)
            return
        }
        let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, lhs), lvars, bst)
        if LlvmAstAssign.isPointerReceiver(src, tokens, ast, lhs: lhs, si: si) {
            LlvmAstAssign.assignThroughReceiver(si: si, ak: ak, v: v, &ir, &bst)
            return
        }
        let pointerV = LlvmVal(reg: si.reg, ty: LlvmTy.pointerType())
        if ak == 47 {
            LlvmBuilder.store(&ir, &bst, v, into: pointerV, ty: si.ty)
            return
        }
        if ak == 79 && LlvmStrOps2.tryEmitBuilderPlusEq(src, tokens, ast, syms, lvars, lhs: lhs, rhsNode: AstArena.nodeB(ast, node), si: si, v: v, &ir, &bst, &cpool) {
            return
        }
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmBuilder.load(&ir, &bst, pointerV, si.ty), v), into: pointerV, ty: si.ty)
    }

    private static fun resolveDirectOwner(_ ast: Span<u32>, typeN: u32, initializeN: u32) -> u32 {
        if typeN != 0 {
            let taux: u32 = AstArena.nodeAux(ast, typeN)
            if (taux & 1024) != 0 { return LlvmCollections.synthArrayOwner() }
            if (taux & 2048) != 0 { return LlvmCollections.synthDictOwner() }
            return AstArena.nodeToken(ast, typeN)
        }
        if AstArena.nodeKind(ast, initializeN) == AstKind.structLiteral() {
            return (AstArena.nodeAux(ast, initializeN) & 0x8000) != 0 ? LlvmCollections.synthDictOwner() : LlvmCollections.synthArrayOwner()
        }
        0xFFFF_FFFF
    }

    private static fun resolveIdentOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cur: u32) -> u32 {
        let iaux: u32 = AstArena.nodeAux(ast, cur)
        if iaux == 2 || iaux == 3 { return iaux == 2 ? LlvmCollections.synthArrayOwner() : LlvmCollections.synthDictOwner() }
        let tok: u32 = AstArena.nodeToken(ast, cur)
        if (tok as usize) < tokens.count {
            let off: usize = tokenOffset(tokens[tok as usize])
            if off < src.count && src[off] >= 65 && src[off] <= 90 { return tok }
        }
        0xFFFF_FFFF
    }

    pub static fun resolveInitOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeN: u32, initializeN: u32) -> u32 {
        let direct: u32 = LlvmAstAssign.resolveDirectOwner(ast, typeN: typeN, initializeN: initializeN)
        if direct != 0xFFFF_FFFF { return direct }
        var cur: u32 = initializeN
        for _step in 0..16 {
            let k: u32 = AstArena.nodeKind(ast, cur)
            if k == AstKind.ident() { return LlvmAstAssign.resolveIdentOwner(src, tokens, ast, cur: cur) }
            if k != AstKind.call() && k != AstKind.member() { return 0xFFFF_FFFF }
            cur = AstArena.nodeA(ast, cur)
            if cur == 0 { return 0xFFFF_FFFF }
        }
        0xFFFF_FFFF
    }

    pub static fun resolveLocalOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeN: u32, initializeN: u32, ty: LlvmTy, otokPre: u32) -> u32 {
        if ty.id == 13 {
            return otokPre != 0xFFFF_FFFF ? otokPre : LlvmAstAssign.resolveInitOwner(src, tokens, ast, typeN: typeN, initializeN: initializeN)
        }
        if ty.id == 4 {
            return typeN != 0 ? AstArena.nodeToken(ast, typeN) : LlvmAstAssign.resolveInitOwner(src, tokens, ast, typeN: 0, initializeN: initializeN)
        }
        0xFFFF_FFFF
    }

    pub static fun applyAtomicLocalWidth(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, otok: u32, typeN: u32, initializeN: u32,
        lvars: inout Span<u64>, bst: inout Span<u32>
    ) {
        if otok == 0xFFFF_FFFF || (otok as usize) >= tokens.count || !AstArena.tokenIsWord(src, tokens[otok as usize], 0x63696D6F7441, len: 6) {
            return
        }
        let aw: u32 = LlvmObjOps.atomicWidthCode(src, tokens, ast, typeNode: typeN, initNode: initializeN)
        if aw == 1 {
            LlvmObjOps.markLastLvarAtomic32(&lvars, bst)
        }
        else if aw == 2 && bst.count >= 32 {
            bst[31] = bst[31] +% 1
        }
    }

    pub static fun lowerLetPlain(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        declarationType: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let typeN: u32 = AstArena.nodeA(ast, node)
        let initializeN: u32 = AstArena.nodeB(ast, node)
        let otokPre: u32 = (declarationType.id == 13 || (declarationType.id == 4 && typeN != 0))
        ? LlvmAstAssign.resolveInitOwner(src, tokens, ast, typeN: typeN, initializeN: initializeN)
        : 0xFFFF_FFFF
        let _clrAlloc: u32 = LlvmRaii.takeSpanAlloc(&bst)
        LlvmRaii.disarmExpr(src, tokens, ast, exprNode: initializeN, &ir, &bst)
        let v: LlvmVal = LlvmExprInit.lowerTypedInitWithOwner(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: declarationType, ownerToken: otokPre, &ir, &bst, &cpool)
        let spanTag: u32 = LlvmRaii.takeSpanAlloc(&bst)
        let ty = LlvmTy.fromIdentifier(typeN != 0 ? declarationType.id : v.ty.id)
        let isFnTy: bool = typeN != 0 && (AstArena.nodeAux(ast, typeN) & 16) != 0
        let otok: u32 = isFnTy
        ? LlvmObjOps.fnPtrReturnMeta(src, tokens, ast, syms, typeN: typeN, bst)
        : LlvmProto.resolveOwnerOrSelf(src, tokens, bst, tok: LlvmAstAssign.resolveLocalOwner(src, tokens, ast, typeN: typeN, initializeN: initializeN, ty: ty, otokPre: otokPre))
        let nt: u32 = AstArena.nodeToken(ast, node)
        var rInfo = Span<u32>(stack: 7)
        rInfo[0] = nt
        rInfo[2] = ty.id
        rInfo[4] = otok
        rInfo[5] = initializeN
        rInfo[6] = spanTag
        let cv: LlvmVal = typeN != 0
        ? LlvmStrOps2.emitCast(val: v, target: ty, &ir, &bst, &cpool)
        : LlvmBuilder.coerce(&ir, &bst, v, to: ty)
        if AstArena.nodeKind(ast, node) == AstKind.letStatement() {
            LlvmObjOps.lvarBindSSAOwner(src, tokens, nt, cv, ownerToken: otok, &lvars, &bst)
            LlvmAstAssign.applyAtomicLocalWidth(src, tokens, ast, otok: otok, typeN: typeN, initializeN: initializeN, &lvars, &bst)
            rInfo[1] = cv.reg
            rInfo[3] = 0
            LlvmRaii.registerBinding(src, tokens, ast, extra, syms, lvars, rInfo, &ir, &bst)
            return
        }
        let slot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, ty)
        LlvmObjOps.lvarBindOwner(src, tokens, nt, slot, ty, ownerToken: otok, &lvars, &bst)
        LlvmAstAssign.applyAtomicLocalWidth(src, tokens, ast, otok: otok, typeN: typeN, initializeN: initializeN, &lvars, &bst)
        LlvmBuilder.store(&ir, &bst, cv, into: slot, ty: ty)
        rInfo[1] = slot.reg
        rInfo[3] = 1
        LlvmRaii.registerBinding(src, tokens, ast, extra, syms, lvars, rInfo, &ir, &bst)
    }

    pub static fun bindCatchError(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, dcNode: u32, _ saved: Span<u32>,
        lvars: inout Span<u64>, ir: inout Span<u64>, bst: inout Span<u32>
    ) {
        LlvmObjOps.clearError(&ir, &bst)
        let isObjErr: bool = bst.count >= 184 && bst[181] != 0
        let errOwner: u32 = bst.count >= 184 ? bst[182] : 0xFFFF_FFFF
        if bst.count >= 184 && saved.count >= 4 {
            bst[181] = saved[2]
            bst[182] = saved[3]
        }
        let etok: u32 = AstArena.nodeToken(ast, dcNode)
        let eIdx = (etok -% 1) as usize
        if etok != 0 && !(eIdx < tokens.count && AstArena.tokenIsWord(src, tokens[eIdx], 0x5F, len: 1)) {
            LlvmAstHelpers.checkReservedTarget(src, tokens, tok: etok -% 1, &bst)
            if isObjErr {
                LlvmObjOps.lvarBindSSAOwner(src, tokens, etok -% 1, LlvmObjOps.loadErrorObj(&ir, &bst), ownerToken: errOwner, &lvars, &bst)
            } else {
                LlvmExprLower.lvarBindSSA(src, tokens, etok -% 1, LlvmObjOps.loadError(&ir, &bst), &lvars, &bst)
            }
        }
    }

    pub static fun beginDoCatch(lCatch: u32, bst: inout Span<u32>, savedOut: inout Span<u32>) {
        savedOut[0] = bst.count >= 31 ? bst[30] : 0
        savedOut[1] = bst.count >= 64 ? bst[57] : 0
        if savedOut.count >= 4 && bst.count >= 184 {
            savedOut[2] = bst[181]
            savedOut[3] = bst[182]
            bst[181] = 0
            bst[182] = 0xFFFF_FFFF
        }
        if bst.count >= 31 {
            bst[30] = lCatch +% 1
        }
        if bst.count >= 64 {
            bst[57] = bst[32]
        }
    }

    pub static fun endDoCatchTry(_ saved: Span<u32>, lDone: u32, ir: inout Span<u64>, bst: inout Span<u32>) {
        LlvmBuilder.br(&ir, &bst, to: lDone)
        if bst.count >= 31 {
            bst[30] = saved[0]
        }
        if bst.count >= 64 {
            bst[57] = saved[1]
        }
    }

    pub static fun evalThrowVal(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let prevExp: u32 = bst.count >= 22 ? bst[21] : 0xFFFF_FFFF
        if bst.count >= 82 && bst[80] != 0xFFFF_FFFF {
            bst[21] = bst[80]
        }
        let ev: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool)
        if bst.count >= 22 {
            bst[21] = prevExp
        }
        ev
    }

    pub static fun finishThrow(ev: LlvmVal, catchTag: u32, ir: inout Span<u64>, bst: inout Span<u32>) {
        if catchTag != 0 {
            if ev.ty.id == 13 && bst.count >= 184 {
                bst[181] = 1
                if bst[80] != 0xFFFF_FFFF && bst[182] == 0xFFFF_FFFF { bst[182] = bst[80] }
            }
            LlvmObjOps.storeError(&ir, &bst, ev)
            LlvmBuilder.br(&ir, &bst, to: catchTag -% 1)
            return
        }
        LlvmObjOps.emitThrow(&ir, &bst, ev, returnType: LlvmTy.fromIdentifier(bst[24]))
    }

    pub static fun beginRequireBranch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, exprN: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> u32 {
        let argc = AstArena.nodeAux(ast, exprN) as usize
        let argOff = AstArena.nodeB(ast, exprN) as usize
        if argc == 0 || argOff >= extra.count {
            return 0xFFFF_FFFF
        }
        bst[76] = 1
        let condRaw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, extra[argOff]), &ir, &bst, &cpool)
        let condVal: LlvmVal = LlvmBuilder.coerce(&ir, &bst, condRaw, to: LlvmTy.i1())
        let lOk: u32 = LlvmBuilder.nextLabel(&bst)
        let lFail: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, condVal, thenL: lOk, elseL: lFail)
        LlvmBuilder.label(&ir, &bst, lFail)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 1), into: LlvmVal(reg: bst[75], ty: LlvmTy.pointerType()), ty: LlvmTy.i1())
        lOk
    }

    pub static fun bindLetSlotResult(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32,
        slot: LlvmVal, ty: LlvmTy, lvars: inout Span<u64>, bst: inout Span<u32>
    ) {
        let otok: u32 = ty.id == 13 && AstArena.nodeA(ast, node) != 0 ? AstArena.nodeToken(ast, AstArena.nodeA(ast, node)) : 0xFFFF_FFFF
        LlvmObjOps.lvarBindOwner(src, tokens, AstArena.nodeToken(ast, node), slot, ty, ownerToken: otok, &lvars, &bst)
    }

    pub static fun evalIfCondAndLabels(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>,
        outPair: inout Span<u32>, outLabels: inout Span<u32>
    ) {
        let cond: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), to: LlvmTy.i1())
        let pair = AstArena.nodeB(ast, node) as usize
        let tb: u32 = pair < extra.count ? extra[pair] : 0
        let eb: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let lt: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        let lend: u32 = eb != 0 ? LlvmBuilder.nextLabel(&bst) : le
        LlvmBuilder.conditionBranch(&ir, &bst, cond, thenL: lt, elseL: le)
        LlvmBuilder.label(&ir, &bst, lt)
        outPair[0] = tb
        outPair[1] = eb
        outLabels[0] = le
        outLabels[1] = lend
    }

    pub static fun drainTryDeferLabels(bst: inout Span<u32>, labels: inout Span<u32>, outMeta: inout Span<u32>, ir: inout Span<u64>) -> usize {
        if bst.count < 80 || bst[58] == 0 {
            return 0
        }
        let cnt = bst[58] as usize
        let lim: usize = cnt <= 16 ? cnt : 16
        for i in 0..lim { labels[i] = bst[59 +% i] }
        bst[58] = 0
        let wasTerm: u32 = bst[3]
        let lCont: u32 = wasTerm == 0 ? LlvmBuilder.nextLabel(&bst) : 0
        if wasTerm == 0 { LlvmBuilder.br(&ir, &bst, to: lCont) }
        outMeta[0] = wasTerm
        outMeta[1] = lCont
        outMeta[2] = bst[30]
        outMeta[3] = bst[30] != 0 ? bst[57] : 0
        lim
    }

    pub static fun resolveTargetSwitchOrRuntime(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, swNode: u32, bst: inout Span<u32>, outChosen: inout Span<u32>) -> bool {
        let tfk: u32 = TargetFactsEval.targetMemberKind(src, tokens, ast, node: AstArena.nodeA(ast, swNode))
        if tfk == 0 { return false }
        let chosen: u32 = TargetFactsEval.resolveTargetSwitch(src, tokens, ast, extra, fk: tfk, armOffset: AstArena.nodeB(ast, swNode) as usize, armN: AstArena.nodeAux(ast, swNode) as usize, targetCode: bst.count >= 80 ? bst[79] : 0)
        if chosen == 0 && bst.count >= 32 { bst[31] = bst[31] +% 1 }
        outChosen[0] = chosen
        true
    }

    pub static fun beginForCond(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, outLabels: inout Span<u32>) {
        let lc: u32 = LlvmBuilder.nextLabel(&bst)
        let lb: u32 = LlvmBuilder.nextLabel(&bst)
        let le: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lc)
        LlvmBuilder.label(&ir, &bst, lc)
        let cond: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, node), &ir, &bst, &cpool), to: LlvmTy.i1())
        LlvmBuilder.conditionBranch(&ir, &bst, cond, thenL: lb, elseL: le)
        LlvmBuilder.pushLoop(&bst, contL: lc, endL: le)
        LlvmBuilder.label(&ir, &bst, lb)
        outLabels[0] = lc
        outLabels[1] = le
    }

    pub static fun endForCond(_ labels: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) {
        LlvmBuilder.popLoop(&bst)
        LlvmBuilder.br(&ir, &bst, to: labels[0])
        LlvmBuilder.label(&ir, &bst, labels[1])
    }
    pub static fun evalSwitchScrut(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, swNode: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>, outMeta: inout Span<u32>) -> LlvmVal {
        let scrutN: u32 = AstArena.nodeA(ast, swNode)
        outMeta[0] = AstArena.nodeB(ast, swNode)
        outMeta[1] = AstArena.nodeAux(ast, swNode)
        outMeta[2] = LlvmAstHelpers.resolveScrutOwner(src, tokens, ast, extra, syms, lvars, scrutN: scrutN, bst)
        outMeta[3] = LlvmBuilder.nextLabel(&bst)
        LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, scrutN, &ir, &bst, &cpool)
    }

    pub static fun finishTryDeferStub(catchTag: u32, ir: inout Span<u64>, bst: inout Span<u32>) {
        if catchTag != 0 { LlvmBuilder.br(&ir, &bst, to: catchTag -% 1) } else { LlvmBuilder.returnDefault(&ir, &bst, expected: LlvmTy.fromIdentifier(bst[24])) }
    }
}
