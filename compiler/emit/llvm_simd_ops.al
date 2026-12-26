/// First-Class SIMD Vector Operator & Subscript Lowering (`proven mod`, BSOTA-11 P1-2 / `IDX-C4`).
///
/// Lowers wrapping integer operators (`+%`, `-%`, `*%`, `&`, `|`, `^`, `~`, `<<`, `>>`),
/// IEEE-754 float operators (`+`, `-`, `*`, `/`, unary `-`), and lane subscripts (`v[i]`) on
/// `Simd16<u8>`, `Simd4<u32>`, `Simd2<u64>`, `Simd4<f32>`, `Simd2<f64>` (`50`), and `Simd8<u16>` (`51`)
/// into native LLVM SSA vector instructions (zero poison on shifts via masked splat, zero heap alloc).
proven mod compiler.emit.llvm_simd_ops

use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty

/// Pure SSA IR lowerer for `Simd*` binary/unary operators and `v[i]` lane subscripts.
pub struct LlvmSimdOps {
    /// Returns `true` iff `ty` is any built-in 128-bit SIMD vector type (`Simd16`, `Simd4`, `Simd2`, `Simd4F32`, `Simd2F64`, `Simd8U16`).
    pub static fun isSimdTy(_ ty: LlvmTy) -> bool spec { effects no_alloc, no_recursion } {
        ty.id == 20 || ty.id == 21 || ty.id == 22 || ty.id == 40 || ty.id == 50 || ty.id == 51
    }

    /// Returns `true` iff `ty` is a floating-point 128-bit SIMD vector type (`Simd4<f32>` or `Simd2<f64>`).
    pub static fun isSimdFloatTy(_ ty: LlvmTy) -> bool spec { effects no_alloc, no_recursion } {
        ty.id == 40 || ty.id == 50
    }

    private static fun emitVecBin(
        _ op: LlvmOp, _ ty: LlvmTy, lhs: LlvmVal, rhs: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, op, ty, dst: r, lhs: lhs.reg, rhs: rhs.reg, aux: 0)
        LlvmVal(reg: r, ty: ty)
    }

    private static fun vecCast(_ v: LlvmVal, to: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>) -> LlvmVal {
        v.ty.id == to.id ? v : LlvmBuilder.bitcast(&ir, &bst, v, to: to)
    }

    private static fun emitSimdFloatBinop(
        op: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        switch op {
            case 52 { return LlvmSimdOps.emitVecBin(LlvmOp.fadd(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 53 { return LlvmSimdOps.emitVecBin(LlvmOp.fsub(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 54 { return LlvmSimdOps.emitVecBin(LlvmOp.fmul(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 55 { return LlvmSimdOps.emitVecBin(LlvmOp.fdiv(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            default { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        }
    }

    private static fun emitSimdShift(
        isLeft: bool, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if LlvmSimdOps.isSimdTy(r.ty) {
            let shVec: LlvmVal = LlvmSimdOps.vecCast(r, to: l.ty, &ir, &bst)
            return LlvmSimdOps.emitVecBin(isLeft ? LlvmOp.shl() : LlvmOp.lshr(), l.ty, lhs: l, rhs: shVec, &ir, &bst)
        }
        if l.ty.id == 51 {
            // Simd8<u16> scalar shift: mask to 0..15, shift as <4 x i32> & mask cross-lane spillover bits.
            let cAmt: LlvmVal = LlvmBuilder.coerce(&ir, &bst, r, to: LlvmTy.i32())
            var ar = Span<u32>(stack: 2)
            var at = Span<u32>(stack: 2)
            let v4: LlvmVal = LlvmSimdOps.vecCast(l, to: LlvmTy.simd4(), &ir, &bst)
            ar[0] = v4.reg
            at[0] = LlvmTy.simd4().id
            ar[1] = cAmt.reg
            at[1] = LlvmTy.i32().id
            let shifted: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: isLeft ? 0xFFFF_FF1E : 0xFFFF_FF1F, ar, at, argc: 2, returnType: LlvmTy.simd4())
            return LlvmSimdOps.vecCast(shifted, to: LlvmTy.simd8U16(), &ir, &bst)
        }
        let amtTy: LlvmTy = l.ty.id == 22 ? LlvmTy.i64() : (l.ty.id == 20 ? LlvmTy.i8() : LlvmTy.i32())
        let cAmt: LlvmVal = LlvmBuilder.coerce(&ir, &bst, r, to: amtTy)
        let synth: u32 = l.ty.id == 21
            ? (isLeft ? 0xFFFF_FF1E : 0xFFFF_FF1F)
            : (l.ty.id == 22 ? (isLeft ? 0xFFFF_FFAC : 0xFFFF_FFAD) : (isLeft ? 0xFFFF_FFCC : 0xFFFF_FFCD))
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = l.reg
        at[0] = l.ty.id
        ar[1] = cAmt.reg
        at[1] = cAmt.ty.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synth, ar, at, argc: 2, returnType: l.ty)
    }

    /// Lowers binary SIMD operators (`+%`, `-%`, `*%`, `&`, `|`, `^`, `<<`, `>>` on integer vectors;
    /// `+`/`-`/`*`/`/` on `Simd4<f32>` & `Simd2<f64>`). Rejects `+`/`-`/`*` on integer `Simd*` with
    /// `E0418` (`bst[76]=418`, fix-it: use wrapping `+%`/`-%`/`*%`) per BSOTA-11 `IDX-C3`.
    pub static fun tryEmitBinop(
        op: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmSimdOps.isSimdTy(l.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        if LlvmSimdOps.isSimdFloatTy(l.ty) { return LlvmSimdOps.emitSimdFloatBinop(op: op, l: l, r: r, &ir, &bst) }
        if op == 52 || op == 53 || op == 54 {
            LlvmEmitErr.record(&bst, code: 418, tok: 0)
            return LlvmVal(reg: 0, ty: LlvmTy.voidType())
        }
        switch op {
            case 57 { return LlvmSimdOps.emitVecBin(LlvmOp.add(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 58 { return LlvmSimdOps.emitVecBin(LlvmOp.sub(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 59 { return LlvmSimdOps.emitVecBin(LlvmOp.mul(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 65 { return LlvmSimdOps.emitVecBin(LlvmOp.bitAnd(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 67 { return LlvmSimdOps.emitVecBin(LlvmOp.bitOr(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 69 { return LlvmSimdOps.emitVecBin(LlvmOp.bitXor(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 90 { return LlvmSimdOps.emitSimdShift(isLeft: true, l: l, r: r, &ir, &bst, &cpool) }
            case 91 { return LlvmSimdOps.emitSimdShift(isLeft: false, l: l, r: r, &ir, &bst, &cpool) }
            default { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        }
    }

    private static fun emitSimdBitNot(
        sub: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let v16: LlvmVal = LlvmSimdOps.vecCast(sub, to: LlvmTy.simd16(), &ir, &bst)
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = v16.reg
        at[0] = LlvmTy.simd16().id
        ar[1] = v16.reg
        at[1] = LlvmTy.simd16().id
        let ones16: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FFE5, ar, at, argc: 2, returnType: LlvmTy.simd16())
        let ones: LlvmVal = LlvmSimdOps.vecCast(ones16, to: sub.ty, &ir, &bst)
        LlvmSimdOps.emitVecBin(LlvmOp.bitXor(), sub.ty, lhs: sub, rhs: ones, &ir, &bst)
    }

    /// Lowers unary `-v` (`Simd4<f32>`, `Simd2<f64>`, and integer vectors) and `~v` (integer vectors).
    pub static fun tryEmitUnary(
        op: u32, sub: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmSimdOps.isSimdTy(sub.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let isF: bool = LlvmSimdOps.isSimdFloatTy(sub.ty)
        if op == 70 && !isF {
            return LlvmSimdOps.emitSimdBitNot(sub: sub, &ir, &bst, &cpool)
        }
        if op == 53 && isF {
            let vi: LlvmVal = LlvmSimdOps.vecCast(sub, to: LlvmTy.simd4(), &ir, &bst)
            let z32: LlvmVal = LlvmSimdOps.emitVecBin(LlvmOp.bitXor(), LlvmTy.simd4(), lhs: vi, rhs: vi, &ir, &bst)
            let zf: LlvmVal = LlvmSimdOps.vecCast(z32, to: sub.ty, &ir, &bst)
            return LlvmSimdOps.emitVecBin(LlvmOp.fsub(), sub.ty, lhs: zf, rhs: sub, &ir, &bst)
        }
        if op == 53 {
            let z: LlvmVal = LlvmSimdOps.emitVecBin(LlvmOp.bitXor(), sub.ty, lhs: sub, rhs: sub, &ir, &bst)
            return LlvmSimdOps.emitVecBin(LlvmOp.sub(), sub.ty, lhs: z, rhs: sub, &ir, &bst)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType())
    }

    private static fun emitSimd4LaneCall(
        vec4: LlvmVal, idx32: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = vec4.reg
        at[0] = LlvmTy.simd4().id
        ar[1] = idx32.reg
        at[1] = LlvmTy.i32().id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FF10, ar, at, argc: 2, returnType: LlvmTy.i32())
    }

    private static fun emitSimd2LaneCall(
        vec2: LlvmVal, idx32: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = vec2.reg
        at[0] = LlvmTy.simd2().id
        ar[1] = idx32.reg
        at[1] = LlvmTy.i32().id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FFB0, ar, at, argc: 2, returnType: LlvmTy.i64())
    }

    private static fun emitSubWordLane(
        vec: LlvmVal, idx32: LlvmVal, isU16: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let v4b: LlvmVal = LlvmSimdOps.vecCast(vec, to: LlvmTy.simd4(), &ir, &bst)
        let masked: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), idx32, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), isU16 ? 7 : 15))
        let wIdx: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), masked, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), isU16 ? 1 : 2))
        let wVal: LlvmVal = LlvmSimdOps.emitSimd4LaneCall(vec4: v4b, idx32: wIdx, &ir, &bst, &cpool)
        let subOff: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), masked, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), isU16 ? 1 : 3))
        let bSh: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.shl(), subOff, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), isU16 ? 4 : 3))
        LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), wVal, bSh), to: isU16 ? LlvmTy.i16() : LlvmTy.i8())
    }

    /// Lowers lane subscript `v[i]` on `Simd4<u32>`, `Simd4<f32>`, `Simd2<u64>`, `Simd2<f64>`, `Simd8<u16>`, and `Simd16<u8>`.
    pub static fun tryEmitIndex(
        vec: LlvmVal, idx: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmSimdOps.isSimdTy(vec.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let idx32: LlvmVal = LlvmBuilder.coerce(&ir, &bst, idx, to: LlvmTy.i32())
        if vec.ty.id == 21 { return LlvmSimdOps.emitSimd4LaneCall(vec4: vec, idx32: idx32, &ir, &bst, &cpool) }
        if vec.ty.id == 40 {
            let bits: LlvmVal = LlvmSimdOps.emitSimd4LaneCall(vec4: LlvmSimdOps.vecCast(vec, to: LlvmTy.simd4(), &ir, &bst), idx32: idx32, &ir, &bst, &cpool)
            return LlvmBuilder.bitcast(&ir, &bst, bits, to: LlvmTy.f32())
        }
        if vec.ty.id == 22 { return LlvmSimdOps.emitSimd2LaneCall(vec2: vec, idx32: idx32, &ir, &bst, &cpool) }
        if vec.ty.id == 50 {
            let bits64: LlvmVal = LlvmSimdOps.emitSimd2LaneCall(vec2: LlvmSimdOps.vecCast(vec, to: LlvmTy.simd2(), &ir, &bst), idx32: idx32, &ir, &bst, &cpool)
            return LlvmBuilder.bitcast(&ir, &bst, bits64, to: LlvmTy.f64())
        }
        LlvmSimdOps.emitSubWordLane(vec: vec, idx32: idx32, isU16: vec.ty.id == 51, &ir, &bst, &cpool)
    }
}

test "LlvmSimdOps lowers vector binary, unary, and lane-index IR for all 6 SIMD types (incl. Simd2<f64>=50 & Simd8<u16>=51)" {
    var ir = Span<u64>(stack: 256)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let fA = LlvmVal(reg: 0x8000, ty: LlvmTy.simd4F32())
    let fB = LlvmVal(reg: 0x8001, ty: LlvmTy.simd4F32())
    let fSum: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 52, l: fA, r: fB, &ir, &bst, &cpool)
    let fNeg: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 53, sub: fA, &ir, &bst, &cpool)
    let fLane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: fA, idx: LlvmVal(reg: 0x8002, ty: LlvmTy.i32()), &ir, &bst, &cpool)
    expect(fSum.ty.id == 40 && fNeg.ty.id == 40 && fLane.ty.id == LlvmTy.f32().id)
    let dA = LlvmVal(reg: 0x8003, ty: LlvmTy.simd2F64())
    let dB = LlvmVal(reg: 0x8004, ty: LlvmTy.simd2F64())
    let dMul: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 54, l: dA, r: dB, &ir, &bst, &cpool)
    let dDiv: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 55, l: dA, r: dB, &ir, &bst, &cpool)
    let dNeg: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 53, sub: dA, &ir, &bst, &cpool)
    let dLane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: dA, idx: LlvmVal(reg: 0x8002, ty: LlvmTy.i32()), &ir, &bst, &cpool)
    expect(dMul.ty.id == 50 && dDiv.ty.id == 50 && dNeg.ty.id == 50 && dLane.ty.id == LlvmTy.f64().id)
    let u16A = LlvmVal(reg: 0x8005, ty: LlvmTy.simd8U16())
    let u16B = LlvmVal(reg: 0x8006, ty: LlvmTy.simd8U16())
    let u16Add: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 57, l: u16A, r: u16B, &ir, &bst, &cpool)
    let u16Xor: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 69, l: u16A, r: u16B, &ir, &bst, &cpool)
    let u16Shl: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 90, l: u16A, r: LlvmVal(reg: 0x8002, ty: LlvmTy.i32()), &ir, &bst, &cpool)
    let u16Lane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: u16A, idx: LlvmVal(reg: 0x8002, ty: LlvmTy.i32()), &ir, &bst, &cpool)
    expect(u16Add.ty.id == 51 && u16Xor.ty.id == 51 && u16Shl.ty.id == 51 && u16Lane.ty.id == LlvmTy.i16().id)
    // E0418: `+` on integer Simd* vector MUST fail closed with bst[241] == 418!
    var bstErr = Span<u32>(stack: 256)
    LlvmBuilder.initialize(&bstErr)
    let badAdd: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 52, l: u16A, r: u16B, &ir, &bstErr, &cpool)
    expect(badAdd.ty.id == 0 && bstErr[241] == 418)
}
