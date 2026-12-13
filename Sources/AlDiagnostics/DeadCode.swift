public import AlCheck
internal import AlParse

/// Unused-code analysis for one checked file.
///
/// Roots: `pub`/`package` declarations (the module's API), `main`, `native` functions (FFI boundary),
/// protocol requirements, every declaration of a `seam` module, and everything tests reach. From the
/// roots it follows the call edges the type checker resolved plus every other reference in a body
/// (function values, type names, enum cases and `case .x` patterns, `Type.member`). What is never
/// reached is reported once per dead group: a declaration only used by other dead code is listed in
/// the finding of its outermost dead user instead of getting its own.
public enum DeadCode {
    public static let ruleUnusedFunction = "unused-function"
    public static let ruleUnusedType = "unused-type"
    public static let ruleUnusedCase = "unused-enum-case"
    public static let ruleOnlyTests = "referenced-only-by-tests"

    public static func analyze(_ checked: CheckedModule, file: String) -> [Finding] {
        let module = checked.module
        let local = Array(module.declarations[min(module.localDeclStartIndex, module.declarations.count)...])
        var graph = ReferenceGraph(module: module, local: local)
        graph.addResolvedCalls(checked.semantics.directCallees)
        let productionRoots = graph.roots(includeTests: false)
        let liveInProduction = graph.reachable(from: productionRoots)
        let liveWithTests = graph.reachable(from: productionRoots.union(graph.testRoots))
        let unused = graph.deadGroups(live: liveWithTests)
        let testOnly = graph.deadGroups(live: liveInProduction)
        var findings: [Finding] = []
        for decl in graph.declarations {
            if let members = unused[decl.name] {
                findings.append(
                    finding(decl, members, rule: decl.unusedRule, text: "is never used", checked: checked, file: file)
                )
            } else if liveWithTests.contains(decl.name), let members = testOnly[decl.name] {
                findings.append(
                    finding(
                        decl,
                        members.filter { liveWithTests.contains($0) },
                        rule: ruleOnlyTests,
                        text: "is only used by tests",
                        checked: checked,
                        file: file
                    )
                )
            }
        }
        findings += unusedEnumCases(local, references: graph.allReferences, checked: checked, file: file)
        return findings
    }

    private static func finding(
        _ decl: ReferenceGraph.Node,
        _ members: [String],
        rule: String,
        text: String,
        checked: CheckedModule,
        file: String
    ) -> Finding {
        let loc = checked.location(of: CheckDiagnostic(message: "", functionName: decl.name))
        let names = members.map(ReferenceGraph.displayName).sorted()
        let others = names.isEmpty ? "" : " (nor is what only it uses: \(names.joined(separator: ", ")))"
        return Finding(
            ruleID: rule,
            severity: .warning,
            message: "\(decl.kind) '\(decl.displayName)' \(text)\(others)",
            file: file,
            line: loc?.line,
            column: loc?.column,
            symbol: decl.displayName
        )
    }

    private static func unusedEnumCases(
        _ local: [Decl],
        references: Set<String>,
        checked: CheckedModule,
        file: String
    ) -> [Finding] {
        var out: [Finding] = []
        for decl in local {
            guard case .enumDecl(let e) = decl, !e.isPublic, references.contains(e.name) else { continue }
            for c in e.cases where !references.contains("\(e.name).\(c.name)") && !references.contains(".\(c.name)") {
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
