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
    }

    private let cache = Mutex<[DocumentURI: CacheEntry]>([:])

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
        let analyzed = AlDocumentIndex.analyze(document)
        cache.withLock { $0[document.uri] = CacheEntry(version: document.version, snapshot: analyzed) }
        return analyzed
    }

    public func documentChanged(_ document: TextDocument, client: LanguageClient) async {
        let snap = snapshot(for: document)
        await client.publishDiagnostics(snap.diagnostics, for: document.uri, version: document.version)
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
