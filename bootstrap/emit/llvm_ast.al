/// Strongly-Typed AST -> `LlvmBuilder` Statement, Module & Test Lowering (Zero Strings!) (SH12).
///
/// Lowers full functions, structs, `if`/`else if`/`else`, `switch`/`case`/`default`, `for i in lo..hi`,
/// `for cond`, `break`/`continue`, compound assigns, `return`, and inline `test` blocks strictly
/// into nominal `LlvmBuilder` SSA IR, then serializes via `LlvmRender`.
/// `bst[24]=ret_ty_id`, `bst[25]=sym_cnt`.
mod bootstrap.emit.llvm_ast

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.c11_buf
use bootstrap.emit.llvm_ir_ty
use bootstrap.emit.llvm_builder
use bootstrap.emit.llvm_obj
use bootstrap.emit.llvm_render
use bootstrap.emit.llvm_lower_expr

/// Strongly-typed statement & module lowering engine (zero text generation during lowering!).
pub struct LlvmAstLower {
    private fun lower_if(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, _ node: u32, tail_ret: bool,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        let c: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
        let pair: usize = AstArena.node_b(ast, node) as usize
        let tb: u32 = pair < extra.count ? extra[pair] : 0; let eb: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let lt: u32 = LlvmBuilder.next_lbl(mut bst); let le: u32 = LlvmBuilder.next_lbl(mut bst)
        let lend: u32 = eb != 0 ? LlvmBuilder.next_lbl(mut bst) : le
        LlvmBuilder.cond_br(mut ir, mut bst, c, then_l: lt, else_l: le)
        LlvmBuilder.label(mut ir, mut bst, lt)
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, tb, tail_ret: tail_ret, mut ir, mut bst, mut cpool)
        LlvmBuilder.br(mut ir, mut bst, to: lend)
        if eb != 0 {
            LlvmBuilder.label(mut ir, mut bst, le)
            if AstArena.node_kind(ast, eb) == AstKind.if_stmt() {
                LlvmAstLower.lower_if(src, tokens, ast, extra, syms, mut lvars, eb, tail_ret: tail_ret, mut ir, mut bst, mut cpool)
            } else {
                LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, eb, tail_ret: tail_ret, mut ir, mut bst, mut cpool)
            }
            LlvmBuilder.br(mut ir, mut bst, to: lend)
        }
        LlvmBuilder.label(mut ir, mut bst, lend)
    }

    private fun lower_switch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, _ node: u32, tail_ret: bool,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        let scrut: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
        let arm_off: usize = AstArena.node_b(ast, node) as usize
        let arm_n: usize = AstArena.node_aux(ast, node) as usize
        let l_end: u32 = LlvmBuilder.next_lbl(mut bst)
        for i in 0..arm_n {
            if arm_off +% i >= extra.count { break }
            let arm: u32 = extra[arm_off +% i]
            let pn: usize = AstArena.node_aux(ast, arm) as usize; let poff: usize = AstArena.node_a(ast, arm) as usize
            if pn == 0 {
                LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, AstArena.node_b(ast, arm), tail_ret: tail_ret, mut ir, mut bst, mut cpool)
                LlvmBuilder.br(mut ir, mut bst, to: l_end)
                break
            }
            let l_hit: u32 = LlvmBuilder.next_lbl(mut bst); let l_next: u32 = LlvmBuilder.next_lbl(mut bst)
            let m_slot: LlvmVal = LlvmBuilder.alloca(mut ir, mut bst, LlvmTy.i1())
            LlvmBuilder.store(mut ir, mut bst, LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i1(), 0), into: m_slot, ty: LlvmTy.i1())
            for j in 0..pn {
                if poff +% j < extra.count {
                    let pv: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, extra[poff +% j], mut ir, mut bst, mut cpool)
                    let eq: LlvmVal = LlvmBuilder.icmp(mut ir, mut bst, LlvmOp.icmp_eq(), scrut, pv)
                    let prev_m: LlvmVal = LlvmBuilder.load(mut ir, mut bst, m_slot, LlvmTy.i1())
                    LlvmBuilder.store(mut ir, mut bst, LlvmBuilder.binop(mut ir, mut bst, LlvmOp.bit_or(), prev_m, eq), into: m_slot, ty: LlvmTy.i1())
                }
            }
            LlvmBuilder.cond_br(mut ir, mut bst, LlvmBuilder.load(mut ir, mut bst, m_slot, LlvmTy.i1()), then_l: l_hit, else_l: l_next)
            LlvmBuilder.label(mut ir, mut bst, l_hit)
            LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, AstArena.node_b(ast, arm), tail_ret: tail_ret, mut ir, mut bst, mut cpool)
            LlvmBuilder.br(mut ir, mut bst, to: l_end); LlvmBuilder.label(mut ir, mut bst, l_next)
        }
        LlvmBuilder.br(mut ir, mut bst, to: l_end); LlvmBuilder.label(mut ir, mut bst, l_end)
    }

    private fun lower_for_range(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        let iv_tok: u32 = AstArena.node_tok(ast, node); let pair: usize = AstArena.node_a(ast, node) as usize
        let lo: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, pair < extra.count ? extra[pair] : 0, mut ir, mut bst, mut cpool), to: LlvmTy.i64())
        let hi: LlvmVal = LlvmBuilder.coerce(mut ir, mut bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, pair +% 1 < extra.count ? extra[pair +% 1] : 0, mut ir, mut bst, mut cpool), to: LlvmTy.i64())
        let slot: LlvmVal = LlvmBuilder.alloca(mut ir, mut bst, LlvmTy.i64())
        LlvmExprLower.lvar_bind(src, tokens, iv_tok, slot, LlvmTy.i64(), mut lvars, mut bst)
        LlvmBuilder.store(mut ir, mut bst, lo, into: slot, ty: LlvmTy.i64())
        let lc: u32 = LlvmBuilder.next_lbl(mut bst); let lb: u32 = LlvmBuilder.next_lbl(mut bst)
        let ls: u32 = LlvmBuilder.next_lbl(mut bst); let le: u32 = LlvmBuilder.next_lbl(mut bst)
        LlvmBuilder.br(mut ir, mut bst, to: lc); LlvmBuilder.label(mut ir, mut bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(mut ir, mut bst, slot, LlvmTy.i64())
        let cmp: LlvmVal = LlvmBuilder.icmp(mut ir, mut bst, LlvmOp.from_code(AstArena.node_aux(ast, node) != 0 ? 18 : 17), iv, hi)
        LlvmBuilder.cond_br(mut ir, mut bst, cmp, then_l: lb, else_l: le)
        LlvmBuilder.push_loop(mut bst, cont_l: ls, end_l: le)
        LlvmBuilder.label(mut ir, mut bst, lb)
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, AstArena.node_b(ast, node), tail_ret: false, mut ir, mut bst, mut cpool)
        LlvmBuilder.pop_loop(mut bst)
        LlvmBuilder.br(mut ir, mut bst, to: ls); LlvmBuilder.label(mut ir, mut bst, ls)
        let next_iv: LlvmVal = LlvmBuilder.binop(mut ir, mut bst, LlvmOp.add(), iv, LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 1))
        LlvmBuilder.store(mut ir, mut bst, next_iv, into: slot, ty: LlvmTy.i64())
        LlvmBuilder.br(mut ir, mut bst, to: lc); LlvmBuilder.label(mut ir, mut bst, le)
    }

    private fun lower_for_cond(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        let lc: u32 = LlvmBuilder.next_lbl(mut bst); let lb: u32 = LlvmBuilder.next_lbl(mut bst); let le: u32 = LlvmBuilder.next_lbl(mut bst)
        LlvmBuilder.br(mut ir, mut bst, to: lc); LlvmBuilder.label(mut ir, mut bst, lc)
        let c: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
        LlvmBuilder.cond_br(mut ir, mut bst, c, then_l: lb, else_l: le)
        LlvmBuilder.push_loop(mut bst, cont_l: lc, end_l: le)
        LlvmBuilder.label(mut ir, mut bst, lb)
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, AstArena.node_b(ast, node), tail_ret: false, mut ir, mut bst, mut cpool)
        LlvmBuilder.pop_loop(mut bst)
        LlvmBuilder.br(mut ir, mut bst, to: lc); LlvmBuilder.label(mut ir, mut bst, le)
    }

    private fun lower_assign(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, _ lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        let lhs: u32 = AstArena.node_a(ast, node); let ak: u32 = AstArena.node_aux(ast, node)
        let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_b(ast, node), mut ir, mut bst, mut cpool)
        if AstArena.node_kind(ast, lhs) == AstKind.index() {
            let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_a(ast, lhs), mut ir, mut bst, mut cpool)
            let ix: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_b(ast, lhs), mut ir, mut bst, mut cpool)
            LlvmBuilder.store_span(mut ir, mut bst, sp, ix, v); return
        }
        let si: LlvmVal = LlvmExprLower.lvar_find(src, tokens, AstArena.node_tok(ast, lhs), lvars, bst)
        let ptr_v: LlvmVal = LlvmVal(reg: si.reg, ty: LlvmTy.ptr_ty())
        if ak == 47 { LlvmBuilder.store(mut ir, mut bst, v, into: ptr_v, ty: si.ty); return }
        let old_v: LlvmVal = LlvmBuilder.load(mut ir, mut bst, ptr_v, si.ty)
        LlvmBuilder.store(mut ir, mut bst, LlvmBuilder.binop(mut ir, mut bst, LlvmObjOps.compound_op(ak), old_v, v), into: ptr_v, ty: si.ty)
    }

    private fun lower_let(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, _ node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        let ty_n: u32 = AstArena.node_a(ast, node); let init_n: u32 = AstArena.node_b(ast, node)
        let decl_ty: LlvmTy = LlvmTy.from_id(ty_n != 0 ? LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, ty_n)).id : 5)
        let v: LlvmVal = LlvmExprLower.lower_typed_init(src, tokens, ast, extra, syms, lvars, init_n: init_n, ty: decl_ty, mut ir, mut bst, mut cpool)
        let ty: LlvmTy = LlvmTy.from_id(ty_n != 0 ? decl_ty.id : v.ty.id)
        let otok: u32 = ty_n != 0 && ty.id == 13 ? AstArena.node_tok(ast, ty_n) : 0xFFFF_FFFF
        if AstArena.node_kind(ast, node) == AstKind.let_stmt() {
            LlvmObjOps.lvar_bind_ssa_owner(src, tokens, AstArena.node_tok(ast, node), LlvmBuilder.coerce(mut ir, mut bst, v, to: ty), owner_tok: otok, mut lvars, mut bst)
            return
        }
        let slot: LlvmVal = LlvmBuilder.alloca(mut ir, mut bst, ty)
        LlvmObjOps.lvar_bind_owner(src, tokens, AstArena.node_tok(ast, node), slot, ty, owner_tok: otok, mut lvars, mut bst)
        LlvmBuilder.store(mut ir, mut bst, v, into: slot, ty: ty)
    }

    private fun lower_do_catch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, _ node: u32, tail_ret: bool,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        let l_catch: u32 = LlvmBuilder.next_lbl(mut bst); let l_done: u32 = LlvmBuilder.next_lbl(mut bst)
        let prev: u32 = bst.count >= 31 ? bst[30] : 0
        if bst.count >= 31 { bst[30] = l_catch +% 1 }
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, AstArena.node_a(ast, node), tail_ret: tail_ret, mut ir, mut bst, mut cpool)
        LlvmBuilder.br(mut ir, mut bst, to: l_done)
        if bst.count >= 31 { bst[30] = prev }
        LlvmBuilder.label(mut ir, mut bst, l_catch)
        LlvmObjOps.clear_err(mut ir, mut bst)
        let etok: u32 = AstArena.node_tok(ast, node)
        if etok != 0 { LlvmExprLower.lvar_bind_ssa(src, tokens, etok -% 1, LlvmObjOps.load_err(mut ir, mut bst), mut lvars, mut bst) }
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, AstArena.node_b(ast, node), tail_ret: tail_ret, mut ir, mut bst, mut cpool)
        LlvmBuilder.br(mut ir, mut bst, to: l_done)
        LlvmBuilder.label(mut ir, mut bst, l_done)
    }

    private fun lower_for_in(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, _ node: u32, mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
        let hi_v: LlvmVal = LlvmBuilder.span_len(mut ir, mut bst, sp); let islot: LlvmVal = LlvmBuilder.alloca(mut ir, mut bst, LlvmTy.i64())
        LlvmBuilder.store(mut ir, mut bst, LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 0), into: islot, ty: LlvmTy.i64())
        let lc: u32 = LlvmBuilder.next_lbl(mut bst); let lb: u32 = LlvmBuilder.next_lbl(mut bst); let ls: u32 = LlvmBuilder.next_lbl(mut bst); let le: u32 = LlvmBuilder.next_lbl(mut bst)
        LlvmBuilder.br(mut ir, mut bst, to: lc); LlvmBuilder.label(mut ir, mut bst, lc)
        let iv: LlvmVal = LlvmBuilder.load(mut ir, mut bst, islot, LlvmTy.i64())
        LlvmBuilder.cond_br(mut ir, mut bst, LlvmBuilder.icmp(mut ir, mut bst, LlvmOp.icmp_ult(), iv, hi_v), then_l: lb, else_l: le)
        LlvmBuilder.push_loop(mut bst, cont_l: ls, end_l: le); LlvmBuilder.label(mut ir, mut bst, lb)
        LlvmExprLower.lvar_bind_ssa(src, tokens, AstArena.node_tok(ast, node), LlvmBuilder.load_span(mut ir, mut bst, sp, iv), mut lvars, mut bst)
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, AstArena.node_b(ast, node), tail_ret: false, mut ir, mut bst, mut cpool)
        LlvmBuilder.pop_loop(mut bst); LlvmBuilder.br(mut ir, mut bst, to: ls); LlvmBuilder.label(mut ir, mut bst, ls)
        LlvmBuilder.store(mut ir, mut bst, LlvmBuilder.binop(mut ir, mut bst, LlvmOp.add(), LlvmBuilder.load(mut ir, mut bst, islot, LlvmTy.i64()), LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i64(), 1)), into: islot, ty: LlvmTy.i64())
        LlvmBuilder.br(mut ir, mut bst, to: lc); LlvmBuilder.label(mut ir, mut bst, le)
    }

    private fun lower_ctrl_stmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, _ node: u32, tail_ret: bool,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        switch AstArena.node_kind(ast, node) {
            case 14 { LlvmAstLower.lower_if(src, tokens, ast, extra, syms, mut lvars, node, tail_ret: tail_ret, mut ir, mut bst, mut cpool) }
            case 15 { LlvmAstLower.lower_switch(src, tokens, ast, extra, syms, mut lvars, node, tail_ret: tail_ret, mut ir, mut bst, mut cpool) }
            case 17 { LlvmAstLower.lower_for_range(src, tokens, ast, extra, syms, mut lvars, node, mut ir, mut bst, mut cpool) }
            case 18 { LlvmAstLower.lower_for_cond(src, tokens, ast, extra, syms, mut lvars, node, mut ir, mut bst, mut cpool) }
            case 47 { LlvmAstLower.lower_for_in(src, tokens, ast, extra, syms, mut lvars, node, mut ir, mut bst, mut cpool) }
            case 48 {
                let sp: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
                LlvmObjOps.lower_decomp_stmt(src, tokens, ast, extra, sp, node, mut lvars, mut ir, mut bst)
            }
            case 20 { LlvmBuilder.emit_break(mut ir, mut bst) }
            case 21 { LlvmBuilder.emit_continue(mut ir, mut bst) }
            case 24 { LlvmObjOps.emit_throw(mut ir, mut bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool), ret_ty: LlvmTy.from_id(bst[24])) }
            case 25 { LlvmAstLower.lower_do_catch(src, tokens, ast, extra, syms, mut lvars, node, tail_ret: tail_ret, mut ir, mut bst, mut cpool) }
            default {}
        }
    }

    private fun lower_stmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, _ node: u32, tail_ret: bool,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        if bst[3] != 0 { return }
        let ret_ty: LlvmTy = LlvmTy.from_id(bst[24])
        switch AstArena.node_kind(ast, node) {
            case 11, 12 { LlvmAstLower.lower_let(src, tokens, ast, extra, syms, mut lvars, node, mut ir, mut bst, mut cpool) }
            case 13 { LlvmAstLower.lower_assign(src, tokens, ast, extra, syms, lvars, node, mut ir, mut bst, mut cpool) }
            case 19 {
                let rv: u32 = AstArena.node_a(ast, node)
                if rv == 0 { LlvmBuilder.ret_void(mut ir, mut bst) }
                else { LlvmBuilder.ret(mut ir, mut bst, LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, rv, mut ir, mut bst, mut cpool), expected: ret_ty) }
            }
            case 22 {
                let v: LlvmVal = LlvmExprLower.lower(src, tokens, ast, extra, syms, sym_cnt: bst[25], lvars, AstArena.node_a(ast, node), mut ir, mut bst, mut cpool)
                if tail_ret { LlvmBuilder.ret(mut ir, mut bst, v, expected: ret_ty) }
            }
            default { LlvmAstLower.lower_ctrl_stmt(src, tokens, ast, extra, syms, mut lvars, node, tail_ret: tail_ret, mut ir, mut bst, mut cpool) }
        }
    }

    pub fun lower_block(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, mut lvars: Span<u64>, blk: u32, tail_ret: bool,
        mut ir: Span<u64>, mut bst: Span<u32>, mut cpool: Span<u32>
    ) {
        if blk == 0 { return }
        let off: usize = AstArena.node_a(ast, blk) as usize; let cnt: usize = AstArena.node_b(ast, blk) as usize
        for i in 0..cnt {
            if off +% i < extra.count {
                LlvmAstLower.lower_stmt(src, tokens, ast, extra, syms, mut lvars, extra[off +% i], tail_ret: tail_ret && (i +% 1 == cnt), mut ir, mut bst, mut cpool)
            }
        }
    }

    private fun emit_one_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, fn_node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut lvars: Span<u64>, mut cpool: Span<u32>,
        mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let body: u32 = AstArena.node_b(ast, fn_node); let meta_off: usize = AstArena.node_a(ast, fn_node) as usize
        if meta_off +% 2 >= extra.count { return }
        let p_off: usize = extra[meta_off] as usize; let p_cnt: usize = extra[meta_off +% 1] as usize
        let ret_ty: LlvmTy = LlvmTy.from_sema(SemaTable.resolve_type(src, tokens, ast, extra[meta_off +% 2]))
        if body == 0 {
            if (AstArena.node_aux(ast, fn_node) & 2) != 0 { LlvmObjOps.render_extern_decl(src, tokens, ast, extra, fn_node: fn_node, p_off: p_off, p_cnt: p_cnt, ret_ty: ret_ty, mut out, mut cur) }
            return
        }
        let owner_tok: u32 = bst.count >= 29 ? bst[28] : 0xFFFF_FFFF; LlvmBuilder.init(mut bst); bst[24] = ret_ty.id; bst[26] = cur.count >= 10 ? cur[9] : 0
        for i in 0..p_cnt {
            if p_off +% i < extra.count {
                let pn: u32 = extra[p_off +% i]; let pty: LlvmTy = LlvmObjOps.param_llvm_ty(src, tokens, ast, pn)
                LlvmObjOps.lvar_bind_ssa_owner(src, tokens, AstArena.node_tok(ast, pn), LlvmBuilder.param_ssa(param_idx: i as u32, pty), owner_tok: LlvmObjOps.param_owner_tok(ast, pn, pty: pty, owner_tok: owner_tok), mut lvars, mut bst)
            }
        }
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, body, tail_ret: !LlvmTy.is_eq(ret_ty, LlvmTy.void_ty()), mut ir, mut bst, mut cpool)
        if bst[3] == 0 { LlvmBuilder.ret_default(mut ir, mut bst, expected: ret_ty) }
        if cur.count >= 10 { cur[9] = bst[26] }
        if bst.count >= 28 && bst[27] != 0 { LlvmRender.render_str_globals(src, tokens, ir, inst_cnt: bst[0] as usize, mut out, mut cur) }
        LlvmObjOps.render_fn_header(src, tokens, ast, extra, fn_node: fn_node, owner_tok: owner_tok, p_off: p_off, p_cnt: p_cnt, ret_ty: ret_ty, mut out, mut cur)
        LlvmRender.render_body(src, tokens, ir, cpool, inst_cnt: bst[0] as usize, mut out, mut cur); C11Buf.put_w(mut out, mut cur, 0x0A0A7D, len: 3)
    }

    private fun emit_test_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, test_node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut lvars: Span<u64>, mut cpool: Span<u32>, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if cur.count < 4 { return }
        let tid: u32 = cur[3]; cur[3] = tid +% 1; LlvmBuilder.init(mut bst); bst[24] = LlvmTy.i1().id; bst[26] = cur.count >= 10 ? cur[9] : 0
        LlvmAstLower.lower_block(src, tokens, ast, extra, syms, mut lvars, AstArena.node_b(ast, test_node), tail_ret: true, mut ir, mut bst, mut cpool)
        if bst[3] == 0 { LlvmBuilder.ret(mut ir, mut bst, LlvmBuilder.iconst(mut ir, mut bst, LlvmTy.i1(), 0), expected: LlvmTy.i1()) }
        if cur.count >= 10 { cur[9] = bst[26] }
        if bst.count >= 28 && bst[27] != 0 { LlvmRender.render_str_globals(src, tokens, ir, inst_cnt: bst[0] as usize, mut out, mut cur) }
        C11Buf.put_w(mut out, mut cur, 0x20656E69666564, len: 7); C11Buf.put_w(mut out, mut cur, 0x7478656F72657A, len: 7); C11Buf.put_w(mut out, mut cur, 0x5F4020316920, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x747365745F6C615F, len: 8); C11Buf.put_b(mut out, mut cur, 95); C11Buf.put_u32(mut out, mut cur, tid)
        C11Buf.put_w(mut out, mut cur, 0x0A7B202928, len: 5); C11Buf.put_w(mut out, mut cur, 0x0A3A7972746E65, len: 7)
        LlvmRender.render_body(src, tokens, ir, cpool, inst_cnt: bst[0] as usize, mut out, mut cur); C11Buf.put_w(mut out, mut cur, 0x0A0A7D, len: 3)
    }

    private fun emit_struct_fns(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>, _ syms: Span<u64>, st_node: u32,
        mut ir: Span<u64>, mut bst: Span<u32>, mut lvars: Span<u64>, mut cpool: Span<u32>, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if bst.count >= 29 { bst[28] = AstArena.node_tok(ast, st_node) }
        let m_off: usize = AstArena.node_a(ast, st_node) as usize; let m_cnt: usize = AstArena.node_b(ast, st_node) as usize
        for j in 0..m_cnt {
            if m_off +% j < extra.count && AstArena.node_kind(ast, extra[m_off +% j]) == AstKind.fun_decl() {
                LlvmAstLower.emit_one_fn(src, tokens, ast, extra, syms, fn_node: extra[m_off +% j], mut ir, mut bst, mut lvars, mut cpool, mut out, mut cur)
            }
        }
    }

    /// Lowers & renders an entire parsed module using strictly-typed `LlvmBuilder` + `LlvmRender`.
    pub fun emit_module(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ syms: Span<u64>, sym_cnt: u32, mod_root: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> usize {
        if cur.count > 0 && cur[0] == 0 { LlvmRender.emit_module_header(mut out, mut cur) }
        var ir: Span<u64> = StackBuf.alloc_u64(4096); var bst: Span<u32> = StackBuf.alloc_u32(32)
        var lvars: Span<u64> = StackBuf.alloc_u64(256); var cpool: Span<u32> = StackBuf.alloc_u32(1024)
        bst[25] = sym_cnt
        let d_off: usize = AstArena.node_a(ast, mod_root) as usize; let d_cnt: usize = AstArena.node_b(ast, mod_root) as usize
        for i in 0..d_cnt {
            if d_off +% i >= extra.count { break }
            let d: u32 = extra[d_off +% i]; let dk: u32 = AstArena.node_kind(ast, d)
            if dk == AstKind.fun_decl() { bst[28] = 0xFFFF_FFFF; LlvmAstLower.emit_one_fn(src, tokens, ast, extra, syms, fn_node: d, mut ir, mut bst, mut lvars, mut cpool, mut out, mut cur) }
            else if dk == AstKind.struct_decl() { LlvmAstLower.emit_struct_fns(src, tokens, ast, extra, syms, st_node: d, mut ir, mut bst, mut lvars, mut cpool, mut out, mut cur) }
            else if dk == AstKind.test_decl() && cur.count >= 8 && cur[7] != 0 { LlvmAstLower.emit_test_fn(src, tokens, ast, extra, syms, test_node: d, mut ir, mut bst, mut lvars, mut cpool, mut out, mut cur) }
        }
        cur.count > 0 ? (cur[0] as usize) : 0
    }
}

/// Exported pure-`al` C-ABI strongly-typed LLVM IR emitter entrypoint (SH12).
pub fun al_emit_llvm_ast(
    _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
    _ syms: Span<u64>, sym_cnt: u32, mod_root: u32, mut out: Span<u8>, mut cur: Span<u32>
) -> usize {
    LlvmAstLower.emit_module(src, tokens, ast, extra, syms, sym_cnt: sym_cnt, mod_root: mod_root, mut out, mut cur)
}
