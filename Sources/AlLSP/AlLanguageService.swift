public import AemiJSON
public import AemiLSP

/// `al` Language Service built directly on top of the Aemi family's ``AemiLSP.LanguageServer``
/// (inheriting bounded `AemiJSONRPC` framing, incremental sync, UTF-8/UTF-16 `LineIndex` positions,
/// coalesced change delivery, and `$/cancelRequest` automatically).
public final class AlLanguageService: LanguageService {
    private struct DocumentSymbolWire: Encodable {
        let name: String
        let detail: String
        let kind: SymbolKind
        let range: AemiLSP.Range
        let selectionRange: AemiLSP.Range
    }

    public init() {}

    public static func makeServer() -> LanguageServer {
        LanguageServer(name: "al-lsp", version: "0.3.0", service: AlLanguageService())
    }

    public static func runStandardStreams() async -> Int32 {
        await makeServer().runStandardStreams()
    }

    public var capabilities: [String: JSONValue] {
        [
            "hoverProvider": .bool(true),
            "definitionProvider": .bool(true),
            "documentSymbolProvider": .bool(true)
        ]
    }

    public func documentChanged(_ document: TextDocument, client: LanguageClient) async {
        let snapshot = AlDocumentIndex.analyze(document)
        await client.publishDiagnostics(snapshot.diagnostics, for: document.uri, version: document.version)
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
            case "textDocument/documentSymbol":
                return try handleDocumentSymbols(request)
            default:
                throw .methodNotFound(request.method)
        }
    }

    private func handleHover(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let params = try request.decode(TextDocumentPositionParams.self)
        let doc = try request.document()
        let snapshot = AlDocumentIndex.analyze(doc)
        guard let sym = snapshot.lookupSymbol(at: params.position) else { return .null }

        var markdown = "```al\n\(sym.signature)\n```"
        if let badge = sym.proofBadge {
            markdown += "\n\n**\(badge)**"
        }
        let hover = Hover(contents: MarkupContent(kind: .markdown, value: markdown), range: sym.range)
        return encodeJSON(hover)
    }

    private func handleDefinition(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let params = try request.decode(TextDocumentPositionParams.self)
        let doc = try request.document()
        let snapshot = AlDocumentIndex.analyze(doc)
        guard let sym = snapshot.lookupSymbol(at: params.position) else { return .null }
        return encodeJSON(Location(uri: doc.uri, range: sym.range))
    }

    private func handleDocumentSymbols(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let doc = try request.document()
        let snapshot = AlDocumentIndex.analyze(doc)
        let items = snapshot.symbols.map { sym in
            DocumentSymbolWire(
                name: sym.qualifiedName,
                detail: sym.proofBadge ?? sym.signature,
                kind: sym.kind,
                range: sym.range,
                selectionRange: sym.range
            )
        }
        return encodeJSON(items)
    }

    private func encodeJSON(_ value: some Encodable) -> JSONValue {
        (try? LanguageClient.jsonValue(value)) ?? .null
    }
}
