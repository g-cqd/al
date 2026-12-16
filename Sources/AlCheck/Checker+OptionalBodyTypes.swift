internal import AlParse

/// Statement & expression optional-type rewriting helpers backing `Checker.normalizeOptionals`.
extension Checker {
    struct OptionalTypeRewriteCtx {
        let genericSet: Set<String>
        let thrownType: TypeExpr?
        let knownFnThrown: [String: TypeExpr]
    }

    static func collectThrownTypeExprs(
        decls: [Decl],
        specializedStructs: [StructDecl],
        specializedFunctions: [FunctionDecl]
    ) -> [String: TypeExpr] {
        var map: [String: TypeExpr] = [:]
        func add(_ name: String, _ fn: FunctionDecl) {
            if fn.isThrows { map[name] = fn.thrownType ?? .named(name: "i32", args: []) }
        }
        for d in decls {
            switch d {
                case .function(let fn): add(fn.name, fn)
                case .structDecl(let s):
                    for m in s.methods { add("\(s.name).\(m.name)", m) }
                case .enumDecl(let e):
                    for m in e.methods { add("\(e.name).\(m.name)", m) }
                case .extendDecl(let ext):
                    for m in ext.methods { add("\(ext.targetTypeName).\(m.name)", m) }
                case .actorDecl(let a):
                    for m in a.methods { add("\(a.name).\(m.name)", m) }
                default: break
            }
        }
        for s in specializedStructs {
            for m in s.methods { add("\(s.name).\(m.name)", m) }
        }
        for fn in specializedFunctions { add(fn.name, fn) }
        return map
    }

    static func inferDoBlockThrownTypeExpr(
        _ block: BlockExpr,
        knownFnThrown: [String: TypeExpr]
    ) -> TypeExpr? {
        func scanExpr(_ e: Expr) -> TypeExpr? {
            switch e {
                case .tryExpr(let inner), .awaitExpr(let inner):
                    return scanExpr(inner)
                case .call(let callee, _, let args):
                    if case .ident(let fn) = callee, let t = knownFnThrown[fn] { return t }
                    if case .member(.ident(let base), let m) = callee, let t = knownFnThrown["\(base).\(m)"] {
                        return t
                    }
                    for a in args { if let t = scanExpr(a.value) { return t } }
                    return scanExpr(callee)
                case .ifExpr(let c, let t, let eb):
                    return scanExpr(c) ?? scanBlock(t) ?? eb.flatMap(scanBlock)
                case .block(let b):
                    return scanBlock(b)
                default:
                    return nil
            }
        }
        func scanBlock(_ b: BlockExpr) -> TypeExpr? {
            for stmt in b.statements {
                switch stmt {
                    case .throwStmt(let e):
                        if case .member(.ident(let enumName), _) = e { return .named(name: enumName, args: []) }
                        if case .call(.member(.ident(let enumName), _), _, _) = e {
                            return .named(name: enumName, args: [])
                        }
                    case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v),
                        .assign(_, _, let v), .memberAssign(_, _, _, let v), .indexAssign(_, _, let v), .expr(let v):
                        if let t = scanExpr(v) { return t }
                    case .forRange(let l):
                        if let t = scanBlock(l.body) { return t }
                    case .forCond(let l):
                        if let t = scanBlock(l.body) { return t }
                    case .forIn(let l):
                        if let t = scanBlock(l.body) { return t }
                    default: break
                }
            }
            return b.trailingExpr.flatMap(scanExpr)
        }
        return scanBlock(block)
    }

    static func rewriteBlockOptionalTypes(
        _ block: BlockExpr,
        ctx: OptionalTypeRewriteCtx,
        into synthesized: inout [String: TypeExpr]
    ) -> BlockExpr {
        let stmts = block.statements.map { rewriteStmtOptionalTypes($0, ctx: ctx, into: &synthesized) }
        let trail = block.trailingExpr.map { rewriteExprOptionalTypes($0, ctx: ctx, into: &synthesized) }
        return BlockExpr(statements: stmts, trailingExpr: trail, isUnsafe: block.isUnsafe)
    }

    private static func rewriteStmtOptionalTypes(
        _ stmt: Stmt,
        ctx: OptionalTypeRewriteCtx,
        into synthesized: inout [String: TypeExpr]
    ) -> Stmt {
        switch stmt {
            case .letBind(let n, let ty, let v):
                return .letBind(
                    name: n,
                    type: ty.map { rewriteOptTypeExpr($0, genericSet: ctx.genericSet, into: &synthesized) },
                    value: rewriteExprOptionalTypes(v, ctx: ctx, into: &synthesized)
                )
            case .varBind(let n, let ty, let v):
                return .varBind(
                    name: n,
                    type: ty.map { rewriteOptTypeExpr($0, genericSet: ctx.genericSet, into: &synthesized) },
                    value: rewriteExprOptionalTypes(v, ctx: ctx, into: &synthesized)
                )
            case .deferStmt(let onErr, let errBinding, let body):
                if errBinding != nil {
                    let inner = ctx.thrownType ?? .named(name: "i32", args: [])
                    _ = rewriteOptTypeExpr(.optional(inner), genericSet: ctx.genericSet, into: &synthesized)
                }
                return .deferStmt(
                    onError: onErr,
                    errorBinding: errBinding,
                    body: rewriteBlockOptionalTypes(body, ctx: ctx, into: &synthesized)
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
                        body: rewriteBlockOptionalTypes(l.body, ctx: ctx, into: &synthesized)
                    )
                )
            case .forCond(let l):
                return .forCond(
                    ForCondStmt(
                        cond: l.cond,
                        invariant: l.invariant,
                        limit: l.limit,
                        body: rewriteBlockOptionalTypes(l.body, ctx: ctx, into: &synthesized)
                    )
                )
            case .forIn(let l):
                return .forIn(
                    ForInStmt(
                        binding: l.binding,
                        collection: l.collection,
                        invariant: l.invariant,
                        limit: l.limit,
                        body: rewriteBlockOptionalTypes(l.body, ctx: ctx, into: &synthesized)
                    )
                )
            case .expr(let e):
                return .expr(rewriteExprOptionalTypes(e, ctx: ctx, into: &synthesized))
            case .returnStmt(let e?):
                return .returnStmt(rewriteExprOptionalTypes(e, ctx: ctx, into: &synthesized))
            default:
                return stmt
        }
    }

    static func rewriteExprOptionalTypes(
        _ expr: Expr,
        ctx: OptionalTypeRewriteCtx,
        into synthesized: inout [String: TypeExpr]
    ) -> Expr {
        switch expr {
            case .cast(let inner, let ty):
                return .cast(
                    rewriteExprOptionalTypes(inner, ctx: ctx, into: &synthesized),
                    rewriteOptTypeExpr(ty, genericSet: ctx.genericSet, into: &synthesized)
                )
            case .ifExpr(let c, let t, let e):
                return .ifExpr(
                    cond: rewriteExprOptionalTypes(c, ctx: ctx, into: &synthesized),
                    thenBranch: rewriteBlockOptionalTypes(t, ctx: ctx, into: &synthesized),
                    elseBranch: e.map { rewriteBlockOptionalTypes($0, ctx: ctx, into: &synthesized) }
                )
            case .switchExpr(let s, let arms):
                return .switchExpr(
                    subject: rewriteExprOptionalTypes(s, ctx: ctx, into: &synthesized),
                    arms: arms.map {
                        SwitchArm(
                            patterns: $0.patterns,
                            guardExpr: $0.guardExpr,
                            isDefault: $0.isDefault,
                            body: rewriteBlockOptionalTypes($0.body, ctx: ctx, into: &synthesized)
                        )
                    }
                )
            case .block(let b):
                return .block(rewriteBlockOptionalTypes(b, ctx: ctx, into: &synthesized))
            case .doCatch(let b, let eb, let c):
                let innerErr =
                    inferDoBlockThrownTypeExpr(b, knownFnThrown: ctx.knownFnThrown) ?? ctx.thrownType
                    ?? .named(name: "i32", args: [])
                let innerCtx = OptionalTypeRewriteCtx(
                    genericSet: ctx.genericSet,
                    thrownType: innerErr,
                    knownFnThrown: ctx.knownFnThrown
                )
                return .doCatch(
                    body: rewriteBlockOptionalTypes(b, ctx: innerCtx, into: &synthesized),
                    errorBinding: eb,
                    catchBody: rewriteBlockOptionalTypes(c, ctx: ctx, into: &synthesized)
                )
            default:
                return expr
        }
    }

    static func rewriteActorOptionalTypes(
        _ a: ActorDecl,
        knownFnThrown: [String: TypeExpr],
        into synthesized: inout [String: TypeExpr]
    ) -> ActorDecl {
        let gSet = Set(a.genericParams.map(\.name))
        return ActorDecl(
            isPublic: a.isPublic,
            isGlobal: a.isGlobal,
            name: a.name,
            genericParams: a.genericParams,
            conformances: a.conformances,
            fields: a.fields.map {
                FieldDecl(
                    visibility: $0.visibility,
                    isMutable: $0.isMutable,
                    name: $0.name,
                    type: rewriteOptTypeExpr($0.type, genericSet: gSet, into: &synthesized),
                    defaultValue: $0.defaultValue
                )
            },
            methods: a.methods.map {
                rewriteFnOptionalTypes(
                    $0,
                    genericParams: a.genericParams + $0.genericParams,
                    knownFnThrown: knownFnThrown,
                    into: &synthesized
                )
            },
            invariants: a.invariants
        )
    }

    static func rewriteActorOptionalBodies(_ a: ActorDecl, tables: inout OptionalRewriteTables) -> ActorDecl {
        ActorDecl(
            isPublic: a.isPublic,
            isGlobal: a.isGlobal,
            name: a.name,
            genericParams: a.genericParams,
            conformances: a.conformances,
            fields: a.fields,
            methods: a.methods.map { rewriteFnOptionalBody($0, enclosing: a.name, tables: &tables) },
            invariants: a.invariants
        )
    }

    static func rewriteEnumOptionalBodies(_ e: EnumDecl, tables: inout OptionalRewriteTables) -> EnumDecl {
        EnumDecl(
            isPublic: e.isPublic,
            isLinear: e.isLinear,
            isPacked: e.isPacked,
            name: e.name,
            genericParams: e.genericParams,
            rawType: e.rawType,
            cases: e.cases,
            methods: e.methods.map { rewriteFnOptionalBody($0, enclosing: e.name, tables: &tables) }
        )
    }

    static func rewriteExtendOptionalBodies(_ ext: ExtendDecl, tables: inout OptionalRewriteTables) -> ExtendDecl {
        ExtendDecl(
            targetTypeName: ext.targetTypeName,
            genericParams: ext.genericParams,
            isolation: ext.isolation,
            conformances: ext.conformances,
            whereConstraints: ext.whereConstraints,
            methods: ext.methods.map { rewriteFnOptionalBody($0, enclosing: ext.targetTypeName, tables: &tables) }
        )
    }
}
