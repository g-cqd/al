/// Context-free Stage-1 lexer for `al`.
public enum Lexer {
    struct ScanState {
        let bytes: [UInt8]
        var index: Int = 0
        var sawNewline: Bool = false
        var sawGap: Bool = true
        var tokens: [Token] = []
        var braceStack: [Int] = []
        var braceJump: [Int: Int] = [:]
        var diagnostics: [LexDiagnostic] = []

        init(_ bytes: [UInt8]) {
            self.bytes = bytes
            self.tokens.reserveCapacity(max(16, bytes.count / 4))
        }

        mutating func takeFlags() -> TokenFlags {
            var flags = TokenFlags()
            if sawNewline { flags.insert(.newlineBefore) }
            if !sawGap { flags.insert(.adjacentPrev) }
            sawNewline = false
            sawGap = false
            return flags
        }

        mutating func emit(_ kind: TokenKind, flags: TokenFlags, start: Int, end: Int) {
            tokens.append(Token(kind: kind, flags: flags, offset: UInt32(start), length: UInt32(end - start)))
        }
    }

    public static func lex(_ source: String) -> LexResult {
        lex(Array(source.utf8))
    }

    public static func lex(_ bytes: [UInt8]) -> LexResult {
        var state = ScanState(bytes)
        while state.index < bytes.count {
            if skipTrivia(&state) { continue }
            scanNextToken(&state)
        }
        var eofFlags = TokenFlags()
        if state.sawNewline { eofFlags.insert(.newlineBefore) }
        state.emit(.eof, flags: eofFlags, start: bytes.count, end: bytes.count)
        return LexResult(
            source: bytes,
            tokens: state.tokens,
            braceJump: state.braceJump,
            diagnostics: state.diagnostics
        )
    }

    private static func scanNextToken(_ state: inout ScanState) {
        let flags = state.takeFlags()
        let start = state.index
        let byte = state.bytes[start]

        if scanLiteralOrPrefix(&state, byte: byte, flags: flags, start: start) { return }
        if scanDelimiter(&state, byte: byte, flags: flags, start: start) { return }
        if isOperatorByte(byte) {
            let kind = scanOperator(state.bytes, from: &state.index)
            state.emit(kind, flags: flags, start: start, end: state.index)
            return
        }
        state.diagnostics.append(LexDiagnostic(message: "unexpected byte 0x\(String(byte, radix: 16))", offset: start))
        state.index += 1
        state.emit(.invalid, flags: flags, start: start, end: state.index)
    }
}
