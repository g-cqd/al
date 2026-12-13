/// Pure-`al` Stage-1 C11 statement & block emitter over the flat SoA `AstArena` (SH3/SH6).
mod bootstrap.emit.c11_stmt

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.sema.symbols
use bootstrap.emit.c11_buf
use bootstrap.emit.c11_expr

/// Statement & block C11 code generator over `AstArena`.
pub struct C11StmtEmit {
    private fun emit_assign_op(_ ak: u32, mut out: Span<u8>, mut cur: Span<u32>) {
        switch ak {
            case 47 { C11Buf.put_w(mut out, mut cur, 0x203D20, len: 3) }
            case 79 { C11Buf.put_w(mut out, mut cur, 0x203D2B20, len: 4) }
            case 80 { C11Buf.put_w(mut out, mut cur, 0x203D2D20, len: 4) }
            case 81 { C11Buf.put_w(mut out, mut cur, 0x203D2A20, len: 4) }
            case 82 { C11Buf.put_w(mut out, mut cur, 0x203D7C20, len: 4) }
            case 83 { C11Buf.put_w(mut out, mut cur, 0x203D2620, len: 4) }
            default { C11Buf.put_w(mut out, mut cur, 0x203D5E20, len: 4) }
        }
    }

    private fun emit_if(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let pair: usize = AstArena.node_b(ast, node) as usize
        let then_blk: u32 = pair < extra.count ? extra[pair] : 0
        let else_n: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x28206669, len: 4) // "if ("
        C11ExprEmit.emit_unparen(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4) // ") {\n"
        C11StmtEmit.emit_block_body(src, tokens, ast, extra, then_blk, tail_ret: tail_ret, mut out, mut cur)
        C11Buf.put_indent(mut out, mut cur)
        if else_n != 0 {
            C11Buf.put_w(mut out, mut cur, 0x65736C65207D, len: 6) // "} else"
            if AstArena.node_kind(ast, else_n) == AstKind.if_stmt() {
                C11Buf.put_b(mut out, mut cur, 10)
                C11StmtEmit.emit_if(src, tokens, ast, extra, else_n, tail_ret: tail_ret, mut out, mut cur)
            } else {
                C11Buf.put_w(mut out, mut cur, 0x0A7B20, len: 3)
                C11StmtEmit.emit_block_body(src, tokens, ast, extra, else_n, tail_ret: tail_ret, mut out, mut cur)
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
            if arm_off +% i >= extra.count { break }
            let arm: u32 = extra[arm_off +% i]
            let pat_n: usize = AstArena.node_aux(ast, arm) as usize
            let pat_off: usize = AstArena.node_a(ast, arm) as usize
            if pat_n == 0 {
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x3A746C7561666564, len: 8)
                C11Buf.put_w(mut out, mut cur, 0x0A7B20, len: 3)
            } else {
                for j in 0..pat_n {
                    C11Buf.put_indent(mut out, mut cur)
                    C11Buf.put_w(mut out, mut cur, 0x2065736163, len: 5)
                    if pat_off +% j < extra.count {
                        C11ExprEmit.emit_expr(src, tokens, ast, extra, extra[pat_off +% j], mut out, mut cur)
                    }
                    C11Buf.put_w(mut out, mut cur, 0x0A3A, len: 2)
                }
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A7B, len: 2)
            }
            C11StmtEmit.emit_block_body(
                src, tokens, ast, extra, AstArena.node_b(ast, arm), tail_ret: tail_ret, mut out, mut cur
            )
            C11Buf.put_indent(mut out, mut cur)
            C11Buf.put_w(mut out, mut cur, 0x61657262207D, len: 6)
            C11Buf.put_w(mut out, mut cur, 0x0A3B6B, len: 3)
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
        let lo: u32 = pair < extra.count ? extra[pair] : 0
        let hi: u32 = pair +% 1 < extra.count ? extra[pair +% 1] : 0
        let is_wild: bool = (ivar_tok as usize) < tokens.count && AstArena.tok_is_word(src, tokens[ivar_tok as usize], 95, len: 1)
        let wid: u32 = cur.count >= 3 ? cur[2] : 0
        if cur.count >= 3 { cur[2] = wid +% 1 }
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x732820726F66, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x20745F657A69, len: 6)
        if is_wild { C11Buf.put_w(mut out, mut cur, 0x775F, len: 2); C11Buf.put_u32(mut out, mut cur, wid) }
        else { C11Buf.put_tok(src, tokens, ivar_tok, mut out, mut cur) }
        C11Buf.put_w(mut out, mut cur, 0x28203D20, len: 4)
        C11Buf.put_w(mut out, mut cur, 0x2829745F657A6973, len: 8)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, lo, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x203B29, len: 3)
        if is_wild { C11Buf.put_w(mut out, mut cur, 0x775F, len: 2); C11Buf.put_u32(mut out, mut cur, wid) }
        else { C11Buf.put_tok(src, tokens, ivar_tok, mut out, mut cur) }
        if is_incl { C11Buf.put_w(mut out, mut cur, 0x203D3C20, len: 4) }
        else { C11Buf.put_w(mut out, mut cur, 0x203C20, len: 3) }
        C11Buf.put_w(mut out, mut cur, 0x657A697328, len: 5)
        C11Buf.put_w(mut out, mut cur, 0x2829745F, len: 4)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, hi, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x2B2B203B29, len: 5)
        if is_wild { C11Buf.put_w(mut out, mut cur, 0x775F, len: 2); C11Buf.put_u32(mut out, mut cur, wid) }
        else { C11Buf.put_tok(src, tokens, ivar_tok, mut out, mut cur) }
        C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4)
        C11StmtEmit.emit_block_body(src, tokens, ast, extra, AstArena.node_b(ast, node), tail_ret: false, mut out, mut cur)
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
    }

    private fun emit_let_stmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let ty_node: u32 = AstArena.node_a(ast, node)
        let nt: u32 = AstArena.node_tok(ast, node)
        C11Buf.put_indent(mut out, mut cur)
        let ty: u32 = ty_node != 0
            ? C11Buf.put_type_node(src, tokens, ast, ty_node, mut out, mut cur)
            : SemaTy.ty_u64()
        if ty_node == 0 { C11Buf.put_c_type(mut out, mut cur, SemaTy.ty_u64()) }
        if ty == SemaTy.ty_user() && ty_node != 0 && cur.count >= 32 {
            let ln: usize = cur[6] as usize
            if ln < 12 {
                cur[8 +% (ln *% 2)] = nt
                cur[8 +% (ln *% 2) +% 1] = AstArena.node_tok(ast, ty_node)
                cur[6] = (ln +% 1) as u32
            }
        }
        C11Buf.put_b(mut out, mut cur, 32)
        C11Buf.put_tok(src, tokens, nt, mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x203D20, len: 3)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
        if AstArena.node_kind(ast, AstArena.node_b(ast, node)) == AstKind.try_expr() {
            C11StmtEmit.emit_try_check(mut out, mut cur)
        }
        if (nt as usize) < tokens.count {
            let toff: usize = tok_off(tokens[nt as usize])
            if toff < src.count && src[toff] == 95 {
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x2964696F7628, len: 6)
                C11Buf.put_tok(src, tokens, nt, mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            }
        }
    }

    private fun emit_err_return(mut out: Span<u8>, mut cur: Span<u32>) {
        // Inside `do { ... } catch` (cur[30] > 0) jump to catch label; otherwise return from function.
        if cur.count >= 32 && cur[30] > 0 {
            C11Buf.put_w(mut out, mut cur, 0x6F746F67, len: 4) // "goto"
            C11Buf.put_w(mut out, mut cur, 0x635F6C615F20, len: 6) // " _al_c"
            C11Buf.put_u32(mut out, mut cur, cur[30])
            C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            return
        }
        if cur.count >= 32 && cur[31] != 0 {
            C11Buf.put_w(mut out, mut cur, 0x6E7275746572, len: 6)
            C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
        } else {
            C11Buf.put_w(mut out, mut cur, 0x206E7275746572, len: 7)
            C11Buf.put_w(mut out, mut cur, 0x0A3B30, len: 3)
        }
    }

    private fun emit_try_check(mut out: Span<u8>, mut cur: Span<u32>) {
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x28206669, len: 4)          // "if ("
        C11Buf.put_w(mut out, mut cur, 0x72655F6C615F, len: 6)      // "_al_er"
        C11Buf.put_w(mut out, mut cur, 0x67616C665F72, len: 6)      // "r_flag"
        C11Buf.put_w(mut out, mut cur, 0x207B2029, len: 4)          // ") { "
        C11StmtEmit.emit_err_return(mut out, mut cur)
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
    }

    private fun emit_throw(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x72655F6C615F, len: 6)      // "_al_er"
        C11Buf.put_w(mut out, mut cur, 0x65646F635F72, len: 6)      // "r_code"
        C11Buf.put_w(mut out, mut cur, 0x6928203D20, len: 5)        // " = (i"
        C11Buf.put_w(mut out, mut cur, 0x745F3436746E, len: 6)      // "nt64_t"
        C11Buf.put_w(mut out, mut cur, 0x2829, len: 2)
        C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x5F203B29, len: 4)          // "); _"
        C11Buf.put_w(mut out, mut cur, 0x7272655F6C61, len: 6)      // "al_err"
        C11Buf.put_w(mut out, mut cur, 0x67616C665F, len: 5)        // "_flag"
        C11Buf.put_w(mut out, mut cur, 0x203B31203D20, len: 6)      // " = 1; "
        C11StmtEmit.emit_err_return(mut out, mut cur)
    }

    private fun emit_do_catch(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let cid: u32 = cur.count >= 3 ? (cur[2] +% 1) : 1
        if cur.count >= 3 { cur[2] = cid }
        let prev_catch: u32 = cur.count >= 32 ? cur[30] : 0
        if cur.count >= 32 { cur[30] = cid }
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x72655F6C615F, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x67616C665F72, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x0A3B30203D20, len: 6) // " = 0;\n"
        C11StmtEmit.emit_block_body(src, tokens, ast, extra, AstArena.node_a(ast, node), tail_ret: tail_ret, mut out, mut cur)
        if cur.count >= 32 { cur[30] = prev_catch }
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x635F6C615F, len: 5)   // "_al_c"
        C11Buf.put_u32(mut out, mut cur, cid)
        C11Buf.put_w(mut out, mut cur, 0x6669203B3A, len: 5)   // ":; if"
        C11Buf.put_w(mut out, mut cur, 0x615F2820, len: 4)     // " (_a"
        C11Buf.put_w(mut out, mut cur, 0x7272655F6C, len: 5)   // "l_err"
        C11Buf.put_w(mut out, mut cur, 0x67616C665F, len: 5)   // "_flag"
        C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4)     // ") {\n"
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x72655F6C615F, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x67616C665F72, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x0A3B30203D20, len: 6)
        let etok: u32 = AstArena.node_tok(ast, node)
        if etok > 0 && ((etok -% 1) as usize) < tokens.count {
            let e_off: usize = tok_off(tokens[(etok -% 1) as usize])
            if e_off < src.count && src[e_off] != 95 {
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x745F3436746E69, len: 7)
                C11Buf.put_b(mut out, mut cur, 32)
                C11Buf.put_tok(src, tokens, etok -% 1, mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x5F203D20, len: 4)
                C11Buf.put_w(mut out, mut cur, 0x7272655F6C61, len: 6)
                C11Buf.put_w(mut out, mut cur, 0x65646F635F, len: 5)
                C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            }
        }
        C11StmtEmit.emit_block_body(src, tokens, ast, extra, AstArena.node_b(ast, node), tail_ret: tail_ret, mut out, mut cur)
        C11Buf.put_indent(mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x0A7D, len: 2)
    }

    private fun emit_stmt(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        let k: u32 = AstArena.node_kind(ast, node)
        switch k {
            case 11, 12 { C11StmtEmit.emit_let_stmt(src, tokens, ast, extra, node, mut out, mut cur) }
            case 13 {
                C11Buf.put_indent(mut out, mut cur)
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
                C11StmtEmit.emit_assign_op(AstArena.node_aux(ast, node), mut out, mut cur)
                C11ExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
            }
            case 14 { C11StmtEmit.emit_if(src, tokens, ast, extra, node, tail_ret: tail_ret, mut out, mut cur) }
            case 15 { C11StmtEmit.emit_switch(src, tokens, ast, extra, node, tail_ret: tail_ret, mut out, mut cur) }
            case 17 { C11StmtEmit.emit_for_range(src, tokens, ast, extra, node, mut out, mut cur) }
            case 18 {
                C11Buf.put_indent(mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x2820656C696877, len: 7)
                C11ExprEmit.emit_unparen(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A7B2029, len: 4)
                C11StmtEmit.emit_block_body(src, tokens, ast, extra, AstArena.node_b(ast, node), tail_ret: false, mut out, mut cur)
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
                let inner: u32 = AstArena.node_a(ast, node)
                C11Buf.put_indent(mut out, mut cur)
                if tail_ret { C11Buf.put_w(mut out, mut cur, 0x206E7275746572, len: 7) }
                C11ExprEmit.emit_expr(src, tokens, ast, extra, inner, mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A3B, len: 2)
                if !tail_ret && AstArena.node_kind(ast, inner) == AstKind.try_expr() {
                    C11StmtEmit.emit_try_check(mut out, mut cur)
                }
            }
            case 24 { C11StmtEmit.emit_throw(src, tokens, ast, extra, node, mut out, mut cur) }
            case 25 { C11StmtEmit.emit_do_catch(src, tokens, ast, extra, node, tail_ret: tail_ret, mut out, mut cur) }
            default {}
        }
    }

    /// Emits all statements in block `blk`, turning the final expression into `return` when `tail_ret` is true.
    pub fun emit_block_body(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        blk: u32, tail_ret: bool, mut out: Span<u8>, mut cur: Span<u32>
    ) {
        if blk == 0 { return }
        if cur.count >= 2 { cur[1] = cur[1] +% 1 }
        let off: usize = AstArena.node_a(ast, blk) as usize
        let cnt: usize = AstArena.node_b(ast, blk) as usize
        for i in 0..cnt {
            if off +% i < extra.count {
                let is_last: bool = tail_ret && (i +% 1 == cnt)
                C11StmtEmit.emit_stmt(src, tokens, ast, extra, extra[off +% i], tail_ret: is_last, mut out, mut cur)
            }
        }
        if cur.count >= 2 && cur[1] > 0 { cur[1] = cur[1] -% 1 }
    }
}
