/// Core SSA builder state, instruction push, constants, and type coercion for [[LlvmBuilder]].
proven mod compiler.emit.llvm_builder_core

use compiler.emit.llvm_emit_err
use compiler.emit.llvm_ir_ty

pub struct LlvmBuilderCore {
    private static fun initializeExtSlots(bst: inout Span<u32>) {
        if bst.count >= 78 {
            bst[75] = 0
            bst[76] = 0
            bst[77] = 0
        }
        if bst.count >= 82 {
            bst[81] = 0
        }
        if bst.count >= 184 {
            bst[82] = 0
            bst[83] = 0
            bst[180] = 0
            bst[181] = 0
            bst[182] = 0xFFFF_FFFF
        }
        if bst.count >= 256 {
            bst[184] = 0
            bst[200] = 0
            bst[210] = 0
            bst[211] = 0
            bst[212] = 0
            bst[213] = 0
            bst[214] = 0
            bst[215] = 0
            bst[232] = 0
            bst[233] = 0
            bst[234] = 0
            bst[235] = 0
            bst[236] = 0
            bst[237] = 0
            bst[238] = 0
            bst[239] = 0
            bst[240] = 0
            LlvmEmitErr.reset(&bst)
        }
    }

    pub static fun initialize(bst: inout Span<u32>) {
        if bst.count < 8 {
            return
        }
        bst[0] = 0
        bst[1] = 1
        bst[2] = 0
        bst[3] = 0
        bst[4] = 0
        bst[5] = 0
        bst[6] = 0
        bst[7] = 0
        if bst.count >= 22 {
            bst[21] = 0xFFFF_FFFF
        }
        if bst.count >= 23 {
            bst[22] = 0
        }
        if bst.count >= 28 {
            bst[27] = 0
        }
        if bst.count >= 33 {
            bst[32] = 0
        }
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
        if bst.count >= 32 {
            bst[31] = 0
        }
        LlvmBuilderCore.initializeExtSlots(&bst)
    }

    pub static fun maxInlineConst() -> u64 spec { effects no_alloc, no_recursion } { 16_383 }
    pub static fun maxVirtualRegs() -> u32 spec { effects no_alloc, no_recursion } { 32_767 }

    pub static fun hasRoom(_ ir: Span<u64>, _ bst: Span<u32>, insts: usize) -> bool {
        bst.count >= 1 && ((bst[0] as usize) +% insts) *% 2 <= ir.count
    }

    pub static fun nextVirtualRegister(bst: inout Span<u32>) -> u32 {
        let r: u32 = bst[1]
        bst[1] = r +% 1
        r
    }
    pub static fun nextLabel(bst: inout Span<u32>) -> u32 {
        let l: u32 = bst[2]
        bst[2] = l +% 1
        l
    }

    pub static fun push(
        ir: inout Span<u64>, bst: inout Span<u32>,
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64
    ) {
        let n = bst[0] as usize
        let base: usize = n *% 2
        if base +% 1 >= ir.count {
            return
        }
        ir[base] = LlvmInstPack.packW0(op, ty, dst: dst, lhs: lhs, rhs: rhs)
        ir[base +% 1] = aux
        bst[0] = (n +% 1) as u32
    }

    /// Emits a typed integer constant (`i1`..`i64`); packs `0..16383` inline (`0xC000 | val`) with ZERO IR instructions.
    pub static fun iconst(ir: inout Span<u64>, bst: inout Span<u32>, _ ty: LlvmTy, _ val: u64) -> LlvmVal {
        let bits: u32 = LlvmTy.intBits(ty)
        let eff: u64 = bits == 1 ? (val != 0 ? 1 : 0)
            : (bits == 8 ? (val & 0xFF)
            : (bits == 16 ? (val & 0xFFFF)
            : (bits == 32 ? (val & 0xFFFF_FFFF) : val)))
        if bits > 0 && eff < 16384 {
            return LlvmVal(reg: 0xC000 | (eff as u32), ty: ty)
        }
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.iconst, ty, dst: r, lhs: 0, rhs: 0, aux: eff)
        LlvmVal(reg: r, ty: ty)
    }

    /// Returns a direct SSA handle to function parameter `%p<param_idx>` (`0x8000 | idx`) — ZERO `alloca`/`store`/`load`!
    pub static fun parameterSSA(parameterIndex: u32, _ ty: LlvmTy) -> LlvmVal {
        LlvmVal(reg: 0x8000 | (parameterIndex & 0x3FFF), ty: ty)
    }

    private static fun foldImmCoerce(_ reg: u32, destinationB: u32, _ target: LlvmTy) -> LlvmVal {
        let imm: u32 = reg & 0x3FFF
        let clamped: u32 = destinationB == 1 ? (imm != 0 ? 1 : 0) : (destinationB == 8 ? (imm & 0xFF) : imm)
        LlvmVal(reg: 0xC000 | clamped, ty: target)
    }

    /// Emits a typed IEEE-754 floating-point constant from source token `tok` (`f32` or `f64`).
    pub static fun fconst(ir: inout Span<u64>, bst: inout Span<u32>, _ ty: LlvmTy, tok: u32) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.fconst, ty, dst: r, lhs: 0, rhs: 0, aux: tok as u64)
        LlvmVal(reg: r, ty: ty)
    }

    /// Emits a raw bitcast (e.g. `f32 <-> i32`, `f64 <-> i64`) for struct slot packing.
    pub static fun bitcast(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, to target: LlvmTy) -> LlvmVal {
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.bitcast, target, dst: r, lhs: val.reg, rhs: 0, aux: val.ty.id as u64)
        LlvmVal(reg: r, ty: target)
    }

    private static fun fpCastSubop(_ srcTy: LlvmTy, _ dstTy: LlvmTy) -> u64 {
        if srcTy.id == 18 && dstTy.id == 19 {
            return 0
        }
        if srcTy.id == 19 && dstTy.id == 18 {
            return 1
        }
        if LlvmTy.isFloat(srcTy) {
            return LlvmTy.isSigned(dstTy) ? 2 : 3
        }
        LlvmTy.isSigned(srcTy) ? 4 : 5
    }

    private static fun coerceFloat(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, to target: LlvmTy) -> LlvmVal {
        let sub: u64 = LlvmBuilderCore.fpCastSubop(val.ty, target)
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        LlvmBuilderCore.push(&ir, &bst, LlvmOp.fpCast, target, dst: r, lhs: val.reg, rhs: 0, aux: (val.ty.id as u64) | (sub << 8))
        LlvmVal(reg: r, ty: target)
    }

    private static fun coerceIntWidth(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, sourceB: u32, destinationB: u32, to target: LlvmTy) -> LlvmVal {
        if sourceB == destinationB {
            return LlvmVal(reg: val.reg, ty: target)
        }
        if val.reg >= 0xC000 {
            return LlvmBuilderCore.foldImmCoerce(val.reg, destinationB: destinationB, target)
        }
        let r: u32 = LlvmBuilderCore.nextVirtualRegister(&bst)
        if destinationB > sourceB {
            LlvmBuilderCore.push(&ir, &bst, LlvmTy.isSigned(val.ty) ? LlvmOp.sext : LlvmOp.zext, target, dst: r, lhs: val.reg, rhs: 0, aux: val.ty.id as u64)
        } else if LlvmTy.isEquals(target, LlvmTy.i1) {
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.icmpNotEquals, val.ty, dst: r, lhs: val.reg, rhs: 0xC000, aux: 0)
        } else {
            LlvmBuilderCore.push(&ir, &bst, LlvmOp.trunc, target, dst: r, lhs: val.reg, rhs: 0, aux: val.ty.id as u64)
        }
        LlvmVal(reg: r, ty: target)
    }

    /// Strictly coerces an integer, pointer, or float `LlvmVal` to `target` via inline folding, `ZExt`/`SExt`/`Trunc`, or FP casts.
    pub static fun coerce(ir: inout Span<u64>, bst: inout Span<u32>, _ val: LlvmVal, to target: LlvmTy) -> LlvmVal {
        if LlvmTy.isEquals(val.ty, target) {
            return val
        }
        if LlvmTy.isAnyPtr(val.ty) && LlvmTy.isAnyPtr(target) {
            return LlvmVal(reg: val.reg, ty: target)
        }
        if LlvmTy.isFloat(val.ty) || LlvmTy.isFloat(target) {
            return LlvmBuilderCore.coerceFloat(&ir, &bst, val, to: target)
        }
        let sourceB: u32 = LlvmTy.intBits(val.ty)
        let destinationB: u32 = LlvmTy.intBits(target)
        if sourceB == 0 || destinationB == 0 {
            if bst.count >= 5 {
                bst[4] = bst[4] +% 1
            }
            return val
        }
        LlvmBuilderCore.coerceIntWidth(&ir, &bst, val, sourceB: sourceB, destinationB: destinationB, to: target)
    }
}

test "LlvmBuilderCore initializes state, packs small inline iconst with zero IR, and emits large iconst" {
    var ir = Span<u64>(stack: 16)
    var bst = Span<u32>(stack: 32)
    LlvmBuilderCore.initialize(&bst)
    expect(bst[0] == 0 && bst[1] == 1 && bst[2] == 0)
    let small: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64, 42)
    expect(bst[0] == 0 && small.reg == (0xC000 | 42))
    let big: LlvmVal = LlvmBuilderCore.iconst(&ir, &bst, LlvmTy.i64, 100_000)
    expect(bst[0] == 1 && big.ty.id == LlvmTy.i64.id)
    expect(LlvmBuilderCore.nextLabel(&bst) == 0 && LlvmBuilderCore.nextLabel(&bst) == 1)
}
