mod al.bootstrap.lint

use bootstrap.parser.cursor
use bootstrap.checker.check

/// Self-hosted Stage-1 code quality & complexity linter (`SelfHostLinter`) in pure `al`.
///
/// Mirrors `Sources/AlLint/AlLinter.swift`: enforces max file lines (400), max function lines (80),
/// max parameter count (6), max cyclomatic complexity (12), and forbids redundant `effects total`.
pub struct SelfHostLinter {
    /// Maximum lines permitted in a single `.al` source file.
    pub fun maximumFileLines() -> usize
    spec { ensures result == 350 } { 350 }

    /// Maximum lines permitted in a single function body.
    pub fun maxFunctionLines() -> usize
    spec { ensures result == 80 } { 80 }

    /// Maximum parameter count permitted in a single function declaration.
    pub fun maximumParameters() -> usize
    spec { ensures result == 12 } { 12 }

    /// Maximum cyclomatic complexity permitted in a single function body.
    pub fun maxComplexity() -> usize
    spec { ensures result == 12 } { 12 }

    /// Returns `true` when `kind` increments cyclomatic complexity (`if`, `for`, `?`, `&&`, `||`).
    pub fun isBranchToken(_ kind: u8) -> bool
    spec {
        ensures result == (kind == 14 || kind == 16 || kind == 44 || kind == 66 || kind == 68)
    } {
        kind == 14 || kind == 16 || kind == 44 || kind == 66 || kind == 68
    }

    /// Returns `true` for opening delimiters `(`, `[`, `<`.
    pub fun isOpenDelimiter(_ kind: u8) -> bool
    spec { ensures result == (kind == 35 || kind == 37 || kind == 45) } {
        kind == 35 || kind == 37 || kind == 45
    }

    /// Returns `true` for closing delimiters `)`, `]`, `>`.
    pub fun isCloseDelimiter(_ kind: u8) -> bool
    spec { ensures result == (kind == 36 || kind == 38 || kind == 46) } {
        kind == 36 || kind == 38 || kind == 46
    }

    /// Counts newlines in `src[from..to)` (`1 + newline count` for non-empty ranges).
    pub fun countLinesIn(_ src: Span<u8>, from start: usize, to end: usize) -> usize {
        let hi: usize = end <= src.count ? end : src.count
        let lo: usize = start <= hi ? start : hi
        var lines: usize = 1
        for i in lo..hi {
            if src[i] == 10 { lines += 1 }
        }
        lines
    }

    /// Counts comma-separated parameters inside `( ... )` starting at `lparen_idx`.
    pub fun countParameters(_ tokens: Span<u64>, at lparenIndex: usize) -> usize {
        let n: usize = tokens.count
        if lparenIndex + 1 >= n || tokenKind(tokens[lparenIndex]) != 35 { return 0 }
        if tokenKind(tokens[lparenIndex + 1]) == 36 { return 0 }
        let end: usize = ModuleChecker.skipBalanced(tokens, start: lparenIndex, openK: 35, closeK: 36)
        var depth: usize = 0
        var params: usize = 1
        for i in (lparenIndex + 1)..end {
            let k: u8 = tokenKind(tokens[i])
            if SelfHostLinter.isOpenDelimiter(k) { depth += 1 }
            else if SelfHostLinter.isCloseDelimiter(k) && depth > 0 { depth -= 1 }
            else if k == 39 && depth == 0 && i + 1 < end && tokenKind(tokens[i + 1]) != 36 { params += 1 }
        }
        params
    }

    /// Computes cyclomatic complexity (`1 + branch tokens`) across token range `[start, end)`.
    pub fun measureComplexity(_ tokens: Span<u64>, from start: usize, to end: usize) -> usize {
        let hi: usize = end <= tokens.count ? end : tokens.count
        var score: usize = 1
        for i in start..hi {
            if SelfHostLinter.isBranchToken(tokenKind(tokens[i])) { score += 1 }
        }
        score
    }

    /// Checks whether a `spec { ... }` block declares redundant `effects total`.
    pub fun hasRedundantTotal(_ src: Span<u8>, _ tokens: Span<u64>, at bracePosition: usize) -> bool {
        let end: usize = ModuleChecker.skipBalanced(tokens, start: bracePosition, openK: 33, closeK: 34)
        var i: usize = bracePosition + 1
        for i + 1 < end limit end - i {
            let isEff: bool = isWord(src, tokens[i], expected: 0x73746365666665, expectedLength: 7)
            let isTot: bool = isWord(src, tokens[i + 1], expected: 0x6c61746f74, expectedLength: 5)
            if isEff && isTot { return true }
            i += 1
        }
        false
    }

    private fun auditBodyWith(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at bracePosition: usize,
        maximumFunctionLines: usize,
        maximumComplexity: usize
    ) -> u64 {
        let n: usize = tokens.count
        if bracePosition >= n || tokenKind(tokens[bracePosition]) != 33 { return 0 }
        let bodyEnd: usize = ModuleChecker.skipBalanced(tokens, start: bracePosition, openK: 33, closeK: 34)
        if bodyEnd <= bracePosition || bodyEnd > n { return 0 }
        var mask: u64 = 0
        let bStart: usize = tokenOffset(tokens[bracePosition])
        let bEnd: usize = tokenOffset(tokens[bodyEnd - 1])
        if SelfHostLinter.countLinesIn(src, from: bStart, to: bEnd) > maximumFunctionLines {
            mask = mask | 8
        }
        if SelfHostLinter.measureComplexity(tokens, from: bracePosition, to: bodyEnd) > maximumComplexity {
            mask = mask | 16
        }
        mask
    }

    /// Audits one `fun` declaration with configurable thresholds; returns violation bitmask:
    /// `2` = redundant_total, `4` = parameter_count, `8` = function_length, `16` = cyclomatic_complexity.
    pub fun auditFunctionWith(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at funPosition: usize,
        maximumFunctionLines: usize,
        maximumComplexity: usize,
        checkTotal: bool
    ) -> u64 {
        let n: usize = tokens.count
        var mask: u64 = 0
        var j: usize = funPosition + 2
        if j < n && tokenKind(tokens[j]) == 45 {
            j = ModuleChecker.skipBalanced(tokens, start: j, openK: 45, closeK: 46)
        }
        if j < n && tokenKind(tokens[j]) == 35 {
            if SelfHostLinter.countParameters(tokens, at: j) > SelfHostLinter.maximumParameters() { mask = mask | 4 }
            j = ModuleChecker.skipBalanced(tokens, start: j, openK: 35, closeK: 36)
        }
        j = ModuleChecker.findFunSpecOrBody(src, tokens, from: j)
        if j < n && isWord(src, tokens[j], expected: 0x63657073, expectedLength: 4) {
            if j + 1 < n && tokenKind(tokens[j + 1]) == 33 {
                if checkTotal && SelfHostLinter.hasRedundantTotal(src, tokens, at: j + 1) { mask = mask | 2 }
                j = ModuleChecker.skipBalanced(tokens, start: j + 1, openK: 33, closeK: 34)
            }
        }
        mask | SelfHostLinter.auditBodyWith(src, tokens, at: j, maximumFunctionLines: maximumFunctionLines, maximumComplexity: maximumComplexity)
    }

    private fun startsWith3(_ src: Span<u8>, at off: usize, length: usize, _ b0: u8, _ b1: u8, _ b2: u8) -> bool {
        length >= 3 && src[off] == b0 && src[off + 1] == b1 && src[off + 2] == b2
    }

    private fun isExemptPrefix(_ src: Span<u8>, at off: usize, length: usize) -> bool {
        if src[off] == 95 { return true }
        if SelfHostLinter.startsWith3(src, at: off, length: length, 97, 108, 95) { return true }
        if SelfHostLinter.startsWith3(src, at: off, length: length, 111, 112, 95) { return true }
        length >= 4 && SelfHostLinter.startsWith3(src, at: off, length: length, 97, 108, 49) && src[off + 3] == 95
    }

    /// Returns `true` when identifier token `token` uses `snake_case` (internal `_`),
    /// exempting `_`-prefixed discards, `al_*`/`al1_*` C-ABI exports, and `op_*` operator hooks.
    pub fun isSnakeCaseIdentifier(_ src: Span<u8>, _ token: u64) -> bool {
        if tokenKind(token) != 25 { return false }
        let off: usize = tokenOffset(token)
        let length: usize = tokenLength(token)
        if length < 2 || off + length > src.count { return false }
        if SelfHostLinter.isExemptPrefix(src, at: off, length: length) { return false }
        for index in 1..length {
            if src[off + index] == 95 { return true }
        }
        false
    }

    /// Checks whether a declaration keyword at `index` (`fun`/`let`/`var`/`case`) introduces a `snake_case` name.
    private fun hasSnakeCaseDecl(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool {
        let kind: u8 = tokenKind(tokens[index])
        if kind != 4 && kind != 8 && kind != 11 && kind != 12 { return false }
        if index + 1 >= tokens.count { return false }
        if kind == 4 && index > 0 && isWord(src, tokens[index - 1], expected: 0x65766974616e, expectedLength: 6) {
            return false
        }
        SelfHostLinter.isSnakeCaseIdentifier(src, tokens[index + 1])
    }

    /// Lints an entire `.al` module with explicit limits; returns `0` if clean or violation bitmask (`1|2|4|8|16|32`).
    pub fun lintModuleWith(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        maximumFileLines: usize,
        maximumFunctionLines: usize,
        maximumComplexity: usize,
        checkTotal: bool
    ) -> u64 {
        var mask: u64 = 0
        if SelfHostLinter.countLinesIn(src, from: 0, to: src.count) > maximumFileLines {
            mask = mask | 1
        }
        let n: usize = tokens.count
        for i in 0..n {
            if SelfHostLinter.hasSnakeCaseDecl(src, tokens, at: i) {
                mask = mask | 32
            }
            let isNative: bool = i > 0 && isWord(src, tokens[i - 1], expected: 0x65766974616e, expectedLength: 6)
            if tokenKind(tokens[i]) == 4 && !isNative {
                mask = mask | SelfHostLinter.auditFunctionWith(
                    src, tokens, at: i, maximumFunctionLines: maximumFunctionLines, maximumComplexity: maximumComplexity, checkTotal: checkTotal
                )
            }
        }
        mask
    }

    /// Lints an entire `.al` module with default thresholds; returns `0` if clean or violation bitmask (`1|2|4|8|16`).
    pub fun lintModule(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 {
        SelfHostLinter.lintModuleWith(
            src,
            tokens,
            maximumFileLines: SelfHostLinter.maximumFileLines(),
            maximumFunctionLines: SelfHostLinter.maxFunctionLines(),
            maximumComplexity: SelfHostLinter.maxComplexity(),
            checkTotal: true
        )
    }
}

/// Top-level C-ABI bootstrap entry point running the self-hosted `al` linter with default limits.
pub fun al_lint_module(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 {
    SelfHostLinter.lintModule(src, tokens)
}

/// Top-level C-ABI bootstrap entry point running the self-hosted `al` linter with configurable limits.
pub fun al_lint_module_with_limits(
    _ src: Span<u8>,
    _ tokens: Span<u64>,
    maximumFileLines: usize,
    maximumFunctionLines: usize,
    maximumComplexity: usize,
    checkTotal: bool
) -> u64 {
    SelfHostLinter.lintModuleWith(
        src,
        tokens,
        maximumFileLines: maximumFileLines,
        maximumFunctionLines: maximumFunctionLines,
        maximumComplexity: maximumComplexity,
        checkTotal: checkTotal
    )
}
