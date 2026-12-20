internal import AlParse

/// Wave 4: `@dynamicMemberLookup` (Str & KeyPath/forwarding), `callAsFunction`, and `@dynamicCallable`
/// AST desugaring pass (runs after macro expansion and before `AlCheck` / `AlVerify`).
extension Checker {
    /// Desugars:
    /// - `@dynamicMemberLookup` member reads `x.foo` -> `x.subscriptDynamicMember("foo")` (or forwarded `target.foo`)
    /// - `callAsFunction(...)` value calls `fnObj(a, b)` -> `fnObj.callAsFunction(a, b)`
    /// - `@dynamicCallable` value calls `dynObj(a, b)` -> `dynObj.dynamicallyCall(withArguments: [a, b])`
    static func desugarDynamicAPIs(in module: ModuleFile) -> ModuleFile {
        var dynamicLookupStructs: [String: StructDecl] = [:]
        var callAsFunctionStructs: Set<String> = []
        var dynamicCallableStructs: Set<String> = []
        var structFields: [String: [String: TypeExpr]] = [:]

        for case .structDecl(let s) in module.declarations {
            var fMap: [String: TypeExpr] = [:]
            for f in s.fields { fMap[f.name] = f.type }
            structFields[s.name] = fMap
            if s.attributes.contains(where: { $0.name == "dynamicMemberLookup" }) {
                dynamicLookupStructs[s.name] = s
            }
            if s.methods.contains(where: { $0.name == "callAsFunction" }) {
                callAsFunctionStructs.insert(s.name)
            }
            if s.attributes.contains(where: { $0.name == "dynamicCallable" })
                && s.methods.contains(where: { $0.name == "dynamicallyCall" })
            {
                dynamicCallableStructs.insert(s.name)
            }
        }
        guard
            !dynamicLookupStructs.isEmpty || !callAsFunctionStructs.isEmpty || !dynamicCallableStructs.isEmpty
                || module.declarations.contains(where: { decl in
                    if case .structDecl(let s) = decl {
                        return s.methods.contains { $0.name.hasPrefix("__get_projected_") }
                    }
                    return false
                })
        else { return module }

        let ctx = DynamicSugarContext(
            dynamicLookupStructs: dynamicLookupStructs,
            callAsFunctionStructs: callAsFunctionStructs,
            dynamicCallableStructs: dynamicCallableStructs,
            structFields: structFields
        )
        let decls = module.declarations.map { rewriteDeclDynamic($0, ctx: ctx) }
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

    private struct DynamicSugarContext {
        let dynamicLookupStructs: [String: StructDecl]
        let callAsFunctionStructs: Set<String>
        let dynamicCallableStructs: Set<String>
        let structFields: [String: [String: TypeExpr]]
    }

    private static func rewriteDeclDynamic(_ decl: Decl, ctx: DynamicSugarContext) -> Decl {
        switch decl {
            case .function(let fn):
                return .function(rewriteFnDynamic(fn, owner: nil, ctx: ctx))
            case .structDecl(let s):
                let newMethods = s.methods.map { rewriteFnDynamic($0, owner: s.name, ctx: ctx) }
                return .structDecl(s.withMembers(fields: s.fields, methods: newMethods))
            case .extendDecl(let x):
                let newMethods = x.methods.map { rewriteFnDynamic($0, owner: x.targetTypeName, ctx: ctx) }
                return .extendDecl(x.withMethods(newMethods))
            case .testDecl(let t):
                return .testDecl(
                    TestDecl(
                        name: t.name,
                        isSerialized: t.isSerialized,
                        isAsync: t.isAsync,
                        isThrows: t.isThrows,
                        paramName: t.paramName,
                        paramCases: t.paramCases,
                        body: rewriteBlockDynamic(t.body, env: [:], ctx: ctx)
                    )
                )
            case .suiteDecl(let s):
                let tests = s.tests.map { t in
                    TestDecl(
                        name: t.name,
                        isSerialized: t.isSerialized,
                        isAsync: t.isAsync,
                        isThrows: t.isThrows,
                        paramName: t.paramName,
                        paramCases: t.paramCases,
                        body: rewriteBlockDynamic(t.body, env: [:], ctx: ctx)
                    )
                }
                return .suiteDecl(SuiteDecl(name: s.name, isSerialized: s.isSerialized, tests: tests))
            default:
                return decl
        }
    }

    private static func rewriteFnDynamic(
        _ fn: FunctionDecl,
        owner: String?,
        ctx: DynamicSugarContext
    ) -> FunctionDecl {
        var env: [String: String] = [:]
        for p in fn.params {
            if p.name == "self", let owner {
                env["self"] = owner
            } else if case .named(let tn, _) = p.type {
                env[p.name] = tn
            }
        }
        return fn.with(
            genericParams: fn.genericParams,
            params: fn.params,
            body: rewriteBlockDynamic(fn.body, env: env, ctx: ctx)
        )
    }

    private static func inferBindingTypeName(_ expr: Expr, env: [String: String]) -> String? {
        switch expr {
            case .ident(let n): return env[n]
            case .call(.ident(let callee), _, _) where callee.first?.isUppercase == true: return callee
            default: return nil
        }
    }

    private static func rewriteBlockDynamic(
        _ block: BlockExpr,
        env initialEnv: [String: String],
        ctx: DynamicSugarContext
    ) -> BlockExpr {
        var env = initialEnv
        let stmts = block.statements.map { stmt -> Stmt in
            switch stmt {
                case .letBind(let name, let ty, let val):
                    let rv = rewriteExprDynamic(val, env: env, ctx: ctx)
                    if let ty, case .named(let tn, _) = ty {
                        env[name] = tn
                    } else if let inferred = inferBindingTypeName(rv, env: env) {
                        env[name] = inferred
                    }
                    return .letBind(name: name, type: ty, value: rv)
                case .varBind(let name, let ty, let val):
                    let rv = rewriteExprDynamic(val, env: env, ctx: ctx)
                    if let ty, case .named(let tn, _) = ty {
                        env[name] = tn
                    } else if let inferred = inferBindingTypeName(rv, env: env) {
                        env[name] = inferred
                    }
                    return .varBind(name: name, type: ty, value: rv)
                case .returnStmt(let v):
                    return .returnStmt(v.map { rewriteExprDynamic($0, env: env, ctx: ctx) })
                case .expr(let e):
                    return .expr(rewriteExprDynamic(e, env: env, ctx: ctx))
                case .assign(let n, let op, let v):
                    return .assign(target: n, op: op, value: rewriteExprDynamic(v, env: env, ctx: ctx))
                default:
                    return stmt
            }
        }
        let trail = block.trailingExpr.map { rewriteExprDynamic($0, env: env, ctx: ctx) }
        return BlockExpr(statements: stmts, trailingExpr: trail, isUnsafe: block.isUnsafe)
    }

    private static func rewriteExprDynamic(
        _ expr: Expr,
        env: [String: String],
        ctx: DynamicSugarContext
    ) -> Expr {
        // Support `$prop` projected-value sugar (`.$prop` -> `.projected_prop`) alongside `.member`!
        let exprRewriter = ExprRewriter { inner in
            switch inner {
                case .member(let base, let memberName):
                    if memberName.hasPrefix("$"), memberName.count > 1 {
                        return .member(base: base, name: "projected_\(memberName.dropFirst())")
                    }
                    guard let owner = inferBindingTypeName(base, env: env),
                        let sd = ctx.dynamicLookupStructs[owner]
                    else { return inner }
                    let hasDeclaredField = sd.fields.contains { $0.name == memberName }
                    let hasDeclaredMethod = sd.methods.contains {
                        $0.name == memberName || $0.name == "__get_\(memberName)"
                    }
                    guard !hasDeclaredField && !hasDeclaredMethod else { return inner }
                    // 1. Explicit String-keyed lookup: `subscriptDynamicMember(_ name: Str)`
                    if sd.methods.contains(where: { $0.name == "subscriptDynamicMember" }) {
                        return .call(
                            callee: .member(base: base, name: "subscriptDynamicMember"),
                            genericArgs: [],
                            args: [CallArg(label: nil, mode: .borrow, value: .stringLit("\"\(memberName)\""))]
                        )
                    }
                    // 2. Typed KeyPath / single-target lens forwarding (`@dynamicMemberLookup struct Lens { let target: T }`)
                    if sd.fields.count == 1, let singleField = sd.fields.first,
                        case .named(let targetType, _) = singleField.type,
                        ctx.structFields[targetType]?[memberName] != nil
                    {
                        return .member(base: .member(base: base, name: singleField.name), name: memberName)
                    }
                    return inner

                case .index(let base, let index):
                    // Typed KeyPath subscript: `box[\Point.x]` or `box[\.x]` -> `box.<field>`!
                    if case .keyPath(let rawKP) = index {
                        let fieldSeg = rawKP.split(separator: ".").last.map(String.init) ?? ""
                        if !fieldSeg.isEmpty {
                            return rewriteKeyPathLookup(base: base, field: fieldSeg, env: env, ctx: ctx)
                        }
                    }
                    return inner

                case .call(.ident(let name), let gArgs, let args):
                    guard let owner = env[name] else { return inner }
                    if ctx.callAsFunctionStructs.contains(owner) {
                        return .call(
                            callee: .member(base: .ident(name), name: "callAsFunction"),
                            genericArgs: gArgs,
                            args: args
                        )
                    }
                    if ctx.dynamicCallableStructs.contains(owner) {
                        let packed = Expr.arrayLit(args.map(\.value))
                        return .call(
                            callee: .member(base: .ident(name), name: "dynamicallyCall"),
                            genericArgs: [],
                            args: [CallArg(label: "withArguments", mode: .borrow, value: packed)]
                        )
                    }
                    return inner

                default:
                    return inner
            }
        }
        return exprRewriter.expr(expr)
    }

    private static func rewriteKeyPathLookup(
        base: Expr,
        field: String,
        env: [String: String],
        ctx: DynamicSugarContext
    ) -> Expr {
        guard let owner = inferBindingTypeName(base, env: env),
            let sd = ctx.dynamicLookupStructs[owner]
        else { return .member(base: base, name: field) }
        if sd.fields.count == 1, let singleField = sd.fields.first,
            case .named(let targetType, _) = singleField.type,
            ctx.structFields[targetType]?[field] != nil
        {
            return .member(base: .member(base: base, name: singleField.name), name: field)
        }
        return .member(base: base, name: field)
    }
}
