/// Pure-`al` Stage-1/2 C11 declaration, struct, test & module emitter over `AstArena` (SH3/SH6).
mod bootstrap.emit.c11_ast

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.c11_buf
use bootstrap.emit.c11_rt
use bootstrap.emit.c11_expr
use bootstrap.emit.c11_stmt

/// Module & declaration C11 emitter over `AstArena`.
pub struct C11AstEmit {
    private fun emit_fn_params(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        p_off: usize, p_cnt: usize, owner_tok: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if p_cnt == 0 { C11Buf.put_w(mut out, mut cur, 0x64696F76, len: 4); return }
        for i in 0..p_cnt {
            if i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
            if p_off +% i >= extra.count { continue }
            let pn: u32 = extra[p_off +% i]
            let paux: u32 = AstArena.node_aux(ast, pn)
            if paux >= 2 && owner_tok != 0xFFFF_FFFF {
                C11Buf.put_tok(src, tokens, owner_tok, mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x666C65732A20, len: 6) // " *self"
                if cur.count >= 6 { cur[5] = 1 }
            } else {
                let _pt: u32 = C11Buf.put_type_node(src, tokens, ast, AstArena.node_a(ast, pn), mut out, mut cur)
                C11Buf.put_b(mut out, mut cur, 32)
                C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, pn), mut out, mut cur)
            }
        }
    }

    private fun emit_fn_sig(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fn_node: u32, owner_tok: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> u32 {
        let meta_off: usize = AstArena.node_a(ast, fn_node) as usize
        if meta_off +% 2 >= extra.count { return 0 }
        let ret_ty: u32 = C11Buf.put_type_node(src, tokens, ast, extra[meta_off +% 2], mut out, mut cur)
        C11Buf.put_b(mut out, mut cur, 32)
        if owner_tok != 0xFFFF_FFFF {
            C11Buf.put_tok(src, tokens, owner_tok, mut out, mut cur)
            C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
        }
        C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, fn_node), mut out, mut cur)
        C11Buf.put_b(mut out, mut cur, 40)
        if cur.count >= 7 { cur[4] = owner_tok; cur[5] = 0; cur[6] = 0 }
        C11AstEmit.emit_fn_params(
            src, tokens, ast, extra, p_off: extra[meta_off] as usize,
            p_cnt: extra[meta_off +% 1] as usize, owner_tok: owner_tok, mut out, mut cur
        )
        C11Buf.put_b(mut out, mut cur, 41)
        ret_ty
    }

    private fun emit_struct_typedef(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st_node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let m_off: usize = AstArena.node_a(ast, st_node) as usize
        let m_cnt: usize = AstArena.node_b(ast, st_node) as usize
        var has_fields: bool = false
        for j in 0..m_cnt {
            if m_off +% j < extra.count && AstArena.node_kind(ast, extra[m_off +% j]) == AstKind.field_decl() {
                has_fields = true
            }
        }
        if !has_fields { return }
        C11Buf.put_w(mut out, mut cur, 0x2066656465707974, len: 8)
        C11Buf.put_w(mut out, mut cur, 0x7B20746375727473, len: 8)
        C11Buf.put_b(mut out, mut cur, 32)
        for j in 0..m_cnt {
            if m_off +% j < extra.count {
                let m: u32 = extra[m_off +% j]
                if AstArena.node_kind(ast, m) == AstKind.field_decl() {
                    let _ft: u32 = C11Buf.put_type_node(src, tokens, ast, AstArena.node_a(ast, m), mut out, mut cur)
                    C11Buf.put_b(mut out, mut cur, 32)
                    C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, m), mut out, mut cur)
                    C11Buf.put_w(mut out, mut cur, 0x203B, len: 2)
                }
            }
        }
        C11Buf.put_w(mut out, mut cur, 0x207D, len: 2)
        C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, st_node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
    }

    private fun emit_test_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        test_node: u32, proto_only: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if cur.count < 4 { return }
        let tid: u32 = cur[3]
        cur[3] = tid +% 1
        if !proto_only { C11Buf.put_b(mut out, mut cur, 10) }
        C11Buf.put_w(mut out, mut cur, 0x5F5F206C6F6F62, len: 7)
        C11Buf.put_w(mut out, mut cur, 0x747365745F6C61, len: 7)
        C11Buf.put_b(mut out, mut cur, 95)
        C11Buf.put_u32(mut out, mut cur, tid)
        C11Buf.put_w(mut out, mut cur, 0x2964696F7628, len: 6)
        if proto_only { C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2); return }
        if cur.count >= 7 { cur[4] = 0xFFFF_FFFF; cur[5] = 0; cur[6] = 0 }
        C11Buf.put_w(mut out, mut cur, 0x0A7B20, len: 3)
        C11StmtEmit.emit_block_body(src, tokens, ast, extra, AstArena.node_b(ast, test_node), tail_ret: true, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
    }

    private fun emit_enum_typedef(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        en_node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let c_off: usize = AstArena.node_a(ast, en_node) as usize
        let c_cnt: usize = AstArena.node_b(ast, en_node) as usize
        let en_tok: u32 = AstArena.node_tok(ast, en_node)
        C11Buf.put_w(mut out, mut cur, 0x2066656465707974, len: 8) // "typedef "
        C11Buf.put_w(mut out, mut cur, 0x207B206D756E65, len: 7)   // "enum { "
        for i in 0..c_cnt {
            if i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
            if c_off +% i < extra.count {
                let cn: u32 = extra[c_off +% i]
                C11Buf.put_tok(src, tokens, en_tok, mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
                C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, cn), mut out, mut cur)
                let val_e: u32 = AstArena.node_a(ast, cn)
                if val_e != 0 {
                    C11Buf.put_w(mut out, mut cur, 0x203D20, len: 3)
                    C11ExprEmit.emit_expr(src, tokens, ast, extra, val_e, mut out, mut cur)
                }
            }
        }
        C11Buf.put_w(mut out, mut cur, 0x207D20, len: 3)
        C11Buf.put_tok(src, tokens, en_tok, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
    }

    private fun emit_one_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        fn_node: u32, owner_tok: u32, proto_only: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let body: u32 = AstArena.node_b(ast, fn_node)
        if body == 0 && !proto_only { return }
        if !proto_only { C11Buf.put_b(mut out, mut cur, 10) }
        let is_exported: bool = owner_tok == 0xFFFF_FFFF && (AstArena.node_aux(ast, fn_node) & 1) != 0
        if !is_exported { C11Buf.put_w(mut out, mut cur, 0x204E465F4C41, len: 6) }
        let ret_ty: u32 = C11AstEmit.emit_fn_sig(src, tokens, ast, extra, fn_node: fn_node, owner_tok: owner_tok, mut out, mut cur)
        if proto_only { C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2); return }
        if cur.count >= 32 { cur[30] = 0; cur[31] = ret_ty == 0 ? 1 : 0 }
        C11Buf.put_w(mut out, mut cur, 0x0A7B20, len: 3)
        C11StmtEmit.emit_block_body(src, tokens, ast, extra, body, tail_ret: ret_ty != 0, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
    }

    private fun emit_struct_pass(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        st_node: u32, proto_only: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if proto_only { C11AstEmit.emit_struct_typedef(src, tokens, ast, extra, st_node: st_node, mut out, mut cur) }
        let st_tok: u32 = AstArena.node_tok(ast, st_node)
        let m_off: usize = AstArena.node_a(ast, st_node) as usize
        let m_cnt: usize = AstArena.node_b(ast, st_node) as usize
        for j in 0..m_cnt {
            if m_off +% j < extra.count && AstArena.node_kind(ast, extra[m_off +% j]) == AstKind.fun_decl() {
                C11AstEmit.emit_one_fn(src, tokens, ast, extra, fn_node: extra[m_off +% j], owner_tok: st_tok, proto_only: proto_only, mut out, mut cur)
            }
        }
    }

    /// Emits a complete module's forward prototypes (`proto_only == true`) or definitions into `out`.
    pub fun emit_module_pass(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        mod_root: u32, proto_only: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let d_off: usize = AstArena.node_a(ast, mod_root) as usize
        let d_cnt: usize = AstArena.node_b(ast, mod_root) as usize
        for i in 0..d_cnt {
            if d_off +% i >= extra.count { break }
            let d: u32 = extra[d_off +% i]
            let dk: u32 = AstArena.node_kind(ast, d)
            if dk == AstKind.enum_decl() && proto_only {
                C11AstEmit.emit_enum_typedef(src, tokens, ast, extra, en_node: d, mut out, mut cur)
            } else if dk == AstKind.fun_decl() {
                C11AstEmit.emit_one_fn(src, tokens, ast, extra, fn_node: d, owner_tok: 0xFFFF_FFFF, proto_only: proto_only, mut out, mut cur)
            } else if dk == AstKind.struct_decl() {
                C11AstEmit.emit_struct_pass(src, tokens, ast, extra, st_node: d, proto_only: proto_only, mut out, mut cur)
            } else if dk == AstKind.test_decl() && cur.count >= 8 && cur[7] != 0 {
                C11AstEmit.emit_test_fn(src, tokens, ast, extra, test_node: d, proto_only: proto_only, mut out, mut cur)
            }
        }
    }
}

/// Exported pure-`al` C-ABI full-subset C11 emitter entry points (SH3/SH6/SH9).
pub fun al_emit_c11_prelude(mut out: Span<u8>, mut cur: Span<u32>) {
    C11Buf.put_prelude(mut out, mut cur)
    C11RtEmit.emit_runtime_helpers(mut out, mut cur)
}

pub fun al_emit_c11_module_pass(
    _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
    mod_root: u32, proto_only: u32, mut out: Span<u8>, mut cur: Span<u32>
) {
    C11AstEmit.emit_module_pass(src, tokens, ast, extra, mod_root: mod_root, proto_only: proto_only != 0, mut out, mut cur)
}
