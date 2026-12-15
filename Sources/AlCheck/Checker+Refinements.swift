internal import AlParse

/// Top-level `type Name = BaseType` aliases and verified refinement subtypes
/// (`pub type Port = u16 where value >= 1 && value <= 65535`).
extension Checker {
    struct RefinementTables {
        let aliases: [String: TypeExpr]
        let preds: [String: [Expr]]
        let structFieldRefs: [String: [(field: String, aliasName: String)]]
    }

    static func normalizeTypeAliasesAndRefinements(
        _ module: ModuleFile,
        diagnostics: inout [CheckDiagnostic]
    ) -> ModuleFile {
        var rawAliases: [String: TypeAliasDecl] = [:]
        for decl in module.declarations {
            if case .typeAlias(let ta) = decl { rawAliases[ta.name] = ta }
        }
        guard !rawAliases.isEmpty else { return module }

        var resolvedBase: [String: TypeExpr] = [:]
        var resolvedPreds: [String: [Expr]] = [:]
        for (name, ta) in rawAliases {
            var cur = ta.underlying
            var preds: [Expr] = ta.wherePredicate.map { [$0] } ?? []
            var visited: Set<String> = [name]
            for _ in 0 ..< 8 {
                guard case .named(let nextName, let args) = cur, args.isEmpty,
                    let next = rawAliases[nextName], !visited.contains(nextName)
                else { break }
                visited.insert(nextName)
                cur = next.underlying
                if let p = next.wherePredicate { preds.append(p) }
            }
            resolvedBase[name] = cur
            if !preds.isEmpty { resolvedPreds[name] = preds }
        }

        var structFieldRefs: [String: [(field: String, aliasName: String)]] = [:]
        for decl in module.declarations {
            if case .structDecl(let s) = decl {
                let refs: [(field: String, aliasName: String)] = s.fields.compactMap { f in
                    if let aName = aliasNameOf(f.type), resolvedPreds[aName] != nil {
                        return (f.name, aName)
                    }
                    return nil
                }
                if !refs.isEmpty { structFieldRefs[s.name] = refs }
            }
        }
        let tables = RefinementTables(
            aliases: resolvedBase,
            preds: resolvedPreds,
            structFieldRefs: structFieldRefs
        )

        let helperDecls = synthesizeRefinementGuardHelpers(
            resolvedBase: resolvedBase,
            resolvedPreds: resolvedPreds,
            substVar: { substRefinementVar($0, replacement: $1) }
        )

        let normDecls =
            helperDecls
            + module.declarations.compactMap {
                rewriteDeclRefinements($0, tables: tables, diagnostics: &diagnostics)
            }
        return ModuleFile(
            policy: module.policy,
            isSeam: module.isSeam,
            name: module.name,
            imports: module.imports,
            declarations: normDecls,
            syntax: module.syntax,
            localDeclStartIndex: module.localDeclStartIndex + helperDecls.count
        )
    }

    private static func wrapWithRefinementGuard(_ expr: Expr, aliasName: String) -> Expr {
        if evalConstInt(expr) != nil { return expr }
        return .call(
            callee: .ident("__al_refine_\(aliasName)"),
            genericArgs: [],
            args: [CallArg(label: nil, mode: .borrow, value: expr)]
        )
    }

    private static func rewriteDeclRefinements(
        _ decl: Decl,
        tables: RefinementTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> Decl? {
        switch decl {
            case .typeAlias:
                return nil
            case .function(let fn):
                return .function(rewriteFunctionRefinements(fn, tables: tables, diagnostics: &diagnostics))
            case .structDecl(let s):
                return .structDecl(rewriteStructRefinements(s, tables: tables, diagnostics: &diagnostics))
            case .enumDecl(let e):
                return .enumDecl(rewriteEnumRefinements(e, tables: tables, diagnostics: &diagnostics))
            case .extendDecl(let ext):
                return .extendDecl(
                    ExtendDecl(
                        targetTypeName: ext.targetTypeName,
                        genericParams: ext.genericParams,
                        isolation: ext.isolation,
                        conformances: ext.conformances,
                        whereConstraints: ext.whereConstraints,
                        methods: ext.methods.map {
                            rewriteFunctionRefinements($0, tables: tables, diagnostics: &diagnostics)
                        }
                    )
                )
            case .testDecl(let t):
                return .testDecl(rewriteTestRefinements(t, tables: tables, diagnostics: &diagnostics))
            case .suiteDecl(let suite):
                return .suiteDecl(
                    SuiteDecl(
                        name: suite.name,
                        isSerialized: suite.isSerialized,
                        tests: suite.tests.map { rewriteTestRefinements($0, tables: tables, diagnostics: &diagnostics) }
                    )
                )
            default:
                return decl
        }
    }

    private static func rewriteTestRefinements(
        _ t: TestDecl,
        tables: RefinementTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> TestDecl {
        TestDecl(
            name: t.name,
            isSerialized: t.isSerialized,
            isAsync: t.isAsync,
            isThrows: t.isThrows,
            paramName: t.paramName,
            paramCases: t.paramCases,
            body: rewriteBlockRefinements(
                t.body,
                fnName: "test \"\(t.name)\"",
                tables: tables,
                diagnostics: &diagnostics
            )
        )
    }

    private static func substAliasType(_ ty: TypeExpr, aliases: [String: TypeExpr]) -> TypeExpr {
        switch ty {
            case .named(let n, let args):
                if args.isEmpty, let target = aliases[n] { return target }
                return .named(name: n, args: args.map { substAliasType($0, aliases: aliases) })
            case .optional(let inner):
                return .optional(substAliasType(inner, aliases: aliases))
            case .secret(let inner):
                return .secret(substAliasType(inner, aliases: aliases))
            case .untrusted(let inner):
                return .untrusted(substAliasType(inner, aliases: aliases))
            case .linear(let inner):
                return .linear(substAliasType(inner, aliases: aliases))
            case .fnType(let iso, let a, let th, let params, let ret):
                return .fnType(
                    isolation: iso,
                    isAsync: a,
                    isThrows: th,
                    params: params.map { substAliasType($0, aliases: aliases) },
                    result: substAliasType(ret, aliases: aliases)
                )
            case .comptimeFun, .intConstant:
                return ty
        }
    }

    private static func aliasNameOf(_ ty: TypeExpr) -> String? {
        switch ty {
            case .named(let n, let args) where args.isEmpty: return n
            case .secret(let i), .untrusted(let i): return aliasNameOf(i)
            default: return nil
        }
    }

    private static func substRefinementVar(_ expr: Expr, replacement: Expr) -> Expr {
        switch expr {
            case .ident("value"), .ident("self"):
                return replacement
            case .unary(let op, let inner):
                return .unary(op, substRefinementVar(inner, replacement: replacement))
            case .binary(let op, let lhs, let rhs):
                return .binary(
                    op,
                    substRefinementVar(lhs, replacement: replacement),
                    substRefinementVar(rhs, replacement: replacement)
                )
            case .cast(let inner, let ty):
                return .cast(substRefinementVar(inner, replacement: replacement), ty)
            default:
                return expr
        }
    }

    private static func evalStaticBool(_ expr: Expr) -> Bool? {
        switch expr {
            case .boolLit(let b): return b
            case .unary(.not, let inner): return evalStaticBool(inner).map { !$0 }
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .and:
                        guard let l = evalStaticBool(lhs), let r = evalStaticBool(rhs) else { return nil }
                        return l && r
                    case .or:
                        guard let l = evalStaticBool(lhs), let r = evalStaticBool(rhs) else { return nil }
                        return l || r
                    case .eq, .ne, .lt, .le, .gt, .ge:
                        guard let l = evalConstInt(lhs), let r = evalConstInt(rhs) else { return nil }
                        switch op {
                            case .eq: return l == r
                            case .ne: return l != r
                            case .lt: return l < r
                            case .le: return l <= r
                            case .gt: return l > r
                            case .ge: return l >= r
                            default: return nil
                        }
                    default: return nil
                }
            default: return nil
        }
    }

    private static func rewriteFunctionRefinements(
        _ fn: FunctionDecl,
        tables: RefinementTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> FunctionDecl {
        var extraRequires: [Expr] = []
        var extraEnsures: [Expr] = []
        let newParams = fn.params.map { p -> ParamDecl in
            if let aName = aliasNameOf(p.type), let pPreds = tables.preds[aName] {
                for pred in pPreds { extraRequires.append(substRefinementVar(pred, replacement: .ident(p.name))) }
            }
            return ParamDecl(
                externalLabel: p.externalLabel,
                name: p.name,
                mode: p.mode,
                type: substAliasType(p.type, aliases: tables.aliases),
                defaultValue: p.defaultValue,
                isGhost: p.isGhost,
                isVariadic: p.isVariadic
            )
        }
        if let retTy = fn.returnType, let aName = aliasNameOf(retTy), let rPreds = tables.preds[aName] {
            for pred in rPreds { extraEnsures.append(substRefinementVar(pred, replacement: .ident("result"))) }
        }
        let newSpec: SpecBlock?
        if extraRequires.isEmpty && extraEnsures.isEmpty {
            newSpec = fn.spec
        } else {
            let base =
                fn.spec ?? SpecBlock(effects: [], requires: [], ensures: [], invariants: [], limits: [], proves: [])
            newSpec = SpecBlock(
                effects: base.effects,
                requires: base.requires + extraRequires,
                ensures: base.ensures + extraEnsures,
                invariants: base.invariants,
                limits: base.limits,
                proves: base.proves
            )
        }
        return FunctionDecl(
            visibility: fn.visibility,
            isNative: fn.isNative,
            nativeABI: fn.nativeABI,
            isAsync: fn.isAsync,
            isThrows: fn.isThrows,
            thrownType: fn.thrownType.map { substAliasType($0, aliases: tables.aliases) },
            isolation: fn.isolation,
            target: fn.target,
            name: fn.name,
            genericParams: fn.genericParams,
            params: newParams,
            returnType: fn.returnType.map { substAliasType($0, aliases: tables.aliases) },
            spec: newSpec,
            body: rewriteBlockRefinements(fn.body, fnName: fn.name, tables: tables, diagnostics: &diagnostics)
        )
    }

    private static func rewriteStructRefinements(
        _ s: StructDecl,
        tables: RefinementTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> StructDecl {
        StructDecl(
            visibility: s.visibility,
            isLinear: s.isLinear,
            isPacked: s.isPacked,
            isObservable: s.isObservable,
            isLocal: s.isLocal,
            isolation: s.isolation,
            name: s.name,
            genericParams: s.genericParams,
            conformances: s.conformances,
            typeAliases: s.typeAliases.mapValues { substAliasType($0, aliases: tables.aliases) },
            fields: s.fields.map {
                FieldDecl(
                    visibility: $0.visibility,
                    isMutable: $0.isMutable,
                    name: $0.name,
                    type: substAliasType($0.type, aliases: tables.aliases),
                    defaultValue: $0.defaultValue
                )
            },
            methods: s.methods.map { rewriteFunctionRefinements($0, tables: tables, diagnostics: &diagnostics) }
        )
    }

    private static func rewriteEnumRefinements(
        _ e: EnumDecl,
        tables: RefinementTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> EnumDecl {
        EnumDecl(
            isPublic: e.isPublic,
            isLinear: e.isLinear,
            isPacked: e.isPacked,
            name: e.name,
            genericParams: e.genericParams,
            rawType: e.rawType.map { substAliasType($0, aliases: tables.aliases) },
            cases: e.cases.map { c in
                EnumCaseDecl(
                    name: c.name,
                    payload: c.payload.map {
                        EnumPayloadField(label: $0.label, type: substAliasType($0.type, aliases: tables.aliases))
                    },
                    rawValue: c.rawValue
                )
            },
            methods: e.methods.map { rewriteFunctionRefinements($0, tables: tables, diagnostics: &diagnostics) }
        )
    }

    private struct RefinedBindSpec {
        let isVar: Bool
        let name: String
        let ty: TypeExpr?
        let val: Expr
    }

    private static func rewriteRefinedBind(
        _ bind: RefinedBindSpec,
        fnName: String,
        tables: RefinementTables,
        varStructType: inout [String: String],
        diagnostics: inout [CheckDiagnostic]
    ) -> Stmt {
        if let ty = bind.ty {
            checkConstRefinement(ty: ty, val: bind.val, fnName: fnName, preds: tables.preds, diagnostics: &diagnostics)
            if case .named(let tn, _) = ty { varStructType[bind.name] = tn }
        } else if case .call(.ident(let tn), _, _) = bind.val {
            varStructType[bind.name] = tn
        }
        var newVal = rewriteExprRefinements(bind.val, fnName: fnName, tables: tables, diagnostics: &diagnostics)
        if let ty = bind.ty, let aName = aliasNameOf(ty), tables.preds[aName] != nil {
            newVal = wrapWithRefinementGuard(newVal, aliasName: aName)
        }
        let subTy = bind.ty.map { substAliasType($0, aliases: tables.aliases) }
        return bind.isVar
            ? .varBind(name: bind.name, type: subTy, value: newVal)
            : .letBind(name: bind.name, type: subTy, value: newVal)
    }

    private static func rewriteBlockRefinements(
        _ block: BlockExpr,
        fnName: String,
        tables: RefinementTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> BlockExpr {
        var varStructType: [String: String] = [:]
        let stmts = block.statements.map { stmt -> Stmt in
            switch stmt {
                case .letBind(let n, let ty, let val):
                    return rewriteRefinedBind(
                        RefinedBindSpec(isVar: false, name: n, ty: ty, val: val),
                        fnName: fnName,
                        tables: tables,
                        varStructType: &varStructType,
                        diagnostics: &diagnostics
                    )
                case .varBind(let n, let ty, let val):
                    return rewriteRefinedBind(
                        RefinedBindSpec(isVar: true, name: n, ty: ty, val: val),
                        fnName: fnName,
                        tables: tables,
                        varStructType: &varStructType,
                        diagnostics: &diagnostics
                    )
                case .memberAssign(let target, let field, let op, let val):
                    var newVal = rewriteExprRefinements(val, fnName: fnName, tables: tables, diagnostics: &diagnostics)
                    if op == .set, let sName = varStructType[target],
                        let ref = tables.structFieldRefs[sName]?.first(where: { $0.field == field })
                    {
                        checkAliasConstValue(
                            aliasName: ref.aliasName,
                            val: val,
                            fnName: fnName,
                            preds: tables.preds,
                            diagnostics: &diagnostics
                        )
                        newVal = wrapWithRefinementGuard(newVal, aliasName: ref.aliasName)
                    }
                    return .memberAssign(
                        target: target,
                        field: field,
                        op: op,
                        value: newVal
                    )
                case .expr(let e):
                    return .expr(rewriteExprRefinements(e, fnName: fnName, tables: tables, diagnostics: &diagnostics))
                case .returnStmt(let e?):
                    return .returnStmt(
                        rewriteExprRefinements(e, fnName: fnName, tables: tables, diagnostics: &diagnostics)
                    )
                default:
                    return stmt
            }
        }
        let trail = block.trailingExpr.map {
            rewriteExprRefinements($0, fnName: fnName, tables: tables, diagnostics: &diagnostics)
        }
        return BlockExpr(statements: stmts, trailingExpr: trail)
    }

    private static func checkConstRefinement(
        ty: TypeExpr,
        val: Expr,
        fnName: String,
        preds: [String: [Expr]],
        diagnostics: inout [CheckDiagnostic]
    ) {
        guard let aName = aliasNameOf(ty) else { return }
        checkAliasConstValue(aliasName: aName, val: val, fnName: fnName, preds: preds, diagnostics: &diagnostics)
    }

    private static func checkAliasConstValue(
        aliasName: String,
        val: Expr,
        fnName: String,
        preds: [String: [Expr]],
        diagnostics: inout [CheckDiagnostic]
    ) {
        guard let pList = preds[aliasName], let constVal = evalConstInt(val) else { return }
        for pred in pList where evalStaticBool(substRefinementVar(pred, replacement: .intLit(constVal))) == false {
            diagnostics.append(
                CheckDiagnostic(
                    message: "constant value \(constVal) violates refinement predicate of type '\(aliasName)'",
                    functionName: fnName
                )
            )
        }
    }

    private static func rewriteExprRefinements(
        _ expr: Expr,
        fnName: String,
        tables: RefinementTables,
        diagnostics: inout [CheckDiagnostic]
    ) -> Expr {
        switch expr {
            case .call(.ident(let sName), let gArgs, let args):
                let fRefs = tables.structFieldRefs[sName]
                let newArgs = args.enumerated()
                    .map { idx, arg -> CallArg in
                        var val = rewriteExprRefinements(
                            arg.value,
                            fnName: fnName,
                            tables: tables,
                            diagnostics: &diagnostics
                        )
                        if let fRefs {
                            let matched: String? =
                                if let lbl = arg.label {
                                    fRefs.first(where: { $0.field == lbl })?.aliasName
                                } else if idx < fRefs.count {
                                    fRefs[idx].aliasName
                                } else { nil }
                            if let aName = matched {
                                checkAliasConstValue(
                                    aliasName: aName,
                                    val: arg.value,
                                    fnName: fnName,
                                    preds: tables.preds,
                                    diagnostics: &diagnostics
                                )
                                val = wrapWithRefinementGuard(val, aliasName: aName)
                            }
                        }
                        return CallArg(label: arg.label, mode: arg.mode, value: val, isSpread: arg.isSpread)
                    }
                return .call(callee: .ident(sName), genericArgs: gArgs, args: newArgs)
            case .cast(let inner, let ty):
                return .cast(
                    rewriteExprRefinements(inner, fnName: fnName, tables: tables, diagnostics: &diagnostics),
                    substAliasType(ty, aliases: tables.aliases)
                )
            case .ifExpr(let c, let t, let e):
                return .ifExpr(
                    cond: rewriteExprRefinements(c, fnName: fnName, tables: tables, diagnostics: &diagnostics),
                    thenBranch: rewriteBlockRefinements(t, fnName: fnName, tables: tables, diagnostics: &diagnostics),
                    elseBranch: e.map {
                        rewriteBlockRefinements($0, fnName: fnName, tables: tables, diagnostics: &diagnostics)
                    }
                )
            case .block(let b):
                return .block(rewriteBlockRefinements(b, fnName: fnName, tables: tables, diagnostics: &diagnostics))
            default:
                return expr
        }
    }
}
