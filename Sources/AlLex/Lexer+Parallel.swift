internal import CAlBootstrap
internal import Dispatch
internal import Foundation

extension Lexer {
    /// Minimum buffer size (64 KiB) to engage sound line-aligned parallel chunk lexing.
    static let parallelChunkThreshold = 65_536

    /// Sound O(N) 64-byte unrolled SIMD16 check for any byte sequence that can allow an `al` token or comment
    /// to span across a `\n` (`0x0A`) boundary: `/*`, `"""`, `\(`, `\#`, or `\\\n`.
    /// When this returns `false`, every `\n` byte is mathematically guaranteed to be an independent token boundary.
    package static func hasCrossLineConstruct(_ bytes: [UInt8]) -> Bool {
        bytes.withUnsafeBytes { raw in
            guard let rawBase = raw.baseAddress else { return false }
            let base = rawBase.assumingMemoryBound(to: UInt8.self)
            let n = raw.count
            let vSlash = SIMD16<UInt8>(repeating: 0x2F)
            let vQuote = SIMD16<UInt8>(repeating: 0x22)
            let vBack = SIMD16<UInt8>(repeating: 0x5C)
            var i = 0
            while i + 64 <= n {
                let c0 = rawBase.loadUnaligned(fromByteOffset: i, as: SIMD16<UInt8>.self)
                let c1 = rawBase.loadUnaligned(fromByteOffset: i + 16, as: SIMD16<UInt8>.self)
                let c2 = rawBase.loadUnaligned(fromByteOffset: i + 32, as: SIMD16<UInt8>.self)
                let c3 = rawBase.loadUnaligned(fromByteOffset: i + 48, as: SIMD16<UInt8>.self)
                let m0 = (c0 .== vSlash) .| (c0 .== vQuote) .| (c0 .== vBack)
                let m1 = (c1 .== vSlash) .| (c1 .== vQuote) .| (c1 .== vBack)
                let m2 = (c2 .== vSlash) .| (c2 .== vQuote) .| (c2 .== vBack)
                let m3 = (c3 .== vSlash) .| (c3 .== vQuote) .| (c3 .== vBack)
                if any(m0 .| m1 .| m2 .| m3) {
                    for k in i ..< (i + 64) where triggersCrossLine(base: base, at: k, count: n) {
                        return true
                    }
                }
                i += 64
            }
            while i < n {
                if triggersCrossLine(base: base, at: i, count: n) { return true }
                i += 1
            }
            return false
        }
    }

    @inline(__always)
    private static func triggersCrossLine(base: UnsafePointer<UInt8>, at i: Int, count n: Int) -> Bool {
        let b = base[i]
        if b == 0x2F { return i + 1 < n && base[i + 1] == 0x2A }
        if b == 0x22 { return i + 2 < n && base[i + 1] == 0x22 && base[i + 2] == 0x22 }
        if b == 0x5C {
            guard i + 1 < n else { return false }
            let next = base[i + 1]
            return next == 0x28 || next == 0x23 || next == 0x0A
        }
        return false
    }

    private struct ChunkBuffer: @unchecked Sendable {
        let start: Int
        let count: Int
        var ptr: UnsafeMutablePointer<UInt64>?
        var tokCount: Int = 0
        var writeStart: Int = 0
        var diagnostics: [LexDiagnostic] = []
    }

    private struct UnsafeSendablePointer<T>: @unchecked Sendable {
        let ptr: UnsafeMutablePointer<T>
        init(_ ptr: UnsafeMutablePointer<T>) { self.ptr = ptr }
    }

    private struct UnsafeSendableConstPointer<T>: @unchecked Sendable {
        let ptr: UnsafePointer<T>
        init(_ ptr: UnsafePointer<T>) { self.ptr = ptr }
    }

    /// Splits `bytes` strictly on `\n` boundaries across worker cores, runs `al_lex_tokenize` AND
    /// disjoint-slice offset adjustment + validation in parallel directly into final `[Token]` storage.
    static func lexParallelLineAligned(_ bytes: [UInt8], buildBraceMap: Bool) -> LexResult? {
        let workers = max(2, min(8, ProcessInfo.processInfo.activeProcessorCount))
        let ranges = computeLineAlignedChunks(bytes: bytes, maxChunks: workers)
        guard ranges.count >= 2 else { return nil }

        let chunkCount = ranges.count
        let slots = UnsafeMutablePointer<ChunkBuffer>.allocate(capacity: chunkCount)
        for idx in 0 ..< chunkCount {
            slots.advanced(by: idx).initialize(to: ChunkBuffer(start: ranges[idx].start, count: ranges[idx].count))
        }
        defer {
            for idx in 0 ..< chunkCount { slots[idx].ptr?.deallocate() }
            slots.deinitialize(count: chunkCount)
            slots.deallocate()
        }

        let sendableSlots = UnsafeSendablePointer(slots)
        bytes.withUnsafeBufferPointer { srcBuf in
            guard let srcBase = srcBuf.baseAddress else { return }
            let sendableSrc = UnsafeSendableConstPointer(srcBase)
            DispatchQueue.concurrentPerform(iterations: chunkCount) { idx in
                lexSingleChunk(idx: idx, slots: sendableSlots.ptr, srcBase: sendableSrc.ptr)
            }
        }

        var totalNonEOF = 0
        for idx in 0 ..< chunkCount {
            slots[idx].writeStart = totalNonEOF
            let n = slots[idx].tokCount
            if n > 1 { totalNonEOF += n - 1 }
        }
        let totalCount = totalNonEOF + 1
        var diagnostics: [LexDiagnostic] = []
        var braceJump: [Int: Int] = [:]
        let tokens = mergeChunksParallel(
            MergePlan(
                slots: slots,
                chunkCount: chunkCount,
                totalCount: totalCount,
                bytes: bytes,
                buildBraceMap: buildBraceMap
            ),
            braceJump: &braceJump,
            diagnostics: &diagnostics
        )
        return LexResult(source: bytes, tokens: tokens, braceJump: braceJump, diagnostics: diagnostics)
    }

    private struct MergePlan {
        let slots: UnsafeMutablePointer<ChunkBuffer>
        let chunkCount: Int
        let totalCount: Int
        let bytes: [UInt8]
        let buildBraceMap: Bool
    }

    private static func lexSingleChunk(
        idx: Int,
        slots: UnsafeMutablePointer<ChunkBuffer>,
        srcBase: UnsafePointer<UInt8>
    ) {
        let start = slots[idx].start
        let len = slots[idx].count
        let initCap = AlLexContracts.adaptiveInitialTokenCapacity(byteCount: len)
        var outPtr = UnsafeMutablePointer<UInt64>.allocate(capacity: initCap)
        var tokCount = runKernelRaw(
            srcBase: srcBase.advanced(by: start),
            sliceCount: len,
            outPtr: outPtr,
            outCap: initCap
        )
        if AlLexContracts.needsFullTokenCapacityRetry(count: tokCount, initialCap: initCap, byteCount: len) {
            let fullCap = AlLexContracts.tokenBufferCapacity(byteCount: len)
            outPtr.deallocate()
            outPtr = UnsafeMutablePointer<UInt64>.allocate(capacity: fullCap)
            tokCount = runKernelRaw(
                srcBase: srcBase.advanced(by: start),
                sliceCount: len,
                outPtr: outPtr,
                outCap: fullCap
            )
        }
        slots[idx].ptr = outPtr
        slots[idx].tokCount = tokCount
    }

    private static func mergeChunksParallel(
        _ plan: MergePlan,
        braceJump: inout [Int: Int],
        diagnostics: inout [LexDiagnostic]
    ) -> [Token] {
        let checkLongStrings = plan.bytes.count > 0xF_FFFF
        let sendableSlots = UnsafeSendablePointer(plan.slots)
        let chunkCount = plan.chunkCount
        let tokens = [Token](unsafeUninitializedCapacity: plan.totalCount) { outBuf, initializedCount in
            guard let outBase = outBuf.baseAddress else {
                initializedCount = 0
                return
            }
            let sendableOut = UnsafeSendablePointer(outBase)
            plan.bytes.withUnsafeBufferPointer { srcBuf in
                guard let srcBase = srcBuf.baseAddress else { return }
                let sendableSrc = UnsafeSendableConstPointer(srcBase)
                let srcCount = srcBuf.count
                DispatchQueue.concurrentPerform(iterations: chunkCount) { idx in
                    emitChunkDisjoint(
                        DisjointEmitArgs(
                            idx: idx,
                            chunkCount: chunkCount,
                            slots: sendableSlots.ptr,
                            srcBase: sendableSrc.ptr,
                            srcCount: srcCount,
                            checkLongStrings: checkLongStrings,
                            outBase: sendableOut.ptr
                        )
                    )
                }
            }
            let lastIdx = chunkCount - 1
            let lastCount = plan.slots[lastIdx].tokCount
            let lastNonEOF = max(0, lastCount - 1)
            let lastEOF: UInt64 =
                if lastCount > 0, let ptr = plan.slots[lastIdx].ptr {
                    ptr[lastCount - 1]
                } else {
                    0
                }
            let eofFlags = (AlLexContracts.unpackTokenFlags(lastEOF) & 1) | (lastNonEOF == 0 ? 1 : 0)
            let eofWord = AlLexContracts.packTokenWord(
                kind: 0,
                flags: eofFlags,
                length: 0,
                offset: UInt32(plan.bytes.count)
            )
            outBase.advanced(by: plan.totalCount - 1).initialize(to: Token(raw: eofWord))
            initializedCount = plan.totalCount
        }
        for idx in 0 ..< chunkCount where !plan.slots[idx].diagnostics.isEmpty {
            diagnostics.append(contentsOf: plan.slots[idx].diagnostics)
        }
        if plan.buildBraceMap {
            braceJump = computeBraceJump(tokens: tokens)
        }
        return tokens
    }

    private struct DisjointEmitArgs {
        let idx: Int
        let chunkCount: Int
        let slots: UnsafeMutablePointer<ChunkBuffer>
        let srcBase: UnsafePointer<UInt8>
        let srcCount: Int
        let checkLongStrings: Bool
        let outBase: UnsafeMutablePointer<Token>
    }

    private static func emitChunkDisjoint(_ args: DisjointEmitArgs) {
        let idx = args.idx
        let slots = args.slots
        guard let cPtr = slots[idx].ptr else { return }
        let nonEOF = max(0, slots[idx].tokCount - 1)
        guard nonEOF > 0 else { return }
        let baseOffset = UInt64(slots[idx].start)
        let dst = args.outBase.advanced(by: slots[idx].writeStart)
        let srcBuf = UnsafeBufferPointer(start: args.srcBase, count: args.srcCount)
        var localDiags: [LexDiagnostic] = []
        let setFirstNl = idx > 0
        for j in 0 ..< nonEOF {
            var word = cPtr[j] &+ baseOffset
            if j == 0 && setFirstNl { word |= (UInt64(1) << 52) }
            let kindRaw = UInt8(truncatingIfNeeded: word >> 56)
            if kindRaw < 86 && (!args.checkLongStrings || (kindRaw != 29 && kindRaw != 30)) {
                dst.advanced(by: j).initialize(to: Token(raw: word))
                continue
            }
            let nextOff: Int
            if j + 1 < nonEOF {
                nextOff = Int(UInt32(truncatingIfNeeded: cPtr[j + 1] &+ baseOffset))
            } else if args.checkLongStrings && (kindRaw == 29 || kindRaw == 30) {
                nextOff = nextTokenOffsetAfter(
                    slots: slots,
                    fromChunk: idx + 1,
                    chunkCount: args.chunkCount,
                    srcCount: args.srcCount
                )
            } else {
                nextOff = args.srcCount
            }
            let finalWord = validateWord(
                word: word,
                kindRaw: kindRaw,
                nextOff: nextOff,
                srcBuf: srcBuf,
                checkLongStrings: args.checkLongStrings,
                diagnostics: &localDiags
            )
            dst.advanced(by: j).initialize(to: Token(raw: finalWord))
        }
        if !localDiags.isEmpty { slots[idx].diagnostics = localDiags }
    }

    @inline(__always)
    private static func validateWord(
        word: UInt64,
        kindRaw: UInt8,
        nextOff: Int,
        srcBuf: UnsafeBufferPointer<UInt8>,
        checkLongStrings: Bool,
        diagnostics: inout [LexDiagnostic]
    ) -> UInt64 {
        let srcCount = srcBuf.count
        let offset = AlLexContracts.unpackTokenOffset(word)
        let length = AlLexContracts.unpackTokenLength(word)
        var effectiveKind = kindRaw <= 86 ? kindRaw : 86
        if checkLongStrings && (effectiveKind == 29 || effectiveKind == 30) {
            let spanAvail = max(0, nextOff - Int(offset))
            let endIdx = Int(offset) + Int(length)
            let closesCleanly =
                endIdx > Int(offset) && endIdx <= srcCount
                && (srcBuf[endIdx - 1] == 0x22 || srcBuf[endIdx - 1] == 0x23)
            if AlLexContracts.literalExceeds20BitLength(spanAvailable: spanAvail, closesCleanly: closesCleanly) {
                effectiveKind = 86
                diagnostics.append(
                    LexDiagnostic(
                        message: "string literal exceeds maximum 20-bit token length (1048575 bytes)",
                        offset: Int(offset)
                    )
                )
            }
        }
        if effectiveKind == 86, diagnostics.last?.offset != Int(offset) {
            diagnostics.append(LexDiagnostic(message: "invalid token at offset \(offset)", offset: Int(offset)))
        }
        if effectiveKind == kindRaw { return word }
        return AlLexContracts.packTokenWord(
            kind: effectiveKind,
            flags: AlLexContracts.unpackTokenFlags(word),
            length: length,
            offset: offset
        )
    }

    @inline(__always)
    private static func nextTokenOffsetAfter(
        slots: UnsafeMutablePointer<ChunkBuffer>,
        fromChunk startChunk: Int,
        chunkCount: Int,
        srcCount: Int
    ) -> Int {
        var c = startChunk
        while c < chunkCount {
            if let ptr = slots[c].ptr, slots[c].tokCount > 1 {
                return Int(UInt32(truncatingIfNeeded: ptr[0] &+ UInt64(slots[c].start)))
            }
            c += 1
        }
        return srcCount
    }

    private static func computeBraceJump(tokens: [Token]) -> [Int: Int] {
        var braceJump: [Int: Int] = [:]
        var braceStack: [Int] = []
        braceJump.reserveCapacity(tokens.count / 16)
        braceStack.reserveCapacity(32)
        for idx in 0 ..< tokens.count {
            let kindRaw = UInt8(truncatingIfNeeded: tokens[idx].raw >> 56)
            if kindRaw == TokenKind.lBrace.rawValue {
                braceStack.append(idx)
            } else if kindRaw == TokenKind.rBrace.rawValue, let openIdx = braceStack.popLast() {
                braceJump[openIdx] = idx
                braceJump[idx] = openIdx
            }
        }
        return braceJump
    }

    private static func computeLineAlignedChunks(bytes: [UInt8], maxChunks: Int) -> [(start: Int, count: Int)] {
        let n = bytes.count
        let target = n / maxChunks
        guard target > 0 else { return [(0, n)] }
        var chunks: [(start: Int, count: Int)] = []
        chunks.reserveCapacity(maxChunks)
        var start = 0
        bytes.withUnsafeBufferPointer { buf in
            guard let base = buf.baseAddress else { return }
            while chunks.count + 1 < maxChunks && start < n {
                var split = min(n, start + target)
                while split < n && base[split] != 0x0A { split += 1 }
                if split >= n { break }
                let end = split + 1
                chunks.append((start, end - start))
                start = end
            }
        }
        if start < n { chunks.append((start, n - start)) }
        return chunks
    }
}
