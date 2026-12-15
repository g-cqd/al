internal import AlParse

/// First-class tagged optional desugaring (`T?` -> synthesized `__AlOpt_<T>` enum `{ case none; case some(T) }`,
/// `nil`, implicit `T -> T?` lifting, short-circuiting `??`, and `== nil` / `!= nil`).
extension Checker {
    struct OptionalRewriteTables {
        var optEnumsByName: [String: TypeExpr] = [:]
        var fnRetOpt: [String: String] = [:]
        var fnParamOpts: [String: [String?]] = [:]
        var structFieldOpts: [String: [(name: String, optName: String?)]] = [:]
        var counter: Int = 0

        mutating func freshCoal() -> String {
            counter += 1
            return "__al_coal_\(counter)"
        }
    }

    /// Runs refinement normalization, protocol/overload normalization, generic specialization,
    /// and tagged-optional desugaring, returning the fully normalized module + specialized decls.
    static func normalizeAndSpecializeModule(
        _ rawModule: ModuleFile,
        diagnostics: inout [CheckDiagnostic]
    ) -> (module: ModuleFile, structs: [StructDecl], functions: [FunctionDecl]) {
        diagnostics += DeclarationSafety.checkTypeAliasTargets(rawModule)
        let refNormalized = normalizeTypeAliasesAndRefinements(rawModule, diagnostics: &diagnostics)
        let protoNormalized = normalizeProtocolsAndGenericMethods(refNormalized, diagnostics: &diagnostics)
        let overloaded = normalizeOverloadsAndDefaults(protoNormalized)
        var specializedStructs = collectSpecializedStructs(from: overloaded)
        var preMeta = ModuleMetadata()
        for decl in overloaded.declarations {
            if case .enumDecl(let e) = decl { preMeta.enumNames.insert(e.name) }
        }
        for decl in overloaded.declarations { collectDeclarationMetadata(decl, into: &preMeta) }
        registerBuiltInConformances(into: &preMeta.typeConformances)
        applyConditionalExtensions(
            module: overloaded,
            specializedStructs: &specializedStructs,
            typeConformances: &preMeta.typeConformances
        )
        var specializedFunctions = collectSpecializedFunctions(
            from: overloaded,
            typeConformances: preMeta.typeConformances,
            diagnostics: &diagnostics
        )
        validateLinearContainerSpecializations(
            in: overloaded,
            specializedStructs: specializedStructs,
            diagnostics: &diagnostics
        )
        let module = normalizeOptionals(
            overloaded,
            specializedStructs: &specializedStructs,
            specializedFunctions: &specializedFunctions,
            diagnostics: &diagnostics
        )
        return (module, specializedStructs, specializedFunctions)
    }

    private static func isLinearInnerType(_ ty: TypeExpr, linearTypes: Set<String>) -> Bool {
        switch ty {
            case .linear: return true
            case .named(let n, let args):
                if linearTypes.contains(n) { return true }
                if !args.isEmpty, let spec = specializedStructName(n, args: args), linearTypes.contains(spec) {
                    return true
                }
                return false
            case .secret(let i), .untrusted(let i), .optional(let i):
                return isLinearInnerType(i, linearTypes: linearTypes)
            default:
                return false
        }
    }

    static func normalizeOptionals(
        _ module: ModuleFile,
        specializedStructs: inout [StructDecl],
        specializedFunctions: inout [FunctionDecl],
        diagnostics: inout [CheckDiagnostic]
    ) -> ModuleFile {
        var linearTypes: Set<String> = []
        for d in module.declarations {
            switch d {
                case .structDecl(let s) where s.isLinear: linearTypes.insert(s.name)
                case .enumDecl(let e) where e.isLinear: linearTypes.insert(e.name)
                default: break
            }
        }
        for s in specializedStructs where s.isLinear { linearTypes.insert(s.name) }

        var synthesized: [String: TypeExpr] = [:]
        var decls = module.declarations.map {
            rewriteDeclOptionalTypes($0, into: &synthesized)
        }
        specializedStructs = specializedStructs.map {
            rewriteStructOptionalTypes($0, into: &synthesized)
        }
        specializedFunctions = specializedFunctions.map {
            rewriteFnOptionalTypes($0, genericParams: $0.genericParams, into: &synthesized)
        }
        guard !synthesized.isEmpty else { return module }

        // Append canonical tagged `EnumDecl` for every distinct optional inner type.
        // Reject `T?` on linear types (would allow double-free / silent leak via non-linear copy).
        var existingEnums: Set<String> = []
        for d in decls {
            if case .enumDecl(let e) = d { existingEnums.insert(e.name) }
        }
        for name in synthesized.keys.sorted() where !existingEnums.contains(name) {
            guard let inner = synthesized[name] else { continue }
            let innerLinear = isLinearInnerType(inner, linearTypes: linearTypes)
            if innerLinear {
                diagnostics.append(
                    CheckDiagnostic(
                        message:
                            "optional type '\(inner)?' cannot wrap linear type '\(inner)' (would allow double-free or leak); use an explicit 'linear enum' instead",
                        functionName: module.name.joined(separator: ".")
                    )
                )
            }
            let enumDecl = EnumDecl(
                isPublic: true,
                isLinear: innerLinear,
                isPacked: false,
                name: name,
                genericParams: [],
                rawType: nil,
                cases: [
                    EnumCaseDecl(name: "none", payload: [], rawValue: nil),
                    EnumCaseDecl(
                        name: "some",
                        payload: [EnumPayloadField(label: nil, type: inner)],
                        rawValue: nil
                    )
                ],
                methods: []
            )
            decls.append(.enumDecl(enumDecl))
        }

        // Build lookup tables for expression-level `nil` / lifting / `??` / `== nil` rewriting.
        var tables = OptionalRewriteTables(optEnumsByName: synthesized)
        collectOptionalSignatures(
            decls: decls,
            specializedStructs: specializedStructs,
            specializedFunctions: specializedFunctions,
            into: &tables
        )

        decls = decls.map { rewriteDeclOptionalBodies($0, tables: &tables) }
        specializedStructs = specializedStructs.map { rewriteStructOptionalBodies($0, tables: &tables) }
        specializedFunctions = specializedFunctions.map {
            rewriteFnOptionalBody($0, enclosing: nil, tables: &tables)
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

    static func mangleOptionalType(_ inner: TypeExpr) -> String {
        switch inner {
            case .named(let n, let args):
                return args.isEmpty ? n : "\(n)_\(args.map(mangleOptionalType).joined(separator: "_"))"
            case .optional(let sub): return "Opt_\(mangleOptionalType(sub))"
            case .secret(let sub): return "secret_\(mangleOptionalType(sub))"
            case .untrusted(let sub): return "untrusted_\(mangleOptionalType(sub))"
            case .linear(let sub): return "linear_\(mangleOptionalType(sub))"
            case .fnType: return "Fn"
            case .comptimeFun: return "ComptimeFn"
            case .intConstant(let v): return "C\(v)"
        }
    }

    private static func containsUnresolvedGeneric(_ ty: TypeExpr, genericSet: Set<String>) -> Bool {
        guard !genericSet.isEmpty else { return false }
        switch ty {
            case .named(let n, let args):
                return genericSet.contains(n) || args.contains { containsUnresolvedGeneric($0, genericSet: genericSet) }
            case .optional(let i), .secret(let i), .untrusted(let i), .linear(let i):
                return containsUnresolvedGeneric(i, genericSet: genericSet)
            case .fnType(_, _, _, let ps, let r):
                return ps.contains { containsUnresolvedGeneric($0, genericSet: genericSet) }
                    || containsUnresolvedGeneric(r, genericSet: genericSet)
            case .comptimeFun, .intConstant:
                return false
        }
    }

    private static func rewriteOptTypeExpr(
        _ ty: TypeExpr,
        genericSet: Set<String>,
        into synthesized: inout [String: TypeExpr]
    ) -> TypeExpr {
        switch ty {
            case .optional(let rawInner):
                let inner = rewriteOptTypeExpr(rawInner, genericSet: genericSet, into: &synthesized)
                if containsUnresolvedGeneric(inner, genericSet: genericSet) {
                    return .optional(inner)
                }
                let enumName = "__AlOpt_\(mangleOptionalType(inner))"
                synthesized[enumName] = inner
                return .named(name: enumName, args: [])
            case .named(let n, let args):
                return .named(
                    name: n,
                    args: args.map { rewriteOptTypeExpr($0, genericSet: genericSet, into: &synthesized) }
                )
            case .secret(let i):
                return .secret(rewriteOptTypeExpr(i, genericSet: genericSet, into: &synthesized))
            case .untrusted(let i):
                return .untrusted(rewriteOptTypeExpr(i, genericSet: genericSet, into: &synthesized))
            case .linear(let i):
                return .linear(rewriteOptTypeExpr(i, genericSet: genericSet, into: &synthesized))
            case .fnType(let iso, let a, let th, let ps, let r):
                return .fnType(
                    isolation: iso,
                    isAsync: a,
                    isThrows: th,
                    params: ps.map { rewriteOptTypeExpr($0, genericSet: genericSet, into: &synthesized) },
                    result: rewriteOptTypeExpr(r, genericSet: genericSet, into: &synthesized)
                )
            case .comptimeFun, .intConstant:
                return ty
        }
    }

    private static func rewriteTestOptionalTypes(_ t: TestDecl, into synthesized: inout [String: TypeExpr]) -> TestDecl
    {
        TestDecl(
            name: t.name,
            isSerialized: t.isSerialized,
            isAsync: t.isAsync,
            isThrows: t.isThrows,
            paramName: t.paramName,
            paramCases: t.paramCases,
            body: rewriteBlockOptionalTypes(t.body, genericSet: [], into: &synthesized)
        )
    }

    private static func rewriteDeclOptionalTypes(_ decl: Decl, into synthesized: inout [String: TypeExpr]) -> Decl {
        switch decl {
            case .function(let fn):
                return .function(rewriteFnOptionalTypes(fn, genericParams: fn.genericParams, into: &synthesized))
            case .structDecl(let s):
                return .structDecl(rewriteStructOptionalTypes(s, into: &synthesized))
            case .enumDecl(let e):
                let gSet = Set(e.genericParams.map(\.name))
                return .enumDecl(
                    EnumDecl(
                        isPublic: e.isPublic,
                        isLinear: e.isLinear,
                        isPacked: e.isPacked,
                        name: e.name,
                        genericParams: e.genericParams,
                        rawType: e.rawType,
                        cases: e.cases.map { c in
                            EnumCaseDecl(
                                name: c.name,
                                payload: c.payload.map {
                                    EnumPayloadField(
                                        label: $0.label,
                                        type: rewriteOptTypeExpr($0.type, genericSet: gSet, into: &synthesized)
                                    )
                                },
                                rawValue: c.rawValue
                            )
                        },
                        methods: e.methods.map {
                            rewriteFnOptionalTypes(
                                $0,
                                genericParams: e.genericParams + $0.genericParams,
                                into: &synthesized
                            )
                        }
                    )
                )
            case .extendDecl(let ext):
                return .extendDecl(
                    ExtendDecl(
                        targetTypeName: ext.targetTypeName,
                        genericParams: ext.genericParams,
                        isolation: ext.isolation,
                        conformances: ext.conformances,
                        whereConstraints: ext.whereConstraints,
                        methods: ext.methods.map {
                            rewriteFnOptionalTypes(
                                $0,
                                genericParams: ext.genericParams + $0.genericParams,
                                into: &synthesized
                            )
                        }
                    )
                )
            case .testDecl(let t):
                return .testDecl(rewriteTestOptionalTypes(t, into: &synthesized))
            case .suiteDecl(let suite):
                return .suiteDecl(
                    SuiteDecl(
                        name: suite.name,
                        isSerialized: suite.isSerialized,
                        tests: suite.tests.map { rewriteTestOptionalTypes($0, into: &synthesized) }
                    )
                )
            default:
                return decl
        }
    }

    private static func rewriteStructOptionalTypes(
        _ s: StructDecl,
        into synthesized: inout [String: TypeExpr]
    ) -> StructDecl {
        let gSet = Set(s.genericParams.map(\.name))
        return StructDecl(
            visibility: s.visibility,
            isLinear: s.isLinear,
            isPacked: s.isPacked,
            isObservable: s.isObservable,
            isLocal: s.isLocal,
            isImportedSpecialization: s.isImportedSpecialization,
            isolation: s.isolation,
            name: s.name,
            genericParams: s.genericParams,
            conformances: s.conformances,
            typeAliases: s.typeAliases.mapValues { rewriteOptTypeExpr($0, genericSet: gSet, into: &synthesized) },
            fields: s.fields.map {
                FieldDecl(
                    visibility: $0.visibility,
                    isMutable: $0.isMutable,
                    name: $0.name,
                    type: rewriteOptTypeExpr($0.type, genericSet: gSet, into: &synthesized),
                    defaultValue: $0.defaultValue
                )
            },
            methods: s.methods.map {
                rewriteFnOptionalTypes($0, genericParams: s.genericParams + $0.genericParams, into: &synthesized)
            }
        )
    }

    private static func rewriteFnOptionalTypes(
        _ fn: FunctionDecl,
        genericParams: [GenericParam],
        into synthesized: inout [String: TypeExpr]
    ) -> FunctionDecl {
        let gSet = Set(genericParams.map(\.name))
        return FunctionDecl(
            visibility: fn.visibility,
            isNative: fn.isNative,
            nativeABI: fn.nativeABI,
            isAsync: fn.isAsync,
            isThrows: fn.isThrows,
            thrownType: fn.thrownType.map { rewriteOptTypeExpr($0, genericSet: gSet, into: &synthesized) },
            isolation: fn.isolation,
            target: fn.target,
            name: fn.name,
            genericParams: fn.genericParams,
            params: fn.params.map {
                ParamDecl(
                    externalLabel: $0.externalLabel,
                    name: $0.name,
                    mode: $0.mode,
                    type: rewriteOptTypeExpr($0.type, genericSet: gSet, into: &synthesized),
                    defaultValue: $0.defaultValue,
                    isGhost: $0.isGhost,
                    isVariadic: $0.isVariadic
                )
            },
            returnType: fn.returnType.map { rewriteOptTypeExpr($0, genericSet: gSet, into: &synthesized) },
            spec: fn.spec,
            body: rewriteBlockOptionalTypes(fn.body, genericSet: gSet, into: &synthesized)
        )
    }

    private static func rewriteBlockOptionalTypes(
        _ block: BlockExpr,
        genericSet: Set<String>,
        into synthesized: inout [String: TypeExpr]
    ) -> BlockExpr {
        let stmts = block.statements.map { stmt -> Stmt in
            switch stmt {
                case .letBind(let n, let ty, let v):
                    return .letBind(
                        name: n,
                        type: ty.map { rewriteOptTypeExpr($0, genericSet: genericSet, into: &synthesized) },
                        value: rewriteExprOptionalTypes(v, genericSet: genericSet, into: &synthesized)
                    )
                case .varBind(let n, let ty, let v):
                    return .varBind(
                        name: n,
                        type: ty.map { rewriteOptTypeExpr($0, genericSet: genericSet, into: &synthesized) },
                        value: rewriteExprOptionalTypes(v, genericSet: genericSet, into: &synthesized)
                    )
                case .forRange(let l):
                    return .forRange(
                        ForRangeStmt(
                            binding: l.binding,
                            start: l.start,
                            end: l.end,
                            inclusive: l.inclusive,
                            invariant: l.invariant,
                            limit: l.limit,
                            body: rewriteBlockOptionalTypes(l.body, genericSet: genericSet, into: &synthesized)
                        )
                    )
                case .forCond(let l):
                    return .forCond(
                        ForCondStmt(
                            cond: l.cond,
                            invariant: l.invariant,
                            limit: l.limit,
                            body: rewriteBlockOptionalTypes(l.body, genericSet: genericSet, into: &synthesized)
                        )
                    )
                case .forIn(let l):
                    return .forIn(
                        ForInStmt(
                            binding: l.binding,
                            collection: l.collection,
                            invariant: l.invariant,
                            limit: l.limit,
                            body: rewriteBlockOptionalTypes(l.body, genericSet: genericSet, into: &synthesized)
                        )
                    )
                case .expr(let e):
                    return .expr(rewriteExprOptionalTypes(e, genericSet: genericSet, into: &synthesized))
                case .returnStmt(let e?):
                    return .returnStmt(rewriteExprOptionalTypes(e, genericSet: genericSet, into: &synthesized))
                default:
                    return stmt
            }
        }
        let trail = block.trailingExpr.map {
            rewriteExprOptionalTypes($0, genericSet: genericSet, into: &synthesized)
        }
        return BlockExpr(statements: stmts, trailingExpr: trail, isUnsafe: block.isUnsafe)
    }

    private static func rewriteExprOptionalTypes(
        _ expr: Expr,
        genericSet: Set<String>,
        into synthesized: inout [String: TypeExpr]
    ) -> Expr {
        switch expr {
            case .cast(let inner, let ty):
                return .cast(
                    rewriteExprOptionalTypes(inner, genericSet: genericSet, into: &synthesized),
                    rewriteOptTypeExpr(ty, genericSet: genericSet, into: &synthesized)
                )
            case .ifExpr(let c, let t, let e):
                return .ifExpr(
                    cond: rewriteExprOptionalTypes(c, genericSet: genericSet, into: &synthesized),
                    thenBranch: rewriteBlockOptionalTypes(t, genericSet: genericSet, into: &synthesized),
                    elseBranch: e.map { rewriteBlockOptionalTypes($0, genericSet: genericSet, into: &synthesized) }
                )
            case .switchExpr(let s, let arms):
                return .switchExpr(
                    subject: rewriteExprOptionalTypes(s, genericSet: genericSet, into: &synthesized),
                    arms: arms.map {
                        SwitchArm(
                            patterns: $0.patterns,
                            guardExpr: $0.guardExpr,
                            isDefault: $0.isDefault,
                            body: rewriteBlockOptionalTypes($0.body, genericSet: genericSet, into: &synthesized)
                        )
                    }
                )
            case .block(let b):
                return .block(rewriteBlockOptionalTypes(b, genericSet: genericSet, into: &synthesized))
            default:
                return expr
        }
    }

    static func optEnumName(of ty: TypeExpr?, known: [String: TypeExpr]) -> String? {
        guard let ty else { return nil }
        switch ty {
            case .named(let n, let args) where args.isEmpty && known[n] != nil: return n
            case .secret(let i), .untrusted(let i): return optEnumName(of: i, known: known)
            default: return nil
        }
    }

    private static func collectOptionalSignatures(
        decls: [Decl],
        specializedStructs: [StructDecl],
        specializedFunctions: [FunctionDecl],
        into tables: inout OptionalRewriteTables
    ) {
        let known = tables.optEnumsByName
        func registerFn(_ fn: FunctionDecl, qualified: String) {
            if let retOpt = optEnumName(of: fn.returnType, known: known) { tables.fnRetOpt[qualified] = retOpt }
            let pOpts = fn.params.map { optEnumName(of: $0.type, known: known) }
            if pOpts.contains(where: { $0 != nil }) { tables.fnParamOpts[qualified] = pOpts }
        }
        for d in decls {
            switch d {
                case .function(let fn): registerFn(fn, qualified: fn.name)
                case .structDecl(let s) where s.genericParams.isEmpty:
                    tables.structFieldOpts[s.name] = s.fields.map { ($0.name, optEnumName(of: $0.type, known: known)) }
                    for m in s.methods { registerFn(m, qualified: "\(s.name).\(m.name)") }
                case .enumDecl(let e):
                    for m in e.methods { registerFn(m, qualified: "\(e.name).\(m.name)") }
                case .extendDecl(let ext):
                    for m in ext.methods { registerFn(m, qualified: "\(ext.targetTypeName).\(m.name)") }
                default: break
            }
        }
        for s in specializedStructs {
            tables.structFieldOpts[s.name] = s.fields.map { ($0.name, optEnumName(of: $0.type, known: known)) }
            for m in s.methods { registerFn(m, qualified: "\(s.name).\(m.name)") }
        }
        for fn in specializedFunctions { registerFn(fn, qualified: fn.name) }
    }
}
