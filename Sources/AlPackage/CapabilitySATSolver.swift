public import AlCheck
public import AlParse
internal import FormalSAT
internal import FormalSupport

/// SAT / CDCL dependency & capability constraint solver backed directly by `AemiFormal.FormalSAT.CDCLSolver`.
///
/// Grounded in Tucker et al. (OPIUM, ICSE '07), Abate et al. (Mancoosi, ASE '12), and PubGrub:
/// encodes transitive package activation (`p => q`), safety-policy lattices (`policy >= min_policy`),
/// and effect capability grants (`effect in allow_effects`) into CNF clauses and extracts a minimal
/// unsatisfiable conflict explanation when constraints conflict.
public enum CapabilitySATSolver {
    public struct Constraint: Sendable, Equatable {
        public let clauses: [[Int]]
        public let explanation: String
    }

    public struct SolveOutcome: Sendable, Equatable {
        public let isSatisfiable: Bool
        public let minimalConflicts: [String]
    }

    /// Solves the transitive package + policy + capability constraint system with `CDCLSolver`.
    /// When UNSAT, shrinks active constraints into a minimal unsatisfiable subset (MUS) of explanations.
    public static func verify(
        nodes: [ResolvedPackageNode],
        parsedModules: [String: ModuleFile],
        importedModulesByPackage: [String: [ModuleLoader.ImportedModule]] = [:]
    ) -> SolveOutcome {
        guard let root = nodes.last else { return SolveOutcome(isSatisfiable: true, minimalConflicts: []) }
        let varByName = Dictionary(uniqueKeysWithValues: nodes.enumerated().map { ($1.name, $0) })
        guard let rootVar = varByName[root.name] else {
            return SolveOutcome(isSatisfiable: true, minimalConflicts: [])
        }

        // Structural activation clauses: root is active, and active p implies active dependency q.
        var baseClauses: [[SATLiteral]] = [[SATLiteral(variable: rootVar, isNegated: false)]]
        for node in nodes {
            guard let pVar = varByName[node.name] else { continue }
            for depName in node.directDependencyNames {
                guard let qVar = varByName[depName] else { continue }
                baseClauses.append([
                    SATLiteral(variable: pVar, isNegated: true),
                    SATLiteral(variable: qVar, isNegated: false)
                ])
            }
        }

        // Policy & capability audit clauses per transitive node.
        var auditClauses: [(clause: [SATLiteral], reason: String)] = []
        for node in nodes {
            guard let qVar = varByName[node.name], let mod = parsedModules[node.name] else { continue }
            let importedMods = importedModulesByPackage[node.name] ?? []
            for spec in node.auditSpecs {
                for reason in CapabilityAudit.audit(module: mod, importedModules: importedMods, against: spec) {
                    auditClauses.append(([SATLiteral(variable: qVar, isNegated: true)], reason))
                }
            }
        }

        let varCount = nodes.count
        if isSatisfiable(varCount: varCount, base: baseClauses, extra: auditClauses.map(\.clause)) {
            return SolveOutcome(isSatisfiable: true, minimalConflicts: [])
        }

        // Deletion-based MUS extraction: keep every constraint whose removal makes the instance SAT
        // (or all violating constraints when multiple independent conflicts exist).
        var minimal: [String] = []
        var seen: Set<String> = []
        for idx in auditClauses.indices {
            let single = [auditClauses[idx].clause]
            if !isSatisfiable(varCount: varCount, base: baseClauses, extra: single) {
                if seen.insert(auditClauses[idx].reason).inserted {
                    minimal.append(auditClauses[idx].reason)
                }
            }
        }
        if minimal.isEmpty {
            minimal = Array(Set(auditClauses.map(\.reason))).sorted()
        }
        return SolveOutcome(isSatisfiable: false, minimalConflicts: minimal)
    }

    private static func isSatisfiable(
        varCount: Int,
        base: [[SATLiteral]],
        extra: [[SATLiteral]]
    ) -> Bool {
        var solver = CDCLSolver(recordProof: false)
        for _ in 0 ..< varCount { _ = solver.newVariable() }
        for clause in base where !solver.addClause(clause) { return false }
        for clause in extra where !solver.addClause(clause) { return false }
        var budget = Budget(maxSteps: max(10_000, varCount * 256))
        guard let result = try? solver.solve(budget: &budget) else { return false }
        if case .sat = result { return true }
        return false
    }
}
