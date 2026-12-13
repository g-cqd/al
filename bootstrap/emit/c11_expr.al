/// Pure-`al` Stage-1 C11 expression emitter over the flat SoA `AstArena` (SH3).
///
/// Emits all expressions in the `bootstrap/` language subset into strict `-std=c11 -Wall -Wextra -Werror`
/// C11: literals, identifiers, `Span` indexing (`s.ptr[i]`), `.count`, `Struct.fn` -> `Struct__fn`,
/// `StackBuf.alloc*` compound literals, casts, unary/binary/wrapping ops, and ternary `?:`.
mod bootstrap.emit.c11_expr

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.c11_buf

/// Expression-level C11 code generator over `AstArena` nodes.
pub struct C11ExprEmit {
    private fun emit_bin_op(_ op: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        switch op {
            case 45 { C11Buf.put_w(mut out, mut cur, 0x203C20, len: 3) }       // " < "
            case 46 { C11Buf.put_w(mut out, mut cur, 0x203E20, len: 3) }       // " > "
            case 48 { C11Buf.put_w(mut out, mut cur, 0x203D3D20, len: 4) }     // " == "
            case 49 { C11Buf.put_w(mut out, mut cur, 0x203D2120, len: 4) }     // " != "
            case 50 { C11Buf.put_w(mut out, mut cur, 0x203D3C20, len: 4) }     // " <= "
            case 51 { C11Buf.put_w(mut out, mut cur, 0x203D3E20, len: 4) }     // " >= "
            case 52, 57 { C11Buf.put_w(mut out, mut cur, 0x202B20, len: 3) }   // " + "
            case 53, 58 { C11Buf.put_w(mut out, mut cur, 0x202D20, len: 3) }   // " - "
            case 54, 59 { C11Buf.put_w(mut out, mut cur, 0x202A20, len: 3) }   // " * "
            case 55 { C11Buf.put_w(mut out, mut cur, 0x202F20, len: 3) }       // " / "
            case 56 { C11Buf.put_w(mut out, mut cur, 0x202520, len: 3) }       // " % "
            case 65 { C11Buf.put_w(mut out, mut cur, 0x202620, len: 3) }       // " & "
            case 66 { C11Buf.put_w(mut out, mut cur, 0x20262620, len: 4) }     // " && "
            case 67 { C11Buf.put_w(mut out, mut cur, 0x207C20, len: 3) }       // " | "
            case 68 { C11Buf.put_w(mut out, mut cur, 0x207C7C20, len: 4) }     // " || "
            case 69 { C11Buf.put_w(mut out, mut cur, 0x205E20, len: 3) }       // " ^ "
            case 90 { C11Buf.put_w(mut out, mut cur, 0x203C3C20, len: 4) }     // " << "
            case 91 { C11Buf.put_w(mut out, mut cur, 0x203E3E20, len: 4) }     // " >> "
            default { C11Buf.put_w(mut out, mut cur, 0x202B20, len: 3) }
        }
    }

    private fun is_stackbuf_ident(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.node_kind(ast, node) != AstKind.ident() { return false }
        let ti: usize = AstArena.node_tok(ast, node) as usize
        if ti >= tokens.count { return false }
        AstArena.tok_is_word(src, tokens[ti], 0x6675426B63617453, len: 8) // "StackBuf"
    }

    private fun emit_stackbuf_call(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        method_tok: u32,
        arg_off: u32,
        mut out: Span<u8>,
        mut cur: Span<u32>
    ) {
        let mtok: u64 = (method_tok as usize) < tokens.count ? tokens[method_tok as usize] : 0
        var span_ty: u32 = SemaTy.ty_span_u8()
        var elem_ty: u32 = SemaTy.ty_u8()
        let mlen: usize = tok_len(mtok)
        if mlen == 9 {
            // alloc_u32 vs alloc_u64: inspect last byte ('2' vs '4')
            let last_off: usize = tok_off(mtok) +% 8
            let last_b: u8 = last_off < src.count ? src[last_off] : 50
            if last_b == 52 {
                span_ty = SemaTy.ty_span_u64()
                elem_ty = SemaTy.ty_u64()
            } else {
                span_ty = SemaTy.ty_span_u32()
                elem_ty = SemaTy.ty_u32()
            }
        }
        let arg_node: u32 = (arg_off as usize) < extra.count ? extra[arg_off as usize] : 0
        let count_expr: u32 = AstArena.node_a(ast, arg_node)
        // "(al_span_T){ (elem_T[N]){0}, (size_t)(N) }"
        C11Buf.put_b(mut out, mut cur, 40)
        C11Buf.put_c_type(mut out, mut cur, span_ty)
        C11Buf.put_w(mut out, mut cur, 0x28207B29, len: 4) // "){ ("
        C11Buf.put_c_type(mut out, mut cur, elem_ty)
        C11Buf.put_b(mut out, mut cur, 91) // '['
        C11ExprEmit.emit_expr(src, tokens, ast, extra, count_expr, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x2C7D307B295D, len: 6) // "]){0},"
        C11Buf.put_w(mut out, mut cur, 0x657A69732820, len: 6) // " (size"
        C11Buf.put_w(mut out, mut cur, 0x2829745F, len: 4)     // "_t)("
        C11ExprEmit.emit_expr(src, tokens, ast, extra, count_expr, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x7D2029, len: 3)       // ") }"
    }

    private fun is_upper_ident(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.node_kind(ast, node) != AstKind.ident() { return false }
        let ti: usize = AstArena.node_tok(ast, node) as usize
        if ti >= tokens.count { return false }
        let off: usize = tok_off(tokens[ti])
        off < src.count && src[off] >= 65 && src[off] <= 90
    }

    private fun is_self_ident(_ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ node: u32) -> bool {
        if AstArena.node_kind(ast, node) != AstKind.ident() { return false }
        let ti: usize = AstArena.node_tok(ast, node) as usize
        if ti >= tokens.count { return false }
        AstArena.tok_is_word(src, tokens[ti], 0x666C6573, len: 4) // "self"
    }

    private fun lookup_local_struct(_ src: Span<u8>, _ tokens: Span<u64>, _ cur: Span<u32>, _ var_tok: u32) -> u32 {
        if cur.count < 8 || (var_tok as usize) >= tokens.count { return 0xFFFF_FFFF }
        let vh: u64 = AstArena.tok_hash(src, tokens[var_tok as usize])
        let n: usize = cur[6] as usize
        for i in 0..n {
            let slot: usize = 8 +% (i *% 2)
            if slot +% 1 < cur.count {
                let st_tok: usize = cur[slot] as usize
                if st_tok < tokens.count && AstArena.tok_hash(src, tokens[st_tok]) == vh {
                    return cur[slot +% 1]
                }
            }
        }
        0xFFFF_FFFF
    }

    private fun emit_struct_ctor(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        type_tok: u32,
        arg_off: u32,
        argc: usize,
        mut out: Span<u8>,
        mut cur: Span<u32>
    ) {
        // "(TypeName){ .f0 = e0, .f1 = e1 }"
        C11Buf.put_b(mut out, mut cur, 40)
        C11Buf.put_tok(src, tokens, type_tok, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x207B29, len: 3) // "){ "
        for i in 0..argc {
            if i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
            if (arg_off as usize) +% i < extra.count {
                let an: u32 = extra[(arg_off as usize) +% i]
                let lbl: u32 = AstArena.node_tok(ast, an)
                if lbl > 0 {
                    C11Buf.put_b(mut out, mut cur, 46)
                    C11Buf.put_tok(src, tokens, lbl -% 1, mut out, mut cur)
                    C11Buf.put_w(mut out, mut cur, 0x203D20, len: 3)
                }
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, an), mut out, mut cur)
            }
        }
        C11Buf.put_w(mut out, mut cur, 0x7D20, len: 2)
    }

    private fun emit_call_args_tail(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        arg_off: u32, argc: usize, has_first: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        for i in 0..argc {
            if has_first || i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
            if (arg_off as usize) +% i < extra.count {
                let arg_node: u32 = extra[(arg_off as usize) +% i]
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, arg_node), mut out, mut cur)
            }
        }
        C11Buf.put_b(mut out, mut cur, 41)
    }

    private fun emit_call(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        _ node: u32,
        mut out: Span<u8>,
        mut cur: Span<u32>
    ) {
        let callee: u32 = AstArena.node_a(ast, node)
        let arg_off: u32 = AstArena.node_b(ast, node)
        let argc: usize = AstArena.node_aux(ast, node) as usize
        if C11ExprEmit.is_upper_ident(src, tokens, ast, callee) {
            C11ExprEmit.emit_struct_ctor(
                src, tokens, ast, extra, type_tok: AstArena.node_tok(ast, callee), arg_off: arg_off, argc: argc, mut out, mut cur
            )
            return
        }
        if AstArena.node_kind(ast, callee) == AstKind.member() {
            let base: u32 = AstArena.node_a(ast, callee)
            let mtok: u32 = AstArena.node_tok(ast, callee)
            if C11ExprEmit.is_stackbuf_ident(src, tokens, ast, base) {
                C11ExprEmit.emit_stackbuf_call(src, tokens, ast, extra, method_tok: mtok, arg_off: arg_off, mut out, mut cur)
                return
            }
            if C11ExprEmit.is_self_ident(src, tokens, ast, base) && cur.count >= 6 && cur[4] != 0xFFFF_FFFF {
                // `self.method(args)` -> `Owner__method(self, args)`
                C11Buf.put_tok(src, tokens, cur[4], mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
                C11Buf.put_tok(src, tokens, mtok, mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x666C657328, len: 5) // "(self"
                C11ExprEmit.emit_call_args_tail(src, tokens, ast, extra, arg_off: arg_off, argc: argc, has_first: true, mut out, mut cur)
                return
            }
            if AstArena.node_kind(ast, base) == AstKind.ident() {
                let vtok: u32 = AstArena.node_tok(ast, base)
                let st_ty: u32 = C11ExprEmit.lookup_local_struct(src, tokens, cur, vtok)
                if st_ty != 0xFFFF_FFFF {
                    // `st.method(args)` -> `StructType__method(&st, args)`
                    C11Buf.put_tok(src, tokens, st_ty, mut out, mut cur)
                    C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
                    C11Buf.put_tok(src, tokens, mtok, mut out, mut cur)
                    C11Buf.put_w(mut out, mut cur, 0x2628, len: 2) // "(&"
                    C11Buf.put_tok(src, tokens, vtok, mut out, mut cur)
                    C11ExprEmit.emit_call_args_tail(src, tokens, ast, extra, arg_off: arg_off, argc: argc, has_first: true, mut out, mut cur)
                    return
                }
            }
            // Static `Struct.method(...)` -> `Struct__method(...)`
            C11ExprEmit.emit_expr(src, tokens, ast, extra, base, mut out, mut cur)
            C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
            C11Buf.put_tok(src, tokens, mtok, mut out, mut cur)
        } else {
            C11ExprEmit.emit_expr(src, tokens, ast, extra, callee, mut out, mut cur)
        }
        C11Buf.put_b(mut out, mut cur, 40)
        C11ExprEmit.emit_call_args_tail(src, tokens, ast, extra, arg_off: arg_off, argc: argc, has_first: false, mut out, mut cur)
    }

    private fun emit_unary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let op: u32 = AstArena.node_aux(ast, node)
        C11Buf.put_b(mut out, mut cur, 40)
        if op == 53 { C11Buf.put_b(mut out, mut cur, 45) }
        else if op == 70 { C11Buf.put_b(mut out, mut cur, 126) }
        else { C11Buf.put_b(mut out, mut cur, 33) }
        C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        C11Buf.put_b(mut out, mut cur, 41)
    }

    private fun emit_binary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        C11Buf.put_b(mut out, mut cur, 40)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        C11ExprEmit.emit_bin_op(AstArena.node_aux(ast, node), mut out, mut cur)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
        C11Buf.put_b(mut out, mut cur, 41)
    }

    private fun emit_ternary(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let pair: usize = AstArena.node_b(ast, node) as usize
        let te: u32 = pair < extra.count ? extra[pair] : 0
        let ee: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        C11Buf.put_b(mut out, mut cur, 40)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x203F20, len: 3)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, te, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x203A20, len: 3)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, ee, mut out, mut cur)
        C11Buf.put_b(mut out, mut cur, 41)
    }

    /// Emits an expression without outer parentheses when it is a binary node (avoids `-Wparentheses-equality`).
    pub fun emit_unparen(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        _ node: u32,
        mut out: Span<u8>,
        mut cur: Span<u32>
    ) {
        if node != 0 && AstArena.node_kind(ast, node) == 36 {
            C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
            C11ExprEmit.emit_bin_op(AstArena.node_aux(ast, node), mut out, mut cur)
            C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
            return
        }
        C11ExprEmit.emit_expr(src, tokens, ast, extra, node, mut out, mut cur)
    }

    /// Emits any expression AST node into `out`.
    pub fun emit_expr(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        _ ast: Span<u32>,
        _ extra: Span<u32>,
        _ node: u32,
        mut out: Span<u8>,
        mut cur: Span<u32>
    ) {
        if node == 0 { C11Buf.put_b(mut out, mut cur, 48); return }
        let k: u32 = AstArena.node_kind(ast, node)
        switch k {
            case 30 { C11Buf.put_int_tok(src, tokens, AstArena.node_tok(ast, node), mut out, mut cur) }
            case 31 {
                if AstArena.node_aux(ast, node) != 0 { C11Buf.put_w(mut out, mut cur, 0x65757274, len: 4) }
                else { C11Buf.put_w(mut out, mut cur, 0x65736C6166, len: 5) }
            }
            case 32, 33, 34 { C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, node), mut out, mut cur) }
            case 35 { C11ExprEmit.emit_unary(src, tokens, ast, extra, node, mut out, mut cur) }
            case 36 { C11ExprEmit.emit_binary(src, tokens, ast, extra, node, mut out, mut cur) }
            case 37 { C11ExprEmit.emit_ternary(src, tokens, ast, extra, node, mut out, mut cur) }
            case 38 { C11ExprEmit.emit_call(src, tokens, ast, extra, node, mut out, mut cur) }
            case 39 {
                // Span indexing: `s[i]` -> `s.ptr[i]`
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x5B7274702E, len: 5) // ".ptr["
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
                C11Buf.put_b(mut out, mut cur, 93)
            }
            case 40 {
                // `EnumName.variant` -> `EnumName__variant`; `self.f` -> `self->f`; `s.count` -> `s.count`
                let base_n: u32 = AstArena.node_a(ast, node)
                C11ExprEmit.emit_expr(src, tokens, ast, extra, base_n, mut out, mut cur)
                if C11ExprEmit.is_upper_ident(src, tokens, ast, base_n) {
                    C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
                } else if cur.count >= 6 && cur[5] != 0 && C11ExprEmit.is_self_ident(src, tokens, ast, base_n) {
                    C11Buf.put_w(mut out, mut cur, 0x3E2D, len: 2)
                } else {
                    C11Buf.put_b(mut out, mut cur, 46)
                }
                C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, node), mut out, mut cur)
            }
            case 41 {
                let ty: u32 = SemaTable.resolve_type(src, tokens, ast, AstArena.node_b(ast, node))
                C11Buf.put_w(mut out, mut cur, 0x2828, len: 2)
                C11Buf.put_c_type(mut out, mut cur, ty)
                C11Buf.put_w(mut out, mut cur, 0x2829, len: 2)
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x2929, len: 2)
            }
            case 44 {
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
            }
            default { C11Buf.put_b(mut out, mut cur, 48) }
        }
    }
}
