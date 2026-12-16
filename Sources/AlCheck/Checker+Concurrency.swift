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
    ///
    /// Isolation is per instance: a method holds only `self`'s, so the `var` fields of another instance of the
    /// same actor are as far away as any other actor's.
    @discardableResult
    static func rejectActorStateAccess(
        typeName: String,
        field: String,
        writing: Bool,
        onSelf: Bool,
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
        if !onSelf {
            guard writing || info.isMutable else { return false }
            ctx.error(
                "actor field '\(typeName).\(field)' of another instance cannot be \(verb) here: a method is isolated to 'self' only (only 'let' fields of another instance can be read)"
            )
            return true
        }
        let outsideIsolation: String? =
            switch ctx.isolation {
                case .nonisolated where ctx.detachedCode != nil: ctx.detachedCode?.description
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
    /// it would be callable from anywhere with no `await`, so it cannot be used as one. That holds inside the
    /// actor too: a function type does not record isolation, so whoever receives the value may call it from
    /// another task.
    static func rejectIsolatedFunctionValue(_ key: String, ctx: inout FunctionContext) {
        guard case .actor(let actor)? = ctx.fnIsolation[key] else { return }
        let shown = key.replacing(constantPrefix, with: "")
        ctx.error(
            "'\(shown)' is isolated to '\(actor)' and cannot be used as a function value here: it could then be called without 'await'"
        )
    }

    /// A closure is a value: whoever receives it decides where and on which task it runs, and a function type
    /// records no isolation. So its body is checked as code that holds none, whatever function it is written in.
    static func checkClosureBody(_ body: BlockExpr, ctx: inout FunctionContext) -> AlType {
        checkDetached(ctx.nextClosureIsTaskBody ? .taskBody : .closure, ctx: &ctx) { checkBlock(body, ctx: &$0) }
    }

    /// Runs `check` as code that holds no isolation, and restores the function's own afterwards.
    static func checkDetached(
        _ kind: DetachedCode.Kind,
        ctx: inout FunctionContext,
        _ check: (inout FunctionContext) -> AlType
    ) -> AlType {
        let saved = (ctx.isolation, ctx.detachedCode)
        // Only the closure itself is the task body, not a closure written inside it.
        ctx.nextClosureIsTaskBody = false
        // Nested detached code keeps the outermost parent: that is the isolation still held by the running task.
        let parent = ctx.detachedCode?.parentIsolation ?? ctx.isolation
        ctx.detachedCode = DetachedCode(kind: kind, parentIsolation: parent)
        ctx.isolation = .nonisolated
        defer { (ctx.isolation, ctx.detachedCode) = saved }
        return check(&ctx)
    }

    /// A call to an isolated function must be marked `await` unless the caller already holds that isolation.
    /// Holding it means the same actor and, for an actor with instances, the same instance: `self`.
    static func checkIsolatedCall(name: String, callee: Expr, ctx: inout FunctionContext) {
        guard case .actor(let target)? = ctx.fnIsolation[name] else { return }
        let targetIsolation = ActorIsolation.actor(target)
        // For an actor with instances the starting task holds one instance only: `self`.
        let onHeldInstance: Bool =
            if ctx.actorTypes.contains(target), case .member(let receiver, _) = callee {
                receiver == .ident("self")
            } else {
                true
            }
        // A 'TaskGroup.run' is joined without suspending, so the actor that started it stays held. An
        // 'async let' is joined at an 'await' or at the end of its scope, where the actor is released.
        if let detached = ctx.detachedCode, detached.kind == .taskBody, onHeldInstance,
            detached.parentIsolation.matchesDomain(targetIsolation)
        {
            ctx.error(
                "calling '\(name)' in \(detached.description) started from 'isolated(\(target))' code would wait forever: the starting task holds '\(target)' until it has joined this one"
            )
            return
        }
        guard !ctx.inAwait, ctx.fnName != testFunctionName else { return }
        guard ctx.isolation.matchesDomain(targetIsolation) else {
            let why = ctx.detachedCode.map {
                " (\($0.description) does not hold the isolation of the function it is written in)"
            }
            ctx.error(
                "calling '\(name)' isolated to 'isolated(\(target))' from a different isolation domain requires 'await'\(why ?? "")"
            )
            return
        }
        guard ctx.actorTypes.contains(target), case .member(let receiver, _) = callee, receiver != .ident("self") else {
            return
        }
        // `Counter.make()` names the type, not an instance: no instance's isolation is involved.
        if case .ident(let owner) = receiver, owner == target, ctx.env[owner] == nil { return }
        ctx.error(
            "calling '\(name)' on another instance of actor '\(target)' requires 'await': a method is isolated to 'self' only"
        )
    }

    /// A brace block in argument position is a closure when the parameter is a function, which is only known
    /// once the callee is resolved from its argument types. It is checked as one in every case: the stricter
    /// reading, and the only sound one before the callee is known.
    private static func checkBlockArgument(_ block: Expr, ctx: inout FunctionContext) -> AlType {
        checkDetached(.closure, ctx: &ctx) { checkExpr(block, ctx: &$0) }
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
                ctx.nextClosureIsTaskBody = true
                let argTy = checkExpr(arg.value, ctx: &ctx)
                ctx.nextClosureIsTaskBody = false
                ctx.concurrentOuterMutable = prevConcurrent
                argTypes.append(argTy)
                if argTy.isSecret { anySecretArg = true }
            } else {
                let argTy =
                    if case .block = arg.value {
                        checkBlockArgument(arg.value, ctx: &ctx)
                    } else {
                        checkExpr(arg.value, ctx: &ctx)
                    }
                argTypes.append(argTy)
                if argTy.isSecret { anySecretArg = true }
            }
        }
        return (argTypes, anySecretArg)
    }
}
