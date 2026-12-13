mod al.bootstrap.parser.stmt

/// Returns `true` for simple or compound assignment operators (`=`, `+=`, `|=`, etc.).
pub fun is_assign_op(_ kind: u8) -> bool {
    kind == 47 || (kind >= 79 && kind <= 84)
}

/// Parses an enum case, integer, char, or `_` switch pattern.
pub fun parse_pattern(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let k: u8 = tok_kind(cur_tok(tokens, meta))
    if k == 42 {
        let _d: u64 = advance_tok(tokens, mut meta)
        let _id: bool = expect_kind(tokens, mut meta, expected: 25)
        if tok_kind(cur_tok(tokens, meta)) == 35 { parse_pattern_bindings(src, tokens, mut meta) }
        return
    }
    if k == 26 || k == 28 || is_word(src, cur_tok(tokens, meta), expected: 0x5f, expected_len: 1) {
        let _lit: u64 = advance_tok(tokens, mut meta)
        return
    }
    fail_here(mut meta)
}

/// Parses `(let a, move b)` payload bindings inside a `.case(...)` pattern.
pub fun parse_pattern_bindings(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let _lp: u64 = advance_tok(tokens, mut meta)
    for tok_kind(cur_tok(tokens, meta)) != 36 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        if tok_kind(cur_tok(tokens, meta)) == 11
            || is_word(src, cur_tok(tokens, meta), expected: 0x65766f6d, expected_len: 4)
        {
            let _m: u64 = advance_tok(tokens, mut meta)
        }
        let _b: bool = expect_kind(tokens, mut meta, expected: 25)
        if tok_kind(cur_tok(tokens, meta)) == 39 { let _c: u64 = advance_tok(tokens, mut meta) }
        else { break }
    }
    let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
}

/// Parses `if cond { ... } [else { ... }]` expressions and statements.
pub fun parse_if_expr(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _kw: bool = expect_kind(tokens, mut meta, expected: 14)
    let saved: u64 = meta[6]
    meta[6] = 1
    parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    meta[6] = saved
    parse_block(src, tokens, mut nodes, mut meta)
    if tok_kind(cur_tok(tokens, meta)) == 15 {
        let _el: u64 = advance_tok(tokens, mut meta)
        if tok_kind(cur_tok(tokens, meta)) == 14 { parse_if_expr(src, tokens, mut nodes, mut meta) }
        else { parse_block(src, tokens, mut nodes, mut meta) }
    }
}

/// Parses one `case pat1, pat2 [if guard] { ... }` or `default { ... }` switch arm.
pub fun parse_switch_arm(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, saved: u64) {
    if tok_kind(cur_tok(tokens, meta)) == 10 {
        let _d: u64 = advance_tok(tokens, mut meta)
        parse_block(src, tokens, mut nodes, mut meta)
        return
    }
    let _c: bool = expect_kind(tokens, mut meta, expected: 8)
    for meta[3] == 0 limit tokens.count {
        parse_pattern(src, tokens, mut meta)
        if tok_kind(cur_tok(tokens, meta)) == 39 { let _cm: u64 = advance_tok(tokens, mut meta) }
        else { break }
    }
    if tok_kind(cur_tok(tokens, meta)) == 14 {
        let _g: u64 = advance_tok(tokens, mut meta)
        meta[6] = 1
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        meta[6] = saved
    }
    parse_block(src, tokens, mut nodes, mut meta)
}

/// Parses `switch subject { case ... { ... } default { ... } }`.
pub fun parse_switch_expr(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _kw: bool = expect_kind(tokens, mut meta, expected: 9)
    let saved: u64 = meta[6]
    meta[6] = 1
    parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    meta[6] = saved
    let _lb: bool = expect_kind(tokens, mut meta, expected: 33)
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parse_switch_arm(src, tokens, mut nodes, mut meta, saved: saved)
        skip_semis(tokens, mut meta)
    }
    let _rb: bool = expect_kind(tokens, mut meta, expected: 34)
}

/// Parses optional `invariant <expr>` and `limit <expr>` clauses on a `for` loop.
pub fun parse_loop_clauses(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    for meta[3] == 0 limit tokens.count {
        let t: u64 = cur_tok(tokens, meta)
        if is_word_invariant(src, t) || is_word(src, t, expected: 0x74696d696c, expected_len: 5) {
            let _kw: u64 = advance_tok(tokens, mut meta)
            parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        } else {
            break
        }
    }
}

/// Parses range `for i in a..b { ... }` and conditional `for cond limit n { ... }` loops.
pub fun parse_for_stmt(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _f: u64 = advance_tok(tokens, mut meta)
    let saved: u64 = meta[6]
    meta[6] = 1
    if tok_kind(cur_tok(tokens, meta)) == 25 && tok_kind(peek_tok(tokens, meta, offset: 1)) == 20 {
        let _b: u64 = advance_tok(tokens, mut meta)
        let _in: u64 = advance_tok(tokens, mut meta)
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        let rk: u8 = tok_kind(cur_tok(tokens, meta))
        if rk != 76 && rk != 77 { meta[6] = saved; fail_here(mut meta); return }
        let _dd: u64 = advance_tok(tokens, mut meta)
    }
    parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    parse_loop_clauses(src, tokens, mut nodes, mut meta)
    meta[6] = saved
    parse_block(src, tokens, mut nodes, mut meta)
}

/// Parses a `let` or `var` local binding statement.
pub fun parse_binding_stmt(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _kw: u64 = advance_tok(tokens, mut meta)
    let _nm: bool = expect_kind(tokens, mut meta, expected: 25)
    if tok_kind(cur_tok(tokens, meta)) == 41 {
        let _col: u64 = advance_tok(tokens, mut meta)
        parse_type(src, tokens, mut meta)
    }
    let _eq: bool = expect_kind(tokens, mut meta, expected: 47)
    parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
}

/// Parses an assignment, `break`/`continue`, or expression statement.
pub fun parse_other_stmt(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let t: u64 = cur_tok(tokens, meta)
    if is_word(src, t, expected: 0x6b61657262, expected_len: 5)
        || is_word(src, t, expected: 0x65756e69746e6f63, expected_len: 8)
    {
        let _bc: u64 = advance_tok(tokens, mut meta)
        return
    }
    if tok_kind(t) == 25 && is_assign_op(tok_kind(peek_tok(tokens, meta, offset: 1))) {
        let _lhs: u64 = advance_tok(tokens, mut meta)
        let _op: u64 = advance_tok(tokens, mut meta)
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
        return
    }
    parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    if tok_kind(cur_tok(tokens, meta)) == 47 {
        let _eq: u64 = advance_tok(tokens, mut meta)
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    }
}

/// Parses a single statement inside a `{ ... }` block.
pub fun parse_stmt(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    switch tok_kind(cur_tok(tokens, meta)) {
        case 11, 12 { parse_binding_stmt(src, tokens, mut nodes, mut meta) }
        case 17 {
            let _r: u64 = advance_tok(tokens, mut meta)
            let nt: u64 = cur_tok(tokens, meta)
            let nk: u8 = tok_kind(nt)
            if nk != 34 && nk != 40 && !tok_newline(nt) && nk != 0 {
                parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
            }
        }
        case 18 {
            let _d: u64 = advance_tok(tokens, mut meta)
            if is_word(src, cur_tok(tokens, meta), expected: 0x7272655f6e6f, expected_len: 6) {
                let _oe: u64 = advance_tok(tokens, mut meta)
            }
            parse_block(src, tokens, mut nodes, mut meta)
        }
        case 16 { parse_for_stmt(src, tokens, mut nodes, mut meta) }
        default { parse_other_stmt(src, tokens, mut nodes, mut meta) }
    }
}

/// Parses a brace-delimited `{ stmt* }` block.
pub fun parse_block(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _lb: bool = expect_kind(tokens, mut meta, expected: 33)
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parse_stmt(src, tokens, mut nodes, mut meta)
        skip_semis(tokens, mut meta)
    }
    let _rb: bool = expect_kind(tokens, mut meta, expected: 34)
}
