internal import AlParse

extension Checker {
    /// Automatically synthesizes deterministic scope-exit cleanup (`defer { x.release() }`)
    /// for local bindings of any `linear` struct that declares a zero-arg `release(move self)`
    /// destructor (`Releasable`), whenever the binding is not explicitly returned, moved, or
    /// already released/deferred in its enclosing block.
    ///
    /// - Linear capabilities *without* `release(move self)` (e.g., `Handle { close }`, `Token { burn }`,
    ///   `StagedFile { commit / abort }`, `Lock<T>`) still require explicit consumption.
    /// - Runs right before `checkFunctionBodyAndLeaks`, so `AlCheck`'s own linearity & leak verifier
    ///   still proves zero leaks and zero double-releases across every branch, early `return`, and `throw`.
    static func desugarAndSynthesizeAutoRelease(
        module: ModuleFile,
        specializedStructs: inout [StructDecl],
        specializedFunctions: inout [FunctionDecl],
        tables: ModuleTables
    ) -> ModuleFile {
        let sugar = desugarOperatorsSlicesAndForIn(
            module: module,
            specializedStructs: &specializedStructs,
            specializedFunctions: &specializedFunctions,
            tables: tables
        )
        return synthesizeAutoRelease(
            module: sugar,
            specializedStructs: &specializedStructs,
            specializedFunctions: &specializedFunctions,
            tables: tables
        )
    }

    static func synthesizeAutoRelease(
        module: ModuleFile,
        specializedStructs: inout [StructDecl],
        specializedFunctions: inout [FunctionDecl],
        tables: ModuleTables
    ) -> ModuleFile {
        let asyncReleases = collectAsyncReleaseMethods(module: module, specializedStructs: specializedStructs)
        let (syncTypes, asyncTypes) = collectAutoReleasableTypes(tables: tables, asyncReleases: asyncReleases)
        guard !syncTypes.isEmpty || !asyncTypes.isEmpty else { return module }
        let moveParams = collectMoveParamPositions(
            module: module,
            specializedStructs: specializedStructs,
            specializedFunctions: specializedFunctions
        )
        let ctx = AutoReleaseContext(
            tables: tables,
            syncAutoReleasableTypes: syncTypes,
            asyncAutoReleasableTypes: asyncTypes,
            moveParamPositions: moveParams
        )

        let decls = module.declarations.map { rewriteDeclAutoRelease($0, ctx: ctx) }
        specializedStructs = specializedStructs.map { rewriteStructAutoRelease($0, ctx: ctx) }
        specializedFunctions = specializedFunctions.map { rewriteFnAutoRelease($0, enclosingType: nil, ctx: ctx) }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: decls,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex,
            isTrustedStdlib: module.isTrustedStdlib
        )
    }

    enum AutoReleaseKind {
        case sync
        case async
    }

    struct AutoReleaseContext {
        let tables: ModuleTables
        let syncAutoReleasableTypes: Set<String>
        let asyncAutoReleasableTypes: Set<String>
        let moveParamPositions: [String: Set<Int>]

        func autoReleaseKind(_ ty: AlType?) -> AutoReleaseKind? {
            guard let ty else { return nil }
            let name: String
            switch ty {
                case .linear(let n), .enumType(let n): name = n
                default: return nil
            }
            if syncAutoReleasableTypes.contains(name) { return .sync }
            if asyncAutoReleasableTypes.contains(name) { return .async }
            return nil
        }

        func resolveTypeExpr(_ te: TypeExpr) -> AlType {
            var diags: [CheckDiagnostic] = []
            return Checker.resolveType(
                te,
                linearTypes: tables.linearTypes,
                enumNames: tables.enumNames,
                fn: "",
                into: &diags
            )
        }

        func inferType(of expr: Expr, env: [String: AlType]) -> AlType? {
            switch expr {
                case .ident(let n):
                    return env[n]
                case .tryExpr(let inner), .awaitExpr(let inner):
                    return inferType(of: inner, env: env)
                case .block(let b):
                    return b.trailingExpr.flatMap { inferType(of: $0, env: env) }
                case .ifExpr(_, let thenB, _):
                    return thenB.trailingExpr.flatMap { inferType(of: $0, env: env) }
                case .doCatch(let tryB, _, _):
                    return tryB.trailingExpr.flatMap { inferType(of: $0, env: env) }
                case .call(let callee, let gArgs, _):
                    return inferCallReturnType(callee: callee, genArgs: gArgs, env: env)
                case .member(.ident(let base), _):
                    return tables.enumNames.contains(base) ? .enumType(base) : nil
                default:
                    return nil
            }
        }

        private func inferCallReturnType(callee: Expr, genArgs: [TypeExpr], env: [String: AlType]) -> AlType? {
            switch callee {
                case .ident(let name):
                    if !genArgs.isEmpty, let spec = Checker.specializedStructName(name, args: genArgs),
                        tables.structLayouts[spec] != nil
                    {
                        return tables.linearTypes.contains(spec) ? .linear(spec) : .structType(spec)
                    }
                    if tables.structLayouts[name] != nil {
                        return tables.linearTypes.contains(name) ? .linear(name) : .structType(name)
                    }
                    return tables.fnSigs[name]?.returnType
                case .member(.ident(let base), let method):
                    if let bt = env[base], let tn = Checker.nominalTypeName(bt),
                        let sig = tables.fnSigs["\(tn).\(method)"]
                    {
                        return sig.returnType
                    }
                    if let sig = tables.fnSigs["\(base).\(method)"] {
                        return sig.returnType
                    }
                    return tables.enumNames.contains(base) ? .enumType(base) : nil
                case .member(.genericType(let baseName, let gArgs), let method):
                    if let spec = Checker.specializedStructName(baseName, args: gArgs),
                        let sig = tables.fnSigs["\(spec).\(method)"]
                    {
                        return sig.returnType
                    }
                    return tables.fnSigs["\(baseName).\(method)"]?.returnType
                case .member(let base, let method):
                    if let bt = inferType(of: base, env: env), let tn = Checker.nominalTypeName(bt),
                        let sig = tables.fnSigs["\(tn).\(method)"]
                    {
                        return sig.returnType
                    }
                    return nil
                default:
                    return nil
            }
        }
    }

    private static func collectAsyncReleaseMethods(
        module: ModuleFile,
        specializedStructs: [StructDecl]
    ) -> Set<String> {
        var result: Set<String> = []
        func scan(_ typeName: String, _ methods: [FunctionDecl]) {
            for m in methods where m.name == "release" {
                if m.isAsync || (m.spec?.effects.contains(.async) ?? false) {
                    result.insert("\(typeName).release")
                }
            }
        }
        for decl in module.declarations {
            switch decl {
                case .structDecl(let s): scan(s.name, s.methods)
                case .enumDecl(let e): scan(e.name, e.methods)
                case .extendDecl(let ext): scan(ext.targetTypeName, ext.methods)
                default: break
            }
        }
        for s in specializedStructs { scan(s.name, s.methods) }
        return result
    }

    private static func collectAutoReleasableTypes(
        tables: ModuleTables,
        asyncReleases: Set<String>
    ) -> (sync: Set<String>, async: Set<String>) {
        var syncResult: Set<String> = []
        var asyncResult: Set<String> = []
        for linearName in tables.linearTypes {
            let key = "\(linearName).release"
            if tables.consumingMethods.contains(key),
                let sig = tables.fnSigs[key],
                sig.params.count == 1
            {
                if asyncReleases.contains(key) {
                    asyncResult.insert(linearName)
                } else {
                    syncResult.insert(linearName)
                }
            }
        }
        return (syncResult, asyncResult)
    }

    private static func collectMoveParamPositions(
        module: ModuleFile,
        specializedStructs: [StructDecl],
        specializedFunctions: [FunctionDecl]
    ) -> [String: Set<Int>] {
        var map: [String: Set<Int>] = [:]
        func record(_ key: String, _ fn: FunctionDecl) {
            let isMethod = fn.params.first?.name == "self"
            var positions: Set<Int> = []
            for (idx, p) in fn.params.enumerated() where p.mode == .move {
                let argIdx = isMethod ? (idx - 1) : idx
                if argIdx >= 0 { positions.insert(argIdx) }
            }
            if !positions.isEmpty { map[key] = positions }
        }
        for decl in module.declarations {
            switch decl {
                case .function(let fn): record(fn.name, fn)
                case .structDecl(let s):
                    for m in s.methods { record("\(s.name).\(m.name)", m) }
                case .enumDecl(let e):
                    for m in e.methods { record("\(e.name).\(m.name)", m) }
                case .extendDecl(let ext):
                    for m in ext.methods { record("\(ext.targetTypeName).\(m.name)", m) }
                default: break
            }
        }
        for s in specializedStructs {
            for m in s.methods { record("\(s.name).\(m.name)", m) }
        }
        for fn in specializedFunctions { record(fn.name, fn) }
        return map
    }

    private static func rewriteStructAutoRelease(_ s: StructDecl, ctx: AutoReleaseContext) -> StructDecl {
        StructDecl(
            visibility: s.visibility,
            isLinear: s.isLinear,
            isPacked: s.isPacked,
            isLocal: s.isLocal,
            isImportedSpecialization: s.isImportedSpecialization,
            isolation: s.isolation,
            name: s.name,
            genericParams: s.genericParams,
            conformances: s.conformances,
            typeAliases: s.typeAliases,
            fields: s.fields,
            methods: s.methods.map { rewriteFnAutoRelease($0, enclosingType: s.name, ctx: ctx) },
            invariants: s.invariants
        )
    }

    private static func rewriteTestAutoRelease(_ t: TestDecl, ctx: AutoReleaseContext) -> TestDecl {
        TestDecl(
            name: t.name,
            isSerialized: t.isSerialized,
            isAsync: t.isAsync,
            isThrows: t.isThrows,
            paramName: t.paramName,
            paramCases: t.paramCases,
            body: rewriteBlockAutoRelease(t.body, env: [:], inAsync: true, ctx: ctx)
        )
    }

    private static func rewriteDeclAutoRelease(_ decl: Decl, ctx: AutoReleaseContext) -> Decl {
        switch decl {
            case .function(let fn):
                return .function(rewriteFnAutoRelease(fn, enclosingType: nil, ctx: ctx))
            case .structDecl(let s) where s.genericParams.isEmpty:
                return .structDecl(rewriteStructAutoRelease(s, ctx: ctx))
            case .enumDecl(let e):
                return .enumDecl(
                    EnumDecl(
                        isPublic: e.isPublic,
                        isLinear: e.isLinear,
                        isPacked: e.isPacked,
                        name: e.name,
                        genericParams: e.genericParams,
                        rawType: e.rawType,
                        cases: e.cases,
                        methods: e.methods.map { rewriteFnAutoRelease($0, enclosingType: e.name, ctx: ctx) }
                    )
                )
            case .extendDecl(let ext) where ext.genericParams.isEmpty && ext.whereConstraints.isEmpty:
                return .extendDecl(
                    ExtendDecl(
                        targetTypeName: ext.targetTypeName,
                        genericParams: ext.genericParams,
                        isolation: ext.isolation,
                        conformances: ext.conformances,
                        whereConstraints: ext.whereConstraints,
                        methods: ext.methods.map {
                            rewriteFnAutoRelease($0, enclosingType: ext.targetTypeName, ctx: ctx)
                        }
                    )
                )
            case .actorDecl(let a):
                return .actorDecl(
                    ActorDecl(
                        isPublic: a.isPublic,
                        isGlobal: a.isGlobal,
                        name: a.name,
                        genericParams: a.genericParams,
                        conformances: a.conformances,
                        fields: a.fields,
                        methods: a.methods.map { rewriteFnAutoRelease($0, enclosingType: a.name, ctx: ctx) },
                        invariants: a.invariants
                    )
                )
            case .testDecl(let t):
                return .testDecl(rewriteTestAutoRelease(t, ctx: ctx))
            case .suiteDecl(let suite):
                return .suiteDecl(
                    SuiteDecl(
                        name: suite.name,
                        isSerialized: suite.isSerialized,
                        tests: suite.tests.map { rewriteTestAutoRelease($0, ctx: ctx) }
                    )
                )
            default:
                return decl
        }
    }

    private static func rewriteFnAutoRelease(
        _ fn: FunctionDecl,
        enclosingType: String?,
        ctx: AutoReleaseContext
    ) -> FunctionDecl {
        guard !fn.isNative, fn.genericParams.isEmpty else { return fn }
        let inAsync = fn.isAsync || (fn.spec?.effects.contains(.async) ?? false)
        var env: [String: AlType] = [:]
        var autoMoveParams: [(name: String, kind: AutoReleaseKind)] = []
        for param in fn.params {
            let ty: AlType =
                if param.name == "self", let enc = enclosingType {
                    resolveEnclosingSelfType(
                        enc,
                        enumNames: ctx.tables.enumNames,
                        linearTypes: ctx.tables.linearTypes
                    )
                } else {
                    ctx.resolveTypeExpr(param.type)
                }
            env[param.name] = ty
            if param.mode == .move, param.name != "self", let kind = ctx.autoReleaseKind(ty) {
                if kind == .sync || inAsync {
                    autoMoveParams.append((param.name, kind))
                }
            }
        }
        var newBody = rewriteBlockAutoRelease(fn.body, env: env, inAsync: inAsync, ctx: ctx)
        if !autoMoveParams.isEmpty {
            var prefix: [Stmt] = []
            for (pName, kind) in autoMoveParams {
                let consumed = isBindingConsumedOrEscaping(
                    pName,
                    inStatements: newBody.statements,
                    trailing: newBody.trailingExpr,
                    env: env,
                    ctx: ctx
                )
                if !consumed {
                    prefix.append(makeAutoReleaseDefer(for: pName, isAsync: kind == .async))
                }
            }
            if !prefix.isEmpty {
                newBody = BlockExpr(statements: prefix + newBody.statements, trailingExpr: newBody.trailingExpr)
            }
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
            params: fn.params,
            returnType: fn.returnType,
            spec: fn.spec,
            body: newBody,
            isStatic: fn.isStatic,
            attributes: fn.attributes
        )
    }

    static func rewriteBlockAutoRelease(
        _ block: BlockExpr,
        env outerEnv: [String: AlType],
        inAsync: Bool,
        ctx: AutoReleaseContext
    ) -> BlockExpr {
        var env = outerEnv
        var out: [Stmt] = []
        let stmts = block.statements
        for idx in stmts.indices {
            let rewritten = rewriteStmtAutoRelease(stmts[idx], env: env, inAsync: inAsync, ctx: ctx)
            out.append(rewritten)
            if let (name, tyExpr, val) = extractBinding(rewritten) {
                let boundTy = tyExpr.map { ctx.resolveTypeExpr($0) } ?? ctx.inferType(of: val, env: env)
                if let boundTy { env[name] = boundTy }
                if let kind = ctx.autoReleaseKind(boundTy), kind == .sync || inAsync {
                    let remaining = Array(stmts[(idx + 1)...])
                    let consumed = isBindingConsumedOrEscaping(
                        name,
                        inStatements: remaining,
                        trailing: block.trailingExpr,
                        env: env,
                        ctx: ctx
                    )
                    if !consumed {
                        out.append(makeAutoReleaseDefer(for: name, isAsync: kind == .async))
                    }
                }
            }
        }
        let newTrailing = block.trailingExpr.map { rewriteExprAutoRelease($0, env: env, inAsync: inAsync, ctx: ctx) }
        return BlockExpr(statements: out, trailingExpr: newTrailing, isUnsafe: block.isUnsafe)
    }

    private static func extractBinding(_ stmt: Stmt) -> (name: String, type: TypeExpr?, value: Expr)? {
        switch stmt {
            case .letBind(let n, let t, let v), .varBind(let n, let t, let v), .asyncLetBind(let n, let t, let v):
                return (n, t, v)
            default:
                return nil
        }
    }

    private static func makeAutoReleaseDefer(for name: String, isAsync: Bool) -> Stmt {
        let call = Expr.call(
            callee: .member(base: .ident(name), name: "release"),
            genericArgs: [],
            args: []
        )
        let trailing: Expr = isAsync ? .awaitExpr(call) : call
        return .deferStmt(onError: false, errorBinding: nil, body: BlockExpr(statements: [], trailingExpr: trailing))
    }
}
