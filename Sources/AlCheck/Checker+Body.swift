internal import AlParse

extension Checker {
    static func checkBlock(_ block: BlockExpr, ctx: inout FunctionContext) -> AlType {
        for stmt in block.statements {
            checkStmt(stmt, ctx: &ctx)
        }
        if let trailing = block.trailingExpr {
            return checkExpr(trailing, ctx: &ctx)
        }
        return .void
    }

    private static func checkStmt(_ stmt: Stmt, ctx: inout FunctionContext) {
        switch stmt {
            case .letBind(let name, let tyExpr, let val), .varBind(let name, let tyExpr, let val):
                checkBinding(name: name, tyExpr: tyExpr, val: val, isAsyncLet: false, ctx: &ctx)

            case .asyncLetBind(let name, let tyExpr, let val):
                checkBinding(name: name, tyExpr: tyExpr, val: val, isAsyncLet: true, ctx: &ctx)

            case .assign(let target, _, let val):
                let rhsTy = checkExpr(val, ctx: &ctx)
                if let lhsTy = ctx.env[target], rhsTy.isSecret && !lhsTy.isSecret {
                    ctx.error("cannot assign 'secret' value to public variable '\(target)'")
                }

            case .memberAssign(let target, let field, _, let val):
                let rhsTy = checkExpr(val, ctx: &ctx)
                if let baseTy = ctx.env[target], let typeName = structTypeName(baseTy),
                    let layout = ctx.structLayouts[typeName], let fInfo = layout.field(field)
                {
                    if !fInfo.isMutable {
                        ctx.error("cannot mutate immutable 'let' field '\(field)' on '\(typeName)'")
                    }
                    if rhsTy.isSecret && !fInfo.type.isSecret {
                        ctx.error("cannot assign 'secret' value to public field '\(typeName).\(field)'")
                    }
                }

            case .indexAssign(_, let idx, let val):
                if checkExpr(idx, ctx: &ctx).isSecret {
                    ctx.error("secret value cannot be used as an array/span index (cache timing side-channel)")
                }
                _ = checkExpr(val, ctx: &ctx)

            case .returnStmt(let expr):
                if let expr { _ = checkExpr(expr, ctx: &ctx) }

            case .breakStmt, .continueStmt:
                break

            case .forRange(let loop):
                _ = checkExpr(loop.start, ctx: &ctx)
                if checkExpr(loop.end, ctx: &ctx).isSecret {
                    ctx.error("secret value cannot control loop bound (timing side-channel)")
                }
                ctx.env[loop.binding] = .usize
                _ = checkBlock(loop.body, ctx: &ctx)

            case .forCond(let loop):
                if ctx.policy >= .safe, !ctx.allowsDiv, loop.limit == nil {
                    ctx.error("conditional 'for' loop requires a 'limit <expr>' termination bound (or 'effects div')")
                }
                if checkExpr(loop.cond, ctx: &ctx).isSecret {
                    ctx.error("secret value cannot control conditional loop (timing side-channel)")
                }
                _ = checkBlock(loop.body, ctx: &ctx)

            case .deferStmt(_, let body):
                _ = checkBlock(body, ctx: &ctx)

            case .expr(let expr):
                _ = checkExpr(expr, ctx: &ctx)
        }
    }

    private static func checkBinding(
        name: String,
        tyExpr: TypeExpr?,
        val: Expr,
        isAsyncLet: Bool,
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
        ctx.env[name] = declared
        if declared.isLinear { ctx.unconsumedLinear.insert(name) }
    }

    private static func checkExpr(_ expr: Expr, ctx: inout FunctionContext) -> AlType {
        switch expr {
            case .intLit: return .i32
            case .boolLit: return .bool
            case .charLit: return .u8
            case .stringLit: return .structType("Str")
            case .keyPath: return .structType("KeyPath")
            case .contextualInit, .contextualMember: return .void
            case .ident(let name): return checkIdent(name, ctx: &ctx)
            case .moveExpr(let inner): return checkMove(inner, ctx: &ctx)
            case .mutExpr(let inner), .unary(_, let inner), .tryPropagate(let inner):
                return checkExpr(inner, ctx: &ctx)
            case .awaitExpr(let inner):
                return checkAwait(inner, ctx: &ctx)
            case .member(let base, let name): return checkMember(base: base, name: name, ctx: &ctx)
            case .index(let base, let idx): return checkIndex(base: base, idx: idx, ctx: &ctx)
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

    private static func consumeLinear(_ name: String, ctx: inout FunctionContext) {
        if ctx.consumedLinear.contains(name) {
            ctx.error("linear value '\(name)' cannot be moved more than once")
        } else if ctx.unconsumedLinear.remove(name) != nil {
            ctx.consumedLinear.insert(name)
        }
    }

    private static func structTypeName(_ ty: AlType) -> String? {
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
        if let typeName = structTypeName(baseTy), let field = ctx.structLayouts[typeName]?.field(name) {
            return field.type
        }
        return .i32
    }

    private static func checkIndex(base: Expr, idx: Expr, ctx: inout FunctionContext) -> AlType {
        let baseTy = checkExpr(base, ctx: &ctx)
        if checkExpr(idx, ctx: &ctx).isSecret {
            ctx.error("secret value cannot be used as an array/span index (cache timing side-channel)")
        }
        if case .span(let elem) = baseTy { return elem }
        return .u8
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

    private static func checkSimdStaticType(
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

    private static func checkSimdInstanceType(lanes: Int, elem: AlType, method: String) -> AlType {
        switch method {
            case "store": return .void
            case "lane", "reduce_add", "reduce_or", "reduce_xor": return elem
            case "any_nonzero", "all_zero": return .bool
            default: return .simd(lanes: lanes, elem: elem)
        }
    }

    private static func checkConstantTimeIntrinsic(
        method: String,
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> AlType? {
        switch method {
            case "begin_timing_safe": return .u64
            case "is_dit_enabled": return .bool
            case "wipe", "end_timing_safe": return .void
            case "barrier":
                if let first = args.first?.value { return checkExpr(first, ctx: &ctx) }
                return .u64
            default: return nil
        }
    }

    private static func resolveCalleeName(
        _ callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> (directType: AlType?, name: String?) {
        switch callee {
            case .ident(let name):
                if let spec = specializedStructName(name, args: genericArgs), ctx.structLayouts[spec] != nil {
                    return (ctx.linearTypes.contains(name) ? .linear(spec) : .structType(spec), nil)
                }
                if ctx.structLayouts[name] != nil {
                    return (ctx.linearTypes.contains(name) ? .linear(name) : .structType(name), nil)
                }
                if let enc = ctx.enclosingType, ctx.fnSigs["\(enc).\(name)"] != nil {
                    return (nil, "\(enc).\(name)")
                }
                return (nil, name)
            case .member(.genericType(let baseName, let gArgs), let methodName):
                if let simdTy = checkSimdStaticType(
                    baseName: baseName,
                    genericArgs: gArgs,
                    method: methodName,
                    ctx: &ctx
                ) {
                    return (simdTy, nil)
                }
                if let spec = specializedStructName(baseName, args: gArgs), ctx.fnSigs["\(spec).\(methodName)"] != nil {
                    return (nil, "\(spec).\(methodName)")
                }
                return (nil, "\(baseName).\(methodName)")
            case .member(.ident(let baseName), let methodName):
                if baseName == "ConstantTime",
                    let ctType = checkConstantTimeIntrinsic(method: methodName, args: args, ctx: &ctx)
                {
                    return (ctType, nil)
                }
                if baseName == "ObjC" {
                    let ty: AlType =
                        switch methodName {
                            case "load_u32": .u32
                            case "void0", "void1", "void3", "set_bytes_u32", "dispatch_1d", "dispatch_2d", "store_u32":
                                .void
                            default: .u64
                        }
                    return (ty, nil)
                }
                if let localTy = ctx.env[baseName], case .simd(let lanes, let elem) = localTy.unwrappedSecret {
                    return (checkSimdInstanceType(lanes: lanes, elem: elem, method: methodName), nil)
                }
                if ctx.enumLayouts[baseName]?.case(methodName) != nil {
                    return (.enumType(baseName), nil)
                }
                if let localTy = ctx.env[baseName], let ownerType = structTypeName(localTy),
                    ctx.fnSigs["\(ownerType).\(methodName)"] != nil
                {
                    return (nil, "\(ownerType).\(methodName)")
                }
                return (nil, "\(baseName).\(methodName)")
            case .member(let baseExpr, let methodName):
                let bTy = checkExpr(baseExpr, ctx: &ctx)
                if case .simd(let lanes, let elem) = bTy.unwrappedSecret {
                    return (checkSimdInstanceType(lanes: lanes, elem: elem, method: methodName), nil)
                }
                return (nil, nil)
            default:
                return (nil, nil)
        }
    }

    private static func checkCall(
        callee: Expr,
        genericArgs: [TypeExpr],
        args: [CallArg],
        ctx: inout FunctionContext
    ) -> AlType {
        _ = checkExpr(callee, ctx: &ctx)
        for arg in args {
            if arg.mode == .move, case .ident(let name) = arg.value {
                consumeLinear(name, ctx: &ctx)
            } else {
                _ = checkExpr(arg.value, ctx: &ctx)
            }
        }
        let resolved = resolveCalleeName(callee, genericArgs: genericArgs, args: args, ctx: &ctx)
        if let direct = resolved.directType { return direct }
        guard let name = resolved.name else { return .void }
        if let targetIso = ctx.fnIsolation[name], case .actor(let targetActor) = targetIso,
            !ctx.isolation.matchesDomain(targetIso), !ctx.inAwait
        {
            ctx.error(
                "calling '\(name)' isolated to 'isolated(\(targetActor))' from a different isolation domain requires 'await'"
            )
        }
        return ctx.fnSigs[name]?.returnType ?? .void
    }

    private static func checkBinary(op: BinaryOp, lhs: Expr, rhs: Expr, ctx: inout FunctionContext) -> AlType {
        let lt = checkExpr(lhs, ctx: &ctx)
        let rt = checkExpr(rhs, ctx: &ctx)
        let anySecret = lt.isSecret || rt.isSecret
        if anySecret && (op == .div || op == .mod) {
            ctx.error("variable-time division/modulo on 'secret' values is forbidden")
        }
        switch op {
            case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv:
                return anySecret ? .secret(.bool) : .bool
            default:
                return anySecret ? .secret(lt.unwrappedSecret) : lt
        }
    }

    private static func checkCast(inner: Expr, targetTy: TypeExpr, ctx: inout FunctionContext) -> AlType {
        let src = checkExpr(inner, ctx: &ctx)
        let dst = resolveType(targetTy, linearTypes: ctx.linearTypes, fn: ctx.fnName, into: &ctx.diagnostics)
        if src.isSecret && !dst.isSecret {
            ctx.error("cannot cast 'secret' value to public type '\(dst)'")
        }
        return dst
    }

    private static func checkIf(cond: Expr, thenB: BlockExpr, elseB: BlockExpr?, ctx: inout FunctionContext) -> AlType {
        if checkExpr(cond, ctx: &ctx).isSecret {
            ctx.error("branching on a 'secret' condition is forbidden (timing side-channel)")
        }
        let savedUnconsumed = ctx.unconsumedLinear
        let savedConsumed = ctx.consumedLinear
        let tTy = checkBlock(thenB, ctx: &ctx)
        if let elseB {
            let thenUnconsumed = ctx.unconsumedLinear
            let thenConsumed = ctx.consumedLinear
            ctx.unconsumedLinear = savedUnconsumed
            ctx.consumedLinear = savedConsumed
            _ = checkBlock(elseB, ctx: &ctx)
            if thenUnconsumed != ctx.unconsumedLinear {
                ctx.error("inconsistent linear value consumption between 'if' and 'else' branches")
            }
            ctx.unconsumedLinear = thenUnconsumed
            ctx.consumedLinear = thenConsumed
        }
        return tTy
    }

    private static func checkSwitch(subject: Expr, arms: [SwitchArm], ctx: inout FunctionContext) -> AlType {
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

        for arm in arms {
            if arm.isDefault { hasCatchAll = true }
            let savedEnv = ctx.env
            for pat in arm.patterns {
                switch pat {
                    case .wildcard:
                        hasCatchAll = true
                    case .enumCase(let caseName, let bindings):
                        coveredCases.insert(caseName)
                        if let layout = enumLayout, let cLayout = layout.case(caseName) {
                            if let firstBinding = bindings.first, let payloadTy = cLayout.payloadType {
                                ctx.env[firstBinding] = payloadTy
                            }
                        }
                    case .intLit, .charLit:
                        break
                }
            }
            outTy = checkBlock(arm.body, ctx: &ctx)
            ctx.env = savedEnv
        }

        if let layout = enumLayout, !hasCatchAll {
            let missing = layout.cases.map(\.name).filter { !coveredCases.contains($0) }
            if !missing.isEmpty {
                ctx.error(
                    "non-exhaustive switch on enum '\(layout.name)': missing case(s): \(missing.joined(separator: ", "))"
                )
            }
        }
        return outTy
    }
}
