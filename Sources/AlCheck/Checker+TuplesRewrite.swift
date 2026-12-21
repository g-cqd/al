internal import AlParse

/// Tuple type & literal lowering pass (`t244`): rewrites every concrete `.tuple` type and
/// `.tupleLit` expression across module declarations and specialized functions/structs into
/// canonical synthesized nominal tuple structs (`__al_tuple_<N>__...`).
extension Checker {
    static func normalizeTuples(
        _ module: ModuleFile,
        specializedStructs: inout [StructDecl],
        specializedFunctions: inout [FunctionDecl],
        diagnostics: inout [CheckDiagnostic]
    ) -> ModuleFile {
        var linearTypes: Set<String> = []
        var fnParamTypes: [String: [TypeExpr]] = [:]
        var fnReturnTypes: [String: TypeExpr] = [:]
        var structFieldTypes: [String: [String: TypeExpr]] = [:]
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s):
                    if s.isLinear { linearTypes.insert(s.name) }
                    structFieldTypes[s.name] = Dictionary(uniqueKeysWithValues: s.fields.map { ($0.name, $0.type) })
                    for m in s.methods {
                        fnParamTypes["\(s.name).\(m.name)"] = m.params.map(\.type)
                        if let rt = m.returnType { fnReturnTypes["\(s.name).\(m.name)"] = rt }
                    }
                case .enumDecl(let e):
                    if e.isLinear { linearTypes.insert(e.name) }
                case .function(let fn):
                    fnParamTypes[fn.name] = fn.params.map(\.type)
                    if let rt = fn.returnType { fnReturnTypes[fn.name] = rt }
                default:
                    break
            }
        }
        for s in specializedStructs {
            if s.isLinear { linearTypes.insert(s.name) }
            structFieldTypes[s.name] = Dictionary(uniqueKeysWithValues: s.fields.map { ($0.name, $0.type) })
        }
        for fn in specializedFunctions {
            fnParamTypes[fn.name] = fn.params.map(\.type)
            if let rt = fn.returnType { fnReturnTypes[fn.name] = rt }
        }

        var st = TupleRewriteState(
            linearTypes: linearTypes,
            fnParamTypes: fnParamTypes,
            fnReturnTypes: fnReturnTypes,
            structFieldTypes: structFieldTypes
        )

        var rewrittenDecls = module.declarations.map { rewriteDeclTuples($0, state: &st) }
        specializedStructs = specializedStructs.map { rewriteStructTuples($0, state: &st) }
        specializedFunctions = specializedFunctions.map { rewriteFunctionTuples($0, outerGenerics: [], state: &st) }

        let existingNames = Set(
            rewrittenDecls.compactMap { decl -> String? in
                if case .structDecl(let s) = decl { return s.name }
                return nil
            }
        )
        var synthDecls: [Decl] = []
        for name in st.synthesizedOrder where !existingNames.contains(name) {
            if let sd = st.synthesized[name] {
                synthDecls.append(.structDecl(sd))
            }
        }
        rewrittenDecls = synthDecls + rewrittenDecls
        diagnostics += st.diagnostics
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: rewrittenDecls,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex + synthDecls.count,
            isTrustedStdlib: module.isTrustedStdlib
        )
    }

    private static func rewriteDeclTuples(_ decl: Decl, state: inout TupleRewriteState) -> Decl {
        switch decl {
            case .function(let fn):
                return .function(rewriteFunctionTuples(fn, outerGenerics: [], state: &state))
            case .structDecl(let s):
                return .structDecl(rewriteStructTuples(s, state: &state))
            case .enumDecl(let e):
                let g = Set(e.genericParams.map(\.name))
                let cases = e.cases.map { c in
                    EnumCaseDecl(
                        name: c.name,
                        payload: c.payload.map {
                            EnumPayloadField(label: $0.label, type: state.lowerType($0.type, generics: g))
                        },
                        rawValue: c.rawValue
                    )
                }
                let methods = e.methods.map { rewriteFunctionTuples($0, outerGenerics: g, state: &state) }
                return .enumDecl(
                    EnumDecl(
                        isPublic: e.isPublic,
                        isLinear: e.isLinear,
                        isPacked: e.isPacked,
                        name: e.name,
                        genericParams: e.genericParams,
                        rawType: e.rawType,
                        cases: cases,
                        methods: methods
                    )
                )
            case .actorDecl(let a):
                let g = Set(a.genericParams.map(\.name))
                let fields = a.fields.map { f in
                    FieldDecl(
                        visibility: f.visibility,
                        isMutable: f.isMutable,
                        name: f.name,
                        type: state.lowerType(f.type, generics: g),
                        defaultValue: f.defaultValue.map {
                            rewriteExprTuples($0, expected: f.type, env: [:], generics: g, state: &state)
                        }
                    )
                }
                let methods = a.methods.map { rewriteFunctionTuples($0, outerGenerics: g, state: &state) }
                return .actorDecl(a.withMembers(fields: fields, methods: methods))
            case .extendDecl(let x):
                let g = Set(x.genericParams.map(\.name))
                return .extendDecl(
                    ExtendDecl(
                        targetTypeName: x.targetTypeName,
                        genericParams: x.genericParams,
                        isolation: x.isolation,
                        conformances: x.conformances,
                        whereConstraints: x.whereConstraints,
                        methods: x.methods.map { rewriteFunctionTuples($0, outerGenerics: g, state: &state) }
                    )
                )
            case .testDecl(let t):
                var env: [String: TypeExpr] = [:]
                let body = rewriteBlockTuples(t.body, expectedReturn: nil, env: &env, generics: [], state: &state)
                return .testDecl(t.withBody(body, paramCases: t.paramCases))
            case .suiteDecl(let s):
                let tests = s.tests.map { t -> TestDecl in
                    var env: [String: TypeExpr] = [:]
                    let b = rewriteBlockTuples(t.body, expectedReturn: nil, env: &env, generics: [], state: &state)
                    return t.withBody(b, paramCases: t.paramCases)
                }
                return .suiteDecl(SuiteDecl(name: s.name, isSerialized: s.isSerialized, tests: tests))
            default:
                return decl
        }
    }

    private static func rewriteStructTuples(_ s: StructDecl, state: inout TupleRewriteState) -> StructDecl {
        let g = Set(s.genericParams.map(\.name))
        let fields = s.fields.map { f in
            FieldDecl(
                visibility: f.visibility,
                isMutable: f.isMutable,
                name: f.name,
                type: state.lowerType(f.type, generics: g),
                defaultValue: f.defaultValue.map {
                    rewriteExprTuples($0, expected: f.type, env: [:], generics: g, state: &state)
                }
            )
        }
        let methods = s.methods.map { rewriteFunctionTuples($0, outerGenerics: g, state: &state) }
        return s.withMembers(fields: fields, methods: methods)
    }

    private static func rewriteFunctionTuples(
        _ fn: FunctionDecl,
        outerGenerics: Set<String>,
        state: inout TupleRewriteState
    ) -> FunctionDecl {
        let g = outerGenerics.union(fn.genericParams.map(\.name))
        var env: [String: TypeExpr] = [:]
        let rawParams = fn.params
        let params = rawParams.map { p -> ParamDecl in
            env[p.name] = p.type
            let lowered = state.lowerType(p.type, generics: g)
            let def = p.defaultValue.map {
                rewriteExprTuples($0, expected: p.type, env: env, generics: g, state: &state)
            }
            return ParamDecl(
                externalLabel: p.externalLabel,
                name: p.name,
                mode: p.mode,
                type: lowered,
                defaultValue: def,
                isGhost: p.isGhost,
                isVariadic: p.isVariadic,
                isSendable: p.isSendable
            )
        }
        let rawRet = fn.returnType
        let loweredRet = rawRet.map { state.lowerType($0, generics: g) }
        let body = rewriteBlockTuples(fn.body, expectedReturn: rawRet, env: &env, generics: g, state: &state)
        var specEnv = env
        if let rawRet { specEnv["result"] = rawRet }
        let spec = fn.spec?
            .mappingExpressions {
                rewriteExprTuples($0, expected: nil, env: specEnv, generics: g, state: &state)
            }
        return FunctionDecl(
            visibility: fn.visibility,
            isNative: fn.isNative,
            nativeABI: fn.nativeABI,
            isAsync: fn.isAsync,
            isThrows: fn.isThrows,
            thrownType: fn.thrownType,
            isolation: fn.isolation,
            target: fn.target,
            name: fn.name,
            genericParams: fn.genericParams,
            params: params,
            returnType: loweredRet,
            spec: spec,
            body: body,
            isStatic: fn.isStatic,
            attributes: fn.attributes
        )
    }

    static func rewriteBlockTuples(
        _ block: BlockExpr,
        expectedReturn: TypeExpr?,
        env: inout [String: TypeExpr],
        generics: Set<String>,
        state: inout TupleRewriteState
    ) -> BlockExpr {
        var localEnv = env
        let stmts = block.statements.map { stmt -> Stmt in
            rewriteStmtTuples(stmt, expectedReturn: expectedReturn, env: &localEnv, generics: generics, state: &state)
        }
        let trailing = block.trailingExpr.map {
            rewriteExprTuples($0, expected: expectedReturn, env: localEnv, generics: generics, state: &state)
        }
        return BlockExpr(statements: stmts, trailingExpr: trailing, isUnsafe: block.isUnsafe)
    }

    private static func rewriteStmtTuples(
        _ stmt: Stmt,
        expectedReturn: TypeExpr?,
        env: inout [String: TypeExpr],
        generics: Set<String>,
        state: inout TupleRewriteState
    ) -> Stmt {
        switch stmt {
            case .letBind(let name, let ty, let val):
                let rwVal = rewriteExprTuples(val, expected: ty, env: env, generics: generics, state: &state)
                let inferred = ty ?? inferTypeExpr(val, env: env, state: state)
                if let inferred { env[name] = inferred }
                return .letBind(name: name, type: ty.map { state.lowerType($0, generics: generics) }, value: rwVal)
            case .varBind(let name, let ty, let val):
                let rwVal = rewriteExprTuples(val, expected: ty, env: env, generics: generics, state: &state)
                let inferred = ty ?? inferTypeExpr(val, env: env, state: state)
                if let inferred { env[name] = inferred }
                return .varBind(name: name, type: ty.map { state.lowerType($0, generics: generics) }, value: rwVal)
            case .assign(let target, let op, let val):
                let rwVal = rewriteExprTuples(val, expected: env[target], env: env, generics: generics, state: &state)
                return .assign(target: target, op: op, value: rwVal)
            case .memberAssign(let target, let field, let op, let val):
                let rwVal = rewriteExprTuples(val, expected: nil, env: env, generics: generics, state: &state)
                return .memberAssign(target: target, field: field, op: op, value: rwVal)
            case .indexAssign(let target, let idx, let val):
                let ri = rewriteExprTuples(idx, expected: nil, env: env, generics: generics, state: &state)
                let rv = rewriteExprTuples(val, expected: nil, env: env, generics: generics, state: &state)
                return .indexAssign(target: target, index: ri, value: rv)
            case .returnStmt(let expr):
                let re = expr.map {
                    rewriteExprTuples($0, expected: expectedReturn, env: env, generics: generics, state: &state)
                }
                return .returnStmt(re)
            case .forRange, .forCond, .forIn:
                return rewriteLoopTuples(
                    stmt,
                    expectedReturn: expectedReturn,
                    env: env,
                    generics: generics,
                    state: &state
                )
            case .expr(let e):
                return .expr(rewriteExprTuples(e, expected: nil, env: env, generics: generics, state: &state))
            default:
                return stmt
        }
    }

    private static func rewriteLoopTuples(
        _ stmt: Stmt,
        expectedReturn: TypeExpr?,
        env: [String: TypeExpr],
        generics: Set<String>,
        state: inout TupleRewriteState
    ) -> Stmt {
        var inner = env
        switch stmt {
            case .forRange(let fr):
                let b = rewriteBlockTuples(
                    fr.body,
                    expectedReturn: expectedReturn,
                    env: &inner,
                    generics: generics,
                    state: &state
                )
                return .forRange(
                    ForRangeStmt(
                        binding: fr.binding,
                        start: rewriteExprTuples(fr.start, expected: nil, env: env, generics: generics, state: &state),
                        end: rewriteExprTuples(fr.end, expected: nil, env: env, generics: generics, state: &state),
                        inclusive: fr.inclusive,
                        invariant: fr.invariant,
                        limit: fr.limit,
                        body: b
                    )
                )
            case .forCond(let fc):
                let b = rewriteBlockTuples(
                    fc.body,
                    expectedReturn: expectedReturn,
                    env: &inner,
                    generics: generics,
                    state: &state
                )
                return .forCond(
                    ForCondStmt(
                        cond: rewriteExprTuples(fc.cond, expected: nil, env: env, generics: generics, state: &state),
                        invariant: fc.invariant,
                        limit: fc.limit,
                        body: b
                    )
                )
            case .forIn(let fi):
                let b = rewriteBlockTuples(
                    fi.body,
                    expectedReturn: expectedReturn,
                    env: &inner,
                    generics: generics,
                    state: &state
                )
                return .forIn(
                    ForInStmt(
                        binding: fi.binding,
                        collection: rewriteExprTuples(
                            fi.collection,
                            expected: nil,
                            env: env,
                            generics: generics,
                            state: &state
                        ),
                        invariant: fi.invariant,
                        limit: fi.limit,
                        body: b
                    )
                )
            default:
                return stmt
        }
    }
}
