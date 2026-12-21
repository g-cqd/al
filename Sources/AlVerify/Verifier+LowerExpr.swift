internal import AlCheck
internal import AlParse

extension Verifier {
    static func lowerExpr(
        _ expr: Expr,
        env: [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType = .i32
    ) -> String {
        if !ctx.selfChangesWithinExpression, let owner = ctx.enclosingType,
            ctx.structLayouts[owner]?.isActor == true, containsAwait(expr)
        {
            ctx.selfChangesWithinExpression = true
            defer { ctx.selfChangesWithinExpression = false }
            return lowerExpr(expr, env: env, ctx: &ctx, hint: hint)
        }
        let width = hint.portableBitWidth ?? 32
        switch expr {
            case .intLit(let val): return bvConst(val, width: width)
            case .bigIntLit(let val): return bvConst(val, width: width)
            case .boolLit(let b): return b ? "true" : "false"
            case .charLit(let c): return bvConst(Int64(c), width: 8)
            case .ident(let name):
                return lowerIdentOrConst(name, env: env, ctx: &ctx)
            case .member(.ident(let base), let field):
                return lowerMemberOrConst(base: base, field: field, env: env, ctx: &ctx, hint: hint)
            case .member(let baseExpr, let field):
                if let key = flattenMemberPath(baseExpr, tail: field), let nested = env[key] {
                    if ctx.selfChangesWithinExpression, key.hasPrefix("self.") {
                        return ctx.havoc(nested.type, prefix: "await_self")
                    }
                    return nested.smt
                }
                if let value = lowerConstantField(of: baseExpr, path: field, env: env, ctx: &ctx) { return value }
                return ctx.havoc(hint, prefix: "nested_member")
            case .index(.ident(let base), let idx):
                return lowerIndexExpr(base: base, idx: idx, env: env, ctx: &ctx, hint: hint)
            case .range(let startExpr, let endExpr, let inclusive):
                let loSMT = lowerExpr(startExpr, env: env, ctx: &ctx, hint: .usize)
                let hiSMT = lowerExpr(endExpr, env: env, ctx: &ctx, hint: .usize)
                ctx.addSafety(name: "range_order", condition: "(bvule \(loSMT) \(hiSMT))")
                return "(bvsub \(inclusive ? "(bvadd \(hiSMT) (_ bv1 \(usizeBitWidth)))" : hiSMT) \(loSMT))"
            case .arrayLit(let elems):
                return "(_ bv\(elems.count) 64)"
            case .dictLit(let entries):
                return "(_ bv\(entries.count) 64)"
            case .tupleLit(let elems):
                return "(_ bv\(elems.count) 64)"
            case .spread(let inner):
                return lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
            case .slice(let base, let startExpr, let endExpr, let inclusive):
                return lowerSliceExpr(
                    base: base,
                    start: startExpr,
                    end: endExpr,
                    inclusive: inclusive,
                    env: env,
                    ctx: &ctx
                )
            case .unary(let op, let inner):
                return lowerUnary(op: op, inner: inner, env: env, ctx: &ctx, hint: hint)
            case .cast(let inner, let targetTy):
                return lowerCast(inner: inner, targetTy: targetTy, env: env, ctx: &ctx, hint: hint)
            case .binary(let op, let lhs, let rhs):
                return lowerBinary(op: op, lhs: lhs, rhs: rhs, env: env, ctx: &ctx, hint: hint)
            case .ifExpr, .switchExpr, .block:
                // Value position: writes in branches are havocked by the enclosing statement.
                var scratch = env
                let base = ctx.pathGuard.count
                let value = lowerValueControl(expr, env: &scratch, ctx: &ctx, hint: hint).value
                _ = popGuards(to: base, ctx: &ctx)
                return value
            case .call(let callee, let gArgs, let args):
                return lowerCall(callee: callee, genericArgs: gArgs, args: args, env: env, ctx: &ctx, hint: hint)
            case .awaitExpr(let inner), .moveExpr(let inner), .mutExpr(let inner), .tryExpr(let inner),
                .tryPropagate(let inner):
                return lowerExpr(inner, env: env, ctx: &ctx, hint: hint)
            default:
                // Floats, strings, closures, struct literals…: not modelled, so unconstrained.
                return ctx.havoc(hint, prefix: "unmodelled")
        }
    }
}
