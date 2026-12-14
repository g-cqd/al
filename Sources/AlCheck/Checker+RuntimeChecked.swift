public import AlParse

extension Checker {
    /// Functions that keep runtime bounds and overflow checks in modules below `proven`: every function of a `draft`
    /// module (the verifier skips them), those without a `spec`,
    /// an I/O entry point (`main` with an `io` effect), and any function declaring `effects unsafe` (a manual
    /// safety argument, not a proof). The verifier reports them as runtime-checked, never as proven, and the
    /// code generators emit their checks; both read this one predicate so they cannot disagree.
    public static func keepsRuntimeChecks(_ fn: FunctionDecl, policy: SafetyPolicy) -> Bool {
        guard policy < .proven else { return false }
        if policy == .draft { return true }  // draft modules are not verified at all
        guard let spec = fn.spec else { return true }  // no contract: nothing was proven
        let effects = spec.effects
        if effects.contains(.unsafe) { return true }
        let hasIo = effects.contains {
            if case .io = $0 { return true }
            return false
        }
        return fn.name == "main" && hasIo
    }
}
