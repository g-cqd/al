public import AlParse
internal import CAlBootstrap

/// Metrics and complexity linter for `.al` source files, backed directly by the self-hosted
/// pure-`al` implementation in `bootstrap/lint/linter.al` (compiled via `CEmitter.emitBundle`).
public enum AlLinter {
    public static func lint(
        source: String,
        module _: ModuleFile,
        config: AlLintConfig = .default
    ) -> [AlLintViolation] {
        var bytes = Array(source.utf8)
        let cap = max(16, bytes.count + 16)
        var packed = [UInt64](repeating: 0, count: cap)
        var scratch = [UInt8](repeating: 0, count: 8)

        let mask: UInt64 = bytes.withUnsafeMutableBufferPointer { srcBuf in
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
}
