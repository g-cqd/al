internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    /// Pure scalar `&&` / `||`: emits `and i1` / `or i1` when RHS cannot produce poison
    /// (enabling LLVM vector `and <N x i1>`), poison-safe `select` when RHS has checked math,
    /// and short-circuit branching when RHS has calls/indexing/div.
    static func emitLogical(isAnd: Bool, lhs: Expr, rhs: Expr, into ir: inout IRBuilder) -> String {
        guard !exprMayHaveEffect(rhs) else { return emitShortCircuit(isAnd: isAnd, lhs: lhs, rhs: rhs, into: &ir) }
        let lVal = emitExpr(lhs, hint: .bool, into: &ir)
        let rVal = emitExpr(rhs, hint: .bool, into: &ir)
        let dst = ir.fresh("op")
        if !exprMayProducePoison(rhs) {
            ir.emit("\(dst) = \(isAnd ? "and" : "or") i1 \(lVal), \(rVal)")
        } else if isAnd {
            ir.emit("\(dst) = select i1 \(lVal), i1 \(rVal), i1 false")
        } else {
            ir.emit("\(dst) = select i1 \(lVal), i1 true, i1 \(rVal)")
        }
        return dst
    }

    static func emitBinary(
        _ op: BinaryOp,
        lhs: Expr,
        rhs: Expr,
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String {
        if op == .and || op == .or {
            return emitLogical(isAnd: op == .and, lhs: lhs, rhs: rhs, into: &ir)
        }

        let opTy = pickBinaryOperandType(op, lhs: lhs, rhs: rhs, ir: ir, hint: hint)
        if op == .eq || op == .ne || op == .equiv, let enumName = enumTypeName(opTy, ir: ir) {
            return emitEnumEquality(enumName, lhs: lhs, rhs: rhs, negate: op == .ne, into: &ir)
        }
        let tyStr = llvmType(opTy)
        let isFloat = opTy == .f32 || opTy == .f64
        let signed = opTy.isSignedInt
        let lRaw = emitExpr(lhs, hint: opTy, into: &ir)
        let lVal = coerceValue(lRaw, from: inferExprType(lhs, ir: ir, hint: opTy), to: opTy, into: &ir)
        let rRaw = emitExpr(rhs, hint: opTy, into: &ir)
        let rVal = coerceValue(rRaw, from: inferExprType(rhs, ir: ir, hint: opTy), to: opTy, into: &ir)
        let dst = ir.fresh("op")
        if isFloat {
            switch op {
                case .add, .addWrap: ir.emit("\(dst) = fadd \(tyStr) \(lVal), \(rVal)")
                case .sub, .subWrap: ir.emit("\(dst) = fsub \(tyStr) \(lVal), \(rVal)")
                case .mul, .mulWrap: ir.emit("\(dst) = fmul \(tyStr) \(lVal), \(rVal)")
                case .div: ir.emit("\(dst) = fdiv \(tyStr) \(lVal), \(rVal)")
                case .mod: ir.emit("\(dst) = frem \(tyStr) \(lVal), \(rVal)")
                case .eq, .equiv: ir.emit("\(dst) = fcmp oeq \(tyStr) \(lVal), \(rVal)")
                case .ne: ir.emit("\(dst) = fcmp une \(tyStr) \(lVal), \(rVal)")
                case .lt: ir.emit("\(dst) = fcmp olt \(tyStr) \(lVal), \(rVal)")
                case .le: ir.emit("\(dst) = fcmp ole \(tyStr) \(lVal), \(rVal)")
                case .gt: ir.emit("\(dst) = fcmp ogt \(tyStr) \(lVal), \(rVal)")
                case .ge: ir.emit("\(dst) = fcmp oge \(tyStr) \(lVal), \(rVal)")
                default: ir.emit("\(dst) = fadd \(tyStr) \(lVal), \(rVal)")
            }
            return dst
        }
        switch op {
            case .add, .sub, .mul:
                let inst = op == .add ? "add" : (op == .sub ? "sub" : "mul")
                return emitCheckedIntArith(op: inst, signed: signed, tyStr: tyStr, lhs: lVal, rhs: rVal, into: &ir)
            case .addSat, .subSat:
                let inst = op == .addSat ? "add" : "sub"
                return emitSaturatingIntArith(op: inst, signed: signed, tyStr: tyStr, lhs: lVal, rhs: rVal, into: &ir)
            case .mulSat:
                return emitSaturatingMul(signed: signed, tyStr: tyStr, lhs: lVal, rhs: rVal, into: &ir)
            case .addWrap: ir.emit("\(dst) = add \(tyStr) \(lVal), \(rVal)")
            case .subWrap: ir.emit("\(dst) = sub \(tyStr) \(lVal), \(rVal)")
            case .mulWrap: ir.emit("\(dst) = mul \(tyStr) \(lVal), \(rVal)")
            case .div, .mod:
                let width = opTy.portableBitWidth ?? 64
                if ir.emitRuntimeChecks {
                    emitDivisionGuards(signed: signed, width: width, tyStr: tyStr, lhs: lVal, rhs: rVal, into: &ir)
                }
                let inst = op == .div ? (signed ? "sdiv" : "udiv") : (signed ? "srem" : "urem")
                ir.emit("\(dst) = \(inst) \(tyStr) \(lVal), \(rVal)")
            case .shl, .shr:
                if ir.emitRuntimeChecks {
                    emitShiftGuard(width: opTy.portableBitWidth ?? 64, tyStr: tyStr, amount: rVal, into: &ir)
                }
                ir.emit("\(dst) = \(op == .shl ? "shl" : (signed ? "ashr" : "lshr")) \(tyStr) \(lVal), \(rVal)")
            case .bitAnd: ir.emit("\(dst) = and \(tyStr) \(lVal), \(rVal)")
            case .bitOr: ir.emit("\(dst) = or \(tyStr) \(lVal), \(rVal)")
            case .bitXor: ir.emit("\(dst) = xor \(tyStr) \(lVal), \(rVal)")
            case .eq, .equiv: ir.emit("\(dst) = icmp eq \(tyStr) \(lVal), \(rVal)")
            case .ne: ir.emit("\(dst) = icmp ne \(tyStr) \(lVal), \(rVal)")
            case .lt: ir.emit("\(dst) = icmp \(signed ? "slt" : "ult") \(tyStr) \(lVal), \(rVal)")
            case .le: ir.emit("\(dst) = icmp \(signed ? "sle" : "ule") \(tyStr) \(lVal), \(rVal)")
            case .gt: ir.emit("\(dst) = icmp \(signed ? "sgt" : "ugt") \(tyStr) \(lVal), \(rVal)")
            case .ge: ir.emit("\(dst) = icmp \(signed ? "sge" : "uge") \(tyStr) \(lVal), \(rVal)")
            default: ir.emit("\(dst) = add \(tyStr) \(lVal), \(rVal)")
        }
        return dst
    }
}
