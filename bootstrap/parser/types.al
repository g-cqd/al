mod al.bootstrap.parser.types

/// Parses comma-separated `#fun(T, U) -> R` compile-time function types.
pub fun parse_comptime_fun_type(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let _h: u64 = advance_tok(tokens, mut meta)
    let _f: u64 = advance_tok(tokens, mut meta)
    let _lp: bool = expect_kind(tokens, mut meta, expected: 35)
    for tok_kind(cur_tok(tokens, meta)) != 36 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parse_type(src, tokens, mut meta)
        if tok_kind(cur_tok(tokens, meta)) == 39 { let _c: u64 = advance_tok(tokens, mut meta) }
        else { break }
    }
    let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
    let _ar: bool = expect_kind(tokens, mut meta, expected: 72)
    parse_type(src, tokens, mut meta)
}

/// Parses a `<T, U>` generic type argument list.
pub fun parse_type_args(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let _lt: u64 = advance_tok(tokens, mut meta)
    for tok_kind(cur_tok(tokens, meta)) != 46 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parse_type(src, tokens, mut meta)
        if tok_kind(cur_tok(tokens, meta)) == 39 { let _c: u64 = advance_tok(tokens, mut meta) }
        else { break }
    }
    let _gt: bool = expect_kind(tokens, mut meta, expected: 46)
}

/// Parses any `al` type expression (`secret T`, `linear T`, `#fun(...) -> T`, `Span<u8>?`).
pub fun parse_type(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let t: u64 = cur_tok(tokens, meta)
    if is_word(src, t, expected: 0x746572636573, expected_len: 6)
        || is_word(src, t, expected: 0x7261656e696c, expected_len: 6)
    {
        let _q: u64 = advance_tok(tokens, mut meta)
        parse_type(src, tokens, mut meta)
        return
    }
    if tok_kind(t) == 43 && tok_kind(peek_tok(tokens, meta, offset: 1)) == 4 {
        parse_comptime_fun_type(src, tokens, mut meta)
        return
    }
    if tok_kind(t) == 26 { let _n: u64 = advance_tok(tokens, mut meta); return }

    let _id: bool = expect_kind(tokens, mut meta, expected: 25)
    for tok_kind(cur_tok(tokens, meta)) == 42 && meta[3] == 0 limit tokens.count {
        let _dot: u64 = advance_tok(tokens, mut meta)
        let _seg: bool = expect_kind(tokens, mut meta, expected: 25)
    }
    if tok_kind(cur_tok(tokens, meta)) == 45 { parse_type_args(src, tokens, mut meta) }
    for tok_kind(cur_tok(tokens, meta)) == 44 limit tokens.count {
        let _opt: u64 = advance_tok(tokens, mut meta)
    }
}

/// Parses optional `<#N: usize, T: Proto>` generic parameter declarations.
pub fun parse_generic_params(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    if tok_kind(cur_tok(tokens, meta)) != 45 { return }
    let _lt: u64 = advance_tok(tokens, mut meta)
    for tok_kind(cur_tok(tokens, meta)) != 46 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        if tok_kind(cur_tok(tokens, meta)) == 43 { let _h: u64 = advance_tok(tokens, mut meta) }
        let _id: bool = expect_kind(tokens, mut meta, expected: 25)
        if tok_kind(cur_tok(tokens, meta)) == 41 {
            let _col: u64 = advance_tok(tokens, mut meta)
            parse_type(src, tokens, mut meta)
        }
        if tok_kind(cur_tok(tokens, meta)) == 39 { let _c: u64 = advance_tok(tokens, mut meta) }
        else { break }
    }
    let _gt: bool = expect_kind(tokens, mut meta, expected: 46)
}
