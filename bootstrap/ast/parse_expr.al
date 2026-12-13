/// Pure-`al` recursive-descent type & Pratt expression AST builder (SH1).
///
/// Parses the full expression & type grammar used across `bootstrap/`:
/// - Types: primitives, `Span<T>`, generic `Named<T>`
/// - Primary: int/bool/str/char literals, identifiers, `(expr)`, `Type { field: val }`
/// - Postfix: calls with labeled/mut args, indexing `a[i]`, member `a.b`, casts `x as T`
/// - Unary: `-`, `!`, `~`; Binary: full precedence + adjacent `<<`/`>>`; Ternary `c ? t : e`
mod bootstrap.ast.parse_expr

use bootstrap.parser.cursor
use bootstrap.ast.arena

/// Expression & type parser populating the flat SoA `AstArena`.
pub struct AstExprParser {
    /// Synthetic binary operator codes for two-token `<<` (90) and `>>` (91).
    pub fun op_shl() -> u32 { 90 }
    pub fun op_shr() -> u32 { 91 }

    /// Parses a type reference (`u64`, `Span<u8>`, `Foo<T>`).
    /// `aux = 1` when generic arg `a` is present; `tok` = type name token index.
    pub fun parse_type(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        // Optional qualifiers (`secret`, `untrusted`, `linear`)
        let cur0: u64 = AstArena.cur(tokens, st)
        if AstArena.tok_is_word(src, cur0, 0x746572636573, len: 6) {
            let _q: u32 = AstArena.bump(tokens, mut st)
        }
        let name_tok: u32 = AstArena.bump(tokens, mut st)
        var arg_node: u32 = 0
        var has_arg: u32 = 0
        if tok_kind(AstArena.cur(tokens, st)) == 45 {
            let _lt: u32 = AstArena.bump(tokens, mut st)
            arg_node = AstExprParser.parse_type(src, tokens, mut ast, mut st)
            has_arg = 1
            if tok_kind(AstArena.cur(tokens, st)) == 46 {
                let _gt: u32 = AstArena.bump(tokens, mut st)
            }
        }
        AstArena.alloc(mut ast, mut st, kind: AstKind.type_ref(), aux: has_arg, tok: name_tok, a: arg_node, b: 0)
    }

    /// Returns binary operator code (`0` if not binary), plus token width (`1` or `2` for `<<`/`>>`) in `st[6]`.
    private fun peek_binop(_ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        let t0: u64 = AstArena.cur(tokens, st)
        let k0: u8 = tok_kind(t0)
        st[6] = 1
        if k0 == 45 {
            let t1: u64 = AstArena.peek(tokens, st, 1)
            if tok_kind(t1) == 45 && tok_adjacent(t1) {
                st[6] = 2
                return AstExprParser.op_shl()
            }
            return 45
        }
        if k0 == 46 {
            let t1: u64 = AstArena.peek(tokens, st, 1)
            if tok_kind(t1) == 46 && tok_adjacent(t1) {
                st[6] = 2
                return AstExprParser.op_shr()
            }
            return 46
        }
        switch k0 {
            case 68, 66, 67, 69, 65, 48, 49, 50, 51, 52, 53, 57, 58, 54, 55, 56, 59 { k0 as u32 }
            default { 0 }
        }
    }

    /// Returns Pratt binding power (`1..11`) for a binary operator code, or `0`.
    private fun bin_prec(_ op: u32) -> u32 {
        switch op {
            case 68 { 1 }                         // ||
            case 66 { 2 }                         // &&
            case 67 { 3 }                         // |
            case 69 { 4 }                         // ^
            case 65 { 5 }                         // &
            case 48, 49 { 6 }                     // == !=
            case 45, 50, 46, 51 { 7 }             // < <= > >=
            case 90, 91 { 8 }                     // << >>
            case 52, 53, 57, 58 { 9 }             // + - +% -%
            case 54, 55, 56, 59 { 10 }            // * / % *%
            default { 0 }
        }
    }

    private fun parse_call_args(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        var args: Span<u32> = StackBuf.alloc_u32(32)
        var n: usize = 0
        for tok_kind(AstArena.cur(tokens, st)) != 36 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 64 {
            var is_mut: u32 = 0
            var lbl_tok: u32 = 0
            if tok_kind(AstArena.cur(tokens, st)) == 13 {
                let _m: u32 = AstArena.bump(tokens, mut st)
                is_mut = 1
            } else if tok_kind(AstArena.cur(tokens, st)) == 25 && tok_kind(AstArena.peek(tokens, st, 1)) == 41 {
                lbl_tok = AstArena.bump(tokens, mut st) +% 1
                let _c: u32 = AstArena.bump(tokens, mut st)
                if tok_kind(AstArena.cur(tokens, st)) == 13 {
                    let _m2: u32 = AstArena.bump(tokens, mut st)
                    is_mut = 1
                }
            }
            let val: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            let arg_node: u32 = AstArena.alloc(
                mut ast, mut st, kind: AstKind.call_arg(), aux: is_mut, tok: lbl_tok, a: val, b: 0
            )
            if n < args.count { args[n] = arg_node; n = n +% 1 }
            if tok_kind(AstArena.cur(tokens, st)) == 39 {
                let _cm: u32 = AstArena.bump(tokens, mut st)
            } else { break }
        }
        if tok_kind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, mut st) }
        st[7] = n as u32
        AstArena.commit_list(mut extra, mut st, args, count: n)
    }

    private fun parse_array_lit(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>
    ) -> u32 {
        let lb: u32 = AstArena.bump(tokens, mut st)
        var elems: Span<u32> = StackBuf.alloc_u32(64)
        var n: usize = 0
        for tok_kind(AstArena.cur(tokens, st)) != 38 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let e: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            if n < elems.count { elems[n] = e; n = n +% 1 }
            if tok_kind(AstArena.cur(tokens, st)) == 39 { let _c: u32 = AstArena.bump(tokens, mut st) } else { break }
        }
        if tok_kind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commit_list(mut extra, mut st, elems, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.struct_lit(), aux: n as u32, tok: lb, a: off, b: n as u32)
    }

    private fun parse_primary(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>
    ) -> u32 {
        let k: u8 = tok_kind(AstArena.cur(tokens, st))
        switch k {
            case 26 { return AstArena.alloc(mut ast, mut st, kind: AstKind.int_lit(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 23, 24 { return AstArena.alloc(mut ast, mut st, kind: AstKind.bool_lit(), aux: k == 23 ? 1 : 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 29, 30 { return AstArena.alloc(mut ast, mut st, kind: AstKind.str_lit(), aux: k == 30 ? 1 : 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 28 { return AstArena.alloc(mut ast, mut st, kind: AstKind.char_lit(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 25 { return AstArena.alloc(mut ast, mut st, kind: AstKind.ident(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0) }
            case 37 { return AstExprParser.parse_array_lit(src, tokens, mut ast, mut extra, mut st) }
            case 35 {
                let _lp: u32 = AstArena.bump(tokens, mut st)
                let inner: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
                if tok_kind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, mut st) }
                return inner
            }
            default { AstArena.fail(mut st); let _skip: u32 = AstArena.bump(tokens, mut st); return 0 }
        }
        0
    }

    private fun parse_index_or_slice(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, base: u32
    ) -> u32 {
        let lb_tok: u32 = AstArena.bump(tokens, mut st)
        let nk: u8 = tok_kind(AstArena.cur(tokens, st))
        if nk == 76 || nk == 77 {
            let inc: u32 = nk == 77 ? 1 : 0; let _d: u32 = AstArena.bump(tokens, mut st)
            let hi: u32 = tok_kind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            if tok_kind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
            let off: u32 = st[2]; AstArena.push_extra(mut extra, mut st, 0); AstArena.push_extra(mut extra, mut st, hi)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.slice_expr(), aux: inc, tok: lb_tok, a: base, b: off)
        }
        let first: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
        let dk: u8 = tok_kind(AstArena.cur(tokens, st))
        if dk == 76 || dk == 77 {
            let inc: u32 = dk == 77 ? 1 : 0; let _d: u32 = AstArena.bump(tokens, mut st)
            let hi: u32 = tok_kind(AstArena.cur(tokens, st)) == 38 ? 0 : AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            if tok_kind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
            let off: u32 = st[2]; AstArena.push_extra(mut extra, mut st, first); AstArena.push_extra(mut extra, mut st, hi)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.slice_expr(), aux: inc, tok: lb_tok, a: base, b: off)
        }
        if tok_kind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        AstArena.alloc(mut ast, mut st, kind: AstKind.index(), aux: 0, tok: lb_tok, a: base, b: first)
    }

    private fun parse_postfix(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        var expr: u32 = AstExprParser.parse_primary(src, tokens, mut ast, mut extra, mut st)
        for true limit 64 {
            let k: u8 = tok_kind(AstArena.cur(tokens, st))
            if k == 42 {
                let _dot: u32 = AstArena.bump(tokens, mut st)
                let member_tok: u32 = AstArena.bump(tokens, mut st)
                expr = AstArena.alloc(mut ast, mut st, kind: AstKind.member(), aux: 0, tok: member_tok, a: expr, b: 0)
            } else if k == 45 && AstArena.node_kind(ast, expr) == AstKind.ident() && (AstArena.node_tok(ast, expr) as usize) < tokens.count && AstArena.tok_is_word(src, tokens[AstArena.node_tok(ast, expr) as usize], 0x6E617053, len: 4) {
                let _lt: u32 = AstArena.bump(tokens, mut st)
                let etok: u32 = AstArena.bump(tokens, mut st)
                if tok_kind(AstArena.cur(tokens, st)) == 46 { let _gt: u32 = AstArena.bump(tokens, mut st) }
                if tok_kind(AstArena.cur(tokens, st)) == 35 {
                    let _lp2: u32 = AstArena.bump(tokens, mut st)
                    let arg_s2: u32 = AstExprParser.parse_call_args(src, tokens, mut ast, mut extra, mut st)
                    expr = AstArena.alloc(mut ast, mut st, kind: AstKind.call(), aux: st[7], tok: etok, a: expr, b: arg_s2)
                }
            } else if k == 35 {
                let lp_tok: u32 = AstArena.bump(tokens, mut st)
                let arg_start: u32 = AstExprParser.parse_call_args(src, tokens, mut ast, mut extra, mut st)
                let argc: u32 = st[7]
                expr = AstArena.alloc(mut ast, mut st, kind: AstKind.call(), aux: argc, tok: lp_tok, a: expr, b: arg_start)
            } else if k == 37 {
                expr = AstExprParser.parse_index_or_slice(src, tokens, mut ast, mut extra, mut st, base: expr)
            } else if k == 21 {
                let as_tok: u32 = AstArena.bump(tokens, mut st)
                let ty: u32 = AstExprParser.parse_type(src, tokens, mut ast, mut st)
                expr = AstArena.alloc(mut ast, mut st, kind: AstKind.cast_expr(), aux: 0, tok: as_tok, a: expr, b: ty)
            } else {
                break
            }
        }
        expr
    }

    private fun parse_unary(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let cur_t: u64 = AstArena.cur(tokens, st)
        if AstArena.tok_is_word(src, cur_t, 0x797274, len: 3) {
            let tt: u32 = AstArena.bump(tokens, mut st)
            let sub: u32 = AstExprParser.parse_unary(src, tokens, mut ast, mut extra, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.try_expr(), aux: 0, tok: tt, a: sub, b: 0)
        }
        let k: u8 = tok_kind(cur_t)
        if k == 53 || k == 71 || k == 70 {
            let op_tok: u32 = AstArena.bump(tokens, mut st)
            let sub: u32 = AstExprParser.parse_unary(src, tokens, mut ast, mut extra, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.unary(), aux: k as u32, tok: op_tok, a: sub, b: 0)
        }
        AstExprParser.parse_postfix(src, tokens, mut ast, mut extra, mut st)
    }

    private fun parse_bin_rhs(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>,
        min_prec: u32
    ) -> u32 {
        var lhs: u32 = AstExprParser.parse_unary(src, tokens, mut ast, mut extra, mut st)
        for true limit 128 {
            let op: u32 = AstExprParser.peek_binop(tokens, mut st)
            let prec: u32 = AstExprParser.bin_prec(op)
            if prec == 0 || prec < min_prec { break }
            let width: u32 = st[6]
            let op_tok: u32 = AstArena.bump(tokens, mut st)
            if width == 2 { let _t2: u32 = AstArena.bump(tokens, mut st) }
            let rhs: u32 = AstExprParser.parse_bin_rhs(src, tokens, mut ast, mut extra, mut st, min_prec: prec +% 1)
            lhs = AstArena.alloc(mut ast, mut st, kind: AstKind.binary(), aux: op, tok: op_tok, a: lhs, b: rhs)
        }
        lhs
    }

    /// Parses a full expression (binary precedence climbing + right-associative ternary `c ? t : e`).
    pub fun parse_expr(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let cond: u32 = AstExprParser.parse_bin_rhs(src, tokens, mut ast, mut extra, mut st, min_prec: 1)
        if tok_kind(AstArena.cur(tokens, st)) == 44 {
            let q_tok: u32 = AstArena.bump(tokens, mut st)
            let then_e: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            if tok_kind(AstArena.cur(tokens, st)) == 41 { let _cl: u32 = AstArena.bump(tokens, mut st) }
            let else_e: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            let pair_off: u32 = st[2]
            AstArena.push_extra(mut extra, mut st, then_e)
            AstArena.push_extra(mut extra, mut st, else_e)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.ternary(), aux: 0, tok: q_tok, a: cond, b: pair_off)
        }
        cond
    }
}
