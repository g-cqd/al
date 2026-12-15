internal import Foundation

extension AlDocIndexer {
    /// Finds the exact 1-based line range `{ ... }` of a top-level type declaration using word boundaries.
    static func findTypeScope(keyword: String, name: String, in lines: [String]) -> ClosedRange<Int> {
        let total = max(1, lines.count)
        for idx in lines.indices {
            let line = lines[idx]
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") { continue }
            if matchesDeclHeader(line, keyword: keyword, name: name, requireParen: false) {
                let startLine = idx + 1
                var depth = 0
                var sawOpen = false
                for j in idx ..< lines.count {
                    for ch in stripLineComment(lines[j]) {
                        if ch == "{" {
                            depth += 1
                            sawOpen = true
                        } else if ch == "}" {
                            depth -= 1
                            if sawOpen, depth <= 0 {
                                return startLine ... (j + 1)
                            }
                        }
                    }
                }
                return startLine ... total
            }
        }
        return 1 ... total
    }

    /// Maps compiler-desugared operator/subscript method names back to their source syntax headers.
    private static func operatorSourceNeedles(for name: String) -> [String] {
        switch name {
            case "op_eq": return ["operator fun ==(", "fun ==("]
            case "op_ne": return ["operator fun !=(", "fun !=("]
            case "op_lt": return ["operator fun <(", "fun <("]
            case "op_le": return ["operator fun <=(", "fun <=("]
            case "op_gt": return ["operator fun >(", "fun >("]
            case "op_ge": return ["operator fun >=(", "fun >=("]
            case "op_add": return ["operator fun +(", "fun +("]
            case "op_sub": return ["operator fun -(", "fun -("]
            case "op_mul": return ["operator fun *(", "fun *("]
            case "op_div": return ["operator fun /(", "fun /("]
            case "op_subscript": return ["subscript(", "operator fun []("]
            case "op_subscript_set": return ["subscript(mut ", "operator fun []=("]
            default: return []
        }
    }

    static func isInitializerName(_ name: String) -> Bool {
        name == "init" || name.hasPrefix("init__ov")
    }

    private static func matchesInitHeader(_ line: String) -> Bool {
        let code = stripLineComment(line)
        var searchStart = code.startIndex
        while let range = code.range(of: "init", range: searchStart ..< code.endIndex) {
            let beforeOk =
                range.lowerBound == code.startIndex
                || !isIdentChar(code[code.index(before: range.lowerBound)])
            let afterIdx = range.upperBound
            let afterOk = afterIdx < code.endIndex && (code[afterIdx] == "(" || code[afterIdx] == "<")
            if beforeOk, afterOk {
                // Reject `foo.init(` calls — only match declarations preceded by whitespace or modifiers.
                let prefix = code[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
                let modifierOk =
                    prefix.isEmpty
                    || prefix.split(whereSeparator: \.isWhitespace)
                        .allSatisfy {
                            $0 == "pub" || $0 == "private" || $0 == "nonisolated" || $0 == "concurrent" || $0 == "async"
                        }
                if modifierOk { return true }
            }
            searchStart = range.upperBound
        }
        return false
    }

    /// Finds the exact 1-based line of `fun <name>(`, `init(`, `operator fun <op>(`, or `subscript(` within `scopeLines`.
    static func findScopedFunLine(
        name: String,
        in lines: [String],
        within scopeLines: ClosedRange<Int>,
        excluding usedLines: Set<Int> = []
    ) -> Int {
        guard !lines.isEmpty else { return scopeLines.lowerBound }
        let lo = AlDocContracts.scopeStartIndex(lowerLine: scopeLines.lowerBound, lineCount: lines.count)
        let hi = AlDocContracts.scopeEndIndex(upperLine: scopeLines.upperBound, lineCount: lines.count)
        guard lo <= hi else { return scopeLines.lowerBound }
        let isInit = isInitializerName(name)
        let opNeedles = operatorSourceNeedles(for: name)
        for idx in lo ... hi {
            if usedLines.contains(idx + 1) { continue }
            let trimmed = lines[idx].trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("//") { continue }
            if isInit, matchesInitHeader(lines[idx]) {
                return idx + 1
            }
            if matchesDeclHeader(lines[idx], keyword: "fun", name: name, requireParen: true) {
                return idx + 1
            }
            if !opNeedles.isEmpty {
                let code = stripLineComment(lines[idx])
                if opNeedles.contains(where: { code.contains($0) }) { return idx + 1 }
            }
        }
        return scopeLines.lowerBound
    }

    static func matchesDeclHeader(
        _ line: String,
        keyword: String,
        name: String,
        requireParen: Bool
    ) -> Bool {
        let code = stripLineComment(line)
        let targets = ["\(keyword) \(name)", "\(keyword) `\(name)`"]
        for needle in targets {
            var searchStart = code.startIndex
            while let range = code.range(of: needle, range: searchStart ..< code.endIndex) {
                let beforeOk =
                    range.lowerBound == code.startIndex
                    || !isIdentChar(code[code.index(before: range.lowerBound)])
                let afterIdx = range.upperBound
                let afterOk: Bool
                if afterIdx == code.endIndex {
                    afterOk = !requireParen
                } else {
                    let nextCh = code[afterIdx]
                    if requireParen {
                        afterOk = nextCh == "(" || nextCh == "<"
                    } else {
                        afterOk = !isIdentChar(nextCh)
                    }
                }
                if beforeOk, afterOk { return true }
                searchStart = range.upperBound
            }
        }
        return false
    }

    static func isIdentChar(_ ch: Character) -> Bool {
        ch.isLetter || ch.isNumber || ch == "_"
    }

    static func stripLineComment(_ line: String) -> String {
        if let r = line.range(of: "//") { return String(line[..<r.lowerBound]) }
        return line
    }

    static func parseDocBefore(line1Based: Int, in lines: [String]) -> AlDocComment {
        var collected: [String] = []
        var cursor = line1Based - 2
        while cursor >= 0 {
            let trimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
            guard isStandaloneModifierLine(trimmed) else { break }
            cursor -= 1
        }
        while cursor >= 0 {
            let trimmed = lines[cursor].trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("///") else { break }
            let body = String(trimmed.dropFirst(3))
            collected.append(body.hasPrefix(" ") ? String(body.dropFirst()) : body)
            cursor -= 1
        }
        return AlDocCommentParser.parse(collected.reversed().joined(separator: "\n"))
    }

    private static func isStandaloneModifierLine(_ trimmed: String) -> Bool {
        if trimmed == "nonisolated" || trimmed == "concurrent" || trimmed == "serialized" { return true }
        if trimmed.hasPrefix("target("), trimmed.hasSuffix(")") { return true }
        if trimmed.hasPrefix("isolated("), trimmed.hasSuffix(")") { return true }
        return false
    }
}
