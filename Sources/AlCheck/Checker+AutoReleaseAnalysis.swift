internal import AlParse

extension Checker {
    // MARK: - Escape / Explicit Consumption Analysis for Auto-Release

    static func isBindingConsumedOrEscaping(
        _ name: String,
        inStatements stmts: [Stmt],
        trailing: Expr?,
        env: [String: AlType],
        ctx: AutoReleaseContext
    ) -> Bool {
        if let trailing, exprTransfersOrConsumes(name, expr: trailing, isTailResult: true, env: env, ctx: ctx) {
            return true
        }
        for stmt in stmts where stmtConsumesOrEscapes(name, stmt: stmt, env: env, ctx: ctx) {
            return true
        }
        return false
    }

    private static func stmtConsumesOrEscapes(
        _ name: String,
        stmt: Stmt,
        env: [String: AlType],
        ctx: AutoReleaseContext
    ) -> Bool {
        switch stmt {
            case .returnStmt(let v):
                return v.map { exprTransfersOrConsumes(name, expr: $0, isTailResult: true, env: env, ctx: ctx) }
                    ?? false
            case .deferStmt(_, _, let body):
                return blockConsumesOrEscapes(name, block: body, isTailResult: false, env: env, ctx: ctx)
            case .letBind(_, _, let v), .varBind(_, _, let v), .asyncLetBind(_, _, let v):
                return exprTransfersOrConsumes(name, expr: v, isTailResult: true, env: env, ctx: ctx)
            case .ghostBind(_, _, let v):
                return exprTransfersOrConsumes(name, expr: v, isTailResult: false, env: env, ctx: ctx)
            case .assign(_, _, let v), .memberAssign(_, _, _, let v), .indexAssign(_, _, let v), .throwStmt(let v),
                .expr(let v):
                return exprTransfersOrConsumes(name, expr: v, isTailResult: false, env: env, ctx: ctx)
            case .forRange(let fr):
                return exprTransfersOrConsumes(name, expr: fr.start, isTailResult: false, env: env, ctx: ctx)
                    || exprTransfersOrConsumes(name, expr: fr.end, isTailResult: false, env: env, ctx: ctx)
                    || blockConsumesOrEscapes(name, block: fr.body, isTailResult: false, env: env, ctx: ctx)
            case .forCond(let fc):
                return exprTransfersOrConsumes(name, expr: fc.cond, isTailResult: false, env: env, ctx: ctx)
                    || blockConsumesOrEscapes(name, block: fc.body, isTailResult: false, env: env, ctx: ctx)
            case .forIn(let fi):
                return exprTransfersOrConsumes(name, expr: fi.collection, isTailResult: false, env: env, ctx: ctx)
                    || blockConsumesOrEscapes(name, block: fi.body, isTailResult: false, env: env, ctx: ctx)
            case .breakStmt, .continueStmt:
                return false
        }
    }

    private static func blockConsumesOrEscapes(
        _ name: String,
        block: BlockExpr,
        isTailResult: Bool,
        env: [String: AlType],
        ctx: AutoReleaseContext
    ) -> Bool {
        for s in block.statements where stmtConsumesOrEscapes(name, stmt: s, env: env, ctx: ctx) {
            return true
        }
        if let tr = block.trailingExpr {
            return exprTransfersOrConsumes(name, expr: tr, isTailResult: isTailResult, env: env, ctx: ctx)
        }
        return false
    }

    private static func exprTransfersOrConsumes(
        _ name: String,
        expr: Expr,
        isTailResult: Bool,
        env: [String: AlType],
        ctx: AutoReleaseContext
    ) -> Bool {
        switch expr {
            case .ident(let n):
                return isTailResult && n == name
            case .tryExpr(let inner), .awaitExpr(let inner):
                return exprTransfersOrConsumes(name, expr: inner, isTailResult: isTailResult, env: env, ctx: ctx)
            case .block(let b):
                return blockConsumesOrEscapes(name, block: b, isTailResult: isTailResult, env: env, ctx: ctx)
            case .ifExpr(let cond, let thenB, let elseB):
                if exprTransfersOrConsumes(name, expr: cond, isTailResult: false, env: env, ctx: ctx) { return true }
                if blockConsumesOrEscapes(name, block: thenB, isTailResult: isTailResult, env: env, ctx: ctx) {
                    return true
                }
                return elseB.map {
                    blockConsumesOrEscapes(name, block: $0, isTailResult: isTailResult, env: env, ctx: ctx)
                } ?? false
            case .switchExpr(let subj, let arms):
                if case .ident(let n) = subj, n == name, case .enumType = env[name] { return true }
                if exprTransfersOrConsumes(name, expr: subj, isTailResult: false, env: env, ctx: ctx) { return true }
                return arms.contains {
                    blockConsumesOrEscapes(name, block: $0.body, isTailResult: isTailResult, env: env, ctx: ctx)
                }
            case .doCatch(let tryB, _, let catchB):
                return blockConsumesOrEscapes(name, block: tryB, isTailResult: isTailResult, env: env, ctx: ctx)
                    || blockConsumesOrEscapes(name, block: catchB, isTailResult: isTailResult, env: env, ctx: ctx)
            case .closure(_, let body):
                return blockConsumesOrEscapes(name, block: body, isTailResult: false, env: env, ctx: ctx)
            case .call(let callee, _, let args):
                return callConsumesOrEscapes(name, callee: callee, args: args, env: env, ctx: ctx)
            case .binary(_, let l, let r):
                return exprTransfersOrConsumes(name, expr: l, isTailResult: false, env: env, ctx: ctx)
                    || exprTransfersOrConsumes(name, expr: r, isTailResult: false, env: env, ctx: ctx)
            case .unary(_, let inner), .cast(let inner, _), .member(let inner, _), .spread(let inner):
                return exprTransfersOrConsumes(name, expr: inner, isTailResult: false, env: env, ctx: ctx)
            case .index(let base, let idx):
                return exprTransfersOrConsumes(name, expr: base, isTailResult: false, env: env, ctx: ctx)
                    || exprTransfersOrConsumes(name, expr: idx, isTailResult: false, env: env, ctx: ctx)
            default:
                return false
        }
    }

    private static func callConsumesOrEscapes(
        _ name: String,
        callee: Expr,
        args: [CallArg],
        env: [String: AlType],
        ctx: AutoReleaseContext
    ) -> Bool {
        if case .member(.ident(let recv), let method) = callee, recv == name {
            if method == "release" { return true }
            if let ty = env[name], let tn = Checker.nominalTypeName(ty),
                ctx.tables.consumingMethods.contains("\(tn).\(method)")
            {
                return true
            }
        }
        let callKey = resolveCallKey(callee: callee, env: env)
        let movePositions = callKey.flatMap { ctx.moveParamPositions[$0] } ?? []
        let isStructOrEnumCtor: Bool = {
            if case .ident(let tn) = callee,
                ctx.tables.structLayouts[tn] != nil || ctx.tables.enumNames.contains(tn)
            {
                return true
            }
            if case .member(.ident(let en), _) = callee, ctx.tables.enumNames.contains(en) { return true }
            return false
        }()
        for (i, arg) in args.enumerated() {
            if case .ident(let argName) = arg.value, argName == name {
                if arg.mode == .move || isStructOrEnumCtor || movePositions.contains(i) { return true }
            }
            if exprTransfersOrConsumes(name, expr: arg.value, isTailResult: false, env: env, ctx: ctx) {
                return true
            }
        }
        return false
    }

    private static func resolveCallKey(callee: Expr, env: [String: AlType]) -> String? {
        switch callee {
            case .ident(let fn): return fn
            case .member(.ident(let base), let method):
                if let bt = env[base], let tn = Checker.nominalTypeName(bt) { return "\(tn).\(method)" }
                return "\(base).\(method)"
            case .member(.genericType(let base, let gArgs), let method):
                if let spec = Checker.specializedStructName(base, args: gArgs) { return "\(spec).\(method)" }
                return "\(base).\(method)"
            default:
                return nil
        }
    }

    static func rewriteStmtAutoRelease(
        _ stmt: Stmt,
        env: [String: AlType],
        inAsync: Bool,
        ctx: AutoReleaseContext
    ) -> Stmt {
        func rw(_ e: Expr, asyncCtx: Bool = inAsync) -> Expr {
            rewriteExprAutoRelease(e, env: env, inAsync: asyncCtx, ctx: ctx)
        }
        switch stmt {
            case .letBind(let n, let t, let v):
                return .letBind(name: n, type: t, value: rw(v))
            case .varBind(let n, let t, let v):
                return .varBind(name: n, type: t, value: rw(v))
            case .asyncLetBind(let n, let t, let v):
                return .asyncLetBind(name: n, type: t, value: rw(v, asyncCtx: true))
            case .ghostBind(let n, let t, let v):
                return .ghostBind(name: n, type: t, value: rw(v))
            case .assign(let n, let op, let v):
                return .assign(target: n, op: op, value: rw(v))
            case .memberAssign(let t, let field, let op, let v):
                return .memberAssign(target: t, field: field, op: op, value: rw(v))
            case .indexAssign(let t, let idx, let v):
                return .indexAssign(target: t, index: rw(idx), value: rw(v))
            case .returnStmt(let v):
                return .returnStmt(v.map { rw($0) })
            case .throwStmt(let v):
                return .throwStmt(rw(v))
            case .deferStmt(let onErr, let errBinding, let body):
                return .deferStmt(
                    onError: onErr,
                    errorBinding: errBinding,
                    body: rewriteBlockAutoRelease(body, env: env, inAsync: inAsync, ctx: ctx)
                )
            case .forRange, .forCond, .forIn:
                return rewriteLoopAutoRelease(stmt, env: env, inAsync: inAsync, ctx: ctx)
            case .expr(let e):
                return .expr(rw(e))
            case .breakStmt, .continueStmt:
                return stmt
        }
    }

    private static func rewriteLoopAutoRelease(
        _ stmt: Stmt,
        env: [String: AlType],
        inAsync: Bool,
        ctx: AutoReleaseContext
    ) -> Stmt {
        func rw(_ e: Expr) -> Expr { rewriteExprAutoRelease(e, env: env, inAsync: inAsync, ctx: ctx) }
        switch stmt {
            case .forRange(let fr):
                var loopEnv = env
                loopEnv[fr.binding] = .usize
                return .forRange(
                    ForRangeStmt(
                        binding: fr.binding,
                        start: rw(fr.start),
                        end: rw(fr.end),
                        inclusive: fr.inclusive,
                        invariant: fr.invariant,
                        limit: fr.limit,
                        body: rewriteBlockAutoRelease(fr.body, env: loopEnv, inAsync: inAsync, ctx: ctx)
                    )
                )
            case .forCond(let fc):
                return .forCond(
                    ForCondStmt(
                        cond: rw(fc.cond),
                        invariant: fc.invariant,
                        limit: fc.limit,
                        body: rewriteBlockAutoRelease(fc.body, env: env, inAsync: inAsync, ctx: ctx)
                    )
                )
            case .forIn(let fi):
                return .forIn(
                    ForInStmt(
                        binding: fi.binding,
                        collection: rw(fi.collection),
                        invariant: fi.invariant,
                        limit: fi.limit,
                        body: rewriteBlockAutoRelease(fi.body, env: env, inAsync: inAsync, ctx: ctx)
                    )
                )
            default:
                return stmt
        }
    }

    private static func isAutoReleaseTaskGroupRun(_ callee: Expr) -> Bool {
        if case .member(.genericType("TaskGroup", _), "run") = callee { return true }
        if case .member(.ident("TaskGroup"), "run") = callee { return true }
        return false
    }

    static func rewriteExprAutoRelease(
        _ expr: Expr,
        env: [String: AlType],
        inAsync: Bool,
        ctx: AutoReleaseContext
    ) -> Expr {
        func rw(_ e: Expr) -> Expr { rewriteExprAutoRelease(e, env: env, inAsync: inAsync, ctx: ctx) }
        func rwb(_ b: BlockExpr, asyncCtx: Bool = inAsync) -> BlockExpr {
            rewriteBlockAutoRelease(b, env: env, inAsync: asyncCtx, ctx: ctx)
        }
        switch expr {
            case .block(let b):
                return .block(rwb(b))
            case .ifExpr(let cond, let t, let e):
                return .ifExpr(cond: rw(cond), thenBranch: rwb(t), elseBranch: e.map { rwb($0) })
            case .switchExpr(let subj, let arms):
                return .switchExpr(
                    subject: rw(subj),
                    arms: arms.map { arm in
                        SwitchArm(
                            patterns: arm.patterns,
                            guardExpr: arm.guardExpr.map(rw),
                            isDefault: arm.isDefault,
                            body: rwb(arm.body)
                        )
                    }
                )
            case .doCatch(let tryB, let errName, let catchB):
                return .doCatch(body: rwb(tryB), errorBinding: errName, catchBody: rwb(catchB))
            case .call(let callee, let genArgs, let args):
                let taskArg = isAutoReleaseTaskGroupRun(callee)
                return .call(
                    callee: rw(callee),
                    genericArgs: genArgs,
                    args: args.map { arg in
                        if taskArg, case .closure(let params, let body) = arg.value {
                            return CallArg(
                                label: arg.label,
                                mode: arg.mode,
                                value: .closure(params: params, body: rwb(body, asyncCtx: true))
                            )
                        }
                        return CallArg(label: arg.label, mode: arg.mode, value: rw(arg.value))
                    }
                )
            case .closure(let params, let body):
                return .closure(params: params, body: rwb(body, asyncCtx: false))
            case .tryExpr(let inner):
                return .tryExpr(rw(inner))
            case .awaitExpr(let inner):
                return .awaitExpr(rw(inner))
            default:
                return expr
        }
    }
}
