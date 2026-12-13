internal import AlParse

/// Exact source position of a mutated expression node: the node's rank among same-spelling nodes of the body in
/// source order (`AlSourceOrder`) picks the same-rank token among the body's tokens. The token list starts after
/// the signature and any `spec`, drops generic argument lists (`Span<u8>`, `load<T>(`), and merges the adjacent
/// `<` `<` / `>` `>` pairs the lexer emits for shifts. Integer literals compare by value (`0x10` is `16`).
struct AlMutationLocator {
    private struct Tok {
        let key: String
        let span: SourceSpan
    }

    private let tokens: [Tok]
    private let nodes: [AlSourceOrder.Node]
    private let nodeIndex: [String: Int]

    init?(syntax: AlSyntaxTable, declName: String, body: BlockExpr) {
        guard let id = syntax.declNodeIDs[declName], id.isValid, id.index < syntax.nodeStartTokens.count else {
            return nil
        }
        let start = Int(syntax.nodeStartTokens[id.index])
        let end = min(Int(syntax.nodeEndTokens[id.index]), syntax.tokenCount)
        guard let bodyStart = Self.bodyStart(syntax, from: start, to: end) else { return nil }
        let bodyEnd = end > bodyStart && syntax.tokenText(at: end - 1) == "}" ? end - 1 : end
        tokens = Self.tokens(syntax, bodyStart ..< bodyEnd)
        nodes = AlSourceOrder.nodes(in: body)
        var index: [String: Int] = [:]
        for (i, node) in nodes.enumerated() where index[node.path] == nil { index[node.path] = i }
        nodeIndex = index
    }

    /// The token of the node a mutant's AST path designates (`.wrap` and `.neg` variants mutate the same node).
    func span(forPath path: String) -> SourceSpan? {
        var nodePath = path
        for suffix in [".wrap", ".neg"] where nodePath.hasSuffix(suffix) { nodePath.removeLast(suffix.count) }
        guard let i = nodeIndex[nodePath] else { return nil }
        let key = nodes[i].key
        let rank = nodes[..<i].reduce(0) { $0 + ($1.key == key ? 1 : 0) }
        var seen = 0
        for tok in tokens where tok.key == key {
            if seen == rank { return tok.span }
            seen += 1
        }
        return nil
    }

    /// Index just after the body's `{`: the first top-level `{` that does not open a `spec` block.
    private static func bodyStart(_ syntax: AlSyntaxTable, from start: Int, to end: Int) -> Int? {
        var i = start
        var parens = 0
        while i < end {
            let text = syntax.tokenText(at: i)
            if text == "(" { parens += 1 }
            if text == ")" { parens -= 1 }
            if text == "spec", i + 1 < end, syntax.tokenText(at: i + 1) == "{" {
                i = closingBrace(syntax, from: i + 1, to: end) + 1
                continue
            }
            if text == "{", parens == 0 { return i + 1 }
            i += 1
        }
        return nil
    }

    private static func closingBrace(_ syntax: AlSyntaxTable, from open: Int, to end: Int) -> Int {
        var depth = 0
        for j in open ..< end {
            let text = syntax.tokenText(at: j)
            if text == "{" { depth += 1 }
            if text == "}" {
                depth -= 1
                if depth == 0 { return j }
            }
        }
        return end
    }

    private static func tokens(_ syntax: AlSyntaxTable, _ range: Range<Int>) -> [Tok] {
        var out: [Tok] = []
        var i = range.lowerBound
        while i < range.upperBound {
            let text = syntax.tokenText(at: i)
            let span = syntax.tokenSpan(at: i)
            if text == "<", let close = genericClose(syntax, open: i, end: range.upperBound) {
                i = close + 1
                continue
            }
            if text == "<" || text == ">", i + 1 < range.upperBound, syntax.tokenText(at: i + 1) == text,
                syntax.tokenSpan(at: i + 1).start == span.end
            {
                out.append(Tok(key: text + text, span: SourceSpan(start: span.start, end: span.end + 1)))
                i += 2
                continue
            }
            out.append(Tok(key: literalKey(text) ?? text, span: span))
            i += 1
        }
        return out
    }

    /// The matching `>` of a generic argument list opened by a `<` glued to an identifier, or `nil` when the `<`
    /// is a comparison (something other than type syntax before the closing `>`).
    private static func genericClose(_ syntax: AlSyntaxTable, open: Int, end: Int) -> Int? {
        guard open > 0, syntax.tokenSpan(at: open - 1).end == syntax.tokenSpan(at: open).start,
            isIdentifier(syntax.tokenText(at: open - 1))
        else { return nil }
        var depth = 0
        for j in open ..< min(end, open + 48) {
            let text = syntax.tokenText(at: j)
            switch text {
                case "<": depth += 1
                case ">":
                    depth -= 1
                    if depth == 0 { return j }
                case ",", ".", "?", "[", "]", ":", "*":
                    continue
                default:
                    if !isIdentifier(text) && literalKey(text) == nil { return nil }
            }
        }
        return nil
    }

    private static func isIdentifier(_ text: String) -> Bool {
        guard let first = text.unicodeScalars.first else { return false }
        return first == "_" || (first.properties.isAlphabetic && first.isASCII)
    }

    /// `#<value>` for an integer literal token (`1_000`, `0xFF`, `0b1010`, `0o17`), as the AST's `Int64`.
    static func literalKey(_ text: String) -> String? {
        guard let first = text.first, first.isNumber else { return nil }
        let digits = String(text.filter { $0 != "_" }).lowercased()
        let value: UInt64? =
            if digits.hasPrefix("0x") {
                UInt64(digits.dropFirst(2), radix: 16)
            } else if digits.hasPrefix("0b") {
                UInt64(digits.dropFirst(2), radix: 2)
            } else if digits.hasPrefix("0o") {
                UInt64(digits.dropFirst(2), radix: 8)
            } else {
                UInt64(digits)
            }
        guard let value else { return nil }
        // The parser stores literals above `Int64.max` (`0xFFFF_FFFF_FFFF_FFFF`) by bit pattern.
        return "#\(Int64(bitPattern: value))"
    }
}
