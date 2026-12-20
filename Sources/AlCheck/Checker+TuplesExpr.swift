internal import AlParse

/// Expression-level tuple literal desugaring & type inference (`t244`).
extension Checker {
    static func rewriteExprTuples(
        _ expr: Expr,
        expected: TypeExpr?,
        env: [String: TypeExpr],
        generics: Set<String>,
        state: inout TupleRewriteState
    ) -> Expr {
        switch expr {
            case .tupleLit(let elems):
                return lowerTupleLiteral(elems, expected: expected, env: env, generics: generics, state: &state)
            case .binary(let op, let l, let r):
                return .binary(
                    op,
                    rewriteExprTuples(l, expected: nil, env: env, generics: generics, state: &state),
                    rewriteExprTuples(r, expected: nil, env: env, generics: generics, state: &state)
                )
            case .unary(let op, let i):
                return .unary(op, rewriteExprTuples(i, expected: nil, env: env, generics: generics, state: &state))
            case .cast(let i, let ty):
                return .cast(
                    rewriteExprTuples(i, expected: nil, env: env, generics: generics, state: &state),
                    state.lowerType(ty, generics: generics)
                )
            case .member(let b, let name):
                let rwBase = rewriteExprTuples(b, expected: nil, env: env, generics: generics, state: &state)
                if name.hasPrefix("__al_field_"),
                    let idx = Int(name.dropFirst("__al_field_".count)),
                    let bt = inferTypeExpr(b, env: env, state: state),
                    case .tuple(let elems) = bt,
                    idx >= 0, idx < elems.count
                {
                    let resolvedName = elems[idx].label ?? "f\(idx)"
                    return .member(base: rwBase, name: resolvedName)
                }
                return .member(base: rwBase, name: name)
            case .index(let b, let idx):
                return .index(
                    base: rewriteExprTuples(b, expected: nil, env: env, generics: generics, state: &state),
                    index: rewriteExprTuples(idx, expected: nil, env: env, generics: generics, state: &state)
                )
            case .call(let callee, let genArgs, let args):
                return rewriteCallTuples(
                    callee: callee,
                    genArgs: genArgs,
                    args: args,
                    env: env,
                    generics: generics,
                    state: &state
                )
            case .ifExpr, .switchExpr, .block:
                return rewriteControlTuples(expr, expected: expected, env: env, generics: generics, state: &state)
            case .moveExpr(let i):
                return .moveExpr(rewriteExprTuples(i, expected: expected, env: env, generics: generics, state: &state))
            case .mutExpr(let i):
                return .mutExpr(rewriteExprTuples(i, expected: expected, env: env, generics: generics, state: &state))
            case .tryExpr(let i):
                return .tryExpr(rewriteExprTuples(i, expected: expected, env: env, generics: generics, state: &state))
            case .tryPropagate(let i):
                return .tryPropagate(
                    rewriteExprTuples(i, expected: expected, env: env, generics: generics, state: &state)
                )
            case .arrayLit(let elems):
                return .arrayLit(
                    elems.map { rewriteExprTuples($0, expected: nil, env: env, generics: generics, state: &state) }
                )
            case .dictLit(let entries):
                return .dictLit(
                    entries.map {
                        DictEntry(
                            key: rewriteExprTuples($0.key, expected: nil, env: env, generics: generics, state: &state),
                            value: rewriteExprTuples(
                                $0.value,
                                expected: nil,
                                env: env,
                                generics: generics,
                                state: &state
                            )
                        )
                    }
                )
            default:
                return expr
        }
    }

    private static func rewriteCallTuples(
        callee: Expr,
        genArgs: [TypeExpr],
        args: [CallArg],
        env: [String: TypeExpr],
        generics: Set<String>,
        state: inout TupleRewriteState
    ) -> Expr {
        let rwCallee = rewriteExprTuples(callee, expected: nil, env: env, generics: generics, state: &state)
        let rwGen = genArgs.map { state.lowerType($0, generics: generics) }
        let paramHints = lookupCalleeParamTypes(callee, state: state)
        let rwArgs = args.enumerated()
            .map { idx, arg in
                let hint = idx < paramHints.count ? paramHints[idx] : nil
                return CallArg(
                    label: arg.label,
                    mode: arg.mode,
                    value: rewriteExprTuples(arg.value, expected: hint, env: env, generics: generics, state: &state),
                    isSpread: arg.isSpread
                )
            }
        return .call(callee: rwCallee, genericArgs: rwGen, args: rwArgs)
    }

    private static func rewriteControlTuples(
        _ expr: Expr,
        expected: TypeExpr?,
        env: [String: TypeExpr],
        generics: Set<String>,
        state: inout TupleRewriteState
    ) -> Expr {
        switch expr {
            case .ifExpr(let c, let t, let e):
                var tEnv = env
                var eEnv = env
                return .ifExpr(
                    cond: rewriteExprTuples(c, expected: nil, env: env, generics: generics, state: &state),
                    thenBranch: rewriteBlockTuples(
                        t,
                        expectedReturn: expected,
                        env: &tEnv,
                        generics: generics,
                        state: &state
                    ),
                    elseBranch: e.map {
                        rewriteBlockTuples($0, expectedReturn: expected, env: &eEnv, generics: generics, state: &state)
                    }
                )
            case .switchExpr(let subj, let arms):
                let rwSubj = rewriteExprTuples(subj, expected: nil, env: env, generics: generics, state: &state)
                let rwArms = arms.map { arm -> SwitchArm in
                    var aEnv = env
                    let rwGuard = arm.guardExpr.map {
                        rewriteExprTuples($0, expected: nil, env: env, generics: generics, state: &state)
                    }
                    let rwBody = rewriteBlockTuples(
                        arm.body,
                        expectedReturn: expected,
                        env: &aEnv,
                        generics: generics,
                        state: &state
                    )
                    return SwitchArm(patterns: arm.patterns, guardExpr: rwGuard, isDefault: arm.isDefault, body: rwBody)
                }
                return .switchExpr(subject: rwSubj, arms: rwArms)
            case .block(let b):
                var bEnv = env
                return .block(
                    rewriteBlockTuples(b, expectedReturn: expected, env: &bEnv, generics: generics, state: &state)
                )
            default:
                return expr
        }
    }

    private static func lowerTupleLiteral(
        _ elems: [TupleExprElement],
        expected: TypeExpr?,
        env: [String: TypeExpr],
        generics: Set<String>,
        state: inout TupleRewriteState
    ) -> Expr {
        // Check for duplicate labels inside the literal itself.
        var seen: Set<String> = []
        for el in elems {
            if let lbl = el.label, !seen.insert(lbl).inserted {
                state.diagnostics.append(
                    CheckDiagnostic(message: "duplicate tuple literal label '\(lbl)'", code: "tuple-duplicate-label")
                )
            }
        }
        // Unwrap optional expected type (e.g. `let x: (u64, bool)? = (1, true)`).
        let unwrappedExpected: TypeExpr? = {
            if case .optional(let inner) = expected { return inner }
            return expected
        }()

        let resolvedTypeElems: [TupleTypeElement]
        if case .tuple(let expElems) = unwrappedExpected, expElems.count == elems.count {
            for (idx, pair) in zip(elems, expElems).enumerated() {
                if let litLabel = pair.0.label, let expLabel = pair.1.label, litLabel != expLabel {
                    state.diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "tuple label '\(litLabel)' at index \(idx) does not match expected label '\(expLabel)'",
                            code: "tuple-label-mismatch"
                        )
                    )
                }
            }
            resolvedTypeElems = expElems
        } else {
            resolvedTypeElems = elems.map { el in
                let inferred = inferTypeExpr(el.value, env: env, state: state) ?? .named(name: "u64", args: [])
                return TupleTypeElement(label: el.label, type: inferred)
            }
        }

        let lowered = state.internTupleStruct(elements: resolvedTypeElems, hasGenerics: generics)
        guard case .named(let structName, _) = lowered else {
            // Still inside an unspecialized generic template: rewrite children and keep `.tupleLit`.
            return .tupleLit(
                elems.enumerated()
                    .map { idx, el in
                        let hint = idx < resolvedTypeElems.count ? resolvedTypeElems[idx].type : nil
                        return TupleExprElement(
                            label: el.label,
                            value: rewriteExprTuples(
                                el.value,
                                expected: hint,
                                env: env,
                                generics: generics,
                                state: &state
                            )
                        )
                    }
            )
        }

        let callArgs = zip(elems.enumerated(), resolvedTypeElems)
            .map { pair, tyEl in
                let (idx, el) = pair
                let fieldName = tyEl.label ?? "f\(idx)"
                let rwVal = rewriteExprTuples(
                    el.value,
                    expected: tyEl.type,
                    env: env,
                    generics: generics,
                    state: &state
                )
                return CallArg(label: fieldName, mode: .borrow, value: rwVal)
            }
        return .call(callee: .ident(structName), genericArgs: [], args: callArgs)
    }

    static func inferTypeExpr(_ expr: Expr, env: [String: TypeExpr], state: TupleRewriteState) -> TypeExpr? {
        switch expr {
            case .ident(let n):
                return env[n]
            case .boolLit:
                return .named(name: "bool", args: [])
            case .intLit:
                return .named(name: "u64", args: [])
            case .floatLit:
                return .named(name: "f64", args: [])
            case .charLit:
                return .named(name: "u8", args: [])
            case .stringLit:
                return .named(name: "Str", args: [])
            case .cast(_, let ty):
                return ty
            case .binary(let op, let l, _):
                switch op {
                    case .eq, .ne, .lt, .le, .gt, .ge, .and, .or: return .named(name: "bool", args: [])
                    default: return inferTypeExpr(l, env: env, state: state)
                }
            case .tupleLit(let elems):
                return .tuple(
                    elems.map {
                        TupleTypeElement(
                            label: $0.label,
                            type: inferTypeExpr($0.value, env: env, state: state) ?? .named(name: "u64", args: [])
                        )
                    }
                )
            case .call(let callee, _, _):
                if case .ident(let n) = callee {
                    if let rt = state.fnReturnTypes[n] { return rt }
                    if state.structFieldTypes[n] != nil { return .named(name: n, args: []) }
                }
                return nil
            case .member(let base, let field):
                if let bt = inferTypeExpr(base, env: env, state: state) {
                    if case .tuple(let elems) = bt {
                        if field.hasPrefix("__al_field_"),
                            let idx = Int(field.dropFirst("__al_field_".count)),
                            idx >= 0, idx < elems.count
                        {
                            return elems[idx].type
                        }
                        if let found = elems.first(where: { $0.label == field }) { return found.type }
                    }
                    if case .named(let tn, _) = bt, let fMap = state.structFieldTypes[tn] {
                        return fMap[field]
                    }
                }
                return nil
            default:
                return nil
        }
    }

    private static func lookupCalleeParamTypes(_ callee: Expr, state: TupleRewriteState) -> [TypeExpr] {
        switch callee {
            case .ident(let n):
                return state.fnParamTypes[n] ?? []
            case .member(.ident(let typeName), let method):
                return state.fnParamTypes["\(typeName).\(method)"] ?? []
            default:
                return []
        }
    }
}
