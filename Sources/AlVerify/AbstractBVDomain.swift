internal import Foundation

/// O(1) Interval ∩ Tristate-Bitmask (`tnum`) Abstract Bit-Vector Domain (`tnum_step`, Nov 2026 arXiv:2611.23584).
///
/// Discharges trivial constant, range, shift-bounds, and bitmask verification conditions in O(1)
/// before invoking the SAT solver, with 100% soundness (over-approximating concrete bit-vector sets).
public struct AbstractBV: Sendable, Equatable {
    /// Unsigned bit-width (`1...64`).
    public let width: Int
    /// Unsigned interval lower bound (`lo <= hi`).
    public let lo: UInt64
    /// Unsigned interval upper bound (`lo <= hi <= widthMask`).
    public let hi: UInt64
    /// Tristate known-1 bits (`(value & mask) == 0`).
    public let value: UInt64
    /// Tristate unknown bits (`1` = unknown bit, `0` = fixed bit matching `value`).
    public let mask: UInt64

    public init(width: Int, lo: UInt64, hi: UInt64, value: UInt64, mask: UInt64) {
        self.width = width
        self.lo = lo
        self.hi = hi
        self.value = value
        self.mask = mask
    }

    public static func widthMask(_ width: Int) -> UInt64 {
        AlVerifyContracts.widthMask(max(1, min(64, width)))
    }

    public static func constant(_ v: UInt64, width: Int) -> AbstractBV {
        let m = widthMask(width)
        let c = v & m
        return AbstractBV(width: width, lo: c, hi: c, value: c, mask: 0)
    }

    public static func unknown(width: Int) -> AbstractBV {
        let m = widthMask(width)
        return AbstractBV(width: width, lo: 0, hi: m, value: 0, mask: m)
    }

    /// O(1) `tnum_step` (Vishwanatha, Narayana, Nagarakatte, Nov 2026):
    /// Returns the smallest `UInt64` `>= minVal` satisfying `(x & ~mask) == value`, or `nil` if none fits in `width`.
    public func tnumStep(atLeast minVal: UInt64) -> UInt64? {
        let wMask = Self.widthMask(width)
        if minVal > wMask { return nil }
        let known = ~mask & wMask
        let diff = (minVal & known) ^ value
        if diff == 0 { return minVal }

        // Find highest differing bit among known positions.
        let topBitIdx = 63 - diff.leadingZeroBitCount
        let topBit: UInt64 = UInt64(1) << UInt64(topBitIdx)
        if (value & topBit) != 0 {
            // Known bit wants 1 while minVal has 0: set all bits above topBit from minVal,
            // force topBit..0 to minimum allowed by tnum (`value` with unknown bits = 0).
            let hiMask: UInt64 = topBitIdx == 63 ? 0 : (~UInt64(0) << UInt64(topBitIdx + 1))
            let lowKeep = (minVal & hiMask) | (value & ~hiMask)
            return lowKeep <= wMask ? lowKeep : nil
        }
        // Known bit wants 0 while minVal has 1: must carry into lowest unknown bit strictly above topBit that is 0 in minVal.
        let aboveMask: UInt64 = topBitIdx == 63 ? 0 : (~UInt64(0) << UInt64(topBitIdx + 1))
        let carryCandidates = mask & ~minVal & aboveMask & wMask
        if carryCandidates == 0 { return nil }
        let carryBitIdx = carryCandidates.trailingZeroBitCount
        let carryBit: UInt64 = UInt64(1) << UInt64(carryBitIdx)
        let keepAbove: UInt64 = carryBitIdx == 63 ? 0 : (~UInt64(0) << UInt64(carryBitIdx + 1))
        let lowMask = carryBit - 1
        let candidate = (minVal & keepAbove) | carryBit | (value & lowMask)
        return candidate <= wMask ? candidate : nil
    }

    /// O(1) exact emptiness test for `interval([lo, hi]) ∩ tnum(value, mask)`.
    public var isEmpty: Bool {
        if !AlVerifyContracts.abstractBVIsQuicklyConsistent(lo: lo, hi: hi, value: value, mask: mask) {
            return true
        }
        guard let first = tnumStep(atLeast: lo) else { return true }
        return first > hi
    }

    public func refinedUpper(_ newHi: UInt64) -> AbstractBV {
        let clampedHi = min(hi, newHi & Self.widthMask(width))
        let clampedLo = max(lo, value)
        let refinedHi = min(clampedHi, value | mask)
        return AbstractBV(width: width, lo: clampedLo, hi: refinedHi, value: value, mask: mask)
    }

    public func refinedLower(_ newLo: UInt64) -> AbstractBV {
        let clampedLo = max(lo, max(newLo & Self.widthMask(width), value))
        let refinedHi = min(hi, value | mask)
        return AbstractBV(width: width, lo: clampedLo, hi: refinedHi, value: value, mask: mask)
    }

    public func bitAnd(_ other: AbstractBV) -> AbstractBV {
        let w = min(width, other.width)
        let wMask = Self.widthMask(w)
        let newVal = AlVerifyContracts.tnumBitAndValue(
            vA: value,
            mA: mask,
            vB: other.value,
            mB: other.mask,
            wMask: wMask
        )
        let newMask = AlVerifyContracts.tnumBitAndMask(
            vA: value,
            mA: mask,
            vB: other.value,
            mB: other.mask,
            wMask: wMask
        )
        let newLo = newVal
        let newHi = min(min(hi, other.hi), newVal | newMask) & wMask
        return AbstractBV(width: w, lo: newLo, hi: newHi, value: newVal, mask: newMask)
    }

    public func join(_ other: AbstractBV) -> AbstractBV {
        let w = min(width, other.width)
        let wMask = Self.widthMask(w)
        let newMask = AlVerifyContracts.tnumJoinMask(vA: value, mA: mask, vB: other.value, mB: other.mask, wMask: wMask)
        let newVal = (value & ~newMask) & wMask
        return AbstractBV(
            width: w,
            lo: min(lo, other.lo) & wMask,
            hi: max(hi, other.hi) & wMask,
            value: newVal,
            mask: newMask
        )
    }

    public func bitOr(_ other: AbstractBV) -> AbstractBV {
        let w = min(width, other.width)
        let wMask = Self.widthMask(w)
        let newVal = (value | other.value) & wMask
        let newMask = AlVerifyContracts.tnumBitOrMask(
            vA: value,
            mA: mask,
            vB: other.value,
            mB: other.mask,
            wMask: wMask
        )
        let newLo = max(max(lo, other.lo), newVal) & wMask
        let newHi = (newVal | newMask) & wMask
        return AbstractBV(width: w, lo: newLo, hi: newHi, value: newVal, mask: newMask)
    }

    public func lshr(byConst shift: UInt64) -> AbstractBV {
        if shift >= UInt64(width) { return .constant(0, width: width) }
        let s = UInt64(shift)
        return AbstractBV(
            width: width,
            lo: lo >> s,
            hi: hi >> s,
            value: value >> s,
            mask: mask >> s
        )
    }

    /// Exact carry-chain `tnum_add` (Vishwanatha, Narayana, Nagarakatte, CGO 2022) combined with interval bounds.
    /// Preserves alignment and trailing-zero facts across additions (`((x & ~15) + 16) & 15 == 0`).
    public func add(_ other: AbstractBV) -> AbstractBV {
        let wMask = Self.widthMask(width)
        let sv = value &+ other.value
        let mu = AlVerifyContracts.tnumAddMask(vA: value, mA: mask, vB: other.value, mB: other.mask, wMask: wMask)
        let newVal = (sv & ~mu) & wMask
        let tnumHi = (newVal | mu) & wMask
        let (sumLo, ovfLo) = lo.addingReportingOverflow(other.lo)
        let (sumHi, ovfHi) = hi.addingReportingOverflow(other.hi)
        if !ovfLo && !ovfHi && sumHi <= wMask {
            let tightLo = max(sumLo, newVal)
            let tightHi = min(sumHi, tnumHi)
            if tightLo <= tightHi {
                return AbstractBV(width: width, lo: tightLo, hi: tightHi, value: newVal, mask: mu)
            }
            return AbstractBV(width: width, lo: sumLo, hi: sumHi, value: newVal, mask: mu)
        }
        return AbstractBV(width: width, lo: newVal, hi: tnumHi, value: newVal, mask: mu)
    }

    /// Exact borrow-chain `tnum_sub` (Vishwanatha, Narayana, Nagarakatte, CGO 2022) combined with interval bounds.
    public func sub(_ other: AbstractBV) -> AbstractBV {
        let wMask = Self.widthMask(width)
        let dv = value &- other.value
        let mu = AlVerifyContracts.tnumSubMask(vA: value, mA: mask, vB: other.value, mB: other.mask, wMask: wMask)
        let newVal = (dv & ~mu) & wMask
        let tnumHi = (newVal | mu) & wMask
        if lo >= other.hi {
            let diffLo = lo - other.hi
            let diffHi = hi - other.lo
            let tightLo = max(diffLo, newVal)
            let tightHi = min(diffHi, tnumHi)
            if tightLo <= tightHi {
                return AbstractBV(width: width, lo: tightLo, hi: tightHi, value: newVal, mask: mu)
            }
            return AbstractBV(width: width, lo: diffLo, hi: diffHi, value: newVal, mask: mu)
        }
        return AbstractBV(width: width, lo: newVal, hi: tnumHi, value: newVal, mask: mu)
    }

    public func zeroExtend(to newWidth: Int) -> AbstractBV {
        AbstractBV(width: newWidth, lo: lo, hi: hi, value: value, mask: mask)
    }

    /// Soundly returns `true` iff EVERY concrete `a ∈ self, b ∈ other` satisfies `a < b` (unsigned).
    public func mustBeUnsignedLessThan(_ other: AbstractBV) -> Bool {
        hi < other.lo
    }

    /// Soundly returns `true` iff EVERY concrete `a ∈ self, b ∈ other` satisfies `a <= b` (unsigned).
    public func mustBeUnsignedLessOrEqual(_ other: AbstractBV) -> Bool {
        hi <= other.lo
    }

    /// Soundly returns `true` iff EVERY concrete `a ∈ self, b ∈ other` satisfies `a != b`.
    public func mustBeNotEqual(_ other: AbstractBV) -> Bool {
        if hi < other.lo || other.hi < lo { return true }
        return AlVerifyContracts.tnumBitwiseContradiction(
            vA: value,
            mA: mask,
            vB: other.value,
            mB: other.mask,
            wMask: Self.widthMask(width)
        )
    }
}

/// Fast O(1) abstract pre-pass over sliced SMT-LIB2 obligations (Tier-0 `Interval ∩ tnum` + Tier-1 Pentagons).
/// Soundness: returns `true` ONLY when every concrete assignment satisfies `formula` (negation is ⊥).
extension AbstractBV {
    public static func tryProveFormula(decls: [String], assumptions: [String], formula: String) -> Bool {
        var env: [String: AbstractBV] = [:]
        var rel = PentagonRel()
        for decl in decls {
            if let (sym, w) = parseBVDecl(decl) {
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
        // Apply sound interval/tnum/pentagon refinements from unguarded AND active-guarded assumptions (2 passes).
        for _ in 0 ..< 2 {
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
        }
        return mustHold(goal, env: env, rel: rel)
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

    private static func evalExpr(_ expr: String, env: [String: AbstractBV]) -> AbstractBV? {
        let t = expr.trimmingCharacters(in: .whitespaces)
        if let existing = env[t] { return existing }
        guard let parts = splitTopLevel(t), !parts.isEmpty else { return nil }
        if parts.count == 3, parts[0] == "_", parts[1].hasPrefix("bv"),
            let v = UInt64(parts[1].dropFirst(2)), let w = Int(parts[2]), w >= 1, w <= 64
        {
            return .constant(v, width: w)
        }
        if parts.count == 4, parts[0] == "ite",
            let tVal = evalExpr(parts[2], env: env),
            let eVal = evalExpr(parts[3], env: env),
            tVal.width == eVal.width
        {
            return tVal.join(eVal)
        }
        if parts.count == 3 {
            guard let lhs = evalExpr(parts[1], env: env), let rhs = evalExpr(parts[2], env: env) else { return nil }
            switch parts[0] {
                case "bvand": return lhs.bitAnd(rhs)
                case "bvor": return lhs.bitOr(rhs)
                case "bvadd": return lhs.add(rhs)
                case "bvsub": return lhs.sub(rhs)
                case "bvlshr":
                    if rhs.lo == rhs.hi { return lhs.lshr(byConst: rhs.lo) }
                    return .unknown(width: lhs.width)
                default: return nil
            }
        }
        if parts.count == 2, let opParts = splitTopLevel(parts[0]), opParts.count == 3, opParts[0] == "_",
            opParts[1] == "zero_extend", let ext = Int(opParts[2]),
            let inner = evalExpr(parts[1], env: env), inner.width + ext <= 64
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
        if op == "=", let cur = env[l], let rhs = evalExpr(r, env: env), cur.width == rhs.width {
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
        if let cur = env[l], let rhs = evalExpr(r, env: env) {
            return refineBound(varName: l, cur: cur, op: op, bound: rhs, env: &env)
        }
        // Symmetric refinement when RHS is a variable (e.g. `(bvule (bvadd blen 256) out_len)` => `out_len.lo >= 256`).
        if let curR = env[r], let lhs = evalExpr(l, env: env), let flipped = flipUnsignedOp(op) {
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
                if mustHoldUnsignedAddNoOverflow(lhsExpr: parts[1], rhsExpr: parts[2], env: env) {
                    return true
                }
                guard let lhs = evalExpr(parts[1], env: env), let rhs = evalExpr(parts[2], env: env)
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
        guard let lhs = evalExpr(inner[1], env: env), let rhs = evalExpr(inner[2], env: env) else { return false }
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
        guard let a = evalExpr(aName, env: env), let b = evalExpr(bName, env: env) else { return false }
        return strict ? a.mustBeUnsignedLessThan(b) : a.mustBeUnsignedLessOrEqual(b)
    }

    private static func mustHoldUnsignedAddNoOverflow(
        lhsExpr: String,
        rhsExpr: String,
        env: [String: AbstractBV]
    ) -> Bool {
        guard rhsExpr.trimmingCharacters(in: .whitespaces) == "(_ bv0 1)",
            let extParts = splitTopLevel(lhsExpr), extParts.count == 2,
            let opParts = splitTopLevel(extParts[0]), opParts.count == 4,
            opParts[0] == "_", opParts[1] == "extract",
            let w = Int(opParts[2]), opParts[2] == opParts[3], w >= 1, w <= 64,
            let addParts = splitTopLevel(extParts[1]), addParts.count == 3, addParts[0] == "bvadd",
            let a = unwrapZeroExtend1(addParts[1], env: env),
            let b = unwrapZeroExtend1(addParts[2], env: env),
            a.width == w, b.width == w
        else { return false }
        let (sumHi, overflow) = a.hi.addingReportingOverflow(b.hi)
        return !overflow && sumHi <= Self.widthMask(w)
    }

    private static func unwrapZeroExtend1(_ expr: String, env: [String: AbstractBV]) -> AbstractBV? {
        guard let parts = splitTopLevel(expr), parts.count == 2,
            let opParts = splitTopLevel(parts[0]), opParts.count == 3,
            opParts[0] == "_", opParts[1] == "zero_extend", opParts[2] == "1"
        else { return nil }
        return evalExpr(parts[1], env: env)
    }
}
