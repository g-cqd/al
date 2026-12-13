public import AlCheck
internal import AlParse

extension DeadCode {
    public static let ruleUnusedImport = "unused-import"

    public struct CheckedFile {
        public let file: String
        public let checked: CheckedModule

        public init(file: String, checked: CheckedModule) {
            self.file = file
            self.checked = checked
        }
    }

    /// Multi-file cross-module dead-code analysis powered by ONE unified CSR graph through
    /// pure-`al` `al_dead_leveled_reach` and `al_dead_group_roots`.
    ///
    /// - When `libraryPublicRoots` is `true` (default, library mode), `pub`/`package` symbols are roots
    ///   while `internal`/`private` helpers are traced across the whole corpus.
    /// - When `libraryPublicRoots` is `false` (application mode), only `main`, `native`, `seam`, and
    ///   test roots anchor reachability, exposing unused `pub` APIs across the package!
    public static func analyzeCorpus(
        _ files: [CheckedFile],
        includeDeadStores: Bool = false,
        libraryPublicRoots: Bool = true
    ) -> [Finding] {
        guard !files.isEmpty else { return [] }
        if files.count == 1, libraryPublicRoots {
            return analyze(files[0].checked, file: files[0].file, includeDeadStores: includeDeadStores)
        }
        var graph = ReferenceGraph()
        var byFile: [String: CheckedModule] = [:]
        var localsByFile: [String: [Decl]] = [:]
        for entry in files {
            let mod = entry.checked.module
            let local = Array(mod.declarations[min(mod.localDeclStartIndex, mod.declarations.count)...])
            byFile[entry.file] = entry.checked
            localsByFile[entry.file] = local
            graph.addModule(module: mod, local: local, file: entry.file, publicIsRoot: libraryPublicRoots)
            graph.addResolvedCalls(entry.checked.semantics.directCallees)
        }

        let analysis = graph.analyzeViaPureAl()
        var findings: [Finding] = []
        for decl in graph.declarations {
            guard let checked = byFile[decl.file] else { continue }
            if let members = analysis.unusedGroups[decl.name] {
                findings.append(
                    corpusFinding(decl, members, rule: decl.unusedRule, text: "is never used", checked: checked)
                )
            } else if analysis.liveWithTests.contains(decl.name),
                let members = analysis.testOnlyGroups[decl.name]
            {
                findings.append(
                    corpusFinding(
                        decl,
                        members.filter { analysis.liveWithTests.contains($0) },
                        rule: ruleOnlyTests,
                        text: "is only used by tests",
                        checked: checked
                    )
                )
            }
        }
        for entry in files {
            let local = localsByFile[entry.file] ?? []
            findings += corpusUnusedEnumCases(
                local,
                references: graph.allReferences,
                checked: entry.checked,
                file: entry.file
            )
            if includeDeadStores {
                findings += Obligations.analyzeDeadStores(entry.checked, file: entry.file)
            }
        }
        return findings
    }

    private static func corpusFinding(
        _ decl: ReferenceGraph.Node,
        _ members: [String],
        rule: String,
        text: String,
        checked: CheckedModule
    ) -> Finding {
        let loc = checked.location(of: CheckDiagnostic(message: "", functionName: decl.name))
        let names = members.map(ReferenceGraph.displayName).sorted()
        let others = names.isEmpty ? "" : " (nor is what only it uses: \(names.joined(separator: ", ")))"
        return Finding(
            ruleID: rule,
            severity: .warning,
            message: "\(decl.kind) '\(decl.displayName)' \(text)\(others)",
            file: decl.file,
            line: loc?.line,
            column: loc?.column,
            symbol: decl.displayName
        )
    }

    private static func corpusUnusedEnumCases(
        _ local: [Decl],
        references: Set<String>,
        checked: CheckedModule,
        file: String
    ) -> [Finding] {
        var out: [Finding] = []
        for decl in local {
            guard case .enumDecl(let e) = decl, !e.isPublic, references.contains(e.name) else { continue }
            for c in e.cases
            where !references.contains("\(e.name).\(c.name)") && !references.contains(".\(c.name)") {
                let loc = checked.location(of: CheckDiagnostic(message: "", functionName: e.name))
                out.append(
                    Finding(
                        ruleID: ruleUnusedCase,
                        severity: .warning,
                        message: "enum case '\(e.name).\(c.name)' is never constructed or matched",
                        file: file,
                        line: loc?.line,
                        column: loc?.column,
                        symbol: "\(e.name).\(c.name)"
                    )
                )
            }
        }
        return out
    }
}
