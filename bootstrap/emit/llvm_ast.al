/// Strongly-Typed AST -> `LlvmBuilder` Lowering (Zero String Concatenation!) (SH11).
///
/// Lowers flat SoA `AstArena` expressions & statements strictly into nominal `LlvmVal`/`LlvmTy`/`LlvmOp`
/// instructions via `LlvmBuilder`, then delegates rendering solely to `LlvmRender`.
mod bootstrap.emit.llvm_ast

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.c11_buf
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_builder
use bootstrap.emit.llvm_render

/// Typed AST-to-LLVM-IR lowering engine (zero text generation during lowering!).
/// `lvars`: stride-3 `u64` `[name_hash, slot_reg, llvm_ty_id]` (`lcnt` in `bst[5]`).
pub struct LlvmAstLower {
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

    private fun parse_int(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 {
        if (ti as usize) >= tokens.len { return 0 }
        let tok: u64 = tokens[ti as usize]; let off: usize = tok_off(tok); let len: usize = tok_len(tok)
        if len >= 2 && off +% 1 < src.len && src[off] == 48 && (src[off +% 1] == 120 || src[off +% 1] == 88) {
            return LlvmAstLower.parse_hex(src, off: off, len: len)
        }
        var acc: u64 = 0
        for i in 0..len {
            if off +% i < src.len && src[off +% i] >= 48 && src[off +% i] <= 57 { acc = (acc *% 10) +% ((src[off +% i] - 48) as u64) }
        }
        acc
    }

    private fun lvar_bind(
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

    private fun lvar_find(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, _ lvars: Span<u64>, _ bst: Span<u32>) -> LlvmVal {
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
        let sty: LlvmTy = LlvmAstLower.stackbuf_span_ty(src, tokens, mtok)
        let arg_e: u32 = arg_off < extra.len ? AstArena.node_a(ast, extra[arg_off]) : 0
        let cnt: u64 = AstArena.node_kind(ast, arg_e) == AstKind.int_lit()
            ? LlvmAstLower.parse_int(src, tokens, AstArena.node_tok(ast, arg_e)) : 64
        LlvmBuilder.stack_span(mut ir, mut bst, span_ty: sty, count: cnt)
    }

    private fun lower_expr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ lvars: Span<u64>, _ node: u32, mut ir: Span<u64>, mut bst: Span<u32>
    ) -> LlvmVal {
        if node == 0 { return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0) }
        switch AstArena.node_kind(ast, node) {
            case 30 { return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), LlvmAstLower.parse_int(src, tokens, AstArena.node_tok(ast, node))) }
            case 31 { return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i1(), AstArena.node_aux(ast, node) != 0 ? 1 : 0) }
            case 34 {
                let slot_info: LlvmVal = LlvmAstLower.lvar_find(src, tokens, AstArena.node_tok(ast, node), lvars, bst)
                return LlvmBuilder.load(mut ir, mut bst, LlvmVal(reg: slot_info.reg, ty: LlvmTy.ptr_ty()), slot_info.ty)
            }
            case 35 {
                let sub: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_a(ast, node), mut ir, mut bst)
                let op: u32 = AstArena.node_aux(ast, node)
                if op == 53 { return LlvmBuilder.binop(mut ir, mut bst, LlvmOp.sub(), LlvmBuilder.iconst(mut ir, mut bst, sub.ty, 0), sub) }
                if op == 70 { return LlvmBuilder.binop(mut ir, mut bst, LlvmOp.bit_xor(), sub, LlvmBuilder.iconst(mut ir, mut bst, sub.ty, 0xFFFF_FFFF_FFFF_FFFF)) }
                return LlvmBuilder.icmp(mut ir, mut bst, LlvmOp.icmp_eq(), sub, LlvmBuilder.iconst(mut ir, mut bst, sub.ty, 0))
            }
            case 36 {
                let l: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_a(ast, node), mut ir, mut bst)
                let r: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_b(ast, node), mut ir, mut bst)
                let lop: LlvmOp = LlvmOp.from_tok_op(AstArena.node_aux(ast, node))
                if LlvmOp.is_cmp(lop) { return LlvmBuilder.icmp(mut ir, mut bst, lop, l, r) }
                return LlvmBuilder.binop(mut ir, mut bst, lop, l, r)
            }
            case 37 {
                let c: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_a(ast, node), mut ir, mut bst)
                let pair: usize = AstArena.node_b(ast, node) as usize
                let t: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, pair < extra.len ? extra[pair] : 0, mut ir, mut bst)
                let e: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, pair +% 1 < extra.len ? extra[pair +% 1] : 0, mut ir, mut bst)
                return LlvmBuilder.select_val(mut ir, mut bst, cond: c, t, e)
            }
            case 38 {
                let callee: u32 = AstArena.node_a(ast, node)
                if AstArena.node_kind(ast, callee) == AstKind.member() {
                    let btok: u32 = AstArena.node_tok(ast, AstArena.node_a(ast, callee))
                    if (btok as usize) < tokens.len && AstArena.tok_is_word(src, tokens[btok as usize], 0x6675426B63617453, len: 8) {
                        return LlvmAstLower.lower_stackbuf(src, tokens, ast, extra, mtok: AstArena.node_tok(ast, callee), arg_off: AstArena.node_b(ast, node) as usize, mut ir, mut bst)
                    }
                }
                return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0)
            }
            case 39 {
                let sp: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_a(ast, node), mut ir, mut bst)
                let ix: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_b(ast, node), mut ir, mut bst)
                return LlvmBuilder.load_span(mut ir, mut bst, sp, ix)
            }
            case 40 {
                let sp: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_a(ast, node), mut ir, mut bst)
                return LlvmBuilder.span_len(mut ir, mut bst, sp)
            }
            case 41 {
                let v: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_a(ast, node), mut ir, mut bst)
                let dst_ty: LlvmTy = LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, AstArena.node_b(ast, node)))
                return LlvmBuilder.coerce(mut ir, mut bst, v, to: dst_ty)
            }
            default { return LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0) }
        }
        LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0)
    }

    private fun lower_for_range(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mut lvars: Span<u64>, _ node: u32, ret_ty: LlvmTy, mut ir: Span<u64>, mut bst: Span<u32>
    ) {
        let iv_tok: u32 = AstArena.node_tok(ast, node); let pair: usize = AstArena.node_a(ast, node) as usize
        let lo: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, pair < extra.len ? extra[pair] : 0, mut ir, mut bst), to: LlvmTy.i64())
        let hi: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, pair +% 1 < extra.len ? extra[pair +% 1] : 0, mut ir, mut bst), to: LlvmTy.i64())
        let slot: LlvmVal = LlvmBuilder.alloca(mut ir, mut bst, LlvmTy.i64())
        LlvmAstLower.lvar_bind(src, tokens, iv_tok, slot, LlvmTy.i64(), mut lvars, mut bst)
        LlvmBuilder.store(mut ir, mut bst, lo, into: slot, ty: LlvmTy.i64())
        let lc: u32 = LlvmBuilder.next_lbl(mut bst); let lb: u32 = LlvmBuilder.next_lbl(mut bst); let le: u32 = LlvmBuilder.next_lbl(mut bst)
        LlvmBuilder.br(mut ir, mut bst, to: lc); LlvmBuilder.label(mut ir, mut bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(mut ir, mut bst, slot, LlvmTy.i64())
        let cmp: LlvmVal = LlvmBuilder.icmp(
            mut ir, mut bst, LlvmOp.from_code(AstArena.node_aux(ast, node) != 0 ? 18 : 17), iv, hi
        )
        LlvmBuilder.cond_br(mut ir, mut bst, cmp, then_l: lb, else_l: le)
        LlvmBuilder.label(mut ir, mut bst, lb)
        LlvmAstLower.lower_block(src, tokens, ast, extra, mut lvars, AstArena.node_b(ast, node), ret_ty: ret_ty, tail_ret: false, mut ir, mut bst)
        let next_iv: LlvmVal = LlvmBuilder.binop(mut ir, mut bst, LlvmOp.add(), iv, LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 1))
        LlvmBuilder.store(mut ir, mut bst, next_iv, into: slot, ty: LlvmTy.i64())
        LlvmBuilder.br(mut ir, mut bst, to: lc); LlvmBuilder.label(mut ir, mut bst, le)
    }

    private fun lower_if(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mut lvars: Span<u64>, _ node: u32, ret_ty: LlvmTy, tail_ret: bool, mut ir: Span<u64>, mut bst: Span<u32>
    ) {
        let c: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_a(ast, node), mut ir, mut bst)
        let pair: usize = AstArena.node_b(ast, node) as usize
        let tb: u32 = pair < extra.len ? extra[pair] : 0; let eb: u32 = pair +% 1 < extra.len ? extra[pair +% 1] : 0
        let lt: u32 = LlvmBuilder.next_lbl(mut bst); let le: u32 = LlvmBuilder.next_lbl(mut bst)
        let lend: u32 = eb != 0 ? LlvmBuilder.next_lbl(mut bst) : le
        LlvmBuilder.cond_br(mut ir, mut bst, c, then_l: lt, else_l: le)
        LlvmBuilder.label(mut ir, mut bst, lt)
        LlvmAstLower.lower_block(src, tokens, ast, extra, mut lvars, tb, ret_ty: ret_ty, tail_ret: tail_ret, mut ir, mut bst)
        LlvmBuilder.br(mut ir, mut bst, to: lend)
        if eb != 0 {
            LlvmBuilder.label(mut ir, mut bst, le)
            LlvmAstLower.lower_block(src, tokens, ast, extra, mut lvars, eb, ret_ty: ret_ty, tail_ret: tail_ret, mut ir, mut bst)
            LlvmBuilder.br(mut ir, mut bst, to: lend)
        }
        LlvmBuilder.label(mut ir, mut bst, lend)
    }

    private fun lower_stmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mut lvars: Span<u64>, _ node: u32, ret_ty: LlvmTy, tail_ret: bool, mut ir: Span<u64>, mut bst: Span<u32>
    ) {
        if bst[3] != 0 { return }
        switch AstArena.node_kind(ast, node) {
            case 11, 12 {
                let v: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_b(ast, node), mut ir, mut bst)
                let ty_n: u32 = AstArena.node_a(ast, node)
                let ty: LlvmTy = LlvmTy.from_id(ty_n != 0 ? LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, ty_n)).id : v.ty.id)
                let slot: LlvmVal = LlvmBuilder.alloca(mut ir, mut bst, ty)
                LlvmAstLower.lvar_bind(src, tokens, AstArena.node_tok(ast, node), slot, ty, mut lvars, mut bst)
                LlvmBuilder.store(mut ir, mut bst, v, into: slot, ty: ty)
            }
            case 13 {
                let lhs: u32 = AstArena.node_a(ast, node)
                let v: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_b(ast, node), mut ir, mut bst)
                if AstArena.node_kind(ast, lhs) == AstKind.index() {
                    let sp: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_a(ast, lhs), mut ir, mut bst)
                    let ix: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_b(ast, lhs), mut ir, mut bst)
                    LlvmBuilder.store_span(mut ir, mut bst, sp, ix, v)
                } else {
                    let slot_info: LlvmVal = LlvmAstLower.lvar_find(src, tokens, AstArena.node_tok(ast, lhs), lvars, bst)
                    LlvmBuilder.store(mut ir, mut bst, v, into: LlvmVal(reg: slot_info.reg, ty: LlvmTy.ptr_ty()), ty: slot_info.ty)
                }
            }
            case 14 { LlvmAstLower.lower_if(src, tokens, ast, extra, mut lvars, node, ret_ty: ret_ty, tail_ret: tail_ret, mut ir, mut bst) }
            case 17 { LlvmAstLower.lower_for_range(src, tokens, ast, extra, mut lvars, node, ret_ty: ret_ty, mut ir, mut bst) }
            case 19 {
                let rv: u32 = AstArena.node_a(ast, node)
                if rv == 0 { LlvmBuilder.ret_void(mut ir, mut bst) }
                else { LlvmBuilder.ret(mut ir, mut bst, LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, rv, mut ir, mut bst), expected: ret_ty) }
            }
            case 22 {
                let v: LlvmVal = LlvmAstLower.lower_expr(src, tokens, ast, extra, lvars, AstArena.node_a(ast, node), mut ir, mut bst)
                if tail_ret { LlvmBuilder.ret(mut ir, mut bst, v, expected: ret_ty) }
            }
            default {}
        }
    }

    private fun lower_block(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mut lvars: Span<u64>, blk: u32, ret_ty: LlvmTy, tail_ret: bool, mut ir: Span<u64>, mut bst: Span<u32>
    ) {
        if blk == 0 { return }
        let off: usize = AstArena.node_a(ast, blk) as usize; let cnt: usize = AstArena.node_b(ast, blk) as usize
        for i in 0..cnt {
            if off +% i < extra.len {
                LlvmAstLower.lower_stmt(src, tokens, ast, extra, mut lvars, extra[off +% i], ret_ty: ret_ty, tail_ret: tail_ret && (i +% 1 == cnt), mut ir, mut bst)
            }
        }
    }

    private fun emit_one_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fn_node: u32, owner_tok: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let body: u32 = AstArena.node_b(ast, fn_node); let meta_off: usize = AstArena.node_a(ast, fn_node) as usize
        if body == 0 || meta_off +% 2 >= extra.len { return }
        let p_off: usize = extra[meta_off] as usize; let p_cnt: usize = extra[meta_off +% 1] as usize
        let ret_ty: LlvmTy = LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, extra[meta_off +% 2]))

        // Phase 1: Lower AST strictly into typed `LlvmInst` IR via `LlvmBuilder` (ZERO string ops!).
        var ir: Span<u64> = StackBuf.alloc_u64(2048)
        var bst: Span<u32> = StackBuf.alloc_u32(8)
        var lvars: Span<u64> = StackBuf.alloc_u64(256)
        LlvmBuilder.init(mut bst)
        for i in 0..p_cnt {
            if p_off +% i < extra.len {
                let pn: u32 = extra[p_off +% i]
                let pty: LlvmTy = LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, AstArena.node_a(ast, pn)))
                let slot: LlvmVal = LlvmBuilder.bind_param(mut ir, mut bst, param_idx: i as u32, pty)
                LlvmAstLower.lvar_bind(src, tokens, AstArena.node_tok(ast, pn), slot, pty, mut lvars, mut bst)
            }
        }
        LlvmAstLower.lower_block(src, tokens, ast, extra, mut lvars, body, ret_ty: ret_ty, tail_ret: !LlvmTy.is_eq(ret_ty, LlvmTy.void_ty()), mut ir, mut bst)
        if bst[3] == 0 {
            if LlvmTy.is_eq(ret_ty, LlvmTy.void_ty()) { LlvmBuilder.ret_void(mut ir, mut bst) }
            else { LlvmBuilder.ret(mut ir, mut bst, LlvmBuilder.iconst(mut ir, mut bst, ret_ty, 0), expected: ret_ty) }
        }

        // Phase 2: Serialize validated typed IR stream via isolated `LlvmRender`!
        C11Buf.put_w(mut out, mut cur, 0x20656E69666564, len: 7)
        LlvmRender.put_ty(mut out, mut cur, ret_ty)
        C11Buf.put_w(mut out, mut cur, 0x4020, len: 2)
        if owner_tok != 0xFFFF_FFFF {
            C11Buf.put_tok(src, tokens, owner_tok, mut out, mut cur); C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
        }
        C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, fn_node), mut out, mut cur)
        C11Buf.put_b(mut out, mut cur, 40)
        for i in 0..p_cnt {
            if i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
            if p_off +% i < extra.len {
                let pty: LlvmTy = LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, AstArena.node_a(ast, extra[p_off +% i])))
                LlvmRender.put_ty(mut out, mut cur, pty)
                C11Buf.put_w(mut out, mut cur, 0x702520, len: 3); C11Buf.put_u32(mut out, mut cur, i as u32)
            }
        }
        C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4); C11Buf.put_w(mut out, mut cur, 0x0A3A7972746E65, len: 7)
        LlvmRender.render_body(ir, inst_cnt: bst[0] as usize, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A0A7D, len: 3)
    }

    /// Lowers & renders an entire parsed module using strictly-typed `LlvmBuilder` + `LlvmRender`.
    pub fun emit_module(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mod_root: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> usize {
        if cur.len > 0 && cur[0] == 0 { LlvmRender.emit_module_header(mut out, mut cur) }
        let d_off: usize = AstArena.node_a(ast, mod_root) as usize; let d_cnt: usize = AstArena.node_b(ast, mod_root) as usize
        for i in 0..d_cnt {
            if d_off +% i >= extra.len { break }
            let d: u32 = extra[d_off +% i]; let dk: u32 = AstArena.node_kind(ast, d)
            if dk == AstKind.fun_decl() {
                LlvmAstLower.emit_one_fn(src, tokens, ast, extra, fn_node: d, owner_tok: 0xFFFF_FFFF, mut out, mut cur)
            } else if dk == AstKind.struct_decl() {
                let st_tok: u32 = AstArena.node_tok(ast, d)
                let m_off: usize = AstArena.node_a(ast, d) as usize; let m_cnt: usize = AstArena.node_b(ast, d) as usize
                for j in 0..m_cnt {
                    if m_off +% j < extra.len && AstArena.node_kind(ast, extra[m_off +% j]) == AstKind.fun_decl() {
                        LlvmAstLower.emit_one_fn(src, tokens, ast, extra, fn_node: extra[m_off +% j], owner_tok: st_tok, mut out, mut cur)
                    }
                }
            }
        }
        cur.len > 0 ? (cur[0] as usize) : 0
    }
}

/// Exported pure-`al` C-ABI strongly-typed LLVM IR emitter entrypoint (SH11).
pub fun al_emit_llvm_ast(
    _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
    mod_root: u32, mut out: Span<u8>, mut cur: Span<u32>
) -> usize {
    LlvmAstLower.emit_module(src, tokens, ast, extra, mod_root: mod_root, mut out, mut cur)
}
