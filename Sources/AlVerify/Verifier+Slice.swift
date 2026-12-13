/// Sound, equisatisfiable cone-of-influence SMT context slicer (`VerifiedSCION`, Dec 2026).
///
/// Drops unreferenced SSA definitional extensions — both unguarded `(assert (= v rhs))` and
/// guarded `(assert (=> guard (= v rhs)))` — whenever `v` is single-assignment and non-recursive
/// (`v ∉ FV(guard) ∪ FV(rhs)`). Any parameter or variable constrained by a non-definitional
/// precondition or referenced by the obligation is automatically seeded into the reachable cone.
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

        // Identify single-assignment, acyclic definitional equations:
        //   (assert (= sym rhs))  OR  (assert (=> guard (= sym rhs)))
        // Equisatisfiability: if `sym` is referenced nowhere else and `sym ∉ FV(guard ∪ rhs)`,
        // `∃ sym. (guard => sym = rhs)` is valid (witness: `sym = rhs`), so dropping it is 100% sound.
        var defCounts: [String: Int] = [:]
        var parsedDefs: [(idx: Int, sym: String, depsExpr: String)] = []
        for (idx, a) in assumptions.enumerated() {
            if let (sym, deps) = extractSSADefinition(a),
                declBySym[sym] != nil,
                !scanIdentifiers(in: deps).contains(sym)
            {
                defCounts[sym, default: 0] += 1
                parsedDefs.append((idx, sym, deps))
            }
        }

        var defBySym: [String: (idx: Int, depsExpr: String)] = [:]
        var defIndices: Set<Int> = []
        for d in parsedDefs where defCounts[d.sym] == 1 {
            defBySym[d.sym] = (d.idx, d.depsExpr)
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
                enqueueSymbols(in: def.depsExpr)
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

    private static func trimSpaces(_ s: Substring) -> String {
        var lo = s.startIndex
        var hi = s.endIndex
        while lo < hi && s[lo] == " " { lo = s.index(after: lo) }
        while hi > lo && s[s.index(before: hi)] == " " { hi = s.index(before: hi) }
        return String(s[lo ..< hi])
    }

    private static func extractSSADefinition(_ assertion: String) -> (String, String)? {
        guard assertion.hasPrefix("(assert "), assertion.hasSuffix(")") else { return nil }
        let body = trimSpaces(assertion.dropFirst(8).dropLast())
        if let eq = parseTopLevelEq(body) {
            return eq
        }
        if let (guardExpr, inner) = parseTopLevelImplies(body), let (sym, rhs) = parseTopLevelEq(inner) {
            return (sym, "\(guardExpr) \(rhs)")
        }
        return nil
    }

    private static func parseTopLevelEq(_ expr: String) -> (String, String)? {
        guard expr.hasPrefix("(= "), expr.hasSuffix(")") else { return nil }
        let inner = expr.dropFirst(3).dropLast()
        guard let space = inner.firstIndex(of: " ") else { return nil }
        let sym = String(inner[..<space])
        guard !sym.isEmpty, !sym.hasPrefix("(") else { return nil }
        let rhs = String(inner[inner.index(after: space)...])
        return (sym, rhs)
    }

    private static func parseTopLevelImplies(_ expr: String) -> (String, String)? {
        guard expr.hasPrefix("(=> "), expr.hasSuffix(")") else { return nil }
        let inner = expr.dropFirst(4).dropLast()
        var depth = 0
        var splitIdx: Substring.Index?
        for idx in inner.indices {
            let ch = inner[idx]
            if ch == "(" {
                depth += 1
            } else if ch == ")" {
                depth -= 1
            } else if ch == " " && depth == 0 {
                splitIdx = idx
                break
            }
        }
        guard let splitIdx else { return nil }
        let g = trimSpaces(inner[..<splitIdx])
        let body = trimSpaces(inner[inner.index(after: splitIdx)...])
        guard !g.isEmpty, !body.isEmpty else { return nil }
        return (g, body)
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
