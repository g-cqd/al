public import AlCheck
internal import AlParse

extension Finding {
    /// A type-checker diagnostic as a finding (`check` when the diagnostic has no rule id).
    public init(_ diag: CheckDiagnostic, file: String, in checked: CheckedModule) {
        let loc = checked.location(of: diag)
        self.init(
            ruleID: diag.code ?? "check",
            severity: .error,
            message: diag.message,
            file: file,
            line: loc?.line,
            column: loc?.column,
            symbol: diag.functionName
        )
    }
}

extension CheckedModule {
    public func findings(file: String) -> [Finding] {
        diagnostics.map { Finding($0, file: file, in: self) }
    }
}
