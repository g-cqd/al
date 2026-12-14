internal import AlLex

/// Produces LSP `textDocument/semanticTokens/full` delta-encoded token arrays (`[dLine, dChar, len, type, mods]`)
/// directly from `AlLex.Lexer` so VS Code highlights `al` keywords, types, specs, numbers, and strings accurately.
public enum AlSemanticTokens {
    /// Legend matching `semanticTokensProvider.legend.tokenTypes`.
    public static let tokenTypes: [String] = [
        "keyword",  // 0
        "type",  // 1
        "function",  // 2
        "variable",  // 3
        "number",  // 4
        "string",  // 5
        "operator",  // 6
        "macro"  // 7 (spec / requires / ensures / limit / effects)
    ]

    public static func encode(source: String) -> [Int] {
        let lexed = Lexer.lex(source)
        let bytes = Array(source.utf8)
        let lineStarts = computeLineStarts(bytes)
        var data: [Int] = []
        var prevLine = 0
        var prevCol = 0

        for idx in lexed.tokens.indices {
            let tok = lexed.tokens[idx]
            guard tok.kind != .eof, tok.length > 0 else { continue }
            guard
                let typeIdx = tokenTypeIndex(
                    for: tok,
                    next: idx + 1 < lexed.tokens.count ? lexed.tokens[idx + 1] : nil,
                    source: bytes
                )
            else { continue }

            guard AlLSPContracts.isValidSemanticTokenType(typeIdx) else { continue }
            let (line, col) = lineAndColumn(offset: Int(tok.offset), lineStarts: lineStarts)
            let dLine = AlLSPContracts.semanticDeltaLine(line: line, prevLine: prevLine)
            let dCol = AlLSPContracts.semanticDeltaColumn(deltaLine: dLine, col: col, prevCol: prevCol)
            data.append(contentsOf: [dLine, dCol, Int(tok.length), typeIdx, 0])
            prevLine = line
            prevCol = col
        }
        return data
    }

    private static let specKeywords: Set<String> = [
        "spec", "requires", "ensures", "invariant", "limit", "effects", "constant_time", "proven", "sealed", "safe",
        "draft", "seam"
    ]
    private static let contextualKeywords: Set<String> = [
        "break", "continue", "secret", "linear", "protocol", "extend", "session", "actor", "global", "async", "await",
        "suite", "test", "serialized", "native", "private", "package", "move", "isolated", "concurrent", "nonisolated",
        "throws", "throw", "try", "do", "catch"
    ]

    private static func tokenTypeIndex(for tok: Token, next: Token?, source: [UInt8]) -> Int? {
        switch tok.kind {
            case .kwMod, .kwUse, .kwPub, .kwFun, .kwType, .kwStruct, .kwEnum, .kwCase,
                .kwSwitch, .kwDefault, .kwLet, .kwVar, .kwMut, .kwIf, .kwElse, .kwFor,
                .kwReturn, .kwDefer, .kwWith, .kwIn, .kwAs, .kwIs, .kwTrue, .kwFalse:
                return 0
            case .intLit, .floatLit:
                return 4
            case .stringLit, .byteStringLit, .charLit:
                return 5
            case .ident:
                let start = Int(tok.offset)
                let end = min(start + Int(tok.length), source.count)
                let word = String(decoding: source[start ..< end], as: UTF8.self)
                if specKeywords.contains(word) { return 7 }
                if contextualKeywords.contains(word) { return 0 }
                if let first = word.first, first.isUppercase || isPrimitiveType(word) { return 1 }
                if next?.kind == .lParen { return 2 }
                return 3
            default:
                return nil
        }
    }

    private static func isPrimitiveType(_ word: String) -> Bool {
        switch word {
            case "u8", "u16", "u32", "u64", "usize", "i8", "i16", "i32", "i64", "f32", "f64", "bool":
                return true
            default:
                return false
        }
    }

    private static func computeLineStarts(_ bytes: [UInt8]) -> [Int] {
        var starts = [0]
        for (i, b) in bytes.enumerated() where b == 0x0A {
            starts.append(i + 1)
        }
        return starts
    }

    private static func lineAndColumn(offset: Int, lineStarts: [Int]) -> (Int, Int) {
        var lo = 0
        var hi = lineStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStarts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return (lo, offset - lineStarts[lo])
    }
}
