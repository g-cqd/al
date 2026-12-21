internal import AlCheck
internal import AlParse

/// Loop (`forRange`, `forCond`), branch (`if`), and `switch` control-flow lowering for LLVM IR.
extension LLVMEmitter {
    static func emitForRange(_ loop: ForRangeStmt, retType: AlType, into ir: inout IRBuilder) {
        let idxTy = LLVMEmitter.usizeIR
        let iSlot = ir.fresh("i_slot")
        ir.emit("\(iSlot) = alloca \(idxTy)")
        // Bounds are `usize`: narrower ones (`0..p.n` with `n: u32`) are widened to the target `usize` induction variable,
        // and a signed bound is a checked conversion that traps when negative (never a silently empty loop).
        let startVal = emitRangeBound(loop.start, into: &ir)
        let endVal = emitRangeBound(loop.end, into: &ir)
        ir.emit("store \(idxTy) \(startVal), ptr \(iSlot)")
        ir.locals[loop.binding] = LocalSlot(irName: iSlot, type: .usize, isPointer: true, lenName: nil)

        let headLbl = ir.freshLabel("for_head")
        let bodyLbl = ir.freshLabel("for_body")
        let stepLbl = ir.freshLabel("for_step")
        let exitLbl = ir.freshLabel("for_exit")

        ir.emitTerminator("br label %\(headLbl)")
        ir.label(headLbl)
        let curI = ir.fresh("i")
        ir.emit("\(curI) = load \(idxTy), ptr \(iSlot)")
        let cmp = ir.fresh("cmp")
        ir.emit("\(cmp) = icmp \(loop.inclusive ? "ule" : "ult") \(idxTy) \(curI), \(endVal)")
        ir.emitTerminator("br i1 \(cmp), label %\(bodyLbl), label %\(exitLbl)")

        ir.label(bodyLbl)
        ir.loopStack.append(LoopLabels(continueLabel: stepLbl, breakLabel: exitLbl, deferDepth: ir.deferScopes.count))
        _ = emitBlock(loop.body, targetType: .void, fnReturnType: retType, into: &ir)
        ir.loopStack.removeLast()
        ir.emitTerminator("br label %\(stepLbl)")

        ir.label(stepLbl)
        let cur2 = ir.fresh("i")
        let inc = ir.fresh("inc")
        ir.emit("\(cur2) = load \(idxTy), ptr \(iSlot)")
        if loop.inclusive {
            // `..=` stops after `end`: leave before `end + 1` wraps (`10..=usize.max` would otherwise loop forever).
            let atEnd = ir.fresh("at_end")
            let stepOn = ir.freshLabel("for_step_on")
            ir.emit("\(atEnd) = icmp eq \(idxTy) \(cur2), \(endVal)")
            ir.emitTerminator("br i1 \(atEnd), label %\(exitLbl), label %\(stepOn)")
            ir.label(stepOn)
        }
        ir.emit("\(inc) = add nuw \(idxTy) \(cur2), 1")
        ir.emit("store \(idxTy) \(inc), ptr \(iSlot)")
        ir.emitTerminator("br label %\(headLbl)")

        ir.label(exitLbl)
    }

    private static func emitRangeBound(_ bound: Expr, into ir: inout IRBuilder) -> String {
        let ty = inferExprType(bound, ir: ir, hint: .usize)
        let val = emitExpr(bound, hint: .usize, into: &ir)
        if ty.unwrappedSecret.isSignedInt {
            let negative = ir.fresh("bound_neg")
            let okLbl = ir.freshLabel("bound_ok")
            let failLbl = ir.freshLabel("bound_trap")
            ir.emit("\(negative) = icmp slt i\(bitWidth(ty)) \(val), 0")
            ir.runtime.needsTrap = true
            ir.runtime.needsColdThenBranchWeights = true
            ir.emitTerminator("br i1 \(negative), label %\(failLbl), label %\(okLbl), !prof !10")
            ir.label(failLbl)
            ir.emit("call void @llvm.trap()")
            ir.emitTerminator("unreachable")
            ir.label(okLbl)
        }
        return coerceValue(val, from: ty, to: .usize, into: &ir)
    }

    static func emitForCond(_ loop: ForCondStmt, retType: AlType, into ir: inout IRBuilder) {
        let headLbl = ir.freshLabel("while_head")
        let bodyLbl = ir.freshLabel("while_body")
        let exitLbl = ir.freshLabel("while_exit")

        // If `limit` is a constant integer cap (`limit 5`), enforce it as a hard runtime iteration ceiling
        // so `for true limit 5 { ... }` is guaranteed to terminate!
        var capSlot: String?
        if case .intLit(let cap) = loop.limit, cap >= 0 {
            let slot = ir.fresh("lim_rem")
            ir.emit("\(slot) = alloca i64")
            ir.emit("store i64 \(cap), ptr \(slot)")
            capSlot = slot
        }

        ir.emitTerminator("br label %\(headLbl)")
        ir.label(headLbl)
        var condVal = emitExpr(loop.cond, hint: .bool, into: &ir)
        if let capSlot {
            let rem = ir.fresh("rem")
            let hasRem = ir.fresh("rem_ok")
            let both = ir.fresh("cond_lim")
            ir.emit("\(rem) = load i64, ptr \(capSlot)")
            ir.emit("\(hasRem) = icmp ugt i64 \(rem), 0")
            ir.emit("\(both) = and i1 \(condVal), \(hasRem)")
            condVal = both
        }
        ir.emitTerminator("br i1 \(condVal), label %\(bodyLbl), label %\(exitLbl)")

        ir.label(bodyLbl)
        if let capSlot {
            let rem = ir.fresh("rem")
            let dec = ir.fresh("rem_dec")
            ir.emit("\(rem) = load i64, ptr \(capSlot)")
            ir.emit("\(dec) = sub i64 \(rem), 1")
            ir.emit("store i64 \(dec), ptr \(capSlot)")
        }
        ir.loopStack.append(LoopLabels(continueLabel: headLbl, breakLabel: exitLbl, deferDepth: ir.deferScopes.count))
        _ = emitBlock(loop.body, targetType: .void, fnReturnType: retType, into: &ir)
        ir.loopStack.removeLast()
        ir.emitTerminator("br label %\(headLbl)")

        ir.label(exitLbl)
    }

    static func emitIfStmt(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr?,
        retType: AlType,
        into ir: inout IRBuilder
    ) {
        if elseB == nil, thenB.trailingExpr == nil, thenB.statements.count == 1,
            case .assign(let target, .add, .intLit(let delta)) = thenB.statements[0],
            let slot = ir.locals[target], slot.isPointer, slot.type.isInt
        {
            let condVal = emitExpr(cond, hint: .bool, into: &ir)
            let tyStr = llvmType(slot.type)
            let cur = ir.fresh("cur")
            let inc = ir.fresh("cinc")
            let upd = ir.fresh("upd")
            ir.emit("\(cur) = load \(tyStr), ptr \(slot.irName)")
            ir.emit("\(inc) = select i1 \(condVal), \(tyStr) \(delta), \(tyStr) 0")
            ir.emit("\(upd) = add \(slot.type.isSignedInt ? "nsw" : "nuw") \(tyStr) \(cur), \(inc)")
            ir.emit("store \(tyStr) \(upd), ptr \(slot.irName)")
            return
        }
        var branchCond = cond
        var profSuffix = ""
        if case .call(.ident("unlikely"), _, let cArgs) = cond, let inner = cArgs.first?.value {
            branchCond = inner
            ir.runtime.needsColdThenBranchWeights = true
            profSuffix = ", !prof !10"
        } else if case .call(.ident("likely"), _, let cArgs) = cond, let inner = cArgs.first?.value {
            branchCond = inner
            ir.runtime.needsUnlikelyBranchWeights = true
            profSuffix = ", !prof !9"
        }
        let condVal = emitExpr(branchCond, hint: .bool, into: &ir)
        let thenLbl = ir.freshLabel("then")
        let elseLbl = ir.freshLabel("else")
        let mergeLbl = ir.freshLabel("endif")

        ir.emitTerminator(
            "br i1 \(condVal), label %\(thenLbl), label %\(elseB != nil ? elseLbl : mergeLbl)\(profSuffix)"
        )
        ir.label(thenLbl)
        _ = emitBlock(thenB, targetType: .void, fnReturnType: retType, into: &ir)
        ir.emitTerminator("br label %\(mergeLbl)")

        if let elseB {
            ir.label(elseLbl)
            _ = emitBlock(elseB, targetType: .void, fnReturnType: retType, into: &ir)
            ir.emitTerminator("br label %\(mergeLbl)")
        }
        ir.label(mergeLbl)
    }

    static func emitIfValue(
        cond: Expr,
        thenB: BlockExpr,
        elseB: BlockExpr,
        targetType: AlType,
        fnReturnType: AlType? = nil,
        into ir: inout IRBuilder
    ) -> String {
        if targetType != .void, isBranchlessScalarType(targetType),
            thenB.statements.isEmpty, elseB.statements.isEmpty,
            let tExpr = thenB.trailingExpr, let eExpr = elseB.trailingExpr,
            isPureBranchlessExpr(cond), isPureBranchlessExpr(tExpr), isPureBranchlessExpr(eExpr),
            !ir.emitRuntimeChecks || (!mayTrapWhenChecked(tExpr) && !mayTrapWhenChecked(eExpr))
        {
            let condVal = emitExpr(cond, hint: .bool, into: &ir)
            let tVal = emitCoercedSwitchArmExpr(tExpr, hint: targetType, into: &ir)
            let eVal = emitCoercedSwitchArmExpr(eExpr, hint: targetType, into: &ir)
            let sel = ir.fresh("sel")
            ir.emit("\(sel) = select i1 \(condVal), \(llvmType(targetType)) \(tVal), \(llvmType(targetType)) \(eVal)")
            return sel
        }
        let resSlot = ir.fresh("if_res")
        let tyStr = llvmType(targetType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        ir.emit("\(resSlot) = alloca \(tyStr)")
        let condVal = emitExpr(cond, hint: .bool, into: &ir)
        let thenLbl = ir.freshLabel("then")
        let elseLbl = ir.freshLabel("else")
        let mergeLbl = ir.freshLabel("endif")

        ir.emitTerminator("br i1 \(condVal), label %\(thenLbl), label %\(elseLbl)")
        ir.label(thenLbl)
        let tRaw = emitBlock(thenB, targetType: targetType, fnReturnType: fnReturnType ?? targetType, into: &ir)
        let tVal =
            if let tExpr = thenB.trailingExpr, !isLiteralOnly(tExpr) {
                coerceValue(tRaw, from: inferExprType(tExpr, ir: ir, hint: targetType), to: targetType, into: &ir)
            } else { tRaw }
        ir.emit("store \(tyStr) \(tVal), ptr \(resSlot)")
        ir.emitTerminator("br label %\(mergeLbl)")

        ir.label(elseLbl)
        let eRaw = emitBlock(elseB, targetType: targetType, fnReturnType: fnReturnType ?? targetType, into: &ir)
        let eVal =
            if let eExpr = elseB.trailingExpr, !isLiteralOnly(eExpr) {
                coerceValue(eRaw, from: inferExprType(eExpr, ir: ir, hint: targetType), to: targetType, into: &ir)
            } else { eRaw }
        ir.emit("store \(tyStr) \(eVal), ptr \(resSlot)")
        ir.emitTerminator("br label %\(mergeLbl)")

        ir.label(mergeLbl)
        let loaded = ir.fresh("if_val")
        ir.emit("\(loaded) = load \(tyStr), ptr \(resSlot)")
        return loaded
    }

    static func emitSwitch(subject: Expr, arms: [SwitchArm], hint: AlType, into ir: inout IRBuilder) -> String {
        let subTy: AlType = isLiteralOnly(subject) ? .i64 : inferExprType(subject, ir: ir, hint: .i64)
        if case .enumType(let enumName) = subTy.unwrappedSecret, ir.enumLayouts[enumName] != nil {
            return emitEnumSwitch(enumName: enumName, subject: subject, arms: arms, hint: hint, into: &ir)
        }
        if case .structType(let enumName) = subTy.unwrappedSecret, ir.enumLayouts[enumName] != nil {
            return emitEnumSwitch(enumName: enumName, subject: subject, arms: arms, hint: hint, into: &ir)
        }
        let subStr = llvmType(subTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let subVal = emitExpr(subject, hint: subTy, into: &ir)
        if let branchless = tryEmitBranchlessSwitch(
            subVal: subVal,
            subStr: subStr,
            arms: arms,
            hint: hint,
            into: &ir
        ) {
            return branchless
        }
        if arms.contains(where: { $0.guardExpr != nil }) {
            return emitGuardedScalarSwitch(
                subVal: subVal,
                subStr: subStr,
                arms: arms,
                hint: hint,
                into: &ir
            )
        }
        let hasValue = hint != .void
        let resTyStr = llvmType(hint, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let resSlot = hasValue ? ir.fresh("sw_res") : ""
        if hasValue { ir.emit("\(resSlot) = alloca \(resTyStr)") }

        let endLbl = ir.freshLabel("sw_end")
        var defaultLbl = endLbl
        var armLabels: [String] = []
        var cases: [(val: String, label: String)] = []

        for arm in arms {
            let lbl = ir.freshLabel("sw_arm")
            armLabels.append(lbl)
            if arm.isDefault {
                defaultLbl = lbl
            } else {
                for pat in arm.patterns {
                    switch pat {
                        case .intLit(let v): cases.append(("\(v)", lbl))
                        case .bigIntLit(let v): cases.append((v.description, lbl))
                        case .charLit(let c): cases.append(("\(c)", lbl))
                        case .wildcard: defaultLbl = lbl
                        case .enumCase: break
                    }
                }
            }
        }

        let table = cases.map { "\(subStr) \($0.val), label %\($0.label)" }.joined(separator: " ")
        ir.emitTerminator("switch \(subStr) \(subVal), label %\(defaultLbl) [ \(table) ]")

        for (arm, lbl) in zip(arms, armLabels) {
            ir.label(lbl)
            let val = emitBlock(arm.body, targetType: hint, into: &ir)
            if hasValue, !ir.terminated {
                let coerced = coerceValue(
                    val,
                    from: arm.body.trailingExpr.map { inferExprType($0, ir: ir, hint: hint) } ?? hint,
                    to: hint,
                    into: &ir
                )
                ir.emit("store \(resTyStr) \(coerced), ptr \(resSlot)")
            }
            ir.emitTerminator("br label %\(endLbl)")
        }

        ir.label(endLbl)
        if !hasValue { return "0" }
        let out = ir.fresh("sw_val")
        ir.emit("\(out) = load \(resTyStr), ptr \(resSlot)")
        return out
    }

    private static func emitGuardedScalarSwitch(
        subVal: String,
        subStr: String,
        arms: [SwitchArm],
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String {
        let hasValue = hint != .void
        let resTyStr = llvmType(hint, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let resSlot = hasValue ? ir.fresh("sw_res") : ""
        if hasValue { ir.emit("\(resSlot) = alloca \(resTyStr)") }
        let endLbl = ir.freshLabel("sw_end")
        for arm in arms {
            let bodyLbl = ir.freshLabel("sw_arm")
            let nextLbl = ir.freshLabel("sw_next")
            let isWildcard =
                arm.isDefault
                || arm.patterns.contains(where: {
                    if case .wildcard = $0 { return true }
                    return false
                })
            if !isWildcard {
                var patCond = "false"
                for pat in arm.patterns {
                    let val: String? =
                        switch pat {
                            case .intLit(let v): "\(v)"
                            case .bigIntLit(let v): v.description
                            case .charLit(let c): "\(c)"
                            default: nil
                        }
                    guard let val else { continue }
                    let eq = ir.fresh("sw_eq")
                    ir.emit("\(eq) = icmp eq \(subStr) \(subVal), \(val)")
                    if patCond == "false" {
                        patCond = eq
                    } else {
                        let merged = ir.fresh("sw_or")
                        ir.emit("\(merged) = or i1 \(patCond), \(eq)")
                        patCond = merged
                    }
                }
                if let guardExpr = arm.guardExpr {
                    let guardLbl = ir.freshLabel("sw_grd")
                    ir.emitTerminator("br i1 \(patCond), label %\(guardLbl), label %\(nextLbl)")
                    ir.label(guardLbl)
                    let gVal = emitExpr(guardExpr, hint: .bool, into: &ir)
                    let gBool = coerceValue(
                        gVal,
                        from: inferExprType(guardExpr, ir: ir, hint: .bool),
                        to: .bool,
                        into: &ir
                    )
                    ir.emitTerminator("br i1 \(gBool), label %\(bodyLbl), label %\(nextLbl)")
                } else {
                    ir.emitTerminator("br i1 \(patCond), label %\(bodyLbl), label %\(nextLbl)")
                }
            } else if let guardExpr = arm.guardExpr {
                let gVal = emitExpr(guardExpr, hint: .bool, into: &ir)
                let gBool = coerceValue(gVal, from: inferExprType(guardExpr, ir: ir, hint: .bool), to: .bool, into: &ir)
                ir.emitTerminator("br i1 \(gBool), label %\(bodyLbl), label %\(nextLbl)")
            } else {
                ir.emitTerminator("br label %\(bodyLbl)")
            }

            ir.label(bodyLbl)
            let val = emitBlock(arm.body, targetType: hint, into: &ir)
            if hasValue, !ir.terminated {
                let coerced = coerceValue(
                    val,
                    from: arm.body.trailingExpr.map { inferExprType($0, ir: ir, hint: hint) } ?? hint,
                    to: hint,
                    into: &ir
                )
                ir.emit("store \(resTyStr) \(coerced), ptr \(resSlot)")
            }
            ir.emitTerminator("br label %\(endLbl)")
            ir.label(nextLbl)
        }
        ir.emitTerminator("br label %\(endLbl)")
        ir.label(endLbl)
        if !hasValue { return "0" }
        let out = ir.fresh("sw_val")
        ir.emit("\(out) = load \(resTyStr), ptr \(resSlot)")
        return out
    }

    /// Lowers pure, trap-free scalar `switch` expressions (`arms.count <= 8`, single-expression arms
    /// with a default arm) into a zero-branch, zero-`alloca` SSA `select` chain right in the current
    /// basic block — eliminating jump tables (`br_table`) and keeping hot helpers inlineable.
    private static func tryEmitBranchlessSwitch(
        subVal: String,
        subStr: String,
        arms: [SwitchArm],
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String? {
        guard hint != .void, isBranchlessScalarType(hint), arms.count >= 2, arms.count <= 8 else { return nil }
        var defaultExpr: Expr?
        var cases: [(values: [String], expr: Expr)] = []
        for arm in arms {
            guard arm.guardExpr == nil, arm.body.statements.isEmpty,
                let expr = arm.body.trailingExpr,
                isPureBranchlessExpr(expr),
                !ir.emitRuntimeChecks || !mayTrapWhenChecked(expr)
            else { return nil }
            if arm.isDefault
                || arm.patterns.contains(where: {
                    if case .wildcard = $0 { return true }
                    return false
                })
            {
                defaultExpr = expr
            } else {
                var vals: [String] = []
                for pat in arm.patterns {
                    switch pat {
                        case .intLit(let v): vals.append("\(v)")
                        case .bigIntLit(let v): vals.append(v.description)
                        case .charLit(let c): vals.append("\(c)")
                        default: return nil
                    }
                }
                guard !vals.isEmpty else { return nil }
                cases.append((vals, expr))
            }
        }
        guard let defaultExpr, !cases.isEmpty else { return nil }

        let resTyStr = llvmType(hint, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        var acc = emitCoercedSwitchArmExpr(defaultExpr, hint: hint, into: &ir)
        for (vals, expr) in cases.reversed() {
            let armVal = emitCoercedSwitchArmExpr(expr, hint: hint, into: &ir)
            var cond = ""
            for v in vals {
                let eq = ir.fresh("sw_eq")
                ir.emit("\(eq) = icmp eq \(subStr) \(subVal), \(v)")
                if cond.isEmpty {
                    cond = eq
                } else {
                    let merged = ir.fresh("sw_or")
                    ir.emit("\(merged) = or i1 \(cond), \(eq)")
                    cond = merged
                }
            }
            let sel = ir.fresh("sw_sel")
            ir.emit("\(sel) = select i1 \(cond), \(resTyStr) \(armVal), \(resTyStr) \(acc)")
            acc = sel
        }
        return acc
    }

    static func emitCoercedSwitchArmExpr(_ expr: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
        let raw = emitExpr(expr, hint: hint, into: &ir)
        return coerceValue(raw, from: inferExprType(expr, ir: ir, hint: hint), to: hint, into: &ir)
    }

    private static func isBranchlessScalarType(_ ty: AlType) -> Bool {
        switch ty.unwrappedSecret {
            case .bool, .u8, .u16, .u32, .u64, .usize, .i32, .i64, .f32, .f64:
                true
            default:
                false
        }
    }

    /// Returns `true` iff `expr` is guaranteed side-effect-free, non-trapping, and cheap to speculate.
    /// With runtime checks on, `+`, `-`, `*`, `/`, `%`, `<<` and `>>` lower to checked operations that trap. A branchless
    /// `select` evaluates both arms, so `x == 0 ? 0 : x - 1` would trap at `x == 0` on the arm it does not take.
    static func mayTrapWhenChecked(_ expr: Expr) -> Bool {
        switch expr {
            case .binary(let op, let lhs, let rhs):
                if [.add, .sub, .mul, .div, .mod, .shl, .shr].contains(op) { return true }
                return mayTrapWhenChecked(lhs) || mayTrapWhenChecked(rhs)
            case .unary(_, let inner), .cast(let inner, _):
                return mayTrapWhenChecked(inner)
            case .ifExpr(let c, let t, let e):
                return mayTrapWhenChecked(c) || (t.trailingExpr.map(mayTrapWhenChecked) ?? false)
                    || (e?.trailingExpr.map(mayTrapWhenChecked) ?? false)
            default:
                return false
        }
    }

    private static func isPureBranchlessExpr(_ expr: Expr) -> Bool {
        switch expr {
            case .intLit, .bigIntLit, .floatLit, .boolLit, .charLit, .ident:
                return true
            case .unary(let op, let inner):
                return op != .neg && isPureBranchlessExpr(inner)
            case .cast(let inner, _):
                return isPureBranchlessExpr(inner)
            case .binary(let op, let lhs, let rhs):
                switch op {
                    case .div, .mod, .shl, .shr, .and, .or:
                        return false
                    default:
                        return isPureBranchlessExpr(lhs) && isPureBranchlessExpr(rhs)
                }
            case .ifExpr(let cond, let thenB, let elseB):
                guard let elseB, thenB.statements.isEmpty, elseB.statements.isEmpty,
                    let tExpr = thenB.trailingExpr, let eExpr = elseB.trailingExpr
                else { return false }
                return isPureBranchlessExpr(cond) && isPureBranchlessExpr(tExpr) && isPureBranchlessExpr(eExpr)
            default:
                return false
        }
    }
}
