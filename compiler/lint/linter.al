/// Formally verified Stage-1 code quality, complexity & naming linter (`proven`, 0 OOB, 0 overflow).
proven mod al.compiler.lint

use compiler.checker.check
use compiler.parser.cursor

/// Self-hosted Stage-1 code quality & complexity linter (`SelfHostLinter`) in pure `al`.
///
/// Mirrors `Sources/AlLint/AlLinter.swift`: enforces max file lines (500), max function lines (80),
/// max parameter count (12), max cyclomatic complexity (12), `lowerCamelCase`, and forbids redundant `effects total`.
pub struct SelfHostLinter {
    /// Maximum lines permitted in a single `.al` source file.
    pub static fun maximumFileLines() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 500
    } { 500 }

    /// Maximum lines permitted in a single function body.
    pub static fun maxFunctionLines() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 80
    } { 80 }

    /// Maximum parameter count permitted in a single function declaration.
    pub static fun maximumParameters() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 12
    } { 12 }

    /// Maximum cyclomatic complexity permitted in a single function body.
    pub static fun maxComplexity() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 12
    } { 12 }

    /// Returns `true` when `kind` increments cyclomatic complexity (`if`, `for`, `?`, `&&`, `||`).
    pub static fun isBranchToken(_ kind: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (kind == 14 || kind == 16 || kind == 44 || kind == 66 || kind == 68)
    } {
        kind == 14 || kind == 16 || kind == 44 || kind == 66 || kind == 68
    }

    /// Returns `true` for opening delimiters `(`, `[`, `<`.
    pub static fun isOpenDelimiter(_ kind: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (kind == 35 || kind == 37 || kind == 45)
    } {
        kind == 35 || kind == 37 || kind == 45
    }

    /// Returns `true` for closing delimiters `)`, `]`, `>`.
    pub static fun isCloseDelimiter(_ kind: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        ensures result == (kind == 36 || kind == 38 || kind == 46)
    } {
        kind == 36 || kind == 38 || kind == 46
    }

    /// Counts newlines in `src[from..to)` (`1 + newline count` for non-empty ranges).
    pub static fun countLinesIn(_ src: Span<u8>, from start: usize, to end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000
    } {
        let hi: usize = end <= src.count ? end : src.count
        let lo: usize = start <= hi ? start : hi
        var lines: usize = 1
        for i in lo..hi {
            if src[i] == 10 {
                lines = lines +% 1
            }
        }
        lines
    }

    private static fun isTrailingComma(_ tokens: Span<u64>, at i: usize, end: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires tokens.count <= 1_000_000_000 && end <= tokens.count && i < end
    } {
        i + 1 < end && tokenKind(tokens[i + 1]) != 36
    }

    /// Counts comma-separated parameters inside `( ... )` starting at `lparenIndex`.
    pub static fun countParameters(_ tokens: Span<u64>, at lparenIndex: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tokens.count <= 1_000_000_000 && lparenIndex <= tokens.count
    } {
        let n: usize = tokens.count
        if lparenIndex + 1 >= n || tokenKind(tokens[lparenIndex]) != 35 {
            return 0
        }
        if tokenKind(tokens[lparenIndex + 1]) == 36 {
            return 0
        }
        let end: usize = ModuleChecker.skipBalanced(tokens, start: lparenIndex, openK: 35, closeK: 36)
        if lparenIndex + 1 > end {
            return 0
        }
        var depth: usize = 0
        var params: usize = 1
        for i in (lparenIndex + 1)..end {
            let k: u8 = tokenKind(tokens[i])
            if SelfHostLinter.isOpenDelimiter(k) {
                depth = depth +% 1
            }
            else if SelfHostLinter.isCloseDelimiter(k) && depth > 0 {
                depth = depth - 1
            }
            else if k == 39 && depth == 0 && SelfHostLinter.isTrailingComma(tokens, at: i, end: end) {
                params = params +% 1
            }
        }
        params
    }

    /// Computes cyclomatic complexity (`1 + branch tokens`) across token range `[start, end)`.
    pub static fun measureComplexity(_ tokens: Span<u64>, from start: usize, to end: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires tokens.count <= 1_000_000_000 && start <= end
    } {
        let hi: usize = end <= tokens.count ? end : tokens.count
        let lo: usize = start <= hi ? start : hi
        var score: usize = 1
        for i in lo..hi {
            if SelfHostLinter.isBranchToken(tokenKind(tokens[i])) {
                score = score +% 1
            }
        }
        score
    }

    /// Checks whether a `spec { ... }` block declares redundant `effects total`.
    pub static fun hasRedundantTotal(_ src: Span<u8>, _ tokens: Span<u64>, at bracePosition: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && bracePosition < tokens.count
    } {
        let end: usize = ModuleChecker.skipBalanced(tokens, start: bracePosition, openK: 33, closeK: 34)
        var i: usize = bracePosition + 1
        if i >= end {
            return false
        }
        for i + 1 < end invariant i >= bracePosition + 1 && i <= end limit end - i {
            let isEff: bool = isWord(src, tokens[i], expected: 0x73746365666665, expectedLength: 7)
            let isTot: bool = isWord(src, tokens[i + 1], expected: 0x6c61746f74, expectedLength: 5)
            if isEff && isTot {
                return true
            }
            i += 1
        }
        false
    }

    private static fun auditBodyWith(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at bracePosition: usize,
        maximumFunctionLines: usize,
        maximumComplexity: usize
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && bracePosition <= tokens.count
        ensures (result & ~24) == 0
    } {
        let n: usize = tokens.count
        if bracePosition >= n || tokenKind(tokens[bracePosition]) != 33 {
            return 0
        }
        let bodyEnd: usize = ModuleChecker.skipBalanced(tokens, start: bracePosition, openK: 33, closeK: 34)
        if bodyEnd <= bracePosition || bodyEnd > n {
            return 0
        }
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

    private static fun skipSpecBlock(_ src: Span<u8>, _ tokens: Span<u64>, at pos: usize) -> usize
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && pos <= tokens.count
        ensures result >= pos && result <= tokens.count
    } {
        let n: usize = tokens.count
        if pos + 1 < n && isWord(src, tokens[pos], expected: 0x63657073, expectedLength: 4) && tokenKind(tokens[pos + 1]) == 33 {
            return ModuleChecker.skipBalanced(tokens, start: pos + 1, openK: 33, closeK: 34)
        }
        pos
    }

    private static fun checkSpecRedundantTotal(_ src: Span<u8>, _ tokens: Span<u64>, at pos: usize, checkTotal: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && pos <= tokens.count
    } {
        let n: usize = tokens.count
        if checkTotal && pos + 1 < n && isWord(src, tokens[pos], expected: 0x63657073, expectedLength: 4) && tokenKind(tokens[pos + 1]) == 33 {
            return SelfHostLinter.hasRedundantTotal(src, tokens, at: pos + 1) ? 2 : 0
        }
        0
    }

    /// Audits one `fun` declaration with configurable thresholds; returns violation bitmask:
    /// `2` = redundant_total, `4` = parameter_count, `8` = function_length, `16` = cyclomatic_complexity.
    pub static fun auditFunctionWith(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        at funPosition: usize,
        maximumFunctionLines: usize,
        maximumComplexity: usize,
        checkTotal: bool
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && funPosition < tokens.count
    } {
        let n: usize = tokens.count
        var mask: u64 = 0
        if funPosition + 2 > n {
            return 0
        }
        var j: usize = funPosition + 2
        if j < n && tokenKind(tokens[j]) == 45 {
            j = ModuleChecker.skipBalanced(tokens, start: j, openK: 45, closeK: 46)
        }
        if j < n && tokenKind(tokens[j]) == 35 {
            if SelfHostLinter.countParameters(tokens, at: j) > SelfHostLinter.maximumParameters() {
                mask = mask | 4
            }
            j = ModuleChecker.skipBalanced(tokens, start: j, openK: 35, closeK: 36)
        }
        j = ModuleChecker.findFunSpecOrBody(src, tokens, from: j)
        mask = mask | SelfHostLinter.checkSpecRedundantTotal(src, tokens, at: j, checkTotal: checkTotal)
        let bodyPos: usize = SelfHostLinter.skipSpecBlock(src, tokens, at: j)
        mask | SelfHostLinter.auditBodyWith(src, tokens, at: bodyPos, maximumFunctionLines: maximumFunctionLines, maximumComplexity: maximumComplexity)
    }

    private static fun startsWith3(_ src: Span<u8>, at off: usize, length: usize, _ b0: u8, _ b1: u8, _ b2: u8) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && off <= src.count && length <= src.count - off
    } {
        length >= 3 && src[off] == b0 && src[off + 1] == b1 && src[off + 2] == b2
    }

    private static fun isExemptPrefix(_ src: Span<u8>, at off: usize, length: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && off < src.count && length >= 1 && length <= src.count - off
    } {
        if src[off] == 95 {
            return true
        }
        if SelfHostLinter.startsWith3(src, at: off, length: length, 97, 108, 95) {
            return true
        }
        if SelfHostLinter.startsWith3(src, at: off, length: length, 111, 112, 95) {
            return true
        }
        length >= 4 && SelfHostLinter.startsWith3(src, at: off, length: length, 97, 108, 49) && src[off + 3] == 95
    }

    /// Returns `true` when identifier token `token` uses `snake_case` (internal `_`),
    /// exempting `_`-prefixed discards, `al_*`/`al1_*` C-ABI exports, and `op_*` operator hooks.
    pub static fun isSnakeCaseIdentifier(_ src: Span<u8>, _ token: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000
    } {
        if tokenKind(token) != 25 {
            return false
        }
        let off: usize = tokenOffset(token)
        let length: usize = tokenLength(token)
        if length < 2 || off > src.count || length > src.count - off {
            return false
        }
        if SelfHostLinter.isExemptPrefix(src, at: off, length: length) {
            return false
        }
        for index in 1..length {
            if src[off + index] == 95 {
                return true
            }
        }
        false
    }

    /// Checks whether a declaration keyword at `index` (`fun`/`let`/`var`/`case`) introduces a `snake_case` name.
    private static fun hasSnakeCaseDecl(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && index < tokens.count
    } {
        let kind: u8 = tokenKind(tokens[index])
        if kind != 4 && kind != 8 && kind != 11 && kind != 12 {
            return false
        }
        if index + 1 >= tokens.count {
            return false
        }
        if kind == 4 && index > 0 && isWord(src, tokens[index - 1], expected: 0x65766974616e, expectedLength: 6) {
            return false
        }
        SelfHostLinter.isSnakeCaseIdentifier(src, tokens[index + 1])
    }

    private static fun tokensEqual(_ src: Span<u8>, _ a: u64, _ b: u64) -> bool
    spec { effects no_alloc, no_recursion } {
        let len: usize = tokenLength(a)
        if tokenKind(a) != tokenKind(b) || len != tokenLength(b) || len == 0 { return false }
        let oa: usize = tokenOffset(a)
        let ob: usize = tokenOffset(b)
        if oa > src.count || ob > src.count || len > src.count - oa || len > src.count - ob { return false }
        for k in 0..len { if src[oa + k] != src[ob + k] { return false } }
        true
    }

    private static fun isTopCastBarrier(_ k: u8) -> bool
    spec { effects no_alloc, no_recursion } {
        (k >= 44 && k <= 69) || k == 78 || (k >= 79 && k <= 84) || k == 90 || k == 91
    }

    private static fun isStmtEnd(_ tokens: Span<u64>, at j: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if j >= tokens.count { return true }
        let k: u8 = tokenKind(tokens[j])
        k == 0 || k == 34 || k == 40 || tokenNewline(tokens[j])
    }

    private static fun matchTrailingCast(_ src: Span<u8>, _ tokens: Span<u64>, tStart: usize, tLen: usize, asIdx: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        if asIdx + tLen >= tokens.count || !SelfHostLinter.isStmtEnd(tokens, at: asIdx + tLen + 1) { return false }
        for k in 0..tLen { if !SelfHostLinter.tokensEqual(src, tokens[tStart + k], tokens[asIdx + 1 + k]) { return false } }
        true
    }

    private static fun nextCastDepth(_ depth: usize, _ tk: u8) -> usize
    spec { effects no_alloc, no_recursion } {
        if tk == 35 || tk == 37 || tk == 33 { return depth +% 1 }
        if (tk == 36 || tk == 38 || tk == 34) && depth > 0 { return depth -% 1 }
        depth
    }

    private static fun scanTrailingCast(_ src: Span<u8>, _ tokens: Span<u64>, tStart: usize, tLen: usize, rhsStart: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        var depth: usize = 0
        var j: usize = rhsStart
        for j < tokens.count limit 256 {
            let tk: u8 = tokenKind(tokens[j])
            if tk == 0 { break }
            if depth == 0 && j > rhsStart && SelfHostLinter.isStmtEnd(tokens, at: j) { break }
            let nd: usize = SelfHostLinter.nextCastDepth(depth, tk)
            if nd != depth { depth = nd }
            else if depth == 0 && tk == 21 { return SelfHostLinter.matchTrailingCast(src, tokens, tStart: tStart, tLen: tLen, asIdx: j) }
            else if depth == 0 && j > rhsStart && SelfHostLinter.isTopCastBarrier(tk) { return false }
            j = j +% 1
        }
        false
    }

    private static fun lhsTypeSpanLen(_ tokens: Span<u64>, tStart: usize) -> usize
    spec { effects no_alloc, no_recursion } {
        let k0: u8 = tokenKind(tokens[tStart])
        (k0 == 54 && tokenKind(tokens[tStart + 1]) == 25) ? 2 : (k0 == 25 ? 1 : 0)
    }

    /// Detects redundant `let/var x: T = expr as T` where `as T` is the top-level initializer cast matching `: T`.
    pub static fun hasRedundantTypeCast(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool
    spec { effects no_alloc, no_recursion } {
        let kw: u8 = tokenKind(tokens[index])
        if (kw != 11 && kw != 12) || index + 5 >= tokens.count { return false }
        if tokenKind(tokens[index + 1]) != 25 || tokenKind(tokens[index + 2]) != 41 { return false }
        let tStart: usize = index + 3
        let tLen: usize = SelfHostLinter.lhsTypeSpanLen(tokens, tStart: tStart)
        if tLen == 0 || tStart + tLen + 1 >= tokens.count || tokenKind(tokens[tStart + tLen]) != 47 { return false }
        SelfHostLinter.scanTrailingCast(src, tokens, tStart: tStart, tLen: tLen, rhsStart: tStart + tLen + 1)
    }

    /// Lints an entire `.al` module with explicit limits; returns `0` if clean or violation bitmask (`1|2|4|8|16|32|64`).
    pub static fun lintModuleWith(
        _ src: Span<u8>,
        _ tokens: Span<u64>,
        maximumFileLines: usize,
        maximumFunctionLines: usize,
        maximumComplexity: usize,
        checkTotal: bool
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
    } {
        var mask: u64 = 0
        if SelfHostLinter.countLinesIn(src, from: 0, to: src.count) > maximumFileLines {
            mask = mask | 1
        }
        let n: usize = tokens.count
        for i in 0..n {
            if SelfHostLinter.hasSnakeCaseDecl(src, tokens, at: i) {
                mask = mask | 32
            }
            if SelfHostLinter.hasRedundantTypeCast(src, tokens, at: i) {
                mask = mask | 64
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

    /// Lints an entire `.al` module with default thresholds; returns `0` if clean or violation bitmask (`1|2|4|8|16|32`).
    pub static fun lintModule(_ src: Span<u8>, _ tokens: Span<u64>) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
    } {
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
pub fun al_lint_module(_ src: Span<u8>, _ tokens: Span<u64>) -> u64
spec {
    effects no_alloc, no_recursion
    requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
} {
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
) -> u64
spec {
    effects no_alloc, no_recursion
    requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000
} {
    SelfHostLinter.lintModuleWith(
        src,
        tokens,
        maximumFileLines: maximumFileLines,
        maximumFunctionLines: maximumFunctionLines,
        maximumComplexity: maximumComplexity,
        checkTotal: checkTotal
    )
}
