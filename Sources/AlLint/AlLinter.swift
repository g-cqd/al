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

    private struct FnScanState {
        var braceDepth = 0
        var inFn = false
        var fnStartLine = 0
        var fnBaseDepth = 0
        var fnHasBodyBrace = false
        var inSpecBlock = false
        var specBaseDepth = 0
        var pendingSpecKeyword = false

        mutating func feedLineCode(_ code: String, lineNo: Int) {
            if !inFn, AlLinter.containsFnDeclKeyword(code) {
                inFn = true
                fnStartLine = lineNo
                fnBaseDepth = braceDepth
                fnHasBodyBrace = false
                inSpecBlock = false
                pendingSpecKeyword = false
            }
            var word = ""
            for ch in code {
                if ch.isLetter || ch.isNumber || ch == "_" {
                    word.append(ch)
                    continue
                }
                flushWord(&word)
                if ch == "{" {
                    handleOpenBrace()
                } else if ch == "}" {
                    handleCloseBrace()
                } else if ch != " " && ch != "\t" && ch != "\r" {
                    pendingSpecKeyword = false
                }
            }
            flushWord(&word)
        }

        private mutating func flushWord(_ word: inout String) {
            guard !word.isEmpty else { return }
            if inFn && !fnHasBodyBrace && !inSpecBlock {
                pendingSpecKeyword = (word == "spec")
            }
            word.removeAll(keepingCapacity: true)
        }

        private mutating func handleOpenBrace() {
            if inFn && !fnHasBodyBrace && !inSpecBlock && pendingSpecKeyword {
                inSpecBlock = true
                specBaseDepth = braceDepth
                pendingSpecKeyword = false
            } else if inFn && !inSpecBlock && braceDepth == fnBaseDepth {
                fnHasBodyBrace = true
            }
            braceDepth += 1
        }

        private mutating func handleCloseBrace() {
            if braceDepth > 0 { braceDepth -= 1 }
            if inSpecBlock && braceDepth <= specBaseDepth { inSpecBlock = false }
        }
    }

    /// Returns `true` iff every function exceeding `maxLines` in `source` has `function_body_length`
    /// suppressed on its declaration line via `// style:disable:next` / region directive with `-- <reason>`.
    /// Correctly skips `spec { ... }` blocks, `"""` multiline strings, and `/* ... */` block comments!
    private static func allOversizedFunctionsSuppressed(
        source: String,
        maxLines: Int,
        directives: AlLintDirectives.ParsedFileDirectives
    ) -> Bool {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        var state = FnScanState()
        var inTripleString = false
        var blockCommentDepth = 0
        var sawOversized = false

        for (idx, rawLine) in lines.enumerated() {
            let lineNo = idx + 1
            let scan = AlLintDirectives.scanLineForComment(
                rawLine,
                inTripleString: &inTripleString,
                blockCommentDepth: &blockCommentDepth
            )
            state.feedLineCode(scan.code, lineNo: lineNo)
            if state.inFn && state.fnHasBodyBrace && state.braceDepth <= state.fnBaseDepth {
                if lineNo - state.fnStartLine + 1 > maxLines {
                    sawOversized = true
                    if !(directives.lineSuppressed[state.fnStartLine]?.contains(.functionLength) ?? false) {
                        return false
                    }
                }
                state.inFn = false
            }
        }
        return sawOversized
    }

    private static func containsFnDeclKeyword(_ code: String) -> Bool {
        let keywords: Set<String> = ["fun", "init"]
        var word = ""
        for ch in code {
            if ch.isLetter || ch.isNumber || ch == "_" {
                word.append(ch)
            } else {
                if keywords.contains(word) { return true }
                word.removeAll(keepingCapacity: true)
            }
        }
        return keywords.contains(word)
    }
}
