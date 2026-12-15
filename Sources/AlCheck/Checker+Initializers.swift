internal import AlParse

/// Initializers (`pub init(capacity: usize) { Self(storage: …, count: 0) }`).
///
/// An initializer is a static function named `init` that returns `Self`; its body evaluates to the new value,
/// usually through memberwise construction. A type's initializers form one overload set (by argument labels,
/// arity and types), reached three ways:
/// - `Type(…)` and `Type<A>(…)` anywhere, except a memberwise construction (labels exactly the fields, in order)
///   written inside the type's own initializers and methods;
/// - `Self(…)` inside the type, with the same exception (so `Self(field: …)` in an initializer is memberwise);
/// - contextual `.(…)` where the expected type is known.
/// Once a type declares an initializer, code outside the type can only construct it through its initializers,
/// which therefore establish its invariants (their `requires` become preconditions of every value).
extension Checker {
    struct InitializerTypeInfo {
        let fieldNames: [String]
        /// The type's own generic parameters, so `Self` inside it means `Type<T…>`.
        let genericParams: [TypeExpr]
    }

    static func initializerTypes(_ module: ModuleFile) -> [String: InitializerTypeInfo] {
        var fields: [String: [String]] = [:]
        var generics: [String: [TypeExpr]] = [:]
        var withInit: Set<String> = []
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s):
                    fields[s.name] = s.fields.map(\.name)
                    generics[s.name] = s.genericParams.map { .named(name: $0.name, args: []) }
                    if s.methods.contains(where: { $0.name == "init" }) { withInit.insert(s.name) }
                case .extendDecl(let x) where x.methods.contains(where: { $0.name == "init" }):
                    withInit.insert(x.targetTypeName)
                default: break
            }
        }
        var out: [String: InitializerTypeInfo] = [:]
        for name in withInit {
            out[name] = InitializerTypeInfo(fieldNames: fields[name] ?? [], genericParams: generics[name] ?? [])
        }
        return out
    }

    static func rewriteInitializerCalls(_ module: ModuleFile) -> (ModuleFile, [CheckDiagnostic]) {
        let types = initializerTypes(module)
        var diagnostics: [CheckDiagnostic] = []
        for decl in module.declarations {
            if case .actorDecl(let a) = decl, a.methods.contains(where: { $0.name == "init" }) {
                diagnostics.append(
                    CheckDiagnostic(message: "initializers are not supported on actors", functionName: a.name)
                )
            }
            if case .enumDecl(let e) = decl, e.methods.contains(where: { $0.name == "init" }) {
                diagnostics.append(
                    CheckDiagnostic(message: "initializers are not supported on enums", functionName: e.name)
                )
            }
        }
        guard !types.isEmpty else { return (module, diagnostics) }
        let declarations = module.declarations.map { decl -> Decl in
            switch decl {
                case .structDecl(let s):
                    let rw = initializerRewriter(types: types, owner: s.name)
                    let selfType = TypeExpr.named(
                        name: s.name,
                        args: s.genericParams.map { .named(name: $0.name, args: []) }
                    )
                    let methods = s.methods.map { rw.function(resolvingInitializerSelf($0, as: selfType)) }
                    return .structDecl(s.withMembers(fields: s.fields, methods: methods))
                case .extendDecl(let x):
                    let rw = initializerRewriter(types: types, owner: x.targetTypeName)
                    let selfType = TypeExpr.named(
                        name: x.targetTypeName,
                        args: types[x.targetTypeName]?.genericParams ?? []
                    )
                    return .extendDecl(
                        x.withMethods(x.methods.map { rw.function(resolvingInitializerSelf($0, as: selfType)) })
                    )
                default:
                    return initializerRewriter(types: types, owner: nil).decl(decl)
            }
        }
        let rewritten = ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: declarations,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex
        )
        return (rewritten, diagnostics)
    }

    private static func initializerRewriter(types: [String: InitializerTypeInfo], owner: String?) -> ExprRewriter {
        ExprRewriter { expr in
            guard case .call(.ident(let callee), let explicitArgs, let args) = expr else { return expr }
            let typeName = callee == "Self" ? (owner ?? callee) : callee
            guard let info = types[typeName] else { return expr }
            // `Self` inside a generic type is the type applied to its own parameters.
            let gArgs = callee == "Self" ? info.genericParams : explicitArgs
            let isMemberwise =
                args.count == info.fieldNames.count && zip(args, info.fieldNames).allSatisfy { $0.label == $1 }
            if isMemberwise, owner == typeName {
                return .call(callee: .ident(typeName), genericArgs: gArgs, args: args)
            }
            let base: Expr = gArgs.isEmpty ? .ident(typeName) : .genericType(name: typeName, args: gArgs)
            return .call(callee: .member(base: base, name: "init"), genericArgs: [], args: args)
        }
    }

    /// An initializer's `Self` return type is the type it belongs to.
    private static func resolvingInitializerSelf(_ fn: FunctionDecl, as selfType: TypeExpr) -> FunctionDecl {
        guard fn.name == "init", fn.returnType == .named(name: "Self", args: []) else { return fn }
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
            params: fn.params,
            returnType: selfType,
            spec: fn.spec,
            body: fn.body
        )
    }

    /// The initializer a contextual `.(…)` call selects: the overload whose argument labels match, named as
    /// `normalizeOverloadsAndDefaults` names it; `nil` when the type has no matching initializer.
    static func contextualInitializerName(typeName: String, args: [CallArg], ctx: SugarRewriteContext) -> String? {
        if ctx.hasMethod(typeName, "init") { return "init" }
        let labels = args.map { $0.label ?? "x" }.joined(separator: "_")
        let mangled = "init__ov\(args.count)_\(labels)"
        return ctx.hasMethod(typeName, mangled) ? mangled : nil
    }
}
