/// Pure-`al` statement & block AST builder (SH1).
///
/// Parses `let`, `var`, assignments (`=`, `+=`, `-=`, `*=`, `|=`, `&=`, `^=`), `if`/`else`,
/// `switch`/`case`/`default`, `for i in a..b`, `for cond [invariant ...] [limit ...]`,
/// `return`, `break`, `continue`, and expression statements into the flat SoA `AstArena`.
mod bootstrap.ast.parse_stmt

use bootstrap.parser.cursor
use bootstrap.ast.arena
use bootstrap.ast.parse_expr

/// Statement & block parser populating the flat SoA `AstArena`.
pub struct AstStmtParser {
    private fun skip_semis(_ tokens: Span<u64>, mut st: Span<u32>) {
        for tok_kind(AstArena.cur(tokens, st)) == 40 limit 64 {
            let _s: u32 = AstArena.bump(tokens, mut st)
        }
    }

    private fun is_assign_kind(_ k: u8) -> bool {
        k == 47 || (k >= 79 && k <= 84)
    }

    private fun parse_decomp_let(
        _ src: Span<u8>, _ tokens: Span<u64>, mut ast: Span<u32>, mut extra: Span<u32>, mut st: Span<u32>
    ) -> u32 {
        let lb: u32 = AstArena.bump(tokens, mut st)
        var names: Span<u32> = StackBuf.alloc_u32(16)
        var pcnt: usize = 0; var has_rest: u32 = 0; var rest_tok: u32 = 0
        for tok_kind(AstArena.cur(tokens, st)) != 38 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 16 {
            if tok_kind(AstArena.cur(tokens, st)) == 76 && tok_kind(AstArena.peek(tokens, st, 1)) == 42 {
                let _dd: u32 = AstArena.bump(tokens, mut st); let _d: u32 = AstArena.bump(tokens, mut st)
                rest_tok = AstArena.bump(tokens, mut st); has_rest = 1
            } else {
                let nt: u32 = AstArena.bump(tokens, mut st)
                if pcnt < names.count { names[pcnt] = nt; pcnt = pcnt +% 1 }
            }
            if tok_kind(AstArena.cur(tokens, st)) == 39 { let _c: u32 = AstArena.bump(tokens, mut st) } else { break }
        }
        if tok_kind(AstArena.cur(tokens, st)) == 38 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        if tok_kind(AstArena.cur(tokens, st)) == 47 { let _eq: u32 = AstArena.bump(tokens, mut st) }
        let val_n: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
        if has_rest != 0 && pcnt < names.count { names[pcnt] = rest_tok }
        let off: u32 = AstArena.commit_list(mut extra, mut st, names, count: has_rest != 0 ? (pcnt +% 1) : pcnt)
        AstArena.alloc(mut ast, mut st, kind: AstKind.decomp_stmt(), aux: (pcnt as u32) | (has_rest << 8), tok: lb, a: val_n, b: off)
    }

    private fun parse_let_or_var(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>,
        is_var: bool
    ) -> u32 {
        let _kw: u32 = AstArena.bump(tokens, mut st)
        if tok_kind(AstArena.cur(tokens, st)) == 37 {
            return AstStmtParser.parse_decomp_let(src, tokens, mut ast, mut extra, mut st)
        }
        let name_tok: u32 = AstArena.bump(tokens, mut st)
        var ty_node: u32 = 0
        if tok_kind(AstArena.cur(tokens, st)) == 41 {
            let _cl: u32 = AstArena.bump(tokens, mut st)
            ty_node = AstExprParser.parse_type(src, tokens, mut ast, mut st)
        }
        if tok_kind(AstArena.cur(tokens, st)) == 47 { let _eq: u32 = AstArena.bump(tokens, mut st) }
        let val_node: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
        let kind: u32 = is_var ? AstKind.var_stmt() : AstKind.let_stmt()
        AstArena.alloc(mut ast, mut st, kind: kind, aux: 0, tok: name_tok, a: ty_node, b: val_node)
    }

    private fun parse_if(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let if_tok: u32 = AstArena.bump(tokens, mut st)
        let cond: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
        let then_blk: u32 = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
        var else_node: u32 = 0
        if tok_kind(AstArena.cur(tokens, st)) == 15 {
            let _el: u32 = AstArena.bump(tokens, mut st)
            if tok_kind(AstArena.cur(tokens, st)) == 14 {
                else_node = AstStmtParser.parse_if(src, tokens, mut ast, mut extra, mut st)
            } else {
                else_node = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
            }
        }
        let pair_off: u32 = st[2]
        AstArena.push_extra(mut extra, mut st, then_blk)
        AstArena.push_extra(mut extra, mut st, else_node)
        AstArena.alloc(mut ast, mut st, kind: AstKind.if_stmt(), aux: 0, tok: if_tok, a: cond, b: pair_off)
    }

    private fun parse_case_arm(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let c_tok: u32 = AstArena.bump(tokens, mut st)
        var pats: Span<u32> = StackBuf.alloc_u32(32)
        var pat_n: usize = 0
        for tok_kind(AstArena.cur(tokens, st)) != 33 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 32 {
            let p: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            if pat_n < pats.count { pats[pat_n] = p; pat_n = pat_n +% 1 }
            if tok_kind(AstArena.cur(tokens, st)) == 39 { let _cm: u32 = AstArena.bump(tokens, mut st) }
        }
        let pat_off: u32 = AstArena.commit_list(mut extra, mut st, pats, count: pat_n)
        let body: u32 = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
        AstArena.alloc(mut ast, mut st, kind: AstKind.case_arm(), aux: pat_n as u32, tok: c_tok, a: pat_off, b: body)
    }

    private fun parse_switch(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let sw_tok: u32 = AstArena.bump(tokens, mut st)
        let scrut: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
        if tok_kind(AstArena.cur(tokens, st)) == 33 { let _lb: u32 = AstArena.bump(tokens, mut st) }
        var arms: Span<u32> = StackBuf.alloc_u32(64)
        var arm_n: usize = 0
        for tok_kind(AstArena.cur(tokens, st)) != 34 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let k: u8 = tok_kind(AstArena.cur(tokens, st))
            if k == 8 {
                let arm: u32 = AstStmtParser.parse_case_arm(src, tokens, mut ast, mut extra, mut st)
                if arm_n < arms.count { arms[arm_n] = arm; arm_n = arm_n +% 1 }
            } else if k == 10 {
                let d_tok: u32 = AstArena.bump(tokens, mut st)
                let body: u32 = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
                let arm: u32 = AstArena.alloc(mut ast, mut st, kind: AstKind.case_arm(), aux: 0, tok: d_tok, a: 0, b: body)
                if arm_n < arms.count { arms[arm_n] = arm; arm_n = arm_n +% 1 }
            } else {
                let _sk: u32 = AstArena.bump(tokens, mut st)
            }
        }
        if tok_kind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commit_list(mut extra, mut st, arms, count: arm_n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.switch_stmt(), aux: arm_n as u32, tok: sw_tok, a: scrut, b: off)
    }

    private fun skip_until_lbrace(_ tokens: Span<u64>, mut st: Span<u32>) {
        for tok_kind(AstArena.cur(tokens, st)) != 33 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 128 {
            let _c: u32 = AstArena.bump(tokens, mut st)
        }
    }

    private fun parse_for(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let _fk: u32 = AstArena.bump(tokens, mut st)
        if tok_kind(AstArena.cur(tokens, st)) == 25 && tok_kind(AstArena.peek(tokens, st, 1)) == 20 {
            let ivar_tok: u32 = AstArena.bump(tokens, mut st)
            let _in: u32 = AstArena.bump(tokens, mut st)
            let lo: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            let dk: u8 = tok_kind(AstArena.cur(tokens, st))
            if dk != 76 && dk != 77 {
                AstStmtParser.skip_until_lbrace(tokens, mut st)
                let body: u32 = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
                return AstArena.alloc(mut ast, mut st, kind: AstKind.for_in(), aux: 0, tok: ivar_tok, a: lo, b: body)
            }
            let is_incl: u32 = dk == 77 ? 1 : 0
            let _dots: u32 = AstArena.bump(tokens, mut st)
            let hi: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            AstStmtParser.skip_until_lbrace(tokens, mut st)
            let body: u32 = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
            let off: u32 = st[2]
            AstArena.push_extra(mut extra, mut st, lo)
            AstArena.push_extra(mut extra, mut st, hi)
            return AstArena.alloc(
                mut ast, mut st, kind: AstKind.for_range(), aux: is_incl, tok: ivar_tok, a: off, b: body
            )
        }
        let cond: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
        AstStmtParser.skip_until_lbrace(tokens, mut st)
        let body: u32 = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
        AstArena.alloc(mut ast, mut st, kind: AstKind.for_cond(), aux: 0, tok: 0, a: cond, b: body)
    }

    private fun parse_return(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let rt: u32 = AstArena.bump(tokens, mut st)
        let next: u64 = AstArena.cur(tokens, st)
        let nk: u8 = tok_kind(next)
        var val: u32 = 0
        if nk != 34 && nk != 40 && nk != 0 && !tok_newline(next) {
            val = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
        }
        AstArena.alloc(mut ast, mut st, kind: AstKind.return_stmt(), aux: 0, tok: rt, a: val, b: 0)
    }

    private fun parse_do_catch(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let _dk: u32 = AstArena.bump(tokens, mut st)
        let try_blk: u32 = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
        var err_tok: u32 = 0
        var catch_blk: u32 = 0
        if AstArena.tok_is_word(src, AstArena.cur(tokens, st), 0x6863746163, len: 5) {
            let _ck: u32 = AstArena.bump(tokens, mut st)
            if tok_kind(AstArena.cur(tokens, st)) == 25 { err_tok = AstArena.bump(tokens, mut st) +% 1 }
            catch_blk = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
        }
        AstArena.alloc(
            mut ast, mut st, kind: AstKind.do_catch_stmt(), aux: 0, tok: err_tok, a: try_blk, b: catch_blk
        )
    }

    private fun parse_kw_stmt(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>,
        _ t: u64
    ) -> u32 {
        if AstArena.tok_is_word(src, t, 0x6B61657262, len: 5) {
            return AstArena.alloc(mut ast, mut st, kind: AstKind.break_stmt(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0)
        }
        if AstArena.tok_is_word(src, t, 0x65756E69746E6F63, len: 8) {
            return AstArena.alloc(mut ast, mut st, kind: AstKind.continue_stmt(), aux: 0, tok: AstArena.bump(tokens, mut st), a: 0, b: 0)
        }
        if AstArena.tok_is_word(src, t, 0x776F726874, len: 5) {
            let tt: u32 = AstArena.bump(tokens, mut st)
            let val: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.throw_stmt(), aux: 0, tok: tt, a: val, b: 0)
        }
        if AstArena.tok_is_word(src, t, 0x6F64, len: 2) && tok_kind(AstArena.peek(tokens, st, 1)) == 33 {
            return AstStmtParser.parse_do_catch(src, tokens, mut ast, mut extra, mut st)
        }
        0
    }

    private fun parse_stmt(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let t: u64 = AstArena.cur(tokens, st)
        let k: u8 = tok_kind(t)
        switch k {
            case 11 { return AstStmtParser.parse_let_or_var(src, tokens, mut ast, mut extra, mut st, is_var: false) }
            case 12 { return AstStmtParser.parse_let_or_var(src, tokens, mut ast, mut extra, mut st, is_var: true) }
            case 14 { return AstStmtParser.parse_if(src, tokens, mut ast, mut extra, mut st) }
            case 9  { return AstStmtParser.parse_switch(src, tokens, mut ast, mut extra, mut st) }
            case 16 { return AstStmtParser.parse_for(src, tokens, mut ast, mut extra, mut st) }
            case 17 { return AstStmtParser.parse_return(src, tokens, mut ast, mut extra, mut st) }
            case 18 {
                let dt: u32 = AstArena.bump(tokens, mut st)
                let body: u32 = AstStmtParser.parse_block(src, tokens, mut ast, mut extra, mut st)
                return AstArena.alloc(mut ast, mut st, kind: AstKind.defer_stmt(), aux: 0, tok: dt, a: body, b: 0)
            }
            default {}
        }
        let kw_s: u32 = AstStmtParser.parse_kw_stmt(src, tokens, mut ast, mut extra, mut st, t)
        if kw_s != 0 { return kw_s }
        let lhs: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
        let ak: u8 = tok_kind(AstArena.cur(tokens, st))
        if AstStmtParser.is_assign_kind(ak) {
            let op_tok: u32 = AstArena.bump(tokens, mut st)
            let rhs: u32 = AstExprParser.parse_expr(src, tokens, mut ast, mut extra, mut st)
            return AstArena.alloc(mut ast, mut st, kind: AstKind.assign_stmt(), aux: ak as u32, tok: op_tok, a: lhs, b: rhs)
        }
        AstArena.alloc(mut ast, mut st, kind: AstKind.expr_stmt(), aux: 0, tok: 0, a: lhs, b: 0)
    }

    /// Parses a `{ stmt* }` block into an `AstKind.block()` node.
    pub fun parse_block(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut ast: Span<u32>,
        mut extra: Span<u32>,
        mut st: Span<u32>
    ) -> u32 {
        let lb_tok: u32 = AstArena.bump(tokens, mut st)
        var stmts: Span<u32> = StackBuf.alloc_u32(128)
        var n: usize = 0
        for tok_kind(AstArena.cur(tokens, st)) != 34 && tok_kind(AstArena.cur(tokens, st)) != 0 limit 256 {
            AstStmtParser.skip_semis(tokens, mut st)
            if tok_kind(AstArena.cur(tokens, st)) == 34 || tok_kind(AstArena.cur(tokens, st)) == 0 { break }
            let before: u32 = st[0]
            let s: u32 = AstStmtParser.parse_stmt(src, tokens, mut ast, mut extra, mut st)
            if n < stmts.count && s != 0 { stmts[n] = s; n = n +% 1 }
            AstStmtParser.skip_semis(tokens, mut st)
            if st[0] == before { let _adv: u32 = AstArena.bump(tokens, mut st) }
        }
        if tok_kind(AstArena.cur(tokens, st)) == 34 { let _rb: u32 = AstArena.bump(tokens, mut st) }
        let off: u32 = AstArena.commit_list(mut extra, mut st, stmts, count: n)
        AstArena.alloc(mut ast, mut st, kind: AstKind.block(), aux: n as u32, tok: lb_tok, a: off, b: n as u32)
    }
}
