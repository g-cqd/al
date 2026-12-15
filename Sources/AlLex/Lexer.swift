internal import CAlBootstrap

/// Context-free Stage-1 lexer for `al`, backed directly by the self-hosted pure-`al`
/// implementation in `bootstrap/lexer/{token,scanners,lexer}.al` (compiled via `CEmitter.emitBundle`).
public enum Lexer {
    public static func lex(_ source: String) -> LexResult {
        lex(Array(source.utf8))
    }

    public static func lex(_ bytes: [UInt8], buildBraceMap: Bool = false) -> LexResult {
        let initialCap = AlLexContracts.adaptiveInitialTokenCapacity(byteCount: bytes.count)
        var ownedPtr = UnsafeMutablePointer<UInt64>.allocate(capacity: initialCap)
        var ownedCap = initialCap
        defer { ownedPtr.deallocate() }

        var count = runKernel(bytes: bytes, outPtr: ownedPtr, outCap: ownedCap)
        if AlLexContracts.needsFullTokenCapacityRetry(count: count, initialCap: initialCap, byteCount: bytes.count) {
            let fullCap = AlLexContracts.tokenBufferCapacity(byteCount: bytes.count)
            ownedPtr.deallocate()
            ownedPtr = UnsafeMutablePointer<UInt64>.allocate(capacity: fullCap)
            ownedCap = fullCap
            count = runKernel(bytes: bytes, outPtr: ownedPtr, outCap: ownedCap)
        }

        var diagnostics: [LexDiagnostic] = []
        var braceJump: [Int: Int] = [:]
        let tokens = decodePackedTokens(
            packedPtr: ownedPtr,
            count: count,
            bytes: bytes,
            buildBraceMap: buildBraceMap,
            braceJump: &braceJump,
            diagnostics: &diagnostics
        )
        return LexResult(source: bytes, tokens: tokens, braceJump: braceJump, diagnostics: diagnostics)
    }

    private static func runKernel(bytes: [UInt8], outPtr: UnsafeMutablePointer<UInt64>, outCap: Int) -> Int {
        var scratch = (UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0), UInt8(0))
        return bytes.withUnsafeBufferPointer { srcBuf in
            withUnsafeMutableBytes(of: &scratch) { scrRaw in
                let srcSpan = al_span_u8(
                    ptr: UnsafeMutablePointer(mutating: srcBuf.baseAddress),
                    count: srcBuf.count
                )
                let outSpan = al_span_u64(ptr: outPtr, count: outCap)
                let scrSpan = al_span_u8(
                    ptr: scrRaw.baseAddress?.assumingMemoryBound(to: UInt8.self),
                    count: 8
                )
                return Int(al_lex_tokenize(srcSpan, outSpan, scrSpan))
            }
        }
    }

    private static func decodePackedTokens(
        packedPtr: UnsafeMutablePointer<UInt64>,
        count: Int,
        bytes: [UInt8],
        buildBraceMap: Bool,
        braceJump: inout [Int: Int],
        diagnostics: inout [LexDiagnostic]
    ) -> [Token] {
        var braceStack: [Int] = []
        if buildBraceMap {
            braceJump.reserveCapacity(count / 16)
            braceStack.reserveCapacity(32)
        }
        return [Token](unsafeUninitializedCapacity: count) { outBuf, initializedCount in
            guard let base = outBuf.baseAddress else {
                initializedCount = 0
                return
            }
            bytes.withUnsafeBufferPointer { srcBuf in
                let srcCount = srcBuf.count
                for idx in 0 ..< count {
                    let word = packedPtr[idx]
                    let kindRaw = AlLexContracts.unpackTokenKind(word)
                    let flagsRaw = AlLexContracts.unpackTokenFlags(word)
                    let length = AlLexContracts.unpackTokenLength(word)
                    let offset = AlLexContracts.unpackTokenOffset(word)
                    var kind = TokenKind(rawValue: kindRaw) ?? .invalid
                    if kind == .stringLit || kind == .byteStringLit {
                        let nextOff =
                            idx + 1 < count ? Int(AlLexContracts.unpackTokenOffset(packedPtr[idx + 1])) : srcCount
                        let spanAvail = max(0, nextOff - Int(offset))
                        let endIdx = Int(offset) + Int(length)
                        let closesCleanly =
                            endIdx > Int(offset) && endIdx <= srcCount
                            && (srcBuf[endIdx - 1] == 0x22 || srcBuf[endIdx - 1] == 0x23)
                        if AlLexContracts.literalExceeds20BitLength(
                            spanAvailable: spanAvail,
                            closesCleanly: closesCleanly
                        ) {
                            kind = .invalid
                            diagnostics.append(
                                LexDiagnostic(
                                    message: "string literal exceeds maximum 20-bit token length (1048575 bytes)",
                                    offset: Int(offset)
                                )
                            )
                        }
                    }
                    base.advanced(by: idx)
                        .initialize(
                            to: Token(kind: kind, flags: TokenFlags(rawValue: flagsRaw), offset: offset, length: length)
                        )
                    if buildBraceMap {
                        if kind == .lBrace {
                            braceStack.append(idx)
                        } else if kind == .rBrace, let openIdx = braceStack.popLast() {
                            braceJump[openIdx] = idx
                            braceJump[idx] = openIdx
                        }
                    }
                    if kind == .invalid, diagnostics.last?.offset != Int(offset) {
                        diagnostics.append(
                            LexDiagnostic(message: "invalid token at offset \(offset)", offset: Int(offset))
                        )
                    }
                }
            }
            initializedCount = count
        }
    }
}
