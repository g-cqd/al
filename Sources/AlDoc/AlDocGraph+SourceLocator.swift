internal import AlParse
internal import AlVerify
internal import Foundation

extension AlDocIndexer {
    enum MemberLocatorKind {
        case field(isMutable: Bool)
        case enumCase
        case protocolRequirement(rawName: String)
        case sessionTransition
    }

    /// Pre-stripped representation of a single source line with comment/literal state after stripping.
    struct StrippedLine: Sendable {
        let code: String
        let blockCommentDepthAfter: Int
        let inTripleQuoteAfter: Bool
    }

    /// Pre-strips comments and string literals once per file in O(N) UTF-8 bytes so member/constant/type
    /// locators never re-scan or allocate `[Character]` arrays repeatedly.
    static func precomputeStrippedLines(_ lines: [String]) -> [StrippedLine] {
        var result: [StrippedLine] = []
        result.reserveCapacity(lines.count)
        var bc = 0
        var tq = false
        for line in lines {
            let code = stripCommentsAndLiterals(line, blockCommentDepth: &bc, inTripleQuote: &tq)
            result.append(StrippedLine(code: code, blockCommentDepthAfter: bc, inTripleQuoteAfter: tq))
        }
        return result
    }

    /// Strips `//`, nested `/* ... */`, `"..."`, `'...'`, and `"""..."""` from `line` while updating
    /// cross-line block comment and triple-quote state so brace depth is never fooled by comments/literals.
    static func stripCommentsAndLiterals(
        _ line: String,
        blockCommentDepth: inout Int,
        inTripleQuote: inout Bool
    ) -> String {
        let bytes = Array(line.utf8)
        let n = bytes.count
        var out: [UInt8] = []
        out.reserveCapacity(n)
        var i = 0
        while i < n {
            if inTripleQuote {
                if i + 2 < n, bytes[i] == 0x22, bytes[i + 1] == 0x22, bytes[i + 2] == 0x22 {
                    inTripleQuote = false
                    i += 3
                } else {
                    i += 1
                }
            } else if blockCommentDepth > 0 {
                if i + 1 < n, bytes[i] == 0x2F, bytes[i + 1] == 0x2A {
                    blockCommentDepth += 1
                    i += 2
                } else if i + 1 < n, bytes[i] == 0x2A, bytes[i + 1] == 0x2F {
                    blockCommentDepth -= 1
                    i += 2
                } else {
                    i += 1
                }
            } else if i + 1 < n, bytes[i] == 0x2F, bytes[i + 1] == 0x2F {
                break
            } else if i + 1 < n, bytes[i] == 0x2F, bytes[i + 1] == 0x2A {
                blockCommentDepth = 1
                i += 2
            } else if i + 2 < n, bytes[i] == 0x22, bytes[i + 1] == 0x22, bytes[i + 2] == 0x22 {
                inTripleQuote = true
                i += 3
            } else if bytes[i] == 0x22 || bytes[i] == 0x27 {
                let q = bytes[i]
                i += 1
                var esc = false
                while i < n {
                    if esc {
                        esc = false
                    } else if bytes[i] == 0x5C {
                        esc = true
                    } else if bytes[i] == q {
                        i += 1
                        break
                    }
                    i += 1
                }
            } else {
                out.append(bytes[i])
                i += 1
            }
        }
        return String(decoding: out, as: UTF8.self)
    }

    /// Finds the exact 1-based line range `{ ... }` of a top-level type declaration using word boundaries.
    static func findTypeScope(
        keyword: String,
        name: String,
        in lines: [String],
        stripped: [StrippedLine]? = nil
    ) -> ClosedRange<Int> {
        let total = max(1, lines.count)
        let pre = stripped ?? precomputeStrippedLines(lines)
        for idx in pre.indices {
            let entry = pre[idx]
            if entry.blockCommentDepthAfter == 0, !entry.inTripleQuoteAfter,
                matchesDeclHeader(entry.code, keyword: keyword, name: name, requireParen: false)
            {
                let startLine = idx + 1
                var depth = 0
                var sawOpen = false
                for j in idx ..< pre.count {
                    for b in pre[j].code.utf8 {
                        if b == 0x7B {
                            depth += 1
                            sawOpen = true
                        } else if b == 0x7D {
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

    /// Finds the exact 1-based line of a direct member (field, enum case, protocol requirement, or
    /// session transition) at brace depth 1 inside `scopeLines`. Returns `nil` when not found (never
    /// falls back to the enclosing type header line, preventing false doc-comment inheritance).
    static func findScopedMemberLine(
        kind: MemberLocatorKind,
        name: String,
        in lines: [String],
        stripped: [StrippedLine]? = nil,
        within scopeLines: ClosedRange<Int>,
        excluding usedLines: Set<Int> = []
    ) -> Int? {
        guard !lines.isEmpty else { return nil }
        let lo = AlDocContracts.scopeStartIndex(lowerLine: scopeLines.lowerBound, lineCount: lines.count)
        let hi = AlDocContracts.scopeEndIndex(upperLine: scopeLines.upperBound, lineCount: lines.count)
        guard lo <= hi else { return nil }
        let pre = stripped ?? precomputeStrippedLines(lines)
        var depth = 0
        var parenDepth = 0
        for idx in lo ... hi {
            let depthAtLineStart = depth
            let parenAtLineStart = parenDepth
            let code = pre[idx].code
            let line1 = idx + 1
            if depthAtLineStart == 1, parenAtLineStart == 0, !usedLines.contains(line1),
                matchesMemberLine(code, kind: kind, name: name)
            {
                return line1
            }
            for b in code.utf8 {
                if b == 0x7B {
                    depth += 1
                } else if b == 0x7D {
                    depth = max(0, depth - 1)
                } else if b == 0x28 || b == 0x5B {
                    parenDepth += 1
                } else if b == 0x29 || b == 0x5D {
                    parenDepth = max(0, parenDepth - 1)
                }
            }
        }
        return nil
    }

    private static func matchesMemberLine(_ code: String, kind: MemberLocatorKind, name: String) -> Bool {
        let trimmed = code.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return false }
        switch kind {
            case .field(let isMutable):
                let kw = isMutable ? "var" : "let"
                guard matchesDeclHeader(code, keyword: kw, name: name, requireParen: false) else { return false }
                // Reject function headers (`fun ...`) and ensure field is followed by `:`, `=`, or whitespace.
                return !matchesDeclKeywordPrefix(trimmed, keyword: "fun")
            case .enumCase:
                return matchesDeclHeader(code, keyword: "case", name: name, requireParen: false)
            case .protocolRequirement(let rawName):
                if isInitializerName(rawName), matchesInitHeader(code) { return true }
                if matchesDeclHeader(code, keyword: "fun", name: rawName, requireParen: true) { return true }
                let opNeedles = operatorSourceNeedles(for: rawName)
                return !opNeedles.isEmpty && opNeedles.contains(where: { code.contains($0) })
            case .sessionTransition:
                return matchesDeclHeader(code, keyword: "state", name: name, requireParen: false)
        }
    }

    private static func matchesDeclKeywordPrefix(_ trimmed: String, keyword: String) -> Bool {
        let words = trimmed.split(whereSeparator: \.isWhitespace)
        for w in words {
            if w == keyword { return true }
            if w == "pub" || w == "private" || w == "static" || w == "nonisolated" || w == "concurrent"
                || w == "async" || w == "operator"
            {
                continue
            }
            return false
        }
        return false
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
                            $0 == "pub" || $0 == "private" || $0 == "nonisolated" || $0 == "concurrent"
                                || $0 == "async" || $0 == "native" || ($0.hasPrefix("\"") && $0.hasSuffix("\""))
                        }
                if modifierOk { return true }
            }
            searchStart = range.upperBound
        }
        return false
    }

    static func makeConstantSymbol(
        _ fn: FunctionDecl,
        owner: String?,
        scopeLines: ClosedRange<Int>,
        ctx: ExtractCtx,
        excluding usedLines: Set<Int>
    ) -> RawSymbol {
        let sourceName = String(fn.name.dropFirst(Parser.constantPrefix.count))
        let carrierQualified = owner.map { "\($0).\(fn.name)" } ?? fn.name
        let lineNo = findScopedConstantLine(
            name: sourceName,
            isStatic: owner != nil,
            in: ctx.lines,
            stripped: ctx.strippedLines,
            within: scopeLines,
            excluding: usedLines
        )
        let vis = fn.visibility == .public ? "pub " : ""
        let kw = owner == nil ? "let" : "static let"
        let sourceQualified = owner.map { "\($0).\(sourceName)" } ?? sourceName
        let resolvedType = fn.returnType ?? ctx.inferredConstantTypes[sourceQualified]
        let tyStr = resolvedType.map { ": \($0)" } ?? ""
        let valStr = fn.body.trailingExpr.map { " = \(formatConstantExpr($0))" } ?? ""
        let proof: String? =
            if let rec = ctx.receipts[carrierQualified], rec.status == .proven {
                rec.obligationsChecked > 0 ? "FormalSAT PROVEN (\(rec.obligationsChecked))" : "FormalSAT VERIFIED"
            } else {
                nil
            }
        return RawSymbol(
            name: sourceName,
            owner: owner,
            moduleName: ctx.moduleName,
            kind: "constant",
            visibility: "\(fn.visibility)",
            isNative: false,
            signature: "\(vis)\(kw) \(sourceName)\(tyStr)\(valStr)",
            specSummary: nil,
            proofStatus: proof,
            filePath: ctx.relFile,
            line: lineNo,
            doc: parseDocBefore(line1Based: lineNo, in: ctx.lines),
            members: []
        )
    }

    private static func formatConstantExpr(_ expr: Expr) -> String {
        switch expr {
            case .intLit(let v): return "\(v)"
            case .bigIntLit(let v): return v.description
            case .floatLit(let v): return "\(v)"
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let c): return "'\(UnicodeScalar(c))'"
            case .stringLit(let s): return "\"\(s)\""
            case .ident(let n): return n
            case .member(let base, let m): return "\(formatConstantExpr(base)).\(m)"
            case .unary(let op, let inner): return "\(op)\(formatConstantExpr(inner))"
            case .binary(let op, let l, let r): return "\(formatConstantExpr(l)) \(op) \(formatConstantExpr(r))"
            case .cast(let inner, let ty): return "\(formatConstantExpr(inner)) as \(ty)"
            case .call(let callee, _, let args):
                let argList =
                    args.map { a in
                        let v = formatConstantExpr(a.value)
                        return a.label.map { "\($0): \(v)" } ?? v
                    }
                    .joined(separator: ", ")
                return "\(formatConstantExpr(callee))(\(argList))"
            default: return "…"
        }
    }

    /// Finds the exact 1-based line of a module-level `let <name>:` or type-level `static let <name>:`
    /// constant declaration within `scopeLines`.
    static func findScopedConstantLine(
        name: String,
        isStatic: Bool,
        in lines: [String],
        stripped: [StrippedLine]? = nil,
        within scopeLines: ClosedRange<Int>,
        excluding usedLines: Set<Int> = []
    ) -> Int {
        guard !lines.isEmpty else { return scopeLines.lowerBound }
        let lo = AlDocContracts.scopeStartIndex(lowerLine: scopeLines.lowerBound, lineCount: lines.count)
        let hi = AlDocContracts.scopeEndIndex(upperLine: scopeLines.upperBound, lineCount: lines.count)
        guard lo <= hi else { return scopeLines.lowerBound }
        let pre = stripped ?? precomputeStrippedLines(lines)
        let targetDepth = isStatic ? 1 : 0
        var depth = 0
        for idx in lo ... hi {
            let depthAtStart = depth
            let code = pre[idx].code
            let line1 = idx + 1
            if depthAtStart == targetDepth, !usedLines.contains(line1),
                matchesDeclHeader(code, keyword: "let", name: name, requireParen: false),
                !isStatic || code.contains("static ")
            {
                return line1
            }
            for b in code.utf8 {
                if b == 0x7B {
                    depth += 1
                } else if b == 0x7D {
                    depth = max(0, depth - 1)
                }
            }
        }
        return scopeLines.lowerBound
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
            if let prop = computedPropertyName(name),
                matchesDeclHeader(lines[idx], keyword: "var", name: prop, requireParen: false)
            {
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

    /// The property a synthesized computed-property accessor (`__get_bits`, `__set_bits`) belongs to.
    static func computedPropertyName(_ accessor: String) -> String? {
        for prefix in ["__get_", "__set_"] where accessor.hasPrefix(prefix) {
            return String(accessor.dropFirst(prefix.count))
        }
        return nil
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
        if trimmed == "nonisolated" || trimmed == "concurrent" || trimmed == "serialized" || trimmed == "observable" {
            return true
        }
        // Attached macros & attributes (`@Observable`, `@propertyWrapper`, `@Equatable`, `@Clamped(min: 0, max: 100)`).
        if trimmed.hasPrefix("@") { return true }
        if trimmed.hasPrefix("target("), trimmed.hasSuffix(")") { return true }
        if trimmed.hasPrefix("isolated("), trimmed.hasSuffix(")") { return true }
        // Style directives (`// style:disable:next ...`) between `///` doc comments and a declaration
        // do not break doc-comment attachment.
        if trimmed.hasPrefix("// style:") { return true }
        return false
    }
}
