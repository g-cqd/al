/// Typed `??` Nil-Coalescing & Text-to-`Span<u8>` Call-Argument Lowering (`proven mod`, `t896`).
///
/// Preserves exact LLVM types across `??` (`Str?`, `Span<T>?`, `String?`/`Struct?`, `bool?`, `f32?`, `f64?`, ints)
/// and converts `Str`, `String`, `Substring`, and `Str? ?? "..."` cleanly to `Span<u8>` when a callee expects `Span<u8>`.
proven mod compiler.emit.llvm_text_opt

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p4
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj

/// Typed `??` and text-to-`Span<u8>` lowering helpers.
pub struct LlvmTextOpt {
    private static fun packCoalesceRhs64(rhsRaw: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if LlvmTy.isAnyPtr(rhsRaw.ty) {
            let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast, LlvmTy.i64, dst: r, lhs: rhsRaw.reg, rhs: 0, aux: (6 << 8) | (rhsRaw.ty.id as u64))
            return LlvmVal(reg: r, ty: LlvmTy.i64)
        }
        if rhsRaw.ty.id == 19 { return LlvmBuilder.bitcast(&ir, &bst, rhsRaw, to: LlvmTy.i64) }
        rhsRaw.ty.id == 18
            ? LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.bitcast(&ir, &bst, rhsRaw, to: LlvmTy.i32), to: LlvmTy.i64)
            : LlvmBuilder.coerce(&ir, &bst, rhsRaw, to: LlvmTy.i64)
    }

    private static fun unpackCoalesceRes(merged: LlvmVal, targetTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if LlvmTy.isAnyPtr(targetTy) {
            let rp: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast, targetTy, dst: rp, lhs: merged.reg, rhs: 0, aux: (7 << 8) | (LlvmTy.i64.id as u64))
            return LlvmVal(reg: rp, ty: targetTy)
        }
        if targetTy.id == 19 { return LlvmBuilder.bitcast(&ir, &bst, merged, to: LlvmTy.f64) }
        if targetTy.id == 18 { return LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, merged, to: LlvmTy.i32), to: LlvmTy.f32) }
        targetTy.id == 1 ? LlvmBuilder.coerce(&ir, &bst, merged, to: LlvmTy.i1) : merged
    }

    /// Emits `??` `some` branch extracting words 1 and 2 into `(someRaw, meta[2] hi16)` and packing `lhs.reg` in `meta[0] hi16`.
    pub static fun beginNilCoalesceTyped(lhs: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, outMeta: inout Span<u32>) -> LlvmVal {
        let tag: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, lhs, fieldIndex: 0, fieldType: LlvmTy.i64)
        let isSome: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, tag, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
        let lSome: u32 = LlvmBuilder.nextLabel(&bst)
        let lNone: u32 = LlvmBuilder.nextLabel(&bst)
        let lEnd: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, isSome, thenL: lSome, elseL: lNone)
        LlvmBuilder.label(&ir, &bst, lSome)
        let someW1: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, lhs, fieldIndex: 1, fieldType: LlvmTy.i64)
        let someW2: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, lhs, fieldIndex: 2, fieldType: LlvmTy.i64)
        let predSome: u32 = bst.count >= 30 ? bst[29] : lSome
        outMeta[0] = (lNone & 0xFFFF) | ((lhs.reg & 0xFFFF) << 16)
        outMeta[1] = lEnd
        outMeta[2] = (predSome & 0xFFFF) | ((someW2.reg & 0xFFFF) << 16)
        LlvmBuilder.br(&ir, &bst, to: lEnd)
        LlvmBuilder.label(&ir, &bst, lNone)
        someW1
    }

    /// Finishes `??` `none` branch preserving exact LLVM types (`Str`, `Span<T>`, `Struct`/`String`, `bool`, `f32`, `f64`, integers).
    pub static fun endNilCoalesceTyped(someRaw: LlvmVal, rhsRaw: LlvmVal, _ meta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let predSome: u32 = meta[2] & 0xFFFF
        let predNone: u32 = bst.count >= 30 ? bst[29] : (meta[0] & 0xFFFF)
        if rhsRaw.ty.id == 13 {
            LlvmBuilder.br(&ir, &bst, to: meta[1])
            LlvmBuilder.label(&ir, &bst, meta[1])
            return LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.userObject, valueA: LlvmVal(reg: meta[0] >> 16, ty: LlvmTy.userObject), labelA: predSome, valueB: rhsRaw, labelB: predNone)
        }
        if LlvmTy.isSpan(rhsRaw.ty) {
            let rhsPtr64: LlvmVal = LlvmTextOpt.packCoalesceRhs64(rhsRaw: LlvmBuilder.spanPointer(&ir, &bst, rhsRaw), &ir, &bst)
            let rhsLen64: LlvmVal = LlvmBuilder.spanLength(&ir, &bst, rhsRaw)
            LlvmBuilder.br(&ir, &bst, to: meta[1])
            LlvmBuilder.label(&ir, &bst, meta[1])
            let p64: LlvmVal = LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.i64, valueA: someRaw, labelA: predSome, valueB: rhsPtr64, labelB: predNone)
            let l64: LlvmVal = LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.i64, valueA: LlvmVal(reg: meta[2] >> 16, ty: LlvmTy.i64), labelA: predSome, valueB: rhsLen64, labelB: predNone)
            return LlvmExprP4.emitMakeSpan(&ir, &bst, ptrVal: LlvmTextOpt.unpackCoalesceRes(merged: p64, targetTy: LlvmTy.pointerType, &ir, &bst), countVal: l64, spanTy: rhsRaw.ty)
        }
        let rhs64: LlvmVal = LlvmTextOpt.packCoalesceRhs64(rhsRaw: rhsRaw, &ir, &bst)
        LlvmBuilder.br(&ir, &bst, to: meta[1])
        LlvmBuilder.label(&ir, &bst, meta[1])
        let merged: LlvmVal = LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.i64, valueA: someRaw, labelA: predSome, valueB: rhs64, labelB: predNone)
        LlvmTextOpt.unpackCoalesceRes(merged: merged, targetTy: rhsRaw.ty, &ir, &bst)
    }

    /// Converts a NUL-terminated `Str` (`ptr`) to a `Span<u8>` via inline strlen loop (zero libc dependency).
    pub static fun emitCStrToSpan(ptrV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let pU8 = LlvmVal(reg: ptrV.reg, ty: LlvmTy(id: 30))
        let iSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.i64)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), into: iSlot, ty: LlvmTy.i64)
        let lLoop: u32 = LlvmBuilder.nextLabel(&bst)
        let lStep: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.br(&ir, &bst, to: lLoop)
        LlvmBuilder.label(&ir, &bst, lLoop)
        let iv: LlvmVal = LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64)
        let bv: LlvmVal = LlvmBuilder.loadSpan(&ir, &bst, pU8, iv)
        LlvmBuilder.conditionBranch(&ir, &bst, LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, bv, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i8, 0)), thenL: lStep, elseL: lDone)
        LlvmBuilder.label(&ir, &bst, lStep)
        LlvmBuilder.store(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.add, iv, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1)), into: iSlot, ty: LlvmTy.i64)
        LlvmBuilder.br(&ir, &bst, to: lLoop)
        LlvmBuilder.label(&ir, &bst, lDone)
        LlvmExprP4.emitMakeSpan(&ir, &bst, ptrVal: ptrV, countVal: LlvmBuilder.load(&ir, &bst, iSlot, LlvmTy.i64), spanTy: LlvmTy.spanU8)
    }

    /// Converts a `String` (`<= 16 B` inline SSO or heap) or `Substring` (`{ ptr, len }`) `%al_obj` to `Span<u8>`.
    pub static fun emitStringObjToSpan(objV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let w0: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 0, fieldType: LlvmTy.i64)
        let w1: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 1, fieldType: LlvmTy.i64)
        let w2: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, objV, fieldIndex: 2, fieldType: LlvmTy.i64)
        let isInl: LlvmVal = LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 63)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0))
        let inlLen: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, w2, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 56)), LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 127))
        let tmp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmTy.spanU64, count: 2)
        LlvmBuilder.storeSpanUnchecked(&ir, &bst, tmp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0), w0)
        LlvmBuilder.storeSpanUnchecked(&ir, &bst, tmp, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1), w1)
        let spSlot: LlvmVal = LlvmBuilder.alloca(&ir, &bst, LlvmTy.spanU8)
        let lInl: u32 = LlvmBuilder.nextLabel(&bst)
        let lHeap: u32 = LlvmBuilder.nextLabel(&bst)
        let lDone: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, isInl, thenL: lInl, elseL: lHeap)
        LlvmBuilder.label(&ir, &bst, lInl)
        LlvmBuilder.store(&ir, &bst, LlvmExprP4.emitMakeSpan(&ir, &bst, ptrVal: LlvmBuilder.spanPointer(&ir, &bst, tmp), countVal: inlLen, spanTy: LlvmTy.spanU8), into: spSlot, ty: LlvmTy.spanU8)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lHeap)
        let pReg: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, LlvmOp.fpCast, LlvmTy.pointerType, dst: pReg, lhs: w0.reg, rhs: 0, aux: (7 << 8) | (LlvmTy.i64.id as u64))
        LlvmBuilder.store(&ir, &bst, LlvmExprP4.emitMakeSpan(&ir, &bst, ptrVal: LlvmVal(reg: pReg, ty: LlvmTy.pointerType), countVal: w1, spanTy: LlvmTy.spanU8), into: spSlot, ty: LlvmTy.spanU8)
        LlvmBuilder.br(&ir, &bst, to: lDone)
        LlvmBuilder.label(&ir, &bst, lDone)
        LlvmBuilder.load(&ir, &bst, spSlot, LlvmTy.spanU8)
    }

    private static fun emitCoalesceTextToSpan(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>,
        argNode: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let lhsN: u32 = AstArena.nodeA(ast, argNode)
        let rhsN: u32 = AstArena.nodeB(ast, argNode)
        if AstArena.nodeKind(ast, lhsN) != AstKind.ident || AstArena.nodeKind(ast, rhsN) != AstKind.stringLiteral {
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, lhsN), lvars, bst)
        if si.ty.id != 13 { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let optV: LlvmVal = si.reg < 0x10000 ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType), LlvmTy.userObject) : LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.userObject)
        var meta = Span<u32>(stack: 3)
        let someRaw: LlvmVal = LlvmTextOpt.beginNilCoalesceTyped(lhs: optV, &ir, &bst, &meta)
        let sid: u32 = bst.count >= 27 ? bst[26] : 0
        if bst.count >= 27 { bst[26] = sid +% 1 }
        let rhsPtr: LlvmVal = LlvmBuilder.stringConst(&ir, &bst, stringToken: AstArena.nodeToken(ast, rhsN), stringIdentifier: sid)
        let ptrV: LlvmVal = LlvmTextOpt.endNilCoalesceTyped(someRaw: someRaw, rhsRaw: rhsPtr, meta, &ir, &bst)
        LlvmTextOpt.emitCStrToSpan(ptrV: ptrV, &ir, &bst)
    }

    private static fun wrapOptVal(v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let z: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
        let tagged: LlvmVal = LlvmObjOps.objectSet(&ir, &bst, z, fieldIndex: 0, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1))
        LlvmTy.isSpan(v.ty)
            ? LlvmObjOps.objectSetRange(&ir, &bst, tagged, fieldIndex: 1, width: 2, v)
            : LlvmObjOps.objectSet(&ir, &bst, tagged, fieldIndex: 1, v)
    }

    /// Emits ternary else-branch coercion and closing `phi2`, lifting `cond ? val : nil` and `cond ? nil : val` to `Optional<T>`.
    pub static fun endTernaryTyped(t: LlvmVal, predT: u32, eRaw: LlvmVal, _ labels: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let predE: u32 = bst.count >= 30 ? bst[29] : labels[0]
        if t.ty.id == 13 && eRaw.ty.id != 13 {
            let eWrap: LlvmVal = LlvmTextOpt.wrapOptVal(eRaw, &ir, &bst)
            let predEW: u32 = bst.count >= 30 ? bst[29] : predE
            LlvmBuilder.br(&ir, &bst, to: labels[1])
            LlvmBuilder.label(&ir, &bst, labels[1])
            return LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.userObject, valueA: t, labelA: predT, valueB: eWrap, labelB: predEW)
        }
        if t.ty.id != 13 && eRaw.ty.id == 13 {
            let lMerge: u32 = LlvmBuilder.nextLabel(&bst)
            LlvmBuilder.br(&ir, &bst, to: lMerge)
            LlvmBuilder.label(&ir, &bst, labels[1])
            let tWrap: LlvmVal = LlvmTextOpt.wrapOptVal(t, &ir, &bst)
            let predTW: u32 = bst.count >= 30 ? bst[29] : labels[1]
            LlvmBuilder.br(&ir, &bst, to: lMerge)
            LlvmBuilder.label(&ir, &bst, lMerge)
            return LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.userObject, valueA: tWrap, labelA: predTW, valueB: eRaw, labelB: predE)
        }
        let e: LlvmVal = LlvmBuilder.coerce(&ir, &bst, eRaw, to: t.ty)
        let predE2: u32 = bst.count >= 30 ? bst[29] : labels[0]
        LlvmBuilder.br(&ir, &bst, to: labels[1])
        LlvmBuilder.label(&ir, &bst, labels[1])
        LlvmBuilder.phi2(&ir, &bst, ty: t.ty, valueA: t, labelA: predT, valueB: e, labelB: predE2)
    }

    /// Lowers `Str`/`String`/`Substring` local variable or `Str? ?? "..."` expression directly to `Span<u8>` when a callee expects `Span<u8>`.
    pub static fun tryLowerTextArgToSpan(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>,
        argNode: u32, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let ak: u32 = AstArena.nodeKind(ast, argNode)
        if ak == AstKind.binary && AstArena.nodeAux(ast, argNode) == 78 {
            return LlvmTextOpt.emitCoalesceTextToSpan(src, tokens, ast, lvars, argNode: argNode, &ir, &bst)
        }
        if ak != AstKind.ident { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let tok: u32 = AstArena.nodeToken(ast, argNode)
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, tok, lvars, bst)
        if si.ty.id == 6 {
            let pv: LlvmVal = si.reg < 0x10000 ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType), LlvmTy.pointerType) : LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.pointerType)
            return LlvmTextOpt.emitCStrToSpan(ptrV: pv, &ir, &bst)
        }
        if si.ty.id == 13 {
            let ot: u32 = LlvmObjOps.lvarOwner(src, tokens, tok, lvars, bst)
            if ot != 0xFFFF_FFFF && (ot as usize) < tokens.count && (AstArena.tokenMatches(src, tokens[ot as usize], b"String") || AstArena.tokenMatches(src, tokens[ot as usize], b"Substring")) {
                let ov: LlvmVal = si.reg < 0x10000 ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType), LlvmTy.userObject) : LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.userObject)
                return LlvmTextOpt.emitStringObjToSpan(objV: ov, &ir, &bst)
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }
}
