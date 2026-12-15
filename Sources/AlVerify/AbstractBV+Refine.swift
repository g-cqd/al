internal import Foundation

/// Refinement & comparison helpers for `AbstractBV` (`refineEnv`, compound subexpression narrowing,
/// and signed/unsigned/Euclidean obligation dischargers).
extension AbstractBV {
    static func evalPathSensitiveIte(
        cond: String,
        thenExpr: String,
        elseExpr: String,
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> AbstractBV? {
        var tEnv = env
        var tRel = PentagonRel()
        tRel.arrayWidths = arrays
        var dummy = false
        let tSat = refineEnv(cond, env: &tEnv, rel: &tRel, changed: &dummy)

        var eEnv = env
        var eRel = PentagonRel()
        eRel.arrayWidths = arrays
        let eSat = refineEnv("(not \(cond))", env: &eEnv, rel: &eRel, changed: &dummy)

        if !tSat && !eSat { return nil }
        if !tSat { return evalExpr(elseExpr, env: eEnv, arrays: arrays) }
        if !eSat { return evalExpr(thenExpr, env: tEnv, arrays: arrays) }
        guard let tVal = evalExpr(thenExpr, env: tEnv, arrays: arrays),
            let eVal = evalExpr(elseExpr, env: eEnv, arrays: arrays),
            tVal.width == eVal.width
        else { return nil }
        return tVal.join(eVal)
    }

    static func refineEnv(
        _ expr: String,
        env: inout [String: AbstractBV],
        rel: inout PentagonRel,
        changed: inout Bool
    ) -> Bool {
        guard let parts = splitTopLevel(expr), parts.count >= 2 else { return true }
        if parts[0] == "and" {
            for sub in parts.dropFirst() where !refineEnv(sub, env: &env, rel: &rel, changed: &changed) {
                return false
            }
            return true
        }
        if parts[0] == "not", parts.count == 2 {
            guard let inner = splitTopLevel(parts[1]), inner.count >= 2 else { return true }
            if inner[0] == "not", inner.count == 2 {
                return refineEnv(inner[1], env: &env, rel: &rel, changed: &changed)
            }
            if inner.count == 3, let negOp = negateCompOp(inner[0]) {
                return refineComparison(op: negOp, l: inner[1], r: inner[2], env: &env, rel: &rel, changed: &changed)
            }
            return true
        }
        guard parts.count == 3 else { return true }
        return refineComparison(op: parts[0], l: parts[1], r: parts[2], env: &env, rel: &rel, changed: &changed)
    }

    private static func negateCompOp(_ op: String) -> String? {
        switch op {
            case "bvult": return "bvuge"
            case "bvule": return "bvugt"
            case "bvugt": return "bvule"
            case "bvuge": return "bvult"
            case "bvslt": return "bvsge"
            case "bvsle": return "bvsgt"
            case "bvsgt": return "bvsle"
            case "bvsge": return "bvslt"
            default: return nil
        }
    }

    private static func refineComparison(
        op: String,
        l: String,
        r: String,
        env: inout [String: AbstractBV],
        rel: inout PentagonRel,
        changed: inout Bool
    ) -> Bool {
        if env[l] != nil, env[r] != nil {
            switch op {
                case "bvult": if !rel.addStrictLess(l, r) { return false }
                case "bvule": if !rel.addLessOrEqual(l, r) { return false }
                case "bvugt": if !rel.addStrictLess(r, l) { return false }
                case "bvuge": if !rel.addLessOrEqual(r, l) { return false }
                case "=": if !rel.addLessOrEqual(l, r) || !rel.addLessOrEqual(r, l) { return false }
                default: break
            }
        }
        if op == "=", let cur = env[l], let rhs = evalExpr(r, env: env, arrays: rel.arrayWidths),
            cur.width == rhs.width
        {
            let bothKnown = (~cur.mask) & (~rhs.mask) & Self.widthMask(cur.width)
            if ((cur.value ^ rhs.value) & bothKnown) != 0 { return false }
            let newMask = cur.mask & rhs.mask
            let newVal = (cur.value | rhs.value) & ~newMask
            let combined = AbstractBV(
                width: cur.width,
                lo: max(cur.lo, rhs.lo),
                hi: min(cur.hi, rhs.hi),
                value: newVal,
                mask: newMask,
                sLo: max(cur.sLo, rhs.sLo),
                sHi: min(cur.sHi, rhs.sHi)
            )
            if combined != cur {
                env[l] = combined
                changed = true
            }
            return !combined.isEmpty
        }
        if let cur = env[l], let rhs = evalExpr(r, env: env, arrays: rel.arrayWidths) {
            return refineBound(varName: l, cur: cur, op: op, bound: rhs, env: &env, changed: &changed)
        }
        if let curR = env[r], let lhs = evalExpr(l, env: env, arrays: rel.arrayWidths),
            let flipped = flipCompOp(op)
        {
            return refineBound(varName: r, cur: curR, op: flipped, bound: lhs, env: &env, changed: &changed)
        }
        // Compound-expression path refinement (`(bvult (bvand (bvlshr w_7 18) 63) 62)`):
        // memoize the narrowed interval directly under the normalized expression key!
        if l.hasPrefix("("), let cur = evalExpr(l, env: env, arrays: rel.arrayWidths),
            let rhs = evalExpr(r, env: env, arrays: rel.arrayWidths), cur.width == rhs.width
        {
            return refineBound(varName: l, cur: cur, op: op, bound: rhs, env: &env, changed: &changed)
        }
        if r.hasPrefix("("), let curR = evalExpr(r, env: env, arrays: rel.arrayWidths),
            let lhs = evalExpr(l, env: env, arrays: rel.arrayWidths), curR.width == lhs.width,
            let flipped = flipCompOp(op)
        {
            return refineBound(varName: r, cur: curR, op: flipped, bound: lhs, env: &env, changed: &changed)
        }
        return true
    }

    private static func flipCompOp(_ op: String) -> String? {
        switch op {
            case "bvult": return "bvugt"
            case "bvule": return "bvuge"
            case "bvugt": return "bvult"
            case "bvuge": return "bvule"
            case "bvslt": return "bvsgt"
            case "bvsle": return "bvsge"
            case "bvsgt": return "bvslt"
            case "bvsge": return "bvsle"
            default: return nil
        }
    }

    private static func refineBound(
        varName: String,
        cur: AbstractBV,
        op: String,
        bound: AbstractBV,
        env: inout [String: AbstractBV],
        changed: inout Bool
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
            case "bvslt":
                if bound.sHi == Self.signedMin(cur.width) { return false }
                updated = cur.refinedSignedUpper(bound.sHi - 1)
            case "bvsle":
                updated = cur.refinedSignedUpper(bound.sHi)
            case "bvsge":
                updated = cur.refinedSignedLower(bound.sLo)
            case "bvsgt":
                if bound.sLo == Self.signedMax(cur.width) { return false }
                updated = cur.refinedSignedLower(bound.sLo + 1)
            default:
                return true
        }
        if updated != cur {
            env[varName] = updated
            changed = true
        }
        return !updated.isEmpty
    }

    static func mustHold(_ formula: String, env: [String: AbstractBV], rel: PentagonRel) -> Bool {
        let t = formula.trimmingCharacters(in: .whitespaces)
        if t == "true" { return true }
        guard let parts = splitTopLevel(t), !parts.isEmpty else { return false }
        switch parts[0] {
            case "=>":
                guard parts.count == 3 else { return false }
                if mustHold(parts[2], env: env, rel: rel) { return true }
                var guarded = env
                var guardedRel = rel
                var dummy = false
                if !refineEnv(parts[1], env: &guarded, rel: &guardedRel, changed: &dummy) { return true }
                return mustHold(parts[2], env: guarded, rel: guardedRel)
            case "and":
                return parts.dropFirst().allSatisfy { mustHold($0, env: env, rel: rel) }
            case "or":
                return parts.dropFirst().contains { mustHold($0, env: env, rel: rel) }
            case "not":
                return mustHoldNot(parts: parts, env: env, rel: rel)
            case "bvult", "bvule", "bvuge", "bvugt":
                return mustHoldUnsignedComparison(op: parts[0], parts: parts, env: env, rel: rel)
            case "bvslt", "bvsle", "bvsgt", "bvsge":
                return mustHoldSignedComparison(op: parts[0], parts: parts, env: env, rel: rel)
            case "=":
                guard parts.count == 3 else { return false }
                if parts[1] == parts[2] { return true }
                if mustHoldOverflowEquality(lhsExpr: parts[1], rhsExpr: parts[2], env: env, arrays: rel.arrayWidths) {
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

    private static func mustHoldNot(parts: [String], env: [String: AbstractBV], rel: PentagonRel) -> Bool {
        guard parts.count == 2 else { return false }
        if mustHoldSignedDivNoOverflow(innerExpr: parts[1], env: env, arrays: rel.arrayWidths) {
            return true
        }
        guard let inner = splitTopLevel(parts[1]), inner.count == 3, inner[0] == "=" else {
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
        if let aParts = splitTopLevel(aName), aParts.count == 3 {
            if strict && aParts[0] == "bvurem" && aParts[2] == bName,
                let dVal = evalExpr(bName, env: env, arrays: rel.arrayWidths), dVal.lo >= 1
            {
                return true
            }
            if aParts[0] == "bvudiv" && aParts[1] == bName,
                let dVal = evalExpr(aParts[2], env: env, arrays: rel.arrayWidths)
            {
                if !strict && dVal.lo >= 1 { return true }
                if strict && dVal.lo >= 2,
                    let xVal = evalExpr(bName, env: env, arrays: rel.arrayWidths), xVal.lo >= 1
                {
                    return true
                }
            }
        }
        guard let a = evalExpr(aName, env: env, arrays: rel.arrayWidths),
            let b = evalExpr(bName, env: env, arrays: rel.arrayWidths)
        else { return false }
        return strict ? a.mustBeUnsignedLessThan(b) : a.mustBeUnsignedLessOrEqual(b)
    }

    private static func mustHoldSignedComparison(
        op: String,
        parts: [String],
        env: [String: AbstractBV],
        rel: PentagonRel
    ) -> Bool {
        guard parts.count == 3 else { return false }
        let (aName, bName, strict): (String, String, Bool) =
            switch op {
                case "bvslt": (parts[1], parts[2], true)
                case "bvsle": (parts[1], parts[2], false)
                case "bvsgt": (parts[2], parts[1], true)
                default: (parts[2], parts[1], false)
            }
        guard let a = evalExpr(aName, env: env, arrays: rel.arrayWidths),
            let b = evalExpr(bName, env: env, arrays: rel.arrayWidths)
        else { return false }
        return strict ? a.mustBeSignedLessThan(b) : a.mustBeSignedLessOrEqual(b)
    }
}
