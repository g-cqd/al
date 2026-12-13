/// Strongly-Typed LLVM IR Data Model: nominal `LlvmTy`, `LlvmOp`, `LlvmVal` (SH11).
///
/// Zero string concatenation and zero untyped magic integers in IR construction:
/// `LlvmTy`, `LlvmOp`, and `LlvmVal` are distinct nominal value types checked by the compiler.
/// Every instruction packs losslessly into a flat L1-resident SoA `Span<u64>` (stride-2).
mod bootstrap.emit.llvm_ir_ty

/// Nominal strongly-typed LLVM IR value type (cannot be confused with `LlvmOp` or raw `u32`).
pub struct LlvmTy {
    pub let id: u32

    pub fun void_ty() -> LlvmTy { LlvmTy(id: 0) }
    pub fun i1() -> LlvmTy      { LlvmTy(id: 1) }
    pub fun i8() -> LlvmTy      { LlvmTy(id: 2) }
    pub fun i16() -> LlvmTy     { LlvmTy(id: 3) }
    pub fun i32() -> LlvmTy     { LlvmTy(id: 4) }
    pub fun i64() -> LlvmTy     { LlvmTy(id: 5) }
    pub fun ptr_ty() -> LlvmTy  { LlvmTy(id: 6) }
    pub fun span_u8() -> LlvmTy  { LlvmTy(id: 7) }
    pub fun span_u32() -> LlvmTy { LlvmTy(id: 8) }
    pub fun span_u64() -> LlvmTy { LlvmTy(id: 9) }
    pub fun llvm_ty() -> LlvmTy  { LlvmTy(id: 10) }
    pub fun llvm_op() -> LlvmTy  { LlvmTy(id: 11) }
    pub fun llvm_val() -> LlvmTy { LlvmTy(id: 12) }
    pub fun user_obj() -> LlvmTy { LlvmTy(id: 13) }

    pub fun from_id(_ raw: u32) -> LlvmTy { LlvmTy(id: raw) }
    pub fun is_eq(_ a: LlvmTy, _ b: LlvmTy) -> bool { a.id == b.id }

    pub fun wider(_ a: LlvmTy, _ b: LlvmTy) -> LlvmTy {
        if LlvmTy.int_bits(a) >= LlvmTy.int_bits(b) { return a }
        b
    }

    /// Maps compact `SemaTy` code (`0..16`) to nominal `LlvmTy`.
    pub fun from_sema(_ st: u32) -> LlvmTy {
        switch st {
            case 0 { return LlvmTy.void_ty() }; case 1 { return LlvmTy.i1() }
            case 2 { return LlvmTy.i8() }; case 3 { return LlvmTy.i16() }
            case 4, 6 { return LlvmTy.i32() }; case 5, 7, 8 { return LlvmTy.i64() }
            case 9 { return LlvmTy.ptr_ty() }; case 10 { return LlvmTy.span_u8() }
            case 11 { return LlvmTy.span_u32() }; case 12 { return LlvmTy.span_u64() }
            case 13 { return LlvmTy.llvm_ty() }; case 14 { return LlvmTy.llvm_op() }
            case 15 { return LlvmTy.llvm_val() }; case 16 { return LlvmTy.user_obj() }
            default { return LlvmTy.i64() }
        }
        LlvmTy.i64()
    }

    /// Returns bit width of scalar integer types (`1`, `8`, `16`, `32`, `64`), or `0` for non-integers.
    pub fun int_bits(_ ty: LlvmTy) -> u32 {
        switch ty.id {
            case 1 { 1 }
            case 2 { 8 }
            case 3 { 16 }
            case 4 { 32 }
            case 5 { 64 }
            default { 0 }
        }
    }

    /// Returns the element `LlvmTy` of a `Span<T>`, or `LlvmTy.void_ty()` if not a span.
    pub fun span_elem(_ ty: LlvmTy) -> LlvmTy {
        if ty.id == 7 { return LlvmTy.i8() }
        if ty.id == 8 { return LlvmTy.i32() }
        if ty.id == 9 { return LlvmTy.i64() }
        LlvmTy.void_ty()
    }

    /// Returns element byte size (`1`, `4`, `8`) for a `Span<T>`, or `0`.
    pub fun span_elem_bytes(_ ty: LlvmTy) -> u64 {
        switch ty.id {
            case 7 { 1 }
            case 8 { 4 }
            case 9 { 8 }
            default { 0 }
        }
    }
}

/// Nominal strongly-typed LLVM IR SSA instruction opcode.
pub struct LlvmOp {
    pub let code: u32

    pub fun nop() -> LlvmOp         { LlvmOp(code: 0) }
    pub fun iconst() -> LlvmOp      { LlvmOp(code: 1) }
    pub fun alloca() -> LlvmOp      { LlvmOp(code: 2) }
    pub fun load() -> LlvmOp        { LlvmOp(code: 3) }
    pub fun store() -> LlvmOp       { LlvmOp(code: 4) }
    pub fun add() -> LlvmOp         { LlvmOp(code: 5) }
    pub fun sub() -> LlvmOp         { LlvmOp(code: 6) }
    pub fun mul() -> LlvmOp         { LlvmOp(code: 7) }
    pub fun udiv() -> LlvmOp        { LlvmOp(code: 8) }
    pub fun urem() -> LlvmOp        { LlvmOp(code: 9) }
    pub fun bit_and() -> LlvmOp     { LlvmOp(code: 10) }
    pub fun bit_or() -> LlvmOp      { LlvmOp(code: 11) }
    pub fun bit_xor() -> LlvmOp     { LlvmOp(code: 12) }
    pub fun shl() -> LlvmOp         { LlvmOp(code: 13) }
    pub fun lshr() -> LlvmOp        { LlvmOp(code: 14) }
    pub fun icmp_eq() -> LlvmOp     { LlvmOp(code: 15) }
    pub fun icmp_ne() -> LlvmOp     { LlvmOp(code: 16) }
    pub fun icmp_ult() -> LlvmOp    { LlvmOp(code: 17) }
    pub fun icmp_ule() -> LlvmOp    { LlvmOp(code: 18) }
    pub fun icmp_ugt() -> LlvmOp    { LlvmOp(code: 19) }
    pub fun icmp_uge() -> LlvmOp    { LlvmOp(code: 20) }
    pub fun zext() -> LlvmOp        { LlvmOp(code: 21) }
    pub fun trunc() -> LlvmOp       { LlvmOp(code: 22) }
    pub fun select_op() -> LlvmOp   { LlvmOp(code: 23) }
    pub fun gep() -> LlvmOp         { LlvmOp(code: 24) }
    pub fun extract_val() -> LlvmOp { LlvmOp(code: 25) }
    pub fun stack_span() -> LlvmOp  { LlvmOp(code: 27) }
    pub fun br() -> LlvmOp          { LlvmOp(code: 28) }
    pub fun cond_br() -> LlvmOp     { LlvmOp(code: 29) }
    pub fun label() -> LlvmOp       { LlvmOp(code: 30) }
    pub fun ret() -> LlvmOp         { LlvmOp(code: 31) }
    pub fun ret_void() -> LlvmOp    { LlvmOp(code: 32) }
    pub fun param_bind() -> LlvmOp  { LlvmOp(code: 33) }
    pub fun call_op() -> LlvmOp     { LlvmOp(code: 34) }
    pub fun str_lit() -> LlvmOp     { LlvmOp(code: 35) }
    pub fun struct_new1() -> LlvmOp { LlvmOp(code: 36) }
    pub fun struct_new2() -> LlvmOp { LlvmOp(code: 37) }
    pub fun field_get() -> LlvmOp   { LlvmOp(code: 38) }
    pub fun ret_zero() -> LlvmOp    { LlvmOp(code: 39) }
    pub fun phi2() -> LlvmOp        { LlvmOp(code: 40) }
    pub fun obj_zero() -> LlvmOp    { LlvmOp(code: 41) }
    pub fun obj_set() -> LlvmOp     { LlvmOp(code: 42) }
    pub fun obj_get() -> LlvmOp     { LlvmOp(code: 43) }
    pub fun err_op() -> LlvmOp      { LlvmOp(code: 44) }
    pub fun str_span() -> LlvmOp    { LlvmOp(code: 45) }
    pub fun span_slice() -> LlvmOp  { LlvmOp(code: 46) }

    pub fun from_code(_ raw: u32) -> LlvmOp { LlvmOp(code: raw) }
    pub fun is_cmp(_ op: LlvmOp) -> bool { op.code >= 15 && op.code <= 20 }

    /// Maps token operator code to nominal `LlvmOp`.
    pub fun from_tok_op(_ tok_op: u32) -> LlvmOp {
        switch tok_op {
            case 52, 57 { return LlvmOp.add() }; case 53, 58 { return LlvmOp.sub() }
            case 54, 59 { return LlvmOp.mul() }; case 55 { return LlvmOp.udiv() }
            case 56 { return LlvmOp.urem() }; case 65, 66 { return LlvmOp.bit_and() }
            case 67, 68 { return LlvmOp.bit_or() }; case 69 { return LlvmOp.bit_xor() }
            case 90 { return LlvmOp.shl() }; case 91 { return LlvmOp.lshr() }
            case 48 { return LlvmOp.icmp_eq() }; case 49 { return LlvmOp.icmp_ne() }
            case 45 { return LlvmOp.icmp_ult() }; case 50 { return LlvmOp.icmp_ule() }
            case 46 { return LlvmOp.icmp_ugt() }; case 51 { return LlvmOp.icmp_uge() }
            default { return LlvmOp.add() }
        }
        LlvmOp.add()
    }
}

/// A strongly-typed SSA value handle pairing virtual register ID with its verified `LlvmTy`.
pub struct LlvmVal {
    pub let reg: u32
    pub let ty: LlvmTy
}

/// Lossless stride-2 packing/unpacking for typed `LlvmInst` records.
pub struct LlvmInstPack {
    pub fun pack_w0(_ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32) -> u64 {
        ((op.code as u64) & 0xFF) |
            (((ty.id as u64) & 0xFF) << 8) |
            (((dst as u64) & 0xFFFF) << 16) |
            (((lhs as u64) & 0xFFFF) << 32) |
            (((rhs as u64) & 0xFFFF) << 48)
    }

    pub fun inst_op(_ w0: u64) -> LlvmOp { LlvmOp.from_code((w0 & 0xFF) as u32) }
    pub fun inst_ty(_ w0: u64) -> LlvmTy { LlvmTy.from_id(((w0 >> 8) & 0xFF) as u32) }
    pub fun inst_dst(_ w0: u64) -> u32 { ((w0 >> 16) & 0xFFFF) as u32 }
    pub fun inst_lhs(_ w0: u64) -> u32 { ((w0 >> 32) & 0xFFFF) as u32 }
    pub fun inst_rhs(_ w0: u64) -> u32 { ((w0 >> 48) & 0xFFFF) as u32 }
}

test "LlvmInstPack encodes and decodes strongly-typed LlvmOp and LlvmTy losslessly" {
    let w0: u64 = LlvmInstPack.pack_w0(LlvmOp.add(), LlvmTy.i32(), dst: 7, lhs: 3, rhs: 4)
    let ok_op: bool = LlvmInstPack.inst_op(w0).code == LlvmOp.add().code
    let ok_ty: bool = LlvmTy.is_eq(LlvmInstPack.inst_ty(w0), LlvmTy.i32())
    let ok_regs: bool = LlvmInstPack.inst_dst(w0) == 7 && LlvmInstPack.inst_lhs(w0) == 3 && LlvmInstPack.inst_rhs(w0) == 4
    let ok_span: bool = LlvmTy.is_eq(LlvmTy.span_elem(LlvmTy.span_u32()), LlvmTy.i32())
        && LlvmTy.span_elem_bytes(LlvmTy.span_u64()) == 8
    ok_op && ok_ty && ok_regs && ok_span
}
