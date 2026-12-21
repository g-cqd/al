internal import AlCheck
internal import AlParse

/// Cast, binary arithmetic, and overflow SMT-LIB2 lowering.
extension Verifier {
    static func lowerCast(
        inner: Expr,
        targetTy: TypeExpr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        let dstTy = resolveScalarType(targetTy)
        // A literal-only operand is evaluated at 128 bits for 128-bit targets, else 64 bits (matching LLVM).
        let literalSrc: AlType =
            (dstTy.unwrappedSecret == .u128 || dstTy.unwrappedSecret == .i128)
            ? dstTy.unwrappedSecret : (dstTy.isSignedInt ? .i64 : .u64)
        let srcTy: AlType =
            isLiteralOnlyExpr(inner)
            ? literalSrc : inferExprType(inner, env: env, hint: hint, functions: ctx.functions)
        let srcW = srcTy.portableBitWidth ?? 32
        let dstW = dstTy.portableBitWidth ?? 32
        let val = lowerExpr(inner, env: env, ctx: &ctx, hint: srcTy)
        if srcW == dstW { return val }
        if srcW < dstW {
            let ext = srcTy.isSignedInt ? "sign_extend" : "zero_extend"
            return "((_ \(ext) \(dstW - srcW)) \(val))"
        }
        return "((_ extract \(dstW - 1) 0) \(val))"
    }

    static func resolveScalarType(_ ty: TypeExpr) -> AlType {
        switch ty {
            case .secret(let i), .untrusted(let i), .linear(let i), .optional(let i): return resolveScalarType(i)
            case .named(let n, let args):
                switch n {
                    case "bool": return .bool
                    case "u8": return .u8
                    case "u16": return .u16
                    case "u32": return .u32
                    case "u64": return .u64
                    case "u128": return .u128
                    case "i128": return .i128
                    case "usize": return .usize
                    case "i64": return .i64
                    case "f32": return .f32
                    case "f64": return .f64
                    case "Simd2": return .simd(lanes: 2, elem: args.first.map(resolveScalarType) ?? .u64)
                    case "Simd4": return .simd(lanes: 4, elem: args.first.map(resolveScalarType) ?? .u32)
                    case "Simd16": return .simd(lanes: 16, elem: args.first.map(resolveScalarType) ?? .u8)
                    default: return .i32
                }
            default: return .i32
        }
    }

    static func coerceBitVec(_ smt: String, from srcTy: AlType, to dstTy: AlType) -> String {
        guard let srcW = srcTy.portableBitWidth, let dstW = dstTy.portableBitWidth, srcW != dstW else { return smt }
        if srcW < dstW {
            let ext = srcTy.isSignedInt ? "sign_extend" : "zero_extend"
            return "((_ \(ext) \(dstW - srcW)) \(smt))"
        }
        return "((_ extract \(dstW - 1) 0) \(smt))"
    }

    static func lowerCoercedExpr(
        _ expr: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) -> String {
        let raw = lowerExpr(expr, env: env, ctx: &ctx, hint: targetType)
        if isLiteralOnlyExpr(expr) { return raw }
        let srcTy = inferExprType(expr, env: env, hint: targetType, functions: ctx.functions)
        if srcTy.unwrappedSecret == .bool || targetType.unwrappedSecret == .bool { return raw }
        return coerceBitVec(raw, from: srcTy, to: targetType)
    }

    /// Operand type of a binary operator. A literal-only operand (`7`, `(7 & 1)`, `(255 % 1)`) takes its width from
    /// the other side. When both are literal-only, a comparison is evaluated as `i64` and arithmetic takes the
    /// context's integer type, else `i64` (the code generator's rule, see `LLVMEmitter.pickBinaryOperandType`).
    /// When one side losslessly widens to the other (`u8 +% u64`), promote to the wider type.
    static func binaryOperandType(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        env: [String: SMTBinding],
        ctx: SMTContext,
        hint: AlType
    ) -> AlType {
        if isLiteralOnlyExpr(lhs), isLiteralOnlyExpr(rhs) {
            let isComparison = [.eq, .ne, .lt, .le, .gt, .ge, .equiv].contains(op)
            return !isComparison && hint.portableBitWidth != nil ? hint : .i64
        } else if isLiteralOnlyExpr(lhs) {
            return inferExprType(rhs, env: env, hint: hint, functions: ctx.functions)
        } else if isLiteralOnlyExpr(rhs) {
            return inferExprType(lhs, env: env, hint: hint, functions: ctx.functions)
        } else {
            let lt = inferExprType(lhs, env: env, hint: hint, functions: ctx.functions)
            let rt = inferExprType(rhs, env: env, hint: hint, functions: ctx.functions)
            return lt.canLosslesslyWiden(to: rt) ? rt : lt
        }
    }

    static func lowerUnary(
        op: UnaryOp,
        inner: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        let innerTy = inferExprType(inner, env: env, hint: hint, functions: ctx.functions)
        let lowered = lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
        switch op {
            case .neg:
                if innerTy.isSignedInt {
                    switch inner {
                        case .intLit, .bigIntLit:
                            // Literal negative constants like `-1`, `-9223372036854775808` (`i64.min`), `-170141183460469231731687303715884105728` (`i128.min`) are literal syntax, not runtime negation!
                            break
                        default:
                            if let width = innerTy.portableBitWidth {
                                let minVal = "(concat #b1 (_ bv0 \(width - 1)))"
                                ctx.addSafety(
                                    name: "signed_neg_no_overflow",
                                    condition: "(not (= \(lowered) \(minVal)))"
                                )
                            }
                    }
                }
                return "(bvneg \(lowered))"
            case .not: return "(not \(lowered))"
            case .bitNot: return "(bvnot \(lowered))"
        }
    }

    static func lowerBinary(
        op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String {
        if op == .and || op == .or || op == .imply {
            let lSMT = lowerExpr(lhs, env: env, ctx: &ctx, hint: .bool)
            if op == .and {
                ctx.pathGuard.append(lSMT)
                let rSMT = lowerExpr(rhs, env: env, ctx: &ctx, hint: .bool)
                ctx.pathGuard.removeLast()
                return "(and \(lSMT) \(rSMT))"
            }
            if op == .or {
                ctx.pathGuard.append("(not \(lSMT))")
                let rSMT = lowerExpr(rhs, env: env, ctx: &ctx, hint: .bool)
                ctx.pathGuard.removeLast()
                return "(or \(lSMT) \(rSMT))"
            }
            ctx.pathGuard.append(lSMT)
            let rSMT = lowerExpr(rhs, env: env, ctx: &ctx, hint: .bool)
            ctx.pathGuard.removeLast()
            return "(=> \(lSMT) \(rSMT))"
        }
        let (lhs, rhs) = resolvingContextualOperand(lhs, rhs, env: env, ctx: ctx)
        let opTy = binaryOperandType(op, lhs: lhs, rhs: rhs, env: env, ctx: ctx, hint: hint)
        let width = opTy.portableBitWidth ?? (hint.portableBitWidth ?? 32)
        let signed = opTy.isSignedInt
        if let floatResult = lowerFloatBinary(op: op, lhs: lhs, rhs: rhs, env: env, ctx: &ctx, hint: hint) {
            return floatResult
        }
        let lSMT = lowerCoercedExpr(lhs, env: env, ctx: &ctx, targetType: opTy)
        let rSMT = lowerCoercedExpr(rhs, env: env, ctx: &ctx, targetType: opTy)

        switch op {
            case .add:
                emitAddOverflowCheck(l: lSMT, r: rSMT, width: width, signed: signed, ctx: &ctx)
                return "(bvadd \(lSMT) \(rSMT))"
            case .sub:
                emitSubOverflowCheck(l: lSMT, r: rSMT, width: width, signed: signed, ctx: &ctx)
                return "(bvsub \(lSMT) \(rSMT))"
            case .mul:
                emitMulOverflowCheck(l: lSMT, r: rSMT, width: width, signed: signed, ctx: &ctx)
                return "(bvmul \(lSMT) \(rSMT))"
            case .mulWrap: return "(bvmul \(lSMT) \(rSMT))"
            case .mulSat: return lowerMulSat(l: lSMT, r: rSMT, width: width, signed: signed)
            case .addWrap: return "(bvadd \(lSMT) \(rSMT))"
            case .subWrap: return "(bvsub \(lSMT) \(rSMT))"
            case .addSat: return lowerAddSat(l: lSMT, r: rSMT, width: width, signed: signed)
            case .subSat: return lowerSubSat(l: lSMT, r: rSMT, width: width, signed: signed)
            case .div:
                ctx.addSafety(name: "div_by_zero", condition: "(not (= \(rSMT) \(bvConst(0, width: width))))")
                if signed { addSignedDivisionSafety(l: lSMT, r: rSMT, width: width, ctx: &ctx) }
                return signed ? "(bvsdiv \(lSMT) \(rSMT))" : "(bvudiv \(lSMT) \(rSMT))"
            case .mod:
                ctx.addSafety(name: "mod_by_zero", condition: "(not (= \(rSMT) \(bvConst(0, width: width))))")
                if signed { addSignedDivisionSafety(l: lSMT, r: rSMT, width: width, ctx: &ctx) }
                return signed ? "(bvsrem \(lSMT) \(rSMT))" : "(bvurem \(lSMT) \(rSMT))"
            case .shl:
                ctx.addSafety(
                    name: "shift_in_bounds",
                    condition: "(bvult \(rSMT) \(bvConst(Int64(width), width: width)))"
                )
                return "(bvshl \(lSMT) \(rSMT))"
            case .shr:
                ctx.addSafety(
                    name: "shift_in_bounds",
                    condition: "(bvult \(rSMT) \(bvConst(Int64(width), width: width)))"
                )
                return signed ? "(bvashr \(lSMT) \(rSMT))" : "(bvlshr \(lSMT) \(rSMT))"
            case .bitAnd: return "(bvand \(lSMT) \(rSMT))"
            case .bitOr: return "(bvor \(lSMT) \(rSMT))"
            case .bitXor: return "(bvxor \(lSMT) \(rSMT))"
            case .eq, .equiv: return "(= \(lSMT) \(rSMT))"
            case .ne: return "(not (= \(lSMT) \(rSMT)))"
            case .lt: return signed ? "(bvslt \(lSMT) \(rSMT))" : "(bvult \(lSMT) \(rSMT))"
            case .le: return signed ? "(bvsle \(lSMT) \(rSMT))" : "(bvule \(lSMT) \(rSMT))"
            case .gt: return signed ? "(bvsgt \(lSMT) \(rSMT))" : "(bvugt \(lSMT) \(rSMT))"
            case .ge: return signed ? "(bvsge \(lSMT) \(rSMT))" : "(bvuge \(lSMT) \(rSMT))"
            case .and: return "(and \(lSMT) \(rSMT))"
            case .or: return "(or \(lSMT) \(rSMT))"
            case .imply: return "(=> \(lSMT) \(rSMT))"
            case .coalesce: return lSMT
        }
    }

    private static func lowerAddSat(l: String, r: String, width: Int, signed: Bool) -> String {
        if signed {
            let sum = "(bvadd ((_ sign_extend 1) \(l)) ((_ sign_extend 1) \(r)))"
            let maxS = "(concat #b0 (bvnot (_ bv0 \(width - 1))))"
            let minS = "(concat #b1 (_ bv0 \(width - 1)))"
            let maxExt = "((_ sign_extend 1) \(maxS))"
            let minExt = "((_ sign_extend 1) \(minS))"
            return "(ite (bvsgt \(sum) \(maxExt)) \(maxS) (ite (bvslt \(sum) \(minExt)) \(minS) (bvadd \(l) \(r))))"
        }
        let sum = "(bvadd ((_ zero_extend 1) \(l)) ((_ zero_extend 1) \(r)))"
        let maxVal = bvConst(Int64(-1), width: width)
        let ovf = "(= ((_ extract \(width) \(width)) \(sum)) (_ bv1 1))"
        return "(ite \(ovf) \(maxVal) (bvadd \(l) \(r)))"
    }

    private static func lowerSubSat(l: String, r: String, width: Int, signed: Bool) -> String {
        if signed {
            let diff = "(bvsub ((_ sign_extend 1) \(l)) ((_ sign_extend 1) \(r)))"
            let maxS = "(concat #b0 (bvnot (_ bv0 \(width - 1))))"
            let minS = "(concat #b1 (_ bv0 \(width - 1)))"
            let maxExt = "((_ sign_extend 1) \(maxS))"
            let minExt = "((_ sign_extend 1) \(minS))"
            return "(ite (bvsgt \(diff) \(maxExt)) \(maxS) (ite (bvslt \(diff) \(minExt)) \(minS) (bvsub \(l) \(r))))"
        }
        return "(ite (bvult \(l) \(r)) \(bvConst(0, width: width)) (bvsub \(l) \(r)))"
    }

    private static func lowerMulSat(l: String, r: String, width: Int, signed: Bool) -> String {
        if signed {
            let prod = "(bvmul ((_ sign_extend \(width)) \(l)) ((_ sign_extend \(width)) \(r)))"
            let maxS = "(concat #b0 (bvnot (_ bv0 \(width - 1))))"
            let minS = "(concat #b1 (_ bv0 \(width - 1)))"
            let maxExt = "((_ sign_extend \(width)) \(maxS))"
            let minExt = "((_ sign_extend \(width)) \(minS))"
            return
                "(ite (bvsgt \(prod) \(maxExt)) \(maxS) (ite (bvslt \(prod) \(minExt)) \(minS) ((_ extract \(width - 1) 0) \(prod))))"
        }
        let prod = "(bvmul ((_ zero_extend \(width)) \(l)) ((_ zero_extend \(width)) \(r)))"
        let hi = "((_ extract \(2 * width - 1) \(width)) \(prod))"
        let maxVal = bvConst(Int64(-1), width: width)
        return "(ite (= \(hi) \(bvConst(0, width: width))) ((_ extract \(width - 1) 0) \(prod)) \(maxVal))"
    }

    static func emitAssignOverflowCheck(
        op: AssignOp,
        lhs: String,
        rhs: String,
        type: AlType,
        ctx: inout SMTContext
    ) {
        guard let width = type.portableBitWidth else { return }
        let signed = type.isSignedInt
        switch op {
            case .add: emitAddOverflowCheck(l: lhs, r: rhs, width: width, signed: signed, ctx: &ctx)
            case .sub: emitSubOverflowCheck(l: lhs, r: rhs, width: width, signed: signed, ctx: &ctx)
            case .mul: emitMulOverflowCheck(l: lhs, r: rhs, width: width, signed: signed, ctx: &ctx)
            default: break
        }
    }

    private static func emitAddOverflowCheck(l: String, r: String, width: Int, signed: Bool, ctx: inout SMTContext) {
        if signed {
            let sum = "(bvadd ((_ sign_extend 1) \(l)) ((_ sign_extend 1) \(r)))"
            let topBit = "((_ extract \(width) \(width)) \(sum))"
            let signBit = "((_ extract \(width - 1) \(width - 1)) \(sum))"
            ctx.addSafety(name: "signed_add_no_overflow", condition: "(= \(topBit) \(signBit))")
        } else {
            let sum = "(bvadd ((_ zero_extend 1) \(l)) ((_ zero_extend 1) \(r)))"
            ctx.addSafety(
                name: "unsigned_add_no_overflow",
                condition: "(= ((_ extract \(width) \(width)) \(sum)) (_ bv0 1))"
            )
        }
    }

    private static func emitSubOverflowCheck(l: String, r: String, width: Int, signed: Bool, ctx: inout SMTContext) {
        if signed {
            let diff = "(bvsub ((_ sign_extend 1) \(l)) ((_ sign_extend 1) \(r)))"
            let topBit = "((_ extract \(width) \(width)) \(diff))"
            let signBit = "((_ extract \(width - 1) \(width - 1)) \(diff))"
            ctx.addSafety(name: "signed_sub_no_overflow", condition: "(= \(topBit) \(signBit))")
        } else {
            ctx.addSafety(name: "unsigned_sub_no_underflow", condition: "(bvuge \(l) \(r))")
        }
    }

    private static func emitMulOverflowCheck(l: String, r: String, width: Int, signed: Bool, ctx: inout SMTContext) {
        if signed {
            let prod = "(bvmul ((_ sign_extend \(width)) \(l)) ((_ sign_extend \(width)) \(r)))"
            let trunc = "((_ sign_extend \(width)) ((_ extract \(width - 1) 0) \(prod)))"
            ctx.addSafety(name: "signed_mul_no_overflow", condition: "(= \(prod) \(trunc))")
        } else {
            let prod = "(bvmul ((_ zero_extend \(width)) \(l)) ((_ zero_extend \(width)) \(r)))"
            let hi = "((_ extract \(2 * width - 1) \(width)) \(prod))"
            ctx.addSafety(name: "unsigned_mul_no_overflow", condition: "(= \(hi) \(bvConst(0, width: width)))")
        }
    }

    /// Signed `MIN / -1` and `MIN % -1` overflow (LLVM `sdiv`/`srem` are undefined there; x86 `idiv` faults), even
    /// though SMT-LIB's `bvsdiv`/`bvsrem` define them.
    static func addSignedDivisionSafety(l: String, r: String, width: Int, ctx: inout SMTContext) {
        let minValue = "(concat #b1 (_ bv0 \(width - 1)))"
        let minusOne = "(bvnot (_ bv0 \(width)))"
        ctx.addSafety(name: "signed_div_overflow", condition: "(not (and (= \(l) \(minValue)) (= \(r) \(minusOne))))")
    }
}
