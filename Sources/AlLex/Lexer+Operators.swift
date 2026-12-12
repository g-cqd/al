extension Lexer {
    static func scanDelimiter(_ state: inout ScanState, byte: UInt8, flags: TokenFlags, start: Int) -> Bool {
        let bytes = state.bytes
        let count = bytes.count

        switch byte {
            case 0x7B:
                state.braceStack.append(state.tokens.count)
                state.index += 1
                state.emit(.lBrace, flags: flags, start: start, end: state.index)
                return true
            case 0x7D:
                if let openIdx = state.braceStack.popLast() { state.braceJump[openIdx] = state.tokens.count }
                state.index += 1
                state.emit(.rBrace, flags: flags, start: start, end: state.index)
                return true
            case 0x28:
                state.index += 1
                state.emit(.lParen, flags: flags, start: start, end: state.index)
                return true
            case 0x29:
                state.index += 1
                state.emit(.rParen, flags: flags, start: start, end: state.index)
                return true
            case 0x5B:
                state.index += 1
                state.emit(.lBracket, flags: flags, start: start, end: state.index)
                return true
            case 0x5D:
                state.index += 1
                state.emit(.rBracket, flags: flags, start: start, end: state.index)
                return true
            case 0x2C:
                state.index += 1
                state.emit(.comma, flags: flags, start: start, end: state.index)
                return true
            case 0x3B:
                state.index += 1
                state.emit(.semicolon, flags: flags, start: start, end: state.index)
                return true
            case 0x3A:
                state.index += 1
                state.emit(.colon, flags: flags, start: start, end: state.index)
                return true
            case 0x2E:
                scanDot(&state, flags: flags, start: start)
                return true
            case 0x3E:
                if start + 1 < count, bytes[start + 1] == 0x3D {
                    state.index += 2
                    state.emit(.gtEq, flags: flags, start: start, end: state.index)
                } else {
                    state.index += 1
                    state.emit(.gt, flags: flags, start: start, end: state.index)
                }
                return true
            default:
                return false
        }
    }

    private static func scanDot(_ state: inout ScanState, flags: TokenFlags, start: Int) {
        let bytes = state.bytes
        let count = bytes.count
        if start + 1 < count, bytes[start + 1] == 0x2E {
            if start + 2 < count, bytes[start + 2] == 0x3D {
                state.index += 3
                state.emit(.dotDotEq, flags: flags, start: start, end: state.index)
            } else {
                state.index += 2
                state.emit(.dotDot, flags: flags, start: start, end: state.index)
            }
        } else {
            state.index += 1
            state.emit(.dot, flags: flags, start: start, end: state.index)
        }
    }

    static func scanOperator(_ bytes: [UInt8], from index: inout Int) -> TokenKind {
        let count = bytes.count
        let b0 = bytes[index]
        let b1: UInt8 = index + 1 < count ? bytes[index + 1] : 0
        let b2: UInt8 = index + 2 < count ? bytes[index + 2] : 0
        let b3: UInt8 = index + 3 < count ? bytes[index + 3] : 0

        if b0 == 0x3C && b1 == 0x3D && b2 == 0x3D && b3 == 0x3E {
            index += 4
            return .equiv
        }
        if b0 == 0x3D && b1 == 0x3D && b2 == 0x3E {
            index += 3
            return .imply
        }
        if b0 == 0x3C && (b1 == 0x40 || b1 == 0x2B) && b2 == 0x3E {
            index += 3
            return .customOp
        }

        if let twoChar = twoCharOperator(b0, b1) {
            index += 2
            return twoChar
        }

        index += 1
        return oneCharOperator(b0)
    }

    private static func twoCharOperator(_ b0: UInt8, _ b1: UInt8) -> TokenKind? {
        switch (b0, b1) {
            case (0x3D, 0x3D): return .eqEq
            case (0x21, 0x3D): return .bangEq
            case (0x3C, 0x3D): return .ltEq
            case (0x2D, 0x3E): return .arrow
            case (0x3D, 0x3E): return .fatArrow
            case (0x26, 0x26): return .ampAmp
            case (0x7C, 0x7C): return .pipePipe
            case (0x3F, 0x3F): return .questionQ
            case (0x2B, 0x25): return .plusWrap
            case (0x2D, 0x25): return .minusWrap
            case (0x2A, 0x25): return .starWrap
            case (0x2B, 0x7C): return .plusSat
            case (0x2D, 0x7C): return .minusSat
            case (0x2A, 0x7C): return .starSat
            case (0x2B, 0x2A): return .plusWide
            case (0x5E, 0x2A): return .caretStar
            case (0x2B, 0x3D): return .plusEq
            case (0x2D, 0x3D): return .minusEq
            case (0x2A, 0x3D): return .starEq
            case (0x7C, 0x3D): return .pipeEq
            case (0x26, 0x3D): return .ampEq
            case (0x5E, 0x3D): return .caretEq
            default: return nil
        }
    }

    private static func oneCharOperator(_ byte: UInt8) -> TokenKind {
        switch byte {
            case 0x3C: return .lt
            case 0x3D: return .eq
            case 0x2B: return .plus
            case 0x2D: return .minus
            case 0x2A: return .star
            case 0x2F: return .slash
            case 0x25: return .percent
            case 0x26: return .amp
            case 0x7C: return .pipe
            case 0x5E: return .caret
            case 0x7E: return .tilde
            case 0x21: return .bang
            case 0x3F: return .question
            default: return .customOp
        }
    }

    @inline(__always) static func isIdentStart(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A) || (byte >= 0x61 && byte <= 0x7A) || byte == 0x5F
    }
    @inline(__always) static func isIdentContinue(_ byte: UInt8) -> Bool { isIdentStart(byte) || isDigit(byte) }
    @inline(__always) static func isDigit(_ byte: UInt8) -> Bool { byte >= 0x30 && byte <= 0x39 }
    @inline(__always) static func isHexDigit(_ byte: UInt8) -> Bool {
        isDigit(byte) || (byte >= 0x41 && byte <= 0x46) || (byte >= 0x61 && byte <= 0x66)
    }
    @inline(__always) static func isUpperASCII(_ byte: UInt8) -> Bool { byte >= 0x41 && byte <= 0x5A }
    @inline(__always) static func isOperatorByte(_ byte: UInt8) -> Bool {
        switch byte {
            case 0x2B, 0x2D, 0x2A, 0x2F, 0x25, 0x26, 0x7C, 0x5E, 0x7E, 0x3C, 0x3D, 0x21, 0x3F:
                return true
            default:
                return false
        }
    }
}
