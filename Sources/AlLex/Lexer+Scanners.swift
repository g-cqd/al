extension Lexer {
    static func skipTrivia(_ state: inout ScanState) -> Bool {
        let bytes = state.bytes
        let count = bytes.count
        let byte = bytes[state.index]

        if byte == 0x20 || byte == 0x09 || byte == 0x0D {
            state.sawGap = true
            state.index += 1
            return true
        }
        if byte == 0x0A {
            state.sawGap = true
            state.sawNewline = true
            state.index += 1
            return true
        }
        if byte == 0x2F, state.index + 1 < count, bytes[state.index + 1] == 0x2F {
            state.sawGap = true
            state.index += 2
            while state.index < count, bytes[state.index] != 0x0A { state.index += 1 }
            return true
        }
        if byte == 0x2F, state.index + 1 < count, bytes[state.index + 1] == 0x2A {
            skipBlockComment(&state)
            return true
        }
        return false
    }

    private static func skipBlockComment(_ state: inout ScanState) {
        let bytes = state.bytes
        let count = bytes.count
        let start = state.index
        state.sawGap = true
        state.index += 2
        var depth = 1
        while state.index < count, depth > 0 {
            if bytes[state.index] == 0x0A { state.sawNewline = true }
            if bytes[state.index] == 0x2F, state.index + 1 < count, bytes[state.index + 1] == 0x2A {
                depth += 1
                state.index += 2
            } else if bytes[state.index] == 0x2A, state.index + 1 < count, bytes[state.index + 1] == 0x2F {
                depth -= 1
                state.index += 2
            } else {
                state.index += 1
            }
        }
        if depth > 0 {
            state.diagnostics.append(LexDiagnostic(message: "unterminated block comment", offset: start))
        }
    }

    static func scanLiteralOrPrefix(
        _ state: inout ScanState,
        byte: UInt8,
        flags: TokenFlags,
        start: Int
    ) -> Bool {
        if byte == 0x23 {
            scanHashOrRawString(&state, flags: flags, start: start)
            return true
        }
        if byte == 0x62, scanByteString(&state, flags: flags, start: start) {
            return true
        }
        if byte == 0x22 {
            scanQuotedString(&state, flags: flags, start: start, prefixLen: 0, hashes: 0)
            return true
        }
        if byte == 0x27 {
            scanCharLiteral(&state, flags: flags, start: start)
            return true
        }
        if byte == 0x5C, scanKeyPath(&state, flags: flags, start: start) {
            return true
        }
        if byte == 0x40, scanAtTag(&state, flags: flags, start: start) {
            return true
        }
        if byte == 0x60 {
            scanBacktickIdent(&state, flags: flags, start: start)
            return true
        }
        if isIdentStart(byte) {
            scanIdentifier(&state, flags: flags, start: start)
            return true
        }
        if isDigit(byte) {
            scanNumber(&state, flags: flags, start: start)
            return true
        }
        return false
    }

    private static func scanBacktickIdent(_ state: inout ScanState, flags: TokenFlags, start: Int) {
        let bytes = state.bytes
        state.index += 1  // skip opening '`'
        let innerStart = state.index
        while state.index < bytes.count, bytes[state.index] != 0x60, bytes[state.index] != 0x0A {
            state.index += 1
        }
        if state.index >= bytes.count || bytes[state.index] != 0x60 {
            state.diagnostics.append(LexDiagnostic(message: "unterminated backtick-escaped identifier", offset: start))
            state.emit(.invalid, flags: flags, start: start, end: state.index)
            return
        }
        if state.index == innerStart {
            state.index += 1
            state.diagnostics.append(LexDiagnostic(message: "empty backtick-escaped identifier", offset: start))
            state.emit(.invalid, flags: flags, start: start, end: state.index)
            return
        }
        state.index += 1  // skip closing '`'
        state.emit(.ident, flags: flags, start: start, end: state.index)
    }

    private static func scanHashOrRawString(_ state: inout ScanState, flags: TokenFlags, start: Int) {
        let bytes = state.bytes
        var hashEnd = start
        while hashEnd < bytes.count, bytes[hashEnd] == 0x23 { hashEnd += 1 }
        let hashes = hashEnd - start
        if hashEnd < bytes.count, bytes[hashEnd] == 0x22 {
            scanQuotedString(&state, flags: flags, start: start, prefixLen: 0, hashes: hashes)
            return
        }
        state.index += 1
        state.emit(.hash, flags: flags, start: start, end: state.index)
    }

    private static func scanByteString(_ state: inout ScanState, flags: TokenFlags, start: Int) -> Bool {
        let bytes = state.bytes
        guard start + 1 < bytes.count, bytes[start + 1] == 0x22 || bytes[start + 1] == 0x23 else { return false }
        var hashEnd = start + 1
        while hashEnd < bytes.count, bytes[hashEnd] == 0x23 { hashEnd += 1 }
        guard hashEnd < bytes.count, bytes[hashEnd] == 0x22 else { return false }
        scanQuotedString(&state, flags: flags, start: start, prefixLen: 1, hashes: hashEnd - (start + 1))
        return true
    }

    private static func scanQuotedString(
        _ state: inout ScanState,
        flags: TokenFlags,
        start: Int,
        prefixLen: Int,
        hashes: Int
    ) {
        let (closed, hasEsc) = advanceString(state.bytes, from: &state.index, prefixLen: prefixLen, hashes: hashes)
        if !closed {
            state.diagnostics.append(LexDiagnostic(message: "unterminated string literal", offset: start))
        }
        var outFlags = flags
        if hashes > 0 { outFlags.insert(.rawLiteral) }
        if hasEsc { outFlags.insert(.hasEscape) }
        let kind: TokenKind = prefixLen > 0 ? .byteStringLit : .stringLit
        state.emit(kind, flags: outFlags, start: start, end: state.index)
    }

    private static func advanceString(
        _ bytes: [UInt8],
        from index: inout Int,
        prefixLen: Int,
        hashes: Int
    ) -> (closed: Bool, hasEscape: Bool) {
        let count = bytes.count
        let qStart = index + prefixLen + hashes
        let isTriple =
            qStart + 2 < count && bytes[qStart] == 0x22
            && bytes[qStart + 1] == 0x22 && bytes[qStart + 2] == 0x22
        let quoteCount = isTriple ? 3 : 1
        index = qStart + quoteCount
        var hasEscape = false

        while index < count {
            if bytes[index] == 0x5C {
                if advanceStringEscape(bytes, from: &index, hashes: hashes) {
                    hasEscape = true
                    continue
                }
            }
            if bytes[index] == 0x22, matchesClosingDelimiter(bytes, at: index, quotes: quoteCount, hashes: hashes) {
                index += quoteCount + hashes
                return (true, hasEscape)
            }
            if !isTriple, bytes[index] == 0x0A { return (false, hasEscape) }
            index += 1
        }
        return (false, hasEscape)
    }

    private static func advanceStringEscape(_ bytes: [UInt8], from index: inout Int, hashes: Int) -> Bool {
        let count = bytes.count
        let needed = 1 + hashes + 1
        if index + needed <= count, bytes[index + 1 + hashes] == 0x28 {
            var allHashes = true
            if hashes > 0 {
                for offset in 1 ... hashes where bytes[index + offset] != 0x23 {
                    allHashes = false
                    break
                }
            }
            if allHashes {
                index += needed
                var depth = 1
                while index < count, depth > 0 {
                    if bytes[index] == 0x28 { depth += 1 } else if bytes[index] == 0x29 { depth -= 1 }
                    index += 1
                }
                return true
            }
        }
        if hashes == 0, index + 1 < count {
            index += 2
            return true
        }
        return false
    }

    private static func matchesClosingDelimiter(_ bytes: [UInt8], at index: Int, quotes: Int, hashes: Int) -> Bool {
        guard index + quotes + hashes <= bytes.count else { return false }
        for offset in 0 ..< quotes where bytes[index + offset] != 0x22 { return false }
        for offset in 0 ..< hashes where bytes[index + quotes + offset] != 0x23 { return false }
        return true
    }

    private static func scanCharLiteral(_ state: inout ScanState, flags: TokenFlags, start: Int) {
        let bytes = state.bytes
        state.index += 1
        var hasEsc = false
        var closed = false
        while state.index < bytes.count {
            if bytes[state.index] == 0x5C, state.index + 1 < bytes.count {
                hasEsc = true
                state.index += 2
            } else if bytes[state.index] == 0x27 {
                state.index += 1
                closed = true
                break
            } else if bytes[state.index] == 0x0A {
                break
            } else {
                state.index += 1
            }
        }
        if !closed {
            state.diagnostics.append(LexDiagnostic(message: "unterminated character literal", offset: start))
        }
        var outFlags = flags
        if hasEsc { outFlags.insert(.hasEscape) }
        state.emit(.charLit, flags: outFlags, start: start, end: state.index)
    }

    private static func scanKeyPath(_ state: inout ScanState, flags: TokenFlags, start: Int) -> Bool {
        let bytes = state.bytes
        guard start + 1 < bytes.count, bytes[start + 1] == 0x2E || isUpperASCII(bytes[start + 1]) else {
            return false
        }
        state.index += 1
        while state.index < bytes.count, isIdentContinue(bytes[state.index]) || bytes[state.index] == 0x2E {
            state.index += 1
        }
        state.emit(.keyPath, flags: flags, start: start, end: state.index)
        return true
    }

    private static func scanAtTag(_ state: inout ScanState, flags: TokenFlags, start: Int) -> Bool {
        let bytes = state.bytes
        guard start + 1 < bytes.count, isIdentStart(bytes[start + 1]) else { return false }
        state.index += 1
        while state.index < bytes.count, isIdentContinue(bytes[state.index]) { state.index += 1 }
        state.emit(.atTag, flags: flags, start: start, end: state.index)
        return true
    }

    private static func scanIdentifier(_ state: inout ScanState, flags: TokenFlags, start: Int) {
        let bytes = state.bytes
        state.index += 1
        while state.index < bytes.count, isIdentContinue(bytes[state.index]) { state.index += 1 }
        let kind = classifyKeywordSWAR(bytes, start: start, length: state.index - start)
        state.emit(kind, flags: flags, start: start, end: state.index)
    }

    private static func scanNumber(_ state: inout ScanState, flags: TokenFlags, start: Int) {
        let bytes = state.bytes
        let count = bytes.count
        var isFloat = false
        if bytes[start] == 0x30, start + 1 < count, bytes[start + 1] == 0x78 || bytes[start + 1] == 0x58 {
            state.index += 2
            while state.index < count, isHexDigit(bytes[state.index]) || bytes[state.index] == 0x5F {
                state.index += 1
            }
        } else if bytes[start] == 0x30, start + 1 < count, bytes[start + 1] == 0x62 || bytes[start + 1] == 0x42 {
            state.index += 2
            while state.index < count,
                bytes[state.index] == 0x30 || bytes[state.index] == 0x31 || bytes[state.index] == 0x5F
            {
                state.index += 1
            }
        } else {
            state.index += 1
            while state.index < count, isDigit(bytes[state.index]) || bytes[state.index] == 0x5F { state.index += 1 }
            if state.index + 1 < count, bytes[state.index] == 0x2E, isDigit(bytes[state.index + 1]) {
                isFloat = true
                state.index += 2
                while state.index < count, isDigit(bytes[state.index]) || bytes[state.index] == 0x5F {
                    state.index += 1
                }
            }
        }
        state.emit(isFloat ? .floatLit : .intLit, flags: flags, start: start, end: state.index)
    }
}
