internal import AlParse

extension Checker {
    static func checkBlock(_ block: BlockExpr, ctx: inout FunctionContext) -> AlType {
        let savedDeferCount = ctx.activeDeferBlocks.count
        // A binding declared inside the block (`let x` shadowing an outer `var x`) ends with it.
        let savedImmutable = ctx.immutableBindings
        let savedConcurrentMutable = ctx.concurrentOuterMutable
        let savedInUnsafe = ctx.inUnsafeBlock
        if block.isUnsafe { ctx.inUnsafeBlock = true }
        defer {
            ctx.immutableBindings = savedImmutable
            ctx.concurrentOuterMutable = savedConcurrentMutable
            ctx.inUnsafeBlock = savedInUnsafe
        }
        var localDefers: [(onError: Bool, errorBinding: String?, body: BlockExpr)] = []
        for stmt in block.statements {
            if case .deferStmt(let onError, let errorBinding, let body) = stmt {
                if onError {
                    var errCtx = ctx
                    errCtx.diagnostics = []
                    errCtx.activeDeferBlocks = []
                    checkDeferBody(body, errorBinding: errorBinding, ctx: &errCtx)
                    ctx.diagnostics.append(contentsOf: errCtx.diagnostics)
                    ctx.resolvedCallees.formUnion(errCtx.resolvedCallees)
                    ctx.resolvedUnguardedCallees.formUnion(errCtx.resolvedUnguardedCallees)
                }
                localDefers.append((onError, errorBinding, body))
                ctx.activeDeferBlocks.append((onError, errorBinding, body))
            } else {
                checkStmt(stmt, ctx: &ctx)
            }
        }
        var result: AlType = .void
        if let trailing = block.trailingExpr {
            result = checkExpr(trailing, ctx: &ctx)
            rejectReturningBorrowed(trailing, ctx: &ctx)
            if case .ident(let name) = trailing, isOwnedLinear(name, ctx: ctx) {
                consumeLinear(name, ctx: &ctx)
            }
        }
        ctx.activeDeferBlocks.removeLast(ctx.activeDeferBlocks.count - savedDeferCount)
        for entry in localDefers.reversed() where !entry.onError {
            checkDeferBody(entry.body, errorBinding: entry.errorBinding, ctx: &ctx)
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
            checkDeferBody(entry.body, errorBinding: entry.errorBinding, ctx: &sim)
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
                rejectWriteToConstant(targetExpr(target), what: "assign to", ctx: &ctx)
                checkMutable(target, what: "assign to", ctx: &ctx)
                invalidateBorrows(of: target, ctx: &ctx)
                let rhsTy = checkExpr(val, ctx: &ctx)
                if op == .set { checkLinearReassignment(target, value: rhsTy, ctx: &ctx) }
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
                rejectWriteToConstant(targetExpr(target, path: field), what: "assign to a field of", ctx: &ctx)
                checkMutable(target, what: "mutate a field of", ctx: &ctx)
                checkMemberAssign(target: target, field: field, op: op, val: val, ctx: &ctx)

            case .indexAssign(let target, let idx, let val):
                checkConcurrentCapture(target, ctx: &ctx)
                rejectWriteToConstant(targetExpr(target), what: "assign to an element of", ctx: &ctx)
                checkIndexAssign(target: target, idx: idx, val: val, ctx: &ctx)

            case .returnStmt(let expr):
                if ctx.deferDepth > 0 {
                    checkReturnInDefer(expr, ctx: &ctx)
                } else {
                    checkReturnStmt(expr, ctx: &ctx)
                }
            case .throwStmt(let expr):
                if ctx.deferDepth > 0, ctx.catchDepth == 0 {
                    ctx.error("'throw' cannot exit a 'defer' block (handle errors inside 'do { ... } catch')")
                }
                checkThrowStmt(expr, ctx: &ctx)

            case .breakStmt, .continueStmt:
                if ctx.deferDepth > 0, ctx.loopDepthInDefer == 0 {
                    ctx.error("'break' / 'continue' cannot transfer control out of a 'defer' block")
                }
                checkLinearOnLoopExit(stmt == .breakStmt ? "break" : "continue", ctx: &ctx)

            case .forRange, .forIn, .forCond:
                checkForLoopInStmt(stmt, ctx: &ctx)

            case .deferStmt(_, let errorBinding, let body):
                checkDeferBody(body, errorBinding: errorBinding, ctx: &ctx)

            case .expr(let expr):
                checkExpressionStatement(expr, ctx: &ctx)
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

    private static func validateAsyncLetContext(ctx: inout FunctionContext) {
        let inDetachedAsync = ctx.detachedCode?.kind == .taskBody || ctx.detachedCode?.kind == .asyncLet
        if !ctx.isAsync, ctx.fnName != testFunctionName, !inDetachedAsync {
            ctx.error("'async let' can only be used inside an 'async' function")
        }
    }

    private static func checkBindingInit(
        val: Expr,
        declared: AlType?,
        isAsyncLet: Bool,
        ctx: inout FunctionContext
    ) -> AlType {
        if let decl = declared, case .fnType(let expParams, _) = decl.unwrappedSecret {
            if case .closure(let cParams, let cBody) = val {
                return checkClosureWithExpected(params: cParams, body: cBody, expectedParams: expParams, ctx: &ctx)
            }
            if case .block(let bBody) = val, expParams.isEmpty {
                return checkClosureWithExpected(params: [], body: bBody, expectedParams: [], ctx: &ctx)
            }
        }
        if isAsyncLet {
            // The initializer runs on another task, concurrently with the rest of this function.
            return checkDetached(.asyncLet, ctx: &ctx) { checkExpr(val, ctx: &$0) }
        }
        return checkExpr(val, ctx: &ctx)
    }

    private static func checkBinding(
        name: String,
        tyExpr: TypeExpr?,
        val: Expr,
        isAsyncLet: Bool,
        isMutable: Bool,
        ctx: inout FunctionContext
    ) {
        if isAsyncLet { validateAsyncLetContext(ctx: &ctx) }
        rejectHidingUnconsumedLinear(name, ctx: &ctx)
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
        let inferred = checkBindingInit(val: val, declared: declaredOpt, isAsyncLet: isAsyncLet, ctx: &ctx)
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
        if ctx.isLinear(declared), case .ident(let srcName) = val {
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
        if ctx.isLinear(declared) {
            if name == "_" {
                rejectDiscardedLinear(declared, of: val, ctx: &ctx)
            } else {
                beginLinearBinding(name, ctx: &ctx)
            }
        }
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
            case .contextualInit(let args):
                // Every resolvable `.(…)` was rewritten to a constructor call: this one matches nothing.
                let shown = args.map { "\($0.label ?? "_"):" }.joined()
                ctx.error("'.(\(shown))' matches no initializer of the type expected here")
                return .void
            case .contextualMember(let name, _):
                ctx.error(
                    "cannot resolve '.\(name)': no type is expected here, or the expected type has no such member"
                )
                return .void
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
                if ctx.deferDepth > 0, ctx.catchDepth == 0 {
                    ctx.error("'try' cannot propagate errors out of a 'defer' block (handle inside 'do { ... } catch')")
                }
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
                let res = checkClosureBody(body, ctx: &ctx)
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
        "Span", "StackBuf", "HeapBuf", "UnsafeRawBuffer", "ConstantTime", "Bits", "Math", "TaskGroup", "Simd", "Atomic",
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
        if let owner = ctx.enclosingType, let constSig = ctx.fnSigs["\(owner).__const_\(name)"] {
            return constSig.returnType
        }
        if let constSig = ctx.fnSigs["__const_\(name)"] {
            reportForeignPrivateConstant(constantPrefix + name, shown: name, ctx: &ctx)
            return constSig.returnType
        }
        if ctx.fnSigs[name] != nil {
            rejectIsolatedFunctionValue(name, ctx: &ctx)
            ctx.resolvedCallees.insert(name)
            if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(name) }
            return .i32
        }
        if let enc = ctx.enclosingType, ctx.fnSigs["\(enc).\(name)"] != nil {
            let qualified = "\(enc).\(name)"
            rejectIsolatedFunctionValue(qualified, ctx: &ctx)
            ctx.resolvedCallees.insert(qualified)
            if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(qualified) }
            return .i32
        }
        if ctx.structLayouts[name] != nil || ctx.enumLayouts[name] != nil
            || ctx.linearTypes.contains(name) || builtinNamespaces.contains(name)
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
        } else if ctx.isLinear(ty), case .member(let base, let field) = inner {
            consumeLinearField(of: base, field, ctx: &ctx)
        }
        return ty
    }

    static func consumeLinear(_ name: String, ctx: inout FunctionContext) {
        if ctx.borrowedLinearParams.contains(name) {
            ctx.error(
                "linear value '\(name)' is only borrowed here: its owner still holds it, so it cannot be consumed"
            )
        }
        if name == "self", ctx.ownsSelf {
            invalidateBorrows(of: name, ctx: &ctx)
            consumeWholeSelf(ctx: &ctx)
            return
        }
        if ctx.detachedCode?.outerLinear.contains(name) == true {
            ctx.error(
                "linear value '\(name)' cannot be consumed in a closure: the closure may run never or more than once"
            )
        }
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
        // A local or parameter hides a type of the same name: `Color.red` is then a field of the value.
        if case .ident(let enumName) = base, ctx.env[enumName] == nil, ctx.enumLayouts[enumName]?.case(name) != nil {
            return .enumType(enumName)
        }
        if case .ident(let owner) = base, ctx.env[owner] == nil,
            let constSig = ctx.fnSigs["\(owner).__const_\(name)"]
        {
            reportForeignPrivateConstant("\(owner).\(constantPrefix)\(name)", shown: "\(owner).\(name)", ctx: &ctx)
            return constSig.returnType
        }
        if case .ident(let owner) = base, ctx.env[owner] == nil, ctx.fnSigs["\(owner).\(name)"] != nil {
            let qualified = "\(owner).\(name)"
            ctx.resolvedCallees.insert(qualified)
            if !ctx.inUnsafeBlock { ctx.resolvedUnguardedCallees.insert(qualified) }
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
            checkFieldAccessible(typeName: typeName, field: name, access: "read", ctx: &ctx)
            if ctx.structLayouts[typeName]?.field(name) != nil {
                rejectUnownedLinear(baseTy, base, use: "reading '.\(name)' of", ctx: &ctx)
            }
            return checkStructMemberAccess(typeName: typeName, name: name, onSelf: base == .ident("self"), ctx: &ctx)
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
