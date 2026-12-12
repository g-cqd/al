internal import AlCheck
internal import AlLint
internal import AlParse
internal import AlVerify
internal import Foundation

/// Indexed symbol location & hover metadata for an analyzed `.al` source file.
public struct LspSymbolInfo: Sendable, Equatable {
    public let name: String
    public let qualifiedName: String
    public let kind: Int  // LSP SymbolKind (5=Class/Struct, 6=Method, 10=Enum, 11=Interface/Protocol, 12=Function)
    public let line: Int
    public let character: Int
    public let signature: String
    public let proofBadge: String?

    public init(
        name: String,
        qualifiedName: String,
        kind: Int,
        line: Int,
        character: Int,
        signature: String,
        proofBadge: String?
    ) {
        self.name = name
        self.qualifiedName = qualifiedName
        self.kind = kind
        self.line = line
        self.character = character
        self.signature = signature
        self.proofBadge = proofBadge
    }
}

/// LSP diagnostic item (0-based line/character, LSP severity 1=Error, 2=Warning).
public struct LspDiagnosticItem: Sendable, Equatable {
    public let line: Int
    public let character: Int
    public let endCharacter: Int
    public let severity: Int
    public let source: String
    public let message: String

    public init(line: Int, character: Int, endCharacter: Int, severity: Int, source: String, message: String) {
        self.line = line
        self.character = character
        self.endCharacter = endCharacter
        self.severity = severity
        self.source = source
        self.message = message
    }
}

/// Complete analysis snapshot of one open `.al` document (diagnostics, symbols, hover cards, definitions).
public struct LspDocumentSnapshot: Sendable {
    public let uri: String
    public let source: String
    public let lines: [String]
    public let diagnostics: [LspDiagnosticItem]
    public let symbols: [LspSymbolInfo]

    public func wordAt(line: Int, character: Int) -> String? {
        guard line >= 0, line < lines.count else { return nil }
        let chars = Array(lines[line])
        guard !chars.isEmpty else { return nil }
        let pos = min(max(character, 0), chars.count - 1)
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

    public func lookupSymbol(atLine line: Int, character: Int) -> LspSymbolInfo? {
        guard let word = wordAt(line: line, character: character) else { return nil }
        return symbols.first { $0.qualifiedName == word } ?? symbols.first { $0.name == word }
    }
}

/// Analyzes an `.al` buffer through `AlParse` -> `AlCheck` -> `AlLint` -> `AlVerify` (`FormalSAT` + `ProofCache`).
public enum LspDocumentIndex {
    public static func analyze(uri: String, source: String) -> LspDocumentSnapshot {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var diagnostics: [LspDiagnosticItem] = []
        var symbols: [LspSymbolInfo] = []

        do {
            let module = try Parser.parse(source)
            for violation in AlLinter.lint(source: source, module: module) {
                let loc = findLine(matching: violation.symbol ?? "", in: lines)
                diagnostics.append(
                    LspDiagnosticItem(
                        line: loc.line,
                        character: loc.col,
                        endCharacter: loc.col + 1,
                        severity: 2,
                        source: "al-lint",
                        message: "[\(violation.rule)] \(violation.message)"
                    )
                )
            }

            let checked = Checker.check(module)
            for diag in checked.diagnostics {
                let loc = findLine(matching: diag.functionName ?? "", in: lines)
                diagnostics.append(
                    LspDiagnosticItem(
                        line: loc.line,
                        character: loc.col,
                        endCharacter: loc.col + 1,
                        severity: 1,
                        source: "al-check",
                        message: diag.message
                    )
                )
            }

            let report = checked.isValid ? Verifier.verify(checked) : nil
            let receiptMap = Dictionary(
                uniqueKeysWithValues: (report?.receipts ?? []).map { ($0.functionName, $0) }
            )
            for receipt in report?.receipts ?? [] where receipt.status != .proven {
                let loc = findLine(matching: receipt.functionName, in: lines)
                diagnostics.append(
                    LspDiagnosticItem(
                        line: loc.line,
                        character: loc.col,
                        endCharacter: loc.col + 1,
                        severity: 1,
                        source: "FormalSAT",
                        message: "verification failed for '\(receipt.functionName)': \(receipt.status)"
                    )
                )
            }

            collectSymbols(from: module, lines: lines, receipts: receiptMap, into: &symbols)
        } catch let err {
            let loc = offsetToLineCol(offset: err.offset, source: source)
            diagnostics.append(
                LspDiagnosticItem(
                    line: loc.line,
                    character: loc.col,
                    endCharacter: loc.col + 1,
                    severity: 1,
                    source: "al-parse",
                    message: err.message
                )
            )
        }

        return LspDocumentSnapshot(
            uri: uri,
            source: source,
            lines: lines,
            diagnostics: diagnostics,
            symbols: symbols
        )
    }

    private static func collectSymbols(
        from module: ModuleFile,
        lines: [String],
        receipts: [String: FunctionProofReceipt],
        into out: inout [LspSymbolInfo]
    ) {
        for decl in module.declarations {
            switch decl {
                case .function(let fn):
                    out.append(makeFnSymbol(fn, owner: nil, lines: lines, receipts: receipts))
                case .structDecl(let s):
                    let loc = findDeclLine(keyword: "struct", name: s.name, in: lines)
                    let prefix = s.isLinear ? "linear struct" : "struct"
                    out.append(
                        LspSymbolInfo(
                            name: s.name,
                            qualifiedName: s.name,
                            kind: 23,
                            line: loc.line,
                            character: loc.col,
                            signature: "\(prefix) \(s.name)",
                            proofBadge: nil
                        )
                    )
                    for m in s.methods { out.append(makeFnSymbol(m, owner: s.name, lines: lines, receipts: receipts)) }
                case .enumDecl(let e):
                    let loc = findDeclLine(keyword: "enum", name: e.name, in: lines)
                    out.append(
                        LspSymbolInfo(
                            name: e.name,
                            qualifiedName: e.name,
                            kind: 10,
                            line: loc.line,
                            character: loc.col,
                            signature: "enum \(e.name)",
                            proofBadge: nil
                        )
                    )
                    for m in e.methods { out.append(makeFnSymbol(m, owner: e.name, lines: lines, receipts: receipts)) }
                case .actorDecl(let a):
                    let loc = findDeclLine(keyword: "actor", name: a.name, in: lines)
                    let prefix = a.isGlobal ? "global actor" : "actor"
                    out.append(
                        LspSymbolInfo(
                            name: a.name,
                            qualifiedName: a.name,
                            kind: 5,
                            line: loc.line,
                            character: loc.col,
                            signature: "\(prefix) \(a.name)",
                            proofBadge: nil
                        )
                    )
                    for m in a.methods { out.append(makeFnSymbol(m, owner: a.name, lines: lines, receipts: receipts)) }
                case .protocolDecl(let p):
                    let loc = findDeclLine(keyword: "protocol", name: p.name, in: lines)
                    out.append(
                        LspSymbolInfo(
                            name: p.name,
                            qualifiedName: p.name,
                            kind: 11,
                            line: loc.line,
                            character: loc.col,
                            signature: "protocol \(p.name)",
                            proofBadge: nil
                        )
                    )
                case .extendDecl(let ext):
                    for m in ext.methods {
                        out.append(makeFnSymbol(m, owner: ext.targetTypeName, lines: lines, receipts: receipts))
                    }
                case .comptimeBlock, .testDecl, .suiteDecl:
                    break
            }
        }
    }

    private static func makeFnSymbol(
        _ fn: FunctionDecl,
        owner: String?,
        lines: [String],
        receipts: [String: FunctionProofReceipt]
    ) -> LspSymbolInfo {
        let qualified = owner.map { "\($0).\(fn.name)" } ?? fn.name
        let loc = findDeclLine(keyword: "fun", name: fn.name, in: lines)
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
        return LspSymbolInfo(
            name: fn.name,
            qualifiedName: qualified,
            kind: owner == nil ? 12 : 6,
            line: loc.line,
            character: loc.col,
            signature: sig,
            proofBadge: badge
        )
    }

    private static func findDeclLine(keyword: String, name: String, in lines: [String]) -> (line: Int, col: Int) {
        let needle = "\(keyword) \(name)"
        let backtickNeedle = "\(keyword) `\(name)`"
        for (idx, line) in lines.enumerated() {
            if let range = line.range(of: needle) ?? line.range(of: backtickNeedle) {
                return (idx, line.distance(from: line.startIndex, to: range.lowerBound))
            }
        }
        return (0, 0)
    }

    private static func findLine(matching symbol: String, in lines: [String]) -> (line: Int, col: Int) {
        let tail = symbol.split(separator: ".").last.map(String.init) ?? symbol
        guard !tail.isEmpty else { return (0, 0) }
        for (idx, line) in lines.enumerated() {
            if let range = line.range(of: tail) {
                return (idx, line.distance(from: line.startIndex, to: range.lowerBound))
            }
        }
        return (0, 0)
    }

    private static func offsetToLineCol(offset: Int, source: String) -> (line: Int, col: Int) {
        var line = 0
        var col = 0
        for (idx, byte) in source.utf8.enumerated() {
            if idx >= offset { break }
            if byte == 0x0A {
                line += 1
                col = 0
            } else {
                col += 1
            }
        }
        return (line, col)
    }
}
