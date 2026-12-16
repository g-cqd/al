internal import AlParse

extension Checker {
    /// Builds the semantic side table from the call edges the checker resolved, adding the edges of every
    /// test body (checked once here with full type checking, parameterized case inference, and `bool` return check).
    static func buildSemantics(
        _ module: ModuleFile,
        callEdges: [String: Set<String>],
        tables: ModuleTables,
        meta: inout ModuleMetadata
    ) -> (semantics: SemanticSideTable, testParamTypes: [Int: AlType], voidTestOrdinals: Set<Int>) {
        let info = testCallEdges(module: module, tables: tables, diagnostics: &meta.diagnostics)
        let semantics = SemanticSideTableBuilder.build(
            module: module,
            functionTypes: meta.fnSigs,
            resolvedCalls: callEdges,
            testCalls: info.callEdges
        )
        return (semantics, info.testParamTypes, info.voidTestOrdinals)
    }

    /// Name a test body is checked under. Tests may `reflect.declassify` (comparing a secret result is their job),
    /// loop without a `limit`, `await` / `async let` directly, and call actor-isolated functions without `await`.
    static let testFunctionName = "__al_test__"

    /// Test display name (`test` or `suite :: test`) → callee keys resolved in its body, plus inferred parameter
    /// types and void-test ordinals. Every diagnostic in a local test body is reported under `test <name>`.
    static func testCallEdges(
        module: ModuleFile,
        tables: ModuleTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> (callEdges: [String: Set<String>], testParamTypes: [Int: AlType], voidTestOrdinals: Set<Int>) {
        var out: [String: Set<String>] = [:]
        var state = TestCheckState()
        var testOrdinal = 0
        for (declIdx, decl) in module.declarations.enumerated() {
            let isLocal = declIdx >= module.localDeclStartIndex
            switch decl {
                case .testDecl(let t):
                    out[t.name] = checkAndCollectTest(
                        t,
                        suiteName: nil,
                        ordinal: testOrdinal,
                        isLocal: isLocal,
                        env: (module, tables),
                        state: &state
                    )
                    testOrdinal += 1
                case .suiteDecl(let s):
                    for t in s.tests {
                        out["\(s.name) :: \(t.name)"] = checkAndCollectTest(
                            t,
                            suiteName: s.name,
                            ordinal: testOrdinal,
                            isLocal: isLocal,
                            env: (module, tables),
                            state: &state
                        )
                        testOrdinal += 1
                    }
                default:
                    break
            }
        }
        diagnostics += state.diagnostics
        return (out, state.paramTypes, state.voidOrdinals)
    }
}
