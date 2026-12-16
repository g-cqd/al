public import AemiLSP
internal import AlCheck
internal import AlLint
internal import AlParse
internal import AlVerify

/// Analyzes an `AemiLSP.TextDocument` through `AlParse` -> `AlLint` -> `ModuleLoader` -> `AlCheck` -> `AlVerify`.
public enum AlDocumentIndex {
    /// Analyzes `document` through parse -> lint -> import -> check, optionally skipping FormalSAT verification
    /// (`includeVerify: false`) so interactive LSP edits publish fast diagnostics in `< 3 ms` while verification
    /// completes asynchronously on a cancellable background task.
    public static func analyze(_ document: TextDocument, includeVerify: Bool = true) -> AlDocumentSnapshot {
        let source = document.text
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var diagnostics: [Diagnostic] = []
        var symbols: [AlSymbolInfo] = []

        do {
            let parsed = try Parser.parse(source)
            for violation in AlLinter.lint(source: source, module: parsed) {
                diagnostics.append(
                    Diagnostic(
                        range: findRange(matching: violation.symbol ?? "", in: lines),
                        severity: .warning,
                        code: violation.rule,
                        source: "al-lint",
                        message: violation.message
                    )
                )
            }

            let filePath = document.uri.filePath
            let (mergedDocs, importedLocations) = collectImportedMetadata(
                parsed: parsed,
                localLines: lines,
                filePath: filePath
            )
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
                diagnostics.append(
                    Diagnostic(
                        range: findRange(matching: diag.functionName ?? "", in: lines),
                        severity: .error,
                        code: "al-check",
                        source: "al-check",
                        message: diag.message
                    )
                )
            }

            var receiptsByName: [String: FunctionProofReceipt] = [:]
            if includeVerify && checked.isValid {
                collectVerifyDiagnostics(checked, lines: lines, receipts: &receiptsByName, diagnostics: &diagnostics)
            }

            let ctx = SymbolBuildContext(
                lines: lines,
                docs: mergedDocs,
                imported: importedLocations,
                receipts: receiptsByName,
                inferredConstantTypes: Checker.constantTypes(module)
            )
            collectSymbols(from: module, ctx: ctx, into: &symbols)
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

    private static func collectImportedMetadata(
        parsed: ModuleFile,
        localLines: [String],
        filePath: String?
    ) -> (docs: [String: String], locations: [String: (uri: DocumentURI, lines: [String])]) {
        var mergedDocs = AlDocCommentExtractor.extract(from: localLines)
        var importedLocations: [String: (uri: DocumentURI, lines: [String])] = [:]
        for imported in ModuleLoader.loadImportedSources(parsed, filePath: filePath) {
            let impLines = imported.source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            let impURI = DocumentURI(filePath: imported.filePath)
            for (k, v) in AlDocCommentExtractor.extract(from: impLines) where mergedDocs[k] == nil {
                mergedDocs[k] = v
            }
            if let impMod = try? Parser.parse(imported.source) {
                for decl in impMod.declarations {
                    for symName in declarationNames(of: decl) {
                        importedLocations[symName] = (impURI, impLines)
                    }
                }
            }
        }
        return (mergedDocs, importedLocations)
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

    static func findDeclRange(keyword: String, name: String, in lines: [String]) -> AemiLSP.Range {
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

    static func findRange(matching symbol: String, in lines: [String]) -> AemiLSP.Range {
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
