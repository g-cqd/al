internal import Foundation

/// Minimal zero-dependency JSON-RPC 2.0 Language Server (`al lsp`) over `Content-Length:` stdio.
///
/// Supports `initialize`, `didOpen`, `didChange`, `didSave`, `didClose`,
/// `publishDiagnostics`, `textDocument/hover` (with live `FormalSAT` proof badges!),
/// `textDocument/definition`, and `textDocument/documentSymbol`.
public final class LspServer {
    private var snapshots: [String: LspDocumentSnapshot] = [:]
    private var shouldExit = false

    public init() {}

    /// Runs the blocking `Content-Length:` framed JSON-RPC loop on stdin/stdout (`al lsp`).
    public func runStdioLoop() {
        let stdin = FileHandle.standardInput
        let stdout = FileHandle.standardOutput
        var buffer = Data()

        while !shouldExit {
            let chunk = stdin.availableData
            if chunk.isEmpty { break }
            buffer.append(chunk)

            while let message = extractNextMessage(from: &buffer) {
                let responses = handleMessage(message)
                for resp in responses {
                    writeFramed(resp, to: stdout)
                }
            }
        }
    }

    /// Processes a single JSON-RPC 2.0 request or notification and returns 0..N outgoing JSON strings.
    public func handleMessage(_ jsonText: String) -> [String] {
        guard let data = jsonText.data(using: .utf8),
            let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let method = obj["method"] as? String
        else { return [] }

        let id = obj["id"]
        let params = obj["params"] as? [String: Any] ?? [:]

        switch method {
            case "initialize":
                return [encodeResponse(id: id, result: initializeResult())]
            case "initialized":
                return []
            case "shutdown":
                return [encodeResponse(id: id, result: NSNull())]
            case "exit":
                shouldExit = true
                return []
            case "textDocument/didOpen":
                return handleDidOpen(params)
            case "textDocument/didChange":
                return handleDidChange(params)
            case "textDocument/didSave":
                return handleDidSave(params)
            case "textDocument/didClose":
                if let td = params["textDocument"] as? [String: Any], let uri = td["uri"] as? String {
                    snapshots.removeValue(forKey: uri)
                    return [encodeDiagnosticsNotification(uri: uri, diagnostics: [])]
                }
                return []
            case "textDocument/hover":
                return [encodeResponse(id: id, result: handleHover(params))]
            case "textDocument/definition":
                return [encodeResponse(id: id, result: handleDefinition(params))]
            case "textDocument/documentSymbol":
                return [encodeResponse(id: id, result: handleDocumentSymbols(params))]
            default:
                return id != nil ? [encodeResponse(id: id, result: NSNull())] : []
        }
    }

    private func initializeResult() -> [String: Any] {
        [
            "capabilities": [
                "textDocumentSync": 1,  // Full document sync
                "hoverProvider": true,
                "definitionProvider": true,
                "documentSymbolProvider": true
            ],
            "serverInfo": [
                "name": "al-lsp",
                "version": "0.3.0"
            ]
        ]
    }

    private func handleDidOpen(_ params: [String: Any]) -> [String] {
        guard let td = params["textDocument"] as? [String: Any],
            let uri = td["uri"] as? String,
            let text = td["text"] as? String
        else { return [] }
        let snap = LspDocumentIndex.analyze(uri: uri, source: text)
        snapshots[uri] = snap
        return [encodeDiagnosticsNotification(uri: uri, diagnostics: snap.diagnostics)]
    }

    private func handleDidChange(_ params: [String: Any]) -> [String] {
        guard let td = params["textDocument"] as? [String: Any],
            let uri = td["uri"] as? String,
            let changes = params["contentChanges"] as? [[String: Any]],
            let text = changes.last?["text"] as? String
        else { return [] }
        let snap = LspDocumentIndex.analyze(uri: uri, source: text)
        snapshots[uri] = snap
        return [encodeDiagnosticsNotification(uri: uri, diagnostics: snap.diagnostics)]
    }

    private func handleDidSave(_ params: [String: Any]) -> [String] {
        guard let td = params["textDocument"] as? [String: Any], let uri = td["uri"] as? String else { return [] }
        if let text = params["text"] as? String {
            let snap = LspDocumentIndex.analyze(uri: uri, source: text)
            snapshots[uri] = snap
            return [encodeDiagnosticsNotification(uri: uri, diagnostics: snap.diagnostics)]
        }
        if let snap = snapshots[uri] {
            return [encodeDiagnosticsNotification(uri: uri, diagnostics: snap.diagnostics)]
        }
        return []
    }

    private func handleHover(_ params: [String: Any]) -> Any {
        guard let td = params["textDocument"] as? [String: Any],
            let uri = td["uri"] as? String,
            let pos = params["position"] as? [String: Any],
            let line = pos["line"] as? Int,
            let character = pos["character"] as? Int,
            let snap = snapshots[uri],
            let sym = snap.lookupSymbol(atLine: line, character: character)
        else { return NSNull() }

        var markdown = "```al\n\(sym.signature)\n```"
        if let badge = sym.proofBadge {
            markdown += "\n\n**\(badge)**"
        }
        return [
            "contents": [
                "kind": "markdown",
                "value": markdown
            ]
        ]
    }

    private func handleDefinition(_ params: [String: Any]) -> Any {
        guard let td = params["textDocument"] as? [String: Any],
            let uri = td["uri"] as? String,
            let pos = params["position"] as? [String: Any],
            let line = pos["line"] as? Int,
            let character = pos["character"] as? Int,
            let snap = snapshots[uri],
            let sym = snap.lookupSymbol(atLine: line, character: character)
        else { return NSNull() }

        return [
            "uri": uri,
            "range": [
                "start": ["line": sym.line, "character": sym.character],
                "end": ["line": sym.line, "character": sym.character + sym.name.count]
            ]
        ]
    }

    private func handleDocumentSymbols(_ params: [String: Any]) -> Any {
        guard let td = params["textDocument"] as? [String: Any],
            let uri = td["uri"] as? String,
            let snap = snapshots[uri]
        else { return [] }

        return snap.symbols.map { sym -> [String: Any] in
            let range: [String: Any] = [
                "start": ["line": sym.line, "character": sym.character],
                "end": ["line": sym.line, "character": sym.character + sym.name.count]
            ]
            return [
                "name": sym.qualifiedName,
                "detail": sym.proofBadge ?? sym.signature,
                "kind": sym.kind,
                "range": range,
                "selectionRange": range
            ]
        }
    }

    private func encodeResponse(id: Any?, result: Any) -> String {
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id ?? NSNull(),
            "result": result
        ]
        return serializeJSON(payload)
    }

    private func encodeDiagnosticsNotification(uri: String, diagnostics: [LspDiagnosticItem]) -> String {
        let items: [[String: Any]] = diagnostics.map { d in
            [
                "range": [
                    "start": ["line": d.line, "character": d.character],
                    "end": ["line": d.line, "character": d.endCharacter]
                ],
                "severity": d.severity,
                "source": d.source,
                "message": d.message
            ]
        }
        let payload: [String: Any] = [
            "jsonrpc": "2.0",
            "method": "textDocument/publishDiagnostics",
            "params": ["uri": uri, "diagnostics": items]
        ]
        return serializeJSON(payload)
    }

    private func serializeJSON(_ object: [String: Any]) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
            return "{}"
        }
        return String(decoding: data, as: UTF8.self)
    }

    private func extractNextMessage(from buffer: inout Data) -> String? {
        let sep = Data([0x0D, 0x0A, 0x0D, 0x0A])  // \r\n\r\n
        guard let headerRange = buffer.range(of: sep) else { return nil }
        let headerStr = String(decoding: buffer[..<headerRange.lowerBound], as: UTF8.self)
        var contentLength: Int?
        for line in headerStr.split(separator: "\r\n") where line.lowercased().hasPrefix("content-length:") {
            contentLength = Int(line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces))
        }
        guard let length = contentLength else {
            buffer.removeSubrange(..<headerRange.upperBound)
            return nil
        }
        let bodyStart = headerRange.upperBound
        guard buffer.count >= bodyStart + length else { return nil }
        let body = buffer[bodyStart ..< (bodyStart + length)]
        buffer.removeSubrange(..<(bodyStart + length))
        return String(decoding: body, as: UTF8.self)
    }

    private func writeFramed(_ body: String, to handle: FileHandle) {
        let bytes = Data(body.utf8)
        let header = Data("Content-Length: \(bytes.count)\r\n\r\n".utf8)
        handle.write(header)
        handle.write(bytes)
    }
}
