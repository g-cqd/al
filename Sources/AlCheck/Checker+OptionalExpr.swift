internal import AlParse

/// Expression & body rewriting for tagged optionals (`nil`, implicit `T -> T?` lifting,
/// short-circuiting `??`, and `== nil` / `!= nil`).
extension Checker {
    struct OptionalBodyScope {
        var varOpt: [String: String] = [:]
        var varTypeName: [String: String] = [:]
        var shadowedNil: Bool = false
        var enclosing: String?
        var fnRetOpt: String?
        var activeErrOpt: String? = "__AlOpt_i32"
    }

    private static func rewriteTestOptionalBody(_ t: TestDecl, tables: inout OptionalRewriteTables) -> TestDecl {
        var scope = OptionalBodyScope()
        if let paramName = t.paramName, let firstCase = t.paramCases.first {
            if paramName == "nil" { scope.shadowedNil = true }
            if let opt = inferOptEnumName(firstCase, scope: scope, tables: tables) {
                scope.varOpt[paramName] = opt
            }
            if let tn = inferStructTypeName(of: firstCase, scope: scope) {
                scope.varTypeName[paramName] = tn
            }
        }
        return TestDecl(
            name: t.name,
            isSerialized: t.isSerialized,
            isAsync: t.isAsync,
            isThrows: t.isThrows,
            paramName: t.paramName,
            paramCases: t.paramCases,
            body: rewriteOptBlock(t.body, expectedOpt: nil, scope: &scope, tables: &tables)
        )
    }

    static func rewriteDeclOptionalBodies(_ decl: Decl, tables: inout OptionalRewriteTables) -> Decl {
        switch decl {
            case .function(let fn) where fn.genericParams.isEmpty:
                return .function(rewriteFnOptionalBody(fn, enclosing: nil, tables: &tables))
            case .structDecl(let s) where s.genericParams.isEmpty:
                return .structDecl(rewriteStructOptionalBodies(s, tables: &tables))
            case .enumDecl(let e) where e.genericParams.isEmpty:
                return .enumDecl(rewriteEnumOptionalBodies(e, tables: &tables))
            case .extendDecl(let ext) where ext.genericParams.isEmpty:
                return .extendDecl(rewriteExtendOptionalBodies(ext, tables: &tables))
            case .actorDecl(let a) where a.genericParams.isEmpty:
                return .actorDecl(rewriteActorOptionalBodies(a, tables: &tables))
            case .testDecl(let t):
                return .testDecl(rewriteTestOptionalBody(t, tables: &tables))
            case .suiteDecl(let suite):
                return .suiteDecl(
                    SuiteDecl(
                        name: suite.name,
                        isSerialized: suite.isSerialized,
                        tests: suite.tests.map { rewriteTestOptionalBody($0, tables: &tables) }
                    )
                )
            default:
                return decl
        }
    }

    static func rewriteStructOptionalBodies(_ s: StructDecl, tables: inout OptionalRewriteTables) -> StructDecl {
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
            methods: s.methods.map { rewriteFnOptionalBody($0, enclosing: s.name, tables: &tables) },
            invariants: s.invariants
        )
    }

    static func rewriteFnOptionalBody(
        _ fn: FunctionDecl,
        enclosing: String?,
        tables: inout OptionalRewriteTables
    ) -> FunctionDecl {
        guard !fn.isNative, fn.genericParams.isEmpty else { return fn }
        let fnErrOpt: String? =
            if fn.isThrows {
                "__AlOpt_\(mangleOptionalType(fn.thrownType ?? .named(name: "i32", args: [])))"
            } else {
                "__AlOpt_i32"
            }
        var scope = OptionalBodyScope(
            enclosing: enclosing,
            fnRetOpt: optEnumName(of: fn.returnType, known: tables.optEnumsByName),
            activeErrOpt: fnErrOpt
        )
        if let enc = enclosing { scope.varTypeName["self"] = enc }
        for p in fn.params {
            if p.name == "nil" { scope.shadowedNil = true }
            if let opt = optEnumName(of: p.type, known: tables.optEnumsByName) {
                scope.varOpt[p.name] = opt
            }
            if let tn = structOrNamedTypeName(p.type) {
                scope.varTypeName[p.name] = tn
            }
        }
        let body = rewriteOptBlock(fn.body, expectedOpt: scope.fnRetOpt, scope: &scope, tables: &tables)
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
            body: body,
            isStatic: fn.isStatic,
            attributes: fn.attributes
        )
    }

    private static func structOrNamedTypeName(_ ty: TypeExpr?) -> String? {
        guard let ty else { return nil }
        switch ty {
            case .named(let n, let args):
                if args.isEmpty { return n }
                return specializedStructName(n, args: args) ?? n
            case .secret(let i), .untrusted(let i), .linear(let i):
                return structOrNamedTypeName(i)
            default:
                return nil
        }
    }

    private static func rewriteOptBlock(
        _ block: BlockExpr,
        expectedOpt: String?,
        scope: inout OptionalBodyScope,
        tables: inout OptionalRewriteTables
    ) -> BlockExpr {
        let savedScope = scope
        let stmts = block.statements.map { rewriteOptStmt($0, scope: &scope, tables: &tables) }
        let trail = block.trailingExpr.map {
            rewriteOptExpr($0, expectedOpt: expectedOpt, scope: scope, tables: &tables)
        }
        scope = savedScope
        return BlockExpr(statements: stmts, trailingExpr: trail, isUnsafe: block.isUnsafe)
    }

    private static func rewriteOptBind(
        isVar: Bool,
        name: String,
        ty: TypeExpr?,
        val: Expr,
        scope: inout OptionalBodyScope,
        tables: inout OptionalRewriteTables
    ) -> Stmt {
        if name == "nil" { scope.shadowedNil = true }
        let expOpt = optEnumName(of: ty, known: tables.optEnumsByName)
        let newVal = rewriteOptExpr(val, expectedOpt: expOpt, scope: scope, tables: &tables)
        if let finalOpt = expOpt ?? inferOptEnumName(newVal, scope: scope, tables: tables) {
            scope.varOpt[name] = finalOpt
        }
        if let tn = structOrNamedTypeName(ty) ?? inferStructTypeName(of: newVal, scope: scope) {
            scope.varTypeName[name] = tn
        }
        return isVar
            ? .varBind(name: name, type: ty, value: newVal)
            : .letBind(name: name, type: ty, value: newVal)
    }

    private static func rewriteOptStmt(
        _ stmt: Stmt,
        scope: inout OptionalBodyScope,
        tables: inout OptionalRewriteTables
    ) -> Stmt {
        switch stmt {
            case .letBind(let name, let ty, let val):
                return rewriteOptBind(isVar: false, name: name, ty: ty, val: val, scope: &scope, tables: &tables)
            case .varBind(let name, let ty, let val):
                return rewriteOptBind(isVar: true, name: name, ty: ty, val: val, scope: &scope, tables: &tables)
            case .assign(let target, let op, let val):
                let expOpt = op == .set ? scope.varOpt[target] : nil
                return .assign(
                    target: target,
                    op: op,
                    value: rewriteOptExpr(val, expectedOpt: expOpt, scope: scope, tables: &tables)
                )
            case .memberAssign(let target, let field, let op, let val):
                let expOpt: String? =
                    if op == .set, let owner = scope.varTypeName[target] {
                        tables.structFieldOpts[owner]?.first(where: { $0.name == field })?.optName
                    } else { nil }
                return .memberAssign(
                    target: target,
                    field: field,
                    op: op,
                    value: rewriteOptExpr(val, expectedOpt: expOpt, scope: scope, tables: &tables)
                )
            case .returnStmt(let expr):
                return .returnStmt(
                    expr.map { rewriteOptExpr($0, expectedOpt: scope.fnRetOpt, scope: scope, tables: &tables) }
                )
            case .forRange(let l):
                return .forRange(
                    ForRangeStmt(
                        binding: l.binding,
                        start: rewriteOptExpr(l.start, expectedOpt: nil, scope: scope, tables: &tables),
                        end: rewriteOptExpr(l.end, expectedOpt: nil, scope: scope, tables: &tables),
                        inclusive: l.inclusive,
                        invariant: l.invariant,
                        limit: l.limit,
                        body: rewriteOptBlock(l.body, expectedOpt: nil, scope: &scope, tables: &tables)
                    )
                )
            case .forCond(let l):
                return .forCond(
                    ForCondStmt(
                        cond: rewriteOptExpr(l.cond, expectedOpt: nil, scope: scope, tables: &tables),
                        invariant: l.invariant,
                        limit: l.limit,
                        body: rewriteOptBlock(l.body, expectedOpt: nil, scope: &scope, tables: &tables)
                    )
                )
            case .forIn(let l):
                return .forIn(
                    ForInStmt(
                        binding: l.binding,
                        collection: rewriteOptExpr(l.collection, expectedOpt: nil, scope: scope, tables: &tables),
                        invariant: l.invariant,
                        limit: l.limit,
                        body: rewriteOptBlock(l.body, expectedOpt: nil, scope: &scope, tables: &tables)
                    )
                )
            case .deferStmt(let onErr, let errBinding, let body):
                let savedScope = scope
                if let errBinding, let errOpt = scope.activeErrOpt, tables.optEnumsByName[errOpt] != nil {
                    scope.varOpt[errBinding] = errOpt
                }
                let rewritten = rewriteOptBlock(body, expectedOpt: nil, scope: &scope, tables: &tables)
                scope = savedScope
                return .deferStmt(onError: onErr, errorBinding: errBinding, body: rewritten)
            case .expr(let e):
                return .expr(rewriteOptExpr(e, expectedOpt: nil, scope: scope, tables: &tables))
            default:
                return stmt
        }
    }

    private static func wrapSome(_ optName: String, _ inner: Expr) -> Expr {
        .call(
            callee: .member(base: .ident(optName), name: "some"),
            genericArgs: [],
            args: [CallArg(label: nil, mode: .borrow, value: inner)]
        )
    }

    private static func makeNone(_ optName: String) -> Expr {
        .member(base: .ident(optName), name: "none")
    }

    private static func rewriteCoalesce(
        lhs: Expr,
        rhs: Expr,
        expectedOpt: String?,
        scope: OptionalBodyScope,
        tables: inout OptionalRewriteTables
    ) -> Expr {
        let newLhs = rewriteOptExpr(lhs, expectedOpt: nil, scope: scope, tables: &tables)
        guard let lhsOpt = inferOptEnumName(newLhs, scope: scope, tables: tables) else {
            return .binary(
                .coalesce,
                newLhs,
                rewriteOptExpr(rhs, expectedOpt: expectedOpt, scope: scope, tables: &tables)
            )
        }
        let rhsExp: String? =
            if case .ident("nil") = rhs, !scope.shadowedNil { lhsOpt } else { expectedOpt }
        let newRhs = rewriteOptExpr(rhs, expectedOpt: rhsExp, scope: scope, tables: &tables)
        let rhsIsOpt = inferOptEnumName(newRhs, scope: scope, tables: tables) == lhsOpt
        let tmp = tables.freshCoal()
        let someExpr: Expr = rhsIsOpt ? wrapSome(lhsOpt, .ident(tmp)) : .ident(tmp)
        return .switchExpr(
            subject: newLhs,
            arms: [
                SwitchArm(
                    patterns: [.enumCase(name: "some", bindings: [tmp])],
                    guardExpr: nil,
                    isDefault: false,
                    body: BlockExpr(statements: [], trailingExpr: someExpr)
                ),
                SwitchArm(
                    patterns: [.enumCase(name: "none", bindings: [])],
                    guardExpr: nil,
                    isDefault: false,
                    body: BlockExpr(statements: [], trailingExpr: newRhs)
                )
            ]
        )
    }

    private static func rewriteOptExpr(
        _ expr: Expr,
        expectedOpt: String?,
        scope: OptionalBodyScope,
        tables: inout OptionalRewriteTables
    ) -> Expr {
        let rewritten: Expr
        switch expr {
            case .ident("nil") where !scope.shadowedNil:
                if let exp = expectedOpt { return makeNone(exp) }
                return expr
            case .binary(.coalesce, let lhs, let rhs):
                rewritten = rewriteCoalesce(lhs: lhs, rhs: rhs, expectedOpt: expectedOpt, scope: scope, tables: &tables)
            case .binary(let op, let lhs, let rhs) where (op == .eq || op == .ne) && !scope.shadowedNil:
                let nl = rewriteOptExpr(lhs, expectedOpt: nil, scope: scope, tables: &tables)
                let nr = rewriteOptExpr(rhs, expectedOpt: nil, scope: scope, tables: &tables)
                if case .ident("nil") = nr, inferOptEnumName(nl, scope: scope, tables: tables) != nil {
                    rewritten = makeNilCheck(optExpr: nl, isEqual: op == .eq)
                } else if case .ident("nil") = nl, inferOptEnumName(nr, scope: scope, tables: tables) != nil {
                    rewritten = makeNilCheck(optExpr: nr, isEqual: op == .eq)
                } else {
                    rewritten = .binary(op, nl, nr)
                }
            case .binary(let op, let lhs, let rhs):
                rewritten = .binary(
                    op,
                    rewriteOptExpr(lhs, expectedOpt: nil, scope: scope, tables: &tables),
                    rewriteOptExpr(rhs, expectedOpt: nil, scope: scope, tables: &tables)
                )
            case .unary(let op, let inner):
                rewritten = .unary(op, rewriteOptExpr(inner, expectedOpt: nil, scope: scope, tables: &tables))
            case .ifExpr(let cond, let thenB, let elseB):
                let nc = rewriteOptExpr(cond, expectedOpt: nil, scope: scope, tables: &tables)
                var ts = scope
                var es = scope
                return .ifExpr(
                    cond: nc,
                    thenBranch: rewriteOptBlock(thenB, expectedOpt: expectedOpt, scope: &ts, tables: &tables),
                    elseBranch: elseB.map {
                        rewriteOptBlock($0, expectedOpt: expectedOpt, scope: &es, tables: &tables)
                    }
                )
            case .switchExpr(let subject, let arms):
                let ns = rewriteOptExpr(subject, expectedOpt: nil, scope: scope, tables: &tables)
                let newArms = arms.map { arm -> SwitchArm in
                    var armScope = scope
                    return SwitchArm(
                        patterns: arm.patterns,
                        guardExpr: arm.guardExpr.map {
                            rewriteOptExpr($0, expectedOpt: nil, scope: armScope, tables: &tables)
                        },
                        isDefault: arm.isDefault,
                        body: rewriteOptBlock(arm.body, expectedOpt: expectedOpt, scope: &armScope, tables: &tables)
                    )
                }
                return .switchExpr(subject: ns, arms: newArms)
            case .block(let b):
                var bs = scope
                return .block(rewriteOptBlock(b, expectedOpt: expectedOpt, scope: &bs, tables: &tables))
            case .call(let callee, let gArgs, let args):
                rewritten = rewriteOptCall(callee: callee, gArgs: gArgs, args: args, scope: scope, tables: &tables)
            default:
                rewritten = expr
        }
        if let exp = expectedOpt, inferOptEnumName(rewritten, scope: scope, tables: tables) != exp {
            return wrapSome(exp, rewritten)
        }
        return rewritten
    }

    private static func makeNilCheck(optExpr: Expr, isEqual: Bool) -> Expr {
        .switchExpr(
            subject: optExpr,
            arms: [
                SwitchArm(
                    patterns: [.enumCase(name: "none", bindings: [])],
                    guardExpr: nil,
                    isDefault: false,
                    body: BlockExpr(statements: [], trailingExpr: .boolLit(isEqual))
                ),
                SwitchArm(
                    patterns: [.wildcard],
                    guardExpr: nil,
                    isDefault: false,
                    body: BlockExpr(statements: [], trailingExpr: .boolLit(!isEqual))
                )
            ]
        )
    }

    private static func rewriteOptCall(
        callee: Expr,
        gArgs: [TypeExpr],
        args: [CallArg],
        scope: OptionalBodyScope,
        tables: inout OptionalRewriteTables
    ) -> Expr {
        let paramOpts = resolveCallParamOpts(callee: callee, gArgs: gArgs, scope: scope, tables: tables)
        let structFields: [(name: String, optName: String?)]? =
            if case .ident(let sName) = callee { tables.structFieldOpts[sName] } else { nil }
        let newArgs = args.enumerated()
            .map { idx, arg -> CallArg in
                let expOpt: String? =
                    if let fields = structFields {
                        if let lbl = arg.label {
                            fields.first(where: { $0.name == lbl })?.optName
                        } else if idx < fields.count {
                            fields[idx].optName
                        } else {
                            nil
                        }
                    } else if let pOpts = paramOpts, idx < pOpts.count {
                        pOpts[idx]
                    } else { nil }
                return CallArg(
                    label: arg.label,
                    mode: arg.mode,
                    value: rewriteOptExpr(arg.value, expectedOpt: expOpt, scope: scope, tables: &tables)
                )
            }
        return .call(callee: callee, genericArgs: gArgs, args: newArgs)
    }

    private static func resolveCallParamOpts(
        callee: Expr,
        gArgs: [TypeExpr],
        scope: OptionalBodyScope,
        tables: OptionalRewriteTables
    ) -> [String?]? {
        switch callee {
            case .ident(let name):
                if !gArgs.isEmpty, let spec = specializedStructName(name, args: gArgs),
                    let p = tables.fnParamOpts[spec]
                {
                    return p
                }
                if let enc = scope.enclosing, let p = tables.fnParamOpts["\(enc).\(name)"] { return p }
                return tables.fnParamOpts[name]
            case .member(.ident(let base), let method):
                if let owner = scope.varTypeName[base], let p = tables.fnParamOpts["\(owner).\(method)"] {
                    return Array(p.dropFirst())
                }
                return tables.fnParamOpts["\(base).\(method)"]
            default:
                return nil
        }
    }

    private static func inferOptEnumName(
        _ expr: Expr,
        scope: OptionalBodyScope,
        tables: OptionalRewriteTables
    ) -> String? {
        switch expr {
            case .ident(let n):
                return scope.varOpt[n]
            case .member(.ident(let eName), "none") where tables.optEnumsByName[eName] != nil:
                return eName
            case .call(.member(.ident(let eName), "some"), _, _) where tables.optEnumsByName[eName] != nil:
                return eName
            case .member(let base, let field):
                if case .ident(let bName) = base, let owner = scope.varTypeName[bName] {
                    return tables.structFieldOpts[owner]?.first(where: { $0.name == field })?.optName
                }
                return nil
            case .call(let callee, let gArgs, _):
                switch callee {
                    case .ident(let n):
                        if !gArgs.isEmpty, let spec = specializedStructName(n, args: gArgs),
                            let r = tables.fnRetOpt[spec]
                        {
                            return r
                        }
                        if let enc = scope.enclosing, let r = tables.fnRetOpt["\(enc).\(n)"] { return r }
                        return tables.fnRetOpt[n]
                    case .member(.ident(let base), let method):
                        if let owner = scope.varTypeName[base], let r = tables.fnRetOpt["\(owner).\(method)"] {
                            return r
                        }
                        return tables.fnRetOpt["\(base).\(method)"]
                    case .member(.genericType(let tn, let ga), let method):
                        if let spec = specializedStructName(tn, args: ga) {
                            return tables.fnRetOpt["\(spec).\(method)"]
                        }
                        return nil
                    default:
                        return nil
                }
            case .ifExpr(_, let t, let e):
                return t.trailingExpr.flatMap { inferOptEnumName($0, scope: scope, tables: tables) }
                    ?? e?.trailingExpr.flatMap { inferOptEnumName($0, scope: scope, tables: tables) }
            case .switchExpr(_, let arms):
                for arm in arms {
                    if let t = arm.body.trailingExpr, let r = inferOptEnumName(t, scope: scope, tables: tables) {
                        return r
                    }
                }
                return nil
            case .block(let b):
                return b.trailingExpr.flatMap { inferOptEnumName($0, scope: scope, tables: tables) }
            default:
                return nil
        }
    }
}
