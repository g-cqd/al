internal import CAlBootstrap

/// Context-free Stage-1 lexer for `al`, backed directly by the self-hosted pure-`al`
/// implementation in `bootstrap/lexer/{token,scanners,lexer}.al` (compiled via `CEmitter.emitBundle`).
public enum Lexer {
    public static func lex(_ source: String) -> LexResult {
        lex(Array(source.utf8))
    }

    public static func lex(_ bytes: [UInt8]) -> LexResult {
        // Adaptive output capacity: average token length is ~5 bytes, so `bytes.count / 2 + 64` avoids
        // allocating 8 bytes per input byte on large files while retrying with full capacity if dense.
        let initialCap = AlLexContracts.adaptiveInitialTokenCapacity(byteCount: bytes.count)
        var packed = [UInt64](repeating: 0, count: initialCap)
        var scratch = [UInt8](repeating: 0, count: 8)

        func runKernel(out: inout [UInt64]) -> Int {
            bytes.withUnsafeBufferPointer { srcBuf in
                out.withUnsafeMutableBufferPointer { outBuf in
                    scratch.withUnsafeMutableBufferPointer { scrBuf in
                        let srcSpan = al_span_u8(
                            ptr: UnsafeMutablePointer(mutating: srcBuf.baseAddress),
                            count: srcBuf.count
                        )
                        let outSpan = al_span_u64(ptr: outBuf.baseAddress, count: outBuf.count)
                        let scrSpan = al_span_u8(ptr: scrBuf.baseAddress, count: scrBuf.count)
                        return Int(al_lex_tokenize(srcSpan, outSpan, scrSpan))
                    }
                }
            }
        }

        var count = runKernel(out: &packed)
        if AlLexContracts.needsFullTokenCapacityRetry(count: count, initialCap: initialCap, byteCount: bytes.count) {
            packed = [UInt64](repeating: 0, count: AlLexContracts.tokenBufferCapacity(byteCount: bytes.count))
            count = runKernel(out: &packed)
        }

        var tokens: [Token] = []
        tokens.reserveCapacity(count)
        var braceStack: [Int] = []
        var braceJump: [Int: Int] = [:]
        var diagnostics: [LexDiagnostic] = []

        for idx in 0 ..< count {
            let word = packed[idx]
            let kindRaw = AlLexContracts.unpackTokenKind(word)
            let flagsRaw = AlLexContracts.unpackTokenFlags(word)
            let length = AlLexContracts.unpackTokenLength(word)
            let offset = AlLexContracts.unpackTokenOffset(word)
            var kind = TokenKind(rawValue: kindRaw) ?? .invalid
            // Detect 20-bit token length overflow (silently truncated by packed token encoding > 1,048,575 B):
            // if a string/byte-string literal's packed end byte does not land on a closing quote/`#`, it wrapped or clamped.
            if kind == .stringLit || kind == .byteStringLit {
                let nextOff: Int =
                    idx + 1 < count ? Int(AlLexContracts.unpackTokenOffset(packed[idx + 1])) : bytes.count
                let spanAvail = max(0, nextOff - Int(offset))
                let endIdx = Int(offset) + Int(length)
                let closesCleanly =
                    endIdx > Int(offset) && endIdx <= bytes.count
                    && (bytes[endIdx - 1] == 0x22 || bytes[endIdx - 1] == 0x23)
                if AlLexContracts.literalExceeds20BitLength(spanAvailable: spanAvail, closesCleanly: closesCleanly) {
                    kind = .invalid
                    diagnostics.append(
                        LexDiagnostic(
                            message: "string literal exceeds maximum 20-bit token length (1048575 bytes)",
                            offset: Int(offset)
                        )
                    )
                }
            }
            tokens.append(
                Token(kind: kind, flags: TokenFlags(rawValue: flagsRaw), offset: offset, length: length)
            )
            if kind == .lBrace {
                braceStack.append(idx)
            } else if kind == .rBrace, let openIdx = braceStack.popLast() {
                braceJump[openIdx] = idx
                braceJump[idx] = openIdx
            } else if kind == .invalid,
                diagnostics.last?.offset != Int(offset)
            {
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
