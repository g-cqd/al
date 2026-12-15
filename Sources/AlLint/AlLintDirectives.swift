internal import Foundation

/// Parses `// style:<ignore|disable|enable>[:this|:next|:file] [lint|format]? [rules...] [-- <reason>]`
/// directives for `AlLinter`, matching `bootstrap/lint/style_directives.al` 1-to-1.
///
/// Only directives that supply a non-empty `-- <reason>` suppress rules in `AlLinter` (so the
/// commit gate stays auditable), and any unknown scope or rule name fails closed (disables nothing!).
internal enum AlLintDirectives {
    /// Rules checked by `AlLinter` (`bootstrap/lint/linter.al`).
    struct RuleMask: OptionSet, Sendable {
        let rawValue: UInt64
        static let fileLength = RuleMask(rawValue: 1 << 0)  // bit 0 (1)
        static let redundantTotal = RuleMask(rawValue: 1 << 1)  // bit 1 (2)
        static let parameterCount = RuleMask(rawValue: 1 << 2)  // bit 2 (4)
        static let functionLength = RuleMask(rawValue: 1 << 3)  // bit 3 (8)
        static let cyclomaticComplexity = RuleMask(rawValue: 1 << 4)  // bit 4 (16)
        static let namingConvention = RuleMask(rawValue: 1 << 5)  // bit 5 (32)
        static let allLint: RuleMask = [
            .fileLength, .redundantTotal, .parameterCount,
            .functionLength, .cyclomaticComplexity, .namingConvention
        ]
    }

    struct ParsedFileDirectives: Sendable {
        /// Rules disabled at file scope (either `style:disable[:file]` / `style:ignore:file` with `-- <reason>`).
        let fileSuppressed: RuleMask
        /// Rules suppressed for specific 1-based line numbers (`style:disable:next`, `style:disable:this`, or region).
        let lineSuppressed: [Int: RuleMask]
    }

    static func parse(source: String) -> ParsedFileDirectives {
        var fileSuppressed = RuleMask()
        var lineSuppressed: [Int: RuleMask] = [:]
        var active = RuleMask()
        var nextDis = RuleMask()
        var nextEn = RuleMask()
        var inTripleString = false
        var blockCommentDepth = 0
        var sawNonCommentCode = false

        let lines = source.split(separator: "\n", omittingEmptySubsequences: false)
        for (idx, rawLine) in lines.enumerated() {
            let lineNo = idx + 1
            let prevNextDis = nextDis
            let prevNextEn = nextEn
            nextDis = []
            nextEn = []

            var thisDis = RuleMask()
            var thisEn = RuleMask()

            let scan = scanLineForComment(
                rawLine,
                inTripleString: &inTripleString,
                blockCommentDepth: &blockCommentDepth
            )
            if scan.sawCode { sawNonCommentCode = true }

            if let comment = scan.comment,
                let dir = parseDirectiveComment(comment, isTrailing: scan.sawCode)
            {
                switch dir.action {
                    case .disableRegion:
                        if dir.hasReason {
                            active.formUnion(dir.mask)
                            // Only a top-of-file header `// style:disable` (before any code) suppresses file-wide rules;
                            // mid-file or bottom-of-file unclosed `// style:disable` NEVER retroactively suppresses earlier lines!
                            if !sawNonCommentCode {
                                fileSuppressed.formUnion(dir.mask)
                            }
                        }
                    case .disableFile:
                        if dir.hasReason {
                            active.formUnion(dir.mask)
                            fileSuppressed.formUnion(dir.mask)
                        }
                    case .enableRegion:
                        active.subtract(dir.mask)
                        fileSuppressed.subtract(dir.mask)
                    case .disableNext:
                        if dir.hasReason { nextDis.formUnion(dir.mask) }
                    case .disableThis:
                        if dir.hasReason { thisDis.formUnion(dir.mask) }
                    case .enableThis:
                        thisEn.formUnion(dir.mask)
                    case .enableNext:
                        nextEn.formUnion(dir.mask)
                }
            }

            let effective = active.union(prevNextDis).union(thisDis).subtracting(prevNextEn.union(thisEn))
            if !effective.isEmpty {
                lineSuppressed[lineNo] = effective
            }
        }
        return ParsedFileDirectives(fileSuppressed: fileSuppressed, lineSuppressed: lineSuppressed)
    }

    /// Scans one line while maintaining cross-line `"""` triple-quoted string and `/* ... */` block-comment state,
    /// returning the code outside comments/literals and any top-level `//` comment on that line.
    static func scanLineForComment(
        _ line: Substring,
        inTripleString: inout Bool,
        blockCommentDepth: inout Int
    ) -> (code: String, comment: Substring?, sawCode: Bool) {
        var code = ""
        var sawCode = false
        var quote: Character?
        var esc = false
        var i = line.startIndex

        while i < line.endIndex {
            let ch = line[i]
            let next = line.index(after: i)
            if inTripleString {
                sawCode = true
                if ch == "\"", line[i...].hasPrefix("\"\"\"") {
                    inTripleString = false
                    i = line.index(i, offsetBy: 3)
                } else {
                    i = next
                }
                continue
            }
            if blockCommentDepth > 0 {
                i = advanceBlockComment(line, at: i, next: next, depth: &blockCommentDepth)
                continue
            }
            if let activeQuote = quote {
                if esc { esc = false } else if ch == "\\" { esc = true } else if ch == activeQuote { quote = nil }
                i = next
                continue
            }
            if ch == "\"", line[i...].hasPrefix("\"\"\"") {
                inTripleString = true
                sawCode = true
                i = line.index(i, offsetBy: 3)
                continue
            }
            if ch == "\"" || ch == "'" {
                quote = ch
                sawCode = true
                i = next
                continue
            }
            if ch == "/", next < line.endIndex {
                if line[next] == "/" { return (code, line[i...], sawCode) }
                if line[next] == "*" {
                    blockCommentDepth += 1
                    i = line.index(after: next)
                    continue
                }
            }
            if ch != " " && ch != "\t" && ch != "\r" { sawCode = true }
            code.append(ch)
            i = next
        }
        return (code, nil, sawCode)
    }

    private static func advanceBlockComment(
        _ line: Substring,
        at i: Substring.Index,
        next: Substring.Index,
        depth: inout Int
    ) -> Substring.Index {
        let ch = line[i]
        if ch == "/", next < line.endIndex, line[next] == "*" {
            depth += 1
            return line.index(after: next)
        }
        if ch == "*", next < line.endIndex, line[next] == "/" {
            depth -= 1
            return line.index(after: next)
        }
        return next
    }

    private enum Action {
        case disableRegion
        case enableRegion
        case disableNext
        case disableThis
        case disableFile
        case enableThis
        case enableNext
    }

    private struct Directive {
        let action: Action
        let mask: RuleMask
        let hasReason: Bool
    }

    private static func parseDirectiveComment(_ comment: Substring, isTrailing: Bool) -> Directive? {
        guard comment.hasPrefix("//") else { return nil }
        let body = comment.dropFirst(2).trimmingCharacters(in: CharacterSet(charactersIn: " \t\r"))
        guard body.hasPrefix("style:") else { return nil }
        let afterPrefix = body.dropFirst("style:".count)

        let verb: Int
        let afterVerb: Substring
        if afterPrefix.hasPrefix("ignore"), isBoundary(afterPrefix, offset: 6) {
            verb = 1
            afterVerb = afterPrefix.dropFirst(6)
        } else if afterPrefix.hasPrefix("disable"), isBoundary(afterPrefix, offset: 7) {
            verb = 2
            afterVerb = afterPrefix.dropFirst(7)
        } else if afterPrefix.hasPrefix("enable"), isBoundary(afterPrefix, offset: 6) {
            verb = 3
            afterVerb = afterPrefix.dropFirst(6)
        } else {
            return nil
        }

        let action: Action
        let afterScope: Substring
        if afterVerb.hasPrefix(":") {
            if afterVerb.hasPrefix(":this"), isBoundary(afterVerb, offset: 5) {
                action = verb == 3 ? .enableThis : .disableThis
                afterScope = afterVerb.dropFirst(5)
            } else if afterVerb.hasPrefix(":next"), isBoundary(afterVerb, offset: 5) {
                action = verb == 3 ? .enableNext : .disableNext
                afterScope = afterVerb.dropFirst(5)
            } else if afterVerb.hasPrefix(":file"), isBoundary(afterVerb, offset: 5) {
                action = verb == 3 ? .enableRegion : .disableFile
                afterScope = afterVerb.dropFirst(5)
            } else {
                return nil
            }
        } else {
            action =
                verb == 3 ? .enableRegion : (isTrailing ? .disableThis : (verb == 1 ? .disableNext : .disableRegion))
            afterScope = afterVerb
        }

        if let first = afterScope.first, first != " " && first != "\t" { return nil }
        let (rulePart, hasReason) = splitReason(afterScope)
        guard let mask = parseRuleMask(rulePart) else { return nil }
        return Directive(action: action, mask: mask, hasReason: hasReason)
    }

    private static func isBoundary(_ s: Substring, offset: Int) -> Bool {
        guard let idx = s.index(s.startIndex, offsetBy: offset, limitedBy: s.endIndex) else { return false }
        if idx == s.endIndex { return true }
        let ch = s[idx]
        return ch == " " || ch == "\t" || ch == ":" || ch == ","
    }

    private static func splitReason(_ s: Substring) -> (rules: Substring, hasReason: Bool) {
        let trimmed = s.trimmingCharacters(in: CharacterSet(charactersIn: " \t\r"))
        var i = trimmed.startIndex
        while i < trimmed.endIndex {
            let next = trimmed.index(after: i)
            if trimmed[i] == "-", next < trimmed.endIndex, trimmed[next] == "-" {
                let prevIsSpace =
                    i == trimmed.startIndex || trimmed[trimmed.index(before: i)] == " "
                    || trimmed[trimmed.index(before: i)] == "\t"
                if prevIsSpace {
                    let afterDash = trimmed.index(after: next)
                    let reason = trimmed[afterDash...].trimmingCharacters(in: CharacterSet(charactersIn: " \t\r"))
                    return (trimmed[..<i], !reason.isEmpty)
                }
            }
            i = next
        }
        return (trimmed[...], false)
    }

    private static func parseRuleMask(_ s: Substring) -> RuleMask? {
        let tokens = s.split { $0 == " " || $0 == "\t" || $0 == "," }.map(String.init).filter { !$0.isEmpty }
        if tokens.isEmpty { return .allLint }

        var sawLint = false
        var specific = RuleMask()
        var sawSpecificStyleRule = false
        for tok in tokens {
            switch tok {
                case "all":
                    sawLint = true
                case "lint":
                    sawLint = true
                case "format":
                    sawSpecificStyleRule = true
                case "file_length":
                    specific.insert(.fileLength)
                case "function_body_length", "function_length":
                    specific.insert(.functionLength)
                case "cyclomatic_complexity":
                    specific.insert(.cyclomaticComplexity)
                case "parameter_count", "max_parameters":
                    specific.insert(.parameterCount)
                case "redundant_total":
                    specific.insert(.redundantTotal)
                case "naming_convention":
                    specific.insert(.namingConvention)
                case "line_length", "type_body_length", "nesting", "trailing_whitespace",
                    "trailing_newline", "vertical_whitespace", "redundant_semicolon",
                    "redundant_void_return", "unsorted_imports", "indentation",
                    "trailing_comma", "todo_comment", "missing_doc_comment":
                    sawSpecificStyleRule = true
                default:
                    // Unknown/typo rule name fails closed!
                    return nil
            }
        }
        if !specific.isEmpty { return specific }
        if sawSpecificStyleRule { return [] }
        return sawLint ? .allLint : []
    }
}
