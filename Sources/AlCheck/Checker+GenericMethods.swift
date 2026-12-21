internal import AlParse

extension Checker {
    /// Monomorphizes generic methods on concrete structs (`shape.fill<LinearGradient>(grad)` or inferred
    /// `shape.fill(grad)`), including `some P` parameters (already rewritten to anonymous generic parameters).
    ///
    /// Every call site in every function, method, test and closure is visited. Once specialized, the generic
    /// templates leave their structs, so a call that could not be specialized is a check error ("no member"),
    /// never a call to an unchecked generic method; when the receiver's type is known, it gets a precise error.
    /// Generic methods on enums and actors are not specialized and are rejected.
    static func specializeGenericStructMethods(
        in decls: [Decl],
        typeConformances: [String: [TypeExpr]],
        diagnostics: inout [CheckDiagnostic]
    ) -> [Decl] {
        var genericMethods: [String: (owner: String, method: FunctionDecl)] = [:]
        var structNames: Set<String> = []
        for decl in decls {
            switch decl {
                case .structDecl(let sd) where sd.genericParams.isEmpty:
                    structNames.insert(sd.name)
                    for m in sd.methods where !m.genericParams.isEmpty {
                        genericMethods["\(sd.name).\(m.name)"] = (sd.name, m)
                    }
                case .structDecl(let sd):
                    // A generic method of a generic type is not specialized: its bounds and its body would go
                    // unchecked, so it is refused.
                    for m in sd.methods where !m.genericParams.isEmpty {
                        diagnostics.append(unsupportedGenericMethod(owner: sd.name, method: m, kind: "generic struct"))
                    }
                case .enumDecl(let e):
                    for m in e.methods where !m.genericParams.isEmpty {
                        diagnostics.append(unsupportedGenericMethod(owner: e.name, method: m, kind: "enum"))
                    }
                case .actorDecl(let a):
                    for m in a.methods where !m.genericParams.isEmpty {
                        diagnostics.append(unsupportedGenericMethod(owner: a.name, method: m, kind: "actor"))
                    }
                default: break
            }
        }
        // Generic methods declared in an `extend` of a concrete struct are that struct's generic methods.
        for case .extendDecl(let x) in decls {
            for m in x.methods where !m.genericParams.isEmpty {
                if structNames.contains(x.targetTypeName), x.genericParams.isEmpty, x.whereConstraints.isEmpty {
                    genericMethods["\(x.targetTypeName).\(m.name)"] = (x.targetTypeName, m)
                } else {
                    diagnostics.append(
                        unsupportedGenericMethod(
                            owner: x.targetTypeName,
                            method: m,
                            kind: "extension of an enum, actor or generic type"
                        )
                    )
                }
            }
        }
        guard !genericMethods.isEmpty else { return decls }

        let state = GenericMethodState(
            genericMethods: genericMethods,
            structNames: structNames,
            typeConformances: typeConformances
        )
        let rewritten = decls.map { state.rewriteDecl($0) }
        diagnostics.append(contentsOf: state.diagnostics)

        // Templates leave their struct or extension; specializations join the struct.
        return rewritten.map { decl -> Decl in
            switch decl {
                case .structDecl(let sd) where sd.genericParams.isEmpty:
                    let concrete = sd.methods.filter { $0.genericParams.isEmpty } + (state.synthesized[sd.name] ?? [])
                    return .structDecl(sd.withMembers(fields: sd.fields, methods: concrete))
                case .extendDecl(let x)
                where genericMethods.keys.contains(where: { $0.hasPrefix("\(x.targetTypeName).") }):
                    return .extendDecl(x.withMethods(x.methods.filter { $0.genericParams.isEmpty }))
                default:
                    return decl
            }
        }
    }

    private static func unsupportedGenericMethod(owner: String, method: FunctionDecl, kind: String) -> CheckDiagnostic {
        CheckDiagnostic(
            message:
                "generic method '\(owner).\(method.name)' (generic parameters or 'some' parameters) is not supported on \("aeiou".contains(kind.first ?? "x") ? "an" : "a") \(kind); declare it as a free generic function",
            functionName: "\(owner).\(method.name)"
        )
    }
}

private final class GenericMethodState {
    let genericMethods: [String: (owner: String, method: FunctionDecl)]
    let structNames: Set<String>
    let typeConformances: [String: [TypeExpr]]
    var synthesized: [String: [FunctionDecl]] = [:]
    var seenSpecs: Set<String> = []
    var diagnostics: [CheckDiagnostic] = []

    init(
        genericMethods: [String: (owner: String, method: FunctionDecl)],
        structNames: Set<String>,
        typeConformances: [String: [TypeExpr]]
    ) {
        self.genericMethods = genericMethods
        self.structNames = structNames
        self.typeConformances = typeConformances
    }

    func rewriteDecl(_ decl: Decl) -> Decl {
        switch decl {
            case .function(let fn): return .function(rewriteFunction(fn, owner: nil))
            case .structDecl(let sd):
                return .structDecl(
                    sd.withMembers(fields: sd.fields, methods: sd.methods.map { rewriteFunction($0, owner: sd.name) })
                )
            case .actorDecl(let a):
                return .actorDecl(
                    a.withMembers(fields: a.fields, methods: a.methods.map { rewriteFunction($0, owner: a.name) })
                )
            case .enumDecl(let e): return .enumDecl(e.withMethods(e.methods.map { rewriteFunction($0, owner: e.name) }))
            case .extendDecl(let x):
                return .extendDecl(x.withMethods(x.methods.map { rewriteFunction($0, owner: x.targetTypeName) }))
            case .testDecl(let td): return .testDecl(rewriteTest(td))
            case .suiteDecl(let suite):
                return .suiteDecl(
                    SuiteDecl(name: suite.name, isSerialized: suite.isSerialized, tests: suite.tests.map(rewriteTest))
                )
            default:
                return decl
        }
    }

    private func rewriteFunction(_ fn: FunctionDecl, owner: String?) -> FunctionDecl {
        var env: [String: String] = [:]
        for p in fn.params {
            if p.name == "self", let owner {
                env["self"] = owner
            } else if case .named(let tn, _) = p.type {
                env[p.name] = tn
            }
        }
        return fn.with(genericParams: fn.genericParams, params: fn.params, body: rewriteBlock(fn.body, env: env))
    }

    private func rewriteTest(_ td: TestDecl) -> TestDecl {
        td.withBody(rewriteBlock(td.body, env: [:]), paramCases: td.paramCases)
    }

    /// Statements in order, so each binding's type is known to the statements after it and to nested blocks.
    func rewriteBlock(_ block: BlockExpr, env outer: [String: String]) -> BlockExpr {
        var env = outer
        var statements: [Stmt] = []
        for stmt in block.statements {
            let rewritten = rewriter(env).stmt(stmt)
            statements.append(rewritten)
            switch rewritten {
                case .letBind(let n, let ty, let v), .varBind(let n, let ty, let v):
                    recordBinding(n, ty: ty, value: v, env: &env)
                default: break
            }
        }
        return BlockExpr(
            statements: statements,
            trailingExpr: block.trailingExpr.map(rewriter(env).expr),
            isUnsafe: block.isUnsafe
        )
    }

    private func rewriter(_ env: [String: String]) -> ExprRewriter {
        let blocks: (BlockExpr) -> BlockExpr = { [unowned self] in self.rewriteBlock($0, env: env) }
        let calls: (Expr) -> Expr = { [unowned self] expr in
            guard case .call(.member(let base, let mName), let gArgs, let args) = expr else { return expr }
            return self.rewriteMethodCall(base: base, mName: mName, gArgs: gArgs, args: args, env: env)
        }
        return ExprRewriter(blocks: blocks, calls)
    }

    private func recordBinding(_ name: String, ty: TypeExpr?, value: Expr, env: inout [String: String]) {
        if case .named(let tn, _) = ty {
            env[name] = tn
        } else if let inferred = inferArgTypeName(value, env: env) {
            env[name] = inferred
        }
    }

    private func inferArgTypeName(_ expr: Expr, env: [String: String]) -> String? {
        switch expr {
            case .ident(let n): return env[n]
            case .call(.ident(let c), _, _) where structNames.contains(c): return c
            case .cast(_, .named(let t, [])): return t
            case .moveExpr(let inner), .mutExpr(let inner): return inferArgTypeName(inner, env: env)
            default: return nil
        }
    }

    private func rewriteMethodCall(base: Expr, mName: String, gArgs: [TypeExpr], args: [CallArg], env: [String: String])
        -> Expr
    {
        let unchanged = Expr.call(callee: .member(base: base, name: mName), genericArgs: gArgs, args: args)
        guard let owner = inferArgTypeName(base, env: env), let entry = genericMethods["\(owner).\(mName)"] else {
            return unchanged
        }
        let resolvedGArgs = resolveGenericArgs(entry: entry, explicit: gArgs, args: args, env: env)
        guard resolvedGArgs.count == entry.method.genericParams.count,
            let specMethodName = Checker.specializedStructName(mName, args: resolvedGArgs)
        else {
            diagnostics.append(
                CheckDiagnostic(
                    message:
                        "cannot infer the generic arguments of '\(owner).\(mName)' from this call; give the argument an explicit type or write them as '\(mName)<…>(…)'",
                    functionName: "\(owner).\(mName)"
                )
            )
            return unchanged
        }
        ensureSpecializedMethod(owner: owner, entry: entry, gArgs: resolvedGArgs, specMethodName: specMethodName)
        return .call(callee: .member(base: base, name: specMethodName), genericArgs: [], args: args)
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

    private func ensureSpecializedMethod(
        owner: String,
        entry: (owner: String, method: FunctionDecl),
        gArgs: [TypeExpr],
        specMethodName: String
    ) {
        guard seenSpecs.insert("\(owner).\(specMethodName)").inserted else { return }
        for (gp, arg) in zip(entry.method.genericParams, gArgs) {
            if let cExpr = gp.constraint, case .named(let cProto, _) = cExpr, case .named(let argName, _) = arg {
                if cExpr == Checker.sendableBound {
                    let required = "\(owner).\(entry.method.name)"
                    diagnostics.append(Checker.pendingSendableBound(argName, parameter: gp.name, requiredBy: required))
                    continue
                }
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
            body: rewriteBlock(baseSubst.body, env: owner == entry.owner ? ["self": owner] : [:]),
            isStatic: baseSubst.isStatic,
            attributes: baseSubst.attributes
        )
        synthesized[owner, default: []].append(specialized)
    }
}
