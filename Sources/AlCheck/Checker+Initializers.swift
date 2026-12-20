internal import AlParse

/// Initializers (`pub init(capacity: usize) { Self(storage: …, count: 0) }`).
///
/// An initializer is a static function named `init` that returns `Self`; its body evaluates to the new value,
/// usually through memberwise construction. A struct's initializers form one overload set (by argument labels,
/// arity and types), reached three ways:
/// - `Type(…)` and `Type<A>(…)` anywhere, except a memberwise construction (labels exactly the fields, in order)
///   written inside the type's own initializers and methods;
/// - `Self(…)` inside the type, with the same exception (so `Self(field: …)` in an initializer is memberwise);
/// - contextual `.(…)` where the expected type is known.
/// Once a struct declares an initializer, code outside the type can only construct it through its initializers,
/// which therefore establish its invariants (their `requires` become preconditions of every value). "Inside the
/// type" means the struct's own methods and extensions declared next to it in the module being checked: an
/// extension of an imported struct is outside. Every `Type(…)` call must match some initializer's labels.
extension Checker {
    struct InitializerTypeInfo {
        let fieldNames: [String]
        /// The type's own generic parameters, so `Self` inside it means `Type<T…>`.
        let genericParams: [TypeExpr]
        /// Each initializer's parameters: argument label (`nil` for `_`) and whether it has a default.
        var signatures: [[(label: String?, hasDefault: Bool)]] = []
        /// The type has an `append` method: `Type(sequence)` is the collection-conversion sugar.
        var isCollection = false
    }

    /// The source-level rewrites that run before type checking: `Self` resolution, intrinsic spellings,
    /// initializer calls, exact literal folding.
    static func desugarSourceForms(
        _ parsed: ModuleFile,
        target: TargetFacts,
        diagnostics: inout [CheckDiagnostic]
    ) -> (module: ModuleFile, readsTarget: Bool) {
        // Target facts first: a constant may be initialised from one.
        let (onTarget, readsTarget) = foldTargetFacts(parsed, target: target, diagnostics: &diagnostics)
        let macroExpanded = expandMacros(in: onTarget, diagnostics: &diagnostics)
        let dynamicDesugared = desugarDynamicAPIs(in: macroExpanded)
        let resolvedSelf = resolveEnclosingSelfTypes(dynamicDesugared)
        let constants = foldConstantStackCounts(checkAndQualifyConstants(resolvedSelf, diagnostics: &diagnostics))
        let spelled = canonicalizeIntrinsicSpellings(constants, diagnostics: &diagnostics)
        let (canonical, initDiagnostics) = rewriteInitializerCalls(spelled)
        diagnostics += initDiagnostics
        diagnostics += untypedSelectsInSpecs(canonical)
        return (foldLiteralExpressions(canonical, diagnostics: &diagnostics), readsTarget)
    }

    /// Resolves `Self` in method signatures and `Self(...)` / `Self.member` expressions inside every
    /// `struct`, `enum`, `actor`, and `extend` declaration to the concrete enclosing type (with its generic params).
    static func resolveEnclosingSelfTypes(_ module: ModuleFile) -> ModuleFile {
        var typeGenerics: [String: [TypeExpr]] = [:]
        var protocolNames: Set<String> = []
        for decl in module.declarations {
            switch decl {
                case .protocolDecl(let p):
                    protocolNames.insert(p.name)
                case .structDecl(let s):
                    typeGenerics[s.name] = s.genericParams.map { .named(name: $0.name, args: []) }
                case .enumDecl(let e):
                    typeGenerics[e.name] = e.genericParams.map { .named(name: $0.name, args: []) }
                case .actorDecl(let a):
                    typeGenerics[a.name] = a.genericParams.map { .named(name: $0.name, args: []) }
                default: break
            }
        }
        let decls = module.declarations.map { decl -> Decl in
            switch decl {
                case .structDecl(let s):
                    let selfTy = TypeExpr.named(name: s.name, args: typeGenerics[s.name] ?? [])
                    return .structDecl(
                        s.withMembers(
                            fields: s.fields,
                            methods: s.methods.map { resolveSelfInFunction($0, ownerName: s.name, selfType: selfTy) }
                        )
                    )
                case .enumDecl(let e):
                    let selfTy = TypeExpr.named(name: e.name, args: typeGenerics[e.name] ?? [])
                    let newMethods = e.methods.map { resolveSelfInFunction($0, ownerName: e.name, selfType: selfTy) }
                    return .enumDecl(
                        EnumDecl(
                            isPublic: e.isPublic,
                            isLinear: e.isLinear,
                            isPacked: e.isPacked,
                            name: e.name,
                            genericParams: e.genericParams,
                            rawType: e.rawType,
                            cases: e.cases,
                            methods: newMethods
                        )
                    )
                case .actorDecl(let a):
                    let selfTy = TypeExpr.named(name: a.name, args: typeGenerics[a.name] ?? [])
                    let newMethods = a.methods.map { resolveSelfInFunction($0, ownerName: a.name, selfType: selfTy) }
                    return .actorDecl(
                        ActorDecl(
                            isPublic: a.isPublic,
                            isGlobal: a.isGlobal,
                            name: a.name,
                            genericParams: a.genericParams,
                            conformances: a.conformances,
                            fields: a.fields,
                            methods: newMethods,
                            invariants: a.invariants
                        )
                    )
                case .extendDecl(let x):
                    if protocolNames.contains(x.targetTypeName) { return decl }
                    let gArgs =
                        x.genericParams.isEmpty
                        ? (typeGenerics[x.targetTypeName] ?? [])
                        : x.genericParams.map { TypeExpr.named(name: $0.name, args: []) }
                    let selfTy = TypeExpr.named(name: x.targetTypeName, args: gArgs)
                    return .extendDecl(
                        x.withMethods(
                            x.methods.map { resolveSelfInFunction($0, ownerName: x.targetTypeName, selfType: selfTy) }
                        )
                    )
                default:
                    return decl
            }
        }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: decls,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex
        )
    }

    private static func resolveSelfInFunction(
        _ fn: FunctionDecl,
        ownerName: String,
        selfType: TypeExpr
    ) -> FunctionDecl {
        let map: [String: TypeExpr] = ["Self": selfType]
        let newParams = fn.params.map { p in
            let ty = p.name == "self" ? selfType : substTypeExpr(p.type, map: map)
            return ParamDecl(
                externalLabel: p.externalLabel,
                name: p.name,
                mode: p.mode,
                type: ty,
                defaultValue: p.defaultValue,
                isGhost: p.isGhost,
                isVariadic: p.isVariadic,
                isSendable: p.isSendable
            )
        }
        let selfExprRewriter = ExprRewriter { expr in
            switch expr {
                case .ident("Self"):
                    if case .named(let n, let args) = selfType, !args.isEmpty {
                        return .genericType(name: n, args: args)
                    }
                    return .ident(ownerName)
                case .call(.ident("Self"), let gArgs, let args):
                    let effArgs: [TypeExpr] =
                        if gArgs.isEmpty, case .named(_, let sArgs) = selfType { sArgs } else { gArgs }
                    return .call(callee: .ident(ownerName), genericArgs: effArgs, args: args)
                case .cast(let inner, let ty):
                    return .cast(inner, substTypeExpr(ty, map: map))
                default:
                    return expr
            }
        }
        let newSpec = fn.spec.map { s in
            SpecBlock(
                effects: s.effects,
                requires: s.requires.map { selfExprRewriter.expr($0) },
                ensures: s.ensures.map { selfExprRewriter.expr($0) },
                invariants: s.invariants.map { selfExprRewriter.expr($0) },
                limits: s.limits.map { selfExprRewriter.expr($0) },
                proves: s.proves.map { selfExprRewriter.expr($0) }
            )
        }
        return FunctionDecl(
            visibility: fn.visibility,
            isNative: fn.isNative,
            nativeABI: fn.nativeABI,
            isAsync: fn.isAsync,
            isThrows: fn.isThrows,
            thrownType: fn.thrownType.map { substTypeExpr($0, map: map) },
            isolation: fn.isolation,
            target: fn.target,
            name: fn.name,
            genericParams: fn.genericParams,
            params: newParams,
            returnType: fn.returnType.map { substTypeExpr($0, map: map) },
            spec: newSpec,
            body: selfExprRewriter.block(fn.body)
        )
    }

    static func initializerTypes(_ module: ModuleFile) -> [String: InitializerTypeInfo] {
        var fields: [String: [String]] = [:]
        var generics: [String: [TypeExpr]] = [:]
        var inits: [String: [FunctionDecl]] = [:]
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s):
                    fields[s.name] = s.fields.map(\.name)
                    generics[s.name] = s.genericParams.map { .named(name: $0.name, args: []) }
                    inits[s.name, default: []] += s.methods.filter { $0.name == "init" }
                case .extendDecl(let x):
                    inits[x.targetTypeName, default: []] += x.methods.filter { $0.name == "init" }
                default: break
            }
        }
        var collections: Set<String> = []
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s) where s.methods.contains(where: { $0.name == "append" }):
                    collections.insert(s.name)
                case .extendDecl(let x) where x.methods.contains(where: { $0.name == "append" }):
                    collections.insert(x.targetTypeName)
                default: break
            }
        }
        var out: [String: InitializerTypeInfo] = [:]
        for (name, list) in inits where !list.isEmpty {
            guard let fieldNames = fields[name] else { continue }  // not a struct: rejected separately
            var info = InitializerTypeInfo(fieldNames: fieldNames, genericParams: generics[name] ?? [])
            info.signatures = list.map { fn in
                fn.params.map { p in
                    (
                        label: p.externalLabel == "_" ? nil : (p.externalLabel ?? p.name),
                        hasDefault: p.defaultValue != nil
                    )
                }
            }
            info.isCollection = collections.contains(name)
            out[name] = info
        }
        return out
    }

    private static func aliasTargetMap(in module: ModuleFile) -> [String: String] {
        var raw: [String: String] = [:]
        for decl in module.declarations {
            if case .typeAlias(let ta) = decl, case .named(let target, let tArgs) = ta.underlying, tArgs.isEmpty {
                raw[ta.name] = target
            }
        }
        var resolved: [String: String] = [:]
        for (alias, initial) in raw {
            var cur = initial
            var hops = 0
            while let next = raw[cur], hops < 16 {
                cur = next
                hops += 1
            }
            resolved[alias] = cur
        }
        return resolved
    }

    static func rewriteInitializerCalls(_ module: ModuleFile) -> (ModuleFile, [CheckDiagnostic]) {
        let types = initializerTypes(module)
        let aliasTargets = aliasTargetMap(in: module)
        var diagnostics = unsupportedInitializers(module)
        guard !types.isEmpty else { return (module, diagnostics) }
        let localStart = min(module.localDeclStartIndex, module.declarations.count)
        var localStructs: Set<String> = []
        for case .structDecl(let s) in module.declarations[localStart...] { localStructs.insert(s.name) }
        let found = InitializerCallDiagnostics()
        let declarations = module.declarations.enumerated()
            .map { index, decl -> Decl in
                switch decl {
                    case .structDecl(let s):
                        let rw = initializerRewriter(types: types, aliases: aliasTargets, owner: s.name, found: found)
                        let selfType = TypeExpr.named(
                            name: s.name,
                            args: s.genericParams.map { .named(name: $0.name, args: []) }
                        )
                        let methods = s.methods.map { rw.function(resolvingInitializerSelf($0, as: selfType)) }
                        return .structDecl(s.withMembers(fields: s.fields, methods: methods))
                    case .extendDecl(let x):
                        // Memberwise construction is a privilege of the struct's own module: an extension has it only
                        // when it is declared next to the struct in the module being checked.
                        let ownModule = index >= localStart && localStructs.contains(x.targetTypeName)
                        let rw = initializerRewriter(
                            types: types,
                            aliases: aliasTargets,
                            owner: ownModule ? x.targetTypeName : nil,
                            found: found
                        )
                        let selfType = TypeExpr.named(
                            name: x.targetTypeName,
                            args: types[x.targetTypeName]?.genericParams ?? []
                        )
                        return .extendDecl(
                            x.withMethods(x.methods.map { rw.function(resolvingInitializerSelf($0, as: selfType)) })
                        )
                    case .function(let f):
                        return initializerRewriter(
                            types: types,
                            aliases: aliasTargets,
                            owner: nil,
                            site: f.name,
                            found: found
                        )
                        .decl(decl)
                    case .testDecl(let t):
                        return initializerRewriter(
                            types: types,
                            aliases: aliasTargets,
                            owner: nil,
                            site: "test \(t.name)",
                            found: found
                        )
                        .decl(decl)
                    default:
                        return initializerRewriter(types: types, aliases: aliasTargets, owner: nil, found: found)
                            .decl(decl)
                }
            }
        diagnostics += found.messages.map { CheckDiagnostic(message: $0.text, functionName: $0.owner) }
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

    /// Initializers on enums and actors, declared directly or in an extension, are not supported.
    private static func unsupportedInitializers(_ module: ModuleFile) -> [CheckDiagnostic] {
        var kinds: [String: String] = [:]
        for decl in module.declarations {
            if case .enumDecl(let e) = decl { kinds[e.name] = "enums" }
            if case .actorDecl(let a) = decl { kinds[a.name] = "actors" }
        }
        var out: [CheckDiagnostic] = []
        for decl in module.declarations {
            let owner: String?
            let methods: [FunctionDecl]
            switch decl {
                case .enumDecl(let e): (owner, methods) = (e.name, e.methods)
                case .actorDecl(let a): (owner, methods) = (a.name, a.methods)
                case .extendDecl(let x): (owner, methods) = (x.targetTypeName, x.methods)
                default: (owner, methods) = (nil, [])
            }
            guard let owner, let kind = kinds[owner], methods.contains(where: { $0.name == "init" }) else { continue }
            out.append(CheckDiagnostic(message: "initializers are not supported on \(kind)", functionName: owner))
        }
        return out
    }

    /// Whether an initializer accepts these argument labels, in order (parameters with defaults may be omitted).
    private static func initializerAccepts(_ signature: [(label: String?, hasDefault: Bool)], labels: [String?]) -> Bool
    {
        var next = 0
        for param in signature {
            if next < labels.count, labels[next] == param.label {
                next += 1
            } else if !param.hasDefault {
                return false
            }
        }
        return next == labels.count
    }

    private static func initializerRewriter(
        types: [String: InitializerTypeInfo],
        aliases: [String: String],
        owner: String?,
        site: String? = nil,
        found: InitializerCallDiagnostics
    ) -> ExprRewriter {
        ExprRewriter { expr in
            guard case .call(.ident(let callee), let explicitArgs, let args) = expr else { return expr }
            let rawName = callee == "Self" ? (owner ?? callee) : callee
            let typeName = aliases[rawName] ?? rawName
            guard let info = types[typeName] else { return expr }
            // `Self` inside a generic type is the type applied to its own parameters.
            let gArgs = callee == "Self" ? info.genericParams : explicitArgs
            let isMemberwise =
                args.count == info.fieldNames.count && zip(args, info.fieldNames).allSatisfy { $0.label == $1 }
            if isMemberwise, owner == typeName {
                return .call(callee: .ident(typeName), genericArgs: gArgs, args: args)
            }
            let labels = args.map(\.label)
            let matches = info.signatures.contains { initializerAccepts($0, labels: labels) }
            // `Array(sequence)`, `String(bytes)`: the collection-conversion sugar, lowered later to an empty value
            // plus appends. It cannot be a memberwise construction (the argument count differs from the fields).
            if !matches, info.isCollection, args.count == 1, labels[0] == nil, explicitArgs.isEmpty,
                info.fieldNames.count != 1
            {
                return expr
            }
            if !matches {
                let shown = labels.map { "\($0 ?? "_"):" }.joined()
                found.messages.append(
                    (
                        site ?? owner,
                        isMemberwise
                            ? "cannot construct '\(typeName)' memberwise outside the type: it declares initializers; call one of them"
                            : "'\(typeName)' has no initializer 'init(\(shown))'"
                    )
                )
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
        ctx.constructorName(typeName, labels: args.map(\.label))
    }
}

private final class InitializerCallDiagnostics {
    var messages: [(owner: String?, text: String)] = []
}
