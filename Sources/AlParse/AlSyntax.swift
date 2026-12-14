public import AlLex
internal import Contracts

/// Compact 8-byte UTF-8 byte range `[start, end)` into a source file's backing byte array.
@Invariant("start <= end")
public struct SourceSpan: Sendable, Equatable, Hashable, Codable {
    public let start: UInt32
    public let end: UInt32

    public static let empty = SourceSpan(start: 0, end: 0)

    @inlinable
    public init(start: UInt32, end: UInt32) {
        self.start = start
        self.end = AlParseContracts.normalizeSpanEnd(start: start, end: end)
    }

    @inlinable public var byteLength: UInt32 { AlParseContracts.spanByteLength(start: start, end: end) }

    @inlinable
    public func contains(_ offset: UInt32) -> Bool {
        AlParseContracts.spanContains(start: start, end: end, offset: offset)
    }
}

/// Compact 4-byte handle indexing directly into `AlSyntaxTable` and `SemanticSideTable` SoA columns.
public struct NodeID: Sendable, Equatable, Hashable, Codable {
    public let rawValue: UInt32

    public static let invalid = NodeID(rawValue: UInt32.max)

    @inlinable
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    @inlinable public var isValid: Bool { rawValue != UInt32.max }
    @inlinable public var index: Int { Int(rawValue) }
}

/// 1-byte flat syntax node tag (Zig `std.zig.Ast` / Sampson flat-arena style).
public enum AlSyntaxKind: UInt8, Sendable, Equatable, Hashable, Codable {
    case module = 0
    case functionDecl = 1
    case structDecl = 2
    case enumDecl = 3
    case actorDecl = 4
    case protocolDecl = 5
    case extendDecl = 6
    case suiteDecl = 7
    case testDecl = 8
    case block = 9
    case stmt = 10
    case expr = 11
}

/// 1-based line and column source position resolved in O(log L) from `AlSyntaxTable.lineStarts`.
@Invariant("line >= 1 && column >= 1")
public struct LineColumn: Sendable, Equatable, Hashable, Codable {
    public let line: Int
    public let column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }
}

/// Zero-copy, flat Structure-of-Arrays (SoA) lossless syntax table.
///
/// Replaces heavyweight Red/Green heap trees (`swift-syntax`) with dense parallel arrays:
/// - `sourceBytes`: single UTF-8 backing buffer (zero string copies per token/node)
/// - `token*`: 9 bytes/token (`UInt8` kind + `UInt32` start + `UInt32` length)
/// - `node*`: 21 bytes/node (`UInt8` kind + `UInt32` byte/token spans + `UInt32` parent)
/// - Lossless trivia (whitespace + comments) is computed in O(1) from token byte gaps.
public struct AlSyntaxTable: Sendable {
    public let sourceBytes: [UInt8]
    public let tokenKinds: [UInt8]
    public let tokenStarts: [UInt32]
    public let tokenLengths: [UInt32]
    public let lineStarts: [UInt32]

    public let nodeKinds: [UInt8]
    public let nodeStartBytes: [UInt32]
    public let nodeEndBytes: [UInt32]
    public let nodeStartTokens: [UInt32]
    public let nodeEndTokens: [UInt32]
    public let nodeParents: [UInt32]

    /// Qualified declaration name (e.g. `"MlKem.compress_1"`, `"add_exact"`) → `NodeID`.
    public let declNodeIDs: [String: NodeID]
    /// Every declaration node per qualified name, in source order (overloads share a name).
    public let declOccurrences: [String: [NodeID]]
    /// Named node IDs (`NodeID.rawValue` → qualified name).
    public let nodeNames: [UInt32: String]

    public var tokenCount: Int { tokenKinds.count }
    public var nodeCount: Int { nodeKinds.count }

    /// Exact estimated RAM footprint in bytes across all flat SoA buffers.
    public var estimatedMemoryBytes: Int {
        AlParseContracts.estimatedSyntaxMemoryBytes(
            sourceBytes: sourceBytes.count,
            tokenCount: tokenKinds.count,
            lineCount: lineStarts.count,
            nodeCount: nodeKinds.count
        )
    }

    /// A copy where each `alias` (e.g. an overload's mangled name) points at the given declaration node.
    public func addingDeclAliases(_ aliases: [String: NodeID]) -> AlSyntaxTable {
        var ids = declNodeIDs
        for (name, id) in aliases where id.isValid { ids[name] = id }
        return AlSyntaxTable(
            sourceBytes: sourceBytes,
            tokenKinds: tokenKinds,
            tokenStarts: tokenStarts,
            tokenLengths: tokenLengths,
            lineStarts: lineStarts,
            nodeKinds: nodeKinds,
            nodeStartBytes: nodeStartBytes,
            nodeEndBytes: nodeEndBytes,
            nodeStartTokens: nodeStartTokens,
            nodeEndTokens: nodeEndTokens,
            nodeParents: nodeParents,
            declNodeIDs: ids,
            declOccurrences: declOccurrences,
            nodeNames: nodeNames
        )
    }

    public func tokenKind(at index: Int) -> TokenKind {
        guard index >= 0 && index < tokenKinds.count else { return .eof }
        return TokenKind(rawValue: tokenKinds[index]) ?? .invalid
    }

    public func tokenSpan(at index: Int) -> SourceSpan {
        guard index >= 0 && index < tokenStarts.count else { return .empty }
        let s = tokenStarts[index]
        return SourceSpan(start: s, end: s &+ tokenLengths[index])
    }

    public func tokenText(at index: Int) -> String {
        sourceSlice(for: tokenSpan(at: index))
    }

    /// Zero-allocation lossless slice of original UTF-8 source text for `span`.
    public func sourceSlice(for span: SourceSpan) -> String {
        let s = AlParseContracts.clampSliceOffset(Int(span.start), byteCount: sourceBytes.count)
        let e = AlParseContracts.clampSliceOffset(Int(span.end), byteCount: sourceBytes.count)
        guard s < e else { return "" }
        return String(decoding: sourceBytes[s ..< e], as: UTF8.self)
    }

    /// Lossless leading trivia (whitespace & comments) before token `index`, derived in O(1) from token gaps.
    public func leadingTrivia(ofToken index: Int) -> String {
        guard index >= 0 && index < tokenStarts.count else { return "" }
        let startByte: UInt32 =
            index == 0 ? 0 : (tokenStarts[index - 1] &+ tokenLengths[index - 1])
        return sourceSlice(for: SourceSpan(start: startByte, end: tokenStarts[index]))
    }

    /// Lossless trailing trivia (whitespace & comments) after token `index` up to the next token or EOF.
    public func trailingTrivia(ofToken index: Int) -> String {
        guard index >= 0 && index < tokenStarts.count else { return "" }
        let tokEnd = tokenStarts[index] &+ tokenLengths[index]
        let nextStart: UInt32 =
            index + 1 < tokenStarts.count ? tokenStarts[index + 1] : UInt32(sourceBytes.count)
        return sourceSlice(for: SourceSpan(start: tokEnd, end: nextStart))
    }

    public func nodeKind(_ id: NodeID) -> AlSyntaxKind {
        guard id.isValid && id.index < nodeKinds.count else { return .expr }
        return AlSyntaxKind(rawValue: nodeKinds[id.index]) ?? .expr
    }

    public func nodeSpan(_ id: NodeID) -> SourceSpan {
        guard id.isValid && id.index < nodeStartBytes.count else { return .empty }
        return SourceSpan(start: nodeStartBytes[id.index], end: nodeEndBytes[id.index])
    }

    public func nodeParent(_ id: NodeID) -> NodeID {
        guard id.isValid && id.index < nodeParents.count else { return .invalid }
        return NodeID(rawValue: nodeParents[id.index])
    }

    public func nodeText(_ id: NodeID) -> String {
        sourceSlice(for: nodeSpan(id))
    }

    /// Resolves a UTF-8 byte offset to 1-based `(line, column)` in O(log L) via binary search.
    public func lineColumn(at byteOffset: UInt32) -> LineColumn {
        guard !lineStarts.isEmpty else { return LineColumn(line: 1, column: 1) }
        var lo = 0
        var hi = lineStarts.count - 1
        while lo < hi {
            let mid = AlParseContracts.upperMidpoint(lo: lo, hi: hi)
            if lineStarts[mid] <= byteOffset {
                lo = mid
            } else {
                hi = mid - 1
            }
        }
        let lineStart = lineStarts[lo]
        let col =
            byteOffset >= lineStart
            ? AlParseContracts.resolvedColumnNumber(lineStart: lineStart, byteOffset: byteOffset) : 1
        return LineColumn(line: AlParseContracts.resolvedLineNumber(lineIndex: lo), column: col)
    }

    /// 1-based inclusive line range covered by `span`.
    public func lineRange(for span: SourceSpan) -> ClosedRange<Int> {
        let startLine = lineColumn(at: span.start).line
        let endByte = AlParseContracts.inclusiveEndByte(start: span.start, end: span.end)
        let endLine = max(startLine, lineColumn(at: endByte).line)
        return startLine ... endLine
    }

    /// Returns the raw text of 1-based `line` without its trailing newline.
    public func lineText(line: Int) -> String {
        guard line >= 1 && line <= lineStarts.count else { return "" }
        let s = Int(lineStarts[line - 1])
        var e = line < lineStarts.count ? Int(lineStarts[line]) : sourceBytes.count
        while e > s && (sourceBytes[e - 1] == 10 || sourceBytes[e - 1] == 13) { e -= 1 }
        return String(decoding: sourceBytes[s ..< e], as: UTF8.self)
    }

    /// Finds the innermost recorded syntax node containing `byteOffset`.
    public func nodeAt(byteOffset: UInt32) -> NodeID? {
        var best: NodeID?
        var bestLen: UInt32 = UInt32.max
        for i in 0 ..< nodeStartBytes.count {
            let s = nodeStartBytes[i]
            let e = nodeEndBytes[i]
            if byteOffset >= s && byteOffset < e {
                let len = e - s
                if len <= bestLen {
                    bestLen = len
                    best = NodeID(rawValue: UInt32(i))
                }
            }
        }
        return best
    }

    /// Finds the `occurrence`-th token matching `needle` inside `declName` (optionally skipping `spec { ... }`).
    public func findTokenSpan(
        inDecl declName: String,
        matchingText needle: String,
        occurrence: Int = 0,
        skipSpec: Bool = false
    ) -> SourceSpan? {
        guard let declID = declNodeIDs[declName], declID.isValid, declID.index < nodeStartTokens.count else {
            return nil
        }
        var tStart = Int(nodeStartTokens[declID.index])
        let tEnd = min(Int(nodeEndTokens[declID.index]), tokenStarts.count)
        if skipSpec { tStart = tokenIndexAfterSpec(from: tStart, to: tEnd) }
        var seen = 0
        for t in tStart ..< tEnd where tokenText(at: t) == needle {
            if seen == occurrence { return tokenSpan(at: t) }
            seen += 1
        }
        return nil
    }

    private func tokenIndexAfterSpec(from start: Int, to end: Int) -> Int {
        var i = start
        while i < end {
            if tokenText(at: i) == "spec", i + 1 < end, tokenKind(at: i + 1) == .lBrace {
                var depth = 0
                var j = i + 1
                while j < end {
                    let k = tokenKind(at: j)
                    if k == .lBrace { depth += 1 }
                    if k == .rBrace {
                        depth -= 1
                        if depth == 0 { return j + 1 }
                    }
                    j += 1
                }
                return start
            }
            i += 1
        }
        return start
    }

    /// Extracts inline directive comments (e.g., `// @al:mutate-accept <rule>`) losslessly from token trivia.
    public func inlineDirectives(prefix: String = "@al:mutate-accept") -> [(line: Int, text: String)] {
        var out: [(line: Int, text: String)] = []
        for i in 0 ..< tokenStarts.count {
            let trivia = leadingTrivia(ofToken: i)
            guard trivia.contains(prefix) else { continue }
            let startByte: UInt32 = i == 0 ? 0 : (tokenStarts[i - 1] &+ tokenLengths[i - 1])
            for rawLine in trivia.split(separator: "\n", omittingEmptySubsequences: false) {
                if let range = rawLine.firstRange(of: prefix) {
                    let loc = lineColumn(at: startByte)
                    let trimmed = String(rawLine[range.lowerBound...]).drop(while: { $0 == " " || $0 == "\t" })
                    out.append((line: loc.line, text: String(trimmed)))
                }
            }
        }
        return out
    }
}

/// Lightweight incremental SoA builder owned by `Parser` during single-pass parsing.
struct AlSyntaxBuilder: Sendable {
    private let sourceBytes: [UInt8]
    private let tokenKinds: [UInt8]
    private let tokenStarts: [UInt32]
    private let tokenLengths: [UInt32]

    private var nodeKinds: [UInt8] = []
    private var nodeStartBytes: [UInt32] = []
    private var nodeEndBytes: [UInt32] = []
    private var nodeStartTokens: [UInt32] = []
    private var nodeEndTokens: [UInt32] = []
    private var nodeParents: [UInt32] = []
    private var declNodeIDs: [String: NodeID] = [:]
    private var declOccurrences: [String: [NodeID]] = [:]
    private var nodeNames: [UInt32: String] = [:]
    private var activeStack: [UInt32] = []

    init(lex: LexResult) {
        self.sourceBytes = lex.source
        var kinds: [UInt8] = []
        var starts: [UInt32] = []
        var lengths: [UInt32] = []
        kinds.reserveCapacity(lex.tokens.count)
        starts.reserveCapacity(lex.tokens.count)
        lengths.reserveCapacity(lex.tokens.count)
        for tok in lex.tokens {
            kinds.append(tok.kind.rawValue)
            starts.append(UInt32(max(0, tok.offset)))
            lengths.append(UInt32(max(0, tok.length)))
        }
        self.tokenKinds = kinds
        self.tokenStarts = starts
        self.tokenLengths = lengths

        let estNodes = max(16, lex.tokens.count / 3)
        nodeKinds.reserveCapacity(estNodes)
        nodeStartBytes.reserveCapacity(estNodes)
        nodeEndBytes.reserveCapacity(estNodes)
        nodeStartTokens.reserveCapacity(estNodes)
        nodeEndTokens.reserveCapacity(estNodes)
        nodeParents.reserveCapacity(estNodes)
    }

    @discardableResult
    mutating func beginNode(_ kind: AlSyntaxKind, startToken: Int) -> NodeID {
        let id = UInt32(nodeKinds.count)
        let parent = activeStack.last ?? UInt32.max
        let clampedTok = min(max(0, startToken), max(0, tokenStarts.count - 1))
        let startByte = tokenStarts.isEmpty ? 0 : tokenStarts[clampedTok]
        nodeKinds.append(kind.rawValue)
        nodeStartBytes.append(startByte)
        nodeEndBytes.append(startByte)
        nodeStartTokens.append(UInt32(clampedTok))
        nodeEndTokens.append(UInt32(clampedTok))
        nodeParents.append(parent)
        activeStack.append(id)
        return NodeID(rawValue: id)
    }

    mutating func endNode(_ id: NodeID, endTokenExclusive: Int, qualifiedName: String? = nil) {
        if let last = activeStack.last, last == id.rawValue {
            activeStack.removeLast()
        }
        guard id.isValid && id.index < nodeEndBytes.count else { return }
        let clampedEndTok = min(max(Int(nodeStartTokens[id.index]), endTokenExclusive), tokenStarts.count)
        let endByte: UInt32
        if clampedEndTok > 0 && clampedEndTok - 1 < tokenStarts.count {
            let lastIdx = clampedEndTok - 1
            endByte = tokenStarts[lastIdx] &+ tokenLengths[lastIdx]
        } else {
            endByte = nodeStartBytes[id.index]
        }
        nodeEndTokens[id.index] = UInt32(clampedEndTok)
        nodeEndBytes[id.index] = max(nodeStartBytes[id.index], endByte)
        if let qualifiedName {
            if declNodeIDs[qualifiedName] == nil { declNodeIDs[qualifiedName] = id }
            declOccurrences[qualifiedName, default: []].append(id)
            nodeNames[id.rawValue] = qualifiedName
        }
    }

    func finish() -> AlSyntaxTable {
        var lines: [UInt32] = [0]
        lines.reserveCapacity(max(16, sourceBytes.count / 32))
        for i in 0 ..< sourceBytes.count where sourceBytes[i] == 10 {
            if i + 1 <= sourceBytes.count {
                lines.append(UInt32(i + 1))
            }
        }
        return AlSyntaxTable(
            sourceBytes: sourceBytes,
            tokenKinds: tokenKinds,
            tokenStarts: tokenStarts,
            tokenLengths: tokenLengths,
            lineStarts: lines,
            nodeKinds: nodeKinds,
            nodeStartBytes: nodeStartBytes,
            nodeEndBytes: nodeEndBytes,
            nodeStartTokens: nodeStartTokens,
            nodeEndTokens: nodeEndTokens,
            nodeParents: nodeParents,
            declNodeIDs: declNodeIDs,
            declOccurrences: declOccurrences,
            nodeNames: nodeNames
        )
    }
}
