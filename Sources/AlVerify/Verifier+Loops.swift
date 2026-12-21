internal import AlCheck
internal import AlParse

/// Sound loop encoding (Boogie/Dafny style): variables and spans the body may change are havocked at the
/// loop head; the invariant is checked on entry, at the end of the body and at every `continue`; after
/// the loop the invariant and the exit condition are assumed only when the loop cannot be left by `break`.
extension Verifier {
    static func emitForRangeBoundsCheck(
        _ loop: ForRangeStmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let startSMT = lowerExpr(loop.start, env: env, ctx: &ctx, hint: .usize)
        let endSMT = lowerExpr(loop.end, env: env, ctx: &ctx, hint: .usize)
        // A signed bound converts to `usize` checked: it must not be negative (codegen traps when it is).
        for bound in [loop.start, loop.end] {
            let ty = inferExprType(bound, env: env, hint: .usize, functions: ctx.functions)
            guard ty.unwrappedSecret.isSignedInt, let width = ty.unwrappedSecret.portableBitWidth else { continue }
            let value = lowerExpr(bound, env: env, ctx: &ctx, hint: ty)
            ctx.addSafety(
                name: "for_range_bound_nonnegative",
                condition: "(bvsge \(value) \(bvConst(0, width: width)))"
            )
        }
        let resolver = WriteSetResolver(env: env, ctx: ctx)
        let modified = collectModifiedVars(in: loop.body, resolver: resolver)
        let modifiedArrs = collectModifiedArrays(in: loop.body, resolver: resolver)
        let sym = ctx.fresh("idx")
        ctx.decls.append("(declare-const \(sym) \(usizeSort))")
        if let inv = loop.invariant {
            var baseEnv = env
            baseEnv[loop.binding] = SMTBinding(smt: startSMT, type: .usize)
            ctx.addSafety(name: "loop_invariant_base", condition: lowerExpr(inv, env: baseEnv, ctx: &ctx, hint: .bool))
        }
        let savedArrays = ctx.spanArrays
        var bodyEnv = env
        havocVars(modified, in: &bodyEnv, ctx: &ctx)
        havocArrays(modifiedArrs, ctx: &ctx)
        bodyEnv[loop.binding] = SMTBinding(smt: sym, type: .usize)

        let base = ctx.pathGuard.count
        let upperCmp = loop.inclusive ? "(bvule \(sym) \(endSMT))" : "(bvult \(sym) \(endSMT))"
        ctx.pathGuard.append("(and (bvuge \(sym) \(startSMT)) \(upperCmp))")
        if let inv = loop.invariant { ctx.pathGuard.append(lowerExpr(inv, env: bodyEnv, ctx: &ctx, hint: .bool)) }
        let headGuards = ctx.pathGuard
        ctx.exitFrames.append(ExitFrame(isLoop: true, deferDepth: ctx.deferStack.count))
        let outcome = lowerBlockPaths(loop.body, env: &bodyEnv, ctx: &ctx, targetType: .void)
        let frame = ctx.exitFrames.removeLast()
        if let inv = loop.invariant {
            let next = SMTBinding(smt: "(bvadd \(sym) (_ bv1 \(usizeBitWidth)))", type: .usize)
            // The step is taken only when the loop goes on: not after the last index of a `..=` range.
            let continues = loop.inclusive ? "(not (= \(sym) \(endSMT)))" : "true"
            if outcome.fallsThrough {
                var nextEnv = bodyEnv
                nextEnv[loop.binding] = next
                let stepped = lowerExpr(inv, env: nextEnv, ctx: &ctx, hint: .bool)
                ctx.addSafety(name: "loop_invariant_step", condition: "(=> \(continues) \(stepped))")
            }
            checkAtContinues(frame, headGuards: headGuards, ctx: &ctx) { exitEnv, ctx in
                var nextEnv = exitEnv
                nextEnv[loop.binding] = next
                let stepped = lowerExpr(inv, env: nextEnv, ctx: &ctx, hint: .bool)
                return [("loop_invariant_step", "(=> \(continues) \(stepped))")]
            }
        }
        _ = popGuards(to: base, ctx: &ctx)
        ctx.spanArrays = savedArrays

        havocVars(modified, in: &env, ctx: &ctx)
        havocArrays(modifiedArrs, ctx: &ctx)
        let leavesByBreak = frame.exits.contains { $0.kind == .broke }
        // After a `..` loop the invariant holds at its exit index (`end` for a non-empty range, else `start`): the
        // last step re-established it there. A `..=` loop leaves after the body runs at `end` without stepping (so
        // `end + 1` never wraps), and nothing re-establishes the invariant after that last body: assume nothing.
        if let inv = loop.invariant, !leavesByBreak, !loop.inclusive {
            var postEnv = env
            postEnv[loop.binding] = SMTBinding(
                smt: "(ite (bvult \(startSMT) \(endSMT)) \(endSMT) \(startSMT))",
                type: .usize
            )
            ctx.assume(lowerExpr(inv, env: postEnv, ctx: &ctx, hint: .bool))
        }
    }

    static func emitLoopTerminationCheck(
        _ loop: ForCondStmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let resolver = WriteSetResolver(env: env, ctx: ctx)
        var modified = collectModifiedVars(in: loop.body, resolver: resolver)
        // The condition runs before every iteration: an `await` in it changes what the body may assume.
        collectExprEffects(loop.cond, resolver: resolver, into: &modified)
        let modifiedArrs = collectModifiedArrays(in: loop.body, resolver: resolver)
        if let invExpr = loop.invariant {
            ctx.addSafety(name: "loop_invariant_base", condition: lowerExpr(invExpr, env: env, ctx: &ctx, hint: .bool))
        }

        // Arbitrary iteration: everything the body may change is unknown at the loop head.
        let savedArrays = ctx.spanArrays
        var iterEnv = env
        havocVars(modified, in: &iterEnv, ctx: &ctx)
        havocArrays(modifiedArrs, ctx: &ctx)
        let base = ctx.pathGuard.count
        if let invExpr = loop.invariant {
            ctx.pathGuard.append(lowerExpr(invExpr, env: iterEnv, ctx: &ctx, hint: .bool))
        }
        ctx.pathGuard.append(lowerExpr(loop.cond, env: iterEnv, ctx: &ctx, hint: .bool))
        let headGuards = ctx.pathGuard

        let limit = loop.limit.map { limitExpr -> (expr: Expr, type: AlType, before: String?) in
            let limTy = inferExprType(limitExpr, env: iterEnv, hint: .usize, functions: ctx.functions)
            if case .intLit(let cap) = limitExpr, cap >= 0 { return (limitExpr, limTy, nil) }
            return (limitExpr, limTy, lowerExpr(limitExpr, env: iterEnv, ctx: &ctx, hint: limTy))
        }

        var stepEnv = iterEnv
        ctx.exitFrames.append(ExitFrame(isLoop: true, deferDepth: ctx.deferStack.count))
        let outcome = lowerBlockPaths(loop.body, env: &stepEnv, ctx: &ctx, targetType: .void)
        let frame = ctx.exitFrames.removeLast()
        let stepChecks: ([String: SMTBinding], inout SMTContext) -> [(String, String)] = { endEnv, ctx in
            var checks: [(String, String)] = []
            if let invExpr = loop.invariant {
                checks.append(("loop_invariant_step", lowerExpr(invExpr, env: endEnv, ctx: &ctx, hint: .bool)))
            }
            if let limit, let before = limit.before {
                let after = lowerExpr(limit.expr, env: endEnv, ctx: &ctx, hint: limit.type)
                let cmp = limit.type.isSignedInt ? "(bvslt \(after) \(before))" : "(bvult \(after) \(before))"
                checks.append(("loop_limit_decreases", cmp))
            }
            return checks
        }
        if outcome.fallsThrough {
            for (name, cond) in stepChecks(stepEnv, &ctx) { ctx.addSafety(name: name, condition: cond) }
        }
        checkAtContinues(frame, headGuards: headGuards, ctx: &ctx, checks: stepChecks)
        _ = popGuards(to: base, ctx: &ctx)
        ctx.spanArrays = savedArrays

        // Post-loop: unknown state; the invariant and `!cond` hold only when the loop cannot `break`.
        havocVars(modified, in: &env, ctx: &ctx)
        havocArrays(modifiedArrs, ctx: &ctx)
        guard !frame.exits.contains(where: { $0.kind == .broke }) else { return }
        if let invExpr = loop.invariant {
            let postInv = lowerExpr(invExpr, env: env, ctx: &ctx, hint: .bool)
            ctx.assume(postInv)
            ctx.pathGuard.append(postInv)
        }
        defer { if loop.invariant != nil { ctx.pathGuard.removeLast() } }
        // A constant `limit N` is a run-time iteration cap: the loop can also stop with `cond` still true.
        if case .intLit = loop.limit { return }
        let postCond = lowerExpr(loop.cond, env: env, ctx: &ctx, hint: .bool)
        ctx.assume("(not \(postCond))")
    }

    /// Re-checks per-iteration obligations at each `continue` with that exit's state and path condition.
    private static func checkAtContinues(
        _ frame: ExitFrame,
        headGuards: [String],
        ctx: inout SMTContext,
        checks: ([String: SMTBinding], inout SMTContext) -> [(String, String)]
    ) {
        let savedGuards = ctx.pathGuard
        let savedArrays = ctx.spanArrays
        for exit in frame.exits where exit.kind == .continued {
            ctx.pathGuard = headGuards + [exit.guardFormula]
            ctx.spanArrays = exit.spanArrays
            for (name, cond) in checks(exit.env, &ctx) { ctx.addSafety(name: name, condition: cond) }
        }
        ctx.pathGuard = savedGuards
        ctx.spanArrays = savedArrays
    }
}
