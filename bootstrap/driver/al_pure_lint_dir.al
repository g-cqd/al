/// Pure-`al` `// style:...` directive filter for `al-pure lint` (honors `-- <reason>` suppressions).
///
/// Mirrors `Sources/AlLint/AlLintDirectives.swift`: supports `:file`, `:next`, `:this`, and region
/// `disable`/`enable`/`ignore` directives with mandatory `-- <reason>` so `al-pure lint` matches
/// `al lint` 1-to-1 across the entire `bootstrap/` and `stdlib/` corpus.
mod bootstrap.driver.al_pure_lint_dir

use bootstrap.lexer.token
use bootstrap.lint.linter

/// Pure-`al` directive-aware wrapper around `SelfHostLinter` for `al_pure_cli`.
pub struct PureLintDir {
    private fun startsWith(_ src: Span<u8>, at lo: usize, to hi: usize, _ pat: Str) -> bool {
        var i: usize = 0
        for i < 64 limit 64 {
            let pb: u8 = UnsafeRawBuffer.str_byte(pat, at: i as u64)
            if pb == 0 { return true }
            if lo +% i >= hi || src[lo +% i] != pb { return false }
            i = i +% 1
        }
        false
    }

    private fun wordEq(_ src: Span<u8>, from lo: usize, to hi: usize, _ pat: Str) -> bool {
        var i: usize = 0
        for i < 64 limit 64 {
            let pb: u8 = UnsafeRawBuffer.str_byte(pat, at: i as u64)
            if pb == 0 { return lo +% i == hi }
            if lo +% i >= hi || src[lo +% i] != pb { return false }
            i = i +% 1
        }
        false
    }

    private fun isSpace(_ b: u8) -> bool { b == 32 || b == 9 || b == 13 }

    private fun trimLeft(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && PureLintDir.isSpace(src[i]) limit 4096 { i = i +% 1 }
        i
    }

    private fun findReasonSplit(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i +% 1 < hi limit 4096 {
            if src[i] == 45 && src[i +% 1] == 45 && (i == lo || PureLintDir.isSpace(src[i -% 1])) { return i }
            i = i +% 1
        }
        hi
    }

    private fun ruleMaskForWord(_ src: Span<u8>, from lo: usize, to hi: usize) -> u64 {
        if PureLintDir.wordEq(src, from: lo, to: hi, "all") || PureLintDir.wordEq(src, from: lo, to: hi, "lint") { return 63 }
        if PureLintDir.wordEq(src, from: lo, to: hi, "file_length") { return 1 }
        if PureLintDir.wordEq(src, from: lo, to: hi, "redundant_total") { return 2 }
        if PureLintDir.wordEq(src, from: lo, to: hi, "parameter_count") { return 4 }
        if PureLintDir.wordEq(src, from: lo, to: hi, "function_body_length") || PureLintDir.wordEq(src, from: lo, to: hi, "function_length") { return 8 }
        if PureLintDir.wordEq(src, from: lo, to: hi, "cyclomatic_complexity") { return 16 }
        if PureLintDir.wordEq(src, from: lo, to: hi, "naming_convention") || PureLintDir.wordEq(src, from: lo, to: hi, "identifier_naming") { return 32 }
        0
    }

    private fun parseRuleMask(_ src: Span<u8>, from lo: usize, to reasonAt: usize) -> u64 {
        var i: usize = lo
        var mask: u64 = 0
        var sawRule: bool = false
        for i < reasonAt limit 256 {
            i = PureLintDir.skipRuleSep(src, from: i, to: reasonAt)
            if i >= reasonAt { break }
            let start: usize = i
            i = PureLintDir.scanRuleWord(src, from: i, to: reasonAt)
            let isFormat: bool = PureLintDir.wordEq(src, from: start, to: i, "format")
            if PureLintDir.wordEq(src, from: start, to: i, "lint") {
                if !sawRule { mask = 63 }
            } else if !isFormat {
                let bit: u64 = PureLintDir.ruleMaskForWord(src, from: start, to: i)
                if bit == 0 { return 0 }
                mask = sawRule ? (mask | bit) : bit
                sawRule = true
            }
        }
        sawRule || mask != 0 ? mask : 63
    }

    private fun skipRuleSep(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && (PureLintDir.isSpace(src[i]) || src[i] == 44) limit 256 { i = i +% 1 }
        i
    }

    private fun scanRuleWord(_ src: Span<u8>, from lo: usize, to hi: usize) -> usize {
        var i: usize = lo
        for i < hi && !PureLintDir.isSpace(src[i]) && src[i] != 44 limit 128 { i = i +% 1 }
        i
    }

    private fun parseVerb(_ src: Span<u8>, at p: usize, to hi: usize) -> u64 {
        if PureLintDir.startsWith(src, at: p, to: hi, "disable") { return 2 }
        if PureLintDir.startsWith(src, at: p, to: hi, "ignore") { return 1 }
        if PureLintDir.startsWith(src, at: p, to: hi, "enable") { return 3 }
        0
    }

    private fun parseScope(_ src: Span<u8>, at rest: usize, to hi: usize, verb: u64) -> u64 {
        if rest >= hi || src[rest] != 58 { return verb == 1 ? 2 : 1 }
        if PureLintDir.startsWith(src, at: rest, to: hi, ":file") { return 3 }
        if PureLintDir.startsWith(src, at: rest, to: hi, ":next") { return 2 }
        if PureLintDir.startsWith(src, at: rest, to: hi, ":this") { return 4 }
        0
    }

    private fun parseDirectiveBody(_ src: Span<u8>, from rest: usize, to lineHi: usize, verb: u64, scope: u64) -> u64 {
        let rAt: usize = PureLintDir.findReasonSplit(src, from: rest, to: lineHi)
        let hasReason: bool = rAt +% 2 < lineHi && PureLintDir.trimLeft(src, from: rAt +% 2, to: lineHi) < lineHi
        if verb != 3 && !hasReason { return 0 }
        let mask: u64 = PureLintDir.parseRuleMask(src, from: rest, to: rAt)
        mask == 0 ? 0 : (mask | (verb << 16) | (scope << 24))
    }

    private fun parseLineDirective(_ src: Span<u8>, from lineLo: usize, to lineHi: usize) -> u64 {
        let s: usize = PureLintDir.trimLeft(src, from: lineLo, to: lineHi)
        if s +% 8 >= lineHi || src[s] != 47 || src[s +% 1] != 47 { return 0 }
        let c: usize = PureLintDir.trimLeft(src, from: s +% 2, to: lineHi)
        if !PureLintDir.startsWith(src, at: c, to: lineHi, "style:") { return 0 }
        let p: usize = c +% 6
        let verb: u64 = PureLintDir.parseVerb(src, at: p, to: lineHi)
        if verb == 0 { return 0 }
        let afterVerb: usize = p +% (verb == 2 ? 7 : 6)
        let scope: u64 = PureLintDir.parseScope(src, at: afterVerb, to: lineHi, verb: verb)
        if scope == 0 { return 0 }
        let rest: usize = (afterVerb < lineHi && src[afterVerb] == 58) ? (afterVerb +% 5) : afterVerb
        PureLintDir.parseDirectiveBody(src, from: rest, to: lineHi, verb: verb, scope: scope)
    }

    private fun stepFunctionMask(_ src: Span<u8>, lineStart: usize, pos: usize, mut state: Span<u64>) {
        let d: u64 = PureLintDir.parseLineDirective(src, from: lineStart, to: pos)
        let prevNext: u64 = state[1]
        state[1] = 0
        if d != 0 {
            let m: u64 = d & 63
            let v: u64 = (d >> 16) & 7
            let sc: u64 = (d >> 24) & 7
            if v == 3 { state[0] = state[0] & (63 ^ m) }
            else if sc == 2 { state[1] = m }
            else if sc == 1 || sc == 3 { state[0] = state[0] | m }
            return
        }
        let trimmed: usize = PureLintDir.trimLeft(src, from: lineStart, to: pos)
        let isComment: bool = trimmed +% 1 < pos && src[trimmed] == 47 && src[trimmed +% 1] == 47
        if trimmed == pos || isComment { state[1] = prevNext }
    }

    private fun isLineFunctionSuppressed(_ src: Span<u8>, targetByte: usize, ruleBit: u64) -> bool {
        var state: Span<u64> = StackBuf.alloc_u64(2)
        var lineStart: usize = 0
        var pos: usize = 0
        for pos <= src.count limit 65536 {
            if pos == src.count || src[pos] == 10 {
                let curSup: u64 = state[0] | state[1]
                if targetByte >= lineStart && targetByte <= pos { return (curSup & ruleBit) != 0 }
                PureLintDir.stepFunctionMask(src, lineStart: lineStart, pos: pos, mut state)
                if pos == src.count { break }
                lineStart = pos +% 1
            }
            pos = pos +% 1
        }
        false
    }

    private fun fileSuppressedMask(_ src: Span<u8>) -> u64 {
        var sup: u64 = 0
        var lineStart: usize = 0
        var pos: usize = 0
        for pos <= src.count limit 65536 {
            if pos == src.count || src[pos] == 10 {
                let d: u64 = PureLintDir.parseLineDirective(src, from: lineStart, to: pos)
                if d != 0 {
                    let m: u64 = d & 63
                    let v: u64 = (d >> 16) & 7
                    let sc: u64 = (d >> 24) & 7
                    if v == 3 { sup = sup & (63 ^ m) }
                    else if sc == 3 { sup = sup | m }
                }
                if pos == src.count { break }
                lineStart = pos +% 1
            }
            pos = pos +% 1
        }
        sup
    }

    private fun auditAllFunsWithDirectives(
        _ src: Span<u8>, _ tokens: Span<u64>, maxFnLines: usize, maxComplexity: usize, checkTotal: bool
    ) -> u64 {
        var fnMask: u64 = 0
        for i in 0..tokens.count {
            let isNative: bool = i > 0 && isWord(src, tokens[i -% 1], expected: 0x65766974616e, expectedLength: 6)
            if tokenKind(tokens[i]) == 4 && !isNative {
                let fm: u64 = SelfHostLinter.auditFunctionWith(src, tokens, at: i, maximumFunctionLines: maxFnLines, maximumComplexity: maxComplexity, checkTotal: checkTotal)
                let off: usize = tokenOffset(tokens[i])
                if (fm & 8) != 0 && !PureLintDir.isLineFunctionSuppressed(src, targetByte: off, ruleBit: 8) { fnMask = fnMask | 8 }
                if (fm & 16) != 0 && !PureLintDir.isLineFunctionSuppressed(src, targetByte: off, ruleBit: 16) { fnMask = fnMask | 16 }
            }
        }
        fnMask
    }

    /// Runs `SelfHostLinter` honoring `// style:disable:file` and per-function `// style:disable:next` directives.
    pub fun lintModuleHonoringDirectives(
        _ src: Span<u8>, _ tokens: Span<u64>,
        maxFileLines: usize, maxFnLines: usize, maxComplexity: usize, checkTotal: bool
    ) -> u64 {
        let raw: u64 = al_lint_module_with_limits(src, tokens, maxFileLines, maxFnLines, maxComplexity, checkTotal)
        if raw == 0 { return 0 }
        let fileSup: u64 = PureLintDir.fileSuppressedMask(src)
        let mask: u64 = raw & (63 ^ fileSup)
        if (mask & 24) == 0 { return mask }
        let fnMask: u64 = PureLintDir.auditAllFunsWithDirectives(src, tokens, maxFnLines: maxFnLines, maxComplexity: maxComplexity, checkTotal: checkTotal)
        (mask & (63 ^ 24)) | (fnMask & (63 ^ fileSup))
    }
}
