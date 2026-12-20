internal import AlParse

/// Constructor IFC/linearity checks, concrete type-kind compatibility, `StackBuf` stack-frame cap,
/// and closure call arity validation.
extension Checker {
    static let maxStackBufBytes: Int64 = 65_536

    static func checkStackBufCap(methodName: String, args: [CallArg], ctx: inout FunctionContext) {
        let stride: Int64? =
            switch methodName {
                case "alloc": 1
                case "alloc_u32", "alloc_f32": 4
                case "alloc_u64", "alloc_i64", "alloc_f64": 8
                default: nil
            }
        guard let stride, let first = args.first?.value else { return }
        // A stack frame is sized when the function is compiled: a run-time count would be a variable-length
        // `alloca` (stack exhaustion in a loop, and no code generator supports it).
        guard let count = evalConstInt(first) else {
            ctx.error(
                "a stack span needs a constant element count ('Span<T>(stack: 64)'); use 'Span<T>(heap: n)' for a run-time count"
            )
            return
        }
        if count < 0 {
            ctx.error("a stack span's element count cannot be negative (\(count))")
        } else if count > maxStackBufBytes / stride {
            ctx.error(
                "a stack span of \(count) elements exceeds the \(maxStackBufBytes)-byte stack frame limit (use 'Span<T>(heap: count)')"
            )
        }
    }

    static func checkStructConstructorSafety(
        typeName: String,
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) {
        guard let layout = ctx.structLayouts[typeName] else { return }
        checkValuesGivenToNewActor(typeName: typeName, argTypes: argTypes, ctx: &ctx)
        for (idx, field) in layout.fields.enumerated() {
            let argIdx: Int? =
                args.firstIndex(where: { $0.label == field.name })
                ?? (idx < args.count ? idx : nil)
            guard let argIdx, argIdx < argTypes.count else { continue }
            let argTy = argTypes[argIdx]
            checkConcreteTypeCompatibility(
                expected: field.type,
                actual: argTy,
                actualExpr: args[argIdx].value,
                what: "field '\(typeName).\(field.name)' initializer",
                ctx: &ctx
            )
            checkLiteralFits(args[argIdx].value, as: field.type, what: "field '\(typeName).\(field.name)'", ctx: &ctx)
            if argTy.isSecret && !field.type.isSecret {
                ctx.error("cannot initialize public field '\(typeName).\(field.name)' with 'secret' value")
            }
            if argTy.isUntrusted && !field.type.isUntrusted {
                ctx.error(
                    "cannot initialize trusted field '\(typeName).\(field.name)' with 'untrusted' value without 'reflect.endorse(...)'"
                )
            }
            if ctx.isLinear(field.type), case .ident(let argName) = args[argIdx].value,
                ctx.unconsumedLinear.contains(argName)
            {
                consumeLinear(argName, ctx: &ctx)
            } else if ctx.isLinear(field.type), case .member(let base, let moved) = args[argIdx].value {
                // A linear field given to a new value moves out of its owner.
                consumeLinearField(of: base, moved, ctx: &ctx)
            }
        }
    }

    static func checkEnumConstructorSafety(
        enumName: String,
        caseName: String,
        args: [CallArg],
        argTypes: [AlType],
        ctx: inout FunctionContext
    ) {
        guard let cLayout = ctx.enumLayouts[enumName]?.case(caseName),
            let payloadTy = cLayout.payloadType,
            let argTy = argTypes.first
        else { return }
        if argTy.isSecret && !payloadTy.isSecret {
            ctx.error("cannot construct public enum payload '\(enumName).\(caseName)' with 'secret' value")
        }
        if argTy.isUntrusted && !payloadTy.isUntrusted {
            ctx.error(
                "cannot construct trusted enum payload '\(enumName).\(caseName)' with 'untrusted' value without 'reflect.endorse(...)'"
            )
        }
        if ctx.isLinear(payloadTy), let firstArg = args.first, case .ident(let argName) = firstArg.value,
            ctx.unconsumedLinear.contains(argName)
        {
            consumeLinear(argName, ctx: &ctx)
        }
    }

    static func checkClosureWithExpected(
        params: [String],
        body: BlockExpr,
        expectedParams: [AlType],
        expectedReturn: AlType? = nil,
        ctx: inout FunctionContext
    ) -> AlType {
        let saved = ctx.env
        let savedClosureRet = ctx.expectedClosureReturn
        for (i, p) in params.enumerated() {
            ctx.env[p] = i < expectedParams.count ? expectedParams[i] : .u64
        }
        ctx.expectedClosureReturn = expectedReturn
        let res = checkClosureBody(body, ctx: &ctx)
        ctx.expectedClosureReturn = savedClosureRet
        ctx.env = saved
        return .fnType(
            params: params.indices.map { $0 < expectedParams.count ? expectedParams[$0] : .u64 },
            returnType: res
        )
    }

    static func checkSimdStaticType(
        baseName: String,
        genericArgs: [TypeExpr],
        method: String,
        argTypes: [AlType] = [],
        ctx: inout FunctionContext
    ) -> AlType? {
        let lanes: Int
        let defaultElem: AlType
        switch baseName {
            case "Simd2": (lanes, defaultElem) = (2, .u64)
            case "Simd4": (lanes, defaultElem) = (4, .u32)
            case "Simd16": (lanes, defaultElem) = (16, .u8)
            default: return nil
        }
        guard method == "load" || method == "splat" || method == "make" || method == "zero" else { return nil }
        if method == "load", argTypes.count >= 2, argTypes[1].isSecret {
            ctx.error("secret value cannot be used as a SIMD load index (cache timing side-channel)")
        }
        let elem =
            genericArgs.first.map {
                resolveType(
                    $0,
                    linearTypes: ctx.linearTypes,
                    enumNames: Set(ctx.enumLayouts.keys),
                    fn: ctx.fnName,
                    into: &ctx.diagnostics
                )
            } ?? defaultElem
        let baseTy: AlType = .simd(lanes: lanes, elem: elem)
        let tainted =
            method == "load"
            ? (argTypes.first?.isSecret == true)
            : argTypes.contains(where: \.isSecret)
        return tainted ? .secret(baseTy) : baseTy
    }

    static func verifyLinearThrowSafety(ctx: inout FunctionContext) {
        if ctx.catchDepth == 0 {
            verifyLinearExitSafety(isErrorExit: true, returningName: nil, ctx: &ctx)
            return
        }
        let baseline = ctx.catchLinearBaselines.last ?? []
        if !ctx.catchConsumedOuterLinear.isEmpty {
            let idx = ctx.catchConsumedOuterLinear.count - 1
            for name in baseline {
                if ctx.unconsumedLinear.contains(name) {
                    ctx.catchUnconsumedOuterAtThrow[idx].insert(name)
                } else {
                    ctx.catchConsumedOuterLinear[idx].insert(name)
                }
            }
        }
        let doLocals = ctx.unconsumedLinear.subtracting(baseline)
        guard !doLocals.isEmpty else { return }
        let deferStart = min(ctx.catchDeferBaselines.last ?? 0, ctx.activeDeferBlocks.count)
        var sim = ctx
        sim.diagnostics = []
        sim.activeDeferBlocks = []
        for entry in ctx.activeDeferBlocks[deferStart...].reversed() {
            _ = checkBlock(entry.body, ctx: &sim)
        }
        for leaked in sim.unconsumedLinear.subtracting(baseline).sorted() {
            ctx.error(
                "linear value '\(leaked)' is leaked on throw inside 'do' block (add 'defer' or consume before exit)"
            )
        }
    }

    static func checkDoCatchExpr(
        body: BlockExpr,
        errorBinding: String?,
        catchBody: BlockExpr,
        ctx: inout FunctionContext
    ) -> AlType {
        let prevCaught = ctx.caughtErrorType
        let preLinear = (unconsumed: ctx.unconsumedLinear, consumed: ctx.consumedLinear)
        ctx.catchDepth += 1
        ctx.catchLinearBaselines.append(preLinear.unconsumed)
        ctx.catchDeferBaselines.append(ctx.activeDeferBlocks.count)
        ctx.catchConsumedOuterLinear.append([])
        ctx.catchUnconsumedOuterAtThrow.append([])
        ctx.caughtErrorType = nil
        let bodyTy = checkBlock(body, ctx: &ctx)
        let postBodyLinear = (unconsumed: ctx.unconsumedLinear, consumed: ctx.consumedLinear)
        let inferredErr = ctx.caughtErrorType ?? .i32
        ctx.catchDepth -= 1
        _ = ctx.catchLinearBaselines.popLast()
        _ = ctx.catchDeferBaselines.popLast()
        let consumedAtThrow = ctx.catchConsumedOuterLinear.popLast() ?? []
        let unconsumedAtThrow = ctx.catchUnconsumedOuterAtThrow.popLast() ?? []
        ctx.caughtErrorType = prevCaught

        // Security (RT-11 C-2): if an outer linear binding is consumed before some throwing site inside `do`
        // and still live at another throwing site, `catch` cannot soundly know whether to release it.
        for ambig in consumedAtThrow.intersection(unconsumedAtThrow).sorted() {
            ctx.error(
                "outer linear value '\(ambig)' is consumed on some throwing paths inside 'do' but not others (ambiguous ownership in 'catch')"
            )
        }
        ctx.unconsumedLinear = preLinear.unconsumed.subtracting(consumedAtThrow)
        ctx.consumedLinear = preLinear.consumed.union(consumedAtThrow)
        let savedEnv = ctx.env
        if let errorBinding {
            ctx.env[errorBinding] = inferredErr
        }
        let catchTy = checkBlock(catchBody, ctx: &ctx)
        ctx.env = savedEnv
        if !blockAlwaysExits(body) && !blockAlwaysExits(catchBody) {
            ctx.unconsumedLinear = postBodyLinear.unconsumed.union(ctx.unconsumedLinear)
            ctx.consumedLinear = postBodyLinear.consumed.intersection(ctx.consumedLinear)
        } else if blockAlwaysExits(catchBody) {
            ctx.unconsumedLinear = postBodyLinear.unconsumed
            ctx.consumedLinear = postBodyLinear.consumed
        }
        if let bodyTrail = body.trailingExpr, !hasDefiniteType(bodyTrail), catchTy != .void {
            return catchTy
        }
        return bodyTy == .void ? catchTy : bodyTy
    }

    static func checkThrowStmt(_ expr: Expr, ctx: inout FunctionContext) {
        let errTy = checkExpr(expr, ctx: &ctx)
        if ctx.catchDepth > 0 {
            if ctx.caughtErrorType == nil { ctx.caughtErrorType = errTy }
        } else if let expected = ctx.thrownType {
            if expected != .i32, errTy != expected {
                ctx.error("cannot throw '\(errTy)' from function declared 'throws(\(expected))'")
            }
        } else {
            ctx.error("'throw' is only allowed inside a 'throws' function or 'do { ... } catch' block")
        }
        verifyLinearThrowSafety(ctx: &ctx)
    }

    static func checkForInStmt(_ loop: ForInStmt, ctx: inout FunctionContext) {
        let collTy = checkExpr(loop.collection, ctx: &ctx)
        if case .span(let elem) = collTy.unwrappedSecret {
            ctx.env[loop.binding] = elem
        } else {
            ctx.env[loop.binding] = .u64
        }
        checkLoopBodyLinearSafety(loop.body, ctx: &ctx)
    }

    static func checkLoopBodyLinearSafety(
        _ body: BlockExpr,
        loopCond: Expr? = nil,
        ctx: inout FunctionContext
    ) {
        propagateLoopBackedgeReadOnlySpans(in: body, ctx: &ctx)
        let outerLinearBefore = ctx.unconsumedLinear
        let preBorrowGen = ctx.borrowOwnerGen
        ctx.loopLinearBaselines.append((outerLinearBefore, ctx.activeDeferBlocks.count))
        defer { ctx.loopLinearBaselines.removeLast() }
        let preCtx = ctx
        _ = checkBlock(body, ctx: &ctx)
        // A value consumed in the body is gone on the next iteration.
        for name in ctx.consumedCopyable.subtracting(preCtx.consumedCopyable).sorted() where preCtx.env[name] != nil {
            ctx.error("'\(name)' is consumed in a loop: the next iteration would use it again")
        }
        if ctx.borrowOwnerGen != preBorrowGen {
            // Back-edge soundness: an owner was mutated/released inside the loop body.
            // Re-check a second iteration starting with the post-iteration borrow generations
            // AND any borrowRefs recorded during iteration 1 (e.g. `v.buf = s.utf8; s.append(33)`)
            // so loop-carried dangling borrows are caught!
            var iter2 = preCtx
            iter2.borrowOwnerGen = ctx.borrowOwnerGen
            iter2.readOnlySpans = ctx.readOnlySpans
            for (binding, refs) in ctx.borrowRefs {
                var merged = iter2.borrowRefs[binding] ?? []
                for ref in refs where !merged.contains(where: { $0.owner == ref.owner && $0.gen == ref.gen }) {
                    merged.append(ref)
                }
                iter2.borrowRefs[binding] = merged
            }
            let priorCount = iter2.diagnostics.count
            if let loopCond { _ = checkExpr(loopCond, ctx: &iter2) }
            _ = checkBlock(body, ctx: &iter2)
            for diag in iter2.diagnostics.dropFirst(priorCount)
            where !ctx.diagnostics.contains(where: { $0.message == diag.message }) {
                ctx.diagnostics.append(diag)
            }
        }
        for consumedOuter in outerLinearBefore.subtracting(ctx.unconsumedLinear).sorted() {
            ctx.error(
                "outer linear value '\(consumedOuter)' cannot be consumed inside a loop (may execute 0 or multiple times)"
            )
        }
        for leakedLocal in ctx.unconsumedLinear.subtracting(outerLinearBefore).sorted() {
            ctx.error("linear value '\(leakedLocal)' created inside a loop must be consumed before the iteration ends")
        }
    }

    static func checkCollectionOrRangeExpr(_ expr: Expr, ctx: inout FunctionContext) -> AlType {
        switch expr {
            case .arrayLit(let elems):
                var elemTy: AlType = .u64
                for (i, e) in elems.enumerated() {
                    let t = checkExpr(e, ctx: &ctx)
                    if i == 0 { elemTy = t }
                }
                return .span(elemTy)
            case .dictLit(let entries):
                for entry in entries {
                    _ = checkExpr(entry.key, ctx: &ctx)
                    _ = checkExpr(entry.value, ctx: &ctx)
                }
                return .structType("Dictionary__u64__u64")
            case .tupleLit(let elems):
                for el in elems { _ = checkExpr(el.value, ctx: &ctx) }
                return .void
            case .range(let start, let end, let inclusive):
                if checkExpr(start, ctx: &ctx).isSecret || checkExpr(end, ctx: &ctx).isSecret {
                    ctx.error("secret value cannot be used as a range bound (cache timing side-channel)")
                }
                if let lo = evalConstInt(start), let hi = evalConstInt(end), lo < 0 || hi < 0 || lo > hi {
                    ctx.error("compile-time range invariant violated: \(lo)\(inclusive ? "..=" : "..")\(hi)")
                }
                return .usize
            case .spread(let inner):
                return checkExpr(inner, ctx: &ctx)
            default:
                return .void
        }
    }

    static func checkNestedMemberAssign(
        target: String,
        field: String,
        op: AssignOp,
        val: Expr,
        rhsTy: AlType,
        ctx: inout FunctionContext
    ) {
        guard let fieldTy = resolvePlaceType(target: "\(target).\(field)", ctx: &ctx) else { return }
        if isNonEscapingType(fieldTy, ctx: ctx), ctx.mutParamNames.contains(target) {
            ctx.error(
                "cannot assign span or local struct into field '\(target).\(field)' of caller-owned 'mut' parameter (stack buffer would dangle on return)"
            )
        }
        checkConcreteTypeCompatibility(
            expected: fieldTy,
            actual: rhsTy,
            actualExpr: val,
            what: "assignment to '\(target).\(field)'",
            ctx: &ctx
        )
        checkAssignLiteralFits(val, op: op, as: fieldTy, target: "\(target).\(field)", ctx: &ctx)
        if rhsTy.isSecret && !fieldTy.isSecret {
            ctx.error("cannot assign 'secret' value to public field '\(target).\(field)'")
        }
        if rhsTy.isUntrusted && !fieldTy.isUntrusted {
            ctx.error(
                "cannot assign 'untrusted' value to trusted field '\(target).\(field)' without 'reflect.endorse(...)'"
            )
        }
    }

    static func resolvePlaceType(target: String, ctx: inout FunctionContext) -> AlType? {
        let segments = target.split(separator: ".").map(String.init)
        guard let root = segments.first, var curTy = ctx.env[root] else { return nil }
        for (depth, seg) in segments.enumerated().dropFirst() {
            guard let owner = structTypeName(curTy),
                let layout = ctx.structLayouts[owner]
            else { return nil }
            if let fInfo = layout.field(seg) {
                rejectActorStateAccess(
                    typeName: owner,
                    field: seg,
                    writing: true,
                    onSelf: depth == 1 && root == "self",
                    ctx: &ctx
                )
                if !fInfo.isMutable {
                    ctx.error("cannot mutate immutable 'let' field '\(seg)' on '\(owner)'")
                }
                curTy = fInfo.type
            } else if let setterSig = ctx.fnSigs["\(owner).__set_\(seg)"] {
                // A computed property yields a copy: it can only be the last step of a written place.
                guard depth == segments.count - 1 else {
                    ctx.error(
                        "cannot write through computed property '\(owner).\(seg)': it returns a copy, not a place"
                    )
                    return nil
                }
                rejectActorStateAccess(
                    typeName: owner,
                    field: seg,
                    writing: true,
                    onSelf: depth == 1 && root == "self",
                    ctx: &ctx
                )
                for accessor in ["\(owner).__set_\(seg)", "\(owner).__get_\(seg)"] where ctx.fnSigs[accessor] != nil {
                    ctx.resolvedCallees.insert(accessor)
                    if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(accessor) }
                }
                curTy = setterSig.params.count >= 2 ? setterSig.params[1] : .void
            } else if ctx.fnSigs["\(owner).__get_\(seg)"] != nil {
                ctx.error("cannot assign to read-only computed property '\(owner).\(seg)'")
                return nil
            } else {
                return nil
            }
        }
        return curTy
    }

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

    private static func isRuntimeIntrinsicType(_ name: String) -> Bool {
        name == "TaskGroup" || name.hasPrefix("TaskGroup__")
            || name == "Atomic" || name.hasPrefix("Atomic__")
            || name == "Mutex" || name.hasPrefix("Mutex__")
            || name == "Semaphore"
    }

    private static let builtinRuntimeMethodNames: Set<String> = [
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
