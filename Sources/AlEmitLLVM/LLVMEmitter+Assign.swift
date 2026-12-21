internal import AlCheck
internal import AlParse

extension LLVMEmitter {
    static func assignInstruction(op: AssignOp, type: AlType) -> String {
        let isFloat = type.unwrappedSecret == .f32 || type.unwrappedSecret == .f64
        switch op {
            case .add: return isFloat ? "fadd" : "add"
            case .sub: return isFloat ? "fsub" : "sub"
            case .mul: return isFloat ? "fmul" : "mul"
            case .bitOr: return "or"
            case .bitAnd: return "and"
            case .bitXor: return "xor"
            case .set: return isFloat ? "fadd" : "add"
        }
    }

    static func emitCompoundAssignValue(
        op: AssignOp,
        type: AlType,
        lhs: String,
        rhs: String,
        into ir: inout IRBuilder
    ) -> String {
        let tyStr = llvmType(type, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let isFloat = type.unwrappedSecret == .f32 || type.unwrappedSecret == .f64
        if !isFloat, type.isInt, op == .add || op == .sub || op == .mul {
            let opName = op == .add ? "add" : (op == .sub ? "sub" : "mul")
            return emitCheckedIntArith(
                op: opName,
                signed: type.isSignedInt,
                tyStr: tyStr,
                lhs: lhs,
                rhs: rhs,
                into: &ir
            )
        }
        let res = ir.fresh("upd")
        let inst = assignInstruction(op: op, type: type)
        ir.emit("\(res) = \(inst) \(tyStr) \(lhs), \(rhs)")
        return res
    }

    static func emitNestedMemberAssign(
        slotPtr: String,
        rootTypeName: String,
        fieldPath: String,
        op: AssignOp,
        val: Expr,
        into ir: inout IRBuilder
    ) {
        let segments = fieldPath.split(separator: ".").map(String.init)
        guard !segments.isEmpty else { return }
        var curPtr = slotPtr
        var curTypeName = rootTypeName
        var curFieldType: AlType = .structType(rootTypeName)
        var firstFieldIdx: Int?
        for (step, seg) in segments.enumerated() {
            if step == segments.count - 1, ir.structLayouts[curTypeName]?.fieldIndex(seg) == nil,
                ir.fnSigs["\(curTypeName).__set_\(seg)"] != nil
            {
                // `base.path.prop = v`: call the setter on the address of `base.path`, never on a copy.
                emitPropertySetterAssign(
                    receiverPtr: curPtr,
                    typeName: curTypeName,
                    fieldName: seg,
                    op: op,
                    val: val,
                    into: &ir
                )
                return
            }
            guard let layout = ir.structLayouts[curTypeName],
                let idx = layout.fieldIndex(seg),
                isConcreteStruct(curTypeName, layouts: ir.structLayouts)
            else { return }
            if firstFieldIdx == nil { firstFieldIdx = idx }
            let gep = ir.fresh("ngep")
            ir.emit("\(gep) = getelementptr inbounds %struct.\(curTypeName), ptr \(curPtr), i32 0, i32 \(idx)")
            curPtr = gep
            curFieldType = layout.fields[idx].type
            if let nextOwner = structTypeName(curFieldType) {
                curTypeName = nextOwner
            }
        }
        if case .span(let elemTy) = curFieldType.unwrappedSecret {
            let agg = emitSpanAggregate(val, expectedElemType: elemTy, into: &ir)
            ir.emit("store \(LLVMEmitter.spanAggIR) \(agg), ptr \(curPtr)")
            return
        }
        let fIR = llvmFieldType(curFieldType, layouts: ir.structLayouts, enumLayouts: ir.enumLayouts)
        let rawRhs = emitExpr(val, hint: curFieldType, into: &ir)
        let rhs = coerceValue(rawRhs, from: inferExprType(val, ir: ir, hint: curFieldType), to: curFieldType, into: &ir)
        let finalVal: String
        if op == .set {
            finalVal = rhs
        } else {
            let cur = ir.fresh("ncur")
            ir.emit("\(cur) = load \(fIR), ptr \(curPtr)")
            finalVal = emitCompoundAssignValue(op: op, type: curFieldType, lhs: cur, rhs: rhs, into: &ir)
        }
        ir.emit("store \(fIR) \(finalVal), ptr \(curPtr)")
    }
}
