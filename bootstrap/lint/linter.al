mod al.bootstrap.lint

/// Self-hosted Stage-1 code quality & complexity linter (`SelfHostLinter`) in pure `al`.
///
/// Mirrors `Sources/AlLint/AlLinter.swift`: enforces max file lines (400), max function lines (80),
/// max parameter count (6), max cyclomatic complexity (12), and forbids redundant `effects total`.
pub struct SelfHostLinter {
    /// Maximum lines permitted in a single `.al` source file.
    pub fun max_file_lines() -> usize
    spec { ensures result == 350 } { 350 }

    /// Maximum lines permitted in a single function body.
    pub fun max_function_lines() -> usize
    spec { ensures result == 80 } { 80 }

    /// Maximum parameter count permitted in a single function declaration.
    pub fun max_parameters() -> usize
    spec { ensures result == 12 } { 12 }

    /// Maximum cyclomatic complexity permitted in a single function body.
    pub fun max_complexity() -> usize
    spec { ensures result == 12 } { 12 }

    /// Returns `true` when `kind` increments cyclomatic complexity (`if`, `for`, `?`, `&&`, `||`).
    pub fun is_branch_token(_ kind: u8) -> bool
    spec {
        ensures result == (kind == 14 || kind == 16 || kind == 44 || kind == 66 || kind == 68)
    } {
        kind == 14 || kind == 16 || kind == 44 || kind == 66 || kind == 68
    }

    /// Returns `true` for opening delimiters `(`, `[`, `<`.
    pub fun is_open_delim(_ kind: u8) -> bool
    spec { ensures result == (kind == 35 || kind == 37 || kind == 45) } {
        kind == 35 || kind == 37 || kind == 45
    }

    /// Returns `true` for closing delimiters `)`, `]`, `>`.
    pub fun is_close_delim(_ kind: u8) -> bool
    spec { ensures result == (kind == 36 || kind == 38 || kind == 46) } {
        kind == 36 || kind == 38 || kind == 46
    }

    /// Counts newlines in `src[from..to)` (`1 + newline count` for non-empty ranges).
    pub fun count_lines_in(_ src: Span<u8>, from start: usize, to end: usize) -> usize {
        let hi: usize = end <= src.count ? end : src.count
        let lo: usize = start <= hi ? start : hi
        var lines: usize = 1
        for i in lo..hi {
            if src[i] == 10 { lines += 1 }
        }
        lines
    }

    /// Counts comma-separated parameters inside `( ... )` starting at `lparen_idx`.
    pub fun count_params(_ tokens: Span<u64>, at lparen_idx: usize) -> usize {
        let n: usize = tokens.count
        if lparen_idx + 1 >= n || tok_kind(tokens[lparen_idx]) != 35 { return 0 }
        if tok_kind(tokens[lparen_idx + 1]) == 36 { return 0 }
        let end: usize = ModuleChecker.skip_balanced(tokens, start: lparen_idx, open_k: 35, close_k: 36)
        var depth: usize = 0
        var params: usize = 1
        for i in (lparen_idx + 1)..end {
            let k: u8 = tok_kind(tokens[i])
            if SelfHostLinter.is_open_delim(k) { depth += 1 }
            else if SelfHostLinter.is_close_delim(k) && depth > 0 { depth -= 1 }
            else if k == 39 && depth == 0 && i + 1 < end && tok_kind(tokens[i + 1]) != 36 { params += 1 }
        }
        params
    }

    /// Computes cyclomatic complexity (`1 + branch tokens`) across token range `[start, end)`.
    pub fun measure_complexity(_ tokens: Span<u64>, from start: usize, to end: usize) -> usize {
        let hi: usize = end <= tokens.count ? end : tokens.count
        var score: usize = 1
        for i in start..hi {
            if SelfHostLinter.is_branch_token(tok_kind(tokens[i])) { score += 1 }
        }
        score
    }

    /// Checks whether a `spec { ... }` block declares redundant `effects total`.
    pub fun has_redundant_total(_ src: Span<u8>, _ tokens: Span<u64>, at brace_pos: usize) -> bool {
        let end: usize = ModuleChecker.skip_balanced(tokens, start: brace_pos, open_k: 33, close_k: 34)
        var i: usize = brace_pos + 1
        for i + 1 < end limit end - i {
            let is_eff: bool = is_word(src, tokens[i], expected: 0x73746365666665, expected_len: 7)
            let is_tot: bool = is_word(src, tokens[i + 1], expected: 0x6c61746f74, expected_len: 5)
            if is_eff && is_tot { return true }
            i += 1
        }
        false
    }

    private fun audit_body_with(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at brace_pos: usize,
        max_fn_lines: usize,
        max_comp: usize
    ) -> u64 {
        let n: usize = tokens.count
        if brace_pos >= n || tok_kind(tokens[brace_pos]) != 33 { return 0 }
        let body_end: usize = ModuleChecker.skip_balanced(tokens, start: brace_pos, open_k: 33, close_k: 34)
        if body_end <= brace_pos || body_end > n { return 0 }
        var mask: u64 = 0
        let b_start: usize = tok_off(tokens[brace_pos])
        let b_end: usize = tok_off(tokens[body_end - 1])
        if SelfHostLinter.count_lines_in(src, from: b_start, to: b_end) > max_fn_lines {
            mask = mask | 8
        }
        if SelfHostLinter.measure_complexity(tokens, from: brace_pos, to: body_end) > max_comp {
            mask = mask | 16
        }
        mask
    }

    /// Audits one `fun` declaration with configurable thresholds; returns violation bitmask:
    /// `2` = redundant_total, `4` = parameter_count, `8` = function_length, `16` = cyclomatic_complexity.
    pub fun audit_function_with(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at fun_pos: usize,
        max_fn_lines: usize,
        max_comp: usize,
        check_total: bool
    ) -> u64 {
        let n: usize = tokens.count
        var mask: u64 = 0
        var j: usize = fun_pos + 2
        if j < n && tok_kind(tokens[j]) == 45 {
            j = ModuleChecker.skip_balanced(tokens, start: j, open_k: 45, close_k: 46)
        }
        if j < n && tok_kind(tokens[j]) == 35 {
            if SelfHostLinter.count_params(tokens, at: j) > SelfHostLinter.max_parameters() { mask = mask | 4 }
            j = ModuleChecker.skip_balanced(tokens, start: j, open_k: 35, close_k: 36)
        }
        j = ModuleChecker.find_fun_spec_or_body(src, tokens, from: j)
        if j < n && is_word(src, tokens[j], expected: 0x63657073, expected_len: 4) {
            if j + 1 < n && tok_kind(tokens[j + 1]) == 33 {
                if check_total && SelfHostLinter.has_redundant_total(src, tokens, at: j + 1) { mask = mask | 2 }
                j = ModuleChecker.skip_balanced(tokens, start: j + 1, open_k: 33, close_k: 34)
            }
        }
        mask | SelfHostLinter.audit_body_with(src, tokens, at: j, max_fn_lines: max_fn_lines, max_comp: max_comp)
    }

    /// Returns `true` when identifier token `token` uses `snake_case` (internal `_`),
    /// exempting `_`-prefixed discards, `al_*` C-ABI exports, and `op_*` operator hooks.
    pub fun isSnakeCaseIdentifier(_ src: Span<u8>, _ token: u64) -> bool {
        if tok_kind(token) != 25 { return false }
        let off: usize = tok_off(token)
        let length: usize = tok_len(token)
        if length < 2 || off + length > src.count { return false }
        if src[off] == 95 { return false }
        if length >= 3 && src[off] == 97 && src[off + 1] == 108 && src[off + 2] == 95 { return false }
        if length >= 3 && src[off] == 111 && src[off + 1] == 112 && src[off + 2] == 95 { return false }
        for index in 1..length {
            if src[off + index] == 95 { return true }
        }
        false
    }

    /// Checks whether a declaration keyword at `index` (`fun`/`let`/`var`/`case`) introduces a `snake_case` name.
    private fun hasSnakeCaseDecl(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool {
        let kind: u8 = tok_kind(tokens[index])
        if kind != 4 && kind != 8 && kind != 11 && kind != 12 { return false }
        if index + 1 >= tokens.count { return false }
        if kind == 4 && index > 0 && is_word(src, tokens[index - 1], expected: 0x65766974616e, expected_len: 6) {
            return false
        }
        SelfHostLinter.isSnakeCaseIdentifier(src, tokens[index + 1])
    }

    /// Lints an entire `.al` module with explicit limits; returns `0` if clean or violation bitmask (`1|2|4|8|16|32`).
    pub fun lint_module_with(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        max_file_lines: usize,
        max_fn_lines: usize,
        max_comp: usize,
        check_total: bool
    ) -> u64 {
        var mask: u64 = 0
        if SelfHostLinter.count_lines_in(src, from: 0, to: src.count) > max_file_lines {
            mask = mask | 1
        }
        let n: usize = tokens.count
        for i in 0..n {
            if SelfHostLinter.hasSnakeCaseDecl(src, tokens, at: i) {
                mask = mask | 32
            }
            let is_native: bool = i > 0 && is_word(src, tokens[i - 1], expected: 0x65766974616e, expected_len: 6)
            if tok_kind(tokens[i]) == 4 && !is_native {
                mask = mask | SelfHostLinter.audit_function_with(
                    src, tokens, at: i, max_fn_lines: max_fn_lines, max_comp: max_comp, check_total: check_total
                )
            }
        }
        mask
    }

    /// Lints an entire `.al` module with default thresholds; returns `0` if clean or violation bitmask (`1|2|4|8|16`).
    pub fun lint_module(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 {
        SelfHostLinter.lint_module_with(
            src,
            tokens,
            max_file_lines: SelfHostLinter.max_file_lines(),
            max_fn_lines: SelfHostLinter.max_function_lines(),
            max_comp: SelfHostLinter.max_complexity(),
            check_total: true
        )
    }
}

/// Top-level C-ABI bootstrap entry point running the self-hosted `al` linter with default limits.
pub fun al_lint_module(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 {
    SelfHostLinter.lint_module(src, tokens)
}

/// Top-level C-ABI bootstrap entry point running the self-hosted `al` linter with configurable limits.
pub fun al_lint_module_with_limits(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    max_file_lines: usize,
    max_fn_lines: usize,
    max_comp: usize,
    check_total: bool
) -> u64 {
    SelfHostLinter.lint_module_with(
        src,
        tokens,
        max_file_lines: max_file_lines,
        max_fn_lines: max_fn_lines,
        max_comp: max_comp,
        check_total: check_total
    )
}
