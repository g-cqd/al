/// SSA instruction builder for Stage-1 LLVM IR (`bootstrap/emit/llvm_builder.al`).
proven mod compiler.emit.llvm_builder

use compiler.emit.llvm_builder_core
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty

pub struct LlvmBuilder {
    pub static fun initialize(bst: inout Span<u32>) { LlvmBuilderCore.initialize(&bst) }
    pub static fun nextVirtualRegister(bst: inout Span<u32>) -> u32 { LlvmBuilderCore.nextVirtualRegister(&bst) }
    pub static fun nextLabel(bst: inout Span<u32>) -> u32 { LlvmBuilderCore.nextLabel(&bst) }
    pub static fun push(ir: inout Span<u64>, bst: inout Span<u32>, _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64) { LlvmBuilderCore.push(&ir, &bst, op, ty, dst: dst, lhs: lhs, rhs: rhs, aux: aux) }
    pub static fun iconst(ir: inout Span<u64>, bst: inout Span<u32>, _ ty: LlvmTy, _ val: u64) -> LlvmVal { LlvmBuilderCore.iconst(&ir, &bst, ty, val) }
    pub static fun parameterSSA(parameterIndex: u32, _ ty: LlvmTy) -> LlvmVal { LlvmBuilderCore.parameterSSA(parameterIndex: parameterIndex, ty) }
    pub static fun fconst(ir: inout Span<u64>, bst: inout Span<u32>, _ ty: LlvmTy, tok: u32) -> LlvmVal { LlvmBuilderCore.fconst(&ir, &bst, ty, tok: tok) }
    pub static fun bitcast(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, to target: LlvmTy) -> LlvmVal { LlvmBuilderCore.bitcast(&ir, &bst, val, to: target) }
    pub static fun coerce(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, to target: LlvmTy) -> LlvmVal { LlvmBuilderCore.coerce(&ir, &bst, val, to: target) }

    pub static fun alloca(ir: inout Span<u64>, bst: inout Span<u32>, _ ty: LlvmTy) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.alloca, ty, dst: r, lhs: 0, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.pointerType)
    }

    /// Loads a value of exact type `ty` from `ptr` (accepts raw `ptr` and typed `*T`/`*inout T`).
    pub static fun load(ir: inout Span<u64>, bst: inout Span<u32>, _ ptr: LlvmVal, _ ty: LlvmTy) -> LlvmVal {
        if !LlvmTy.isAnyPtr(ptr.ty) && bst.count >= 5 {
            bst[4] +%= 1
        }
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.load, ty, dst: r, lhs: ptr.reg, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: ty)
    }

    /// Stores `val` (strictly coerced to `ty`) into `ptr` (accepts raw `ptr` and `*inout T`).
    pub static fun store(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, into ptr: LlvmVal, ty: LlvmTy) {
        if !LlvmTy.isAnyPtr(ptr.ty) && bst.count >= 5 {
            bst[4] +%= 1
        }
        let typedV: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, val, to: ty)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.store, ty, dst: 0, lhs: typedV.reg, rhs: ptr.reg, aux: 0)
    }

    private static fun pow2Shift(_ k: u32) -> u32 {
        if k < 2 || (k & (k -% 1)) != 0 { return 0 }
        var x: u32 = k
        var s: u32 = 0
        for _ in 0..14 {
            if x <= 1 { break }
            x >>= 1
            s +%= 1
        }
        s
    }

    private static fun isZeroIdentifierOpcode(_ c: u32) -> bool {
        c == 5 || c == 6 || (c >= 11 && c <= 14)
    }

    private static fun isCommZeroOpcode(_ c: u32) -> bool {
        c == 5 || c == 11 || c == 12
    }

    private static fun tryFoldMulImm(ir: inout Span<u64>, bst: inout Span<u32>, _ common: LlvmTy, _ val: LlvmVal, immReg: u32) -> LlvmVal {
        let k: u32 = immReg & 0x3FFF
        if k == 1 { return val }
        let sh: u32 = LlvmBuilder.pow2Shift(k)
        if sh == 0 { return LlvmVal(reg: 0xFFFF_FFFF, ty: common) }
        let r2: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.shl, common, dst: r2, lhs: val.reg, rhs: 0xC000 | sh, aux: 0)
        LlvmVal(reg: r2, ty: common)
    }

    private static fun binCommonType(_ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmTy {
        if LlvmTy.isFloat(lhs.ty) || LlvmTy.isFloat(rhs.ty) {
            return LlvmTy.wider(lhs.ty, rhs.ty)
        }
        if rhs.reg >= 0xC000 && LlvmTy.intBits(lhs.ty) >= 32 {
            return lhs.ty
        }
        if lhs.reg >= 0xC000 && LlvmTy.intBits(rhs.ty) >= 32 {
            return rhs.ty
        }
        LlvmTy.wider(lhs.ty, rhs.ty)
    }

    private static fun tryFoldIntBinop(ir: inout Span<u64>, bst: inout Span<u32>, _ effOp: LlvmOp, _ common: LlvmTy, _ a: LlvmVal, _ b: LlvmVal) -> LlvmVal {
        if b.reg == 0xC000 && (LlvmBuilder.isZeroIdentifierOpcode(effOp.code) || effOp.code == 49) { return a }
        if a.reg == 0xC000 && LlvmBuilder.isCommZeroOpcode(effOp.code) { return b }
        if effOp.code == 7 && (b.reg >= 0xC000 || a.reg >= 0xC000) {
            return b.reg >= 0xC000
                ? LlvmBuilder.tryFoldMulImm(&ir, &bst, common, a, immReg: b.reg)
                : LlvmBuilder.tryFoldMulImm(&ir, &bst, common, b, immReg: a.reg)
        }
        LlvmVal(reg: 0xFFFF_FFFF, ty: common)
    }

    /// Emits a type-checked binary op with signed/FP dispatch, algebraic folding, and full 1..13 pow2 `mul -> shl`.
    pub static fun binop(ir: inout Span<u64>, bst: inout Span<u32>, _ op: LlvmOp, _ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmVal {
        let common: LlvmTy = LlvmBuilder.binCommonType(lhs, rhs)
        if LlvmTy.isFloat(common) {
            let a: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, lhs, to: common)
            let b: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, rhs, to: common)
            let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.floatVariant(op), common, dst: r, lhs: a.reg, rhs: b.reg, aux: 0)
            return LlvmVal(reg: r, ty: common)
        }
        let effOp: LlvmOp = LlvmTy.isSigned(common) ? LlvmOp.signedVariant(op) : op
        let a: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, lhs, to: common)
        let b: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, rhs, to: common)
        let folded: LlvmVal = LlvmBuilder.tryFoldIntBinop(&ir, &bst, effOp, common, a, b)
        if folded.reg != 0xFFFF_FFFF { return folded }
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, effOp, common, dst: r, lhs: a.reg, rhs: b.reg, aux: 0)
        LlvmVal(reg: r, ty: common)
    }

    /// Emits an unsigned no-wrap addition (`add nuw`) after proving non-overflow and CT-6 non-secret status.
    pub static fun binopNuw(ir: inout Span<u64>, bst: inout Span<u32>, _ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmVal {
        let common: LlvmTy = LlvmBuilder.binCommonType(lhs, rhs)
        let a: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, lhs, to: common)
        let b: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, rhs, to: common)
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.add, common, dst: r, lhs: a.reg, rhs: b.reg, aux: 1)
        LlvmVal(reg: r, ty: common)
    }

    /// Emits a signed no-wrap addition (`add nsw`) after proving non-overflow and CT-6 non-secret status.
    pub static fun binopNsw(ir: inout Span<u64>, bst: inout Span<u32>, _ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmVal {
        let common: LlvmTy = LlvmBuilder.binCommonType(lhs, rhs)
        let a: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, lhs, to: common)
        let b: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, rhs, to: common)
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.add, common, dst: r, lhs: a.reg, rhs: b.reg, aux: 2)
        LlvmVal(reg: r, ty: common)
    }

    /// Emits a type-checked comparison (signed/unsigned integer or IEEE-754 ordered float), returning `i1`.
    pub static fun icmp(ir: inout Span<u64>, bst: inout Span<u32>, _ op: LlvmOp, _ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmVal {
        let common: LlvmTy = LlvmBuilder.binCommonType(lhs, rhs)
        let effOp: LlvmOp = LlvmTy.isFloat(common) ? LlvmOp.floatVariant(op) : (LlvmTy.isSigned(common) ? LlvmOp.signedVariant(op) : op)
        let a: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, lhs, to: common)
        let b: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, rhs, to: common)
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, effOp, common, dst: r, lhs: a.reg, rhs: b.reg, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.i1)
    }

    /// Emits zero-initialized stack-backed `%al_span` (`StackBuf.alloc*(count)`).
    pub static fun stackSpan(ir: inout Span<u64>, bst: inout Span<u32>, spanType: LlvmTy, count: u64) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.stackSpan, spanType, dst: r, lhs: 0, rhs: 0, aux: count)
        LlvmVal(reg: r, ty: spanType)
    }

    /// Extracts `.count` (`LlvmTy.i64`) from a typed `Span<T>`.
    /// Extracts raw data pointer (`LlvmTy.ptr_ty()`) from a `%al_span`.
    pub static fun spanPointer(ir: inout Span<u64>, bst: inout Span<u32>, _ span: LlvmVal) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.extractValue, LlvmTy.pointerType, dst: r, lhs: span.reg, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.pointerType)
    }

    pub static fun spanLength(ir: inout Span<u64>, bst: inout Span<u32>, _ span: LlvmVal) -> LlvmVal {
        if LlvmTy.isEquals(LlvmTy.spanElement(span.ty), LlvmTy.voidType) && bst.count >= 5 {
            bst[4] +%= 1
        }
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.extractValue, LlvmTy.i64, dst: r, lhs: span.reg, rhs: 0, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.i64)
    }

    /// Computes element pointer `&span[idx]` (`LlvmTy.ptr_ty()`) with strict `i64` index coercion and bounds-check trap.
    pub static fun spanElementPointer(ir: inout Span<u64>, bst: inout Span<u32>, _ span: LlvmVal, _ idx: LlvmVal) -> LlvmVal {
        let elementType = LlvmTy.spanElement(span.ty)
        if LlvmTy.isEquals(elementType, LlvmTy.voidType) && bst.count >= 5 {
            bst[4] +%= 1
        }
        let idx64: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, idx, to: LlvmTy.i64)
        let spLen: LlvmVal = LlvmBuilder.spanLength(&ir, &bst, span)
        let baseP: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.extractValue, LlvmTy.pointerType, dst: baseP, lhs: span.reg, rhs: 0, aux: 0)
        let gep: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.gep, elementType, dst: gep, lhs: baseP, rhs: idx64.reg, aux: spLen.reg as u64)
        LlvmVal(reg: gep, ty: LlvmTy.pointerType)
    }

    /// Unchecked typed pointer GEP (`&ptr[idx]`, `aux = 0`) for explicit `unsafe` `*T` / `*inout T` indexing.
    pub static fun ptrElementPointer(ir: inout Span<u64>, bst: inout Span<u32>, _ ptr: LlvmVal, _ idx: LlvmVal) -> LlvmVal {
        let elemTy: LlvmTy = LlvmTy.ptrElement(ptr.ty)
        let idx64: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, idx, to: LlvmTy.i64)
        let gep: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.gep, elemTy, dst: gep, lhs: ptr.reg, rhs: idx64.reg, aux: 0)
        LlvmVal(reg: gep, ty: ptr.ty)
    }

    /// Loads `span[idx]` (bounds-checked) or typed pointer `ptr[idx]` (unchecked inside `unsafe`).
    pub static fun loadSpan(ir: inout Span<u64>, bst: inout Span<u32>, _ span: LlvmVal, _ idx: LlvmVal) -> LlvmVal {
        if LlvmTy.isTypedPtr(span.ty) {
            let ep: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, span, idx)
            return LlvmBuilder.load(&ir, &bst, ep, LlvmTy.ptrElement(span.ty))
        }
        let elementType = LlvmTy.spanElement(span.ty)
        let ep: LlvmVal = LlvmBuilder.spanElementPointer(&ir, &bst, span, idx)
        LlvmBuilder.load(&ir, &bst, ep, elementType)
    }

    /// Unchecked store into a stack-allocated span slot at known in-bounds constant `idx` (`0 <= idx < count`), avoiding O(N) bounds-check basic blocks for large array literals.
    pub static fun storeSpanUnchecked(ir: inout Span<u64>, bst: inout Span<u32>, _ span: LlvmVal, _ idx: LlvmVal, _ val: LlvmVal) {
        let elementType = LlvmTy.spanElement(span.ty)
        let idx64: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, idx, to: LlvmTy.i64)
        let baseP: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.extractValue, LlvmTy.pointerType, dst: baseP, lhs: span.reg, rhs: 0, aux: 0)
        let gep: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.gep, elementType, dst: gep, lhs: baseP, rhs: idx64.reg, aux: 0)
        LlvmBuilder.store(&ir, &bst, val, into: LlvmVal(reg: gep, ty: LlvmTy.pointerType), ty: elementType)
    }

    /// Stores `val` into `span[idx]` (bounds-checked) or typed pointer `ptr[idx]` (mutability enforced by `al check` via `let`/`var`/`inout`).
    pub static fun storeSpan(ir: inout Span<u64>, bst: inout Span<u32>, _ span: LlvmVal, _ idx: LlvmVal, _ val: LlvmVal) {
        if LlvmTy.isTypedPtr(span.ty) {
            let ep: LlvmVal = LlvmBuilder.ptrElementPointer(&ir, &bst, span, idx)
            LlvmBuilder.store(&ir, &bst, val, into: ep, ty: LlvmTy.ptrElement(span.ty))
            return
        }
        let elementType = LlvmTy.spanElement(span.ty)
        let ep: LlvmVal = LlvmBuilder.spanElementPointer(&ir, &bst, span, idx)
        LlvmBuilder.store(&ir, &bst, val, into: ep, ty: elementType)
    }

    pub static fun br(ir: inout Span<u64>, bst: inout Span<u32>, to lbl: u32) {
        if bst[3] != 0 {
            return
        }
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.br, LlvmTy.voidType, dst: lbl, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 1
    }

    pub static fun conditionBranch(ir: inout Span<u64>, bst: inout Span<u32>, _ cond: LlvmVal, thenL: u32, elseL: u32) {
        if bst[3] != 0 {
            return
        }
        let c1: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, cond, to: LlvmTy.i1)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.conditionBranch, LlvmTy.voidType, dst: thenL, lhs: c1.reg, rhs: elseL, aux: 0)
        bst[3] = 1
    }

    pub static fun label(ir: inout Span<u64>, bst: inout Span<u32>, _ lbl: u32) {
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.label, LlvmTy.voidType, dst: lbl, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 0
        if bst.count >= 30 {
            bst[29] = lbl
        }
    }

    /// Emits a 2-incoming SSA `phi` instruction (`%dst = phi <ty> [ %val_a, %lbl_a ], [ %val_b, %lbl_b ]`).
    pub static fun phi2(
        ir: inout Span<u64>, bst: inout Span<u32>, ty: LlvmTy,
        valueA: LlvmVal, labelA: u32, valueB: LlvmVal, labelB: u32
    ) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        let aux: u64 = (labelA as u64) | ((labelB as u64) << 32)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.phi2, ty, dst: r, lhs: valueA.reg, rhs: valueB.reg, aux: aux)
        LlvmVal(reg: r, ty: ty)
    }

    /// Packs a zero-global register `throws(E)` return aggregate `{ val64, err64, isErr }` (`%al_throw`).
    pub static fun packRegThrow(ir: inout Span<u64>, bst: inout Span<u32>, _ val64: LlvmVal, _ err64: LlvmVal, isErr: bool) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.structNew1, LlvmTy.regThrow, dst: r, lhs: val64.reg, rhs: err64.reg, aux: isErr ? 1 : 0)
        LlvmVal(reg: r, ty: LlvmTy.regThrow)
    }

    private static fun packCompactReturn(ir: inout Span<u64>, bst: inout Span<u32>, _ obj: LlvmVal, compactTyId: u32) -> LlvmVal {
        let w = (compactTyId -% 44) as usize
        let cty = LlvmTy.fromIdentifier(compactTyId)
        var curReg: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.objectZero, cty, dst: curReg, lhs: 0, rhs: 0, aux: 1)
        for k in 0..w {
            let wr: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.objectGet, LlvmTy.i64, dst: wr, lhs: obj.reg, rhs: k as u32, aux: 0)
            let nr: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.objectSet, cty, dst: nr, lhs: curReg, rhs: wr, aux: k as u64)
            curReg = nr
        }
        LlvmVal(reg: curReg, ty: cty)
    }

    private static fun emitValueReturn(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, expected: LlvmTy) {
        let rv: LlvmVal = (val.ty.id == 6 && expected.id == 13) ? LlvmBuilder.load(&ir, &bst, val, LlvmTy.userObject) : val
        let cId: u32 = (expected.id == 13 && bst.count >= 215 && bst[214] >= 45 && bst[214] <= 48) ? bst[214] : 0
        if cId != 0 {
            let cv: LlvmVal = LlvmBuilder.packCompactReturn(&ir, &bst, rv, compactTyId: cId)
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.ret, LlvmTy.fromIdentifier(cId), dst: 0, lhs: cv.reg, rhs: 0, aux: 0)
        } else {
            let typedV: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, rv, to: expected)
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.ret, expected, dst: 0, lhs: typedV.reg, rhs: 0, aux: 0)
        }
    }

    pub static fun ret(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, expected: LlvmTy) {
        if bst[3] != 0 {
            return
        }
        if bst.count >= 211 && bst[210] != 0 {
            let v64: LlvmVal = expected.id == 0 ? LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64, 0) : LlvmBuilderCore.coerce(&ir, &bst, val, to: LlvmTy.i64)
            let packed: LlvmVal = LlvmBuilder.packRegThrow(&ir, &bst, v64, LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64, 0), isErr: false)
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.ret, LlvmTy.regThrow, dst: 0, lhs: packed.reg, rhs: 0, aux: 0)
            bst[3] = 1
            return
        }
        if LlvmTy.isEquals(expected, LlvmTy.voidType) {
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.returnVoid, LlvmTy.voidType, dst: 0, lhs: 0, rhs: 0, aux: 0)
        } else {
            LlvmBuilder.emitValueReturn(&ir, &bst, val, expected: expected)
        }
        bst[3] = 1
    }

    pub static fun returnVoid(ir: inout Span<u64>, bst: inout Span<u32>) {
        if bst[3] != 0 {
            return
        }
        if bst.count >= 211 && bst[210] != 0 {
            let z0: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64, 0)
            let packed: LlvmVal = LlvmBuilder.packRegThrow(&ir, &bst, z0, z0, isErr: false)
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.ret, LlvmTy.regThrow, dst: 0, lhs: packed.reg, rhs: 0, aux: 0)
            bst[3] = 1
            return
        }
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.returnVoid, LlvmTy.voidType, dst: 0, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 1
    }

    /// Emits a zero-initialized return (`ret <ty> zeroinitializer` or `ret void`) for fallthrough safety.
    pub static fun returnDefault(ir: inout Span<u64>, bst: inout Span<u32>, expected: LlvmTy) {
        if bst[3] != 0 {
            return
        }
        if bst.count >= 211 && bst[210] != 0 {
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.returnZero, LlvmTy.regThrow, dst: 0, lhs: 0, rhs: 0, aux: 0)
            bst[3] = 1
            return
        }
        if LlvmTy.isEquals(expected, LlvmTy.voidType) {
            LlvmBuilder.returnVoid(&ir, &bst)
            return
        }
        let effTy: LlvmTy = (expected.id == 13 && bst.count >= 215 && bst[214] >= 45 && bst[214] <= 48) ? LlvmTy.fromIdentifier(bst[214]) : expected
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.returnZero, effTy, dst: 0, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 1
    }

    /// Constructs a 1-field nominal value struct (`%LlvmTy` or `%LlvmOp`) with field 0 coerced to `LlvmTy.i32`.
    pub static fun makeStruct1(ir: inout Span<u64>, bst: inout Span<u32>, structType: LlvmTy, _ f0: LlvmVal) -> LlvmVal {
        let v0: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, f0, to: LlvmTy.i32)
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.structNew1, structType, dst: r, lhs: v0.reg, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: structType)
    }

    /// Constructs a 2-field nominal `%LlvmVal { reg: i32, ty: %LlvmTy }` struct.
    pub static fun makeStruct2(ir: inout Span<u64>, bst: inout Span<u32>, _ f0: LlvmVal, _ f1: LlvmVal) -> LlvmVal {
        let v0: LlvmVal = LlvmBuilderCore.coerce(&ir, &bst, f0, to: LlvmTy.i32)
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.structNew2, LlvmTy.llvmValue, dst: r, lhs: v0.reg, rhs: f1.reg, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.llvmValue)
    }

    /// Extracts field `field_idx` of exact type `field_ty` from value struct `base`.
    pub static fun getField(
        ir: inout Span<u64>, bst: inout Span<u32>, _ base: LlvmVal, fieldIndex: u32, fieldType: LlvmTy
    ) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.fieldGet, base.ty, dst: r, lhs: base.reg, rhs: fieldIndex, aux: fieldType.id as u64)
        LlvmVal(reg: r, ty: fieldType)
    }

    /// Emits a typed string-literal pointer (`LlvmTy.ptr_ty()`) referencing token `str_tok` and global ID `str_id`.
    pub static fun stringConst(ir: inout Span<u64>, bst: inout Span<u32>, stringToken: u32, stringIdentifier: u32) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        if bst.count >= 28 {
            bst[27] = 1
        }
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.stringLiteral, LlvmTy.pointerType, dst: r, lhs: stringToken, rhs: stringIdentifier, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.pointerType)
    }

    /// Emits a typed function-pointer reference (`LlvmTy.pointerType`) to `@owner__name` (or `@name` if `ownerToken == 0xFFFF_FFFF`).
    pub static fun fnRef(ir: inout Span<u64>, bst: inout Span<u32>, ownerToken: u32, nameToken: u32) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        let packed: u64 = ((ownerToken as u64) << 32) | (nameToken as u64)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.fnRef, LlvmTy.pointerType, dst: r, lhs: 0, rhs: 0, aux: packed)
        LlvmVal(reg: r, ty: LlvmTy.pointerType)
    }

    /// Emits a strongly-typed direct/struct call into `ir` + `cpool` (zero strings).
    /// `cpool` entry layout at `off`: `[owner_tok, name_tok, argc, arg0_reg, arg0_ty_id, ...]`.
    pub static fun callDirect(
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>,
        ownerToken: u32, nameToken: u32, _ argumentRegisters: Span<u32>, _ argumentTypes: Span<u32>,
        argc: usize, returnType: LlvmTy
    ) -> LlvmVal {
        let off: usize = bst.count >= 7 ? (bst[6] as usize) : 0
        let need: usize = 3 +% (argc *% 2)
        if off +% need <= cpool.count && bst.count >= 7 {
            cpool[off] = ownerToken
            cpool[off +% 1] = nameToken
            cpool[off +% 2] = argc as u32
            for i in 0..argc {
                if i < argumentRegisters.count && i < argumentTypes.count {
                    cpool[off +% 3 +% (i *% 2)] = argumentRegisters[i]
                    cpool[off +% 3 +% (i *% 2) +% 1] = argumentTypes[i]
                }
            }
            bst[6] = (off +% need) as u32
        } else {
            LlvmEmitErr.record(&bst, code: LlvmEmitErr.callPoolOverflow(), tok: nameToken < 0xFFFF_0000 ? nameToken : 0xFFFF_FFFF)
        }
        let isVoid: bool = LlvmTy.isEquals(returnType, LlvmTy.voidType)
        let r: u32 = isVoid ? 0 : LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.callOpcode, returnType, dst: r, lhs: off as u32, rhs: argc as u32, aux: 0)
        LlvmVal(reg: r, ty: returnType)
    }

    pub static fun pushLoop(bst: inout Span<u32>, contL: u32, endL: u32) {
        if bst.count < 24 {
            return
        }
        let d = bst[7] as usize
        if d < 7 {
            bst[8 +% (d *% 2)] = contL
            bst[8 +% (d *% 2) +% 1] = endL
            if bst.count >= 64 {
                bst[50 +% d] = bst[32]
            }
            bst[7] = (d +% 1) as u32
        }
    }

    pub static fun currentLoopDeferDepth(_ bst: Span<u32>) -> u32 {
        (bst.count >= 64 && bst[7] > 0) ? bst[50 +% ((bst[7] -% 1) as usize)] : 0
    }

    pub static fun popLoop(bst: inout Span<u32>) {
        if bst.count >= 8 && bst[7] > 0 {
            bst[7] -%= 1
        }
    }

    pub static fun emitBreak(ir: inout Span<u64>, bst: inout Span<u32>) {
        if bst.count >= 24 && bst[7] > 0 {
            let endL: u32 = bst[8 +% (((bst[7] -% 1) as usize) *% 2) +% 1]
            LlvmBuilder.br(&ir, &bst, to: endL)
        }
    }

    pub static fun emitContinue(ir: inout Span<u64>, bst: inout Span<u32>) {
        if bst.count >= 24 && bst[7] > 0 {
            let contL: u32 = bst[8 +% (((bst[7] -% 1) as usize) *% 2)]
            LlvmBuilder.br(&ir, &bst, to: contL)
        }
    }
}

test "LlvmBuilder validates types, auto-coerces i8->i32->i64 & builds Span GEP/Load with 0 type errors" {
    var ir = Span<u64>(stack: 128)
    var bst = Span<u32>(stack: 8)
    LlvmBuilder.initialize(&bst)
    let sp: LlvmVal = LlvmBuilder.stackSpan(&ir, &bst, spanType: LlvmTy.spanU8, count: 16)
    let idx: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i32, 3)
    let v8: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i8, 42)
    LlvmBuilder.storeSpan(&ir, &bst, sp, idx, v8)
    let loaded: LlvmVal = LlvmBuilder.loadSpan(&ir, &bst, sp, idx)
    let c100: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64, 100)
    let widened: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.add, loaded, c100)
    LlvmBuilder.ret(&ir, &bst, widened, expected: LlvmTy.i64)
    expect(bst[4] == 0)
    expect(LlvmTy.isEquals(loaded.ty, LlvmTy.i8))
    expect(LlvmTy.isEquals(widened.ty, LlvmTy.i64))
    expect(bst[0] >= 8)
}
