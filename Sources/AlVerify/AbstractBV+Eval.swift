internal import Foundation

/// Fast O(1) abstract pre-pass over sliced SMT-LIB2 obligations (Tier-0 `Interval ∩ tnum` + Tier-1 Pentagons).
/// Soundness: returns `true` ONLY when every concrete assignment satisfies `formula` (negation is ⊥).
extension AbstractBV {
    public static func tryProveFormula(decls: [String], assumptions: [String], formula: String) -> Bool {
        var env: [String: AbstractBV] = [:]
        var rel = PentagonRel()
        for decl in decls {
            if let (sym, w) = parseArrayDecl(decl) {
                rel.arrayWidths[sym] = w
            } else if let (sym, w) = parseBVDecl(decl) {
                env[sym] = .unknown(width: w)
            }
        }
        // Extract any top-level implication antecedent from `formula` (`(=> A P)`) so guarded
        // assumptions `(assert (=> G body))` whose guard `G` is implied by `A` can soundly refine `env`!
        var activeTrue: Set<String> = ["true"]
        var goal = formula.trimmingCharacters(in: .whitespaces)
        while let parts = splitTopLevel(goal), parts.count == 3, parts[0] == "=>" {
            collectConjuncts(parts[1], into: &activeTrue)
            if !refineEnv(parts[1], env: &env, rel: &rel) { return true }
            goal = parts[2].trimmingCharacters(in: .whitespaces)
        }
        // Apply sound interval/tnum/pentagon refinements from unguarded AND active-guarded assumptions.
        // SSA definitions are emitted in topological order, so pass 1 discharges ~99% of obligations;
        // check `mustHold` after pass 1 to avoid redundant second-pass work on large functions.
        for pass in 0 ..< 2 {
            for a in assumptions {
                guard a.hasPrefix("(assert "), a.hasSuffix(")") else { continue }
                let body = String(a.dropFirst(8).dropLast())
                if let activeBody = unwrapIfGuardActive(body, activeTrue: activeTrue) {
                    if !refineEnv(activeBody, env: &env, rel: &rel) {
                        // Contradictory preconditions (`interval ∩ tnum ∩ pentagon == ⊥`) → obligation holds vacuously!
                        return true
                    }
                }
            }
            if mustHold(goal, env: env, rel: rel) { return true }
            if pass == 1 { return false }
        }
        return false
    }

    private static func collectConjuncts(_ expr: String, into set: inout Set<String>) {
        let t = expr.trimmingCharacters(in: .whitespaces)
        if t.isEmpty || t == "true" { return }
        if let parts = splitTopLevel(t), parts.count >= 2, parts[0] == "and" {
            for sub in parts.dropFirst() { collectConjuncts(sub, into: &set) }
        } else {
            set.insert(t)
        }
    }

    private static func guardImplied(_ guardExpr: String, by activeTrue: Set<String>) -> Bool {
        let t = guardExpr.trimmingCharacters(in: .whitespaces)
        if t == "true" || activeTrue.contains(t) { return true }
        if let parts = splitTopLevel(t), parts.count >= 2, parts[0] == "and" {
            return parts.dropFirst().allSatisfy { guardImplied($0, by: activeTrue) }
        }
        return false
    }

    private static func unwrapIfGuardActive(_ body: String, activeTrue: Set<String>) -> String? {
        guard let parts = splitTopLevel(body), parts.count == 3, parts[0] == "=>" else {
            return body
        }
        return guardImplied(parts[1], by: activeTrue) ? parts[2] : nil
    }

    private static func parseArrayDecl(_ decl: String) -> (String, Int)? {
        let prefix = "(declare-const "
        guard decl.hasPrefix(prefix), decl.contains("(Array ") else { return nil }
        let rest = decl.dropFirst(prefix.count)
        guard let sp = rest.firstIndex(of: " ") else { return nil }
        let sym = String(rest[..<sp])
        guard let lastBV = decl.range(of: "(_ BitVec ", options: .backwards) else { return nil }
        let after = decl[lastBV.upperBound...]
        guard let end = after.firstIndex(of: ")"), let w = Int(after[..<end]), w >= 1, w <= 64 else { return nil }
        return (sym, w)
    }

    private static func parseBVDecl(_ decl: String) -> (String, Int)? {
        let prefix = "(declare-const "
        guard decl.hasPrefix(prefix), decl.contains("(_ BitVec ") else { return nil }
        let rest = decl.dropFirst(prefix.count)
        guard let sp = rest.firstIndex(of: " ") else { return nil }
        let sym = String(rest[..<sp])
        guard let bvRange = decl.range(of: "(_ BitVec ") else { return nil }
        let after = decl[bvRange.upperBound...]
        guard let end = after.firstIndex(of: ")"), let w = Int(after[..<end]), w >= 1, w <= 64 else { return nil }
        return (sym, w)
    }

    private static func splitTopLevel(_ s: String) -> [String]? {
        let trimmed = s.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("("), trimmed.hasSuffix(")") else { return nil }
        let inner = trimmed.dropFirst().dropLast()
        var parts: [String] = []
        var cur = ""
        var depth = 0
        for ch in inner {
            if ch == "(" {
                depth += 1
                cur.append(ch)
            } else if ch == ")" {
                depth -= 1
                cur.append(ch)
            } else if ch.isWhitespace && depth == 0 {
                if !cur.isEmpty {
                    parts.append(cur)
                    cur = ""
                }
            } else {
                cur.append(ch)
            }
        }
        if !cur.isEmpty { parts.append(cur) }
        return depth == 0 ? parts : nil
    }

    private static func evalExpr(
        _ expr: String,
        env: [String: AbstractBV],
        arrays: [String: Int] = [:]
    ) -> AbstractBV? {
        let t = expr.trimmingCharacters(in: .whitespaces)
        if let existing = env[t] { return existing }
        guard let parts = splitTopLevel(t), !parts.isEmpty else { return nil }
        if parts.count == 3, parts[0] == "select" {
            if let elemW = arrays[parts[1]] { return .unknown(width: elemW) }
            if let arrParts = splitTopLevel(parts[1]), arrParts.count == 4, arrParts[0] == "store",
                let elemW = arrays[arrParts[1]]
            {
                return .unknown(width: elemW)
            }
            return nil
        }
        if parts.count == 3, parts[0] == "_", parts[1].hasPrefix("bv"),
            let v = UInt64(parts[1].dropFirst(2)), let w = Int(parts[2]), w >= 1, w <= 64
        {
            return .constant(v, width: w)
        }
        if parts.count == 4, parts[0] == "ite",
            let tVal = evalExpr(parts[2], env: env, arrays: arrays),
            let eVal = evalExpr(parts[3], env: env, arrays: arrays),
            tVal.width == eVal.width
        {
            return tVal.join(eVal)
        }
        if parts.count == 3 {
            guard let lhs = evalExpr(parts[1], env: env, arrays: arrays),
                let rhs = evalExpr(parts[2], env: env, arrays: arrays)
            else { return nil }
            switch parts[0] {
                case "bvand": return lhs.bitAnd(rhs)
                case "bvor": return lhs.bitOr(rhs)
                case "bvadd": return lhs.add(rhs)
                case "bvsub": return lhs.sub(rhs)
                case "bvmul":
                    let wMask = Self.widthMask(lhs.width)
                    let (pLo, oLo) = lhs.lo.multipliedReportingOverflow(by: rhs.lo)
                    let (pHi, oHi) = lhs.hi.multipliedReportingOverflow(by: rhs.hi)
                    if !oLo && !oHi && pHi <= wMask {
                        if pLo == pHi { return .constant(pLo, width: lhs.width) }
                        return AbstractBV(width: lhs.width, lo: pLo, hi: pHi, value: 0, mask: wMask)
                    }
                    return .unknown(width: lhs.width)
                case "bvlshr":
                    if rhs.lo == rhs.hi { return lhs.lshr(byConst: rhs.lo) }
                    return .unknown(width: lhs.width)
                default: return nil
            }
        }
        if parts.count == 2, let opParts = splitTopLevel(parts[0]), opParts.count == 3, opParts[0] == "_",
            opParts[1] == "zero_extend", let ext = Int(opParts[2]),
            let inner = evalExpr(parts[1], env: env, arrays: arrays), inner.width + ext <= 64
        {
            return inner.zeroExtend(to: inner.width + ext)
        }
        return nil
    }

    /// Refines `env` and `rel` from a top-level boolean constraint; returns `false` if contradictory (`⊥`).
    private static func refineEnv(
        _ expr: String,
        env: inout [String: AbstractBV],
        rel: inout PentagonRel
    ) -> Bool {
        guard let parts = splitTopLevel(expr), parts.count >= 2 else { return true }
        if parts[0] == "and" {
            for sub in parts.dropFirst() where !refineEnv(sub, env: &env, rel: &rel) {
                return false
            }
            return true
        }
        guard parts.count == 3 else { return true }
        let op = parts[0]
        let l = parts[1]
        let r = parts[2]
        // Pentagon relational edges between symbolic variables:
        if env[l] != nil, env[r] != nil {
            switch op {
                case "bvult":
                    if !rel.addStrictLess(l, r) { return false }
                case "bvule":
                    if !rel.addLessOrEqual(l, r) { return false }
                case "bvugt":
                    if !rel.addStrictLess(r, l) { return false }
                case "bvuge":
                    if !rel.addLessOrEqual(r, l) { return false }
                case "=":
                    if !rel.addLessOrEqual(l, r) || !rel.addLessOrEqual(r, l) { return false }
                default:
                    break
            }
        }
        if op == "=", let cur = env[l], let rhs = evalExpr(r, env: env, arrays: rel.arrayWidths),
            cur.width == rhs.width
        {
            let bothKnown = (~cur.mask) & (~rhs.mask) & Self.widthMask(cur.width)
            if ((cur.value ^ rhs.value) & bothKnown) != 0 { return false }
            let nextLo = max(cur.lo, rhs.lo)
            let nextHi = min(cur.hi, rhs.hi)
            let newMask = cur.mask & rhs.mask
            let newVal = (cur.value | rhs.value) & ~newMask
            let combined = AbstractBV(
                width: cur.width,
                lo: nextLo,
                hi: nextHi,
                value: newVal,
                mask: newMask
            )
            env[l] = combined
            return !combined.isEmpty
        }
        if let cur = env[l], let rhs = evalExpr(r, env: env, arrays: rel.arrayWidths) {
            return refineBound(varName: l, cur: cur, op: op, bound: rhs, env: &env)
        }
        // Symmetric refinement when RHS is a variable (e.g. `(bvule (bvadd blen 256) out_len)` => `out_len.lo >= 256`).
        if let curR = env[r], let lhs = evalExpr(l, env: env, arrays: rel.arrayWidths),
            let flipped = flipUnsignedOp(op)
        {
            return refineBound(varName: r, cur: curR, op: flipped, bound: lhs, env: &env)
        }
        return true
    }

    private static func flipUnsignedOp(_ op: String) -> String? {
        switch op {
            case "bvult": return "bvugt"
            case "bvule": return "bvuge"
            case "bvugt": return "bvult"
            case "bvuge": return "bvule"
            default: return nil
        }
    }

    private static func refineBound(
        varName: String,
        cur: AbstractBV,
        op: String,
        bound: AbstractBV,
        env: inout [String: AbstractBV]
    ) -> Bool {
        let updated: AbstractBV
        switch op {
            case "bvult":
                if bound.hi == 0 { return false }
                updated = cur.refinedUpper(bound.hi - 1)
            case "bvule":
                updated = cur.refinedUpper(bound.hi)
            case "bvuge":
                updated = cur.refinedLower(bound.lo)
            case "bvugt":
                if bound.lo == Self.widthMask(cur.width) { return false }
                updated = cur.refinedLower(bound.lo + 1)
            default:
                return true
        }
        env[varName] = updated
        return !updated.isEmpty
    }

    private static func mustHold(_ formula: String, env: [String: AbstractBV], rel: PentagonRel) -> Bool {
        let t = formula.trimmingCharacters(in: .whitespaces)
        if t == "true" { return true }
        guard let parts = splitTopLevel(t), !parts.isEmpty else { return false }
        switch parts[0] {
            case "=>":
                guard parts.count == 3 else { return false }
                var guarded = env
                var guardedRel = rel
                if !refineEnv(parts[1], env: &guarded, rel: &guardedRel) { return true }
                return mustHold(parts[2], env: guarded, rel: guardedRel)
            case "and":
                return parts.dropFirst().allSatisfy { mustHold($0, env: env, rel: rel) }
            case "not":
                return mustHoldNot(parts: parts, env: env, rel: rel)
            case "bvult", "bvule", "bvuge", "bvugt":
                return mustHoldUnsignedComparison(op: parts[0], parts: parts, env: env, rel: rel)
            case "=":
                guard parts.count == 3 else { return false }
                if mustHoldUnsignedAddNoOverflow(
                    lhsExpr: parts[1],
                    rhsExpr: parts[2],
                    env: env,
                    arrays: rel.arrayWidths
                ) {
                    return true
                }
                guard let lhs = evalExpr(parts[1], env: env, arrays: rel.arrayWidths),
                    let rhs = evalExpr(parts[2], env: env, arrays: rel.arrayWidths)
                else { return false }
                return lhs.lo == lhs.hi && rhs.lo == rhs.hi && lhs.lo == rhs.lo
            default:
                return false
        }
    }

    /// Sound O(1) check for `(= ((_ extract W W) (bvadd ((_ zero_extend 1) a) ((_ zero_extend 1) b))) (_ bv0 1))`
    /// even when `W == 64` (where the intermediate `zero_extend 1` is 65 bits).
    private static func mustHoldNot(parts: [String], env: [String: AbstractBV], rel: PentagonRel) -> Bool {
        guard parts.count == 2, let inner = splitTopLevel(parts[1]), inner.count == 3, inner[0] == "=" else {
            return false
        }
        if rel.provesStrictLess(inner[1], inner[2]) || rel.provesStrictLess(inner[2], inner[1]) {
            return true
        }
        guard let lhs = evalExpr(inner[1], env: env, arrays: rel.arrayWidths),
            let rhs = evalExpr(inner[2], env: env, arrays: rel.arrayWidths)
        else { return false }
        return lhs.mustBeNotEqual(rhs)
    }

    private static func mustHoldUnsignedComparison(
        op: String,
        parts: [String],
        env: [String: AbstractBV],
        rel: PentagonRel
    ) -> Bool {
        guard parts.count == 3 else { return false }
        let (aName, bName, strict): (String, String, Bool) =
            switch op {
                case "bvult": (parts[1], parts[2], true)
                case "bvule": (parts[1], parts[2], false)
                case "bvugt": (parts[2], parts[1], true)
                default: (parts[2], parts[1], false)
            }
        if strict ? rel.provesStrictLess(aName, bName) : rel.provesLessOrEqual(aName, bName) {
            return true
        }
        guard let a = evalExpr(aName, env: env, arrays: rel.arrayWidths),
            let b = evalExpr(bName, env: env, arrays: rel.arrayWidths)
        else { return false }
        return strict ? a.mustBeUnsignedLessThan(b) : a.mustBeUnsignedLessOrEqual(b)
    }

    private static func mustHoldUnsignedAddNoOverflow(
        lhsExpr: String,
        rhsExpr: String,
        env: [String: AbstractBV],
        arrays: [String: Int] = [:]
    ) -> Bool {
        guard rhsExpr.trimmingCharacters(in: .whitespaces) == "(_ bv0 1)",
            let extParts = splitTopLevel(lhsExpr), extParts.count == 2,
            let opParts = splitTopLevel(extParts[0]), opParts.count == 4,
            opParts[0] == "_", opParts[1] == "extract",
            let w = Int(opParts[2]), opParts[2] == opParts[3], w >= 1, w <= 64,
            let addParts = splitTopLevel(extParts[1]), addParts.count == 3, addParts[0] == "bvadd",
            let a = unwrapZeroExtend1(addParts[1], env: env, arrays: arrays),
            let b = unwrapZeroExtend1(addParts[2], env: env, arrays: arrays),
            a.width == w, b.width == w
        else { return false }
        let (sumHi, overflow) = a.hi.addingReportingOverflow(b.hi)
        return !overflow && sumHi <= Self.widthMask(w)
    }

    private static func unwrapZeroExtend1(
        _ expr: String,
        env: [String: AbstractBV],
        arrays: [String: Int] = [:]
    ) -> AbstractBV? {
        guard let parts = splitTopLevel(expr), parts.count == 2,
            let opParts = splitTopLevel(parts[0]), opParts.count == 3,
            opParts[0] == "_", opParts[1] == "zero_extend", opParts[2] == "1"
        else { return nil }
        return evalExpr(parts[1], env: env, arrays: arrays)
    }
}
