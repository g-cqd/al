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
            if off +% i >= src.count || src[off +% i] == 95 { continue }
            let b: u8 = src[off +% i]
            let d: u64 = b >= 48 && b <= 57 ? ((b - 48) as u64) : (b >= 97 && b <= 102 ? ((b - 87) as u64) : ((b - 55) as u64))
            acc = (acc << 4) | d
        }
        acc
    }

    pub fun parse_int(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 {
        if (ti as usize) >= tokens.count { return 0 }
        let tok: u64 = tokens[ti as usize]; let off: usize = tok_off(tok); let len: usize = tok_len(tok)
        if len >= 2 && off +% 1 < src.count && src[off] == 48 && (src[off +% 1] == 120 || src[off +% 1] == 88) {
            return LlvmObjOps.parse_hex(src, off: off, len: len)
        }
        var acc: u64 = 0
        for i in 0..len {
            if off +% i < src.count && src[off +% i] >= 48 && src[off +% i] <= 57 { acc = (acc *% 10) +% ((src[off +% i] - 48) as u64) }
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
        if (name_tok as usize) >= tokens.count { return }
        let n: usize = bst[5] as usize; let base: usize = n *% 3
        if base +% 2 < lvars.count {
            lvars[base] = AstArena.tok_hash(src, tokens[name_tok as usize])
            lvars[base +% 1] = slot.reg as u64; lvars[base +% 2] = (val_ty.id as u64) | ((owner_tok as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
    }

    pub fun lvar_bind_ssa_owner(
        _ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, val: LlvmVal, owner_tok: u32,
        mut lvars: Span<u64>, mut bst: Span<u32>
    ) {
        if (name_tok as usize) >= tokens.count { return }
        let n: usize = bst[5] as usize; let base: usize = n *% 3
        if base +% 2 < lvars.count {
            lvars[base] = AstArena.tok_hash(src, tokens[name_tok as usize])
            lvars[base +% 1] = (val.reg as u64) | 0x10000; lvars[base +% 2] = (val.ty.id as u64) | ((owner_tok as u64) << 32)
            bst[5] = (n +% 1) as u32
        }
    }

    pub fun lvar_find(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal {
        if (name_tok as usize) >= tokens.count { return LlvmVal(reg: 0, ty: LlvmTy.void_ty()) }
        let h: u64 = AstArena.tok_hash(src, tokens[name_tok as usize]); var i: usize = bst[5] as usize
        for i > 0 limit 128 {
            i = i -% 1; let base: usize = i *% 3
            if base +% 2 < lvars.count && lvars[base] == h {
                return LlvmVal(reg: lvars[base +% 1] as u32, ty: LlvmTy.from_id((lvars[base +% 2] & 0xFFFF_FFFF) as u32))
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.void_ty())
    }

    pub fun lvar_owner(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> u32 {
        if (name_tok as usize) >= tokens.count { return 0xFFFF_FFFF }
        let h: u64 = AstArena.tok_hash(src, tokens[name_tok as usize]); var i: usize = bst[5] as usize
        for i > 0 limit 128 {
            i = i -% 1; let base: usize = i *% 3
            if base +% 2 < lvars.count && lvars[base] == h { return ((lvars[base +% 2] >> 32) & 0xFFFF_FFFF) as u32 }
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

    /// Emits a zero-copy `Span<u8>` (`%al_span { ptr @.str.<id>, i64 count }`) from a string literal.
    pub fun str_span_const(mut ir: Span<u64>, mut bst: Span<u32>, str_tok: u32, str_id: u32, count: u64) -> LlvmVal {
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        if bst.count >= 28 { bst[27] = 1 }
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.str_span(), LlvmTy.span_u8(), dst: r, lhs: str_tok, rhs: str_id, aux: count)
        LlvmVal(reg: r, ty: LlvmTy.span_u8())
    }

    /// Emits a zero-copy sub-span (`{ gep(span.ptr, lo), new_len }`) preserving the span element type.
    pub fun span_slice(mut ir: Span<u64>, mut bst: Span<u32>, _ sp: LlvmVal, lo: LlvmVal, new_len: LlvmVal) -> LlvmVal {
        let lo64: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, lo, to: LlvmTy.i64())
        let len64: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, new_len, to: LlvmTy.i64())
        let r: u32 = LlvmBuilder.next_vreg(mut bst)
        LlvmBuilder.push(mut ir, mut bst, LlvmOp.span_slice(), sp.ty, dst: r, lhs: sp.reg, rhs: lo64.reg, aux: len64.reg as u64)
        LlvmVal(reg: r, ty: sp.ty)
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
        if cur.count == 0 { return }
        var pos: usize = cur[0] as usize
        let cap: usize = out.count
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

    /// Renders opcodes `41..46` (`obj_zero`, `obj_set`, `obj_get`, `err_op`, `str_span`, `span_slice`) to textual LLVM IR.
    pub fun render_obj_or_err(
        _ op: LlvmOp, _ ty: LlvmTy, dst: u32, lhs: u32, rhs: u32, aux: u64, mut out: Span<u8>, mut cur: Span<u32>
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
            case 46 {
                LlvmObjOps.put_s("  %slp_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = extractvalue %al_span ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, lhs)
                LlvmObjOps.put_s(", 0\n  %slg_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = getelementptr inbounds ", mut out, mut cur)
                LlvmObjOps.put_s(ty.id == 9 ? "i64" : (ty.id == 8 ? "i32" : "i8"), mut out, mut cur)
                LlvmObjOps.put_s(", ptr %slp_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmObjOps.put_s(", i64 ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, rhs)
                LlvmObjOps.put_s("\n  %sls_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = insertvalue %al_span undef, ptr %slg_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmObjOps.put_s(", 0\n  ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, dst)
                LlvmObjOps.put_s(" = insertvalue %al_span %sls_", mut out, mut cur); C11Buf.put_u32(mut out, mut cur, dst)
                LlvmObjOps.put_s(", i64 ", mut out, mut cur); LlvmObjOps.put_reg(mut out, mut cur, aux as u32)
                LlvmObjOps.put_s(", 1\n", mut out, mut cur)
            }
            default {}
        }
    }

    /// Emits `declare <ret> @name(<param_tys>)\n` for `native fun` C-ABI externs (deduped via `cur[10..32]`).
    pub fun render_extern_decl(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fn_node: u32, p_off: usize, p_cnt: usize, ret_ty: LlvmTy, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let fn_tok: u32 = AstArena.node_tok(ast, fn_node)
        if cur.count >= 32 && (fn_tok as usize) < tokens.count { let h: u32 = (AstArena.tok_hash(src, tokens[fn_tok as usize]) as u32) | 1; for k in 10..32 { if cur[k] == h { return }; if cur[k] == 0 { cur[k] = h; break } } }
        C11Buf.put_w(mut out, mut cur, 0x206572616C636564, len: 8); LlvmObjOps.put_ty_quick(mut out, mut cur, ret_ty)
        C11Buf.put_w(mut out, mut cur, 0x4020, len: 2); C11Buf.put_tok(src, tokens, fn_tok, mut out, mut cur); C11Buf.put_b(mut out, mut cur, 40)
        for i in 0..p_cnt {
            if i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
            if p_off +% i < extra.count { LlvmObjOps.put_ty_quick(mut out, mut cur, LlvmObjOps.param_llvm_ty(src, tokens, ast, extra[p_off +% i])) }
        }; C11Buf.put_w(mut out, mut cur, 0x0A29, len: 2)
    }

    /// Emits `define [internal] <ret> @[Owner__]name(<params>) nounwind {\nentry:\n`.
    pub fun render_fn_header(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fn_node: u32, owner_tok: u32, p_off: usize, p_cnt: usize, ret_ty: LlvmTy,
        mut out: Span<u8>, mut cur: Span<u32>
    ) {
        C11Buf.put_w(mut out, mut cur, 0x20656E69666564, len: 7)
        if owner_tok != 0xFFFF_FFFF { C11Buf.put_w(mut out, mut cur, 0x6C616E7265746E69, len: 8); C11Buf.put_b(mut out, mut cur, 32) }
        LlvmObjOps.put_ty_quick(mut out, mut cur, ret_ty); C11Buf.put_w(mut out, mut cur, 0x4020, len: 2)
        if owner_tok != 0xFFFF_FFFF { C11Buf.put_tok(src, tokens, owner_tok, mut out, mut cur); C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2) }
        C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, fn_node), mut out, mut cur); C11Buf.put_b(mut out, mut cur, 40)
        for i in 0..p_cnt {
            if i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
            if p_off +% i < extra.count {
                LlvmObjOps.put_ty_quick(mut out, mut cur, LlvmObjOps.param_llvm_ty(src, tokens, ast, extra[p_off +% i]))
                C11Buf.put_w(mut out, mut cur, 0x702520, len: 3); C11Buf.put_u32(mut out, mut cur, i as u32)
            }
        }
        C11Buf.put_w(mut out, mut cur, 0x6E756F6E2029, len: 6); C11Buf.put_w(mut out, mut cur, 0x0A7B20646E6977, len: 7)
        C11Buf.put_w(mut out, mut cur, 0x0A3A7972746E65, len: 7)
    }

    private fun put_ty_quick(mut out: Span<u8>, mut cur: Span<u32>, _ ty: LlvmTy) {
        switch ty.id {
            case 0 { C11Buf.put_w(mut out, mut cur, 0x64696F76, len: 4) }; case 1 { C11Buf.put_w(mut out, mut cur, 0x3169, len: 2) }
            case 2 { C11Buf.put_w(mut out, mut cur, 0x3869, len: 2) }; case 3 { C11Buf.put_w(mut out, mut cur, 0x363169, len: 3) }
            case 4 { C11Buf.put_w(mut out, mut cur, 0x323369, len: 3) }; case 5 { C11Buf.put_w(mut out, mut cur, 0x343669, len: 3) }
            case 6 { C11Buf.put_w(mut out, mut cur, 0x727470, len: 3) }; case 7, 8, 9 { C11Buf.put_w(mut out, mut cur, 0x6E6170735F6C6125, len: 8) }
            case 10 { C11Buf.put_w(mut out, mut cur, 0x79546D766C4C25, len: 7) }; case 11 { C11Buf.put_w(mut out, mut cur, 0x704F6D766C4C25, len: 7) }
            case 12 { C11Buf.put_w(mut out, mut cur, 0x6C61566D766C4C25, len: 8) }; case 13 { C11Buf.put_w(mut out, mut cur, 0x6A626F5F6C6125, len: 7) }
            default { C11Buf.put_w(mut out, mut cur, 0x343669, len: 3) }
        }
    }

    /// Lowers `Span<T>(capacity: N)` to a zero-initialized stack-backed `%al_span`.
    pub fun lower_span_ctor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut ir: Span<u64>, mut bst: Span<u32>
    ) -> LlvmVal {
        let etok: u32 = AstArena.node_tok(ast, node); let arg_off: usize = AstArena.node_b(ast, node) as usize
        let is_u64: bool = (etok as usize) < tokens.count && AstArena.tok_is_word(src, tokens[etok as usize], 0x343675, len: 3)
        let is_u32: bool = (etok as usize) < tokens.count && AstArena.tok_is_word(src, tokens[etok as usize], 0x323375, len: 3)
        let sty: LlvmTy = LlvmTy.from_id(is_u64 ? 9 : (is_u32 ? 8 : 7))
        let arg_e: u32 = arg_off < extra.count ? AstArena.node_a(ast, extra[arg_off]) : 0
        let cnt: u64 = AstArena.node_kind(ast, arg_e) == AstKind.int_lit() ? LlvmObjOps.parse_int(src, tokens, AstArena.node_tok(ast, arg_e)) : 64
        LlvmBuilder.stack_span(mut ir, mut bst, span_ty: sty, count: cnt)
    }

    /// Lowers `let [a, b, ...rest] = sp` partial iterable decomposition into SSA element loads + zero-copy sub-span.
    pub fun lower_decomp_stmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ sp: LlvmVal, _ node: u32, mut lvars: Span<u64>, mut ir: Span<u64>, mut bst: Span<u32>
    ) {
        let aux: u32 = AstArena.node_aux(ast, node); let pcnt: usize = (aux & 0xFF) as usize
        let has_rest: bool = ((aux >> 8) & 1) != 0; let off: usize = AstArena.node_b(ast, node) as usize
        for i in 0..pcnt {
            if off +% i < extra.count {
                let ev: LlvmVal = LlvmBuilder.load_span(mut ir, mut bst, sp, LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), i as u64))
                LlvmObjOps.lvar_bind_ssa_owner(src, tokens, extra[off +% i], ev, owner_tok: 0xFFFF_FFFF, mut lvars, mut bst)
            }
        }
        if has_rest && off +% pcnt < extra.count {
            let lo: LlvmVal = LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), pcnt as u64)
            let nlen: LlvmVal = LlvmBuilder.binop(mut ir, mut bst, LlvmOp.sub(), LlvmBuilder.span_len(mut ir, mut bst, sp), lo)
            let sub: LlvmVal = LlvmObjOps.span_slice(mut ir, mut bst, sp, lo: lo, new_len: nlen)
            LlvmObjOps.lvar_bind_ssa_owner(src, tokens, extra[off +% pcnt], sub, owner_tok: 0xFFFF_FFFF, mut lvars, mut bst)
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
