/// Strongly-Typed AST -> `LlvmBuilder` Statement & Assignment Lowering (`bst[24]=ret_ty_id`, `bst[25]=sym_cnt`).
proven mod compiler.emit.llvm_ast_assign

use compiler.ast.arena
use compiler.emit.c11_buf
use compiler.emit.llvm_ast_helpers
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_computed
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_init
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_lower_expr
use compiler.emit.llvm_obj
use compiler.emit.llvm_obj_render
use compiler.emit.llvm_proto
use compiler.emit.llvm_raii
use compiler.emit.llvm_str_ops2
use compiler.emit.llvm_text_opt
use compiler.parser.cursor
use compiler.sema.symbols
use compiler.verify.target_facts

/// Strongly-typed statement & module lowering engine (zero text generation during lowering).
pub struct LlvmAstAssign {
    private static fun coerceFieldAssignVal(v: LlvmVal, dstTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        (dstTy.id != 13 || v.ty.id == 13) ? LlvmBuilder.coerce(&ir, &bst, v, to: dstTy) : v
    }

    pub static fun lowerFieldAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) {
        let btok: u32 = AstArena.nodeToken(ast, AstArena.nodeA(ast, lhs))
        let mtok: u32 = AstArena.nodeToken(ast, lhs)
        let ptrV = LlvmVal(reg: LlvmExprLower.lvarFind(src, tokens, btok, lvars, bst).reg & 0xFFFF, ty: LlvmTy.pointerType)
        let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: LlvmObjOps.lvarOwner(src, tokens, btok, lvars, bst), nameToken: mtok))
        let fidx: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolParameterCount(syms, fs) : 0
        let fwid: u32 = fs != 0xFFFF_FFFF ? SemaTable.symbolFieldWordWidth(syms, fs) : 1
        let fty = LlvmTy.fromIdentifier(fs != 0xFFFF_FFFF ? LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs)).id : 5)
        if fidx < 64 && LlvmObjOps.isSingleWordScalar(fty.id) && LlvmObjOps.isSingleWordScalar(v.ty.id) {
            let cv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, v, to: fty)
            let nv: LlvmVal = ak == 47
                ? cv
                : LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectPtrGetField(&ir, &bst, ptrV: ptrV, fieldIndex: fidx, fieldType: fty), cv), to: fty)
            LlvmObjOps.objectPtrSetField(&ir, &bst, ptrV: ptrV, fieldIndex: fidx, nv)
            return
        }
        let curObj: LlvmVal = LlvmBuilder.load(&ir, &bst, ptrV, LlvmTy.userObject)
        let dstTy: LlvmTy = (fwid > 1 && !LlvmTy.isSpan(fty)) ? LlvmTy.userObject : fty
        let rhsV: LlvmVal = LlvmAstAssign.coerceFieldAssignVal(v: v, dstTy: dstTy, &ir, &bst)
        let nv: LlvmVal = ak == 47
            ? rhsV
            : LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectGetRange(&ir, &bst, curObj, fieldIndex: fidx, width: fwid, fieldType: fty), rhsV), to: dstTy)
        LlvmBuilder.store(&ir, &bst, LlvmObjOps.objectSetRange(&ir, &bst, curObj, fieldIndex: fidx, width: fwid, nv), into: ptrV, ty: LlvmTy.userObject)
    }

    private static fun resolveIndexedElemOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, idxNode: u32
    ) -> u64 {
        let baseExpr: u32 = AstArena.nodeA(ast, idxNode)
        if AstArena.nodeKind(ast, baseExpr) == AstKind.member {
            var fInfo = Span<u32>(stack: 4)
            if LlvmExprP3.resolveNestedFieldChain(src, tokens, ast, syms, lvars, recvN: baseExpr, bst, &fInfo) {
                let fs: u32 = fInfo[3]
                let oh: u64 = SemaTable.symbolReturnOwnerHash(syms, fs)
                if oh != 0 { return oh }
                if SemaTable.symbolFileIdentifier(syms, fs) == bst[78] {
                    let fNode: u32 = SemaTable.symbolNode(syms, fs)
                    let ftn: u32 = fNode != 0 ? AstArena.nodeA(ast, fNode) : 0
                    let inner: u32 = ftn != 0 ? AstArena.nodeA(ast, ftn) : 0
                    if inner != 0 { return SemaTable.ownerPrefixHash(src, tokens, ownerToken: AstArena.nodeToken(ast, inner)) }
                }
            }
        }
        LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: idxNode, depth: 0)
    }

    private static fun resolveChainFromPrefix(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, symCount: u32,
        startPref: u64, _ chain: Span<u32>, depth: usize, outInfo: inout Span<u32>
    ) -> bool {
        if startPref == 0 || depth == 0 { return false }
        var prefH: u64 = startPref
        var totalOff: u32 = 0
        var lastWid: u32 = 1
        var step: usize = depth
        while step > 0 limit 32 {
            step -%= 1
            let fs: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHashFromPrefix(prefH, src, tokens, nameToken: chain[step]))
            if fs == 0xFFFF_FFFF { return false }
            totalOff +%= SemaTable.symbolParameterCount(syms, fs)
            lastWid = SemaTable.symbolFieldWordWidth(syms, fs)
            outInfo[2] = fs
            if step > 0 {
                prefH = SemaTable.symbolReturnOwnerHash(syms, fs)
                if prefH == 0 { return false }
            }
        }
        outInfo[0] = totalOff
        outInfo[1] = lastWid
        true
    }

    /// Lowers `spans[i].field = v`, `spans[i].inner.x += v`, and `s.items[i].field = v` on `Span<Struct>` places (`t691`).
    private static fun tryLowerIndexedMemberAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> bool {
        var chain = Span<u32>(stack: 32)
        var depth: usize = 0
        var cur: u32 = lhs
        while AstArena.nodeKind(ast, cur) == AstKind.member && depth < 32 limit 32 {
            chain[depth] = AstArena.nodeToken(ast, cur)
            depth +%= 1
            cur = AstArena.nodeA(ast, cur)
        }
        if depth == 0 || AstArena.nodeKind(ast, cur) != AstKind.index { return false }
        let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeA(ast, cur), &ir, &bst, &cpool)
        if sp.ty.id != 27 { return false }
        let elemPref: u64 = LlvmAstAssign.resolveIndexedElemOwner(src, tokens, ast, extra, syms, lvars, bst, idxNode: cur)
        var info = Span<u32>(stack: 3)
        if !LlvmAstAssign.resolveChainFromPrefix(src, tokens, syms, symCount: bst[25], startPref: elemPref, chain, depth: depth, &info) {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonPlaceInout(), tok: AstArena.nodeToken(ast, lhs))
            return true
        }
        let ix: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeB(ast, cur), &ir, &bst, &cpool)
        let curObj: LlvmVal = LlvmBuilder.loadSpan(&ir, &bst, sp, ix)
        let fty = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, info[2]))
        let dstTy: LlvmTy = (info[1] > 1 && !LlvmTy.isSpan(fty)) ? LlvmTy.userObject : fty
        let rhsV: LlvmVal = LlvmAstAssign.coerceFieldAssignVal(v: v, dstTy: dstTy, &ir, &bst)
        let nv: LlvmVal = ak == 47
            ? rhsV
            : LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmObjOps.objectGetRange(&ir, &bst, curObj, fieldIndex: info[0], width: info[1], fieldType: fty), rhsV), to: dstTy)
        let updated: LlvmVal = LlvmObjOps.objectSetRange(&ir, &bst, curObj, fieldIndex: info[0], width: info[1], nv)
        LlvmBuilder.storeSpan(&ir, &bst, sp, ix, updated)
        true
    }

    /// Lowers `x.f = v` (direct field or computed property), `x.a.f = v`, and `a[i].f = v` / `s.a[i].f = v`.
    pub static fun lowerMemberAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
        lhs: u32, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        if AstArena.nodeKind(ast, AstArena.nodeA(ast, lhs)) != AstKind.ident {
            if LlvmAstAssign.tryLowerIndexedMemberAssign(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool) {
                return
            }
            if !LlvmExprInit.lowerComputedSetOnPath(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool) {
                LlvmExprP3.lowerNestedFieldAssign(src, tokens, ast, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst)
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
        if setSym == 0xFFFF_FFFF || !isPlace || AstArena.nodeKind(ast, AstArena.nodeA(ast, lhs)) != AstKind.ident {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.readOnlyPropertyAssign(), tok: mtok)
            return true
        }
        let ptr = LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType)
        let nv: LlvmVal = ak == 47 ? v : LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmComputedOps.emitGetter(&ir, &bst, &cpool, syms, sym: getSym, key: getKey, recv: ptr), v)
        LlvmComputedOps.emitSetter(&ir, &bst, &cpool, syms, setSym: setSym, setKey: setKey, ptr: ptr, v: nv)
        true
    }

    /// `self` bound to an exclusive (`mutating` / `mut self`) receiver is an SSA pointer to the caller's value.
    pub static fun isPointerReceiver(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, si: LlvmVal) -> bool {
        let tok: u32 = AstArena.nodeToken(ast, lhs)
        si.ty.id == 6 && si.reg >= 0x10000 && AstArena.nodeKind(ast, lhs) == AstKind.ident
            && (tok as usize) < tokens.count && AstArena.tokenIsWord(src, tokens[tok as usize], 0x666C6573, len: 4)
    }

    /// Lowers `self = v` / `self op= v` through a pointer receiver, storing the value's own type (enum tag or object).
    pub static fun assignThroughReceiver(si: LlvmVal, ak: u32, v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) {
        let ptr = LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType)
        if ak == 47 {
            LlvmBuilder.store(&ir, &bst, v, into: ptr, ty: v.ty)
            return
        }
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), LlvmBuilder.load(&ir, &bst, ptr, v.ty), v), into: ptr, ty: v.ty)
    }

    private static fun emitCollectionSubscriptAssign(
        _ syms: Span<u64>, ownerPref: u64, ptrReg: u32, ix: LlvmVal, ak: u32, v: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        var valToStore: LlvmVal = v
        if ak != 47 {
            let curV: LlvmVal = LlvmCollections.emitSubscriptGet(syms, ownerPref: ownerPref, base: LlvmVal(reg: ptrReg, ty: LlvmTy.pointerType), idx: ix, &ir, &bst, &cpool)
            valToStore = LlvmBuilder.binop(&ir, &bst, LlvmObjOps.compoundOpcode(ak), curV, v)
        }
        LlvmCollections.emitSubscriptSet(syms, ownerPref: ownerPref, basePtrReg: ptrReg, idx: ix, val: valToStore, &ir, &bst, &cpool)
    }

    private static fun lowerIndexAssign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, lhs: u32, ak: u32, v: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let baseN: u32 = AstArena.nodeA(ast, lhs)
        let ix: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, AstArena.nodeB(ast, lhs), &ir, &bst, &cpool)
        if AstArena.nodeKind(ast, baseN) == AstKind.ident {
            let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, baseN), lvars, bst)
            if si.ty.id == 13 {
                let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: baseN, depth: 0)
                LlvmAstAssign.emitCollectionSubscriptAssign(syms, ownerPref: pref, ptrReg: si.reg & 0xFFFF, ix: ix, ak: ak, v: v, &ir, &bst, &cpool)
                return
            }
        }
        let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, baseN, &ir, &bst, &cpool)
        if sp.ty.id == 13 && AstArena.nodeKind(ast, baseN) == AstKind.member {
            let tmpSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.userObject)
            LlvmBuilder.store(&ir, &bst, sp, into: tmpSlot, ty: LlvmTy.userObject)
            let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: baseN, depth: 0)
            LlvmAstAssign.emitCollectionSubscriptAssign(syms, ownerPref: pref, ptrReg: tmpSlot.reg, ix: ix, ak: ak, v: v, &ir, &bst, &cpool)
            let updated: LlvmVal = LlvmBuilder.load(&ir, &bst, tmpSlot, LlvmTy.userObject)
            LlvmAstAssign.lowerMemberAssign(src, tokens, ast, extra, syms, lvars, lhs: baseN, ak: 47, v: updated, &ir, &bst, &cpool)
            return
        }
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
        var v: LlvmVal = LlvmVal(reg: 0, ty: LlvmTy.voidType)
        var lhsTy: LlvmTy = LlvmTy.voidType
        if ak == 47 && AstArena.nodeKind(ast, lhs) == AstKind.ident {
            let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, lhs), lvars, bst)
            if !LlvmAstAssign.isPointerReceiver(src, tokens, ast, lhs: lhs, si: si) {
                lhsTy = si.ty
                if LlvmTy.isSpan(si.ty) || si.ty.id == 13 {
                    v = LlvmExprInit.lowerTypedInitialize(src, tokens, ast, extra, syms, lvars, initializeN: rhsN, ty: si.ty, &ir, &bst, &cpool)
                }
            }
        }
        if v.ty.id == 0 {
            v = LlvmExprLower.lower(src, tokens, ast, extra, syms, symbolCount: bst[25], lvars, rhsN, &ir, &bst, &cpool)
        }
        if lhsTy.id != 0 && LlvmTy.isAnyPtr(lhsTy) != LlvmTy.isAnyPtr(v.ty) {
            v = LlvmStrOps2.emitCast(val: v, target: lhsTy, &ir, &bst, &cpool)
        }
        if bst.count >= 22 {
            bst[21] = prevAo
        }
        v
    }

    private static fun isSelfIdentAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, lhs: u32, rhsN: u32) -> bool {
        AstArena.nodeKind(ast, lhs) == AstKind.ident
            && AstArena.nodeKind(ast, rhsN) == AstKind.ident
            && AstArena.tokenHash(src, tokens[AstArena.nodeToken(ast, lhs) as usize]) == AstArena.tokenHash(src, tokens[AstArena.nodeToken(ast, rhsN) as usize])
    }

    pub static fun lowerAssign(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) {
        let lhs: u32 = AstArena.nodeA(ast, node)
        let rhsN: u32 = AstArena.nodeB(ast, node)
        let ak: u32 = AstArena.nodeAux(ast, node)
        let v: LlvmVal = LlvmAstAssign.lowerAssignRhs(src, tokens, ast, extra, syms, lvars, lhs: lhs, rhsN: rhsN, ak: ak, &ir, &bst, &cpool)
        if ak == 47 {
            if LlvmAstAssign.isSelfIdentAssign(src, tokens, ast, lhs: lhs, rhsN: rhsN) { return }
            LlvmRaii.disarmExpr(src, tokens, ast, exprNode: rhsN, &ir, &bst)
        }
        if AstArena.nodeKind(ast, lhs) == AstKind.unary && AstArena.nodeAux(ast, lhs) == 54 {
            LlvmAstAssign.lowerDerefAssign(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool)
            return
        }
        if AstArena.nodeKind(ast, lhs) == AstKind.index {
            LlvmAstAssign.lowerIndexAssign(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool)
            return
        }
        if AstArena.nodeKind(ast, lhs) == AstKind.member {
            LlvmAstAssign.lowerMemberAssign(src, tokens, ast, extra, syms, lvars, lhs: lhs, ak: ak, v: v, &ir, &bst, &cpool)
            return
        }
        let si: LlvmVal = LlvmExprLower.lvarFind(src, tokens, AstArena.nodeToken(ast, lhs), lvars, bst)
        if LlvmAstAssign.isPointerReceiver(src, tokens, ast, lhs: lhs, si: si) {
            LlvmAstAssign.assignThroughReceiver(si: si, ak: ak, v: v, &ir, &bst)
            return
        }
        let pointerV = LlvmVal(reg: si.reg, ty: LlvmTy.pointerType)
        if ak == 47 {
            LlvmRaii.cleanupBeforeReassign(src, tokens, nameToken: AstArena.nodeToken(ast, lhs), newVal: v, &ir, &bst, &cpool)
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
            if (taux & 1024) != 0 {
                return LlvmCollections.synthArrayOwner()
            }
            if (taux & 2048) != 0 {
                return LlvmCollections.synthDictOwner()
            }
            return AstArena.nodeToken(ast, typeN)
        }
        if AstArena.nodeKind(ast, initializeN) == AstKind.structLiteral {
            return (AstArena.nodeAux(ast, initializeN) & 0x8000) != 0 ? LlvmCollections.synthDictOwner() : LlvmCollections.synthArrayOwner()
        }
        0xFFFF_FFFF
    }

    private static fun resolveIdentOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, cur: u32) -> u32 {
        let iaux: u32 = AstArena.nodeAux(ast, cur)
        if iaux == 2 || iaux == 3 {
            return iaux == 2 ? LlvmCollections.synthArrayOwner() : LlvmCollections.synthDictOwner()
        }
        let tok: u32 = AstArena.nodeToken(ast, cur)
        if (tok as usize) < tokens.count {
            let off: usize = tokenOffset(tokens[tok as usize])
            if off < src.count && src[off] >= 65 && src[off] <= 90 {
                return tok
            }
        }
        0xFFFF_FFFF
    }

    pub static fun resolveInitOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeN: u32, initializeN: u32) -> u32 {
        let direct: u32 = LlvmAstAssign.resolveDirectOwner(ast, typeN: typeN, initializeN: initializeN)
        if direct != 0xFFFF_FFFF {
            return direct
        }
        var cur: u32 = initializeN
        for _step in 0..32 {
            let k: u32 = AstArena.nodeKind(ast, cur)
            if k == AstKind.ident {
                return LlvmAstAssign.resolveIdentOwner(src, tokens, ast, cur: cur)
            }
            if k != AstKind.call && k != AstKind.member {
                return 0xFFFF_FFFF
            }
            cur = AstArena.nodeA(ast, cur)
            if cur == 0 {
                return 0xFFFF_FFFF
            }
        }
        0xFFFF_FFFF
    }

    private static fun resolveFnCallRetOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, initializeN: u32) -> u32 {
        if initializeN == 0 || AstArena.nodeKind(ast, initializeN) != AstKind.call {
            return 0xFFFF_FFFF
        }
        let callee: u32 = AstArena.nodeA(ast, initializeN)
        let ck: u32 = AstArena.nodeKind(ast, callee)
        if ck == AstKind.ident {
            let fs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], SemaTable.qualHash(src, tokens, ownerToken: 0xFFFF_FFFF, nameToken: AstArena.nodeToken(ast, callee)))
            return (fs != 0xFFFF_FFFF && SemaTable.symbolFileIdentifier(syms, fs) == bst[78]) ? SemaTable.symbolConstReturnOwnerToken(syms, fs) : 0xFFFF_FFFF
        }
        if ck == AstKind.member && AstArena.nodeAux(ast, initializeN) == 0 {
            let fo: u32 = LlvmExprP2.resolveFieldRecvOwner(src, tokens, ast, syms, lvars, bst, recvN: callee)
            if fo != 0xFFFF_FFFF {
                return fo
            }
        }
        0xFFFF_FFFF
    }

    pub static fun resolveLocalOwner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, typeN: u32, initializeN: u32, ty: LlvmTy, otokPre: u32) -> u32 {
        if ty.id == 13 || LlvmComputedOps.isNominalIrTy(ty.id) {
            return otokPre != 0xFFFF_FFFF ? otokPre : LlvmAstAssign.resolveInitOwner(src, tokens, ast, typeN: typeN, initializeN: initializeN)
        }
        if ty.id == 27 {
            if typeN != 0 && AstArena.nodeA(ast, typeN) != 0 {
                return AstArena.nodeToken(ast, AstArena.nodeA(ast, typeN))
            }
            if initializeN != 0 && AstArena.nodeKind(ast, initializeN) == AstKind.call {
                let et: u32 = AstArena.nodeToken(ast, initializeN)
                return et != 0 ? et : 0xFFFF_FFFF
            }
            return 0xFFFF_FFFF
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
        else if aw == 2 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.unsupportedRawOrAtomic(), tok: otok)
        }
    }

    private static fun refineInferredCallOwner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ bst: Span<u32>, tyId: u32, typeN: u32, initializeN: u32, rawOtok: u32
    ) -> u32 {
        if tyId != 13 || typeN != 0 || initializeN == 0 || AstArena.nodeKind(ast, initializeN) != AstKind.call { return rawOtok }
        let infPfx: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: initializeN, depth: 0)
        if infPfx == 0 || (rawOtok != 0xFFFF_FFFF && infPfx == SemaTable.ownerPrefixHash(src, tokens, ownerToken: rawOtok)) { return rawOtok }
        let ss: u32 = LlvmTextOpt.lookupStructSymByPrefix(syms, symCount: bst[25], pref: infPfx)
        ss != 0xFFFF_FFFF ? (0x7000_0000 | ss) : rawOtok
    }

    pub static fun lowerLetPlain(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, lvars: inout Span<u64>, _ node: u32,
        declarationType: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) {
        let typeN: u32 = AstArena.nodeA(ast, node)
        let initializeN: u32 = AstArena.nodeB(ast, node)
        let otokPre: u32 = (declarationType.id == 13 || LlvmComputedOps.isNominalIrTy(declarationType.id) || (declarationType.id == 4 && typeN != 0))
        ? LlvmAstAssign.resolveInitOwner(src, tokens, ast, typeN: typeN, initializeN: initializeN)
        : 0xFFFF_FFFF
        let _clrAlloc: u32 = LlvmRaii.takeSpanAlloc(&bst)
        LlvmRaii.disarmExpr(src, tokens, ast, exprNode: initializeN, &ir, &bst)
        let v: LlvmVal = LlvmExprInit.lowerTypedInitWithOwner(src, tokens, ast, extra, syms, lvars, initializeN: initializeN, ty: declarationType, ownerToken: otokPre, &ir, &bst, &cpool)
        let spanTag: u32 = LlvmRaii.takeSpanAlloc(&bst)
        let ty = LlvmTy.fromIdentifier(typeN != 0 ? declarationType.id : v.ty.id)
        let isFnTy: bool = typeN != 0 && (AstArena.nodeAux(ast, typeN) & 16) != 0
        let rawOtok: u32 = LlvmAstAssign.resolveLocalOwner(src, tokens, ast, typeN: typeN, initializeN: initializeN, ty: ty, otokPre: otokPre)
        let callRetO: u32 = (rawOtok == 0xFFFF_FFFF && ty.id == 13) ? LlvmAstAssign.resolveFnCallRetOwner(src, tokens, ast, syms, lvars, bst, initializeN: initializeN) : rawOtok
        let refinedO: u32 = LlvmAstAssign.refineInferredCallOwner(src, tokens, ast, extra, syms, lvars, bst, tyId: ty.id, typeN: typeN, initializeN: initializeN, rawOtok: callRetO)
        let otok: u32 = isFnTy
        ? LlvmObjOps.fnPtrReturnMeta(src, tokens, ast, syms, typeN: typeN, bst)
        : LlvmProto.resolveOwnerOrSelf(src, tokens, bst, tok: refinedO)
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
        if AstArena.nodeKind(ast, node) == AstKind.letStatement {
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
}
