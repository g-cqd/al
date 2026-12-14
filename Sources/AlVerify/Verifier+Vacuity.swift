internal import FormalSAT
internal import FormalSupport

/// Vacuity checks. A verifier that assumes an unsatisfiable fact proves every later obligation, so each fact the
/// verifier takes on trust must be satisfiable where it is assumed: the function's own `requires`, and the
/// `ensures` of a trusted (native) callee at each call. A proven callee needs no check: its `ensures` holds for some
/// result wherever its `requires` holds, and the caller must prove that `requires`.
extension Verifier {
    /// A fact assumed at a call: satisfiable together with what was known before the call and the call's path.
    struct SatisfiabilityProbe {
        let callee: String
        let formula: String
        let guardFormula: String
        let assumptionCount: Int
    }

    /// The obligation name of the first vacuous assumption, if any. An undecided query (solver budget) is not
    /// reported.
    static func vacuityFailure(ctx: SMTContext, requiresEnd: Int, hasRequires: Bool) -> String? {
        if hasRequires {
            let atEntry = Array(ctx.assumptions.prefix(requiresEnd))
            if isUnsatisfiable(SlicedContext(decls: ctx.decls, assumptions: atEntry, usesArrays: ctx.usesArrays)) {
                return "requires_unsatisfiable"
            }
        }
        for probe in ctx.satisfiabilityProbes {
            let index = SliceIndex(decls: ctx.decls, assumptions: Array(ctx.assumptions.prefix(probe.assumptionCount)))
            let withContract = "(and \(probe.guardFormula) \(probe.formula))"
            guard isUnsatisfiable(index.slice(negatedFormula: withContract), asserting: withContract) else { continue }
            // Report only on a reachable path: a dead branch makes any assumption unsatisfiable.
            if !isUnsatisfiable(index.slice(negatedFormula: probe.guardFormula), asserting: probe.guardFormula) {
                return "contract_unsatisfiable_at_call(\(probe.callee))"
            }
        }
        return nil
    }

    private static func isUnsatisfiable(_ context: SlicedContext, asserting formula: String = "true") -> Bool {
        var script = context.usesArrays ? "(set-logic QF_ABV)\n" : "(set-logic QF_BV)\n"
        if !context.decls.isEmpty { script += context.decls.joined(separator: "\n") + "\n" }
        if !context.assumptions.isEmpty { script += context.assumptions.joined(separator: "\n") + "\n" }
        script += "(assert \(formula))\n(check-sat)\n"
        var budget = Budget()
        guard let results = try? SMTSolver.run(source: script, budget: &budget) else { return false }
        return results.first == .unsat
    }
}

extension Verifier.SMTContext {
    /// Assumes a trusted callee's `ensures` on the current path, recording a satisfiability probe for it.
    mutating func assumeTrustedContract(of callee: String, _ formulas: [String]) {
        guard !formulas.isEmpty else { return }
        let conjunction = formulas.count == 1 ? formulas[0] : "(and \(formulas.joined(separator: " ")))"
        let guardFormula = pathGuard.isEmpty ? "true" : "(and \(pathGuard.joined(separator: " ")) true)"
        satisfiabilityProbes.append(
            Verifier.SatisfiabilityProbe(
                callee: callee,
                formula: conjunction,
                guardFormula: guardFormula,
                assumptionCount: assumptions.count
            )
        )
        for formula in formulas { assume(formula) }
    }
}
