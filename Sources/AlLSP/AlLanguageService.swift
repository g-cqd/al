public import AemiJSON
public import AemiLSP
internal import Foundation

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

    private struct CodeLensCommandWire: Encodable {
        let title: String
        let command: String
    }

    private struct CodeLensWire: Encodable {
        let range: AemiLSP.Range
        let command: CodeLensCommandWire
    }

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
            "documentSymbolProvider": .bool(true),
            "codeLensProvider": .object(["resolveProvider": .bool(false)]),
            "codeActionProvider": .bool(true)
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
            case "textDocument/codeLens":
                return try handleCodeLens(request)
            case "textDocument/codeAction":
                return try handleCodeAction(request)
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

    private func handleCodeLens(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let doc = try request.document()
        let snapshot = AlDocumentIndex.analyze(doc)
        let lenses: [CodeLensWire] = snapshot.symbols.compactMap { sym in
            guard let badge = sym.proofBadge else { return nil }
            let lineRange = AemiLSP.Range(
                start: Position(line: sym.range.start.line, character: 0),
                end: Position(line: sym.range.start.line, character: 0)
            )
            return CodeLensWire(
                range: lineRange,
                command: CodeLensCommandWire(title: badge, command: "")
            )
        }
        return encodeJSON(lenses)
    }

    private func handleCodeAction(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let params = try request.decode(CodeActionParams.self)
        let doc = try request.document()
        let snapshot = AlDocumentIndex.analyze(doc)
        let lines = doc.text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var actions: [CodeAction] = []

        for diag in snapshot.diagnostics {
            if diag.range.end.line < params.range.start.line || diag.range.start.line > params.range.end.line {
                continue
            }
            if let action = buildQuickFix(for: diag, uri: doc.uri, lines: lines) {
                actions.append(action)
            }
        }
        return encodeJSON(actions)
    }

    private func buildQuickFix(for diag: Diagnostic, uri: DocumentURI, lines: [String]) -> CodeAction? {
        if diag.code == "redundant_total",
            let editRange = findTextRange("spec { effects total }", in: lines)
                ?? findTextRange("effects total", in: lines)
        {
            return CodeAction(
                title: "Remove redundant 'effects total'",
                kind: "quickfix",
                diagnostics: [diag],
                isPreferred: true,
                edit: WorkspaceEdit(changes: [uri: [TextEdit(range: editRange, newText: "")]])
            )
        }

        if diag.message.contains("requires 'await'"),
            diag.range.start.line < lines.count
        {
            let insertPos = diag.range.start
            let edit = TextEdit(range: AemiLSP.Range(start: insertPos, end: insertPos), newText: "await ")
            return CodeAction(
                title: "Insert 'await' for cross-actor call",
                kind: "quickfix",
                diagnostics: [diag],
                isPreferred: true,
                edit: WorkspaceEdit(changes: [uri: [edit]])
            )
        }

        if diag.message.contains("non-exhaustive switch"),
            let missing = extractMissingEnumCases(from: diag.message),
            !missing.isEmpty
        {
            let insertLine = min(diag.range.end.line, max(0, lines.count - 1))
            let stub = missing.map { "        case .\($0) { /* TODO */ }\n" }.joined()
            let pos = Position(line: insertLine, character: 0)
            let edit = TextEdit(range: AemiLSP.Range(start: pos, end: pos), newText: stub)
            return CodeAction(
                title: "Add missing switch case(s): \(missing.map { ".\($0)" }.joined(separator: ", "))",
                kind: "quickfix",
                diagnostics: [diag],
                isPreferred: true,
                edit: WorkspaceEdit(changes: [uri: [edit]])
            )
        }
        return nil
    }

    private func findTextRange(_ needle: String, in lines: [String]) -> AemiLSP.Range? {
        for (lineIdx, line) in lines.enumerated() {
            if let range = line.range(of: needle) {
                let startCol = line.distance(from: line.startIndex, to: range.lowerBound)
                let endCol = line.distance(from: line.startIndex, to: range.upperBound)
                return AemiLSP.Range(
                    start: Position(line: lineIdx, character: startCol),
                    end: Position(line: lineIdx, character: endCol)
                )
            }
        }
        return nil
    }

    private func extractMissingEnumCases(from message: String) -> [String]? {
        guard let marker = message.range(of: "missing case") else { return nil }
        let tail = String(message[marker.upperBound...])
        let cleaned =
            tail
            .replacingOccurrences(of: "s:", with: "")
            .replacingOccurrences(of: ":", with: "")
            .replacingOccurrences(of: "'", with: "")
            .replacingOccurrences(of: ".", with: "")
        let cases =
            cleaned
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return cases.isEmpty ? nil : cases
    }

    private func encodeJSON(_ value: some Encodable) -> JSONValue {
        (try? LanguageClient.jsonValue(value)) ?? .null
    }
}
