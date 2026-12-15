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
        // Strip outer path guard (`(=> guard conclusion)`): if the conclusion ALREADY holds unconditionally
        // in `base` (zero dictionary copies!), return true immediately in O(1) without touching the guard!
        if !goal.hasPrefix("(=> ") {
            return mustHold(goal, env: base.env, rel: base.rel)
        }
        var unwrappedGoal = goal
        var guardExprs: [String] = []
        while let parts = splitTopLevel(unwrappedGoal), parts.count == 3, parts[0] == "=>" {
            guardExprs.append(parts[1])
            unwrappedGoal = parts[2].trimmingCharacters(in: .whitespaces)
        }
        if mustHold(unwrappedGoal, env: base.env, rel: base.rel) { return true }
        var env = base.env
        var rel = base.rel
        var activeTrue: Set<String> = ["true"]
        var dummyChanged = false
        for g in guardExprs {
            collectConjuncts(g, into: &activeTrue)
            if !refineEnv(g, env: &env, rel: &rel, changed: &dummyChanged) { return true }
        }
        goal = unwrappedGoal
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
        if parts.count == 4, parts[0] == "ite" {
            return evalPathSensitiveIte(
                cond: parts[1],
                thenExpr: parts[2],
                elseExpr: parts[3],
                env: env,
                arrays: arrays
            )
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
}
