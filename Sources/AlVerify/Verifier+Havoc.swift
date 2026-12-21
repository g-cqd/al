internal import AlCheck
internal import AlParse

/// Sound treatment of values the bit-vector encoder does not model.
///
/// Every such value becomes a fresh, unconstrained symbol of the right sort. Substituting a concrete
/// constant instead (the previous behaviour) let false `ensures` clauses be reported as proven.
extension Verifier.SMTContext {
    /// A fresh unconstrained symbol of `type`'s SMT sort.
    mutating func havoc(_ type: AlType, prefix: String = "havoc") -> String {
        let sym = fresh(prefix)
        decls.append("(declare-const \(sym) \(Verifier.smtSort(for: type)))")
        return sym
    }

    /// Assumes `formula` only on the current path (`pathGuard ⇒ formula`).
    ///
    /// A fact that holds after a loop or call inside one branch must not constrain the other branch:
    /// an unguarded assumption that is false there makes every obligation vacuously provable.
    mutating func assume(_ formula: String) {
        if pathGuard.isEmpty {
            assumptions.append("(assert \(formula))")
        } else {
            assumptions.append("(assert (=> (and \(pathGuard.joined(separator: " ")) true) \(formula)))")
        }
    }

    /// Unknown contents for span `base` (written by code the encoder does not see).
    mutating func havocSpanContents(_ base: String, elemType: AlType) {
        let sym = fresh("havoc_arr_\(base)")
        decls.append("(declare-const \(sym) (Array \(Verifier.usizeSort) \(Verifier.smtSort(for: elemType))))")
        spanArrays[base] = sym
        usesArrays = true
    }
}

extension Verifier {
    /// IEEE-754 arithmetic is not modelled: operands are still lowered (for their own obligations) and
    /// the result is unconstrained. Returns `nil` for non-float operations.
    static func lowerFloatBinary(
        op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String? {
        let opTy = inferExprType(lhs, env: env, hint: hint, functions: ctx.functions)
        guard isFloatOperand(lhs, opTy: opTy) || isFloatOperand(rhs, opTy: opTy) else { return nil }
        _ = lowerExpr(lhs, env: env, ctx: &ctx, hint: .f64)
        _ = lowerExpr(rhs, env: env, ctx: &ctx, hint: .f64)
        let isComparison = [.lt, .le, .gt, .ge, .eq, .ne].contains(op)
        return ctx.havoc(isComparison ? .bool : hint, prefix: "float_op")
    }

    private static func isFloatOperand(_ expr: Expr, opTy: AlType) -> Bool {
        let base = opTy.unwrappedSecret
        if base == .f32 || base == .f64 { return true }
        switch expr {
            case .floatLit: return true
            case .cast(_, let target):
                let t = resolveScalarType(target)
                return t == .f32 || t == .f64
            default: return false
        }
    }
}
