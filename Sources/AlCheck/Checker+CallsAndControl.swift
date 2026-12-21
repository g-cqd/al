internal import AlParse

/// Intrinsic resolution (`Simd*`, `ConstantTime`, `ObjC`), call checking, binary/cast ops, and `if`/`switch` control flow.
extension Checker {
    static func resolveIdentCallee(
        _ name: String,
        genericArgs: [TypeExpr],
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) -> (directType: AlType?, name: String?) {
        if let builtinTy = checkBuiltinControlCall(name: name, args: args, argTypes: argTypes, ctx: &ctx) {
            return (builtinTy, nil)
        }
        if !genericArgs.isEmpty, let spec = specializedStructName(name, args: genericArgs) {
            if ctx.structLayouts[spec] != nil {
                checkStructConstructorSafety(typeName: spec, args: args, argTypes: argTypes, ctx: &ctx)
                return (ctx.linearTypes.contains(name) ? .linear(spec) : .structType(spec), nil)
            }
            if ctx.fnSigs[spec] != nil { return (nil, spec) }
        }
        if let localTy = ctx.env[name], case .fnType(let pTys, let retTy) = localTy.unwrappedSecret {
            checkConcurrentCapture(name, ctx: &ctx)
            if args.count != pTys.count {
                ctx.error("closure '\(name)' expects \(pTys.count) argument(s), got \(args.count)")
            } else {
                checkArgumentCategories(name: name, params: pTys[...], args: args, argTypes: argTypes, ctx: &ctx)
            }
            return (retTy, nil)
        }
        if ctx.structLayouts[name] != nil {
            checkStructConstructorSafety(typeName: name, args: args, argTypes: argTypes, ctx: &ctx)
            return (ctx.linearTypes.contains(name) ? .linear(name) : .structType(name), nil)
        }
        if let enc = ctx.enclosingType, ctx.fnSigs["\(enc).\(name)"] != nil { return (nil, "\(enc).\(name)") }
        return (nil, name)
    }

    static func resolveCalleeName(
        _ callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) -> (directType: AlType?, name: String?) {
        switch callee {
            case .ident(let name):
                return resolveIdentCallee(name, genericArgs: genericArgs, args: args, argTypes: argTypes, ctx: &ctx)
            case .member(.genericType(let baseName, let gArgs), let methodName):
                if let simdTy = checkSimdStaticType(
                    baseName: baseName,
                    genericArgs: gArgs,
                    method: methodName,
                    argTypes: argTypes,
                    ctx: &ctx
                ) {
                    return (simdTy, nil)
                }
                if let spec = specializedStructName(baseName, args: gArgs), ctx.fnSigs["\(spec).\(methodName)"] != nil {
                    return (nil, "\(spec).\(methodName)")
                }
                return (nil, "\(baseName).\(methodName)")
            case .member(.ident(let baseName), let methodName):
                if let intrinsic = checkBuiltinStaticType(
                    baseName: baseName,
                    methodName: methodName,
                    genericArgs: genericArgs,
                    args: args,
                    ctx: &ctx
                ) {
                    return (intrinsic, nil)
                }
                if let localTy = ctx.env[baseName], case .simd(let lanes, let elem) = localTy.unwrappedSecret {
                    let r = checkSimdInstanceType(
                        receiver: SimdReceiver(lanes: lanes, elem: elem, isSecret: localTy.isSecret),
                        method: methodName,
                        args: args,
                        argTypes: argTypes,
                        ctx: &ctx
                    )
                    return (r, nil)
                }
                if ctx.enumLayouts[baseName]?.case(methodName) != nil {
                    checkEnumConstructorSafety(
                        enumName: baseName,
                        caseName: methodName,
                        args: args,
                        argTypes: argTypes,
                        ctx: &ctx
                    )
                    return (.enumType(baseName), nil)
                }
                if let localTy = ctx.env[baseName], let ownerType = receiverTypeName(localTy),
                    let resolved = resolveMethodOnLocal(
                        baseName,
                        owner: ownerType,
                        method: methodName,
                        args: args,
                        ctx: &ctx
                    )
                {
                    return resolved
                }
                if let misuse = rejectPropertyCall(ctx.env[baseName], methodName, ctx: &ctx) { return (misuse, nil) }
                return (nil, "\(baseName).\(methodName)")
            case .member(let baseExpr, let methodName):
                return resolveChainedMemberCallee(
                    baseExpr: baseExpr,
                    methodName: methodName,
                    args: args,
                    argTypes: argTypes,
                    ctx: &ctx
                )
            default:
                return (nil, nil)
        }
    }

    static func resolveChainedMemberCallee(
        baseExpr: Expr,
        methodName: String,
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) -> (AlType?, String?) {
        let bTy = checkExpr(baseExpr, ctx: &ctx)
        if case .simd(let lanes, let elem) = bTy.unwrappedSecret {
            let r = checkSimdInstanceType(
                receiver: SimdReceiver(lanes: lanes, elem: elem, isSecret: bTy.isSecret),
                method: methodName,
                args: args,
                argTypes: argTypes,
                ctx: &ctx
            )
            return (r, nil)
        }
        if let ownerType = receiverTypeName(bTy), let mSig = ctx.fnSigs["\(ownerType).\(methodName)"] {
            if let firstMode = mSig.paramModes.first, firstMode == .mut, !ctx.actorTypes.contains(ownerType) {
                if rejectWriteToConstant(baseExpr, what: "call mutating method '\(methodName)' on", ctx: &ctx) {
                    // reported
                } else if let root = rootBindingName(of: baseExpr) {
                    invalidateBorrows(of: root, ctx: &ctx)
                    checkWritableBacking(root, what: "call mutating method '\(methodName)' on", ctx: &ctx)
                } else {
                    ctx.error("cannot call mutating method '\(methodName)' on a non-lvalue expression")
                }
            }
            return (nil, "\(ownerType).\(methodName)")
        }
        if let property = rejectPropertyCall(bTy, methodName, ctx: &ctx) { return (property, nil) }
        return (nil, nil)
    }

    static func checkKnownCalleeAndArity(
        name: String,
        callee: Expr,
        argCount: Int,
        ctx: inout FunctionContext
    ) {
        if let sig = ctx.fnSigs[name] {
            let isInstanceCall: Bool =
                if case .member(.ident(let base), _) = callee,
                    ctx.env[base] != nil
                {
                    true
                } else if case .member(let baseExpr, _) = callee,
                    !(baseExpr == .ident(name.split(separator: ".").first.map(String.init) ?? "")),
                    case .genericType = baseExpr
                {
                    false
                } else if case .member(let baseExpr, _) = callee,
                    case .ident = baseExpr
                {
                    false
                } else if case .member = callee {
                    true
                } else {
                    false
                }
            let expectedArgs = isInstanceCall ? max(0, sig.params.count - 1) : sig.params.count
            if argCount != expectedArgs {
                ctx.error("call to '\(name)' expects \(expectedArgs) argument(s), got \(argCount)")
            }
            return
        }
        if case .ident(let bare) = callee,
            ctx.env[bare] == nil,
            ctx.structLayouts[bare] == nil,
            ctx.enumLayouts[bare] == nil,
            !ctx.linearTypes.contains(bare),
            bare != "assert", bare != "trap", bare != "likely", bare != "unlikely"
        {
            ctx.error("call to undeclared function '\(bare)'")
        }
        // `Type.member(...)` on a type or built-in namespace that has no such static function or intrinsic: the
        // call used to type-check as `void` and fail only at link time (or be modelled as an unconstrained value).
        if case .member(let receiver, let member) = callee, member.hasPrefix(obsoleteMethodMarker) {
            if case .ident(let local) = receiver, ctx.env[local].flatMap(structTypeName) != nil {
                // reported by the method resolution on a struct local
            } else {
                _ = reportObsoleteMethod(member, ctx: &ctx)
            }
        }
        if case .member(.ident(let base), let member) = callee, ctx.env[base] == nil,
            ctx.structLayouts[base] != nil || ctx.enumLayouts[base] != nil || ctx.actorTypes.contains(base)
                || base == "ConstantTime",
            !(base == "Semaphore" && member == "create")  // compiler intrinsic on a stdlib struct
        {
            ctx.error("'\(base)' has no static function or intrinsic named '\(member)'")
        }
    }

    static func checkBuiltinControlCall(
        name: String,
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) -> AlType? {
        if name == "assert" {
            if args.count != 1 {
                ctx.error("call to 'assert' expects 1 boolean argument, got \(args.count)")
            } else if let firstTy = argTypes.first {
                if firstTy.unwrappedSecret != .bool {
                    ctx.error("argument 1 of 'assert' must be 'bool'")
                } else if firstTy.isSecret {
                    ctx.error("cannot branch or trap on 'secret bool' inside 'assert' (timing side-channel)")
                }
            }
            return .void
        }
        if name == "trap" {
            if !args.isEmpty {
                ctx.error("call to 'trap' expects 0 arguments, got \(args.count)")
            }
            return .void
        }
        if name == "likely" || name == "unlikely" {
            if args.count != 1 {
                ctx.error("call to '\(name)' expects 1 boolean argument, got \(args.count)")
            } else if argTypes.first?.unwrappedSecret != .bool {
                ctx.error("argument 1 of '\(name)' must be 'bool'")
            }
            return .bool
        }
        return nil
    }

    static func checkCallIFCAndThrowing(
        name: String,
        argTypes: [AlType],
        anySecretArg: Bool,
        ctx: inout FunctionContext
    ) {
        if anySecretArg, name != "reflect.declassify", ctx.fnSigs[name] != nil, !ctx.ctFunctions.contains(name) {
            ctx.error(
                "cannot pass 'secret' argument to '\(name)' without 'effects constant_time' (inter-procedural side-channel)"
            )
        }
        guard let sig = ctx.fnSigs[name] else { return }
        for (argTy, paramTy) in zip(argTypes, sig.params) where argTy.isUntrusted && !paramTy.isUntrusted {
            ctx.error(
                "cannot pass 'untrusted' argument to trusted parameter of '\(name)' without 'reflect.endorse(...)'"
            )
        }
        if let calleeThrown = sig.thrownType {
            if !ctx.inTry {
                ctx.error("calling throwing function '\(name)' requires 'try'")
            }
            if ctx.catchDepth > 0 {
                if ctx.caughtErrorType == nil { ctx.caughtErrorType = calleeThrown }
            } else if let callerThrown = ctx.thrownType {
                if callerThrown != .i32, calleeThrown != .i32, callerThrown != calleeThrown {
                    ctx.error(
                        "throwing call '\(name)' throws '\(calleeThrown)' which is incompatible with 'throws(\(callerThrown))'"
                    )
                }
            } else {
                ctx.error(
                    "calling throwing function '\(name)' outside a 'throws' function requires 'do { ... } catch'"
                )
            }
        }
    }

    static func checkCall(
        callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> AlType {
        checkBufferMethod(callee, ctx: &ctx)
        if let reflectTy = checkReflectCall(callee: callee, args: args, ctx: &ctx) {
            return reflectTy
        }
        if let assertTy = checkTestAssertionCall(callee: callee, args: args, ctx: &ctx) {
            return assertTy
        }
        if case .ident = callee {
            // Bare function/constructor call: validated by `checkKnownCalleeAndArity` below.
        } else {
            _ = checkExpr(callee, ctx: &ctx)
        }
        checkCallArgumentExclusivity(args, ctx: &ctx)
        // RoboKAT soundness (Track 3 C5): `.relaxed` atomic memory ordering is forbidden in `proven` modules
        // (eliminates out-of-thin-air cycles; minimum ordering is `acquire`/`release`/`acq_rel`/`seq_cst`).
        if ctx.policy >= .proven {
            for arg in args {
                if case .contextualMember("relaxed", _) = arg.value {
                    ctx.error(
                        "RoboKAT soundness violation: '.relaxed' atomic memory ordering is forbidden in 'proven' modules (use 'acquire', 'release', 'acq_rel', or 'seq_cst')"
                    )
                } else if case .member(_, "relaxed") = arg.value {
                    ctx.error(
                        "RoboKAT soundness violation: '.relaxed' atomic memory ordering is forbidden in 'proven' modules (use 'acquire', 'release', 'acq_rel', or 'seq_cst')"
                    )
                }
            }
        }
        let (argTypes, anySecretArg) = checkCallArguments(callee: callee, args: args, ctx: &ctx)
        let resolved = resolveCalleeName(
            callee,
            genericArgs: genericArgs,
            args: args,
            argTypes: argTypes,
            ctx: &ctx
        )
        if let direct = resolved.directType { return direct }
        guard let name = resolved.name else { return .void }
        checkKnownCalleeAndArity(name: name, callee: callee, argCount: args.count, ctx: &ctx)
        if ctx.foreignPrivateFunctions.contains(name) {
            let shown = name.firstRange(of: "__ov").map { String(name[..<$0.lowerBound]) } ?? name
            ctx.error("'\(shown)' is private to the module that declares it")
        }
        if ctx.fnSigs[name] != nil {
            ctx.resolvedCallees.insert(name)
            if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(name) }
        }
        checkCallIFCAndThrowing(name: name, argTypes: argTypes, anySecretArg: anySecretArg, ctx: &ctx)
        checkArgumentCategories(name: name, args: args, argTypes: argTypes, ctx: &ctx)
        consumeOrRejectLinearReceiver(name: name, callee: callee, args: args, ctx: &ctx)
        checkFunctionValueArguments(name: name, args: args, ctx: &ctx)
        checkReceiverExclusivity(name: name, callee: callee, args: args, ctx: &ctx)
        checkIsolatedCall(name: name, callee: callee, ctx: &ctx)
        checkValuesCrossingIsolation(name: name, callee: callee, args: args, argTypes: argTypes, ctx: &ctx)
        return ctx.fnSigs[name]?.returnType ?? .void
    }
}
