public import AlCheck
public import AlParse
internal import CAlBootstrap

/// SAT dependency & capability constraint solver backed directly by FormalSAT-proven pure-`al`
/// `std/formal/sat.al` (`CAlBootstrap.al_sat_solve`). Zero `AemiFormal.FormalSAT` dependency!
///
/// Grounded in Tucker et al. (OPIUM, ICSE '07), Abate et al. (Mancoosi, ASE '12), and PubGrub:
/// encodes transitive package activation (`p => q`), safety-policy lattices (`policy >= min_policy`),
/// and effect capability grants (`effect in allow_effects`) into packed CNF clauses and extracts a minimal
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

    /// Packed literal in `std/formal/sat.al` encoding: 1-based variable `v`, positive `2*v`, negative `2*v + 1`.
    private static func packLit(variable zeroBasedVar: Int, isNegated: Bool) -> UInt32 {
        let v = UInt32(zeroBasedVar + 1)
        return (v << 1) | (isNegated ? 1 : 0)
    }

    /// Solves the transitive package + policy + capability constraint system via pure-`al` `al_sat_solve`.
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
        var baseClauses: [[UInt32]] = [[packLit(variable: rootVar, isNegated: false)]]
        for node in nodes {
            guard let pVar = varByName[node.name] else { continue }
            for depName in node.directDependencyNames {
                guard let qVar = varByName[depName] else { continue }
                baseClauses.append([
                    packLit(variable: pVar, isNegated: true),
                    packLit(variable: qVar, isNegated: false)
                ])
            }
        }

        // Policy & capability audit clauses per transitive node.
        var auditClauses: [(clause: [UInt32], reason: String)] = []
        for node in nodes {
            guard let qVar = varByName[node.name], let mod = parsedModules[node.name] else { continue }
            let importedMods = importedModulesByPackage[node.name] ?? []
            for spec in node.auditSpecs {
                for reason in CapabilityAudit.audit(module: mod, importedModules: importedMods, against: spec) {
                    auditClauses.append(([packLit(variable: qVar, isNegated: true)], reason))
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
        base: [[UInt32]],
        extra: [[UInt32]]
    ) -> Bool {
        var cnf: [UInt32] = []
        for clause in base {
            cnf.append(contentsOf: clause)
            cnf.append(0)
        }
        for clause in extra {
            cnf.append(contentsOf: clause)
            cnf.append(0)
        }
        if cnf.isEmpty { return true }
        var assign = [UInt8](repeating: 0, count: varCount + 1)
        var trail = [UInt32](repeating: 0, count: max(1, varCount))
        var dec = [UInt32](repeating: 0, count: max(1, varCount))
        var mark = [UInt32](repeating: 0, count: max(1, varCount))
        let budget = UInt32(max(10_000, varCount * 256))
        let cnfLen = cnf.count

        let verdict = cnf.withUnsafeMutableBufferPointer { cBuf in
            assign.withUnsafeMutableBufferPointer { aBuf in
                trail.withUnsafeMutableBufferPointer { tBuf in
                    dec.withUnsafeMutableBufferPointer { dBuf in
                        mark.withUnsafeMutableBufferPointer { mBuf in
                            al_sat_solve(
                                al_span_u32(ptr: cBuf.baseAddress, count: cBuf.count),
                                cnfLen,
                                varCount,
                                budget,
                                al_span_u8(ptr: aBuf.baseAddress, count: aBuf.count),
                                al_span_u32(ptr: tBuf.baseAddress, count: tBuf.count),
                                al_span_u32(ptr: dBuf.baseAddress, count: dBuf.count),
                                al_span_u32(ptr: mBuf.baseAddress, count: mBuf.count)
                            )
                        }
                    }
                }
            }
        }
        return verdict == 1
    }
}
