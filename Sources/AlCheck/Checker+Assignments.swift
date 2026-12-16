internal import AlParse

extension Checker {
    static func checkIndexAssign(target: String, idx: Expr, val: Expr, ctx: inout FunctionContext) {
        let rootName = target.split(separator: ".").first.map(String.init) ?? target
        checkWritableBacking(rootName, what: "write through", ctx: &ctx)
        if checkExpr(idx, ctx: &ctx).isSecret {
            ctx.error("secret value cannot be used as an array/span index (cache timing side-channel)")
        }
        let valTy = checkExpr(val, ctx: &ctx)
        guard let spanTy = resolvePlaceType(target: target, ctx: &ctx),
            case .span(let elemTy) = spanTy.unwrappedSecret
        else { return }
        if valTy.isSecret && !elemTy.isSecret {
            ctx.error("cannot write 'secret' value into public span '\(target)'")
        }
        checkConcreteTypeCompatibility(
            expected: elemTy,
            actual: valTy,
            actualExpr: val,
            what: "element assignment to '\(target)'",
            ctx: &ctx
        )
        checkLiteralFits(val, as: elemTy, what: "element assignment to '\(target)'", ctx: &ctx)
        if valTy.isUntrusted && !elemTy.isUntrusted {
            ctx.error("cannot write 'untrusted' value into trusted span '\(target)' without 'reflect.endorse(...)'")
        }
    }

    static func checkMemberAssign(
        target: String,
        field: String,
        op: AssignOp,
        val: Expr,
        ctx: inout FunctionContext
    ) {
        let rhsTy = checkExpr(val, ctx: &ctx)
        rejectLinearFieldOverwrite(target: target, field: field, value: rhsTy, ctx: &ctx)
        checkFieldPathAccessible(target: target, path: field, access: "written", ctx: &ctx)
        if field.contains(".") {
            checkNestedInvariantMutation(target: target, field: field, ctx: &ctx)
            checkNestedMemberAssign(target: target, field: field, op: op, val: val, rhsTy: rhsTy, ctx: &ctx)
            appendBorrowRefs(binding: target, from: val, ctx: &ctx)
            updateReadOnlySpanBacking(name: target, type: rhsTy, from: val, isReassign: true, ctx: &ctx)
            return
        }
        guard let baseTy = ctx.env[target], let typeName = structTypeName(baseTy) else { return }
        if let layout = ctx.structLayouts[typeName], let fInfo = layout.field(field) {
            _ = layout
            rejectActorStateAccess(typeName: typeName, field: field, writing: true, onSelf: target == "self", ctx: &ctx)
            checkInvariantFieldMutation(typeName: typeName, field: field, ctx: &ctx)
            if !fInfo.isMutable {
                ctx.error("cannot mutate immutable 'let' field '\(field)' on '\(typeName)'")
            }
            if layout.isLocal, isNonEscapingType(fInfo.type, ctx: ctx), ctx.mutParamNames.contains(target) {
                ctx.error(
                    "cannot assign span or local struct into field '\(target).\(field)' of caller-owned 'mut' local struct '\(typeName)' (stack buffer would dangle on return)"
                )
            }
            updateReadOnlySpanBacking(name: target, type: baseTy, from: val, isReassign: true, ctx: &ctx)
            checkConcreteTypeCompatibility(
                expected: fInfo.type,
                actual: rhsTy,
                actualExpr: val,
                what: "assignment to '\(target).\(field)'",
                ctx: &ctx
            )
            checkAssignLiteralFits(val, op: op, as: fInfo.type, target: "\(target).\(field)", ctx: &ctx)
            appendBorrowRefs(binding: target, from: val, ctx: &ctx)
            if rhsTy.isSecret && !fInfo.type.isSecret {
                ctx.error("cannot assign 'secret' value to public field '\(typeName).\(field)'")
            }
            if rhsTy.isUntrusted && !fInfo.type.isUntrusted {
                ctx.error(
                    "cannot assign 'untrusted' value to trusted field '\(typeName).\(field)' without 'reflect.endorse(...)'"
                )
            }
            return
        }
        if let setterSig = ctx.fnSigs["\(typeName).__set_\(field)"] {
            checkComputedPropertyAssign(
                target: target,
                typeName: typeName,
                field: field,
                setterSig: setterSig,
                rhsTy: rhsTy,
                ctx: &ctx
            )
            return
        }
        if ctx.fnSigs["\(typeName).__get_\(field)"] != nil {
            ctx.error("cannot assign to read-only computed property '\(typeName).\(field)'")
        }
    }

    private static func checkComputedPropertyAssign(
        target: String,
        typeName: String,
        field: String,
        setterSig: FunctionSignature,
        rhsTy: AlType,
        ctx: inout FunctionContext
    ) {
        let setterName = "\(typeName).__set_\(field)"
        rejectActorStateAccess(typeName: typeName, field: field, writing: true, onSelf: target == "self", ctx: &ctx)
        ctx.resolvedCallees.insert(setterName)
        if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(setterName) }
        let getterName = "\(typeName).__get_\(field)"
        if ctx.fnSigs[getterName] != nil {
            ctx.resolvedCallees.insert(getterName)
            if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(getterName) }
        }
        if ctx.immutableBindings.contains(target) {
            ctx.error("cannot mutate computed property '\(field)' on immutable 'let' value '\(target)'")
        }
        if setterSig.params.count >= 2, rhsTy.isSecret && !setterSig.params[1].isSecret {
            ctx.error("cannot assign 'secret' value to public computed property '\(typeName).\(field)'")
        }
        if setterSig.params.count >= 2, rhsTy.isUntrusted && !setterSig.params[1].isUntrusted {
            ctx.error(
                "cannot assign 'untrusted' value to trusted computed property '\(typeName).\(field)' without 'reflect.endorse(...)'"
            )
        }
    }

    /// An expression statement. One whose only result is its value does nothing, which almost always means a line
    /// was split where it should not have been (`let x = a` / `-b`), so it is an error.
    static func checkExpressionStatement(_ expr: Expr, ctx: inout FunctionContext) {
        if isEffectFreeExpression(expr) {
            ctx.error(
                "expression result is unused; it has no effect (a line starting with '-' or '+' must have a space after the operator to continue the previous line)"
            )
        }
        rejectDiscardedLinear(checkExpr(expr, ctx: &ctx), of: expr, ctx: &ctx)
    }
}
