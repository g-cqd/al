/// `al` `// style:...` directive filter for `al lint` (honors `-- <reason>` suppressions).
///
/// Directive scanner honoring `// style:disable` / `// style:enable` pragmas across multiline strings & nested `/* */`.
/// block comments across full source buffers (no 64 KiB cap), requires strict word boundaries after
/// verbs/scopes, keeps `format`-only directives from suppressing lint rules, and requires `-- <reason>`.
proven mod compiler.driver.al_lint_dir

use compiler.lexer.lexer
use compiler.lexer.token
use compiler.lint.diag_codes
use compiler.lint.fix_props
use compiler.lint.linter

/// `al` directive-aware wrapper around `SelfHostLinter` for `al_cli`.
pub struct DriverLintDir {
    private static fun startsWith(_ src: Span<u8>, at lo: usize, to hi: usize, _ pat: Str) -> bool {
        var i: usize = 0
        for i < 64 limit 64 {
            let pb: u8 = (pat as *u8)[i]
            if pb == 0 { return true }
            if lo +% i >= hi || src[lo +% i] != pb { return false }
            i +%= 1
        }
        false
    }

    private static fun wordEq(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Str) -> bool {
        var i: usize = 0
        for i < 64 limit 64 {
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
        for i < hi && DriverLintDir.isSpace(src[i]) limit 4096 { i +%= 1 }
        i
    }

    private static fun findReasonSplit(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i +% 1 < hi limit 4096 {
            if src[i] == 45 && src[i +% 1] == 45 && (i == lo || DriverLintDir.isSpace(src[i -% 1])) { return i }
            i +%= 1
        }
        hi
    }

    private static fun isStyleOnlyRuleLow(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool {
        DriverLintDir.wordEq(src, from: lo, to: hi, "format")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "line_length")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "type_body_length")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "nesting")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "trailing_whitespace")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "trailing_newline")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "vertical_whitespace")
    }

    private static fun isStyleOnlyRule(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool {
        DriverLintDir.isStyleOnlyRuleLow(src, from: lo, to: hi)
            || DriverLintDir.wordEq(src, from: lo, to: hi, "redundant_semicolon")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "redundant_void_return")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "unsorted_imports")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "indentation")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "todo_comment")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "trailing_comma")
            || DriverLintDir.wordEq(src, from: lo, to: hi, "missing_doc_comment")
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
        0
    }

    private static fun ruleMaskForWord(_ src: Span<u8>, from lo: usize, to hi: usize) -> u64 {
        if DriverLintDir.wordEq(src, from: lo, to: hi, "all") || DriverLintDir.wordEq(src, from: lo, to: hi, "lint") { return 8191 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "file_length") { return 1 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "redundant_total") { return 2 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "parameter_count") { return 4 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "function_body_length") || DriverLintDir.wordEq(src, from: lo, to: hi, "function_length") { return 8 }
        if DriverLintDir.wordEq(src, from: lo, to: hi, "cyclomatic_complexity") { return 16 }
        DriverLintDir.ruleMaskHi(src, from: lo, to: hi)
    }

    private static fun skipRuleSep(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && (DriverLintDir.isSpace(src[i]) || src[i] == 44) limit 256 { i +%= 1 }
        i
    }

    private static fun scanRuleWord(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && !DriverLintDir.isSpace(src[i]) && src[i] != 44 limit 128 { i +%= 1 }
        i
    }

    private static fun parseRuleMask(_ src: Span<u8>, from lo: usize, to reasonAt: usize) -> u64 {
        var i: usize = lo
        var mask: u64 = 0
        var sawSpecific = false
        var sawAnyToken = false
        for i < reasonAt limit 256 {
            i = DriverLintDir.skipRuleSep(src, from: i, to: reasonAt)
            if i >= reasonAt {
                break
            }
            let start: usize = i
            i = DriverLintDir.scanRuleWord(src, from: i, to: reasonAt)
            sawAnyToken = true
            if DriverLintDir.wordEq(src, from: start, to: i, "lint") {
                if !sawSpecific {
                    mask = 8191
                }
            } else if !DriverLintDir.isStyleOnlyRule(src, from: start, to: i) {
                let bit: u64 = DriverLintDir.ruleMaskForWord(src, from: start, to: i)
                if bit == 0 {
                    return 0
                }
                mask = sawSpecific ? (mask | bit) : bit
                sawSpecific = true
            }
        }
        sawAnyToken ? mask : 8191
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
        let rs: usize = p +% 8
        let re: usize = DriverLintDir.scanRuleWord(src, from: rs, to: lineHi)
        let m: u64 = DriverLintDir.ruleMaskForWord(src, from: rs, to: re)
        m == 0 ? 0 : (m | (2 << 16) | (2 << 24))
    }

    private static fun parseLineDirective(_ src: Span<u8>, from cmtAt: usize, to lineHi: usize) -> u64 {
        if cmtAt +% 8 >= lineHi || src[cmtAt] != 47 || src[cmtAt +% 1] != 47 { return 0 }
        let c: usize = DriverLintDir.trimLeft(src, from: cmtAt +% 2, to: lineHi)
        if DriverLintDir.startsWith(src, at: c, to: lineHi, "al-lint:") {
            return DriverLintDir.parseAlLintPragma(src, from: c +% 8, to: lineHi)
        }
        if !DriverLintDir.startsWith(src, at: c, to: lineHi, "style:") { return 0 }
        let p: usize = c +% 6
        let verb: u64 = DriverLintDir.parseVerb(src, at: p, to: lineHi)
        if verb == 0 { return 0 }
        let afterVerb: usize = p +% (verb == 2 ? 7 : 6)
        let scope: u64 = DriverLintDir.parseScope(src, at: afterVerb, to: lineHi, verb: verb)
        if scope == 0 { return 0 }
        let rest: usize = (afterVerb < lineHi && src[afterVerb] == 58) ? (afterVerb +% 5) : afterVerb
        DriverLintDir.parseDirectiveBody(src, from: rest, to: lineHi, verb: verb, scope: scope)
    }

    private static fun scanSingleString(_ src: Span<u8>, from start: usize, to hi: usize) -> usize {
        var i: usize = start
        for i < hi limit 4096 {
            if src[i] == 92 && i +% 1 < hi { i +%= 2 }
            else if src[i] == 34 { return i +% 1 }
            else { i +%= 1 }
        }
        hi
    }

    private static fun isTripleQuoteAt(_ src: Span<u8>, at i: usize, to hi: usize) -> bool {
        i +% 2 < hi && src[i] == 34 && src[i +% 1] == 34 && src[i +% 2] == 34
    }

    private static fun isPairAt(_ src: Span<u8>, at i: usize, to hi: usize, _ a: u8, _ b: u8) -> bool {
        i +% 1 < hi && src[i] == a && src[i +% 1] == b
    }

    private static fun stepInTripleOrBlock(_ src: Span<u8>, at i: usize, to hi: usize, lex: inout Span<u64>) -> usize {
        if lex[0] != 0 {
            if DriverLintDir.isTripleQuoteAt(src, at: i, to: hi) {
                lex[0] = 0
                return i +% 3
            }
            return i +% 1
        }
        if DriverLintDir.isPairAt(src, at: i, to: hi, 47, 42) {
            lex[1] +%= 1
            return i +% 2
        }
        if DriverLintDir.isPairAt(src, at: i, to: hi, 42, 47) {
            lex[1] -%= 1
            return i +% 2
        }
        i +% 1
    }

    private static fun scanLineComment(_ src: Span<u8>, from lo: usize, to hi: usize, lex: inout Span<u64>) -> usize {
        var i: usize = lo
        var sawCode = false
        for i < hi limit 8192 {
            if lex[0] != 0 || lex[1] > 0 {
                i = DriverLintDir.stepInTripleOrBlock(src, at: i, to: hi, &lex)
            } else if DriverLintDir.isPairAt(src, at: i, to: hi, 47, 47) {
                return sawCode ? hi : i
            } else if DriverLintDir.isPairAt(src, at: i, to: hi, 47, 42) {
                lex[1] = 1
                i +%= 2
            } else if DriverLintDir.isTripleQuoteAt(src, at: i, to: hi) {
                sawCode = true
                lex[0] = 1
                i +%= 3
            } else if src[i] == 34 {
                sawCode = true
                i = DriverLintDir.scanSingleString(src, from: i +% 1, to: hi)
            } else {
                if !DriverLintDir.isSpace(src[i]) {
                    sawCode = true
                }
                i +%= 1
            }
        }
        hi
    }

    private static fun stepFunctionMask(_ src: Span<u8>, lineStart: usize, pos: usize, cmtAt: usize, state: inout Span<u64>) {
        let d: u64 = cmtAt < pos ? DriverLintDir.parseLineDirective(src, from: cmtAt, to: pos) : 0
        let prevNext: u64 = state[1]
        state[1] = 0
        if d != 0 {
            let m: u64 = d & 8191
            let v: u64 = (d >> 16) & 7
            let sc: u64 = (d >> 24) & 7
            if v == 3 { state[0] &= (8191 ^ m) }
            else if sc == 2 { state[1] = m }
            else if sc == 1 || sc == 3 { state[0] |= m }
            return
        }
        let trimmed: usize = DriverLintDir.trimLeft(src, from: lineStart, to: pos)
        if trimmed == pos || cmtAt < pos { state[1] = prevNext }
    }

    private static fun isLineFunctionSuppressed(_ src: Span<u8>, targetByte: usize, ruleBit: u64) -> bool {
        var state = Span<u64>(stack: 2)
        var lex = Span<u64>(stack: 2)
        var lineStart: usize = 0
        var pos: usize = 0
        for pos <= src.count limit 2_097_152 {
            if pos == src.count || src[pos] == 10 {
                let curSup: u64 = state[0] | state[1]
                if targetByte >= lineStart && targetByte <= pos {
                    return (curSup & ruleBit) != 0
                }
                let cmtAt: usize = DriverLintDir.scanLineComment(src, from: lineStart, to: pos, &lex)
                DriverLintDir.stepFunctionMask(src, lineStart: lineStart, pos: pos, cmtAt: cmtAt, &state)
                if pos == src.count {
                    break
                }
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
        for pos <= src.count limit 2_097_152 {
            if pos == src.count || src[pos] == 10 {
                let cmtAt: usize = DriverLintDir.scanLineComment(src, from: lineStart, to: pos, &lex)
                let d: u64 = cmtAt < pos ? DriverLintDir.parseLineDirective(src, from: cmtAt, to: pos) : 0
                if d != 0 {
                    let m: u64 = d & 8191
                    let v: u64 = (d >> 16) & 7
                    let sc: u64 = (d >> 24) & 7
                    if v == 3 { sup &= (8191 ^ m) }
                    else if sc == 3 { sup |= m }
                }
                if pos == src.count {
                    break
                }
                lineStart = pos +% 1
            }
            pos +%= 1
        }
        sup
    }

    private static fun auditAllFunsWithDirectives(
        _ src: Span<u8>, _ tokens: Span<u64>, maxFnLines: usize, maxComplexity: usize, checkTotal: bool
    ) -> u64 {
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
        for pos < tokens.count limit 64 {
            if !DriverLintDir.isLineFunctionSuppressed(src, targetByte: tokenOffset(tokens[pos]), ruleBit: 4096) { return 4096 }
            pos = DiagCodes.findWriteOnlyPrivateField(src, tokens, from: pos +% 1)
        }
        0
    }

    /// Runs `SelfHostLinter` honoring `// style:disable:file` and per-function/field `// style:disable:next` / `// al-lint: disable=` directives.
    pub static fun lintModuleHonoringDirectives(
        _ src: Span<u8>, _ tokens: Span<u64>,
        maxFileLines: usize, maxFnLines: usize, maxComplexity: usize, checkTotal: bool
    ) -> u64 {
        let raw: u64 = SelfHostLinter.lintModuleWith(src, tokens, maximumFileLines: maxFileLines, maximumFunctionLines: maxFnLines, maximumComplexity: maxComplexity, checkTotal: checkTotal)
        if raw == 0 { return 0 }
        let fileSup: u64 = DriverLintDir.fileSuppressedMask(src)
        var mask: u64 = raw & (8191 ^ fileSup)
        if (mask & 2072) != 0 {
            let fnMask: u64 = DriverLintDir.auditAllFunsWithDirectives(src, tokens, maxFnLines: maxFnLines, maxComplexity: maxComplexity, checkTotal: checkTotal)
            mask = (mask & (8191 ^ 2072)) | (fnMask & (8191 ^ fileSup))
        }
        if (mask & 4096) != 0 { mask = (mask & (8191 ^ 4096)) | DriverLintDir.auditWriteOnlyWithDirectives(src, tokens) }
        mask
    }

    private static fun pushRuleWord(_ name: Span<u8>, first: bool, out: inout Span<u8>, pos: usize) -> usize {
        var p: usize = pos
        if !first && p < out.count {
            out[p] = 44
            p +%= 1
        }
        for i in 0..name.count {
            if p < out.count {
                out[p] = name[i]
                p +%= 1
            }
        }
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
            default { b"write_only_private_field" }
        }
    }

    /// Formats a lint bitmask as NUL-terminated `" [rule1,rule2]"` into `out` for human-readable `al lint` diagnostics.
    pub static fun formatLintMask(_ mask: u32, out: inout Span<u8>) -> usize {
        if out.count < 4 { return 0 }
        out[0] = 32
        out[1] = 91
        var p: usize = 2
        var first = true
        for shift in 0..13 {
            let bit: u32 = 1 << (shift as u32)
            if (mask & bit) != 0 {
                p = DriverLintDir.pushRuleWord(DriverLintDir.ruleNameBytes(bit), first: first, &out, pos: p)
                first = false
            }
        }
        if p +% 1 < out.count {
            out[p] = 93
            out[p +% 1] = 0
            return p +% 1
        }
        out[out.count -% 1] = 0
        p
    }

    /// Parses `--migrate-props` (`1`) or `--dry-run` (`2`) for `al fix --migrate-props <path> [--dry-run]`.
    pub static fun parseFixFlag(_ arg: Str) -> u32 {
        var b = Span<u8>(stack: 24)
        var n: usize = 0
        for n < 24 && (arg as *u8)[n] != 0 limit 24 {
            b[n] = (arg as *u8)[n]
            n +%= 1
        }
        if n == 15 && DriverLintDir.wordEq(b, from: 0, to: n, "--migrate-props") { return 1 }
        if n == 9 && DriverLintDir.wordEq(b, from: 0, to: n, "--dry-run") { return 2 }
        0
    }

    /// Runs `FixProps.migrateProps` for `al fix --migrate-props` (caller discards `out` when `--dry-run`).
    pub static fun migratePropsSource(
        _ src: Span<u8>, _ tokens: Span<u64>, out: inout Span<u8>, outCounts: inout Span<usize>
    ) -> usize
    spec { effects no_alloc, no_recursion; requires outCounts.count >= 2 } {
        FixProps.migrateProps(src, tokens, &out, &outCounts)
    }
}

test "DriverLintDir accepts clean module and honors directive suppression" {
    let clean: Span<u8> = b"mod demo\npub fun addOne(_ x: u64) -> u64 { x +% 1 }\n"
    var toks = Span<u64>(stack: 64)
    var scratch = Span<u8>(stack: 8)
    let tn: usize = al_lex_tokenize(clean, &toks, &scratch)
    let m0: u64 = DriverLintDir.lintModuleHonoringDirectives(clean, toks[0..tn], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false)
    expect(m0 == 0)
    let badName: Span<u8> = b"mod demo\npub fun bad_snake(_ x: u64) -> u64 { x +% 1 }\n"
    let tn2: usize = al_lex_tokenize(badName, &toks, &scratch)
    let m1: u64 = DriverLintDir.lintModuleHonoringDirectives(badName, toks[0..tn2], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false)
    expect(m1 != 0)
    // W0212 active default enforcement fires on pure O(1) 0-arg getter `isEmpty()` and respects protocol/extend/directive exemptions!
    let gSrc: Span<u8> = b"mod d\nstruct S { pub fun isEmpty() -> bool { true } }\n"
    let tn3: usize = al_lex_tokenize(gSrc, &toks, &scratch)
    expect((DriverLintDir.lintModuleHonoringDirectives(gSrc, toks[0..tn3], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) & 2048) == 2048)
    var fixOut = Span<u8>(stack: 128)
    var fixCnt = Span<usize>(stack: 2)
    expect(DriverLintDir.migratePropsSource(gSrc, toks[0..tn3], &fixOut, &fixCnt) > 0 && fixCnt[0] == 1)
    let gSup: Span<u8> = b"mod d\nstruct S {\n    // al-lint: disable=prefer_computed_property\n    pub fun isEmpty() -> bool { true }\n}\n"
    let tn3s: usize = al_lex_tokenize(gSup, &toks, &scratch)
    expect(DriverLintDir.lintModuleHonoringDirectives(gSup, toks[0..tn3s], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) == 0)
    let okSrc: Span<u8> = b"mod d\nprotocol P { fun isEmpty() -> bool }\nextend u32: P { pub static fun isSigned() -> bool { false } }\n@export(\"C\") pub fun getVal() -> u32 { 1 }\nstruct S { pub mutating fun count() -> u32 { 0 } pub consuming fun len() -> u32 { 0 } pub fun isReady(_ x: u32) -> bool { x == 0 } pub fun hasWork() {} }\n"
    let tn4: usize = al_lex_tokenize(okSrc, &toks, &scratch)
    expect(DriverLintDir.lintModuleHonoringDirectives(okSrc, toks[0..tn4], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) == 0)
    var fmtBuf = Span<u8>(stack: 64)
    expect(DriverLintDir.formatLintMask(2048, &fmtBuf) > 10 && fmtBuf[2] == 'p')
    expect(DriverLintDir.formatLintMask(4096, &fmtBuf) > 10 && fmtBuf[2] == 'w')
    expect(DriverLintDir.parseFixFlag("--migrate-props") == 1 && DriverLintDir.parseFixFlag("--dry-run") == 2)
    // W0213 write_only_private_field: active default catches dead write-only private var, honors directive & passes read fields
    let woSrc: Span<u8> = b"struct H2 { private var isHttp: bool\n pub var ok: bool\n mutating fun set() { self.isHttp = true\n self.ok = true } }\n"
    let tn5: usize = al_lex_tokenize(woSrc, &toks, &scratch)
    expect(DriverLintDir.lintModuleHonoringDirectives(woSrc, toks[0..tn5], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) == 4096)
    let woSup: Span<u8> = b"struct H2 {\n// style:disable:next write_only_private_field -- abi\nprivate var isHttp: bool\nmutating fun set() { self.isHttp = true } }\n"
    let tn5s: usize = al_lex_tokenize(woSup, &toks, &scratch)
    expect(DriverLintDir.lintModuleHonoringDirectives(woSup, toks[0..tn5s], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) == 0)
    let rdSrc: Span<u8> = b"struct H2 { private var isHttp: bool\n mutating fun set() -> bool { self.isHttp = true\n self.isHttp } }\n"
    let tn6: usize = al_lex_tokenize(rdSrc, &toks, &scratch)
    expect(DriverLintDir.lintModuleHonoringDirectives(rdSrc, toks[0..tn6], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false) == 0)
    // Unread out-slot check: catches ignored `&outErr` stack Span, passes read `outErr[0]`
    let uoBad: Span<u8> = b"fun f() { var st = Span<u32>(stack: 1)\n g(&st) }\n"
    let tn7: usize = al_lex_tokenize(uoBad, &toks, &scratch)
    expect(SelfHostLinter.scanUnreadOutSlot(uoBad, toks[0..tn7]) == 1)
    let uoOk: Span<u8> = b"fun f() -> u32 { var st = Span<u32>(stack: 1)\n g(&st)\n st[0] }\n"
    let tn8: usize = al_lex_tokenize(uoOk, &toks, &scratch)
    expect(SelfHostLinter.scanUnreadOutSlot(uoOk, toks[0..tn8]) == 0)
}
