internal import AlCheck
internal import AlParse

extension Verifier {
    /// Computes the exact number of `Span` elements touched by a SIMD vector load/store
    /// (`ceil(vecBytes / spanElemBytes)`), never hardcoding 16 bytes (handles `Simd4<u64>` = 32B, etc.).
    private static func simdNeededSpanElems(vecBytes: Int, spanElemBytes: Int) -> Int {
        max((vecBytes + spanElemBytes - 1) / max(spanElemBytes, 1), 1)
    }

    /// Resolves `(lenSMT, spanElemType)` for any `Span` expression passed to `Simd*.load`/`store`:
    /// supports `.ident`, `.mutExpr`/`.moveExpr`, `.slice` (`hi - lo`), and `.member` (`h.buf` / `s.utf8`).
    private static func resolveSimdSpanLengthSMT(
        _ expr: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> (lenSMT: String, elemTy: AlType)? {
        switch expr {
            case .ident(let n):
                guard let len = ctx.spanLengths[n] else { return nil }
                return (len, ctx.spanElemTypes[n] ?? .u8)
            case .mutExpr(let inner), .moveExpr(let inner):
                return resolveSimdSpanLengthSMT(inner, env: env, ctx: &ctx)
            case .slice(let base, let startExpr, let endExpr, let inclusive):
                guard let parent = resolveSimdSpanLengthSMT(base, env: env, ctx: &ctx) else { return nil }
                let loSMT = startExpr.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? "(_ bv0 64)"
                let rawHiSMT = endExpr.map { lowerExpr($0, env: env, ctx: &ctx, hint: .usize) } ?? parent.lenSMT
                if inclusive {
                    ctx.addSafety(
                        name: "simd_slice_inclusive_no_overflow",
                        condition: "(bvult \(rawHiSMT) (_ bv18446744073709551615 64))"
                    )
                }
                let effHiSMT = inclusive ? "(bvadd \(rawHiSMT) (_ bv1 64))" : rawHiSMT
                ctx.addSafety(name: "simd_slice_range_valid", condition: "(bvule \(loSMT) \(effHiSMT))")
                ctx.addSafety(name: "simd_slice_in_bounds", condition: "(bvule \(effHiSMT) \(parent.lenSMT))")
                return ("(bvsub \(effHiSMT) \(loSMT))", parent.elemTy)
            case .member(.ident(let base), let field):
                if let len = ctx.spanLengths["\(base).\(field)"] {
                    return (len, ctx.spanElemTypes["\(base).\(field)"] ?? .u8)
                }
                return nil
            default:
                return nil
        }
    }

    /// Verifies that a SIMD vector load/store (`vecBytes` wide) at element offset `idx` on `spanArg`
    /// stays strictly within `span.count` without wrapping (`neededElems <= len && idx <= len - neededElems`).
    /// Fails closed (`condition: "false"`) if the span length cannot be determined statically!
    static func lowerSimdBuiltinCall(
        callee: Expr,
        args: [CallArg],
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String? {
        if case .member(.genericType(let simdBase, let simdGArgs), "load") = callee,
            simdBase == "Simd2" || simdBase == "Simd4" || simdBase == "Simd16",
            args.count >= 2
        {
            let vecBytes = simdVectorBytes(baseName: simdBase, genericArgs: simdGArgs)
            emitSimdSpanBoundsCheck(
                spanArg: args[0].value,
                idxArg: args[1].value,
                vecBytes: vecBytes,
                name: "simd_load_in_bounds",
                env: env,
                ctx: &ctx
            )
            return ctx.havoc(hint, prefix: "simd_ld")
        }
        if case .member(let recv, "store") = callee, args.count >= 2 {
            // Never hijack non-SIMD static/instance `.store` methods (e.g., `UnsafeRawBuffer.store`, `KvStore.store`, `Atomic.store`).
            if case .ident("UnsafeRawBuffer") = recv { return nil }
            if case .ident(let n) = recv {
                if ctx.functions["\(n).store"] != nil || ctx.structLayouts[n] != nil || ctx.enumLayouts[n] != nil {
                    return nil
                }
                if let ty = env[n]?.type.unwrappedSecret {
                    guard case .simd = ty else { return nil }
                }
            }
            if let vecBytes = inferSimdVectorBytes(of: recv, env: env, ctx: ctx) {
                _ = lowerExpr(recv, env: env, ctx: &ctx, hint: .u64)
                emitSimdSpanBoundsCheck(
                    spanArg: args[0].value,
                    idxArg: args[1].value,
                    vecBytes: vecBytes,
                    name: "simd_store_in_bounds",
                    env: env,
                    ctx: &ctx
                )
                if case .ident(let spanName) = args[0].value, let elem = ctx.spanElemTypes[spanName] {
                    ctx.havocSpanContents(spanName, elemType: elem)
                } else if case .mutExpr(.ident(let spanName)) = args[0].value, let elem = ctx.spanElemTypes[spanName] {
                    ctx.havocSpanContents(spanName, elemType: elem)
                }
                return "(_ bv0 \(usizeBitWidth))"
            }
            // Fail closed if receiver is NOT a known struct method but targets a mutable Span!
            if isLikelySpanArg(args[0].value, ctx: ctx), !isKnownNonSimdReceiver(recv, env: env, ctx: ctx) {
                _ = lowerExpr(recv, env: env, ctx: &ctx, hint: .u64)
                ctx.addSafety(name: "simd_store_in_bounds", condition: "false")
                return "(_ bv0 \(usizeBitWidth))"
            }
            return nil
        }
        return nil
    }

    private static func isLikelySpanArg(_ expr: Expr, ctx: SMTContext) -> Bool {
        switch expr {
            case .ident(let n): return ctx.spanLengths[n] != nil
            case .mutExpr(let inner), .moveExpr(let inner): return isLikelySpanArg(inner, ctx: ctx)
            case .slice: return true
            default: return false
        }
    }

    private static func isKnownNonSimdReceiver(_ recv: Expr, env: [String: SMTBinding], ctx: SMTContext) -> Bool {
        switch recv {
            case .ident(let n):
                if ctx.functions["\(n).store"] != nil || ctx.structLayouts[n] != nil || ctx.enumLayouts[n] != nil {
                    return true
                }
                if let ty = env[n]?.type.unwrappedSecret {
                    if case .simd = ty { return false }
                    return true
                }
                return false
            default:
                return false
        }
    }

    static func emitSimdSpanBoundsCheck(
        spanArg: Expr,
        idxArg: Expr,
        vecBytes: Int,
        name: String,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard let (lenSym, spanElem) = resolveSimdSpanLengthSMT(spanArg, env: env, ctx: &ctx) else {
            ctx.addSafety(name: name, condition: "false")
            return
        }
        let elemBytes = max((spanElem.portableBitWidth ?? 8) / 8, 1)
        let neededElems = simdNeededSpanElems(vecBytes: vecBytes, spanElemBytes: elemBytes)
        let idxSMT = lowerExpr(idxArg, env: env, ctx: &ctx, hint: .usize)
        let cond =
            "(and (bvule (_ bv\(neededElems) 64) \(lenSym)) (bvule \(idxSMT) (bvsub \(lenSym) (_ bv\(neededElems) 64))))"
        ctx.addSafety(name: name, condition: cond)
    }

    static func inferSimdVectorBytes(of expr: Expr, env: [String: SMTBinding], ctx: SMTContext) -> Int? {
        switch expr {
            case .ident(let name):
                if let ty = env[name]?.type.unwrappedSecret, case .simd(let lanes, let elem) = ty {
                    return lanes * max((elem.portableBitWidth ?? 8) / 8, 1)
                }
                return nil
            case .call(.member(.genericType(let base, let gArgs), _), _, _):
                guard base == "Simd2" || base == "Simd4" || base == "Simd16" else { return nil }
                return simdVectorBytes(baseName: base, genericArgs: gArgs)
            case .call(.member(let innerRecv, let method), _, _):
                if case .ident(let owner) = innerRecv, let fn = ctx.functions["\(owner).\(method)"],
                    case .simd(let lanes, let elem) = fn.sig.returnType.unwrappedSecret
                {
                    return lanes * max((elem.portableBitWidth ?? 8) / 8, 1)
                }
                let scalarMethods: Set<String> = [
                    "lane", "store", "reduce_add", "reduce_or", "reduce_xor", "movemask", "any_nonzero", "all_zero"
                ]
                guard !scalarMethods.contains(method) else { return nil }
                return inferSimdVectorBytes(of: innerRecv, env: env, ctx: ctx)
            case .call(.ident(let fnName), _, _):
                let fn = ctx.enclosingType.flatMap { ctx.functions["\($0).\(fnName)"] } ?? ctx.functions[fnName]
                if let ret = fn?.sig.returnType.unwrappedSecret, case .simd(let lanes, let elem) = ret {
                    return lanes * max((elem.portableBitWidth ?? 8) / 8, 1)
                }
                return nil
            case .ifExpr(_, let thenB, let elseB):
                guard let tExpr = thenB.trailingExpr,
                    let tBytes = inferSimdVectorBytes(of: tExpr, env: env, ctx: ctx)
                else { return nil }
                if let eExpr = elseB?.trailingExpr {
                    guard let eBytes = inferSimdVectorBytes(of: eExpr, env: env, ctx: ctx) else { return nil }
                    return max(tBytes, eBytes)
                }
                return tBytes
            case .block(let b):
                guard b.statements.isEmpty, let tail = b.trailingExpr else { return nil }
                return inferSimdVectorBytes(of: tail, env: env, ctx: ctx)
            case .switchExpr(_, let arms):
                var maxBytes: Int?
                for arm in arms {
                    guard let tail = arm.body.trailingExpr,
                        let b = inferSimdVectorBytes(of: tail, env: env, ctx: ctx)
                    else { return nil }
                    maxBytes = max(maxBytes ?? b, b)
                }
                return maxBytes
            case .member(.ident(let base), let field):
                if let ty = env[base]?.type.unwrappedSecret, case .structType(let sName) = ty,
                    let fTy = ctx.structLayouts[sName]?.fields.first(where: { $0.name == field })?.type.unwrappedSecret,
                    case .simd(let lanes, let elem) = fTy
                {
                    return lanes * max((elem.portableBitWidth ?? 8) / 8, 1)
                }
                return nil
            default:
                return nil
        }
    }

    static func simdVectorBytes(baseName: String, genericArgs: [TypeExpr]) -> Int {
        let lanes: Int
        let defaultBytes: Int
        switch baseName {
            case "Simd2": (lanes, defaultBytes) = (2, 8)
            case "Simd4": (lanes, defaultBytes) = (4, 4)
            case "Simd16": (lanes, defaultBytes) = (16, 1)
            default: (lanes, defaultBytes) = (4, 4)
        }
        let elemBytes: Int =
            if let first = genericArgs.first, let w = resolveScalarType(first).portableBitWidth {
                max(w / 8, 1)
            } else {
                defaultBytes
            }
        return lanes * elemBytes
    }

    private static func inferCallExprType(
        callee: Expr,
        genericArgs: [TypeExpr],
        env: [String: SMTBinding],
        hint: AlType,
        functions: [String: (decl: FunctionDecl, sig: FunctionSignature)]
    ) -> AlType {
        switch callee {
            case .member(.genericType(let simdBase, let simdGArgs), _)
            where simdBase == "Simd2" || simdBase == "Simd4" || simdBase == "Simd16":
                let lanes = simdBase == "Simd2" ? 2 : (simdBase == "Simd4" ? 4 : 16)
                let defElem: AlType = simdBase == "Simd2" ? .u64 : (simdBase == "Simd4" ? .u32 : .u8)
                return .simd(lanes: lanes, elem: simdGArgs.first.map(resolveScalarType) ?? defElem)
            case .member(.ident("UnsafeRawBuffer"), let m):
                if m == "load", let first = genericArgs.first { return resolveScalarType(first) }
                return m == "load_u8" || m == "str_byte" ? .u8 : .u64
            case .member(.ident("ObjC"), let m):
                return m == "load_u32" ? .u32 : .u64
            case .ident(let fnName):
                return functions[fnName]?.sig.returnType ?? hint
            case .member(.ident(let base), let methodName):
                if let bitMathTy = Checker.checkBitsOrMathIntrinsic(base: base, method: methodName) {
                    return bitMathTy
                }
                if let direct = functions["\(base).\(methodName)"] { return direct.sig.returnType }
                if let baseTy = env[base]?.type {
                    let owner: String? =
                        switch baseTy.unwrappedSecret {
                            case .structType(let n), .linear(let n), .enumType(let n): n
                            default: nil
                        }
                    if let owner, let inst = functions["\(owner).\(methodName)"] {
                        return inst.sig.returnType
                    }
                }
                return hint
            default:
                return hint
        }
    }

    static func inferExprType(
        _ expr: Expr,
        env: [String: SMTBinding],
        hint: AlType,
        functions: [String: (decl: FunctionDecl, sig: FunctionSignature)] = [:]
    ) -> AlType {
        switch expr {
            case .ident(let name):
                if let ty = env[name]?.type { return ty }
                if let constEntry = functions["__const_\(name)"] { return constEntry.sig.returnType }
                return hint
            case .member(.ident(let base), let field):
                if let fieldBinding = env["\(base).\(field)"] { return fieldBinding.type }
                if env[base] == nil, let constEntry = functions["\(base).__const_\(field)"] {
                    return constEntry.sig.returnType
                }
                if field == "count", env[base] != nil { return .usize }
                if let baseTy = env[base]?.type {
                    let owner: String?
                    switch baseTy.unwrappedSecret {
                        case .structType(let n), .linear(let n): owner = n
                        default: owner = nil
                    }
                    if let owner, let getter = functions["\(owner).__get_\(field)"] {
                        return getter.sig.returnType
                    }
                }
                return hint
            case .index(.ident(let base), _):
                if case .span(let elem) = env[base]?.type.unwrappedSecret { return elem }
                return .u8
            case .boolLit: return .bool
            case .charLit: return .u8
            case .intLit, .bigIntLit: return hint.isInt ? hint : .i32
            case .cast(_, let ty): return resolveScalarType(ty)
            case .call(let callee, let gArgs, _):
                return inferCallExprType(callee: callee, genericArgs: gArgs, env: env, hint: hint, functions: functions)
            case .unary(let op, let inner):
                return op == .not ? .bool : inferExprType(inner, env: env, hint: hint, functions: functions)
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or, .imply, .equiv: return .bool
                    default:
                        if isLiteralOnlyExpr(lhs) {
                            return inferExprType(rhs, env: env, hint: hint, functions: functions)
                        }
                        let lt = inferExprType(lhs, env: env, hint: hint, functions: functions)
                        if isLiteralOnlyExpr(rhs) { return lt }
                        let rt = inferExprType(rhs, env: env, hint: hint, functions: functions)
                        return lt.canLosslesslyWiden(to: rt) ? rt : lt
                }
            case .ifExpr(_, let thenB, let elseB):
                // The first result that is not literal-only carries the type (`c ? 7 : x` has x's type).
                return inferResultType(
                    [thenB.trailingExpr, elseB?.trailingExpr],
                    env: env,
                    hint: hint,
                    functions: functions
                )
            case .switchExpr(_, let arms):
                return inferResultType(arms.map(\.body.trailingExpr), env: env, hint: hint, functions: functions)
            case .block(let b):
                return inferResultType([b.trailingExpr], env: env, hint: hint, functions: functions)
            default:
                return hint
        }
    }

    struct BoundCallArgs {
        var subEnv: [String: SMTBinding]
        var spanArrays: [String: String] = [:]
        var mutSpanOutArgs: [(param: String, callerArg: String)] = []
    }

    static func bindCallArgs(
        params: [(ParamDecl, AlType)],
        args: [CallArg],
        env: [String: SMTBinding],
        initialSubEnv: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> BoundCallArgs {
        var bound = BoundCallArgs(subEnv: initialSubEnv)
        for ((param, pTy), arg) in zip(params, args) {
            if let layout = scalarStructLayout(for: pTy, layouts: ctx.structLayouts) {
                bindStructCallArg(
                    arg.value,
                    param: (param.name, pTy),
                    layout: layout,
                    env: env,
                    subEnv: &bound.subEnv,
                    ctx: &ctx
                )
                continue
            }
            let lowered: String =
                if case .span = pTy.unwrappedSecret, let count = literalSpanCount(arg.value) {
                    "(_ bv\(count) 64)"
                } else {
                    lowerCoercedExpr(arg.value, env: env, ctx: &ctx, targetType: pTy)
                }
            bound.subEnv[param.name] = SMTBinding(smt: lowered, type: pTy)
            if case .span(let elem) = pTy.unwrappedSecret {
                ctx.spanLengths[param.name] = lowered
                ctx.spanElemTypes[param.name] = elem
                if let argIdent = extractSpanIdent(arg.value) {
                    bound.spanArrays[param.name] = ctx.spanArray(for: argIdent, elemType: elem)
                    if param.mode == .mut { bound.mutSpanOutArgs.append((param: param.name, callerArg: argIdent)) }
                }
            }
        }
        return bound
    }

    static func bindStructCallArg(
        _ argExpr: Expr,
        param: (name: String, type: AlType),
        layout: StructLayout,
        env: [String: SMTBinding],
        subEnv: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let paramName = param.name
        subEnv[paramName] = SMTBinding(smt: "p_\(paramName)", type: param.type)
        let inner: Expr
        switch argExpr {
            case .mutExpr(let i), .moveExpr(let i): inner = i
            default: inner = argExpr
        }
        if case .ident(let varName) = inner, constantInitializer(inner, env: env, ctx: ctx) == nil {
            for field in layout.fields {
                if let bound = env["\(varName).\(field.name)"] {
                    subEnv["\(paramName).\(field.name)"] = bound
                } else {
                    subEnv["\(paramName).\(field.name)"] = SMTBinding(
                        smt: ctx.havoc(field.type, prefix: "arg_\(paramName)_\(field.name)"),
                        type: field.type
                    )
                }
            }
            return
        }
        var scratch = env
        if bindStructConstruction(argExpr, layout: layout, prefix: paramName, env: &scratch, ctx: &ctx) {
            for field in layout.fields {
                if let bound = scratch["\(paramName).\(field.name)"] {
                    subEnv["\(paramName).\(field.name)"] = bound
                }
            }
            return
        }
        for field in layout.fields {
            subEnv["\(paramName).\(field.name)"] = SMTBinding(
                smt: ctx.havoc(field.type, prefix: "arg_\(paramName)_\(field.name)"),
                type: field.type
            )
        }
    }
}
