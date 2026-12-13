/// Strongly-Typed AST -> `LlvmBuilder` Expression Lowering (Zero String Concatenation!) (SH12).
///
/// Lowers expressions (`int`/`hex`/`bool`, unary, binary, short-circuit `&&`/`||`, ternary,
/// `StackBuf.alloc*`, `Span<T>` indexing & `.count`, `as` casts, and `SemaTable`-typed direct/struct calls)
/// strictly into nominal `LlvmVal`/`LlvmTy`/`LlvmOp` records via `LlvmBuilder`.
mod bootstrap.emit.llvm_lower_expr

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_builder
use bootstrap.emit.llvm_obj

/// Typed AST-to-`LlvmBuilder` expression lowering engine (zero strings!).
pub struct LlvmExprLower {
    pub fun parse_int(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 { LlvmObjOps.parse_int(src, tokens, ti) }

    pub fun lvar_bind(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, slot: LlvmVal, val_ty: LlvmTy, mut lvars: Span<u64>, mut bst: Span<u32>) { LlvmObjOps.lvar_bind_owner(src, tokens, name_tok, slot, val_ty, owner_tok: 0xFFFF_FFFF, mut lvars, mut bst) }
    pub fun lvar_bind_ssa(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, val: LlvmVal, mut lvars: Span<u64>, mut bst: Span<u32>) { LlvmObjOps.lvar_bind_ssa_owner(src, tokens, name_tok, val, owner_tok: 0xFFFF_FFFF, mut lvars, mut bst) }
    pub fun lvar_find(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal { LlvmObjOps.lvar_find(src, tokens, name_tok, lvars, bst) }

    private fun stackbuf_span_ty(_ src: Span<u8>, _ tokens: Span<u64>, _ mtok: u32) -> LlvmTy {
        let mt: u64 = (mtok as usize) < tokens.count ? tokens[mtok as usize] : 0
        if tok_len(mt) == 9 {
            let lo: usize = tok_off(mt) +% 8
            if lo < src.count && src[lo] == 52 { return LlvmTy.span_u64() }
            return LlvmTy.span_u32()
        }
        LlvmTy.span_u8()
    }

    private fun lower_stackbuf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mtok: u32, arg_off: usize, mut ir: Span<u64>, mut bst: Span<u32>
    ) -> LlvmVal {
        let arg_e: u32 = arg_off < extra.count ? AstArena.node_a(ast, extra[arg_off]) : 0
        let cnt: u64 = AstArena.node_kind(ast, arg_e) == AstKind.int_lit() ? LlvmObjOps.parse_int(src, tokens, AstArena.node_tok(ast, arg_e)) : 64
        LlvmBuilder.stack_span(mut ir, mut bst, span_ty: LlvmExprLower.stackbuf_span_ty(src, tokens, mtok), count: cnt)
    }

    private fun lower_short_circuit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32, is_and: bool,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let lv: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool), to: LlvmTy.i1())
        let pred_l: u32 = bst.count >= 30 ? bst[29] : 0xFFFF_FFFF
        let l_rhs: u32 = LlvmBuilder.next_lbl(mut bst); let l_end: u32 = LlvmBuilder.next_lbl(mut bst)
        LlvmBuilder.cond_br(mut ir, mut bst, lv, then_l: is_and ? l_rhs : l_end, else_l: is_and ? l_end : l_rhs)
        LlvmBuilder.label(mut ir, mut bst, l_rhs)
        let rv: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_b(ast, node), mut ir, mut bst, mut cpool), to: LlvmTy.i1())
        let pred_r: u32 = bst.count >= 30 ? bst[29] : l_rhs
        LlvmBuilder.br(mut ir, mut bst, to: l_end)
        LlvmBuilder.label(mut ir, mut bst, l_end)
        let short_v: LlvmVal = LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i1(), is_and ? 0 : 1)
        LlvmBuilder.phi2(mut ir, mut bst, ty: LlvmTy.i1(), val_a: short_v, lbl_a: pred_l, val_b: rv, lbl_b: pred_r)
    }

    private fun expected_arg_ty(
        _ syms: Span<u64>, sym_idx: u32, rt_kind: u32, arg_idx: usize, fallback_id: u32
    ) -> LlvmTy {
        if rt_kind == 1 { if arg_idx == 0 { return LlvmTy.ptr_ty() }; return LlvmTy.i64() }
        if rt_kind == 2 || rt_kind == 4 { return LlvmTy.i64() }
        if sym_idx != 0xFFFF_FFFF { return LlvmTy.from_sema(SemaTable.sym_param_ty(syms, sym_idx, arg_idx)) }
        LlvmTy.from_id(fallback_id)
    }

    private fun lower_ternary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let c: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
        let pair: usize = AstArena.node_b(ast, node) as usize
        let then_l: u32 = LlvmBuilder.next_lbl(mut bst)
        let else_l: u32 = LlvmBuilder.next_lbl(mut bst)
        let end_l: u32 = LlvmBuilder.next_lbl(mut bst)
        LlvmBuilder.cond_br(mut ir, mut bst, c, then_l: then_l, else_l: else_l)
        LlvmBuilder.label(mut ir, mut bst, then_l)
        let t: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, pair < extra.count ? extra[pair] : 0, mut ir, mut bst, mut cpool)
        let pred_t: u32 = bst.count >= 30 ? bst[29] : then_l
        LlvmBuilder.br(mut ir, mut bst, to: end_l)
        LlvmBuilder.label(mut ir, mut bst, else_l)
        let e_raw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, pair +% 1 < extra.count ? extra[pair +% 1] : 0, mut ir, mut bst, mut cpool)
        let e: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, e_raw, to: t.ty)
        let pred_e: u32 = bst.count >= 30 ? bst[29] : else_l
        LlvmBuilder.br(mut ir, mut bst, to: end_l)
        LlvmBuilder.label(mut ir, mut bst, end_l)
        return LlvmBuilder.phi2(mut ir, mut bst, ty: t.ty, val_a: t, lbl_a: pred_t, val_b: e, lbl_b: pred_e)
    }

    private fun lower_struct_ctor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let name_tok: u32 = AstArena.node_tok(ast, AstArena.node_a(ast, node))
        let arg_off: usize = AstArena.node_b(ast, node) as usize; let argc: usize = AstArena.node_aux(ast, node) as usize
        let sym_cnt: u32 = bst[25]
        let tok: u64 = (name_tok as usize) < tokens.count ? tokens[name_tok as usize] : 0
        if AstArena.tok_is_word(src, tok, 0x6C61566D766C4C, len: 7) {
            let a0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, arg_off < extra.count ? AstArena.node_a(ast, extra[arg_off]) : 0, mut ir, mut bst, mut cpool)
            let a1: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, arg_off +% 1 < extra.count ? AstArena.node_a(ast, extra[arg_off +% 1]) : 0, mut ir, mut bst, mut cpool)
            return LlvmBuilder.make_struct2(mut ir, mut bst, a0, a1)
        }
        if AstArena.tok_is_word(src, tok, 0x79546D766C4C, len: 6) || AstArena.tok_is_word(src, tok, 0x704F6D766C4C, len: 6) {
            let a0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, arg_off < extra.count ? AstArena.node_a(ast, extra[arg_off]) : 0, mut ir, mut bst, mut cpool)
            return LlvmBuilder.make_struct1(mut ir, mut bst, struct_ty: LlvmTy.from_id(AstArena.tok_is_word(src, tok, 0x704F6D766C4C, len: 6) ? 11 : 10), a0)
        }
        var cur_reg: u32 = LlvmObjOps.obj_zero(mut ir, mut bst).reg
        let n: usize = argc <= 8 ? argc : 8
        for i in 0..n {
            if arg_off +% i < extra.count {
                let fv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, extra[arg_off +% i]), mut ir, mut bst, mut cpool)
                cur_reg = LlvmObjOps.obj_set(mut ir, mut bst, LlvmVal(reg: cur_reg, ty: LlvmTy.user_obj()), field_idx: i as u32, fv).reg
            }
        }
        LlvmVal(reg: cur_reg, ty: LlvmTy.user_obj())
    }

    private fun lower_obj_field(
        _ src: Span<u8>, _ tokens: Span<u64>, _ syms: Span<u64>, _ lvars: Span<u64>,
        _ base: LlvmVal, btok: u32, mtok: u32, mut ir: Span<u64>, mut bst: Span<u32>
    ) -> LlvmVal {
        let otok: u32 = LlvmObjOps.lvar_owner(src, tokens, btok, lvars, bst)
        let fs: u32 = SemaTable.lookup(syms, sym_cnt: bst[25], SemaTable.qual_hash(src, tokens, owner_tok: otok, name_tok: mtok))
        let fidx: u32 = fs != 0xFFFF_FFFF ? SemaTable.sym_param_cnt(syms, fs) : 0
        let fty: LlvmTy = LlvmTy.from_id(fs != 0xFFFF_FFFF ? LlvmTy.from_sema(SemaTable.sym_ret_ty(syms, fs)).id : 5)
        LlvmObjOps.obj_get(mut ir, mut bst, base, field_idx: fidx, field_ty: fty)
    }

    private fun lower_member(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let base_n: u32 = AstArena.node_a(ast, node); let btok: u32 = AstArena.node_tok(ast, base_n)
        let mtok: u32 = AstArena.node_tok(ast, node)
        if LlvmExprLower.is_upper_ident(src, tokens, ast, callee: base_n, name_tok: btok) {
            let es: u32 = SemaTable.lookup(syms, sym_cnt: sym_cnt, SemaTable.qual_hash(src, tokens, owner_tok: btok, name_tok: mtok))
            if es != 0xFFFF_FFFF && SemaTable.sym_flags(syms, es) == 0x80 {
                return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i32(), SemaTable.sym_param_cnt(syms, es) as u64)
            }
        }
        let base: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, base_n, mut ir, mut bst, mut cpool)
        if base.ty.id == 10 || base.ty.id == 11 { return LlvmBuilder.get_field(mut ir, mut bst, base, field_idx: 0, field_ty: LlvmTy.i32()) }
        if base.ty.id == 12 {
            let is_ty: bool = (mtok as usize) < tokens.count && AstArena.tok_is_word(src, tokens[mtok as usize], 0x7974, len: 2)
            if is_ty { return LlvmBuilder.get_field(mut ir, mut bst, base, field_idx: 1, field_ty: LlvmTy.llvm_ty()) }
            return LlvmBuilder.get_field(mut ir, mut bst, base, field_idx: 0, field_ty: LlvmTy.i32())
        }
        if base.ty.id == 13 { return LlvmExprLower.lower_obj_field(src, tokens, syms, lvars, base, btok: btok, mtok: mtok, mut ir, mut bst) }
        if (mtok as usize) < tokens.count && AstArena.tok_is_word(src, tokens[mtok as usize], 0x727470, len: 3) { return LlvmBuilder.span_ptr(mut ir, mut bst, base) }
        LlvmBuilder.span_len(mut ir, mut bst, base)
    }

    private fun is_upper_ident(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32, name_tok: u32) -> bool {
        if AstArena.node_kind(ast, callee) != AstKind.ident() || (name_tok as usize) >= tokens.count { return false }
        let off: usize = tok_off(tokens[name_tok as usize]); off < src.count && src[off] >= 65 && src[off] <= 90
    }

    private fun resolve_call_owner(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ lvars: Span<u64>, _ bst: Span<u32>, callee: u32) -> u32 {
        if AstArena.node_kind(ast, callee) != AstKind.member() { return 0xFFFF_FFFF }
        let recv_n: u32 = AstArena.node_a(ast, callee); let btok: u32 = AstArena.node_tok(ast, recv_n)
        if LlvmExprLower.is_upper_ident(src, tokens, ast, callee: recv_n, name_tok: btok) { return btok }
        LlvmObjOps.lvar_owner(src, tokens, btok, lvars, bst)
    }

    private fun is_rawbuf_u_method(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> bool { (mtok as usize) < tokens.count && tok_off(tokens[mtok as usize]) < src.count && src[tok_off(tokens[mtok as usize])] == 117 }
    private fun builtin_rt_kind(_ src: Span<u8>, _ tokens: Span<u64>, owner_tok: u32, mtok: u32) -> u32 {
        if owner_tok == 0xFFFF_FFFF || (owner_tok as usize) >= tokens.count { return 0 }
        let ot: u64 = tokens[owner_tok as usize]; let oo: usize = tok_off(ot); if oo >= src.count { return 0 }
        let b0: u8 = src[oo]
        if b0 == 82 && AstArena.tok_is_word(src, ot, 0x667542776152, len: 6) { return LlvmExprLower.is_rawbuf_u_method(src, tokens, mtok) ? 4 : 1 }
        if b0 == 72 && AstArena.tok_is_word(src, ot, 0x66754270616548, len: 7) { return (mtok as usize) < tokens.count && AstArena.tok_is_word(src, tokens[mtok as usize], 0x65657266, len: 4) ? 3 : 2 }
        0
    }
    private fun rawbuf_ret_id(_ src: Span<u8>, _ tokens: Span<u64>, mtok: u32) -> u32 {
        let mo: usize = (mtok as usize) < tokens.count ? tok_off(tokens[mtok as usize]) : src.count; let m0: u8 = mo < src.count ? src[mo] : 0
        if m0 == 97 { return LlvmTy.ptr_ty().id }; if m0 == 109 { return LlvmExprLower.stackbuf_span_ty(src, tokens, mtok).id }
        if m0 == 115 { return mo +% 2 < src.count && src[mo +% 2] == 111 ? 0 : LlvmTy.i8().id }; LlvmTy.i64().id
    }
    private fun builtin_ret_id(_ src: Span<u8>, _ tokens: Span<u64>, rt_kind: u32, mtok: u32) -> u32 {
        if rt_kind == 3 { return 0 }; if rt_kind == 2 { return LlvmExprLower.stackbuf_span_ty(src, tokens, mtok).id }; if rt_kind == 4 { return LlvmTy.ptr_ty().id }; LlvmExprLower.rawbuf_ret_id(src, tokens, mtok)
    }

    private fun is_stackbuf_callee(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32) -> bool {
        if AstArena.node_kind(ast, callee) != AstKind.member() { return false }
        let btok: u32 = AstArena.node_tok(ast, AstArena.node_a(ast, callee))
        return (btok as usize) < tokens.count && AstArena.tok_is_word(src, tokens[btok as usize], 0x6675426B63617453, len: 8)
    }

    private fun lower_call(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let callee: u32 = AstArena.node_a(ast, node); let name_tok: u32 = AstArena.node_tok(ast, callee)
        let arg_off: usize = AstArena.node_b(ast, node) as usize; let argc: usize = AstArena.node_aux(ast, node) as usize
        if LlvmExprLower.is_upper_ident(src, tokens, ast, callee: callee, name_tok: name_tok) {
            if (name_tok as usize) < tokens.count && AstArena.tok_is_word(src, tokens[name_tok as usize], 0x6E617053, len: 4) { return LlvmObjOps.lower_span_ctor(src, tokens, ast, extra, node, mut ir, mut bst) }
            return LlvmExprLower.lower_struct_ctor(src, tokens, ast, extra, syms, lvars, node, mut ir, mut bst, mut cpool)
        }
        if LlvmExprLower.is_stackbuf_callee(src, tokens, ast, callee: callee) { return LlvmExprLower.lower_stackbuf(src, tokens, ast, extra, mtok: name_tok, arg_off: arg_off, mut ir, mut bst) }
        let owner_tok: u32 = LlvmExprLower.resolve_call_owner(src, tokens, ast, lvars, bst, callee: callee)
        let sym_idx: u32 = SemaTable.lookup(syms, sym_cnt: sym_cnt, SemaTable.qual_hash(src, tokens, owner_tok: owner_tok, name_tok: name_tok))
        let rtk: u32 = LlvmExprLower.builtin_rt_kind(src, tokens, owner_tok: owner_tok, mtok: name_tok)
        let ret_id: u32 = rtk != 0 ? LlvmExprLower.builtin_ret_id(src, tokens, rt_kind: rtk, mtok: name_tok) : (sym_idx != 0xFFFF_FFFF ? LlvmTy.from_sema(SemaTable.sym_ret_ty(syms, sym_idx)).id : 5)
        var arg_regs: Span<u32> = StackBuf.alloc_u32(16); var arg_tys: Span<u32> = StackBuf.alloc_u32(16); var n_args: usize = 0
        if AstArena.node_kind(ast, callee) == AstKind.member() && !LlvmExprLower.is_upper_ident(src, tokens, ast, callee: AstArena.node_a(ast, callee), name_tok: AstArena.node_tok(ast, AstArena.node_a(ast, callee))) {
            let sv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, callee), mut ir, mut bst, mut cpool)
            arg_regs[0] = sv.reg; arg_tys[0] = sv.ty.id; n_args = 1
        }
        for i in 0..argc {
            if arg_off +% i < extra.count && n_args < 16 {
                let raw_v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, extra[arg_off +% i]), mut ir, mut bst, mut cpool)
                let coerced: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, raw_v, to: LlvmExprLower.expected_arg_ty(syms, sym_idx: sym_idx, rt_kind: rtk, arg_idx: n_args, fallback_id: raw_v.ty.id))
                arg_regs[n_args] = coerced.reg; arg_tys[n_args] = coerced.ty.id; n_args = n_args +% 1
            }
        }
        LlvmBuilder.call_direct(mut ir, mut bst, mut cpool, owner_tok: owner_tok, name_tok: name_tok, arg_regs, arg_tys, argc: n_args, ret_ty: LlvmTy.from_id(ret_id))
    }

    private fun lower_try(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
        let err: LlvmVal = LlvmObjOps.check_err(mut ir, mut bst)
        let l_err: u32 = LlvmBuilder.next_lbl(mut bst); let l_ok: u32 = LlvmBuilder.next_lbl(mut bst)
        let catch_tag: u32 = bst.count >= 31 ? bst[30] : 0
        LlvmBuilder.cond_br(mut ir, mut bst, err, then_l: catch_tag != 0 ? (catch_tag -% 1) : l_err, else_l: l_ok)
        if catch_tag == 0 { LlvmBuilder.label(mut ir, mut bst, l_err); LlvmBuilder.ret_default(mut ir, mut bst, expected: LlvmTy.from_id(bst[24])) }
        LlvmBuilder.label(mut ir, mut bst, l_ok)
        v
    }

    /// Lowers span-typed binding initializers (`let s: Span<u8> = "abc"` and `var h: Span<u32> = [...]`).
    pub fun lower_typed_init(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, init_n: u32, ty: LlvmTy,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let ik: u32 = AstArena.node_kind(ast, init_n)
        if ik == AstKind.str_lit() && ty.id == 7 {
            let sid: u32 = bst.count >= 27 ? bst[26] : 0
            if bst.count >= 27 { bst[26] = sid +% 1 }
            let ti: u32 = AstArena.node_tok(ast, init_n)
            let rl: usize = (ti as usize) < tokens.count ? tok_len(tokens[ti as usize]) : 2
            return LlvmObjOps.str_span_const(mut ir, mut bst, str_tok: ti, str_id: sid, count: (rl >= 2 ? (rl -% 2) : 0) as u64)
        }
        if ik == AstKind.struct_lit() && ty.id >= 7 && ty.id <= 9 {
            let off: usize = AstArena.node_a(ast, init_n) as usize; let cnt: usize = AstArena.node_b(ast, init_n) as usize
            let sp: LlvmVal = LlvmBuilder.stack_span(mut ir, mut bst, span_ty: ty, count: cnt as u64)
            for i in 0..cnt {
                if off +% i < extra.count {
                    let ev: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, extra[off +% i], mut ir, mut bst, mut cpool)
                    LlvmBuilder.store_span(mut ir, mut bst, sp, LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), i as u64), ev)
                }
            }
            return sp
        }
        LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, init_n, mut ir, mut bst, mut cpool)
    }

    private fun lower_slice_bound(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, bnd_n: u32, sp: LlvmVal, is_end: bool,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        if bnd_n != 0 { return LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, bnd_n, mut ir, mut bst, mut cpool) }
        if is_end { return LlvmBuilder.span_len(mut ir, mut bst, sp) }
        LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0)
    }

    private fun lower_slice(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
        let off: usize = AstArena.node_b(ast, node) as usize
        let lo_v: LlvmVal = LlvmExprLower.lower_slice_bound(src, tokens, ast, extra, syms, lvars, bnd_n: off < extra.count ? extra[off] : 0, sp: sp, is_end: false, mut ir, mut bst, mut cpool)
        let raw_hi: LlvmVal = LlvmExprLower.lower_slice_bound(src, tokens, ast, extra, syms, lvars, bnd_n: off +% 1 < extra.count ? extra[off +% 1] : 0, sp: sp, is_end: true, mut ir, mut bst, mut cpool)
        let hi_reg: u32 = AstArena.node_aux(ast, node) != 0 ? LlvmBuilder.binop(mut ir, mut bst, LlvmOp.add(), raw_hi, LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 1)).reg : raw_hi.reg
        let new_len: LlvmVal = LlvmBuilder.binop(mut ir, mut bst, LlvmOp.sub(), LlvmVal(reg: hi_reg, ty: raw_hi.ty), lo_v)
        LlvmObjOps.span_slice(mut ir, mut bst, sp, lo: lo_v, new_len: new_len)
    }

    /// Lowers any expression AST node into typed `LlvmBuilder` SSA instructions (zero strings!).
    pub fun lower(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        if node == 0 { return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0) }
        switch AstArena.node_kind(ast, node) {
            case 30 { return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), LlvmExprLower.parse_int(src, tokens, AstArena.node_tok(ast, node))) }
            case 31 { return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i1(), AstArena.node_aux(ast, node) != 0 ? 1 : 0) }
            case 32 {
                let sid: u32 = bst.count >= 27 ? bst[26] : 0
                if bst.count >= 27 { bst[26] = sid +% 1 }
                return LlvmBuilder.str_const(mut ir, mut bst, str_tok: AstArena.node_tok(ast, node), str_id: sid)
            }
            case 34 {
                let si: LlvmVal = LlvmExprLower.lvar_find(src, tokens, AstArena.node_tok(ast, node), lvars, bst)
                if si.reg >= 0x10000 { return LlvmVal(reg: si.reg & 0xFFFF, ty: si.ty) }
                return LlvmBuilder.load(mut ir, mut bst, LlvmVal(reg: si.reg, ty: LlvmTy.ptr_ty()), si.ty)
            }
            case 35 {
                let sub: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
                let op: u32 = AstArena.node_aux(ast, node)
                if op == 53 { return LlvmBuilder.binop(mut ir, mut bst, LlvmOp.sub(), LlvmBuilder.iconst(mut ir, mut bst, sub.ty, 0), sub) }
                if op == 70 { return LlvmBuilder.binop(mut ir, mut bst, LlvmOp.bit_xor(), sub, LlvmBuilder.iconst(mut ir, mut bst, sub.ty, 0xFFFF_FFFF_FFFF_FFFF)) }
                return LlvmBuilder.icmp(mut ir, mut bst, LlvmOp.icmp_eq(), sub, LlvmBuilder.iconst(mut ir, mut bst, sub.ty, 0))
            }
            case 36 {
                let op: u32 = AstArena.node_aux(ast, node)
                if op == 66 || op == 68 {
                    return LlvmExprLower.lower_short_circuit(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, node, is_and: op == 66, mut ir, mut bst, mut cpool)
                }
                let l: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
                let r: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_b(ast, node), mut ir, mut bst, mut cpool)
                let lop: LlvmOp = LlvmOp.from_tok_op(op)
                if LlvmOp.is_cmp(lop) { return LlvmBuilder.icmp(mut ir, mut bst, lop, l, r) }
                return LlvmBuilder.binop(mut ir, mut bst, lop, l, r)
            }
            case 37 { return LlvmExprLower.lower_ternary(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, node, mut ir, mut bst, mut cpool) }
            case 38 { return LlvmExprLower.lower_call(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, node, mut ir, mut bst, mut cpool) }
            case 39 {
                let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
                let ix: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_b(ast, node), mut ir, mut bst, mut cpool)
                return LlvmBuilder.load_span(mut ir, mut bst, sp, ix)
            }
            case 40 { return LlvmExprLower.lower_member(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, node, mut ir, mut bst, mut cpool) }
            case 41 {
                let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
                return LlvmBuilder.coerce(mut ir, mut bst, v, to: LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, AstArena.node_b(ast, node))))
            }
            case 44 { return LlvmExprLower.lower_try(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, node, mut ir, mut bst, mut cpool) }
            case 46 { return LlvmExprLower.lower_slice(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, node, mut ir, mut bst, mut cpool) }
            default { return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0) }
        }
        LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0)
    }
}
