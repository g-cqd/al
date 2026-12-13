internal import AlParse

/// Descent into the sub-expressions and nested blocks the node-level mutators do not reach: `if` branches, `switch`
/// arms, call arguments, indices, slices, casts and wrappers. Paths follow `AlSourceOrder`, so every mutant found
/// here is located on its own token.
extension AlMutationPlanner {
    static func descendChildren(_ expr: Expr, path: String, into ctx: inout ExprContext) {
        switch expr {
            case .ifExpr(let cond, let thenB, let elseB):
                descendBlock(thenB, "\(path).t", into: &ctx) { .ifExpr(cond: cond, thenBranch: $0, elseBranch: elseB) }
                if let elseB {
                    descendBlock(elseB, "\(path).e", into: &ctx) {
                        .ifExpr(cond: cond, thenBranch: thenB, elseBranch: $0)
                    }
                }
            case .switchExpr(let subject, let arms):
                descendSwitch(subject, arms, path: path, into: &ctx)
            case .call(.member(.ident(let owner), _), _, _) where owner == "StackBuf" || owner == "HeapBuf":
                return  // buffer sizes: a larger one is almost always an equivalent mutant
            case .call(let callee, let generics, let args):
                descendArgs(args, path: path, into: &ctx) { .call(callee: callee, genericArgs: generics, args: $0) }
            case .contextualInit(let args):
                descendArgs(args, path: path, into: &ctx) { .contextualInit($0) }
            case .contextualMember(let name, let args?):
                descendArgs(args, path: path, into: &ctx) { .contextualMember(name: name, args: $0) }
            case .unary(let op, let inner) where op != .not:
                descend(inner, "\(path).u", into: &ctx) { .unary(op, $0) }
            default:
                descendAccess(expr, path: path, into: &ctx)
        }
    }

    private static func descendAccess(_ expr: Expr, path: String, into ctx: inout ExprContext) {
        switch expr {
            case .index(let base, let idx):
                descend(base, "\(path).b", into: &ctx) { .index(base: $0, index: idx) }
                descend(idx, "\(path).i", into: &ctx) { .index(base: base, index: $0) }
            case .member(let base, let name):
                descend(base, "\(path).b", into: &ctx) { .member(base: $0, name: name) }
            case .slice(let base, let lo, let hi, let inc):
                descend(base, "\(path).b", into: &ctx) { .slice(base: $0, start: lo, end: hi, inclusive: inc) }
                if let lo {
                    descend(lo, "\(path).lo", into: &ctx) { .slice(base: base, start: $0, end: hi, inclusive: inc) }
                }
                if let hi {
                    descend(hi, "\(path).hi", into: &ctx) { .slice(base: base, start: lo, end: $0, inclusive: inc) }
                }
            case .range(let lo, let hi, let inc):
                descend(lo, "\(path).lo", into: &ctx) { .range(start: $0, end: hi, inclusive: inc) }
                descend(hi, "\(path).hi", into: &ctx) { .range(start: lo, end: $0, inclusive: inc) }
            case .arrayLit(let elems):
                for i in elems.indices {
                    descend(elems[i], "\(path).el[\(i)]", into: &ctx) {
                        var copy = elems
                        copy[i] = $0
                        return .arrayLit(copy)
                    }
                }
            default:
                descendWrapper(expr, path: path, into: &ctx)
        }
    }

    private static func descendWrapper(_ expr: Expr, path: String, into ctx: inout ExprContext) {
        switch expr {
            case .cast(let inner, let ty): descend(inner, "\(path).w", into: &ctx) { .cast($0, ty) }
            case .tryExpr(let inner): descend(inner, "\(path).w", into: &ctx) { .tryExpr($0) }
            case .tryPropagate(let inner): descend(inner, "\(path).w", into: &ctx) { .tryPropagate($0) }
            case .awaitExpr(let inner): descend(inner, "\(path).w", into: &ctx) { .awaitExpr($0) }
            case .moveExpr(let inner): descend(inner, "\(path).w", into: &ctx) { .moveExpr($0) }
            case .mutExpr(let inner): descend(inner, "\(path).w", into: &ctx) { .mutExpr($0) }
            case .spread(let inner): descend(inner, "\(path).w", into: &ctx) { .spread($0) }
            case .block(let b): descendBlock(b, "\(path).blk", into: &ctx) { .block($0) }
            case .doCatch(let body, let binding, let handler):
                descendBlock(body, "\(path).do", into: &ctx) {
                    .doCatch(body: $0, errorBinding: binding, catchBody: handler)
                }
                descendBlock(handler, "\(path).catch", into: &ctx) {
                    .doCatch(body: body, errorBinding: binding, catchBody: $0)
                }
            default:
                break
        }
    }

    private static func descendSwitch(_ subject: Expr, _ arms: [SwitchArm], path: String, into ctx: inout ExprContext) {
        descend(subject, "\(path).subj", into: &ctx) { .switchExpr(subject: $0, arms: arms) }
        for i in arms.indices {
            let arm = arms[i]
            let replaced: (Expr?, BlockExpr) -> Expr = { guardExpr, body in
                var copy = arms
                copy[i] = SwitchArm(patterns: arm.patterns, guardExpr: guardExpr, isDefault: arm.isDefault, body: body)
                return .switchExpr(subject: subject, arms: copy)
            }
            if let g = arm.guardExpr { descend(g, "\(path).a[\(i)].g", into: &ctx) { replaced($0, arm.body) } }
            descendBlock(arm.body, "\(path).a[\(i)]", into: &ctx) { replaced(arm.guardExpr, $0) }
        }
    }

    private static func descendArgs(
        _ args: [CallArg],
        path: String,
        into ctx: inout ExprContext,
        rebuild: ([CallArg]) -> Expr
    ) {
        for i in args.indices {
            let a = args[i]
            descend(a.value, "\(path).arg[\(i)]", into: &ctx) {
                var copy = args
                copy[i] = CallArg(label: a.label, mode: a.mode, value: $0, isSpread: a.isSpread)
                return rebuild(copy)
            }
        }
    }

    static func descend(_ child: Expr, _ path: String, into ctx: inout ExprContext, rebuild: (Expr) -> Expr) {
        guard ctx.remaining > 0 else { return }
        let (muts, pruned) = mutateExpr(child, path: path, options: ctx.options, limit: ctx.remaining)
        ctx.pruned += pruned
        for m in muts {
            ctx.out.append(
                ExprMutant(rule: m.rule, path: m.path, orig: m.orig, repl: m.repl, desc: m.desc, expr: rebuild(m.expr))
            )
        }
    }

    static func descendBlock(
        _ block: BlockExpr,
        _ prefix: String,
        into ctx: inout ExprContext,
        rebuild: (BlockExpr) -> Expr
    ) {
        guard ctx.remaining > 0 else { return }
        let (muts, pruned) = mutateBlock(block, pathPrefix: prefix, options: ctx.options, limit: ctx.remaining)
        ctx.pruned += pruned
        for m in muts {
            ctx.out.append(
                ExprMutant(rule: m.rule, path: m.path, orig: m.orig, repl: m.repl, desc: m.desc, expr: rebuild(m.body))
            )
        }
    }
}
