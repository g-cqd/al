internal import AemiJSON
public import AlParse
public import Foundation

/// Compact 4-byte symbol handle indexing directly into `SemanticSideTable.symbols`.
public struct SymbolID: Sendable, Equatable, Hashable, Codable {
    public let rawValue: UInt32

    public static let invalid = SymbolID(rawValue: UInt32.max)

    @inlinable
    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    @inlinable public var isValid: Bool { rawValue != UInt32.max }
    @inlinable public var index: Int { Int(rawValue) }
}

/// Kind of symbol recorded in the compiler-native `SemanticSideTable`.
public enum SymbolKind: UInt8, Sendable, Equatable, Hashable, Codable {
    case function = 0
    case method = 1
    case structType = 2
    case enumType = 3
    case protocolType = 4
    case actorType = 5
    case testCase = 6
}

/// Reference role for compiler-native cross-reference queries (LSP + mutation narrowing).
public enum SymbolRole: UInt8, Sendable, Equatable, Hashable, Codable {
    case definition = 0
    case call = 1
    case read = 2
    case write = 3
}

/// Flat symbol metadata record stored densely in `SemanticSideTable.symbols`.
public struct SymbolRecord: Sendable, Equatable, Codable {
    public let id: SymbolID
    public let qualifiedName: String
    public let kind: SymbolKind
    public let nodeID: NodeID
    public let span: SourceSpan
    public let isPublic: Bool
    public let isConstantTime: Bool
    public let isNoAlloc: Bool
    public let isNoRecursion: Bool
    public let hasSpec: Bool
    public let hasEnsures: Bool
    public let returnTypeName: String

    public init(
        id: SymbolID,
        qualifiedName: String,
        kind: SymbolKind,
        nodeID: NodeID,
        span: SourceSpan,
        isPublic: Bool,
        isConstantTime: Bool,
        isNoAlloc: Bool,
        isNoRecursion: Bool,
        hasSpec: Bool,
        hasEnsures: Bool,
        returnTypeName: String
    ) {
        self.id = id
        self.qualifiedName = qualifiedName
        self.kind = kind
        self.nodeID = nodeID
        self.span = span
        self.isPublic = isPublic
        self.isConstantTime = isConstantTime
        self.isNoAlloc = isNoAlloc
        self.isNoRecursion = isNoRecursion
        self.hasSpec = hasSpec
        self.hasEnsures = hasEnsures
        self.returnTypeName = returnTypeName
    }
}

/// Cross-reference entry linking a symbol usage to its enclosing declaration.
public struct SymbolReference: Sendable, Equatable, Codable {
    public let symbolID: SymbolID
    public let targetName: String
    public let nodeID: NodeID
    public let span: SourceSpan
    public let role: SymbolRole
    public let enclosingSymbol: String

    public init(
        symbolID: SymbolID,
        targetName: String,
        nodeID: NodeID,
        span: SourceSpan,
        role: SymbolRole,
        enclosingSymbol: String
    ) {
        self.symbolID = symbolID
        self.targetName = targetName
        self.nodeID = nodeID
        self.span = span
        self.role = role
        self.enclosingSymbol = enclosingSymbol
    }
}

/// Compiler-native dense semantic side-table populated directly by `Checker.check(_:)`.
///
/// Replaces out-of-band `IndexStoreDB` / `TypeOracle` disk databases:
/// - Dense `NodeID`-indexed O(1) `nodeTypes` and `nodeSymbols` arrays
/// - Flat `symbols` and `references` tables
/// - Forward & reverse call-graph + transitive `testReachableFunctions` for static test narrowing
/// - Compact SCIP-style per-file JSON/binary snapshot (`encodeSnapshot()` / `decodeSnapshot(_:)`)
public struct SemanticSideTable: Sendable {
    public let symbols: [SymbolRecord]
    public let symbolByName: [String: SymbolID]
    public let references: [SymbolReference]
    /// Dense `NodeID`-indexed array storing the resolved `AlType` of each recorded declaration/node.
    public let nodeTypes: [AlType?]
    /// Dense `NodeID`-indexed array mapping declaration/call nodes directly to their `SymbolID`.
    public let nodeSymbols: [SymbolID?]
    /// Direct caller → set of directly called qualified function names.
    public let directCallees: [String: Set<String>]
    /// Direct callee → set of direct callers (reverse call-graph).
    public let directCallers: [String: Set<String>]
    /// Flattened test display name → transitive set of qualified functions invoked by that test.
    public let testReachableFunctions: [String: Set<String>]

    public static let empty = SemanticSideTable(
        symbols: [],
        symbolByName: [:],
        references: [],
        nodeTypes: [],
        nodeSymbols: [],
        directCallees: [:],
        directCallers: [:],
        testReachableFunctions: [:]
    )

    public init(
        symbols: [SymbolRecord],
        symbolByName: [String: SymbolID],
        references: [SymbolReference],
        nodeTypes: [AlType?],
        nodeSymbols: [SymbolID?],
        directCallees: [String: Set<String>],
        directCallers: [String: Set<String>],
        testReachableFunctions: [String: Set<String>]
    ) {
        self.symbols = symbols
        self.symbolByName = symbolByName
        self.references = references
        self.nodeTypes = nodeTypes
        self.nodeSymbols = nodeSymbols
        self.directCallees = directCallees
        self.directCallers = directCallers
        self.testReachableFunctions = testReachableFunctions
    }

    /// O(1) type lookup by `NodeID`.
    public func type(of nodeID: NodeID) -> AlType? {
        guard nodeID.isValid && nodeID.index < nodeTypes.count else { return nil }
        return nodeTypes[nodeID.index]
    }

    /// O(1) symbol lookup by `NodeID`.
    public func symbol(of nodeID: NodeID) -> SymbolRecord? {
        guard nodeID.isValid && nodeID.index < nodeSymbols.count,
            let symID = nodeSymbols[nodeID.index],
            symID.isValid && symID.index < symbols.count
        else { return nil }
        return symbols[symID.index]
    }

    /// O(1) symbol lookup by qualified name.
    public func symbol(named qualifiedName: String) -> SymbolRecord? {
        guard let id = symbolByName[qualifiedName], id.isValid && id.index < symbols.count else { return nil }
        return symbols[id.index]
    }

    /// Returns sorted test display names that transitively invoke `qualifiedName` (static test narrowing!).
    public func testsExercising(function qualifiedName: String) -> [String] {
        testReachableFunctions
            .filter { $0.value.contains(qualifiedName) }
            .map(\.key)
            .sorted()
    }

    /// Returns all recorded call/read/write references targeting `qualifiedName`.
    public func references(to qualifiedName: String) -> [SymbolReference] {
        references.filter { $0.targetName == qualifiedName }
    }

    /// Compact SCIP-style per-file serializable snapshot (tiny ~2–15 KB per file, zero IndexStoreDB!).
    public struct Snapshot: Sendable, Codable {
        public let formatVersion: UInt32
        public let symbols: [SymbolRecord]
        public let references: [SymbolReference]
        public let directCallees: [String: [String]]
        public let testReachableFunctions: [String: [String]]
    }

    public struct SnapshotError: Error, Sendable, Equatable {
        public let message: String
        public init(_ message: String) { self.message = message }
    }

    public func encodeSnapshot() throws(SnapshotError) -> Data {
        let snap = Snapshot(
            formatVersion: 1,
            symbols: symbols,
            references: references,
            directCallees: directCallees.mapValues { $0.sorted() },
            testReachableFunctions: testReachableFunctions.mapValues { $0.sorted() }
        )
        var encoder = AemiJSON.JSONEncoder()
        encoder.options.keyOrder = .sorted
        do {
            return try encoder.encode(snap)
        } catch {
            throw SnapshotError("failed to encode semantic snapshot: \(error)")
        }
    }

    public static func decodeSnapshot(_ data: Data) throws(SnapshotError) -> Snapshot {
        do {
            return try AemiJSON.JSONDecoder().decode(Snapshot.self, from: data)
        } catch {
            throw SnapshotError("failed to decode semantic snapshot: \(error)")
        }
    }
}
