internal import AlCheck
internal import AlParse

/// Path-sensitive statement lowering.
///
/// - Joins of `if` / `switch` merge every variable and span assigned in a branch (phi via `ite`).
/// - `return`, `throw`, `break` and `continue` are recorded as exits carrying their path condition and
///   state (after running the active `defer` bodies), so `ensures` is checked on every return path and
///   loop invariants on every `continue`.
/// - Code after a statement that leaves on every path is unreachable and gets no obligations.
extension Verifier {
    enum ExitKind: Equatable {
        case returned
        case thrown
        case broke
        case continued
    }

    struct ExitRecord {
        let kind: ExitKind
        let guardFormula: String
        let value: String?
        let env: [String: SMTBinding]
        let spanArrays: [String: String]
    }

    struct ExitFrame {
        let isLoop: Bool
        let deferDepth: Int
        var exits: [ExitRecord] = []
    }

    struct BlockOutcome {
        let value: String
        let fallsThrough: Bool
    }

    static func conjunction(_ parts: [String]) -> String {
        switch parts.count {
            case 0: return "true"
            case 1: return parts[0]
            default: return "(and \(parts.joined(separator: " ")))"
        }
    }

    /// Lowers `block`, leaving `env` / `ctx.spanArrays` in the fall-through state and the fall-through
    /// condition on `ctx.pathGuard` (popped by the enclosing block).
    static func lowerBlockPaths(
        _ block: BlockExpr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) -> BlockOutcome {
        let deferBase = ctx.deferStack.count
        let outerEnv = env
        var declared: Set<String> = []
        let childTasksBase = ctx.openChildTasks
        defer {
            ctx.deferStack.removeLast(ctx.deferStack.count - deferBase)
            ctx.openChildTasks = childTasksBase
        }
        let inActor = isActorCode(ctx)
        for stmt in block.statements {
            // What was read before a statement that waits says nothing about the state it sees afterwards.
            let callsWaiter = inActor && callsWaitingMethod(stmt, ctx: ctx)
            if inActor, callsWaiter || suspends(stmt) { forgetActorState(env: &env, ctx: &ctx) }
            if inActor, case .asyncLetBind = stmt { ctx.openChildTasks += 1 }
            // A method that waits may have read the state before waiting: what it returned says nothing
            // about the state after the call.
            defer { if callsWaiter { forgetActorState(env: &env, ctx: &ctx) } }
            if let exitValue = lowerPathStmt(stmt, env: &env, ctx: &ctx, targetType: targetType, declared: &declared) {
                restoreScope(declared, outer: outerEnv, env: &env)
                return BlockOutcome(value: exitValue, fallsThrough: false)
            }
        }
        var value = bvConst(0, width: smtValueWidth(targetType))
        if let trailing = block.trailingExpr {
            let callsWaiter = inActor && callsWaitingMethod(trailing, ctx: ctx)
            if inActor, callsWaiter || containsAwait(trailing) { forgetActorState(env: &env, ctx: &ctx) }
            defer { if callsWaiter { forgetActorState(env: &env, ctx: &ctx) } }
            if let layout =
                scalarStructLayout(for: targetType, layouts: ctx.structLayouts)
                ?? invariantStructLayout(for: targetType, ctx: ctx),
                bindStructConstruction(trailing, layout: layout, prefix: "result", env: &env, ctx: &ctx)
            {
                value = bvConst(0, width: 32)
            } else {
                let outcome = lowerValueControl(trailing, env: &env, ctx: &ctx, hint: targetType)
                if !outcome.fallsThrough {
                    restoreScope(declared, outer: outerEnv, env: &env)
                    return outcome
                }
                if let layout = scalarStructLayout(for: targetType, layouts: ctx.structLayouts),
                    !yieldsThroughNestedBlocks(trailing)
                {
                    bindStructFields(
                        prefix: "result",
                        from: trailing,
                        value: outcome.value,
                        layout: layout,
                        env: &env,
                        ctx: &ctx
                    )
                }
                let srcTy = inferExprType(trailing, env: env, hint: targetType, functions: ctx.functions)
                value =
                    isLiteralOnlyExpr(trailing)
                    ? outcome.value
                    : coerceBitVec(outcome.value, from: srcTy, to: targetType)
            }
        }
        // The children this block started are joined as it ends, after its value is computed.
        let joinsChildren = ctx.openChildTasks > childTasksBase
        if joinsChildren { forgetActorState(env: &env, ctx: &ctx) }
        runDefers(from: deferBase, thrown: false, env: &env, ctx: &ctx)
        if joinsChildren { forgetActorState(env: &env, ctx: &ctx) }
        restoreScope(declared, outer: outerEnv, env: &env)
        return BlockOutcome(value: value, fallsThrough: true)
    }

    /// Returns the exit value when control leaves the enclosing block on every path through `stmt`.
    private static func lowerPathStmt(
        _ stmt: Stmt,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType,
        declared: inout Set<String>
    ) -> String? {
        let dead = bvConst(0, width: smtValueWidth(targetType))
        switch stmt {
            case .deferStmt(let onError, let errorBinding, let body):
                ctx.deferStack.append((onError: onError, errorBinding: errorBinding, body: body))
                return nil
            case .returnStmt(let expr):
                var value: String?
                if let expr {
                    if let layout =
                        scalarStructLayout(for: targetType, layouts: ctx.structLayouts)
                        ?? invariantStructLayout(for: targetType, ctx: ctx),
                        bindStructConstruction(expr, layout: layout, prefix: "result", env: &env, ctx: &ctx)
                    {
                        value = nil
                    } else {
                        let retHint = ctx.currentReturnType == .void ? targetType : ctx.currentReturnType
                        let raw = lowerValueControl(expr, env: &env, ctx: &ctx, hint: retHint).value
                        if let layout = scalarStructLayout(for: retHint, layouts: ctx.structLayouts),
                            !yieldsThroughNestedBlocks(expr)
                        {
                            bindStructFields(
                                prefix: "result",
                                from: expr,
                                value: raw,
                                layout: layout,
                                env: &env,
                                ctx: &ctx
                            )
                        }
                        let srcTy = inferExprType(expr, env: env, hint: retHint, functions: ctx.functions)
                        value = isLiteralOnlyExpr(expr) ? raw : coerceBitVec(raw, from: srcTy, to: retHint)
                    }
                }
                if ctx.openChildTasks > 0 { forgetActorState(env: &env, ctx: &ctx) }
                recordExit(.returned, value: value, env: env, ctx: &ctx)
                return value ?? dead
            case .throwStmt(let expr):
                _ = lowerExpr(expr, env: env, ctx: &ctx, hint: .i32)
                if ctx.openChildTasks > 0 { forgetActorState(env: &env, ctx: &ctx) }
                recordExit(.thrown, value: nil, env: env, ctx: &ctx)
                return dead
            case .breakStmt:
                if ctx.openChildTasks > 0 { forgetActorState(env: &env, ctx: &ctx) }
                recordExit(.broke, value: nil, env: env, ctx: &ctx)
                return dead
            case .continueStmt:
                if ctx.openChildTasks > 0 { forgetActorState(env: &env, ctx: &ctx) }
                recordExit(.continued, value: nil, env: env, ctx: &ctx)
                return dead
            case .expr(let expr):
                let outcome = lowerValueControl(expr, env: &env, ctx: &ctx, hint: targetType)
                return outcome.fallsThrough ? nil : outcome.value
            case .letBind(let name, _, let val), .varBind(let name, _, let val), .asyncLetBind(let name, _, let val),
                .ghostBind(let name, _, let val):
                declared.insert(name)
                lowerBindingStmt(stmt, name: name, val: val, env: &env, ctx: &ctx, targetType: targetType)
                return nil
            case .assign(let target, let op, let val) where isControlOrCall(val, env: env, ctx: ctx):
                lowerControlAssign(target: target, op: op, value: val, env: &env, ctx: &ctx)
                return nil
            default:
                _ = lowerStmt(stmt, env: &env, ctx: &ctx, targetType: targetType)
                havocStmtEffects(stmt, env: &env, ctx: &ctx)
                return nil
        }
    }

    /// `target = <if/switch/block or mutating method call>`: the right-hand side is lowered with write-back.
    private static func lowerControlAssign(
        target: String,
        op: AssignOp,
        value val: Expr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        guard let prev = env[target] else {
            _ = lowerValueControl(val, env: &env, ctx: &ctx, hint: .i32)
            return
        }
        if case .structType(let sName) = prev.type.unwrappedSecret, let layout = ctx.structLayouts[sName] {
            let value = lowerStructValue(
                val,
                into: target,
                type: prev.type,
                layout: layout,
                env: &env,
                ctx: &ctx
            )
            bindFresh(target, smt: value, type: prev.type, env: &env, ctx: &ctx)
            return
        }
        let rhs = lowerValueControl(val, env: &env, ctx: &ctx, hint: prev.type).value
        emitAssignOverflowCheck(op: op, lhs: prev.smt, rhs: rhs, type: prev.type, ctx: &ctx)
        bindFresh(
            target,
            smt: lowerAssignOp(op, lhs: prev.smt, rhs: rhs),
            type: prev.type,
            env: &env,
            ctx: &ctx
        )
        return
    }

    private static func lowerBindingStmt(
        _ stmt: Stmt,
        name: String,
        val: Expr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        targetType: AlType
    ) {
        guard isControlOrCall(val, env: env, ctx: ctx), !isStructConstructor(val, ctx: ctx) else {
            _ = lowerStmt(stmt, env: &env, ctx: &ctx, targetType: targetType)
            havocExprEffects(val, env: &env, ctx: &ctx)
            return
        }
        let ty: AlType
        switch stmt {
            case .letBind(_, let tyExpr, _), .varBind(_, let tyExpr, _), .asyncLetBind(_, let tyExpr, _),
                .ghostBind(_, let tyExpr, _):
                ty = tyExpr.map(resolveScalarType) ?? inferExprType(val, env: env, hint: targetType)
            default:
                ty = targetType
        }
        // A struct value: bind every field, so nothing of an outer variable of the same name survives.
        let structName: String? =
            if case .structType(let n) = ty.unwrappedSecret, ctx.structLayouts[n] != nil { n } else {
                evidentStructType(val, env: env, ctx: ctx)
            }
        if let structName, let layout = ctx.structLayouts[structName] {
            let structType: AlType = .structType(structName)
            let value = lowerStructValue(val, into: name, type: structType, layout: layout, env: &env, ctx: &ctx)
            bindFresh(name, smt: value, type: structType, env: &env, ctx: &ctx)
            return
        }
        let value = lowerValueControl(val, env: &env, ctx: &ctx, hint: ty).value
        bindFresh(name, smt: value, type: ty, env: &env, ctx: &ctx)
        clearFields(of: name, env: &env)  // a new binding hides every field of an outer `name`
    }

    static func bindFresh(
        _ name: String,
        smt: String,
        type: AlType,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext
    ) {
        let sym = ctx.fresh(String(name.map { $0 == "." ? "_" : $0 }))
        ctx.decls.append("(declare-const \(sym) \(smtSort(for: type)))")
        ctx.assumptions.append("(assert (= \(sym) \(smt)))")
        env[name] = SMTBinding(smt: sym, type: type)
    }

    /// Expressions that need state write-back: control flow, and method calls on a struct value
    /// (which may mutate `self`). Other calls keep the legacy lowering (buffer allocation binding,
    /// struct construction, modular summaries).
    private static func isControlOrCall(_ expr: Expr, env: [String: SMTBinding], ctx: SMTContext) -> Bool {
        switch expr {
            case .ifExpr, .switchExpr, .block:
                return true
            case .call(.member(.ident(let base), let method), _, _):
                guard ctx.functions["\(base).\(method)"] == nil,
                    let owner = resolveStructOwner(name: base, env: env, ctx: ctx)
                else { return false }
                return ctx.functions["\(owner).\(method)"] != nil
            default:
                return false
        }
    }

    private static func isStructConstructor(_ expr: Expr, ctx: SMTContext) -> Bool {
        if case .call(.ident(let name), _, _) = expr { return ctx.structLayouts[name] != nil }
        return false
    }

    /// Lowers an expression that may contain control flow or a mutating method call, updating `env`.
    static func lowerValueControl(
        _ expr: Expr,
        env: inout [String: SMTBinding],
        ctx: inout SMTContext,
        hint: AlType
    ) -> BlockOutcome {
        switch expr {
            case .ifExpr(let cond, let thenB, let elseB):
                return lowerIfControl(cond: cond, thenB: thenB, elseB: elseB, env: &env, ctx: &ctx, hint: hint)
            case .switchExpr(let subject, let arms):
                return lowerSwitchControl(subject: subject, arms: arms, env: &env, ctx: &ctx, hint: hint)
            case .block(let b):
                return lowerBlockPaths(b, env: &env, ctx: &ctx, targetType: hint)
            case .call(let callee, _, let args):
                if let value = lowerInstanceMethodCall(callee: callee, args: args, env: &env, ctx: &ctx, hint: hint) {
                    return BlockOutcome(value: value, fallsThrough: true)
                }
                fallthrough
            default:
                let value = lowerExpr(expr, env: env, ctx: &ctx, hint: hint)
                havocExprEffects(expr, env: &env, ctx: &ctx)
                return BlockOutcome(value: value, fallsThrough: true)
        }
    }

    /// Names declared inside a block go out of scope at its end (restores shadowed outer bindings).
    private static func restoreScope(
        _ declared: Set<String>,
        outer: [String: SMTBinding],
        env: inout [String: SMTBinding]
    ) {
        guard !declared.isEmpty else { return }
        for name in declared {
            let prefix = "\(name)."
            for key in env.keys where key == name || key.hasPrefix(prefix) {
                env[key] = outer[key]
            }
        }
    }

    /// Records an exit in the nearest frame of the right kind, after running the `defer` bodies it leaves.
    static func recordExit(_ kind: ExitKind, value: String?, env: [String: SMTBinding], ctx: inout SMTContext) {
        let wantsLoop = kind == .broke || kind == .continued
        guard let frameIdx = ctx.exitFrames.lastIndex(where: { $0.isLoop == wantsLoop }) else { return }
        let guardFormula = nameBool(conjunction(ctx.pathGuard), prefix: "exg", ctx: &ctx)
        var exitEnv = env
        let savedArrays = ctx.spanArrays
        runDefers(from: ctx.exitFrames[frameIdx].deferDepth, thrown: kind == .thrown, env: &exitEnv, ctx: &ctx)
        let exitArrays = ctx.spanArrays
        ctx.spanArrays = savedArrays
        ctx.exitFrames[frameIdx].exits
            .append(
                ExitRecord(kind: kind, guardFormula: guardFormula, value: value, env: exitEnv, spanArrays: exitArrays)
            )
    }

    /// Runs `defer` bodies above `depth` in LIFO order (`defer(on_error)` only when `thrown`).
    private static func runDefers(from depth: Int, thrown: Bool, env: inout [String: SMTBinding], ctx: inout SMTContext)
    {
        let saved = ctx.deferStack
        guard depth < saved.count else { return }
        for idx in stride(from: saved.count - 1, through: depth, by: -1) where !saved[idx].onError || thrown {
            ctx.deferStack = Array(saved[..<idx])
            let prevErrBinding = saved[idx].errorBinding.flatMap { env[$0] }
            if let errName = saved[idx].errorBinding {
                // `error` is an optional enum (`some` on throw, `none` on normal exit); bind a fresh
                // SMT symbol of tag-width so FormalSAT explores the body without unbound-symbol errors.
                let tagVal = bvConst(thrown ? 1 : 0, width: 32)
                env[errName] = SMTBinding(smt: tagVal, type: .i32)
            }
            // Isolate bare `return` inside `defer` (e.g. `guard let error else { return }`) in its own
            // exit frame AND save/restore `ctx.pathGuard` so an early-returning branch inside `defer`
            // (e.g. `if flag { x = 1; return }`) never leaks `(not flag)` into the enclosing function!
            let savedPathGuard = ctx.pathGuard
            ctx.exitFrames.append(ExitFrame(isLoop: false, deferDepth: ctx.deferStack.count))
            let outcome = lowerBlockPaths(saved[idx].body, env: &env, ctx: &ctx, targetType: .void)
            let frame = ctx.exitFrames.removeLast()
            var exits = frame.exits
            if outcome.fallsThrough {
                exits.append(
                    ExitRecord(
                        kind: .returned,
                        guardFormula: conjunction(ctx.pathGuard),
                        value: nil,
                        env: env,
                        spanArrays: ctx.spanArrays
                    )
                )
            }
            ctx.pathGuard = savedPathGuard
            if let last = exits.last {
                var mergedEnv = last.env
                var mergedArrays = last.spanArrays
                for exit in exits.dropLast().reversed() {
                    let gf = nameBool(exit.guardFormula, prefix: "dexg", ctx: &ctx)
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
            }
            if let errName = saved[idx].errorBinding {
                env[errName] = prevErrBinding
            }
        }
        ctx.deferStack = saved
    }

    /// `ite`-merges two states on `select`; bindings that are not bit-vectors or booleans keep `then`.
    static func phiMerge(
        select: String,
        thenEnv: [String: SMTBinding],
        elseEnv: [String: SMTBinding],
        ctx: inout SMTContext
    ) -> [String: SMTBinding] {
        var merged = thenEnv
        // Sorted so fresh symbol numbering (and thus the SMT script and its proof-cache key) is deterministic.
        for key in thenEnv.keys.sorted() {
            guard let tBind = thenEnv[key], let eBind = elseEnv[key], eBind.smt != tBind.smt else { continue }
            let mergeable = tBind.type.portableBitWidth != nil || tBind.type.unwrappedSecret == .bool
            guard mergeable else { continue }
            let combined = "(ite \(select) \(tBind.smt) \(eBind.smt))"
            bindFresh(key, smt: combined, type: tBind.type, env: &merged, ctx: &ctx)
        }
        for key in merged.keys where elseEnv[key] == nil {
            merged[key] = nil
        }
        return merged
    }

    static func phiArrays(
        select: String,
        thenArrays: [String: String],
        elseArrays: [String: String],
        ctx: inout SMTContext
    ) -> [String: String] {
        var merged = thenArrays
        for key in Set(thenArrays.keys).union(elseArrays.keys).sorted() {
            guard let tArr = thenArrays[key], let eArr = elseArrays[key] else {
                merged[key] = thenArrays[key] ?? elseArrays[key]
                continue
            }
            if tArr != eArr {
                let elemTy = ctx.spanElemTypes[key] ?? .u8
                let elemSort = smtSort(for: elemTy)
                let sym = ctx.fresh("arr_phi_\(key)")
                ctx.decls.append("(declare-const \(sym) (Array (_ BitVec 64) \(elemSort)))")
                ctx.assumptions.append("(assert (= \(sym) (ite \(select) \(tArr) \(eArr))))")
                merged[key] = sym
                ctx.usesArrays = true
            }
        }
        return merged
    }
}
