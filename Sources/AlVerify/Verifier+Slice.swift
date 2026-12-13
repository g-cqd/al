/// Sound, equisatisfiable cone-of-influence SMT context slicer (`VerifiedSCION`, Dec 2026).
///
/// Drops unreferenced SSA definitional extensions `(declare-const v T)` + `(assert (= v rhs))`
/// while preserving all non-definitional preconditions/constraints and every transitive dependency.
extension Verifier {
    struct SlicedContext {
        let decls: [String]
        let assumptions: [String]
        let usesArrays: Bool
    }

    static func sliceContext(
        decls: [String],
        assumptions: [String],
        negatedFormula: String
    ) -> SlicedContext {
        var declBySym: [String: String] = [:]
        var declOrder: [String] = []
        for decl in decls {
            if let sym = extractDeclaredSymbol(decl) {
                declBySym[sym] = decl
                declOrder.append(sym)
            }
        }

        // Identify single-assignment definitional equations `(assert (= sym rhs))` for non-parameter SSA temporaries.
        var defCounts: [String: Int] = [:]
        var parsedDefs: [(idx: Int, sym: String, rhs: String)] = []
        for (idx, a) in assumptions.enumerated() {
            if let (sym, rhs) = extractSSADefinition(a), declBySym[sym] != nil, !sym.hasPrefix("p_") {
                defCounts[sym, default: 0] += 1
                parsedDefs.append((idx, sym, rhs))
            }
        }

        var defBySym: [String: (idx: Int, rhs: String)] = [:]
        var defIndices: Set<Int> = []
        for d in parsedDefs where defCounts[d.sym] == 1 {
            defBySym[d.sym] = (d.idx, d.rhs)
            defIndices.insert(d.idx)
        }

        // Seed reachability from the negated obligation AND all non-definitional (core) assumptions.
        var reachable: Set<String> = []
        var worklist: [String] = []
        func enqueueSymbols(in expr: String) {
            for tok in scanIdentifiers(in: expr) where declBySym[tok] != nil {
                if reachable.insert(tok).inserted {
                    worklist.append(tok)
                }
            }
        }

        enqueueSymbols(in: negatedFormula)
        for (idx, a) in assumptions.enumerated() where !defIndices.contains(idx) {
            enqueueSymbols(in: a)
        }

        var keptDefIndices: Set<Int> = []
        var cursor = 0
        while cursor < worklist.count {
            let sym = worklist[cursor]
            cursor += 1
            if let def = defBySym[sym] {
                keptDefIndices.insert(def.idx)
                enqueueSymbols(in: def.rhs)
            }
        }

        var keptDecls: [String] = []
        var needsArrays = false
        for sym in declOrder where reachable.contains(sym) {
            if let d = declBySym[sym] {
                keptDecls.append(d)
                if d.contains("(Array ") { needsArrays = true }
            }
        }

        var keptAssumptions: [String] = []
        for (idx, a) in assumptions.enumerated() where !defIndices.contains(idx) || keptDefIndices.contains(idx) {
            keptAssumptions.append(a)
            if a.contains("(Array ") { needsArrays = true }
        }
        if negatedFormula.contains("(Array ") { needsArrays = true }

        return SlicedContext(decls: keptDecls, assumptions: keptAssumptions, usesArrays: needsArrays)
    }

    private static func extractDeclaredSymbol(_ decl: String) -> String? {
        let prefix = "(declare-const "
        guard decl.hasPrefix(prefix) else { return nil }
        let rest = decl.dropFirst(prefix.count)
        guard let space = rest.firstIndex(of: " ") else { return nil }
        return String(rest[..<space])
    }

    private static func extractSSADefinition(_ assertion: String) -> (String, String)? {
        let prefix = "(assert (= "
        guard assertion.hasPrefix(prefix), assertion.hasSuffix("))") else { return nil }
        let inner = assertion.dropFirst(prefix.count).dropLast(2)
        guard let space = inner.firstIndex(of: " ") else { return nil }
        let sym = String(inner[..<space])
        guard !sym.isEmpty, !sym.hasPrefix("(") else { return nil }
        let rhs = String(inner[inner.index(after: space)...])
        return (sym, rhs)
    }

    static func scanIdentifiers(in expr: String) -> [String] {
        var out: [String] = []
        var current = ""
        for ch in expr {
            if ch.isLetter || ch.isNumber || ch == "_" || ch == "." {
                current.append(ch)
            } else if !current.isEmpty {
                out.append(current)
                current = ""
            }
        }
        if !current.isEmpty { out.append(current) }
        return out
    }
}
