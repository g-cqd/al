mod al.bootstrap.ir.lower_ast

/// Self-hosted frontend-to-SSA-IR lowering pass (`AstToSsaIR`) in pure `al`.
///
/// Lowers a tokenized `.al` function (`let`/`var` bindings, integer literals, local variable
/// references, binary arithmetic/bitwise expressions, and `return`/trailing result) directly
/// into packed `SsaIR` instructions ready for `al_ir_fold_stream`, `al_ir_alloc_regs`, and
/// all three pure-`al` backends (`al_ir_emit_arm64`, `al_ir_emit_wasm`, `al_ir_emit_llvm`).
pub struct AstToSsaIR {
    /// Maps an `al` binary operator token kind (`+`, `-`, `*`, `^`, `&`, `|`, `==`, `<`, `>`, `!=`, `<=`)
    /// to its `SsaIR` opcode (`2..7`, `10..12`, `14..15`), or `0` if not a supported binary operator.
    pub fun token_to_ssa_op(_ kind: u8) -> u8
    spec {
        effects no_alloc, no_recursion
        ensures result <= 15
    } {
        switch kind {
            case 52, 57 { 2 }  // + / +%
            case 53, 58 { 3 }  // - / -%
            case 54, 59 { 4 }  // * / *%
            case 69     { 5 }  // ^
            case 65     { 6 }  // &
            case 67     { 7 }  // |
            case 48     { 10 } // ==
            case 45     { 11 } // <
            case 46     { 12 } // >
            case 49     { 14 } // !=
            case 50     { 15 } // <=
            default     { 0 }
        }
    }

    private fun hash_tok(_ src: Span<u8>, _ tok: u64) -> u64 {
        let off: usize = tok_off(tok)
        let len: usize = tok_len(tok)
        var h: u64 = 14695981039346656037
        for i in 0..len {
            if off + i < src.count {
                h = (h ^ (src[off + i] as u64)) *% 1099511628211
            }
        }
        h
    }

    private fun parse_dec(_ src: Span<u8>, _ tok: u64) -> u32 {
        let off: usize = tok_off(tok)
        let len: usize = tok_len(tok)
        var acc: u32 = 0
        for i in 0..len {
            if off + i < src.count {
                let b: u8 = src[off + i]
                if b >= 48 && b <= 57 {
                    acc = acc *% 10 +% ((b - 48) as u32)
                }
            }
        }
        acc & 0xFFFFF
    }

    private fun lookup_sym(_ key: u64, _ sym_keys: Span<u64>, _ sym_regs: Span<u32>, sym_n: usize) -> u32 {
        for i in 0..sym_n {
            if i < sym_keys.count && i < sym_regs.count && sym_keys[i] == key {
                return sym_regs[i]
            }
        }
        0xFFFF
    }

    private fun find_first_body(_ src: Span<u8>, _ tokens: Span<u64>) -> usize {
        let n: usize = tokens.count
        for i in 0..n {
            if tok_kind(tokens[i]) == 4 {
                var j: usize = i + 2
                if j < n && tok_kind(tokens[j]) == 35 {
                    j = ModuleChecker.skip_balanced(tokens, start: j, open_k: 35, close_k: 36)
                }
                j = ModuleChecker.find_fun_spec_or_body(src, tokens, from: j)
                if j < n && is_word(src, tokens[j], expected: 0x63657073, expected_len: 4) && j + 1 < n {
                    j = ModuleChecker.skip_balanced(tokens, start: j + 1, open_k: 33, close_k: 34)
                }
                if j < n && tok_kind(tokens[j]) == 33 { return j }
            }
        }
        n
    }

    private fun emit_atom(
        _ src: Span<u8>,
        _ tok: u64,
        _ sym_keys: Span<u64>,
        _ sym_regs: Span<u32>,
        sym_n: usize,
        mut state: Span<u32>,
        mut out_insts: Span<u64>
    ) -> u32 {
        let k: u8 = tok_kind(tok)
        if k == 25 {
            let found: u32 = AstToSsaIR.lookup_sym(AstToSsaIR.hash_tok(src, tok), sym_keys, sym_regs, sym_n: sym_n)
            if found != 0xFFFF { return found }
        }
        let val: u32 = k == 26 ? AstToSsaIR.parse_dec(src, tok) : (k == 23 ? 1 : 0)
        let vreg: u32 = state[1]
        let cnt: usize = state[0] as usize
        if cnt < out_insts.count && vreg < 4096 {
            out_insts[cnt] = SsaIR.pack(1, dst: vreg, lhs: 0, rhs: 0, imm20: val)
            state[0] = (cnt + 1) as u32
            state[1] = vreg + 1
        }
        vreg
    }

    private fun emit_select(
        cond_reg: u32,
        then_reg: u32,
        else_reg: u32,
        mut state: Span<u32>,
        mut out_insts: Span<u64>
    ) -> u32 {
        let dst: u32 = state[1]
        let cnt: usize = state[0] as usize
        if cnt < out_insts.count && dst < 4096 && then_reg < 4096 && else_reg < 4096 && cond_reg < 4096 {
            out_insts[cnt] = SsaIR.pack(13, dst: dst, lhs: then_reg, rhs: else_reg, imm20: cond_reg)
            state[0] = (cnt + 1) as u32
            state[1] = dst + 1
            return dst
        }
        then_reg
    }

    private fun lower_bin_expr(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at pos: usize,
        limit_idx: usize,
        _ sym_keys: Span<u64>,
        _ sym_regs: Span<u32>,
        sym_n: usize,
        mut state: Span<u32>,
        mut out_insts: Span<u64>
    ) -> u32 {
        if pos >= limit_idx { return 0 }
        var acc: u32 = AstToSsaIR.emit_atom(src, tokens[pos], sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts)
        var cur: usize = pos + 1
        for cur + 1 < limit_idx limit limit_idx - cur {
            let op: u8 = AstToSsaIR.token_to_ssa_op(tok_kind(tokens[cur]))
            if op == 0 {
                state[2] = cur as u32
                return acc
            }
            let rhs: u32 = AstToSsaIR.emit_atom(
                src, tokens[cur + 1], sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts
            )
            let dst: u32 = state[1]
            let cnt: usize = state[0] as usize
            if cnt < out_insts.count && dst < 4096 && acc < 4096 && rhs < 4096 {
                out_insts[cnt] = SsaIR.pack(op, dst: dst, lhs: acc, rhs: rhs, imm20: 0)
                state[0] = (cnt + 1) as u32
                state[1] = dst + 1
                acc = dst
            }
            cur += 2
        }
        state[2] = cur as u32
        acc
    }

    private fun lower_if_expr(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at pos: usize,
        limit_idx: usize,
        _ sym_keys: Span<u64>,
        _ sym_regs: Span<u32>,
        sym_n: usize,
        mut state: Span<u32>,
        mut out_insts: Span<u64>
    ) -> u32 {
        let cond_reg: u32 = AstToSsaIR.lower_bin_expr(
            src, tokens, at: pos + 1, limit_idx: limit_idx, sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts
        )
        let t_open: usize = state[2] as usize
        if t_open >= limit_idx || tok_kind(tokens[t_open]) != 33 { return cond_reg }
        let t_end: usize = ModuleChecker.skip_balanced(tokens, start: t_open, open_k: 33, close_k: 34)
        let t_lim: usize = t_end > 0 ? t_end - 1 : 0
        let then_reg: u32 = AstToSsaIR.lower_bin_expr(
            src, tokens, at: t_open + 1, limit_idx: t_lim, sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts
        )
        if t_end + 1 >= limit_idx || tok_kind(tokens[t_end]) != 15 || tok_kind(tokens[t_end + 1]) != 33 {
            state[2] = t_end as u32
            return then_reg
        }
        let e_open: usize = t_end + 1
        let e_end: usize = ModuleChecker.skip_balanced(tokens, start: e_open, open_k: 33, close_k: 34)
        let e_lim: usize = e_end > 0 ? e_end - 1 : 0
        let else_reg: u32 = AstToSsaIR.lower_bin_expr(
            src, tokens, at: e_open + 1, limit_idx: e_lim, sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts
        )
        state[2] = e_end as u32
        AstToSsaIR.emit_select(cond_reg: cond_reg, then_reg: then_reg, else_reg: else_reg, mut state, mut out_insts)
    }

    private fun lower_expr(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at pos: usize,
        limit_idx: usize,
        _ sym_keys: Span<u64>,
        _ sym_regs: Span<u32>,
        sym_n: usize,
        mut state: Span<u32>,
        mut out_insts: Span<u64>
    ) -> u32 {
        if pos >= limit_idx { return 0 }
        if tok_kind(tokens[pos]) == 14 {
            return AstToSsaIR.lower_if_expr(
                src, tokens, at: pos, limit_idx: limit_idx, sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts
            )
        }
        let cond_reg: u32 = AstToSsaIR.lower_bin_expr(
            src, tokens, at: pos, limit_idx: limit_idx, sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts
        )
        let qpos: usize = state[2] as usize
        if qpos + 2 < limit_idx && tok_kind(tokens[qpos]) == 44 {
            let then_reg: u32 = AstToSsaIR.lower_bin_expr(
                src, tokens, at: qpos + 1, limit_idx: limit_idx, sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts
            )
            let cpos: usize = state[2] as usize
            if cpos + 1 < limit_idx && tok_kind(tokens[cpos]) == 41 {
                let else_reg: u32 = AstToSsaIR.lower_bin_expr(
                    src, tokens, at: cpos + 1, limit_idx: limit_idx, sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts
                )
                return AstToSsaIR.emit_select(
                    cond_reg: cond_reg, then_reg: then_reg, else_reg: else_reg, mut state, mut out_insts
                )
            }
        }
        cond_reg
    }

    private fun skip_to_eq(_ tokens: Span<u64>, from start: usize, end: usize) -> usize {
        var i: usize = start
        for i < end limit end - i {
            if tok_kind(tokens[i]) == 47 { return i }
            i += 1
        }
        end
    }

    private fun lower_let_stmt(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at i: usize,
        end: usize,
        mut sym_keys: Span<u64>,
        mut sym_regs: Span<u32>,
        mut state: Span<u32>,
        mut out_insts: Span<u64>
    ) -> usize {
        if i + 2 >= end { return end }
        let name_key: u64 = AstToSsaIR.hash_tok(src, tokens[i + 1])
        let eq_pos: usize = AstToSsaIR.skip_to_eq(tokens, from: i + 2, end: end)
        if eq_pos + 1 >= end { return end }
        let sym_n: usize = state[3] as usize
        let reg: u32 = AstToSsaIR.lower_expr(
            src, tokens, at: eq_pos + 1, limit_idx: end, sym_keys, sym_regs, sym_n: sym_n, mut state, mut out_insts
        )
        if sym_n < sym_keys.count && sym_n < sym_regs.count {
            sym_keys[sym_n] = name_key
            sym_regs[sym_n] = reg
            state[3] = (sym_n + 1) as u32
        }
        state[2] as usize
    }

    /// Lowers the first function in tokenized `.al` source into packed `SsaIR` instructions.
    /// `state` is a 4-element scratch `Span<u32>` (`[inst_count, next_vreg, cursor, sym_count]`).
    /// Returns the number of `SsaIR` instructions written to `out_insts`.
    pub fun lower_first_fun(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        mut sym_keys: Span<u64>,
        mut sym_regs: Span<u32>,
        mut state: Span<u32>,
        mut out_insts: Span<u64>
    ) -> usize {
        if state.count < 4 { return 0 }
        state[0] = 0; state[1] = 0; state[2] = 0; state[3] = 0
        let bstart: usize = AstToSsaIR.find_first_body(src, tokens)
        if bstart >= tokens.count { return 0 }
        let bend: usize = ModuleChecker.skip_balanced(tokens, start: bstart, open_k: 33, close_k: 34)
        let lim: usize = bend > 0 ? bend - 1 : 0
        var i: usize = bstart + 1
        var last_reg: u32 = 0
        for i < lim limit lim - i {
            let k: u8 = tok_kind(tokens[i])
            if k == 40 { i += 1; continue }
            if k == 11 || k == 12 {
                i = AstToSsaIR.lower_let_stmt(src, tokens, at: i, end: lim, mut sym_keys, mut sym_regs, mut state, mut out_insts)
                continue
            }
            let expr_pos: usize = k == 17 ? i + 1 : i
            last_reg = AstToSsaIR.lower_expr(
                src, tokens, at: expr_pos, limit_idx: lim, sym_keys, sym_regs, sym_n: state[3] as usize, mut state, mut out_insts
            )
            i = state[2] as usize
            if k == 17 { break }
        }
        let cnt: usize = state[0] as usize
        if cnt < out_insts.count && last_reg < 4096 {
            out_insts[cnt] = SsaIR.pack(9, dst: 0, lhs: last_reg, rhs: 0, imm20: 0)
            state[0] = (cnt + 1) as u32
        }
        state[0] as usize
    }
}

/// Top-level C-ABI bootstrap entry point: lower tokenized `.al` function directly into packed `SsaIR`.
pub fun al_lower_fn_to_ir(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    mut sym_keys: Span<u64>,
    mut sym_regs: Span<u32>,
    mut state: Span<u32>,
    mut out_insts: Span<u64>
) -> usize {
    AstToSsaIR.lower_first_fun(src, tokens, mut sym_keys, mut sym_regs, mut state, mut out_insts)
}
