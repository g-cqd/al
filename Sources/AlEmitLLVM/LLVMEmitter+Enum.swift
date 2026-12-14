internal import AlCheck
internal import AlParse

/// Tagged algebraic `enum` representation (`%enum.Name = type { i8, i64 }`), unit & payload
/// construction, and exhaustive `switch` tag dispatch + payload extraction for Lane-2 LLVM IR.
extension LLVMEmitter {
    static func emitEnumTypeDefinitions(
        _ enumLayouts: [String: EnumLayout],
        structLayouts: [String: StructLayout] = [:]
    ) -> String {
        var out = ""
        for name in enumLayouts.keys.sorted() {
            guard let layout = enumLayouts[name] else { continue }
            let words = enumPayloadWords(layout, structLayouts: structLayouts, enumLayouts: enumLayouts)
            if words == 1 {
                out += "%enum.\(name) = type { i8, i64 }\n"
            } else {
                out += "%enum.\(name) = type { i8, [\(words) x i64] }\n"
            }
        }
        if !out.isEmpty { out += "\n" }
        return out
    }

    static func emitEnumConstruct(
        enumName: String,
        caseName: String,
        payloadExpr: Expr?,
        into ir: inout IRBuilder
    ) -> String {
        guard let layout = ir.enumLayouts[enumName], let cLayout = layout.case(caseName),
            AlEmitLLVMContracts.isValidEnumTag(tag: cLayout.tag, caseCount: Int64(max(1, min(layout.cases.count, 256))))
        else {
            return "undef"
        }
        let words = enumPayloadWords(layout, structLayouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let aggPayload = cLayout.payloadType.map { isAggregatePayload($0, ir: ir) } ?? false
        if words == 1 && !aggPayload {
            let withTag = ir.fresh("en_tag")
            ir.emit("\(withTag) = insertvalue %enum.\(enumName) undef, i8 \(cLayout.tag), 0")
            let payload64: String
            if let expr = payloadExpr, let pTy = cLayout.payloadType {
                let raw = emitExpr(expr, hint: pTy, into: &ir)
                let coerced = coerceValue(raw, from: inferExprType(expr, ir: ir, hint: pTy), to: pTy, into: &ir)
                payload64 = coerceValue(coerced, from: pTy, to: .i64, into: &ir)
            } else {
                payload64 = "0"
            }
            let complete = ir.fresh("en_val")
            ir.emit("\(complete) = insertvalue %enum.\(enumName) \(withTag), i64 \(payload64), 1")
            return complete
        }
        // Arbitrary-size or aggregate payload (structs, nested enums, SIMD): pack via zero-initialized alloca.
        let slot = ir.fresh("en_slot")
        let tagPtr = ir.fresh("en_tp")
        ir.emit("\(slot) = alloca %enum.\(enumName), align 8")
        ir.emit("store %enum.\(enumName) zeroinitializer, ptr \(slot)")
        ir.emit("\(tagPtr) = getelementptr inbounds %enum.\(enumName), ptr \(slot), i32 0, i32 0")
        ir.emit("store i8 \(cLayout.tag), ptr \(tagPtr)")
        if let expr = payloadExpr, let pTy = cLayout.payloadType {
            let raw = emitExpr(expr, hint: pTy, into: &ir)
            let coerced = coerceValue(raw, from: inferExprType(expr, ir: ir, hint: pTy), to: pTy, into: &ir)
            let pIR = llvmType(pTy, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            let payPtr = ir.fresh("en_pp")
            ir.emit("\(payPtr) = getelementptr inbounds %enum.\(enumName), ptr \(slot), i32 0, i32 1")
            ir.emit("store \(pIR) \(coerced), ptr \(payPtr)")
        }
        let complete = ir.fresh("en_val")
        ir.emit("\(complete) = load %enum.\(enumName), ptr \(slot)")
        return complete
    }

    static func emitEnumSwitch(
        enumName: String,
        subject: Expr,
        arms: [SwitchArm],
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String {
        guard let layout = ir.enumLayouts[enumName] else { return "0" }
        let subVal = emitExpr(subject, hint: .enumType(enumName), into: &ir)
        let tagReg = ir.fresh("en_disc")
        ir.emit("\(tagReg) = extractvalue %enum.\(enumName) \(subVal), 0")

        if arms.contains(where: { $0.guardExpr != nil }) {
            return emitGuardedEnumSwitch(
                enumName: enumName,
                subVal: subVal,
                tagReg: tagReg,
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
        var cases: [(tag: Int64, label: String)] = []

        for arm in arms {
            let lbl = ir.freshLabel("sw_arm")
            armLabels.append(lbl)
            if arm.isDefault {
                defaultLbl = lbl
            } else {
                for pat in arm.patterns {
                    switch pat {
                        case .enumCase(let cName, _):
                            if let cLayout = layout.case(cName) {
                                cases.append((cLayout.tag, lbl))
                            }
                        case .wildcard:
                            defaultLbl = lbl
                        case .intLit(let v):
                            cases.append((v, lbl))
                        case .charLit(let c):
                            cases.append((Int64(c), lbl))
                    }
                }
            }
        }

        let table = cases.map { "i8 \($0.tag), label %\($0.label)" }.joined(separator: " ")
        ir.emitTerminator("switch i8 \(tagReg), label %\(defaultLbl) [ \(table) ]")

        for (arm, lbl) in zip(arms, armLabels) {
            ir.label(lbl)
            let savedLocals = ir.locals
            if case .enumCase(let cName, let bindings)? = arm.patterns.first,
                let bindName = bindings.first,
                let cLayout = layout.case(cName),
                let pTy = cLayout.payloadType
            {
                bindEnumCasePayload(
                    enumName: enumName,
                    subVal: subVal,
                    bindName: bindName,
                    payloadType: pTy,
                    into: &ir
                )
            }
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
            ir.locals = savedLocals
            ir.emitTerminator("br label %\(endLbl)")
        }

        ir.label(endLbl)
        if !hasValue { return "0" }
        let out = ir.fresh("sw_val")
        ir.emit("\(out) = load \(resTyStr), ptr \(resSlot)")
        return out
    }

    private static func emitGuardedEnumSwitch(
        enumName: String,
        subVal: String,
        tagReg: String,
        arms: [SwitchArm],
        hint: AlType,
        into ir: inout IRBuilder
    ) -> String {
        guard let layout = ir.enumLayouts[enumName] else { return "0" }
        let hasValue = hint != .void
        let resTyStr = llvmType(hint, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let resSlot = hasValue ? ir.fresh("sw_res") : ""
        if hasValue { ir.emit("\(resSlot) = alloca \(resTyStr)") }
        let endLbl = ir.freshLabel("sw_end")
        for arm in arms {
            let matchLbl = ir.freshLabel("sw_match")
            let bodyLbl = ir.freshLabel("sw_arm")
            let nextLbl = ir.freshLabel("sw_next")
            let isWildcard = arm.isDefault || arm.patterns.contains { if case .wildcard = $0 { true } else { false } }
            if !isWildcard {
                var patCond = "false"
                for pat in arm.patterns {
                    let tag: Int64? =
                        switch pat {
                            case .enumCase(let cName, _): layout.case(cName)?.tag
                            case .intLit(let v): v
                            case .charLit(let c): Int64(c)
                            case .wildcard: nil
                        }
                    guard let tag else { continue }
                    let eq = ir.fresh("sw_eq")
                    ir.emit("\(eq) = icmp eq i8 \(tagReg), \(tag)")
                    if patCond == "false" {
                        patCond = eq
                    } else {
                        let merged = ir.fresh("sw_or")
                        ir.emit("\(merged) = or i1 \(patCond), \(eq)")
                        patCond = merged
                    }
                }
                ir.emitTerminator("br i1 \(patCond), label %\(matchLbl), label %\(nextLbl)")
            } else {
                ir.emitTerminator("br label %\(matchLbl)")
            }

            ir.label(matchLbl)
            let savedLocals = ir.locals
            if case .enumCase(let cName, let bindings)? = arm.patterns.first,
                let bindName = bindings.first,
                let cLayout = layout.case(cName),
                let pTy = cLayout.payloadType
            {
                bindEnumCasePayload(
                    enumName: enumName,
                    subVal: subVal,
                    bindName: bindName,
                    payloadType: pTy,
                    into: &ir
                )
            }
            if let guardExpr = arm.guardExpr {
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
            ir.locals = savedLocals
            ir.emitTerminator("br label %\(endLbl)")
            ir.label(nextLbl)
            ir.locals = savedLocals
        }
        ir.emitTerminator("br label %\(endLbl)")
        ir.label(endLbl)
        if !hasValue { return "0" }
        let out = ir.fresh("sw_val")
        ir.emit("\(out) = load \(resTyStr), ptr \(resSlot)")
        return out
    }

    /// Lowers postfix `?` (`expr?`) on any tagged Result (`ok`/`err`) or Option (`some`/`none`) enum:
    /// unwraps the success payload on match, or runs LIFO `defer`s + epilogue guards and early-returns the error!
    static func emitTryPropagate(inner: Expr, hint: AlType, into ir: inout IRBuilder) -> String {
        let srcTy = inferExprType(inner, ir: ir, hint: hint)
        guard case .enumType(let srcName) = srcTy.unwrappedSecret,
            let srcLayout = ir.enumLayouts[srcName],
            let okCase = srcLayout.case("ok") ?? srcLayout.case("some")
        else {
            return emitExpr(inner, hint: hint, into: &ir)
        }

        let val = emitExpr(inner, hint: .enumType(srcName), into: &ir)
        let tag = ir.fresh("try_tag")
        let payload = ir.fresh("try_pay")
        let isOk = ir.fresh("try_ok")
        ir.emit("\(tag) = extractvalue %enum.\(srcName) \(val), 0")
        ir.emit("\(payload) = extractvalue %enum.\(srcName) \(val), 1")
        ir.emit("\(isOk) = icmp eq i8 \(tag), \(okCase.tag)")

        let okLbl = ir.freshLabel("try_ok")
        let errLbl = ir.freshLabel("try_err")
        ir.emitTerminator("br i1 \(isOk), label %\(okLbl), label %\(errLbl)")

        ir.label(errLbl)
        let fnRet = ir.currentReturnType
        emitAllActiveDefers(retType: fnRet, into: &ir)
        emitFunctionEpilogueGuards(into: &ir)
        if case .enumType(let retName) = fnRet.unwrappedSecret,
            let retLayout = ir.enumLayouts[retName],
            let retErr = retLayout.case("err") ?? retLayout.case("none")
        {
            let ret1 = ir.fresh("try_ret1")
            let ret2 = ir.fresh("try_ret2")
            ir.emit("\(ret1) = insertvalue %enum.\(retName) undef, i8 \(retErr.tag), 0")
            let errPayload = retErr.payloadType == nil ? "0" : payload
            ir.emit("\(ret2) = insertvalue %enum.\(retName) \(ret1), i64 \(errPayload), 1")
            ir.emitTerminator("ret %enum.\(retName) \(ret2)")
        } else {
            let retStr = llvmType(fnRet, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            ir.emitTerminator(fnRet == .void ? "ret void" : "ret \(retStr) zeroinitializer")
        }

        ir.label(okLbl)
        guard let okPayloadTy = okCase.payloadType else { return "0" }
        return coerceValue(payload, from: .i64, to: okPayloadTy, into: &ir)
    }

    /// The enum a value of type `ty` lowers to (`%enum.Name`), if any.
    static func enumTypeName(_ ty: AlType, ir: IRBuilder) -> String? {
        switch ty.unwrappedSecret {
            case .enumType(let name), .structType(let name), .linear(let name):
                return ir.enumLayouts[name] != nil ? name : nil
            default:
                return nil
        }
    }

    /// `a == b` on enums: same tag and same payload words (unused payload bytes are zero-initialized).
    static func emitEnumEquality(
        _ enumName: String,
        lhs: Expr,
        rhs: Expr,
        negate: Bool,
        into ir: inout IRBuilder
    ) -> String {
        let ty = AlType.enumType(enumName)
        let lVal = emitExpr(lhs, hint: ty, into: &ir)
        let rVal = emitExpr(rhs, hint: ty, into: &ir)
        let cmpOp = negate ? "ne" : "eq"
        let combineOp = negate ? "or" : "and"
        let lTag = ir.fresh("en_l")
        let rTag = ir.fresh("en_r")
        var acc = ir.fresh("en_eq")
        ir.emit("\(lTag) = extractvalue %enum.\(enumName) \(lVal), 0")
        ir.emit("\(rTag) = extractvalue %enum.\(enumName) \(rVal), 0")
        ir.emit("\(acc) = icmp \(cmpOp) i8 \(lTag), \(rTag)")

        let words =
            ir.enumLayouts[enumName]
            .map {
                enumPayloadWords($0, structLayouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
            } ?? 1
        if words == 1 {
            let l = ir.fresh("en_l")
            let r = ir.fresh("en_r")
            let eq = ir.fresh("en_eq")
            let next = ir.fresh("en_cmp")
            ir.emit("\(l) = extractvalue %enum.\(enumName) \(lVal), 1")
            ir.emit("\(r) = extractvalue %enum.\(enumName) \(rVal), 1")
            ir.emit("\(eq) = icmp \(cmpOp) i64 \(l), \(r)")
            ir.emit("\(next) = \(combineOp) i1 \(acc), \(eq)")
            acc = next
        } else {
            for w in 0 ..< words {
                let l = ir.fresh("en_l")
                let r = ir.fresh("en_r")
                let eq = ir.fresh("en_eq")
                let next = ir.fresh("en_cmp")
                ir.emit("\(l) = extractvalue %enum.\(enumName) \(lVal), 1, \(w)")
                ir.emit("\(r) = extractvalue %enum.\(enumName) \(rVal), 1, \(w)")
                ir.emit("\(eq) = icmp \(cmpOp) i64 \(l), \(r)")
                ir.emit("\(next) = \(combineOp) i1 \(acc), \(eq)")
                acc = next
            }
        }
        return acc
    }
}
