/// Typed `??` Nil-Coalescing & Text-to-`Span<u8>` Call-Argument Lowering (`proven mod`, `t896`).
///
/// Preserves exact LLVM types across `??` (`Str?`, `Span<T>?`, `String?`/`Struct?`, `bool?`, `f32?`, `f64?`, ints)
/// and converts `Str`, `String`, `Substring`, and `Str? ?? "..."` cleanly to `Span<u8>` when a callee expects `Span<u8>`.
proven mod compiler.emit.llvm_text_opt

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_collections
use compiler.emit.llvm_expr_p1
use compiler.emit.llvm_expr_p4
use compiler.emit.llvm_expr_p5
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.sema.symbols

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
        if targetTy.id == 1 { return LlvmBuilder.coerce(&ir, &bst, merged, to: LlvmTy.i1) }
        LlvmTy.isSigned(targetTy) ? LlvmBuilder.coerce(&ir, &bst, merged, to: targetTy) : merged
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
        let z: LlvmVal = LlvmObjOps.objectZero(&ir, &bst)
        let tagged: LlvmVal = LlvmObjOps.objectSet(&ir, &bst, z, fieldIndex: 0, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 1))
        LlvmTy.isSpan(v.ty)
            ? LlvmObjOps.objectSetRange(&ir, &bst, tagged, fieldIndex: 1, width: 2, v)
            : LlvmObjOps.objectSet(&ir, &bst, tagged, fieldIndex: 1, v)
    }

    /// Returns `true` when `tyId` is a `Span<T>` or aggregate `%al_obj` type eligible for typed ternary lowering.
    pub static fun isTernaryAggregateTy(_ tyId: u32) -> bool { LlvmExprP1.isSpanType(tyId) || tyId == 13 }

    /// Infers contextual `Span<T>` / `%al_obj` type ID for a ternary whose `then` branch is `[...]` and `else` is a typed local.
    pub static fun inferTernaryTyId(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, _ bst: Span<u32>, thenN: u32, elseN: u32, tyId: u32) -> u32 {
        if tyId != 0 { return tyId }
        if AstArena.nodeKind(ast, thenN) == AstKind.structLiteral && AstArena.nodeKind(ast, elseN) == AstKind.ident {
            let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, elseN), lvars, bst)
            if LlvmTy.isSpan(si.ty) || si.ty.id == 13 { return si.ty.id }
        }
        0
    }

    /// Emits ternary else-branch coercion and closing `phi2`, preserving `%al_span` and lifting `cond ? val : nil` / `cond ? nil : val` to `Optional<T>`.
    pub static fun endTernaryTyped(t: LlvmVal, predT: u32, eRaw: LlvmVal, _ labels: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let predE: u32 = bst.count >= 30 ? bst[29] : labels[0]
        if LlvmTy.isSpan(t.ty) && LlvmTy.isSpan(eRaw.ty) {
            LlvmBuilder.br(&ir, &bst, to: labels[1])
            LlvmBuilder.label(&ir, &bst, labels[1])
            return LlvmBuilder.phi2(&ir, &bst, ty: t.ty, valueA: t, labelA: predT, valueB: eRaw, labelB: predE)
        }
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
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>,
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
            let pref: u64 = LlvmExprP1.inferIdentOwnerPrefix(src, tokens, syms, lvars, bst, nameTok: tok)
            if pref == LlvmCollections.stringPrefixHash() || pref == 0xB828_5C0F_98B6_ED32 {
                let ov: LlvmVal = si.reg < 0x10000 ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType), LlvmTy.userObject) : LlvmVal(reg: si.reg & 0xFFFF, ty: LlvmTy.userObject)
                return LlvmTextOpt.emitStringObjToSpan(objV: ov, &ir, &bst)
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    private static fun isGenericFloatValSlot(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32, argIdx: u32) -> bool {
        if (mtok as usize) >= tokens.count { return false }
        let t: u64 = tokens[mtok as usize]
        if argIdx == 1 {
            return AstArena.tokenMatches(src, t, b"append") || AstArena.tokenMatches(src, t, b"tryAppend") || AstArena.tokenMatches(src, t, b"popOr") || AstArena.tokenMatches(src, t, b"push")
        }
        argIdx == 2 && (AstArena.tokenMatches(src, t, b"set") || AstArena.tokenMatches(src, t, b"getOr") || AstArena.tokenMatches(src, t, b"insert"))
    }

    private static fun evalFloatIdent(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, exprN: u32, fTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let si: LlvmVal = LlvmExprP1.lvarFind(src, tokens, AstArena.nodeToken(ast, exprN), lvars, bst)
        if si.ty.id != 18 && si.ty.id != 19 { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let fv: LlvmVal = si.reg < 0x10000 ? LlvmBuilder.load(&ir, &bst, LlvmVal(reg: si.reg, ty: LlvmTy.pointerType), si.ty) : LlvmVal(reg: si.reg & 0xFFFF, ty: si.ty)
        LlvmBuilder.coerce(&ir, &bst, fv, to: fTy)
    }

    /// Resolves `Self` -> enclosing struct owner token (`bst[28]`) for memberwise construction.
    pub static fun resolveStructOwner(_ src: Span<u8>, _ tokens: Span<u64>, nameToken: u32, _ bst: Span<u32>) -> u32 {
        let isSelf: bool = (nameToken as usize) < tokens.count && AstArena.tokenMatches(src, tokens[nameToken as usize], b"Self")
        (isSelf && bst.count >= 29) ? bst[28] : nameToken
    }

    private static fun evalFloatBin(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, exprN: u32, fTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, depth: u32) -> LlvmVal {
        let op: u32 = AstArena.nodeAux(ast, exprN)
        if op < 52 || op > 55 { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let lv: LlvmVal = LlvmTextOpt.evalSimpleFloatExpr(src, tokens, ast, lvars, exprN: AstArena.nodeA(ast, exprN), fTy: fTy, &ir, &bst, depth: depth +% 1)
        let rv: LlvmVal = lv.ty.id != 0 ? LlvmTextOpt.evalSimpleFloatExpr(src, tokens, ast, lvars, exprN: AstArena.nodeB(ast, exprN), fTy: fTy, &ir, &bst, depth: depth +% 1) : lv
        (lv.ty.id != 0 && rv.ty.id != 0) ? LlvmBuilder.binop(&ir, &bst, LlvmOp.fromTokenOpcode(op), lv, rv) : LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    private static fun evalSimpleFloatExpr(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, exprN: u32, fTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>, depth: u32) -> LlvmVal {
        if depth > 6 { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let k: u32 = AstArena.nodeKind(ast, exprN)
        if k == AstKind.intLiteral && AstArena.nodeAux(ast, exprN) == 1 { return LlvmBuilder.fconst(&ir, &bst, fTy, tok: AstArena.nodeToken(ast, exprN)) }
        if k == AstKind.ident { return LlvmTextOpt.evalFloatIdent(src, tokens, ast, lvars, exprN: exprN, fTy: fTy, &ir, &bst) }
        if k == AstKind.unary && AstArena.nodeAux(ast, exprN) == 53 {
            let sub: LlvmVal = LlvmTextOpt.evalSimpleFloatExpr(src, tokens, ast, lvars, exprN: AstArena.nodeA(ast, exprN), fTy: fTy, &ir, &bst, depth: depth +% 1)
            if sub.ty.id == 0 { return sub }
            let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
            LlvmBuilder.push(&ir, &bst, LlvmOp.fneg, fTy, dst: r, lhs: sub.reg, rhs: 0, aux: 0)
            return LlvmVal(reg: r, ty: fTy)
        }
        k == AstKind.binary ? LlvmTextOpt.evalFloatBin(src, tokens, ast, lvars, exprN: exprN, fTy: fTy, &ir, &bst, depth: depth) : LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    /// Lowers a float argument (`f64`/`f32`) passed to a generic collection slot (`Array<f64>.append`, `Dictionary<K, f64>.set`, ...) via IEEE-754 `bitcast` to `i64` (`t901`).
    pub static fun tryLowerGenericFloatArg(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, _ callMeta: Span<u32>, argNode: u32, expId: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if (expId != 5 && expId != 15) || !LlvmTextOpt.isGenericFloatValSlot(src, tokens, mtok: callMeta[2], argIdx: callMeta[3]) { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let callee: u32 = AstArena.nodeA(ast, callMeta[5])
        if AstArena.nodeKind(ast, callee) != AstKind.member { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let recvN: u32 = AstArena.nodeA(ast, callee)
        if AstArena.nodeKind(ast, recvN) != AstKind.ident { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let ft: u32 = LlvmCollections.genericFloatElemTy(src, tokens, ownerTok: LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst))
        if ft == 0 { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let fv: LlvmVal = LlvmTextOpt.evalSimpleFloatExpr(src, tokens, ast, lvars, exprN: argNode, fTy: LlvmTy.fromIdentifier(ft), &ir, &bst, depth: 0)
        fv.ty.id != 0 ? LlvmCollections.bitcastToGenericI64(fv, &ir, &bst) : LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    /// Unpacks an erased `i64` return from `Array<f64>.get`/`popOr` or `Dictionary<K, f64>.getOr` back to IEEE-754 `f64`/`f32` (`t901`).
    pub static fun tryUnpackGenericFloatCallRet(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, callee: u32, nameToken: u32, res: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if (res.ty.id != 5 && res.ty.id != 15) || AstArena.nodeKind(ast, callee) != AstKind.member || (nameToken as usize) >= tokens.count { return res }
        let nt: u64 = tokens[nameToken as usize]
        if !AstArena.tokenMatches(src, nt, b"get") && !AstArena.tokenMatches(src, nt, b"popOr") && !AstArena.tokenMatches(src, nt, b"getOr") { return res }
        let recvN: u32 = AstArena.nodeA(ast, callee)
        if AstArena.nodeKind(ast, recvN) != AstKind.ident { return res }
        let ft: u32 = LlvmCollections.genericFloatElemTy(src, tokens, ownerTok: LlvmObjOps.lvarOwner(src, tokens, AstArena.nodeToken(ast, recvN), lvars, bst))
        LlvmCollections.unpackGenericFloat(res, floatTyId: ft, &ir, &bst)
    }

    private static fun tryAppendDefaultField(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ syms: Span<u64>, effOwner: u32, member: u32, writtenMask: u64, symCount: u32, n: usize, outMeta: inout Span<u32>) -> usize {
        if AstArena.nodeKind(ast, member) != AstKind.fieldDeclaration { return n }
        let defExpr: u32 = AstArena.nodeB(ast, member)
        if defExpr == 0 { return n }
        let fs: u32 = SemaTable.lookup(syms, symbolCount: symCount, SemaTable.qualHash(src, tokens, ownerToken: effOwner, nameToken: AstArena.nodeToken(ast, member)))
        if fs == 0xFFFF_FFFF { return n }
        let fSlot: u32 = SemaTable.symbolParameterCount(syms, fs)
        if fSlot < 64 && ((writtenMask >> (fSlot as u64)) & 1) != 0 { return n }
        outMeta[n *% 4] = defExpr
        outMeta[n *% 4 +% 1] = fSlot
        outMeta[n *% 4 +% 2] = SemaTable.symbolFieldWordWidth(syms, fs)
        outMeta[n *% 4 +% 3] = LlvmTy.fromSema(SemaTable.symbolReturnType(syms, fs)).id
        n +% 1
    }

    /// Collects omitted struct fields with default initializer expressions (`BSOTA-45 E5`) into `outMeta[4*k .. 4*k+4] = [defExpr, fSlot, fWid, expTyId]`.
    pub static fun collectMissingDefaultFields(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, effOwner: u32, ss: u32, writtenMask: u64, _ bst: Span<u32>, outMeta: inout Span<u32>) -> usize {
        if ss == 0xFFFF_FFFF || SemaTable.symbolFileIdentifier(syms, ss) != bst[78] { return 0 }
        let sNode: u32 = SemaTable.symbolNode(syms, ss)
        if sNode == 0 || AstArena.nodeKind(ast, sNode) != AstKind.structDeclaration { return 0 }
        let mOff = AstArena.nodeA(ast, sNode) as usize
        let mCnt = AstArena.nodeB(ast, sNode) as usize
        var n: usize = 0
        for j in 0..mCnt {
            if mOff +% j >= extra.count || n >= 16 { break }
            n = LlvmTextOpt.tryAppendDefaultField(src, tokens, ast, syms, effOwner: effOwner, member: extra[mOff +% j], writtenMask: writtenMask, symCount: bst[25], n: n, &outMeta)
        }
        n
    }

    /// Dispatches `CustomStringConvertible.description()` when interpolating a user struct `"\(p)"` (`BSOTA-45 C6`).
    pub static fun tryDispatchCustomString(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, _ lvars: Span<u64>, exprN: u32, ev: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>) -> LlvmVal {
        if ev.ty.id != 13 { return ev }
        let pref: u64 = LlvmExprP1.inferExprOwnerPrefix(src, tokens, ast, extra, syms, lvars, bst, exprNode: exprN, depth: 0)
        if pref == 0 || pref == LlvmCollections.stringPrefixHash() { return ev }
        var key: u64 = LlvmCollections.hashSuffix(pref, b"description")
        var sym: u32 = SemaTable.lookup(syms, symbolCount: bst[25], key)
        if sym == 0xFFFF_FFFF {
            let gk: u64 = LlvmCollections.hashSuffix(pref, b"description_ov9b1")
            let gs: u32 = SemaTable.lookup(syms, symbolCount: bst[25], gk)
            if gs != 0xFFFF_FFFF && SemaTable.symbolIsComputedGetter(syms, gs) { key = gk
                sym = gs }
        }
        if sym == 0xFFFF_FFFF { return ev }
        let p0Ty: LlvmTy = LlvmTy.fromSema(SemaTable.symbolParameterType(syms, sym, 0))
        let recv: LlvmVal = p0Ty.id == 6 ? LlvmObjOps.ensureObjPtr(ev, &ir, &bst) : ev
        var ar = Span<u32>(stack: 1)
        var at = Span<u32>(stack: 1)
        ar[0] = recv.reg
        at[0] = recv.ty.id
        LlvmCollections.callHash(key, ar, at, argc: 1, retTy: LlvmTy.fromSema(SemaTable.symbolReturnType(syms, sym)), &ir, &bst, &cpool)
    }

    /// Emits `try? expr` (`throws(E) -> T?`, zero heap allocs): catches any error and yields `nil`, or wraps `v` as `Optional.some(v)`.
    pub static fun emitTryOptional(v: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let useRegErr: bool = bst.count >= 214 && bst[211] != 0
        let err: LlvmVal = useRegErr ? LlvmVal(reg: bst[213], ty: LlvmTy.i1) : LlvmObjOps.checkError(&ir, &bst)
        if bst.count >= 214 { bst[211] = 0 }
        let lErr: u32 = LlvmBuilder.nextLabel(&bst)
        let lOk: u32 = LlvmBuilder.nextLabel(&bst)
        let lEnd: u32 = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, err, thenL: lErr, elseL: lOk)
        LlvmBuilder.label(&ir, &bst, lErr)
        if !useRegErr { LlvmObjOps.clearError(&ir, &bst) }
        let noneV: LlvmVal = LlvmObjOps.objectZero(&ir, &bst)
        let predErr: u32 = bst.count >= 30 ? bst[29] : lErr
        LlvmBuilder.br(&ir, &bst, to: lEnd)
        LlvmBuilder.label(&ir, &bst, lOk)
        let someV: LlvmVal = v.ty.id == 13 ? v : LlvmTextOpt.wrapOptVal(v, &ir, &bst)
        let predOk: u32 = bst.count >= 30 ? bst[29] : lOk
        LlvmBuilder.br(&ir, &bst, to: lEnd)
        LlvmBuilder.label(&ir, &bst, lEnd)
        LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.userObject, valueA: noneV, labelA: predErr, valueB: someV, labelB: predOk)
    }

    /// Resolves a struct symbol index (`flags == 0x20`) from its `"Owner."` prefix hash using the FNV-1a prime inverse.
    pub static fun lookupStructSymByPrefix(_ syms: Span<u64>, symCount: u32, pref: u64) -> u32 {
        let s: u32 = (pref != 0 && symCount != 0) ? SemaTable.lookup(syms, symbolCount: symCount, (pref *% 0xCE96_5057_AFF6_957B) ^ 0x2E) : 0xFFFF_FFFF
        (s != 0xFFFF_FFFF && SemaTable.symbolFlags(syms, s) == 0x20) ? s : 0xFFFF_FFFF
    }

    /// Emits `isSome` for a struct-object optional (`String?` / `Struct?`), ORing only the struct's real word count (`1..3`, avoiding undef words on compact returns).
    pub static fun emitStructOptIsSome(_ syms: Span<u64>, symCount: u32, pref: u64, optV: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let z64: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, 0)
        let ss: u32 = LlvmTextOpt.lookupStructSymByPrefix(syms, symCount: symCount, pref: pref)
        let wc: u64 = (ss != 0xFFFF_FFFF && ((ss as usize) *% 10 +% 5) < syms.count) ? syms[(ss as usize) *% 10 +% 5] : 3
        let wLim: usize = (wc > 0 && wc < 3) ? (wc as usize) : 3
        var acc: LlvmVal = LlvmObjOps.objectGet(&ir, &bst, optV, fieldIndex: 0, fieldType: LlvmTy.i64)
        for k in 1..wLim {
            acc = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitOr, acc, LlvmObjOps.objectGet(&ir, &bst, optV, fieldIndex: k as u32, fieldType: LlvmTy.i64))
        }
        LlvmBuilder.icmp(&ir, &bst, LlvmOp.icmpNotEquals, acc, z64)
    }

    /// Emits a qualified payload enum constructor (`Result.ok(v)`, `Result.err(e)`) from pre-evaluated args `(ar, at)`.
    pub static fun emitQualifiedEnumCtor(_ syms: Span<u64>, symIdx: u32, _ ar: Span<u32>, _ at: Span<u32>, argc: usize, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let tag: u32 = SemaTable.symbolParameterCount(syms, symIdx)
        var obj: LlvmVal = LlvmObjOps.objectSet(&ir, &bst, LlvmObjOps.objectZero(&ir, &bst), fieldIndex: 0, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64, tag as u64))
        for i in 0..argc {
            if i >= 4 { break }
            let pv = LlvmVal(reg: ar[i], ty: LlvmTy.fromIdentifier(at[i]))
            obj = LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: (i +% 1) as u32, pv)
        }
        obj
    }
}
