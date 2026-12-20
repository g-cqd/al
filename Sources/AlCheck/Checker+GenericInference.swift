internal import AlParse

/// Generic arguments that the call site leaves implicit.
///
/// - `some P` in parameter position (Swift's SE-0341) becomes an anonymous generic parameter constrained to `P`.
/// - A call to a generic function without `<…>` gets its generic arguments from the arguments whose parameter type
///   is exactly a generic parameter, when the argument's type is evident from the source: an explicitly typed
///   parameter or binding, a memberwise or initializer call `Type(…)`, or a cast. Anything else keeps requiring
///   explicit arguments. A wrong guess cannot be unsound: the specialized call is type-checked like any other.
extension Checker {
    static func normalizeOpaqueParameters(_ module: ModuleFile) -> ModuleFile {
        let declarations = module.declarations.map { decl -> Decl in
            switch decl {
                case .function(let fn): return .function(opaqueParametersToGenerics(fn))
                case .structDecl(let s):
                    return .structDecl(
                        s.withMembers(fields: s.fields, methods: s.methods.map(opaqueParametersToGenerics))
                    )
                case .actorDecl(let a):
                    return .actorDecl(
                        a.withMembers(fields: a.fields, methods: a.methods.map(opaqueParametersToGenerics))
                    )
                case .enumDecl(let e): return .enumDecl(e.withMethods(e.methods.map(opaqueParametersToGenerics)))
                case .extendDecl(let x): return .extendDecl(x.withMethods(x.methods.map(opaqueParametersToGenerics)))
                default: return decl
            }
        }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: declarations,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex,
            isTrustedStdlib: module.isTrustedStdlib
        )
    }

    /// `some P` / `some P<Arg>` parameters of one function become anonymous generic parameters constrained to `P` / `P<Arg>`.
    private static func opaqueParametersToGenerics(_ fn: FunctionDecl) -> FunctionDecl {
        do {
            var generics = fn.genericParams
            let params = fn.params.map { p -> ParamDecl in
                guard case .named(let name, let args) = p.type, name.hasPrefix("__al_some_") else {
                    return p
                }
                let fresh = "__Opaque\(generics.count)"
                let proto = String(name.dropFirst("__al_some_".count))
                generics.append(
                    GenericParam(isComptime: false, name: fresh, constraint: .named(name: proto, args: args))
                )
                return ParamDecl(
                    externalLabel: p.externalLabel,
                    name: p.name,
                    mode: p.mode,
                    type: .named(name: fresh, args: []),
                    defaultValue: p.defaultValue,
                    isGhost: p.isGhost,
                    isVariadic: p.isVariadic,
                    isSendable: p.isSendable
                )
            }
            guard generics.count != fn.genericParams.count else { return fn }
            return fn.with(genericParams: generics, params: params, body: fn.body)
        }
    }

    static func inferGenericCallArguments(_ module: ModuleFile) -> ModuleFile {
        let context = collectGenericInferenceContext(module)
        guard !context.templates.isEmpty else { return module }
        let inference = GenericCallInference(
            templates: context.templates,
            typeNames: context.typeNames,
            fnReturnTypes: context.fnReturnTypes,
            fieldTypes: context.fieldTypes
        )
        let declarations = module.declarations.map { decl -> Decl in
            switch decl {
                case .function(let fn): return .function(inference.function(fn, selfType: nil))
                case .structDecl(let s):
                    return .structDecl(
                        s.withMembers(
                            fields: s.fields,
                            methods: s.methods.map { inference.function($0, selfType: s.name) }
                        )
                    )
                case .extendDecl(let x):
                    return .extendDecl(
                        x.withMethods(x.methods.map { inference.function($0, selfType: x.targetTypeName) })
                    )
                case .actorDecl(let a):
                    return .actorDecl(
                        a.withMembers(
                            fields: a.fields,
                            methods: a.methods.map { inference.function($0, selfType: a.name) }
                        )
                    )
                case .enumDecl(let e):
                    return .enumDecl(e.withMethods(e.methods.map { inference.function($0, selfType: e.name) }))
                case .testDecl(let t):
                    return .testDecl(t.withBody(inference.block(t.body, env: [:]), paramCases: t.paramCases))
                case .suiteDecl(let s):
                    return .suiteDecl(
                        SuiteDecl(
                            name: s.name,
                            isSerialized: s.isSerialized,
                            tests: s.tests.map {
                                $0.withBody(inference.block($0.body, env: [:]), paramCases: $0.paramCases)
                            }
                        )
                    )
                default: return decl
            }
        }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: declarations,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex,
            isTrustedStdlib: module.isTrustedStdlib
        )
    }

    private struct GenericInferenceContext {
        var templates: [String: FunctionDecl] = [:]
        var typeNames: Set<String> = []
        var fnReturnTypes: [String: TypeExpr] = [:]
        var fieldTypes: [String: [String: TypeExpr]] = [:]
    }

    private static func collectGenericInferenceContext(_ module: ModuleFile) -> GenericInferenceContext {
        var ctx = GenericInferenceContext()
        for decl in module.declarations {
            switch decl {
                case .function(let fn):
                    if !fn.genericParams.isEmpty { ctx.templates[fn.name] = fn }
                    if let rt = fn.returnType { ctx.fnReturnTypes[fn.name] = rt }
                case .structDecl(let s):
                    ctx.typeNames.insert(s.name)
                    ctx.fieldTypes[s.name] = Dictionary(uniqueKeysWithValues: s.fields.map { ($0.name, $0.type) })
                    for m in s.methods {
                        if let rt = m.returnType { ctx.fnReturnTypes["\(s.name).\(m.name)"] = rt }
                    }
                case .enumDecl(let e):
                    ctx.typeNames.insert(e.name)
                    for m in e.methods {
                        if let rt = m.returnType { ctx.fnReturnTypes["\(e.name).\(m.name)"] = rt }
                    }
                case .actorDecl(let a):
                    ctx.typeNames.insert(a.name)
                    for m in a.methods {
                        if let rt = m.returnType { ctx.fnReturnTypes["\(a.name).\(m.name)"] = rt }
                    }
                default: break
            }
        }
        return ctx
    }
}

private struct GenericCallInference {
    let templates: [String: FunctionDecl]
    let typeNames: Set<String>
    let fnReturnTypes: [String: TypeExpr]
    let fieldTypes: [String: [String: TypeExpr]]

    func function(_ fn: FunctionDecl, selfType: String?) -> FunctionDecl {
        var env: [String: TypeExpr] = [:]
        for p in fn.params {
            if p.name == "self", let selfType {
                env["self"] = .named(name: selfType, args: [])
            } else {
                env[p.name] = p.type
            }
        }
        return fn.with(genericParams: fn.genericParams, params: fn.params, body: block(fn.body, env: env))
    }

    /// Statements in order, so a binding's declared type is known to the statements after it.
    func block(_ b: BlockExpr, env outer: [String: TypeExpr]) -> BlockExpr {
        var env = outer
        var statements: [Stmt] = []
        for stmt in b.statements {
            let rwStmt = rewriter(env).stmt(stmt)
            statements.append(rwStmt)
            switch rwStmt {
                case .letBind(let n, let t?, _), .varBind(let n, let t?, _), .ghostBind(let n, let t?, _): env[n] = t
                case .letBind(let n, nil, let v), .varBind(let n, nil, let v):
                    if let t = evidentType(v, env: env) { env[n] = t }
                default: break
            }
        }
        return BlockExpr(
            statements: statements,
            trailingExpr: b.trailingExpr.map(rewriter(env).expr),
            isUnsafe: b.isUnsafe
        )
    }

    private func rewriter(_ env: [String: TypeExpr]) -> ExprRewriter {
        ExprRewriter { expr in
            guard case .call(.ident(let name), let gArgs, let args) = expr, gArgs.isEmpty,
                let template = templates[name], let inferred = infer(template, args: args, env: env)
            else { return expr }
            return .call(callee: .ident(name), genericArgs: inferred, args: args)
        }
    }

    private func infer(_ template: FunctionDecl, args: [CallArg], env: [String: TypeExpr]) -> [TypeExpr]? {
        let params = template.params.filter { $0.name != "self" }
        var bindings: [String: TypeExpr] = [:]
        let gpNames = Set(template.genericParams.map(\.name))
        for (idx, param) in params.enumerated() where idx < args.count {
            if let argTy = evidentType(args[idx].value, env: env) {
                unifyPattern(param.type, with: argTy, gpNames: gpNames, into: &bindings)
            }
        }
        var result: [TypeExpr] = []
        for gp in template.genericParams {
            guard let bound = bindings[gp.name] else { return nil }
            result.append(bound)
        }
        return result
    }

    private func unifyPattern(
        _ pattern: TypeExpr,
        with concrete: TypeExpr,
        gpNames: Set<String>,
        into bindings: inout [String: TypeExpr]
    ) {
        switch (pattern, concrete) {
            case (.named(let n, let pArgs), _) where pArgs.isEmpty && gpNames.contains(n):
                if bindings[n] == nil { bindings[n] = concrete }
            case (.tuple(let pElems), .tuple(let cElems)) where pElems.count == cElems.count:
                for (p, c) in zip(pElems, cElems) {
                    unifyPattern(p.type, with: c.type, gpNames: gpNames, into: &bindings)
                }
            case (.named(let pn, let pArgs), .named(let cn, let cArgs)) where pn == cn && pArgs.count == cArgs.count:
                for (p, c) in zip(pArgs, cArgs) {
                    unifyPattern(p, with: c, gpNames: gpNames, into: &bindings)
                }
            case (.optional(let pi), .optional(let ci)):
                unifyPattern(pi, with: ci, gpNames: gpNames, into: &bindings)
            default:
                break
        }
    }

    private func evidentType(_ expr: Expr, env: [String: TypeExpr]) -> TypeExpr? {
        switch expr {
            case .ident(let n): return env[n]
            case .call(.ident(let t), let gArgs, _) where typeNames.contains(t):
                return .named(name: t, args: gArgs)
            case .call(.ident(let fnName), let gArgs, _):
                if let template = templates[fnName], !gArgs.isEmpty, let rt = template.returnType {
                    let map = Dictionary(uniqueKeysWithValues: zip(template.genericParams.map(\.name), gArgs))
                    return Checker.substTypeExpr(rt, map: map)
                }
                return fnReturnTypes[fnName]
            case .call(.member(.ident(let base), let method), _, _):
                if typeNames.contains(base), let rt = fnReturnTypes["\(base).\(method)"] { return rt }
                if let bt = env[base], case .named(let owner, _) = bt {
                    return fnReturnTypes["\(owner).\(method)"]
                }
                return nil
            case .member(let base, let field):
                if let bt = evidentType(base, env: env), case .named(let owner, _) = bt {
                    return fieldTypes[owner]?[field] ?? fnReturnTypes["\(owner).__get_\(field)"]
                }
                return nil
            case .cast(_, let t): return t
            case .boolLit: return .named(name: "bool", args: [])
            case .intLit: return .named(name: "u64", args: [])
            case .tupleLit(let elems):
                let resolved = elems.compactMap { el -> TupleTypeElement? in
                    guard let t = evidentType(el.value, env: env) else { return nil }
                    return TupleTypeElement(label: el.label, type: t)
                }
                return resolved.count == elems.count ? .tuple(resolved) : nil
            case .moveExpr(let inner), .mutExpr(let inner): return evidentType(inner, env: env)
            default: return nil
        }
    }
}
