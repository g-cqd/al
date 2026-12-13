/// Pure-`al` Stage-2 Direct LLVM IR Expression Emitter over the flat SoA `AstArena` (SH7).
mod bootstrap.emit.llvm_expr

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.emit.c11_buf

/// Direct LLVM IR expression generator over `AstArena` (`cur[0]=pos`, `cur[1]=next_vreg`, `cur[2]=next_lbl`).
pub struct LlvmExprEmit {
    pub fun next_id(mut cur: Span<u32>, slot: usize) -> u32 {
        if slot >= cur.len { return 0 }
        let id: u32 = cur[slot]
        cur[slot] = id +% 1
        id
    }

    pub fun put_vreg(mut out: Span<u8>, mut cur: Span<u32>, _ r: u32) {
        C11Buf.put_w(mut out, mut cur, 0x7625, len: 2)
        C11Buf.put_u32(mut out, mut cur, r)
    }

    pub fun put_lbl(mut out: Span<u8>, mut cur: Span<u32>, _ id: u32) {
        C11Buf.put_b(mut out, mut cur, 76)
        C11Buf.put_u32(mut out, mut cur, id)
    }

    private fun hex_digit(_ b: u8) -> u64 {
        if b >= 48 && b <= 57 { return (b - 48) as u64 }
        if b >= 97 && b <= 102 { return (b - 87) as u64 }
        b >= 65 && b <= 70 ? ((b - 55) as u64) : 0
    }

    private fun parse_hex_val(_ src: Span<u8>, off: usize, len: usize) -> u64 {
        var acc: u64 = 0
        for i in 2..len {
            if off +% i < src.len && src[off +% i] != 95 {
                acc = (acc << 4) | LlvmExprEmit.hex_digit(src[off +% i])
            }
        }
        acc
    }

    private fun parse_int_val(_ src: Span<u8>, _ tokens: Span<u64>, _ ti: u32) -> u64 {
        if (ti as usize) >= tokens.len { return 0 }
        let tok: u64 = tokens[ti as usize]
        let off: usize = tok_off(tok); let len: usize = tok_len(tok)
        if len >= 2 && off +% 1 < src.len && src[off] == 48 && (src[off +% 1] == 120 || src[off +% 1] == 88) {
            return LlvmExprEmit.parse_hex_val(src, off: off, len: len)
        }
        var acc: u64 = 0
        for i in 0..len {
            if off +% i < src.len && src[off +% i] >= 48 && src[off +% i] <= 57 {
                acc = (acc *% 10) +% ((src[off +% i] - 48) as u64)
            }
        }
        acc
    }

    private fun put_u64(mut out: Span<u8>, mut cur: Span<u32>, _ v: u64) {
        if v == 0 { C11Buf.put_b(mut out, mut cur, 48); return }
        var buf: Span<u8> = StackBuf.alloc(24)
        var n: usize = 0; var x: u64 = v
        for x > 0 limit 24 {
            if n < buf.len { buf[n] = (48 +% (x % 10)) as u8; n = n +% 1 }
            x = x / 10
        }
        for i in 0..n { C11Buf.put_b(mut out, mut cur, buf[n -% 1 -% i]) }
    }

    pub fun emit_const(mut out: Span<u8>, mut cur: Span<u32>, _ val: u64) -> u32 {
        let r: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
        C11Buf.put_w(mut out, mut cur, 0x2020, len: 2)
        LlvmExprEmit.put_vreg(mut out, mut cur, r)
        C11Buf.put_w(mut out, mut cur, 0x646461203D20, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x302034366920, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x202C, len: 2)
        LlvmExprEmit.put_u64(mut out, mut cur, val)
        C11Buf.put_b(mut out, mut cur, 10)
        r
    }

    private fun emit_cmp_word(_ op: u32, mut out: Span<u8>, mut cur: Span<u32>) -> bool {
        switch op {
            case 48 { C11Buf.put_w(mut out, mut cur, 0x716520706D6369, len: 7); C11Buf.put_b(mut out, mut cur, 32); true }
            case 49 { C11Buf.put_w(mut out, mut cur, 0x656E20706D6369, len: 7); C11Buf.put_b(mut out, mut cur, 32); true }
            case 45 { C11Buf.put_w(mut out, mut cur, 0x7520706D6369, len: 6); C11Buf.put_w(mut out, mut cur, 0x20746C, len: 3); true }
            case 50 { C11Buf.put_w(mut out, mut cur, 0x7520706D6369, len: 6); C11Buf.put_w(mut out, mut cur, 0x20656C, len: 3); true }
            case 46 { C11Buf.put_w(mut out, mut cur, 0x7520706D6369, len: 6); C11Buf.put_w(mut out, mut cur, 0x207467, len: 3); true }
            case 51 { C11Buf.put_w(mut out, mut cur, 0x7520706D6369, len: 6); C11Buf.put_w(mut out, mut cur, 0x206567, len: 3); true }
            default { C11Buf.put_w(mut out, mut cur, 0x20646461, len: 4); false }
        }
    }

    private fun emit_binop_word(_ op: u32, mut out: Span<u8>, mut cur: Span<u32>) -> bool {
        switch op {
            case 52, 57 { C11Buf.put_w(mut out, mut cur, 0x20646461, len: 4); false }
            case 53, 58 { C11Buf.put_w(mut out, mut cur, 0x20627573, len: 4); false }
            case 54, 59 { C11Buf.put_w(mut out, mut cur, 0x206C756D, len: 4); false }
            case 55     { C11Buf.put_w(mut out, mut cur, 0x2076696475, len: 5); false }
            case 56     { C11Buf.put_w(mut out, mut cur, 0x206D657275, len: 5); false }
            case 65, 66 { C11Buf.put_w(mut out, mut cur, 0x20646E61, len: 4); false }
            case 67, 68 { C11Buf.put_w(mut out, mut cur, 0x20726F, len: 3); false }
            case 69     { C11Buf.put_w(mut out, mut cur, 0x20726F78, len: 4); false }
            case 90     { C11Buf.put_w(mut out, mut cur, 0x206C6873, len: 4); false }
            case 91     { C11Buf.put_w(mut out, mut cur, 0x207268736C, len: 5); false }
            default     { LlvmExprEmit.emit_cmp_word(op, mut out, mut cur) }
        }
    }

    private fun emit_zext_i1(mut out: Span<u8>, mut cur: Span<u32>, _ breg: u32) -> u32 {
        let r: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
        C11Buf.put_w(mut out, mut cur, 0x2020, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, r)
        C11Buf.put_w(mut out, mut cur, 0x7478657A203D20, len: 7); C11Buf.put_w(mut out, mut cur, 0x20316920, len: 4)
        LlvmExprEmit.put_vreg(mut out, mut cur, breg)
        C11Buf.put_w(mut out, mut cur, 0x343669206F7420, len: 7); C11Buf.put_b(mut out, mut cur, 10)
        r
    }

    private fun emit_call_expr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> u32 {
        let callee: u32 = AstArena.node_a(ast, node)
        let arg_off: usize = AstArena.node_b(ast, node) as usize
        let argc: usize = AstArena.node_aux(ast, node) as usize
        var arg_regs: Span<u32> = StackBuf.alloc_u32(16)
        for i in 0..argc {
            if arg_off +% i < extra.len && i < arg_regs.len {
                arg_regs[i] = LlvmExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, extra[arg_off +% i]), mut out, mut cur)
            }
        }
        let r: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
        C11Buf.put_w(mut out, mut cur, 0x2020, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, r)
        C11Buf.put_w(mut out, mut cur, 0x6C6C6163203D20, len: 7); C11Buf.put_w(mut out, mut cur, 0x402034366920, len: 6)
        if AstArena.node_kind(ast, callee) == AstKind.member() {
            C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, AstArena.node_a(ast, callee)), mut out, mut cur)
            C11Buf.put_w(mut out, mut cur, 0x5F5F, len: 2)
            C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, callee), mut out, mut cur)
        } else { C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, callee), mut out, mut cur) }
        C11Buf.put_b(mut out, mut cur, 40)
        for i in 0..argc {
            if i > 0 { C11Buf.put_w(mut out, mut cur, 0x202C, len: 2) }
            C11Buf.put_w(mut out, mut cur, 0x20343669, len: 4)
            if i < arg_regs.len { LlvmExprEmit.put_vreg(mut out, mut cur, arg_regs[i]) }
        }
        C11Buf.put_w(mut out, mut cur, 0x0A29, len: 2)
        r
    }

    private fun emit_ternary_expr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> u32 {
        let cr: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        let pair: usize = AstArena.node_b(ast, node) as usize
        let tr: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, pair < extra.len ? extra[pair] : 0, mut out, mut cur)
        let er: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, pair +% 1 < extra.len ? extra[pair +% 1] : 0, mut out, mut cur)
        let breg: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
        C11Buf.put_w(mut out, mut cur, 0x2020, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, breg)
        C11Buf.put_w(mut out, mut cur, 0x706D6369203D20, len: 7); C11Buf.put_w(mut out, mut cur, 0x366920656E20, len: 6)
        C11Buf.put_w(mut out, mut cur, 0x2034, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, cr)
        C11Buf.put_w(mut out, mut cur, 0x0A30202C, len: 4)
        let r: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
        C11Buf.put_w(mut out, mut cur, 0x2020, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, r)
        C11Buf.put_w(mut out, mut cur, 0x656C6573203D20, len: 7); C11Buf.put_w(mut out, mut cur, 0x203169207463, len: 6)
        LlvmExprEmit.put_vreg(mut out, mut cur, breg); C11Buf.put_w(mut out, mut cur, 0x343669202C, len: 5)
        C11Buf.put_b(mut out, mut cur, 32); LlvmExprEmit.put_vreg(mut out, mut cur, tr)
        C11Buf.put_w(mut out, mut cur, 0x343669202C, len: 5); C11Buf.put_b(mut out, mut cur, 32)
        LlvmExprEmit.put_vreg(mut out, mut cur, er); C11Buf.put_b(mut out, mut cur, 10)
        r
    }

    private fun emit_binary_expr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> u32 {
        let lr: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur)
        let rr: u32 = LlvmExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_b(ast, node), mut out, mut cur)
        let r: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
        C11Buf.put_w(mut out, mut cur, 0x2020, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, r)
        C11Buf.put_w(mut out, mut cur, 0x203D20, len: 3)
        let is_cmp: bool = LlvmExprEmit.emit_binop_word(AstArena.node_aux(ast, node), mut out, mut cur)
        C11Buf.put_w(mut out, mut cur, 0x20343669, len: 4); LlvmExprEmit.put_vreg(mut out, mut cur, lr)
        C11Buf.put_w(mut out, mut cur, 0x202C, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, rr)
        C11Buf.put_b(mut out, mut cur, 10)
        is_cmp ? LlvmExprEmit.emit_zext_i1(mut out, mut cur, r) : r
    }

    /// Emits any expression AST node as SSA LLVM IR and returns its result virtual register ID.
    pub fun emit_expr(
        _ src: Span<u8>, _ tokens: Span<u64>, _ ast: Span<u32>, _ extra: Span<u32>,
        _ node: u32, mut out: Span<u8>, mut cur: Span<u32>
    ) -> u32 {
        if node == 0 { return LlvmExprEmit.emit_const(mut out, mut cur, 0) }
        switch AstArena.node_kind(ast, node) {
            case 30 { LlvmExprEmit.emit_const(mut out, mut cur, LlvmExprEmit.parse_int_val(src, tokens, AstArena.node_tok(ast, node))) }
            case 31 { LlvmExprEmit.emit_const(mut out, mut cur, AstArena.node_aux(ast, node) != 0 ? 1 : 0) }
            case 34 {
                let r: u32 = LlvmExprEmit.next_id(mut cur, slot: 1)
                C11Buf.put_w(mut out, mut cur, 0x2020, len: 2); LlvmExprEmit.put_vreg(mut out, mut cur, r)
                C11Buf.put_w(mut out, mut cur, 0x64616F6C203D20, len: 7); C11Buf.put_w(mut out, mut cur, 0x2C34366920, len: 5)
                C11Buf.put_w(mut out, mut cur, 0x252072747020, len: 6); C11Buf.put_tok(src, tokens, AstArena.node_tok(ast, node), mut out, mut cur)
                C11Buf.put_w(mut out, mut cur, 0x0A732E, len: 3)
                r
            }
            case 36 { LlvmExprEmit.emit_binary_expr(src, tokens, ast, extra, node, mut out, mut cur) }
            case 37 { LlvmExprEmit.emit_ternary_expr(src, tokens, ast, extra, node, mut out, mut cur) }
            case 38 { LlvmExprEmit.emit_call_expr(src, tokens, ast, extra, node, mut out, mut cur) }
            case 41 { LlvmExprEmit.emit_expr(src, tokens, ast, extra, AstArena.node_a(ast, node), mut out, mut cur) }
            default { LlvmExprEmit.emit_const(mut out, mut cur, 0) }
        }
    }
}
