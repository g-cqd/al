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
            case .deferStmt(_, let body):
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
}
