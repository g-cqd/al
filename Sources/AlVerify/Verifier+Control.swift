internal import AlCheck
internal import AlParse

/// `if` / `switch` joins, function-body exit merging, and instance-method calls with `mut self` effects.
extension Verifier {
    /// Pops guards pushed since `base` and returns them (the conditions under which a block fell through).
    static func popGuards(to base: Int, ctx: inout SMTContext) -> [String] {
        let added = Array(ctx.pathGuard[base...])
        ctx.pathGuard.removeLast(ctx.pathGuard.count - base)
        return added
    }

    static func lowerIfControl(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> BlockOutcome {
        let c = lowerExpr(cond, env: env, ctx: &ctx, hint: .bool)
        let savedArrays = ctx.spanArrays
        let base = ctx.pathGuard.count

        var thenEnv = env
        ctx.pathGuard.append(c)
        let thenOut = lowerBlockPaths(thenB, env: &thenEnv, ctx: &ctx, targetType: hint)
        let thenGuard = conjunction(popGuards(to: base, ctx: &ctx))
        let thenArrays = ctx.spanArrays

        ctx.spanArrays = savedArrays
        var elseEnv = env
        ctx.pathGuard.append("(not \(c))")
        let elseOut =
            elseB.map { lowerBlockPaths($0, env: &elseEnv, ctx: &ctx, targetType: hint) }
            ?? BlockOutcome(value: bvConst(0, width: hint.portableBitWidth ?? 32), fallsThrough: true)
        let elseGuard = conjunction(popGuards(to: base, ctx: &ctx))
        let elseArrays = ctx.spanArrays

        switch (thenOut.fallsThrough, elseOut.fallsThrough) {
            case (true, true):
                env = phiMerge(select: c, thenEnv: thenEnv, elseEnv: elseEnv, ctx: &ctx)
                ctx.spanArrays = phiArrays(select: c, thenArrays: thenArrays, elseArrays: elseArrays, ctx: &ctx)
                ctx.pathGuard.append("(or \(thenGuard) \(elseGuard))")
                return BlockOutcome(value: "(ite \(c) \(thenOut.value) \(elseOut.value))", fallsThrough: true)
            case (true, false):
                env = thenEnv
                ctx.spanArrays = thenArrays
                ctx.pathGuard.append(thenGuard)
                return BlockOutcome(value: thenOut.value, fallsThrough: true)
            case (false, true):
                env = elseEnv
                ctx.spanArrays = elseArrays
                ctx.pathGuard.append(elseGuard)
                return BlockOutcome(value: elseOut.value, fallsThrough: true)
            case (false, false):
                ctx.spanArrays = savedArrays
                return BlockOutcome(value: thenOut.value, fallsThrough: false)
        }
    }

    private struct ArmResult {
        let cond: String
        let guardFormula: String
        let value: String
        let env: [String: SMTBinding]
        let arrays: [String: String]
    }

    static func lowerSwitchControl(
        subject: Expr,
        arms: [SwitchArm],
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> BlockOutcome {
        let subType = inferExprType(subject, env: env, hint: .i32)
        let subSMT = lowerExpr(subject, env: env, ctx: &ctx, hint: subType)
        let savedArrays = ctx.spanArrays
        let base = ctx.pathGuard.count
        var priorNegations: [String] = []
        var survivors: [ArmResult] = []
        var hasDefault = false

        for arm in arms {
            let cond = armCondition(arm, subject: subSMT, subWidth: subType.portableBitWidth ?? 32, env: env, ctx: &ctx)
            hasDefault = hasDefault || cond == "true"
            ctx.pathGuard.append(contentsOf: priorNegations)
            ctx.pathGuard.append(cond)
            ctx.spanArrays = savedArrays
            var armEnv = env
            let out = lowerBlockPaths(arm.body, env: &armEnv, ctx: &ctx, targetType: hint)
            let guardFormula = conjunction(popGuards(to: base, ctx: &ctx))
            if out.fallsThrough {
                survivors.append(
                    ArmResult(
                        cond: conjunction(priorNegations + [cond]),
                        guardFormula: guardFormula,
                        value: out.value,
                        env: armEnv,
                        arrays: ctx.spanArrays
                    )
                )
            }
            if cond == "true" { break }
            priorNegations.append("(not \(cond))")
        }
        if !hasDefault {
            let noMatch = conjunction(priorNegations)
            survivors.append(
                ArmResult(
                    cond: noMatch,
                    guardFormula: noMatch,
                    value: bvConst(0, width: hint.portableBitWidth ?? 32),
                    env: env,
                    arrays: savedArrays
                )
            )
        }
        guard let last = survivors.last else {
            ctx.spanArrays = savedArrays
            return BlockOutcome(value: bvConst(0, width: hint.portableBitWidth ?? 32), fallsThrough: false)
        }
        var value = last.value
        var mergedEnv = last.env
        var mergedArrays = last.arrays
        for arm in survivors.dropLast().reversed() {
            value = "(ite \(arm.cond) \(arm.value) \(value))"
            mergedEnv = phiMerge(select: arm.cond, thenEnv: arm.env, elseEnv: mergedEnv, ctx: &ctx)
            mergedArrays = phiArrays(select: arm.cond, thenArrays: arm.arrays, elseArrays: mergedArrays, ctx: &ctx)
        }
        env = mergedEnv
        ctx.spanArrays = mergedArrays
        ctx.pathGuard.append("(or \(survivors.map(\.guardFormula).joined(separator: " ")) false)")
        return BlockOutcome(value: value, fallsThrough: true)
    }

    /// Arm condition; patterns the encoder cannot express (enum cases) become an unconstrained boolean,
    /// so the arm body is still checked and any arm may be taken.
    private static func armCondition(
        _ arm: SwitchArm,
        subject: String,
        subWidth: Int,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> String {
        let isWildcard = arm.patterns.contains {
            if case .wildcard = $0 { return true }
            return false
        }
        if (arm.isDefault || isWildcard) && arm.guardExpr == nil { return "true" }
        var patConds: [String] = []
        var opaque = false
        for pat in arm.patterns {
            switch pat {
                case .intLit(let v): patConds.append("(= \(subject) \(bvConst(v, width: subWidth)))")
                case .charLit(let c): patConds.append("(= \(subject) \(bvConst(Int64(c), width: subWidth)))")
                case .wildcard: patConds.append("true")
                case .enumCase: opaque = true
            }
        }
        var cond: String
        if opaque || (patConds.isEmpty && !arm.isDefault) {
            cond = ctx.havoc(.bool, prefix: "arm")
        } else if patConds.isEmpty {
            cond = "true"
        } else {
            cond = patConds.count == 1 ? patConds[0] : "(or \(patConds.joined(separator: " ")))"
        }
        if let g = arm.guardExpr {
            cond = "(and \(cond) \(lowerExpr(g, env: env, ctx: &ctx, hint: .bool)))"
        }
        return cond
    }

    /// Lowers a callee or method body in its own frame and merges every return path into one value,
    /// leaving `env` / `ctx.spanArrays` in the merged post-state.
    static func lowerFunctionBody(
        _ body: BlockExpr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        returnType: AlType
    ) -> String {
        let base = ctx.pathGuard.count
        ctx.exitFrames.append(ExitFrame(isLoop: false, deferDepth: ctx.deferStack.count))
        let outcome = lowerBlockPaths(body, env: &env, ctx: &ctx, targetType: returnType)
        var exits = ctx.exitFrames.removeLast().exits.filter { $0.kind == .returned }
        if outcome.fallsThrough {
            exits.append(
                ExitRecord(
                    kind: .returned,
                    guardFormula: conjunction(ctx.pathGuard),
                    value: outcome.value,
                    env: env,
                    spanArrays: ctx.spanArrays
                )
            )
        }
        _ = popGuards(to: base, ctx: &ctx)
        guard let last = exits.last else { return ctx.havoc(returnType, prefix: "no_return") }
        var value = last.value ?? bvConst(0, width: returnType.portableBitWidth ?? 32)
        var mergedEnv = last.env
        var mergedArrays = last.spanArrays
        for exit in exits.dropLast().reversed() {
            value = "(ite \(exit.guardFormula) \(exit.value ?? value) \(value))"
            mergedEnv = phiMerge(select: exit.guardFormula, thenEnv: exit.env, elseEnv: mergedEnv, ctx: &ctx)
            mergedArrays = phiArrays(
                select: exit.guardFormula,
                thenArrays: exit.spanArrays,
                elseArrays: mergedArrays,
                ctx: &ctx
            )
        }
        env = mergedEnv
        ctx.spanArrays = mergedArrays
        return value
    }

    /// `base.method(args)` where `base` is a struct value: inlines the method with `self` bound to the
    /// fields of `base` and, for `mut self` methods, writes the fields back. `nil` when not an instance call.
    static func lowerInstanceMethodCall(
        callee: Expr,
        args: [CallArg],
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> String? {
        guard case .member(.ident(let base), let method) = callee,
            ctx.functions["\(base).\(method)"] == nil,
            let owner = resolveStructOwner(name: base, env: env, ctx: ctx),
            let entry = ctx.functions["\(owner).\(method)"]
        else { return nil }
        let mutatesSelf = entry.decl.params.contains { $0.name == "self" && $0.mode == .mut }
        let retTy = entry.sig.returnType == .void ? hint : entry.sig.returnType
        if entry.decl.isNative || ctx.inlineDepth >= 3 {
            havocMutSpanArgs(args: args, ctx: &ctx)
            if mutatesSelf { havocVars(["\(base).*"], in: &env, ctx: &ctx) }
            return ctx.havoc(retTy, prefix: "opaque_method")
        }
        let selfFields = ctx.structLayouts[owner]?.fields.map(\.name) ?? []
        var selfBindings: [String: SMTBinding] = ["self": env[base] ?? SMTBinding(smt: base, type: .structType(owner))]
        for f in selfFields {
            if let b = env["\(base).\(f)"] { selfBindings["self.\(f)"] = b }
        }
        let call = InlineCall(key: "\(owner).\(method)", entry: entry, args: args, selfBindings: selfBindings)
        let (value, postEnv) = lowerInlinedCall(call, env: env, ctx: &ctx, hint: hint)
        if mutatesSelf {
            for f in selfFields {
                if let b = postEnv["self.\(f)"] { env["\(base).\(f)"] = b }
            }
        }
        return value
    }

    /// Havocs what an expression lowered without write-back may have changed: variables assigned in nested
    /// blocks, scalar `mut` arguments, and fields of receivers of mutating or unresolved method calls.
    static func havocExprEffects(_ expr: Expr, env: inout [String: SMTBinding], ctx: inout SMTContext) {
        var modified: Set<String> = []
        collectExprEffects(expr, resolver: WriteSetResolver(env: env, ctx: ctx), into: &modified)
        let scalarOnly = modified.filter { name in
            if name.hasSuffix(".*") { return true }
            if case .span = env[name]?.type.unwrappedSecret { return false }
            return true
        }
        havocVars(scalarOnly, in: &env, ctx: &ctx)
    }

    static func havocStmtEffects(_ stmt: Stmt, env: inout [String: SMTBinding], ctx: inout SMTContext) {
        switch stmt {
            case .indexAssign(_, let idx, let val):
                havocExprEffects(idx, env: &env, ctx: &ctx)
                havocExprEffects(val, env: &env, ctx: &ctx)
            case .memberAssign(_, _, _, let val), .assign(_, _, let val):
                havocExprEffects(val, env: &env, ctx: &ctx)
            default:
                break
        }
    }
}

extension Verifier {
    /// Lowers the body of the function under verification and returns its exits (every `return` and
    /// `throw`, plus the fall-through) with their path conditions and states.
    static func lowerFunctionExits(
        _ body: BlockExpr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        returnType: AlType
    ) -> [ExitRecord] {
        let base = ctx.pathGuard.count
        ctx.exitFrames.append(ExitFrame(isLoop: false, deferDepth: ctx.deferStack.count))
        let outcome = lowerBlockPaths(body, env: &env, ctx: &ctx, targetType: returnType)
        var exits = ctx.exitFrames.removeLast().exits
        if outcome.fallsThrough {
            exits.append(
                ExitRecord(
                    kind: .returned,
                    guardFormula: conjunction(ctx.pathGuard),
                    value: returnType == .void ? nil : outcome.value,
                    env: env,
                    spanArrays: ctx.spanArrays
                )
            )
        }
        _ = popGuards(to: base, ctx: &ctx)
        return exits
    }
}
