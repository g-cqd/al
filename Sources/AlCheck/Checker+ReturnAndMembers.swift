internal import AlParse

extension Checker {
    static func checkReturnStmt(_ expr: Expr?, ctx: inout FunctionContext) {
        var returnedName: String?
        let expectedRet: AlType? =
            if ctx.detachedCode == nil {
                ctx.fnSigs[ctx.fnName]?.returnType
            } else {
                ctx.expectedClosureReturn
            }
        let what = ctx.detachedCode == nil ? "return from '\(ctx.fnName)'" : "return from closure"
        if let expr {
            let retValTy = checkExpr(expr, ctx: &ctx)
            if let expectedRet {
                if ctx.detachedCode == nil, case .span = expectedRet.unwrappedSecret,
                    !exprDerivesFromInputSpan(expr, ctx: ctx)
                {
                    ctx.error(
                        "cannot return span derived from local storage from '\(ctx.fnName)'; returned span must derive from the input Span parameter"
                    )
                }
                checkConcreteTypeCompatibility(
                    expected: expectedRet,
                    actual: retValTy,
                    actualExpr: expr,
                    what: what,
                    ctx: &ctx
                )
                checkLiteralFits(expr, as: expectedRet, what: what, ctx: &ctx)
                if retValTy.isSecret && !expectedRet.isSecret {
                    ctx.error("cannot return 'secret' value from public function '\(ctx.fnName)'")
                }
                if retValTy.isUntrusted && !expectedRet.isUntrusted {
                    ctx.error(
                        "cannot return 'untrusted' value from trusted function '\(ctx.fnName)' without 'reflect.endorse(...)'"
                    )
                }
            }
            rejectReturningBorrowed(expr, type: retValTy, ctx: &ctx)
            if case .ident(let name) = expr, isOwnedLinear(name, ctx: ctx) {
                returnedName = name
                consumeLinear(name, ctx: &ctx)
            }
        } else if let expectedRet, expectedRet != .void, ctx.detachedCode != nil {
            ctx.error("non-void closure must return a value of type '\(expectedRet)'")
        }
        if ctx.detachedCode == nil {
            verifyLinearExitSafety(isErrorExit: false, returningName: returnedName, ctx: &ctx)
        }
    }

    static func checkStructMemberAccess(
        typeName: String,
        name: String,
        receiver: Expr,
        ctx: inout FunctionContext
    ) -> AlType {
        let onSelf = receiver == .ident("self")
        if let layout = ctx.structLayouts[typeName], let field = layout.field(name) {
            _ = layout
            rejectActorStateAccess(typeName: typeName, field: name, writing: false, onSelf: onSelf, ctx: &ctx)
            return field.type
        }
        if let getterSig = ctx.fnSigs["\(typeName).__get_\(name)"] {
            let getterName = "\(typeName).__get_\(name)"
            // A computed property is a method of its instance: reading it on another instance, or from
            // outside, is a call into that instance's isolation, and its value comes back out of it.
            let getter = Expr.member(base: receiver, name: name)
            checkIsolatedCall(name: getterName, callee: getter, ctx: &ctx)
            checkValuesCrossingIsolation(name: getterName, callee: getter, args: [], argTypes: [], ctx: &ctx)
            ctx.resolvedCallees.insert(getterName)
            if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(getterName) }
            return getterSig.returnType
        }
        if ctx.structLayouts[typeName] != nil,
            ctx.fnSigs["\(typeName).\(name)"] == nil,
            !name.hasPrefix("__al_"),
            !isRuntimeIntrinsicType(typeName),
            !builtinRuntimeMethodNames.contains(name)
        {
            ctx.error("type '\(typeName)' has no member '\(name)'")
        }
        return .i32
    }

    static func isRuntimeIntrinsicType(_ name: String) -> Bool {
        name == "TaskGroup" || name.hasPrefix("TaskGroup__")
            || name == "Atomic" || name.hasPrefix("Atomic__")
            || name == "Mutex" || name.hasPrefix("Mutex__")
            || name == "Semaphore"
    }

    static let builtinRuntimeMethodNames: Set<String> = [
        "withLock", "with_lock", "fetch_add", "fetch_sub", "load", "store", "load_seq_cst", "store_seq_cst",
        "fence_seq_cst", "compare_exchange",
        "signal", "wait", "try_wait", "destroy", "run", "create"
    ]

    static func isScalarType(_ ty: AlType) -> Bool {
        switch ty.unwrappedSecret {
            case .bool, .u8, .u16, .u32, .u64, .usize, .u128, .i32, .i64, .i128, .f32, .f64:
                return true
            default:
                return false
        }
    }
}
