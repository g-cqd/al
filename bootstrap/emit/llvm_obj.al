/// Strongly-Typed General User Struct (`%al_obj`), Enum & Typed `throws` Builders/Renderers (SH17).
///
/// Extends `LlvmBuilder` and `LlvmRender` with zero-string-concatenation typed opcodes:
/// - `41` (`obj_zero`), `42` (`obj_set`), `43` (`obj_get`): universal `[8 x i64]` value-struct ops
/// - `44` (`err_op`): typed `throws`/`try`/`throw`/`do-catch` global error channel ops
mod bootstrap.emit.llvm_obj

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.c11_buf
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_builder

/// Typed builder & renderer helpers for general user structs (`%al_obj`) and typed `throws`.
pub struct LlvmObjOps {
    private fun parse_hex(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var acc: u64 = 0
        for i in 2..len {
            if off +% i >= src.len || src[off +% i] == 95 { continue }
            let b: u8 = src[off +% i]
            let d: u64 = b >= 48 && b <= 57 ? ((b - 48) as u64) : (b >= 97 && b <= 102 ? ((b - 87) as u64) : ((b - 55) as u64))
            acc = (acc << 4) | d
        }
        acc
    }

    pub fun parse_int(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 {
        if (ti as usize) >= tokens.len { return 0 }
        let tok: u64 = tokens[ti as usize]; let off: usize = tok_off(tok); let len: usize = tok_len(tok)
        if len >= 2 && off +% 1 < src.len && src[off] == 48 && (src[off +% 1] == 120 || src[off +% 1] == 88) {
            return LlvmObjOps.parse_hex(src, off: off, len: len)
        }
        var acc: u64 = 0
        for i in 0..len {
            if off +% i < src.len && src[off +% i] >= 48 && src[off +% i] <= 57 { acc = (acc *% 10) +% ((src[off +% i] - 48) as u64) }
        }
        acc
    }

    /// Resolves a parameter's exact `LlvmTy` (`self` -> `%al_obj`, `mut self` -> `ptr`).
    pub fun param_llvm_ty(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ pn: u32) -> LlvmTy {
        let paux: u32 = AstArena.node_aux(ast, pn)
        if paux == 2 { return LlvmTy.user_obj() }
        if paux == 3 { return LlvmTy.ptr_ty() }
        LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, AstArena.node_a(ast, pn)))
    }

    /// Resolves the struct `owner_tok` for a parameter (`self`/`mut self` or user-struct typed param).
    pub fun param_owner_tok(_ ast: Span<u32>, _ pn: u32, pty: LlvmTy, owner_tok: u32) -> u32 {
        if AstArena.node_aux(ast, pn) >= 2 { return owner_tok }
        if pty.id == 13 { return AstArena.node_tok(ast, AstArena.node_a(ast, pn)) }
        0xFFFF_FFFF
    }

    pub fun lvar_bind_owner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, slot: LlvmVal, val_ty: LlvmTy, owner_tok: u32,
        mut lvars: Span<u64>, mut bst: Span<u32>
    ) {
        if (name_tok as usize) >= tokens.len { return }
        let n: usize = bst[5] as usize; let base: usize = n *% 3
        if base +% 2 < lvars.len {
            lvars[base] = AstArena.tok_hash(src, tokens[name_tok as usize])
            lvars[base +% 1] = slot.reg as u64; lvars[base +% 2] = (val_ty.id as u64) | ((owner_tok as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
    }

    pub fun lvar_bind_ssa_owner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, val: LlvmVal, owner_tok: u32,
        mut lvars: Span<u64>, mut bst: Span<u32>
    ) {
        if (name_tok as usize) >= tokens.len { return }
        let n: usize = bst[5] as usize; let base: usize = n *% 3
        if base +% 2 < lvars.len {
            lvars[base] = AstArena.tok_hash(src, tokens[name_tok as usize])
            lvars[base +% 1] = (val.reg as u64) | 0x10000; lvars[base +% 2] = (val.ty.id as u64) | ((owner_tok as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
    }

    pub fun lvar_find(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal {
        if (name_tok as usize) >= tokens.len { return LlvmVal(reg: 0, ty: LlvmTy.void_ty()) }
        let h: u64 = AstArena.tok_hash(src, tokens[name_tok as usize]); var i: usize = bst[5] as usize
        for i > 0 limit 128 {
            i = i -% 1; let base: usize = i *% 3
            if base +% 2 < lvars.len && lvars[base] == h {
                return LlvmVal(reg: lvars[base +% 1] as u32, ty: LlvmTy.from_id((lvars[base +% 2] & 0xFFFF_FFFF) as u32))
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.void_ty())
    }

    pub fun lvar_owner(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> u32 {
        if (name_tok as usize) >= tokens.len { return 0xFFFF_FFFF }
        let h: u64 = AstArena.tok_hash(src, tokens[name_tok as usize]); var i: usize = bst[5] as usize
        for i > 0 limit 128 {
            i = i -% 1; let base: usize = i *% 3
            if base +% 2 < lvars.len && lvars[base] == h { return ((lvars[base +% 2] >> 32) & 0xFFFF_FFFF) as u32 }
        }
        0xFFFF_FFFF
    }

    /// Maps compound assignment token kind (`79..84`) to `LlvmOp`.
    pub fun compound_op(_ ak: u32) -> LlvmOp {
        switch ak {
            case 79 { return LlvmOp.add() }; case 80 { return LlvmOp.sub() }
            case 81 { return LlvmOp.mul() }; case 82 { return LlvmOp.bit_or() }
            case 83 { return LlvmOp.bit_and() }; default { return LlvmOp.bit_xor() }
        }
        LlvmOp.add()
    }

    /// Emits a zero-copy `Span<u8>` (`%al_span { ptr @.str.<id>, i64 byte_len }`) from a string literal.
    pub fun str_span_const(mut ir: Span<u64>, mut bst: Span<u32>, str_tok: u32, str_id: u32, byte_len: u64) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        if bst.len >= 28 { bst[27] = 1 }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.str_span(), LlvmTy.span_u8(), dst: r, lhs: str_tok, rhs: str_id, aux: byte_len)
        LlvmVal(reg: r, ty: LlvmTy.span_u8())
    }

    /// Creates a zero-initialized universal user value struct (`%al_obj = [8 x i64]`).
    pub fun obj_zero(mut ir: Span<u64>, mut bst: Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.obj_zero(), LlvmTy.user_obj(), dst: r, lhs: 0, rhs: 0, aux: 0)
        LlvmVal(reg: r, ty: LlvmTy.user_obj())
    }

    /// Inserts scalar field `val` (widened to `i64`) into slot `field_idx` (`0..7`) of `%al_obj`.
    pub fun obj_set(mut ir: Span<u64>, mut bst: Span<u32>, _ obj: LlvmVal, field_idx: u32, _ val: LlvmVal) -> LlvmVal {
        let v64: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, val, to: LlvmTy.i64())
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.obj_set(), LlvmTy.user_obj(), dst: r, lhs: obj.reg, rhs: v64.reg, aux: field_idx as u64)
        LlvmVal(reg: r, ty: LlvmTy.user_obj())
    }

    /// Extracts slot `field_idx` (`0..7`) from `%al_obj` and coerces to `field_ty`.
    pub fun obj_get(mut ir: Span<u64>, mut bst: Span<u32>, _ obj: LlvmVal, field_idx: u32, field_ty: LlvmTy) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.obj_get(), LlvmTy.i64(), dst: r, lhs: obj.reg, rhs: field_idx, aux: 0)
        LlvmBuilder.coerce(mut ir, mut bst, LlvmVal(reg: r, ty: LlvmTy.i64()), to: field_ty)
    }

    /// Emits typed `throw err_val`: records error code & flag, then returns default value.
    pub fun emit_throw(mut ir: Span<u64>, mut bst: Span<u32>, _ err_val: LlvmVal, ret_ty: LlvmTy) {
        let e64: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, err_val, to: LlvmTy.i64())
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.err_op(), LlvmTy.void_ty(), dst: 0, lhs: e64.reg, rhs: 0, aux: 0)
        LlvmBuilder.ret_default(mut ir, mut bst, expected: ret_ty)
    }

    /// Loads current typed-throws error flag (`i1`).
    pub fun check_err(mut ir: Span<u64>, mut bst: Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.err_op(), LlvmTy.i1(), dst: r, lhs: 0, rhs: 0, aux: 1)
        LlvmVal(reg: r, ty: LlvmTy.i1())
    }

    /// Clears typed-throws error flag (`store i1 false, ptr @__al_err_flag`).
    pub fun clear_err(mut ir: Span<u64>, mut bst: Span<u32>) {
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.err_op(), LlvmTy.void_ty(), dst: 0, lhs: 0, rhs: 0, aux: 2)
    }

    /// Loads thrown error value (`i64`) inside a `catch` block.
    pub fun load_err(mut ir: Span<u64>, mut bst: Span<u32>) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.err_op(), LlvmTy.i64(), dst: r, lhs: 0, rhs: 0, aux: 3)
        LlvmVal(reg: r, ty: LlvmTy.i64())
    }

    private fun put_s(_ s: Str, mut out: Span<u8>, mut cur: Span<u32>) {
        if cur.len == 0 { return }
        var pos: usize = cur[0] as usize
        let cap: usize = out.len
        var i: usize = 0
        for i < 256 limit 256 {
            let b: u8 = RawBuf.str_byte(s, at: i)
            if b == 0 { break }
            if pos < cap { out[pos] = b; pos = pos +% 1 }
            i = i +% 1
        }
        cur[0] = pos as u32
    }

    private fun put_reg(mut out: Span<u8>, mut cur: Span<u32>, _ r: u32) {
        if r >= 0xC000 { C11Buf.put_u32(mut out, mut cur, r & 0x3FFF); return }
        if r >= 0x8000 { C11Buf.put_w(mut out, mut cur, 0x7025, len: 2); C11Buf.put_u32(mut out, mut cur, r & 0x3FFF); return }
        C11Buf.put_w(mut out, mut cur, 0x7625, len: 2); C11Buf.put_u32(mut out, mut cur, r)
    }

    /// Renders opcodes `41..44` (`obj_zero`, `obj_set`, `obj_get`, `err_op`) to textual LLVM IR.
    pub fun render_obj_or_err(
        _ op: LlvmOp, dst: u32, lhs: u32, rhs: u32, aux: u64, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        switch op.code {
            case 41 {
                LlvmObjOps.put_s("  ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = insertvalue %al_obj zeroinitializer, i64 0, 0\n", mut out, mut cur)
            }
            case 42 {
                LlvmObjOps.put_s("  ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = insertvalue %al_obj ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, lhs)
                LlvmObjOps.put_s(", i64 ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, rhs)
                LlvmObjOps.put_s(", ", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, aux as u32); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 43 {
                LlvmObjOps.put_s("  ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = extractvalue %al_obj ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, lhs)
                LlvmObjOps.put_s(", ", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, rhs); C11Buf.put_b(mut out, mut cur, 10)
            }
            case 44 { LlvmObjOps.render_err_op(dst: dst, lhs: lhs, aux: aux, mut out, mut cur) }
            case 45 {
                LlvmObjOps.put_s("  %ss_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = insertvalue %al_span undef, ptr @.str.", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, rhs)
                LlvmObjOps.put_s(", 0\n  ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = insertvalue %al_span %ss_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmObjOps.put_s(", i64 ", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, aux as u32); LlvmObjOps.put_s(", 1\n", mut out, mut cur)
            }
            default {}
        }
    }

    private fun render_err_op(dst: u32, lhs: u32, aux: u64, mut out: Span<u8>, mut cur: Span<u32>) {
        switch aux {
            case 0 {
                LlvmObjOps.put_s("  store i64 ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, lhs)
                LlvmObjOps.put_s(", ptr @__al_err_val\n  store i1 true, ptr @__al_err_flag\n", mut out, mut cur)
            }
            case 1 {
                LlvmObjOps.put_s("  ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = load i1, ptr @__al_err_flag\n", mut out, mut cur)
            }
            case 2 { LlvmObjOps.put_s("  store i1 false, ptr @__al_err_flag\n", mut out, mut cur) }
            default {
                LlvmObjOps.put_s("  ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = load i64, ptr @__al_err_val\n", mut out, mut cur)
            }
        }
    }
}
