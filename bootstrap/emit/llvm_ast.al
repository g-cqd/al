/// Pure-`al` Stage-2 Direct LLVM IR Statement & Module Backend over the flat SoA `AstArena` (SH7).
///
/// Emits valid LLVM IR directly from `AstArena` with zero C11 intermediary!
/// Verified with Wheeler Diverse Double-Compiling (DDC) parity against `C11AstEmit`.
mod bootstrap.emit.llvm_ast

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.emit.c11_buf
use bootstrap.emit.llvm_expr

/// Direct LLVM IR statement & module code generator over `AstArena`.
pub struct LlvmAstEmit {
    private fun emit_store_slot(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, _ val_reg: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        C11Buf.put_w(mut out, mut cur, 0x6F74732020, len: 5); C11Buf.put_w(mut out, mut cur, 0x3669206572, len: 5)
        C11Buf.put_w(mut out, mut cur, 0x2034, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, val_reg)
        C11Buf.put_w(mut out, mut cur, 0x727470202C, len: 5); C11Buf.put_w(mut out, mut cur, 0x2520, len: 2)
        C11Buf.put_tok(src, tokens, name_tok, mut out, mut cur); C11Buf.put_w(mut out, mut cur, 0x0A732E, len: 3)
    }

    private fun emit_alloca_slot(_ src: Span<u8>, _ tokens: Span<u64>, _ name_tok: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        C11Buf.put_w(mut out, mut cur, 0x252020, len: 3); C11Buf.put_tok(src, tokens, name_tok, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x203D20732E, len: 5); C11Buf.put_w(mut out, mut cur, 0x2061636F6C6C61, len: 7)
        C11Buf.put_w(mut out, mut cur, 0x0A343669, len: 4)
    }

    private fun emit_for_range_ll(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let iv_tok: u32 = AstArena.node_tok(ast, node); let pair: usize = AstArena.node_a(ast, node) as usize
        let lo_r: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, pair < extra.len ? extra[pair] : 0, mut out, mut cur)
        let hi_r: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, pair +% 1 < extra.len ? extra[pair +% 1] : 0, mut out, mut cur)
        LlvmAstEmit.emit_alloca_slot(src, tokens, iv_tok, mut out, mut cur)
        LlvmAstEmit.emit_store_slot(src, tokens, iv_tok, lo_r, mut out, mut cur)
        let lc: u32 = LlvmExprEmit.next_id(mut cur, slot: 2); let lb: u32 = LlvmExprEmit.next_id(mut cur, slot: 2)
        let le: u32 = LlvmExprEmit.next_id(mut cur, slot: 2)
        C11Buf.put_w(mut out, mut cur, 0x616C2072622020, len: 7); C11Buf.put_w(mut out, mut cur, 0x25206C6562, len: 5)
        LlvmExprEmit.put_lbl(mut out, mut cur, lc); C11Buf.put_b(mut out, mut cur, 10)
        LlvmExprEmit.put_lbl(mut out, mut cur, lc); C11Buf.put_w(mut out, mut cur, 0x0A3A, len: 2)
        let iv_val: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
        C11Buf.put_w(mut out, mut cur, 0x2020, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, iv_val)
        C11Buf.put_w(mut out, mut cur, 0x64616F6C203D20, len: 7); C11Buf.put_w(mut out, mut cur, 0x2C34366920, len: 5)
        C11Buf.put_w(mut out, mut cur, 0x252072747020, len: 6); C11Buf.put_tok(src, tokens, iv_tok, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A732E, len: 3)
        let cmp_r: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
        C11Buf.put_w(mut out, mut cur, 0x2020, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, cmp_r)
        C11Buf.put_w(mut out, mut cur, 0x706D6369203D20, len: 7); C11Buf.put_w(mut out, mut cur, 0x20746C7520, len: 5)
        C11Buf.put_w(mut out, mut cur, 0x20343669, len: 4); LlvmExprEmit.put_vreg(mut out, mut cur, iv_val)
        C11Buf.put_w(mut out, mut cur, 0x202C, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, hi_r); C11Buf.put_b(mut out, mut cur, 10)
        C11Buf.put_w(mut out, mut cur, 0x31692072622020, len: 7); C11Buf.put_b(mut out, mut cur, 32)
        LlvmExprEmit.put_vreg(mut out, mut cur, cmp_r)
        C11Buf.put_w(mut out, mut cur, 0x6562616C202C, len: 6); C11Buf.put_w(mut out, mut cur, 0x25206C, len: 3)
        LlvmExprEmit.put_lbl(mut out, mut cur, lb)
        C11Buf.put_w(mut out, mut cur, 0x6562616C202C, len: 6); C11Buf.put_w(mut out, mut cur, 0x25206C, len: 3)
        LlvmExprEmit.put_lbl(mut out, mut cur, le); C11Buf.put_b(mut out, mut cur, 10)
        LlvmExprEmit.put_lbl(mut out, mut cur, lb); C11Buf.put_w(mut out, mut cur, 0x0A3A, len: 2)
        LlvmAstEmit.emit_block(src, tokens, ast, extra, AstArena.node_b(ast, node), tail_ret: false, mut out, mut cur)
        let inc_r: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
        C11Buf.put_w(mut out, mut cur, 0x2020, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, inc_r)
        C11Buf.put_w(mut out, mut cur, 0x646461203D20, len: 6); C11Buf.put_w(mut out, mut cur, 0x2034366920, len: 5)
        LlvmExprEmit.put_vreg(mut out, mut cur, iv_val); C11Buf.put_w(mut out, mut cur, 0x0A31202C, len: 4)
        LlvmAstEmit.emit_store_slot(src, tokens, iv_tok, inc_r, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x616C2072622020, len: 7); C11Buf.put_w(mut out, mut cur, 0x25206C6562, len: 5)
        LlvmExprEmit.put_lbl(mut out, mut cur, lc); C11Buf.put_b(mut out, mut cur, 10)
        LlvmExprEmit.put_lbl(mut out, mut cur, le); C11Buf.put_w(mut out, mut cur, 0x0A3A, len: 2)
    }

    private fun emit_stmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let k: u32 = AstArena.node_kind(ast, node)
        if k == 11 || k == 12 {
            let vr: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
            LlvmAstEmit.emit_alloca_slot(src, tokens, AstArena.node_tok(ast, node), mut out, mut cur)
            LlvmAstEmit.emit_store_slot(src, tokens, AstArena.node_tok(ast, node), vr, mut out, mut cur)
        } else if k == 13 {
            let vr: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
            LlvmAstEmit.emit_store_slot(src, tokens, AstArena.node_tok(ast, AstArena.node_a(ast, node)), vr, mut out, mut cur)
        } else if k == 17 {
            LlvmAstEmit.emit_for_range_ll(src, tokens, ast, extra, node, mut out, mut cur)
        } else if k == 19 || (k == 22 && tail_ret) {
            let vr: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
            C11Buf.put_w(mut out, mut cur, 0x207465722020, len: 6); C11Buf.put_w(mut out, mut cur, 0x20343669, len: 4)
            LlvmExprEmit.put_vreg(mut out, mut cur, vr); C11Buf.put_b(mut out, mut cur, 10)
            if cur.len >= 4 { cur[3] = 1 }
        } else if k == 22 {
            let _v: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        }
    }

    private fun emit_block(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if blk == 0 { return }
        let off: usize = AstArena.node_a(ast, blk) as usize; let cnt: usize = AstArena.node_b(ast, blk) as usize
        for i in 0..cnt {
            if off +% i < extra.len {
                LlvmAstEmit.emit_stmt(src, tokens, ast, extra, extra[off +% i], tail_ret: tail_ret && (i +% 1 == cnt), mut out, mut cur)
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
        if cur.len >= 4 { cur[1] = 0; cur[2] = 0; cur[3] = 0 }
        C11Buf.put_w(mut out, mut cur, 0x20656E69666564, len: 7); C11Buf.put_w(mut out, mut cur, 0x4020343669, len: 5)
        if owner_tok != 0xFFFF_FFFF {
            C11Buf.put_tok(src, tokens, owner_tok, mut out, mut cur); C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
        }
        C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, fn_node), mut out, mut cur); C11Buf.put_b(mut out, mut cur, 40)
        for i in 0..p_cnt {
            if i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
            if p_off +% i < extra.len {
                C11Buf.put_w(mut out, mut cur, 0x2520343669, len: 5)
                C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, extra[p_off +% i]), mut out, mut cur)
            }
        }
        C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4); C11Buf.put_w(mut out, mut cur, 0x0A3A7972746E65, len: 7)
        for i in 0..p_cnt {
            if p_off +% i < extra.len {
                let ptok: u32 = AstArena.node_tok(ast, extra[p_off +% i])
                LlvmAstEmit.emit_alloca_slot(src, tokens, ptok, mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x6F74732020, len: 5); C11Buf.put_w(mut out, mut cur, 0x3669206572, len: 5)
                C11Buf.put_w(mut out, mut cur, 0x252034, len: 3); C11Buf.put_tok(src, tokens, ptok, mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x727470202C, len: 5); C11Buf.put_w(mut out, mut cur, 0x2520, len: 2)
                C11Buf.put_tok(src, tokens, ptok, mut out, mut cur); C11Buf.put_w(mut out, mut cur, 0x0A732E, len: 3)
            }
        }
        LlvmAstEmit.emit_block(src, tokens, ast, extra, body, tail_ret: true, mut out, mut cur)
        if cur.len >= 4 && cur[3] == 0 {
            C11Buf.put_w(mut out, mut cur, 0x207465722020, len: 6); C11Buf.put_w(mut out, mut cur, 0x0A3020343669, len: 6)
        }
        C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
    }

    /// Emits complete valid LLVM IR for all functions and struct methods in `mod_root`.
    pub fun emit_module(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mod_root: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> usize {
        let d_off: usize = AstArena.node_a(ast, mod_root) as usize; let d_cnt: usize = AstArena.node_b(ast, mod_root) as usize
        for i in 0..d_cnt {
            if d_off +% i >= extra.len { break }
            let d: u32 = extra[d_off +% i]; let dk: u32 = AstArena.node_kind(ast, d)
            if dk == AstKind.fun_decl() {
                LlvmAstEmit.emit_one_fn(src, tokens, ast, extra, fn_node: d, owner_tok: 0xFFFF_FFFF, mut out, mut cur)
            } else if dk == AstKind.struct_decl() {
                let st_tok: u32 = AstArena.node_tok(ast, d)
                let m_off: usize = AstArena.node_a(ast, d) as usize; let m_cnt: usize = AstArena.node_b(ast, d) as usize
                for j in 0..m_cnt {
                    if m_off +% j < extra.len && AstArena.node_kind(ast, extra[m_off +% j]) == AstKind.fun_decl() {
                        LlvmAstEmit.emit_one_fn(src, tokens, ast, extra, fn_node: extra[m_off +% j], owner_tok: st_tok, mut out, mut cur)
                    }
                }
            }
        }
        cur.len > 0 ? (cur[0] as usize) : 0
    }
}

/// Exported pure-`al` C-ABI direct LLVM IR emitter over the flat SoA AST (SH7).
pub fun al_emit_llvm_ast(
    _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
    mod_root: u32, mut out: Span<u8>, mut cur: Span<u32>
) -> usize {
    LlvmAstEmit.emit_module(src, tokens, ast, extra, mod_root: mod_root, mut out, mut cur)
}
