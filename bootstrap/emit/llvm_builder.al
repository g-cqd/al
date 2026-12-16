// style:disable:file lint file_length -- one statement per line (no ';' separators); split into focused files is tracked
/// Strongly-Typed LLVM IR Builder (`LlvmBuilder`) — Zero String Concatenation (SH11).
///
/// Every method accepts and returns nominal `LlvmVal { reg, ty }` handles, validates operand types
/// at IR-construction time, automatically inserts exact `ZExt`/`Trunc`/`icmp ne 0` coercions,
/// and appends validated stride-2 instructions into flat `ir: Span<u64>`.
///
/// `bst: Span<u32>`: `[0]=inst_cnt, [1]=next_vreg, [2]=next_lbl, [3]=terminated, [4]=type_errors, [5]=lvar_cnt, [6]=cpool_cnt, [7]=loop_depth, [8..23]=loop_cont/end`.
mod bootstrap.emit.llvm_builder

use bootstrap.emit.llvm_ir_ty

/// Type-checked SSA LLVM IR builder emitting strongly-typed `LlvmOp` records (zero strings!).
pub struct LlvmBuilder {
    pub fun initialize(mut bst: Span<u32>) {
        if bst.count < 8 { return }
        bst[0] = 0
        bst[1] = 1
        bst[2] = 0
        bst[3] = 0
        bst[4] = 0
        bst[5] = 0
        bst[6] = 0
        bst[7] = 0
        if bst.count >= 22 { bst[21] = 0xFFFF_FFFF }
        if bst.count >= 23 { bst[22] = 0 }
        if bst.count >= 28 { bst[27] = 0 }
        if bst.count >= 33 { bst[32] = 0 }
        if bst.count >= 64 {
            bst[57] = 0
            bst[58] = 0
            bst[59] = 0
            bst[60] = 0
        }
        if bst.count >= 31 {
            bst[29] = 0xFFFF_FFFF
            bst[30] = 0
        }
        if bst.count >= 32 { bst[31] = 0 }
        if bst.count >= 78 {
            bst[75] = 0
            bst[76] = 0
            bst[77] = 0
        }
    }

    pub fun nextVirtualRegister(mut bst: Span<u32>) -> u32 {
        let r: u32 = bst[1]
        bst[1] = r +% 1
        r
    }
    pub fun nextLabel(mut bst: Span<u32>) -> u32 {
        let l: u32 = bst[2]
        bst[2] = l +% 1
        l
    }

    fun push(
        mut ir: Span<u64>, mut bst: Span<u32>,
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64
    ) {
        let n: usize = bst[0] as usize
        let base: usize = n *% 2
        if base +% 1 >= ir.count { return }
        ir[base] = LlvmInstPack.packW0(op, ty, dst: dst, lhs: lhs, rhs: rhs)
        ir[base +% 1] = aux
        bst[0] = (n +% 1) as u32
    }

    /// Emits a typed integer constant (`i1`..`i64`); packs `0..16383` inline (`0xC000 | val`) with ZERO IR instructions!
    pub fun iconst(mut ir: Span<u64>, mut bst: Span<u32>, _ ty: LlvmTy, _ val: u64) -> LlvmVal {
        let bits: u32 = LlvmTy.intBits(ty)
        let eff: u64 = bits == 1 ? (val != 0 ? 1 : 0) : (bits == 8 ? (val & 0xFF) : (bits == 16 ? (val & 0xFFFF) : val))
        if bits > 0 && eff < 16384 {
            return LlvmVal(reg: 0xC000 | (eff as u32), ty: ty)
        }
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.iconst(), ty, dst: r, lhs: 0, rhs: 0, aux: eff)
        LlvmVal(reg: r, ty: ty)
    }

    /// Returns a direct SSA handle to function parameter `%p<param_idx>` (`0x8000 | idx`) — ZERO `alloca`/`store`/`load`!
    pub fun parameterSSA(parameterIndex: u32, _ ty: LlvmTy) -> LlvmVal {
        LlvmVal(reg: 0x8000 | (parameterIndex & 0x3FFF), ty: ty)
    }

    private fun foldImmCoerce(_ reg: u32, destinationB: u32, _ target: LlvmTy) -> LlvmVal {
        let imm: u32 = reg & 0x3FFF
        let clamped: u32 = destinationB == 1 ? (imm != 0 ? 1 : 0) : (destinationB == 8 ? (imm & 0xFF) : imm)
        LlvmVal(reg: 0xC000 | clamped, ty: target)
    }

    /// Emits a typed IEEE-754 floating-point constant from source token `tok` (`f32` or `f64`).
    pub fun fconst(mut ir: Span<u64>, mut bst: Span<u32>, _ ty: LlvmTy, tok: u32) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.fconst(), ty, dst: r, lhs: 0, rhs: 0, aux: tok as u64)
        LlvmVal(reg: r, ty: ty)
    }

    /// Emits a raw bitcast (e.g. `f32 <-> i32`, `f64 <-> i64`) for struct slot packing.
    pub fun bitcast(mut ir: Span<u64>, mut bst: Span<u32>, _ val: LlvmVal, to target: LlvmTy) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.bitcast(), target, dst: r, lhs: val.reg, rhs: 0, aux: val.ty.id as u64)
        LlvmVal(reg: r, ty: target)
    }

    private fun fpCastSubop(_ srcTy: LlvmTy, _ dstTy: LlvmTy) -> u64 {
        if srcTy.id == 18 && dstTy.id == 19 { return 0 }
        if srcTy.id == 19 && dstTy.id == 18 { return 1 }
        if LlvmTy.isFloat(srcTy) { return LlvmTy.isSigned(dstTy) ? 2 : 3 }
        LlvmTy.isSigned(srcTy) ? 4 : 5
    }

    private fun coerceFloat(mut ir: Span<u64>, mut bst: Span<u32>, _ val: LlvmVal, to target: LlvmTy) -> LlvmVal {
        let sub: u64 = LlvmBuilder.fpCastSubop(val.ty, target)
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.fpCast(), target, dst: r, lhs: val.reg, rhs: 0, aux: (val.ty.id as u64) | (sub << 8))
        LlvmVal(reg: r, ty: target)
    }

    /// Strictly coerces an integer or float `LlvmVal` to `target` via inline folding, `ZExt`/`SExt`/`Trunc`, or FP casts.
    pub fun coerce(mut ir: Span<u64>, mut bst: Span<u32>, _ val: LlvmVal, to target: LlvmTy) -> LlvmVal {
        if LlvmTy.isEquals(val.ty, target) { return val }
        if LlvmTy.isFloat(val.ty) || LlvmTy.isFloat(target) {
            return LlvmBuilder.coerceFloat(mut ir, mut bst, val, to: target)
        }
        let sourceB: u32 = LlvmTy.intBits(val.ty)
        let destinationB: u32 = LlvmTy.intBits(target)
        if sourceB == 0 || destinationB == 0 {
            if bst.count >= 5 { bst[4] = bst[4] +% 1 }
            return val
        }
        if sourceB == destinationB { return LlvmVal(reg: val.reg, ty: target) }
        if val.reg >= 0xC000 { return LlvmBuilder.foldImmCoerce(val.reg, destinationB: destinationB, target) }
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        if destinationB > sourceB {
            LlvmBuilder.push(mut ir, mut bst, LlvmTy.isSigned(val.ty) ? LlvmOp.sext() : LlvmOp.zext(), target, dst: r, lhs: val.reg, rhs: 0, aux: val.ty.id as u64)
        } else if LlvmTy.isEquals(target, LlvmTy.i1()) {
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.icmpNotEquals(), val.ty, dst: r, lhs: val.reg, rhs: 0xC000, aux: 0)
        } else {
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.trunc(), target, dst: r, lhs: val.reg, rhs: 0, aux: val.ty.id as u64)
        }
        LlvmVal(reg: r, ty: target)
    }

    /// Allocates a stack slot of type `ty`, returning a typed `LlvmTy.ptr_ty()` handle.
    pub fun alloca(mut ir: Span<u64>, mut bst: Span<u32>, _ ty: LlvmTy) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.alloca(), ty, dst: r, lhs: 0, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.pointerType())
    }

    /// Loads a value of exact type `ty` from `ptr` (validates `ptr.ty == LlvmTy.ptr_ty()`).
    pub fun load(mut ir: Span<u64>, mut bst: Span<u32>, _ ptr: LlvmVal, _ ty: LlvmTy) -> LlvmVal {
        if !LlvmTy.isEquals(ptr.ty, LlvmTy.pointerType()) && bst.count >= 5 { bst[4] = bst[4] +% 1 }
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.load(), ty, dst: r, lhs: ptr.reg, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: ty)
    }

    /// Stores `val` (strictly coerced to `ty`) into `ptr` (validates `ptr.ty == LlvmTy.ptr_ty()`).
    pub fun store(mut ir: Span<u64>, mut bst: Span<u32>, _ val: LlvmVal, into ptr: LlvmVal, ty: LlvmTy) {
        if !LlvmTy.isEquals(ptr.ty, LlvmTy.pointerType()) && bst.count >= 5 { bst[4] = bst[4] +% 1 }
        let typedV: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, val, to: ty)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.store(), ty, dst: 0, lhs: typedV.reg, rhs: ptr.reg, aux: 0)
    }

    private fun pow2Shift(_ k: u32) -> u32 {
        switch k { case 2 { 1 } case 4 { 2 } case 8 { 3 } default { 0 } }
    }

    private fun isZeroIdentifierOpcode(_ c: u32) -> bool { c == 5 || c == 6 || (c >= 11 && c <= 14) }

    private fun binCommonType(_ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmTy {
        if LlvmTy.isFloat(lhs.ty) || LlvmTy.isFloat(rhs.ty) { return LlvmTy.wider(lhs.ty, rhs.ty) }
        if rhs.reg >= 0xC000 && LlvmTy.intBits(lhs.ty) >= 32 { return lhs.ty }
        if lhs.reg >= 0xC000 && LlvmTy.intBits(rhs.ty) >= 32 { return rhs.ty }
        LlvmTy.wider(lhs.ty, rhs.ty)
    }

    /// Emits a type-checked binary op with signed/FP dispatch, algebraic folding, and pow2 `mul -> shl`.
    pub fun binop(mut ir: Span<u64>, mut bst: Span<u32>, _ op: LlvmOp, _ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmVal {
        let common: LlvmTy = LlvmBuilder.binCommonType(lhs, rhs)
        if LlvmTy.isFloat(common) {
            let a: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, lhs, to: common)
            let b: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, rhs, to: common)
            let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.floatVariant(op), common, dst: r, lhs: a.reg, rhs: b.reg, aux: 0)
            return LlvmVal(reg: r, ty: common)
        }
        let effOp: LlvmOp = LlvmTy.isSigned(common) ? LlvmOp.signedVariant(op) : op
        let a: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, lhs, to: common)
        let b: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, rhs, to: common)
        if b.reg == 0xC000 && (LlvmBuilder.isZeroIdentifierOpcode(effOp.code) || effOp.code == 49) { return a }
        if effOp.code == 7 && b.reg >= 0xC000 {
            let k: u32 = b.reg & 0x3FFF
            if k == 1 { return a }
            let sh: u32 = LlvmBuilder.pow2Shift(k)
            if sh != 0 {
                let r2: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
                LlvmBuilder.push(mut ir, mut bst, LlvmOp.shl(), common, dst: r2, lhs: a.reg, rhs: 0xC000 | sh, aux: 0)
                return LlvmVal(reg: r2, ty: common)
            }
        }
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, effOp, common, dst: r, lhs: a.reg, rhs: b.reg, aux: 0)
        LlvmVal(reg: r, ty: common)
    }

    /// Emits a type-checked comparison (signed/unsigned integer or IEEE-754 ordered float), returning `i1`.
    pub fun icmp(mut ir: Span<u64>, mut bst: Span<u32>, _ op: LlvmOp, _ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmVal {
        let common: LlvmTy = LlvmBuilder.binCommonType(lhs, rhs)
        let effOp: LlvmOp = LlvmTy.isFloat(common) ? LlvmOp.floatVariant(op) : (LlvmTy.isSigned(common) ? LlvmOp.signedVariant(op) : op)
        let a: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, lhs, to: common)
        let b: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, rhs, to: common)
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, effOp, common, dst: r, lhs: a.reg, rhs: b.reg, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.i1())
    }

    /// Emits zero-initialized stack-backed `%al_span` (`StackBuf.alloc*(count)`).
    pub fun stackSpan(mut ir: Span<u64>, mut bst: Span<u32>, spanType: LlvmTy, count: u64) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.stackSpan(), spanType, dst: r, lhs: 0, rhs: 0, aux: count)
        LlvmVal(reg: r, ty: spanType)
    }

    /// Extracts `.count` (`LlvmTy.i64()`) from a typed `Span<T>`.
    /// Extracts raw data pointer (`LlvmTy.ptr_ty()`) from a `%al_span`.
    pub fun spanPointer(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.extractValue(), LlvmTy.pointerType(), dst: r, lhs: span.reg, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.pointerType())
    }

    pub fun spanLength(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal) -> LlvmVal {
        if LlvmTy.isEquals(LlvmTy.spanElement(span.ty), LlvmTy.voidType()) && bst.count >= 5 { bst[4] = bst[4] +% 1 }
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.extractValue(), LlvmTy.i64(), dst: r, lhs: span.reg, rhs: 0, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.i64())
    }

    /// Computes element pointer `&span[idx]` (`LlvmTy.ptr_ty()`) with strict `i64` index coercion and bounds-check trap.
    pub fun spanElementPointer(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal, _ idx: LlvmVal) -> LlvmVal {
        let elementType: LlvmTy = LlvmTy.spanElement(span.ty)
        if LlvmTy.isEquals(elementType, LlvmTy.voidType()) && bst.count >= 5 { bst[4] = bst[4] +% 1 }
        let idx64: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, idx, to: LlvmTy.i64())
        let spLen: LlvmVal = LlvmBuilder.spanLength(mut ir, mut bst, span)
        let baseP: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.extractValue(), LlvmTy.pointerType(), dst: baseP, lhs: span.reg, rhs: 0, aux: 0)
        let gep: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.gep(), elementType, dst: gep, lhs: baseP, rhs: idx64.reg, aux: spLen.reg as u64)
        LlvmVal(reg: gep, ty: LlvmTy.pointerType())
    }

    /// Loads `span[idx]` returning its exact element type (`i8`, `i32`, or `i64`)!
    pub fun loadSpan(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal, _ idx: LlvmVal) -> LlvmVal {
        let elementType: LlvmTy = LlvmTy.spanElement(span.ty)
        let ep: LlvmVal = LlvmBuilder.spanElementPointer(mut ir, mut bst, span, idx)
        LlvmBuilder.load(mut ir, mut bst, ep, elementType)
    }

    /// Stores `val` (strictly coerced to `span`'s exact element type) into `span[idx]`.
    pub fun storeSpan(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal, _ idx: LlvmVal, _ val: LlvmVal) {
        let elementType: LlvmTy = LlvmTy.spanElement(span.ty)
        let ep: LlvmVal = LlvmBuilder.spanElementPointer(mut ir, mut bst, span, idx)
        LlvmBuilder.store(mut ir, mut bst, val, into: ep, ty: elementType)
    }

    pub fun br(mut ir: Span<u64>, mut bst: Span<u32>, to lbl: u32) {
        if bst[3] != 0 { return }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.br(), LlvmTy.voidType(), dst: lbl, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 1
    }

    pub fun conditionBranch(mut ir: Span<u64>, mut bst: Span<u32>, _ cond: LlvmVal, thenL: u32, elseL: u32) {
        if bst[3] != 0 { return }
        let c1: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, cond, to: LlvmTy.i1())
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.conditionBranch(), LlvmTy.voidType(), dst: thenL, lhs: c1.reg, rhs: elseL, aux: 0)
        bst[3] = 1
    }

    pub fun label(mut ir: Span<u64>, mut bst: Span<u32>, _ lbl: u32) {
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.label(), LlvmTy.voidType(), dst: lbl, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 0
        if bst.count >= 30 { bst[29] = lbl }
    }

    /// Emits a 2-incoming SSA `phi` instruction (`%dst = phi <ty> [ %val_a, %lbl_a ], [ %val_b, %lbl_b ]`).
    pub fun phi2(
        mut ir: Span<u64>, mut bst: Span<u32>, ty: LlvmTy,
        valueA: LlvmVal, labelA: u32, valueB: LlvmVal, labelB: u32
    ) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        let aux: u64 = (labelA as u64) | ((labelB as u64) << 32)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.phi2(), ty, dst: r, lhs: valueA.reg, rhs: valueB.reg, aux: aux)
        LlvmVal(reg: r, ty: ty)
    }

    pub fun ret(mut ir: Span<u64>, mut bst: Span<u32>, _ val: LlvmVal, expected: LlvmTy) {
        if bst[3] != 0 { return }
        if LlvmTy.isEquals(expected, LlvmTy.voidType()) {
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.returnVoid(), LlvmTy.voidType(), dst: 0, lhs: 0, rhs: 0, aux: 0)
        } else {
            let typedV: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, val, to: expected)
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.ret(), expected, dst: 0, lhs: typedV.reg, rhs: 0, aux: 0)
        }
        bst[3] = 1
    }

    pub fun returnVoid(mut ir: Span<u64>, mut bst: Span<u32>) {
        if bst[3] != 0 { return }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.returnVoid(), LlvmTy.voidType(), dst: 0, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 1
    }

    /// Emits a zero-initialized return (`ret <ty> zeroinitializer` or `ret void`) for fallthrough safety.
    pub fun returnDefault(mut ir: Span<u64>, mut bst: Span<u32>, expected: LlvmTy) {
        if bst[3] != 0 { return }
        if LlvmTy.isEquals(expected, LlvmTy.voidType()) {
            LlvmBuilder.returnVoid(mut ir, mut bst)
            return
        }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.returnZero(), expected, dst: 0, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 1
    }

    /// Constructs a 1-field nominal value struct (`%LlvmTy` or `%LlvmOp`) with field 0 coerced to `LlvmTy.i32()`.
    pub fun makeStruct1(mut ir: Span<u64>, mut bst: Span<u32>, structType: LlvmTy, _ f0: LlvmVal) -> LlvmVal {
        let v0: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, f0, to: LlvmTy.i32())
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.structNew1(), structType, dst: r, lhs: v0.reg, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: structType)
    }

    /// Constructs a 2-field nominal `%LlvmVal { reg: i32, ty: %LlvmTy }` struct.
    pub fun makeStruct2(mut ir: Span<u64>, mut bst: Span<u32>, _ f0: LlvmVal, _ f1: LlvmVal) -> LlvmVal {
        let v0: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, f0, to: LlvmTy.i32())
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.structNew2(), LlvmTy.llvmValue(), dst: r, lhs: v0.reg, rhs: f1.reg, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.llvmValue())
    }

    /// Extracts field `field_idx` of exact type `field_ty` from value struct `base`.
    pub fun getField(
        mut ir: Span<u64>, mut bst: Span<u32>, _ base: LlvmVal, fieldIndex: u32, fieldType: LlvmTy
    ) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.fieldGet(), base.ty, dst: r, lhs: base.reg, rhs: fieldIndex, aux: fieldType.id as u64)
        LlvmVal(reg: r, ty: fieldType)
    }

    /// Emits a typed string-literal pointer (`LlvmTy.ptr_ty()`) referencing token `str_tok` and global ID `str_id`.
    pub fun stringConst(mut ir: Span<u64>, mut bst: Span<u32>, stringToken: u32, stringIdentifier: u32) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        if bst.count >= 28 { bst[27] = 1 }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.stringLiteral(), LlvmTy.pointerType(), dst: r, lhs: stringToken, rhs: stringIdentifier, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.pointerType())
    }

    /// Emits a typed function-pointer reference (`LlvmTy.pointerType()`) to `@owner__name` (or `@name` if `ownerToken == 0xFFFF_FFFF`).
    pub fun fnRef(mut ir: Span<u64>, mut bst: Span<u32>, ownerToken: u32, nameToken: u32) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(mut bst)
        let packed: u64 = ((ownerToken as u64) << 32) | (nameToken as u64)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.fnRef(), LlvmTy.pointerType(), dst: r, lhs: 0, rhs: 0, aux: packed)
        LlvmVal(reg: r, ty: LlvmTy.pointerType())
    }

    /// Emits a strongly-typed direct/struct call into `ir` + `cpool` (zero strings!).
    /// `cpool` entry layout at `off`: `[owner_tok, name_tok, argc, arg0_reg, arg0_ty_id, ...]`.
    pub fun callDirect(
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>,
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
        }
        let isVoid: bool = LlvmTy.isEquals(returnType, LlvmTy.voidType())
        let r: u32 = isVoid ? 0 : LlvmBuilder.nextVirtualRegister(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.callOpcode(), returnType, dst: r, lhs: off as u32, rhs: argc as u32, aux: 0)
        LlvmVal(reg: r, ty: returnType)
    }

    pub fun pushLoop(mut bst: Span<u32>, contL: u32, endL: u32) {
        if bst.count < 24 { return }
        let d: usize = bst[7] as usize
        if d < 7 {
            bst[8 +% (d *% 2)] = contL
            bst[8 +% (d *% 2) +% 1] = endL
            if bst.count >= 64 { bst[50 +% d] = bst[32] }
            bst[7] = (d +% 1) as u32
        }
    }

    pub fun currentLoopDeferDepth(_ bst: Span<u32>) -> u32 {
        (bst.count >= 64 && bst[7] > 0) ? bst[50 +% ((bst[7] -% 1) as usize)] : 0
    }

    pub fun popLoop(mut bst: Span<u32>) {
        if bst.count >= 8 && bst[7] > 0 { bst[7] = bst[7] -% 1 }
    }

    pub fun emitBreak(mut ir: Span<u64>, mut bst: Span<u32>) {
        if bst.count >= 24 && bst[7] > 0 {
            let endL: u32 = bst[8 +% (((bst[7] -% 1) as usize) *% 2) +% 1]
            LlvmBuilder.br(mut ir, mut bst, to: endL)
        }
    }

    pub fun emitContinue(mut ir: Span<u64>, mut bst: Span<u32>) {
        if bst.count >= 24 && bst[7] > 0 {
            let contL: u32 = bst[8 +% (((bst[7] -% 1) as usize) *% 2)]
            LlvmBuilder.br(mut ir, mut bst, to: contL)
        }
    }
}

test "LlvmBuilder validates types, auto-coerces i8->i32->i64 & builds Span GEP/Load with 0 type errors" {
    var ir: Span<u64> = Span<u64>(stack: 128)
    var bst: Span<u32> = Span<u32>(stack: 8)
    LlvmBuilder.initialize(mut bst)
    let sp: LlvmVal = LlvmBuilder.stackSpan(mut ir, mut bst, spanType: LlvmTy.spanU8(), count: 16)
    let idx: LlvmVal = LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i32(), 3)
    let v8: LlvmVal = LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i8(), 42)
    LlvmBuilder.storeSpan(mut ir, mut bst, sp, idx, v8)
    let loaded: LlvmVal = LlvmBuilder.loadSpan(mut ir, mut bst, sp, idx)
    let c100: LlvmVal = LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 100)
    let widened: LlvmVal = LlvmBuilder.binop(mut ir, mut bst, LlvmOp.add(), loaded, c100)
    LlvmBuilder.ret(mut ir, mut bst, widened, expected: LlvmTy.i64())
    bst[4] == 0 && LlvmTy.isEquals(loaded.ty, LlvmTy.i8()) && LlvmTy.isEquals(widened.ty, LlvmTy.i64()) && bst[0] >= 8
}
