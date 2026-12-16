internal import AlParse

/// Intrinsic resolution (`Simd*`, `ConstantTime`, `ObjC`), call checking, binary/cast ops, and `if`/`switch` control flow.
extension Checker {
    private static func resolveIdentCallee(
        _ name: String,
        genericArgs: [TypeExpr],
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) -> (directType: AlType?, name: String?) {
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

    private static func resolveCalleeName(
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
                if let localTy = ctx.env[baseName], let ownerType = structTypeName(localTy),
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
                if case .enumType(let owner)? = ctx.env[baseName]?.unwrappedSecret,
                    ctx.fnSigs["\(owner).\(methodName)"] != nil
                {
                    return (nil, "\(owner).\(methodName)")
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

    private static func resolveChainedMemberCallee(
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
        if let ownerType = structTypeName(bTy), let mSig = ctx.fnSigs["\(ownerType).\(methodName)"] {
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
        // A method of an enum, called on any expression that gives one.
        if case .enumType(let owner) = bTy.unwrappedSecret, ctx.fnSigs["\(owner).\(methodName)"] != nil {
            return (nil, "\(owner).\(methodName)")
        }
        if let property = rejectPropertyCall(bTy, methodName, ctx: &ctx) { return (property, nil) }
        return (nil, nil)
    }

    private static func checkKnownCalleeAndArity(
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
            bare != "assert", bare != "trap"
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

    private static func checkCallArgumentExclusivity(_ args: [CallArg], ctx: inout FunctionContext) {
        var seenArgIdents: Set<String> = []
        var seenMutIdents: Set<String> = []
        for arg in args {
            let rootName = rootBindingName(of: arg.value)
            let isMutArg: Bool
            if arg.mode == .mut {
                isMutArg = true
            } else if case .mutExpr = arg.value {
                isMutArg = true
            } else {
                isMutArg = false
            }
            if isMutArg {
                if rejectWriteToConstant(arg.value, what: "pass", as: " as a 'mut' argument", ctx: &ctx) { continue }
                let targetExpr = if case .mutExpr(let inner) = arg.value { inner } else { arg.value }
                checkInvariantMutBorrowEscape(targetExpr, ctx: &ctx)
                guard let rootName else {
                    ctx.error("cannot pass non-lvalue expression as 'mut' argument")
                    continue
                }
                checkWritableBacking(rootName, what: "mutably borrow", ctx: &ctx)
                if seenArgIdents.contains(rootName) || seenMutIdents.contains(rootName) {
                    ctx.error(
                        "exclusivity violation: 'mut \(rootName)' cannot alias another argument '\(rootName)' in the same call"
                    )
                }
                seenMutIdents.insert(rootName)
            } else if let rootName {
                if seenMutIdents.contains(rootName) {
                    ctx.error(
                        "exclusivity violation: '\(rootName)' cannot be read while borrowed as 'mut \(rootName)' in the same call"
                    )
                }
                seenArgIdents.insert(rootName)
            }
        }
    }

    static func rootBindingName(of expr: Expr) -> String? {
        switch expr {
            case .ident(let n): return n
            case .mutExpr(let inner), .moveExpr(let inner), .tryExpr(let inner), .awaitExpr(let inner):
                return rootBindingName(of: inner)
            case .slice(let base, _, _, _):
                return rootBindingName(of: base)
            case .member(let base, let name) where name != "count" && name != "len":
                return rootBindingName(of: base)
            default:
                return nil
        }
    }

    private static func checkCallIFCAndThrowing(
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

    static func checkBinary(op: BinaryOp, lhs: Expr, rhs: Expr, ctx: inout FunctionContext) -> AlType {
        let lt = checkExpr(lhs, ctx: &ctx)
        let consumedByLeft = ctx.consumedLinear
        let rt = checkExpr(rhs, ctx: &ctx)
        if op == .and || op == .or {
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
        var outcomes: [BranchOutcome] = []

        for arm in arms {
            ctx.unconsumedLinear = savedLinear.unconsumed
            ctx.consumedLinear = savedLinear.consumed
            let savedEnv = ctx.env
            let bound = bindSwitchPatterns(arm, of: (enumLayout, subjectTy), payloads: payloads, ctx: &ctx)
            hasCatchAll = hasCatchAll || bound.isCatchAll
            coveredCases.formUnion(bound.cases)
            let armTy = checkBlock(arm.body, ctx: &ctx)
            endLinearPayloads(bound.linearBindings, exits: blockAlwaysExits(arm.body), ctx: &ctx)
            ctx.borrowedLinearParams = savedBorrowed
            let fallsThrough = !blockAlwaysExits(arm.body)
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
