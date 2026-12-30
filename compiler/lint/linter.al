/// Formally verified Stage-1 code quality, complexity & naming linter (`proven`, 0 OOB, 0 overflow).
proven mod al.compiler.lint

use compiler.lint.diag_codes
use compiler.lint.lint_checks
use compiler.parser.cursor

/// Self-hosted Stage-1 code quality & complexity linter (`SelfHostLinter`) in `al`.
///
/// Enforces max file lines (500), max function lines (80), cyclomatic complexity, and naming rules.
/// max parameter count (12), max cyclomatic complexity (12), `lowerCamelCase`, and forbids redundant `effects total`.
pub struct SelfHostLinter {
    /// Maximum lines permitted in a single `.al` source file.
    pub static fun maximumFileLines() -> usize spec { effects no_alloc, no_recursion; ensures result == 500 } { 500 }

    /// Maximum lines permitted in a single function body.
    pub static fun maxFunctionLines() -> usize spec { effects no_alloc, no_recursion; ensures result == 80 } { 80 }

    /// Maximum parameter count permitted in a single function declaration.
    pub static fun maximumParameters() -> usize spec { effects no_alloc, no_recursion; ensures result == 12 } { 12 }

    /// Maximum cyclomatic complexity permitted in a single function body.
    pub static fun maxComplexity() -> usize spec { effects no_alloc, no_recursion; ensures result == 12 } { 12 }

    /// Skips balanced delimiter pairs (`<...>`, `(...)`, `{...}`) starting at `start`.
    pub static fun skipBalanced(_ tokens: Span<u64>, start: usize, openK: u8, closeK: u8) -> usize
    spec { effects no_alloc, no_recursion; requires start <= tokens.count && tokens.count <= 1_000_000_000; ensures result >= start && result <= tokens.count } {
        let n: usize = tokens.count
        if start >= n || tokenKind(tokens[start]) != openK { return start }
        var i: usize = start + 1
        var depth: usize = 1
        while i < n && depth > 0 invariant i >= start + 1 && i <= n limit n - i {
            let k: u8 = tokenKind(tokens[i])
            if k == openK { depth = depth +% 1 } else if k == closeK { depth -%= 1 }
            i += 1
        }
        i
    }

    /// Advances past generics, parameter list, and return type to reach `spec` or `{`.
    pub static fun findFunSpecOrBody(_ src: Span<u8>, _ tokens: Span<u64>, from start: usize) -> usize
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && start <= tokens.count; ensures result >= start && result <= tokens.count } {
        let n: usize = tokens.count
        var j: usize = start
        if j < n && tokenKind(tokens[j]) == 45 { j = SelfHostLinter.skipBalanced(tokens, start: j, openK: 45, closeK: 46) }
        if j < n && tokenKind(tokens[j]) == 35 { j = SelfHostLinter.skipBalanced(tokens, start: j, openK: 35, closeK: 36) }
        while j < n && tokenKind(tokens[j]) != 33 && !isWord(src, tokens[j], expected: 0x63657073, expectedLength: 4) invariant j >= start && j <= n limit n - j {
            let k: u8 = tokenKind(tokens[j])
            if k == 34 || (k >= 3 && k <= 7) { return n }
            j += 1
        }
        j
    }

    /// Returns `true` when `kind` increments cyclomatic complexity (`if`, `for`, `?`, `&&`, `||`).
    pub static fun isBranchToken(_ kind: u8) -> bool
    spec { effects no_alloc, no_recursion; ensures result == (kind == 14 || kind == 16 || kind == 44 || kind == 66 || kind == 68) } {
        kind == 14 || kind == 16 || kind == 44 || kind == 66 || kind == 68
    }

    /// Returns `true` for opening delimiters `(`, `[`, `<`.
    pub static fun isOpenDelimiter(_ kind: u8) -> bool
    spec { effects no_alloc, no_recursion; ensures result == (kind == 35 || kind == 37 || kind == 45) } {
        kind == 35 || kind == 37 || kind == 45
    }

    /// Returns `true` for closing delimiters `)`, `]`, `>`.
    pub static fun isCloseDelimiter(_ kind: u8) -> bool
    spec { effects no_alloc, no_recursion; ensures result == (kind == 36 || kind == 38 || kind == 46) } {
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
                lines +%= 1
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
        let end: usize = SelfHostLinter.skipBalanced(tokens, start: lparenIndex, openK: 35, closeK: 36)
        if lparenIndex + 1 > end {
            return 0
        }
        var depth: usize = 0
        var params: usize = 1
        for i in (lparenIndex + 1)..end {
            let k: u8 = tokenKind(tokens[i])
            if SelfHostLinter.isOpenDelimiter(k) {
                depth +%= 1
            }
            else if SelfHostLinter.isCloseDelimiter(k) && depth > 0 {
                depth = depth - 1
            }
            else if k == 39 && depth == 0 && SelfHostLinter.isTrailingComma(tokens, at: i, end: end) {
                params +%= 1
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
                score +%= 1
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
        let end: usize = SelfHostLinter.skipBalanced(tokens, start: bracePosition, openK: 33, closeK: 34)
        var i: usize = bracePosition + 1
        if i >= end {
            return false
        }
        while i + 1 < end invariant i >= bracePosition + 1 && i <= end limit end - i {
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
        let bodyEnd: usize = SelfHostLinter.skipBalanced(tokens, start: bracePosition, openK: 33, closeK: 34)
        if bodyEnd <= bracePosition || bodyEnd > n {
            return 0
        }
        var mask: u64 = 0
        let bStart: usize = tokenOffset(tokens[bracePosition])
        let bEnd: usize = tokenOffset(tokens[bodyEnd - 1])
        if SelfHostLinter.countLinesIn(src, from: bStart, to: bEnd) > maximumFunctionLines {
            mask |= 8
        }
        if SelfHostLinter.measureComplexity(tokens, from: bracePosition, to: bodyEnd) > maximumComplexity {
            mask |= 16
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
            return SelfHostLinter.skipBalanced(tokens, start: pos + 1, openK: 33, closeK: 34)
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

    /// Maximum body lines permitted for unforced `@inline(always)` before `W0211` (`inline_budget_explosion`).
    pub static fun maxInlineAlwaysLines() -> usize
    spec {
        effects no_alloc, no_recursion
        ensures result == 80
    } { 80 }

    private static fun checkInlineBudget(
        _ src: Span<u8>, _ tokens: Span<u64>, funPos: usize, bodyPos: usize
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && bodyPos <= tokens.count
    } {
        if bodyPos >= tokens.count || tokenKind(tokens[bodyPos]) != 33 { return 0 }
        if !LintChecks.hasUnforcedInlineAlways(src, tokens, funPos: funPos) { return 0 }
        let bodyEnd: usize = SelfHostLinter.skipBalanced(tokens, start: bodyPos, openK: 33, closeK: 34)
        if bodyEnd <= bodyPos || bodyEnd > tokens.count { return 0 }
        let bStart: usize = tokenOffset(tokens[bodyPos])
        let bEnd: usize = tokenOffset(tokens[bodyEnd - 1])
        SelfHostLinter.countLinesIn(src, from: bStart, to: bEnd) > SelfHostLinter.maxInlineAlwaysLines() ? 1024 : 0
    }

    private static fun checkCtPrngAt(_ src: Span<u8>, _ tokens: Span<u64>, specPos: usize, bodyPos: usize) -> u64
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 } {
        let isCt: bool = specPos +% 1 < tokens.count && isWord(src, tokens[specPos], expected: 0x63657073, expectedLength: 4)
            && LintChecks.specHasConstantTime(src, tokens, bracePos: specPos +% 1)
        isCt && LintChecks.hasInsecurePrngInBody(src, tokens, at: bodyPos, allowSplitMix: false) ? 8192 : 0
    }

    /// Audits one `fun` declaration with configurable thresholds; returns violation bitmask:
    /// `2` = redundant_total, `4` = parameter_count, `8` = function_length, `16` = cyclomatic_complexity,
    /// `256` = W0206 redundant_inline_dit, `1024` = W0211 inline_budget_explosion, `2048` = W0212, `8192` = W0214.
    pub static fun auditFunctionWith(
        _ src: Span<u8>, _ tokens: Span<u64>, at funPosition: usize,
        maximumFunctionLines: usize, maximumComplexity: usize, checkTotal: bool
    ) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && funPosition < tokens.count
    } {
        let n: usize = tokens.count
        var mask: u64 = 0
        if funPosition + 2 > n { return 0 }
        var j: usize = funPosition + 2
        if j < n && tokenKind(tokens[j]) == 45 { j = SelfHostLinter.skipBalanced(tokens, start: j, openK: 45, closeK: 46) }
        if j < n && tokenKind(tokens[j]) == 35 {
            if SelfHostLinter.countParameters(tokens, at: j) > SelfHostLinter.maximumParameters() { mask |= 4 }
            j = SelfHostLinter.skipBalanced(tokens, start: j, openK: 35, closeK: 36)
        }
        j = SelfHostLinter.findFunSpecOrBody(src, tokens, from: j)
        mask |= SelfHostLinter.checkSpecRedundantTotal(src, tokens, at: j, checkTotal: checkTotal)
        if LintChecks.hasRedundantInlineDit(src, tokens, funPos: funPosition, specPos: j) { mask |= 256 }
        if DiagCodes.isPreferComputedPropAt(src, tokens, funPos: funPosition) { mask |= 2048 }
        let bodyPos: usize = SelfHostLinter.skipSpecBlock(src, tokens, at: j)
        mask |= SelfHostLinter.checkCtPrngAt(src, tokens, specPos: j, bodyPos: bodyPos)
        mask |= SelfHostLinter.checkInlineBudget(src, tokens, funPos: funPosition, bodyPos: bodyPos)
        mask | SelfHostLinter.auditBodyWith(src, tokens, at: bodyPos, maximumFunctionLines: maximumFunctionLines, maximumComplexity: maximumComplexity)
    }

    private static fun checkCryptoPrngAt(_ src: Span<u8>, _ tokens: Span<u64>, at funPos: usize, cryptoKind: u32, inTests: bool) -> u64
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && funPos < tokens.count } {
        if inTests || cryptoKind == 0 || funPos +% 2 > tokens.count { return 0 }
        let j: usize = SelfHostLinter.findFunSpecOrBody(src, tokens, from: funPos +% 2)
        let bodyPos: usize = SelfHostLinter.skipSpecBlock(src, tokens, at: j)
        LintChecks.hasInsecurePrngInBody(src, tokens, at: bodyPos, allowSplitMix: cryptoKind == 2) ? 8192 : 0
    }

    /// Returns `true` when identifier token `token` uses `snake_case` (internal `_`),
    /// exempting `_`-prefixed discards and `op_*` operator hooks (`@export(...)` and `native fun` are exempted by `hasSnakeCaseDecl`).
    pub static fun isSnakeCaseIdentifier(_ src: Span<u8>, _ token: u64) -> bool
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000
    } {
        LintChecks.isSnakeCaseIdentifier(src, token)
    }

    /// Detects redundant `let/var x: T = expr as T` where `as T` is the top-level initializer cast matching `: T`.
    pub static fun hasRedundantTypeCast(_ src: Span<u8>, _ tokens: Span<u64>, at index: usize) -> bool
    spec {
        effects no_alloc, no_recursion
    } {
        LintChecks.hasRedundantTypeCast(src, tokens, at: index)
    }

    private static fun lintTokenAt(_ src: Span<u8>, _ tokens: Span<u64>, at i: usize, checkSeed: bool) -> u64
    spec {
        effects no_alloc, no_recursion
        requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 && i < tokens.count
    } {
        var m: u64 = 0
        if LintChecks.hasSnakeCaseDecl(src, tokens, at: i) { m |= 32 }
        if LintChecks.hasRedundantTypeCast(src, tokens, at: i) { m |= 64 }
        if LintChecks.hasRedundantProtocolDerive(src, tokens, at: i) { m |= 128 }
        if checkSeed && LintChecks.hasCompilerSeedUnsafeAt(src, tokens, at: i) { m |= 512 }
        m
    }

    /// Lints an entire `.al` module with explicit limits; returns `0` if clean or violation bitmask
    /// (`1|2|4|8|16|32|64|128|256=W0206|512=W0207|1024=W0211`).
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
        var mask: u64 = SelfHostLinter.countLinesIn(src, from: 0, to: src.count) > maximumFileLines ? 1 : 0
        let isSeedMod: bool = LintChecks.isCompilerSeedModule(src, tokens)
        let cryptoKind: u32 = LintChecks.cryptoModuleKind(src, tokens)
        var braceDepth: u32 = 0
        var inTests = false
        for i in 0..tokens.count {
            let tk: u8 = tokenKind(tokens[i])
            if braceDepth == 0 && LintChecks.isTopTestOrSuite(src, tokens, at: i) { inTests = true }
            if tk == 33 { braceDepth +%= 1 }
            else if tk == 34 && braceDepth > 0 { braceDepth -%= 1 }
            mask |= SelfHostLinter.lintTokenAt(src, tokens, at: i, checkSeed: isSeedMod && !inTests)
            let isNative: bool = i > 0 && isWord(src, tokens[i - 1], expected: 0x65766974616e, expectedLength: 6)
            if tk == 4 && !isNative {
                mask |= SelfHostLinter.auditFunctionWith(src, tokens, at: i, maximumFunctionLines: maximumFunctionLines, maximumComplexity: maximumComplexity, checkTotal: checkTotal)
                mask |= SelfHostLinter.checkCryptoPrngAt(src, tokens, at: i, cryptoKind: cryptoKind, inTests: inTests)
            }
        }
        mask | DiagCodes.scanWriteOnlyPrivateFields(src, tokens)
    }

    /// Advisory `W0212` (`prefer_computed_property`, bit `2048`) scan for pure 0-arg getters.
    pub static fun scanPreferComputedProps(_ src: Span<u8>, _ tokens: Span<u64>) -> u64
    spec { effects no_alloc, no_recursion } { DiagCodes.scanPreferComputedProps(src, tokens) }

    /// `W0213` (`write_only_private_field`, bit `4096`) scan for dead write-only `private var` struct fields.
    pub static fun scanWriteOnlyPrivateFields(_ src: Span<u8>, _ tokens: Span<u64>) -> u64
    spec { effects no_alloc, no_recursion } { DiagCodes.scanWriteOnlyPrivateFields(src, tokens) }

    /// Unread out-slot scan (`1` if a stack `Span` passed via `&out` is never read afterwards).
    pub static fun scanUnreadOutSlot(_ src: Span<u8>, _ tokens: Span<u64>) -> u64
    spec { effects no_alloc, no_recursion } { DiagCodes.scanUnreadOutSlot(src, tokens) }

    /// Locates the first function exceeding `W0016` CC limit (`> 12`), storing its exact measured CC score in `outCc[0]`.
    pub static fun measuredComplexSpanAndCc(_ src: Span<u8>, _ tokens: Span<u64>, outCc: inout Span<u32>) -> u64
    spec { effects no_alloc, no_recursion; requires outCc.count >= 1 } { DiagCodes.locateComplexFunSpanAndCc(src, tokens, &outCc) }

    /// Formats `W0016` diagnostic message `"[cyclomatic_complexity] measured <cc> > limit 12"` into `out[0..result)`.
    pub static fun formatW0016Message(measuredCc: u32, out: inout Span<u8>) -> usize
    spec { effects no_alloc, no_recursion } { DiagCodes.formatComplexMsg(cc: measuredCc, &out) }

    /// Extended correctness rule mask (`W0215..W0221`, bits `14..20` = `0x1FC000` = `2_080_768`).
    pub static fun strictCorrectnessMask() -> u64 spec { effects no_alloc, no_recursion; ensures result == 2_080_768 } { 2_080_768 }
    /// Full combined lint rule mask (`default 0..13` + `correctness W0215..W0221` = `2_097_151`).
    pub static fun allRulesMask() -> u64 spec { effects no_alloc, no_recursion; ensures result == 2_097_151 } { 2_097_151 }
    /// Runs `lintModuleWith` plus enabled Wave 124 correctness lints (`W0215..W0221`, bits `14..20`) masked by `ruleMask`.
    pub static fun lintModuleMasked(_ src: Span<u8>, _ tokens: Span<u64>, maximumFileLines: usize, maximumFunctionLines: usize, maximumComplexity: usize, checkTotal: bool, ruleMask: u64) -> u64
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 } {
        let base: u64 = SelfHostLinter.lintModuleWith(src, tokens, maximumFileLines: maximumFileLines, maximumFunctionLines: maximumFunctionLines, maximumComplexity: maximumComplexity, checkTotal: checkTotal) & (ruleMask & 16383)
        let corr: u64 = (ruleMask & 2_080_768) != 0 ? LintChecks.scanCorrectness(src, tokens, ruleMask: ruleMask) : 0
        base | corr
    }
    /// Lints an entire `.al` module with default thresholds (`ruleMask = 16383` preserved 100% compatible).
    pub static fun lintModule(_ src: Span<u8>, _ tokens: Span<u64>) -> u64
    spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 } {
        SelfHostLinter.lintModuleWith(src, tokens, maximumFileLines: SelfHostLinter.maximumFileLines(), maximumFunctionLines: SelfHostLinter.maxFunctionLines(), maximumComplexity: SelfHostLinter.maxComplexity(), checkTotal: true)
    }
}
/// Top-level C-ABI bootstrap entry point running the self-hosted `al` linter with default limits.
pub fun lintModule(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 } { SelfHostLinter.lintModule(src, tokens) }
/// Top-level C-ABI bootstrap entry point running the self-hosted `al` linter with configurable limits.
pub fun lintModuleWithLimits(_ src: Span<u8>, _ tokens: Span<u64>, maximumFileLines: usize, maximumFunctionLines: usize, maximumComplexity: usize, checkTotal: bool) -> u64 spec { effects no_alloc, no_recursion; requires src.count <= 1_000_000_000 && tokens.count <= 1_000_000_000 } {
    SelfHostLinter.lintModuleWith(src, tokens, maximumFileLines: maximumFileLines, maximumFunctionLines: maximumFunctionLines, maximumComplexity: maximumComplexity, checkTotal: checkTotal)
}
test "SelfHostLinter flags W0211 (bit 1024) on >80-line @inline(always) unless @inline(always, force)" {
    var src = Span<u8>(stack: 160)
    let hdr: Span<u8> = b"@inline(always) pub fun f() {"
    for i in 0..hdr.count { src[i] = hdr[i] }
    var p: usize = hdr.count
    for _ in 0..85 { src[p] = '\n'
        p +%= 1 }
    src[p] = '}'
    var toks = Span<u64>(stack: 11)
    toks[0] = ((32 as u64) << 56) | ((7 as u64) << 32) | 0
    toks[1] = ((35 as u64) << 56) | ((1 as u64) << 32) | 7
    toks[2] = ((25 as u64) << 56) | ((6 as u64) << 32) | 8
    toks[3] = ((36 as u64) << 56) | ((1 as u64) << 32) | 14
    toks[4] = ((3 as u64) << 56) | ((3 as u64) << 32) | 16
    toks[5] = ((4 as u64) << 56) | ((3 as u64) << 32) | 20
    toks[6] = ((25 as u64) << 56) | ((1 as u64) << 32) | 24
    toks[7] = ((35 as u64) << 56) | ((1 as u64) << 32) | 25
    toks[8] = ((36 as u64) << 56) | ((1 as u64) << 32) | 26
    toks[9] = ((33 as u64) << 56) | ((1 as u64) << 32) | 28
    toks[10] = ((34 as u64) << 56) | ((1 as u64) << 32) | (p as u64)
    expect((SelfHostLinter.lintModuleWith(src, toks, maximumFileLines: 500, maximumFunctionLines: 200, maximumComplexity: 12, checkTotal: true) & 1024) == 1024)
    toks[10] = ((34 as u64) << 56) | ((1 as u64) << 32) | 40
    expect((SelfHostLinter.lintModuleWith(src, toks, maximumFileLines: 500, maximumFunctionLines: 200, maximumComplexity: 12, checkTotal: true) & 1024) == 0)
    var fSrc = Span<u8>(stack: 180)
    let fHdr: Span<u8> = b"@inline(always, force) fun f() {"
    for i in 0..fHdr.count { fSrc[i] = fHdr[i] }
    var fp: usize = fHdr.count
    for _ in 0..85 { fSrc[fp] = '\n'
        fp +%= 1 }
    fSrc[fp] = '}'
    var fToks = Span<u64>(stack: 12)
    fToks[0] = ((32 as u64) << 56) | ((7 as u64) << 32) | 0
    fToks[1] = ((35 as u64) << 56) | ((1 as u64) << 32) | 7
    fToks[2] = ((25 as u64) << 56) | ((6 as u64) << 32) | 8
    fToks[3] = ((39 as u64) << 56) | ((1 as u64) << 32) | 14
    fToks[4] = ((25 as u64) << 56) | ((5 as u64) << 32) | 16
    fToks[5] = ((36 as u64) << 56) | ((1 as u64) << 32) | 21
    fToks[6] = ((4 as u64) << 56) | ((3 as u64) << 32) | 23
    fToks[7] = ((25 as u64) << 56) | ((1 as u64) << 32) | 27
    fToks[8] = ((35 as u64) << 56) | ((1 as u64) << 32) | 28
    fToks[9] = ((36 as u64) << 56) | ((1 as u64) << 32) | 29
    fToks[10] = ((33 as u64) << 56) | ((1 as u64) << 32) | 31
    fToks[11] = ((34 as u64) << 56) | ((1 as u64) << 32) | (fp as u64)
    expect((SelfHostLinter.lintModuleWith(fSrc, fToks, maximumFileLines: 500, maximumFunctionLines: 200, maximumComplexity: 12, checkTotal: true) & 1024) == 0)
    let eSrc: Span<u8> = "@export(\"C\") pub fun my_c_abi() { let bad_var = 1 }"
    var eToks = Span<u64>(stack: 12)
    eToks[0] = ((32 as u64) << 56) | ((7 as u64) << 32) | 0
    eToks[1] = ((35 as u64) << 56) | ((1 as u64) << 32) | 7
    eToks[2] = ((29 as u64) << 56) | ((3 as u64) << 32) | 8
    eToks[3] = ((36 as u64) << 56) | ((1 as u64) << 32) | 11
    eToks[4] = ((3 as u64) << 56) | ((3 as u64) << 32) | 13
    eToks[5] = ((4 as u64) << 56) | ((3 as u64) << 32) | 17
    eToks[6] = ((25 as u64) << 56) | ((8 as u64) << 32) | 21
    eToks[7] = ((35 as u64) << 56) | ((1 as u64) << 32) | 29
    eToks[8] = ((36 as u64) << 56) | ((1 as u64) << 32) | 30
    eToks[9] = ((33 as u64) << 56) | ((1 as u64) << 32) | 32
    eToks[10] = ((11 as u64) << 56) | ((3 as u64) << 32) | 34
    eToks[11] = ((25 as u64) << 56) | ((7 as u64) << 32) | 38
    expect(!LintChecks.hasSnakeCaseDecl(eSrc, eToks, at: 5) && LintChecks.hasSnakeCaseDecl(eSrc, eToks, at: 10))
    expect((SelfHostLinter.lintModuleMasked(eSrc, eToks, maximumFileLines: 500, maximumFunctionLines: 80, maximumComplexity: 12, checkTotal: true, ruleMask: SelfHostLinter.allRulesMask()) & 1048576) == 1048576)
    var ccMsg = Span<u8>(stack: 64)
    expect(SelfHostLinter.formatW0016Message(measuredCc: 14, &ccMsg) > 30 && ccMsg[33] == '1' && ccMsg[34] == '4')
}
