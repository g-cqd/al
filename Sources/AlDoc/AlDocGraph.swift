internal import AemiJSON
internal import AlCheck
internal import AlLex
internal import AlParse
internal import AlVerify
internal import Foundation

/// Reference site pointing from a source file & line to a documented symbol.
public struct AlDocReference: Sendable, Equatable, Codable {
    public let fromModule: String
    public let fromFile: String
    public let line: Int
    public let snippet: String
}

/// Structured member detail attached to a type declaration (struct field, enum case, protocol requirement, or session transition).
public struct AlDocMemberDetail: Sendable, Equatable, Codable {
    public let kind: String
    public let signature: String
    public let summary: String?
}

/// Symbol lookup target mapping a symbol name to its module slug and anchor.
public struct AlDocTarget: Sendable, Equatable, Codable {
    public let moduleName: String
    public let moduleSlug: String
    public let anchor: String

    public init(moduleName: String, moduleSlug: String, anchor: String) {
        self.moduleName = moduleName
        self.moduleSlug = moduleSlug
        self.anchor = anchor
    }
}

/// Complete documented symbol entry with definition location, clean `al` signature, parsed `///` doc,
/// structured type members (fields/cases/requirements), formal verification receipt, and reverse references.
public struct AlDocSymbol: Sendable, Equatable, Codable {
    public let id: String
    public let name: String
    public let owner: String?
    public let qualifiedName: String
    public let anchor: String
    public let moduleName: String
    public let kind: String
    public let visibility: String
    public let isNative: Bool
    public let signature: String
    public let specSummary: String?
    public let proofStatus: String?
    public let filePath: String
    public let sourceSlug: String
    public let line: Int
    public let doc: AlDocComment
    public let members: [AlDocMemberDetail]
    public let references: [AlDocReference]
}

/// Documented `al` module with overview doc, imports, symbols, and raw source for Esperluette source pages.
public struct AlDocModule: Sendable, Equatable, Codable {
    public let name: String
    public let slug: String
    public let category: String
    public let policy: String
    public let isSeam: Bool
    public let relativeFile: String
    public let sourceSlug: String
    public let summary: String
    public let imports: [String]
    public let source: String
    public let symbols: [AlDocSymbol]
}

/// Full indexed documentation graph emitted as `api-index.json` for Esperluette (`DocsSite`)
/// and tooling consumers.
public struct AlDocGraph: Sendable, Equatable, Codable {
    public let rootTitle: String
    public let modules: [AlDocModule]
    public let symbolLookup: [String: AlDocTarget]

    public var totalSymbols: Int { modules.reduce(0) { $0 + $1.symbols.count } }
    public var provenSymbols: Int {
        modules.reduce(0) { sum, mod in
            sum
                + mod.symbols
                .filter {
                    $0.proofStatus?.contains("PROVEN") == true || $0.proofStatus?.contains("VERIFIED") == true
                }
                .count
        }
    }

    public func encodeJSON(pretty: Bool = true) throws -> String {
        var encoder = AemiJSON.JSONEncoder()
        encoder.prettyPrinted = pretty
        encoder.options.keyOrder = .sorted
        let data = try encoder.encode(self)
        return String(decoding: data, as: UTF8.self)
    }
}

/// Indexes `.al` source files into a cross-linked `AlDocGraph` with definitions, references,
/// `///` structured comments, and `FormalSAT` / `IC3` verification receipts.
public enum AlDocIndexer {
    struct RawSymbol {
        let name: String
        let owner: String?
        let moduleName: String
        let kind: String
        let visibility: String
        let isNative: Bool
        let signature: String
        let specSummary: String?
        let proofStatus: String?
        let filePath: String
        let line: Int
        let doc: AlDocComment
        let members: [AlDocMemberDetail]

        var qualifiedName: String { owner.map { "\($0).\(name)" } ?? name }
    }

    struct RawModuleEntry {
        let parsed: ModuleFile
        let relFile: String
        let source: String
        let moduleSummary: String
        let rawSymbols: [RawSymbol]
    }

    /// Fast parse-only documentation extraction for a single `.al` file (no type-checking or SMT),
    /// used by `AlLSP` to serve live intrinsic and stdlib docs directly from `.al` sources (Slice D3).
    public static func indexFileSyntaxOnly(filePath: String, relativeFile: String? = nil) -> [AlDocSymbol] {
        guard let src = try? String(contentsOfFile: filePath, encoding: .utf8),
            let parsed = try? Parser.parse(src)
        else { return [] }
        let modName = parsed.name.joined(separator: ".")
        let rel = relativeFile ?? URL(fileURLWithPath: filePath).lastPathComponent
        let srcSlug = makeSourceSlug(rel)
        let lines = src.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.hasSuffix("\r") ? String($0.dropLast()) : String($0) }
        let inferredConstantTypes = Checker.constantTypes(parsed)
        let rawSyms = extractSymbols(
            from: parsed,
            moduleName: modName,
            relFile: rel,
            lines: lines,
            receipts: [:],
            inferredConstantTypes: inferredConstantTypes
        )
        return rawSyms.map { s in
            AlDocSymbol(
                id: "\(modName).\(s.qualifiedName)",
                name: s.name,
                owner: s.owner,
                qualifiedName: s.qualifiedName,
                anchor: makeAnchor(s.qualifiedName),
                moduleName: s.moduleName,
                kind: s.kind,
                visibility: s.visibility,
                isNative: s.isNative,
                signature: s.signature,
                specSummary: s.specSummary,
                proofStatus: s.proofStatus,
                filePath: s.filePath,
                sourceSlug: srcSlug,
                line: s.line,
                doc: s.doc,
                members: s.members,
                references: []
            )
        }
    }

    private final class ParallelSlotBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        var items: [T?]
        init(count: Int) { self.items = Array(repeating: nil, count: count) }
        func set(_ index: Int, _ value: T?) {
            lock.lock()
            items[index] = value
            lock.unlock()
        }
    }

    private static func indexSingleFile(_ fileURL: URL, under rootURL: URL) -> RawModuleEntry? {
        guard let src = try? String(contentsOfFile: fileURL.path, encoding: .utf8),
            let parsed = try? Parser.parse(src)
        else { return nil }
        let rel = relativePath(of: fileURL, under: rootURL)
        let modName = parsed.name.joined(separator: ".")
        let lines = src.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.hasSuffix("\r") ? String($0.dropLast()) : String($0) }
        let resolved = ModuleLoader.resolve(parsed, filePath: fileURL.path)
        let checked = Checker.check(resolved)
        var receipts: [String: FunctionProofReceipt] = [:]
        if checked.isValid {
            for r in Verifier.verify(checked).receipts { receipts[r.functionName] = r }
        }
        let inferredConstantTypes = Checker.constantTypes(parsed)
        let rawSyms = extractSymbols(
            from: parsed,
            moduleName: modName,
            relFile: rel,
            lines: lines,
            receipts: receipts,
            inferredConstantTypes: inferredConstantTypes
        )
        let modSummary = extractModuleSummary(lines: lines, symbols: rawSyms)
        return RawModuleEntry(
            parsed: parsed,
            relFile: rel,
            source: src,
            moduleSummary: modSummary,
            rawSymbols: rawSyms
        )
    }

    private static func collectAllReferencesParallel(
        rawModules: [RawModuleEntry],
        targets: Set<String>
    ) -> [String: [AlDocReference]] {
        let refSlots = ParallelSlotBox<[String: [AlDocReference]]>(count: rawModules.count)
        DispatchQueue.concurrentPerform(iterations: rawModules.count) { idx in
            let item = rawModules[idx]
            var localRefs: [String: [AlDocReference]] = [:]
            collectReferences(
                source: item.source,
                moduleName: item.parsed.name.joined(separator: "."),
                relFile: item.relFile,
                targets: targets,
                into: &localRefs
            )
            refSlots.set(idx, localRefs)
        }
        var refsByTarget: [String: [AlDocReference]] = [:]
        for localRefs in refSlots.items.compactMap({ $0 }) {
            for (key, list) in localRefs {
                refsByTarget[key, default: []].append(contentsOf: list)
            }
        }
        return refsByTarget
    }

    public static func index(rootPath: String, title: String = "al API Reference") -> AlDocGraph {
        let rootURL = URL(fileURLWithPath: rootPath).standardizedFileURL
        // Load persistent ProofCache so indexing reuses proven obligations instead of re-solving from scratch.
        let cachePath =
            ProcessInfo.processInfo.environment["AL_PROOF_CACHE"]
            ?? "\(FileManager.default.homeDirectoryForCurrentUser.path)/.cache/al/proofs.json"
        if FileManager.default.fileExists(atPath: cachePath) {
            ProofCache.shared.load(fromPath: cachePath)
        }
        let files = discoverAlFiles(at: rootURL)
        let moduleSlots = ParallelSlotBox<RawModuleEntry>(count: files.count)
        let initialMisses = ProofCache.shared.stats.misses

        DispatchQueue.concurrentPerform(iterations: files.count) { idx in
            if let entry = indexSingleFile(files[idx], under: rootURL) {
                moduleSlots.set(idx, entry)
            }
        }
        if ProofCache.shared.stats.misses > initialMisses {
            try? ProofCache.shared.save(toPath: cachePath)
        }

        var rawModules: [RawModuleEntry] = []
        rawModules.reserveCapacity(files.count)
        var symbolLookup: [String: AlDocTarget] = [:]
        for entry in moduleSlots.items.compactMap({ $0 }) {
            let modName = entry.parsed.name.joined(separator: ".")
            let modSlug = makeModuleSlug(modName)
            for sym in entry.rawSymbols {
                let anchor = makeAnchor(sym.qualifiedName)
                let target = AlDocTarget(moduleName: modName, moduleSlug: modSlug, anchor: anchor)
                symbolLookup[sym.qualifiedName] = target
                if sym.owner == nil, symbolLookup[sym.name] == nil {
                    symbolLookup[sym.name] = target
                }
                for member in sym.members {
                    if let memberName = extractMemberIdentifier(from: member) {
                        let qualifiedMember = "\(sym.qualifiedName).\(memberName)"
                        if symbolLookup[qualifiedMember] == nil {
                            symbolLookup[qualifiedMember] = target
                        }
                    }
                }
            }
            rawModules.append(entry)
        }

        let refsByTarget = collectAllReferencesParallel(
            rawModules: rawModules,
            targets: Set(symbolLookup.keys)
        )
        let modules = buildModules(rawModules: rawModules, refsByTarget: refsByTarget)
        return AlDocGraph(rootTitle: title, modules: modules, symbolLookup: symbolLookup)
    }
    private static func extractMemberIdentifier(from member: AlDocMemberDetail) -> String? {
        let sig = member.signature.trimmingCharacters(in: .whitespaces)
        switch member.kind {
            case "case":
                guard sig.hasPrefix("case ") else { return nil }
                let rest = sig.dropFirst("case ".count)
                let name = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                return name.isEmpty ? nil : String(name)
            case "field":
                let tokens = sig.split(separator: " ")
                for (idx, tok) in tokens.enumerated() where (tok == "let" || tok == "var") && idx + 1 < tokens.count {
                    let raw = tokens[idx + 1]
                    let name = raw.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                    if !name.isEmpty { return String(name) }
                }
                return nil
            case "requirement":
                guard let funRange = sig.range(of: "fun ") else { return nil }
                let rest = sig[funRange.upperBound...]
                let name = rest.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
                return name.isEmpty ? nil : String(name)
            default:
                return nil
        }
    }

    private static func buildModules(
        rawModules: [RawModuleEntry],
        refsByTarget: [String: [AlDocReference]]
    ) -> [AlDocModule] {
        rawModules.map { item in
            let modName = item.parsed.name.joined(separator: ".")
            let modSlug = makeModuleSlug(modName)
            let srcSlug = makeSourceSlug(item.relFile)
            let category = item.relFile.split(separator: "/").first.map(String.init) ?? "core"
            let symbols = item.rawSymbols.map { raw -> AlDocSymbol in
                let rawRefs =
                    (refsByTarget[raw.qualifiedName] ?? [])
                    + (raw.owner == nil ? (refsByTarget[raw.name] ?? []) : [])
                let filtered = deduplicateRefs(rawRefs, excludingFile: raw.filePath, excludingLine: raw.line)
                return AlDocSymbol(
                    id: "\(modName)::\(raw.qualifiedName)",
                    name: raw.name,
                    owner: raw.owner,
                    qualifiedName: raw.qualifiedName,
                    anchor: makeAnchor(raw.qualifiedName),
                    moduleName: modName,
                    kind: raw.kind,
                    visibility: raw.visibility,
                    isNative: raw.isNative,
                    signature: raw.signature,
                    specSummary: raw.specSummary,
                    proofStatus: raw.proofStatus,
                    filePath: raw.filePath,
                    sourceSlug: srcSlug,
                    line: raw.line,
                    doc: raw.doc,
                    members: raw.members,
                    references: filtered
                )
            }
            return AlDocModule(
                name: modName,
                slug: modSlug,
                category: category,
                policy: "\(item.parsed.policy)",
                isSeam: item.parsed.isSeam,
                relativeFile: item.relFile,
                sourceSlug: srcSlug,
                summary: item.moduleSummary,
                imports: item.parsed.imports.map(\.qualifiedName),
                source: item.source,
                symbols: symbols
            )
        }
    }

    static func makeModuleSlug(_ modName: String) -> String {
        modName.replacingOccurrences(of: ".", with: "-")
    }

    static func makeSourceSlug(_ relFile: String) -> String {
        relFile.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ".", with: "-")
    }

    static func makeAnchor(_ qualifiedName: String) -> String {
        qualifiedName
            .replacingOccurrences(of: ".", with: "-")
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
    }

    private static func discoverAlFiles(at rootURL: URL) -> [URL] {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: rootURL.path, isDirectory: &isDir) else { return [] }
        if !isDir.boolValue { return rootURL.pathExtension == "al" ? [rootURL] : [] }
        guard let enumerator = fm.enumerator(at: rootURL, includingPropertiesForKeys: nil) else { return [] }
        var found: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "al" {
            found.append(url.standardizedFileURL)
        }
        return found.sorted { $0.path < $1.path }
    }

    private static func relativePath(of fileURL: URL, under rootURL: URL) -> String {
        let prefix = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"
        if fileURL.path.hasPrefix(prefix) { return String(fileURL.path.dropFirst(prefix.count)) }
        return fileURL.lastPathComponent
    }
}
