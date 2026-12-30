/// `al` `// style:...` directive filter for `al lint` and idempotent `al fix` engine (`t817`).
///
/// Honors `// style:disable` / `// style:enable` / `// al-lint: disable=` across multiline strings &
/// nested `/* */` comments, and provides `DriverLintDir.fixSource` / `DriverLintDir.runFix` for
/// safe `MachineApplicable` fixes (`FixProps`, `AlFormatter`, and opt-in `--suggest-specs`).
mod compiler.driver.al_lint_dir

use compiler.ast.arena
use compiler.ast.parse_mod
use compiler.driver.al_fs
use compiler.lexer.lexer
use compiler.lexer.token
use compiler.lint.diag_codes
use compiler.lint.fix_props
use compiler.lint.formatter
use compiler.lint.linter
use compiler.lint.style_linter
use compiler.verify.suggest_specs

/// `al` directive-aware wrapper around `SelfHostLinter` and idempotent `al fix` engine.
pub struct DriverLintDir {
    private static fun startsWith(_ src: Span<u8>, at lo: usize, to hi: usize, _ pat: Str) -> bool {
        var i: usize = 0
        while i < 256 limit 256 {
            let pb: u8 = (pat as *u8)[i]
            if pb == 0 { return true }
            if lo +% i >= hi || src[lo +% i] != pb { return false }
            i +%= 1
        }
        false
    }
    private static fun wordEq(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Str) -> bool {
        var i: usize = 0
        while i < 256 limit 256 {
            let pb: u8 = (pat as *u8)[i]
            if pb == 0 { return lo +% i == hi }
            if lo +% i >= hi || src[lo +% i] != pb { return false }
            i +%= 1
        }
        false
    }
    private static fun isSpace(_ b: u8) -> bool { b == 32 || b == 9 || b == 13 }
    private static fun trimLeft(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        while i < hi && DriverLintDir.isSpace(src[i]) limit 16_384 { i +%= 1 }
        i
    }
    private static fun findReasonSplit(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        while i +% 1 < hi limit 16_384 {
            if src[i] == 45 && src[i +% 1] == 45 && (i == lo || DriverLintDir.isSpace(src[i -% 1])) { return i }
            i +%= 1
        }
        hi
    }
    private static fun isStyleOnlyRuleLow(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool {
        DriverLintDir.wordEq(src, from: lo, to: hi, "format") || DriverLintDir.wordEq(src, from: lo, to: hi, "line_length")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "type_body_length") || DriverLintDir.wordEq(src, from: lo, to: hi, "nesting")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "trailing_whitespace") || DriverLintDir.wordEq(src, from: lo, to: hi, "trailing_newline")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "vertical_whitespace")
    }
    private static fun isStyleOnlyRule(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool {
        DriverLintDir.isStyleOnlyRuleLow(src, from: lo, to: hi) || DriverLintDir.wordEq(src, from: lo, to: hi, "redundant_semicolon")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "redundant_void_return") || DriverLintDir.wordEq(src, from: lo, to: hi, "unsorted_imports")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "indentation") || DriverLintDir.wordEq(src, from: lo, to: hi, "todo_comment")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "trailing_comma") || DriverLintDir.wordEq(src, from: lo, to: hi, "missing_doc_comment")
    }
    private static fun ruleMaskHi(_ src: Span<u8>, from lo: usize, to hi: usize) -> u64 {
        if DriverLintDir.wordEq(src, from: lo, to: hi, "naming_convention") || DriverLintDir.wordEq(src, from: lo, to: hi, "identifier_naming") { return 32 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "redundant_type_cast") { return 64 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "redundant_protocol_derive") { return 128 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "redundant_inline_dit") { return 256 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "compiler_seed_unsafe") { return 512 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "inline_budget_explosion") { return 1024 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "prefer_computed_property") { return 2048 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "write_only_private_field") { return 4096 }
        DriverLintDir.wordEq(src, from: lo, to: hi, "insecure_prng_in_crypto_context") ? 8192 : 0
    }
    private static fun ruleMaskForWord(_ src: Span<u8>, from lo: usize, to hi: usize) -> u64 {
        if DriverLintDir.wordEq(src, from: lo, to: hi, "all") || DriverLintDir.wordEq(src, from: lo, to: hi, "lint") { return 16383 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "file_length") { return 1 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "redundant_total") { return 2 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "parameter_count") { return 4 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "function_body_length") || DriverLintDir.wordEq(src, from: lo, to: hi, "function_length") { return 8 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "cyclomatic_complexity") { return 16 }
        DriverLintDir.ruleMaskHi(src, from: lo, to: hi)
    }
    private static fun skipRuleSep(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        while i < hi && (DriverLintDir.isSpace(src[i]) || src[i] == 44) limit 1024 { i +%= 1 }
        i
    }
    private static fun scanRuleWord(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        while i < hi && !DriverLintDir.isSpace(src[i]) && src[i] != 44 limit 512 { i +%= 1 }
        i
    }
    private static fun parseRuleMask(_ src: Span<u8>, from lo: usize, to reasonAt: usize) -> u64 {
        var i: usize = lo
        var mask: u64 = 0
        var sawSpecific = false
        var sawAnyToken = false
        while i < reasonAt limit 1024 {
            i = DriverLintDir.skipRuleSep(src, from: i, to: reasonAt)
            if i >= reasonAt { break }
            let start: usize = i
            i = DriverLintDir.scanRuleWord(src, from: i, to: reasonAt)
            sawAnyToken = true
            if DriverLintDir.wordEq(src, from: start, to: i, "lint") { if !sawSpecific { mask = 16383 } }
            else if !DriverLintDir.isStyleOnlyRule(src, from: start, to: i) {
                let bit: u64 = DriverLintDir.ruleMaskForWord(src, from: start, to: i)
                if bit == 0 { return 0 }
                mask = sawSpecific ? (mask | bit) : bit
                sawSpecific = true
            }
        }
        sawAnyToken ? mask : 16383
    }
    private static fun parseVerb(_ src: Span<u8>, at p: usize, to hi: usize) -> u64 {
        if DriverLintDir.startsWith(src, at: p, to: hi, "disable") { return 2 }
        if DriverLintDir.startsWith(src, at: p, to: hi, "ignore") { return 1 }
        DriverLintDir.startsWith(src, at: p, to: hi, "enable") ? 3 : 0
    }
    private static fun parseScope(_ src: Span<u8>, at rest: usize, to hi: usize, verb: u64) -> u64 {
        if rest >= hi || src[rest] != 58 { return verb == 1 ? 2 : 1 }
        if DriverLintDir.startsWith(src, at: rest, to: hi, ":file") { return 3 }
        if DriverLintDir.startsWith(src, at: rest, to: hi, ":next") { return 2 }
        DriverLintDir.startsWith(src, at: rest, to: hi, ":this") ? 4 : 0
    }
    private static fun parseDirectiveBody(_ src: Span<u8>, from rest: usize, to lineHi: usize, verb: u64, scope: u64) -> u64 {
        if rest < lineHi && !DriverLintDir.isSpace(src[rest]) { return 0 }
        let rAt: usize = DriverLintDir.findReasonSplit(src, from: rest, to: lineHi)
        let hasReason: bool = rAt +% 2 < lineHi && DriverLintDir.trimLeft(src, from: rAt +% 2, to: lineHi) < lineHi
        if verb != 3 && !hasReason { return 0 }
        let mask: u64 = DriverLintDir.parseRuleMask(src, from: rest, to: rAt)
        mask == 0 ? 0 : (mask | (verb << 16) | (scope << 24))
    }
    private static fun parseAlLintPragma(_ src: Span<u8>, from p0: usize, to lineHi: usize) -> u64 {
        let p: usize = DriverLintDir.trimLeft(src, from: p0, to: lineHi)
        if !DriverLintDir.startsWith(src, at: p, to: lineHi, "disable=") { return 0 }
        let re: usize = DriverLintDir.scanRuleWord(src, from: p +% 8, to: lineHi)
        let m: u64 = DriverLintDir.ruleMaskForWord(src, from: p +% 8, to: re)
        m == 0 ? 0 : (m | (2 << 16) | (2 << 24))
    }
    private static fun parseLineDirective(_ src: Span<u8>, from cmtAt: usize, to lineHi: usize) -> u64 {
        if cmtAt +% 8 >= lineHi || src[cmtAt] != 47 || src[cmtAt +% 1] != 47 { return 0 }
        let c: usize = DriverLintDir.trimLeft(src, from: cmtAt +% 2, to: lineHi)
        if DriverLintDir.startsWith(src, at: c, to: lineHi, "al-lint:") { return DriverLintDir.parseAlLintPragma(src, from: c +% 8, to: lineHi) }
        if !DriverLintDir.startsWith(src, at: c, to: lineHi, "style:") { return 0 }
        let verb: u64 = DriverLintDir.parseVerb(src, at: c +% 6, to: lineHi)
        if verb == 0 { return 0 }
        let afterVerb: usize = c +% 6 +% (verb == 2 ? 7 : 6)
        let scope: u64 = DriverLintDir.parseScope(src, at: afterVerb, to: lineHi, verb: verb)
        if scope == 0 { return 0 }
        DriverLintDir.parseDirectiveBody(src, from: (afterVerb < lineHi && src[afterVerb] == 58) ? (afterVerb +% 5) : afterVerb, to: lineHi, verb: verb, scope: scope)
    }
    private static fun scanSingleString(_ src: Span<u8>, from start: usize, to hi: usize) -> usize {
        var i: usize = start
        while i < hi limit 16_384 {
            if src[i] == 92 && i +% 1 < hi { i +%= 2 }
            else if src[i] == 34 { return i +% 1 }
            else { i +%= 1 }
        }
        hi
    }
    private static fun isTripleQuoteAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool { i +% 2 < hi && src[i] == 34 && src[i +% 1] == 34 && src[i +% 2] == 34 }
    private static fun isPairAt(_ src: Span<u8>, at i: usize, to hi: usize, _ a: u8, _ b: u8) -> bool { i +% 1 < hi && src[i] == a && src[i +% 1] == b }
    private static fun stepInTripleOrBlock(_ src: Span<u8>, at i: usize, to hi: usize, lex: inout Span<u64>) -> usize {
        if lex[0] != 0 {
            if DriverLintDir.isTripleQuoteAt(src, at: i, to: hi) { lex[0] = 0
                return i +% 3 }
            return i +% 1
        }
        if DriverLintDir.isPairAt(src, at: i, to: hi, 47, 42) { lex[1] +%= 1
            return i +% 2 }
        if DriverLintDir.isPairAt(src, at: i, to: hi, 42, 47) { lex[1] -%= 1
            return i +% 2 }
        i +% 1
    }
    private static fun scanLineComment(_ src: Span<u8>, from lo: usize, to hi: usize, lex: inout Span<u64>) -> usize {
        var i: usize = lo
        var sawCode = false
        while i < hi limit 32_768 {
            if lex[0] != 0 || lex[1] > 0 { i = DriverLintDir.stepInTripleOrBlock(src, at: i, to: hi, &lex) }
            else if DriverLintDir.isPairAt(src, at: i, to: hi, 47, 47) { return sawCode ? hi : i }
            else if DriverLintDir.isPairAt(src, at: i, to: hi, 47, 42) { lex[1] = 1
                i +%= 2 }
            else if DriverLintDir.isTripleQuoteAt(src, at: i, to: hi) { sawCode = true
                lex[0] = 1
                i +%= 3 }
            else if src[i] == 34 { sawCode = true
                i = DriverLintDir.scanSingleString(src, from: i +% 1, to: hi) }
            else { if !DriverLintDir.isSpace(src[i]) { sawCode = true }
                i +%= 1 }
        }
        hi
    }
    private static fun stepFunctionMask(_ src: Span<u8>, lineStart: usize, pos: usize, cmtAt: usize, state: inout Span<u64>) {
        let d: u64 = cmtAt < pos ? DriverLintDir.parseLineDirective(src, from: cmtAt, to: pos) : 0
        let prevNext: u64 = state[1]
        state[1] = 0
        if d != 0 {
            let m: u64 = d & 16383
            let v: u64 = (d >> 16) & 7
            let sc: u64 = (d >> 24) & 7
            if v == 3 { state[0] &= (16383 ^ m) }
            else if sc == 2 { state[1] = m }
            else if sc == 1 || sc == 3 { state[0] |= m }
            return
        }
        if DriverLintDir.trimLeft(src, from: lineStart, to: pos) == pos || cmtAt < pos { state[1] = prevNext }
    }
    private static fun isLineFunctionSuppressed(_ src: Span<u8>, targetByte: usize, ruleBit: u64) -> bool {
        var state = Span<u64>(stack: 2)
        var lex = Span<u64>(stack: 2)
        var lineStart: usize = 0
        var pos: usize = 0
        while pos <= src.count limit 8_388_608 {
            if pos == src.count || src[pos] == 10 {
                if targetByte >= lineStart && targetByte <= pos { return ((state[0] | state[1]) & ruleBit) != 0 }
                let cmtAt: usize = DriverLintDir.scanLineComment(src, from: lineStart, to: pos, &lex)
                DriverLintDir.stepFunctionMask(src, lineStart: lineStart, pos: pos, cmtAt: cmtAt, &state)
                if pos == src.count { break }
                lineStart = pos +% 1
            }
            pos +%= 1
        }
        false
    }
    private static fun fileSuppressedMask(_ src: Span<u8>) -> u64 {
        var sup: u64 = 0
        var lex = Span<u64>(stack: 2)
        var lineStart: usize = 0
        var pos: usize = 0
        while pos <= src.count limit 8_388_608 {
            if pos == src.count || src[pos] == 10 {
                let cmtAt: usize = DriverLintDir.scanLineComment(src, from: lineStart, to: pos, &lex)
                let d: u64 = cmtAt < pos ? DriverLintDir.parseLineDirective(src, from: cmtAt, to: pos) : 0
                if d != 0 {
                    let m: u64 = d & 16383
                    if ((d >> 16) & 7) == 3 { sup &= (16383 ^ m) }
                    else if ((d >> 24) & 7) == 3 { sup |= m }
                }
                if pos == src.count { break }
                lineStart = pos +% 1
            }
            pos +%= 1
        }
        sup
    }
    private static fun auditAllFunsWithDirectives(_ src: Span<u8>, _ tokens: Span<u64>, maxFnLines: usize, maxComplexity: usize, checkTotal: bool) -> u64 {
        var fnMask: u64 = 0
        for i in 0..tokens.count {
            let isNative: bool = i > 0 && isWord(src, tokens[i -% 1], expected: 0x65766974616e, expectedLength: 6)
            if tokenKind(tokens[i]) == 4 && !isNative {
                let fm: u64 = SelfHostLinter.auditFunctionWith(src, tokens, at: i, maximumFunctionLines: maxFnLines, maximumComplexity: maxComplexity, checkTotal: checkTotal)
                let off: usize = tokenOffset(tokens[i])
                if (fm & 8) != 0 && !DriverLintDir.isLineFunctionSuppressed(src, targetByte: off, ruleBit: 8) { fnMask |= 8 }
                if (fm & 16) != 0 && !DriverLintDir.isLineFunctionSuppressed(src, targetByte: off, ruleBit: 16) { fnMask |= 16 }
                if (fm & 2048) != 0 && !DriverLintDir.isLineFunctionSuppressed(src, targetByte: off, ruleBit: 2048) { fnMask |= 2048 }
            }
        }
        fnMask
    }
    private static fun auditWriteOnlyWithDirectives(_ src: Span<u8>, _ tokens: Span<u64>) -> u64 {
        var pos: usize = DiagCodes.findWriteOnlyPrivateField(src, tokens, from: 0)
        while pos < tokens.count limit 256 {
            if !DriverLintDir.isLineFunctionSuppressed(src, targetByte: tokenOffset(tokens[pos]), ruleBit: 4096) { return 4096 }
            pos = DiagCodes.findWriteOnlyPrivateField(src, tokens, from: pos +% 1)
        }
        0
    }

    /// Runs `SelfHostLinter` honoring `// style:disable:file` and per-function/field `// style:disable:next` / `// al-lint: disable=` directives.
    pub static fun lintModuleHonoringDirectives(_ src: Span<u8>, _ tokens: Span<u64>, maxFileLines: usize, maxFnLines: usize, maxComplexity: usize, checkTotal: bool) -> u64 {
        let raw: u64 = SelfHostLinter.lintModuleWith(src, tokens, maximumFileLines: maxFileLines, maximumFunctionLines: maxFnLines, maximumComplexity: maxComplexity, checkTotal: checkTotal)
        if raw == 0 { return 0 }
        let fileSup: u64 = DriverLintDir.fileSuppressedMask(src)
        var mask: u64 = raw & (16383 ^ fileSup)
        if (mask & 2072) != 0 { mask = (mask & (16383 ^ 2072)) | (DriverLintDir.auditAllFunsWithDirectives(src, tokens, maxFnLines: maxFnLines, maxComplexity: maxComplexity, checkTotal: checkTotal) & (16383 ^ fileSup)) }
        if (mask & 4096) != 0 { mask = (mask & (16383 ^ 4096)) | DriverLintDir.auditWriteOnlyWithDirectives(src, tokens) }
        mask
    }
    private static fun pushRuleWord(_ name: Span<u8>, first: bool, out: inout Span<u8>, pos: usize) -> usize {
        var p: usize = pos
        if !first && p < out.count { out[p] = 44
            p +%= 1 }
        for i in 0..name.count { if p < out.count { out[p] = name[i]
            p +%= 1 } }
        p
    }
    private static fun ruleNameBytes(_ bit: u32) -> Span<u8> {
        switch bit {
            case 1 { b"file_length" }
            case 2 { b"redundant_total" }
            case 4 { b"parameter_count" }
            case 8 { b"function_body_length" }
            case 16 { b"cyclomatic_complexity" }
            case 32 { b"naming_convention" }
            case 64 { b"redundant_type_cast" }
            case 128 { b"redundant_protocol_derive" }
            case 256 { b"redundant_inline_dit" }
            case 512 { b"compiler_seed_unsafe" }
            case 1024 { b"inline_budget_explosion" }
            case 2048 { b"prefer_computed_property" }
            case 4096 { b"write_only_private_field" }
            default { b"insecure_prng_in_crypto_context" }
        }
    }

    /// Formats a lint bitmask as NUL-terminated `" [rule1,rule2]"` into `out` for human-readable `al lint` diagnostics.
    pub static fun formatLintMask(_ mask: u32, out: inout Span<u8>) -> usize {
        if out.count < 4 { return 0 }
        out[0] = 32
        out[1] = 91
        var p: usize = 2
        var first = true
        for shift in 0..14 {
            let bit: u32 = 1 << (shift as u32)
            if (mask & bit) != 0 { p = DriverLintDir.pushRuleWord(DriverLintDir.ruleNameBytes(bit), first: first, &out, pos: p)
                first = false }
        }
        if p +% 1 < out.count { out[p] = 93
            out[p +% 1] = 0
            return p +% 1 }
        out[out.count -% 1] = 0
        p
    }

    /// Parses `--migrate-props` (`1`), `--dry-run` (`2`), `--suggest-specs` (`4`), or `--no-format` (`8`).
    pub static fun parseFixFlag(_ arg: Str) -> u32 {
        var b = Span<u8>(stack: 24)
        var n: usize = 0
        while n < 24 && (arg as *u8)[n] != 0 limit 24 { b[n] = (arg as *u8)[n]
            n +%= 1 }
        if n == 15 && DriverLintDir.wordEq(b, from: 0, to: n, "--migrate-props") { return 1 }
        if n == 9 && DriverLintDir.wordEq(b, from: 0, to: n, "--dry-run") { return 2 }
        if n == 15 && DriverLintDir.wordEq(b, from: 0, to: n, "--suggest-specs") { return 4 }
        (n == 11 && DriverLintDir.wordEq(b, from: 0, to: n, "--no-format")) ? 8 : 0
    }

    /// Runs `FixProps.migrateProps` for `al fix --migrate-props` (caller discards `out` when `--dry-run`).
    pub static fun migratePropsSource(_ src: Span<u8>, _ tokens: Span<u64>, out: inout Span<u8>, outCounts: inout Span<usize>) -> usize
    spec { effects no_alloc, no_recursion; requires outCounts.count >= 2 } { FixProps.migrateProps(src, tokens, &out, &outCounts) }

    private static fun copyRange(_ src: Span<u8>, lo: usize, hi: usize, out: inout Span<u8>, pos: usize) -> usize {
        var p: usize = pos
        let lim: usize = hi <= src.count ? hi : src.count
        for i in lo..lim { if p < out.count { out[p] = src[i]
            p +%= 1 } }
        p
    }

    private static fun extractFirstReq(_ sug: Span<u8>, sugLen: usize, outLoHi: inout Span<usize>) -> bool {
        var i: usize = 0
        while i +% 9 <= sugLen && i < sug.count limit 2048 {
            if DriverLintDir.startsWith(sug, at: i, to: sugLen, "requires ") {
                var e: usize = i +% 9
                while e < sugLen && sug[e] != 10 && sug[e] != 13 limit 1024 { e +%= 1 }
                outLoHi[0] = i
                outLoHi[1] = e
                return e > i +% 9
            }
            i +%= 1
        }
        false
    }

    private static fun trySuggestFnSpec(
        _ src: Span<u8>, _ toks: Span<u64>, _ ast: Span<u32>, _ ext: Span<u32>, d: u32, cursor: usize,
        sug: inout Span<u8>, rq: inout Span<usize>
    ) -> usize {
        if AstArena.nodeKind(ast, d) != AstKind.funDeclaration { return 0 }
        let mOff = AstArena.nodeA(ast, d) as usize
        if mOff +% 3 >= ext.count || ext[mOff +% 3] != 0 { return 0 }
        let bodyTok = AstArena.nodeToken(ast, AstArena.nodeB(ast, d)) as usize
        if bodyTok >= toks.count { return 0 }
        let bOff: usize = tokenOffset(toks[bodyTok])
        if bOff < cursor || bOff >= src.count || src[bOff] != 123 { return 0 }
        var sugLen = Span<usize>(stack: 1)
        if SuggestSpecs.suggestForFunction(src, toks, ast, ext, fnNode: d, &sug, &sugLen) == 0 { return 0 }
        DriverLintDir.extractFirstReq(sug, sugLen: sugLen[0], &rq) ? bOff : 0
    }

    /// Inserts `SuggestSpecs` `spec { requires ... }` clauses before bodies of spec-free functions (idempotent).
    pub static fun insertSuggestedSpecs(_ src: Span<u8>, out: inout Span<u8>, outInserted: inout Span<usize>) -> usize {
        outInserted[0] = 0
        var toks = Span<u64>(heap: 65_536)
        var scratch = Span<u8>(heap: 16_384)
        let tn: usize = lexTokenize(src, &toks, &scratch)
        if tn == 0 { return DriverLintDir.copyRange(src, lo: 0, hi: src.count, &out, pos: 0) }
        var ast = Span<u32>(heap: 131_072)
        var ext = Span<u32>(heap: 131_072)
        var st = Span<u32>(stack: 16)
        let root: u32 = AstModParser.parseModule(src, toks[0..tn], &ast, &ext, &st)
        if root == 0 || st[3] != 0 { return DriverLintDir.copyRange(src, lo: 0, hi: src.count, &out, pos: 0) }
        let dOff = AstArena.nodeA(ast, root) as usize
        let dCnt = AstArena.nodeB(ast, root) as usize
        var cursor: usize = 0
        var wp: usize = 0
        var sug = Span<u8>(stack: 2048)
        var rq = Span<usize>(stack: 2)
        for i in 0..dCnt {
            if dOff +% i >= ext.count { break }
            let bOff: usize = DriverLintDir.trySuggestFnSpec(src, toks[0..tn], ast, ext, d: ext[dOff +% i], cursor: cursor, &sug, &rq)
            if bOff > 0 {
                wp = DriverLintDir.copyRange(src, lo: cursor, hi: bOff, &out, pos: wp)
                wp = DriverLintDir.copyRange(b"spec { ", lo: 0, hi: 7, &out, pos: wp)
                wp = DriverLintDir.copyRange(sug, lo: rq[0], hi: rq[1], &out, pos: wp)
                wp = DriverLintDir.copyRange(b" } ", lo: 0, hi: 3, &out, pos: wp)
                cursor = bOff
                outInserted[0] +%= 1
            }
        }
        DriverLintDir.copyRange(src, lo: cursor, hi: src.count, &out, pos: wp)
    }

    private static fun bytesEqual(_ a: Span<u8>, _ b: Span<u8>, len: usize) -> bool {
        if a.count != len || len > b.count { return false }
        for i in 0..len { if a[i] != b[i] { return false } }
        true
    }

    /// Applies safe `MachineApplicable` fixes (`FixProps`, opt-in `--suggest-specs`, and `AlFormatter`) idempotently.
    /// `outStats`: `[0]=propsMigrated`, `[1]=specsInserted`, `[2]=changed (0|1)`.
    pub static fun fixSource(_ src: Span<u8>, flags: u32, out: inout Span<u8>, outStats: inout Span<usize>) -> usize {
        for k in 0..3 { outStats[k] = 0 }
        var cur = Span<u8>(heap: 524_288)
        var tmp = Span<u8>(heap: 524_288)
        var curLen: usize = DriverLintDir.copyRange(src, lo: 0, hi: src.count, &cur, pos: 0)
        var toks = Span<u64>(heap: 65_536)
        var scratch = Span<u8>(heap: 16_384)
        let tn: usize = lexTokenize(cur[0..curLen], &toks, &scratch)
        var propCnt = Span<usize>(stack: 2)
        if tn > 0 {
            let pLen: usize = FixProps.migrateProps(cur[0..curLen], toks[0..tn], &tmp, &propCnt)
            if pLen > 0 && propCnt[0] > 0 { curLen = DriverLintDir.copyRange(tmp[0..pLen], lo: 0, hi: pLen, &cur, pos: 0)
                outStats[0] = propCnt[0] }
        }
        if (flags & 4) != 0 {
            var ins = Span<usize>(stack: 1)
            let sLen: usize = DriverLintDir.insertSuggestedSpecs(cur[0..curLen], &tmp, &ins)
            if sLen > 0 && ins[0] > 0 { curLen = DriverLintDir.copyRange(tmp[0..sLen], lo: 0, hi: sLen, &cur, pos: 0)
                outStats[1] = ins[0] }
        }
        var fCfg = Span<u32>(stack: 16)
        AlStyleLinter.fillDefaultConfig(&fCfg)
        let finalLen: usize = (flags & 8) == 0 ? AlFormatter.formatSource(cur[0..curLen], &out, fCfg) : DriverLintDir.copyRange(cur[0..curLen], lo: 0, hi: curLen, &out, pos: 0)
        outStats[2] = DriverLintDir.bytesEqual(src, out, len: finalLen) ? 0 : 1
        finalLen
    }

    /// CLI entrypoint for `al fix [--migrate-props] [--suggest-specs] [--dry-run] <files...>`.
    pub static fun runFix(argc: i32, _ argv: Str) -> i32 {
        let argvPtr = argv as *u64
        var flags: u32 = 0
        for i in 2..(argc > 2 ? (argc as usize) : 2) { flags |= DriverLintDir.parseFixFlag(argvPtr[i] as Str) }
        var srcBuf = Span<u8>(heap: 524_288)
        var outBuf = Span<u8>(heap: 524_288)
        var stats = Span<usize>(stack: 3)
        var fixedFiles: u32 = 0
        for j in 2..(argc > 2 ? (argc as usize) : 2) {
            let p = argvPtr[j] as Str
            if (p as *u8)[0] != 45 {
                let nRead: usize = DriverFS.readFileInto(p, &srcBuf, at: 0)
                if nRead > 0 {
                    let nOut: usize = DriverLintDir.fixSource(srcBuf[0..nRead], flags: flags, &outBuf, &stats)
                    if stats[2] != 0 { fixedFiles +%= 1
                        if (flags & 2) == 0 { let _w: bool = DriverFS.writeFile(p, outBuf[0..nOut], byteCount: nOut) } }
                }
            }
        }
        DriverFS.printStr((flags & 2) != 0 ? "al fix --dry-run: " : "al fix: ")
        DriverFS.printU32(fixedFiles)
        DriverFS.printStr(" files updated\n")
        0
    }
}

test "DriverLintDir honors directives and applies idempotent MachineApplicable + --suggest-specs fixes" {
    var toks = Span<u64>(stack: 64)
    var scratch = Span<u8>(stack: 8)
    let clean: Span<u8> = b"mod demo\npub fun addOne(_ x: u64) -> u64 { x +% 1 }\n"
    let tn: usize = lexTokenize(clean, &toks, &scratch)
    expect(DriverLintDir.lintModuleHonoringDirectives(clean, toks[0..tn], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) == 0)
    let gSrc: Span<u8> = b"mod d\nstruct S { pub fun isEmpty() -> bool { true } }\n"
    let tn3: usize = lexTokenize(gSrc, &toks, &scratch)
    expect((DriverLintDir.lintModuleHonoringDirectives(gSrc, toks[0..tn3], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) & 2048) == 2048)
    var out1 = Span<u8>(stack: 512)
    var out2 = Span<u8>(stack: 512)
    var st = Span<usize>(stack: 3)
    let n1: usize = DriverLintDir.fixSource(gSrc, flags: 1, &out1, &st)
    expect(n1 > 0 && st[0] == 1 && st[2] == 1)
    let n2: usize = DriverLintDir.fixSource(out1[0..n1], flags: 1, &out2, &st)
    expect(n2 == n1 && st[2] == 0)
    expect(DriverLintDir.parseFixFlag("--migrate-props") == 1 && DriverLintDir.parseFixFlag("--dry-run") == 2 && DriverLintDir.parseFixFlag("--suggest-specs") == 4)
}
