internal import AlParse

extension Checker {
    static func structTypeName(_ ty: AlType) -> String? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n): return n
            default: return nil
        }
    }

    static func checkAssignStmt(target: String, op: AssignOp, val: Expr, ctx: inout FunctionContext) {
        checkConcurrentCapture(target, ctx: &ctx)
        rejectWriteToConstant(targetExpr(target), what: "assign to", ctx: &ctx)
        checkMutable(target, what: "assign to", ctx: &ctx)
        invalidateBorrows(of: target, ctx: &ctx)
        let rhsTy = checkExpr(val, ctx: &ctx)
        if op == .set { checkLinearReassignment(target, value: rhsTy, ctx: &ctx) }
        if let lhsTy = ctx.env[target] {
            if ctx.mutParamNames.contains(target),
                case .span = lhsTy.unwrappedSecret,
                exprIsStackBackedSpan(val, ctx: ctx)
            {
                ctx.error(
                    "cannot assign stack-backed Span into caller-owned 'inout' parameter '\(target)' (stack memory would dangle on return)"
                )
            }
            if ctx.mutParamNames.contains(target),
                let ownerName = structTypeName(lhsTy), ctx.structLayouts[ownerName]?.isLocal == true
            {
                ctx.error(
                    "cannot assign local struct '\(ownerName)' into caller-owned 'mut' parameter '\(target)' (stack buffers inside it would dangle on return)"
                )
            }
            checkConcreteTypeCompatibility(
                expected: lhsTy,
                actual: rhsTy,
                actualExpr: val,
                what: "assignment to '\(target)'",
                ctx: &ctx
            )
            checkAssignLiteralFits(val, op: op, as: lhsTy, target: target, ctx: &ctx)
            updateReadOnlySpanBacking(name: target, type: lhsTy, from: val, isReassign: true, ctx: &ctx)
            if rhsTy.isSecret && !lhsTy.isSecret {
                ctx.error("cannot assign 'secret' value to public variable '\(target)'")
            }
            if rhsTy.isUntrusted && !lhsTy.isUntrusted {
                ctx.error(
                    "cannot assign 'untrusted' value to trusted variable '\(target)' without 'reflect.endorse(...)'"
                )
            }
        } else if !isKnownConstant(target, ctx: ctx) {
            ctx.error("assignment to undeclared identifier '\(target)'")
        }
        recordBorrowRef(binding: target, from: val, ctx: &ctx)
        updateInputSpanDerived(binding: target, from: val, ctx: &ctx)
    }

    static func checkMember(base: Expr, name: String, ctx: inout FunctionContext) -> AlType {
        checkMemberAccess(base: base, name: name, ctx: &ctx)
    }

    static func checkIndex(base: Expr, idx: Expr, ctx: inout FunctionContext) -> AlType {
        let baseTy = checkExpr(base, ctx: &ctx)
        let idxTy = checkExpr(idx, ctx: &ctx)
        if idxTy.isSecret {
            ctx.error("secret value cannot be used as an array/span index (cache timing side-channel)")
        }
        if idxTy.isUntrusted {
            ctx.error(
                "untrusted value cannot be used as an array/span index without bounds validation and 'reflect.endorse(...)'"
            )
        }
        if let baseLen = evalConstSpanLen(base, ctx: ctx), let idxVal = evalConstInt(idx) {
            if idxVal < 0 || idxVal >= baseLen {
                ctx.error("compile-time index out of bounds: index \(idxVal) for span of length \(baseLen)")
            }
        }
        if case .span(let elem) = baseTy.unwrappedSecret { return elem }
        if isUnsizedStr(base, baseTy, ctx: ctx) { ctx.error(unsupportedStrAccess) }
        return .u8
    }
}
