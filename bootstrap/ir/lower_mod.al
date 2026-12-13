/// Pure-`al` multi-function module-to-`SsaIR` frontend lowering (Track 2 B3).
///
/// Lowers a multi-function `.al` module (`fun name(p0: i64, p1: i64) -> i64 { ... }`, `let`/`var`,
/// binary ops, and direct inter-function calls `helper(a, b)`) into one flat packed `SsaIR` stream:
/// - `16` = `FN_BEGIN` (`dst = fn_id`, `lhs = param_count`)
/// - `17` = `PARAM`    (`dst = vreg`, `lhs = param_index`)
/// - `18` = `CALL`     (`dst = vreg`, `lhs = arg0_reg`, `rhs = arg1_reg`, `imm20 = callee_id | (argc << 16)`)
mod bootstrap.ir.lower_mod

use bootstrap.lexer.token
use bootstrap.checker.check
use bootstrap.ir.ssa_ir
use bootstrap.ir.lower_ast

/// Multi-function pure-`al` source-to-`SsaIR` lowering engine.
pub struct ModToSsaIR {
    /// Encodes a `CALL` immediate packing `callee_id` (low 16 bits) and `argc` (bits 16..19).
    pub fun pack_call_imm(callee_id: u32, argc: u32) -> u32
    spec {
        effects no_alloc, no_recursion
        requires callee_id < 65_536 && argc <= 2
        ensures  (result & 0xFFFF) == callee_id
        ensures  ((result >> 16) & 0xF) == argc
    } {
        (callee_id & 0xFFFF) | ((argc & 0xF) << 16)
    }

    private fun lookup_fn(_ fn_keys: Span<u64>, fn_n: usize, _ key: u64) -> u32 {
        let hi: usize = fn_n <= fn_keys.count ? fn_n : fn_keys.count
        for i in 0..hi {
            if fn_keys[i] == key { return i as u32 }
        }
        0xFFFF
    }

    private fun lookup_sym(_ sym_keys: Span<u64>, _ sym_regs: Span<u32>, sym_n: usize, _ key: u64) -> u32 {
        let hi: usize = sym_n <= sym_keys.count && sym_n <= sym_regs.count ? sym_n : 0
        var found: u32 = 0xFFFF
        for i in 0..hi {
            if sym_keys[i] == key { found = sym_regs[i] }
        }
        found
    }

    private fun push_inst(mut out: Span<u64>, mut state: Span<u32>, _ word: u64) {
        let cnt: usize = state[0] as usize
        if cnt < out.count {
            out[cnt] = word
            state[0] = (cnt + 1) as u32
        }
    }

    private fun parse_dec(_ src: Span<u8>, _ tok: u64) -> u32 {
        let off: usize = tok_off(tok)
        let len: usize = tok_len(tok)
        var acc: u32 = 0
        for i in 0..len {
            if off + i < src.count {
                let b: u8 = src[off + i]
                if b >= 48 && b <= 57 { acc = (acc *% 10) +% ((b - 48) as u32) }
            }
        }
        acc & 0xFFFFF
    }

    private fun lower_atom(
        _ src: Span<u8>, _ tokens: Span<u64>, at pos: usize, lim: usize,
        _ fn_keys: Span<u64>, fn_n: usize, _ sym_keys: Span<u64>, _ sym_regs: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        if pos >= lim { state[2] = pos as u32; return 0 }
        let tok: u64 = tokens[pos]
        let k: u8 = tok_kind(tok)
        if k == 25 && pos + 2 < lim && tok_kind(tokens[pos + 1]) == 35 {
            let cid: u32 = ModToSsaIR.lookup_fn(fn_keys, fn_n: fn_n, AstToSsaIR.hash_tok(src, tok))
            if cid < 65_535 {
                return ModToSsaIR.lower_call(
                    src, tokens, at: pos + 2, lim: lim, callee_id: cid, fn_keys, fn_n: fn_n, sym_keys, sym_regs, mut state, mut out
                )
            }
        }
        if k == 25 {
            let sym: u32 = ModToSsaIR.lookup_sym(sym_keys, sym_regs, sym_n: state[3] as usize, AstToSsaIR.hash_tok(src, tok))
            state[2] = (pos + 1) as u32
            if sym < 4096 { return sym }
        }
        let val: u32 = k == 26 ? ModToSsaIR.parse_dec(src, tok) : (k == 23 ? 1 : 0)
        let vreg: u32 = state[1]
        if vreg < 4096 {
            ModToSsaIR.push_inst(mut out, mut state, SsaIR.pack(1, dst: vreg, lhs: 0, rhs: 0, imm20: val))
            state[1] = vreg + 1
        }
        state[2] = (pos + 1) as u32
        vreg
    }

    private fun lower_call(
        _ src: Span<u8>, _ tokens: Span<u64>, at arg_start: usize, lim: usize, callee_id: u32,
        _ fn_keys: Span<u64>, fn_n: usize, _ sym_keys: Span<u64>, _ sym_regs: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        var cur: usize = arg_start
        var a0: u32 = 0; var a1: u32 = 0; var argc: u32 = 0
        if cur < lim && tok_kind(tokens[cur]) != 36 {
            a0 = ModToSsaIR.lower_expr(src, tokens, at: cur, lim: lim, fn_keys, fn_n: fn_n, sym_keys, sym_regs, mut state, mut out)
            argc = 1; cur = state[2] as usize
            if cur < lim && tok_kind(tokens[cur]) == 39 {
                a1 = ModToSsaIR.lower_expr(src, tokens, at: cur + 1, lim: lim, fn_keys, fn_n: fn_n, sym_keys, sym_regs, mut state, mut out)
                argc = 2; cur = state[2] as usize
            }
        }
        if cur < lim && tok_kind(tokens[cur]) == 36 { cur += 1 }
        let dst: u32 = state[1]
        if dst < 4096 && a0 < 4096 && a1 < 4096 {
            let imm: u32 = ModToSsaIR.pack_call_imm(callee_id: callee_id, argc: argc)
            ModToSsaIR.push_inst(mut out, mut state, SsaIR.pack(18, dst: dst, lhs: a0, rhs: a1, imm20: imm))
            state[1] = dst + 1
        }
        state[2] = cur as u32
        dst
    }

    private fun lower_expr(
        _ src: Span<u8>, _ tokens: Span<u64>, at pos: usize, lim: usize,
        _ fn_keys: Span<u64>, fn_n: usize, _ sym_keys: Span<u64>, _ sym_regs: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        var acc: u32 = ModToSsaIR.lower_atom(src, tokens, at: pos, lim: lim, fn_keys, fn_n: fn_n, sym_keys, sym_regs, mut state, mut out)
        var cur: usize = state[2] as usize
        for cur + 1 < lim limit lim - cur {
            let op: u8 = AstToSsaIR.token_to_ssa_op(tok_kind(tokens[cur]))
            if op == 0 { state[2] = cur as u32; return acc }
            let rhs: u32 = ModToSsaIR.lower_atom(src, tokens, at: cur + 1, lim: lim, fn_keys, fn_n: fn_n, sym_keys, sym_regs, mut state, mut out)
            cur = state[2] as usize
            let dst: u32 = state[1]
            if dst < 4096 && acc < 4096 && rhs < 4096 {
                ModToSsaIR.push_inst(mut out, mut state, SsaIR.pack(op, dst: dst, lhs: acc, rhs: rhs, imm20: 0))
                state[1] = dst + 1; acc = dst
            }
        }
        state[2] = cur as u32
        acc
    }

    private fun parse_params(
        _ src: Span<u8>, _ tokens: Span<u64>, lparen: usize, rparen: usize,
        mut sym_keys: Span<u64>, mut sym_regs: Span<u32>, mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        var argc: u32 = 0
        var i: usize = lparen + 1
        for i < rparen limit rparen - i {
            if tok_kind(tokens[i]) == 25 && i + 1 < rparen && tok_kind(tokens[i + 1]) == 41 {
                let vreg: u32 = state[1]; let sn: usize = state[3] as usize
                if vreg < 4096 && argc < 4096 && sn < sym_keys.count && sn < sym_regs.count {
                    ModToSsaIR.push_inst(mut out, mut state, SsaIR.pack(17, dst: vreg, lhs: argc, rhs: 0, imm20: 0))
                    sym_keys[sn] = AstToSsaIR.hash_tok(src, tokens[i]); sym_regs[sn] = vreg
                    state[1] = vreg + 1; state[3] = (sn + 1) as u32; argc += 1
                }
            }
            i += 1
        }
        argc
    }

    private fun find_tok(_ tokens: Span<u64>, from start: usize, end: usize, kind: u8) -> usize {
        var i: usize = start
        for i < end limit end - i {
            if tok_kind(tokens[i]) == kind { return i }
            i += 1
        }
        end
    }

    private fun lower_let_in_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, at i: usize, end: usize,
        _ fn_keys: Span<u64>, fn_n: usize, mut sym_keys: Span<u64>, mut sym_regs: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        let eqp: usize = ModToSsaIR.find_tok(tokens, from: i + 2, end: end, kind: 47)
        if eqp + 1 >= end { state[2] = end as u32; return 0 }
        let nk: u64 = AstToSsaIR.hash_tok(src, tokens[i + 1])
        let r: u32 = ModToSsaIR.lower_expr(src, tokens, at: eqp + 1, lim: end, fn_keys, fn_n: fn_n, sym_keys, sym_regs, mut state, mut out)
        let sn: usize = state[3] as usize
        if sn < sym_keys.count && sn < sym_regs.count {
            sym_keys[sn] = nk; sym_regs[sn] = r; state[3] = (sn + 1) as u32
        }
        r
    }

    private fun lower_fn_body(
        _ src: Span<u8>, _ tokens: Span<u64>, from start: usize, end: usize,
        _ fn_keys: Span<u64>, fn_n: usize, mut sym_keys: Span<u64>, mut sym_regs: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> u32 {
        var last_reg: u32 = 0
        var i: usize = start
        for i < end limit end - i {
            let k: u8 = tok_kind(tokens[i])
            if k == 11 || k == 12 {
                last_reg = ModToSsaIR.lower_let_in_fn(src, tokens, at: i, end: end, fn_keys, fn_n: fn_n, mut sym_keys, mut sym_regs, mut state, mut out)
                i = state[2] as usize
            } else if k == 13 || k == 25 || k == 26 {
                let sp: usize = k == 13 ? i + 1 : i
                last_reg = ModToSsaIR.lower_expr(src, tokens, at: sp, lim: end, fn_keys, fn_n: fn_n, sym_keys, sym_regs, mut state, mut out)
                i = state[2] as usize
            } else { i += 1 }
        }
        last_reg
    }

    private fun lower_one_fn(
        _ src: Span<u8>, _ tokens: Span<u64>, fn_kw_pos: usize, fn_id: u32,
        _ fn_keys: Span<u64>, fn_n: usize, mut sym_keys: Span<u64>, mut sym_regs: Span<u32>,
        mut state: Span<u32>, mut out: Span<u64>
    ) -> usize {
        let n: usize = tokens.count
        let lp: usize = ModToSsaIR.find_tok(tokens, from: fn_kw_pos + 1, end: n, kind: 35)
        if lp >= n { return n }
        let rp_after: usize = ModuleChecker.skip_balanced(tokens, start: lp, open_k: 35, close_k: 36)
        let lb: usize = ModToSsaIR.find_tok(tokens, from: rp_after, end: n, kind: 33)
        if lb >= n { return n }
        let rb_after: usize = ModuleChecker.skip_balanced(tokens, start: lb, open_k: 33, close_k: 34)
        let end: usize = rb_after > 0 ? rb_after - 1 : lb
        let rp: usize = rp_after > 0 ? rp_after - 1 : lp

        let begin_idx: usize = state[0] as usize
        state[1] = 0; state[3] = 0
        ModToSsaIR.push_inst(mut out, mut state, SsaIR.pack(16, dst: fn_id, lhs: 0, rhs: 0, imm20: 0))
        let argc: u32 = ModToSsaIR.parse_params(src, tokens, lparen: lp, rparen: rp, mut sym_keys, mut sym_regs, mut state, mut out)
        if begin_idx < out.count { out[begin_idx] = SsaIR.pack(16, dst: fn_id, lhs: argc, rhs: 0, imm20: 0) }

        let last_reg: u32 = ModToSsaIR.lower_fn_body(
            src, tokens, from: lb + 1, end: end, fn_keys, fn_n: fn_n, mut sym_keys, mut sym_regs, mut state, mut out
        )
        if last_reg < 4096 { ModToSsaIR.push_inst(mut out, mut state, SsaIR.pack(9, dst: 0, lhs: last_reg, rhs: 0, imm20: 0)) }
        rb_after
    }

    /// Lowers all functions in a tokenized `.al` module into one packed multi-function `SsaIR` stream.
    pub fun lower_module(
        _ src: Span<u8>, _ tokens: Span<u64>, mut fn_keys: Span<u64>,
        mut sym_keys: Span<u64>, mut sym_regs: Span<u32>, mut state: Span<u32>, mut out: Span<u64>
    ) -> usize {
        if state.count < 4 { return 0 }
        state[0] = 0; state[1] = 0; state[2] = 0; state[3] = 0
        var fn_n: usize = 0
        for i in 0..tokens.count {
            if tok_kind(tokens[i]) == 4 && i + 1 < tokens.count && tok_kind(tokens[i + 1]) == 25 {
                if fn_n < fn_keys.count { fn_keys[fn_n] = AstToSsaIR.hash_tok(src, tokens[i + 1]); fn_n += 1 }
            }
        }
        var cur: usize = 0; var fn_id: u32 = 0
        for cur < tokens.count && (fn_id as usize) < fn_n limit tokens.count - cur {
            if tok_kind(tokens[cur]) == 4 {
                cur = ModToSsaIR.lower_one_fn(
                    src, tokens, fn_kw_pos: cur, fn_id: fn_id, fn_keys, fn_n: fn_n, mut sym_keys, mut sym_regs, mut state, mut out
                )
                fn_id += 1
            } else { cur += 1 }
        }
        state[0] as usize
    }
}

/// Exported pure-`al` C-ABI multi-function lowering entrypoint compiled into `CAlBootstrap`.
pub fun al_lower_module_to_ir(
    _ src: Span<u8>, _ tokens: Span<u64>, mut fn_keys: Span<u64>,
    mut sym_keys: Span<u64>, mut sym_regs: Span<u32>, mut state: Span<u32>, mut out: Span<u64>
) -> usize {
    ModToSsaIR.lower_module(src, tokens, mut fn_keys, mut sym_keys, mut sym_regs, mut state, mut out)
}
