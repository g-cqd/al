internal import AlParse

/// Compile-time data-race prevention for `TaskGroup.run` and `async let` concurrent captures.
extension Checker {
    /// Code written inside a function but run outside its isolation.
    struct DetachedCode {
        enum Kind {
            /// A closure handed to a function: it runs when and where that function calls it.
            case closure
            /// The closure given to `TaskGroup.run`: the body of each worker task.
            case taskBody
            /// The initializer of an `async let`: the body of one child task.
            case asyncLet
        }

        let kind: Kind
        /// Whether this code runs on a task of its own, directly or nested in a closure of such a task.
        var inTask: Bool = false
        /// The linear values that existed when the outermost closure around this code began. A closure may run
        /// never or several times, so it cannot be what consumes them.
        var outerLinear: Set<String> = []
        /// How diagnostics name it.
        var description: String {
            switch kind {
                case .closure: "a closure"
                case .taskBody: "a 'TaskGroup' task"
                case .asyncLet: "an 'async let' initializer"
            }
        }
    }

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
        // OPEN-04: mutable capture across concurrent tasks is allowed ONLY inside an explicit `unsafe { }` block,
        // never silently across the entire body of an `effects unsafe` function!
        guard !ctx.inUnsafeBlock else { return [] }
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
        guard let layout = ctx.structLayouts[typeName], layout.isActor else { return false }
        let isMutableState: Bool
        if let info = layout.field(field) {
            isMutableState = info.isMutable
        } else if writing, ctx.fnSigs["\(typeName).__set_\(field)"] != nil {
            isMutableState = true
        } else {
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
            guard writing || isMutableState else { return false }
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
        guard let outsideIsolation, writing || isMutableState else { return false }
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
        let saved = (ctx.isolation, ctx.detachedCode, ctx.deferState)
        // Only the closure itself is the task body, not a closure written inside it.
        ctx.nextClosureIsTaskBody = false
        // An 'async let' initializer runs exactly once, so it may take a value; a closure may not, and what an
        // enclosing closure may not take, nothing nested in it may either.
        var outerLinear = ctx.detachedCode?.outerLinear ?? []
        if kind != .asyncLet { outerLinear.formUnion(ctx.unconsumedLinear) }
        let inTask = kind != .closure || ctx.detachedCode?.inTask == true
        ctx.detachedCode = DetachedCode(kind: kind, inTask: inTask, outerLinear: outerLinear)
        ctx.isolation = .nonisolated
        ctx.deferState = DeferCheckState()
        defer { (ctx.isolation, ctx.detachedCode, ctx.deferState) = saved }
        return check(&ctx)
    }

    /// A call to an isolated function must be marked `await` unless the caller already holds that isolation.
    /// Holding it means the same actor and, for an actor with instances, the same instance: `self`.
    static func checkIsolatedCall(name: String, callee: Expr, ctx: inout FunctionContext) {
        // A function that may wait is called with 'await', wherever it is called from: the mark is what tells
        // the caller, the compiler and the verifier that the caller's actor is released meanwhile.
        if ctx.fnSigs[name]?.isAsync == true, !ctx.inAwait {
            ctx.error("calling 'async' function '\(name.replacing(constantPrefix, with: ""))' requires 'await'")
            return
        }
        guard case .actor(let target)? = ctx.fnIsolation[name] else { return }
        let targetIsolation = ActorIsolation.actor(target)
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
            "calling '\(name.replacing("__get_", with: ""))' on another instance of actor '\(target)' requires 'await': a method is isolated to 'self' only"
        )
    }

    /// Whether the tasks of a group may wait: they then may enter an actor, so the code that starts the group
    /// has to release its own actor while they run, which is what `await` on the group does.
    static func taskBodyWaits(_ body: BlockExpr) -> Bool {
        var waits = false
        ExprWalker.visitAll(
            body,
            onStmt: { if case .asyncLetBind = $0 { waits = true } },
            onExpr: { if case .awaitExpr = $0 { waits = true } }
        )
        return waits
    }

    /// A brace block in argument position is a closure when the parameter is a function, which is only known
    /// once the callee is resolved from its argument types. It is checked as one in every case: the stricter
    /// reading, and the only sound one before the callee is known.
    private static func checkBlockArgument(_ block: Expr, ctx: inout FunctionContext) -> AlType {
        checkDetached(.closure, ctx: &ctx) { checkExpr(block, ctx: &$0) }
    }

    static func checkConcurrentCapture(_ name: String, ctx: inout FunctionContext) {
        checkClosureUse(name, ctx: &ctx)
        if ctx.concurrentOuterMutable.contains(name) {
            ctx.error(
                "data race: cannot capture mutable outer '\(name)' in concurrent 'TaskGroup'/'async let' (use 'Atomic<T>', 'Mutex<T>', or an 'actor')"
            )
        } else if checkChildLoan(name, ctx: &ctx) {
            // lent to one child task, or reported
        } else if let why = ctx.concurrentOuterNonSendable[name] {
            ctx.error(
                "data race: cannot use outer '\(name)' in concurrent 'TaskGroup'/'async let': its type is not Sendable (\(why))"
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
                let prevNonSendable = ctx.concurrentOuterNonSendable
                ctx.concurrentOuterMutable.formUnion(outerUnsafeMutableBindings(in: ctx))
                ctx.concurrentOuterNonSendable.merge(outerNonSendableBindings(in: ctx)) { old, _ in old }
                if case .closure(_, let body) = arg.value, !ctx.inAwait, taskBodyWaits(body) {
                    ctx.error(
                        "this 'TaskGroup.run' waits, because its tasks use 'await' or 'async let': write 'await TaskGroup.run' (a group whose tasks only compute needs no 'await')"
                    )
                }
                ctx.nextClosureIsTaskBody = true
                let argTy = checkExpr(arg.value, ctx: &ctx)
                ctx.nextClosureIsTaskBody = false
                ctx.concurrentOuterMutable = prevConcurrent
                ctx.concurrentOuterNonSendable = prevNonSendable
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
        // `f(move self.field)`: the field leaves its owner.
        for (arg, type) in zip(args, argTypes) where arg.mode == .move && ctx.isLinear(type) {
            if case .member(let base, let field) = arg.value { consumeLinearField(of: base, field, ctx: &ctx) }
        }
        return (argTypes, anySecretArg)
    }
}
