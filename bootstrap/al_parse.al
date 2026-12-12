mod al.bootstrap.parser

/// Stage-2 self-hosted LL(1) + Pratt parser for `al`, written in `al` itself!
///
/// Consumes raw UTF-8 `src` + packed 64-bit `tokens` produced by `bootstrap/al_lex.al`
/// and writes a flat Structure-of-Arrays (SoA) AST into `mut nodes: Span<u64>` with
/// zero heap allocations, zero GC, and zero ARC.
///
/// `meta` slots (8 x u64):
///   meta[0] = safety policy (0=draft, 1=safe, 2=proven, 3=sealed)
///   meta[1] = is_seam (0 or 1)
///   meta[2] = top-level declaration count
///   meta[3] = error marker (0 = ok, else failed_token_index + 1)
///   meta[4] = token cursor
///   meta[5] = emitted AST node count
///   meta[6] = disallow_trailing_block flag (0 or 1)
///   meta[7] = parsed function count

pub fun tok_kind(_ tok: u64) -> u8
spec { effects total } {
    ((tok >> 56) & 0xFF) as u8
}

pub fun tok_flags(_ tok: u64) -> u8
spec { effects total } {
    ((tok >> 52) & 0x0F) as u8
}

pub fun tok_len(_ tok: u64) -> usize
spec { effects total } {
    ((tok >> 32) & 0xFFFFF) as usize
}

pub fun tok_off(_ tok: u64) -> usize
spec { effects total } {
    (tok & 0xFFFFFFFF) as usize
}

pub fun tok_newline(_ tok: u64) -> bool
spec { effects total } {
    (tok_flags(tok) & 1) != 0
}

pub fun tok_adjacent(_ tok: u64) -> bool
spec { effects total } {
    (tok_flags(tok) & 2) != 0
}

pub fun cur_tok(_ tokens: Span<u64>, _ meta: Span<u64>) -> u64
spec { effects total } {
    let idx: usize = meta[4] as usize
    if idx < tokens.len { tokens[idx] } else { 0 }
}

pub fun peek_tok(_ tokens: Span<u64>, _ meta: Span<u64>, offset: usize) -> u64
spec { effects total } {
    let idx: usize = (meta[4] as usize) + offset
    if idx < tokens.len { tokens[idx] } else { 0 }
}

pub fun advance_tok(_ tokens: Span<u64>, mut meta: Span<u64>) -> u64
spec { effects total } {
    let idx: usize = meta[4] as usize
    let tok: u64 = if idx < tokens.len { tokens[idx] } else { 0 }
    if idx + 1 < tokens.len {
        meta[4] = (idx + 1) as u64
    }
    tok
}

pub fun fail_here(mut meta: Span<u64>)
spec { effects total } {
    if meta[3] == 0 {
        meta[3] = meta[4] + 1
    }
}

pub fun expect_kind(_ tokens: Span<u64>, mut meta: Span<u64>, expected: u8) -> bool
spec { effects total } {
    if tok_kind(cur_tok(tokens, meta)) == expected {
        let _ignored: u64 = advance_tok(tokens, mut meta)
        return true
    }
    fail_here(mut meta)
    false
}

pub fun skip_semis(_ tokens: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    for tok_kind(cur_tok(tokens, meta)) == 40 limit tokens.len {
        let _ignored: u64 = advance_tok(tokens, mut meta)
    }
}

pub fun pack_node(_ kind: u8, aux: u8, tok_idx: usize, payload: usize) -> u64
spec { effects total } {
    let k: u64 = (kind as u64) << 56
    let a: u64 = (aux as u64) << 48
    let t: u64 = ((tok_idx as u64) & 0xFFFFFF) << 24
    let p: u64 = (payload as u64) & 0xFFFFFF
    k | a | t | p
}

pub fun emit_node(mut nodes: Span<u64>, mut meta: Span<u64>, kind: u8, aux: u8, tok_idx: usize, payload: usize)
spec { effects total } {
    let n: usize = meta[5] as usize
    if n < nodes.len {
        nodes[n] = pack_node(kind, aux: aux, tok_idx: tok_idx, payload: payload)
        meta[5] = (n + 1) as u64
    }
}

/// SWAR `u64` equality for contextual identifiers <= 8 bytes.
pub fun is_word(_ src: Span<u8>, _ tok: u64, expected: u64, expected_len: usize) -> bool
spec { effects total } {
    if tok_kind(tok) != 25 { return false }
    let len: usize = tok_len(tok)
    if len != expected_len { return false }
    let off: usize = tok_off(tok)
    if off + len > src.len { return false }
    var packed: u64 = 0
    for k in 0..len {
        packed = packed | ((src[off + k] as u64) << ((k as u64) * 8))
    }
    packed == expected
}

/// Exact 9-byte matcher for contextual word `invariant`.
pub fun is_word_invariant(_ src: Span<u8>, _ tok: u64) -> bool
spec { effects total } {
    if tok_kind(tok) != 25 || tok_len(tok) != 9 { return false }
    let off: usize = tok_off(tok)
    if off + 9 > src.len { return false }
    var p8: u64 = 0
    for k in 0..8 {
        p8 = p8 | ((src[off + k] as u64) << ((k as u64) * 8))
    }
    p8 == 0x6e61697261766e69 && src[off + 8] == 0x74
}

pub fun parse_type(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let t: u64 = cur_tok(tokens, meta)
    if is_word(src, t, expected: 0x746572636573, expected_len: 6) { // secret
        let _ignored: u64 = advance_tok(tokens, mut meta)
        parse_type(src, tokens, mut meta)
        return
    }
    if is_word(src, t, expected: 0x7261656e696c, expected_len: 6) { // linear
        let _ignored: u64 = advance_tok(tokens, mut meta)
        parse_type(src, tokens, mut meta)
        return
    }
    if tok_kind(t) == 43 && tok_kind(peek_tok(tokens, meta, offset: 1)) == 4 { // #fun(...) -> T
        let _a: u64 = advance_tok(tokens, mut meta)
        let _b: u64 = advance_tok(tokens, mut meta)
        let _lp: bool = expect_kind(tokens, mut meta, expected: 35)
        for tok_kind(cur_tok(tokens, meta)) != 36 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
            parse_type(src, tokens, mut meta)
            if tok_kind(cur_tok(tokens, meta)) == 39 {
                let _c: u64 = advance_tok(tokens, mut meta)
            } else {
                break
            }
        }
        let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
        let _ar: bool = expect_kind(tokens, mut meta, expected: 72)
        parse_type(src, tokens, mut meta)
        return
    }
    if tok_kind(t) == 26 { // int constant generic arg
        let _n: u64 = advance_tok(tokens, mut meta)
        return
    }
    let _id: bool = expect_kind(tokens, mut meta, expected: 25)
    for tok_kind(cur_tok(tokens, meta)) == 42 && meta[3] == 0 limit tokens.len {
        let _dot: u64 = advance_tok(tokens, mut meta)
        let _seg: bool = expect_kind(tokens, mut meta, expected: 25)
    }
    if tok_kind(cur_tok(tokens, meta)) == 45 { // `<...>`
        let _lt: u64 = advance_tok(tokens, mut meta)
        for tok_kind(cur_tok(tokens, meta)) != 46 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
            parse_type(src, tokens, mut meta)
            if tok_kind(cur_tok(tokens, meta)) == 39 {
                let _c: u64 = advance_tok(tokens, mut meta)
            } else {
                break
            }
        }
        let _gt: bool = expect_kind(tokens, mut meta, expected: 46)
    }
    for tok_kind(cur_tok(tokens, meta)) == 44 limit tokens.len { // optional `?`
        let _q: u64 = advance_tok(tokens, mut meta)
    }
}

pub fun parse_generic_params(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    if tok_kind(cur_tok(tokens, meta)) != 45 { return }
    let _lt: u64 = advance_tok(tokens, mut meta)
    for tok_kind(cur_tok(tokens, meta)) != 46 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
        if tok_kind(cur_tok(tokens, meta)) == 43 { let _h: u64 = advance_tok(tokens, mut meta) }
        let _id: bool = expect_kind(tokens, mut meta, expected: 25)
        if tok_kind(cur_tok(tokens, meta)) == 41 {
            let _col: u64 = advance_tok(tokens, mut meta)
            parse_type(src, tokens, mut meta)
        }
        if tok_kind(cur_tok(tokens, meta)) == 39 {
            let _c: u64 = advance_tok(tokens, mut meta)
        } else {
            break
        }
    }
    let _gt: bool = expect_kind(tokens, mut meta, expected: 46)
}

pub fun is_assign_op(_ kind: u8) -> bool
spec { effects total } {
    kind == 47 || (kind >= 79 && kind <= 84)
}

pub fun is_cont_tok(_ kind: u8) -> bool
spec { effects total } {
    kind == 42 || kind == 68 || kind == 66 || kind == 78 || kind == 74 || kind == 75
}

pub fun bin_prec(_ tokens: Span<u64>, _ meta: Span<u64>) -> u8
spec { effects total } {
    let t0: u64 = cur_tok(tokens, meta)
    let t1: u64 = peek_tok(tokens, meta, offset: 1)
    let k0: u8 = tok_kind(t0)
    let k1: u8 = tok_kind(t1)
    if k0 == 45 && k1 == 45 && tok_adjacent(t1) { return 8 } // <<
    if k0 == 46 && k1 == 46 && tok_adjacent(t1) { return 8 } // >>
    switch k0 {
        case 75 { 1 }
        case 74 { 2 }
        case 68 { 3 }
        case 66 { 4 }
        case 78 { 5 }
        case 48, 49, 45, 50, 46, 51 { 6 }
        case 67, 69, 65 { 7 }
        case 52, 53, 57, 58, 60, 61 { 9 }
        case 54, 55, 56, 59, 62 { 10 }
        default { 0 }
    }
}

pub fun bin_tok_count(_ tokens: Span<u64>, _ meta: Span<u64>) -> usize
spec { effects total } {
    let t0: u64 = cur_tok(tokens, meta)
    let t1: u64 = peek_tok(tokens, meta, offset: 1)
    let k0: u8 = tok_kind(t0)
    let k1: u8 = tok_kind(t1)
    if (k0 == 45 && k1 == 45 && tok_adjacent(t1)) || (k0 == 46 && k1 == 46 && tok_adjacent(t1)) { 2 }
    else { 1 }
}

pub fun parse_arg_list(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let _lp: bool = expect_kind(tokens, mut meta, expected: 35)
    for tok_kind(cur_tok(tokens, meta)) != 36 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
        if tok_kind(cur_tok(tokens, meta)) == 25 && tok_kind(peek_tok(tokens, meta, offset: 1)) == 41 {
            let _lbl: u64 = advance_tok(tokens, mut meta)
            let _col: u64 = advance_tok(tokens, mut meta)
        }
        if tok_kind(cur_tok(tokens, meta)) == 13 || is_word(src, cur_tok(tokens, meta), expected: 0x65766f6d, expected_len: 4) {
            let _m: u64 = advance_tok(tokens, mut meta)
        }
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        if tok_kind(cur_tok(tokens, meta)) == 39 {
            let _c: u64 = advance_tok(tokens, mut meta)
        } else {
            break
        }
    }
    let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
}

pub fun parse_pattern(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let k: u8 = tok_kind(cur_tok(tokens, meta))
    if k == 42 { // `.caseName(...)`
        let _d: u64 = advance_tok(tokens, mut meta)
        let _id: bool = expect_kind(tokens, mut meta, expected: 25)
        if tok_kind(cur_tok(tokens, meta)) == 35 {
            let _lp: u64 = advance_tok(tokens, mut meta)
            for tok_kind(cur_tok(tokens, meta)) != 36 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
                if tok_kind(cur_tok(tokens, meta)) == 11 || is_word(src, cur_tok(tokens, meta), expected: 0x65766f6d, expected_len: 4) {
                    let _m: u64 = advance_tok(tokens, mut meta)
                }
                let _b: bool = expect_kind(tokens, mut meta, expected: 25)
                if tok_kind(cur_tok(tokens, meta)) == 39 {
                    let _c: u64 = advance_tok(tokens, mut meta)
                } else {
                    break
                }
            }
            let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
        }
        return
    }
    if k == 26 || k == 28 {
        let _lit: u64 = advance_tok(tokens, mut meta)
        return
    }
    if is_word(src, cur_tok(tokens, meta), expected: 0x5f, expected_len: 1) {
        let _w: u64 = advance_tok(tokens, mut meta)
        return
    }
    fail_here(mut meta)
}

pub fun parse_if_expr(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let _kw: bool = expect_kind(tokens, mut meta, expected: 14)
    let saved: u64 = meta[6]
    meta[6] = 1
    parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    meta[6] = saved
    parse_block(src, tokens, mut nodes, mut meta)
    if tok_kind(cur_tok(tokens, meta)) == 15 { // else
        let _el: u64 = advance_tok(tokens, mut meta)
        if tok_kind(cur_tok(tokens, meta)) == 14 {
            parse_if_expr(src, tokens, mut nodes, mut meta)
        } else {
            parse_block(src, tokens, mut nodes, mut meta)
        }
    }
}

pub fun parse_switch_expr(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let _kw: bool = expect_kind(tokens, mut meta, expected: 9)
    let saved: u64 = meta[6]
    meta[6] = 1
    parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    meta[6] = saved
    let _lb: bool = expect_kind(tokens, mut meta, expected: 33)
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
        if tok_kind(cur_tok(tokens, meta)) == 10 { // default
            let _d: u64 = advance_tok(tokens, mut meta)
            parse_block(src, tokens, mut nodes, mut meta)
        } else {
            let _c: bool = expect_kind(tokens, mut meta, expected: 8)
            for meta[3] == 0 limit tokens.len {
                parse_pattern(src, tokens, mut meta)
                if tok_kind(cur_tok(tokens, meta)) == 39 {
                    let _cm: u64 = advance_tok(tokens, mut meta)
                } else {
                    break
                }
            }
            if tok_kind(cur_tok(tokens, meta)) == 14 { // guard `if expr`
                let _g: u64 = advance_tok(tokens, mut meta)
                meta[6] = 1
                parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
                meta[6] = saved
            }
            parse_block(src, tokens, mut nodes, mut meta)
        }
        skip_semis(tokens, mut meta)
    }
    let _rb: bool = expect_kind(tokens, mut meta, expected: 34)
}

pub fun parse_primary(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let t: u64 = cur_tok(tokens, meta)
    let k: u8 = tok_kind(t)
    if k == 26 || k == 27 || k == 23 || k == 24 || k == 28 || k == 29 || k == 30 || k == 31 || k == 25 {
        let _v: u64 = advance_tok(tokens, mut meta)
        return
    }
    if k == 42 { // `.()` or `.member(...)`
        let _d: u64 = advance_tok(tokens, mut meta)
        if tok_kind(cur_tok(tokens, meta)) == 35 {
            parse_arg_list(src, tokens, mut nodes, mut meta)
            return
        }
        let _m: bool = expect_kind(tokens, mut meta, expected: 25)
        if tok_kind(cur_tok(tokens, meta)) == 35 && !tok_newline(cur_tok(tokens, meta)) {
            parse_arg_list(src, tokens, mut nodes, mut meta)
        }
        return
    }
    if k == 35 { // `(` expr `)`
        let _lp: u64 = advance_tok(tokens, mut meta)
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
        return
    }
    if k == 14 {
        parse_if_expr(src, tokens, mut nodes, mut meta)
        return
    }
    if k == 9 {
        parse_switch_expr(src, tokens, mut nodes, mut meta)
        return
    }
    if k == 33 {
        if meta[6] != 0 {
            fail_here(mut meta)
            return
        }
        parse_block(src, tokens, mut nodes, mut meta)
        return
    }
    fail_here(mut meta)
}

pub fun parse_postfix(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    parse_primary(src, tokens, mut nodes, mut meta)
    for meta[3] == 0 limit tokens.len {
        let t: u64 = cur_tok(tokens, meta)
        let k: u8 = tok_kind(t)
        if k == 42 { // `.member`
            let _d: u64 = advance_tok(tokens, mut meta)
            let _id: bool = expect_kind(tokens, mut meta, expected: 25)
            continue
        }
        if k == 37 && !tok_newline(t) { // `[idx]`
            let _lb: u64 = advance_tok(tokens, mut meta)
            parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
            let _rb: bool = expect_kind(tokens, mut meta, expected: 38)
            continue
        }
        if k == 45 && tok_adjacent(t) { // `foo<T>(args)`
            let _lt: u64 = advance_tok(tokens, mut meta)
            for tok_kind(cur_tok(tokens, meta)) != 46 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
                parse_type(src, tokens, mut meta)
                if tok_kind(cur_tok(tokens, meta)) == 39 {
                    let _c: u64 = advance_tok(tokens, mut meta)
                } else {
                    break
                }
            }
            let _gt: bool = expect_kind(tokens, mut meta, expected: 46)
            parse_arg_list(src, tokens, mut nodes, mut meta)
            continue
        }
        if k == 35 && !tok_newline(t) { // `(args)`
            parse_arg_list(src, tokens, mut nodes, mut meta)
            continue
        }
        if k == 44 && tok_adjacent(t) { // `?`
            let _q: u64 = advance_tok(tokens, mut meta)
            continue
        }
        break
    }
}

pub fun parse_unary(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let t: u64 = cur_tok(tokens, meta)
    let k: u8 = tok_kind(t)
    if k == 53 || k == 71 || k == 70 || k == 13 || is_word(src, t, expected: 0x65766f6d, expected_len: 4) {
        let _u: u64 = advance_tok(tokens, mut meta)
        parse_unary(src, tokens, mut nodes, mut meta)
        return
    }
    parse_postfix(src, tokens, mut nodes, mut meta)
}

pub fun parse_expr(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, min_prec: u8)
spec { effects total } {
    parse_unary(src, tokens, mut nodes, mut meta)
    for meta[3] == 0 limit tokens.len {
        let t: u64 = cur_tok(tokens, meta)
        let k: u8 = tok_kind(t)
        if tok_newline(t) && !is_cont_tok(k) { break }
        if k == 21 { // `as Type`
            if 11 < min_prec { break }
            let _a: u64 = advance_tok(tokens, mut meta)
            parse_type(src, tokens, mut meta)
            continue
        }
        let prec: u8 = bin_prec(tokens, meta)
        if prec == 0 || prec < min_prec { break }
        let cnt: usize = bin_tok_count(tokens, meta)
        for _step in 0..cnt {
            let _op: u64 = advance_tok(tokens, mut meta)
        }
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: prec + 1)
    }
}

pub fun parse_loop_clauses(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    for meta[3] == 0 limit tokens.len {
        let t: u64 = cur_tok(tokens, meta)
        if is_word_invariant(src, t) || is_word(src, t, expected: 0x74696d696c, expected_len: 5) {
            let _kw: u64 = advance_tok(tokens, mut meta)
            parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        } else {
            break
        }
    }
}

pub fun parse_stmt(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let t: u64 = cur_tok(tokens, meta)
    let k: u8 = tok_kind(t)

    if k == 11 || k == 12 { // let / var
        let _kw: u64 = advance_tok(tokens, mut meta)
        let _nm: bool = expect_kind(tokens, mut meta, expected: 25)
        if tok_kind(cur_tok(tokens, meta)) == 41 {
            let _col: u64 = advance_tok(tokens, mut meta)
            parse_type(src, tokens, mut meta)
        }
        let _eq: bool = expect_kind(tokens, mut meta, expected: 47)
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        return
    }
    if k == 17 { // return
        let _r: u64 = advance_tok(tokens, mut meta)
        let nt: u64 = cur_tok(tokens, meta)
        let nk: u8 = tok_kind(nt)
        if nk == 34 || nk == 40 || tok_newline(nt) || nk == 0 { return }
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        return
    }
    if k == 18 { // defer
        let _d: u64 = advance_tok(tokens, mut meta)
        if is_word(src, cur_tok(tokens, meta), expected: 0x7272655f6e6f, expected_len: 6) {
            let _oe: u64 = advance_tok(tokens, mut meta)
        }
        parse_block(src, tokens, mut nodes, mut meta)
        return
    }
    if k == 16 { // for
        let _f: u64 = advance_tok(tokens, mut meta)
        let saved: u64 = meta[6]
        meta[6] = 1
        if tok_kind(cur_tok(tokens, meta)) == 25 && tok_kind(peek_tok(tokens, meta, offset: 1)) == 20 {
            let _b: u64 = advance_tok(tokens, mut meta)
            let _in: u64 = advance_tok(tokens, mut meta)
            parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
            let rk: u8 = tok_kind(cur_tok(tokens, meta))
            if rk == 76 || rk == 77 {
                let _dd: u64 = advance_tok(tokens, mut meta)
            } else {
                meta[6] = saved
                fail_here(mut meta)
                return
            }
            parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
            parse_loop_clauses(src, tokens, mut nodes, mut meta)
            meta[6] = saved
            parse_block(src, tokens, mut nodes, mut meta)
            return
        }
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        parse_loop_clauses(src, tokens, mut nodes, mut meta)
        meta[6] = saved
        parse_block(src, tokens, mut nodes, mut meta)
        return
    }
    if is_word(src, t, expected: 0x6b61657262, expected_len: 5) || is_word(src, t, expected: 0x65756e69746e6f63, expected_len: 8) {
        let _bc: u64 = advance_tok(tokens, mut meta)
        return
    }
    if k == 25 && is_assign_op(tok_kind(peek_tok(tokens, meta, offset: 1))) {
        let _lhs: u64 = advance_tok(tokens, mut meta)
        let _op: u64 = advance_tok(tokens, mut meta)
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        return
    }
    parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    if tok_kind(cur_tok(tokens, meta)) == 47 { // indexed assignment `out[i] = val`
        let _eq: u64 = advance_tok(tokens, mut meta)
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    }
}

pub fun parse_block(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let _lb: bool = expect_kind(tokens, mut meta, expected: 33)
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
        parse_stmt(src, tokens, mut nodes, mut meta)
        skip_semis(tokens, mut meta)
    }
    let _rb: bool = expect_kind(tokens, mut meta, expected: 34)
}

pub fun parse_spec_block(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    let spec_idx: usize = meta[4] as usize
    let _s: u64 = advance_tok(tokens, mut meta)
    let _lb: bool = expect_kind(tokens, mut meta, expected: 33)
    var clauses: usize = 0
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
        let t: u64 = cur_tok(tokens, meta)
        if is_word(src, t, expected: 0x73746365666665, expected_len: 7) { // effects
            let _e: u64 = advance_tok(tokens, mut meta)
            for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
                let eff: u64 = cur_tok(tokens, meta)
                let _ename: bool = expect_kind(tokens, mut meta, expected: 25)
                if is_word(src, eff, expected: 0x73776f726874, expected_len: 6) { // throws(E)
                    let _lp: bool = expect_kind(tokens, mut meta, expected: 35)
                    let _er: bool = expect_kind(tokens, mut meta, expected: 25)
                    let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
                } else if is_word(src, eff, expected: 0x6f69, expected_len: 2) { // io<Cap>
                    let _lt: bool = expect_kind(tokens, mut meta, expected: 45)
                    let _cp: bool = expect_kind(tokens, mut meta, expected: 25)
                    let _gt: bool = expect_kind(tokens, mut meta, expected: 46)
                }
                if tok_kind(cur_tok(tokens, meta)) == 39 {
                    let _cm: u64 = advance_tok(tokens, mut meta)
                } else {
                    break
                }
            }
            clauses += 1
        } else if is_word(src, t, expected: 0x7365726975716572, expected_len: 8)
            || is_word(src, t, expected: 0x73657275736e65, expected_len: 7)
            || is_word_invariant(src, t)
            || is_word(src, t, expected: 0x74696d696c, expected_len: 5)
            || is_word(src, t, expected: 0x7365766f7270, expected_len: 6)
        {
            let _cl: u64 = advance_tok(tokens, mut meta)
            parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
            clauses += 1
        } else {
            fail_here(mut meta)
            return
        }
        skip_semis(tokens, mut meta)
    }
    let _rb: bool = expect_kind(tokens, mut meta, expected: 34)
    emit_node(mut nodes, mut meta, kind: 5, aux: clauses as u8, tok_idx: spec_idx, payload: 0)
}

pub fun parse_fun_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, is_pub: u8)
spec { effects total } {
    let _f: bool = expect_kind(tokens, mut meta, expected: 4)
    let name_idx: usize = meta[4] as usize
    let _nm: bool = expect_kind(tokens, mut meta, expected: 25)
    parse_generic_params(src, tokens, mut meta)
    let _lp: bool = expect_kind(tokens, mut meta, expected: 35)
    var param_count: usize = 0
    for tok_kind(cur_tok(tokens, meta)) != 36 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
        let pm: u64 = cur_tok(tokens, meta)
        if tok_kind(pm) == 13 || is_word(src, pm, expected: 0x65766f6d, expected_len: 4) || is_word(src, pm, expected: 0x74756f, expected_len: 3) {
            let _m: u64 = advance_tok(tokens, mut meta)
        }
        if is_word(src, cur_tok(tokens, meta), expected: 0x666c6573, expected_len: 4) { // self
            let _sf: u64 = advance_tok(tokens, mut meta)
        } else {
            let _p1: bool = expect_kind(tokens, mut meta, expected: 25)
            if tok_kind(cur_tok(tokens, meta)) == 25 {
                let _p2: u64 = advance_tok(tokens, mut meta)
            }
            let _col: bool = expect_kind(tokens, mut meta, expected: 41)
            let pm2: u64 = cur_tok(tokens, meta)
            if tok_kind(pm2) == 13 || is_word(src, pm2, expected: 0x65766f6d, expected_len: 4) || is_word(src, pm2, expected: 0x74756f, expected_len: 3) {
                let _m2: u64 = advance_tok(tokens, mut meta)
            }
            parse_type(src, tokens, mut meta)
            if tok_kind(cur_tok(tokens, meta)) == 47 {
                let _eq: u64 = advance_tok(tokens, mut meta)
                parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
            }
        }
        param_count += 1
        if tok_kind(cur_tok(tokens, meta)) == 39 {
            let _cm: u64 = advance_tok(tokens, mut meta)
        } else {
            break
        }
    }
    let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
    if tok_kind(cur_tok(tokens, meta)) == 72 { // `-> Type`
        let _ar: u64 = advance_tok(tokens, mut meta)
        parse_type(src, tokens, mut meta)
    }
    emit_node(mut nodes, mut meta, kind: 1, aux: is_pub, tok_idx: name_idx, payload: param_count)
    meta[7] = meta[7] + 1
    if is_word(src, cur_tok(tokens, meta), expected: 0x63657073, expected_len: 4) { // spec
        parse_spec_block(src, tokens, mut nodes, mut meta)
    }
    parse_block(src, tokens, mut nodes, mut meta)
}

pub fun parse_struct_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, is_pub: u8)
spec { effects total } {
    let _s: bool = expect_kind(tokens, mut meta, expected: 6)
    let name_idx: usize = meta[4] as usize
    let _nm: bool = expect_kind(tokens, mut meta, expected: 25)
    parse_generic_params(src, tokens, mut meta)
    let _lb: bool = expect_kind(tokens, mut meta, expected: 33)
    var field_count: usize = 0
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
        var mpub: u8 = 0
        if tok_kind(cur_tok(tokens, meta)) == 3 {
            mpub = 1
            let _p: u64 = advance_tok(tokens, mut meta)
        }
        let mk: u8 = tok_kind(cur_tok(tokens, meta))
        if mk == 11 || mk == 12 { // required `let` or `var`!
            let _lv: u64 = advance_tok(tokens, mut meta)
            let _fn: bool = expect_kind(tokens, mut meta, expected: 25)
            let _col: bool = expect_kind(tokens, mut meta, expected: 41)
            parse_type(src, tokens, mut meta)
            if tok_kind(cur_tok(tokens, meta)) == 47 {
                let _eq: u64 = advance_tok(tokens, mut meta)
                parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
            }
            field_count += 1
        } else if mk == 4 { // required `fun`!
            parse_fun_decl(src, tokens, mut nodes, mut meta, is_pub: mpub)
        } else {
            fail_here(mut meta)
            return
        }
        skip_semis(tokens, mut meta)
    }
    let _rb: bool = expect_kind(tokens, mut meta, expected: 34)
    emit_node(mut nodes, mut meta, kind: 2, aux: is_pub, tok_idx: name_idx, payload: field_count)
}

pub fun parse_enum_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, is_pub: u8)
spec { effects total } {
    let _e: bool = expect_kind(tokens, mut meta, expected: 7)
    let name_idx: usize = meta[4] as usize
    let _nm: bool = expect_kind(tokens, mut meta, expected: 25)
    parse_generic_params(src, tokens, mut meta)
    if tok_kind(cur_tok(tokens, meta)) == 41 {
        let _col: u64 = advance_tok(tokens, mut meta)
        parse_type(src, tokens, mut meta)
    }
    let _lb: bool = expect_kind(tokens, mut meta, expected: 33)
    var case_count: usize = 0
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
        if tok_kind(cur_tok(tokens, meta)) == 8 { // case
            let _c: u64 = advance_tok(tokens, mut meta)
            let _cn: bool = expect_kind(tokens, mut meta, expected: 25)
            if tok_kind(cur_tok(tokens, meta)) == 35 {
                let _lp: u64 = advance_tok(tokens, mut meta)
                for tok_kind(cur_tok(tokens, meta)) != 36 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
                    if tok_kind(cur_tok(tokens, meta)) == 25 && tok_kind(peek_tok(tokens, meta, offset: 1)) == 41 {
                        let _l: u64 = advance_tok(tokens, mut meta)
                        let _cl: u64 = advance_tok(tokens, mut meta)
                    }
                    parse_type(src, tokens, mut meta)
                    if tok_kind(cur_tok(tokens, meta)) == 39 {
                        let _cm: u64 = advance_tok(tokens, mut meta)
                    } else {
                        break
                    }
                }
                let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
            } else if tok_kind(cur_tok(tokens, meta)) == 47 {
                let _eq: u64 = advance_tok(tokens, mut meta)
                parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
            }
            case_count += 1
        } else {
            var mpub: u8 = 0
            if tok_kind(cur_tok(tokens, meta)) == 3 {
                mpub = 1
                let _p: u64 = advance_tok(tokens, mut meta)
            }
            parse_fun_decl(src, tokens, mut nodes, mut meta, is_pub: mpub)
        }
        skip_semis(tokens, mut meta)
    }
    let _rb: bool = expect_kind(tokens, mut meta, expected: 34)
    emit_node(mut nodes, mut meta, kind: 3, aux: is_pub, tok_idx: name_idx, payload: case_count)
}

pub fun parse_top_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>)
spec { effects total } {
    if tok_kind(cur_tok(tokens, meta)) == 43 && tok_kind(peek_tok(tokens, meta, offset: 1)) == 33 { // #{ ... }
        let idx: usize = meta[4] as usize
        let _h: u64 = advance_tok(tokens, mut meta)
        parse_block(src, tokens, mut nodes, mut meta)
        emit_node(mut nodes, mut meta, kind: 4, aux: 0, tok_idx: idx, payload: 0)
        return
    }
    var is_pub: u8 = 0
    for meta[3] == 0 limit tokens.len {
        let t: u64 = cur_tok(tokens, meta)
        if is_word(src, t, expected: 0x746567726174, expected_len: 6) { // target(arch)
            let _tg: u64 = advance_tok(tokens, mut meta)
            let _lp: bool = expect_kind(tokens, mut meta, expected: 35)
            let _ar: bool = expect_kind(tokens, mut meta, expected: 25)
            let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
        } else if tok_kind(t) == 3 {
            is_pub = 1
            let _p: u64 = advance_tok(tokens, mut meta)
        } else if is_word(src, t, expected: 0x7261656e696c, expected_len: 6)
            || is_word(src, t, expected: 0x64656b636170, expected_len: 6)
        {
            let _m: u64 = advance_tok(tokens, mut meta)
        } else {
            break
        }
    }
    let k: u8 = tok_kind(cur_tok(tokens, meta))
    if k == 4 {
        parse_fun_decl(src, tokens, mut nodes, mut meta, is_pub: is_pub)
    } else if k == 6 {
        parse_struct_decl(src, tokens, mut nodes, mut meta, is_pub: is_pub)
    } else if k == 7 {
        parse_enum_decl(src, tokens, mut nodes, mut meta, is_pub: is_pub)
    } else {
        fail_here(mut meta)
    }
}

/// Entry point: parses `tokens` (from `al_lex.al`) into flat SoA AST `nodes` & `meta`.
/// Returns `0` on success, or `failed_token_index + 1` on syntax error.
pub fun al_parse_file(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) -> u64
spec { effects total } {
    meta[0] = 1 // default policy = safe
    meta[1] = 0 // isSeam = false
    meta[2] = 0 // topDeclCount
    meta[3] = 0 // errorCode (0 = ok)
    meta[4] = 0 // cursor
    meta[5] = 0 // nodeCount
    meta[6] = 0 // disallowTrailingBlock
    meta[7] = 0 // fnCount

    let ptok: u64 = cur_tok(tokens, meta)
    if is_word(src, ptok, expected: 0x7466617264, expected_len: 5) {
        meta[0] = 0
        let _d: u64 = advance_tok(tokens, mut meta)
    } else if is_word(src, ptok, expected: 0x65666173, expected_len: 4) {
        meta[0] = 1
        let _s: u64 = advance_tok(tokens, mut meta)
    } else if is_word(src, ptok, expected: 0x6e65766f7270, expected_len: 6) {
        meta[0] = 2
        let _p: u64 = advance_tok(tokens, mut meta)
    } else if is_word(src, ptok, expected: 0x64656c616573, expected_len: 6) {
        meta[0] = 3
        let _sl: u64 = advance_tok(tokens, mut meta)
    }

    if is_word(src, cur_tok(tokens, meta), expected: 0x6d616573, expected_len: 4) { // seam
        meta[1] = 1
        let _sm: u64 = advance_tok(tokens, mut meta)
    }

    let _m: bool = expect_kind(tokens, mut meta, expected: 1) // mod
    let _m1: bool = expect_kind(tokens, mut meta, expected: 25)
    for tok_kind(cur_tok(tokens, meta)) == 42 && meta[3] == 0 limit tokens.len {
        let _dt: u64 = advance_tok(tokens, mut meta)
        let _ms: bool = expect_kind(tokens, mut meta, expected: 25)
    }
    skip_semis(tokens, mut meta)

    var decls: u64 = 0
    for tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.len {
        parse_top_decl(src, tokens, mut nodes, mut meta)
        if meta[3] != 0 { break }
        decls += 1
        skip_semis(tokens, mut meta)
    }
    meta[2] = decls
    meta[3]
}
