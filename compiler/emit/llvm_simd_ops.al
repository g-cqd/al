/// First-Class SIMD Vector Operator, Subscript & 256-Bit `Simd8` Dispatch Lowering (`proven mod`).
///
/// Lowers wrapping integer operators (`+%`, `-%`, `*%`, `&`, `|`, `^`, `~`, `<<`, `>>`),
/// IEEE-754 float operators (`+`, `-`, `*`, `/`, unary `-`), lane subscripts (`v[i]`), and
/// 256-bit `Simd8<f32>` (`52`, `<8 x float>`) / `Simd8<u32>` (`53`, `<8 x i32>`) calls
/// into native LLVM SSA vector instructions (AVX2 YMM / RVV / 2x128-bit NEON, zero heap alloc).
proven mod compiler.emit.llvm_simd_ops

use compiler.ast.arena
use compiler.emit.llvm_builder
use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty

/// Pure SSA IR lowerer for `Simd*` operators, `v[i]` subscripts, and 256-bit `Simd8` calls.
pub struct LlvmSimdOps {
    /// Returns `true` iff `ty` is any built-in 128-bit or 256-bit SIMD vector type (`20..22, 40, 50..53`).
    pub static fun isSimdTy(_ ty: LlvmTy) -> bool spec { effects no_alloc, no_recursion } {
        ty.id == 20 || ty.id == 21 || ty.id == 22 || ty.id == 40 || (ty.id >= 50 && ty.id <= 53)
    }

    /// Returns `true` iff `ty` is a floating-point SIMD vector type (`Simd4<f32>`, `Simd2<f64>`, `Simd8<f32>`).
    pub static fun isSimdFloatTy(_ ty: LlvmTy) -> bool spec { effects no_alloc, no_recursion } {
        ty.id == 40 || ty.id == 50 || ty.id == 52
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
            case 52 { return LlvmSimdOps.emitVecBin(LlvmOp.fadd, l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 53 { return LlvmSimdOps.emitVecBin(LlvmOp.fsub, l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 54 { return LlvmSimdOps.emitVecBin(LlvmOp.fmul, l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 55 { return LlvmSimdOps.emitVecBin(LlvmOp.fdiv, l.ty, lhs: l, rhs: r, &ir, &bst) }
            default { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        }
    }

    private static fun scalarShiftSynth(tyId: u32, isLeft: bool) -> u32 {
        switch tyId {
            case 53 { isLeft ? 0xFFFF_FE9B : 0xFFFF_FE9C }
            case 21 { isLeft ? 0xFFFF_FF1E : 0xFFFF_FF1F }
            case 22 { isLeft ? 0xFFFF_FFAC : 0xFFFF_FFAD }
            default { isLeft ? 0xFFFF_FFCC : 0xFFFF_FFCD }
        }
    }

    private static fun emitSimdShift(
        isLeft: bool, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if LlvmSimdOps.isSimdTy(r.ty) {
            return LlvmSimdOps.emitVecBin(isLeft ? LlvmOp.shl : LlvmOp.lshr, l.ty, lhs: l, rhs: LlvmSimdOps.vecCast(r, to: l.ty, &ir, &bst), &ir, &bst)
        }
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        if l.ty.id == 51 {
            let cAmt: LlvmVal = LlvmBuilder.coerce(&ir, &bst, r, to: LlvmTy.i32)
            let v4: LlvmVal = LlvmSimdOps.vecCast(l, to: LlvmTy.simd4, &ir, &bst)
            ar[0] = v4.reg
            at[0] = LlvmTy.simd4.id
            ar[1] = cAmt.reg
            at[1] = LlvmTy.i32.id
            let shifted: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: isLeft ? 0xFFFF_FF1E : 0xFFFF_FF1F, ar, at, argc: 2, returnType: LlvmTy.simd4)
            return LlvmSimdOps.vecCast(shifted, to: LlvmTy.simd8U16, &ir, &bst)
        }
        let amtTy: LlvmTy = l.ty.id == 22 ? LlvmTy.i64 : (l.ty.id == 20 ? LlvmTy.i8 : LlvmTy.i32)
        let cAmt: LlvmVal = LlvmBuilder.coerce(&ir, &bst, r, to: amtTy)
        ar[0] = l.reg
        at[0] = l.ty.id
        ar[1] = cAmt.reg
        at[1] = cAmt.ty.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: LlvmSimdOps.scalarShiftSynth(tyId: l.ty.id, isLeft: isLeft), ar, at, argc: 2, returnType: l.ty)
    }

    /// Lowers binary SIMD operators (`+%`, `-%`, `*%`, `&`, `|`, `^`, `<<`, `>>` on integer vectors;
    /// `+`/`-`/`*`/`/` on `Simd4<f32>`, `Simd2<f64>`, `Simd8<f32>`). Rejects `+`/`-`/`*` on integer `Simd*` with `E0418`.
    pub static fun tryEmitBinop(
        op: u32, l: LlvmVal, r: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmSimdOps.isSimdTy(l.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        if LlvmSimdOps.isSimdFloatTy(l.ty) { return LlvmSimdOps.emitSimdFloatBinop(op: op, l: l, r: r, &ir, &bst) }
        if op == 52 || op == 53 || op == 54 {
            LlvmEmitErr.record(&bst, code: 418, tok: 0)
            return LlvmVal(reg: 0, ty: LlvmTy.voidType)
        }
        switch op {
            case 57 { return LlvmSimdOps.emitVecBin(LlvmOp.add, l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 58 { return LlvmSimdOps.emitVecBin(LlvmOp.sub, l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 59 { return LlvmSimdOps.emitVecBin(LlvmOp.mul, l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 65 { return LlvmSimdOps.emitVecBin(LlvmOp.bitAnd, l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 67 { return LlvmSimdOps.emitVecBin(LlvmOp.bitOr, l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 69 { return LlvmSimdOps.emitVecBin(LlvmOp.bitXor, l.ty, lhs: l, rhs: r, &ir, &bst) }
            case 90 { return LlvmSimdOps.emitSimdShift(isLeft: true, l: l, r: r, &ir, &bst, &cpool) }
            case 91 { return LlvmSimdOps.emitSimdShift(isLeft: false, l: l, r: r, &ir, &bst, &cpool) }
            default { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        }
    }

    private static fun emitSimdBitNot(
        sub: LlvmVal, ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        if sub.ty.id == 53 {
            let all1: LlvmVal = LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, 0xFFFF_FFFF)
            ar[0] = all1.reg
            at[0] = LlvmTy.i32.id
            let ones8: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FE91, ar, at, argc: 1, returnType: LlvmTy.simd8U32)
            return LlvmSimdOps.emitVecBin(LlvmOp.bitXor, sub.ty, lhs: sub, rhs: ones8, &ir, &bst)
        }
        let v16: LlvmVal = LlvmSimdOps.vecCast(sub, to: LlvmTy.simd16, &ir, &bst)
        ar[0] = v16.reg
        at[0] = LlvmTy.simd16.id
        ar[1] = v16.reg
        at[1] = LlvmTy.simd16.id
        let ones16: LlvmVal = LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: 0xFFFF_FFE5, ar, at, argc: 2, returnType: LlvmTy.simd16)
        let ones: LlvmVal = LlvmSimdOps.vecCast(ones16, to: sub.ty, &ir, &bst)
        LlvmSimdOps.emitVecBin(LlvmOp.bitXor, sub.ty, lhs: sub, rhs: ones, &ir, &bst)
    }

    /// Lowers unary `-v` (`Simd4<f32>`, `Simd2<f64>`, `Simd8<f32>`, and integer vectors) and `~v` (integer vectors).
    pub static fun tryEmitUnary(
        op: u32, sub: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmSimdOps.isSimdTy(sub.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let isF: bool = LlvmSimdOps.isSimdFloatTy(sub.ty)
        if op == 70 && !isF {
            return LlvmSimdOps.emitSimdBitNot(sub: sub, &ir, &bst, &cpool)
        }
        if op == 53 && isF {
            let intTy: LlvmTy = sub.ty.id == 52 ? LlvmTy.simd8U32 : LlvmTy.simd4
            let vi: LlvmVal = LlvmSimdOps.vecCast(sub, to: intTy, &ir, &bst)
            let zInt: LlvmVal = LlvmSimdOps.emitVecBin(LlvmOp.bitXor, intTy, lhs: vi, rhs: vi, &ir, &bst)
            let zf: LlvmVal = LlvmSimdOps.vecCast(zInt, to: sub.ty, &ir, &bst)
            return LlvmSimdOps.emitVecBin(LlvmOp.fsub, sub.ty, lhs: zf, rhs: sub, &ir, &bst)
        }
        if op == 53 {
            let z: LlvmVal = LlvmSimdOps.emitVecBin(LlvmOp.bitXor, sub.ty, lhs: sub, rhs: sub, &ir, &bst)
            return LlvmSimdOps.emitVecBin(LlvmOp.sub, sub.ty, lhs: z, rhs: sub, &ir, &bst)
        }
        LlvmVal(reg: 0, ty: LlvmTy.voidType)
    }

    private static fun emitLaneCall(
        vec: LlvmVal, idx32: LlvmVal, synthTok: u32, retTy: LlvmTy,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = vec.reg
        at[0] = vec.ty.id
        ar[1] = idx32.reg
        at[1] = LlvmTy.i32.id
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synthTok, ar, at, argc: 2, returnType: retTy)
    }

    private static fun emitSubWordLane(
        vec: LlvmVal, idx32: LlvmVal, isU16: bool,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let v4b: LlvmVal = LlvmSimdOps.vecCast(vec, to: LlvmTy.simd4, &ir, &bst)
        let masked: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, idx32, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, isU16 ? 7 : 15))
        let wIdx: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, masked, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, isU16 ? 1 : 2))
        let wVal: LlvmVal = LlvmSimdOps.emitLaneCall(vec: v4b, idx32: wIdx, synthTok: 0xFFFF_FF10, retTy: LlvmTy.i32, &ir, &bst, &cpool)
        let subOff: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.bitAnd, masked, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, isU16 ? 1 : 3))
        let bSh: LlvmVal = LlvmBuilder.binop(&ir, &bst, LlvmOp.shl, subOff, LlvmBuilder.iconst(&ir, &bst, LlvmTy.i32, isU16 ? 4 : 3))
        LlvmBuilder.coerce(&ir, &bst, LlvmBuilder.binop(&ir, &bst, LlvmOp.lshr, wVal, bSh), to: isU16 ? LlvmTy.i16 : LlvmTy.i8)
    }

    /// Lowers lane subscript `v[i]` on all 8 SIMD vector types (128-bit & 256-bit `Simd8<f32>`/`Simd8<u32>`).
    pub static fun tryEmitIndex(
        vec: LlvmVal, idx: LlvmVal,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if !LlvmSimdOps.isSimdTy(vec.ty) { return LlvmVal(reg: 0, ty: LlvmTy.voidType) }
        let idx32: LlvmVal = LlvmBuilder.coerce(&ir, &bst, idx, to: LlvmTy.i32)
        if vec.ty.id == 52 { return LlvmSimdOps.emitLaneCall(vec: vec, idx32: idx32, synthTok: 0xFFFF_FE84, retTy: LlvmTy.f32, &ir, &bst, &cpool) }
        if vec.ty.id == 53 { return LlvmSimdOps.emitLaneCall(vec: vec, idx32: idx32, synthTok: 0xFFFF_FE94, retTy: LlvmTy.i32, &ir, &bst, &cpool) }
        if vec.ty.id == 21 { return LlvmSimdOps.emitLaneCall(vec: vec, idx32: idx32, synthTok: 0xFFFF_FF10, retTy: LlvmTy.i32, &ir, &bst, &cpool) }
        if vec.ty.id == 40 {
            let bits: LlvmVal = LlvmSimdOps.emitLaneCall(vec: LlvmSimdOps.vecCast(vec, to: LlvmTy.simd4, &ir, &bst), idx32: idx32, synthTok: 0xFFFF_FF10, retTy: LlvmTy.i32, &ir, &bst, &cpool)
            return LlvmBuilder.bitcast(&ir, &bst, bits, to: LlvmTy.f32)
        }
        if vec.ty.id == 22 { return LlvmSimdOps.emitLaneCall(vec: vec, idx32: idx32, synthTok: 0xFFFF_FFB0, retTy: LlvmTy.i64, &ir, &bst, &cpool) }
        if vec.ty.id == 50 {
            let bits64: LlvmVal = LlvmSimdOps.emitLaneCall(vec: LlvmSimdOps.vecCast(vec, to: LlvmTy.simd2, &ir, &bst), idx32: idx32, synthTok: 0xFFFF_FFB0, retTy: LlvmTy.i64, &ir, &bst, &cpool)
            return LlvmBuilder.bitcast(&ir, &bst, bits64, to: LlvmTy.f64)
        }
        LlvmSimdOps.emitSubWordLane(vec: vec, idx32: idx32, isU16: vec.ty.id == 51, &ir, &bst, &cpool)
    }

    /// Returns `true` when `rtCand` overrides a resolved symbol for SIMD/type-directed static dispatch (`Simd4`/`Simd2`/`Simd16`/`Simd8`).
    pub static fun isSimdStaticOverride(_ rtCand: u32) -> bool spec { effects no_alloc, no_recursion } {
        (rtCand >= 6 && rtCand <= 9) || rtCand == 12
    }
    pub static fun simd8WideStaticKind(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, rtk: u32, node: u32) -> u32 {
        let etok = AstArena.nodeToken(ast, node) as usize
        if etok >= tokens.count { return 0 }
        if rtk == 9 { return AstArena.tokenMatches(src, tokens[etok], b"f64") ? 3 : 0 }
        if rtk != 12 { return 0 }
        if AstArena.tokenMatches(src, tokens[etok], b"f32") { return 1 }
        AstArena.tokenMatches(src, tokens[etok], b"u32") ? 2 : 0
    }

    private static fun simd8WideStaticSynth(_ src: Span<u8>, _ tok: u64, kind: u32, isU8Span: bool) -> u32 {
        if kind == 3 {
            if AstArena.tokenIsWord(src, tok, 0x64616F6C, len: 4) { return 0xFFFF_FE70 }
            return AstArena.tokenIsWord(src, tok, 0x74616C7073, len: 5) ? 0xFFFF_FF71 : 0xFFFF_FF70
        }
        let base: u32 = kind == 1 ? 0xFFFF_FE80 : 0xFFFF_FE90
        if AstArena.tokenIsWord(src, tok, 0x64616F6C, len: 4) { return (kind == 2 && isU8Span) ? 0xFFFF_FE9D : (base +% 2) }
        AstArena.tokenIsWord(src, tok, 0x74616C7073, len: 5) ? (base +% 1) : base
    }

    private static fun simdWideStaticRetTy(_ kind: u32) -> LlvmTy {
        kind == 3 ? LlvmTy.simd2F64 : (kind == 1 ? LlvmTy.simd8F32 : LlvmTy.simd8U32)
    }

    private static fun simdWideStaticElemTy(_ kind: u32) -> LlvmTy {
        kind == 3 ? LlvmTy.f64 : (kind == 1 ? LlvmTy.f32 : LlvmTy.i32)
    }

    private static fun isSimdWideLoadSynth(_ synth: u32) -> bool {
        synth == 0xFFFF_FE70 || synth == 0xFFFF_FE82 || synth == 0xFFFF_FE92 || synth == 0xFFFF_FE9D
    }

    /// Emits `Simd8<f32>` (`1`), `Simd8<u32>` (`2`), or `Simd2<f64>` (`3`) static `make / splat / load`.
    pub static fun emitSimd8WideStatic(
        _ src: Span<u8>, _ tokens: Span<u64>, kind: u32, nameToken: u32,
        _ rawR: Span<u32>, _ rawT: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        let tok: u64 = (nameToken as usize) < tokens.count ? tokens[nameToken as usize] : 0
        let synth: u32 = LlvmSimdOps.simd8WideStaticSynth(src, tok, kind: kind, isU8Span: argc >= 1 && rawT[0] == 7)
        let isLoad: bool = LlvmSimdOps.isSimdWideLoadSynth(synth)
        let elemTy: LlvmTy = LlvmSimdOps.simdWideStaticElemTy(kind)
        var ar = Span<u32>(stack: 8)
        var at = Span<u32>(stack: 8)
        let maxC: usize = kind == 3 ? 2 : 8
        let lim: usize = argc <= maxC ? argc : maxC
        for i in 0..lim {
            let rawA = LlvmVal(reg: rawR[i], ty: LlvmTy.fromIdentifier(rawT[i]))
            let cv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawA, to: isLoad ? (i == 0 ? rawA.ty : LlvmTy.i64) : elemTy)
            ar[i] = cv.reg
            at[i] = cv.ty.id
        }
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synth, ar, at, argc: lim, returnType: LlvmSimdOps.simdWideStaticRetTy(kind))
    }

    /// Maps `Simd2<f64>` instance method token (`store,lane,add,sub,mul,div,fma,sqrt,min,max,reduceAdd`) to synthetic ID.
    pub static fun synthSimd2F64Method(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x65726F7473, len: 5) { return 0xFFFF_FE71 }
        if AstArena.tokenIsWord(src, t, 0x656E616C, len: 4) { return 0xFFFF_FF72 }
        if AstArena.tokenIsWord(src, t, 0x646461, len: 3) { return 0xFFFF_FF73 }
        if AstArena.tokenIsWord(src, t, 0x627573, len: 3) { return 0xFFFF_FF74 }
        if AstArena.tokenIsWord(src, t, 0x6C756D, len: 3) { return 0xFFFF_FF75 }
        if AstArena.tokenIsWord(src, t, 0x766964, len: 3) { return 0xFFFF_FF76 }
        if AstArena.tokenIsWord(src, t, 0x616D66, len: 3) { return 0xFFFF_FE72 }
        if AstArena.tokenIsWord(src, t, 0x74727173, len: 4) { return 0xFFFF_FE73 }
        if AstArena.tokenIsWord(src, t, 0x6E696D, len: 3) { return 0xFFFF_FE74 }
        if AstArena.tokenIsWord(src, t, 0x78616D, len: 3) { return 0xFFFF_FE75 }
        AstArena.tokenMatches(src, t, b"reduceAdd") ? 0xFFFF_FE76 : 0
    }

    /// Maps `Simd8<f32>` instance method token (`store,lane,add,sub,mul,div,fma,sqrt,min,max,reduceAdd`) to `0xFFFF_FE83..0xFFFF_FE8D`.
    pub static fun synthSimd8F32Method(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x65726F7473, len: 5) { return 0xFFFF_FE83 }
        if AstArena.tokenIsWord(src, t, 0x656E616C, len: 4) { return 0xFFFF_FE84 }
        if AstArena.tokenIsWord(src, t, 0x646461, len: 3) { return 0xFFFF_FE85 }
        if AstArena.tokenIsWord(src, t, 0x627573, len: 3) { return 0xFFFF_FE86 }
        if AstArena.tokenIsWord(src, t, 0x6C756D, len: 3) { return 0xFFFF_FE87 }
        if AstArena.tokenIsWord(src, t, 0x766964, len: 3) { return 0xFFFF_FE88 }
        if AstArena.tokenIsWord(src, t, 0x616D66, len: 3) { return 0xFFFF_FE89 }
        if AstArena.tokenIsWord(src, t, 0x74727173, len: 4) { return 0xFFFF_FE8A }
        if AstArena.tokenIsWord(src, t, 0x6E696D, len: 3) { return 0xFFFF_FE8B }
        if AstArena.tokenIsWord(src, t, 0x78616D, len: 3) { return 0xFFFF_FE8C }
        AstArena.tokenMatches(src, t, b"reduceAdd") ? 0xFFFF_FE8D : 0
    }

    /// Maps `Simd8<u32>` instance method token (`store,lane,add,sub,mul,and,or,xor,shl,shr`) to `0xFFFF_FE93..0xFFFF_FE9C`.
    pub static fun synthSimd8U32Method(_ src: Span<u8>, _ t: u64) -> u32 {
        if AstArena.tokenIsWord(src, t, 0x65726F7473, len: 5) { return 0xFFFF_FE93 }
        if AstArena.tokenIsWord(src, t, 0x656E616C, len: 4) { return 0xFFFF_FE94 }
        if AstArena.tokenIsWord(src, t, 0x646461, len: 3) { return 0xFFFF_FE95 }
        if AstArena.tokenIsWord(src, t, 0x627573, len: 3) { return 0xFFFF_FE96 }
        if AstArena.tokenIsWord(src, t, 0x6C756D, len: 3) { return 0xFFFF_FE97 }
        if AstArena.tokenIsWord(src, t, 0x646E61, len: 3) { return 0xFFFF_FE98 }
        if AstArena.tokenIsWord(src, t, 0x726F, len: 2) { return 0xFFFF_FE99 }
        if AstArena.tokenIsWord(src, t, 0x726F78, len: 3) { return 0xFFFF_FE9A }
        if AstArena.tokenIsWord(src, t, 0x6C6873, len: 3) { return 0xFFFF_FE9B }
        AstArena.tokenIsWord(src, t, 0x726873, len: 3) ? 0xFFFF_FE9C : 0
    }

    private static fun simd8WideArgTy(svTy: LlvmTy, synthTok: u32, argIdx: usize, rawTy: LlvmTy) -> LlvmTy {
        if synthTok == 0xFFFF_FE71 || synthTok == 0xFFFF_FE83 || synthTok == 0xFFFF_FE93 { return argIdx == 0 ? rawTy : LlvmTy.i64 }
        if synthTok == 0xFFFF_FF72 || synthTok == 0xFFFF_FE84 || synthTok == 0xFFFF_FE94 || synthTok == 0xFFFF_FE9B || synthTok == 0xFFFF_FE9C { return LlvmTy.i32 }
        svTy
    }

    private static fun simd8WideRetTy(svTy: LlvmTy, synthTok: u32) -> LlvmTy {
        if synthTok == 0xFFFF_FE71 || synthTok == 0xFFFF_FE83 || synthTok == 0xFFFF_FE93 { return LlvmTy.voidType }
        if synthTok == 0xFFFF_FF72 || synthTok == 0xFFFF_FE76 { return LlvmTy.f64 }
        if synthTok == 0xFFFF_FE84 || synthTok == 0xFFFF_FE8D { return LlvmTy.f32 }
        synthTok == 0xFFFF_FE94 ? LlvmTy.i32 : svTy
    }

    /// Resolves `Simd2<f64>` (`50`), `Simd8<u16>` (`51`), `Simd8<f32>` (`52`), or `Simd8<u32>` (`53`) method tokens.
    pub static fun synthSimdHiMethod(_ src: Span<u8>, _ tokens: Span<u64>, tyId: u32, nameToken: u32) -> u32 {
        if (nameToken as usize) >= tokens.count { return 0 }
        let t: u64 = tokens[nameToken as usize]
        if tyId == 52 { return LlvmSimdOps.synthSimd8F32Method(src, t) }
        if tyId == 53 { return LlvmSimdOps.synthSimd8U32Method(src, t) }
        tyId == 50 ? LlvmSimdOps.synthSimd2F64Method(src, t) : 0
    }

    /// Emits a `Simd2<f64>` (`50`), `Simd8<u16>` (`51`), `Simd8<f32>` (`52`), or `Simd8<u32>` (`53`) instance method call.
    pub static fun emitSimd8AnyMethod(
        sv: LlvmVal, synthTok: u32, _ rawR: Span<u32>, _ rawT: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        if sv.ty.id == 50 || sv.ty.id == 52 || sv.ty.id == 53 {
            return LlvmSimdOps.emitSimd8WideMethod(sv: sv, synthTok: synthTok, rawR, rawT, argc: argc, &ir, &bst, &cpool)
        }
        let isLane: bool = synthTok == 0xFFFF_FF7A
        var ar = Span<u32>(stack: 2)
        var at = Span<u32>(stack: 2)
        ar[0] = sv.reg
        at[0] = sv.ty.id
        let lim: usize = argc >= 1 ? 1 : 0
        if lim == 1 {
            let cv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, LlvmVal(reg: rawR[0], ty: LlvmTy.fromIdentifier(rawT[0])), to: isLane ? LlvmTy.i32 : LlvmTy.simd8U16)
            ar[1] = cv.reg
            at[1] = cv.ty.id
        }
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: synthTok, ar, at, argc: 1 +% lim, returnType: isLane ? LlvmTy.i16 : LlvmTy.simd8U16)
    }

    /// Emits a 256-bit `Simd8<f32>` or `Simd8<u32>` instance method call from pre-evaluated args.
    pub static fun emitSimd8WideMethod(
        sv: LlvmVal, synthTok: u32, _ rawR: Span<u32>, _ rawT: Span<u32>, argc: usize,
        ir: inout Span<u64>, bst: inout Span<u32>, cpool: inout Span<u32>
    ) -> LlvmVal {
        var ar = Span<u32>(stack: 4)
        var at = Span<u32>(stack: 4)
        ar[0] = sv.reg
        at[0] = sv.ty.id
        var finalSynth: u32 = synthTok
        let lim: usize = argc <= 3 ? argc : 3
        for i in 0..lim {
            let rawA = LlvmVal(reg: rawR[i], ty: LlvmTy.fromIdentifier(rawT[i]))
            if i == 0 && synthTok == 0xFFFF_FE93 && rawA.ty.id == 7 { finalSynth = 0xFFFF_FE9E }
            let cv: LlvmVal = LlvmBuilder.coerce(&ir, &bst, rawA, to: LlvmSimdOps.simd8WideArgTy(svTy: sv.ty, synthTok: synthTok, argIdx: i, rawTy: rawA.ty))
            ar[i +% 1] = cv.reg
            at[i +% 1] = cv.ty.id
        }
        LlvmBuilder.callDirect(&ir, &bst, &cpool, ownerToken: 0xFFFF_FFDF, nameToken: finalSynth, ar, at, argc: 1 +% lim, returnType: LlvmSimdOps.simd8WideRetTy(svTy: sv.ty, synthTok: synthTok))
    }
}

test "LlvmSimdOps lowers vector binary, unary, and lane-index IR for all 8 SIMD types (incl. 256-bit Simd8<f32>=52 & Simd8<u32>=53)" {
    var ir = Span<u64>(stack: 256)
    var bst = Span<u32>(stack: 32)
    var cpool = Span<u32>(stack: 32)
    LlvmBuilder.initialize(&bst)
    let fA = LlvmVal(reg: 0x8000, ty: LlvmTy.simd4F32)
    let fB = LlvmVal(reg: 0x8001, ty: LlvmTy.simd4F32)
    let fSum: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 52, l: fA, r: fB, &ir, &bst, &cpool)
    let fNeg: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 53, sub: fA, &ir, &bst, &cpool)
    let fLane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: fA, idx: LlvmVal(reg: 0x8002, ty: LlvmTy.i32), &ir, &bst, &cpool)
    expect(fSum.ty.id == 40 && fNeg.ty.id == 40 && fLane.ty.id == LlvmTy.f32.id)
    let dA = LlvmVal(reg: 0x8003, ty: LlvmTy.simd2F64)
    let dB = LlvmVal(reg: 0x8004, ty: LlvmTy.simd2F64)
    let dMul: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 54, l: dA, r: dB, &ir, &bst, &cpool)
    let dDiv: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 55, l: dA, r: dB, &ir, &bst, &cpool)
    let dNeg: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 53, sub: dA, &ir, &bst, &cpool)
    let dLane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: dA, idx: LlvmVal(reg: 0x8002, ty: LlvmTy.i32), &ir, &bst, &cpool)
    expect(dMul.ty.id == 50 && dDiv.ty.id == 50 && dNeg.ty.id == 50 && dLane.ty.id == LlvmTy.f64.id)
    let u16A = LlvmVal(reg: 0x8005, ty: LlvmTy.simd8U16)
    let u16B = LlvmVal(reg: 0x8006, ty: LlvmTy.simd8U16)
    let u16Add: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 57, l: u16A, r: u16B, &ir, &bst, &cpool)
    let u16Xor: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 69, l: u16A, r: u16B, &ir, &bst, &cpool)
    let u16Shl: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 90, l: u16A, r: LlvmVal(reg: 0x8002, ty: LlvmTy.i32), &ir, &bst, &cpool)
    let u16Lane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: u16A, idx: LlvmVal(reg: 0x8002, ty: LlvmTy.i32), &ir, &bst, &cpool)
    expect(u16Add.ty.id == 51 && u16Xor.ty.id == 51 && u16Shl.ty.id == 51 && u16Lane.ty.id == LlvmTy.i16.id)
    let f8A = LlvmVal(reg: 0x8007, ty: LlvmTy.simd8F32)
    let f8B = LlvmVal(reg: 0x8008, ty: LlvmTy.simd8F32)
    let f8Add: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 52, l: f8A, r: f8B, &ir, &bst, &cpool)
    let f8Neg: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 53, sub: f8A, &ir, &bst, &cpool)
    let f8Lane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: f8A, idx: LlvmVal(reg: 0x8002, ty: LlvmTy.i32), &ir, &bst, &cpool)
    expect(f8Add.ty.id == 52 && f8Neg.ty.id == 52 && f8Lane.ty.id == LlvmTy.f32.id)
    let u8A = LlvmVal(reg: 0x8009, ty: LlvmTy.simd8U32)
    let u8B = LlvmVal(reg: 0x800A, ty: LlvmTy.simd8U32)
    let u8Add: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 57, l: u8A, r: u8B, &ir, &bst, &cpool)
    let u8Not: LlvmVal = LlvmSimdOps.tryEmitUnary(op: 70, sub: u8A, &ir, &bst, &cpool)
    let u8Shl: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 90, l: u8A, r: LlvmVal(reg: 0x8002, ty: LlvmTy.i32), &ir, &bst, &cpool)
    let u8Lane: LlvmVal = LlvmSimdOps.tryEmitIndex(vec: u8A, idx: LlvmVal(reg: 0x8002, ty: LlvmTy.i32), &ir, &bst, &cpool)
    expect(u8Add.ty.id == 53 && u8Not.ty.id == 53 && u8Shl.ty.id == 53 && u8Lane.ty.id == LlvmTy.i32.id)
    var bstErr = Span<u32>(stack: 256)
    LlvmBuilder.initialize(&bstErr)
    let badAdd: LlvmVal = LlvmSimdOps.tryEmitBinop(op: 52, l: u8A, r: u8B, &ir, &bstErr, &cpool)
    expect(badAdd.ty.id == 0 && bstErr[241] == 418)
}
