/// First-Class SIMD Vector Operator & Lane-Subscript LLVM IR Lowering (`proven mod`).
///
/// Lowers arithmetic (`+`/`+%`, `-`/`-%`, `*`/`*%`, `/`), bitwise (`&`, `|`, `^`, `~`),
/// shift (`<<`, `>>`), unary negation (`-v`), and lane subscript (`v[i]`) directly on
/// `Simd16<u8>`, `Simd4<u32>`, `Simd2<u64>`, and `Simd4<f32>` into native LLVM SSA vector
/// instructions and verified SIMD lane/shift intrinsics with C-API & `emit-llvm` parity.
proven mod compiler.emit.llvm_simd_ops

use compiler.emit.llvm_builder
use compiler.emit.llvm_ir_ty

/// Stateless SIMD vector operator & subscript IR emitter.
pub struct LlvmSimdOps {
    /// Returns `true` iff `ty` is any built-in 128-bit SIMD vector type (`Simd16`, `Simd4`, `Simd2`, `Simd4F32`).
    pub static fun isSimdTy(_ ty: LlvmTy) -> bool {
        ty.id == 20 || ty.id == 21 || ty.id == 22 || ty.id == 40
    }

    private static fun emitVecBin(
        _ op: LlvmOp, _ ty: LlvmTy, lhs: LlvmVal, rhs: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        let r: u32 = LlvmBuilder.nextVirtualRegister(&bst)
        LlvmBuilder.push(&ir, &bst, op, ty, dst: r, lhs: lhs.reg, rhs: rhs.reg, aux: 0)
        LlvmVal(reg: r, ty: ty)
    }

    private static fun vecCast(
        _ v: LlvmVal, to dstTy: LlvmTy, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        v.ty.id == dstTy.id ? v : LlvmBuilder.bitcast(&ir, &bst, v, to: dstTy)
    }

    private static fun emitSimdFloatBinop(
        op: u32, l: LlvmVal, r: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if r.ty.id != 40 { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        switch op {
            case 52 { return LlvmSimdOps.emitVecBin(LlvmOp.fadd(), LlvmTy.simd4F32(), lhs: l, rhs: r, &ir, &bst) }
            case 53 { return LlvmSimdOps.emitVecBin(LlvmOp.fsub(), LlvmTy.simd4F32(), lhs: l, rhs: r, &ir, &bst) }
            case 54 { return LlvmSimdOps.emitVecBin(LlvmOp.fmul(), LlvmTy.simd4F32(), lhs: l, rhs: r, &ir, &bst) }
            case 55 { return LlvmSimdOps.emitVecBin(LlvmOp.fdiv(), LlvmTy.simd4F32(), lhs: l, rhs: r, &ir, &bst) }
            default { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        }
    }

    private static fun emitSimdShift(
        isLeft: bool, vec: LlvmVal, amt: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let amtTy: LlvmTy = vec.ty.id == 22 ? LlvmTy.i64() : (vec.ty.id == 20 ? LlvmTy.i8() : LlvmTy.i32())
        let cAmt: LlvmVal = LlvmBuilder.coerce(&ir, &bst, amt, to: amtTy)
        let synth: u32 = vec.ty.id == 21
            ? (isLeft ? 0xFFFF_FF1E : 0xFFFF_FF1F)
            : (vec.ty.id == 22 ? (isLeft ? 0xFFFF_FFAC : 0xFFFF_FFAD) : (isLeft ? 0xFFFF_FFCC : 0xFFFF_FFCD))
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = vec.reg
        at[0] = vec.ty.id
        ar[1] = cAmt.reg
        at[1] = cAmt.ty.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synth, ar, at, argc: 2, returnType: vec.ty)
    }

    private static fun emitSimdIntBinop(
        op: u32, l: LlvmVal, r: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>
    ) -> LlvmVal {
        if r.ty.id != l.ty.id { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        switch op {
            case 52, 57 { return LlvmSimdOps.emitVecBin(LlvmOp.add(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 53, 58 { return LlvmSimdOps.emitVecBin(LlvmOp.sub(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 54, 59 { return LlvmSimdOps.emitVecBin(LlvmOp.mul(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 65 { return LlvmSimdOps.emitVecBin(LlvmOp.bitAnd(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 67 { return LlvmSimdOps.emitVecBin(LlvmOp.bitOr(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 69 { return LlvmSimdOps.emitVecBin(LlvmOp.bitXor(), l.ty, lhs: l, rhs: r, &ir, &bst) }
            default { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        }
    }

    /// Lowers a binary operator on SIMD vectors (`+%`/`-%`/`*%`/`&`/`|`/`^`/`<<`/`>>` on integer vectors,
    /// `+`/`-`/`*`/`/` on `Simd4<f32>`). Returns void when `l` is not a SIMD vector or `op` is unsupported.
    pub static fun tryEmitBinop(
        op: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmSimdOps.isSimdTy(l.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        if l.ty.id == 40 { return LlvmSimdOps.emitSimdFloatBinop(op: op, l: l, r: r, &ir, &bst) }
        if op == 90 || op == 91 { return LlvmSimdOps.emitSimdShift(isLeft: op == 90, vec: l, amt: r, &ir, &bst, &cpool) }
        LlvmSimdOps.emitSimdIntBinop(op: op, l: l, r: r, &ir, &bst)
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

    /// Lowers unary `-v` (`Simd4<f32>` and integer vectors) and `~v` (integer vectors).
    pub static fun tryEmitUnary(
        op: u32, sub: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmSimdOps.isSimdTy(sub.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        if op == 70 && sub.ty.id != 40 {
            return LlvmSimdOps.emitSimdBitNot(sub: sub, &ir, &bst, &cpool)
        }
        if op == 53 && sub.ty.id == 40 {
            let vi: LlvmVal = LlvmSimdOps.vecCast(sub, to: LlvmTy.simd4(), &ir, &bst)
            let z32: LlvmVal = LlvmSimdOps.emitVecBin(LlvmOp.bitXor(), LlvmTy.simd4(), lhs: vi, rhs: vi, &ir, &bst)
            let zf: LlvmVal = LlvmSimdOps.vecCast(z32, to: LlvmTy.simd4F32(), &ir, &bst)
            return LlvmSimdOps.emitVecBin(LlvmOp.fsub(), LlvmTy.simd4F32(), lhs: zf, rhs: sub, &ir, &bst)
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

    /// Lowers lane subscript `v[i]` on `Simd4<u32>`, `Simd4<f32>`, `Simd2<u64>`, and `Simd16<u8>`.
    pub static fun tryEmitIndex(
        vec: LlvmVal, idx: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmSimdOps.isSimdTy(vec.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType()) }
        let idx32: LlvmVal = LlvmBuilder.coerce(&ir, &bst, idx, to: LlvmTy.i32())
        if vec.ty.id == 21 {
            return LlvmSimdOps.emitSimd4LaneCall(vec4: vec, idx32: idx32, &ir, &bst, &cpool)
        }
        if vec.ty.id == 40 {
            let v4: LlvmVal = LlvmSimdOps.vecCast(vec, to: LlvmTy.simd4(), &ir, &bst)
            let bits: LlvmVal = LlvmSimdOps.emitSimd4LaneCall(vec4: v4, idx32: idx32, &ir, &bst, &cpool)
            return LlvmBuilder.bitcast(&ir, &bst, bits, to: LlvmTy.f32())
        }
        if vec.ty.id == 22 {
            var ar = Span<u32>(stack: 2)
            var at = Span<u32>(stack: 2)
            ar[0] = vec.reg
            at[0] = LlvmTy.simd2().id
            ar[1] = idx32.reg
            at[1] = LlvmTy.i32().id
            return LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FFB0, ar, at, argc: 2, returnType: LlvmTy.i64())
        }
        let v4b: LlvmVal = LlvmSimdOps.vecCast(vec, to: LlvmTy.simd4(), &ir, &bst)
        let m15: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), idx32, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 15))
        let wIdx: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), m15, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 2))
        let wVal: LlvmVal = LlvmSimdOps.emitSimd4LaneCall(vec4: v4b, idx32: wIdx, &ir, &bst, &cpool)
        let bOff: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd(), m15, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 3))
        let bSh: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.shl(), bOff, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 3))
        let shifted: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr(), wVal, bSh)
        LlvmBuilder.coerce(&ir, &bst, shifted, to: LlvmTy.i8())
    }
}

test "LlvmSimdOps lowers vector binary, unary, and lane-index IR with exact SIMD types" {
    var ir = Span<u64>(stack: 128)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let fA = LlvmVal(reg: 0x8000, ty: LlvmTy.simd4F32())
    let fB = LlvmVal(reg: 0x8001, ty: LlvmTy.simd4F32())
    let fSum: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 52, l: fA, r: fB, &ir, &bst, &cpool)
    let fNeg: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 53, sub: fA, &ir, &bst, &cpool)
    let fLane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: fA, idx: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 1), &ir, &bst, &cpool)
    expect(fSum.ty.id == LlvmTy.simd4F32().id && fNeg.ty.id == LlvmTy.simd4F32().id && fLane.ty.id == LlvmTy.f32().id)
    let uA = LlvmVal(reg: 0x8002, ty: LlvmTy.simd4())
    let uB = LlvmVal(reg: 0x8003, ty: LlvmTy.simd4())
    let uMul: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 59, l: uA, r: uB, &ir, &bst, &cpool)
    let uNot: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 70, sub: uA, &ir, &bst, &cpool)
    let uLane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: uA, idx: LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32(), 2), &ir, &bst, &cpool)
    expect(uMul.ty.id == LlvmTy.simd4().id && uNot.ty.id == LlvmTy.simd4().id && uLane.ty.id == LlvmTy.i32().id)
}
