/// Diagnostic emitted by ``Lexer`` without aborting tokenization.
public struct LexDiagnostic: Sendable, Equatable {
    public let message: String
    public let offset: Int

    public init(message: String, offset: Int) {
        self.message = message
        self.offset = offset
    }
}

/// Complete Stage-1 output: packed token array, source bytes, `{ -> }` brace-jump table, and diagnostics.
public struct LexResult: Sendable {
    public let source: [UInt8]
    public let tokens: [Token]
    /// Maps each `{` token index to its matching `}` token index (computed lazily on demand when not prebuilt).
    public var braceJump: [Int: Int] {
        if !storedBraceJump.isEmpty { return storedBraceJump }
        var map: [Int: Int] = [:]
        var stack: [Int] = []
        for (idx, tok) in tokens.enumerated() {
            if tok.kind == .lBrace {
                stack.append(idx)
            } else if tok.kind == .rBrace, let openIdx = stack.popLast() {
                map[openIdx] = idx
                map[idx] = openIdx
            }
        }
        return map
    }
    private let storedBraceJump: [Int: Int]
    public let diagnostics: [LexDiagnostic]

    public init(source: [UInt8], tokens: [Token], braceJump: [Int: Int], diagnostics: [LexDiagnostic]) {
        self.source = source
        self.tokens = tokens
        self.storedBraceJump = braceJump
        self.diagnostics = diagnostics
    }

    public func text(of token: Token) -> String {
        let start = token.offset
        let end = min(source.count, start + token.length)
        guard start <= end else { return "" }
        return String(decoding: source[start ..< end], as: UTF8.self)
    }

    public func lineAndColumn(at byteOffset: Int) -> (line: Int, column: Int) {
        let limit = min(byteOffset, source.count)
        var line = 1
        var col = 1
        for idx in 0 ..< limit {
            if source[idx] == 0x0A {
                line += 1
                col = 1
            } else {
                col += 1
            }
        }
        return (line, col)
    }
}
