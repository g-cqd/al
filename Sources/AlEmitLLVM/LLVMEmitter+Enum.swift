internal import AlCheck
internal import AlParse

/// Tagged algebraic `enum` representation (`%enum.Name = type { i8, i64 }`), unit & payload
/// construction, and exhaustive `switch` tag dispatch + payload extraction for Lane-2 LLVM IR.
extension LLVMEmitter {
    static func emitEnumTypeDefinitions(_ enumLayouts: [String: EnumLayout]) -> String {
        var out = ""
        for name in enumLayouts.keys.sorted() {
            out += "%enum.\(name) = type { i8, i64 }\n"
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
        guard let layout = ir.enumLayouts[enumName], let cLayout = layout.case(caseName) else {
            return "undef"
        }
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
                let rawPayload = ir.fresh("en_pay")
                ir.emit("\(rawPayload) = extractvalue %enum.\(enumName) \(subVal), 1")
                let typedPayload = coerceValue(rawPayload, from: .i64, to: pTy, into: &ir)
                ir.locals[bindName] = LocalSlot(irName: typedPayload, type: pTy, isPointer: false, lenName: nil)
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
}
