internal import AlParse

extension Checker {
    /// Memory-safety passes that run after type checking: heap-buffer ownership per function, and the
    /// declaration rules (non-escapable spans, duplicate definitions).
    static func safetyDiagnostics(
        _ rawModule: ModuleFile,
        _ isTrustedStdlib: Bool = false,
        _ checkable: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        _ specializedStructs: [StructDecl],
        _ specializedFunctions: [FunctionDecl]
    ) -> [CheckDiagnostic] {
        var out: [CheckDiagnostic] = []
        let views = viewReturningFunctions(rawModule, checkable)
        for item in checkable where !item.fn.isNative && item.fn.genericParams.isEmpty {
            out.append(contentsOf: HeapOwnership.check(item.fn, qualifiedName: item.qualified, viewReturning: views))
        }
        // Test bodies allocate and free buffers too; they get the same ownership rules.
        for test in localTests(rawModule) {
            let body = FunctionDecl(
                isAsync: test.isAsync,
                isThrows: test.isThrows,
                target: nil,
                name: testFunctionName,
                genericParams: [],
                params: [],
                returnType: .named(name: "bool", args: []),
                spec: nil,
                body: test.body
            )
            out.append(
                contentsOf: HeapOwnership.check(body, qualifiedName: "test \(test.name)", viewReturning: views)
            )
        }
        out.append(
            contentsOf: DeclarationSafety.check(
                module: rawModule,
                isTrustedStdlib: isTrustedStdlib || rawModule.isTrustedStdlib,
                specializedStructs: specializedStructs,
                specializedFunctions: specializedFunctions
            )
        )
        return out
    }

    /// Tests declared in this file (not in imported modules), standalone or in suites.
    static func localTests(_ module: ModuleFile) -> [TestDecl] {
        let start = min(module.localDeclStartIndex, module.declarations.count)
        return module.declarations[start...]
            .flatMap { decl -> [TestDecl] in
                switch decl {
                    case .testDecl(let t): return [t]
                    case .suiteDecl(let s): return s.tests
                    default: return []
                }
            }
    }

    /// Functions and methods whose declared result can hold a span: a `Span`, a `local struct`, or a type built
    /// from either. Their calls may return a view into their arguments.
    static func viewReturningFunctions(
        _ module: ModuleFile,
        _ checkable: [(qualified: String, enclosing: String?, fn: FunctionDecl)]
    ) -> Set<String> {
        var localStructs: Set<String> = []
        for decl in module.declarations {
            if case .structDecl(let s) = decl, s.isLocal { localStructs.insert(s.name) }
        }
        var out: Set<String> = []
        for item in checkable {
            if let ret = item.fn.returnType, DeclarationSafety.containsNonEscapable(ret, localStructs: localStructs) {
                out.insert(item.qualified)
            }
        }
        return out
    }
}
