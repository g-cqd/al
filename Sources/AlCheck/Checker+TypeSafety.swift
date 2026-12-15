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
        guard let stride, let first = args.first?.value, let count = evalConstInt(first) else { return }
        if count < 0 {
            ctx.error("StackBuf.\(methodName) count cannot be negative (\(count))")
        } else if count > maxStackBufBytes / stride {
            ctx.error(
                "StackBuf.\(methodName)(\(count)) exceeds \(maxStackBufBytes)-byte stack frame limit (use HeapBuf or Span(heap: ...))"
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
        for (idx, field) in layout.fields.enumerated() {
            let argIdx: Int? =
                args.firstIndex(where: { $0.label == field.name })
                ?? (idx < args.count ? idx : nil)
            guard let argIdx, argIdx < argTypes.count else { continue }
            let argTy = argTypes[argIdx]
            checkConcreteTypeCompatibility(
                expected: field.type,
                actual: argTy,
                what: "field '\(typeName).\(field.name)' initializer",
                ctx: &ctx
            )
            if argTy.isSecret && !field.type.isSecret {
                ctx.error("cannot initialize public field '\(typeName).\(field.name)' with 'secret' value")
            }
            if argTy.isUntrusted && !field.type.isUntrusted {
                ctx.error(
                    "cannot initialize trusted field '\(typeName).\(field.name)' with 'untrusted' value without 'reflect.endorse(...)'"
                )
            }
            if field.type.isLinear, case .ident(let argName) = args[argIdx].value,
                ctx.unconsumedLinear.contains(argName)
            {
                consumeLinear(argName, ctx: &ctx)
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
        if payloadTy.isLinear, let firstArg = args.first, case .ident(let argName) = firstArg.value,
            ctx.unconsumedLinear.contains(argName)
        {
            consumeLinear(argName, ctx: &ctx)
        }
    }

    private static func isPureIntegerLiteral(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .charLit: return true
            case .unary(let op, let inner): return op != .not && isPureIntegerLiteral(inner)
            default: return false
        }
    }

    static func checkConcreteTypeCompatibility(
        expected: AlType,
        actual: AlType,
        actualExpr: Expr? = nil,
        what: String,
        ctx: inout FunctionContext
    ) {
        let lhs = expected.unwrappedSecret
        let rhs = actual.unwrappedSecret
        if lhs == rhs || lhs == .void || rhs == .void { return }
        switch (lhs, rhs) {
            case (.span(let lElem), .span(let rElem)):
                if lElem.unwrappedSecret != rElem.unwrappedSecret {
                    ctx.error(
                        "type mismatch in \(what): expected 'Span<\(lElem)>', got 'Span<\(rElem)>'"
                    )
                }
            case (.fnType(let lParams, let lRet), .fnType(let rParams, let rRet)):
                if lParams.count != rParams.count {
                    ctx.error(
                        "function arity mismatch in \(what): expected \(lParams.count) parameter(s), got \(rParams.count)"
                    )
                }
                for (pIdx, (lp, rp)) in zip(lParams, rParams).enumerated() {
                    checkConcreteTypeCompatibility(
                        expected: lp,
                        actual: rp,
                        what: "parameter \(pIdx + 1) of \(what)",
                        ctx: &ctx
                    )
                }
                checkConcreteTypeCompatibility(expected: lRet, actual: rRet, what: "return type of \(what)", ctx: &ctx)
            case (.structType(let ln), .structType(let rn)),
                (.linear(let ln), .linear(let rn)),
                (.structType(let ln), .linear(let rn)),
                (.linear(let ln), .structType(let rn)):
                if ln != rn && !ln.hasPrefix("\(rn)__") && !rn.hasPrefix("\(ln)__") {
                    ctx.error("type mismatch in \(what): expected '\(ln)', got '\(rn)'")
                }
            case (.enumType(let ln), .enumType(let rn)):
                if ln != rn {
                    ctx.error("type mismatch in \(what): expected enum '\(ln)', got '\(rn)'")
                }
            case (.structType("Str"), .span(.u8)), (.span(.u8), .structType("Str")):
                return
            case (.structType(let ln), _) where ln == "Str" || ctx.structLayouts[ln] != nil:
                if case .enumType = rhs {
                    ctx.error("type mismatch in \(what): expected '\(ln)', got '\(rhs)'")
                } else if isScalarType(rhs) {
                    ctx.error("type mismatch in \(what): expected '\(ln)', got '\(rhs)'")
                }
            case (_, .structType(let rn)) where rn == "Str" || ctx.structLayouts[rn] != nil:
                if isScalarType(lhs) {
                    ctx.error("type mismatch in \(what): expected '\(lhs)', got '\(rn)'")
                }
            default:
                if rhs.canLosslesslyWiden(to: lhs) { return }
                if let expr = actualExpr, isPureIntegerLiteral(expr), lhs.isInt { return }
                if let lhsCat = ValueCategory(lhs), let rhsCat = ValueCategory(rhs), lhsCat != rhsCat {
                    ctx.error(
                        "type mismatch in \(what): expected \(lhsCat.description), got \(rhsCat.description)"
                    )
                }
                return
        }
    }

    static func checkClosureWithExpected(
        params: [String],
        body: BlockExpr,
        expectedParams: [AlType],
        ctx: inout FunctionContext
    ) -> AlType {
        let saved = ctx.env
        for (i, p) in params.enumerated() {
            ctx.env[p] = i < expectedParams.count ? expectedParams[i] : .u64
        }
        let res = checkBlock(body, ctx: &ctx)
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
        return .simd(lanes: lanes, elem: elem)
    }

    static func checkSimdInstanceType(
        lanes: Int,
        elem: AlType,
        method: String,
        ctx: inout FunctionContext
    ) -> AlType {
        switch method {
            case "store": return .void
            case "lane", "reduce_add", "reduce_or", "reduce_xor": return elem
            case "any_nonzero", "all_zero": return .bool
            case "movemask":
                if !(lanes == 16 && elem.unwrappedSecret == .u8) {
                    ctx.error("'movemask()' is only supported on 'Simd16<u8>' (not 'Simd\(lanes)<\(elem)>')")
                }
                return .u32
            default: return .simd(lanes: lanes, elem: elem)
        }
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
        let outerLinearBefore = ctx.unconsumedLinear
        let preBorrowGen = ctx.borrowOwnerGen
        let preCtx = ctx
        _ = checkBlock(body, ctx: &ctx)
        if ctx.borrowOwnerGen != preBorrowGen {
            // Back-edge soundness: an owner was mutated/released inside the loop body.
            // Re-check a second iteration starting with the post-iteration borrow generations
            // AND any borrowRefs recorded during iteration 1 (e.g. `v.buf = s.utf8; s.append(33)`)
            // so loop-carried dangling borrows are caught!
            var iter2 = preCtx
            iter2.borrowOwnerGen = ctx.borrowOwnerGen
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
            what: "assignment to '\(target).\(field)'",
            ctx: &ctx
        )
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
        for seg in segments.dropFirst() {
            guard let owner = structTypeName(curTy),
                let layout = ctx.structLayouts[owner],
                let fInfo = layout.field(seg)
            else { return nil }
            if layout.isActor, ctx.enclosingType != owner {
                ctx.error(
                    "actor field '\(owner).\(seg)' is actor-isolated and cannot be mutated directly outside '\(owner)'"
                )
            }
            if !fInfo.isMutable {
                ctx.error("cannot mutate immutable 'let' field '\(seg)' on '\(owner)'")
            }
            curTy = fInfo.type
        }
        return curTy
    }

    static func checkReturnStmt(_ expr: Expr?, ctx: inout FunctionContext) {
        var returnedName: String?
        if let expr {
            let retValTy = checkExpr(expr, ctx: &ctx)
            if let expectedRet = ctx.fnSigs[ctx.fnName]?.returnType {
                if case .span = expectedRet.unwrappedSecret, !exprDerivesFromInputSpan(expr, ctx: ctx) {
                    ctx.error(
                        "cannot return span derived from local storage from '\(ctx.fnName)'; returned span must derive from the input Span parameter"
                    )
                }
                checkConcreteTypeCompatibility(
                    expected: expectedRet,
                    actual: retValTy,
                    what: "return from '\(ctx.fnName)'",
                    ctx: &ctx
                )
                if retValTy.isSecret && !expectedRet.isSecret {
                    ctx.error("cannot return 'secret' value from public function '\(ctx.fnName)'")
                }
                if retValTy.isUntrusted && !expectedRet.isUntrusted {
                    ctx.error(
                        "cannot return 'untrusted' value from trusted function '\(ctx.fnName)' without 'reflect.endorse(...)'"
                    )
                }
            }
            if case .ident(let name) = expr, ctx.unconsumedLinear.contains(name) {
                returnedName = name
                consumeLinear(name, ctx: &ctx)
            }
        }
        verifyLinearExitSafety(isErrorExit: false, returningName: returnedName, ctx: &ctx)
    }

    static func checkStructMemberAccess(typeName: String, name: String, ctx: inout FunctionContext) -> AlType {
        if let layout = ctx.structLayouts[typeName], let field = layout.field(name) {
            if layout.isActor, ctx.enclosingType != typeName {
                ctx.error(
                    "actor field '\(typeName).\(name)' is actor-isolated and cannot be read directly outside '\(typeName)'"
                )
            }
            return field.type
        }
        if let getterSig = ctx.fnSigs["\(typeName).__get_\(name)"] {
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
        "withLock", "with_lock", "fetch_add", "fetch_sub", "load", "store", "compare_exchange",
        "signal", "wait", "try_wait", "destroy", "run", "create"
    ]

    private static func isScalarType(_ ty: AlType) -> Bool {
        switch ty.unwrappedSecret {
            case .bool, .u8, .u16, .u32, .u64, .usize, .i32, .i64, .f32, .f64:
                return true
            default:
                return false
        }
    }
}
