internal import Foundation

/// Pre-evaluated per-function Tier-0/Tier-1 abstract state so multi-obligation functions
/// evaluate unguarded assumptions ONCE ($O(N)$) instead of re-evaluating per obligation ($O(N^2)$).
struct AbstractBaseState: Sendable {
    let env: [String: AbstractBV]
    let rel: PentagonRel
    let guardedAssumptions: [(guardExpr: String, body: String)]
    let contradictory: Bool
}

/// Fast O(1) abstract pre-pass over SMT-LIB2 obligations (Tier-0 `Interval ∩ SignedInterval ∩ tnum` + Tier-1 Pentagons).
/// Soundness: returns `true` ONLY when every concrete assignment satisfies `formula` (negation is ⊥).
extension AbstractBV {
    /// Builds the base abstract state for a function once from all `decls` and unguarded `assumptions`.
    static func buildBaseState(decls: [String], assumptions: [String]) -> AbstractBaseState {
        var env: [String: AbstractBV] = [:]
        var rel = PentagonRel()
        env.reserveCapacity(decls.count)
        for decl in decls {
            if let (sym, w) = parseArrayDecl(decl) {
                rel.arrayWidths[sym] = w
            } else if let (sym, w) = parseBVDecl(decl) {
                env[sym] = .unknown(width: w)
            }
        }
        var unguarded: [String] = []
        var guarded: [(guardExpr: String, body: String)] = []
        unguarded.reserveCapacity(assumptions.count)
        for a in assumptions {
            guard a.hasPrefix("(assert "), a.hasSuffix(")") else { continue }
            let body = String(a.dropFirst(8).dropLast())
            if let parts = splitTopLevel(body), parts.count == 3, parts[0] == "=>" {
                if parts[1].trimmingCharacters(in: .whitespaces) == "true" {
                    unguarded.append(parts[2])
                } else {
                    guarded.append((parts[1], parts[2]))
                }
            } else {
                unguarded.append(body)
            }
        }
        // Single topological pass + optional second pass only when fixed point isn't reached yet.
        for pass in 0 ..< 2 {
            var changed = false
            for body in unguarded {
                let prevCount = env.count
                if !refineEnv(body, env: &env, rel: &rel, changed: &changed) {
                    return AbstractBaseState(env: env, rel: rel, guardedAssumptions: guarded, contradictory: true)
                }
                if env.count != prevCount { changed = true }
            }
            if !changed || pass == 1 { break }
        }
        return AbstractBaseState(env: env, rel: rel, guardedAssumptions: guarded, contradictory: false)
    }

    /// O(1) obligation check against a pre-evaluated `AbstractBaseState`.
    static func tryProveFromBase(_ base: AbstractBaseState, formula: String) -> Bool {
        if base.contradictory { return true }
        var goal = formula.trimmingCharacters(in: .whitespaces)
        // Fast path: unguarded formula (zero dictionary copies!).
        if !goal.hasPrefix("(=> ") {
            return mustHold(goal, env: base.env, rel: base.rel)
        }
        var env = base.env
        var rel = base.rel
        var activeTrue: Set<String> = ["true"]
        var dummyChanged = false
        while let parts = splitTopLevel(goal), parts.count == 3, parts[0] == "=>" {
            collectConjuncts(parts[1], into: &activeTrue)
            if !refineEnv(parts[1], env: &env, rel: &rel, changed: &dummyChanged) { return true }
            goal = parts[2].trimmingCharacters(in: .whitespaces)
        }
        if mustHold(goal, env: env, rel: rel) { return true }
        if !base.guardedAssumptions.isEmpty {
            for (gExpr, body) in base.guardedAssumptions where guardImplied(gExpr, by: activeTrue) {
                if !refineEnv(body, env: &env, rel: &rel, changed: &dummyChanged) { return true }
            }
            if mustHold(goal, env: env, rel: rel) { return true }
        }
        return false
    }

    public static func tryProveFormula(decls: [String], assumptions: [String], formula: String) -> Bool {
        let base = buildBaseState(decls: decls, assumptions: assumptions)
        return tryProveFromBase(base, formula: formula)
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

    static func splitTopLevel(_ s: String) -> [String]? {
        let utf8 = s.utf8
        var lo = utf8.startIndex
        var hi = utf8.endIndex
        while lo < hi && (utf8[lo] == 32 || utf8[lo] == 9 || utf8[lo] == 10 || utf8[lo] == 13) {
            lo = utf8.index(after: lo)
        }
        while hi > lo {
            let prev = utf8.index(before: hi)
            let b = utf8[prev]
            guard b == 32 || b == 9 || b == 10 || b == 13 else { break }
            hi = prev
        }
        guard lo < hi, utf8[lo] == 40, utf8[utf8.index(before: hi)] == 41 else { return nil }
        var idx = utf8.index(after: lo)
        let end = utf8.index(before: hi)
        var parts: [String] = []
        parts.reserveCapacity(4)
        var depth = 0
        var tokenStart: String.UTF8View.Index?
        while idx < end {
            let b = utf8[idx]
            if b == 40 {
                if tokenStart == nil { tokenStart = idx }
                depth += 1
            } else if b == 41 {
                depth -= 1
                if depth < 0 { return nil }
            } else if depth == 0 && (b == 32 || b == 9 || b == 10 || b == 13) {
                if let st = tokenStart {
                    parts.append(String(decoding: utf8[st ..< idx], as: UTF8.self))
                    tokenStart = nil
                }
            } else if tokenStart == nil {
                tokenStart = idx
            }
            idx = utf8.index(after: idx)
        }
        if let st = tokenStart { parts.append(String(decoding: utf8[st ..< end], as: UTF8.self)) }
        return depth == 0 ? parts : nil
    }

    static func evalExpr(
        _ expr: String,
        env: [String: AbstractBV],
        arrays: [String: Int] = [:]
    ) -> AbstractBV? {
        let t = expr.trimmingCharacters(in: .whitespaces)
        if let existing = env[t] { return existing }
        if t == "#b0" { return .constant(0, width: 1) }
        if t == "#b1" { return .constant(1, width: 1) }
        guard let parts = splitTopLevel(t), !parts.isEmpty else { return nil }
        return evalCompound(parts, env: env, arrays: arrays)
    }

    private static func evalCompound(
        _ parts: [String],
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> AbstractBV? {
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
        if parts.count == 2 {
            return evalUnaryOrIndexed(op: parts[0], arg: parts[1], env: env, arrays: arrays)
        }
        if parts.count == 4, parts[0] == "ite",
            let tVal = evalExpr(parts[2], env: env, arrays: arrays),
            let eVal = evalExpr(parts[3], env: env, arrays: arrays),
            tVal.width == eVal.width
        {
            return tVal.join(eVal)
        }
        if parts.count == 3 {
            return evalBinary(op: parts[0], lhsExpr: parts[1], rhsExpr: parts[2], env: env, arrays: arrays)
        }
        return nil
    }

    private static func evalUnaryOrIndexed(
        op: String,
        arg: String,
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> AbstractBV? {
        if op == "bvneg", let inner = evalExpr(arg, env: env, arrays: arrays) { return inner.neg() }
        if op == "bvnot", let inner = evalExpr(arg, env: env, arrays: arrays) { return inner.bitNot() }
        guard let opParts = splitTopLevel(op), opParts.count >= 3, opParts[0] == "_",
            let inner = evalExpr(arg, env: env, arrays: arrays)
        else { return nil }
        if opParts.count == 3, let ext = Int(opParts[2]), inner.width + ext <= 64 {
            if opParts[1] == "zero_extend" { return inner.zeroExtend(to: inner.width + ext) }
            if opParts[1] == "sign_extend" { return inner.signExtend(to: inner.width + ext) }
        }
        if opParts.count == 4, opParts[1] == "extract",
            let hiBit = Int(opParts[2]), let loBit = Int(opParts[3]),
            loBit >= 0, hiBit >= loBit, hiBit < inner.width
        {
            return inner.extract(hi: hiBit, lo: loBit)
        }
        return nil
    }

    private static func evalBinary(
        op: String,
        lhsExpr: String,
        rhsExpr: String,
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> AbstractBV? {
        guard let lhs = evalExpr(lhsExpr, env: env, arrays: arrays),
            let rhs = evalExpr(rhsExpr, env: env, arrays: arrays)
        else { return nil }
        if op == "concat", lhs.width + rhs.width <= 64 {
            if lhs.lo == lhs.hi && rhs.lo == rhs.hi {
                return .constant((lhs.lo << UInt64(rhs.width)) | rhs.lo, width: lhs.width + rhs.width)
            }
            return .unknown(width: lhs.width + rhs.width)
        }
        guard lhs.width == rhs.width else { return nil }
        switch op {
            case "bvand": return lhs.bitAnd(rhs)
            case "bvor": return lhs.bitOr(rhs)
            case "bvxor": return lhs.bitXor(rhs)
            case "bvadd": return lhs.add(rhs)
            case "bvsub": return lhs.sub(rhs)
            case "bvmul": return lhs.mul(rhs)
            case "bvudiv": return lhs.udiv(rhs)
            case "bvurem": return lhs.urem(rhs)
            case "bvsdiv": return lhs.sdiv(rhs)
            case "bvsrem": return lhs.srem(rhs)
            case "bvlshr": return rhs.lo == rhs.hi ? lhs.lshr(byConst: rhs.lo) : .unknown(width: lhs.width)
            case "bvashr": return rhs.lo == rhs.hi ? lhs.ashr(byConst: rhs.lo) : .unknown(width: lhs.width)
            case "bvshl": return rhs.lo == rhs.hi ? lhs.shl(byConst: rhs.lo) : .unknown(width: lhs.width)
            default: return nil
        }
    }

    /// Refines `env` and `rel` from a top-level boolean constraint; returns `false` if contradictory (`⊥`).
    private static func refineEnv(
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
        guard parts.count == 3 else { return true }
        let op = parts[0]
        let l = parts[1]
        let r = parts[2]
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

    private static func mustHold(_ formula: String, env: [String: AbstractBV], rel: PentagonRel) -> Bool {
        let t = formula.trimmingCharacters(in: .whitespaces)
        if t == "true" { return true }
        guard let parts = splitTopLevel(t), !parts.isEmpty else { return false }
        switch parts[0] {
            case "=>":
                guard parts.count == 3 else { return false }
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
        // Sound Euclidean division/remainder lemmas (hold for ALL unsigned bitvectors when divisor >= 1):
        //   (bvult (bvurem x y) y)  and  (bvule (bvudiv x y) x)  and  (y >= 2 && x >= 1 => (bvult (bvudiv x y) x))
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
