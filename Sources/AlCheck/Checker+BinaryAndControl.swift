internal import AlParse

extension Checker {
    static func checkBinary(op: BinaryOp, lhs: Expr, rhs: Expr, ctx: inout FunctionContext) -> AlType {
        let lt = checkExpr(lhs, ctx: &ctx)
        let consumedByLeft = ctx.consumedLinear
        let rt = checkExpr(rhs, ctx: &ctx)
        if op == .and || op == .or {
            if lt.isSecret {
                ctx.error(
                    "cannot short-circuit '\(op == .and ? "&&" : "||")' on 'secret bool' (branch leaks secret via timing); use bitwise '&' or '|'"
                )
            }
            // The right operand runs only when the left one does not decide: a value consumed there may leak.
            for name in ctx.consumedLinear.subtracting(consumedByLeft).sorted() {
                ctx.error(
                    "linear value '\(name)' cannot be consumed in the right operand of '\(op == .and ? "&&" : "||")': that operand does not always run"
                )
            }
        }
        if op == .coalesce {
            ctx.error("operator '??' requires an optional left-hand operand")
        }
        let anySecret = lt.isSecret || rt.isSecret
        let anyUntrusted = lt.isUntrusted || rt.isUntrusted
        if anySecret && (op == .div || op == .mod) {
            ctx.error("variable-time division/modulo on 'secret' values is forbidden")
        }
        let lu = lt.unwrappedSecret
        let ru = rt.unwrappedSecret
        if op == .and || op == .or, lu.unwrappedUntrusted.isInt || ru.unwrappedUntrusted.isInt {
            ctx.error("operator '\(op == .and ? "&&" : "||")' needs 'bool' operands, got an integer")
        }
        checkConstantOperands(op: op, lhs: lhs, rhs: rhs, lhsType: lu, rhsType: ru, ctx: &ctx)
        switch op {
            case .eq, .ne, .coalesce:
                break
            default:
                if case .enumType(let eName) = lu {
                    ctx.error(
                        "cannot apply operator to enum/optional value of type '\(eName)' without unwrapping"
                    )
                } else if case .enumType(let eName) = ru {
                    ctx.error(
                        "cannot apply operator to enum/optional value of type '\(eName)' without unwrapping"
                    )
                }
        }
        let baseResult: AlType
        switch op {
            case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv:
                baseResult = .bool
            default:
                baseResult = resolveBinaryResultType(op: op, lhs: lhs, rhs: rhs, lu: lu, ru: ru)
        }
        var out = anySecret ? AlType.secret(baseResult) : baseResult
        if anyUntrusted { out = .untrusted(out) }
        return out
    }

    static func checkCast(inner: Expr, targetTy: TypeExpr, ctx: inout FunctionContext) -> AlType {
        let src = checkExpr(inner, ctx: &ctx)
        let dst = resolveType(targetTy, linearTypes: ctx.linearTypes, fn: ctx.fnName, into: &ctx.diagnostics)
        if src.isSecret && !dst.isSecret {
            ctx.error("cannot cast 'secret' value to public type '\(dst)'")
        }
        if src.isUntrusted && !dst.isUntrusted {
            ctx.error("cannot cast 'untrusted' value to trusted type '\(dst)' without 'reflect.endorse(...)'")
        }
        checkCastLiteral(inner: inner, dst: dst, ctx: &ctx)
        return dst
    }

    static func checkIf(cond: Expr, thenB: BlockExpr, elseB: BlockExpr?, ctx: inout FunctionContext) -> AlType {
        recordCondition(cond, ctx: &ctx)
        if checkExpr(cond, ctx: &ctx).isSecret {
            ctx.error("branching on a 'secret' condition is forbidden (timing side-channel)")
        }
        let branches = [thenB] + (elseB.map { [$0] } ?? [])
        let outcomes = checkBranches(
            branches,
            hasImplicitEmptyBranch: elseB == nil,
            construct: "if",
            ctx: &ctx
        )
        return checkBranchLiterals(
            exprs: branches.map(\.trailingExpr),
            types: outcomes.map(\.type),
            what: "branch of 'if'",
            ctx: &ctx
        ) ?? outcomes.first?.type ?? .void
    }

    static func checkSwitch(subject: Expr, arms: [SwitchArm], ctx: inout FunctionContext) -> AlType {
        let subjectTy = checkExpr(subject, ctx: &ctx)
        if subjectTy.isSecret {
            ctx.error("switching on a 'secret' value is forbidden (timing side-channel)")
        }
        let enumLayout: EnumLayout? =
            if case .enumType(let enumName) = subjectTy.unwrappedSecret {
                ctx.enumLayouts[enumName]
            } else {
                nil
            }

        var hasCatchAll = false
        var coveredCases: Set<String> = []
        var outTy: AlType = .void
        // Taking a linear enum apart consumes it: its payloads pass to the arms.
        let payloads = beginLinearSwitch(subject, type: subjectTy, ctx: &ctx)
        let savedLinear = (unconsumed: ctx.unconsumedLinear, consumed: ctx.consumedLinear)
        let savedBorrowed = ctx.borrowedLinearParams
        let savedCopyable = ctx.consumedCopyable
        var copyableAfter = savedCopyable
        var outcomes: [BranchOutcome] = []

        for arm in arms {
            ctx.unconsumedLinear = savedLinear.unconsumed
            ctx.consumedLinear = savedLinear.consumed
            ctx.consumedCopyable = savedCopyable
            let savedEnv = ctx.env
            let bound = bindSwitchPatterns(arm, of: (enumLayout, subjectTy), payloads: payloads, ctx: &ctx)
            hasCatchAll = hasCatchAll || bound.isCatchAll
            coveredCases.formUnion(bound.cases)
            let armTy = checkBlock(arm.body, ctx: &ctx)
            endLinearPayloads(bound.linearBindings, exits: blockAlwaysExits(arm.body), ctx: &ctx)
            ctx.borrowedLinearParams = savedBorrowed
            let fallsThrough = !blockAlwaysExits(arm.body)
            if fallsThrough { copyableAfter.formUnion(ctx.consumedCopyable) }
            if fallsThrough || outTy == .void {
                outTy = armTy
            }
            outcomes.append(
                BranchOutcome(
                    fallsThrough: fallsThrough,
                    unconsumed: ctx.unconsumedLinear,
                    consumed: ctx.consumedLinear,
                    type: armTy
                )
            )
            ctx.env = savedEnv
        }
        joinLinearBranches(
            outcomes,
            hasImplicitEmptyBranch: !hasCatchAll && enumLayout == nil,
            saved: savedLinear,
            construct: "switch",
            ctx: &ctx
        )
        ctx.consumedCopyable = copyableAfter

        if let layout = enumLayout, !hasCatchAll {
            let missing = layout.cases.map(\.name).filter { !coveredCases.contains($0) }
            if !missing.isEmpty {
                ctx.error(
                    "non-exhaustive switch on enum '\(layout.name)': missing case(s): \(missing.joined(separator: ", "))"
                )
            }
        }
        return checkBranchLiterals(
            exprs: arms.map(\.body.trailingExpr),
            types: outcomes.map(\.type),
            what: "arm of 'switch'",
            ctx: &ctx
        ) ?? outTy
    }
}
