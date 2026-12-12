public import AemiLSP

/// Indexed symbol location, signature, `///` documentation & proof metadata for an `.al` document.
public struct AlSymbolInfo: Sendable, Equatable {
    public let name: String
    public let qualifiedName: String
    public let kind: SymbolKind
    public let range: AemiLSP.Range
    public let uri: DocumentURI?
    public let signature: String
    public let proofBadge: String?
    public let documentation: String?
    public let params: [String]

    public init(
        name: String,
        qualifiedName: String,
        kind: SymbolKind,
        range: AemiLSP.Range,
        uri: DocumentURI? = nil,
        signature: String,
        proofBadge: String?,
        documentation: String? = nil,
        params: [String] = []
    ) {
        self.name = name
        self.qualifiedName = qualifiedName
        self.kind = kind
        self.range = range
        self.uri = uri
        self.signature = signature
        self.proofBadge = proofBadge
        self.documentation = documentation
        self.params = params
    }
}

/// Complete analysis snapshot of one open `.al` `AemiLSP.TextDocument`.
public struct AlDocumentSnapshot: Sendable {
    public let uri: DocumentURI
    public let lines: [String]
    public let diagnostics: [Diagnostic]
    public let symbols: [AlSymbolInfo]

    public func word(at position: Position) -> String? {
        guard position.line >= 0, position.line < lines.count else { return nil }
        let chars = Array(lines[position.line])
        guard !chars.isEmpty else { return nil }
        let pos = min(max(position.character, 0), chars.count - 1)
        func isWordChar(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber || ch == "_" }
        var idx = pos
        if !isWordChar(chars[idx]), idx > 0, isWordChar(chars[idx - 1]) { idx -= 1 }
        guard isWordChar(chars[idx]) else { return nil }
        var start = idx
        while start > 0, isWordChar(chars[start - 1]) { start -= 1 }
        var end = idx + 1
        while end < chars.count, isWordChar(chars[end]) { end += 1 }
        return String(chars[start ..< end])
    }

    /// Returns `"Owner.member"` when the cursor sits on `member` preceded by `Owner.`.
    public func qualifiedWord(at position: Position) -> String? {
        guard position.line >= 0, position.line < lines.count else { return nil }
        let chars = Array(lines[position.line])
        guard !chars.isEmpty else { return nil }
        let pos = min(max(position.character, 0), chars.count - 1)
        func isWordChar(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber || ch == "_" }
        var idx = pos
        if !isWordChar(chars[idx]), idx > 0, isWordChar(chars[idx - 1]) { idx -= 1 }
        guard isWordChar(chars[idx]) else { return nil }
        var start = idx
        while start > 0, isWordChar(chars[start - 1]) { start -= 1 }
        var end = idx + 1
        while end < chars.count, isWordChar(chars[end]) { end += 1 }
        let member = String(chars[start ..< end])
        guard start >= 2, chars[start - 1] == "." else { return nil }
        var ownerEnd = start - 1
        if ownerEnd > 0, chars[ownerEnd - 1] == ">" {
            while ownerEnd > 0, chars[ownerEnd - 1] != "<" { ownerEnd -= 1 }
            if ownerEnd > 0 { ownerEnd -= 1 }
        }
        var ownerStart = ownerEnd
        while ownerStart > 0, isWordChar(chars[ownerStart - 1]) { ownerStart -= 1 }
        guard ownerStart < ownerEnd else { return nil }
        let owner = String(chars[ownerStart ..< ownerEnd])
        return "\(owner).\(member)"
    }

    /// Returns the receiver identifier before a trailing `.` at `position` (for dot completion).
    public func dotCompletionOwner(at position: Position) -> String? {
        guard position.line >= 0, position.line < lines.count else { return nil }
        let line = lines[position.line]
        let prefix = String(line.prefix(max(0, position.character)))
        guard let dotIdx = prefix.lastIndex(of: ".") else { return nil }
        let afterDot = prefix[prefix.index(after: dotIdx)...]
        guard afterDot.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "_" }) else { return nil }
        var beforeDot = String(prefix[..<dotIdx])
        if beforeDot.hasSuffix(">"), let lt = beforeDot.lastIndex(of: "<") {
            beforeDot = String(beforeDot[..<lt])
        }
        let owner = String(beforeDot.reversed().prefix { $0.isLetter || $0.isNumber || $0 == "_" }.reversed())
        return owner.isEmpty ? nil : owner
    }

    /// Extracts `(callee, activeParameterIndex)` when the cursor is inside a `callee(arg0, arg1` call.
    public func callContext(at position: Position) -> (callee: String, activeParameter: Int)? {
        guard position.line >= 0, position.line < lines.count else { return nil }
        let prefix = Array(lines[position.line].prefix(max(0, position.character)))
        var depth = 0
        var commas = 0
        var openIdx: Int?
        for idx in prefix.indices.reversed() {
            let ch = prefix[idx]
            if ch == ")" {
                depth += 1
            } else if ch == "(" {
                if depth == 0 {
                    openIdx = idx
                    break
                }
                depth -= 1
            } else if ch == ",", depth == 0 {
                commas += 1
            }
        }
        guard let openIdx, openIdx > 0 else { return nil }
        var end = openIdx
        while end > 0, prefix[end - 1] == " " { end -= 1 }
        var start = end
        while start > 0,
            prefix[start - 1].isLetter || prefix[start - 1].isNumber || prefix[start - 1] == "_"
                || prefix[start - 1] == "."
        {
            start -= 1
        }
        let callee = String(prefix[start ..< end])
        return callee.isEmpty ? nil : (callee, commas)
    }

    public func lookupSymbol(at position: Position) -> AlSymbolInfo? {
        if let qualified = qualifiedWord(at: position),
            let hit = symbols.first(where: { $0.qualifiedName == qualified })
        {
            return hit
        }
        guard let word = word(at: position) else { return nil }
        return symbols.first { $0.qualifiedName == word } ?? symbols.first { $0.name == word }
    }
}
