internal import AemiJSON
internal import AemiLSP
internal import AlDoc
internal import Foundation

extension AlLanguageService {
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

    private struct CompletionItemWire: Encodable {
        let label: String
        let kind: Int
        let detail: String
        let documentation: MarkupContent
    }

    private struct ParameterInfoWire: Encodable {
        let label: String
    }

    private struct SignatureInfoWire: Encodable {
        let label: String
        let documentation: MarkupContent?
        let parameters: [ParameterInfoWire]
    }

    private struct SignatureHelpWire: Encodable {
        let signatures: [SignatureInfoWire]
        let activeSignature: Int
        let activeParameter: Int
    }

    func handleHover(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let params = try request.decode(TextDocumentPositionParams.self)
        let doc = try request.document()
        let snapshot = snapshot(for: doc)

        if let sym = snapshot.lookupSymbol(at: params.position) {
            var markdown = "```al\n\(sym.signature)\n```"
            if let badge = sym.proofBadge {
                markdown += "\n\n**\(badge)**"
            }
            if let docText = sym.documentation {
                let rendered = AlDocCommentParser.parse(docText).toHoverMarkdown()
                markdown += "\n\n\(rendered.isEmpty ? docText : rendered)"
            }
            let hover = Hover(contents: MarkupContent(kind: .markdown, value: markdown), range: sym.range)
            return encodeJSON(hover)
        }

        let qualified = snapshot.qualifiedWord(at: params.position)
        if let word = snapshot.word(at: params.position) {
            if let builtin = AlBuiltinDocs.lookup(word, qualified: qualified) {
                let hover = Hover(contents: MarkupContent(kind: .markdown, value: builtin.hoverMarkdown), range: nil)
                return encodeJSON(hover)
            }
            let rawDocs = AlDocCommentExtractor.extract(from: snapshot.lines)
            if let docText = (qualified.flatMap { rawDocs[$0] }) ?? rawDocs[word] {
                let hover = Hover(contents: MarkupContent(kind: .markdown, value: docText), range: nil)
                return encodeJSON(hover)
            }
        }
        return .null
    }

    func handleDefinition(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let params = try request.decode(TextDocumentPositionParams.self)
        let doc = try request.document()
        let snapshot = snapshot(for: doc)
        guard let sym = snapshot.lookupSymbol(at: params.position) else { return .null }
        return encodeJSON(Location(uri: sym.uri ?? doc.uri, range: sym.range))
    }

    func handleReferences(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let params = try request.decode(TextDocumentPositionParams.self)
        let doc = try request.document()
        let snap = snapshot(for: doc)
        guard let target = snap.word(at: params.position), !target.isEmpty else { return encodeJSON([Location]()) }
        return encodeJSON(findWordLocations(target, in: snap.lines, uri: doc.uri))
    }

    func handleRename(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        struct RenameParamsWire: Decodable {
            let textDocument: TextDocumentIdentifier
            let position: Position
            let newName: String
        }
        let params = try request.decode(RenameParamsWire.self)
        let doc = try request.document()
        let snap = snapshot(for: doc)
        guard let target = snap.word(at: params.position), !target.isEmpty else { return .null }
        let edits = findWordLocations(target, in: snap.lines, uri: doc.uri)
            .map {
                TextEdit(range: $0.range, newText: params.newName)
            }
        return encodeJSON(WorkspaceEdit(changes: [doc.uri: edits]))
    }

    private func findWordLocations(_ target: String, in lines: [String], uri: DocumentURI) -> [Location] {
        var locations: [Location] = []
        let needle = Array(target)
        for (lineIdx, line) in lines.enumerated() {
            let chars = Array(line)
            guard needle.count <= chars.count else { continue }
            var i = 0
            while i <= chars.count - needle.count {
                let beforeOk = i == 0 || !(chars[i - 1].isLetter || chars[i - 1].isNumber || chars[i - 1] == "_")
                let afterIdx = i + needle.count
                let afterOk =
                    afterIdx == chars.count
                    || !(chars[afterIdx].isLetter || chars[afterIdx].isNumber || chars[afterIdx] == "_")
                if beforeOk, afterOk, Array(chars[i ..< afterIdx]) == needle {
                    locations.append(
                        Location(
                            uri: uri,
                            range: AemiLSP.Range(
                                start: Position(line: lineIdx, character: i),
                                end: Position(line: lineIdx, character: afterIdx)
                            )
                        )
                    )
                    i = afterIdx
                } else {
                    i += 1
                }
            }
        }
        return locations
    }

    func handleSemanticTokens(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        struct SemanticTokensWire: Encodable { let data: [Int] }
        let doc = try request.document()
        return encodeJSON(SemanticTokensWire(data: AlSemanticTokens.encode(source: doc.text)))
    }

    func handleDocumentSymbols(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let doc = try request.document()
        let snapshot = AlDocumentIndex.analyze(doc)
        let items = snapshot.symbols.filter { $0.uri == nil }
            .map { sym in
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

    func handleCodeLens(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let doc = try request.document()
        let snapshot = AlDocumentIndex.analyze(doc)
        let lenses: [CodeLensWire] = snapshot.symbols.filter { $0.uri == nil }
            .compactMap { sym in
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

    func handleCompletion(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let params = try request.decode(TextDocumentPositionParams.self)
        let doc = try request.document()
        let snapshot = AlDocumentIndex.analyze(doc)
        var items: [CompletionItemWire] = []
        var seen: Set<String> = []

        if let owner = snapshot.dotCompletionOwner(at: params.position) {
            for sym in snapshot.symbols where sym.qualifiedName.hasPrefix("\(owner).") {
                if seen.insert(sym.name).inserted {
                    let md = sym.documentation ?? sym.proofBadge ?? sym.signature
                    items.append(
                        CompletionItemWire(
                            label: sym.name,
                            kind: 2,
                            detail: sym.signature,
                            documentation: MarkupContent(kind: .markdown, value: md)
                        )
                    )
                }
            }
            for entry in AlBuiltinDocs.members(of: owner) where seen.insert(entry.name).inserted {
                items.append(
                    CompletionItemWire(
                        label: entry.name,
                        kind: 2,
                        detail: entry.signature,
                        documentation: MarkupContent(kind: .markdown, value: entry.hoverMarkdown)
                    )
                )
            }
            return encodeJSON(items)
        }

        for sym in snapshot.symbols where seen.insert(sym.qualifiedName).inserted {
            let md = [sym.documentation, sym.proofBadge].compactMap { $0 }.joined(separator: "\n\n")
            items.append(
                CompletionItemWire(
                    label: sym.name,
                    kind: sym.kind == .struct ? 22 : 3,
                    detail: sym.signature,
                    documentation: MarkupContent(kind: .markdown, value: md.isEmpty ? sym.signature : md)
                )
            )
        }
        for entry in AlBuiltinDocs.allEntries where entry.owner == nil && seen.insert(entry.name).inserted {
            items.append(
                CompletionItemWire(
                    label: entry.name,
                    kind: 14,
                    detail: entry.signature,
                    documentation: MarkupContent(kind: .markdown, value: entry.hoverMarkdown)
                )
            )
        }
        return encodeJSON(items)
    }

    func handleSignatureHelp(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
        let params = try request.decode(TextDocumentPositionParams.self)
        let doc = try request.document()
        let snapshot = AlDocumentIndex.analyze(doc)
        guard let ctx = snapshot.callContext(at: params.position) else { return .null }

        if let sym = snapshot.symbols.first(where: { $0.qualifiedName == ctx.callee })
            ?? snapshot.symbols.first(where: { $0.name == ctx.callee })
        {
            let sig = SignatureInfoWire(
                label: sym.signature,
                documentation: sym.documentation.map { MarkupContent(kind: .markdown, value: $0) },
                parameters: sym.params.map { ParameterInfoWire(label: $0) }
            )
            return encodeJSON(
                SignatureHelpWire(
                    signatures: [sig],
                    activeSignature: 0,
                    activeParameter: min(ctx.activeParameter, max(0, sym.params.count - 1))
                )
            )
        }

        let shortName = ctx.callee.split(separator: ".").last.map(String.init) ?? ctx.callee
        if let entry = AlBuiltinDocs.lookup(shortName, qualified: ctx.callee) {
            let sig = SignatureInfoWire(
                label: entry.signature,
                documentation: MarkupContent(kind: .markdown, value: entry.summary),
                parameters: entry.params.map { ParameterInfoWire(label: $0) }
            )
            return encodeJSON(
                SignatureHelpWire(
                    signatures: [sig],
                    activeSignature: 0,
                    activeParameter: min(ctx.activeParameter, max(0, entry.params.count - 1))
                )
            )
        }
        return .null
    }

    func handleCodeAction(_ request: LanguageRequest) throws(LanguageServerError) -> JSONValue {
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

        if diag.message.contains("requires 'await'"), diag.range.start.line < lines.count {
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
            let stub = missing.map { "        case .\($0) { /* handle case */ }\n" }.joined()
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
}
