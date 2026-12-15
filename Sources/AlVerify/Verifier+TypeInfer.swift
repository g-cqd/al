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
                let effHiSMT = inclusive ? "(bvadd \(rawHiSMT) (_ bv1 64))" : rawHiSMT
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
            // Only treat as a SIMD vector store when the receiver is NOT `RawBuf` / `Atomic` / a struct!
            if case .ident("RawBuf") = recv { return nil }
            if case .ident(let n) = recv,
                let ty = env[n]?.type.unwrappedSecret
            {
                guard case .simd = ty else { return nil }
            }
            _ = lowerExpr(recv, env: env, ctx: &ctx, hint: .u64)
            let vecBytes = inferSimdVectorBytes(of: recv, env: env)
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
            return "(_ bv0 64)"
        }
        return nil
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

    static func inferSimdVectorBytes(of expr: Expr, env: [String: SMTBinding]) -> Int {
        switch expr {
            case .ident(let name):
                if let ty = env[name]?.type.unwrappedSecret, case .simd(let lanes, let elem) = ty {
                    return lanes * max((elem.portableBitWidth ?? 8) / 8, 1)
                }
                return 16
            case .call(.member(.genericType(let base, let gArgs), _), _, _):
                return simdVectorBytes(baseName: base, genericArgs: gArgs)
            case .call(.member(let innerRecv, _), _, _):
                return inferSimdVectorBytes(of: innerRecv, env: env)
            default:
                return 16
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
                if let constEntry = functions["\(base).__const_\(field)"] { return constEntry.sig.returnType }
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
            case .call(.member(.ident("RawBuf"), let m), let gArgs, _):
                if m == "load", let first = gArgs.first { return resolveScalarType(first) }
                return m == "load_u8" || m == "str_byte" ? .u8 : .u64
            case .call(.member(.ident("ObjC"), let m), _, _):
                return m == "load_u32" ? .u32 : .u64
            case .call(.ident(let fnName), _, _):
                return functions[fnName]?.sig.returnType ?? hint
            case .call(.member(.ident(let base), let methodName), _, _):
                if let bitMathTy = Checker.checkBitsOrMathIntrinsic(base: base, method: methodName) {
                    return bitMathTy
                }
                if let direct = functions["\(base).\(methodName)"] { return direct.sig.returnType }
                if let baseTy = env[base]?.type {
                    let owner: String? =
                        switch baseTy.unwrappedSecret {
                            case .structType(let n), .linear(let n): n
                            default: nil
                        }
                    if let owner, let inst = functions["\(owner).\(methodName)"] {
                        return inst.sig.returnType
                    }
                }
                return hint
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
}
