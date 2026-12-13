mod al.bootstrap.parser.decl

/// Parses one effect entry inside `spec { effects ... }`.
pub fun parse_effect_item(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let eff: u64 = cur_tok(tokens, meta)
    let _en: bool = expect_kind(tokens, mut meta, expected: 25)
    if is_word(src, eff, expected: 0x73776f726874, expected_len: 6) {
        let _lp: bool = expect_kind(tokens, mut meta, expected: 35)
        let _er: bool = expect_kind(tokens, mut meta, expected: 25)
        let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
    } else if is_word(src, eff, expected: 0x6f69, expected_len: 2) {
        let _lt: bool = expect_kind(tokens, mut meta, expected: 45)
        let _cp: bool = expect_kind(tokens, mut meta, expected: 25)
        let _gt: bool = expect_kind(tokens, mut meta, expected: 46)
    }
}

/// Returns `true` if `tok` begins a formula clause (`requires`, `ensures`, `invariant`, `limit`, `proves`).
pub fun is_spec_formula_kw(_ src: Span<u8>, _ tok: u64) -> bool {
    is_word(src, tok, expected: 0x7365726975716572, expected_len: 8)
    || is_word(src, tok, expected: 0x73657275736e65, expected_len: 7)
    || is_word_invariant(src, tok)
    || is_word(src, tok, expected: 0x74696d696c, expected_len: 5)
    || is_word(src, tok, expected: 0x7365766f7270, expected_len: 6)
}

/// Parses a `spec { effects ... / requires ... / ensures ... }` block.
pub fun parse_spec_block(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let spec_idx: usize = meta[4] as usize
    let _s: u64 = advance_tok(tokens, mut meta)
    let _lb: bool = expect_kind(tokens, mut meta, expected: 33)
    var clauses: usize = 0
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        let t: u64 = cur_tok(tokens, meta)
        if is_word(src, t, expected: 0x73746365666665, expected_len: 7) {
            let _e: u64 = advance_tok(tokens, mut meta)
            for tok_kind(cur_tok(tokens, meta)) != 34 && meta[3] == 0 limit tokens.count {
                parse_effect_item(src, tokens, mut meta)
                if tok_kind(cur_tok(tokens, meta)) == 39 { let _cm: u64 = advance_tok(tokens, mut meta) }
                else { break }
            }
            clauses += 1
        } else if is_spec_formula_kw(src, t) {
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

/// Skips an optional parameter mode (`mut`, `move`, `out`).
pub fun skip_param_mode(_ src: Span<u8>, _ tokens: Span<u64>, mut meta: Span<u64>) {
    let pm: u64 = cur_tok(tokens, meta)
    if tok_kind(pm) == 13
        || is_word(src, pm, expected: 0x65766f6d, expected_len: 4)
        || is_word(src, pm, expected: 0x74756f, expected_len: 3)
    {
        let _m: u64 = advance_tok(tokens, mut meta)
    }
}

/// Parses one parameter (`self` or `[label] name: [mode] Type [= default]`).
pub fun parse_one_param(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    skip_param_mode(src, tokens, mut meta)
    if is_word(src, cur_tok(tokens, meta), expected: 0x666c6573, expected_len: 4) {
        let _sf: u64 = advance_tok(tokens, mut meta)
        return
    }
    let _p1: bool = expect_kind(tokens, mut meta, expected: 25)
    if tok_kind(cur_tok(tokens, meta)) == 25 { let _p2: u64 = advance_tok(tokens, mut meta) }
    let _col: bool = expect_kind(tokens, mut meta, expected: 41)
    skip_param_mode(src, tokens, mut meta)
    parse_type(src, tokens, mut meta)
    if tok_kind(cur_tok(tokens, meta)) == 47 {
        let _eq: u64 = advance_tok(tokens, mut meta)
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    }
}

/// Parses a `fun` declaration and emits a `kind = 1` AST node.
pub fun parse_fun_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, is_pub: u8) {
    let _f: bool = expect_kind(tokens, mut meta, expected: 4)
    let name_idx: usize = meta[4] as usize
    let _nm: bool = expect_kind(tokens, mut meta, expected: 25)
    parse_generic_params(src, tokens, mut meta)
    let _lp: bool = expect_kind(tokens, mut meta, expected: 35)
    var param_count: usize = 0
    for tok_kind(cur_tok(tokens, meta)) != 36 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parse_one_param(src, tokens, mut nodes, mut meta)
        param_count += 1
        if tok_kind(cur_tok(tokens, meta)) == 39 { let _cm: u64 = advance_tok(tokens, mut meta) }
        else { break }
    }
    let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
    if tok_kind(cur_tok(tokens, meta)) == 72 {
        let _ar: u64 = advance_tok(tokens, mut meta)
        parse_type(src, tokens, mut meta)
    }
    emit_node(mut nodes, mut meta, kind: 1, aux: is_pub, tok_idx: name_idx, payload: param_count)
    meta[7] = meta[7] + 1
    if is_word(src, cur_tok(tokens, meta), expected: 0x63657073, expected_len: 4) {
        parse_spec_block(src, tokens, mut nodes, mut meta)
    }
    if tok_kind(cur_tok(tokens, meta)) == 33 {
        parse_block(src, tokens, mut nodes, mut meta)
    }
}

/// Parses a `struct` declaration requiring explicit `let`, `var`, or `fun` on every member.
pub fun parse_struct_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, is_pub: u8) {
    let _s: bool = expect_kind(tokens, mut meta, expected: 6)
    let name_idx: usize = meta[4] as usize
    let _nm: bool = expect_kind(tokens, mut meta, expected: 25)
    parse_generic_params(src, tokens, mut meta)
    let _lb: bool = expect_kind(tokens, mut meta, expected: 33)
    var field_count: usize = 0
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        var mpub: u8 = 0
        let mt: u64 = cur_tok(tokens, meta)
        if tok_kind(mt) == 3 {
            mpub = 1
            let _p: u64 = advance_tok(tokens, mut meta)
        } else if is_word(src, mt, expected: 0x65746176697270, expected_len: 7)
            || is_word(src, mt, expected: 0x6567616b636170, expected_len: 7)
        {
            let _pv: u64 = advance_tok(tokens, mut meta)
        }
        let mk: u8 = tok_kind(cur_tok(tokens, meta))
        if mk == 11 || mk == 12 {
            let _lv: u64 = advance_tok(tokens, mut meta)
            let _fn: bool = expect_kind(tokens, mut meta, expected: 25)
            let _col: bool = expect_kind(tokens, mut meta, expected: 41)
            parse_type(src, tokens, mut meta)
            if tok_kind(cur_tok(tokens, meta)) == 47 {
                let _eq: u64 = advance_tok(tokens, mut meta)
                parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
            }
            field_count += 1
        } else if mk == 4 {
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

/// Parses one `case name[(fields)] [= raw]` enum entry.
pub fun parse_enum_case(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    let _c: u64 = advance_tok(tokens, mut meta)
    let _cn: bool = expect_kind(tokens, mut meta, expected: 25)
    if tok_kind(cur_tok(tokens, meta)) == 35 {
        let _lp: u64 = advance_tok(tokens, mut meta)
        for tok_kind(cur_tok(tokens, meta)) != 36 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
            if tok_kind(cur_tok(tokens, meta)) == 25 && tok_kind(peek_tok(tokens, meta, offset: 1)) == 41 {
                let _l: u64 = advance_tok(tokens, mut meta)
                let _cl: u64 = advance_tok(tokens, mut meta)
            }
            parse_type(src, tokens, mut meta)
            if tok_kind(cur_tok(tokens, meta)) == 39 { let _cm: u64 = advance_tok(tokens, mut meta) }
            else { break }
        }
        let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
    } else if tok_kind(cur_tok(tokens, meta)) == 47 {
        let _eq: u64 = advance_tok(tokens, mut meta)
        parse_expr(src, tokens, mut nodes, mut meta, min_prec: 1)
    }
}

/// Parses an `enum` declaration with comma-free `case` lines and optional methods.
pub fun parse_enum_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>, is_pub: u8) {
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
    for tok_kind(cur_tok(tokens, meta)) != 34 && tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        if tok_kind(cur_tok(tokens, meta)) == 8 {
            parse_enum_case(src, tokens, mut nodes, mut meta)
            case_count += 1
        } else {
            let mpub: u8 = tok_kind(cur_tok(tokens, meta)) == 3 ? 1 : 0
            if mpub == 1 { let _p: u64 = advance_tok(tokens, mut meta) }
            parse_fun_decl(src, tokens, mut nodes, mut meta, is_pub: mpub)
        }
        skip_semis(tokens, mut meta)
    }
    let _rb: bool = expect_kind(tokens, mut meta, expected: 34)
    emit_node(mut nodes, mut meta, kind: 3, aux: is_pub, tok_idx: name_idx, payload: case_count)
}

/// Returns `true` for contextual declaration modifiers (`linear`, `packed`, `native`, `private`, `package`).
pub fun is_decl_modifier(_ src: Span<u8>, _ t: u64) -> bool {
    is_word(src, t, expected: 0x7261656e696c, expected_len: 6)
        || is_word(src, t, expected: 0x64656b636170, expected_len: 6)
        || is_word(src, t, expected: 0x65766974616e, expected_len: 6)
        || is_word(src, t, expected: 0x65746176697270, expected_len: 7)
        || is_word(src, t, expected: 0x6567616b636170, expected_len: 7)
}

/// Parses one top-level declaration (`fun`, `struct`, `enum`, `#{ ... }`, or `test "..." { ... }`).
pub fun parse_top_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) {
    if tok_kind(cur_tok(tokens, meta)) == 43 && tok_kind(peek_tok(tokens, meta, offset: 1)) == 33 {
        let idx: usize = meta[4] as usize
        let _h: u64 = advance_tok(tokens, mut meta)
        parse_block(src, tokens, mut nodes, mut meta)
        emit_node(mut nodes, mut meta, kind: 4, aux: 0, tok_idx: idx, payload: 0)
        return
    }
    if is_word(src, cur_tok(tokens, meta), expected: 0x74736574, expected_len: 4)
        && tok_kind(peek_tok(tokens, meta, offset: 1)) == 29
    {
        let idx: usize = meta[4] as usize
        let _t: u64 = advance_tok(tokens, mut meta)
        let _nm: u64 = advance_tok(tokens, mut meta)
        parse_block(src, tokens, mut nodes, mut meta)
        emit_node(mut nodes, mut meta, kind: 6, aux: 0, tok_idx: idx, payload: 0)
        return
    }
    var is_pub: u8 = 0
    for meta[3] == 0 limit tokens.count {
        let t: u64 = cur_tok(tokens, meta)
        if is_word(src, t, expected: 0x746567726174, expected_len: 6) {
            let _tg: u64 = advance_tok(tokens, mut meta)
            let _lp: bool = expect_kind(tokens, mut meta, expected: 35)
            let _ar: bool = expect_kind(tokens, mut meta, expected: 25)
            let _rp: bool = expect_kind(tokens, mut meta, expected: 36)
        } else if tok_kind(t) == 3 {
            is_pub = 1
            let _p: u64 = advance_tok(tokens, mut meta)
        } else if is_decl_modifier(src, t) {
            let _m: u64 = advance_tok(tokens, mut meta)
        } else {
            break
        }
    }
    switch tok_kind(cur_tok(tokens, meta)) {
        case 4 { parse_fun_decl(src, tokens, mut nodes, mut meta, is_pub: is_pub) }
        case 6 { parse_struct_decl(src, tokens, mut nodes, mut meta, is_pub: is_pub) }
        case 7 { parse_enum_decl(src, tokens, mut nodes, mut meta, is_pub: is_pub) }
        default { fail_here(mut meta) }
    }
}

/// Parses zero or more `use a.b.c` import declarations following `mod`.
pub fun parse_use_decls(_ tokens: Span<u64>, mut meta: Span<u64>) {
    for tok_kind(cur_tok(tokens, meta)) == 2 && meta[3] == 0 limit tokens.count {
        let _u: u64 = advance_tok(tokens, mut meta)
        let _u1: bool = expect_kind(tokens, mut meta, expected: 25)
        for tok_kind(cur_tok(tokens, meta)) == 42 && meta[3] == 0 limit tokens.count {
            let _dt: u64 = advance_tok(tokens, mut meta)
            let _us: bool = expect_kind(tokens, mut meta, expected: 25)
        }
        skip_semis(tokens, mut meta)
    }
}

/// Scoped self-hosted parser facade (`AlParser.parse_file`).
pub struct AlParser {
    pub fun parse_file(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) -> u64 {
        al_parse_file(src, tokens, mut nodes, mut meta)
    }
}

/// Entry point: parses a tokenized `al` file into flat SoA `nodes` & `meta` (returns `0` on success).
pub fun al_parse_file(_ src: Span<u8>, _ tokens: Span<u64>, mut nodes: Span<u64>, mut meta: Span<u64>) -> u64 {
    meta[0] = 1; meta[1] = 0; meta[2] = 0; meta[3] = 0
    meta[4] = 0; meta[5] = 0; meta[6] = 0; meta[7] = 0

    let ptok: u64 = cur_tok(tokens, meta)
    if is_word(src, ptok, expected: 0x7466617264, expected_len: 5) { meta[0] = 0; let _x: u64 = advance_tok(tokens, mut meta) }
    else if is_word(src, ptok, expected: 0x65666173, expected_len: 4) { meta[0] = 1; let _x: u64 = advance_tok(tokens, mut meta) }
    else if is_word(src, ptok, expected: 0x6e65766f7270, expected_len: 6) { meta[0] = 2; let _x: u64 = advance_tok(tokens, mut meta) }
    else if is_word(src, ptok, expected: 0x64656c616573, expected_len: 6) { meta[0] = 3; let _x: u64 = advance_tok(tokens, mut meta) }

    if is_word(src, cur_tok(tokens, meta), expected: 0x6d616573, expected_len: 4) {
        meta[1] = 1
        let _sm: u64 = advance_tok(tokens, mut meta)
    }

    let _m: bool = expect_kind(tokens, mut meta, expected: 1)
    let _m1: bool = expect_kind(tokens, mut meta, expected: 25)
    for tok_kind(cur_tok(tokens, meta)) == 42 && meta[3] == 0 limit tokens.count {
        let _dt: u64 = advance_tok(tokens, mut meta)
        let _ms: bool = expect_kind(tokens, mut meta, expected: 25)
    }
    skip_semis(tokens, mut meta)
    parse_use_decls(tokens, mut meta)

    var decls: u64 = 0
    for tok_kind(cur_tok(tokens, meta)) != 0 && meta[3] == 0 limit tokens.count {
        parse_top_decl(src, tokens, mut nodes, mut meta)
        if meta[3] != 0 { break }
        decls += 1
        skip_semis(tokens, mut meta)
    }
    meta[2] = decls
    meta[3]
}
