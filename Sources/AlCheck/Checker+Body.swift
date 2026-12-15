internal import AlParse

extension Checker {
    static func checkBlock(_ block: BlockExpr, ctx: inout FunctionContext) -> AlType {
        let savedDeferCount = ctx.activeDeferBlocks.count
        // A binding declared inside the block (`let x` shadowing an outer `var x`) ends with it.
        let savedImmutable = ctx.immutableBindings
        let savedConcurrentMutable = ctx.concurrentOuterMutable
        defer {
            ctx.immutableBindings = savedImmutable
            ctx.concurrentOuterMutable = savedConcurrentMutable
        }
        var localDefers: [(onError: Bool, body: BlockExpr)] = []
        for stmt in block.statements {
            if case .deferStmt(let onError, let body) = stmt {
                localDefers.append((onError, body))
                ctx.activeDeferBlocks.append((onError, body))
            } else {
                checkStmt(stmt, ctx: &ctx)
            }
        }
        var result: AlType = .void
        if let trailing = block.trailingExpr {
            result = checkExpr(trailing, ctx: &ctx)
            if case .ident(let name) = trailing, ctx.unconsumedLinear.contains(name) {
                consumeLinear(name, ctx: &ctx)
            }
        }
        ctx.activeDeferBlocks.removeLast(ctx.activeDeferBlocks.count - savedDeferCount)
        for entry in localDefers.reversed() where !entry.onError {
            _ = checkBlock(entry.body, ctx: &ctx)
        }
        return result
    }

    static func verifyLinearExitSafety(
        isErrorExit: Bool,
        returningName: String?,
        ctx: inout FunctionContext
    ) {
        guard !ctx.unconsumedLinear.isEmpty else { return }
        // Simulate running active enclosing defers on a copy of unconsumed linear state.
        var sim = ctx
        sim.diagnostics = []
        sim.activeDeferBlocks = []
        if let returningName, sim.unconsumedLinear.contains(returningName) {
            sim.unconsumedLinear.remove(returningName)
            sim.consumedLinear.insert(returningName)
        }
        for entry in ctx.activeDeferBlocks.reversed() where !entry.onError || isErrorExit {
            _ = checkBlock(entry.body, ctx: &sim)
        }
        let exitKind = isErrorExit ? "throw" : "early return"
        for leaked in sim.unconsumedLinear.sorted() {
            ctx.error("linear value '\(leaked)' is leaked on \(exitKind) (add 'defer' or consume before exit)")
        }
    }

    private static func checkStmt(_ stmt: Stmt, ctx: inout FunctionContext) {
        switch stmt {
            case .letBind(let name, let tyExpr, let val):
                checkBinding(name: name, tyExpr: tyExpr, val: val, isAsyncLet: false, isMutable: false, ctx: &ctx)

            case .varBind(let name, let tyExpr, let val):
                checkBinding(name: name, tyExpr: tyExpr, val: val, isAsyncLet: false, isMutable: true, ctx: &ctx)

            case .asyncLetBind(let name, let tyExpr, let val):
                checkBinding(name: name, tyExpr: tyExpr, val: val, isAsyncLet: true, isMutable: false, ctx: &ctx)

            case .ghostBind(let name, let tyExpr, let val):
                checkGhostBinding(name: name, tyExpr: tyExpr, val: val, ctx: &ctx)

            case .assign(let target, let op, let val):
                checkConcurrentCapture(target, ctx: &ctx)
                checkMutable(target, what: "assign to", ctx: &ctx)
                invalidateBorrows(of: target, ctx: &ctx)
                let rhsTy = checkExpr(val, ctx: &ctx)
                if let lhsTy = ctx.env[target] {
                    if ctx.mutParamNames.contains(target),
                        let ownerName = structTypeName(lhsTy), ctx.structLayouts[ownerName]?.isLocal == true
                    {
                        ctx.error(
                            "cannot assign local struct '\(ownerName)' into caller-owned 'mut' parameter '\(target)' (stack buffers inside it would dangle on return)"
                        )
                    }
                    checkConcreteTypeCompatibility(
                        expected: lhsTy,
                        actual: rhsTy,
                        actualExpr: val,
                        what: "assignment to '\(target)'",
                        ctx: &ctx
                    )
                    checkAssignLiteralFits(val, op: op, as: lhsTy, target: target, ctx: &ctx)
                    updateReadOnlySpanBacking(name: target, type: lhsTy, from: val, isReassign: true, ctx: &ctx)
                    if rhsTy.isSecret && !lhsTy.isSecret {
                        ctx.error("cannot assign 'secret' value to public variable '\(target)'")
                    }
                    if rhsTy.isUntrusted && !lhsTy.isUntrusted {
                        ctx.error(
                            "cannot assign 'untrusted' value to trusted variable '\(target)' without 'reflect.endorse(...)'"
                        )
                    }
                }
                recordBorrowRef(binding: target, from: val, ctx: &ctx)
                updateInputSpanDerived(binding: target, from: val, ctx: &ctx)

            case .memberAssign(let target, let field, let op, let val):
                checkConcurrentCapture(target, ctx: &ctx)
                checkMutable(target, what: "mutate a field of", ctx: &ctx)
                checkMemberAssign(target: target, field: field, op: op, val: val, ctx: &ctx)

            case .indexAssign(let target, let idx, let val):
                checkConcurrentCapture(target, ctx: &ctx)
                checkIndexAssign(target: target, idx: idx, val: val, ctx: &ctx)

            case .returnStmt(let expr):
                checkReturnStmt(expr, ctx: &ctx)
            case .throwStmt(let expr):
                checkThrowStmt(expr, ctx: &ctx)

            case .breakStmt, .continueStmt:
                break

            case .forRange(let loop):
                _ = checkExpr(loop.start, ctx: &ctx)
                if checkExpr(loop.end, ctx: &ctx).isSecret {
                    ctx.error("secret value cannot control loop bound (timing side-channel)")
                }
                ctx.env[loop.binding] = .usize
                checkLoopBodyLinearSafety(loop.body, ctx: &ctx)

            case .forIn(let loop):
                checkForInStmt(loop, ctx: &ctx)

            case .forCond(let loop):
                if ctx.policy >= .safe, !ctx.allowsDiv, loop.limit == nil {
                    ctx.error("conditional 'for' loop requires a 'limit <expr>' termination bound (or 'effects div')")
                }
                if checkExpr(loop.cond, ctx: &ctx).isSecret {
                    ctx.error("secret value cannot control conditional loop (timing side-channel)")
                }
                checkLoopBodyLinearSafety(loop.body, loopCond: loop.cond, ctx: &ctx)

            case .deferStmt(_, let body):
                _ = checkBlock(body, ctx: &ctx)

            case .expr(let expr):
                _ = checkExpr(expr, ctx: &ctx)
        }
    }

    private static func checkIndexAssign(target: String, idx: Expr, val: Expr, ctx: inout FunctionContext) {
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

    private static func checkMemberAssign(
        target: String,
        field: String,
        op: AssignOp,
        val: Expr,
        ctx: inout FunctionContext
    ) {
        let rhsTy = checkExpr(val, ctx: &ctx)
        if field.contains(".") {
            checkNestedMemberAssign(target: target, field: field, op: op, val: val, rhsTy: rhsTy, ctx: &ctx)
            appendBorrowRefs(binding: target, from: val, ctx: &ctx)
            updateReadOnlySpanBacking(name: target, type: rhsTy, from: val, isReassign: true, ctx: &ctx)
            return
        }
        guard let baseTy = ctx.env[target], let typeName = structTypeName(baseTy) else { return }
        if let layout = ctx.structLayouts[typeName], let fInfo = layout.field(field) {
            if layout.isActor, ctx.enclosingType != typeName {
                ctx.error(
                    "actor field '\(typeName).\(field)' is actor-isolated and cannot be mutated directly outside '\(typeName)'"
                )
            }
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
            return
        }
        if ctx.fnSigs["\(typeName).__get_\(field)"] != nil {
            ctx.error("cannot assign to read-only computed property '\(typeName).\(field)'")
        }
    }

    private static func checkGhostBinding(
        name: String,
        tyExpr: TypeExpr?,
        val: Expr,
        ctx: inout FunctionContext
    ) {
        let prevGhost = ctx.inGhostContext
        ctx.inGhostContext = true
        checkBinding(name: name, tyExpr: tyExpr, val: val, isAsyncLet: false, isMutable: false, ctx: &ctx)
        ctx.inGhostContext = prevGhost
        ctx.ghostBindings.insert(name)
    }

    private static func checkBinding(
        name: String,
        tyExpr: TypeExpr?,
        val: Expr,
        isAsyncLet: Bool,
        isMutable: Bool,
        ctx: inout FunctionContext
    ) {
        if isAsyncLet, !ctx.isAsync {
            ctx.error("'async let' can only be used inside an 'async' function")
        }
        let prev = ctx.inAwait
        let prevConcurrent = ctx.concurrentOuterMutable
        if isAsyncLet {
            ctx.inAwait = true
            ctx.concurrentOuterMutable.formUnion(outerUnsafeMutableBindings(in: ctx))
        }
        let enumNames = Set(ctx.enumLayouts.keys)
        let declaredOpt = tyExpr.map {
            resolveType($0, linearTypes: ctx.linearTypes, enumNames: enumNames, fn: ctx.fnName, into: &ctx.diagnostics)
        }
        let inferred: AlType
        if case .closure(let cParams, let cBody) = val,
            let decl = declaredOpt, case .fnType(let expParams, _) = decl.unwrappedSecret
        {
            inferred = checkClosureWithExpected(params: cParams, body: cBody, expectedParams: expParams, ctx: &ctx)
        } else {
            inferred = checkExpr(val, ctx: &ctx)
        }
        if isAsyncLet {
            ctx.inAwait = prev
            ctx.concurrentOuterMutable = prevConcurrent
        }
        let declared = declaredOpt ?? inferred
        if tyExpr != nil {
            checkLiteralFits(val, as: declared, what: "binding '\(name)'", ctx: &ctx)
            if case .span(let elem) = declared.unwrappedSecret, case .arrayLit(let elems) = val,
                isPureNumericLiteralExpr(val)
            {
                // Integer array literals (`let k: Span<u8> = [1, 2, 3]`) adopt the declared integer element width,
                // so each element must fit it.
                checkLiteralElementsFit(elems, as: elem, binding: name, ctx: &ctx)
            } else {
                checkConcreteTypeCompatibility(
                    expected: declared,
                    actual: inferred,
                    actualExpr: val,
                    what: "binding '\(name)'",
                    ctx: &ctx
                )
            }
        } else if case .closure = val {
            ctx.error(
                "closure binding '\(name)' requires an explicit function type annotation (e.g. 'let \(name): (u64) -> u64 = ...')"
            )
        } else {
            checkUntypedBindingLiteral(val, name: name, ctx: &ctx)
        }
        if inferred.isSecret && !declared.isSecret {
            ctx.error("cannot bind 'secret' value to public '\(name)'")
        }
        if inferred.isUntrusted && !declared.isUntrusted {
            ctx.error(
                "cannot bind 'untrusted' value to trusted '\(name)' without explicit 'reflect.endorse(...)'"
            )
        }
        if declared.isLinear, case .ident(let srcName) = val {
            consumeLinear(srcName, ctx: &ctx)
        }
        ctx.env[name] = declared
        ctx.concurrentOuterMutable.remove(name)
        if !isMutable {
            ctx.immutableBindings.insert(name)
        } else {
            ctx.immutableBindings.remove(name)
        }
        updateReadOnlySpanBacking(name: name, type: declared, from: val, isReassign: false, ctx: &ctx)
        if let constLen = evalConstSpanLen(val, ctx: ctx) {
            ctx.constSpanLengths[name] = constLen
        }
        recordBorrowRef(binding: name, from: val, ctx: &ctx)
        updateInputSpanDerived(binding: name, from: val, ctx: &ctx)
        if declared.isLinear { ctx.unconsumedLinear.insert(name) }
    }

    static func checkExpr(_ expr: Expr, ctx: inout FunctionContext) -> AlType {
        switch expr {
            case .intLit, .bigIntLit: return .i32
            case .floatLit: return .f64
            case .boolLit: return .bool
            case .charLit: return .u8
            case .stringLit: return .structType("Str")
            case .arrayLit, .dictLit, .range, .spread:
                return checkCollectionOrRangeExpr(expr, ctx: &ctx)
            case .keyPath: return .structType("KeyPath")
            case .contextualInit, .contextualMember: return .void
            case .ident(let name): return checkIdent(name, ctx: &ctx)
            case .moveExpr(let inner): return checkMove(inner, ctx: &ctx)
            case .mutExpr(let inner), .unary(_, let inner):
                return checkExpr(inner, ctx: &ctx)
            case .tryPropagate(let inner):
                let innerTy = checkExpr(inner, ctx: &ctx)
                verifyLinearExitSafety(isErrorExit: false, returningName: nil, ctx: &ctx)
                if case .enumType(let enumName) = innerTy.unwrappedSecret,
                    let layout = ctx.enumLayouts[enumName],
                    let okCase = layout.case("ok") ?? layout.case("some")
                {
                    if let fnRet = ctx.fnSigs[ctx.fnName]?.returnType,
                        case .enumType(let retEnum) = fnRet.unwrappedSecret,
                        let retLayout = ctx.enumLayouts[retEnum],
                        (retLayout.case("err") ?? retLayout.case("none")) != nil
                    {
                        return okCase.payloadType ?? .void
                    }
                    ctx.error(
                        "postfix '?' requires enclosing function '\(ctx.fnName)' to return a Result ('err') or Option ('none') enum"
                    )
                    return okCase.payloadType ?? .void
                }
                return innerTy
            case .awaitExpr(let inner):
                return checkAwait(inner, ctx: &ctx)
            case .tryExpr(let inner):
                let prevTry = ctx.inTry
                ctx.inTry = true
                let res = checkExpr(inner, ctx: &ctx)
                ctx.inTry = prevTry
                verifyLinearThrowSafety(ctx: &ctx)
                return res
            case .doCatch(let body, let errorBinding, let catchBody):
                return checkDoCatchExpr(body: body, errorBinding: errorBinding, catchBody: catchBody, ctx: &ctx)
            case .member(let base, let name): return checkMember(base: base, name: name, ctx: &ctx)
            case .index(let base, let idx): return checkIndex(base: base, idx: idx, ctx: &ctx)
            case .slice(let base, let start, let end, let inclusive):
                return checkSlice(base: base, start: start, end: end, inclusive: inclusive, ctx: &ctx)
            case .genericType(let name, let args):
                if let spec = specializedStructName(name, args: args) {
                    return .structType(spec)
                }
                return .structType(name)
            case .closure(let params, let body):
                let saved = ctx.env
                for p in params { ctx.env[p] = .u64 }
                let res = checkBlock(body, ctx: &ctx)
                ctx.env = saved
                return .fnType(params: params.map { _ in .u64 }, returnType: res)
            case .call(let callee, let genArgs, let args):
                return checkCall(callee: callee, genericArgs: genArgs, args: args, ctx: &ctx)
            case .binary(let op, let lhs, let rhs): return checkBinary(op: op, lhs: lhs, rhs: rhs, ctx: &ctx)
            case .cast(let inner, let targetTy): return checkCast(inner: inner, targetTy: targetTy, ctx: &ctx)
            case .ifExpr(let cond, let thenB, let elseB):
                return checkIf(cond: cond, thenB: thenB, elseB: elseB, ctx: &ctx)
            case .switchExpr(let subject, let arms): return checkSwitch(subject: subject, arms: arms, ctx: &ctx)
            case .block(let b): return checkBlock(b, ctx: &ctx)
        }
    }

    private static let builtinNamespaces: Set<String> = [
        "Span", "StackBuf", "HeapBuf", "RawBuf", "ConstantTime", "Bits", "Math", "TaskGroup", "Simd", "Atomic",
        "Mutex", "Semaphore", "ConsoleCap", "Math", "ObjC", "Ane", "Gpu", "reflect", "self", "Self",
        "Array", "Dictionary", "String", "Range", "KeyPath", "i8", "i16", "i32", "i64",
        "u8", "u16", "u32", "u64", "u128", "usize", "isize", "i128", "f32", "f64", "bool", "Str"
    ]

    private static func checkIdent(_ name: String, ctx: inout FunctionContext) -> AlType {
        checkConcurrentCapture(name, ctx: &ctx)
        if let refs = ctx.borrowRefs[name] {
            for ref in refs where ctx.borrowOwnerGen[ref.owner, default: 0] != ref.gen {
                ctx.error(
                    "use of dangling span view '\(name)' after its owner '\(ref.owner)' was mutated or released"
                )
            }
        }
        if !ctx.inGhostContext, ctx.ghostBindings.contains(name) {
            ctx.error(
                "0-graded ghost binding '\(name)' cannot flow into runtime code (only allowed in 'ghost' bindings and 'spec'/'invariant' clauses)"
            )
        }
        if ctx.consumedLinear.contains(name) {
            ctx.error("use of already-moved linear value '\(name)'")
        }
        if let ty = ctx.env[name] { return ty }
        if let constSig = ctx.fnSigs["__const_\(name)"]
            ?? ctx.enclosingType.flatMap({ ctx.fnSigs["\($0).__const_\(name)"] })
        {
            return constSig.returnType
        }
        if ctx.fnSigs[name] != nil || ctx.structLayouts[name] != nil || ctx.enumLayouts[name] != nil
            || ctx.linearTypes.contains(name) || builtinNamespaces.contains(name)
            || (ctx.enclosingType.map { ctx.fnSigs["\($0).\(name)"] != nil } ?? false)
        {
            return .i32
        }
        ctx.error("use of undeclared identifier '\(name)'")
        return .i32
    }

    private static func checkMove(_ inner: Expr, ctx: inout FunctionContext) -> AlType {
        let ty = checkExpr(inner, ctx: &ctx)
        if case .ident(let name) = inner {
            consumeLinear(name, ctx: &ctx)
        }
        return ty
    }

    static func consumeLinear(_ name: String, ctx: inout FunctionContext) {
        invalidateBorrows(of: name, ctx: &ctx)
        if ctx.consumedLinear.contains(name) {
            ctx.error("linear value '\(name)' cannot be moved more than once")
        } else if ctx.unconsumedLinear.remove(name) != nil {
            ctx.consumedLinear.insert(name)
        }
    }

    static func structTypeName(_ ty: AlType) -> String? {
        switch ty.unwrappedSecret {
            case .structType(let n), .linear(let n): return n
            default: return nil
        }
    }

    private static func checkMember(base: Expr, name: String, ctx: inout FunctionContext) -> AlType {
        if case .ident("reflect") = base, name == "declassify", ctx.fnName != testFunctionName {
            ctx.error("'reflect.declassify' is only allowed inside 'spec' or 'proof' blocks, never in runtime code")
        }
        if case .ident(let enumName) = base, ctx.enumLayouts[enumName]?.case(name) != nil {
            return .enumType(enumName)
        }
        if case .ident(let owner) = base, let constSig = ctx.fnSigs["\(owner).__const_\(name)"] {
            return constSig.returnType
        }
        let baseTy = checkExpr(base, ctx: &ctx)
        if name == "count", case .span = baseTy { return .usize }
        if name == "ptr", case .span = baseTy { return .structType("Str") }
        if name == "len", case .span = baseTy {
            ctx.error("Span has no member 'len'; use '.count' instead")
            return .usize
        }
        if name == "count", isUnsizedStr(base, baseTy, ctx: ctx) {
            ctx.error(unsupportedStrAccess)
            return .usize
        }
        if name == "utf8" {
            if baseTy.isLinear, case .ident = base {
                // OK: borrowing an owned local/param binding (tracked via `borrowOwners`).
            } else if baseTy.isLinear {
                ctx.error(
                    "cannot take '.utf8' view of temporary linear '\(baseTy)' (heap storage would leak); bind it to a local variable first"
                )
            }
            return .span(.u8)
        }
        if let typeName = structTypeName(baseTy) {
            return checkStructMemberAccess(typeName: typeName, name: name, ctx: &ctx)
        }
        return .i32
    }

    private static func checkIndex(base: Expr, idx: Expr, ctx: inout FunctionContext) -> AlType {
        let baseTy = checkExpr(base, ctx: &ctx)
        if checkExpr(idx, ctx: &ctx).isSecret {
            ctx.error("secret value cannot be used as an array/span index (cache timing side-channel)")
        }
        if let baseLen = evalConstSpanLen(base, ctx: ctx), let idxVal = evalConstInt(idx) {
            if idxVal < 0 || idxVal >= baseLen {
                ctx.error("compile-time index out of bounds: index \(idxVal) for span of length \(baseLen)")
            }
        }
        if case .span(let elem) = baseTy.unwrappedSecret { return elem }
        if isUnsizedStr(base, baseTy, ctx: ctx) { ctx.error(unsupportedStrAccess) }
        return .u8
    }
}
