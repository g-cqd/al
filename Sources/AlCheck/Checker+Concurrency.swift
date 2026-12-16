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

    /// An actor's state belongs to the actor: only code isolated to it may touch its fields. Inside the actor a
    /// `nonisolated` or `concurrent` method, or one isolated to another actor, runs without the actor's lock, so
    /// it may only read `let` fields. Returns whether the access was rejected.
    @discardableResult
    static func rejectActorStateAccess(
        typeName: String,
        field: String,
        writing: Bool,
        ctx: inout FunctionContext
    ) -> Bool {
        guard let layout = ctx.structLayouts[typeName], layout.isActor, let info = layout.field(field) else {
            return false
        }
        let verb = writing ? "mutated" : "read"
        if ctx.enclosingType != typeName {
            ctx.error(
                "actor field '\(typeName).\(field)' is actor-isolated and cannot be \(verb) directly outside '\(typeName)'"
            )
            return true
        }
        let outsideIsolation: String? =
            switch ctx.isolation {
                case .nonisolated: "a 'nonisolated' method"
                case .concurrent: "a 'concurrent' method"
                case .actor(let other) where ActorIsolation.actor(other).canonicalActorName != typeName:
                    "a method isolated to '\(other)'"
                default: nil
            }
        guard let outsideIsolation, writing || info.isMutable else { return false }
        ctx.error(
            "actor field '\(typeName).\(field)' cannot be \(verb) from \(outsideIsolation): it runs without the actor's isolation (only 'let' fields can be read there)"
        )
        return true
    }

    /// A function isolated to an actor is only callable with `await` from outside it. As a plain function value
    /// it would be callable from anywhere with no `await`, so it cannot be used as one.
    static func rejectIsolatedFunctionValue(_ key: String, ctx: inout FunctionContext) {
        guard case .actor(let actor)? = ctx.fnIsolation[key], !ctx.isolation.matchesDomain(.actor(actor)) else {
            return
        }
        let shown = key.replacing(constantPrefix, with: "")
        ctx.error(
            "'\(shown)' is isolated to '\(actor)' and cannot be used as a function value here: it could then be called without 'await'"
        )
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
