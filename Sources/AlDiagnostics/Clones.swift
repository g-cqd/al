internal import CAlBootstrap
internal import Foundation

/// Pure-`al` `dolly`-style code clone detection (`exact-clone` Type-1 & `near-clone` Type-2).
public enum Clones {
    public static let ruleExactClone = "exact-clone"
    public static let ruleNearClone = "near-clone"

    public struct SourceFile: Sendable {
        public let path: String
        public let source: String

        public init(path: String, source: String) {
            self.path = path
            self.source = source
        }
    }

    private struct TokenPos {
        let fileIndex: Int
        let byteOffset: Int
    }

    private struct Corpus {
        let files: [SourceFile]
        let lineTables: [LineTable]
        var rawIDs: [UInt32] = []
        var normIDs: [UInt32] = []
        var posMap: [TokenPos] = []
    }

    /// Analyzes `files` for Type-1 exact clones and (unless `exactOnly`) Type-2 near/structural clones.
    public static func analyze(
        _ files: [SourceFile],
        minTokens: Int = 40,
        exactOnly: Bool = false
    ) -> [Finding] {
        guard !files.isEmpty, minTokens >= 4 else { return [] }
        let corpus = buildCorpus(files: files, exactOnly: exactOnly)
        var findings: [Finding] = []
        var exactSpans: [(Int, Int, Int)] = []
        for (pa, pb, len) in deduplicateOverlapping(runKernel(ids: corpus.rawIDs, minTokens: minTokens)) {
            exactSpans.append((pa, pb, len))
            findings.append(
                makeFinding(ruleID: ruleExactClone, label: "exact clone", match: (pa, pb, len), corpus: corpus)
            )
        }
        if !exactOnly {
            for (pa, pb, len) in deduplicateOverlapping(runKernel(ids: corpus.normIDs, minTokens: minTokens)) {
                let covered = exactSpans.contains { ea, eb, elen in
                    AlDiagnosticsContracts.isRedundantCloneOverlap(
                        overlapA: overlap(pa, pa + len, ea, ea + elen),
                        overlapB: overlap(pb, pb + len, eb, eb + elen),
                        length: len
                    )
                }
                if !covered {
                    findings.append(
                        makeFinding(
                            ruleID: ruleNearClone,
                            label: "near clone (structural)",
                            match: (pa, pb, len),
                            corpus: corpus
                        )
                    )
                }
            }
        }
        return findings
    }

    private static func buildCorpus(files: [SourceFile], exactOnly: Bool) -> Corpus {
        var corpus = Corpus(files: files, lineTables: files.map { LineTable(source: $0.source) })
        let sentinelBase: UInt32 = 0x7FFF_0000
        for (fileIdx, file) in files.enumerated() {
            appendFile(
                file,
                index: fileIdx,
                sentinel: sentinelBase &+ UInt32(fileIdx + 1),
                exactOnly: exactOnly,
                into: &corpus
            )
        }
        return corpus
    }

    private static func appendFile(
        _ file: SourceFile,
        index fileIdx: Int,
        sentinel: UInt32,
        exactOnly: Bool,
        into corpus: inout Corpus
    ) {
        var srcBytes = Array(file.source.utf8)
        guard !srcBytes.isEmpty else { return }
        let tokCap = max(64, min(65_536, srcBytes.count + 16))
        var tokens = [UInt64](repeating: 0, count: tokCap)
        var scratch = [UInt8](repeating: 0, count: 64)
        var count = srcBytes.withUnsafeMutableBufferPointer { sb in
            tokens.withUnsafeMutableBufferPointer { tb in
                scratch.withUnsafeMutableBufferPointer { sc in
                    Int(
                        al_lex_tokenize(
                            al_span_u8(ptr: sb.baseAddress, count: sb.count),
                            al_span_u64(ptr: tb.baseAddress, count: tb.count),
                            al_span_u8(ptr: sc.baseAddress, count: sc.count)
                        )
                    )
                }
            }
        }
        while count > 0, ((tokens[count - 1] >> 56) & 0xFF) == 0 { count -= 1 }
        guard count > 0, corpus.rawIDs.count + count + 1 <= 65_536 else { return }

        var fRaw = [UInt32](repeating: 0, count: count)
        var fNorm = [UInt32](repeating: 0, count: count)
        srcBytes.withUnsafeMutableBufferPointer { sb in
            tokens.withUnsafeMutableBufferPointer { tb in
                let srcS = al_span_u8(ptr: sb.baseAddress, count: sb.count)
                let tokS = al_span_u64(ptr: tb.baseAddress, count: tb.count)
                fRaw.withUnsafeMutableBufferPointer { rb in
                    _ = al_clone_normalize_tokens(
                        srcS,
                        tokS,
                        count,
                        0,
                        al_span_u32(ptr: rb.baseAddress, count: rb.count)
                    )
                }
                if !exactOnly {
                    fNorm.withUnsafeMutableBufferPointer { nb in
                        _ = al_clone_normalize_tokens(
                            srcS,
                            tokS,
                            count,
                            1,
                            al_span_u32(ptr: nb.baseAddress, count: nb.count)
                        )
                    }
                }
            }
        }
        corpus.rawIDs.append(contentsOf: fRaw)
        if !exactOnly { corpus.normIDs.append(contentsOf: fNorm) }
        for i in 0 ..< count {
            corpus.posMap.append(TokenPos(fileIndex: fileIdx, byteOffset: Int(tokens[i] & 0xFFFF_FFFF)))
        }
        corpus.rawIDs.append(sentinel)
        if !exactOnly { corpus.normIDs.append(sentinel) }
        corpus.posMap.append(TokenPos(fileIndex: fileIdx, byteOffset: srcBytes.count))
    }

    private static func overlap(_ a0: Int, _ a1: Int, _ b0: Int, _ b1: Int) -> Int {
        AlDiagnosticsContracts.intervalOverlap(a0: a0, a1: a1, b0: b0, b1: b1)
    }

    private static func deduplicateOverlapping(_ pairs: [(Int, Int, Int)]) -> [(Int, Int, Int)] {
        let sorted = pairs.sorted { lhs, rhs in
            if lhs.2 != rhs.2 { return lhs.2 > rhs.2 }
            if lhs.0 != rhs.0 { return lhs.0 < rhs.0 }
            return lhs.1 < rhs.1
        }
        var kept: [(Int, Int, Int)] = []
        for (pa, pb, len) in sorted {
            let redundant = kept.contains { ka, kb, klen in
                AlDiagnosticsContracts.isRedundantCloneOverlap(
                    overlapA: overlap(pa, pa + len, ka, ka + klen),
                    overlapB: overlap(pb, pb + len, kb, kb + klen),
                    length: len
                )
            }
            if !redundant { kept.append((pa, pb, len)) }
        }
        return kept.sorted { $0.0 != $1.0 ? $0.0 < $1.0 : $0.1 < $1.1 }
    }

    private static func runKernel(ids: [UInt32], minTokens: Int) -> [(Int, Int, Int)] {
        let n = ids.count
        guard n >= minTokens * 2, n <= 65_536 else { return [] }
        var idBuf = ids
        var sa = [UInt32](repeating: 0, count: n)
        var rank = [UInt32](repeating: 0, count: n)
        var tmp = [UInt32](repeating: 0, count: n)
        var lcp = [UInt32](repeating: 0, count: n)
        var out = [UInt32](repeating: 0, count: min(6_000, n * 3))
        let count = idBuf.withUnsafeMutableBufferPointer { ib in
            sa.withUnsafeMutableBufferPointer { sab in
                rank.withUnsafeMutableBufferPointer { rb in
                    tmp.withUnsafeMutableBufferPointer { tb in
                        lcp.withUnsafeMutableBufferPointer { lb in
                            out.withUnsafeMutableBufferPointer { ob in
                                Int(
                                    al_clone_find_pairs(
                                        al_span_u32(ptr: ib.baseAddress, count: ib.count),
                                        n,
                                        minTokens,
                                        al_span_u32(ptr: sab.baseAddress, count: sab.count),
                                        al_span_u32(ptr: rb.baseAddress, count: rb.count),
                                        al_span_u32(ptr: tb.baseAddress, count: tb.count),
                                        al_span_u32(ptr: lb.baseAddress, count: lb.count),
                                        al_span_u32(ptr: ob.baseAddress, count: ob.count)
                                    )
                                )
                            }
                        }
                    }
                }
            }
        }
        return (0 ..< count).map { (Int(out[$0 * 3]), Int(out[$0 * 3 + 1]), Int(out[$0 * 3 + 2])) }
    }

    private static func makeFinding(
        ruleID: String,
        label: String,
        match: (Int, Int, Int),
        corpus: Corpus
    ) -> Finding {
        let (pa, pb, len) = match
        let aStart = corpus.posMap[pa]
        let aEnd = corpus.posMap[min(pa + len - 1, corpus.posMap.count - 1)]
        let bStart = corpus.posMap[pb]
        let bEnd = corpus.posMap[min(pb + len - 1, corpus.posMap.count - 1)]
        let (aLine, aCol) = corpus.lineTables[aStart.fileIndex].lineCol(byteOffset: aStart.byteOffset)
        let (aEndLine, _) = corpus.lineTables[aEnd.fileIndex].lineCol(byteOffset: aEnd.byteOffset)
        let (bLine, bCol) = corpus.lineTables[bStart.fileIndex].lineCol(byteOffset: bStart.byteOffset)
        let (bEndLine, _) = corpus.lineTables[bEnd.fileIndex].lineCol(byteOffset: bEnd.byteOffset)
        let fileA = corpus.files[aStart.fileIndex].path
        let fileB = corpus.files[bStart.fileIndex].path
        let spanLines = max(1, aEndLine - aLine + 1)
        let other = fileA == fileB ? "lines \(bLine)–\(bEndLine)" : "\(fileB):\(bLine)–\(bEndLine)"
        let msg = "\(label) of \(len) tokens (~\(spanLines) lines) duplicated at \(other) (col \(bCol))"
        return Finding(
            ruleID: ruleID,
            severity: .warning,
            message: msg,
            file: fileA,
            line: aLine,
            column: aCol,
            symbol: "\(fileA):\(aLine)-\(aEndLine)"
        )
    }

    private struct LineTable {
        let lineStarts: [Int]

        init(source: String) {
            var starts = [0]
            for (idx, b) in source.utf8.enumerated() where b == 10 {
                starts.append(idx + 1)
            }
            self.lineStarts = starts
        }

        func lineCol(byteOffset: Int) -> (Int, Int) {
            var lo = 0
            var hi = lineStarts.count - 1
            while lo < hi {
                let mid = (lo + hi + 1) / 2
                if lineStarts[mid] <= byteOffset { lo = mid } else { hi = mid - 1 }
            }
            return (lo + 1, max(1, byteOffset - lineStarts[lo] + 1))
        }
    }
}
