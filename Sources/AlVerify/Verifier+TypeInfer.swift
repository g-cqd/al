internal import AlCheck
internal import AlParse

extension Verifier {
    /// Verifies that a 16-byte SIMD vector load/store at element offset `idx` on `spanArg`
    /// stays strictly within `span.count` without wrapping (`neededElems <= len && idx <= len - neededElems`).
    static func emitSimdSpanBoundsCheck(
        spanArg: Expr,
        idxArg: Expr,
        name: String,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let spanName: String? =
            switch spanArg {
                case .ident(let n): n
                case .mutExpr(.ident(let n)), .moveExpr(.ident(let n)): n
                default: nil
            }
        guard let spanName, let lenSym = ctx.spanLengths[spanName] else { return }
        let spanElem = ctx.spanElemTypes[spanName] ?? .u8
        let elemBytes = max((spanElem.portableBitWidth ?? 8) / 8, 1)
        let neededElems = max(16 / elemBytes, 1)
        let idxSMT = lowerExpr(idxArg, env: env, ctx: &ctx, hint: .usize)
        let cond =
            "(and (bvule (_ bv\(neededElems) 64) \(lenSym)) (bvule \(idxSMT) (bvsub \(lenSym) (_ bv\(neededElems) 64))))"
        ctx.addSafety(name: name, condition: cond)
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
            case .intLit: return hint.isInt ? hint : .i32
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
                        return inferExprType(lhs, env: env, hint: hint, functions: functions)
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
