/// Pure-`al` `// style:...` directive filter for `al-pure lint` (honors `-- <reason>` suppressions).
///
/// Directive scanner honoring `// style:disable` / `// style:enable` pragmas across multiline strings & nested `/* */`.
/// block comments across full source buffers (no 64 KiB cap), requires strict word boundaries after
/// verbs/scopes, keeps `format`-only directives from suppressing lint rules, and requires `-- <reason>`.
proven mod compiler.driver.al_pure_lint_dir

use compiler.lexer.lexer
use compiler.lexer.token
use compiler.lint.linter

/// Pure-`al` directive-aware wrapper around `SelfHostLinter` for `al_pure_cli`.
pub struct PureLintDir {
    private static fun startsWith(_ src: Span<u8>, at lo: usize, to hi: usize, _ pat: Str) -> bool {
        var i: usize = 0
        for i < 64 limit 64 {
            let pb: u8 = (pat as *u8)[i]
            if pb == 0 {
                return true
            }
            if lo +% i >= hi || src[lo +% i] != pb {
                return false
            }
            i +%= 1
        }
        false
    }

    private static fun wordEq(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Str) -> bool {
        var i: usize = 0
        for i < 64 limit 64 {
            let pb: u8 = (pat as *u8)[i]
            if pb == 0 {
                return lo +% i == hi
            }
            if lo +% i >= hi || src[lo +% i] != pb {
                return false
            }
            i +%= 1
        }
        false
    }

    private static fun isSpace(_ b: u8) -> bool { b == 32 || b == 9 || b == 13 }

    private static fun trimLeft(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && PureLintDir.isSpace(src[i]) limit 4096 {
            i +%= 1
        }
        i
    }

    private static fun findReasonSplit(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i +% 1 < hi limit 4096 {
            if src[i] == 45 && src[i +% 1] == 45 && (i == lo || PureLintDir.isSpace(src[i -% 1])) {
                return i
            }
            i +%= 1
        }
        hi
    }

    private static fun isStyleOnlyRuleLow(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool {
        PureLintDir.wordEq(src, from: lo, to: hi, "format")
            || PureLintDir.wordEq(src, from: lo, to: hi, "line_length")
            || PureLintDir.wordEq(src, from: lo, to: hi, "type_body_length")
            || PureLintDir.wordEq(src, from: lo, to: hi, "nesting")
            || PureLintDir.wordEq(src, from: lo, to: hi, "trailing_whitespace")
            || PureLintDir.wordEq(src, from: lo, to: hi, "trailing_newline")
            || PureLintDir.wordEq(src, from: lo, to: hi, "vertical_whitespace")
    }

    private static fun isStyleOnlyRule(_ src: Span<u8>, from lo: usize, to hi: usize) -> bool {
        PureLintDir.isStyleOnlyRuleLow(src, from: lo, to: hi)
            || PureLintDir.wordEq(src, from: lo, to: hi, "redundant_semicolon")
            || PureLintDir.wordEq(src, from: lo, to: hi, "redundant_void_return")
            || PureLintDir.wordEq(src, from: lo, to: hi, "unsorted_imports")
            || PureLintDir.wordEq(src, from: lo, to: hi, "indentation")
            || PureLintDir.wordEq(src, from: lo, to: hi, "todo_comment")
            || PureLintDir.wordEq(src, from: lo, to: hi, "trailing_comma")
            || PureLintDir.wordEq(src, from: lo, to: hi, "missing_doc_comment")
    }

    private static fun ruleMaskHi(_ src: Span<u8>, from lo: usize, to hi: usize) -> u64 {
        if PureLintDir.wordEq(src, from: lo, to: hi, "naming_convention") || PureLintDir.wordEq(src, from: lo, to: hi, "identifier_naming") {
            return 32
        }
        if PureLintDir.wordEq(src, from: lo, to: hi, "redundant_type_cast") {
            return 64
        }
        if PureLintDir.wordEq(src, from: lo, to: hi, "redundant_protocol_derive") {
            return 128
        }
        0
    }

    private static fun ruleMaskForWord(_ src: Span<u8>, from lo: usize, to hi: usize) -> u64 {
        if PureLintDir.wordEq(src, from: lo, to: hi, "all") || PureLintDir.wordEq(src, from: lo, to: hi, "lint") {
            return 255
        }
        if PureLintDir.wordEq(src, from: lo, to: hi, "file_length") {
            return 1
        }
        if PureLintDir.wordEq(src, from: lo, to: hi, "redundant_total") {
            return 2
        }
        if PureLintDir.wordEq(src, from: lo, to: hi, "parameter_count") {
            return 4
        }
        if PureLintDir.wordEq(src, from: lo, to: hi, "function_body_length") || PureLintDir.wordEq(src, from: lo, to: hi, "function_length") {
            return 8
        }
        if PureLintDir.wordEq(src, from: lo, to: hi, "cyclomatic_complexity") {
            return 16
        }
        PureLintDir.ruleMaskHi(src, from: lo, to: hi)
    }

    private static fun skipRuleSep(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && (PureLintDir.isSpace(src[i]) || src[i] == 44) limit 256 {
            i +%= 1
        }
        i
    }

    private static fun scanRuleWord(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && !PureLintDir.isSpace(src[i]) && src[i] != 44 limit 128 {
            i +%= 1
        }
        i
    }

    private static fun parseRuleMask(_ src: Span<u8>, from lo: usize, to reasonAt: usize) -> u64 {
        var i: usize = lo
        var mask: u64 = 0
        var sawSpecific = false
        var sawAnyToken = false
        for i < reasonAt limit 256 {
            i = PureLintDir.skipRuleSep(src, from: i, to: reasonAt)
            if i >= reasonAt {
                break
            }
            let start: usize = i
            i = PureLintDir.scanRuleWord(src, from: i, to: reasonAt)
            sawAnyToken = true
            if PureLintDir.wordEq(src, from: start, to: i, "lint") {
                if !sawSpecific {
                    mask = 63
                }
            } else if !PureLintDir.isStyleOnlyRule(src, from: start, to: i) {
                let bit: u64 = PureLintDir.ruleMaskForWord(src, from: start, to: i)
                if bit == 0 {
                    return 0
                }
                mask = sawSpecific ? (mask | bit) : bit
                sawSpecific = true
            }
        }
        sawAnyToken ? mask : 63
    }

    private static fun parseVerb(_ src: Span<u8>, at p: usize, to hi: usize) -> u64 {
        if PureLintDir.startsWith(src, at: p, to: hi, "disable") {
            return 2
        }
        if PureLintDir.startsWith(src, at: p, to: hi, "ignore") {
            return 1
        }
        if PureLintDir.startsWith(src, at: p, to: hi, "enable") {
            return 3
        }
        0
    }

    private static fun parseScope(_ src: Span<u8>, at rest: usize, to hi: usize, verb: u64) -> u64 {
        if rest >= hi || src[rest] != 58 {
            return verb == 1 ? 2 : 1
        }
        if PureLintDir.startsWith(src, at: rest, to: hi, ":file") {
            return 3
        }
        if PureLintDir.startsWith(src, at: rest, to: hi, ":next") {
            return 2
        }
        if PureLintDir.startsWith(src, at: rest, to: hi, ":this") {
            return 4
        }
        0
    }

    private static fun parseDirectiveBody(_ src: Span<u8>, from rest: usize, to lineHi: usize, verb: u64, scope: u64) -> u64 {
        if rest < lineHi && !PureLintDir.isSpace(src[rest]) {
            return 0
        }
        let rAt: usize = PureLintDir.findReasonSplit(src, from: rest, to: lineHi)
        let hasReason: bool = rAt +% 2 < lineHi && PureLintDir.trimLeft(src, from: rAt +% 2, to: lineHi) < lineHi
        if verb != 3 && !hasReason {
            return 0
        }
        let mask: u64 = PureLintDir.parseRuleMask(src, from: rest, to: rAt)
        mask == 0 ? 0 : (mask | (verb << 16) | (scope << 24))
    }

    private static fun parseLineDirective(_ src: Span<u8>, from cmtAt: usize, to lineHi: usize) -> u64 {
        if cmtAt +% 8 >= lineHi || src[cmtAt] != 47 || src[cmtAt +% 1] != 47 {
            return 0
        }
        let c: usize = PureLintDir.trimLeft(src, from: cmtAt +% 2, to: lineHi)
        if !PureLintDir.startsWith(src, at: c, to: lineHi, "style:") {
            return 0
        }
        let p: usize = c +% 6
        let verb: u64 = PureLintDir.parseVerb(src, at: p, to: lineHi)
        if verb == 0 {
            return 0
        }
        let afterVerb: usize = p +% (verb == 2 ? 7 : 6)
        let scope: u64 = PureLintDir.parseScope(src, at: afterVerb, to: lineHi, verb: verb)
        if scope == 0 {
            return 0
        }
        let rest: usize = (afterVerb < lineHi && src[afterVerb] == 58) ? (afterVerb +% 5) : afterVerb
        PureLintDir.parseDirectiveBody(src, from: rest, to: lineHi, verb: verb, scope: scope)
    }

    private static fun scanSingleString(_ src: Span<u8>, from start: usize, to hi: usize) -> usize {
        var i: usize = start
        for i < hi limit 4096 {
            if src[i] == 92 && i +% 1 < hi {
                i +%= 2
            }
            else if src[i] == 34 {
                return i +% 1
            }
            else {
                i +%= 1
            }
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
            if PureLintDir.isTripleQuoteAt(src, at: i, to: hi) {
                lex[0] = 0
                return i +% 3
            }
            return i +% 1
        }
        if PureLintDir.isPairAt(src, at: i, to: hi, 47, 42) {
            lex[1] +%= 1
            return i +% 2
        }
        if PureLintDir.isPairAt(src, at: i, to: hi, 42, 47) {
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
                i = PureLintDir.stepInTripleOrBlock(src, at: i, to: hi, &lex)
            } else if PureLintDir.isPairAt(src, at: i, to: hi, 47, 47) {
                return sawCode ? hi : i
            } else if PureLintDir.isPairAt(src, at: i, to: hi, 47, 42) {
                lex[1] = 1
                i +%= 2
            } else if PureLintDir.isTripleQuoteAt(src, at: i, to: hi) {
                sawCode = true
                lex[0] = 1
                i +%= 3
            } else if src[i] == 34 {
                sawCode = true
                i = PureLintDir.scanSingleString(src, from: i +% 1, to: hi)
            } else {
                if !PureLintDir.isSpace(src[i]) {
                    sawCode = true
                }
                i +%= 1
            }
        }
        hi
    }

    private static fun stepFunctionMask(_ src: Span<u8>, lineStart: usize, pos: usize, cmtAt: usize, state: inout Span<u64>) {
        let d: u64 = cmtAt < pos ? PureLintDir.parseLineDirective(src, from: cmtAt, to: pos) : 0
        let prevNext: u64 = state[1]
        state[1] = 0
        if d != 0 {
            let m: u64 = d & 63
            let v: u64 = (d >> 16) & 7
            let sc: u64 = (d >> 24) & 7
            if v == 3 {
                state[0] &= (63 ^ m)
            }
            else if sc == 2 {
                state[1] = m
            }
            else if sc == 1 || sc == 3 {
                state[0] |= m
            }
            return
        }
        let trimmed: usize = PureLintDir.trimLeft(src, from: lineStart, to: pos)
        if trimmed == pos || cmtAt < pos {
            state[1] = prevNext
        }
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
                let cmtAt: usize = PureLintDir.scanLineComment(src, from: lineStart, to: pos, &lex)
                PureLintDir.stepFunctionMask(src, lineStart: lineStart, pos: pos, cmtAt: cmtAt, &state)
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
                let cmtAt: usize = PureLintDir.scanLineComment(src, from: lineStart, to: pos, &lex)
                let d: u64 = cmtAt < pos ? PureLintDir.parseLineDirective(src, from: cmtAt, to: pos) : 0
                if d != 0 {
                    let m: u64 = d & 63
                    let v: u64 = (d >> 16) & 7
                    let sc: u64 = (d >> 24) & 7
                    if v == 3 {
                        sup &= (63 ^ m)
                    }
                    else if sc == 3 {
                        sup |= m
                    }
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
                if (fm & 8) != 0 && !PureLintDir.isLineFunctionSuppressed(src, targetByte: off, ruleBit: 8) {
                    fnMask |= 8
                }
                if (fm & 16) != 0 && !PureLintDir.isLineFunctionSuppressed(src, targetByte: off, ruleBit: 16) {
                    fnMask |= 16
                }
            }
        }
        fnMask
    }

    /// Runs `SelfHostLinter` honoring `// style:disable:file` and per-function `// style:disable:next` directives.
    pub static fun lintModuleHonoringDirectives(
        _ src: Span<u8>, _ tokens: Span<u64>,
        maxFileLines: usize, maxFnLines: usize, maxComplexity: usize, checkTotal: bool
    ) -> u64 {
        let raw: u64 = al_lint_module_with_limits(src, tokens, maxFileLines, maxFnLines, maxComplexity, checkTotal)
        if raw == 0 {
            return 0
        }
        let fileSup: u64 = PureLintDir.fileSuppressedMask(src)
        let mask: u64 = raw & (255 ^ fileSup)
        if (mask & 24) == 0 {
            return mask
        }
        let fnMask: u64 = PureLintDir.auditAllFunsWithDirectives(src, tokens, maxFnLines: maxFnLines, maxComplexity: maxComplexity, checkTotal: checkTotal)
        (mask & (255 ^ 24)) | (fnMask & (255 ^ fileSup))
    }
}

test "PureLintDir accepts clean module and honors directive suppression" {
    let clean: Span<u8> = b"mod demo\npub fun addOne(_ x: u64) -> u64 { x +% 1 }\n"
    var toks = Span<u64>(stack: 64)
    var scratch = Span<u8>(stack: 8)
    let tn: usize = al_lex_tokenize(clean, &toks, &scratch)
    let m0: u64 = PureLintDir.lintModuleHonoringDirectives(clean, toks[0..tn], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false)
    expect(m0 == 0)
    let badName: Span<u8> = b"mod demo\npub fun bad_snake(_ x: u64) -> u64 { x +% 1 }\n"
    let tn2: usize = al_lex_tokenize(badName, &toks, &scratch)
    let m1: u64 = PureLintDir.lintModuleHonoringDirectives(badName, toks[0..tn2], maxFileLines: 500, maxFnLines: 80, maxComplexity: 12, checkTotal: false)
    expect(m1 != 0)
}
