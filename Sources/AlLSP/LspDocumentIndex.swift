public import AemiLSP
internal import AlCheck
internal import AlLint
internal import AlParse
internal import AlVerify

/// Indexed symbol location & hover metadata for an analyzed `.al` source document.
public struct AlSymbolInfo: Sendable, Equatable {
    public let name: String
    public let qualifiedName: String
    public let kind: SymbolKind
    public let range: AemiLSP.Range
    public let signature: String
    public let proofBadge: String?

    public init(
        name: String,
        qualifiedName: String,
        kind: SymbolKind,
        range: AemiLSP.Range,
        signature: String,
        proofBadge: String?
    ) {
        self.name = name
        self.qualifiedName = qualifiedName
        self.kind = kind
        self.range = range
        self.signature = signature
        self.proofBadge = proofBadge
    }
}

/// Complete analysis snapshot of one open `.al` `AemiLSP.TextDocument`.
public struct AlDocumentSnapshot: Sendable {
    public let uri: DocumentURI
    public let lines: [String]
    public let diagnostics: [Diagnostic]
    public let symbols: [AlSymbolInfo]

    public func word(at position: Position) -> String? {
        guard position.line >= 0, position.line < lines.count else { return nil }
        let chars = Array(lines[position.line])
        guard !chars.isEmpty else { return nil }
        let pos = min(max(position.character, 0), chars.count - 1)
        func isWordChar(_ ch: Character) -> Bool { ch.isLetter || ch.isNumber || ch == "_" }
        var idx = pos
        if !isWordChar(chars[idx]), idx > 0, isWordChar(chars[idx - 1]) { idx -= 1 }
        guard isWordChar(chars[idx]) else { return nil }
        var start = idx
        while start > 0, isWordChar(chars[start - 1]) { start -= 1 }
        var end = idx + 1
        while end < chars.count, isWordChar(chars[end]) { end += 1 }
        return String(chars[start ..< end])
    }

    public func lookupSymbol(at position: Position) -> AlSymbolInfo? {
        guard let word = word(at: position) else { return nil }
        return symbols.first { $0.qualifiedName == word } ?? symbols.first { $0.name == word }
    }
}

/// Analyzes an `AemiLSP.TextDocument` through `AlParse` -> `AlLint` -> `AlCheck` -> `AlVerify` (`AemiFormal.FormalSAT`).
public enum AlDocumentIndex {
    public static func analyze(_ document: TextDocument) -> AlDocumentSnapshot {
        let source = document.text
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var diagnostics: [Diagnostic] = []
        var symbols: [AlSymbolInfo] = []

        do {
            let parsed = try Parser.parse(source)
            for violation in AlLinter.lint(source: source, module: parsed) {
                let range = findRange(matching: violation.symbol ?? "", in: lines)
                diagnostics.append(
                    Diagnostic(
                        range: range,
                        severity: .warning,
                        code: violation.rule,
                        source: "al-lint",
                        message: violation.message
                    )
                )
            }

            let filePath = document.uri.filePath
            let (module, importDiags) = ModuleLoader.resolveWithDiagnostics(parsed, filePath: filePath)
            for importDiag in importDiags {
                diagnostics.append(
                    Diagnostic(
                        range: findRange(matching: "use ", in: lines),
                        severity: .error,
                        code: "al-import",
                        source: "al-loader",
                        message: importDiag.message
                    )
                )
            }
            let checked = Checker.check(module)
            for diag in checked.diagnostics {
                let range = findRange(matching: diag.functionName ?? "", in: lines)
                diagnostics.append(
                    Diagnostic(range: range, severity: .error, source: "al-check", message: diag.message)
                )
            }

            let report = checked.isValid ? Verifier.verify(checked) : nil
            let receiptMap = Dictionary(
                uniqueKeysWithValues: (report?.receipts ?? []).map { ($0.functionName, $0) }
            )
            for receipt in report?.receipts ?? [] where receipt.status != .proven {
                let range = findRange(matching: receipt.functionName, in: lines)
                diagnostics.append(
                    Diagnostic(
                        range: range,
                        severity: .error,
                        source: "FormalSAT",
                        message: "verification failed for '\(receipt.functionName)': \(receipt.status)"
                    )
                )
            }

            collectSymbols(from: module, lines: lines, receipts: receiptMap, into: &symbols)
        } catch let err {
            let start = document.position(of: err.offset)
            let end = Position(line: start.line, character: start.character + 1)
            diagnostics.append(
                Diagnostic(
                    range: AemiLSP.Range(start: start, end: end),
                    severity: .error,
                    source: "al-parse",
                    message: err.message
                )
            )
        }

        return AlDocumentSnapshot(uri: document.uri, lines: lines, diagnostics: diagnostics, symbols: symbols)
    }

    private static func collectSymbols(
        from module: ModuleFile,
        lines: [String],
        receipts: [String: FunctionProofReceipt],
        into out: inout [AlSymbolInfo]
    ) {
        for decl in module.declarations {
            switch decl {
                case .function(let fn):
                    out.append(makeFnSymbol(fn, owner: nil, lines: lines, receipts: receipts))
                case .structDecl(let s):
                    let prefix = s.isLinear ? "linear struct" : "struct"
                    out.append(
                        AlSymbolInfo(
                            name: s.name,
                            qualifiedName: s.name,
                            kind: .struct,
                            range: findDeclRange(keyword: "struct", name: s.name, in: lines),
                            signature: "\(prefix) \(s.name)",
                            proofBadge: nil
                        )
                    )
                    for m in s.methods { out.append(makeFnSymbol(m, owner: s.name, lines: lines, receipts: receipts)) }
                case .enumDecl(let e):
                    out.append(
                        AlSymbolInfo(
                            name: e.name,
                            qualifiedName: e.name,
                            kind: .enum,
                            range: findDeclRange(keyword: "enum", name: e.name, in: lines),
                            signature: "enum \(e.name)",
                            proofBadge: nil
                        )
                    )
                    for m in e.methods { out.append(makeFnSymbol(m, owner: e.name, lines: lines, receipts: receipts)) }
                case .actorDecl(let a):
                    let prefix = a.isGlobal ? "global actor" : "actor"
                    out.append(
                        AlSymbolInfo(
                            name: a.name,
                            qualifiedName: a.name,
                            kind: .class,
                            range: findDeclRange(keyword: "actor", name: a.name, in: lines),
                            signature: "\(prefix) \(a.name)",
                            proofBadge: nil
                        )
                    )
                    for m in a.methods { out.append(makeFnSymbol(m, owner: a.name, lines: lines, receipts: receipts)) }
                case .protocolDecl(let p):
                    out.append(
                        AlSymbolInfo(
                            name: p.name,
                            qualifiedName: p.name,
                            kind: .interface,
                            range: findDeclRange(keyword: "protocol", name: p.name, in: lines),
                            signature: "protocol \(p.name)",
                            proofBadge: nil
                        )
                    )
                case .sessionDecl(let sess):
                    out.append(makeSessionSymbol(sess, lines: lines, receipts: receipts))
                case .extendDecl(let ext):
                    for m in ext.methods {
                        out.append(makeFnSymbol(m, owner: ext.targetTypeName, lines: lines, receipts: receipts))
                    }
                case .comptimeBlock, .testDecl, .suiteDecl:
                    break
            }
        }
    }

    private static func makeSessionSymbol(
        _ sess: SessionDecl,
        lines: [String],
        receipts: [String: FunctionProofReceipt]
    ) -> AlSymbolInfo {
        let key = "session.\(sess.name)"
        let badge: String? =
            if let rec = receipts[key] {
                rec.status == .proven
                    ? "AemiFormal IC3 PROVEN (\(rec.smtHash))"
                    : "AemiFormal IC3 COUNTEREXAMPLE (\(rec.status))"
            } else {
                nil
            }
        return AlSymbolInfo(
            name: sess.name,
            qualifiedName: key,
            kind: .interface,
            range: findDeclRange(keyword: "session", name: sess.name, in: lines),
            signature: "session \(sess.name) (\(sess.states.count) states)",
            proofBadge: badge
        )
    }

    private static func makeFnSymbol(
        _ fn: FunctionDecl,
        owner: String?,
        lines: [String],
        receipts: [String: FunctionProofReceipt]
    ) -> AlSymbolInfo {
        let qualified = owner.map { "\($0).\(fn.name)" } ?? fn.name
        let isoPrefix: String
        switch fn.isolation {
            case .inherited: isoPrefix = ""
            case .nonisolated: isoPrefix = "nonisolated "
            case .concurrent: isoPrefix = "concurrent "
            case .actor(let a): isoPrefix = "isolated(\(a)) "
        }
        let asyncPrefix = fn.isAsync ? "async " : ""
        let sig = "\(isoPrefix)\(asyncPrefix)fun \(qualified)(\(fn.params.map(\.name).joined(separator: ", ")))"

        var badge: String?
        if let rec = receipts[qualified] {
            switch rec.status {
                case .proven:
                    badge =
                        rec.obligationsChecked > 0
                        ? "FormalSAT PROVEN (\(rec.obligationsChecked) obligations, #\(rec.smtHash.prefix(8)))"
                        : "FormalSAT VERIFIED (\(rec.smtHash))"
                case .counterexampleFound(let ob):
                    badge = "FormalSAT COUNTEREXAMPLE (\(ob))"
                case .solverError(let err):
                    badge = "FormalSAT ERROR (\(err))"
            }
        }
        return AlSymbolInfo(
            name: fn.name,
            qualifiedName: qualified,
            kind: owner == nil ? .function : .method,
            range: findDeclRange(keyword: "fun", name: fn.name, in: lines),
            signature: sig,
            proofBadge: badge
        )
    }

    private static func findDeclRange(keyword: String, name: String, in lines: [String]) -> AemiLSP.Range {
        let needle = "\(keyword) \(name)"
        let backtickNeedle = "\(keyword) `\(name)`"
        for (idx, line) in lines.enumerated() {
            if let found = line.firstRange(of: needle) ?? line.firstRange(of: backtickNeedle) {
                let col = line.distance(from: line.startIndex, to: found.lowerBound)
                return AemiLSP.Range(
                    start: Position(line: idx, character: col),
                    end: Position(line: idx, character: col + needle.count)
                )
            }
        }
        return AemiLSP.Range(at: Position(line: 0, character: 0))
    }

    private static func findRange(matching symbol: String, in lines: [String]) -> AemiLSP.Range {
        let tail = symbol.split(separator: ".").last.map(String.init) ?? symbol
        guard !tail.isEmpty else { return AemiLSP.Range(at: Position(line: 0, character: 0)) }
        for (idx, line) in lines.enumerated() {
            if let found = line.firstRange(of: tail) {
                let col = line.distance(from: line.startIndex, to: found.lowerBound)
                return AemiLSP.Range(
                    start: Position(line: idx, character: col),
                    end: Position(line: idx, character: col + tail.count)
                )
            }
        }
        return AemiLSP.Range(at: Position(line: 0, character: 0))
    }
}
