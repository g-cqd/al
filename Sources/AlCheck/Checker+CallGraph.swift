internal import AlParse

extension Checker {
    /// Builds the semantic side table from the call edges the checker resolved, adding the edges of every
    /// test body (type-checked here only to resolve its calls; its diagnostics are not reported).
    static func buildSemantics(
        _ module: ModuleFile,
        callEdges: [String: Set<String>],
        tables: ModuleTables,
        meta: inout ModuleMetadata
    ) -> SemanticSideTable {
        let testCalls = testCallEdges(module: module, tables: tables, diagnostics: &meta.diagnostics)
        return SemanticSideTableBuilder.build(
            module: module,
            functionTypes: meta.fnSigs,
            resolvedCalls: callEdges,
            testCalls: testCalls
        )
    }

    /// Name a test body is checked under. Tests may `reflect.declassify` (comparing a secret result is their job),
    /// loop without a `limit`, and call actor-isolated functions without `await`.
    static let testFunctionName = "__al_test__"

    /// Test display name (`test` or `suite :: test`) → callee keys resolved in its body. Every diagnostic in a test
    /// body is reported under `test <name>`.
    static func testCallEdges(
        module: ModuleFile,
        tables: ModuleTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> [String: Set<String>] {
        var out: [String: Set<String>] = [:]
        for decl in module.declarations {
            switch decl {
                case .testDecl(let t):
                    out[t.name] = testEdges(t, module: module, tables: tables, diagnostics: &diagnostics)
                case .suiteDecl(let s):
                    for t in s.tests {
                        out["\(s.name) :: \(t.name)"] = testEdges(
                            t,
                            module: module,
                            tables: tables,
                            diagnostics: &diagnostics
                        )
                    }
                default:
                    break
            }
        }
        return out
    }

    private static func testEdges(
        _ test: TestDecl,
        module: ModuleFile,
        tables: ModuleTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> Set<String> {
        let params =
            test.paramName.map {
                [
                    ParamDecl(
                        externalLabel: "_",
                        name: $0,
                        mode: .borrow,
                        type: .named(name: "i64", args: []),
                        defaultValue: nil
                    )
                ]
            } ?? []
        let fn = FunctionDecl(
            isAsync: test.isAsync,
            isThrows: test.isThrows,
            target: nil,
            name: testFunctionName,
            genericParams: [],
            params: params,
            returnType: .named(name: "bool", args: []),
            spec: nil,
            body: test.body
        )
        var ctx = makeContext(fn: fn, qualifiedName: fn.name, enclosingType: nil, policy: module.policy, tables: tables)
        checkFunctionHeader(fn, module: module, ctx: &ctx)
        // The test runner drives each test: it may loop without a `limit` (a hang is a failing test, bounded by
        // the runner) and call actor-isolated code synchronously (the harness serializes tests).
        ctx.allowsDiv = true
        _ = checkBlock(fn.body, ctx: &ctx)
        diagnostics += ctx.diagnostics
            .map { CheckDiagnostic(message: $0.message, functionName: "test \(test.name)", code: $0.code) }
        return ctx.resolvedCallees
    }
}
