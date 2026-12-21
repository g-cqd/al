internal import AlParse

extension Checker {
    struct OverloadRewriteCtx {
        let enclosingType: String?
        let env: [String: String]
        let table: OverloadTable
        /// The enclosing function's `throws(E)` type: the contextual type of `throw .case`.
        var thrownType: TypeExpr?

        func withEnv(_ newEnv: [String: String]) -> OverloadRewriteCtx {
            OverloadRewriteCtx(enclosingType: enclosingType, env: newEnv, table: table, thrownType: thrownType)
        }
    }

    static func rewriteOverloadDecl(
        _ decl: Decl,
        table: OverloadTable,
        mangledMap: [String: [String]],
        cursors: inout [String: Int]
    ) -> Decl {
        switch decl {
            case .function(let fn):
                let newName = nextMangledName(key: fn.name, fallback: fn.name, map: mangledMap, cursors: &cursors)
                return .function(rewriteOverloadFn(fn, newName: newName, enclosingType: nil, table: table))
            case .structDecl(let sd):
                return .structDecl(rewriteOverloadStruct(sd, table: table, map: mangledMap, cursors: &cursors))
            case .extendDecl(let ed):
                let methods = ed.methods.map { m in
                    let n = nextMangledName(
                        key: "\(ed.targetTypeName).\(m.name)",
                        fallback: m.name,
                        map: mangledMap,
                        cursors: &cursors
                    )
                    return rewriteOverloadFn(m, newName: n, enclosingType: ed.targetTypeName, table: table)
                }
                return .extendDecl(
                    ExtendDecl(
                        targetTypeName: ed.targetTypeName,
                        genericParams: ed.genericParams,
                        isolation: ed.isolation,
                        conformances: ed.conformances,
                        whereConstraints: ed.whereConstraints,
                        methods: methods
                    )
                )
            case .enumDecl(let ed):
                let methods = ed.methods.map { m in
                    let n = nextMangledName(
                        key: "\(ed.name).\(m.name)",
                        fallback: m.name,
                        map: mangledMap,
                        cursors: &cursors
                    )
                    return rewriteOverloadFn(m, newName: n, enclosingType: ed.name, table: table)
                }
                return .enumDecl(
                    EnumDecl(
                        isPublic: ed.isPublic,
                        isLinear: ed.isLinear,
                        isPacked: ed.isPacked,
                        name: ed.name,
                        genericParams: ed.genericParams,
                        rawType: ed.rawType,
                        cases: ed.cases,
                        methods: methods
                    )
                )
            case .testDecl(let td):
                return .testDecl(rewriteOverloadTest(td, table: table))
            case .suiteDecl(let suite):
                return .suiteDecl(
                    SuiteDecl(
                        name: suite.name,
                        isSerialized: suite.isSerialized,
                        tests: suite.tests.map { rewriteOverloadTest($0, table: table) }
                    )
                )
            default:
                return decl
        }
    }

    static func rewriteOverloadStruct(
        _ sd: StructDecl,
        table: OverloadTable,
        map: [String: [String]],
        cursors: inout [String: Int]
    ) -> StructDecl {
        let methods = sd.methods.map { m in
            let n = nextMangledName(key: "\(sd.name).\(m.name)", fallback: m.name, map: map, cursors: &cursors)
            return rewriteOverloadFn(m, newName: n, enclosingType: sd.name, table: table)
        }
        return StructDecl(
            visibility: sd.visibility,
            isLinear: sd.isLinear,
            isPacked: sd.isPacked,
            isLocal: sd.isLocal,
            isImportedSpecialization: sd.isImportedSpecialization,
            isolation: sd.isolation,
            name: sd.name,
            genericParams: sd.genericParams,
            conformances: sd.conformances,
            typeAliases: sd.typeAliases,
            fields: sd.fields,
            methods: methods,
            invariants: sd.invariants
        )
    }

    static func nextMangledName(
        key: String,
        fallback: String,
        map: [String: [String]],
        cursors: inout [String: Int]
    ) -> String {
        let idx = cursors[key, default: 0]
        cursors[key] = idx + 1
        return map[key]?[idx] ?? fallback
    }

    static func rewriteOverloadTest(_ td: TestDecl, table: OverloadTable) -> TestDecl {
        let ctx = OverloadRewriteCtx(enclosingType: nil, env: [:], table: table)
        let body = rewriteOverloadBlock(td.body, ctx: ctx, returnType: .named(name: "bool", args: []))
        return TestDecl(
            name: td.name,
            isSerialized: td.isSerialized,
            isAsync: td.isAsync,
            isThrows: td.isThrows,
            paramName: td.paramName,
            paramCases: td.paramCases,
            body: body
        )
    }

    static func rewriteOverloadFn(
        _ fn: FunctionDecl,
        newName: String,
        enclosingType: String?,
        table: OverloadTable
    ) -> FunctionDecl {
        var env: [String: String] = [:]
        if let enc = enclosingType { env["self"] = enc }
        for p in fn.params {
            if let tn = overloadTypeBaseName(p.type) { env[p.name] = tn }
        }
        let ctx = OverloadRewriteCtx(enclosingType: enclosingType, env: env, table: table, thrownType: fn.thrownType)
        let body = rewriteOverloadBlock(fn.body, ctx: ctx, returnType: fn.returnType)
        let newSpec: SpecBlock? = fn.spec.map { sp in
            var sEnv = env
            if let rt = fn.returnType.flatMap(overloadTypeBaseName) { sEnv["result"] = rt }
            let sCtx = ctx.withEnv(sEnv)
            return SpecBlock(
                effects: sp.effects,
                requires: sp.requires.map { rewriteOverloadExpr($0, ctx: sCtx, expectedType: nil) },
                ensures: sp.ensures.map { rewriteOverloadExpr($0, ctx: sCtx, expectedType: nil) },
                invariants: sp.invariants.map { rewriteOverloadExpr($0, ctx: sCtx, expectedType: nil) },
                limits: sp.limits.map { rewriteOverloadExpr($0, ctx: sCtx, expectedType: nil) },
                proves: sp.proves.map { rewriteOverloadExpr($0, ctx: sCtx, expectedType: nil) }
            )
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
            name: newName,
            genericParams: fn.genericParams,
            params: fn.params,
            returnType: fn.returnType,
            spec: newSpec,
            body: body,
            isStatic: fn.isStatic,
            attributes: fn.attributes
        )
    }

    static func rewriteOverloadBlock(
        _ block: BlockExpr,
        ctx: OverloadRewriteCtx,
        returnType: TypeExpr?
    ) -> BlockExpr {
        var localEnv = ctx.env
        let newStmts = block.statements.map { stmt in
            rewriteOverloadStmt(stmt, ctx: ctx, env: &localEnv, returnType: returnType)
        }
        let endCtx = ctx.withEnv(localEnv)
        let newTrailing = block.trailingExpr.map { rewriteOverloadExpr($0, ctx: endCtx, expectedType: returnType) }
        return BlockExpr(statements: newStmts, trailingExpr: newTrailing, isUnsafe: block.isUnsafe)
    }

    static func rewriteOverloadStmt(
        _ stmt: Stmt,
        ctx outer: OverloadRewriteCtx,
        env: inout [String: String],
        returnType: TypeExpr?
    ) -> Stmt {
        let ctx = outer.withEnv(env)
        let table = outer.table
        switch stmt {
            case .letBind(let n, let ty, let val):
                return .letBind(name: n, type: ty, value: rewriteOverloadBinding(n, ty, val, ctx: ctx, env: &env))
            case .varBind(let n, let ty, let val):
                return .varBind(name: n, type: ty, value: rewriteOverloadBinding(n, ty, val, ctx: ctx, env: &env))
            case .asyncLetBind(let n, let ty, let val):
                return .asyncLetBind(name: n, type: ty, value: rewriteOverloadBinding(n, ty, val, ctx: ctx, env: &env))
            case .ghostBind(let n, let ty, let val):
                return .ghostBind(name: n, type: ty, value: rewriteOverloadBinding(n, ty, val, ctx: ctx, env: &env))
            case .assign(let t, let op, let val):
                let expTy = env[t].map { TypeExpr.named(name: $0, args: []) }
                return .assign(target: t, op: op, value: rewriteOverloadExpr(val, ctx: ctx, expectedType: expTy))
            case .memberAssign(let t, let f, let op, let val):
                let fTy = env[t].flatMap { tn in table.structFields[tn]?.first(where: { $0.name == f })?.type }
                return .memberAssign(
                    target: t,
                    field: f,
                    op: op,
                    value: rewriteOverloadExpr(val, ctx: ctx, expectedType: fTy)
                )
            case .indexAssign(let t, let idx, let val):
                return .indexAssign(
                    target: t,
                    index: rewriteOverloadExpr(idx, ctx: ctx, expectedType: nil),
                    value: rewriteOverloadExpr(val, ctx: ctx, expectedType: nil)
                )
            case .returnStmt(let val):
                return .returnStmt(val.map { rewriteOverloadExpr($0, ctx: ctx, expectedType: returnType) })
            case .throwStmt(let val):
                return .throwStmt(rewriteOverloadExpr(val, ctx: ctx, expectedType: ctx.thrownType))
            case .forRange(let l):
                var loopEnv = env
                loopEnv[l.binding] = "usize"
                return .forRange(
                    ForRangeStmt(
                        binding: l.binding,
                        start: rewriteOverloadExpr(l.start, ctx: ctx, expectedType: nil),
                        end: rewriteOverloadExpr(l.end, ctx: ctx, expectedType: nil),
                        inclusive: l.inclusive,
                        invariant: l.invariant.map { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) },
                        limit: l.limit.map { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) },
                        body: rewriteOverloadBlock(l.body, ctx: ctx.withEnv(loopEnv), returnType: returnType)
                    )
                )
            case .forCond(let l):
                return .forCond(
                    ForCondStmt(
                        cond: rewriteOverloadExpr(l.cond, ctx: ctx, expectedType: nil),
                        invariant: l.invariant.map { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) },
                        limit: l.limit.map { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) },
                        body: rewriteOverloadBlock(l.body, ctx: ctx, returnType: returnType)
                    )
                )
            case .forIn(let l):
                let rw = { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) }
                let body = rewriteOverloadBlock(l.body, ctx: ctx, returnType: returnType)
                let fi = ForInStmt(
                    binding: l.binding,
                    collection: rw(l.collection),
                    invariant: l.invariant.map(rw),
                    limit: l.limit.map(rw),
                    body: body
                )
                return .forIn(fi)
            case .deferStmt(let onErr, let errB, let body):
                return .deferStmt(
                    onError: onErr,
                    errorBinding: errB,
                    body: rewriteOverloadBlock(body, ctx: ctx, returnType: nil)
                )
            case .expr(let e):
                return .expr(rewriteOverloadExpr(e, ctx: ctx, expectedType: nil))
            case .breakStmt, .continueStmt:
                return stmt
        }
    }

    /// Rewrites a binding's value against its declared type and records the bound name's type.
    static func rewriteOverloadBinding(
        _ name: String,
        _ ty: TypeExpr?,
        _ val: Expr,
        ctx: OverloadRewriteCtx,
        env: inout [String: String]
    ) -> Expr {
        let rv = rewriteOverloadExpr(val, ctx: ctx, expectedType: ty)
        if let tn = ty.flatMap(overloadTypeBaseName) ?? inferOverloadTypeName(rv, ctx: ctx) { env[name] = tn }
        return rv
    }

    static func rewriteOverloadExpr(_ expr: Expr, ctx: OverloadRewriteCtx, expectedType: TypeExpr?) -> Expr {
        switch expr {
            case .contextualMember(let mName, let mArgs):
                return resolveContextualMember(name: mName, args: mArgs, expectedType: expectedType, ctx: ctx)
            case .call(let callee, let gArgs, let args):
                return rewriteOverloadCall(callee: callee, gArgs: gArgs, args: args, ctx: ctx)
            case .member(let base, let name):
                return .member(base: rewriteOverloadExpr(base, ctx: ctx, expectedType: nil), name: name)
            case .index(let base, let idx):
                let rw = { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) }
                return .index(base: rw(base), index: rw(idx))
            case .slice(let base, let start, let end, let inc):
                let rw = { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) }
                return .slice(base: rw(base), start: start.map(rw), end: end.map(rw), inclusive: inc)
            case .arrayLit(let elems):
                return .arrayLit(elems.map { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) })
            case .dictLit(let entries):
                let rw = { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) }
                return .dictLit(entries.map { DictEntry(key: rw($0.key), value: rw($0.value)) })
            case .tupleLit(let elems):
                let rw = { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) }
                return .tupleLit(elems.map { TupleExprElement(label: $0.label, value: rw($0.value)) })
            case .range(let lo, let hi, let inc):
                let rw = { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) }
                return .range(start: rw(lo), end: rw(hi), inclusive: inc)
            case .spread(let inner):
                return .spread(rewriteOverloadExpr(inner, ctx: ctx, expectedType: nil))
            case .binary(let op, let lhs, let rhs):
                return rewriteOverloadBinary(op: op, lhs: lhs, rhs: rhs, ctx: ctx)
            case .unary(let op, let inner):
                return .unary(op, rewriteOverloadExpr(inner, ctx: ctx, expectedType: nil))
            case .cast(let inner, let ty):
                return .cast(rewriteOverloadExpr(inner, ctx: ctx, expectedType: nil), ty)
            case .tryExpr(let inner):
                return .tryExpr(rewriteOverloadExpr(inner, ctx: ctx, expectedType: expectedType))
            case .tryPropagate(let inner):
                return .tryPropagate(rewriteOverloadExpr(inner, ctx: ctx, expectedType: expectedType))
            case .awaitExpr(let inner):
                return .awaitExpr(rewriteOverloadExpr(inner, ctx: ctx, expectedType: expectedType))
            case .moveExpr(let inner):
                return .moveExpr(rewriteOverloadExpr(inner, ctx: ctx, expectedType: expectedType))
            case .mutExpr(let inner):
                return .mutExpr(rewriteOverloadExpr(inner, ctx: ctx, expectedType: expectedType))
            case .ifExpr, .switchExpr, .doCatch, .closure, .block, .contextualInit:
                return rewriteCompoundOverloadExpr(expr, ctx: ctx, expectedType: expectedType)
            default:
                return expr
        }
    }

    static func rewriteCompoundOverloadExpr(
        _ expr: Expr,
        ctx: OverloadRewriteCtx,
        expectedType: TypeExpr?
    ) -> Expr {
        switch expr {
            case .ifExpr(let c, let tb, let eb):
                return .ifExpr(
                    cond: rewriteOverloadExpr(c, ctx: ctx, expectedType: nil),
                    thenBranch: rewriteOverloadBlock(tb, ctx: ctx, returnType: expectedType),
                    elseBranch: eb.map { rewriteOverloadBlock($0, ctx: ctx, returnType: expectedType) }
                )
            case .switchExpr(let subj, let arms):
                let rs = rewriteOverloadExpr(subj, ctx: ctx, expectedType: nil)
                let rArms = arms.map {
                    SwitchArm(
                        patterns: $0.patterns,
                        guardExpr: $0.guardExpr.map { rewriteOverloadExpr($0, ctx: ctx, expectedType: nil) },
                        isDefault: $0.isDefault,
                        body: rewriteOverloadBlock($0.body, ctx: ctx, returnType: expectedType)
                    )
                }
                return .switchExpr(subject: rs, arms: rArms)
            case .doCatch(let body, let errVar, let handler):
                return .doCatch(
                    body: rewriteOverloadBlock(body, ctx: ctx, returnType: expectedType),
                    errorBinding: errVar,
                    catchBody: rewriteOverloadBlock(handler, ctx: ctx, returnType: expectedType)
                )
            case .closure(let params, let body):
                return .closure(params: params, body: rewriteOverloadBlock(body, ctx: ctx, returnType: nil))
            case .block(let b):
                return .block(rewriteOverloadBlock(b, ctx: ctx, returnType: expectedType))
            case .contextualInit(let args):
                return .contextualInit(
                    args.map {
                        CallArg(
                            label: $0.label,
                            mode: $0.mode,
                            value: rewriteOverloadExpr($0.value, ctx: ctx, expectedType: nil)
                        )
                    }
                )
            default:
                return expr
        }
    }
}
