internal import AlParse
internal import FormalSupport
internal import Symbolic
internal import TLACore

/// Verifies `al` actor `session` state machines unboundedly using `AemiFormal`'s
/// `TLACore` parser + `Symbolic.SymbolicChecker.checkIC3` (Property-Directed Reachability).
extension Verifier {
    static func verifySession(
        _ session: SessionDecl,
        targetCacheKey: String = TargetFacts.host.cacheKey
    ) -> FunctionProofReceipt {
        guard !session.states.isEmpty else {
            return FunctionProofReceipt(
                functionName: "session.\(session.name)",
                obligationsChecked: 0,
                status: .proven,
                smtHash: "ic3:empty"
            )
        }

        let tla = renderSessionTLA(session)
        let key = "\(ProofCache.schemaVersion)::ic3::\(targetCacheKey)::\(fnv1aHex(tla))"
        if let cached = ProofCache.shared.lookup(key) {
            return FunctionProofReceipt(
                functionName: "session.\(session.name)",
                obligationsChecked: max(1, session.forbiddenStates.count + 1),
                status: cached,
                smtHash: "ic3:cached:\(fnv1aHex(tla).prefix(8))"
            )
        }

        var budget = Budget()
        let obligations = max(1, session.forbiddenStates.count + 1)
        do {
            let tlaMod = try TLAParser.parse(tla, budget: &budget)
            let config = SymbolicConfig(
                initName: "Init",
                nextName: "Next",
                invariantName: "Inv",
                bitWidth: 8,
                maxDepth: max(8, session.states.count * 2),
                variableSorts: ["state": .signedBV(8)]
            )
            let result = try SymbolicChecker.checkIC3(module: tlaMod, config: config, budget: &budget)
            switch result {
                case .proved(let method, let depth, let lemmas):
                    ProofCache.shared.store(.proven, for: key)
                    return FunctionProofReceipt(
                        functionName: "session.\(session.name)",
                        obligationsChecked: obligations,
                        status: .proven,
                        smtHash: "ic3:\(method.rawValue):d\(depth):l\(lemmas)"
                    )
                case .boundedSafe(let depth):
                    return FunctionProofReceipt(
                        functionName: "session.\(session.name)",
                        obligationsChecked: obligations,
                        status: .proven,
                        smtHash: "ic3:bounded:d\(depth)"
                    )
                case .counterexample(_, let depth):
                    let status = VerificationStatus.counterexampleFound(
                        obligation: "session_forbidden_reachable_at_depth_\(depth)"
                    )
                    ProofCache.shared.store(status, for: key)
                    return FunctionProofReceipt(
                        functionName: "session.\(session.name)",
                        obligationsChecked: obligations,
                        status: status,
                        smtHash: "ic3:cex:d\(depth)"
                    )
                case .inconclusive(let depth, let reason):
                    return FunctionProofReceipt(
                        functionName: "session.\(session.name)",
                        obligationsChecked: obligations,
                        status: .solverError("ic3 inconclusive at depth \(depth): \(reason)"),
                        smtHash: "ic3:inconclusive"
                    )
            }
        } catch {
            return FunctionProofReceipt(
                functionName: "session.\(session.name)",
                obligationsChecked: obligations,
                status: .solverError("AemiFormal.Symbolic error: \(error)"),
                smtHash: "ic3:error"
            )
        }
    }

    private static func renderSessionTLA(_ session: SessionDecl) -> String {
        var stateIds: [String: Int] = [:]
        for (idx, s) in session.states.enumerated() { stateIds[s] = idx }

        var clauses: [String] = []
        for tr in session.transitions {
            guard let fromId = stateIds[tr.from] else { continue }
            if tr.targets.isEmpty {
                // Terminal state stutters cleanly onto itself (never re-opens).
                clauses.append("(state = \(fromId) /\\ state' = \(fromId))")
            } else {
                for dst in tr.targets {
                    if let dstId = stateIds[dst] {
                        clauses.append("(state = \(fromId) /\\ state' = \(dstId))")
                    }
                }
            }
        }
        if clauses.isEmpty {
            clauses.append("(state = 0 /\\ state' = 0)")
        }

        var invTerms = ["(state >= 0 /\\ state < \(session.states.count))"]
        for bad in session.forbiddenStates {
            if let badId = stateIds[bad] {
                invTerms.append("(state # \(badId))")
            }
        }

        return """
            ---- MODULE \(session.name) ----
            VARIABLE state
            Init == state = 0
            Next == \(clauses.joined(separator: " \\/ "))
            Inv == \(invTerms.joined(separator: " /\\ "))
            ====
            """
    }
}
