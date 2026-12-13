internal import AlParse

extension Checker {
    static func checkBlock(_ block: BlockExpr, ctx: inout FunctionContext) -> AlType {
        let savedDeferCount = ctx.activeDeferBlocks.count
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

    private static func checkLoopBodyLinearSafety(_ body: BlockExpr, ctx: inout FunctionContext) {
        let outerLinearBefore = ctx.unconsumedLinear
        _ = checkBlock(body, ctx: &ctx)
        for consumedOuter in outerLinearBefore.subtracting(ctx.unconsumedLinear).sorted() {
            ctx.error(
                "outer linear value '\(consumedOuter)' cannot be consumed inside a loop (may execute 0 or multiple times)"
            )
        }
        for leakedLocal in ctx.unconsumedLinear.subtracting(outerLinearBefore).sorted() {
            ctx.error("linear value '\(leakedLocal)' created inside a loop must be consumed before the iteration ends")
        }
    }

    private static func verifyLinearExitSafety(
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

            case .assign(let target, _, let val):
                let rhsTy = checkExpr(val, ctx: &ctx)
                if let lhsTy = ctx.env[target] {
                    if rhsTy.isSecret && !lhsTy.isSecret {
                        ctx.error("cannot assign 'secret' value to public variable '\(target)'")
                    }
                    if rhsTy.isUntrusted && !lhsTy.isUntrusted {
                        ctx.error(
                            "cannot assign 'untrusted' value to trusted variable '\(target)' without 'reflect.endorse(...)'"
                        )
                    }
                }

            case .memberAssign(let target, let field, _, let val):
                checkMemberAssign(target: target, field: field, val: val, ctx: &ctx)

            case .indexAssign(_, let idx, let val):
                if checkExpr(idx, ctx: &ctx).isSecret {
                    ctx.error("secret value cannot be used as an array/span index (cache timing side-channel)")
                }
                _ = checkExpr(val, ctx: &ctx)

            case .returnStmt(let expr):
                var returnedName: String?
                if let expr {
                    let retValTy = checkExpr(expr, ctx: &ctx)
                    if let expectedRet = ctx.fnSigs[ctx.fnName]?.returnType,
                        retValTy.isUntrusted && !expectedRet.isUntrusted
                    {
                        ctx.error(
                            "cannot return 'untrusted' value from trusted function '\(ctx.fnName)' without 'reflect.endorse(...)'"
                        )
                    }
                    if case .ident(let name) = expr, ctx.unconsumedLinear.contains(name) {
                        returnedName = name
                        consumeLinear(name, ctx: &ctx)
                    }
                }
                verifyLinearExitSafety(isErrorExit: false, returningName: returnedName, ctx: &ctx)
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
                checkLoopBodyLinearSafety(loop.body, ctx: &ctx)

            case .deferStmt(_, let body):
                _ = checkBlock(body, ctx: &ctx)

            case .expr(let expr):
                _ = checkExpr(expr, ctx: &ctx)
        }
    }

    private static func checkMemberAssign(
        target: String,
        field: String,
        val: Expr,
        ctx: inout FunctionContext
    ) {
        let rhsTy = checkExpr(val, ctx: &ctx)
        guard let baseTy = ctx.env[target], let typeName = structTypeName(baseTy) else { return }
        if let layout = ctx.structLayouts[typeName], let fInfo = layout.field(field) {
            if !fInfo.isMutable {
                ctx.error("cannot mutate immutable 'let' field '\(field)' on '\(typeName)'")
            }
            if rhsTy.isSecret && !fInfo.type.isSecret {
                ctx.error("cannot assign 'secret' value to public field '\(typeName).\(field)'")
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
        if isAsyncLet { ctx.inAwait = true }
        let inferred = checkExpr(val, ctx: &ctx)
        if isAsyncLet { ctx.inAwait = prev }
        let enumNames = Set(ctx.enumLayouts.keys)
        let declared =
            tyExpr.map {
                resolveType(
                    $0,
                    linearTypes: ctx.linearTypes,
                    enumNames: enumNames,
                    fn: ctx.fnName,
                    into: &ctx.diagnostics
                )
            } ?? inferred
        if inferred.isUntrusted && !declared.isUntrusted {
            ctx.error(
                "cannot bind 'untrusted' value to trusted '\(name)' without explicit 'reflect.endorse(...)'"
            )
        }
        ctx.env[name] = declared
        if !isMutable {
            ctx.immutableBindings.insert(name)
        } else {
            ctx.immutableBindings.remove(name)
        }
        if let constLen = evalConstSpanLen(val, ctx: ctx) {
            ctx.constSpanLengths[name] = constLen
        }
        if declared.isLinear { ctx.unconsumedLinear.insert(name) }
    }

    static func checkExpr(_ expr: Expr, ctx: inout FunctionContext) -> AlType {
        switch expr {
            case .intLit: return .i32
            case .floatLit: return .f64
            case .boolLit: return .bool
            case .charLit: return .u8
            case .stringLit: return .structType("Str")
            case .arrayLit, .dictLit, .range:
                return checkCollectionOrRangeExpr(expr, ctx: &ctx)
            case .keyPath: return .structType("KeyPath")
            case .contextualInit, .contextualMember: return .void
            case .ident(let name): return checkIdent(name, ctx: &ctx)
            case .moveExpr(let inner): return checkMove(inner, ctx: &ctx)
            case .mutExpr(let inner), .unary(_, let inner):
                return checkExpr(inner, ctx: &ctx)
            case .tryPropagate(let inner):
                let innerTy = checkExpr(inner, ctx: &ctx)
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
                return res
            case .doCatch(let body, let errorBinding, let catchBody):
                let prevCaught = ctx.caughtErrorType
                ctx.catchDepth += 1
                ctx.caughtErrorType = nil
                let bodyTy = checkBlock(body, ctx: &ctx)
                let inferredErr = ctx.caughtErrorType ?? .i32
                ctx.catchDepth -= 1
                ctx.caughtErrorType = prevCaught
                let savedEnv = ctx.env
                if let errorBinding {
                    ctx.env[errorBinding] = inferredErr
                }
                let catchTy = checkBlock(catchBody, ctx: &ctx)
                ctx.env = savedEnv
                return bodyTy == .void ? catchTy : bodyTy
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
                return res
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

    private static func checkIdent(_ name: String, ctx: inout FunctionContext) -> AlType {
        if !ctx.inGhostContext, ctx.ghostBindings.contains(name) {
            ctx.error(
                "0-graded ghost binding '\(name)' cannot flow into runtime code (only allowed in 'ghost' bindings and 'spec'/'invariant' clauses)"
            )
        }
        if ctx.consumedLinear.contains(name) {
            ctx.error("use of already-moved linear value '\(name)'")
        }
        return ctx.env[name] ?? .i32
    }

    private static func checkMove(_ inner: Expr, ctx: inout FunctionContext) -> AlType {
        let ty = checkExpr(inner, ctx: &ctx)
        if case .ident(let name) = inner {
            consumeLinear(name, ctx: &ctx)
        }
        return ty
    }

    static func consumeLinear(_ name: String, ctx: inout FunctionContext) {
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
        if case .ident("reflect") = base, name == "declassify" {
            ctx.error("'reflect.declassify' is only allowed inside 'spec' or 'proof' blocks, never in runtime code")
        }
        if case .ident(let enumName) = base, ctx.enumLayouts[enumName]?.case(name) != nil {
            return .enumType(enumName)
        }
        let baseTy = checkExpr(base, ctx: &ctx)
        if name == "len", case .span = baseTy { return .usize }
        if let typeName = structTypeName(baseTy) {
            if let field = ctx.structLayouts[typeName]?.field(name) {
                return field.type
            }
            if let getterSig = ctx.fnSigs["\(typeName).__get_\(name)"] {
                return getterSig.returnType
            }
        }
        return .i32
    }

    private static func checkThrowStmt(_ expr: Expr, ctx: inout FunctionContext) {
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
        verifyLinearExitSafety(isErrorExit: true, returningName: nil, ctx: &ctx)
    }

    private static func checkForInStmt(_ loop: ForInStmt, ctx: inout FunctionContext) {
        let collTy = checkExpr(loop.collection, ctx: &ctx)
        if case .span(let elem) = collTy.unwrappedSecret {
            ctx.env[loop.binding] = elem
        } else {
            ctx.env[loop.binding] = .u64
        }
        checkLoopBodyLinearSafety(loop.body, ctx: &ctx)
    }

    private static func checkCollectionOrRangeExpr(_ expr: Expr, ctx: inout FunctionContext) -> AlType {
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
            default:
                return .void
        }
    }

    private static func evalConstInt(_ expr: Expr) -> Int64? {
        switch expr {
            case .intLit(let v):
                return v
            case .unary(.neg, let inner):
                return evalConstInt(inner).map { -$0 }
            case .binary(let op, let lhs, let rhs):
                guard let a = evalConstInt(lhs), let b = evalConstInt(rhs) else { return nil }
                switch op {
                    case .add, .addWrap: return a &+ b
                    case .sub, .subWrap: return a &- b
                    case .mul, .mulWrap: return a &* b
                    case .div where b != 0: return a / b
                    default: return nil
                }
            default:
                return nil
        }
    }

    private static func evalConstSpanLen(_ expr: Expr, ctx: FunctionContext) -> Int64? {
        switch expr {
            case .ident(let n):
                return ctx.constSpanLengths[n]
            case .arrayLit(let elems):
                return Int64(elems.count)
            case .call(.member(.ident("StackBuf"), _), _, let args):
                return args.first.flatMap { evalConstInt($0.value) }
            case .slice(let base, let start, let end, let inc):
                let baseLen = evalConstSpanLen(base, ctx: ctx)
                let lo = start.flatMap(evalConstInt) ?? (start == nil ? 0 : nil)
                let rawHi = end.flatMap(evalConstInt) ?? (end == nil ? baseLen : nil)
                guard let lo, let rawHi else { return nil }
                let effHi = inc ? (rawHi &+ 1) : rawHi
                return effHi >= lo ? (effHi - lo) : nil
            default:
                return nil
        }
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
        return .u8
    }

    private static func checkSlice(
        base: Expr,
        start: Expr?,
        end: Expr?,
        inclusive: Bool,
        ctx: inout FunctionContext
    ) -> AlType {
        let baseTy = checkExpr(base, ctx: &ctx)
        if let start, checkExpr(start, ctx: &ctx).isSecret {
            ctx.error("secret value cannot be used as a slice start bound (cache timing side-channel)")
        }
        if let end, checkExpr(end, ctx: &ctx).isSecret {
            ctx.error("secret value cannot be used as a slice end bound (cache timing side-channel)")
        }
        let baseLen = evalConstSpanLen(base, ctx: ctx)
        let loOpt: Int64? = start == nil ? 0 : start.flatMap(evalConstInt)
        let rawHiOpt: Int64? = end == nil ? baseLen : end.flatMap(evalConstInt)
        if let lo = loOpt, lo < 0 { ctx.error("compile-time slice invariant violated: negative start bound \(lo)") }
        if let rawHi = rawHiOpt, rawHi < 0 {
            ctx.error("compile-time slice invariant violated: negative end bound \(rawHi)")
        }
        if let lo = loOpt, let rawHi = rawHiOpt, lo > rawHi {
            ctx.error("compile-time slice invariant violated: start (\(lo)) > end (\(rawHi))")
        }
        if let baseLen, let rawHi = rawHiOpt, inclusive ? (rawHi >= baseLen) : (rawHi > baseLen) {
            ctx.error(
                "compile-time slice out of bounds: \(inclusive ? "inclusive " : "")end (\(rawHi)) exceeds span length (\(baseLen))"
            )
        }
        if case .span(let elem) = baseTy.unwrappedSecret { return .span(elem) }
        return baseTy
    }

    private static func checkAwait(_ inner: Expr, ctx: inout FunctionContext) -> AlType {
        if !ctx.isAsync {
            ctx.error("'await' can only be used inside an 'async' function")
        }
        for held in ctx.unconsumedLinear.sorted() {
            if let ty = ctx.env[held], case .linear(let name) = ty,
                name == "Lock" || name == "ReadLock" || name == "WriteLock" || name == "Permit"
            {
                ctx.error("cannot hold linear synchronization handle '\(held)' (\(name)) across an 'await' suspension")
            }
        }
        let prev = ctx.inAwait
        ctx.inAwait = true
        let ty = checkExpr(inner, ctx: &ctx)
        ctx.inAwait = prev
        return ty
    }
}
