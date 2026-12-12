public import AemiLSP
internal import AlCheck
internal import AlLint
internal import AlParse
internal import AlVerify

/// Analyzes an `AemiLSP.TextDocument` through `AlParse` -> `AlLint` -> `AlCheck` -> `AlVerify`.
public enum AlDocumentIndex {
    public static func analyze(_ document: TextDocument) -> AlDocumentSnapshot {
        let source = document.text
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let docComments = AlDocCommentExtractor.extract(from: lines)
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
                    Diagnostic(
                        range: range,
                        severity: .error,
                        code: "al-check",
                        source: "al-check",
                        message: diag.message
                    )
                )
            }

            var receiptsByName: [String: FunctionProofReceipt] = [:]
            if checked.isValid {
                collectVerifyDiagnostics(checked, lines: lines, receipts: &receiptsByName, diagnostics: &diagnostics)
            }

            collectSymbols(
                from: module,
                lines: lines,
                docComments: docComments,
                receipts: receiptsByName,
                into: &symbols
            )
        } catch {
            diagnostics.append(
                Diagnostic(
                    range: AemiLSP.Range(at: Position(line: 0, character: 0)),
                    severity: .error,
                    code: "al-parse",
                    source: "al-parse",
                    message: "\(error)"
                )
            )
        }

        return AlDocumentSnapshot(uri: document.uri, lines: lines, diagnostics: diagnostics, symbols: symbols)
    }

    private static func collectVerifyDiagnostics(
        _ checked: CheckedModule,
        lines: [String],
        receipts: inout [String: FunctionProofReceipt],
        diagnostics: inout [Diagnostic]
    ) {
        let report = Verifier.verify(checked)
        for receipt in report.receipts {
            receipts[receipt.functionName] = receipt
            if case .counterexampleFound(let obligation) = receipt.status {
                diagnostics.append(
                    Diagnostic(
                        range: findRange(matching: receipt.functionName, in: lines),
                        severity: .error,
                        code: obligation,
                        source: "al-verify",
                        message: "FormalSAT counterexample for '\(obligation)' in '\(receipt.functionName)'"
                    )
                )
            } else if case .solverError(let msg) = receipt.status {
                diagnostics.append(
                    Diagnostic(
                        range: findRange(matching: receipt.functionName, in: lines),
                        severity: .warning,
                        code: "solver-error",
                        source: "al-verify",
                        message: msg
                    )
                )
            }
        }
    }

    private static func collectSymbols(
        from module: ModuleFile,
        lines: [String],
        docComments: [String: String],
        receipts: [String: FunctionProofReceipt],
        into out: inout [AlSymbolInfo]
    ) {
        for decl in module.declarations {
            collectDeclSymbols(decl, lines: lines, docs: docComments, receipts: receipts, into: &out)
        }
    }

    private static func collectDeclSymbols(
        _ decl: Decl,
        lines: [String],
        docs: [String: String],
        receipts: [String: FunctionProofReceipt],
        into out: inout [AlSymbolInfo]
    ) {
        switch decl {
            case .function(let fn):
                out.append(makeFnSymbol(fn, owner: nil, lines: lines, docs: docs, receipts: receipts))
            case .structDecl(let s):
                out.append(
                    makeTypeSymbol(
                        name: s.name,
                        keyword: "struct",
                        signature: "\(s.isLinear ? "linear struct" : "struct") \(s.name)",
                        kind: .struct,
                        lines: lines,
                        docs: docs
                    )
                )
                for m in s.methods {
                    out.append(makeFnSymbol(m, owner: s.name, lines: lines, docs: docs, receipts: receipts))
                }
            case .enumDecl(let e):
                out.append(
                    makeTypeSymbol(
                        name: e.name,
                        keyword: "enum",
                        signature: "enum \(e.name)",
                        kind: .enum,
                        lines: lines,
                        docs: docs
                    )
                )
                for m in e.methods {
                    out.append(makeFnSymbol(m, owner: e.name, lines: lines, docs: docs, receipts: receipts))
                }
            case .actorDecl(let a):
                let prefix = a.isGlobal ? "global actor" : "actor"
                out.append(
                    makeTypeSymbol(
                        name: a.name,
                        keyword: "actor",
                        signature: "\(prefix) \(a.name)",
                        kind: .class,
                        lines: lines,
                        docs: docs
                    )
                )
                for m in a.methods {
                    out.append(makeFnSymbol(m, owner: a.name, lines: lines, docs: docs, receipts: receipts))
                }
            case .protocolDecl(let p):
                out.append(
                    makeTypeSymbol(
                        name: p.name,
                        keyword: "protocol",
                        signature: "protocol \(p.name)",
                        kind: .interface,
                        lines: lines,
                        docs: docs
                    )
                )
            case .sessionDecl(let sess):
                out.append(makeSessionSymbol(sess, lines: lines, docs: docs, receipts: receipts))
            case .extendDecl(let ext):
                for m in ext.methods {
                    out.append(makeFnSymbol(m, owner: ext.targetTypeName, lines: lines, docs: docs, receipts: receipts))
                }
            case .comptimeBlock, .testDecl, .suiteDecl:
                break
        }
    }

    private static func makeTypeSymbol(
        name: String,
        keyword: String,
        signature: String,
        kind: SymbolKind,
        lines: [String],
        docs: [String: String]
    ) -> AlSymbolInfo {
        AlSymbolInfo(
            name: name,
            qualifiedName: name,
            kind: kind,
            range: findDeclRange(keyword: keyword, name: name, in: lines),
            signature: signature,
            proofBadge: nil,
            documentation: docs[name]
        )
    }

    private static func makeSessionSymbol(
        _ sess: SessionDecl,
        lines: [String],
        docs: [String: String],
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
            proofBadge: badge,
            documentation: docs[sess.name]
        )
    }

    private static func makeFnSymbol(
        _ fn: FunctionDecl,
        owner: String?,
        lines: [String],
        docs: [String: String],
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
        let paramStrings = fn.params.map { param in
            let modePrefix = param.mode == .mut ? "mut " : ""
            return "\(modePrefix)\(param.name): \(param.type)"
        }
        let sig = "\(isoPrefix)\(asyncPrefix)fun \(qualified)(\(paramStrings.joined(separator: ", ")))"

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
            proofBadge: badge,
            documentation: docs[qualified] ?? docs[fn.name],
            params: paramStrings
        )
    }
}

extension AlDocumentIndex {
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
