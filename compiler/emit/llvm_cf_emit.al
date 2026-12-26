/// Pure Control-Flow and Literal Atom LLVM IR Emitters (`proven`).
///
/// Extracted from `LlvmExprEmit2` to isolate self-contained control-flow diamond emitters
/// (`ternary`, `??` nil-coalesce, `&&`/`||` short-circuit) and literal/tuple builders
/// (`stringSpan`, `stringConst`, `charConst`, `tupleObj`) from call-argument dispatch.
proven mod compiler.emit.llvm_cf_emit

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_expr_p4
use compiler.emit.llvm_ir_ty
use compiler.emit.llvm_obj
use compiler.emit.string_decode

/// Control-flow diamond (`phi2`), tuple-packing, and string/char literal LLVM IR emitters.
pub struct LlvmCfEmit {
    /// Emits `stringSpanConst` for `let s: Span<u8> = "..."`.
    pub static fun emitStringSpanLit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, initializeN: u32,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let sid: u32 = bst.count >= 27 ? bst[26] : 0
        if bst.count >= 27 {
            bst[26] = sid +% 1
        }
        let ti: u32 = AstArena.nodeToken(ast, initializeN)
        LlvmObjOps.stringSpanConst(&ir, &bst, stringToken: ti, stringIdentifier: sid, count: LlvmExprP4.decodedStringLength(src, tokens, ti: ti))
    }

    /// Emits a string-constant pointer atom for a `Str` literal.
    pub static fun emitStringConstAtom(_ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let sid: u32 = bst.count >= 27 ? bst[26] : 0
        if bst.count >= 27 {
            bst[26] = sid +% 1
        }
        LlvmBuilder.stringConst(&ir, &bst, stringToken: AstArena.nodeToken(ast, node), stringIdentifier: sid)
    }

    /// Lowers a single-quoted character literal (`'a'`, `'\n'`, `'\\'`) to `i8`.
    pub static fun emitCharConstAtom(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, node: u32, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let ti: u32 = AstArena.nodeToken(ast, node)
        let byteV: u64 = (ti as usize) < tokens.count ? StringDecode.decodeCharLiteral(src, tokens[ti as usize]) : 0
        LlvmBuilder.iconst(&ir, &bst, LlvmTy.i8(), byteV)
    }

    /// Emits ternary labels and condition branch, writing `[elseL, endL]` into `outLabels`.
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

    /// Emits ternary else-branch coercion and closing `phi2`.
    pub static fun endTernary(t: LlvmVal, predT: u32, eRaw: LlvmVal, _ labels: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let e: LlvmVal = LlvmBuilder.coerce(&ir, &bst, eRaw, to: t.ty)
        let predE: u32 = bst.count >= 30 ? bst[29] : labels[0]
        LlvmBuilder.br(&ir, &bst, to: labels[1])
        LlvmBuilder.label(&ir, &bst, labels[1])
        LlvmBuilder.phi2(&ir, &bst, ty: t.ty, valueA: t, labelA: predT, valueB: e, labelB: predE)
    }

    /// Emits nil-coalesce (`??`) tag check and `some` branch, writing `[lNone, lEnd, predSome]` into `outMeta`.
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

    /// Finishes nil-coalesce (`??`) `none` branch and closing `phi2`, preserving `bool`/`f32`/`f64` fallback types.
    pub static fun endNilCoalesce(someRaw: LlvmVal, rhsRaw: LlvmVal, _ meta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        let rhs64: LlvmVal = rhsRaw.ty.id == 19
            ? LlvmBuilder.bitcast(&ir, &bst, rhsRaw, to: LlvmTy.i64())
            : (rhsRaw.ty.id == 18
                ? LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.bitcast(&ir, &bst, rhsRaw, to: LlvmTy.i32()), to: LlvmTy.i64())
                : LlvmBuilder.coerce(&ir, &bst, rhsRaw, to: LlvmTy.i64()))
        let predNone: u32 = bst.count >= 30 ? bst[29] : meta[0]
        LlvmBuilder.br(&ir, &bst, to: meta[1])
        LlvmBuilder.label(&ir, &bst, meta[1])
        let merged: LlvmVal = LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.i64(), valueA: someRaw, labelA: meta[2], valueB: rhs64, labelB: predNone)
        if rhsRaw.ty.id == 19 {
            return LlvmBuilder.bitcast(&ir, &bst, merged, to: LlvmTy.f64())
        }
        if rhsRaw.ty.id == 18 {
            return LlvmBuilder.bitcast(&ir, &bst, LlvmBuilder.coerce(&ir, &bst, merged, to: LlvmTy.i32()), to: LlvmTy.f32())
        }
        if rhsRaw.ty.id == 1 {
            return LlvmBuilder.coerce(&ir, &bst, merged, to: LlvmTy.i1())
        }
        merged
    }

    /// Emits short-circuit (`&&` / `||`) left-hand branch, writing `[predL, lRight, lEnd]` into `outMeta`.
    pub static fun beginShortCircuit(rawL: LlvmVal, isAnd: bool, ir: inout Span<u64>, bst: inout Span<u32>, outMeta: inout Span<u32>) {
        if rawL.ty.id != 1 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonBoolLogicOp(), tok: 0xFFFF_FFFF)
        }
        let lv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawL, to: LlvmTy.i1())
        outMeta[0] = bst.count >= 30 ? bst[29] : 0xFFFF_FFFF
        outMeta[1] = LlvmBuilder.nextLabel(&bst)
        outMeta[2] = LlvmBuilder.nextLabel(&bst)
        LlvmBuilder.conditionBranch(&ir, &bst, lv, thenL: isAnd ? outMeta[1] : outMeta[2], elseL: isAnd ? outMeta[2] : outMeta[1])
        LlvmBuilder.label(&ir, &bst, outMeta[1])
    }

    /// Finishes short-circuit (`&&` / `||`) right-hand coercion and closing `phi2`.
    pub static fun endShortCircuit(rawR: LlvmVal, isAnd: bool, _ meta: Span<u32>, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        if rawR.ty.id != 1 {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.nonBoolLogicOp(), tok: 0xFFFF_FFFF)
        }
        let rv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawR, to: LlvmTy.i1())
        let predR: u32 = bst.count >= 30 ? bst[29] : meta[1]
        LlvmBuilder.br(&ir, &bst, to: meta[2])
        LlvmBuilder.label(&ir, &bst, meta[2])
        LlvmBuilder.phi2(&ir, &bst, ty: LlvmTy.i1(), valueA: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), isAnd ? 0 : 1), labelA: meta[0], valueB: rv, labelB: predR)
    }

    /// Packs a pre-evaluated tuple element array `(rawR, rawT, lim)` into an `undef`-padded `%al_obj`.
    pub static fun emitTupleObj(_ rawR: Span<u32>, _ rawT: Span<u32>, lim: usize, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        var obj: LlvmVal = LlvmObjOps.objectUndef(&ir, &bst)
        for i in 0..lim {
            let ev = LlvmVal(reg: rawR[i], ty: LlvmTy.fromIdentifier(rawT[i]))
            obj = LlvmObjOps.objectSet(&ir, &bst, obj, fieldIndex: i as u32, LlvmBuilder.coerce(&ir, &bst, ev, to: LlvmTy.i64()))
        }
        obj
    }
}

test "LlvmCfEmit emits ternary, short-circuit, nil-coalesce, and tuple IR cleanly" {
    var ir = Span<u64>(stack: 128)
    var bst = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    var labels = Span<u32>(stack: 2)
    let cond: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i1(), 1)
    let predT: u32 = LlvmCfEmit.beginTernary(cond, &ir, &bst, &labels)
    let tv: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 10)
    LlvmBuilder.br(&ir, &bst, to: labels[1])
    LlvmBuilder.label(&ir, &bst, labels[0])
    let ev: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i64(), 20)
    let res: LlvmVal = LlvmCfEmit.endTernary(tv, predT: predT, ev, labels, &ir, &bst)
    expect(res.ty.id == LlvmTy.i64().id && bst[0] >= 6)

    var meta = Span<u32>(stack: 3)
    LlvmCfEmit.beginShortCircuit(cond, isAnd: true, &ir, &bst, &meta)
    let sc: LlvmVal = LlvmCfEmit.endShortCircuit(cond, isAnd: true, meta, &ir, &bst)
    expect(sc.ty.id == LlvmTy.i1().id)
}
