/// Strongly-Typed AST -> `LlvmBuilder` Expression Lowering (Zero String Concatenation!) (SH12).
///
/// Lowers expressions (`int`/`hex`/`bool`, unary, binary, short-circuit `&&`/`||`, ternary,
/// `StackBuf.alloc*`, `Span<T>` indexing & `.len`, `as` casts, and `SemaTable`-typed direct/struct calls)
/// strictly into nominal `LlvmVal`/`LlvmTy`/`LlvmOp` records via `LlvmBuilder`.
mod bootstrap.emit.llvm_lower_expr

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_builder

/// Typed AST-to-`LlvmBuilder` expression lowering engine (zero strings!).
pub struct LlvmExprLower {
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
            return LlvmExprLower.parse_hex(src, off: off, len: len)
        }
        var acc: u64 = 0
        for i in 0..len {
            if off +% i < src.len && src[off +% i] >= 48 && src[off +% i] <= 57 { acc = (acc *% 10) +% ((src[off +% i] - 48) as u64) }
        }
        acc
    }

    pub fun lvar_bind(
        _ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, slot: LlvmVal, val_ty: LlvmTy,
        mut lvars: Span<u64>, mut bst: Span<u32>
    ) {
        if (name_tok as usize) >= tokens.len { return }
        let h: u64 = AstArena.tok_hash(src, tokens[name_tok as usize])
        let n: usize = bst[5] as usize; let base: usize = n *% 3
        if base +% 2 < lvars.len {
            lvars[base] = h; lvars[base +% 1] = slot.reg as u64; lvars[base +% 2] = val_ty.id as u64
            bst[5] = (n +% 1) as u32
        }
    }

    /// Binds an immutable `let` or parameter directly to its SSA value handle (`0x10000` flag -> ZERO `alloca`/`load`/`store`!).
    pub fun lvar_bind_ssa(
        _ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, val: LlvmVal,
        mut lvars: Span<u64>, mut bst: Span<u32>
    ) {
        if (name_tok as usize) >= tokens.len { return }
        let h: u64 = AstArena.tok_hash(src, tokens[name_tok as usize])
        let n: usize = bst[5] as usize; let base: usize = n *% 3
        if base +% 2 < lvars.len {
            lvars[base] = h; lvars[base +% 1] = (val.reg as u64) | 0x10000; lvars[base +% 2] = val.ty.id as u64
            bst[5] = (n +% 1) as u32
        }
    }

    pub fun lvar_find(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal {
        if (name_tok as usize) >= tokens.len { return LlvmVal(reg: 0, ty: LlvmTy.void_ty()) }
        let h: u64 = AstArena.tok_hash(src, tokens[name_tok as usize])
        var i: usize = bst[5] as usize
        for i > 0 limit 128 {
            i = i -% 1; let base: usize = i *% 3
            if base +% 2 < lvars.len && lvars[base] == h {
                return LlvmVal(reg: lvars[base +% 1] as u32, ty: LlvmTy.from_id(lvars[base +% 2] as u32))
            }
        }
        LlvmVal(reg: 0, ty: LlvmTy.void_ty())
    }

    private fun stackbuf_span_ty(_ src: Span<u8>, _ tokens: Span<u64>, _ mtok: u32) -> LlvmTy {
        let mt: u64 = (mtok as usize) < tokens.len ? tokens[mtok as usize] : 0
        if tok_len(mt) == 9 {
            let lo: usize = tok_off(mt) +% 8
            if lo < src.len && src[lo] == 52 { return LlvmTy.span_u64() }
            return LlvmTy.span_u32()
        }
        LlvmTy.span_u8()
    }

    private fun lower_stackbuf(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mtok: u32, arg_off: usize, mut ir: Span<u64>, mut bst: Span<u32>
    ) -> LlvmVal {
        let sty: LlvmTy = LlvmExprLower.stackbuf_span_ty(src, tokens, mtok)
        let arg_e: u32 = arg_off < extra.len ? AstArena.node_a(ast, extra[arg_off]) : 0
        let cnt: u64 = AstArena.node_kind(ast, arg_e) == AstKind.int_lit()
            ? LlvmExprLower.parse_int(src, tokens, AstArena.node_tok(ast, arg_e)) : 64
        LlvmBuilder.stack_span(mut ir, mut bst, span_ty: sty, count: cnt)
    }

    private fun lower_short_circuit(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32, is_and: bool,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let lv: LlvmVal = LlvmBuilder.coerce(
            mut ir, mut bst,
            LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool),
            to: LlvmTy.i1()
        )
        let pred_l: u32 = bst.len >= 30 ? bst[29] : 0xFFFF_FFFF
        let l_rhs: u32 = LlvmBuilder.next_lbl(mut bst); let l_end: u32 = LlvmBuilder.next_lbl(mut bst)
        LlvmBuilder.cond_br(mut ir, mut bst, lv, then_l: is_and ? l_rhs : l_end, else_l: is_and ? l_end : l_rhs)
        LlvmBuilder.label(mut ir, mut bst, l_rhs)
        let rv: LlvmVal = LlvmBuilder.coerce(
            mut ir, mut bst,
            LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_b(ast, node), mut ir, mut bst, mut cpool),
            to: LlvmTy.i1()
        )
        let pred_r: u32 = bst.len >= 30 ? bst[29] : l_rhs
        LlvmBuilder.br(mut ir, mut bst, to: l_end)
        LlvmBuilder.label(mut ir, mut bst, l_end)
        let short_v: LlvmVal = LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i1(), is_and ? 0 : 1)
        LlvmBuilder.phi2(mut ir, mut bst, ty: LlvmTy.i1(), val_a: short_v, lbl_a: pred_l, val_b: rv, lbl_b: pred_r)
    }

    private fun expected_arg_ty(
        _ syms: Span<u64>, sym_idx: u32, is_str_byte: bool, arg_idx: usize, fallback_id: u32
    ) -> LlvmTy {
        if is_str_byte {
            if arg_idx == 0 { return LlvmTy.ptr_ty() }
            return LlvmTy.i64()
        }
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
        let t: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, pair < extra.len ? extra[pair] : 0, mut ir, mut bst, mut cpool)
        let pred_t: u32 = bst.len >= 30 ? bst[29] : then_l
        LlvmBuilder.br(mut ir, mut bst, to: end_l)
        LlvmBuilder.label(mut ir, mut bst, else_l)
        let e_raw: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, pair +% 1 < extra.len ? extra[pair +% 1] : 0, mut ir, mut bst, mut cpool)
        let e: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, e_raw, to: t.ty)
        let pred_e: u32 = bst.len >= 30 ? bst[29] : else_l
        LlvmBuilder.br(mut ir, mut bst, to: end_l)
        LlvmBuilder.label(mut ir, mut bst, end_l)
        return LlvmBuilder.phi2(mut ir, mut bst, ty: t.ty, val_a: t, lbl_a: pred_t, val_b: e, lbl_b: pred_e)
    }

    private fun lower_struct_ctor(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, name_tok: u32, arg_off: usize,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let tok: u64 = (name_tok as usize) < tokens.len ? tokens[name_tok as usize] : 0
        let a0: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, arg_off < extra.len ? AstArena.node_a(ast, extra[arg_off]) : 0, mut ir, mut bst, mut cpool)
        if AstArena.tok_is_word(src, tok, 0x6C61566D766C4C, len: 7) {
            let a1: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, arg_off +% 1 < extra.len ? AstArena.node_a(ast, extra[arg_off +% 1]) : 0, mut ir, mut bst, mut cpool)
            return LlvmBuilder.make_struct2(mut ir, mut bst, a0, a1)
        }
        let st_ty: LlvmTy = LlvmTy.from_id(AstArena.tok_is_word(src, tok, 0x704F6D766C4C, len: 6) ? 11 : 10)
        LlvmBuilder.make_struct1(mut ir, mut bst, struct_ty: st_ty, a0)
    }

    private fun lower_member(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let base: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
        if base.ty.id == 10 || base.ty.id == 11 {
            return LlvmBuilder.get_field(mut ir, mut bst, base, field_idx: 0, field_ty: LlvmTy.i32())
        }
        if base.ty.id == 12 {
            let mtok: u32 = AstArena.node_tok(ast, node)
            let is_ty: bool = (mtok as usize) < tokens.len && AstArena.tok_is_word(src, tokens[mtok as usize], 0x7974, len: 2)
            if is_ty { return LlvmBuilder.get_field(mut ir, mut bst, base, field_idx: 1, field_ty: LlvmTy.llvm_ty()) }
            return LlvmBuilder.get_field(mut ir, mut bst, base, field_idx: 0, field_ty: LlvmTy.i32())
        }
        LlvmBuilder.span_len(mut ir, mut bst, base)
    }

    private fun is_upper_ident(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, callee: u32, name_tok: u32) -> bool {
        if AstArena.node_kind(ast, callee) != AstKind.ident() || (name_tok as usize) >= tokens.len { return false }
        let off: usize = tok_off(tokens[name_tok as usize])
        off < src.len && src[off] >= 65 && src[off] <= 90
    }

    private fun lower_call(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) -> LlvmVal {
        let callee: u32 = AstArena.node_a(ast, node)
        let arg_off: usize = AstArena.node_b(ast, node) as usize
        let argc: usize = AstArena.node_aux(ast, node) as usize
        var owner_tok: u32 = 0xFFFF_FFFF; var name_tok: u32 = AstArena.node_tok(ast, callee)
        if LlvmExprLower.is_upper_ident(src, tokens, ast, callee: callee, name_tok: name_tok) {
            return LlvmExprLower.lower_struct_ctor(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars, name_tok: name_tok, arg_off: arg_off, mut ir, mut bst, mut cpool)
        }
        if AstArena.node_kind(ast, callee) == AstKind.member() {
            let btok: u32 = AstArena.node_tok(ast, AstArena.node_a(ast, callee))
            if (btok as usize) < tokens.len && AstArena.tok_is_word(src, tokens[btok as usize], 0x6675426B63617453, len: 8) {
                return LlvmExprLower.lower_stackbuf(src, tokens, ast, extra, mtok: name_tok, arg_off: arg_off, mut ir, mut bst)
            }
            owner_tok = btok
        }
        let h: u64 = SemaTable.qual_hash(src, tokens, owner_tok: owner_tok, name_tok: name_tok)
        let sym_idx: u32 = SemaTable.lookup(syms, sym_cnt: sym_cnt, h)
        let is_str_byte: bool = owner_tok != 0xFFFF_FFFF && (owner_tok as usize) < tokens.len
            && AstArena.tok_is_word(src, tokens[owner_tok as usize], 0x667542776152, len: 6)
        let ret_id: u32 = is_str_byte ? LlvmTy.i8().id : (sym_idx != 0xFFFF_FFFF ? LlvmTy.from_sema(SemaTable.sym_ret_ty(syms, sym_idx)).id : 5)
        var arg_regs: Span<u32> = StackBuf.alloc_u32(16)
        var arg_tys: Span<u32> = StackBuf.alloc_u32(16)
        for i in 0..argc {
            if arg_off +% i < extra.len && i < 16 {
                let raw_v: LlvmVal = LlvmExprLower.lower(
                    src, tokens, ast, extra, syms, sym_cnt: sym_cnt, lvars,
                    AstArena.node_a(ast, extra[arg_off +% i]), mut ir, mut bst, mut cpool
                )
                let exp_ty: LlvmTy = LlvmExprLower.expected_arg_ty(syms, sym_idx: sym_idx, is_str_byte: is_str_byte, arg_idx: i, fallback_id: raw_v.ty.id)
                let coerced: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, raw_v, to: exp_ty)
                arg_regs[i] = coerced.reg; arg_tys[i] = coerced.ty.id
            }
        }
        LlvmBuilder.call_direct(
            mut ir, mut bst, mut cpool, owner_tok: owner_tok, name_tok: name_tok,
            arg_regs, arg_tys, argc: argc, ret_ty: LlvmTy.from_id(ret_id)
        )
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
                let sid: u32 = bst.len >= 27 ? bst[26] : 0
                if bst.len >= 27 { bst[26] = sid +% 1 }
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
            default { return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0) }
        }
        LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0)
    }
}
