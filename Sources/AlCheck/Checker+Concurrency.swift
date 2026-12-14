internal import AlParse

/// Compile-time data-race prevention for `TaskGroup.run` and `async let` concurrent captures.
extension Checker {
    static func isThreadSafeSyncType(_ ty: AlType, actorTypes: Set<String>) -> Bool {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n):
                return n == "Semaphore" || n == "Atomic" || n.hasPrefix("Atomic_")
                    || n == "Mutex" || n.hasPrefix("Mutex_") || actorTypes.contains(n)
            default:
                return false
        }
    }

    static func outerUnsafeMutableBindings(in ctx: FunctionContext) -> Set<String> {
        guard !ctx.isUnsafe else { return [] }
        var unsafe: Set<String> = []
        for (name, ty) in ctx.env {
            let isMutable =
                !ctx.immutableBindings.contains(name) && !isThreadSafeSyncType(ty, actorTypes: ctx.actorTypes)
            let isLocalStruct: Bool =
                if let sName = structTypeName(ty), ctx.structLayouts[sName]?.isLocal == true {
                    true
                } else {
                    false
                }
            if !AlCheckContracts.canCaptureInConcurrentTask(
                isMutable: isMutable,
                isSpan: isLocalStruct,
                isLinear: false
            ) {
                unsafe.insert(name)
            }
        }
        return unsafe
    }

    static func checkConcurrentCapture(_ name: String, ctx: inout FunctionContext) {
        if ctx.concurrentOuterMutable.contains(name) {
            ctx.error(
                "data race: cannot capture mutable outer '\(name)' in concurrent 'TaskGroup'/'async let' (use 'Atomic<T>', 'Mutex<T>', or an 'actor')"
            )
        }
    }

    static func isTaskGroupRunCallee(_ callee: Expr) -> Bool {
        guard case .member(let base, "run") = callee else { return false }
        if case .ident("TaskGroup") = base { return true }
        if case .genericType("TaskGroup", _) = base { return true }
        return false
    }

    static func checkCallArguments(
        callee: Expr,
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> (types: [AlType], anySecret: Bool) {
        let isTaskGroupRun = isTaskGroupRunCallee(callee)
        var anySecretArg = false
        var argTypes: [AlType] = []
        argTypes.reserveCapacity(args.count)
        for arg in args {
            if arg.mode == .mut, case .ident(let mutName) = arg.value {
                invalidateBorrows(of: mutName, ctx: &ctx)
            } else if case .mutExpr(.ident(let mutName)) = arg.value {
                invalidateBorrows(of: mutName, ctx: &ctx)
            }
            if arg.mode == .move, case .ident(let name) = arg.value {
                argTypes.append(ctx.env[name] ?? .void)
                consumeLinear(name, ctx: &ctx)
            } else if isTaskGroupRun, case .closure = arg.value {
                let prevConcurrent = ctx.concurrentOuterMutable
                ctx.concurrentOuterMutable.formUnion(outerUnsafeMutableBindings(in: ctx))
                let argTy = checkExpr(arg.value, ctx: &ctx)
                ctx.concurrentOuterMutable = prevConcurrent
                argTypes.append(argTy)
                if argTy.isSecret { anySecretArg = true }
            } else {
                let argTy = checkExpr(arg.value, ctx: &ctx)
                argTypes.append(argTy)
                if argTy.isSecret { anySecretArg = true }
            }
        }
        return (argTypes, anySecretArg)
    }
}
