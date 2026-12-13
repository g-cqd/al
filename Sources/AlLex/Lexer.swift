internal import CAlBootstrap

/// Context-free Stage-1 lexer for `al`, backed directly by the self-hosted pure-`al`
/// implementation in `bootstrap/lexer/{token,scanners,lexer}.al` (compiled via `CEmitter.emitBundle`).
public enum Lexer {
    public static func lex(_ source: String) -> LexResult {
        lex(Array(source.utf8))
    }

    public static func lex(_ bytes: [UInt8]) -> LexResult {
        var mutableBytes = bytes
        let cap = max(16, bytes.count + 16)
        var packed = [UInt64](repeating: 0, count: cap)
        var scratch = [UInt8](repeating: 0, count: 8)

        let count: Int = mutableBytes.withUnsafeMutableBufferPointer { srcBuf in
            packed.withUnsafeMutableBufferPointer { outBuf in
                scratch.withUnsafeMutableBufferPointer { scrBuf in
                    let srcSpan = al_span_u8(ptr: srcBuf.baseAddress, count: srcBuf.count)
                    let outSpan = al_span_u64(ptr: outBuf.baseAddress, count: outBuf.count)
                    let scrSpan = al_span_u8(ptr: scrBuf.baseAddress, count: scrBuf.count)
                    return Int(al_lex_tokenize(srcSpan, outSpan, scrSpan))
                }
            }
        }

        var tokens: [Token] = []
        tokens.reserveCapacity(count)
        var braceStack: [Int] = []
        var braceJump: [Int: Int] = [:]
        var diagnostics: [LexDiagnostic] = []

        for idx in 0 ..< count {
            let word = packed[idx]
            let kindRaw = UInt8((word >> 56) & 0xFF)
            let flagsRaw = UInt8((word >> 52) & 0x0F)
            let length = UInt32((word >> 32) & 0xF_FFFF)
            let offset = UInt32(word & 0xFFFF_FFFF)
            let kind = TokenKind(rawValue: kindRaw) ?? .invalid
            tokens.append(
                Token(kind: kind, flags: TokenFlags(rawValue: flagsRaw), offset: offset, length: length)
            )
            if kind == .lBrace {
                braceStack.append(idx)
            } else if kind == .rBrace, let openIdx = braceStack.popLast() {
                braceJump[openIdx] = idx
                braceJump[idx] = openIdx
            } else if kind == .invalid {
                diagnostics.append(LexDiagnostic(message: "invalid token at offset \(offset)", offset: Int(offset)))
            }
        }

        return LexResult(
            source: bytes,
            tokens: tokens,
            braceJump: braceJump,
            diagnostics: diagnostics
        )
    }
}
