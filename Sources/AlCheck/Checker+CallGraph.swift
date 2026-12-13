internal import AlParse

extension Checker {
    /// Builds the semantic side table from the call edges the checker resolved, adding the edges of every
    /// test body (type-checked here only to resolve its calls; its diagnostics are not reported).
    static func buildSemantics(
        module: ModuleFile,
        fnSigs: [String: FunctionSignature],
        callEdges: [String: Set<String>],
        tables: ModuleTables
    ) -> SemanticSideTable {
        SemanticSideTableBuilder.build(
            module: module,
            functionTypes: fnSigs,
            resolvedCalls: callEdges,
            testCalls: testCallEdges(module: module, tables: tables)
        )
    }

    /// Test display name (`test` or `suite :: test`) → callee keys resolved in its body.
    static func testCallEdges(module: ModuleFile, tables: ModuleTables) -> [String: Set<String>] {
        var out: [String: Set<String>] = [:]
        for decl in module.declarations {
            switch decl {
                case .testDecl(let t):
                    out[t.name] = testEdges(t, module: module, tables: tables)
                case .suiteDecl(let s):
                    for t in s.tests {
                        out["\(s.name) :: \(t.name)"] = testEdges(t, module: module, tables: tables)
                    }
                default:
                    break
            }
        }
        return out
    }

    private static func testEdges(_ test: TestDecl, module: ModuleFile, tables: ModuleTables) -> Set<String> {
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
            name: "__al_test__",
            genericParams: [],
            params: params,
            returnType: .named(name: "bool", args: []),
            spec: nil,
            body: test.body
        )
        var ctx = makeContext(fn: fn, qualifiedName: fn.name, enclosingType: nil, policy: module.policy, tables: tables)
        checkFunctionHeader(fn, module: module, ctx: &ctx)
        _ = checkBlock(fn.body, ctx: &ctx)
        return ctx.resolvedCallees
    }
}
