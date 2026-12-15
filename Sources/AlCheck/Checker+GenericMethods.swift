internal import AlParse

extension Checker {
    /// Monomorphizes generic methods on concrete structs (`shape.fill<LinearGradient>(grad)` or inferred `shape.fill(grad)`).
    static func specializeGenericStructMethods(
        in decls: [Decl],
        typeConformances: [String: [TypeExpr]],
        diagnostics: inout [CheckDiagnostic]
    ) -> [Decl] {
        var genericMethods: [String: (owner: String, method: FunctionDecl)] = [:]
        var structNames: Set<String> = []
        for decl in decls {
            if case .structDecl(let sd) = decl, sd.genericParams.isEmpty {
                structNames.insert(sd.name)
                for m in sd.methods where !m.genericParams.isEmpty {
                    genericMethods["\(sd.name).\(m.name)"] = (sd.name, m)
                }
            }
        }
        guard !genericMethods.isEmpty else { return decls }

        var state = GenericMethodState(
            genericMethods: genericMethods,
            structNames: structNames,
            typeConformances: typeConformances
        )

        var rewritten = decls.map { state.rewriteDecl($0) }
        diagnostics.append(contentsOf: state.diagnostics)

        rewritten = rewritten.map { decl -> Decl in
            guard case .structDecl(let sd) = decl, let extra = state.synthesized[sd.name] else { return decl }
            return .structDecl(
                StructDecl(
                    visibility: sd.visibility,
                    isLinear: sd.isLinear,
                    isPacked: sd.isPacked,
                    isObservable: sd.isObservable,
                    isLocal: sd.isLocal,
                    isImportedSpecialization: sd.isImportedSpecialization,
                    isolation: sd.isolation,
                    name: sd.name,
                    genericParams: sd.genericParams,
                    conformances: sd.conformances,
                    typeAliases: sd.typeAliases,
                    fields: sd.fields,
                    methods: sd.methods + extra
                )
            )
        }
        return rewritten
    }
}

private struct GenericMethodState {
    let genericMethods: [String: (owner: String, method: FunctionDecl)]
    let structNames: Set<String>
    let typeConformances: [String: [TypeExpr]]
    var synthesized: [String: [FunctionDecl]] = [:]
    var seenSpecs: Set<String> = []
    var diagnostics: [CheckDiagnostic] = []

    mutating func rewriteDecl(_ decl: Decl) -> Decl {
        switch decl {
            case .function(let fn):
                var env: [String: String] = [:]
                for p in fn.params {
                    if case .named(let tn, _) = p.type { env[p.name] = tn }
                }
                return .function(
                    FunctionDecl(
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
                        params: fn.params,
                        returnType: fn.returnType,
                        spec: fn.spec,
                        body: rewriteBlock(fn.body, env: &env)
                    )
                )
            case .testDecl(let td):
                var env: [String: String] = [:]
                return .testDecl(
                    TestDecl(
                        name: td.name,
                        isSerialized: td.isSerialized,
                        isAsync: td.isAsync,
                        isThrows: td.isThrows,
                        paramName: td.paramName,
                        paramCases: td.paramCases,
                        body: rewriteBlock(td.body, env: &env)
                    )
                )
            case .suiteDecl(let suite):
                let tests = suite.tests.map { td -> TestDecl in
                    var env: [String: String] = [:]
                    return TestDecl(
                        name: td.name,
                        isSerialized: td.isSerialized,
                        isAsync: td.isAsync,
                        isThrows: td.isThrows,
                        paramName: td.paramName,
                        paramCases: td.paramCases,
                        body: rewriteBlock(td.body, env: &env)
                    )
                }
                return .suiteDecl(SuiteDecl(name: suite.name, isSerialized: suite.isSerialized, tests: tests))
            default:
                return decl
        }
    }

    mutating func rewriteBlock(_ block: BlockExpr, env: inout [String: String]) -> BlockExpr {
        var localEnv = env
        let stmts = block.statements.map { stmt -> Stmt in
            switch stmt {
                case .letBind(let n, let ty, let v):
                    let rv = rewriteExpr(v, env: localEnv)
                    recordBinding(n, ty: ty, value: rv, env: &localEnv)
                    return .letBind(name: n, type: ty, value: rv)
                case .varBind(let n, let ty, let v):
                    let rv = rewriteExpr(v, env: localEnv)
                    recordBinding(n, ty: ty, value: rv, env: &localEnv)
                    return .varBind(name: n, type: ty, value: rv)
                case .returnStmt(let v):
                    return .returnStmt(v.map { rewriteExpr($0, env: localEnv) })
                case .expr(let e):
                    return .expr(rewriteExpr(e, env: localEnv))
                default:
                    return stmt
            }
        }
        return BlockExpr(statements: stmts, trailingExpr: block.trailingExpr.map { rewriteExpr($0, env: localEnv) })
    }

    private func recordBinding(_ name: String, ty: TypeExpr?, value: Expr, env: inout [String: String]) {
        if case .named(let tn, _) = ty {
            env[name] = tn
        } else if case .call(.ident(let c), _, _) = value, structNames.contains(c) {
            env[name] = c
        }
    }

    private func inferArgTypeName(_ expr: Expr, env: [String: String]) -> String? {
        switch expr {
            case .ident(let n): return env[n]
            case .call(.ident(let c), _, _) where structNames.contains(c): return c
            default: return nil
        }
    }

    mutating func rewriteExpr(_ expr: Expr, env: [String: String]) -> Expr {
        switch expr {
            case .call(.member(let base, let mName), let gArgs, let args):
                return rewriteMethodCall(base: base, mName: mName, gArgs: gArgs, args: args, env: env)
            case .binary(let op, let l, let r):
                return .binary(op, rewriteExpr(l, env: env), rewriteExpr(r, env: env))
            case .ifExpr(let c, let tb, let eb):
                var tEnv = env
                var eEnv = env
                return .ifExpr(
                    cond: rewriteExpr(c, env: env),
                    thenBranch: rewriteBlock(tb, env: &tEnv),
                    elseBranch: eb.map { rewriteBlock($0, env: &eEnv) }
                )
            default:
                return expr
        }
    }

    private mutating func rewriteMethodCall(
        base: Expr,
        mName: String,
        gArgs: [TypeExpr],
        args: [CallArg],
        env: [String: String]
    ) -> Expr {
        let rBase = rewriteExpr(base, env: env)
        let rArgs = args.map {
            CallArg(label: $0.label, mode: $0.mode, value: rewriteExpr($0.value, env: env), isSpread: $0.isSpread)
        }
        guard let owner = inferArgTypeName(rBase, env: env),
            let entry = genericMethods["\(owner).\(mName)"]
        else {
            return .call(callee: .member(base: rBase, name: mName), genericArgs: gArgs, args: rArgs)
        }
        let resolvedGArgs = resolveGenericArgs(entry: entry, explicit: gArgs, args: rArgs, env: env)
        guard resolvedGArgs.count == entry.method.genericParams.count,
            let specMethodName = Checker.specializedStructName(mName, args: resolvedGArgs)
        else {
            return .call(callee: .member(base: rBase, name: mName), genericArgs: gArgs, args: rArgs)
        }
        ensureSpecializedMethod(owner: owner, entry: entry, gArgs: resolvedGArgs, specMethodName: specMethodName)
        return .call(callee: .member(base: rBase, name: specMethodName), genericArgs: [], args: rArgs)
    }

    private func resolveGenericArgs(
        entry: (owner: String, method: FunctionDecl),
        explicit: [TypeExpr],
        args: [CallArg],
        env: [String: String]
    ) -> [TypeExpr] {
        guard explicit.isEmpty else { return explicit }
        let nonSelf =
            entry.method.params.first?.name == "self" ? Array(entry.method.params.dropFirst()) : entry.method.params
        var inferred: [TypeExpr] = []
        for gp in entry.method.genericParams {
            if let idx = nonSelf.firstIndex(where: {
                if case .named(let n, _) = $0.type { return n == gp.name }
                return false
            }), idx < args.count, let argTypeName = inferArgTypeName(args[idx].value, env: env) {
                inferred.append(.named(name: argTypeName, args: []))
            }
        }
        return inferred
    }

    private mutating func ensureSpecializedMethod(
        owner: String,
        entry: (owner: String, method: FunctionDecl),
        gArgs: [TypeExpr],
        specMethodName: String
    ) {
        guard seenSpecs.insert("\(owner).\(specMethodName)").inserted else { return }
        for (gp, arg) in zip(entry.method.genericParams, gArgs) {
            if let cExpr = gp.constraint, case .named(let cProto, _) = cExpr, case .named(let argName, _) = arg {
                let confs = typeConformances[argName] ?? []
                let ok = confs.contains {
                    if case .named(let n, _) = $0 { return n == cProto }
                    return false
                }
                if !ok {
                    diagnostics.append(
                        CheckDiagnostic(
                            message:
                                "type '\(argName)' does not conform to protocol '\(cProto)' required by '\(owner).\(entry.method.name)'",
                            functionName: "\(owner).\(entry.method.name)"
                        )
                    )
                }
            }
        }
        let map = Dictionary(uniqueKeysWithValues: zip(entry.method.genericParams.map(\.name), gArgs))
        let baseSubst = Checker.substituteTypesInFunction(entry.method, selfName: owner, aliases: map)
        let specialized = FunctionDecl(
            visibility: baseSubst.visibility,
            isNative: baseSubst.isNative,
            nativeABI: baseSubst.nativeABI,
            isAsync: baseSubst.isAsync,
            isThrows: baseSubst.isThrows,
            thrownType: baseSubst.thrownType,
            isolation: baseSubst.isolation,
            target: baseSubst.target,
            name: specMethodName,
            genericParams: [],
            params: baseSubst.params,
            returnType: baseSubst.returnType,
            spec: baseSubst.spec,
            body: baseSubst.body
        )
        synthesized[owner, default: []].append(specialized)
    }
}
