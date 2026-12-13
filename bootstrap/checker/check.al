mod al.bootstrap.checker

/// Self-hosted Stage-1 static safety & policy auditor scoped on `ModuleChecker`.
pub struct ModuleChecker {
    /// Exact 10-byte matcher for `declassify`.
    pub fun is_word_declassify(_ src: Span<u8>, _ tok: u64) -> bool {
        if tok_kind(tok) != 25 || tok_len(tok) != 10 { return false }
        let off: usize = tok_off(tok)
        if off + 10 > src.count { return false }
        var p8: u64 = 0
        for k in 0..8 { p8 = p8 | ((src[off + k] as u64) << ((k as u64) * 8)) }
        p8 == 0x697373616c636564 && src[off + 8] == 0x66 && src[off + 9] == 0x79
    }

    /// Returns `true` if `tok` names a built-in linear type (`Arena` or `Socket`).
    pub fun is_linear_type_name(_ src: Span<u8>, _ tok: u64) -> bool {
        is_word(src, tok, expected: 0x616e657241, expected_len: 5)
        || is_word(src, tok, expected: 0x74656b636f53, expected_len: 6)
    }

    /// Returns `true` if `tok` names a `Free`-only container (`Arena` or `Shared`).
    pub fun is_free_container_name(_ src: Span<u8>, _ tok: u64) -> bool {
        is_word(src, tok, expected: 0x616e657241, expected_len: 5)
        || is_word(src, tok, expected: 0x646572616853, expected_len: 6)
    }

    /// Skips balanced delimiter pairs (`<...>`, `(...)`, `{...}`) starting at `start`.
    pub fun skip_balanced(_ tokens: Span<u64>, start: usize, open_k: u8, close_k: u8) -> usize {
        let n: usize = tokens.count
        if start >= n || tok_kind(tokens[start]) != open_k { return start }
        var i: usize = start + 1
        var depth: usize = 1
        for i < n && depth > 0 limit n - i {
            let k: u8 = tok_kind(tokens[i])
            if k == open_k { depth += 1 } else if k == close_k { depth -= 1 }
            i += 1
        }
        i
    }

    /// Scans a `spec { ... }` body for `unsafe` (forbidden in `sealed`) and `div`.
    pub fun audit_spec_effects(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at brace_pos: usize,
        policy: u64,
        mut div_flag: Span<u8>,
    ) -> u64 {
        let end: usize = ModuleChecker.skip_balanced(tokens, start: brace_pos, open_k: 33, close_k: 34)
        for s in (brace_pos + 1)..end {
            if policy == 3 && is_word(src, tokens[s], expected: 0x656661736e75, expected_len: 6) { return 2 }
            if is_word(src, tokens[s], expected: 0x766964, expected_len: 3) { div_flag[3] = 1 }
        }
        0
    }

    private fun is_decl_boundary(_ k: u8) -> bool {
        k == 34 || (k >= 3 && k <= 7)
    }

    /// Advances past generics, parameter list, and return type to reach `spec` or `{`.
    pub fun find_fun_spec_or_body(_ src: Span<u8>, _ tokens: Span<u64>, from start: usize) -> usize {
        let n: usize = tokens.count
        var j: usize = start
        if j < n && tok_kind(tokens[j]) == 45 {
            j = ModuleChecker.skip_balanced(tokens, start: j, open_k: 45, close_k: 46)
        }
        if j < n && tok_kind(tokens[j]) == 35 {
            j = ModuleChecker.skip_balanced(tokens, start: j, open_k: 35, close_k: 36)
        }
        for j < n && tok_kind(tokens[j]) != 33 && !is_word(src, tokens[j], expected: 0x63657073, expected_len: 4) limit n - j {
            if ModuleChecker.is_decl_boundary(tok_kind(tokens[j])) { return n }
            j += 1
        }
        j
    }

    /// Audits one top-level `pub fun` signature (`1` = missing spec, `2` = unsafe in sealed, `3` = generic seam).
    pub fun audit_pub_fun(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at pos: usize,
        policy: u64,
        is_seam: u64,
        mut div_flag: Span<u8>,
    ) -> u64 {
        let n: usize = tokens.count
        if is_seam != 0 && pos + 3 < n && tok_kind(tokens[pos + 3]) == 45 { return 3 }
        let j: usize = ModuleChecker.find_fun_spec_or_body(src, tokens, from: pos + 3)
        let has_spec: bool = j < n && is_word(src, tokens[j], expected: 0x63657073, expected_len: 4)
        if policy >= 2 && !has_spec { return 1 }
        if has_spec && j + 1 < n && tok_kind(tokens[j + 1]) == 33 {
            return ModuleChecker.audit_spec_effects(src, tokens, at: j + 1, policy: policy, mut div_flag)
        }
        0
    }

    /// Returns `true` if the `for` loop at `pos` is a bounded range or carries a `limit` clause.
    pub fun has_loop_limit(_ src: Span<u8>, _ tokens: Span<u64>, at pos: usize) -> bool {
        let n: usize = tokens.count
        if pos + 2 < n && tok_kind(tokens[pos + 1]) == 25 && tok_kind(tokens[pos + 2]) == 20 { return true }
        var j: usize = pos + 1
        for j < n && tok_kind(tokens[j]) != 33 limit n - j {
            if is_word(src, tokens[j], expected: 0x74696d696c, expected_len: 5) { return true }
            j += 1
        }
        false
    }

    /// Checks token-level safety rules (`4` = Linear in Arena/Shared, `5` = runtime `reflect.declassify`).
    pub fun check_token_safety(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, in_spec: bool) -> u64 {
        let n: usize = tokens.count
        let t: u64 = tokens[i]
        if ModuleChecker.is_free_container_name(src, t) && i + 2 < n && tok_kind(tokens[i + 1]) == 45 {
            if ModuleChecker.is_linear_type_name(src, tokens[i + 2]) { return 4 }
        }
        if !in_spec && is_word(src, t, expected: 0x7463656c666572, expected_len: 7) && i + 2 < n {
            if tok_kind(tokens[i + 1]) == 42 && ModuleChecker.is_word_declassify(src, tokens[i + 2]) { return 5 }
        }
        0
    }

    /// Marks `state[1] = 1` when entering a `spec { ... }` block.
    pub fun enter_spec_if_needed(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, mut state: Span<u8>) {
        if is_word(src, tokens[i], expected: 0x63657073, expected_len: 4)
            && i + 1 < tokens.count && tok_kind(tokens[i + 1]) == 33
        {
            state[1] = 1
            state[2] = state[0] + 1
        }
    }

    /// Audits one token at `i` inside `ModuleChecker.check`.
    pub fun check_step(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at i: usize,
        _ meta: Span<u64>,
        mut state: Span<u8>,
    ) -> u64 {
        let k: u8 = tok_kind(tokens[i])
        let err: u64 = ModuleChecker.check_token_safety(src, tokens, at: i, in_spec: state[1] != 0)
        if err != 0 { return err }
        if state[0] == 0 && k == 3 && i + 1 < tokens.count && tok_kind(tokens[i + 1]) == 4 {
            let fn_err: u64 = ModuleChecker.audit_pub_fun(
                src,
                tokens,
                at: i,
                policy: meta[0],
                is_seam: meta[1],
                mut state,
            )
            if fn_err != 0 { return fn_err }
        }
        ModuleChecker.enter_spec_if_needed(src, tokens, at: i, mut state)
        if k == 16 && meta[0] >= 1 && state[3] == 0 && !ModuleChecker.has_loop_limit(src, tokens, at: i) {
            return 6
        }
        0
    }

    /// Checks a tokenized module against policy, `seam`, `Free`/`Linear`, `reflect.declassify`, and `limit`.
    /// Returns `0` when valid or diagnostic code `1..6`.
    pub fun check(_ src: Span<u8>, _ tokens: Span<u64>, _ meta: Span<u64>, mut state: Span<u8>) -> u64 {
        let n: usize = tokens.count
        state[0] = 0; state[1] = 0; state[2] = 0; state[3] = 0

        for i in 0..n {
            let k: u8 = tok_kind(tokens[i])
            if k == 0 { break }
            if k == 33 { state[0] = state[0] + 1; continue }
            if k == 34 {
                state[0] = state[0] > 0 ? state[0] - 1 : 0
                if state[1] != 0 && state[0] < state[2] { state[1] = 0 }
                if state[0] == 0 { state[3] = 0 }
                continue
            }
            let step_err: u64 = ModuleChecker.check_step(src, tokens, at: i, meta, mut state)
            if step_err != 0 { return step_err }
        }
        0
    }
}

/// C-ABI entry point forwarding to `ModuleChecker.check`.
pub fun al_check_module(_ src: Span<u8>, _ tokens: Span<u64>, _ meta: Span<u64>, mut state: Span<u8>) -> u64 {
    ModuleChecker.check(src, tokens, meta, mut state)
}
