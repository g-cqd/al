public import AemiJSON
public import AemiLSP
internal import Synchronization

/// `al` Language Service built directly on top of the Aemi family's ``AemiLSP.LanguageServer``
/// (inheriting bounded `AemiJSONRPC` framing, incremental sync, UTF-8/UTF-16 `LineIndex` positions,
/// coalesced change delivery, and `$/cancelRequest` automatically) with per-version snapshot caching.
public final class AlLanguageService: LanguageService {
    private struct CacheEntry: Sendable {
        let version: Int
        let snapshot: AlDocumentSnapshot
        let verified: Bool
    }

    private struct VerifyEntry: Sendable {
        let version: Int
        let task: Task<Void, Never>
    }

    private let cache = Mutex<[DocumentURI: CacheEntry]>([:])
    private let verifyTasks = Mutex<[DocumentURI: VerifyEntry]>([:])

    public init() {}

    public static func makeServer() -> LanguageServer {
        LanguageServer(name: "al-lsp", version: "dev", service: AlLanguageService())
    }

    public static func runStandardStreams() async -> Int32 {
        await makeServer().runStandardStreams()
    }

    public var capabilities: [String: JSONValue] {
        [
            "hoverProvider": .bool(true),
            "definitionProvider": .bool(true),
            "referencesProvider": .bool(true),
            "renameProvider": .bool(true),
            "documentSymbolProvider": .bool(true),
            "codeLensProvider": .object(["resolveProvider": .bool(false)]),
            "codeActionProvider": .bool(true),
            "completionProvider": .object([
                "triggerCharacters": .array([.string("."), .string(":")])
            ]),
            "signatureHelpProvider": .object([
                "triggerCharacters": .array([.string("("), .string(",")])
            ]),
            "semanticTokensProvider": .object([
                "legend": .object([
                    "tokenTypes": .array(AlSemanticTokens.tokenTypes.map(JSONValue.string)),
                    "tokenModifiers": .array([])
                ]),
                "full": .bool(true)
            ])
        ]
    }

    func snapshot(for document: TextDocument) -> AlDocumentSnapshot {
        if let hit = cache.withLock({ $0[document.uri] }), hit.version == document.version {
            return hit.snapshot
        }
        // Fast non-blocking parse + lint + check (< 3 ms p95); FormalSAT runs asynchronously in `documentChanged`.
        let analyzed = AlDocumentIndex.analyze(document, includeVerify: false)
        cache.withLock { $0[document.uri] = CacheEntry(version: document.version, snapshot: analyzed, verified: false) }
        return analyzed
    }

    public func documentChanged(_ document: TextDocument, client: LanguageClient) async {
        // 1. Immediately publish fast parse + lint + check diagnostics without blocking on FormalSAT.
        let fastSnap = AlDocumentIndex.analyze(document, includeVerify: false)
        cache.withLock { $0[document.uri] = CacheEntry(version: document.version, snapshot: fastSnap, verified: false) }
        await client.publishDiagnostics(fastSnap.diagnostics, for: document.uri, version: document.version)

        // 2. Cancel any stale verification for this URI and verify asynchronously on a background task.
        //    High priority ensures interactive proof badges/counterexamples publish immediately without
        //    starving behind background work, while never blocking the fast parse+check response.
        let uri = document.uri
        let version = document.version
        let task = Task.detached(priority: .userInitiated) { [weak self] in
            defer {
                self?.verifyTasks
                    .withLock { tasks in
                        if tasks[uri]?.version == version { tasks.removeValue(forKey: uri) }
                    }
            }
            guard !Task.isCancelled else { return }
            let verifiedSnap = AlDocumentIndex.analyze(document, includeVerify: true)
            guard !Task.isCancelled, let self else { return }
            let stillCurrent = self.cache.withLock { state -> Bool in
                guard state[uri]?.version == version else { return false }
                state[uri] = CacheEntry(version: version, snapshot: verifiedSnap, verified: true)
                return true
            }
            if stillCurrent {
                await client.publishDiagnostics(verifiedSnap.diagnostics, for: uri, version: version)
            }
        }
        let prev = verifyTasks.withLock { tasks -> Task<Void, Never>? in
            if let cur = tasks[uri], cur.version > version {
                task.cancel()
                return nil
            }
            let old = tasks[uri]?.task
            tasks[uri] = VerifyEntry(version: version, task: task)
            return old
        }
        prev?.cancel()
    }

    public func documentClosed(_ uri: DocumentURI, client: LanguageClient) async {
        let old = verifyTasks.withLock { $0.removeValue(forKey: uri)?.task }
        old?.cancel()
        cache.withLock { _ = $0.removeValue(forKey: uri) }
        await client.publishDiagnostics([], for: uri, version: nil)
    }

    /// Awaits completion of any in-flight background verification tasks on shutdown so diagnostics are never lost.
    public func shutdown() async {
        let pending = verifyTasks.withLock { tasks -> [Task<Void, Never>] in
            let list = tasks.values.map(\.task)
            tasks.removeAll()
            return list
        }
        for t in pending { await t.value }
    }

    public func respond(
        to request: LanguageRequest,
        client: LanguageClient
    ) async throws(LanguageServerError) -> JSONValue {
        switch request.method {
            case "textDocument/hover":
                return try handleHover(request)
            case "textDocument/definition":
                return try handleDefinition(request)
            case "textDocument/references":
                return try handleReferences(request)
            case "textDocument/rename":
                return try handleRename(request)
            case "textDocument/documentSymbol":
                return try handleDocumentSymbols(request)
            case "textDocument/codeLens":
                return try handleCodeLens(request)
            case "textDocument/codeAction":
                return try handleCodeAction(request)
            case "textDocument/completion":
                return try handleCompletion(request)
            case "textDocument/signatureHelp":
                return try handleSignatureHelp(request)
            case "textDocument/semanticTokens/full":
                return try handleSemanticTokens(request)
            default:
                throw .methodNotFound(request.method)
        }
    }

    func encodeJSON(_ value: some Encodable) -> JSONValue {
        (try? LanguageClient.jsonValue(value)) ?? .null
    }
}
