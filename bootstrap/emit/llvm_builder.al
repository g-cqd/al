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
    pub fun init(mut bst: Span<u32>) {
        if bst.count < 8 { return }
        bst[0] = 0; bst[1] = 1; bst[2] = 0; bst[3] = 0
        bst[4] = 0; bst[5] = 0; bst[6] = 0; bst[7] = 0
        if bst.count >= 28 { bst[27] = 0 }
        if bst.count >= 31 { bst[29] = 0xFFFF_FFFF; bst[30] = 0 }
    }

    pub fun next_vreg(mut bst: Span<u32>) -> u32 { let r: u32 = bst[1]; bst[1] = r +% 1; r }
    pub fun next_lbl(mut bst: Span<u32>) -> u32 { let l: u32 = bst[2]; bst[2] = l +% 1; l }

    private fun push(
        mut ir: Span<u64>, mut bst: Span<u32>,
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64
    ) {
        let n: usize = bst[0] as usize
        let base: usize = n *% 2
        if base +% 1 >= ir.count { return }
        ir[base] = LlvmInstPack.pack_w0(op, ty, dst: dst, lhs: lhs, rhs: rhs)
        ir[base +% 1] = aux
        bst[0] = (n +% 1) as u32
    }

    /// Emits a typed integer constant (`i1`..`i64`); packs `0..16383` inline (`0xC000 | val`) with ZERO IR instructions!
    pub fun iconst(mut ir: Span<u64>, mut bst: Span<u32>, _ ty: LlvmTy, _ val: u64) -> LlvmVal {
        let bits: u32 = LlvmTy.int_bits(ty)
        let eff: u64 = bits == 1 ? (val != 0 ? 1 : 0) : (bits == 8 ? (val & 0xFF) : (bits == 16 ? (val & 0xFFFF) : val))
        if bits > 0 && eff < 16384 {
            return LlvmVal(reg: 0xC000 | (eff as u32), ty: ty)
        }
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.iconst(), ty, dst: r, lhs: 0, rhs: 0, aux: eff)
        LlvmVal(reg: r, ty: ty)
    }

    /// Returns a direct SSA handle to function parameter `%p<param_idx>` (`0x8000 | idx`) — ZERO `alloca`/`store`/`load`!
    pub fun param_ssa(param_idx: u32, _ ty: LlvmTy) -> LlvmVal {
        LlvmVal(reg: 0x8000 | (param_idx & 0x3FFF), ty: ty)
    }

    /// Strictly coerces an integer `LlvmVal` to `target` via compile-time inline folding, `ZExt`, `Trunc`, or `icmp ne 0`.
    pub fun coerce(mut ir: Span<u64>, mut bst: Span<u32>, _ val: LlvmVal, to target: LlvmTy) -> LlvmVal {
        if LlvmTy.is_eq(val.ty, target) { return val }
        let src_b: u32 = LlvmTy.int_bits(val.ty)
        let dst_b: u32 = LlvmTy.int_bits(target)
        if src_b == 0 || dst_b == 0 {
            if bst.count >= 5 { bst[4] = bst[4] +% 1 }
            return val
        }
        // Compile-time fold inline immediates (`0xC000..0xFFFF`) with ZERO instructions!
        if val.reg >= 0xC000 {
            let imm: u32 = val.reg & 0x3FFF
            let clamped: u32 = dst_b == 1 ? (imm != 0 ? 1 : 0) : (dst_b == 8 ? (imm & 0xFF) : imm)
            return LlvmVal(reg: 0xC000 | clamped, ty: target)
        }
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        if dst_b > src_b {
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.zext(), target, dst: r, lhs: val.reg, rhs: 0, aux: val.ty.id as u64)
        } else if LlvmTy.is_eq(target, LlvmTy.i1()) {
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.icmp_ne(), val.ty, dst: r, lhs: val.reg, rhs: 0xC000, aux: 0)
        } else {
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.trunc(), target, dst: r, lhs: val.reg, rhs: 0, aux: val.ty.id as u64)
        }
        LlvmVal(reg: r, ty: target)
    }

    /// Allocates a stack slot of type `ty`, returning a typed `LlvmTy.ptr_ty()` handle.
    pub fun alloca(mut ir: Span<u64>, mut bst: Span<u32>, _ ty: LlvmTy) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.alloca(), ty, dst: r, lhs: 0, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.ptr_ty())
    }

    /// Loads a value of exact type `ty` from `ptr` (validates `ptr.ty == LlvmTy.ptr_ty()`).
    pub fun load(mut ir: Span<u64>, mut bst: Span<u32>, _ ptr: LlvmVal, _ ty: LlvmTy) -> LlvmVal {
        if !LlvmTy.is_eq(ptr.ty, LlvmTy.ptr_ty()) && bst.count >= 5 { bst[4] = bst[4] +% 1 }
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.load(), ty, dst: r, lhs: ptr.reg, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: ty)
    }

    /// Stores `val` (strictly coerced to `ty`) into `ptr` (validates `ptr.ty == LlvmTy.ptr_ty()`).
    pub fun store(mut ir: Span<u64>, mut bst: Span<u32>, _ val: LlvmVal, into ptr: LlvmVal, ty: LlvmTy) {
        if !LlvmTy.is_eq(ptr.ty, LlvmTy.ptr_ty()) && bst.count >= 5 { bst[4] = bst[4] +% 1 }
        let typed_v: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, val, to: ty)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.store(), ty, dst: 0, lhs: typed_v.reg, rhs: ptr.reg, aux: 0)
    }

    private fun pow2_shift(_ k: u32) -> u32 {
        switch k { case 2 { 1 } case 4 { 2 } case 8 { 3 } default { 0 } }
    }

    private fun is_zero_id_op(_ c: u32) -> bool { c == 5 || c == 6 || (c >= 11 && c <= 14) }

    /// Emits a type-checked binary arithmetic/bitwise/shift instruction with algebraic simplification
    /// and power-of-two `mul -> shl` strength reduction.
    pub fun binop(mut ir: Span<u64>, mut bst: Span<u32>, _ op: LlvmOp, _ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmVal {
        let common: LlvmTy = LlvmTy.wider(lhs.ty, rhs.ty)
        let a: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, lhs, to: common)
        let b: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, rhs, to: common)
        if b.reg == 0xC000 && LlvmBuilder.is_zero_id_op(op.code) { return a }
        if op.code == 7 && b.reg >= 0xC000 {
            let k: u32 = b.reg & 0x3FFF
            if k == 1 { return a }
            let sh: u32 = LlvmBuilder.pow2_shift(k)
            if sh != 0 {
                let r2: u32 = LlvmBuilder.next_vreg(mut bst)
                LlvmBuilder.push(mut ir, mut bst, LlvmOp.shl(), common, dst: r2, lhs: a.reg, rhs: 0xC000 | sh, aux: 0)
                return LlvmVal(reg: r2, ty: common)
            }
        }
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, op, common, dst: r, lhs: a.reg, rhs: b.reg, aux: 0)
        LlvmVal(reg: r, ty: common)
    }

    /// Emits a type-checked integer comparison, always returning `LlvmVal { ty: LlvmTy.i1() }`.
    pub fun icmp(mut ir: Span<u64>, mut bst: Span<u32>, _ op: LlvmOp, _ lhs: LlvmVal, _ rhs: LlvmVal) -> LlvmVal {
        let common: LlvmTy = LlvmTy.wider(lhs.ty, rhs.ty)
        let a: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, lhs, to: common)
        let b: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, rhs, to: common)
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, op, common, dst: r, lhs: a.reg, rhs: b.reg, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.i1())
    }

    /// Emits zero-initialized stack-backed `%al_span` (`StackBuf.alloc*(count)`).
    pub fun stack_span(mut ir: Span<u64>, mut bst: Span<u32>, span_ty: LlvmTy, count: u64) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.stack_span(), span_ty, dst: r, lhs: 0, rhs: 0, aux: count)
        LlvmVal(reg: r, ty: span_ty)
    }

    /// Extracts `.count` (`LlvmTy.i64()`) from a typed `Span<T>`.
    /// Extracts raw data pointer (`LlvmTy.ptr_ty()`) from a `%al_span`.
    pub fun span_ptr(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.extract_val(), LlvmTy.ptr_ty(), dst: r, lhs: span.reg, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.ptr_ty())
    }

    pub fun span_len(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal) -> LlvmVal {
        if LlvmTy.is_eq(LlvmTy.span_elem(span.ty), LlvmTy.void_ty()) && bst.count >= 5 { bst[4] = bst[4] +% 1 }
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.extract_val(), LlvmTy.i64(), dst: r, lhs: span.reg, rhs: 0, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.i64())
    }

    /// Computes element pointer `&span[idx]` (`LlvmTy.ptr_ty()`) with strict `i64` index coercion.
    pub fun span_elem_ptr(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal, _ idx: LlvmVal) -> LlvmVal {
        let elem_ty: LlvmTy = LlvmTy.span_elem(span.ty)
        if LlvmTy.is_eq(elem_ty, LlvmTy.void_ty()) && bst.count >= 5 { bst[4] = bst[4] +% 1 }
        let idx64: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, idx, to: LlvmTy.i64())
        let base_p: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.extract_val(), LlvmTy.ptr_ty(), dst: base_p, lhs: span.reg, rhs: 0, aux: 0)
        let gep: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.gep(), elem_ty, dst: gep, lhs: base_p, rhs: idx64.reg, aux: 0)
        LlvmVal(reg: gep, ty: LlvmTy.ptr_ty())
    }

    /// Loads `span[idx]` returning its exact element type (`i8`, `i32`, or `i64`)!
    pub fun load_span(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal, _ idx: LlvmVal) -> LlvmVal {
        let elem_ty: LlvmTy = LlvmTy.span_elem(span.ty)
        let ep: LlvmVal = LlvmBuilder.span_elem_ptr(mut ir, mut bst, span, idx)
        LlvmBuilder.load(mut ir, mut bst, ep, elem_ty)
    }

    /// Stores `val` (strictly coerced to `span`'s exact element type) into `span[idx]`.
    pub fun store_span(mut ir: Span<u64>, mut bst: Span<u32>, _ span: LlvmVal, _ idx: LlvmVal, _ val: LlvmVal) {
        let elem_ty: LlvmTy = LlvmTy.span_elem(span.ty)
        let ep: LlvmVal = LlvmBuilder.span_elem_ptr(mut ir, mut bst, span, idx)
        LlvmBuilder.store(mut ir, mut bst, val, into: ep, ty: elem_ty)
    }

    pub fun br(mut ir: Span<u64>, mut bst: Span<u32>, to lbl: u32) {
        if bst[3] != 0 { return }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.br(), LlvmTy.void_ty(), dst: lbl, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 1
    }

    pub fun cond_br(mut ir: Span<u64>, mut bst: Span<u32>, _ cond: LlvmVal, then_l: u32, else_l: u32) {
        if bst[3] != 0 { return }
        let c1: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, cond, to: LlvmTy.i1())
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.cond_br(), LlvmTy.void_ty(), dst: then_l, lhs: c1.reg, rhs: else_l, aux: 0)
        bst[3] = 1
    }

    pub fun label(mut ir: Span<u64>, mut bst: Span<u32>, _ lbl: u32) {
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.label(), LlvmTy.void_ty(), dst: lbl, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 0
        if bst.count >= 30 { bst[29] = lbl }
    }

    /// Emits a 2-incoming SSA `phi` instruction (`%dst = phi <ty> [ %val_a, %lbl_a ], [ %val_b, %lbl_b ]`).
    pub fun phi2(
        mut ir: Span<u64>, mut bst: Span<u32>, ty: LlvmTy,
        val_a: LlvmVal, lbl_a: u32, val_b: LlvmVal, lbl_b: u32
    ) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        let aux: u64 = (lbl_a as u64) | ((lbl_b as u64) << 32)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.phi2(), ty, dst: r, lhs: val_a.reg, rhs: val_b.reg, aux: aux)
        LlvmVal(reg: r, ty: ty)
    }

    pub fun ret(mut ir: Span<u64>, mut bst: Span<u32>, _ val: LlvmVal, expected: LlvmTy) {
        if bst[3] != 0 { return }
        if LlvmTy.is_eq(expected, LlvmTy.void_ty()) {
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.ret_void(), LlvmTy.void_ty(), dst: 0, lhs: 0, rhs: 0, aux: 0)
        } else {
            let typed_v: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, val, to: expected)
            LlvmBuilder.push(mut ir, mut bst, LlvmOp.ret(), expected, dst: 0, lhs: typed_v.reg, rhs: 0, aux: 0)
        }
        bst[3] = 1
    }

    pub fun ret_void(mut ir: Span<u64>, mut bst: Span<u32>) {
        if bst[3] != 0 { return }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.ret_void(), LlvmTy.void_ty(), dst: 0, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 1
    }

    /// Emits a zero-initialized return (`ret <ty> zeroinitializer` or `ret void`) for fallthrough safety.
    pub fun ret_default(mut ir: Span<u64>, mut bst: Span<u32>, expected: LlvmTy) {
        if bst[3] != 0 { return }
        if LlvmTy.is_eq(expected, LlvmTy.void_ty()) {
            LlvmBuilder.ret_void(mut ir, mut bst)
            return
        }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.ret_zero(), expected, dst: 0, lhs: 0, rhs: 0, aux: 0)
        bst[3] = 1
    }

    /// Constructs a 1-field nominal value struct (`%LlvmTy` or `%LlvmOp`) with field 0 coerced to `LlvmTy.i32()`.
    pub fun make_struct1(mut ir: Span<u64>, mut bst: Span<u32>, struct_ty: LlvmTy, _ f0: LlvmVal) -> LlvmVal {
        let v0: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, f0, to: LlvmTy.i32())
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.struct_new1(), struct_ty, dst: r, lhs: v0.reg, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: struct_ty)
    }

    /// Constructs a 2-field nominal `%LlvmVal { reg: i32, ty: %LlvmTy }` struct.
    pub fun make_struct2(mut ir: Span<u64>, mut bst: Span<u32>, _ f0: LlvmVal, _ f1: LlvmVal) -> LlvmVal {
        let v0: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, f0, to: LlvmTy.i32())
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.struct_new2(), LlvmTy.llvm_val(), dst: r, lhs: v0.reg, rhs: f1.reg, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.llvm_val())
    }

    /// Extracts field `field_idx` of exact type `field_ty` from value struct `base`.
    pub fun get_field(
        mut ir: Span<u64>, mut bst: Span<u32>, _ base: LlvmVal, field_idx: u32, field_ty: LlvmTy
    ) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.field_get(), base.ty, dst: r, lhs: base.reg, rhs: field_idx, aux: field_ty.id as u64)
        LlvmVal(reg: r, ty: field_ty)
    }

    /// Emits a typed string-literal pointer (`LlvmTy.ptr_ty()`) referencing token `str_tok` and global ID `str_id`.
    pub fun str_const(mut ir: Span<u64>, mut bst: Span<u32>, str_tok: u32, str_id: u32) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        if bst.count >= 28 { bst[27] = 1 }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.str_lit(), LlvmTy.ptr_ty(), dst: r, lhs: str_tok, rhs: str_id, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.ptr_ty())
    }

    /// Emits a strongly-typed direct/struct call into `ir` + `cpool` (zero strings!).
    /// `cpool` entry layout at `off`: `[owner_tok, name_tok, argc, arg0_reg, arg0_ty_id, ...]`.
    pub fun call_direct(
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>,
        owner_tok: u32, name_tok: u32, _ arg_regs: Span<u32>, _ arg_tys: Span<u32>,
        argc: usize, ret_ty: LlvmTy
    ) -> LlvmVal {
        let off: usize = bst.count >= 7 ? (bst[6] as usize) : 0
        let need: usize = 3 +% (argc *% 2)
        if off +% need <= cpool.count && bst.count >= 7 {
            cpool[off] = owner_tok
            cpool[off +% 1] = name_tok
            cpool[off +% 2] = argc as u32
            for i in 0..argc {
                if i < arg_regs.count && i < arg_tys.count {
                    cpool[off +% 3 +% (i *% 2)] = arg_regs[i]
                    cpool[off +% 3 +% (i *% 2) +% 1] = arg_tys[i]
                }
            }
            bst[6] = (off +% need) as u32
        }
        let is_void: bool = LlvmTy.is_eq(ret_ty, LlvmTy.void_ty())
        let r: u32 = is_void ? 0 : LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.call_op(), ret_ty, dst: r, lhs: off as u32, rhs: argc as u32, aux: 0)
        LlvmVal(reg: r, ty: ret_ty)
    }

    pub fun push_loop(mut bst: Span<u32>, cont_l: u32, end_l: u32) {
        if bst.count < 24 { return }
        let d: usize = bst[7] as usize
        if d < 8 {
            bst[8 +% (d *% 2)] = cont_l
            bst[8 +% (d *% 2) +% 1] = end_l
            bst[7] = (d +% 1) as u32
        }
    }

    pub fun pop_loop(mut bst: Span<u32>) {
        if bst.count >= 8 && bst[7] > 0 { bst[7] = bst[7] -% 1 }
    }

    pub fun emit_break(mut ir: Span<u64>, mut bst: Span<u32>) {
        if bst.count >= 24 && bst[7] > 0 {
            let end_l: u32 = bst[8 +% (((bst[7] -% 1) as usize) *% 2) +% 1]
            LlvmBuilder.br(mut ir, mut bst, to: end_l)
        }
    }

    pub fun emit_continue(mut ir: Span<u64>, mut bst: Span<u32>) {
        if bst.count >= 24 && bst[7] > 0 {
            let cont_l: u32 = bst[8 +% (((bst[7] -% 1) as usize) *% 2)]
            LlvmBuilder.br(mut ir, mut bst, to: cont_l)
        }
    }
}

test "LlvmBuilder validates types, auto-coerces i8->i32->i64 & builds Span GEP/Load with 0 type errors" {
    var ir: Span<u64> = StackBuf.alloc_u64(128)
    var bst: Span<u32> = StackBuf.alloc_u32(8)
    LlvmBuilder.init(mut bst)
    let sp: LlvmVal = LlvmBuilder.stack_span(mut ir, mut bst, span_ty: LlvmTy.span_u8(), count: 16)
    let idx: LlvmVal = LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i32(), 3)
    let v8: LlvmVal = LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i8(), 42)
    LlvmBuilder.store_span(mut ir, mut bst, sp, idx, v8)
    let loaded: LlvmVal = LlvmBuilder.load_span(mut ir, mut bst, sp, idx)
    let c100: LlvmVal = LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 100)
    let widened: LlvmVal = LlvmBuilder.binop(mut ir, mut bst, LlvmOp.add(), loaded, c100)
    LlvmBuilder.ret(mut ir, mut bst, widened, expected: LlvmTy.i64())
    bst[4] == 0 && LlvmTy.is_eq(loaded.ty, LlvmTy.i8()) && LlvmTy.is_eq(widened.ty, LlvmTy.i64()) && bst[0] >= 8
}
