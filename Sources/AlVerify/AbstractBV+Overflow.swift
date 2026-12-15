internal import Foundation

/// Sound O(1) overflow & division-safety obligation dischargers for `AbstractBV`
/// (unsigned add/mul overflow, signed add/sub/mul overflow, signed `MIN / -1` safety).
extension AbstractBV {
    static func mustHoldOverflowEquality(
        lhsExpr: String,
        rhsExpr: String,
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> Bool {
        if mustHoldUnsignedAddNoOverflow(lhsExpr: lhsExpr, rhsExpr: rhsExpr, env: env, arrays: arrays) {
            return true
        }
        if mustHoldUnsignedMulNoOverflow(lhsExpr: lhsExpr, rhsExpr: rhsExpr, env: env, arrays: arrays) {
            return true
        }
        if mustHoldSignedAddSubNoOverflow(lhsExpr: lhsExpr, rhsExpr: rhsExpr, env: env, arrays: arrays) {
            return true
        }
        if mustHoldSignedMulNoOverflow(lhsExpr: lhsExpr, rhsExpr: rhsExpr, env: env, arrays: arrays) {
            return true
        }
        return false
    }

    /// Sound O(1) check for `(= ((_ extract W W) (bvadd ((_ zero_extend 1) a) ((_ zero_extend 1) b))) (_ bv0 1))`.
    static func mustHoldUnsignedAddNoOverflow(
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
            let a = unwrapExtend(addParts[1], kind: "zero_extend", amount: 1, env: env, arrays: arrays),
            let b = unwrapExtend(addParts[2], kind: "zero_extend", amount: 1, env: env, arrays: arrays),
            a.width == w, b.width == w
        else { return false }
        let (sumHi, overflow) = a.hi.addingReportingOverflow(b.hi)
        return !overflow && sumHi <= Self.widthMask(w)
    }

    /// Sound O(1) check for `(= ((_ extract 2W-1 W) (bvmul ((_ zero_extend W) a) ((_ zero_extend W) b))) (_ bv0 W))`.
    static func mustHoldUnsignedMulNoOverflow(
        lhsExpr: String,
        rhsExpr: String,
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> Bool {
        guard let extParts = splitTopLevel(lhsExpr), extParts.count == 2,
            let opParts = splitTopLevel(extParts[0]), opParts.count == 4,
            opParts[0] == "_", opParts[1] == "extract",
            let hiBit = Int(opParts[2]), let w = Int(opParts[3]),
            w >= 1, w <= 64, hiBit == 2 * w - 1,
            rhsExpr.trimmingCharacters(in: .whitespaces) == "(_ bv0 \(w))",
            let mulParts = splitTopLevel(extParts[1]), mulParts.count == 3, mulParts[0] == "bvmul",
            let a = unwrapExtend(mulParts[1], kind: "zero_extend", amount: w, env: env, arrays: arrays),
            let b = unwrapExtend(mulParts[2], kind: "zero_extend", amount: w, env: env, arrays: arrays),
            a.width == w, b.width == w
        else { return false }
        return UInt128(a.hi) * UInt128(b.hi) <= UInt128(Self.widthMask(w))
    }

    /// Sound O(1) check for signed add/sub overflow:
    /// `(= ((_ extract W W) (bvadd|bvsub ((_ sign_extend 1) a) ((_ sign_extend 1) b))) ((_ extract W-1 W-1) ...))`.
    static func mustHoldSignedAddSubNoOverflow(
        lhsExpr: String,
        rhsExpr: String,
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> Bool {
        guard let lExt = splitTopLevel(lhsExpr), lExt.count == 2,
            let rExt = splitTopLevel(rhsExpr), rExt.count == 2,
            lExt[1] == rExt[1],
            let lOp = splitTopLevel(lExt[0]), lOp.count == 4, lOp[0] == "_", lOp[1] == "extract",
            let rOp = splitTopLevel(rExt[0]), rOp.count == 4, rOp[0] == "_", rOp[1] == "extract",
            let w = Int(lOp[2]), lOp[2] == lOp[3],
            let wm1 = Int(rOp[2]), rOp[2] == rOp[3],
            w >= 2, w <= 64, wm1 == w - 1,
            let bin = splitTopLevel(lExt[1]), bin.count == 3, bin[0] == "bvadd" || bin[0] == "bvsub",
            let a = unwrapExtend(bin[1], kind: "sign_extend", amount: 1, env: env, arrays: arrays),
            let b = unwrapExtend(bin[2], kind: "sign_extend", amount: 1, env: env, arrays: arrays),
            a.width == w, b.width == w
        else { return false }
        let sMin = Int128(Self.signedMin(w))
        let sMax = Int128(Self.signedMax(w))
        if bin[0] == "bvadd" {
            let lo = Int128(a.sLo) + Int128(b.sLo)
            let hi = Int128(a.sHi) + Int128(b.sHi)
            return lo >= sMin && hi <= sMax
        }
        let lo = Int128(a.sLo) - Int128(b.sHi)
        let hi = Int128(a.sHi) - Int128(b.sLo)
        return lo >= sMin && hi <= sMax
    }

    /// Sound O(1) check for signed multiply overflow:
    /// `(= prod ((_ sign_extend W) ((_ extract W-1 0) prod)))` where `prod = (bvmul ((_ sign_extend W) a) ((_ sign_extend W) b))`.
    static func mustHoldSignedMulNoOverflow(
        lhsExpr: String,
        rhsExpr: String,
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> Bool {
        guard let mulParts = splitTopLevel(lhsExpr), mulParts.count == 3, mulParts[0] == "bvmul",
            let rSext = splitTopLevel(rhsExpr), rSext.count == 2,
            let sextOp = splitTopLevel(rSext[0]), sextOp.count == 3,
            sextOp[0] == "_", sextOp[1] == "sign_extend", let w = Int(sextOp[2]), w >= 2, w <= 64,
            let rExt = splitTopLevel(rSext[1]), rExt.count == 2,
            rExt[1] == lhsExpr,
            let extOp = splitTopLevel(rExt[0]), extOp.count == 4,
            extOp[0] == "_", extOp[1] == "extract", extOp[2] == "\(w - 1)", extOp[3] == "0",
            let a = unwrapExtend(mulParts[1], kind: "sign_extend", amount: w, env: env, arrays: arrays),
            let b = unwrapExtend(mulParts[2], kind: "sign_extend", amount: w, env: env, arrays: arrays),
            a.width == w, b.width == w
        else { return false }
        let sMin = Int128(Self.signedMin(w))
        let sMax = Int128(Self.signedMax(w))
        let p1 = Int128(a.sLo) * Int128(b.sLo)
        let p2 = Int128(a.sLo) * Int128(b.sHi)
        let p3 = Int128(a.sHi) * Int128(b.sLo)
        let p4 = Int128(a.sHi) * Int128(b.sHi)
        return min(min(p1, p2), min(p3, p4)) >= sMin && max(max(p1, p2), max(p3, p4)) <= sMax
    }

    /// Sound O(1) check for `(not (and (= l MIN) (= r -1)))` (signed `MIN / -1` division safety).
    static func mustHoldSignedDivNoOverflow(
        innerExpr: String,
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> Bool {
        guard let parts = splitTopLevel(innerExpr), parts.count == 3, parts[0] == "and",
            let eqL = splitTopLevel(parts[1]), eqL.count == 3, eqL[0] == "=",
            let eqR = splitTopLevel(parts[2]), eqR.count == 3, eqR[0] == "="
        else { return false }
        if let lv = evalExpr(eqL[1], env: env, arrays: arrays),
            let minV = evalExpr(eqL[2], env: env, arrays: arrays),
            lv.mustBeNotEqual(minV)
        {
            return true
        }
        if let rv = evalExpr(eqR[1], env: env, arrays: arrays),
            let minusOne = evalExpr(eqR[2], env: env, arrays: arrays),
            rv.mustBeNotEqual(minusOne)
        {
            return true
        }
        return false
    }

    private static func unwrapExtend(
        _ expr: String,
        kind: String,
        amount: Int,
        env: [String: AbstractBV],
        arrays: [String: Int]
    ) -> AbstractBV? {
        guard let parts = splitTopLevel(expr), parts.count == 2,
            let opParts = splitTopLevel(parts[0]), opParts.count == 3,
            opParts[0] == "_", opParts[1] == kind, Int(opParts[2]) == amount
        else { return nil }
        return evalExpr(parts[1], env: env, arrays: arrays)
    }
}
