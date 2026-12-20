internal import AlLex

/// Produces LSP `textDocument/semanticTokens/full` delta-encoded token arrays (`[dLine, dChar, len, type, mods]`)
/// directly from `AlLex.Lexer` using **UTF-16 code units** (RFC / LSP 3.17 §3.1.1) and splitting
/// multiline tokens (e.g. `"""..."""` string literals) per line so editors never shift highlights on non-ASCII text!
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
                    prev: idx > 0 ? lexed.tokens[idx - 1] : nil,
                    next: idx + 1 < lexed.tokens.count ? lexed.tokens[idx + 1] : nil,
                    source: bytes
                )
            else { continue }
            guard AlLSPContracts.isValidSemanticTokenType(typeIdx) else { continue }

            let tokStart = Int(tok.offset)
            let tokEnd = min(tokStart + Int(tok.length), bytes.count)
            guard tokStart < tokEnd else { continue }

            // Split multiline tokens line-by-line and measure every column & length in UTF-16 code units!
            var segStart = tokStart
            while segStart < tokEnd {
                var segEnd = segStart
                while segEnd < tokEnd && bytes[segEnd] != 0x0A { segEnd += 1 }
                if segEnd > segStart {
                    let (line, lineByteStart) = lineAndByteStart(offset: segStart, lineStarts: lineStarts)
                    let colUTF16 = utf16Count(bytes[lineByteStart ..< segStart])
                    let lenUTF16 = utf16Count(bytes[segStart ..< segEnd])
                    if lenUTF16 > 0 {
                        let dLine = AlLSPContracts.semanticDeltaLine(line: line, prevLine: prevLine)
                        let dCol = AlLSPContracts.semanticDeltaColumn(deltaLine: dLine, col: colUTF16, prevCol: prevCol)
                        data.append(contentsOf: [dLine, dCol, lenUTF16, typeIdx, 0])
                        prevLine = line
                        prevCol = colUTF16
                    }
                }
                segStart = segEnd + 1
            }
        }
        return data
    }

    private static let specKeywords: Set<String> = [
        "spec", "requires", "ensures", "invariant", "axiom", "limit", "decreases", "effects",
        "constant_time", "no_alloc", "no_recursion", "proven", "sealed", "safe", "draft", "seam",
        "proves", "forall", "exists", "equiv", "old"
    ]
    private static let contextualKeywords: Set<String> = [
        "break", "continue", "secret", "untrusted", "linear", "ghost", "packed", "protocol", "extend",
        "macro", "session", "actor", "global", "async", "await", "suite", "test", "serialized", "native",
        "private", "package", "static", "mutating", "consuming", "borrowing", "inout", "consume",
        "sendable", "isolated", "concurrent", "nonisolated", "throws", "throw", "try", "do", "catch",
        "guard", "while", "const", "local", "init", "subscript", "operator", "precedence", "where",
        "some", "any", "migrate", "schedule", "unsafe", "nil", "self", "Self", "newValue"
    ]

    /// Words that are keywords only in declaration/attribute positions (not variable bindings like `let target = ...`!).
    private static let positionalAttributeKeywords: Set<String> = ["target", "get", "set"]

    private static func tokenTypeIndex(for tok: Token, prev: Token?, next: Token?, source: [UInt8]) -> Int? {
        switch tok.kind {
            case .kwMod, .kwUse, .kwPub, .kwFun, .kwType, .kwStruct, .kwEnum, .kwCase,
                .kwSwitch, .kwDefault, .kwLet, .kwVar, .kwMut, .kwIf, .kwElse, .kwFor,
                .kwReturn, .kwDefer, .kwWith, .kwIn, .kwAs, .kwIs, .kwTrue, .kwFalse:
                return 0
            case .intLit, .floatLit:
                return 4
            case .stringLit, .byteStringLit, .charLit:
                return 5
            case .atTag:
                return 7
            case .ident:
                let start = Int(tok.offset)
                let end = min(start + Int(tok.length), source.count)
                let word = String(decoding: source[start ..< end], as: UTF8.self)
                if specKeywords.contains(word) { return 7 }
                if positionalAttributeKeywords.contains(word) {
                    if prev?.kind == .kwLet || prev?.kind == .kwVar { return 3 }
                    if word == "target", next?.kind == .lParen { return 0 }
                    if word == "get" || word == "set", next?.kind == .lBrace || next?.kind == .lParen { return 0 }
                    return 3
                }
                if contextualKeywords.contains(word) {
                    if prev?.kind == .kwLet || prev?.kind == .kwVar { return 3 }
                    return 0
                }
                if let first = word.first, first.isUppercase || isPrimitiveType(word) { return 1 }
                if next?.kind == .lParen { return 2 }
                return 3
            default:
                return nil
        }
    }

    private static func isPrimitiveType(_ word: String) -> Bool {
        switch word {
            case "u1", "u2", "u4", "u7", "u8", "u16", "u24", "u31", "u32", "u64", "u128",
                "usize", "isize", "i8", "i16", "i32", "i64", "i128", "f16", "f32", "f64",
                "bool", "char", "void", "never":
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

    private static func lineAndByteStart(offset: Int, lineStarts: [Int]) -> (Int, Int) {
        var lo = 0
        var hi = lineStarts.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if lineStarts[mid] <= offset { lo = mid } else { hi = mid - 1 }
        }
        return (lo, lineStarts[lo])
    }

    /// Counts UTF-16 code units in a UTF-8 byte slice in O(n) without heap allocation:
    /// ASCII / 2-byte / 3-byte UTF-8 scalars = 1 UTF-16 unit; 4-byte UTF-8 scalars (emoji) = 2 UTF-16 units!
    static func utf16Count(_ slice: ArraySlice<UInt8>) -> Int {
        var units = 0
        for b in slice {
            if b < 0x80 {
                units += 1
            } else if b >= 0xF0 {
                units += 2
            } else if b >= 0xC0 {
                units += 1
            }
        }
        return units
    }
}
