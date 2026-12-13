/// Pure-`al` Stage-1 full-subset C11 statement & module code generator (SH3).
///
/// Emits complete, warning-free `-std=c11 -Wall -Wextra -Werror` C11 code directly from the
/// flat SoA `AstArena`: forward declarations, top-level functions, struct static methods,
/// `let`/`var`, assignments, `if`/`else`, `switch`/`case`/`default`, `for i in a..b`,
/// `for cond`, `return`/`break`/`continue`, and implicit trailing-expression returns.
mod bootstrap.emit.c11_ast

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.c11_buf
use bootstrap.emit.c11_expr

/// Statement & module C11 emitter over `AstArena`.
pub struct C11AstEmit {
    private fun emit_assign_op(_ ak: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        switch ak {
            case 47 { C11Buf.put_w(mut out, mut cur, 0x203D20, len: 3) }   // " = "
            case 79 { C11Buf.put_w(mut out, mut cur, 0x203D2B20, len: 4) } // " += "
            case 80 { C11Buf.put_w(mut out, mut cur, 0x203D2D20, len: 4) } // " -= "
            case 81 { C11Buf.put_w(mut out, mut cur, 0x203D2A20, len: 4) } // " *= "
            case 82 { C11Buf.put_w(mut out, mut cur, 0x203D7C20, len: 4) } // " |= "
            case 83 { C11Buf.put_w(mut out, mut cur, 0x203D2620, len: 4) } // " &= "
            default { C11Buf.put_w(mut out, mut cur, 0x203D5E20, len: 4) } // " ^= "
        }
    }

    private fun emit_if(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let pair: usize = AstArena.node_b(ast, node) as usize
        let then_blk: u32 = pair < extra.len ? extra[pair] : 0
        let else_n: u32 = pair +% 1 < extra.len ? extra[pair +% 1] : 0
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x28206669, len: 4) // "if ("
        C11ExprEmit.emit_unparen(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4) // ") {\n"
        C11AstEmit.emit_block_body(src, tokens, ast, extra, then_blk, tail_ret: tail_ret, mut out, mut cur)
        C11Buf.put_indent(mut out, mut cur)
        if else_n != 0 {
            C11Buf.put_w(mut out, mut cur, 0x65736C65207D, len: 6) // "} else"
            if AstArena.node_kind(ast, else_n) == AstKind.if_stmt() {
                C11Buf.put_b(mut out, mut cur, 10)
                C11AstEmit.emit_if(src, tokens, ast, extra, else_n, tail_ret: tail_ret, mut out, mut cur)
            } else {
                C11Buf.put_w(mut out, mut cur, 0x0A7B20, len: 3)
                C11AstEmit.emit_block_body(src, tokens, ast, extra, else_n, tail_ret: tail_ret, mut out, mut cur)
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
            }
        } else {
            C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
        }
    }

    private fun emit_switch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x28686374697773, len: 7) // "switch("
        C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4)
        let arm_off: usize = AstArena.node_b(ast, node) as usize
        let arm_n: usize = AstArena.node_aux(ast, node) as usize
        for i in 0..arm_n {
            if arm_off +% i >= extra.len { break }
            let arm: u32 = extra[arm_off +% i]
            let pat_n: usize = AstArena.node_aux(ast, arm) as usize
            let pat_off: usize = AstArena.node_a(ast, arm) as usize
            if pat_n == 0 {
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x3A746C7561666564, len: 8) // "default:"
                C11Buf.put_w(mut out, mut cur, 0x0A7B20, len: 3)
            } else {
                for j in 0..pat_n {
                    C11Buf.put_indent(mut out, mut cur)
                    C11Buf.put_w(mut out, mut cur, 0x2065736163, len: 5) // "case "
                    if pat_off +% j < extra.len {
                        C11ExprEmit.emit_expr(src, tokens, ast, extra, extra[pat_off +% j], mut out, mut cur)
                    }
                    C11Buf.put_w(mut out, mut cur, 0x0A3A, len: 2)
                }
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A7B, len: 2)
            }
            C11AstEmit.emit_block_body(
                src, tokens, ast, extra, AstArena.node_b(ast, arm), tail_ret: tail_ret, mut out, mut cur
            )
            C11Buf.put_indent(mut out, mut cur)
            C11Buf.put_w(mut out, mut cur, 0x61657262207D, len: 6) // "} brea"
            C11Buf.put_w(mut out, mut cur, 0x0A3B6B, len: 3)       // "k;\n"
        }
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
    }

    private fun emit_for_range(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let ivar_tok: u32 = AstArena.node_tok(ast, node)
        let is_incl: bool = AstArena.node_aux(ast, node) != 0
        let pair: usize = AstArena.node_a(ast, node) as usize
        let lo: u32 = pair < extra.len ? extra[pair] : 0
        let hi: u32 = pair +% 1 < extra.len ? extra[pair +% 1] : 0
        let is_wild: bool = (ivar_tok as usize) < tokens.len && AstArena.tok_is_word(src, tokens[ivar_tok as usize], 95, len: 1)
        let wid: u32 = cur.len >= 3 ? cur[2] : 0
        if cur.len >= 3 { cur[2] = wid +% 1 }
        // for (size_t i = (size_t)(lo); i < (size_t)(hi); ++i) {
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x732820726F66, len: 6) // "for (s"
        C11Buf.put_w(mut out, mut cur, 0x20745F657A69, len: 6) // "ize_t "
        if is_wild { C11Buf.put_w(mut out, mut cur, 0x775F, len: 2); C11Buf.put_u32(mut out, mut cur, wid) }
        else { C11Buf.put_tok(src, tokens, ivar_tok, mut out, mut cur) }
        C11Buf.put_w(mut out, mut cur, 0x28203D20, len: 4) // " = ("
        C11Buf.put_w(mut out, mut cur, 0x2829745F657A6973, len: 8) // "size_t)("
        C11ExprEmit.emit_expr(src, tokens, ast, extra, lo, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x203B29, len: 3) // "); "
        if is_wild { C11Buf.put_w(mut out, mut cur, 0x775F, len: 2); C11Buf.put_u32(mut out, mut cur, wid) }
        else { C11Buf.put_tok(src, tokens, ivar_tok, mut out, mut cur) }
        if is_incl { C11Buf.put_w(mut out, mut cur, 0x203D3C20, len: 4) }
        else { C11Buf.put_w(mut out, mut cur, 0x203C20, len: 3) }
        C11Buf.put_w(mut out, mut cur, 0x657A697328, len: 5)
        C11Buf.put_w(mut out, mut cur, 0x2829745F, len: 4)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, hi, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x2B2B203B29, len: 5) // "); ++"
        if is_wild { C11Buf.put_w(mut out, mut cur, 0x775F, len: 2); C11Buf.put_u32(mut out, mut cur, wid) }
        else { C11Buf.put_tok(src, tokens, ivar_tok, mut out, mut cur) }
        C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4)
        C11AstEmit.emit_block_body(src, tokens, ast, extra, AstArena.node_b(ast, node), tail_ret: false, mut out, mut cur)
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
    }

    private fun emit_let_stmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let ty: u32 = SemaTable.resolve_type(src, tokens, ast, AstArena.node_a(ast, node))
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_c_type(mut out, mut cur, ty == 0 ? SemaTy.ty_u64() : ty)
        C11Buf.put_b(mut out, mut cur, 32)
        C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x203D20, len: 3)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
        let nt: u32 = AstArena.node_tok(ast, node)
        if (nt as usize) < tokens.len {
            let toff: usize = tok_off(tokens[nt as usize])
            if toff < src.len && src[toff] == 95 {
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x2964696F7628, len: 6) // "(void)"
                C11Buf.put_tok(src, tokens, nt, mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            }
        }
    }

    private fun emit_stmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let k: u32 = AstArena.node_kind(ast, node)
        switch k {
            case 11, 12 { C11AstEmit.emit_let_stmt(src, tokens, ast, extra, node, mut out, mut cur) }
            case 13 {
                C11Buf.put_indent(mut out, mut cur)
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
                C11AstEmit.emit_assign_op(AstArena.node_aux(ast, node), mut out, mut cur)
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            }
            case 14 { C11AstEmit.emit_if(src, tokens, ast, extra, node, tail_ret: tail_ret, mut out, mut cur) }
            case 15 { C11AstEmit.emit_switch(src, tokens, ast, extra, node, tail_ret: tail_ret, mut out, mut cur) }
            case 17 { C11AstEmit.emit_for_range(src, tokens, ast, extra, node, mut out, mut cur) }
            case 18 {
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x2820656C696877, len: 7) // "while ("
                C11ExprEmit.emit_unparen(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4)
                C11AstEmit.emit_block_body(src, tokens, ast, extra, AstArena.node_b(ast, node), tail_ret: false, mut out, mut cur)
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
            }
            case 19 {
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x6E7275746572, len: 6)
                let rv: u32 = AstArena.node_a(ast, node)
                if rv != 0 {
                    C11Buf.put_b(mut out, mut cur, 32)
                    C11ExprEmit.emit_expr(src, tokens, ast, extra, rv, mut out, mut cur)
                }
                C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            }
            case 20 { C11Buf.put_indent(mut out, mut cur); C11Buf.put_w(mut out, mut cur, 0x0A3B6B61657262, len: 7) }
            case 21 {
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x65756E69746E6F63, len: 8)
                C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            }
            case 22 {
                C11Buf.put_indent(mut out, mut cur)
                if tail_ret { C11Buf.put_w(mut out, mut cur, 0x206E7275746572, len: 7) }
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            }
            default {}
        }
    }

    private fun emit_block_body(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if blk == 0 { return }
        if cur.len >= 2 { cur[1] = cur[1] +% 1 }
        let off: usize = AstArena.node_a(ast, blk) as usize
        let cnt: usize = AstArena.node_b(ast, blk) as usize
        for i in 0..cnt {
            if off +% i < extra.len {
                let is_last: bool = tail_ret && (i +% 1 == cnt)
                C11AstEmit.emit_stmt(src, tokens, ast, extra, extra[off +% i], tail_ret: is_last, mut out, mut cur)
            }
        }
        if cur.len >= 2 && cur[1] > 0 { cur[1] = cur[1] -% 1 }
    }

    private fun emit_fn_sig(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fn_node: u32, owner_tok: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> u32 {
        let meta_off: usize = AstArena.node_a(ast, fn_node) as usize
        if meta_off +% 2 >= extra.len { return 0 }
        let p_off: usize = extra[meta_off] as usize
        let p_cnt: usize = extra[meta_off +% 1] as usize
        let ret_ty: u32 = SemaTable.resolve_type(src, tokens, ast, extra[meta_off +% 2])
        C11Buf.put_c_type(mut out, mut cur, ret_ty)
        C11Buf.put_b(mut out, mut cur, 32)
        if owner_tok != 0xFFFF_FFFF {
            C11Buf.put_tok(src, tokens, owner_tok, mut out, mut cur)
            C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
        }
        C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, fn_node), mut out, mut cur)
        C11Buf.put_b(mut out, mut cur, 40)
        if p_cnt == 0 {
            C11Buf.put_w(mut out, mut cur, 0x64696F76, len: 4)
        } else {
            for i in 0..p_cnt {
                if i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
                if p_off +% i < extra.len {
                    let pn: u32 = extra[p_off +% i]
                    let pty: u32 = SemaTable.resolve_type(src, tokens, ast, AstArena.node_a(ast, pn))
                    C11Buf.put_c_type(mut out, mut cur, pty)
                    C11Buf.put_b(mut out, mut cur, 32)
                    C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, pn), mut out, mut cur)
                }
            }
        }
        C11Buf.put_b(mut out, mut cur, 41)
        ret_ty
    }

    private fun emit_decls_pass(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mod_root: u32, proto_only: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let d_off: usize = AstArena.node_a(ast, mod_root) as usize
        let d_cnt: usize = AstArena.node_b(ast, mod_root) as usize
        for i in 0..d_cnt {
            if d_off +% i >= extra.len { break }
            let d: u32 = extra[d_off +% i]
            let dk: u32 = AstArena.node_kind(ast, d)
            if dk == AstKind.fun_decl() {
                C11AstEmit.emit_one_fn(src, tokens, ast, extra, fn_node: d, owner_tok: 0xFFFF_FFFF, proto_only: proto_only, mut out, mut cur)
            } else if dk == AstKind.struct_decl() {
                let st_tok: u32 = AstArena.node_tok(ast, d)
                let m_off: usize = AstArena.node_a(ast, d) as usize
                let m_cnt: usize = AstArena.node_b(ast, d) as usize
                for j in 0..m_cnt {
                    if m_off +% j < extra.len {
                        let m: u32 = extra[m_off +% j]
                        if AstArena.node_kind(ast, m) == AstKind.fun_decl() {
                            C11AstEmit.emit_one_fn(src, tokens, ast, extra, fn_node: m, owner_tok: st_tok, proto_only: proto_only, mut out, mut cur)
                        }
                    }
                }
            }
        }
    }

    private fun emit_one_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fn_node: u32, owner_tok: u32, proto_only: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let body: u32 = AstArena.node_b(ast, fn_node)
        if body == 0 && !proto_only { return }
        if !proto_only { C11Buf.put_b(mut out, mut cur, 10) }
        // Emit `static ` on internal struct methods & private helpers so C11 `-O3` inlines aggressively!
        let is_exported: bool = owner_tok == 0xFFFF_FFFF && (AstArena.node_aux(ast, fn_node) & 1) != 0
        if !is_exported {
            C11Buf.put_w(mut out, mut cur, 0x204E465F4C41, len: 6) // "AL_FN "
        }
        let ret_ty: u32 = C11AstEmit.emit_fn_sig(src, tokens, ast, extra, fn_node: fn_node, owner_tok: owner_tok, mut out, mut cur)
        if proto_only {
            C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            return
        }
        C11Buf.put_w(mut out, mut cur, 0x0A7B20, len: 3)
        C11AstEmit.emit_block_body(src, tokens, ast, extra, body, tail_ret: ret_ty != 0, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
    }

    /// Emits a complete module's forward prototypes (`proto_only == true`) or definitions into `out`.
    pub fun emit_module_pass(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mod_root: u32, proto_only: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        C11AstEmit.emit_decls_pass(src, tokens, ast, extra, mod_root: mod_root, proto_only: proto_only, mut out, mut cur)
    }

    /// Emits a standalone, `-std=c11 -Wall -Wextra -Werror`-clean C11 translation unit for one parsed module.
    pub fun emit_standalone(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mod_root: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> usize {
        if cur.len >= 3 { cur[0] = 0; cur[1] = 0; cur[2] = 0 }
        C11Buf.put_prelude(mut out, mut cur)
        C11AstEmit.emit_decls_pass(src, tokens, ast, extra, mod_root: mod_root, proto_only: true, mut out, mut cur)
        C11AstEmit.emit_decls_pass(src, tokens, ast, extra, mod_root: mod_root, proto_only: false, mut out, mut cur)
        cur.len > 0 ? (cur[0] as usize) : 0
    }
}

/// Exported pure-`al` C-ABI full-subset C11 emitter entry points (SH3).
pub fun al_emit_c11_prelude(mut out: Span<u8>, mut cur: Span<u32>) {
    C11Buf.put_prelude(mut out, mut cur)
}

pub fun al_emit_c11_module_pass(
    _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
    mod_root: u32, proto_only: u32, mut out: Span<u8>, mut cur: Span<u32>
) {
    C11AstEmit.emit_module_pass(src, tokens, ast, extra, mod_root: mod_root, proto_only: proto_only != 0, mut out, mut cur)
}
