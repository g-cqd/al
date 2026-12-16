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

    /// Introduces a fresh Tseitin boolean constant (unguarded definitional equality, sliceable by
    /// `Verifier+Slice`) for compound or long formulas so nested joins stay O(N) instead of `2^N`.
    /// Small atomic comparisons (e.g. `(bvult i len)`, `(= x 0)`) stay raw so `AbstractBV.tryProveFormula`
    /// can still refine intervals directly in O(1) without calling CDCL!
    static func nameBool(_ expr: String, prefix: String, ctx: inout SMTContext) -> String {
        if expr == "true" || expr == "false" { return expr }
        if expr.count <= 96,
            !expr.contains("(or "),
            !expr.contains("(and "),
            !expr.contains("(ite ")
        {
            return expr
        }
        let sym = ctx.fresh(prefix)
        ctx.decls.append("(declare-const \(sym) Bool)")
        ctx.assumptions.append("(assert (= \(sym) \(expr)))")
        return sym
    }

    /// Binds a non-atomic `(ite ...)` expression to a fresh SSA constant so repeated uses
    /// never duplicate the tree across overflow/bounds/postcondition VCs.
    static func nameValue(_ expr: String, type: AlType, prefix: String, ctx: inout SMTContext) -> String {
        if expr.count <= 24, !expr.contains("("), !expr.contains(" ") { return expr }
        let sort: String
        if type.unwrappedSecret == .bool {
            sort = "Bool"
        } else if let bits = type.portableBitWidth {
            sort = "(_ BitVec \(bits))"
        } else {
            return expr
        }
        let sym = ctx.fresh(prefix)
        ctx.decls.append("(declare-const \(sym) \(sort))")
        ctx.assumptions.append("(assert (= \(sym) \(expr)))")
        return sym
    }

    static func lowerIfControl(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> BlockOutcome {
        let c = nameBool(lowerExpr(cond, env: env, ctx: &ctx, hint: .bool), prefix: "cond", ctx: &ctx)
        let savedArrays = ctx.spanArrays
        let base = ctx.pathGuard.count

        var thenEnv = env
        ctx.pathGuard.append(c)
        let thenOut = lowerBlockPaths(thenB, env: &thenEnv, ctx: &ctx, targetType: hint)
        let thenAdded = popGuards(to: base, ctx: &ctx)
        let thenArrays = ctx.spanArrays

        ctx.spanArrays = savedArrays
        var elseEnv = env
        let notC = "(not \(c))"
        ctx.pathGuard.append(notC)
        let elseOut =
            elseB.map { lowerBlockPaths($0, env: &elseEnv, ctx: &ctx, targetType: hint) }
            ?? BlockOutcome(value: bvConst(0, width: smtValueWidth(hint)), fallsThrough: true)
        let elseAdded = popGuards(to: base, ctx: &ctx)
        let elseArrays = ctx.spanArrays

        switch (thenOut.fallsThrough, elseOut.fallsThrough) {
            case (true, true):
                env = phiMerge(select: c, thenEnv: thenEnv, elseEnv: elseEnv, ctx: &ctx)
                ctx.spanArrays = phiArrays(select: c, thenArrays: thenArrays, elseArrays: elseArrays, ctx: &ctx)
                // Tautology elision: `(or c (not c))` is identically `true` when neither branch narrowed `pathGuard`.
                if !(thenAdded == [c] && elseAdded == [notC]) {
                    let joined = "(or \(conjunction(thenAdded)) \(conjunction(elseAdded)))"
                    ctx.pathGuard.append(nameBool(joined, prefix: "pg", ctx: &ctx))
                }
                let mergedVal =
                    thenOut.value == elseOut.value
                    ? thenOut.value
                    : nameValue("(ite \(c) \(thenOut.value) \(elseOut.value))", type: hint, prefix: "ifv", ctx: &ctx)
                return BlockOutcome(value: mergedVal, fallsThrough: true)
            case (true, false):
                env = thenEnv
                ctx.spanArrays = thenArrays
                ctx.pathGuard.append(nameBool(conjunction(thenAdded), prefix: "pg", ctx: &ctx))
                return BlockOutcome(value: thenOut.value, fallsThrough: true)
            case (false, true):
                env = elseEnv
                ctx.spanArrays = elseArrays
                ctx.pathGuard.append(nameBool(conjunction(elseAdded), prefix: "pg", ctx: &ctx))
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
        let subType: AlType = isLiteralOnlyExpr(subject) ? .i64 : inferExprType(subject, env: env, hint: .i32)
        let subSMT = lowerExpr(subject, env: env, ctx: &ctx, hint: subType)
        let savedArrays = ctx.spanArrays
        let base = ctx.pathGuard.count
        // O(k) running Tseitin negation ("no earlier arm matched") instead of O(k^2) prior-negation lists!
        var noPrior = "true"
        var survivors: [ArmResult] = []
        var hasDefault = false
        var allArmsFellThrough = true
        var anyInnerGuard = false

        for arm in arms {
            // Payload bindings (`case .some(let p)`) are new names: unconstrained, and hiding any outer variable
            // (and its fields) of the same name for the guard and the arm body.
            var armEnv = env
            let payloadNames = bindPayloadNames(of: arm, subjectType: subType, env: &armEnv, ctx: &ctx)
            let rawCond = armCondition(
                arm,
                subject: subSMT,
                subType: subType,
                env: armEnv,
                ctx: &ctx
            )
            let cond = nameBool(rawCond, prefix: "arm", ctx: &ctx)
            hasDefault = hasDefault || cond == "true"
            let expectedGuard: [String] = noPrior == "true" ? [cond] : [noPrior, cond]
            ctx.pathGuard.append(contentsOf: expectedGuard)
            ctx.spanArrays = savedArrays
            let out = lowerBlockPaths(arm.body, env: &armEnv, ctx: &ctx, targetType: hint)
            // The payload names end with the arm: the outer variables they hid are unchanged.
            for name in payloadNames {
                clearFields(of: name, env: &armEnv)
                armEnv[name] = env[name]
                for (key, binding) in env where key.hasPrefix("\(name).") { armEnv[key] = binding }
            }
            let added = popGuards(to: base, ctx: &ctx)
            if out.fallsThrough {
                if added != expectedGuard { anyInnerGuard = true }
                let sel = nameBool(conjunction(expectedGuard), prefix: "sel", ctx: &ctx)
                let gf = added == expectedGuard ? sel : nameBool(conjunction(added), prefix: "ag", ctx: &ctx)
                survivors.append(
                    ArmResult(cond: sel, guardFormula: gf, value: out.value, env: armEnv, arrays: ctx.spanArrays)
                )
            } else {
                allArmsFellThrough = false
            }
            if cond == "true" { break }
            let nextNoPrior = noPrior == "true" ? "(not \(cond))" : "(and \(noPrior) (not \(cond)))"
            noPrior = nameBool(nextNoPrior, prefix: "nop", ctx: &ctx)
        }
        if !hasDefault {
            survivors.append(
                ArmResult(
                    cond: noPrior,
                    guardFormula: noPrior,
                    value: bvConst(0, width: smtValueWidth(hint)),
                    env: env,
                    arrays: savedArrays
                )
            )
        }
        guard let last = survivors.last else {
            ctx.spanArrays = savedArrays
            return BlockOutcome(value: bvConst(0, width: smtValueWidth(hint)), fallsThrough: false)
        }
        var value = last.value
        var mergedEnv = last.env
        var mergedArrays = last.arrays
        for arm in survivors.dropLast().reversed() {
            if arm.value != value {
                value = nameValue("(ite \(arm.cond) \(arm.value) \(value))", type: hint, prefix: "swv", ctx: &ctx)
            }
            mergedEnv = phiMerge(select: arm.cond, thenEnv: arm.env, elseEnv: mergedEnv, ctx: &ctx)
            mergedArrays = phiArrays(select: arm.cond, thenArrays: arm.arrays, elseArrays: mergedArrays, ctx: &ctx)
        }
        env = mergedEnv
        ctx.spanArrays = mergedArrays
        if !(allArmsFellThrough && !anyInnerGuard) {
            let joined = "(or \(survivors.map(\.guardFormula).joined(separator: " ")) false)"
            ctx.pathGuard.append(nameBool(joined, prefix: "pg", ctx: &ctx))
        }
        return BlockOutcome(value: value, fallsThrough: true)
    }

    /// Binds each payload name of an arm's enum patterns to a fresh value (of the payload's type when it is a
    /// scalar) and forgets the fields of any outer variable of that name. Returns the names bound.
    private static func bindPayloadNames(
        of arm: SwitchArm,
        subjectType: AlType,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) -> [String] {
        var names: [String] = []
        for case .enumCase(let caseName, let bindings) in arm.patterns {
            var payload: AlType?
            if case .enumType(let enumName) = subjectType.unwrappedSecret {
                payload = ctx.enumLayouts[enumName]?.case(caseName)?.payloadType
            }
            for name in bindings where name != "_" {
                clearFields(of: name, env: &env)
                if let payload, bindings.count == 1,
                    payload.portableBitWidth != nil || payload.unwrappedSecret == .bool
                {
                    env[name] = SMTBinding(smt: ctx.havoc(payload, prefix: "payload_\(name)"), type: payload)
                } else if let payload, bindings.count == 1 {
                    env[name] = SMTBinding(smt: name, type: payload)
                } else {
                    env[name] = nil
                }
                names.append(name)
            }
        }
        return names
    }

    /// Arm condition; patterns the encoder cannot express (enum cases) become an unconstrained boolean,
    /// so the arm body is still checked and any arm may be taken.
    private static func armCondition(
        _ arm: SwitchArm,
        subject: String,
        subType: AlType,
        env: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> String {
        let subWidth: Int =
            if case .enumType = subType.unwrappedSecret {
                8
            } else {
                subType.portableBitWidth ?? 32
            }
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
                case .bigIntLit(let v): patConds.append("(= \(subject) \(bvConst(v, width: subWidth)))")
                case .charLit(let c): patConds.append("(= \(subject) \(bvConst(Int64(c), width: subWidth)))")
                case .wildcard: patConds.append("true")
                case .enumCase(let cName, _):
                    if case .enumType(let eName) = subType.unwrappedSecret,
                        let tag = ctx.enumLayouts[eName]?.case(cName)?.tag
                    {
                        patConds.append("(= \(subject) \(bvConst(tag, width: 8)))")
                    } else {
                        opaque = true
                    }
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
        let prevRetType = ctx.currentReturnType
        ctx.currentReturnType = returnType
        let base = ctx.pathGuard.count
        ctx.exitFrames.append(ExitFrame(isLoop: false, deferDepth: ctx.deferStack.count))
        let outcome = lowerBlockPaths(body, env: &env, ctx: &ctx, targetType: returnType)
        ctx.currentReturnType = prevRetType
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
        var value = last.value ?? bvConst(0, width: smtValueWidth(returnType))
        var mergedEnv = last.env
        var mergedArrays = last.spanArrays
        for exit in exits.dropLast().reversed() {
            let gf = nameBool(exit.guardFormula, prefix: "exg", ctx: &ctx)
            let exVal = exit.value ?? value
            if exVal != value {
                value = nameValue("(ite \(gf) \(exVal) \(value))", type: returnType, prefix: "exv", ctx: &ctx)
            }
            mergedEnv = phiMerge(select: gf, thenEnv: exit.env, elseEnv: mergedEnv, ctx: &ctx)
            mergedArrays = phiArrays(
                select: gf,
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
            let owner = resolveStructOwner(name: base, env: env, ctx: ctx)
                ?? resolveUnitEnumOwner(base, env: env, ctx: ctx),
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
        let (value, postEnv) = lowerInlinedCall(call, env: env, ctx: &ctx, hint: retTy)
        if mutatesSelf {
            for f in selfFields {
                if let b = postEnv["self.\(f)"] { env["\(base).\(f)"] = b }
            }
            // A mutating unit-enum method reassigns `self` itself; write the new tag back.
            if ctx.enumLayouts[owner] != nil, let b = postEnv["self"] { env[base] = b }
        }
        return value
    }

    /// The enum owning `base` when it is a unit (payload-free) enum value, modelled as an 8-bit tag.
    static func resolveUnitEnumOwner(_ base: String, env: [String: SMTBinding], ctx: SMTContext) -> String? {
        guard let ty = env[base]?.type, isUnitEnum(ty, enumLayouts: ctx.enumLayouts),
            case .enumType(let n) = ty.unwrappedSecret
        else { return nil }
        return n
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
        let prevRetType = ctx.currentReturnType
        ctx.currentReturnType = returnType
        let base = ctx.pathGuard.count
        ctx.exitFrames.append(ExitFrame(isLoop: false, deferDepth: ctx.deferStack.count))
        let outcome = lowerBlockPaths(body, env: &env, ctx: &ctx, targetType: returnType)
        ctx.currentReturnType = prevRetType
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
