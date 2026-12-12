internal import AlCheck
internal import AlParse

/// Loop (`forRange`, `forCond`), branch (`if`), and `switch` control-flow lowering for LLVM IR.
extension LLVMEmitter {
    static func emitForRange(_ loop: ForRangeStmt, retType: AlType, into ir: inout IRBuilder) {
        let iSlot = ir.fresh("i_slot")
        ir.emit("\(iSlot) = alloca i64")
        let startVal = emitExpr(loop.start, hint: .usize, into: &ir)
        let endVal = emitExpr(loop.end, hint: .usize, into: &ir)
        ir.emit("store i64 \(startVal), ptr \(iSlot)")
        ir.locals[loop.binding] = LocalSlot(irName: iSlot, type: .usize, isPointer: true, lenName: nil)

        let headLbl = ir.freshLabel("for_head")
        let bodyLbl = ir.freshLabel("for_body")
        let stepLbl = ir.freshLabel("for_step")
        let exitLbl = ir.freshLabel("for_exit")

        ir.emitTerminator("br label %\(headLbl)")
        ir.label(headLbl)
        let curI = ir.fresh("i")
        ir.emit("\(curI) = load i64, ptr \(iSlot)")
        let cmp = ir.fresh("cmp")
        ir.emit("\(cmp) = icmp \(loop.inclusive ? "ule" : "ult") i64 \(curI), \(endVal)")
        ir.emitTerminator("br i1 \(cmp), label %\(bodyLbl), label %\(exitLbl)")

        ir.label(bodyLbl)
        ir.loopStack.append(LoopLabels(continueLabel: stepLbl, breakLabel: exitLbl))
        _ = emitBlock(loop.body, targetType: .void, fnReturnType: retType, into: &ir)
        ir.loopStack.removeLast()
        ir.emitTerminator("br label %\(stepLbl)")

        ir.label(stepLbl)
        let cur2 = ir.fresh("i")
        let inc = ir.fresh("inc")
        ir.emit("\(cur2) = load i64, ptr \(iSlot)")
        ir.emit("\(inc) = add \(loop.inclusive ? "" : "nuw ")i64 \(cur2), 1")
        ir.emit("store i64 \(inc), ptr \(iSlot)")
        ir.emitTerminator("br label %\(headLbl)")

        ir.label(exitLbl)
    }

    static func emitForCond(_ loop: ForCondStmt, retType: AlType, into ir: inout IRBuilder) {
        let headLbl = ir.freshLabel("while_head")
        let bodyLbl = ir.freshLabel("while_body")
        let exitLbl = ir.freshLabel("while_exit")

        ir.emitTerminator("br label %\(headLbl)")
        ir.label(headLbl)
        let condVal = emitExpr(loop.cond, hint: .bool, into: &ir)
        ir.emitTerminator("br i1 \(condVal), label %\(bodyLbl), label %\(exitLbl)")

        ir.label(bodyLbl)
        ir.loopStack.append(LoopLabels(continueLabel: headLbl, breakLabel: exitLbl))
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
        let condVal = emitExpr(cond, hint: .bool, into: &ir)
        let thenLbl = ir.freshLabel("then")
        let elseLbl = ir.freshLabel("else")
        let mergeLbl = ir.freshLabel("endif")

        ir.emitTerminator("br i1 \(condVal), label %\(thenLbl), label %\(elseB != nil ? elseLbl : mergeLbl)")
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
        let resSlot = ir.fresh("if_res")
        let tyStr = llvmType(targetType)
        ir.emit("\(resSlot) = alloca \(tyStr)")
        let condVal = emitExpr(cond, hint: .bool, into: &ir)
        let thenLbl = ir.freshLabel("then")
        let elseLbl = ir.freshLabel("else")
        let mergeLbl = ir.freshLabel("endif")

        ir.emitTerminator("br i1 \(condVal), label %\(thenLbl), label %\(elseLbl)")
        ir.label(thenLbl)
        let tVal = emitBlock(thenB, targetType: targetType, fnReturnType: fnReturnType ?? targetType, into: &ir)
        ir.emit("store \(tyStr) \(tVal), ptr \(resSlot)")
        ir.emitTerminator("br label %\(mergeLbl)")

        ir.label(elseLbl)
        let eVal = emitBlock(elseB, targetType: targetType, fnReturnType: fnReturnType ?? targetType, into: &ir)
        ir.emit("store \(tyStr) \(eVal), ptr \(resSlot)")
        ir.emitTerminator("br label %\(mergeLbl)")

        ir.label(mergeLbl)
        let loaded = ir.fresh("if_val")
        ir.emit("\(loaded) = load \(tyStr), ptr \(resSlot)")
        return loaded
    }

    static func emitSwitch(subject: Expr, arms: [SwitchArm], hint: AlType, into ir: inout IRBuilder) -> String {
        let subTy = inferExprType(subject, ir: ir, hint: .i64)
        if case .enumType(let enumName) = subTy.unwrappedSecret, ir.enumLayouts[enumName] != nil {
            return emitEnumSwitch(enumName: enumName, subject: subject, arms: arms, hint: hint, into: &ir)
        }
        if case .structType(let enumName) = subTy.unwrappedSecret, ir.enumLayouts[enumName] != nil {
            return emitEnumSwitch(enumName: enumName, subject: subject, arms: arms, hint: hint, into: &ir)
        }
        let subStr = llvmType(subTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let subVal = emitExpr(subject, hint: subTy, into: &ir)
        let hasValue = hint != .void
        let resTyStr = llvmType(hint)
        let resSlot = hasValue ? ir.fresh("sw_res") : ""
        if hasValue { ir.emit("\(resSlot) = alloca \(resTyStr)") }

        let endLbl = ir.freshLabel("sw_end")
        var defaultLbl = endLbl
        var armLabels: [String] = []
        var cases: [(val: Int64, label: String)] = []

        for arm in arms {
            let lbl = ir.freshLabel("sw_arm")
            armLabels.append(lbl)
            if arm.isDefault {
                defaultLbl = lbl
            } else {
                for pat in arm.patterns {
                    switch pat {
                        case .intLit(let v): cases.append((v, lbl))
                        case .charLit(let c): cases.append((Int64(c), lbl))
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
}
