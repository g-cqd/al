internal import AlParse

extension Checker {
    /// Memory-safety passes that run after type checking: heap-buffer ownership per function, and the
    /// declaration rules (non-escapable spans, duplicate definitions).
    static func safetyDiagnostics(
        _ rawModule: ModuleFile,
        _ checkable: [(qualified: String, enclosing: String?, fn: FunctionDecl)],
        _ specializedStructs: [StructDecl],
        _ specializedFunctions: [FunctionDecl]
    ) -> [CheckDiagnostic] {
        var out: [CheckDiagnostic] = []
        for item in checkable where !item.fn.isNative && item.fn.genericParams.isEmpty {
            out.append(contentsOf: HeapOwnership.check(item.fn, qualifiedName: item.qualified))
        }
        out.append(
            contentsOf: DeclarationSafety.check(
                module: rawModule,
                specializedStructs: specializedStructs,
                specializedFunctions: specializedFunctions
            )
        )
        return out
    }
}
