internal import CAlBootstrap
internal import Foundation

/// Thin bridge over the FormalSAT-proven pure-`al` directive parser (`bootstrap/lint/style_directives.al`,
/// exported via `CAlBootstrap.al_style_parse_comment`), replacing the duplicated 311-line Swift parser.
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
    }

    struct ParsedFileDirectives: Sendable {
        /// Rules disabled at file scope (either `style:disable[:file]` / `style:ignore:file` with `-- <reason>`).
        let fileSuppressed: RuleMask
        /// Rules suppressed for specific 1-based line numbers (`style:disable:next`, `style:disable:this`, or region).
        let lineSuppressed: [Int: RuleMask]
    }

    struct LineScan {
        let code: String
        let comment: Substring?
        let sawCode: Bool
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

        for (idx, rawLine) in source.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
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

            if let comment = scan.comment {
                let packed = parseCommentViaBootstrap(comment, isTrailing: scan.sawCode)
                let action = (packed >> 32) & 0xFF
                let hasReason = ((packed >> 40) & 1) != 0
                let mask = decodeStyleRuleMask(packed & 0xFF_FFFF)
                applyDirective(
                    action: action,
                    hasReason: hasReason,
                    mask: mask,
                    sawNonCommentCode: sawNonCommentCode,
                    active: &active,
                    fileSuppressed: &fileSuppressed,
                    nextDis: &nextDis,
                    nextEn: &nextEn,
                    thisDis: &thisDis,
                    thisEn: &thisEn
                )
            }

            let effective = active.union(prevNextDis).union(thisDis).subtracting(prevNextEn.union(thisEn))
            if !effective.isEmpty { lineSuppressed[lineNo] = effective }
        }
        return ParsedFileDirectives(fileSuppressed: fileSuppressed, lineSuppressed: lineSuppressed)
    }

    /// Calls `bootstrap/lint/style_directives.al`'s proven `al_style_parse_comment` directly.
    private static func parseCommentViaBootstrap(_ comment: Substring, isTrailing: Bool) -> UInt64 {
        var bytes = Array(comment.utf8)
        return bytes.withUnsafeMutableBufferPointer { buf in
            let span = al_span_u8(ptr: buf.baseAddress, count: buf.count)
            return al_style_parse_comment(span, 0, buf.count, isTrailing)
        }
    }

    /// Maps `AlStyleDirectives` bit positions (`4=file_length`, `8=function_body_length`, `32=cyclomatic_complexity`,
    /// `262144=parameter_count`, `524288=redundant_total`, `1048576=naming_convention`) into `AlLinter`'s 6-bit mask.
    private static func decodeStyleRuleMask(_ styleBits: UInt64) -> RuleMask {
        var out = RuleMask()
        if (styleBits & 4) != 0 { out.insert(.fileLength) }
        if (styleBits & 8) != 0 { out.insert(.functionLength) }
        if (styleBits & 32) != 0 { out.insert(.cyclomaticComplexity) }
        if (styleBits & 262_144) != 0 { out.insert(.parameterCount) }
        if (styleBits & 524_288) != 0 { out.insert(.redundantTotal) }
        if (styleBits & 1_048_576) != 0 { out.insert(.namingConvention) }
        return out
    }

    // swiftlint:disable:next function_parameter_count
    private static func applyDirective(
        action: UInt64,
        hasReason: Bool,
        mask: RuleMask,
        sawNonCommentCode: Bool,
        active: inout RuleMask,
        fileSuppressed: inout RuleMask,
        nextDis: inout RuleMask,
        nextEn: inout RuleMask,
        thisDis: inout RuleMask,
        thisEn: inout RuleMask
    ) {
        switch action {
            case 1 where hasReason:  // disableRegion
                active.formUnion(mask)
                if !sawNonCommentCode { fileSuppressed.formUnion(mask) }
            case 5 where hasReason:  // disableFile
                active.formUnion(mask)
                fileSuppressed.formUnion(mask)
            case 2:  // enableRegion
                active.subtract(mask)
                fileSuppressed.subtract(mask)
            case 3 where hasReason:  // disableNext
                nextDis.formUnion(mask)
            case 4 where hasReason:  // disableThis
                thisDis.formUnion(mask)
            case 6:  // enableThis
                thisEn.formUnion(mask)
            case 7:  // enableNext
                nextEn.formUnion(mask)
            default:
                break
        }
    }

    /// Scans one source line tracking multiline `"""` string literals and nested `/* ... */` block comments,
    /// returning the code outside comments/strings, any real `// ...` line comment, and whether code appeared.
    static func scanLineForComment(
        _ line: Substring,
        inTripleString: inout Bool,
        blockCommentDepth: inout Int
    ) -> LineScan {
        var code = ""
        var inString = false
        var escaped = false
        var sawCode = false
        var i = line.startIndex
        while i < line.endIndex {
            let ch = line[i]
            let next = line.index(after: i)
            if inTripleString {
                if ch == "\"", line[i...].hasPrefix("\"\"\"") {
                    inTripleString = false
                    i = line.index(i, offsetBy: 3)
                    continue
                }
                i = next
                continue
            }
            if blockCommentDepth > 0 {
                if ch == "/", next < line.endIndex, line[next] == "*" {
                    blockCommentDepth += 1
                    i = line.index(after: next)
                } else if ch == "*", next < line.endIndex, line[next] == "/" {
                    blockCommentDepth -= 1
                    i = line.index(after: next)
                } else {
                    i = next
                }
                continue
            }
            if inString {
                if escaped {
                    escaped = false
                } else if ch == "\\" {
                    escaped = true
                } else if ch == "\"" {
                    inString = false
                }
                i = next
                continue
            }
            if ch == "\"", line[i...].hasPrefix("\"\"\"") {
                inTripleString = true
                sawCode = true
                i = line.index(i, offsetBy: 3)
                continue
            }
            if ch == "\"" {
                inString = true
                sawCode = true
                i = next
                continue
            }
            if ch == "/", next < line.endIndex, line[next] == "/" {
                return LineScan(code: code, comment: line[i...], sawCode: sawCode)
            }
            if ch == "/", next < line.endIndex, line[next] == "*" {
                blockCommentDepth += 1
                i = line.index(after: next)
                continue
            }
            if ch != " " && ch != "\t" && ch != "\r" { sawCode = true }
            code.append(ch)
            i = next
        }
        return LineScan(code: code, comment: nil, sawCode: sawCode)
    }
}
