internal import Foundation

/// Equisatisfiable constant-divisor & constant-multiplier strength reduction for QF_BV:
/// - **Power-of-2 constant `bvmul` (`K = 2^s`):** exact bit-wiring `(bvshl X s)` (zero adders!).
/// - **Power-of-2 constant `bvudiv`/`bvurem` (`K = 2^s`):** exact bit-wiring (`bvlshr X s` / `bvand X (K-1)`).
/// - **General constant `bvudiv`/`bvurem` (`K >= 2`):** replaces 64-bit restoring divider (~60k CNF clauses)
///   with the exact 4-clause Euclidean Division characterization:
///     `r <_u K  ∧  q <=_u floor((2^W - 1) / K)  ∧  (q * K) <=_u X  ∧  X = (q * K) + r`
///   which has a UNIQUE solution `(q, r) = (X /_u K, X %_u K)` for EVERY `X ∈ [0, 2^W - 1]`.
///   (Kept strictly to power-of-2 shifts + Euclidean div/mod; general `bvmul` expansion regressed
///   CDCL decision heuristics on linear equalities like `4*i = 3*o`, so `bvmul` is left to FormalSAT's
///   native Booth/Wallace multiplier except for `K = 0, 1, 2^s`.)
extension Verifier {
    private struct DivRewriteState {
        let qPrefix: String
        let rPrefix: String
        var extraDecls: [String] = []
        var extraAssumptions: [String] = []
        var cache: [String: (q: String, r: String)] = [:]
        var nextID: Int = 0

        mutating func pair(for dividend: String, divisor k: UInt64, width w: Int) -> (q: String, r: String) {
            let key = "\(w)|\(k)|\(dividend)"
            if let existing = cache[key] { return existing }
            let id = nextID
            nextID += 1
            let q = "\(qPrefix)\(id)"
            let r = "\(rPrefix)\(id)"
            let wMask = AbstractBV.widthMask(w)
            let maxQ = wMask / k
            let kLit = "(_ bv\(k) \(w))"
            let maxQLit = "(_ bv\(maxQ) \(w))"
            let prod = "(bvmul \(q) \(kLit))"
            extraDecls.append("(declare-const \(q) (_ BitVec \(w)))")
            extraDecls.append("(declare-const \(r) (_ BitVec \(w)))")
            extraAssumptions.append(
                "(assert (and (bvult \(r) \(kLit)) (bvule \(q) \(maxQLit)) (bvule \(prod) \(dividend)) (= \(dividend) (bvadd \(prod) \(r)))))"
            )
            cache[key] = (q, r)
            return (q, r)
        }
    }

    static func rewriteConstUnsignedDivMod(
        sliced: SlicedContext,
        negatedFormula: String
    ) -> (SlicedContext, String) {
        let interesting: (String) -> Bool = {
            $0.contains("bvudiv ") || $0.contains("bvurem ") || $0.contains("bvmul ")
        }
        guard interesting(negatedFormula) || sliced.assumptions.contains(where: interesting) else {
            return (sliced, negatedFormula)
        }
        let hasBinder: (String) -> Bool = {
            $0.contains("(let ") || $0.contains("(forall ") || $0.contains("(exists ")
        }
        guard !hasBinder(negatedFormula), !sliced.assumptions.contains(where: hasBinder) else {
            return (sliced, negatedFormula)
        }
        var prefix = "__al_euq_"
        var rPrefix = "__al_eur_"
        let allText =
            sliced.decls.joined(separator: "\n") + "\n" + sliced.assumptions.joined(separator: "\n") + "\n"
            + negatedFormula
        if allText.contains(prefix) || allText.contains(rPrefix) {
            prefix = "__al_euq_f_"
            rPrefix = "__al_eur_f_"
            guard !allText.contains(prefix) && !allText.contains(rPrefix) else {
                return (sliced, negatedFormula)
            }
        }
        var state = DivRewriteState(qPrefix: prefix, rPrefix: rPrefix)
        let newAssumptions = sliced.assumptions.map { rewriteFormula($0, state: &state) }
        let newNeg = rewriteFormula(negatedFormula, state: &state)
        if state.extraDecls.isEmpty && newAssumptions == sliced.assumptions && newNeg == negatedFormula {
            return (sliced, negatedFormula)
        }
        return (
            SlicedContext(
                decls: sliced.decls + state.extraDecls,
                assumptions: newAssumptions + state.extraAssumptions,
                usesArrays: sliced.usesArrays
            ),
            newNeg
        )
    }

    private static func rewritePow2Mul(operand: String, factor k: UInt64, width w: Int) -> String? {
        guard w >= 2, w <= 64 else { return nil }
        let masked = k & AbstractBV.widthMask(w)
        if masked == 0 { return "(_ bv0 \(w))" }
        if masked == 1 { return operand }
        guard (masked & (masked - 1)) == 0 else { return nil }
        return "(bvshl \(operand) (_ bv\(masked.trailingZeroBitCount) \(w)))"
    }

    private static func rewriteFormula(_ formula: String, state: inout DivRewriteState) -> String {
        guard formula.contains("bvudiv ") || formula.contains("bvurem ") || formula.contains("bvmul ") else {
            return formula
        }
        guard let parts = AbstractBV.splitTopLevel(formula), !parts.isEmpty else { return formula }
        if parts[0] == "let" || parts[0] == "forall" || parts[0] == "exists" { return formula }
        let rewrittenChildren = parts.dropFirst().map { rewriteFormula($0, state: &state) }
        if parts.count == 3, parts[0] == "bvmul" {
            if let (k, w) = parseBVConst(rewrittenChildren[1]),
                let expanded = rewritePow2Mul(operand: rewrittenChildren[0], factor: k, width: w)
            {
                return expanded
            }
            if let (k, w) = parseBVConst(rewrittenChildren[0]),
                let expanded = rewritePow2Mul(operand: rewrittenChildren[1], factor: k, width: w)
            {
                return expanded
            }
        }
        if parts.count == 3, parts[0] == "bvudiv" || parts[0] == "bvurem",
            let (k, w) = parseBVConst(rewrittenChildren[1]), w >= 2, w <= 64, k >= 1
        {
            let dividend = rewrittenChildren[0]
            if k == 1 { return parts[0] == "bvudiv" ? dividend : "(_ bv0 \(w))" }
            if (k & (k - 1)) == 0 {
                let shift = k.trailingZeroBitCount
                return parts[0] == "bvudiv"
                    ? "(bvlshr \(dividend) (_ bv\(shift) \(w)))"
                    : "(bvand \(dividend) (_ bv\(k - 1) \(w)))"
            }
            let (q, r) = state.pair(for: dividend, divisor: k, width: w)
            return parts[0] == "bvudiv" ? q : r
        }
        return "(\(parts[0]) \(rewrittenChildren.joined(separator: " ")))"
    }

    private static func parseBVConst(_ expr: String) -> (UInt64, Int)? {
        guard let parts = AbstractBV.splitTopLevel(expr), parts.count == 3,
            parts[0] == "_", parts[1].hasPrefix("bv"),
            let v = UInt64(parts[1].dropFirst(2)),
            let w = Int(parts[2]), w >= 1, w <= 64
        else { return nil }
        return (v, w)
    }
}
