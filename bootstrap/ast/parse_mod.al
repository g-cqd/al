/// Pure-`al` declaration & module AST builder (SH1/SH6/SH9).
///
/// Parses complete `.al` modules (`mod`, `use`, `struct`, `enum`, `pub`/`private`/`native` `fun`,
/// `throws(E)`, `spec { ... }`, `suite`/`test`) into the flat SoA `AstArena`.
mod bootstrap.ast.parse_mod

use bootstrap.lexer.token
use bootstrap.lexer.scanners
use bootstrap.lexer.lexer
use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.ast.parse_expr
use bootstrap.ast.parse_stmt

/// Top-level declaration & module parser populating the flat SoA `AstArena`.
pub struct AstModParser {
    private fun skip_braces(_ tokens: Span<u64>, mut st: Span<u32>) {
        if tok_kind(AstArena.cur(tokens, st)) != 33 { return }
        let _o: u32 = AstArena.bump(tokens, mut st)
        var depth: u32 = 1
        for depth > 0 && tok_kind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let k: u8 = tok_kind(AstArena.cur(tokens, st))
            if k == 33 { depth = depth +% 1 } else if k == 34 { depth = depth -% 1 }
            let _x: u32 = AstArena.bump(tokens, mut st)
        }
    }

    private fun parse_one_param(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut st: Span<u32>) -> u32 {
        var is_mut: u32 = 0
        if tok_kind(AstArena.cur(tokens, st)) == 13 { let _m: u32 = AstArena.bump(tokens, mut st); is_mut = 1 }
        if AstArena.tok_is_word(src, AstArena.cur(tokens, st), 0x666C6573, len: 4) {
            let self_tok: u32 = AstArena.bump(tokens, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.param_decl(), aux: is_mut +% 2, tok: self_tok, a: 0, b: self_tok)
        }
        let first_tok: u32 = AstArena.bump(tokens, mut st)
        var name_tok: u32 = first_tok
        if tok_kind(AstArena.cur(tokens, st)) == 25 { name_tok = AstArena.bump(tokens, mut st) }
        if tok_kind(AstArena.cur(tokens, st)) == 41 { let _cl: u32 = AstArena.bump(tokens, mut st) }
        let ty: u32 = AstExprParser.parse_type(src, tokens, mut ast, mut st)
        AstArena.alloc(mut ast, mut st, kind: AstKind.param_decl(), aux: is_mut, tok: name_tok, a: ty, b: first_tok)
    }

    private fun parse_params(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        var params: Span<u32> = StackBuf.alloc_u32(32)
        var n: usize = 0
        if tok_kind(AstArena.cur(tokens, st)) == 35 { let _lp: u32 = AstArena.bump(tokens, mut st) }
        for tok_kind(AstArena.cur(tokens, st)) != 36 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let pnode: u32 = AstModParser.parse_one_param(src, tokens, mut ast, mut st)
            if n < params.count { params[n] = pnode; n = n +% 1 }
            if tok_kind(AstArena.cur(tokens, st)) == 39 { let _cm: u32 = AstArena.bump(tokens, mut st) } else { break }
        }
        if tok_kind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, mut st) }
        st[7] = n as u32
        AstArena.commit_list(mut extra, mut st, params, count: n)
    }

    private fun skip_throws_clause(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut st: Span<u32>) -> u32 {
        if !AstArena.tok_is_word(src, AstArena.cur(tokens, st), 0x73776F726874, len: 6) { return 0 }
        let _th: u32 = AstArena.bump(tokens, mut st)
        if tok_kind(AstArena.cur(tokens, st)) == 35 {
            let _lp: u32 = AstArena.bump(tokens, mut st)
            let _et: u32 = AstExprParser.parse_type(src, tokens, mut ast, mut st)
            if tok_kind(AstArena.cur(tokens, st)) == 36 { let _rp: u32 = AstArena.bump(tokens, mut st) }
        }
        4
    }

    private fun parse_fun(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, flags: u32) -> u32 {
        let _fk: u32 = AstArena.bump(tokens, mut st)
        let name_tok: u32 = AstArena.bump(tokens, mut st)
        let p_off: u32 = AstModParser.parse_params(src, tokens, mut ast, mut extra, mut st)
        let p_cnt: u32 = st[7]
        let tf: u32 = AstModParser.skip_throws_clause(src, tokens, mut ast, mut st)
        var ret_ty: u32 = 0
        if tok_kind(AstArena.cur(tokens, st)) == 72 {
            let _arr: u32 = AstArena.bump(tokens, mut st)
            ret_ty = AstExprParser.parse_type(src, tokens, mut ast, mut st)
        }
        if AstArena.tok_is_word(src, AstArena.cur(tokens, st), 0x63657073, len: 4) {
            let _sp: u32 = AstArena.bump(tokens, mut st)
            AstModParser.skip_braces(tokens, mut st)
        }
        var body: u32 = 0
        if tok_kind(AstArena.cur(tokens, st)) == 33 { body = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st) }
        let meta_off: u32 = st[2]
        AstArena.push_extra(mut extra, mut st, p_off)
        AstArena.push_extra(mut extra, mut st, p_cnt)
        AstArena.push_extra(mut extra, mut st, ret_ty)
        AstArena.alloc(mut ast, mut st, kind: AstKind.fun_decl(), aux: flags | tf, tok: name_tok, a: meta_off, b: body)
    }

    private fun skip_operator_member(_ tokens: Span<u64>, mut st: Span<u32>) {
        let _op: u32 = AstArena.bump(tokens, mut st)
        for tok_kind(AstArena.cur(tokens, st)) != 33 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 64 {
            let _sk: u32 = AstArena.bump(tokens, mut st)
        }
        AstModParser.skip_braces(tokens, mut st)
    }

    private fun parse_struct_member(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        var mflags: u32 = 0
        if tok_kind(AstArena.cur(tokens, st)) == 3 { let _p: u32 = AstArena.bump(tokens, mut st); mflags = 1 }
        if AstArena.tok_is_word(src, AstArena.cur(tokens, st), 0x65746176697270, len: 7) { let _pr: u32 = AstArena.bump(tokens, mut st) }
        if AstArena.tok_is_word(src, AstArena.cur(tokens, st), 0x726F74617265706F, len: 8) {
            AstModParser.skip_operator_member(tokens, mut st)
            return 0
        }
        let mk: u8 = tok_kind(AstArena.cur(tokens, st))
        if mk == 4 { return AstModParser.parse_fun(src, tokens, mut ast, mut extra, mut st, flags: mflags) }
        if mk == 11 || mk == 12 || mk == 25 {
            if mk == 11 || mk == 12 { let _kv: u32 = AstArena.bump(tokens, mut st) }
            let ftok: u32 = AstArena.bump(tokens, mut st)
            if tok_kind(AstArena.cur(tokens, st)) == 41 { let _c: u32 = AstArena.bump(tokens, mut st) }
            let fty: u32 = AstExprParser.parse_type(src, tokens, mut ast, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.field_decl(), aux: mflags, tok: ftok, a: fty, b: 0)
        }
        let _sk2: u32 = AstArena.bump(tokens, mut st)
        0
    }

    private fun parse_struct(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, is_pub: u32) -> u32 {
        let _sk: u32 = AstArena.bump(tokens, mut st)
        let name_tok: u32 = AstArena.bump(tokens, mut st)
        // Skip optional `: Proto1, Proto2` conformance list before `{`
        for tok_kind(AstArena.cur(tokens, st)) != 33 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 32 {
            let _skc: u32 = AstArena.bump(tokens, mut st)
        }
        if tok_kind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, mut st) }
        var members: Span<u32> = StackBuf.alloc_u32(128)
        var n: usize = 0
        for tok_kind(AstArena.cur(tokens, st)) != 34 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 256 {
            let m: u32 = AstModParser.parse_struct_member(src, tokens, mut ast, mut extra, mut st)
            if m != 0 && n < members.count { members[n] = m; n = n +% 1 }
        }
        if tok_kind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commit_list(mut extra, mut st, members, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.struct_decl(), aux: is_pub, tok: name_tok, a: off, b: n as u32)
    }

    private fun parse_enum(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>, is_pub: u32) -> u32 {
        let _ek: u32 = AstArena.bump(tokens, mut st)
        let name_tok: u32 = AstArena.bump(tokens, mut st)
        if tok_kind(AstArena.cur(tokens, st)) == 41 {
            let _c: u32 = AstArena.bump(tokens, mut st)
            let _bt: u32 = AstExprParser.parse_type(src, tokens, mut ast, mut st)
        }
        if tok_kind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, mut st) }
        var cases: Span<u32> = StackBuf.alloc_u32(64)
        var n: usize = 0
        for tok_kind(AstArena.cur(tokens, st)) != 34 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 128 {
            if tok_kind(AstArena.cur(tokens, st)) == 8 {
                let _ck: u32 = AstArena.bump(tokens, mut st)
                let cname: u32 = AstArena.bump(tokens, mut st)
                var val_e: u32 = 0
                if tok_kind(AstArena.cur(tokens, st)) == 47 {
                    let _eq: u32 = AstArena.bump(tokens, mut st)
                    val_e = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
                }
                let cn: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.enum_case(), aux: 0, tok: cname, a: val_e, b: 0)
                if n < cases.count { cases[n] = cn; n = n +% 1 }
            } else { let _sk: u32 = AstArena.bump(tokens, mut st) }
        }
        if tok_kind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commit_list(mut extra, mut st, cases, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.enum_decl(), aux: is_pub, tok: name_tok, a: off, b: n as u32)
    }

    private fun skip_dotted_path(_ tokens: Span<u64>, mut st: Span<u32>) -> u32 {
        let start_tok: u32 = AstArena.bump(tokens, mut st)
        for tok_kind(AstArena.cur(tokens, st)) == 42 limit 16 {
            let _dot: u32 = AstArena.bump(tokens, mut st)
            let _seg: u32 = AstArena.bump(tokens, mut st)
        }
        start_tok
    }

    private fun parse_top_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        var flags: u32 = 0
        if tok_kind(AstArena.cur(tokens, st)) == 3 { let _p: u32 = AstArena.bump(tokens, mut st); flags = 1 }
        if AstArena.tok_is_word(src, AstArena.cur(tokens, st), 0x65766974616E, len: 6) {
            let _nv: u32 = AstArena.bump(tokens, mut st); flags = flags | 2
        }
        let dk: u8 = tok_kind(AstArena.cur(tokens, st))
        if dk == 4 { return AstModParser.parse_fun(src, tokens, mut ast, mut extra, mut st, flags: flags) }
        if dk == 6 { return AstModParser.parse_struct(src, tokens, mut ast, mut extra, mut st, is_pub: flags & 1) }
        if dk == 7 { return AstModParser.parse_enum(src, tokens, mut ast, mut extra, mut st, is_pub: flags & 1) }
        0
    }

    private fun parse_test_decl(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        let _tt: u32 = AstArena.bump(tokens, mut st)
        var name_tok: u32 = 0
        if tok_kind(AstArena.cur(tokens, st)) == 29 { name_tok = AstArena.bump(tokens, mut st) }
        let body: u32 = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
        AstArena.alloc(mut ast, mut st, kind: AstKind.test_decl(), aux: 0, tok: name_tok, a: 0, b: body)
    }

    private fun parse_suite_tests(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>,
        mut st: Span<u32>, mut decls: Span<u32>, at n_in: usize
    ) -> usize {
        var n: usize = n_in
        let _sw: u32 = AstArena.bump(tokens, mut st)
        if tok_kind(AstArena.cur(tokens, st)) == 29 { let _sn: u32 = AstArena.bump(tokens, mut st) }
        if tok_kind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, mut st) }
        for tok_kind(AstArena.cur(tokens, st)) != 34 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let before: u32 = st[0]
            if AstArena.tok_is_word(src, AstArena.cur(tokens, st), 0x74736574, len: 4) {
                let td: u32 = AstModParser.parse_test_decl(src, tokens, mut ast, mut extra, mut st)
                if td != 0 && n < decls.count { decls[n] = td; n = n +% 1 }
            } else { let _sk: u32 = AstArena.bump(tokens, mut st) }
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, mut st) }
        }
        if tok_kind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        n
    }

    private fun parse_mod_item(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>,
        mut st: Span<u32>, mut decls: Span<u32>, at n_in: usize
    ) -> usize {
        var n: usize = n_in
        let cur: u64 = AstArena.cur(tokens, st)
        if tok_kind(cur) == 2 {
            let _u: u32 = AstArena.bump(tokens, mut st)
            let ut: u32 = AstModParser.skip_dotted_path(tokens, mut st)
            let un: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.use_decl(), aux: 0, tok: ut, a: 0, b: 0)
            if n < decls.count { decls[n] = un; n = n +% 1 }
            return n
        }
        if AstArena.tok_is_word(src, cur, 0x74736574, len: 4) {
            let td: u32 = AstModParser.parse_test_decl(src, tokens, mut ast, mut extra, mut st)
            if td != 0 && n < decls.count { decls[n] = td; n = n +% 1 }
            return n
        }
        if AstArena.tok_is_word(src, cur, 0x6574697573, len: 5) {
            return AstModParser.parse_suite_tests(src, tokens, mut ast, mut extra, mut st, mut decls, at: n)
        }
        let d: u32 = AstModParser.parse_top_decl(src, tokens, mut ast, mut extra, mut st)
        if d != 0 && n < decls.count { decls[n] = d; n = n +% 1 }
        n
    }

    /// Parses an entire tokenized `.al` module into the flat SoA `AstArena`.
    /// Returns the root `AstKind.module_node()` ID (`st[3] == 0` means zero parse errors).
    pub fun parse_module(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
        AstArena.init_state(mut st)
        var mod_tok: u32 = 0
        var decls: Span<u32> = StackBuf.alloc_u32(128)
        var n: usize = 0
        for tok_kind(AstArena.cur(tokens, st)) != 0 limit tokens.count {
            let before: u32 = st[0]
            if tok_kind(AstArena.cur(tokens, st)) == 1 {
                let _m: u32 = AstArena.bump(tokens, mut st)
                mod_tok = AstModParser.skip_dotted_path(tokens, mut st)
            } else {
                n = AstModParser.parse_mod_item(src, tokens, mut ast, mut extra, mut st, mut decls, at: n)
            }
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, mut st) }
        }
        let off: u32 = AstArena.commit_list(mut extra, mut st, decls, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.module_node(), aux: n as u32, tok: mod_tok, a: off, b: n as u32)
    }

    private fun put_word(mut buf: Span<u8>, at pos: usize, _ word: u64, len n: usize) -> usize {
        var p: usize = pos
        for i in 0..n {
            if p < buf.count { buf[p] = ((word >> ((i *% 8) as u64)) & 0xFF) as u8; p = p +% 1 }
        }
        p
    }
}

/// Exported pure-`al` C-ABI AST parser entry point (SH1/SH9).
pub fun al_parse_module_ast(_ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>) -> u32 {
    AstModParser.parse_module(src, tokens, mut ast, mut extra, mut st)
}

test "AstModParser parses mod, use, pub fun with params, let & binary expr into flat SoA AST" {
    var src: Span<u8> = StackBuf.alloc(80)
    var p: usize = 0
    p = AstModParser.put_word(mut src, at: p, 0x0A6420646F6D, len: 6)
    p = AstModParser.put_word(mut src, at: p, 0x0A6120657375, len: 6)
    p = AstModParser.put_word(mut src, at: p, 0x206E756620627570, len: 8)
    p = AstModParser.put_word(mut src, at: p, 0x75203A782866, len: 6)
    p = AstModParser.put_word(mut src, at: p, 0x3E2D20293436, len: 6)
    p = AstModParser.put_word(mut src, at: p, 0x7B2034367520, len: 6)
    p = AstModParser.put_word(mut src, at: p, 0x20792074656C20, len: 7)
    p = AstModParser.put_word(mut src, at: p, 0x78203D20, len: 4)
    p = AstModParser.put_word(mut src, at: p, 0x3B203120252B, len: 6)
    p = AstModParser.put_word(mut src, at: p, 0x0A7D207920, len: 5)
    var toks: Span<u64> = StackBuf.alloc_u64(128)
    var scratch: Span<u8> = StackBuf.alloc(8)
    let tn: usize = al_lex_tokenize(src, mut toks, mut scratch)
    var ast: Span<u32> = StackBuf.alloc_u32(512)
    var extra: Span<u32> = StackBuf.alloc_u32(256)
    var st: Span<u32> = StackBuf.alloc_u32(8)
    let root: u32 = AstModParser.parse_module(src, toks, mut ast, mut extra, mut st)
    p == 60 && tn > 15 && st[3] == 0 && AstArena.node_kind(ast, root) == AstKind.module_node() && AstArena.node_b(ast, root) == 2
}
