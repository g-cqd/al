public import AlParse
internal import CAlBootstrap
internal import Foundation

/// Metrics and complexity linter for `.al` source files, backed directly by the self-hosted
/// pure-`al` implementation in `bootstrap/lint/linter.al` (compiled via `CEmitter.emitBundle`).
///
/// Honors the unified `// style:<ignore|disable|enable>[:this|:next|:file] [lint|format]? [rules...] -- <reason>`
/// directive syntax shared with `al-style` (`AlStyleDirectives`).
public enum AlLinter {
    public static func lint(
        source: String,
        module _: ModuleFile,
        config: AlLintConfig = .default
    ) -> [AlLintViolation] {
        let directives = AlLintDirectives.parse(source: source)
        var bytes = Array(source.utf8)
        let cap = max(16, bytes.count + 16)
        var packed = [UInt64](repeating: 0, count: cap)
        var scratch = [UInt8](repeating: 0, count: 8)

        let rawFilteredMask: UInt64 = bytes.withUnsafeMutableBufferPointer { srcBuf in
            packed.withUnsafeMutableBufferPointer { tokBuf in
                scratch.withUnsafeMutableBufferPointer { scrBuf in
                    let srcSpan = al_span_u8(ptr: srcBuf.baseAddress, count: srcBuf.count)
                    let rawTokSpan = al_span_u64(ptr: tokBuf.baseAddress, count: tokBuf.count)
                    let scrSpan = al_span_u8(ptr: scrBuf.baseAddress, count: scrBuf.count)
                    let count = al_lex_tokenize(srcSpan, rawTokSpan, scrSpan)
                    let exactTokSpan = al_span_u64(ptr: tokBuf.baseAddress, count: count)
                    let fnLineLimit = AlLintContracts.effectiveFunctionLineLimit(
                        maxFunctionStatements: config.maxFunctionStatements
                    )
                    let rawMask = al_lint_module_with_limits(
                        srcSpan,
                        exactTokSpan,
                        config.maxFileLines,
                        fnLineLimit,
                        config.maxCyclomaticComplexity,
                        config.forbidRedundantTotal
                    )
                    return AlLintContracts.filterViolationMask(
                        rawMask,
                        enforceLowerCamelCase: config.enforceLowerCamelCase
                    )
                }
            }
        }

        // Apply file-scoped `// style:disable[:file] lint <rule> -- <reason>` suppressions, and for
        // function-length (`bit 3`) also honor per-function `// style:disable:next lint function_body_length -- <reason>`.
        var mask = rawFilteredMask & ~directives.fileSuppressed.rawValue
        if (mask & 8) != 0,
            allOversizedFunctionsSuppressed(
                source: source,
                maxLines: AlLintContracts.effectiveFunctionLineLimit(
                    maxFunctionStatements: config.maxFunctionStatements
                ),
                directives: directives
            )
        {
            mask &= ~UInt64(8)
        }
        return decodeViolations(mask: mask, config: config)
    }

    private static func decodeViolations(mask: UInt64, config: AlLintConfig) -> [AlLintViolation] {
        var violations: [AlLintViolation] = []
        if (mask & 1) != 0 {
            violations.append(
                AlLintViolation(
                    rule: "file_length",
                    message: "file exceeds max \(config.maxFileLines) lines; split into focused modules"
                )
            )
        }
        if (mask & 2) != 0 {
            violations.append(
                AlLintViolation(
                    rule: "redundant_total",
                    message: "'spec { effects total }' is redundant ('total' is the implicit default)"
                )
            )
        }
        if (mask & 4) != 0 {
            violations.append(
                AlLintViolation(
                    rule: "parameter_count",
                    message: "function exceeds maximum parameter count"
                )
            )
        }
        if (mask & 8) != 0 {
            violations.append(
                AlLintViolation(
                    rule: "function_length",
                    message: "function exceeds max \(config.maxFunctionStatements) lines"
                )
            )
        }
        if (mask & 16) != 0 {
            violations.append(
                AlLintViolation(
                    rule: "cyclomatic_complexity",
                    message: "function exceeds max cyclomatic complexity \(config.maxCyclomaticComplexity)"
                )
            )
        }
        if config.enforceLowerCamelCase, (mask & 32) != 0 {
            violations.append(
                AlLintViolation(
                    rule: "naming_convention",
                    message: "declaration uses snake_case; use lowerCamelCase with full unabbreviated words"
                )
            )
        }
        return violations
    }

    /// Returns `true` iff every function exceeding `maxLines` in `source` has `function_body_length`
    /// suppressed on its `fun` declaration line via `// style:disable:next` / region directive with `-- <reason>`.
    private static func allOversizedFunctionsSuppressed(
        source: String,
        maxLines: Int,
        directives: AlLintDirectives.ParsedFileDirectives
    ) -> Bool {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        var braceDepth = 0
        var inFn = false
        var fnStartLine = 0
        var fnBaseDepth = 0
        var fnHasBodyBrace = false
        var sawOversized = false

        for (idx, rawLine) in lines.enumerated() {
            let lineNo = idx + 1
            let code = stripLineComment(rawLine)
            if !inFn, containsFunKeyword(code) {
                inFn = true
                fnStartLine = lineNo
                fnBaseDepth = braceDepth
                fnHasBodyBrace = false
            }
            for ch in code {
                if ch == "{" {
                    braceDepth += 1
                    if inFn && braceDepth > fnBaseDepth { fnHasBodyBrace = true }
                } else if ch == "}" {
                    if braceDepth > 0 { braceDepth -= 1 }
                }
            }
            if inFn && fnHasBodyBrace && braceDepth <= fnBaseDepth {
                let fnLines = lineNo - fnStartLine + 1
                if fnLines > maxLines {
                    sawOversized = true
                    let sup = directives.lineSuppressed[fnStartLine] ?? []
                    if !sup.contains(.functionLength) { return false }
                }
                inFn = false
            }
        }
        return sawOversized
    }

    private static func stripLineComment(_ line: Substring) -> String {
        var out = ""
        var inStr = false
        var inChr = false
        var esc = false
        var i = line.startIndex
        while i < line.endIndex {
            let ch = line[i]
            if esc {
                esc = false
            } else if inStr {
                if ch == "\\" { esc = true } else if ch == "\"" { inStr = false }
            } else if inChr {
                if ch == "\\" { esc = true } else if ch == "'" { inChr = false }
            } else if ch == "\"" {
                inStr = true
            } else if ch == "'" {
                inChr = true
            } else if ch == "/" {
                let next = line.index(after: i)
                if next < line.endIndex, line[next] == "/" { break }
                out.append(ch)
            } else {
                out.append(ch)
            }
            i = line.index(after: i)
        }
        return out
    }

    private static func containsFunKeyword(_ code: String) -> Bool {
        let chars = Array(code)
        guard chars.count >= 3 else { return false }
        for i in 0 ... (chars.count - 3) {
            if chars[i] == "f", chars[i + 1] == "u", chars[i + 2] == "n" {
                let prevOk = i == 0 || (!chars[i - 1].isLetter && !chars[i - 1].isNumber && chars[i - 1] != "_")
                let nextOk =
                    i + 3 == chars.count
                    || (!chars[i + 3].isLetter && !chars[i + 3].isNumber && chars[i + 3] != "_")
                if prevOk && nextOk { return true }
            }
        }
        return false
    }
}
